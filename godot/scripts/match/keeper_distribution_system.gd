# {
#   責務: [KeeperDistributionSystem: GKの配球先の選択・方法の選択（パス・スロー・ロングキック）とスロー・ロングキックの解放を行います]
#   補足: [Pythonのchoose_keeper_distribution_target・distribute_keeper_ball・_release_keeper_throw・_release_keeper_punt と同じ式と乱数消費順です。サイン連携スキルは未移行です]
# }
class_name KeeperDistributionSystem
extends RefCounted
## Keeper distribution ported from Match (#127).


# {
#   責務: [choose_target: GKの配球先を選びます]
#   処理: [1: 候補はGK・退場者・自分を除く味方; 2: 相手との間隔・コース余裕・距離・前進で採点しぶれを加え; 3: 最大の候補を返す]
#   引数: [state: 試合状態; keeper: GK; prefer_long: 長い配球を好むか; rng: 試合専用乱数]
#   戻り値: [PlayerState: 配球先。候補がなければnull]
#   副作用: [候補ごとに乱数を1回消費します]
# }
static func choose_target(state: MatchState, keeper: PlayerState, prefer_long: bool, rng: Object) -> PlayerState:
	var team: TeamState = PassDecisionSystem.team_of(state, keeper)
	var candidates: Array[PlayerState] = []
	for player: PlayerState in team.players:
		if player != keeper and not PassDecisionSystem.is_keeper(player) and not player.sent_off:
			candidates.append(player)
	if candidates.is_empty():
		return null
	var opponents: Array[PlayerState] = PassDecisionSystem.opponents_of(state, keeper)
	var passing: float = PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["PassingTechnique"] as float))
	var intelligence: float = PlayerBodySystem.effective_intelligence(keeper)
	var keeper_point: Array = PlaneMath.point_of(keeper.position)
	var best: PlayerState = null
	var best_score: float = -INF
	for candidate: PlayerState in candidates:
		var candidate_point: Array = PlaneMath.point_of(candidate.position)
		var distance: float = sqrt(((keeper_point[0] as float) - (candidate_point[0] as float)) * ((keeper_point[0] as float) - (candidate_point[0] as float)) + ((keeper_point[1] as float) - (candidate_point[1] as float)) * ((keeper_point[1] as float) - (candidate_point[1] as float)))  # PlaneMath.distance の展開
		var openness: float = 220.0
		var lane_clearance: float = 180.0
		var first: bool = true
		for opponent: PlayerState in opponents:
			var opponent_point: Array = PlaneMath.point_of(opponent.position)
			var gap: float = sqrt(((candidate_point[0] as float) - (opponent_point[0] as float)) * ((candidate_point[0] as float) - (opponent_point[0] as float)) + ((candidate_point[1] as float) - (opponent_point[1] as float)) * ((candidate_point[1] as float) - (opponent_point[1] as float)))  # PlaneMath.distance の展開
			var lane_gap: float = PlaneMath.lane_distance(opponent_point, keeper_point, candidate_point)
			if first:
				openness = gap
				lane_clearance = lane_gap
				first = false
			else:
				openness = minf(openness, gap)
				lane_clearance = minf(lane_clearance, lane_gap)
		var progress: float = (candidate.position.x - keeper.position.x) * team.direction
		var distance_score: float
		var progress_score: float
		if prefer_long:
			distance_score = -absf(distance - (470.0 + passing * 170.0)) * 0.16
			progress_score = progress * (0.26 + passing * 0.17)
		else:
			distance_score = -absf(distance - (145.0 + passing * 85.0)) * 0.24
			progress_score = progress * 0.12
		var score: float = openness * (0.48 + passing * 0.22) + lane_clearance * (0.55 + intelligence * 0.20)
		score += distance_score + progress_score
		score = IntelligenceRules.perceived_utility(score, intelligence, rng, 34.0)
		if best == null or score > best_score:
			best = candidate
			best_score = score
	return best


