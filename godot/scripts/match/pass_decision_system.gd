# {
#   責務: [PassDecisionSystem: パス経路の評価・受け手の選択・パス種類の選択・オフサイド判定・GK配球・クリア目標の選択を行います]
#   補足: [Pythonの経路評価とパス選択の式と乱数消費順を移植しています。サイン連携を含めて移植済みで、近距離かつスキルを持たない出し手は発動を試みます（乱数を消費）。オフサイド再開（セットプレー）は#129で移植します。戦術のパス前進重みは呼出側が渡します]
# }
class_name PassDecisionSystem
extends RefCounted
## Pass route/target/keeper decisions ported from Match (#127).


# {
#   責務: [_field: 競技場の左・上・右・下を返します]
#   処理: [1: 契約の競技場から端を求める]
#   引数: []
#   戻り値: [Array: [left, top, right, bottom]]
# }
static func _field() -> Array:
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var left: float = field[0] as float
	var top: float = field[1] as float
	return [left, top, left + (field[2] as float), top + (field[3] as float)]


# {
#   責務: [team_of: 選手の所属チームを返します]
#   処理: [1: IDの接頭辞で判定]
#   引数: [state: 試合状態; player: 選手]
#   戻り値: [TeamState: 所属チーム]
# }
static func team_of(state: MatchState, player: PlayerState) -> TeamState:
	return state.home if player.identity.begins_with("HOME:") else state.away


# {
#   責務: [opponents_of: 退場していない相手選手を名簿順に返します]
#   処理: [1: 相手チームから退場者を除く]
#   引数: [state: 試合状態; player: 選手]
#   戻り値: [Array[PlayerState]: 相手選手]
# }
static func opponents_of(state: MatchState, player: PlayerState) -> Array[PlayerState]:
	var result: Array[PlayerState] = []
	for opponent: PlayerState in (state.away if player.identity.begins_with("HOME:") else state.home).players:
		if not opponent.sent_off:
			result.append(opponent)
	return result


# {
#   責務: [is_keeper: 選手がGKかを返します]
#   処理: [1: 配置のポジションで判定]
#   引数: [player: 選手]
#   戻り値: [bool: GKならtrue]
# }
static func is_keeper(player: PlayerState) -> bool:
	return (player.definition.slot as Array)[0] == "GK"


# {
#   責務: [dash_speed: 全力走の速さを返します]
#   処理: [1: 能力を0..1へ丸め; 2: Pythonのmovement_speed(DASH)の式]
#   引数: [ability: 能力]
#   戻り値: [float: 速さ]
# }
static func dash_speed(ability: float) -> float:
	return 36.0 + 164.0 * pow(clampf(ability, 0.0, 1.0), 1.30)


# {
#   責務: [_runner_speed: 疲労と会場補正を含む走速を返します]
#   処理: [1: 実効能力から走速; 2: 疲労と会場係数を掛ける]
#   引数: [player: 選手]
#   戻り値: [float: 速さ]
# }
static func _runner_speed(player: PlayerState) -> float:
	return dash_speed(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["DashSpeed"] as float))) \
		* PlayerBodySystem.fatigue_factor(player) * PlayerBodySystem.venue_factor(player)


# {
#   責務: [predicted_pass_destination: 受け手の動きを読んだパスの着地点を返します]
#   処理: [1: 見える速度を目標方向へ知性の分だけ寄せ; 2: 予測時間ぶん進めて競技場内へ丸める]
#   引数: [owner: 出し手; candidate: 受け手; flight_time: 滞空秒]
#   戻り値: [Array: 着地点[x,y]]
# }
static func predicted_pass_destination(owner: PlayerState, candidate: PlayerState, flight_time: float) -> Array:
	var field: Array = _field()
	var intelligence: float = PlayerBodySystem.effective_intelligence(owner)
	var visible: Array = PlaneMath.point_of(candidate.velocity)
	var desired: Array = PlaneMath.sub(PlaneMath.point_of(candidate.target), PlaneMath.point_of(candidate.position))
	if ((desired[0] as float) * (desired[0] as float) + (desired[1] as float) * (desired[1] as float)) > 4.0:  # PlaneMath.dot の展開
		var speed: float = dash_speed(PlayerBodySystem.effective_stat(candidate, (candidate.definition.normalized_stats["DashSpeed"] as float)))
		var desired_velocity: Array = PlaneMath.scale(PlaneMath.safe_normalize(desired), speed)
		visible = PlaneMath.lerp_point(visible, desired_velocity, 0.42 + intelligence * 0.30)
	var horizon: float = minf(1.45, flight_time) * (0.32 + intelligence * 0.66)
	var destination: Array = PlaneMath.add(PlaneMath.point_of(candidate.position), PlaneMath.scale(visible, horizon))
	return [clampf(destination[0] as float, (field[0] as float) + 24.0, (field[2] as float) - 24.0),
		clampf(destination[1] as float, (field[1] as float) + 28.0, (field[3] as float) - 28.0)]


