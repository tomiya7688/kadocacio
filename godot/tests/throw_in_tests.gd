# {
#   責務: [throw_in_tests: スローインの開始と実行（start_throw_in・update_throw_in）がPython実装と一致するかを実Godotで検査する]
#   補足: [配置・能力の設定などはset_piece_tests.gdの関数を引き継いで使います。境界イベントからの呼び出しの配線は対象外（未配線）です]
# }
extends "res://tests/set_piece_tests.gd"


# {
#   責務: [_run: スローインの全ケースを照合して終了する]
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
		for item: Dictionary in (data["throw_in"] as Dictionary)["cases"] as Array:
			_replay_throw_in(data["input"] as Dictionary, item, index)
			index += 1
	print("KADOCALCIO_THROW_IN_TESTS: %d assertions, %d failures; boundary-event wiring NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_observe_throw_in: スローインの状態を参照と同じ形で写します]
#   処理: [1: 投げ状態は有効な間だけ位置・接近位置・経過・準備秒を集める; 2: 目標位置・ボール・判断待ち・再開回数・全選手を集める]
#   引数: [state: 試合状態]
#   戻り値: [Dictionary: 比較用の値]
# }
func _observe_throw_in(state: MatchState) -> Dictionary:
	var throw_in: Dictionary = {"team": null, "thrower": null}
	if not state.throw_in.is_empty():
		var source: Dictionary = state.throw_in
		throw_in = {"team": _side_name(state, source["team"] as TeamState), "thrower": _identity(source["thrower"] as PlayerState),
			"spot": _xy(source["spot"] as SimulationCoordinate), "approach": _xy(source["approach"] as SimulationCoordinate),
			"elapsed": source["elapsed"], "stoppage_timer": source["stoppage_timer"]}
	var targets: Dictionary = {}
	for key: String in state.set_piece_targets:
		targets[key] = _xy(state.set_piece_targets[key] as SimulationCoordinate)
	var ball: BallState = state.ball
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = {"pos": _xy(player.position), "target": _xy(player.target), "action": player.body.action_command,
				"movement": player.body.movement_command, "stamina": player.stamina, "velocity": _xy(player.velocity),
				"command_target": _xy(player.body.command_target), "action_timer": player.body.action_timer}
	return {"throw_in": throw_in, "decision_timer": state.decision_timer, "counts": state.restart_counts, "targets": targets,
		"ball": {"pos": _xy(ball.position), "z": ball.position.z, "vel": _xy(ball.velocity), "vz": ball.velocity.z,
			"owner": _identity(ball.owner), "intended": _identity(ball.intended), "last_touch": _identity(ball.last_touch),
			"catch_forbidden": ball.catch_forbidden, "keeper_response": ball.last_keeper_response, "curve_acceleration": ball.curve_acceleration,
			"curve_vector": _xy(ball.curve_vector), "knuckle": ball.knuckle_amplitude, "flight_type": ball.flight_type,
			"serial": ball.flight_serial, "pickup_lock": ball.pickup_lock},
		"players": players}


# {
#   責務: [_replay_throw_in: 一つのケースを新しい核で再生し、開始直後と刻みごとの観測を参照と比べます]
#   処理: [1: 既存の_setupで配置し、投げ・パス・知性の能力を上書き; 2: 交代待ちを書きstart_throw_inを実行し開始直後を比べる; 3: 全員の到着・投げ手のずれ・味方の配置を設定; 4: 刻みごとにupdate_throw_inを呼び観測を比べる; 5: イベント・乱数の次値を比べる]
#   引数: [input: 正式試合入力（控え入り）; item: ケース; index: ケース番号]
#   戻り値: [void]
# }
func _replay_throw_in(input: Dictionary, item: Dictionary, index: int) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	var label: String = "throw_in/%d" % index
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	_setup(state, players, item)
	for name: String in players:
		var stats: Dictionary = (players[name] as PlayerState).definition.normalized_stats
		var spec: Dictionary = (item["stats"] as Dictionary)[name] as Dictionary
		stats["ThrowInSkill"] = spec["throw_in"]
		stats["PassPower"] = spec["pass_power"]
		stats["Intelligence"] = spec["intelligence"]
	var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
	var event_base: int = state.events.after(0).size()
	if item["apply_pending"] as bool:
		for side: String in ["HOME", "AWAY"]:
			var team: TeamState = state.home if side == "HOME" else state.away
			var spec: Dictionary = (item["pending"] as Dictionary)[side] as Dictionary
			team.pending_tactic = spec["tactic"]
			var request: Variant = spec["substitution"]
			if request != null:
				team.pending_substitution = [players[(request as Dictionary)["out"] as String], _reserve_of(team, request as Dictionary)]
	ThrowInSystem.start_throw_in(state, rng)
	var expected: Dictionary = item["expected"] as Dictionary
	var start: Dictionary = (expected["start"] as Dictionary)
	_same(_observe_throw_in(state), start["observed"], label + "/start")
	_same(_roster(state), start["roster"], label + "/roster")
	var texts: Array = []
	for event: Dictionary in state.events.after(event_base):
		texts.append(event["text"])
	_same(texts, start["events"], label + "/start_events")
	var thrower: PlayerState = state.throw_in["thrower"] as PlayerState
	# 交代で名簿が入れ替わるため、開始後の名簿から選手を引き直す。
	players.clear()
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	if item["settled"] as bool:
		for key: String in state.set_piece_targets:
			var target: SimulationCoordinate = state.set_piece_targets[key] as SimulationCoordinate
			(players[key] as PlayerState).position.set_values(target.x, target.y)
	var approach: SimulationCoordinate = state.throw_in["approach"] as SimulationCoordinate
	thrower.position.set_values(approach.x + (item["offset"] as float), approach.y)
	_arrange_mates(state, thrower, item)
	var dts: Array = item["dts"] as Array
	var steps: Array = expected["steps"] as Array
	for step_index: int in dts.size():
		ThrowInSystem.update_throw_in(state, dts[step_index] as float, rng)
		_same(_observe_throw_in(state), steps[step_index], label + "/step[%d]" % step_index)
	texts = []
	for event: Dictionary in state.events.after(event_base):
		texts.append(event["text"])
	_same(texts, expected["events"], label + "/events")
	_same(rng.random(), expected["rng_next"], label + "/rng_next")


# {
#   責務: [_arrange_mates: 投げ手の味方を投げ手の周りへ並べ替えます（参照のarrange_matesと同じ）]
#   処理: [1: そのままなら何もしない; 2: モードごとの大きさで投げ手からのずれを置き、遠方は場の反対側へ900ずらす; 3: 場内へ丸める]
#   引数: [state: 試合状態; thrower: 投げ手; item: ケース]
#   戻り値: [void]
# }
func _arrange_mates(state: MatchState, thrower: PlayerState, item: Dictionary) -> void:
	var mode: String = item["mate_mode"] as String
	if mode == "keep":
		return
	var field: Dictionary = SetPieceSystem._field()
	var scale: float = {"ring": 450.0, "near": 120.0, "far": 80.0}[mode] as float
	var far: float = 0.0
	if mode == "far":
		far = 900.0 if thrower.position.x < ((field["left"] as float) + (field["right"] as float)) / 2.0 else -900.0
	var team: TeamState = PassDecisionSystem.team_of(state, thrower)
	for player: PlayerState in team.players:
		if player != thrower:
			var offsets: Array = (item["mate_offsets"] as Dictionary)[player.identity] as Array
			player.position.set_values(
				minf(maxf(thrower.position.x + (offsets[0] as float) * scale + far, (field["left"] as float) + 6.0), (field["right"] as float) - 6.0),
				minf(maxf(thrower.position.y + (offsets[1] as float) * scale, (field["top"] as float) + 6.0), (field["bottom"] as float) - 6.0))
