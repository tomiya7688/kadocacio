# {
#   責務: [kick_tests: 予約キック（開始・取消・接触時点・拒否）とパス・シュートの結果分類がPython実装と一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [弾道の解放・オフサイド判定の本体・目標選択は対象外です。接触時点に達した予約の種類だけを照合します]
# }
extends SceneTree

const TOLERANCE: float = 1e-9
const RELEASE_NAMES: Dictionary = {"PASS": "_release_pass", "THROUGH_PASS": "_release_pass", "CROSS": "_release_pass", "SHOOT": "_release_shot",
	"CLEAR": "_release_clear", "KEEPER_PUNT": "_release_keeper_punt"}

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 検査本体を遅延呼出しへ登録します]
#   処理: [1: SceneTree初期化後に_runを実行]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_same: 二つの値が一致するかを数値は許容差付きで記録します]
#   処理: [1: 配列は要素ごと; 2: 数値は相対許容差; 3: それ以外は等価比較]
#   引数: [actual: Godotの値; expected: Python参照値; label: 診断名]
#   戻り値: [void]
# }
func _same(actual: Variant, expected: Variant, label: String) -> void:
	if expected is Array:
		var actual_array: Array = actual as Array
		_assertions += 1
		if actual_array.size() != (expected as Array).size():
			_failures += 1
			push_error(label + ": size")
			return
		for index: int in actual_array.size():
			_same(actual_array[index], (expected as Array)[index], label + "[%d]" % index)
		return
	if expected is Dictionary:
		var actual_dictionary: Dictionary = actual as Dictionary
		_assertions += 1
		if actual_dictionary.size() != (expected as Dictionary).size():
			_failures += 1
			push_error(label + ": keys " + str(actual_dictionary.keys()) + " != " + str((expected as Dictionary).keys()))
			return
		for key: String in expected:
			_same(actual_dictionary.get(key), (expected as Dictionary)[key], label + "." + key)
		return
	_assertions += 1
	var ok: bool = false
	if expected is float or expected is int:
		ok = actual != null and absf((actual as float) - (expected as float)) <= TOLERANCE * maxf(1.0, absf(expected as float))
	else:
		ok = actual == expected
	if not ok:
		_failures += 1
		push_error("%s: %s != %s" % [label, actual, expected])