# {
#   責務: [distribute: GKが保持しているボールの配球方法を選んで実行します]
#   処理: [1: 近い・遠い配球先を選び; 2: どちらもなければクリア; 3: 圧力・距離・能力から3方法の効用を求めて選び; 4: スローは即解放、ロングキックとパスはキックを予約、なければクリア]
#   引数: [state: 試合状態; keeper: GK; rng: 試合専用乱数; counter_players: クリア用の反撃候補; phase_timer: コーナー局面の残り秒; defending_side: 守備側の名前]
#   戻り値: [bool: 何らかの配球を始められたらtrue]
#   副作用: [ボール・選手・予約・乱数を更新します]
# }
static func distribute(state: MatchState, keeper: PlayerState, rng: Object, counter_players: Array[PlayerState] = [], phase_timer: float = 0.0,
		defending_side: String = "") -> bool:
	if state.ball.owner != keeper:
		return false
	var short_target: PlayerState = choose_target(state, keeper, false, rng)
	var long_target: PlayerState = choose_target(state, keeper, true, rng)
	if short_target == null and long_target == null:
		return PassDecisionSystem.clear_ball(state, keeper, counter_players, phase_timer, defending_side, rng)
	var nearest_pressure: float = 999.0
	var keeper_point: Array = PlaneMath.point_of(keeper.position)
	for opponent: PlayerState in PassDecisionSystem.opponents_of(state, keeper):
		nearest_pressure = minf(nearest_pressure, sqrt(((keeper_point[0] as float) - opponent.position.x) * ((keeper_point[0] as float) - opponent.position.x) + ((keeper_point[1] as float) - opponent.position.y) * ((keeper_point[1] as float) - opponent.position.y)))  # PlaneMath.distance の展開
	var passing: float = PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["PassingTechnique"] as float))
	var kick_output: float = KickOutcomeRules.kick_power_output(PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["PassPower"] as float)))  # 展開: kick_power_output
	var held: bool = state.ball.last_keeper_response == "CATCH"
	var short_distance: float = sqrt(((keeper_point[0] as float) - short_target.position.x) * ((keeper_point[0] as float) - short_target.position.x) + ((keeper_point[1] as float) - short_target.position.y) * ((keeper_point[1] as float) - short_target.position.y)) if short_target != null else 999.0
	var long_distance: float = sqrt(((keeper_point[0] as float) - long_target.position.x) * ((keeper_point[0] as float) - long_target.position.x) + ((keeper_point[1] as float) - long_target.position.y) * ((keeper_point[1] as float) - long_target.position.y)) if long_target != null else 0.0  # PlaneMath.distance の展開
	var utilities: Dictionary = {
		"PASS": (0.56 + passing * 0.34 + clampf((nearest_pressure - 90.0) / 320.0, 0.0, 0.25) - clampf((short_distance - 250.0) / 320.0, 0.0, 0.22))
			if short_target != null else -2.0,
		"KEEPER_THROW": (0.62 + passing * 0.22 + clampf((260.0 - short_distance) / 420.0, 0.0, 0.24)) if held and short_target != null else -2.0,
		"KEEPER_PUNT": (0.38 + kick_output * 0.34 + passing * 0.18 + clampf((long_distance - 280.0) / 650.0, 0.0, 0.28)
			+ clampf((120.0 - nearest_pressure) / 360.0, 0.0, 0.16)) if long_target != null else -2.0}
	var choice: String = IntelligenceRules.choose_utility_action(utilities, PlayerBodySystem.effective_intelligence(keeper), rng)
	var direction: int = PassDecisionSystem.team_of(state, keeper).direction
	if choice == "KEEPER_THROW" and short_target != null:
		release_throw(state, keeper, short_target, rng)
		return true
	if choice == "KEEPER_PUNT" and long_target != null:
		if held:
			state.ball.last_keeper_response = "TRAP"
			state.ball.control_offset = direction * 7.0
			state.ball.control_offset_y = 0.0
		return PendingKickSystem.begin(state, keeper, "KEEPER_PUNT", long_target, PlaneMath.point_of(long_target.position))
	if short_target != null:
		# 抱えたボールを足元へ置いてから短いキックの予約へ進みます。
		if held:
			state.ball.last_keeper_response = "TRAP"
		return PassDecisionSystem.pass_ball(state, keeper, short_target, rng)
	return PassDecisionSystem.clear_ball(state, keeper, counter_players, phase_timer, defending_side, rng)


