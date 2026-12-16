# {
#   責務: [keeper_save_tests: GKの読み位置の決定（prepare_keeper_read）と飛来球への反応（keeper_save）がPython実装と一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [keeper_saveの呼出し元（update内の判定）とコーナー局面の生成は対象外です。コーナー局面の反撃情報はfixtureの値を差し込みます]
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
#   責務: [_run: GK読み位置とセーブの全ケースを照合して終了する]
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
		for item: Dictionary in (data["keeper_save"] as Dictionary)["cases"] as Array:
			_replay(data["input"] as Dictionary, item)
	print("KADOCALCIO_KEEPER_SAVE_TESTS: %d assertions, %d failures; keeper_save caller (update) and corner phase creation NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_team_name: 回収優先チームを参照用の名前にします]
#   処理: [1: nullならNONE; 2: HOMEかAWAYを返す]
#   引数: [state: 試合状態; team: チームまたはnull]
#   戻り値: [String: NONE・HOME・AWAY]
# }
func _team_name(state: MatchState, team: TeamState) -> String:
	if team == null:
		return "NONE"
	return "HOME" if team == state.home else "AWAY"


# {
#   責務: [_identity: 選手を識別名へ変換し、いなければnullを返します]
#   処理: [1: nullならnull; 2: 識別名を返す]
#   引数: [player: 選手またはnull]
#   戻り値: [Variant: 識別名またはnull]
# }
func _identity(player: PlayerState) -> Variant:
	if player == null:
		return null
	return player.identity


# {
#   責務: [_snapshot: 実行後のボール・集計・各選手の状態・GKの読みと技・通知・乱数位置を参照と同じ形で写します]
#   処理: [1: ボールの全項目; 2: 集計と判断待ち; 3: キーパー・元保持者・受け手の状態; 4: 通知と乱数位置]
#   引数: [state: 試合状態; keeper: GK; attacker: 元保持者; baseline: 解放前までの通知の通し番号; rng: 乱数]
#   戻り値: [Dictionary: 比較用の値]
# }
func _snapshot(state: MatchState, keeper: PlayerState, attacker: PlayerState, baseline: int, rng: PythonRandomStream) -> Dictionary:
	var ball: BallState = state.ball
	var target: PlayerState = ball.intended
	var texts: Array = []
	for event: Dictionary in state.events.after(baseline):
		texts.append(event["text"])
	var result: Dictionary = {"position": ball.position.to_array(), "velocity": ball.velocity.to_array(),
		"control_offset": [ball.control_offset, ball.control_offset_y], "curve_vector": [ball.curve_vector.x, ball.curve_vector.y],
		"intended_destination": [ball.intended_destination.x, ball.intended_destination.y],
		"curve_acceleration": ball.curve_acceleration, "knuckle_amplitude": ball.knuckle_amplitude, "flight_type": ball.flight_type,
		"recovery_timer": ball.recovery_timer, "pickup_lock": ball.pickup_lock, "eye_contact_bonus": ball.eye_contact_bonus,
		"catch_forbidden": ball.catch_forbidden, "last_keeper_response": ball.last_keeper_response, "shot_deception": ball.shot_deception,
		"shot_outcome": ball.shot_outcome, "shot_miss_announced": ball.shot_miss_announced, "pass_outcome": ball.pass_outcome,
		"pass_brake": ball.pass_brake, "flight_serial": ball.flight_serial, "recovery_team": _team_name(state, ball.recovery_team),
		"owner": _identity(ball.owner), "last_touch": _identity(ball.last_touch), "intended": _identity(target),
		"decision_timer": state.decision_timer, "counts": state.keeper_response_counts.duplicate(), "counter": state.counterattack_timer.duplicate(),
		"keeper": {"confidence": keeper.confidence, "stamina": keeper.stamina, "action": keeper.body.action_command,
			"action_timer": keeper.body.action_timer, "action_target": [keeper.body.command_target.x, keeper.body.command_target.y],
			"technique": keeper.body.technique_command, "technique_timer": keeper.body.technique_timer, "skill": keeper.body.skill_command},
		"attacker": {"confidence": attacker.confidence, "stamina": attacker.stamina, "action": attacker.body.action_command,
			"action_timer": attacker.body.action_timer},
		"events": texts, "rng_next": rng.random(), "target_action": null}
	var body: PlayerBodyState = keeper.body
	result["read"] = {"y": body.keeper_read_y, "serial": body.keeper_read_shot_serial, "wrong": body.keeper_wrong_read,
		"super_timer": body.super_save_timer, "skill_command": body.skill_command, "skill_timer": body.skill_timer,
		"cooldowns": body.skill_cooldowns.duplicate(), "consider": body.skill_consider_cooldowns.duplicate(),
		"attempts": state.skill_attempt_counts.duplicate(), "failures": state.skill_failure_counts.duplicate(),
		"activations": state.skill_activation_counts.duplicate(), "jump_cooldown": body.jump_cooldown,
		"jump_ascending": body.jump_ascending, "jump_peak": body.jump_peak_height, "vertical_speed": body.vertical_speed}
	if target != null:
		result["target_action"] = [target.body.action_command, target.body.action_timer, target.body.command_target.x, target.body.command_target.y]
	return result


# {
#   責務: [_replay: 一つのケースを新しい核で再生し、戻り値と実行後の状態を参照と比べます]
#   処理: [1: 全選手を参照と同じ配置・基準の行動へ揃える; 2: キーパー・ボール・所持スキル・技の状態・コーナー局面を設定; 3: 種別ごとにprepare_keeper_readかkeeper_saveを実行; 4: 戻り値と状態を比べる]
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
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	var positions: Dictionary = item["positions"] as Dictionary
	for name: String in players:
		var player: PlayerState = players[name] as PlayerState
		var point: Array = positions[name] as Array
		player.position.set_values(point[0] as float, point[1] as float)
		player.velocity.set_values(0, 0)
		player.sent_off = false
		player.body.action_command = "HOLD_POSITION"
		player.body.technique_command = "IDLE"
		player.body.skill_command = "IDLE"
		player.body.action_timer = 0.0
		player.body.technique_timer = 0.0
		player.body.command_target.set_values(0, 0)
	var own: TeamState = state.home if item["side"] == "HOME" else state.away
	var other: TeamState = state.away if item["side"] == "HOME" else state.home
	var keeper: PlayerState = players[item["keeper_id"] as String] as PlayerState
	var stats: Dictionary = keeper.definition.normalized_stats
	stats["GoalStopping"] = item["goal_stopping"]
	stats["Intelligence"] = item["intelligence"]
	stats["JumpJudgment"] = item["jump_judgment"]
	stats["JumpAccuracy"] = item["jump_accuracy"]
	stats["MistakeAvoidance"] = item["mistake_avoidance"]
	keeper.skill = item["keeper_skill"] as float
	keeper.confidence = item["confidence"] as float
	keeper.stamina = (item["stamina_ratio"] as float) * keeper.stamina_max
	keeper.definition.skills = PackedStringArray(item["skills"] as Array)
	keeper.body.skill_cooldowns.clear()
	keeper.body.skill_consider_cooldowns.clear()
	for skill: String in keeper.definition.skills:
		keeper.body.skill_cooldowns[skill] = item["cooldown"]
		keeper.body.skill_consider_cooldowns[skill] = item["consider"]
	keeper.body.skill_command = "SKILL_SAVING_AURA" if (item["busy"] as bool) else "IDLE"
	keeper.body.super_save_timer = item["super_timer"] as float
	keeper.body.keeper_read_y = item["read_y"] as float
	keeper.body.keeper_read_shot_serial = int(item["read_serial"] as float)
	keeper.body.z = item["keeper_z"] as float
	var attacker: PlayerState = other.players[1]
	var ball: BallState = state.ball
	var ball_point: Array = item["ball"] as Array
	ball.position.set_values(ball_point[0] as float, ball_point[1] as float)
	var keeper_point: Array = positions["KEEPER"] as Array
	var attacker_point: Array = positions["ATTACKER"] as Array
	keeper.position.set_values(keeper_point[0] as float, keeper_point[1] as float)
	attacker.position.set_values(attacker_point[0] as float, attacker_point[1] as float)
	ball.owner = null
	var touches: Dictionary = {"none": null, "keeper": keeper, "mate": own.players[2], "opponent": attacker}
	ball.last_touch = touches[item["last_touch"]] as PlayerState
	var intended: Dictionary = {"none": null, "keeper": keeper, "mate": own.players[3]}
	ball.intended = intended[item["intended"]] as PlayerState
	var velocity: Array = item["velocity"] as Array
	ball.velocity.set_values(velocity[0] as float, velocity[1] as float, 0.0)
	ball.position.z = item["z"] as float
	ball.flight_type = item["flight_type"] as String
	ball.catch_forbidden = item["catch_forbidden"] as bool
	ball.shot_deception = item["deception"] as float
	ball.shot_outcome = item["shot_outcome"] as String
	ball.shot_serial = int(item["shot_serial"] as float)
	state.decision_timer = 0.0
	state.skill_attempt_counts = {}
	state.skill_failure_counts = {}
	state.skill_activation_counts = {}
	var mates: Array[PlayerState] = []
	for player: PlayerState in own.players:
		if player != keeper and mates.size() < int(item["corner_mates"] as float):
			mates.append(player)
	var corner: Dictionary = {"players": mates, "timer": item["corner"] as float, "side": (own if (item["corner"] as float) > 0.0 else other).side}
	var baseline: int = state.events.after(0).size()
	var rng: PythonRandomStream = PythonRandomStream.new(str(int(item["seed"] as float)))
	var kind: String = item["kind"] as String
	var label: String = "keeper_save/%s/%d" % [kind, int(item["seed"] as float)]
	if kind == "read":
		KeeperSaveSystem.prepare_keeper_read(state, keeper, rng)
	else:
		_same(KeeperSaveSystem.keeper_save(state, rng, corner), item["returned"], label + "/returned")
	_same(_snapshot(state, keeper, attacker, baseline, rng), item["expected"], label)