# {
#   責務: [evaluate_pass_route: パス経路の着地点・滞空・危険・余裕を評価します]
#   処理: [1: 滞空と着地点を2回反復して推定; 2: 全相手のインターセプト危険とコース余裕を求め; 3: 受け手の到達余裕と外周余裕を求める]
#   引数: [state: 試合状態; owner: 出し手; candidate: 受け手]
#   戻り値: [Dictionary: destination・flight_time・interception_risk・receiver_margin・touchline_margin・lane_clearance・opponent_clearance]
# }
static func evaluate_pass_route(state: MatchState, owner: PlayerState, candidate: PlayerState) -> Dictionary:
	var field: Array = _field()
	var passing: float = PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["PassingTechnique"] as float))
	var kick_output: float = KickOutcomeRules.kick_power_output(PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["PassPower"] as float)))  # 展開: kick_power_output
	var owner_point: Array = PlaneMath.point_of(owner.position)
	var destination: Array = PlaneMath.point_of(candidate.position)
	var flight_time: float = 0.5
	for _iteration: int in 2:
		var distance: float = sqrt(((owner_point[0] as float) - (destination[0] as float)) * ((owner_point[0] as float) - (destination[0] as float)) + ((owner_point[1] as float) - (destination[1] as float)) * ((owner_point[1] as float) - (destination[1] as float)))  # PlaneMath.distance の展開
		var estimated_speed: float = clampf(150.0 + distance * 0.31 + kick_output * (95.0 + passing * 69.0), 175.0, 455.0)
		flight_time = maxf(0.16, distance / estimated_speed)
		destination = predicted_pass_destination(owner, candidate, flight_time)
	var lane: Array = PlaneMath.sub(destination, owner_point)
	var lane_length_sq: float = maxf(1.0, ((lane[0] as float) * (lane[0] as float) + (lane[1] as float) * (lane[1] as float)))  # PlaneMath.dot の展開
	var interception_risk: float = 0.0
	var lane_clearance: float = 180.0
	var opponent_clearance: float = 240.0
	for opponent: PlayerState in opponents_of(state, owner):
		var opponent_point: Array = PlaneMath.point_of(opponent.position)
		var lane_fraction: float = clampf((((opponent_point[0] as float) - (owner_point[0] as float)) * (lane[0] as float) + ((opponent_point[1] as float) - (owner_point[1] as float)) * (lane[1] as float)) / lane_length_sq, 0.04, 0.96)  # PlaneMath.dot の展開
		var intercept_point: Array = PlaneMath.add(owner_point, PlaneMath.scale(lane, lane_fraction))
		var opponent_time: float = sqrt(((opponent_point[0] as float) - (intercept_point[0] as float)) * ((opponent_point[0] as float) - (intercept_point[0] as float)) + ((opponent_point[1] as float) - (intercept_point[1] as float)) * ((opponent_point[1] as float) - (intercept_point[1] as float))) / maxf(35.0, _runner_speed(opponent))  # PlaneMath.distance の展開
		var ball_time: float = flight_time * lane_fraction
		var timing_risk: float = clampf((ball_time + 0.20 - opponent_time) / 0.62, 0.0, 1.0)
		var lane_distance: float = PlaneMath.lane_distance(opponent_point, owner_point, destination)
		lane_clearance = minf(lane_clearance, lane_distance)
		opponent_clearance = minf(opponent_clearance, sqrt(((opponent_point[0] as float) - (destination[0] as float)) * ((opponent_point[0] as float) - (destination[0] as float)) + ((opponent_point[1] as float) - (destination[1] as float)) * ((opponent_point[1] as float) - (destination[1] as float))))  # PlaneMath.distance の展開
		var lane_risk: float = clampf(1.0 - lane_distance / 72.0, 0.0, 1.0)
		interception_risk = maxf(interception_risk, timing_risk * 0.68 + lane_risk * 0.32)
	var receiver_time: float = sqrt((candidate.position.x - (destination[0] as float)) * (candidate.position.x - (destination[0] as float)) + (candidate.position.y - (destination[1] as float)) * (candidate.position.y - (destination[1] as float))) / maxf(35.0, _runner_speed(candidate))  # PlaneMath.distance の展開
	var touchline_margin: float = minf(minf((destination[0] as float) - (field[0] as float), (field[2] as float) - (destination[0] as float)),
		minf((destination[1] as float) - (field[1] as float), (field[3] as float) - (destination[1] as float)))
	return {"destination": destination, "flight_time": flight_time, "interception_risk": interception_risk, "receiver_margin": flight_time - receiver_time,
		"touchline_margin": touchline_margin, "lane_clearance": lane_clearance, "opponent_clearance": opponent_clearance}


