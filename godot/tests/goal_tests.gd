# {
#   責務: [goal_tests: 得点（GOAL境界の解決とGoalSystem.handle_goal）がPython実装と一致するかを実Godotで検査する]
#   補足: [配置・観測の補助はset_piece_tests.gdから引き継ぎます。得点の解決はBoundaryRestartSystem.resolve経由で行い、MatchKernelの刻みでの解決も別に確かめます。ball_contactの解決は対象外（未配線）です]
# }
extends "res://tests/set_piece_tests.gd"


# {
#   責務: [IdleStage: 選手・判断の段階として登録する、何もしない検査用の段階です]
#   フィールド: []
# }
class IdleStage:
	extends RefCounted

	# {
	#   責務: [update: 何もしません]
	#   処理: [1: 何もしない]
	#   引数: [_state: 試合状態; _dt: 固定秒; _rng: 試合乱数]
	#   戻り値: [void]
	# }
	func update(_state: MatchState, _dt: float, _rng: ObservedMatchRandom) -> void:
		pass


# {
#   責務: [_run: 得点の全ケースを照合して終了する]
#   処理: [1: 引数とfixtureを読込; 2: 各ケースを再生; 3: 核の刻みでの解決を確認; 4: 結果を出力]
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
		for item: Dictionary in (data["goal"] as Dictionary)["cases"] as Array:
			_replay_goal(data["input"] as Dictionary, item, index)
			index += 1
		_check_kernel(data["input"] as Dictionary)
	print("KADOCALCIO_GOAL_TESTS: %d assertions, %d failures; ball_contact resolver NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_observe_goal: 得点後の得点・案内・得点者・自信・位置を参照と同じ形で写します]
#   処理: [1: 得点と時計・案内; 2: 得点者の履歴; 3: ボールの位置・保持・最後の接触; 4: 全選手の位置・目標・自信]
#   引数: [state: 試合状態]
#   戻り値: [Dictionary: 比較用の値]
# }
func _observe_goal(state: MatchState) -> Dictionary:
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = {"pos": _xy(player.position), "target": _xy(player.target), "stamina": player.stamina, "confidence": player.confidence}
	var ball: BallState = state.ball
	return {"score": [state.home.score, state.away.score],
		"clock": [state.clock.game_time, state.clock.simulation_elapsed, state.clock.banner, state.clock.banner_timer],
		"goal_scorers": state.goal_scorers,
		"ball": {"pos": _xy(ball.position), "z": ball.position.z, "vel": _xy(ball.velocity),
			"owner": _identity(ball.owner), "last_touch": _identity(ball.last_touch)},
		"players": players}


# {
#   責務: [_replay_goal: 一つのケースを新しい状態で再生し、GOAL境界の解決後を参照と比べます]
#   処理: [1: 既存の_setupで配置し、乱数・交代待ち・自信・得点者の履歴を設定; 2: GOAL境界を置きBoundaryRestartSystem.resolveで解決; 3: 境界が空・再開準備なしを確認; 4: 観測・イベント・乱数の次値を比べる]
#   引数: [input: 正式試合入力（控え入り）; item: ケース; index: ケース番号]
#   戻り値: [void]
# }
func _replay_goal(input: Dictionary, item: Dictionary, index: int) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	var label: String = "goal/%d(%s)" % [index, item["scoring"]]
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	_setup(state, players, item)
	var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
	var event_base: int = state.events.after(0).size()
	for side: String in ["HOME", "AWAY"]:
		var team: TeamState = state.home if side == "HOME" else state.away
		var spec: Dictionary = (item["pending"] as Dictionary)[side] as Dictionary
		team.pending_tactic = spec["tactic"]
		var request: Variant = spec["substitution"]
		if request != null:
			team.pending_substitution = [players[(request as Dictionary)["out"] as String], _reserve_of(team, request as Dictionary)]
	for name: String in players:
		(players[name] as PlayerState).confidence = (item["confidence"] as Dictionary)[name] as float
	state.goal_scorers.clear()
	for entry: Array in item["prior"] as Array:
		state.goal_scorers.append([int(entry[0] as float), entry[1] as String])
	state.clock.banner_timer = 0.0
	state.clock.simulation_elapsed = 0.0
	state.ball_boundary = BallBoundaryEvent.new("GOAL", item["scoring"] as String, 0.0, 0.0)
	_same(BoundaryRestartSystem.can_resolve(state), true, label + "/can_resolve")
	_same(BoundaryRestartSystem.resolve(state, rng), true, label + "/resolved")
	_same(state.ball_boundary == null and not BoundaryRestartSystem.is_waiting(state), true, label + "/no_restart")
	var expected: Dictionary = item["expected"] as Dictionary
	_same(_observe_goal(state), expected["after"], label + "/after")
	var texts: Array = []
	for event: Dictionary in state.events.after(event_base):
		texts.append(event["text"])
	_same(texts, expected["events"], label + "/events")
	_same(rng.random(), expected["rng_next"], label + "/rng_next")


# {
#   責務: [_check_kernel: MatchKernelの刻みでもGOAL境界が解決され、再開の準備が始まらないことを確認します]
#   処理: [1: 核を作りGOAL境界を外から置く; 2: STEPが受理され、境界が空・得点が1・再開準備なし・案内がGOALであることを確認; 3: 未解決の種類（不明）は従来どおり拒否される]
#   引数: [input: 正式試合入力（控え入り）]
#   戻り値: [void]
# }
func _check_kernel(input: Dictionary) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	state.max_steps = 100000
	var idle: IdleStage = IdleStage.new()
	var ball: BallSimulationSystem = BallSimulationSystem.new()
	_same(kernel.register_system("players", idle.update) and kernel.register_system("decisions", idle.update) and kernel.register_system("ball", ball.update), true, "kernel/register")
	state.clock.banner_timer = 0.0
	state.ball_boundary = BallBoundaryEvent.new("GOAL", "AWAY", 0.0, 0.0)
	_same(kernel.apply({"kind": "STEP", "dt": 0.05}), true, "kernel/goal_step")
	_same([state.home.score, state.away.score], [0, 1], "kernel/score")
	_same(state.ball_boundary == null and not BoundaryRestartSystem.is_waiting(state), true, "kernel/no_restart")
	_same(state.clock.banner, "GOAL  " + (state.away.choice["short"] as String), "kernel/banner")
	_same(state.goal_scorers.size(), 1, "kernel/goal_scorers")
	state.ball_boundary = BallBoundaryEvent.new("UNKNOWN", "HOME", 0.0, 0.0)
	_same(kernel.apply({"kind": "STEP", "dt": 0.05}), false, "kernel/unknown_rejected")
