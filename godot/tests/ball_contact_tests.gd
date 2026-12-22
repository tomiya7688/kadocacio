# {
#   責務: [ball_contact_tests: ルーズボールの接触解決（BallContactQuery→BallContactSystem.resolve_touch）がPython実装のupdate_loose_ballの接触ループと一致するかを実Godotで検査する]
#   補足: [観測の補助はset_piece_tests.gdから引き継ぎます。選手・ボール・チーム・コーナー局面を設定して接触を一度解決し、ボール・全選手・集計・判断待ち・イベント・乱数の次値を比べます。Python側はkeeper_saveを外して接触ループだけを時間0で動かします。BallSimulationSystemへの接続も検査します]
# }
extends "res://tests/set_piece_tests.gd"

const STAT_KEYS: Array[String] = [
	"TrapTechnique", "PassInterception", "GoalStopping", "JumpJudgment", "JumpSpeed", "JumpAccuracy", "JumpHeight",
	"HeadingJudgment", "HeadingAccuracy", "HeadingPower", "ShotAccuracy", "ShotPower", "ShootingTechnique", "Intelligence", "MistakeAvoidance",
	"PassingTechnique", "PassPower", "PassAccuracy",
]


# {
#   責務: [_run: 接触の全ケースを照合して終了する]
#   処理: [1: 引数とfixtureを読込; 2: 各ケースを再生; 3: 接続を検査; 4: 結果を出力]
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
		for item: Dictionary in (data["ball_contact"] as Dictionary)["cases"] as Array:
			_replay_contact(data["input"] as Dictionary, item, index)
			index += 1
		_check_connection(data["input"] as Dictionary)
	print("KADOCALCIO_BALL_CONTACT_TESTS: %d assertions, %d failures; try_tackles, slide kicks, dribble and carry NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_check_connection: 接触の解決器がBallSimulationSystemへ接続でき、接続後は未解決の接触が残らないことを検査します]
#   処理: [1: 接続を要求; 2: 候補のない試合状態で更新して接触が残らないことを確認]
#   引数: [input: 正式試合入力]
#   戻り値: [void]
# }
func _check_connection(input: Dictionary) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var simulation: BallSimulationSystem = BallSimulationSystem.new()
	var resolver: BallContactSystem = BallContactSystem.new()
	_same(resolver.connect_to(simulation), true, "connect")
	var state: MatchState = kernel._state
	state.ball.position.set_values(5.0, 5.0, 0.0)
	state.ball.velocity.set_values(0.0, 0.0, 0.0)
	simulation.update(state, 0.0, ObservedMatchRandom.new("1"))
	_same(state.ball_contact == null, true, "connect/no_pending_contact")


# {
#   責務: [_observe_contact: 一操作後のボール・チーム・集計・全選手を参照と同じ形で写します]
#   処理: [1: ボールの位置・速度・保持・飛行情報・回収側; 2: 判断待ち・シュート数・各集計・カウンター待ち・スキル集計; 3: 全選手の位置・高さ・自信・スタミナ・行動・技・スキル・待ち時間・連携・ヘディング・目標]
#   引数: [state: 試合状態]
#   戻り値: [Dictionary: 比較用の値]
# }
func _observe_contact(state: MatchState) -> Dictionary:
	var ball: BallState = state.ball
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			var body: PlayerBodyState = player.body
			players[player.identity] = {"pos": _xy(player.position), "z": body.z, "confidence": player.confidence, "stamina": player.stamina,
				"action": body.action_command, "action_timer": body.action_timer, "command_target": _xy(body.command_target), "target": _xy(player.target),
				"technique": body.technique_command, "technique_timer": body.technique_timer, "skill": body.skill_command, "skill_timer": body.skill_timer,
				"one_trap": body.one_trap_shot_timer, "trap_style": body.last_trap_style, "heading_purpose": body.heading_purpose,
				"heading_motion": body.heading_motion, "heading_timer": body.heading_motion_timer,
				"heading_direction": [body.heading_direction_x, body.heading_direction_y], "last_header_type": body.last_header_type,
				"fall_after_landing": body.fall_after_landing, "combination": [body.combination_timer, body.combination_quality],
				"cooldowns": body.skill_cooldowns, "consider": body.skill_consider_cooldowns,
				"last_pass_type": body.last_pass_type, "last_shot_type": body.last_shot_type,
				"jump": [body.jump_cooldown, body.jump_ascending, body.jump_peak_height, body.vertical_speed]}
	return {"ball": {"pos": _xy(ball.position), "z": ball.position.z, "vel": _xy(ball.velocity), "vz": ball.velocity.z,
			"control": [ball.control_offset, ball.control_offset_y], "destination": _xy(ball.intended_destination),
			"owner": _identity(ball.owner), "intended": _identity(ball.intended), "last_touch": _identity(ball.last_touch),
			"catch_forbidden": ball.catch_forbidden, "keeper_response": ball.last_keeper_response, "curve_acceleration": ball.curve_acceleration,
			"curve_vector": _xy(ball.curve_vector), "knuckle": ball.knuckle_amplitude, "flight_type": ball.flight_type, "serial": ball.flight_serial,
			"shot_serial": ball.shot_serial, "shot_outcome": ball.shot_outcome, "shot_miss": ball.shot_miss_announced,
			"pass_outcome": ball.pass_outcome, "pass_brake": ball.pass_brake, "pickup_lock": ball.pickup_lock, "deception": ball.shot_deception,
			"eye": ball.eye_contact_bonus, "recovery_team": _side_name(state, ball.recovery_team), "recovery_timer": ball.recovery_timer},
		"decision_timer": state.decision_timer, "shots": [state.home.shots, state.away.shots],
		"pass_counts": state.pass_outcome_counts, "shot_counts": state.shot_outcome_counts, "keeper_counts": state.keeper_response_counts,
		"counter": {"HOME": state.counterattack_timer["HOME"], "AWAY": state.counterattack_timer["AWAY"]},
		"skills": [state.skill_attempt_counts, state.skill_failure_counts, state.skill_activation_counts],
		"players": players}


# {
#   責務: [_setup_contact: 選手・ボール・チーム・コーナー局面をケースどおりに設定します]
#   処理: [1: 選手ごとに能力・疲労・退場・位置・高さ・自信・所持スキル・実行中の技・ヘディング目的を設定; 2: 集計と判断待ちを初期化; 3: ボールの位置・高さ・速度・履歴・再取得待ち・回収側を設定; 4: コーナー局面を設定]
#   引数: [state: 試合状態; players: 識別名から選手; item: ケース]
#   戻り値: [void]
# }
func _setup_contact(state: MatchState, players: Dictionary, item: Dictionary) -> void:
	for name: String in players:
		var player: PlayerState = players[name] as PlayerState
		var spec: Dictionary = (item["players"] as Dictionary)[name] as Dictionary
		var stats: Dictionary = player.definition.normalized_stats
		for key: String in STAT_KEYS:
			stats[key] = (spec["stats"] as Dictionary)[key]
		player.stamina = (spec["stamina_ratio"] as float) * player.stamina_max
		player.sent_off = spec["sent_off"] as bool
		var point: Array = spec["pos"] as Array
		player.position.set_values(point[0] as float, point[1] as float)
		player.body.z = spec["z"] as float
		player.confidence = spec["confidence"] as float
		var held: PackedStringArray = PackedStringArray(spec["held"] as Array)
		player.definition.skills = held
		player.body.skill_cooldowns.clear()
		player.body.skill_consider_cooldowns.clear()
		for skill: String in held:
			player.body.skill_cooldowns[skill] = spec["cooldown"]
			player.body.skill_consider_cooldowns[skill] = spec["consider"]
		player.body.technique_command = spec["technique"] as String
		player.body.heading_purpose = spec["purpose"] as String
		player.body.skill_command = spec["skill_command"] as String
	state.skill_attempt_counts.clear()
	state.skill_failure_counts.clear()
	state.skill_activation_counts.clear()
	state.decision_timer = 0.0
	var ball: BallState = state.ball
	var place: Array = item["ball"] as Array
	ball.position.set_values(place[0] as float, place[1] as float, item["z"] as float)
	var velocity: Array = item["velocity"] as Array
	ball.velocity.set_values(velocity[0] as float, velocity[1] as float, item["vertical_speed"] as float)
	ball.flight_type = item["flight_type"] as String
	ball.pickup_lock = item["pickup_lock"] as float
	ball.eye_contact_bonus = item["eye"] as float
	ball.catch_forbidden = item["catch_forbidden"] as bool
	ball.shot_deception = item["deception"] as float
	ball.owner = null
	ball.intended = null if item["intended"] == null else players[item["intended"] as String] as PlayerState
	ball.last_touch = null if item["last_touch"] == null else players[item["last_touch"] as String] as PlayerState
	ball.recovery_team = null if item["recovery"] == null else (state.home if item["recovery"] == "HOME" else state.away)
	ball.recovery_timer = item["recovery_timer"] as float
	var own: TeamState = state.home if item["side"] == "HOME" else state.away
	var other: TeamState = state.away if item["side"] == "HOME" else state.home
	var corner: Dictionary = item["corner"] as Dictionary
	var keeper: PlayerState = ShotReleaseSystem.keeper_of(own)
	var mates: Array[PlayerState] = []
	for player: PlayerState in own.players:
		if player != keeper and mates.size() < int(corner["mates"] as float):
			mates.append(player)
	state.corner = {"attacking": null, "defending": own if (corner["timer"] as float) > 0.0 else other, "attackers": [] as Array[PlayerState],
		"defenders": [] as Array[PlayerState], "counter_players": mates, "phase_timer": corner["timer"]}


# {
#   責務: [_replay_contact: 一つのケースを新しい核から取り出した状態で再生し、観測を参照と比べます]
#   処理: [1: 試合を開始して配置を設定; 2: BallContactQueryの候補を順に解決し、解決した（Pythonのreturn）時点で止める; 3: 観測・イベント・乱数の次値を比べる]
#   引数: [input: 正式試合入力; item: ケース; index: ケース番号]
#   戻り値: [void]
# }
func _replay_contact(input: Dictionary, item: Dictionary, index: int) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	var label: String = "ball_contact/%d(%s)" % [index, item["scenario"]]
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	_setup_contact(state, players, item)
	var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
	var event_base: int = state.events.after(0).size()
	for candidate: BallContactCandidate in BallContactQuery.touches(state):
		if BallContactSystem.resolve_touch(state, candidate, rng):
			break
	var expected: Dictionary = (item["expected"] as Dictionary).duplicate()
	var texts: Array = []
	for event: Dictionary in state.events.after(event_base):
		texts.append(event["text"])
	_same(texts, expected["events"], label + "/events")
	_same(rng.random(), expected["rng_next"], label + "/rng_next")
	for key: String in ["events", "rng_next", "outcome"]:
		expected.erase(key)
	_same(_observe_contact(state), expected, label)
