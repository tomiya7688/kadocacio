# {
#   責務: [match_tick_schedule_tests: 毎刻みの配線の呼出し順と、未配線の拒否を実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: 試合全体のPython照合（オラクル）ではありません。段階の呼出し順がPythonのupdate_stepの順と一致することと、未移植の処理が残る間は登録を拒否することだけを確かめます。タイマー減算はPythonと同じ式の値を直接確かめます]
# }
extends SceneTree

# Pythonのupdate_stepの通常更新の順（移植済みの処理を含む全体）。
const PYTHON_ORDER: Array[String] = [
	"tick_timers", "update_manager_ai", "add_possession", "update_possession_stagnation", "update_dynamic_player_states",
	"update_vertical_motion", "update_player_movement", "try_tackles", "resolve_player_collisions", "enforce_goal_line_cutback",
	"update_owner_decision", "update_pending_kick", "update_loose_ball", "consider_aerial_jumps"]

var _assertions: int = 0
var _failures: int = 0
var _log: Array[String] = []


# {
#   責務: [_initialize: 検査本体を遅延呼出しへ登録します]
#   処理: [1: SceneTree初期化後に_runを実行]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_expect: 条件を数え、失敗を記録します]
#   処理: [1: 検査数を増やす; 2: 偽ならエラーを出す]
#   引数: [condition: 成否; label: 診断名]
#   戻り値: [void]
# }
func _expect(condition: bool, label: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error(label)


# {
#   責務: [_probe: 呼ばれた順を記録するだけの検査用の処理を返します]
#   処理: [1: 名前をログへ追記する呼出しを返す]
#   引数: [name: 記録する名前]
#   戻り値: [Callable: (state, dt, rng)形の呼出し]
# }
func _probe(name: String) -> Callable:
	return func(_state: Variant, _dt: float, _rng: Variant) -> void: _log.append(name)


# {
#   責務: [_probe_steps: 既定の順序の全項目を検査用の処理へ差し替えた一覧を作ります]
#   処理: [1: 既定の一覧の名前と段階はそのままcallだけを差し替える; 2: skipに挙げた名前は未移植のまま残す]
#   引数: [skip: 未配線のまま残す名前]
#   戻り値: [Array: 処理一覧]
# }
func _probe_steps(skip: Array[String]) -> Array:
	var steps: Array = MatchTickSchedule.default_steps()
	for item: Variant in steps:
		var step: Dictionary = item as Dictionary
		step["call"] = Callable() if skip.has(step["name"] as String) else _probe(step["name"] as String)
	return steps


# {
#   責務: [_run: 順序・拒否・既定の未配線・タイマー減算を検査して終了します]
#   処理: [1: 既定の一覧の名前順がPython順と一致; 2: 既定では未配線が残り登録が拒否される; 3: 全てプローブの一覧は登録でき、段階順に呼ばれる; 4: 一つ欠けると拒否; 5: タイマー減算の値; 6: 再開準備中はdecisionsとballを呼ばない]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	var names: Array[String] = []
	for item: Variant in MatchTickSchedule.default_steps():
		names.append((item as Dictionary)["name"] as String)
	_expect(names == PYTHON_ORDER, "default order matches Python update_step")
	var kernel: MatchKernel = MatchKernel.new()
	_expect(not MatchTickSchedule.register(kernel), "default schedule rejected while steps are unwired")
	_expect(kernel.error.begins_with("unwired simulation steps: update_manager_ai"), "rejection names the unwired steps: " + kernel.error)
	var unwired_names: Array[String] = []
	for item: Variant in MatchTickSchedule.unwired(MatchTickSchedule.default_steps()):
		unwired_names.append((item as Dictionary)["name"] as String)
	# 移動系（保持停滞・動的状態・縦移動・移動）は#130で配線済み。監督AI（#131）と予約キックの解放（#128）だけが残ります。
	_expect(unwired_names == ["update_manager_ai", "update_pending_kick"], "unwired list: " + str(unwired_names))
	_check_movement_wiring()
	var probes: Array = _probe_steps([])
	_expect(MatchTickSchedule.unwired(probes).is_empty(), "probe steps are all wired")
	var probe_kernel: MatchKernel = MatchKernel.new()
	_expect(MatchTickSchedule.register(probe_kernel, probes), "fully wired schedule registers")
	var state: MatchState = MatchState.new()
	for stage: String in MatchTickSchedule.STAGES:
		(probe_kernel._systems[stage] as Callable).call(state, 0.05, null)
	_expect(_log == PYTHON_ORDER, "stage call order matches Python: " + str(_log))
	for missing: String in PYTHON_ORDER:
		var partial: MatchKernel = MatchKernel.new()
		_expect(not MatchTickSchedule.register(partial, _probe_steps([missing])), "missing step rejected: " + missing)
		_expect(partial._systems.is_empty(), "nothing registered on rejection: " + missing)
	_log.clear()
	state.restart = {"type": "FREE_KICK"}
	for stage: String in MatchTickSchedule.STAGES:
		(probe_kernel._systems[stage] as Callable).call(state, 0.05, null)
	_expect(_log == ["tick_timers", "update_manager_ai", "add_possession", "update_possession_stagnation", "update_dynamic_player_states",
		"update_vertical_motion", "update_player_movement", "try_tackles", "resolve_player_collisions", "enforce_goal_line_cutback"],
		"restart stops after the players stage: " + str(_log))
	_check_timers()
	print("KADOCALCIO_MATCH_TICK_SCHEDULE_TESTS: %d assertions, %d failures; order and rejection only, not a whole-match Python oracle" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_timers: 時計系タイマーの減算がPythonのmax(0, x - dt)と同じ値になるか確かめます]
#   処理: [1: 各タイマーを設定; 2: 一刻み減算; 3: 0未満にならず、再接触禁止は尽きたら消えることを確認]
#   引数: []
#   戻り値: [void]
# }
func _check_timers() -> void:
	var state: MatchState = MatchState.new()
	state.header_intercept_cooldown = {"HOME": 18.0, "AWAY": 0.02}
	state.catenaccio_timer = {"HOME": 5.0, "AWAY": 0.0}
	state.catenaccio_cooldown = {"HOME": 0.02, "AWAY": 14.0}
	state.counterattack_timer = {"HOME": 0.04, "AWAY": 3.8}
	state.knockback_pair_cooldowns = {"a|b": 1.6, "c|d": 0.05}
	state.corner["phase_timer"] = 9.0
	MatchTickSchedule._tick_timers(state, 0.05, null)
	_expect(is_equal_approx(state.header_intercept_cooldown["HOME"] as float, 17.95), "header cooldown HOME")
	_expect(is_zero_approx(state.header_intercept_cooldown["AWAY"] as float), "header cooldown floors at 0")
	_expect(is_equal_approx(state.catenaccio_timer["HOME"] as float, 4.95) and is_zero_approx(state.catenaccio_timer["AWAY"] as float), "catenaccio timer")
	_expect(is_zero_approx(state.catenaccio_cooldown["HOME"] as float) and is_equal_approx(state.catenaccio_cooldown["AWAY"] as float, 13.95), "catenaccio cooldown")
	_expect(is_zero_approx(state.counterattack_timer["HOME"] as float) and is_equal_approx(state.counterattack_timer["AWAY"] as float, 3.75), "counterattack timer")
	_expect(state.knockback_pair_cooldowns.has("a|b") and not state.knockback_pair_cooldowns.has("c|d"), "pair cooldown expiry")
	_expect(is_equal_approx(state.corner["phase_timer"] as float, 8.95), "corner phase timer")


# {
#   責務: [_check_movement_wiring: 移動系の4段階が移植先の関数へ配線され、監督AIは未配線のまま登録が拒否されることを確かめます]
#   処理: [1: 既定の一覧から4段階の呼出し先の関数名を確認; 2: 監督AIが未配線であることを確認]
#   引数: []
#   戻り値: [void]
# }
func _check_movement_wiring() -> void:
	var expected: Dictionary = {"update_possession_stagnation": "update_possession_stagnation", "update_dynamic_player_states": "update_dynamic_player_states",
		"update_vertical_motion": "update_vertical_motion", "update_player_movement": "update_player_movement"}
	for item: Variant in MatchTickSchedule.default_steps():
		var step: Dictionary = item as Dictionary
		if expected.has(step["name"]):
			var call: Callable = step["call"] as Callable
			var ok: bool = call.is_valid() and call.get_method() == (expected[step["name"]] as String) and (step["stage"] as String) == "players"
			_expect(ok, "wired: " + (step["name"] as String))
		if step["name"] == "update_manager_ai":
			var unwired_ai: bool = not (step["call"] as Callable).is_valid() and (step["issue"] as String) == "#131"
			_expect(unwired_ai, "manager AI stays unwired (#131)")
