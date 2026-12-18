# {
#   責務: [pass_decision_tests: パス経路評価・受け手選択・オフサイド・GK配球・知性式がPython実装と多数の条件で一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [戦術のパス前進重みはPythonの値を差し込みます。サイン連携の発動を含みます]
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
#   処理: [1: 配列と辞書は要素ごと; 2: 数値は相対許容差; 3: それ以外は等価比較]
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
		for item: Dictionary in (data["pass_decision"] as Dictionary)["cases"] as Array:
			_replay(data["input"] as Dictionary, item, index)
			index += 1
	print("KADOCALCIO_PASS_DECISION_TESTS: %d assertions, %d failures; signal link included; offside restart NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_route_array: 経路評価の辞書を参照と同じ並びの配列にします]
#   処理: [1: 着地点・滞空・危険・余裕・外周・コース・相手間隔の順に並べる]
#   引数: [route: 経路評価]
#   戻り値: [Array: 比較用の配列。空なら空配列]
# }
func _route_array(route: Dictionary) -> Variant:
	if route.is_empty():
		return null
	return [route["destination"], route["flight_time"], route["interception_risk"], route["receiver_margin"], route["touchline_margin"],
		route["lane_clearance"], route["opponent_clearance"]]


# {
#   責務: [_observe: 予約・解放後の観測値を参照と同じ形で作ります]
#   処理: [1: ボール・予約・判断待ち・通知; 2: 全選手の行動と疲労]
#   引数: [state: 試合状態; rng: 乱数; baseline: 通知の通し番号]
#   戻り値: [Dictionary: 比較用の値]
# }
func _observe(state: MatchState, rng: PythonRandomStream, baseline: int) -> Dictionary:
	var ball: BallState = state.ball
	var texts: Array = []
	for event: Dictionary in state.events.after(baseline):
		texts.append(event["text"])
	var pending: Variant = null
	if not state.pending_kick.is_empty():
		pending = {"player": state.pending_kick["player"], "command": state.pending_kick["command"], "target": state.pending_kick["target_player"],
			"point": state.pending_kick["target_point"]}
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = [player.body.action_command, player.body.action_timer, player.body.command_target.x, player.body.command_target.y,
				player.body.technique_command, player.stamina, player.body.last_pass_type, player.body.skill_command, player.body.skill_timer]
	return {"position": ball.position.to_array(), "velocity": ball.velocity.to_array(), "flight_type": ball.flight_type,
		"curve_acceleration": ball.curve_acceleration, "knuckle_amplitude": ball.knuckle_amplitude, "flight_serial": ball.flight_serial,
		"pass_outcome": ball.pass_outcome, "pass_brake": ball.pass_brake, "eye_contact_bonus": ball.eye_contact_bonus, "catch_forbidden": ball.catch_forbidden,
		"last_keeper_response": ball.last_keeper_response, "pickup_lock": ball.pickup_lock, "control_offset": [ball.control_offset, ball.control_offset_y],
		"owner": null if ball.owner == null else ball.owner.identity, "last_touch": null if ball.last_touch == null else ball.last_touch.identity,
		"intended": null if ball.intended == null else ball.intended.identity, "decision_timer": state.decision_timer, "events": texts, "pending": pending,
		"rng_next": rng.random(), "players": players}


# {
#   責務: [_id_of: 選手のIDを返します（nullならnull）]
#   処理: [1: nullなら空; 2: identityを返す]
#   引数: [player: 選手]
#   戻り値: [Variant: IDまたはnull]
# }
func _id_of(player: PlayerState) -> Variant:
	return null if player == null else player.identity


# {
#   責務: [_replay: 一つのケースを再生して観測を参照と比較します]
#   処理: [1: 核を作り配置を反映; 2: 種別ごとに実行; 3: 観測を比較]
#   引数: [input: 正式試合入力; item: ケース; case_index: 通し番号]
#   戻り値: [void]
# }
func _replay(input: Dictionary, item: Dictionary, case_index: int) -> void:
	var kind: String = item["kind"] as String
	var label: String = "%s#%d" % [kind, case_index]
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	if kind == "intel":
		_replay_intel(item, label)
		return
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	var layout: Dictionary = item["layout"] as Dictionary
	for name: String in layout:
		var player: PlayerState = players[name] as PlayerState
		var entry: Dictionary = layout[name] as Dictionary
		player.position.set_values((entry["pos"] as Array)[0] as float, (entry["pos"] as Array)[1] as float)
		player.velocity.set_values((entry["vel"] as Array)[0] as float, (entry["vel"] as Array)[1] as float)
		player.target.set_values((entry["target"] as Array)[0] as float, (entry["target"] as Array)[1] as float)
		player.sent_off = entry["sent_off"] as bool
		player.body.action_command = entry["action"] as String
		player.body.technique_command = "IDLE"
		player.body.skill_command = "IDLE"
		player.body.action_timer = 0.0
		player.body.command_target.set_values(0, 0)
		player.stamina = (entry["ratio"] as float) * player.stamina_max
	state.pending_kick.clear()
	state.decision_timer = 0.0
	var side: String = item["side"] as String
	var other_side: String = "AWAY" if side == "HOME" else "HOME"
	var team: TeamState = state.home if side == "HOME" else state.away
	var keeper: PlayerState = ShotReleaseSystem.keeper_of(team)
	var rng: PythonRandomStream = PythonRandomStream.new(str(int(item["seed"] as float)))
	var ball: BallState = state.ball
	ball.last_touch = null
	ball.intended = null
	ball.last_keeper_response = ""
	var baseline: int = state.events.after(0).size()
	var expected: Dictionary = item["expected"] as Dictionary
	var owner: PlayerState = null
	if kind in ["route", "choose", "pass_ball", "offside", "no_look", "counter"]:
		owner = players["%s:%d" % [side, int(item["owner_index"] as float)]] as PlayerState
		owner.sent_off = false
		ball.owner = owner
		ball.position.set_values(owner.position.x, owner.position.y, ball.position.z)
	if kind == "route":
		var candidate: PlayerState = players["%s:%d" % [side, int(item["candidate"] as float)]] as PlayerState
		var route: Dictionary = PassDecisionSystem.evaluate_pass_route(state, owner, candidate)
		_same(_route_array(route), expected["route"], label + ".route")
		_same(PassDecisionSystem.predicted_pass_destination(owner, candidate, item["flight_time"] as float), expected["predicted"], label + ".predicted")
		_same(PassDecisionSystem.receiver_continuation_value(state, owner, candidate, route["destination"] as Array), expected["continuation"], label + ".continuation")
	elif kind == "choose":
		var chosen: Dictionary = PassDecisionSystem.choose_pass_target(state, owner, expected["forward"] as float, rng)
		_same(_id_of(chosen["target"] as PlayerState), expected["target"], label + ".target")
		_same(_route_array(chosen["route"] as Dictionary), expected["route"], label + ".route")
		_same(rng.random(), expected["rng_next"], label + ".rng")
		if item.has("regression"):
			_check_regression(item["regression"] as Dictionary, chosen, label)
	elif kind == "pass_ball":
		var candidate: PlayerState = players["%s:%d" % [side, int(item["candidate"] as float)]] as PlayerState
		candidate.sent_off = false
		owner.definition.skills = PackedStringArray(["サイン連携"]) if (item["holds_signal"] as bool) else PackedStringArray()
		owner.body.skill_cooldowns.clear()
		owner.body.skill_consider_cooldowns.clear()
		owner.body.skill_command = "SKILL_SPIN_TURN" if (item["busy"] as bool) else "IDLE"
		var route: Dictionary = PassDecisionSystem.evaluate_pass_route(state, owner, candidate) if (item["with_route"] as bool) else {}
		var started: bool = PassDecisionSystem.pass_ball(state, owner, candidate, rng, route)
		_same(started, expected["started"], label + ".started")
		_same(_observe(state, rng, baseline), expected["observed"], label + ".observed")
	elif kind == "offside":
		var candidate: PlayerState = players["%s:%d" % [side, int(item["candidate"] as float)]] as PlayerState
		_same(PassDecisionSystem.is_offside_pass(state, owner, candidate), expected["offside"], label + ".offside")
		_same(PassDecisionSystem.offside_line(state, team), expected["line"], label + ".line")
		_same(PassDecisionSystem.team_progress(team.direction, candidate.position.x), expected["progress"], label + ".progress")
	elif kind == "no_look":
		_same(_id_of(PassDecisionSystem.choose_no_look_target(state, owner, rng)), expected["target"], label + ".target")
		_same(rng.random(), expected["rng_next"], label + ".rng")
	elif kind == "counter":
		team.tactic = item["tactic"] as String
		var counters: Array[PlayerState] = []
		for index: float in item["candidates"] as Array:
			counters.append(players["%s:%d" % [side, int(index)]] as PlayerState)
		var defending: String = side if (item["defending"] as bool) else other_side
		_same(_id_of(PassDecisionSystem.choose_corner_counter_target(state, owner, counters, item["timer"] as float, defending, rng)), expected["target"], label + ".target")
		_same(rng.random(), expected["rng_next"], label + ".rng")
	elif kind == "keeper_target":
		_same(_id_of(KeeperDistributionSystem.choose_target(state, keeper, item["prefer_long"] as bool, rng)), expected["target"], label + ".target")
		_same(rng.random(), expected["rng_next"], label + ".rng")
	elif kind == "distribute":
		keeper.sent_off = false
		keeper.position.set_values((item["keeper_pos"] as Array)[0] as float, (item["keeper_pos"] as Array)[1] as float)
		if item["alone"] as bool:
			for mate: PlayerState in team.players:
				if mate != keeper:
					mate.sent_off = true
		ball.owner = keeper
		ball.position.set_values(keeper.position.x, keeper.position.y, ball.position.z)
		ball.last_keeper_response = "CATCH" if (item["held"] as bool) else ""
		var counters: Array[PlayerState] = []
		for index: float in item["candidates"] as Array:
			counters.append(players["%s:%d" % [side, int(index)]] as PlayerState)
		var defending: String = side if (item["defending"] as bool) else other_side
		var started: bool = KeeperDistributionSystem.distribute(state, keeper, rng, counters, item["timer"] as float, defending)
		_same(started, expected["started"], label + ".started")
		_same(_observe(state, rng, baseline), expected["observed"], label + ".observed")
	else:
		keeper.sent_off = false
		keeper.position.set_values((item["keeper_pos"] as Array)[0] as float, (item["keeper_pos"] as Array)[1] as float)
		var target: PlayerState = players["%s:%d" % [side, int(item["candidate"] as float)]] as PlayerState
		target.sent_off = false
		ball.owner = keeper
		ball.position.set_values(keeper.position.x, keeper.position.y, ball.position.z)
		ball.velocity.set_values(0, 0, ball.velocity.z)
		if kind == "throw":
			KeeperDistributionSystem.release_throw(state, keeper, target, rng)
		else:
			KeeperDistributionSystem.release_punt(state, keeper, target, rng)
		_same(_observe(state, rng, baseline), expected["observed"], label + ".observed")


# {
#   責務: [_check_regression: 受け手に届かないロングパスとゴールライン角への不要な進出を選ばない回帰条件をGodotの選択結果で直接検査する]
#   処理: [1: 期待する受け手; 2: 禁止の受け手; 3: 選んだ経路の受け手余裕と外周余白]
#   引数: [rule: 回帰条件; chosen: 受け手選択の結果; label: 診断名]
#   戻り値: [void]
# }
func _check_regression(rule: Dictionary, chosen: Dictionary, label: String) -> void:
	var target: Variant = _id_of(chosen["target"] as PlayerState)
	_same(target, rule["expect_target"], label + ".regression.target")
	_assertions += 1
	if rule.has("forbid") and target in (rule["forbid"] as Array):
		_failures += 1
		push_error(label + ": forbidden target " + str(target))
	var route: Dictionary = chosen["route"] as Dictionary
	if rule.has("min_receiver_margin"):
		_assertions += 1
		if route.is_empty() or (route["receiver_margin"] as float) < (rule["min_receiver_margin"] as float):
			_failures += 1
			push_error(label + ": receiver margin too small")
	if rule.has("min_touchline_margin"):
		_assertions += 1
		if route.is_empty() or (route["touchline_margin"] as float) < (rule["min_touchline_margin"] as float):
			_failures += 1
			push_error(label + ": touchline margin too small")


# {
#   責務: [_replay_intel: 知性式の純粋な関数と乱数消費を参照と比較します]
#   処理: [1: 同じ順に各式を呼び; 2: 結果と乱数位置を比較]
#   引数: [item: ケース; label: 診断名]
#   戻り値: [void]
# }
func _replay_intel(item: Dictionary, label: String) -> void:
	var rng: PythonRandomStream = PythonRandomStream.new(str(int(item["seed"] as float)))
	var smart: float = item["intelligence"] as float
	var values: Array = item["values"] as Array
	var expected: Dictionary = item["expected"] as Dictionary
	_same(IntelligenceRules.perceived_utility(values[0] as float, smart, rng), expected["perceived"], label + ".perceived")
	_same(IntelligenceRules.perceived_utility(values[1] as float, smart, rng, 34.0), expected["perceived_wide"], label + ".wide")
	_same(IntelligenceRules.choose_utility_action({"PASS": values[2], "KEEPER_THROW": values[3], "KEEPER_PUNT": values[4]}, smart, rng), expected["chosen"], label + ".chosen")
	_same(IntelligenceRules.strategic_possession_risk(smart, values[5] as float, values[6] as float, values[7] as float, values[0] as float), expected["risk"], label + ".risk")
	var slide: float = IntelligenceRules.slide_tackle_utility(item["distance"] as float, (values[1] as float) * 300.0, values[2] as float, values[3] as float, values[4] as float,
		smart, values[5] as float, rng)
	_same(slide, expected["slide"], label + ".slide")
	_same(IntelligenceRules.slide_start_probability(slide, item["dt"] as float), expected["slide_probability"], label + ".slide_probability")
	_same(IntelligenceRules.header_attempt_utility(item["purpose"] as String, item["distance"] as float, item["height"] as float, values[6] as float, smart,
		item["goal_distance"] as float, rng), expected["header"], label + ".header")
	_same(IntelligenceRules.blended_judgment(values[0] as float, values[1] as float, values[2] as float), expected["blended"], label + ".blended")
	_same(rng.random(), expected["rng_next"], label + ".rng")
