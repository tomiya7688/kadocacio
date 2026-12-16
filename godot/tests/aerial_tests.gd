# {
#   責務: [aerial_tests: 空中ジャンプの判断（AerialSystem.consider_aerial_jumps）とヘディングの打ち出し（header_ball）がPython実装と一致するかを実Godotで検査する]
#   補足: [観測の補助はset_piece_tests.gdから引き継ぎます。選手・ボール・チームの状態を設定して関数を直接呼び、操作ごとの全選手・ボール・請求通番・インターセプト待ち・集計・イベント・乱数の次値を比べます。接触ループ（update_loose_ballの接触部分）は対象外（未配線）です]
# }
extends "res://tests/set_piece_tests.gd"

const STAT_KEYS: Array[String] = [
	"TrapTechnique", "PassInterception", "GoalStopping", "JumpJudgment", "JumpSpeed", "JumpAccuracy", "JumpHeight",
	"HeadingJudgment", "HeadingAccuracy", "HeadingPower", "ShotAccuracy", "ShotPower", "ShootingTechnique", "Intelligence", "MistakeAvoidance",
]


# {
#   責務: [_run: 空中の全ケースを照合して終了する]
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
		for item: Dictionary in (data["aerial"] as Dictionary)["cases"] as Array:
			_replay_aerial(data["input"] as Dictionary, item, index)
			index += 1
	print("KADOCALCIO_AERIAL_TESTS: %d assertions, %d failures; ball_contact resolver NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_observe_aerial: 一操作後のボール・チーム・集計・全選手を参照と同じ形で写します]
#   処理: [1: ボールの位置・高さ・速度・保持・飛行情報; 2: 請求通番・インターセプト待ち・ヘディング集計・シュート数・判断待ち・スキル集計; 3: 全選手の位置・高さ・空中・ジャンプ・ヘディング・行動・技・スキル・スタミナ]
#   引数: [state: 試合状態]
#   戻り値: [Dictionary: 比較用の値]
# }
func _observe_aerial(state: MatchState) -> Dictionary:
	var ball: BallState = state.ball
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			var body: PlayerBodyState = player.body
			players[player.identity] = {"pos": _xy(player.position), "z": body.z, "vz": body.vertical_speed, "airborne": PlayerBodySystem.airborne(player),
				"jump_cooldown": body.jump_cooldown, "ascending": body.jump_ascending, "peak": body.jump_peak_height, "ascent_time": body.jump_ascent_time,
				"ascent_gravity": body.jump_ascent_gravity, "heading_motion": body.heading_motion, "heading_timer": body.heading_motion_timer,
				"heading_purpose": body.heading_purpose, "heading_direction": [body.heading_direction_x, body.heading_direction_y],
				"fall_after_landing": body.fall_after_landing, "last_header_type": body.last_header_type, "action": body.action_command,
				"action_timer": body.action_timer, "technique": body.technique_command, "technique_timer": body.technique_timer,
				"skill": body.skill_command, "skill_timer": body.skill_timer, "stamina": player.stamina, "command_target": _xy(body.command_target)}
	return {"ball": {"pos": _xy(ball.position), "z": ball.position.z, "vel": _xy(ball.velocity), "vz": ball.velocity.z,
			"owner": _identity(ball.owner), "intended": _identity(ball.intended), "last_touch": _identity(ball.last_touch),
			"catch_forbidden": ball.catch_forbidden, "keeper_response": ball.last_keeper_response, "curve_acceleration": ball.curve_acceleration,
			"curve_vector": _xy(ball.curve_vector), "knuckle": ball.knuckle_amplitude, "flight_type": ball.flight_type, "serial": ball.flight_serial,
			"shot_serial": ball.shot_serial, "pickup_lock": ball.pickup_lock, "deception": ball.shot_deception, "eye": ball.eye_contact_bonus},
		"claim": {"HOME": state.header_claim_serial["HOME"], "AWAY": state.header_claim_serial["AWAY"]},
		"intercept": {"HOME": state.header_intercept_cooldown["HOME"], "AWAY": state.header_intercept_cooldown["AWAY"]},
		"attempts": [state.header_attempts, state.header_attempt_counts],
		"shots": [state.home.shots, state.away.shots], "decision_timer": state.decision_timer,
		"skills": [state.skill_attempt_counts, state.skill_failure_counts, state.skill_activation_counts],
		"players": players}


# {
#   責務: [_setup_aerial: 選手・ボール・チームの状態をケースどおりに設定します]
#   処理: [1: 選手ごとに能力・疲労・退場・位置・高さ・ジャンプ待ち・所持スキル・ヘディング目的を設定; 2: スキル集計を初期化; 3: ボールの位置・高さ・速度・保持・接触・通番を設定; 4: 請求通番・インターセプト待ち・目的を設定]
#   引数: [state: 試合状態; players: 識別名から選手; item: ケース]
#   戻り値: [void]
# }
func _setup_aerial(state: MatchState, players: Dictionary, item: Dictionary) -> void:
	var held: PackedStringArray = PackedStringArray(item["held"] as Array)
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
		player.body.jump_cooldown = spec["jump_cooldown"] as float
		player.definition.skills = held
		player.body.skill_cooldowns.clear()
		player.body.skill_consider_cooldowns.clear()
		for skill: String in held:
			player.body.skill_cooldowns[skill] = 0.0
			player.body.skill_consider_cooldowns[skill] = 0.0
		player.body.heading_purpose = "IDLE"
	state.skill_attempt_counts.clear()
	state.skill_failure_counts.clear()
	state.skill_activation_counts.clear()
	state.decision_timer = 0.0
	var ball: BallState = state.ball
	var place: Array = item["ball"] as Array
	ball.position.set_values(place[0] as float, place[1] as float, item["ball_z"] as float)
	var velocity: Array = item["velocity"] as Array
	ball.velocity.set_values(velocity[0] as float, velocity[1] as float, item["vertical_speed"] as float)
	ball.flight_type = item["flight_type"] as String
	ball.flight_serial = int(item["flight_serial"] as float)
	ball.owner = null if item["owner"] == null else players[item["owner"] as String] as PlayerState
	ball.intended = null if item["intended"] == null else players[item["intended"] as String] as PlayerState
	ball.last_touch = null if item["last_touch"] == null else players[item["last_touch"] as String] as PlayerState
	for side: String in ["HOME", "AWAY"]:
		state.header_claim_serial[side] = int((item["claim"] as Dictionary)[side] as float)
		state.header_intercept_cooldown[side] = (item["cooldown"] as Dictionary)[side]
	if item["purpose"] != null:
		(players[item["header_player"] as String] as PlayerState).body.heading_purpose = item["purpose"] as String


# {
#   責務: [_replay_aerial: 一つのケースを新しい核から取り出した状態で再生し、操作ごとの観測を参照と比べます]
#   処理: [1: 試合を開始して配置を設定; 2: 空中ジャンプのケースはconsider_aerial_jumpsを2回呼び、ヘディング目的を持つ選手へheader_ballを呼ぶ; 3: ヘディングのケースは指定選手へ呼ぶ; 4: 操作ごとに比べ、イベントと乱数の次値も比べる]
#   引数: [input: 正式試合入力; item: ケース; index: ケース番号]
#   戻り値: [void]
# }
func _replay_aerial(input: Dictionary, item: Dictionary, index: int) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	var label: String = "aerial/%d(%s)" % [index, item["scenario"]]
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	_setup_aerial(state, players, item)
	var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
	var event_base: int = state.events.after(0).size()
	var steps: Array = (item["expected"] as Dictionary)["steps"] as Array
	var step_index: int = 0
	if item["kind"] == "AERIAL":
		for _call: int in 2:
			AerialSystem.consider_aerial_jumps(state, rng)
			_same(_observe_aerial(state), steps[step_index], label + "/step[%d]" % step_index)
			step_index += 1
		for name: String in players:
			var player: PlayerState = players[name] as PlayerState
			if player.body.heading_purpose != "IDLE":
				AerialSystem.header_ball(state, player, rng)
				_same(_observe_aerial(state), steps[step_index], label + "/step[%d]" % step_index)
				step_index += 1
	else:
		AerialSystem.header_ball(state, players[item["header_player"] as String] as PlayerState, rng)
		_same(_observe_aerial(state), steps[step_index], label + "/step[%d]" % step_index)
		step_index += 1
	_same(step_index, steps.size(), label + "/step_count")
	var texts: Array = []
	for event: Dictionary in state.events.after(event_base):
		texts.append(event["text"])
	_same(texts, (item["expected"] as Dictionary)["events"], label + "/events")
	_same(rng.random(), (item["expected"] as Dictionary)["rng_next"], label + "/rng_next")
