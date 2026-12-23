# {
#   責務: [boundary_restart_tests: 境界イベントからの再開開始と再開準備中の毎刻みの更新が、MatchKernel._step経由でPython実装と一致するかを実Godotで検査する]
#   フィールド: []
#   補足: [配置・能力の設定などはset_piece_tests.gdの関数を引き継いで使います。選手と判断の段階は何もしない検査用の段階、ボールの段階は実際のBallSimulationSystemです。得点（GOAL）とball_contactの解決は対象外（未配線）です]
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
#   責務: [_run: 境界からの再開の全ケースを照合して終了する]
#   処理: [1: 引数とfixtureを読込; 2: 各ケースを再生; 3: 得点の境界が従来どおり止まることを確認; 4: 結果を出力]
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
		for item: Dictionary in (data["boundary_restart"] as Dictionary)["cases"] as Array:
			_replay_boundary(data["input"] as Dictionary, item, index)
			index += 1
		_check_unresolved(data["input"] as Dictionary)
		_check_independent_venues(data["input"] as Dictionary)
	print("KADOCALCIO_BOUNDARY_RESTART_TESTS: %d assertions, %d failures; ball_contact resolver NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_observe_boundary: 一刻み後の時計・再開状態・ボール・予約キック・選手を参照と同じ形で写します]
#   処理: [1: 時計と案内; 2: スローインとセットプレーの担当、有効な方の位置・接近位置・経過・準備秒; 3: 再開回数・目標位置・判断待ち・予約キック・コーナー局面・レフェリー・スキル集計; 4: ボールと全選手]
#   引数: [state: 試合状態]
#   戻り値: [Dictionary: 比較用の値]
# }
func _observe_boundary(state: MatchState) -> Dictionary:
	var throw_in: Dictionary = {"team": null, "thrower": null}
	var detail: Variant = null
	if not state.throw_in.is_empty():
		var source: Dictionary = state.throw_in
		throw_in = {"team": _side_name(state, source["team"] as TeamState), "thrower": _identity(source["thrower"] as PlayerState)}
		detail = [_xy(source["spot"] as SimulationCoordinate), _xy(source["approach"] as SimulationCoordinate), source["elapsed"], source["stoppage_timer"]]
	var restart: Dictionary = {"type": state.restart.get("type", ""), "team": _side_name(state, state.restart.get("team") as TeamState),
		"taker": _identity(state.restart.get("taker") as PlayerState)}
	if detail == null and not (restart["type"] as String).is_empty():
		detail = [_xy(state.restart["spot"] as SimulationCoordinate), _xy(state.restart["approach"] as SimulationCoordinate),
			state.restart["elapsed"], state.restart["stoppage_timer"]]
	var targets: Dictionary = {}
	for key: String in state.set_piece_targets:
		targets[key] = _xy(state.set_piece_targets[key] as SimulationCoordinate)
	var pending: Variant = null
	if not state.pending_kick.is_empty():
		var kick: Dictionary = state.pending_kick
		pending = [kick["player"], kick["command"], kick["target_player"], kick["set_piece_skill"], kick["target_point"]]
	var ball: BallState = state.ball
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = {"pos": _xy(player.position), "target": _xy(player.target), "action": player.body.action_command,
				"movement": player.body.movement_command, "stamina": player.stamina, "velocity": _xy(player.velocity),
				"command_target": _xy(player.body.command_target), "action_timer": player.body.action_timer,
				"skill": player.body.skill_command, "skill_timer": player.body.skill_timer, "confidence": player.confidence}
	return {"clock": [state.clock.game_time, state.clock.simulation_elapsed, state.clock.banner, state.clock.banner_timer],
		"throw_in": throw_in, "restart": restart, "detail": detail, "counts": state.restart_counts, "decision_timer": state.decision_timer,
		"targets": targets, "pending": pending, "corner_timer": state.corner.get("phase_timer", 0.0),
		"referee": [state.referee_position.x, state.referee_position.y, state.referee_timer, state.referee_active],
		"skills": [state.skill_attempt_counts, state.skill_failure_counts, state.skill_activation_counts],
		"ball": {"pos": _xy(ball.position), "z": ball.position.z, "vel": _xy(ball.velocity), "vz": ball.velocity.z,
			"owner": _identity(ball.owner), "intended": _identity(ball.intended), "last_touch": _identity(ball.last_touch),
			"catch_forbidden": ball.catch_forbidden, "keeper_response": ball.last_keeper_response, "shot_outcome": ball.shot_outcome,
			"curve_acceleration": ball.curve_acceleration, "curve_vector": _xy(ball.curve_vector), "knuckle": ball.knuckle_amplitude,
			"flight_type": ball.flight_type, "serial": ball.flight_serial, "pickup_lock": ball.pickup_lock},
		"players": players}


# {
#   責務: [_kernel: 開始済みで、何もしない選手・判断の段階と実ボール段階を登録した核を作ります]
#   処理: [1: 入力から核を作り開始; 2: 三段階を登録]
#   引数: [input: 正式試合入力（控え入り）]
#   戻り値: [MatchKernel: 失敗時はnull（失敗数へ記録済み）]
# }
func _kernel(input: Dictionary) -> MatchKernel:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return null
	# 入力の更新上限は短いため、再開準備の全刻みを進められるよう広げる。
	kernel._state.max_steps = 100000
	var idle: IdleStage = IdleStage.new()
	var ball: BallSimulationSystem = BallSimulationSystem.new()
	_assertions += 1
	if not (kernel.register_system("players", idle.update) and kernel.register_system("decisions", idle.update) and kernel.register_system("ball", ball.update)):
		_failures += 1
		return null
	return kernel


# {
#   責務: [_replay_boundary: 一つのケースを新しい核で再生し、境界の刻みと再開準備中の全刻みの観測を参照と比べます]
#   処理: [1: 既存の_setupで配置し、能力・所持スキル・交代待ち・乱数を設定; 2: 案内と演算経過を0にしボールへ外向きの速度を与える; 3: 核のSTEPを参照と同じ回数だけ実行し、刻みごとに比べる; 4: イベント・乱数の次値を比べる]
#   引数: [input: 正式試合入力（控え入り）; item: ケース; index: ケース番号]
#   戻り値: [void]
# }
func _replay_boundary(input: Dictionary, item: Dictionary, index: int) -> void:
	var kernel: MatchKernel = _kernel(input)
	if kernel == null:
		return
	var state: MatchState = kernel._state
	var label: String = "boundary_restart/%d(%s)" % [index, item["exit"]]
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	_setup(state, players, item)
	var held: PackedStringArray = PackedStringArray(item["held"] as Array)
	for name: String in players:
		var player: PlayerState = players[name] as PlayerState
		var stats: Dictionary = player.definition.normalized_stats
		var spec: Dictionary = (item["stats"] as Dictionary)[name] as Dictionary
		stats["ThrowInSkill"] = spec["throw_in"]
		stats["PassPower"] = spec["pass_power"]
		stats["Intelligence"] = spec["intelligence"]
		stats["GoalKickSkill"] = spec["goal_kick"]
		stats["CornerKickSkill"] = spec["corner_kick"]
		stats["ShotAccuracy"] = spec["shot_accuracy"]
		stats["ShootingTechnique"] = spec["shooting_technique"]
		player.definition.skills = held
		player.body.skill_cooldowns.clear()
		player.body.skill_consider_cooldowns.clear()
		for skill: String in held:
			player.body.skill_cooldowns[skill] = 0.0
			player.body.skill_consider_cooldowns[skill] = 0.0
	state.skill_attempt_counts.clear()
	state.skill_failure_counts.clear()
	state.skill_activation_counts.clear()
	kernel.rng = ObservedMatchRandom.new(str(int(item["seed"] as float)))
	var event_base: int = state.events.after(0).size()
	for side: String in ["HOME", "AWAY"]:
		var team: TeamState = state.home if side == "HOME" else state.away
		var spec: Dictionary = (item["pending"] as Dictionary)[side] as Dictionary
		team.pending_tactic = spec["tactic"]
		var request: Variant = spec["substitution"]
		if request != null:
			team.pending_substitution = [players[(request as Dictionary)["out"] as String], _reserve_of(team, request as Dictionary)]
	state.clock.banner_timer = 0.0
	state.clock.simulation_elapsed = 0.0
	var velocity: Array = item["velocity"] as Array
	state.ball.velocity.set_values(velocity[0] as float, velocity[1] as float, 0.0)
	state.ball.position.z = 0.0
	var expected: Dictionary = item["expected"] as Dictionary
	var steps: Array = expected["steps"] as Array
	for step_index: int in steps.size():
		_assertions += 1
		if not kernel.apply({"kind": "STEP", "dt": 0.05}):
			_failures += 1
			push_error("%s/step[%d]: %s" % [label, step_index, kernel.error])
			return
		_same(_observe_boundary(state), steps[step_index], label + "/step[%d]" % step_index)
	# 参照が準備中を抜けた刻みで止まった場合は、核も同じく準備中でないことを確かめる。
	_same(BoundaryRestartSystem.is_waiting(state), not ((steps[-1] as Dictionary)["detail"] == null), label + "/waiting")
	var texts: Array = []
	for event: Dictionary in state.events.after(event_base):
		texts.append(event["text"])
	_same(texts, expected["events"], label + "/events")
	_same(kernel.rng.random(), expected["rng_next"], label + "/rng_next")


# {
#   責務: [_check_unresolved: 未解決の接触は、従来どおり核が停止することを確認します（得点はgoal_tests.gdで検査）]
#   処理: [1: 接触候補を置くとSTEPが拒否される; 2: 外から置かれた境界の変換を確認する; 3: 変換できる境界を外から置くと次のSTEPの最初に再開へ変換される]
#   引数: [input: 正式試合入力（控え入り）]
#   戻り値: [void]
# }
func _check_unresolved(input: Dictionary) -> void:
	var kernel: MatchKernel = _kernel(input)
	if kernel == null:
		return
	var state: MatchState = kernel._state
	state.clock.banner_timer = 0.0
	state.ball_contact = BallContactCandidate.new()
	_same(kernel.apply({"kind": "STEP", "dt": 0.05}), false, "unresolved/contact_rejected")
	state.ball_contact = null
	var field: Dictionary = SetPieceSystem._field()
	state.ball.owner = null
	state.ball.position.set_values((field["left"] as float) + 300.0, (field["top"] as float) - 2.0)
	state.ball_boundary = BallBoundaryEvent.new("THROW_IN", "HOME", (field["left"] as float) + 300.0, field["top"] as float)
	var game_time: float = state.clock.game_time
	_same(kernel.apply({"kind": "STEP", "dt": 0.05}), true, "unresolved/external_throw_in_step")
	_same(state.ball_boundary == null and not state.throw_in.is_empty(), true, "unresolved/external_throw_in_started")
	_same(state.clock.game_time, game_time, "unresolved/external_throw_in_clock_stopped")


# {
#   責務: [_check_independent_venues: 再開準備中の試合の時計だけが止まり、別会場の時計は進むことを確認します（一括停止しないことの検査）]
#   処理: [1: 同じ入力から二つの核を作る; 2: 会場Aだけにスローインの境界を外から置く; 3: 両方のSTEPを交互に同じ回数実行する; 4: 会場Aは準備中でgame_timeが止まり演算経過は進むことを、会場Bは準備中でなくgame_timeが進むことを確認する]
#   引数: [input: 正式試合入力（控え入り）]
#   戻り値: [void]
# }
func _check_independent_venues(input: Dictionary) -> void:
	var venue_a: MatchKernel = _kernel(input)
	if venue_a == null:
		return
	var venue_b: MatchKernel = _kernel(input)
	if venue_b == null:
		return
	var state_a: MatchState = venue_a._state
	var state_b: MatchState = venue_b._state
	state_a.clock.banner_timer = 0.0
	state_b.clock.banner_timer = 0.0
	# 会場Aだけにスローインの境界を外から置き、再開準備へ入れます。
	var field: Dictionary = SetPieceSystem._field()
	state_a.ball.owner = null
	state_a.ball.position.set_values((field["left"] as float) + 300.0, (field["top"] as float) - 2.0)
	state_a.ball_boundary = BallBoundaryEvent.new("THROW_IN", "HOME", (field["left"] as float) + 300.0, field["top"] as float)
	var game_time_a: float = state_a.clock.game_time
	var elapsed_a: float = state_a.clock.simulation_elapsed
	var game_time_b: float = state_b.clock.game_time
	# 両会場へSTEPを交互に同じ回数だけ適用します。
	for _step_index: int in 5:
		_same(venue_a.apply({"kind": "STEP", "dt": 0.05}), true, "venues/a_step[%d]" % _step_index)
		_same(venue_b.apply({"kind": "STEP", "dt": 0.05}), true, "venues/b_step[%d]" % _step_index)
	_same(BoundaryRestartSystem.is_waiting(state_a), true, "venues/a_waiting")
	_same(state_a.clock.game_time, game_time_a, "venues/a_clock_stopped")
	_same(state_a.clock.simulation_elapsed > elapsed_a, true, "venues/a_simulation_continues")
	_same(BoundaryRestartSystem.is_waiting(state_b), false, "venues/b_not_waiting")
	_same(state_b.clock.game_time > game_time_b, true, "venues/b_clock_advances")
