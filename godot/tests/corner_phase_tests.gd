# {
#   責務: [corner_phase_tests: コーナー局面の生成（arrange_corner_players）・反撃先の選択・残り秒の進行・初期化がPython実装と一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [configure_set_piece_positions・move_set_piece_players・start_set_piece・コーナーキックの実行は対象外です（#129）]
# }
extends SceneTree

const TOLERANCE: float = 1e-9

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
#   処理: [1: 配列は要素ごと; 2: 辞書はキーごと; 3: 数値は相対許容差; 4: それ以外は等価比較]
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
			push_error(label + ": keys")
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
#   責務: [_run: コーナー局面の全ケースを照合して終了する]
#   処理: [1: 引数とfixtureを読込; 2: 各ケースを再生; 3: 結果を出力]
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
		for item: Dictionary in (data["corner_phase"] as Dictionary)["cases"] as Array:
			_replay(data["input"] as Dictionary, item)
	print("KADOCALCIO_CORNER_PHASE_TESTS: %d assertions, %d failures; set-piece configure NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_names: 選手の並びを識別名の並びにします]
#   処理: [1: 順序を保って識別名を集める]
#   引数: [group: 選手の配列]
#   戻り値: [Array: 識別名の配列]
# }
func _names(group: Array) -> Array:
	var result: Array = []
	for player: PlayerState in group:
		result.append(player.identity)
	return result


# {
#   責務: [_side_name: チームを参照用の名前にします]
#   処理: [1: nullならnull; 2: HOMEかAWAYを返す]
#   引数: [state: 試合状態; team: チームまたはnull]
#   戻り値: [Variant: 名前またはnull]
# }
func _side_name(state: MatchState, team: TeamState) -> Variant:
	if team == null:
		return null
	return "HOME" if team == state.home else "AWAY"


# {
#   責務: [_corner_state: コーナー状態を参照と同じ形で写します]
#   処理: [1: 攻守の選手群・残り秒・攻守のチーム名を集める]
#   引数: [state: 試合状態]
#   戻り値: [Dictionary: 比較用の値]
# }
func _corner_state(state: MatchState) -> Dictionary:
	var corner: Dictionary = state.corner
	return {"attackers": _names(corner["attackers"] as Array), "defenders": _names(corner["defenders"] as Array),
		"counter_players": _names(corner["counter_players"] as Array), "phase_timer": corner["phase_timer"],
		"attacking": _side_name(state, corner["attacking"] as TeamState), "defending": _side_name(state, corner["defending"] as TeamState)}


# {
#   責務: [_replay: 一つのケースを新しい核で再生し、生成・反撃先・残り秒・初期化を参照と比べます]
#   処理: [1: 戦術・選手の能力・疲労・退場・位置を参照と同じに設定; 2: 目標位置を空にしキッカーを設定してarrange_corner_playersを実行; 3: 反撃先を選ぶ; 4: 残り秒を刻みごとに進める; 5: 初期化する]
#   引数: [input: 正式試合入力; item: ケース]
#   戻り値: [void]
# }
func _replay(input: Dictionary, item: Dictionary) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	state.home.tactic = item["home_tactic"] as String
	state.away.tactic = item["away_tactic"] as String
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	var specs: Dictionary = item["players"] as Dictionary
	for name: String in players:
		var player: PlayerState = players[name] as PlayerState
		var spec: Dictionary = specs[name] as Dictionary
		var stats: Dictionary = player.definition.normalized_stats
		stats["HeadingJudgment"] = spec["heading"]
		stats["JumpHeight"] = spec["jump"]
		stats["GoalPoaching"] = spec["poaching"]
		stats["ShotBlocking"] = spec["blocking"]
		stats["Interception"] = spec["interception"]
		stats["Intelligence"] = spec["intelligence"]
		stats["PassingTechnique"] = spec["passing"]
		stats["DashSpeed"] = spec["dash"]
		player.stamina = (spec["stamina_ratio"] as float) * player.stamina_max
		player.sent_off = spec["sent_off"] as bool
		var point: Array = spec["pos"] as Array
		player.position.set_values(point[0] as float, point[1] as float)
	var attacking: TeamState = state.home if item["attacking"] == "HOME" else state.away
	state.restart = {}
	if item["taker"] != null:
		state.restart["taker"] = players[item["taker"] as String]
	state.set_piece_targets = {}
	var label: String = "corner_phase/%d" % int(item["seed"] as float)
	var seed_text: String = str(int(item["seed"] as float))
	var rng: PythonRandomStream = PythonRandomStream.new(seed_text)
	CornerPhaseSystem.arrange_corner_players(state, attacking, rng)
	var expected: Dictionary = item["arranged"] as Dictionary
	var targets: Dictionary = {}
	for key: String in state.set_piece_targets:
		var point: SimulationCoordinate = state.set_piece_targets[key] as SimulationCoordinate
		targets[key] = [point.x, point.y]
	var arranged: Dictionary = _corner_state(state)
	arranged["targets"] = targets
	arranged["attack_amount"] = (state.corner["attackers"] as Array).size()
	arranged["defend_amount"] = (state.corner["defenders"] as Array).size()
	arranged["rng_next"] = rng.random()
	_same(arranged, expected, label + "/arranged")
	rng = PythonRandomStream.new(str(int(item["seed"] as float) + 1))
	(state.corner as Dictionary)["phase_timer"] = item["timer"] as float
	var target: PlayerState = CornerPhaseSystem.choose_corner_counter_target(state, players[item["owner"] as String] as PlayerState, rng)
	_same({"target": null if target == null else target.identity, "rng_next": rng.random()}, item["counter"], label + "/counter")
	var steps: Array = item["ticks"] as Array
	var expected_states: Array = item["tick_states"] as Array
	for index: int in steps.size():
		CornerPhaseSystem.tick_corner_phase(state, steps[index] as float)
		_same(_corner_state(state), expected_states[index], label + "/tick[%d]" % index)
	CornerPhaseSystem.clear_corner_context(state)
	_same(_corner_state(state), item["cleared"], label + "/cleared")
	_same(state.set_piece_targets.size(), item["targets_after_clear"], label + "/targets_after_clear")