# {
#   責務: [score_pass_candidate: 受け手候補の基礎評価を返します]
#   処理: [1: 前進・距離・守備者との間隔・コース余裕・受け手の信頼度を加え; 2: 長いパスと外周を補正; 3: 判断力に応じた乱数を加える]
#   引数: [owner: 出し手; candidate: 受け手; lane_clearance: コース余裕; nearest_opponent_distance: 最も近い相手との距離; forward_weight: 前進の重み; pass_power: キック出力; passing: パス技術; intelligence: 知性; decision: 判断値; direction: 出し手の攻撃方向; rng: 試合専用乱数]
#   戻り値: [float: 評価値]
#   副作用: [乱数を1回(uniform)消費します]
# }
static func score_pass_candidate(owner: PlayerState, candidate: PlayerState, lane_clearance: float, nearest_opponent_distance: float,
		forward_weight: float, pass_power: float, passing: float, intelligence: float, decision: float, direction: int, rng: Object) -> float:
	var field: Array = _field()
	var delta: Array = PlaneMath.sub(PlaneMath.point_of(candidate.position), PlaneMath.point_of(owner.position))
	var distance: float = sqrt((delta[0] as float) * (delta[0] as float) + (delta[1] as float) * (delta[1] as float))  # PlaneMath.length の展開
	var progress: float = (delta[0] as float) * direction
	var support: float = 1.0 if candidate.body.action_command in ["SUPPORT", "TRIANGLE_SUPPORT", "RECEIVE_PASS"] else 0.0
	var reliability: float = 0.34 + PlayerBodySystem.effective_intelligence(candidate) * 0.56 + support * 0.14
	var touchline_clearance: float = minf(candidate.position.y - (field[1] as float), (field[3] as float) - candidate.position.y)
	var base: float = progress * forward_weight - distance * 0.16
	base += nearest_opponent_distance * (0.28 + passing * 0.38)
	base += lane_clearance * (0.34 + decision * 0.34 + intelligence * 0.12)
	base += reliability * 72.0
	if distance > 165.0 and lane_clearance > 48.0:
		base += (distance - 165.0) * pass_power * passing * 0.12
	if touchline_clearance < 46.0:
		base -= (46.0 - touchline_clearance) * 0.66
	var span: float = 34.0 - decision * 24.0
	return base + (rng.call("uniform", -span, span) as float)


