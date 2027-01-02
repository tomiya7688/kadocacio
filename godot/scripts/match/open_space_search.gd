# {
#   責務: [OpenSpaceSearch: 前方の5候補から、相手との間隔・味方との間隔・走路の被りで最も良い空き地を選びます（CarrySkillRules.open_space_targetと同じ結果）]
#   補足: [相手の近い6人の選抜と並べ替えを、配列の全体並べ替え・ラムダ無しで行います。候補ごとの評価の順と乱数の消費順は元の関数と同じです]
# }
class_name OpenSpaceSearch
extends RefCounted
## 空き地の候補探索の補助です。結果は CarrySkillRules.open_space_target と同じです。

const CANDIDATE_OFFSETS: Array = [[1.0, -1.0], [1.0, 1.0], [0.65, -1.45], [0.65, 1.45], [1.35, 0.0]]
const CLAIM_COMMANDS: Array[String] = ["SUPPORT", "TRIANGLE_SUPPORT", "OVERLAP", "DIAGONAL_RUN", "RUN_INTO_SPACE"]


# {
#   責務: [find: 起点から前方の5候補を評価し、最も良い空き地の点を返します]
#   処理: [1: 起点に近い相手6人を、距離の二乗の順（同値は名簿順）で選抜する; 2: 味方（本人と退場者を除く）を集める; 3: 候補を場内へ丸め、相手・味方との間隔と味方の狙いから評価を作り、知性に応じたぶれを加える（乱数を候補ごとに1回消費）; 4: 最大を返す（同値は先）]
#   引数: [state: 試合状態; player: 選手; origin: 起点[x,y]; forward: 前方の距離; rng: 試合専用乱数]
#   戻り値: [Array: 空き地の点[x,y]]
# }
static func find(state: MatchState, player: PlayerState, origin: Array, forward: float, rng: Object) -> Array:
	var rect: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var field_left: float = rect[0] as float
	var field_top: float = rect[1] as float
	var field_right: float = field_left + (rect[2] as float)
	var field_bottom: float = field_top + (rect[3] as float)
	var origin_x: float = origin[0] as float
	var origin_y: float = origin[1] as float
	var close: Array = []
	var close_keys: Array = []
	for opponent: PlayerState in (state.away if player.identity.begins_with("HOME:") else state.home).players:
		if opponent.sent_off:
			continue
		var dx: float = opponent.position.x - origin_x
		var dy: float = opponent.position.y - origin_y
		NearestRanking.insert_nearest(close, close_keys, opponent, dx * dx + dy * dy, 6)
	var teammates: Array = []
	for teammate: PlayerState in PassDecisionSystem.team_of(state, player).players:
		if teammate != player and not teammate.sent_off:
			teammates.append(teammate)
	var intelligence: float = PlayerBodySystem.effective_intelligence(player)
	var run_quality: float = TackleSystem.behavior_quality(player, "run_into_space", "DashSpeed")
	var best_score: float = -INF
	var best_point: Array = []
	for pair: Array in CANDIDATE_OFFSETS:
		var candidate: Array = [origin_x + player.direction * forward * (pair[0] as float), origin_y + 68.0 * (pair[1] as float)]
		candidate[0] = clampf(candidate[0] as float, field_left + 24.0, field_right - 24.0)
		candidate[1] = clampf(candidate[1] as float, field_top + 24.0, field_bottom - 24.0)
		var candidate_x: float = candidate[0] as float
		var candidate_y: float = candidate[1] as float
		var openness: float = 160.0
		var first: bool = true
		for opponent: PlayerState in close:
			var gap: float = sqrt((candidate_x - opponent.position.x) * (candidate_x - opponent.position.x) + (candidate_y - opponent.position.y) * (candidate_y - opponent.position.y))  # PlaneMath.distance の展開
			if first or gap < openness:
				openness = gap
				first = false
		var friendly_clearance: float = 180.0
		first = true
		for teammate: PlayerState in teammates:
			var gap: float = sqrt((candidate_x - teammate.position.x) * (candidate_x - teammate.position.x) + (candidate_y - teammate.position.y) * (candidate_y - teammate.position.y))  # PlaneMath.distance の展開
			if first or gap < friendly_clearance:
				friendly_clearance = gap
				first = false
		var target_claims: int = 0
		for teammate: PlayerState in teammates:
			# PlaneMath.distance の展開
			if sqrt((teammate.target.x - candidate_x) * (teammate.target.x - candidate_x) + (teammate.target.y - candidate_y) * (teammate.target.y - candidate_y)) < 96.0 \
					and teammate.body.action_command in CLAIM_COMMANDS:
				target_claims += 1
		var progress: float = PassDecisionSystem.team_progress(player.direction, candidate_x)
		var score: float = openness * (0.58 + run_quality * 0.54) + progress * 70.0
		score += clampf(friendly_clearance, 0.0, 170.0) * (0.24 + intelligence * 0.20)
		score -= float(target_claims) * (42.0 + intelligence * 48.0)
		score = IntelligenceRules.perceived_utility(score, intelligence, rng, 38.0)
		if best_point.is_empty() or score > best_score:
			best_score = score
			best_point = candidate
	return best_point