# {
#   責務: [_run: 全シナリオと結果分類を照合して終了する]
#   処理: [1: 引数とfixtureを読込; 2: 予約キックを再生; 3: 結果分類を同一シードで再抽選; 4: 結果を出力]
#   引数: []
#   戻り値: [void: 失敗があれば終了コード1]
# }
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != "--fixture":
		quit(2)
		return
	var parsed: Dictionary = StrictJsonReader.read_file(args[1])
	_assertions += 1
	if not (parsed["error"] as String).is_empty():
		_failures += 1
	else:
		var data: Dictionary = parsed["data"] as Dictionary
		var kick: Dictionary = data["kick"] as Dictionary
		for item: Dictionary in kick["cases"] as Array:
			_replay(data["input"] as Dictionary, item)
		_check_outcomes(data["input"] as Dictionary, kick["outcomes"] as Dictionary)
	print("KADOCALCIO_KICK_TESTS: %d assertions, %d failures; ball release and kick target choice NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_kernel_players: 新しい核を作り、選手IDから選手への対応と試合状態を返します]
#   処理: [1: 核を開始; 2: 全選手を集める]
#   引数: [input: 正式試合入力]
#   戻り値: [Dictionary: {"state": MatchState, "players": Dictionary}。失敗時はstateがnull]
# }
func _kernel_players(input: Dictionary) -> Dictionary:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return {"state": null, "players": {}}
	var players: Dictionary = {}
	for team: TeamState in [kernel._state.home, kernel._state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	return {"state": kernel._state, "players": players}


# {
#   責務: [_snapshot: 蹴る選手・ボール・予約の観測値を参照と同じ形で作ります]
#   処理: [1: 行動・技・スタミナ・モーション; 2: ボール速度・判断待ち・予約の種類]
#   引数: [state: 試合状態; player: 蹴る選手]
#   戻り値: [Dictionary: 比較用の値]
# }
func _snapshot(state: MatchState, player: PlayerState) -> Dictionary:
	var body: PlayerBodyState = player.body
	return {"action": body.action_command, "action_timer": body.action_timer, "movement": body.movement_command, "technique": body.technique_command,
		"technique_timer": body.technique_timer, "stamina": player.stamina, "target": [body.command_target.x, body.command_target.y],
		"kick_active": body.kick_motion_active, "kick_elapsed": body.kick_motion_elapsed, "kick_duration": body.kick_motion_duration,
		"kick_progress": body.kick_motion_progress, "kick_recovery": body.kick_recovery_timer,
		"ball_velocity": [state.ball.velocity.x, state.ball.velocity.y], "decision_timer": state.decision_timer,
		"pending": null if state.pending_kick.is_empty() else state.pending_kick["command"]}


# {
#   責務: [_replay: 一つのシナリオを新しい核で実行し、各操作後の観測と解放記録を比較します]
#   処理: [1: 全選手を基準状態へ; 2: 蹴る選手とボールを設定; 3: 操作を順に適用して比較]
#   引数: [input: 正式試合入力; item: シナリオ]
#   戻り値: [void]
# }
func _replay(input: Dictionary, item: Dictionary) -> void:
	var built: Dictionary = _kernel_players(input)
	if built["state"] == null:
		return
	var state: MatchState = built["state"] as MatchState
	var players: Dictionary = built["players"] as Dictionary
	for player: PlayerState in players.values():
		player.body.action_command = "HOLD_POSITION"
		player.body.movement_command = "IDLE"
		player.body.technique_command = "IDLE"
		player.body.skill_command = "IDLE"
		player.body.action_timer = 0.0
		player.body.technique_timer = 0.0
		player.body.slide_timer = 0.0
		player.body.kick_motion_active = false
		# 参照側の準備と同じく、行動の目標点を原点へ揃えます（再配置が目標点を現在位置へ設定するため）。
		player.body.command_target.set_values(0, 0)
	var owner: PlayerState = players[item["owner"]] as PlayerState
	owner.stamina = (item["ratio"] as float) * owner.stamina_max
	owner.body.slide_timer = item["slide"] as float
	state.ball.owner = owner
	state.ball.velocity.set_values(30, -20, 0)
	state.pending_kick = {}
	state.decision_timer = 0.0
	var label: String = item["name"] as String
	_same(_snapshot(state, owner), item["initial"], label + "/initial")
	var offside: Callable = func(_kicker: PlayerState, _target: PlayerState) -> bool: return item["offside"] as bool
	var frames: Array = item["frames"] as Array
	for index: int in (item["ops"] as Array).size():
		var frame: Dictionary = frames[index] as Dictionary
		var released: Array = []
		var result: Variant = _apply((item["ops"] as Array)[index] as Dictionary, state, players, owner, offside, released)
		if frame["result"] != null:
			_same(result, frame["result"], "%s/%d.result" % [label, index])
		_same(released, frame["released"], "%s/%d.released" % [label, index])
		_same(_snapshot(state, owner), frame["state"], "%s/%d" % [label, index])


# {
#   責務: [_apply: 一つの操作をGodotへ適用します]
#   処理: [1: begin/update/tick/give/issue/techniqueを分岐; 2: 接触時点の予約は解放記録へ写す]
#   引数: [op: 操作; state: 試合状態; players: IDから選手; owner: 蹴る選手; offside: オフサイド判定の呼出; released: 解放の記録]
#   戻り値: [Variant: 受理結果のある操作だけ値]
# }
func _apply(op: Dictionary, state: MatchState, players: Dictionary, owner: PlayerState, offside: Callable, released: Array) -> Variant:
	match op["op"]:
		"begin":
			var target: PlayerState = players[op["target"]] as PlayerState if op.get("target") != null else null
			return PendingKickSystem.begin(state, owner, op["command"] as String, target, op.get("point"), op.get("skill", 0.0) as float, op.get("display", "") as String)
		"update":
			var done: Dictionary = PendingKickSystem.update(state, players, op["dt"] as float, offside)
			if not done.is_empty():
				# Pythonと同じく、パス・GKパントは目標選手がいる時だけ解放し、シュートとクリアは常に解放します。
				var command: String = done["command"] as String
				var needs_target: bool = command in PendingKickSystem.PASS_COMMANDS or command == "KEEPER_PUNT"
				if done["offside"] as bool:
					released.append("offside")
				elif not needs_target or done["target_player"] != null:
					released.append(RELEASE_NAMES[command])
		"tick":
			PlayerBodySystem.tick_timers(owner, op["dt"] as float)
		"give":
			state.ball.owner = players[op["to"]] as PlayerState
		"issue":
			return PlayerBodySystem.issue_action(owner, op["command"] as String, null, op.get("duration", -1.0) as float, op["force"] as bool)
		"technique":
			PlayerBodySystem.use_technique(owner, op["command"] as String)
	return null


# {
#   責務: [_check_outcomes: パス・シュートの結果分類とキック出力を同一シードで照合します]
#   処理: [1: 乱数を同じシードで作る; 2: 疲労段階ごとに選手のスタミナを設定して順に抽選; 3: 最後の乱数位置も比較]
#   引数: [input: 正式試合入力; outcomes: 参照の抽選結果]
#   戻り値: [void]
# }
func _check_outcomes(input: Dictionary, outcomes: Dictionary) -> void:
	var built: Dictionary = _kernel_players(input)
	if built["state"] == null:
		return
	var owner: PlayerState = (built["players"] as Dictionary)["HOME:1"] as PlayerState
	var rng: PythonRandomStream = PythonRandomStream.new(outcomes["seed"] as String)
	for item: Dictionary in outcomes["passes"] as Array:
		owner.stamina = (item["ratio"] as float) * owner.stamina_max
		_same(KickOutcomeRules.choose_pass_outcome(owner, item["accuracy"] as float, rng), item["outcome"], "pass outcome")
	for item: Dictionary in outcomes["shots"] as Array:
		owner.stamina = (item["ratio"] as float) * owner.stamina_max
		_same(KickOutcomeRules.choose_shot_outcome(owner, item["accuracy"] as float, item["shooting"] as float, item["distance"] as float, rng), item["outcome"], "shot outcome")
	for item: Dictionary in outcomes["power"] as Array:
		_same(KickOutcomeRules.kick_power_output(item["power"] as float), item["output"], "kick power")
	_same(rng.random(), outcomes["rng_next"], "rng position")