# {
#   責務: [receiver_continuation_value: 受け手が次に有効な行動を取れるかの浅い先読み値を返します]
#   処理: [1: 着地点に近い相手6人を選び; 2: 5方向の次の点の空き・コース余裕・前進を評価し; 3: 平均と最良を判断力で混ぜる]
#   引数: [state: 試合状態; owner: 出し手; candidate: 受け手; destination: 着地点[x,y]]
#   戻り値: [float: 評価値]
# }
static func receiver_continuation_value(state: MatchState, owner: PlayerState, candidate: PlayerState, destination: Array) -> float:
	var field: Array = _field()
	var direction: int = team_of(state, owner).direction
	var nearest: Array = []
	for opponent: PlayerState in opponents_of(state, owner):
		var delta: Array = PlaneMath.sub(PlaneMath.point_of(opponent.position), destination)
		nearest.append([((delta[0] as float) * (delta[0] as float) + (delta[1] as float) * (delta[1] as float)), opponent])  # PlaneMath.dot の展開
	# 距離の小さい順に並べ、同距離は名簿順のままにします（Pythonの安定ソートと同じ）。
	var indexed: Array = []
	for index: int in nearest.size():
		indexed.append([(nearest[index] as Array)[0], index, (nearest[index] as Array)[1]])
	indexed.sort_custom(func(a: Array, b: Array) -> bool: return (a[0] as float) < (b[0] as float) or ((a[0] as float) == (b[0] as float) and (a[1] as int) < (b[1] as int)))
	var close: Array[PlayerState] = []
	for entry: Array in indexed.slice(0, 6):
		close.append(entry[2] as PlayerState)
	var options: Array[float] = []
	for pair: Array in [[1.0, 0.0], [0.78, -1.0], [0.78, 1.0], [0.28, -1.35], [0.28, 1.35]]:
		var forward_scale: float = pair[0] as float
		var side_scale: float = pair[1] as float
		var next_point: Array = [clampf((destination[0] as float) + direction * 96.0 * forward_scale, (field[0] as float) + 24.0, (field[2] as float) - 24.0),
			clampf((destination[1] as float) + 72.0 * side_scale, (field[1] as float) + 28.0, (field[3] as float) - 28.0)]
		var openness: float = 180.0
		var lane_clearance: float = 145.0
		var first: bool = true
		for opponent: PlayerState in close:
			var opponent_point: Array = PlaneMath.point_of(opponent.position)
			var gap: float = sqrt(((next_point[0] as float) - (opponent_point[0] as float)) * ((next_point[0] as float) - (opponent_point[0] as float)) + ((next_point[1] as float) - (opponent_point[1] as float)) * ((next_point[1] as float) - (opponent_point[1] as float)))  # PlaneMath.distance の展開
			var lane_gap: float = PlaneMath.lane_distance(opponent_point, destination, next_point)
			if first:
				openness = gap
				lane_clearance = lane_gap
				first = false
			else:
				openness = minf(openness, gap)
				lane_clearance = minf(lane_clearance, lane_gap)
		var progress: float = clampf(((next_point[0] as float) - (destination[0] as float)) * direction / 96.0, -0.2, 1.0)
		options.append(clampf(openness / 175.0, 0.0, 1.0) * 0.55 + clampf(lane_clearance / 118.0, 0.0, 1.0) * 0.27 + maxf(0.0, progress) * 0.18)
	var receiver_skill: float = PlayerBodySystem.effective_stat(candidate, (candidate.definition.normalized_stats["PassingTechnique"] as float)) * 0.42 \
		+ PlayerBodySystem.effective_stat(candidate, (candidate.definition.normalized_stats["DribbleTechnique"] as float)) * 0.34 \
		+ PlayerBodySystem.effective_intelligence(candidate) * 0.24
	var awareness: float = IntelligenceRules.blended_judgment(receiver_skill, PlayerBodySystem.effective_intelligence(owner), 0.46)
	var total: float = 0.0
	var best: float = -INF
	for value: float in options:
		total += value
		best = maxf(best, value)
	var average: float = total / float(options.size())
	return average + (best - average) * (0.18 + awareness * 0.76)


