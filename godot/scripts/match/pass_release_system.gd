# {
#   責務: [PassReleaseSystem: 接触時点に達したパスの結果・着地点・速度・高さ・曲がりを決めてボールを放ちます]
#   補足: [Pythonの_release_passと同じ式と乱数消費順です。ブラインドフィード・サイン連携の分岐と連携走の計画を含みます。パス経路の評価は呼出側が渡します]
# }
class_name PassReleaseSystem
extends RefCounted
## Pass release ported from Match._release_pass without skill branches (#127).


# {
#   責務: [release: パスを放ちます]
#   処理: [1: 能力と経路から最も近い守備者とコースの混雑を求め; 2: 結果を抽選し着地点を決め; 3: 受け手へ受ける行動を発行; 4: ボールの所有・飛行情報を設定; 5: 速度と空中の高さ・曲がりを抽選して決める; 6: 次の判断までの待ち秒を抽選]
#   引数: [state: 試合状態; owner: 蹴る選手; target: 受け手; set_piece_skill: セットプレー技術; planned_destination: 予約時の着地点[x,y]（nullなら経路の着地点）; route: 経路評価の値（destination・flight_time・interception_risk・receiver_margin・touchline_margin）; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [ボール・受け手の行動・パス結果の集計・判断待ち・選手の直近パス種類・乱数を更新します]
# }
static func release(state: MatchState, owner: PlayerState, target: PlayerState, set_piece_skill: float, planned_destination: Variant,
		route: Dictionary, rng: Object) -> void:
	# 受け手がいなければ、乱数も状態も変えずに何もしません（呼出側が目標を選んでから呼びます）。
	if target == null:
		return
	var rules: Dictionary = MatchProtocol.values()
	var field: Array = (rules["kernel"] as Dictionary)["field"] as Array
	var gravity: float = (rules["ball_rules"] as Dictionary)["gravity"] as float
	var left: float = field[0] as float
	var top: float = field[1] as float
	var right: float = left + (field[2] as float)
	var bottom: float = top + (field[3] as float)
	var ball: BallState = state.ball
	var pass_accuracy: float = PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["PassAccuracy"] as float))
	var kick_output: float = KickOutcomeRules.kick_power_output(PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["PassPower"] as float)))
	var passing: float = maxf(PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["PassingTechnique"] as float)), set_piece_skill)  # 展開: kick_power_output
	var intelligence: float = PlayerBodySystem.effective_intelligence(owner)
	var error_factor: float = PlayerBodySystem.mistake_error_factor(owner)
	var owner_point: Array = PlaneMath.point_of(owner.position)
	var destination: Array = (planned_destination as Array).duplicate() if planned_destination != null else (route["destination"] as Array).duplicate()
	var distance: float = sqrt(((owner_point[0] as float) - (destination[0] as float)) * ((owner_point[0] as float) - (destination[0] as float)) + ((owner_point[1] as float) - (destination[1] as float)) * ((owner_point[1] as float) - (destination[1] as float)))  # PlaneMath.distance の展開
	var opponents: Array[PlayerState] = state.away.players if owner.identity.begins_with("HOME:") else state.home.players
	# 最も近い守備者を、同距離なら先に並ぶ選手として選びます。
	var closest: PlayerState = null
	var closest_distance: float = INF
	for opponent: PlayerState in opponents:
		var lane: float = PlaneMath.lane_distance(PlaneMath.point_of(opponent.position), owner_point, destination)
		if lane < closest_distance:
			closest_distance = lane
			closest = opponent
	var lane_clearance: float = closest_distance if closest != null else 180.0
	var congestion: float = 1.0 - clampf(lane_clearance / 105.0, 0.0, 1.0)
	var original_lane: Array = PlaneMath.sub(destination, owner_point)
	var lane_progress: float = 0.5
	if ((original_lane[0] as float) * (original_lane[0] as float) + (original_lane[1] as float) * (original_lane[1] as float)) > 0.0001:
		lane_progress = clampf(((closest.position.x - (owner_point[0] as float)) * (original_lane[0] as float) + (closest.position.y - (owner_point[1] as float)) * (original_lane[1] as float)) / ((original_lane[0] as float) * (original_lane[0] as float) + (original_lane[1] as float) * (original_lane[1] as float)), 0.0, 1.0) if closest != null else 0.5  # PlaneMath.dot の展開
	var obstacle_ahead: bool = lane_clearance < 52.0 and lane_progress > 0.08 and lane_progress < 0.92
	var touchline_clearance: float = minf(minf(destination[0] as float - left, right - (destination[0] as float)), minf(destination[1] as float - top, bottom - (destination[1] as float)))
	if touchline_clearance < 40.0:
		destination = [clampf(destination[0] as float, left + 42.0, right - 42.0), clampf(destination[1] as float, top + 42.0, bottom - 42.0)]
	var base_direction: Array = PlaneMath.safe_normalize(PlaneMath.sub(destination, owner_point))
	var perpendicular: Array = [-(base_direction[1] as float), base_direction[0] as float]
	var outcome: String = KickOutcomeRules.choose_pass_outcome(owner, pass_accuracy, rng)
	if outcome == KickOutcomeRules.PASS_DANGEROUS_LANE and closest == null:
		outcome = KickOutcomeRules.PASS_WRONG_DIRECTION
	if outcome == KickOutcomeRules.PASS_WRONG_DIRECTION:
		var side: float = rng.call("choice", [-1.0, 1.0]) as float
		var wrong_angle: float = side * (rng.call("uniform", 17.0, 48.0) as float)
		var wrong_distance: float = distance * (rng.call("uniform", 0.82, 1.14) as float)
		destination = PlaneMath.add(owner_point, PlaneMath.scale(PlaneMath.rotate_degrees(base_direction, wrong_angle), wrong_distance))
	elif outcome == KickOutcomeRules.PASS_DANGEROUS_LANE and closest != null:
		var danger_point: Array = PlaneMath.add(PlaneMath.point_of(closest.position), PlaneMath.scale(PlaneMath.point_of(closest.velocity), 0.16))
		destination = PlaneMath.add(owner_point, PlaneMath.scale(PlaneMath.safe_normalize(PlaneMath.sub(danger_point, owner_point)), distance))
	var active: String = owner.body.skill_command
	var error_scale: float = clampf(1.0 - pass_accuracy, 0.0, 1.0)
	if active == "SKILL_BLIND_FEED":
		error_scale *= 0.72 + (1.0 - passing) * 0.22
	var error_sigma: float = (2.0 + distance * 0.025) * error_scale * error_factor
	if outcome == KickOutcomeRules.PASS_CLEAN:
		var lateral: float = rng.call("gauss", 0.0, error_sigma) as float
		destination = PlaneMath.add(destination, PlaneMath.scale(perpendicular, lateral))
	destination = [clampf(destination[0] as float, left - 80.0, right + 80.0), clampf(destination[1] as float, top - 80.0, bottom + 80.0)]
	var direction: Array = PlaneMath.safe_normalize(PlaneMath.sub(destination, owner_point))
	var flight_time: float = route["flight_time"] as float
	PlayerBodySystem.issue_action(target, "RECEIVE_PASS", destination, maxf(0.45, flight_time + 0.28), true)
	if outcome == KickOutcomeRules.PASS_CLEAN:
		PassDecisionSystem.plan_combination_run(state, owner, target, destination, flight_time, rng)
	ball.owner = null
	ball.flight_serial += 1
	ball.last_touch = owner
	ball.intended = target
	ball.catch_forbidden = false
	ball.last_keeper_response = ""
	ball.pass_outcome = outcome
	ball.intended_destination.set_values(destination[0] as float, destination[1] as float)
	state.pass_outcome_counts[outcome] = (state.pass_outcome_counts[outcome] as int) + 1
	# 構造化の記録。蹴った時点では届いたとは数えず、届くのを待つパスとして置きます（届いた選手は後の刻みで決めます）。
	MatchActionRecorder.begin_pass(state, PassDecisionSystem.team_of(state, owner), owner, outcome)
	ball.eye_contact_bonus = clampf(0.18 + passing * 0.34 + PlayerBodySystem.effective_stat(target, (target.definition.normalized_stats["TrapTechnique"] as float)) * 0.18, 0.0, 0.62) if active == "SKILL_SIGNAL_LINK" else 0.0
	ball.pickup_lock = 0.18
	ball.position.set_values(owner.position.x + (direction[0] as float) * 12.0, owner.position.y + (direction[1] as float) * 12.0, ball.position.z)
	var ideal_power: float = clampf(0.34 + distance / 470.0 + congestion * 0.16, 0.32, 1.0)
	var judged_power: float = ideal_power * passing + (rng.call("uniform", 0.34, 1.0) as float) * (1.0 - passing)
	var ball_speed: float = clampf(150.0 + distance * 0.31 + kick_output * (62.0 + judged_power * 102.0), 175.0, 455.0)
	var long_factor: float = clampf((distance - 180.0) / 220.0, 0.0, 1.0)
	var touchline_difficulty: float = clampf((72.0 - (route["touchline_margin"] as float)) / 72.0, 0.0, 1.0)
	var receiver_difficulty: float = clampf(-(route["receiver_margin"] as float) / 0.75, 0.0, 1.0)
	var reception_difficulty: float = clampf((route["interception_risk"] as float) * 0.48 + touchline_difficulty * 0.30 + receiver_difficulty * 0.34, 0.0, 1.0)
	var friendly_quality: float = clampf(passing * 0.36 + pass_accuracy * 0.28 + intelligence * 0.36, 0.0, 1.0)
	ball.pass_brake = clampf((long_factor * 0.20 + reception_difficulty * 0.72) * friendly_quality * (0.28 + intelligence * 0.72), 0.0, 0.88)
	if (route["receiver_margin"] as float) < 0.0 and outcome == KickOutcomeRules.PASS_CLEAN:
		ball_speed *= 1.0 - minf(0.20, -(route["receiver_margin"] as float) * 0.18) * friendly_quality
	ball_speed *= clampf(1.0 + (rng.call("gauss", 0.0, (1.0 - pass_accuracy) * 0.055) as float), 0.88, 1.12)
	if outcome == KickOutcomeRules.PASS_OVERHIT:
		ball_speed *= rng.call("uniform", 1.25, 1.48) as float
		ball.pass_brake = 0.0
	elif outcome == KickOutcomeRules.PASS_UNDERHIT:
		ball_speed *= rng.call("uniform", 0.54, 0.72) as float
		ball.pass_brake = maxf(ball.pass_brake, 0.36)
	elif outcome == KickOutcomeRules.PASS_WRONG_DIRECTION or outcome == KickOutcomeRules.PASS_DANGEROUS_LANE:
		ball.pass_brake *= 0.35
	if congestion > 0.55 or touchline_clearance < 52.0:
		ball_speed *= 0.92
	var action: String = owner.body.action_command
	if action == "GOAL_KICK":
		ball_speed *= 0.86
	ball.velocity.set_values((direction[0] as float) * ball_speed, (direction[1] as float) * ball_speed, ball.velocity.z)
	ball.position.set_values(ball.position.x, ball.position.y, 6.0)
	var loft_chance: float = 0.08 + long_factor * (0.48 + passing * 0.34)
	if obstacle_ahead:
		loft_chance += 0.26 + passing * 0.48
	if action in ["CROSS", "CORNER_KICK", "GOAL_KICK"]:
		loft_chance += 0.24
	loft_chance = clampf(loft_chance, 0.05, 0.97)
	var curve_chance: float = (1.0 - loft_chance) * passing * congestion * 0.30
	var style_roll: float = rng.call("random") as float
	var pass_type: String = "グラウンダーパス"
	if style_roll < loft_chance:
		pass_type = "高いパス"
	elif style_roll < loft_chance + curve_chance:
		pass_type = "カーブパス"
	if active == "SKILL_BLIND_FEED":
		pass_type = "ブラインドフィード"
	elif active == "SKILL_SIGNAL_LINK":
		pass_type = "サイン連携パス"
	owner.body.last_pass_type = pass_type
	ball.flight_type = pass_type
	ball.curve_acceleration = 0.0
	ball.curve_vector.set_values(0, 0)
	ball.knuckle_amplitude = 0.0
	ball.shot_deception = 0.0
	var vertical: float
	if pass_type == "高いパス":
		var loft_time: float = distance / maxf(230.0, ball_speed)
		if action == "GOAL_KICK":
			loft_time *= 1.08
		var ideal_loft: float = gravity * loft_time * 0.50 + 18.0 + long_factor * (34.0 + passing * 32.0)
		if obstacle_ahead:
			var obstacle_time: float = maxf(0.10, loft_time * lane_progress)
			var clearance_speed: float = ((60.0 + passing * 28.0) - ball.position.z + 0.5 * gravity * obstacle_time * obstacle_time) / obstacle_time
			ideal_loft = maxf(ideal_loft, clearance_speed)
		ideal_loft = clampf(ideal_loft, 92.0, 264.0)
		vertical = clampf(ideal_loft + (rng.call("gauss", 0.0, (1.0 - pass_accuracy) * 38.0 * error_factor) as float), 54.0, 248.0)
	else:
		vertical = clampf(6.0 + (rng.call("gauss", 0.0, (1.0 - pass_accuracy) * 12.0 * error_factor) as float), 0.0, 30.0)
	if outcome == KickOutcomeRules.PASS_OVERHIT:
		vertical *= 1.12
	elif outcome == KickOutcomeRules.PASS_UNDERHIT:
		vertical *= 0.72
	ball.velocity.set_values(ball.velocity.x, ball.velocity.y, vertical)
	if pass_type == "カーブパス":
		var midpoint: Array = PlaneMath.lerp_point(owner_point, destination, 0.5)
		var curve_side: float = -1.0 if closest != null and closest.position.y > (midpoint[1] as float) else 1.0
		var curve_error: float = rng.call("gauss", 0.0, (1.0 - pass_accuracy) * 18.0 * error_factor) as float
		ball.curve_acceleration = curve_side * clampf(18.0 + passing * 44.0 + curve_error, 8.0, 72.0)
	state.decision_timer = rng.call("uniform", 0.35, 0.7) as float
