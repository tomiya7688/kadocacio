# {
#   責務: [pending_kick_apply_tests: 予約キックの適用（パス・オフサイド再開・GKパント・シュート・クリア・保持者変更による取消し）がPython実装と一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [begin_kickから予約が消えるまで刻みを進め、解放後のボール・集計・通知・再開・案内・乱数位置を照合します]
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
#   責務: [_run: 全ケースを再生して結果を出力し終了する]
#   処理: [1: 引数とfixtureを読込; 2: ケースごとに新しい核で再生; 3: 結果を出力]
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
		for item: Dictionary in (data["pending_kick"] as Dictionary)["cases"] as Array:
			_replay(data["input"] as Dictionary, item, index)
			index += 1
	print("KADOCALCIO_PENDING_KICK_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_setup: 全選手を基準配置へ置き、蹴る選手とボールを設定します]
#   処理: [1: 全選手を格子へ; 2: 蹴る選手の位置・疲労を設定; 3: ボールの初期値を設定]
#   引数: [state: 試合状態; players: IDから選手; item: ケース]
#   戻り値: [PlayerState: 蹴る選手]
# }
func _setup(state: MatchState, players: Dictionary, item: Dictionary) -> PlayerState:
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var bottom: float = (field[1] as float) + (field[3] as float)
	var index: int = 0
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			player.position.set_values((field[0] as float) + 100.0 + float(index % 12) * 150.0, bottom - 120.0 - float(index / 12) * 100.0)
			player.velocity.set_values(0, 0)
			player.sent_off = false
			player.body.action_command = "HOLD_POSITION"
			player.body.technique_command = "IDLE"
			player.body.skill_command = "IDLE"
			player.body.action_timer = 0.0
			player.body.command_target.set_values(0, 0)
			index += 1
	var owner: PlayerState = players[item["owner"]] as PlayerState
	var at: Array = item["owner_pos"] as Array
	owner.position.set_values(at[0] as float, at[1] as float)
	owner.stamina = (item["ratio"] as float) * owner.stamina_max
	var ball: BallState = state.ball
	ball.owner = owner
	ball.last_touch = null
	ball.intended = null
	ball.position.set_values(owner.position.x, owner.position.y, 0.0)
	ball.velocity.set_values(11, -7, 0)
	state.decision_timer = 0.0
	return owner


# {
#   責務: [_observe: 適用後の観測値を参照と同じ形で作ります]
#   処理: [1: ボールの全項目; 2: 集計・通知・予約の有無・モーション・案内・FREE_KICK再開・乱数位置; 3: 受け手の行動]
#   引数: [state: 試合状態; owner: 蹴る選手; target: 受け手; rng: 乱数; baseline: 開始前までの通知の通し番号; steps: 進めた刻み数]
#   戻り値: [Dictionary: 比較用の値]
# }
func _observe(state: MatchState, owner: PlayerState, target: PlayerState, rng: PythonRandomStream, baseline: int, steps: int) -> Dictionary:
	var ball: BallState = state.ball
	var texts: Array = []
	for event: Dictionary in state.events.after(baseline):
		texts.append(event["text"])
	var team: TeamState = state.home if owner.identity.begins_with("HOME:") else state.away
	var body: PlayerBodyState = owner.body
	var result: Dictionary = {"position": ball.position.to_array(), "velocity": ball.velocity.to_array(), "curve_vector": [ball.curve_vector.x, ball.curve_vector.y],
		"intended_destination": [ball.intended_destination.x, ball.intended_destination.y], "curve_acceleration": ball.curve_acceleration,
		"knuckle_amplitude": ball.knuckle_amplitude, "knuckle_phase": ball.knuckle_phase, "flight_type": ball.flight_type, "flight_serial": ball.flight_serial,
		"shot_serial": ball.shot_serial, "shot_deception": ball.shot_deception, "shot_outcome": ball.shot_outcome, "pass_outcome": ball.pass_outcome,
		"pass_brake": ball.pass_brake, "eye_contact_bonus": ball.eye_contact_bonus, "catch_forbidden": ball.catch_forbidden,
		"last_keeper_response": ball.last_keeper_response, "pickup_lock": ball.pickup_lock,
		"owner": null if ball.owner == null else ball.owner.identity, "last_touch": null if ball.last_touch == null else ball.last_touch.identity,
		"intended": null if ball.intended == null else ball.intended.identity, "decision_timer": state.decision_timer, "events": texts,
		"pass_counts": state.pass_outcome_counts.duplicate(), "shot_counts": state.shot_outcome_counts.duplicate(), "shots": team.shots,
		"last_pass_type": body.last_pass_type, "last_shot_type": body.last_shot_type, "counter": state.counterattack_timer.duplicate(),
		"pending_cleared": state.pending_kick.is_empty(), "steps": steps,
		"motion": [body.kick_motion_active, body.kick_motion_elapsed, body.kick_motion_duration, body.kick_motion_progress, body.kick_recovery_timer],
		"owner_action": [body.action_command, body.action_timer], "banner": [state.clock.banner, state.clock.banner_timer], "rng_next": rng.random(), "restart": null}
	if state.restart.get("type") == "FREE_KICK":
		var spot: SimulationCoordinate = state.restart["spot"] as SimulationCoordinate
		result["restart"] = [state.restart["type"], "HOME" if state.restart["team"] == state.home else "AWAY", spot.x, spot.y,
			(state.restart["taker"] as PlayerState).identity, state.restart["stoppage_timer"]]
	if target != null:
		result["target_action"] = [target.body.action_command, target.body.action_timer, target.body.command_target.x, target.body.command_target.y]
	return result


# {
#   責務: [_replay: 一つのケースを再生して適用後の観測を参照と比較します]
#   処理: [1: 核を作り配置; 2: 相手・受け手を置いてbeginで予約; 3: 必要なら保持者を変え; 4: 予約が消えるまで刻みを進め; 5: 観測を比較]
#   引数: [input: 正式試合入力; item: ケース; case_index: 通し番号]
#   戻り値: [void]
# }
func _replay(input: Dictionary, item: Dictionary, case_index: int) -> void:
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
	var owner: PlayerState = _setup(state, players, item)
	var side: String = (item["owner"] as String).split(":")[0]
	var opponents: Array[PlayerState] = (state.away if side == "HOME" else state.home).players
	var opponent_points: Array = item["opponents"] as Array
	for index: int in opponents.size():
		opponents[index].position.set_values((opponent_points[index] as Array)[0] as float, (opponent_points[index] as Array)[1] as float)
	if item["kind"] == "shoot":
		opponents[0].position.set_values(opponents[0].position.x, item["keeper_y"] as float)
	var target: PlayerState = null
	if item["target"] != null:
		target = players[item["target"]] as PlayerState
		target.position.set_values((item["target_pos"] as Array)[0] as float, (item["target_pos"] as Array)[1] as float)
		target.sent_off = item.get("target_mode") == "sent_off"
	var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
	var baseline: int = state.events.after(0).size()
	var started: bool = PendingKickSystem.begin(state, owner, item["command"] as String, target, item["target_point"], item["set_piece"] as float)
	if item["cancel_after"] != null:
		for _i: int in int(item["cancel_after"] as float):
			PendingKickApplySystem.update(state, 0.001, rng)
		state.ball.owner = players[side + ":8"] as PlayerState
	var steps: int = 0
	while steps < 80 and not state.pending_kick.is_empty():
		PendingKickApplySystem.update(state, 0.03, rng)
		steps += 1
	var observed: Dictionary = _observe(state, owner, target, rng, baseline, steps)
	observed["started"] = started
	# 連携走の相手参照が終了時の解放を妨げるため、観測後に外す（検査対象外の後始末）。
	owner.body.combination_partner = null
	_same(observed, item["expected"], "%s#%d" % [item["kind"], case_index])
