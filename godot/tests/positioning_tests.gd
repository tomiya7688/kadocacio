# {
#   責務: [positioning_tests: 陣形の基準位置（shape_position）と依存する値（戦術係数・zone_rank・攻撃進行度・進行度から世界xへの変換）がPython実装と一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [configure_set_piece_positions・move_set_piece_players・start_set_piece・反則・交代・update_set_pieceは対象外です（#129）]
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
#   責務: [_run: 陣形の基準位置の全ケースを照合して終了する]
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
		var index: int = 0
		for item: Dictionary in (data["positioning"] as Dictionary)["cases"] as Array:
			_replay(data["input"] as Dictionary, item, index)
			index += 1
	print("KADOCALCIO_POSITIONING_TESTS: %d assertions, %d failures; set-piece configure NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_replay_tactical_sequences: 戦術係数の選手別キャッシュの呼び出し列をPythonと同じ順で再生して比べます]
#   処理: [1: 新しい核で試合を始める; 2: 各手順で必要ならキャッシュを無効化し、戦術・忠実さを設定してtactical_settingsを呼ぶ; 3: キャッシュを空にせず結果を参照と比べる]
#   引数: [input: 正式試合入力; steps: 手順の配列]
#   戻り値: [void]
# }
func _replay_tactical_sequences(input: Dictionary, steps: Array) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	var index: int = 0
	for step: Dictionary in steps:
		var team: TeamState = state.home if step["side"] == "HOME" else state.away
		var player: PlayerState = team.players[int(step["number"] as float)]
		if step["reset"] as bool:
			player.reset_tactical_cache()
		team.tactic = step["tactic"] as String
		team.tactical_discipline = step["discipline"] as float
		player.personal_tactic = step["personal_tactic"] as String
		player.tactical_loyalty = step["loyalty"] as float
		var mixed: Dictionary = team.tactical_settings(player).duplicate()
		mixed.erase("label")
		_same(mixed, step["expected"], "tactical_sequence/%d" % index)
		index += 1


# {
#   責務: [_replay: 一つのケースを新しい核で再生し、基準位置と依存する値を参照と比べます]
#   処理: [1: 戦術・ゾーン・忠実さ・残り秒を参照と同じに設定; 2: 配置を変える選手のhome_xとhome_yを変えてzone_rankを割り当て直す; 3: 選手の属性・能力・体力・会場役割・ボール位置を設定; 4: 保持あり・なしの基準位置と戦術係数・zone_rank・攻撃進行度・世界xを比べる]
#   引数: [input: 正式試合入力; item: ケース; index: ケース番号]
#   戻り値: [void]
# }
func _replay(input: Dictionary, item: Dictionary, index: int) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	var label: String = "positioning/%d" % index
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	for side: String in ["HOME", "AWAY"]:
		var team: TeamState = state.home if side == "HOME" else state.away
		team.tactic = item[side.to_lower() + "_tactic"] as String
		var zone: Array = (item["zone"] as Dictionary)[side] as Array
		team.zone_near = zone[0] as float
		team.zone_far = zone[1] as float
		team.tactical_discipline = (item["discipline"] as Dictionary)[side] as float
		state.counterattack_timer[side] = (item["counterattack"] as Dictionary)[side] as float
		state.catenaccio_timer[side] = (item["catenaccio"] as Dictionary)[side] as float
	var specs: Dictionary = item["players"] as Dictionary
	for name: String in players:
		var home: Variant = (specs[name] as Dictionary)["home"]
		if home != null:
			var slot: Array = (players[name] as PlayerState).definition.slot as Array
			slot[1] = (home as Array)[0]
			slot[2] = (home as Array)[1]
	state.home.assign_zone_ranks()
	state.away.assign_zone_ranks()
	for name: String in players:
		var player: PlayerState = players[name] as PlayerState
		var spec: Dictionary = specs[name] as Dictionary
		var stats: Dictionary = player.definition.normalized_stats
		player.personal_tactic = spec["personal_tactic"] as String
		player.tactical_loyalty = spec["loyalty"] as float
		player.zone_awareness = spec["zone_awareness"] as float
		player.position_awareness = spec["position_awareness"] as float
		var roam: Array = spec["roam"] as Array
		player.roam.set_values(roam[0] as float, roam[1] as float)
		stats["StealTechnique"] = spec["steal"]
		stats["PhysicalPlayQuality"] = spec["physical"]
		stats["Intelligence"] = spec["intelligence"]
		stats["Mental"] = spec["mental"]
		stats["FatigueResistance"] = spec["fatigue_resistance"]
		player.stamina = (spec["stamina_ratio"] as float) * player.stamina_max
		player.body.venue_role = spec["venue_role"] as String
	var ball: Array = item["ball"] as Array
	state.ball.position.set_values(ball[0] as float, ball[1] as float)
	var expected: Dictionary = item["expected"] as Dictionary
	var positions: Dictionary = {"POSSESSION": {}, "NO_POSSESSION": {}}
	var settings: Dictionary = {}
	var ranks: Dictionary = {}
	for name: String in players:
		var player: PlayerState = players[name] as PlayerState
		for kind: String in ["POSSESSION", "NO_POSSESSION"]:
			var point: SimulationCoordinate = PositioningSystem.shape_position(state, player, kind == "POSSESSION")
			(positions[kind] as Dictionary)[name] = [point.x, point.y]
		var mixed: Dictionary = PassDecisionSystem.team_of(state, player).tactical_settings(player).duplicate()
		mixed.erase("label")
		settings[name] = mixed
		ranks[name] = player.zone_rank
	_same(positions, (expected["positions"] as Dictionary), label + "/positions")
	_same(settings, expected["settings"], label + "/settings")
	_same(ranks, expected["zone_rank"], label + "/zone_rank")
	var progress: Dictionary = {}
	var world_x: Dictionary = {}
	for side: String in ["HOME", "AWAY"]:
		var team: TeamState = state.home if side == "HOME" else state.away
		progress[side] = PassDecisionSystem.team_progress(team.direction, state.ball.position.x)
		var points: Array = []
		for value: float in item["progress_points"] as Array:
			points.append(PositioningSystem.progress_to_world_x(team.direction, value))
		world_x[side] = points
	_same(progress, expected["ball_progress"], label + "/ball_progress")
	_same(world_x, expected["world_x"], label + "/world_x")