# {
#   責務: [release_throw: GKのスローを放ちます]
#   処理: [1: 先回りした着地点へ横ぶれを加え; 2: 速度と高さを決めてボールを放ち; 3: GKと受け手の行動を発行; 4: 判断待ちを抽選し通知する]
#   引数: [state: 試合状態; keeper: GK; target: 受け手; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [ボール・スタミナ・行動・判断待ち・通知・乱数(gauss, uniform)を更新します]
# }
static func release_throw(state: MatchState, keeper: PlayerState, target: PlayerState, rng: Object) -> void:
	var gravity: float = ((MatchProtocol.values()["ball_rules"] as Dictionary)["gravity"]) as float
	var direction_x: int = PassDecisionSystem.team_of(state, keeper).direction
	var keeper_point: Array = PlaneMath.point_of(keeper.position)
	var target_point: Array = PlaneMath.point_of(target.position)
	var distance: float = sqrt(((keeper_point[0] as float) - (target_point[0] as float)) * ((keeper_point[0] as float) - (target_point[0] as float)) + ((keeper_point[1] as float) - (target_point[1] as float)) * ((keeper_point[1] as float) - (target_point[1] as float)))  # PlaneMath.distance の展開
	var passing: float = PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["PassingTechnique"] as float))
	var accuracy: float = PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["PassAccuracy"] as float))
	var destination: Array = PlaneMath.add(target_point, [direction_x * minf(42.0, distance * 0.12), 0.0])
	var direction: Array = PlaneMath.safe_normalize(PlaneMath.sub(destination, keeper_point))
	var perpendicular: Array = [-(direction[1] as float), direction[0] as float]
	destination = PlaneMath.add(destination, PlaneMath.scale(perpendicular, rng.call("gauss", 0.0, (5.0 + distance * 0.035) * (1.10 - accuracy)) as float))
	direction = PlaneMath.safe_normalize(PlaneMath.sub(destination, keeper_point))
	var speed: float = clampf(205.0 + distance * 0.42 + passing * 95.0, 230.0, 410.0)
	var flight_time: float = maxf(0.25, distance / speed)
	var ball: BallState = state.ball
	ball.owner = null
	ball.flight_serial += 1
	ball.last_touch = keeper
	ball.intended = target
	ball.pickup_lock = 0.20
	ball.position.set_values(keeper.position.x + (direction[0] as float) * 12.0, keeper.position.y + (direction[1] as float) * 12.0, 24.0)
	var vertical: float = clampf((8.0 - 24.0 + 0.5 * gravity * flight_time * flight_time) / flight_time, 24.0, 142.0)
	ball.velocity.set_values((direction[0] as float) * speed, (direction[1] as float) * speed, vertical)
	ball.curve_acceleration = 0.0
	ball.curve_vector.set_values(0, 0)
	ball.knuckle_amplitude = 0.0
	ball.flight_type = "GKスロー"
	ball.last_keeper_response = ""
	ball.catch_forbidden = false
	PlayerBodySystem.spend_stamina(keeper, "KEEPER_THROW")
	PlayerBodySystem.issue_action(keeper, "KEEPER_THROW", destination, 0.46, true)
	PlayerBodySystem.use_technique(keeper, "KEEPER_THROW", 0.46)
	PlayerBodySystem.issue_action(target, "RECEIVE_PASS", destination, 0.72, true)
	state.decision_timer = rng.call("uniform", 0.35, 0.62) as float
	state.events.append("%sが味方へスロー" % keeper.definition.name, state.clock)


# {
#   責務: [release_punt: GKのロングキックを放ちます]
#   処理: [1: 通常のパス解放を行い; 2: 速度と高さをロングキック用へ置き換え; 3: 種類を記録して通知する]
#   引数: [state: 試合状態; keeper: GK; target: 受け手; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [ボール・選手・通知・乱数を更新します]
# }
static func release_punt(state: MatchState, keeper: PlayerState, target: PlayerState, rng: Object) -> void:
	var route: Dictionary = PassDecisionSystem.evaluate_pass_route(state, keeper, target)
	PassReleaseSystem.release(state, keeper, target, 0.0, null, route, rng)
	var distance: float = sqrt((keeper.position.x - target.position.x) * (keeper.position.x - target.position.x) + (keeper.position.y - target.position.y) * (keeper.position.y - target.position.y))  # PlaneMath.distance の展開
	var ball: BallState = state.ball
	var direction: Array = PlaneMath.safe_normalize([ball.velocity.x, ball.velocity.y])
	var kick_output: float = KickOutcomeRules.kick_power_output(PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["PassPower"] as float)))
	var passing: float = PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["PassingTechnique"] as float))  # 展開: kick_power_output
	var speed: float = clampf(315.0 + kick_output * 170.0 + distance * 0.055, 330.0, 590.0)
	var vertical: float = clampf(112.0 + kick_output * 62.0 + passing * 25.0 + distance * 0.030, 120.0, 218.0)
	ball.velocity.set_values((direction[0] as float) * speed, (direction[1] as float) * speed, vertical)
	ball.position.set_values(ball.position.x, ball.position.y, maxf(ball.position.z, 12.0))
	ball.flight_type = "GKロングキック"
	keeper.body.last_pass_type = ball.flight_type
	state.events.append("%sがロングキック" % keeper.definition.name, state.clock)