# {
#   責務: [choose_pass_target: 評価の最も高い受け手と経路を選びます]
#   処理: [1: GK・退場者・自分を除く候補を集め; 2: 距離範囲内の候補を経路評価と各補正で採点し; 3: 最良を選び、知性が高く危険が大きければ見送る]
#   引数: [state: 試合状態; owner: 出し手; tactical_pass_forward: 戦術のパス前進重み（戦術の混合は呼出側）; rng: 試合専用乱数]
#   戻り値: [Dictionary: {"target": PlayerState（なければnull）, "route": Dictionary（なければ空）}]
#   副作用: [候補ごとに乱数を1回消費します]
# }
static func choose_pass_target(state: MatchState, owner: PlayerState, tactical_pass_forward: float, rng: Object) -> Dictionary:
	var team: TeamState = team_of(state, owner)
	var candidates: Array[PlayerState] = []
	for player: PlayerState in team.players:
		if player != owner and not is_keeper(player) and not player.sent_off:
			candidates.append(player)
	if candidates.is_empty():
		return {"target": null, "route": {}}
	var forward_weight: float = tactical_pass_forward * (0.82 + owner.confidence * 0.36)
	var kick_output: float = KickOutcomeRules.kick_power_output(PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["PassPower"] as float)))
	var passing: float = PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["PassingTechnique"] as float))  # 展開: kick_power_output
	var intelligence: float = PlayerBodySystem.effective_intelligence(owner)
	var decision: float = IntelligenceRules.blended_judgment(passing, intelligence, 0.68)
	var max_distance: float = 150.0 + kick_output * (105.0 + passing * 150.0) + decision * 70.0 + intelligence * 32.0
	var owner_point: Array = PlaneMath.point_of(owner.position)
	var best_player: PlayerState = null
	var best_score: float = -9999.0
	var best_route: Dictionary = {}
	# 判断の表（パスの組）は試合の開始時に作った表を引くだけです。入力が無いチームは表が無く、係数は1.0です。
	var judgement: JudgementTable = JudgementTable.of(team)
	for candidate: PlayerState in candidates:
		var distance: float = sqrt((candidate.position.x - (owner_point[0] as float)) * (candidate.position.x - (owner_point[0] as float)) + (candidate.position.y - (owner_point[1] as float)) * (candidate.position.y - (owner_point[1] as float)))  # PlaneMath.distance の展開
		if distance < 42.0 or distance > max_distance:
			continue
		var route: Dictionary = evaluate_pass_route(state, owner, candidate)
		var score: float = score_pass_candidate(owner, candidate, route["lane_clearance"] as float, route["opponent_clearance"] as float,
			forward_weight, kick_output, passing, intelligence, decision, team.direction, rng)
		var awareness: float = 0.28 + intelligence * 0.72
		score -= (route["interception_risk"] as float) * (78.0 + awareness * 220.0)
		if (route["receiver_margin"] as float) < -0.08:
			score -= absf((route["receiver_margin"] as float) + 0.08) * (42.0 + intelligence * 92.0)
		else:
			score += minf(0.55, route["receiver_margin"] as float) * (18.0 + intelligence * 30.0)
		if (route["touchline_margin"] as float) < 60.0:
			score -= (60.0 - (route["touchline_margin"] as float)) * (0.24 + intelligence * 0.54)
		var density: int = 0
		for teammate: PlayerState in candidates:
			if teammate != candidate and (PlaneMath.distance(PlaneMath.point_of(teammate.position), route["destination"] as Array) < 96.0
					or PlaneMath.distance(PlaneMath.point_of(teammate.target), route["destination"] as Array) < 82.0):
				density += 1
		score -= float(density) * (14.0 + intelligence * 38.0)
		if candidate.body.action_command in ["LOSE_MARK", "DIAGONAL_RUN", "RUN_INTO_SPACE", "CREATE_PASS_LANE"]:
			score += 10.0 + intelligence * 18.0
		var continuation: float = receiver_continuation_value(state, owner, candidate, route["destination"] as Array)
		score += continuation * (18.0 + intelligence * 66.0 + decision * 24.0)
		# 判断の係数（パスの受け手）を候補の評価へ掛けます（係数が1.0なら変えません）。
		if judgement != null:
			var pass_factor: float = judgement.pass_factor_of(owner, candidate)
			if pass_factor != 1.0:
				score = JudgementMultipliers.apply(score, pass_factor)
		if score > best_score:
			best_score = score
			best_player = candidate
			best_route = route
	if not best_route.is_empty() and PlayerBodySystem.effective_intelligence(owner) > 0.58 \
			and (best_route["interception_risk"] as float) > 0.86 - PlayerBodySystem.effective_intelligence(owner) * 0.18:
		return {"target": null, "route": {}}
	return {"target": best_player, "route": best_route}


# {
#   責務: [pass_command: パスの種類（クロス・スルー・通常）を決めます]
#   処理: [1: 縦位置が外側で前進が大きければクロス; 2: 前進と距離が大きければスルー; 3: それ以外は通常]
#   引数: [owner: 出し手; target: 受け手; direction: 攻撃方向]
#   戻り値: [String: コマンド名]
# }
static func pass_command(owner: PlayerState, target: PlayerState, direction: int) -> String:
	var field: Array = MatchProtocol.values()["kernel"]["field"] as Array
	var forward_progress: float = (target.position.x - owner.position.x) * direction
	var distance: float = sqrt((owner.position.x - target.position.x) * (owner.position.x - target.position.x) + (owner.position.y - target.position.y) * (owner.position.y - target.position.y))  # PlaneMath.distance の展開
	var center_y: float = (field[1] as float) + floorf((field[3] as float) / 2.0)
	if absf(owner.position.y - center_y) > (field[3] as float) * 0.30 and forward_progress > 80.0:
		return "CROSS"
	if forward_progress > 150.0 and distance > 180.0:
		return "THROUGH_PASS"
	return "PASS"


# {
#   責務: [pass_ball: パスのキックを予約し受け手に受ける行動を発行します]
#   処理: [1: 経路を評価（渡されなければ）; 2: パスの種類を決め; 3: キックを予約; 4: 成功したら受け手へ受ける行動を発行]
#   引数: [state: 試合状態; owner: 出し手; target: 受け手; rng: 試合専用乱数; route: 経路評価（空なら評価）]
#   戻り値: [bool: 予約できたらtrue]
#   副作用: [近距離でスキルを持たない時はサイン連携の発動を試みます（乱数を消費）]
# }
static func pass_ball(state: MatchState, owner: PlayerState, target: PlayerState, rng: Object, route: Dictionary = {}) -> bool:
	var used: Dictionary = route if not route.is_empty() else evaluate_pass_route(state, owner, target)
	var distance: float = sqrt((owner.position.x - target.position.x) * (owner.position.x - target.position.x) + (owner.position.y - target.position.y) * (owner.position.y - target.position.y))  # PlaneMath.distance の展開
	if owner.body.skill_command == "IDLE" and distance <= 310.0:
		var facing: float = 0.38
		if target.body.action_command in ["SUPPORT", "TRIANGLE_SUPPORT", "RECEIVE_PASS"]:
			facing += 0.24
		var eye_execution: float = IntelligenceRules.blended_judgment(
			PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["PassingTechnique"] as float)) * 0.55
			+ PlayerBodySystem.effective_stat(target, (target.definition.normalized_stats["TrapTechnique"] as float)) * 0.45,
			PlayerBodySystem.effective_intelligence(owner), 0.68)
		SkillSystem.try_activate(state, owner, "サイン連携", facing, eye_execution, rng, PlayerBodySystem.kick_contact_time(owner) + 0.62)
	var command: String = pass_command(owner, target, team_of(state, owner).direction)
	if PendingKickSystem.begin(state, owner, command, target, used["destination"] as Array):
		PlayerBodySystem.issue_action(target, "RECEIVE_PASS", used["destination"] as Array,
			PlayerBodySystem.kick_contact_time(owner) + (used["flight_time"] as float) + 0.25, true)
		return true
	return false


# {
#   責務: [team_progress: 世界のx座標がチームの攻撃進行で何割かを返します]
#   処理: [1: 攻撃方向に応じて左右から割る]
#   引数: [direction: 攻撃方向; world_x: x座標]
#   戻り値: [float: 0..1付近の進行度]
# }
static func team_progress(direction: int, world_x: float) -> float:
	var field: Array = _field()
	var width: float = (field[2] as float) - (field[0] as float)
	return (world_x - (field[0] as float)) / width if direction == 1 else ((field[2] as float) - world_x) / width


# {
#   責務: [offside_line: 攻撃側から見た守備ラインのx座標を返します]
#   処理: [1: 退場していない相手のx座標を最後尾順に並べ; 2: 2番目の位置を返す。相手が足りなければ端]
#   引数: [state: 試合状態; attacking: 攻撃チーム]
#   戻り値: [float: ラインのx座標]
# }
static func offside_line(state: MatchState, attacking: TeamState) -> float:
	var field: Array = _field()
	var xs: Array[float] = []
	for player: PlayerState in (state.away if attacking == state.home else state.home).players:
		if not player.sent_off:
			xs.append(player.position.x)
	if xs.is_empty():
		return field[0] as float if attacking.direction == 1 else field[2] as float
	xs.sort()
	if attacking.direction == 1:
		xs.reverse()
	if xs.size() < 2:
		return xs[0]
	return xs[1]


# {
#   責務: [is_offside_pass: パスが受け手のオフサイドになるかを判定します]
#   処理: [1: 味方でない・GK・退場・前進なし・自陣半分は反則なし; 2: 守備ラインを越えているかを判定]
#   引数: [state: 試合状態; owner: 出し手; target: 受け手]
#   戻り値: [bool: オフサイドならtrue]
# }
static func is_offside_pass(state: MatchState, owner: PlayerState, target: PlayerState) -> bool:
	var team: TeamState = team_of(state, owner)
	if team != team_of(state, target) or is_keeper(owner) or is_keeper(target) or target.sent_off or target == owner:
		return false
	if (target.position.x - owner.position.x) * team.direction <= 0.0:
		return false
	if team_progress(team.direction, target.position.x) <= 0.50:
		return false
	var line: float = offside_line(state, team)
	if team.direction == 1:
		return target.position.x > line and target.position.x > owner.position.x
	return target.position.x < line and target.position.x < owner.position.x


# {
#   責務: [choose_no_look_target: ノールックパスの受け手を選びます]
#   処理: [1: 近距離で前進の小さい味方を候補にし; 2: 相手との間隔・横幅から採点してぶれを加え; 3: 最良を返す]
#   引数: [state: 試合状態; owner: 出し手; rng: 試合専用乱数]
#   戻り値: [PlayerState: 受け手。候補がなければnull]
#   副作用: [候補ごとに乱数を1回消費します]
# }
static func choose_no_look_target(state: MatchState, owner: PlayerState, rng: Object) -> PlayerState:
	var team: TeamState = team_of(state, owner)
	var opponents: Array[PlayerState] = opponents_of(state, owner)
	var intelligence: float = PlayerBodySystem.effective_intelligence(owner)
	var best: PlayerState = null
	var best_score: float = -INF
	for candidate: PlayerState in team.players:
		if candidate == owner or candidate.sent_off:
			continue
		var delta: Array = PlaneMath.sub(PlaneMath.point_of(candidate.position), PlaneMath.point_of(owner.position))
		var distance: float = sqrt((delta[0] as float) * (delta[0] as float) + (delta[1] as float) * (delta[1] as float))  # PlaneMath.length の展開
		var progress: float = (delta[0] as float) * team.direction
		if distance < 42.0 or distance > 300.0 or progress > 90.0:
			continue
		var openness: float = _nearest(candidate.position, opponents, 160.0)
		var score: float = openness * 0.68 + absf(delta[1] as float) * 0.20 - absf(progress) * 0.06 - distance * 0.08
		score = IntelligenceRules.perceived_utility(score, intelligence, rng, 34.0)
		if best == null or score > best_score:
			best = candidate
			best_score = score
	return best


# {
#   責務: [_nearest: 点から選手群への最短距離を返します]
#   処理: [1: 群が空なら既定値; 2: 最小距離]
#   引数: [point: 点; players: 選手群; fallback: 空の時の既定値]
#   戻り値: [float: 最短距離]
# }
static func _nearest(point: SimulationCoordinate, players: Array[PlayerState], fallback: float) -> float:
	var result: float = fallback
	var first: bool = true
	for player: PlayerState in players:
		var gap: float = sqrt((point.x - player.position.x) * (point.x - player.position.x) + (point.y - player.position.y) * (point.y - player.position.y))  # PlaneMath.distance の展開
		if first or gap < result:
			result = gap
			first = false
	return result


# {
#   責務: [choose_corner_counter_target: 守備側のコーナークリアを味方への反撃に変える受け手を選びます]
#   処理: [1: コーナー局面の守備側でなければ無し; 2: 確率で見送り; 3: 候補を相手との間隔・前進・足の速さ・スペース走で採点して最良を返す]
#   引数: [state: 試合状態; owner: 蹴る選手; counter_players: 反撃候補の選手群; phase_timer: コーナー局面の残り秒; defending_side: 守備側の名前（HOME/AWAY、なければ空）; rng: 試合専用乱数]
#   戻り値: [PlayerState: 受け手。なければnull]
#   副作用: [判定で乱数を1回、候補ごとに1回消費します]
# }
static func choose_corner_counter_target(state: MatchState, owner: PlayerState, counter_players: Array[PlayerState], phase_timer: float,
		defending_side: String, rng: Object) -> PlayerState:
	var team: TeamState = team_of(state, owner)
	if phase_timer <= 0.0 or team.side != defending_side:
		return null
	var candidates: Array[PlayerState] = []
	for player: PlayerState in counter_players:
		if not player.sent_off and player != owner:
			candidates.append(player)
	if candidates.is_empty():
		return null
	var intelligence: float = PlayerBodySystem.effective_intelligence(owner)
	var passing: float = PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["PassingTechnique"] as float))
	var bonus: float = 0.10 if team.tactic in ["ATTACK", "ULTRA_ATTACK"] else 0.0
	if (rng.call("random") as float) >= clampf(0.24 + intelligence * 0.34 + passing * 0.18 + bonus, 0.24, 0.82):
		return null
	var opponents: Array[PlayerState] = opponents_of(state, owner)
	var best: PlayerState = null
	var best_score: float = -9999.0
	for candidate: PlayerState in candidates:
		var openness: float = _nearest(candidate.position, opponents, 180.0)
		var progress: float = (candidate.position.x - owner.position.x) * team.direction
		var distance: float = sqrt((owner.position.x - candidate.position.x) * (owner.position.x - candidate.position.x) + (owner.position.y - candidate.position.y) * (owner.position.y - candidate.position.y))  # PlaneMath.distance の展開
		var score: float = openness * 0.64 + progress * 0.22 - distance * 0.035
		score += PlayerBodySystem.effective_stat(candidate, (candidate.definition.normalized_stats["DashSpeed"] as float)) * 58.0
		score += PlayerBodySystem.behavior(candidate, "run_into_space") * 34.0
		score = IntelligenceRules.perceived_utility(score, intelligence, rng, 34.0)
		if score > best_score:
			best_score = score
			best = candidate
	return best


# {
#   責務: [clear_ball: クリアのキックを予約します]
#   処理: [1: 反撃の受け手を選び; 2: 着地点を決め; 3: キックを予約]
#   引数: [state: 試合状態; owner: 蹴る選手; counter_players: 反撃候補; phase_timer: コーナー局面の残り秒; defending_side: 守備側の名前; rng: 試合専用乱数]
#   戻り値: [bool: 予約できたらtrue]
# }
static func clear_ball(state: MatchState, owner: PlayerState, counter_players: Array[PlayerState], phase_timer: float, defending_side: String, rng: Object) -> bool:
	var target: PlayerState = choose_corner_counter_target(state, owner, counter_players, phase_timer, defending_side, rng)
	return PendingKickSystem.begin(state, owner, "CLEAR", target, ClearReleaseSystem.destination(state, owner, target, rng))


# {
#   責務: [plan_combination_run: パスを出した選手の次の動き（連携走）を一つ計画します]
#   処理: [1: GK・退場者は何もしない; 2: 前方の3点を相手との間隔・受け手との間隔・前進で採点しぶれを加え; 3: 最良の点・品質・持続を選手へ設定して行動拘束を外す]
#   引数: [state: 試合状態; passer: 出し手; receiver: 受け手; destination: 着地点[x,y]; flight_time: 滞空秒; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [出し手の連携走の状態と行動拘束秒・乱数（候補3回）を更新します]
# }
static func plan_combination_run(state: MatchState, passer: PlayerState, receiver: PlayerState, destination: Array, flight_time: float, rng: Object) -> void:
	if is_keeper(passer) or passer.sent_off:
		return
	var field: Array = _field()
	var team: TeamState = team_of(state, passer)
	var intelligence: float = PlayerBodySystem.effective_intelligence(passer)
	var passing: float = PlayerBodySystem.effective_stat(passer, (passer.definition.normalized_stats["PassingTechnique"] as float))
	var support: float = PlayerBodySystem.effective_stat(passer, PlayerBodySystem.behavior(passer, "support"))
	var quality: float = clampf(passing * 0.34 + support * 0.24 + intelligence * 0.42, 0.0, 1.0)
	var opponents: Array[PlayerState] = opponents_of(state, passer)
	var forward: float = 54.0 + quality * 96.0
	var best_point: Array = []
	var best_score: float = -INF
	for side: float in [-1.0, 0.0, 1.0]:
		var candidate: Array = [clampf((destination[0] as float) + team.direction * forward, (field[0] as float) + 24.0, (field[2] as float) - 24.0),
			clampf((destination[1] as float) + side * (54.0 + quality * 42.0), (field[1] as float) + 28.0, (field[3] as float) - 28.0)]
		var openness: float = 180.0
		var first: bool = true
		for opponent: PlayerState in opponents:
			var gap: float = sqrt(((candidate[0] as float) - opponent.position.x) * ((candidate[0] as float) - opponent.position.x) + ((candidate[1] as float) - opponent.position.y) * ((candidate[1] as float) - opponent.position.y))  # PlaneMath.distance の展開
			if first or gap < openness:
				openness = gap
				first = false
		var spacing: float = sqrt(((candidate[0] as float) - receiver.position.x) * ((candidate[0] as float) - receiver.position.x) + ((candidate[1] as float) - receiver.position.y) * ((candidate[1] as float) - receiver.position.y))  # PlaneMath.distance の展開
		var progress: float = team_progress(team.direction, candidate[0] as float)
		var score: float = openness * (0.52 + quality * 0.42) + clampf(spacing, 45.0, 165.0) * 0.16 + progress * (34.0 + intelligence * 42.0)
		score = IntelligenceRules.perceived_utility(score, intelligence, rng, 32.0)
		if best_point.is_empty() or score > best_score:
			best_point = candidate
			best_score = score
	var body: PlayerBodyState = passer.body
	body.combination_partner = receiver
	body.combination_target.set_values(best_point[0] as float, best_point[1] as float)
	body.combination_quality = quality
	body.combination_timer = maxf(0.8, flight_time + 1.35 + intelligence * 0.45)
	body.action_timer = 0.0
