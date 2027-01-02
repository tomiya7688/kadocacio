# {
#   責務: [OffBallSystem: ボールを持たない選手の攻撃側の判断（サポート・三角形・マーク外し・オーバーラップ・斜めのラン・空いた場所へのラン・ゴール前の待機と関連スキル）と、判断の間引き・ゴール付近の切迫度を扱います]
#   補足: [Pythonのscripts/match/match_engine.pyのgoal_event_urgency・cached_off_ball_decision・attacking_support_context・support_location_value・spread_attacking_target・choose_attacking_run・most_alert_opponentと同じ式・順序・乱数消費順です。Pythonのgoal_event_urgencyの移動中キャッシュは、同じ刻みの中でボールが動かないため再計算と同じ値になり、持ちません]
# }
class_name OffBallSystem
extends RefCounted
## Off-ball attacking decisions ported from Match.choose_attacking_run (#130).

const GOAL_HALF_HEIGHT: float = 76.0
const OVERLOAD: String = "オーバーロード"
const BACKLINE_HUNTER: String = "背後の狩人"
const SUPPORT_COMMANDS: Array[String] = ["SUPPORT", "TRIANGLE_SUPPORT", "CREATE_PASS_LANE"]
const INTENSE_RUNS: Array[String] = ["LOSE_MARK", "OVERLAP", "DIAGONAL_RUN", "RUN_INTO_SPACE"]


# {
#   責務: [_clamp: Pythonのclamp（max(下限, min(上限, 値))）と同じ丸めを行います]
#   処理: [1: 上限と値の小さい方を取り; 2: 下限との大きい方を返す]
#   引数: [value: 値; low: 下限; high: 上限]
#   戻り値: [float: 丸めた値]
# }
static func _clamp(value: float, low: float, high: float) -> float:
	return maxf(low, minf(high, value))


# {
#   責務: [field: 競技場の端と中央を返します]
#   処理: [1: 契約のfieldから左・上・右・下・中央x・中央y（Pythonの整数の中央）を作る]
#   引数: []
#   戻り値: [Array: [left, top, right, bottom, centerx, centery, height]]
# }
static func field() -> Array:
	var rect: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var left: float = rect[0] as float
	var top: float = rect[1] as float
	var width: float = rect[2] as float
	var height: float = rect[3] as float
	return [left, top, left + width, top + height, left + floorf(width / 2.0), top + floorf(height / 2.0), height]


# {
#   責務: [role: 選手の配置上の役割（GK・DF・MF・FW）を返します]
#   処理: [1: 配置の先頭要素を返す]
#   引数: [player: 選手]
#   戻り値: [String: 役割]
# }
static func role(player: PlayerState) -> String:
	return (player.definition.slot as Array)[0] as String


# {
#   責務: [distance: 二人の選手の距離を返します]
#   処理: [1: 位置の差の長さ]
#   引数: [a: 選手; b: 選手]
#   戻り値: [float: 距離]
# }
static func distance(a: PlayerState, b: PlayerState) -> float:
	return sqrt((a.position.x - b.position.x) * (a.position.x - b.position.x) + (a.position.y - b.position.y) * (a.position.y - b.position.y))  # PlaneMath.distance の展開


# {
#   責務: [distance_squared: 選手の位置から点までの距離の二乗を返します（Pythonのdistance_squared_to）]
#   処理: [1: 差の内積]
#   引数: [player: 選手; point: 点[x,y]]
#   戻り値: [float: 距離の二乗]
# }
static func distance_squared(player: PlayerState, point: Array) -> float:
	var delta: Array = PlaneMath.sub(PlaneMath.point_of(player.position), point)
	return ((delta[0] as float) * (delta[0] as float) + (delta[1] as float) * (delta[1] as float))  # PlaneMath.dot の展開


# {
#   責務: [stable_sort: 鍵の小さい順に安定して並べます（Pythonのsortedと同じく同値は元の順）]
#   処理: [1: [鍵, 元の順, 値]を作り; 2: 鍵・元の順で並べ; 3: 値だけを返す]
#   引数: [items: 並べる値; keys: 各値の鍵（同じ長さ）]
#   戻り値: [Array: 並べた値]
# }
static func stable_sort(items: Array, keys: Array) -> Array:
	var rows: Array = []
	for index: int in items.size():
		rows.append([keys[index] as float, index, items[index]])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return (a[0] as float) < (b[0] as float) or ((a[0] as float) == (b[0] as float) and (a[1] as int) < (b[1] as int)))
	var result: Array = []
	for row: Array in rows:
		result.append(row[2])
	return result


# {
#   責務: [lerp_point: pygameのVector2.lerpと同じ式（a*(1-t)+b*t）で二点を補間します]
#   処理: [1: 各軸でa*(1-t)+b*tを求める]
#   引数: [a: 始点[x,y]; b: 終点[x,y]; t: 割合]
#   戻り値: [Array: 補間点[x,y]]
#   補足: [PlaneMath.lerp_pointのa+(b-a)*tとは丸めが異なるため、Pythonと一致させる箇所ではこちらを使います]
# }
static func lerp_point(a: Array, b: Array, t: float) -> Array:
	return [(a[0] as float) * (1.0 - t) + (b[0] as float) * t, (a[1] as float) * (1.0 - t) + (b[1] as float) * t]


# {
#   責務: [goal_event_urgency: 点の周り（省略時はボール）の攻撃側と守備側のゴールの切迫度を返します]
#   処理: [1: goal_urgency_baseで選手に依らない共通部分を求める; 2: goal_urgency_for_playerで選手を指定したら到達しやすさを掛けて加点を足し、0..1へ丸める]
#   引数: [state: 試合状態; team: チーム; point: 点[x,y]（nullならボール）; player: 選手（nullなら到達しやすさを掛けない）]
#   戻り値: [Array: [攻撃の切迫度, 守備の切迫度]]
#   補足: [スタミナに依存しません。乱数は使いません]
# }
static func goal_event_urgency(state: MatchState, team: TeamState, point: Variant = null, player: PlayerState = null) -> Array:
	var at: Array = [state.ball.position.x, state.ball.position.y] if point == null else point as Array
	return goal_urgency_for_player(goal_urgency_base(state, team, point), at, player)


# {
#   責務: [goal_urgency_base: 点の周り（省略時はボール）のゴールの切迫度のうち、選手の到達しやすさを掛ける前の共通部分を求めます]
#   処理: [1: 中央からの横ずれで中央度を求め; 2: 相手ゴールと自ゴールへの近さに中央度を掛け; 3: 保持者がいなくボールが動いていれば向きに応じた加点を求める]
#   引数: [state: 試合状態; team: チーム; point: 点[x,y]（nullならボール）]
#   戻り値: [Array: [攻撃の近さ, 守備の近さ, 攻撃の加点, 守備の加点]]
#   補足: [同じ試合の同じボール状態なら何度求めても同じ値です。乱数は使いません]
# }
static func goal_urgency_base(state: MatchState, team: TeamState, point: Variant = null) -> Array:
	var f: Array = field()
	var at: Array = [state.ball.position.x, state.ball.position.y] if point == null else point as Array
	var own_goal_x: float = (f[0] as float) if team.direction == 1 else (f[2] as float)
	var opponent_goal_x: float = (f[2] as float) if team.direction == 1 else (f[0] as float)
	var lateral: float = absf((at[1] as float) - (f[5] as float))
	var centrality: float = (maxf(0.0, minf(1.0, float(1.0 - maxf(0.0, lateral - GOAL_HALF_HEIGHT * 0.55) / 235.0))))
	var attacking: float = (maxf(0.0, minf(1.0, float(1.0 - absf((at[0] as float) - opponent_goal_x) / 490.0)))) * centrality
	var defending: float = (maxf(0.0, minf(1.0, float(1.0 - absf((at[0] as float) - own_goal_x) / 490.0)))) * centrality  # 展開: _clamp
	var attack_bonus: float = 0.0
	var defense_bonus: float = 0.0
	var vx: float = state.ball.velocity.x
	var vy: float = state.ball.velocity.y
	if state.ball.owner == null and vx * vx + vy * vy > 1.0:
		attack_bonus = 0.10 if vx * team.direction > 0 else 0.0
		defense_bonus = 0.14 if vx * team.direction < 0 else 0.0
	return [attacking, defending, attack_bonus, defense_bonus]


# {
#   責務: [goal_urgency_for_player: goal_urgency_baseの結果に選手の到達しやすさを掛け、加点を足して0..1へ丸めます]
#   処理: [1: 選手を指定したら、選手の位置と点の距離から到達しやすさを求めて攻撃・守備の近さに掛ける; 2: 加点を足して0..1へ丸める]
#   引数: [base: goal_urgency_baseの戻り値; at: 点[x,y]（到達しやすさの基準）; player: 選手（nullなら到達しやすさを掛けない）]
#   戻り値: [Array: [攻撃の切迫度, 守備の切迫度]]
#   補足: [goal_event_urgencyと同じ式と演算順で、結果のビットが一致します]
# }
static func goal_urgency_for_player(base: Array, at: Array, player: PlayerState) -> Array:
	var attacking: float = base[0] as float
	var defending: float = base[1] as float
	if player != null:
		# 展開: _clamp
		var reachable: float = (maxf(0.12, minf(1.0, float(1.10 - sqrt((player.position.x - (at[0] as float)) * (player.position.x - (at[0] as float)) + (player.position.y - (at[1] as float)) * (player.position.y - (at[1] as float))) / 660.0))))  # PlaneMath.distance の展開
		attacking *= reachable
		defending *= reachable
	return [(maxf(0.0, minf(1.0, float(attacking + (base[2] as float))))), (maxf(0.0, minf(1.0, float(defending + (base[3] as float)))))]  # 展開: _clamp


# {
#   責務: [reuse_cached_decision: 再判断の残り秒が正で前回と同じ保持者なら、前回の判断の複製を返します（判断を呼ばないので乱数も使わず、呼出しの無名関数も作らせません）]
#   処理: [1: 前回の文脈の保持者（2番目の要素）が同じかを確かめる; 2: 残り秒が正で同じなら前回の行動・目標・移動を返す; 3: それ以外は空の配列を返す]
#   引数: [player: 選手; context: [種別, 保持者のインスタンスID（選手同士の参照の循環を避けるため）, 付加値]]
#   戻り値: [Array: [行動, 目標[x,y]（複製）, 移動]。再判断が要る時は空の配列]
#   副作用: [無し]
# }
static func reuse_cached_decision(player: PlayerState, context: Array) -> Array:
	var previous: Variant = player.ai_decision_context
	var same_owner: bool = previous != null and (previous as Array).size() > 1 and context.size() > 1 and (previous as Array)[1] == context[1]
	if player.ai_rethink_timer > 0.0 and same_owner:
		return [player.ai_cached_action, [player.ai_cached_target.x, player.ai_cached_target.y], player.ai_cached_locomotion]
	return []


# {
#   責務: [cached_off_ball_decision: 戦術的な再判断を間引き、同じ保持者のうちは前回の判断を使い回します]
#   処理: [1: 前回の文脈の保持者（2番目の要素）が同じで再判断の残り秒が正なら前回の行動・目標・移動を返す; 2: それ以外は判断を呼び、文脈と結果を保存; 3: 再判断の残り秒を知性が高いほど短く（判断周期倍率を掛けて）設定]
#   引数: [state: 試合状態; player: 選手; context: [種別, 保持者のインスタンスID（選手同士の参照の循環を避けるため。交代で入れ替わった別の物とは一致しない）, 付加値]; chooser: 判断を返す呼出し（[行動, 目標[x,y], 移動]）]
#   戻り値: [Array: [行動, 目標[x,y]（複製）, 移動]]
#   副作用: [ai_decision_context・ai_cached_*・ai_rethink_timerを更新します。判断を呼んだ時はその乱数消費が起きます]
# }
static func cached_off_ball_decision(state: MatchState, player: PlayerState, context: Array, chooser: Callable) -> Array:
	var reused: Array = reuse_cached_decision(player, context)
	if not reused.is_empty():
		return reused
	var decided: Array = chooser.call() as Array
	var target: Array = decided[1] as Array
	player.ai_decision_context = context
	player.ai_cached_action = decided[0] as String
	player.ai_cached_target.set_values(target[0] as float, target[1] as float)
	player.ai_cached_locomotion = decided[2] as String
	# 監督のテンポの係数は、次の判断までの間隔へ掛けます（選手に係数が無ければ1.0で変わりません）。
	player.ai_rethink_timer = (0.12 + (1.0 - PlayerBodySystem.effective_intelligence(player)) * 0.16) * state.ai_rethink_multiplier \
		* (player.get_meta(MatchTacticsTable.PLAYER_RETHINK_KEY, 1.0) as float)
	return [decided[0], [target[0], target[1]], decided[2]]


# {
#   責務: [attacking_support_context: 選手のサポートの優先順位と、保持者付近の味方の混雑を返します]
#   処理: [1: 共有キャッシュに（チーム, 保持者）があればそれを使う; 2: 保持者・GK・退場者を除く味方を、保持者との距離・サポートの質・役割・横位置で安定して並べる; 3: 順位（含まれなければ人数）と、保持者から165未満の人数から混雑を求める; 4: キャッシュがあれば保存]
#   引数: [state: 試合状態; player: 選手; owner: 保持者]
#   戻り値: [Array: [順位(int), 混雑(float)]]
#   副作用: [support_context_cacheを更新します]
# }
static func attacking_support_context(state: MatchState, player: PlayerState, owner: PlayerState) -> Array:
	var team: TeamState = PassDecisionSystem.team_of(state, player)
	var key: String = team.side + "|" + owner.identity
	if state.support_context_cache != null and (state.support_context_cache as Dictionary).has(key):
		var cached: Array = (state.support_context_cache as Dictionary)[key] as Array
		var ranks: Dictionary = cached[0] as Dictionary
		return [ranks.get(player.identity, ranks.size()) as int, cached[1] as float]
	var teammates: Array = []
	var keys: Array = []
	var owner_point: Array = PlaneMath.point_of(owner.position)
	for teammate: PlayerState in team.players:
		if teammate == owner or PassDecisionSystem.is_keeper(teammate) or teammate.sent_off:
			continue
		var role_bonus: float = 18.0 if role(teammate) == "MF" else (8.0 if role(teammate) == "DF" else 0.0)
		teammates.append(teammate)
		keys.append(sqrt((teammate.position.x - (owner_point[0] as float)) * (teammate.position.x - (owner_point[0] as float)) + (teammate.position.y - (owner_point[1] as float)) * (teammate.position.y - (owner_point[1] as float))) * 0.62  # PlaneMath.distance の展開
			- TackleSystem.behavior_quality(teammate, "support", "PassingTechnique") * 92.0
			- role_bonus + teammate.definition.position_x * 0.001)
	var ranked: Array = stable_sort(teammates, keys)
	var rank: int = ranked.find(player)
	if rank < 0:
		rank = ranked.size()
	var nearby: int = 0
	for teammate: PlayerState in teammates:
		if sqrt((teammate.position.x - (owner_point[0] as float)) * (teammate.position.x - (owner_point[0] as float)) + (teammate.position.y - (owner_point[1] as float)) * (teammate.position.y - (owner_point[1] as float))) < 165.0:  # PlaneMath.distance の展開
			nearby += 1
	var congestion: float = (maxf(0.0, minf(1.0, float((nearby - 2) / 5.0))))  # 展開: _clamp
	if state.support_context_cache != null:
		var table: Dictionary = {}
		for index: int in ranked.size():
			table[(ranked[index] as PlayerState).identity] = index
		(state.support_context_cache as Dictionary)[key] = [table, congestion]
	return [rank, congestion]


# {
#   責務: [support_location_value: 提案されたサポート位置へこの選手を加える限界効用と、味方の占有度を返します]
#   処理: [1: support_location_pairへ同じ候補を二つ渡し、その一つ目の結果を返す]
#   引数: [state: 試合状態; player: 選手; owner: 保持者; target: 候補位置[x,y]]
#   戻り値: [Array: [価値(-1.15..0.72), 占有度]]
# }
static func support_location_value(state: MatchState, player: PlayerState, owner: PlayerState, target: Array) -> Array:
	var pair: Array = support_location_pair(state, player, owner, target, target)
	return pair[0] as Array


# {
#   責務: [support_location_pair: 二つの候補位置へこの選手を加える限界効用と占有度を、味方と相手の走査を1回ずつにまとめて返します]
#   処理: [1: 本人・保持者・退場者を除く味方を一度だけ走査し、両候補の占有度と最寄り距離を同時に求める（サポート系の行動中は目標の主張を1.18倍）; 2: 相手を一度だけ走査し、各候補の近い相手6人を上位選抜で求める; 3: 各候補の近い相手について最短距離とパスコースの最短距離を求める; 4: 空き具合・相手との間隔・コースの空きから価値を作り、占有度を知性に応じて引く]
#   引数: [state: 試合状態; player: 選手; owner: 保持者; first: 候補位置1[x,y]; second: 候補位置2[x,y]]
#   戻り値: [Array: [[価値1, 占有度1], [価値2, 占有度2]]]
#   補足: [同じ式・同じ加算順で、一つずつ求めた結果とビット単位で一致します。味方の目標と位置は読むだけで書き換えません]
# }
static func support_location_pair(state: MatchState, player: PlayerState, owner: PlayerState, first: Array, second: Array) -> Array:
	var first_x: float = first[0] as float
	var first_y: float = first[1] as float
	var second_x: float = second[0] as float
	var second_y: float = second[1] as float
	var occupancy_first: float = 0.0
	var occupancy_second: float = 0.0
	var nearest_first: float = 240.0
	var nearest_second: float = 240.0
	var player_team: TeamState = PassDecisionSystem.team_of(state, player)
	for teammate: PlayerState in player_team.players:
		if teammate == player or teammate == owner or teammate.sent_off:
			continue
		var moving_support: bool = teammate.body.action_command in SUPPORT_COMMANDS
		var current_first: float = sqrt((teammate.position.x - first_x) * (teammate.position.x - first_x) + (teammate.position.y - first_y) * (teammate.position.y - first_y))
		var target_first: float = sqrt((teammate.target.x - first_x) * (teammate.target.x - first_x) + (teammate.target.y - first_y) * (teammate.target.y - first_y))  # PlaneMath.distance の展開
		nearest_first = minf(nearest_first, minf(current_first, target_first))
		var claim_first: float = (maxf(0.0, minf(1.0, float((100.0 - current_first) / 70.0))))
		var move_first: float = (maxf(0.0, minf(1.0, float((92.0 - target_first) / 64.0))))  # 展開: _clamp
		if moving_support:
			move_first *= 1.18
		occupancy_first += maxf(claim_first, move_first * 0.88)
		var current_second: float = sqrt((teammate.position.x - second_x) * (teammate.position.x - second_x) + (teammate.position.y - second_y) * (teammate.position.y - second_y))
		var target_second: float = sqrt((teammate.target.x - second_x) * (teammate.target.x - second_x) + (teammate.target.y - second_y) * (teammate.target.y - second_y))  # PlaneMath.distance の展開
		nearest_second = minf(nearest_second, minf(current_second, target_second))
		var claim_second: float = (maxf(0.0, minf(1.0, float((100.0 - current_second) / 70.0))))
		var move_second: float = (maxf(0.0, minf(1.0, float((92.0 - target_second) / 64.0))))  # 展開: _clamp
		if moving_support:
			move_second *= 1.18
		occupancy_second += maxf(claim_second, move_second * 0.88)
	# 相手は一度の走査で、二つの候補それぞれの近い順6人を選ぶ（同値は名簿順の先）
	var near_first: Array = []
	var key_first: Array = []
	var near_second: Array = []
	var key_second: Array = []
	for opponent: PlayerState in (state.away if player.identity.begins_with("HOME:") else state.home).players:
		if opponent.sent_off:
			continue
		var dx_first: float = opponent.position.x - first_x
		var dy_first: float = opponent.position.y - first_y
		NearestRanking.insert_nearest(near_first, key_first, opponent, dx_first * dx_first + dy_first * dy_first, 6)
		var dx_second: float = opponent.position.x - second_x
		var dy_second: float = opponent.position.y - second_y
		NearestRanking.insert_nearest(near_second, key_second, opponent, dx_second * dx_second + dy_second * dy_second, 6)
	var owner_x: float = owner.position.x
	var owner_y: float = owner.position.y
	var value_first: Array = _support_value(player, nearest_first, near_first, key_first, owner_x, owner_y, first_x, first_y, occupancy_first)
	var value_second: Array = _support_value(player, nearest_second, near_second, key_second, owner_x, owner_y, second_x, second_y, occupancy_second)
	# 判断の係数（サポートの動き）を価値へ掛けます（係数が1.0なら変えません。占有度は変えません）。
	# 入力に係数が無い時は読まずに1.0として扱います（試合の入力が無い時の計算を増やさないため）。
	var judgement: JudgementTable = JudgementTable.of(player_team)
	var support_factor: float = judgement.support_factor_of(player) if judgement != null else 1.0
	if support_factor != 1.0:
		value_first[0] = JudgementMultipliers.apply(value_first[0] as float, support_factor)
		value_second[0] = JudgementMultipliers.apply(value_second[0] as float, support_factor)
	return [value_first, value_second]


# {
#   責務: [_support_value: 一つの候補位置について、味方の空き・相手との間隔・パスコースの空きから価値と占有度を作ります]
#   処理: [1: 近い相手の最短距離とパスコースの最短距離を求める（相手が無ければ既定の180と150）; 2: 空き具合・間隔・コースの空きを足し、占有度を知性に応じて引く; 3: -1.15..0.72へ丸める]
#   引数: [player: 選手; nearest_friend: 味方との最短距離; nearby: 近い相手; keys: 近い相手の候補位置までの距離の二乗（nearbyと同じ並び）; owner_x・owner_y: 保持者の位置; target_x・target_y: 候補位置; occupancy: 占有度]
#   戻り値: [Array: [価値(-1.15..0.72), 占有度]]
# }
static func _support_value(player: PlayerState, nearest_friend: float, nearby: Array, keys: Array, owner_x: float, owner_y: float, target_x: float, target_y: float, occupancy: float) -> Array:
	var opponent_clearance: float = 180.0
	var lane_clearance: float = 150.0
	for index: int in nearby.size():
		var opponent: PlayerState = nearby[index] as PlayerState
		# 鍵は同じ式（相手の位置から候補までの差の二乗の和）なので、平方根だけで最短距離と同じ値になります
		var gap: float = sqrt(keys[index] as float)
		var lane: float = _lane_gap(opponent.position.x, opponent.position.y, owner_x, owner_y, target_x, target_y)
		opponent_clearance = gap if index == 0 else minf(opponent_clearance, gap)
		lane_clearance = lane if index == 0 else minf(lane_clearance, lane)
	var availability: float = (maxf(0.0, minf(1.0, float((nearest_friend - 42.0) / 115.0))))  # 展開: _clamp
	var value: float = 0.16 + availability * 0.30
	value += (maxf(0.0, minf(1.0, float(opponent_clearance / 180.0)))) * 0.15
	value += (maxf(0.0, minf(1.0, float(lane_clearance / 125.0)))) * 0.13  # 展開: _clamp
	value -= occupancy * (0.30 + PlayerBodySystem.effective_intelligence(player) * 0.20)
	return [(maxf(-1.15, minf(0.72, float(value)))), occupancy]  # 展開: _clamp


# {
#   責務: [_lane_gap: 点から、始点と終点を結ぶ線分（パスコース）までの距離を返します]
#   処理: [1: 線分が無い（長さの二乗が0.0001未満）なら始点までの距離; 2: 点の線分上の割合を0..1に丸め、その点までの距離を返す]
#   引数: [px・py: 点; start_x・start_y: 始点; end_x・end_y: 終点]
#   戻り値: [float: 距離]
#   補足: [PlaneMath.lane_distanceと同じ式・同じ演算順の展開で、配列を作りません]
# }
static func _lane_gap(px: float, py: float, start_x: float, start_y: float, end_x: float, end_y: float) -> float:
	var lane_x: float = end_x - start_x
	var lane_y: float = end_y - start_y
	var squared: float = lane_x * lane_x + lane_y * lane_y
	if squared < 0.0001:
		var from_x: float = px - start_x
		var from_y: float = py - start_y
		return sqrt(from_x * from_x + from_y * from_y)
	var progress: float = clampf(((px - start_x) * lane_x + (py - start_y) * lane_y) / squared, 0.0, 1.0)
	var close_x: float = px - (start_x + lane_x * progress)
	var close_y: float = py - (start_y + lane_y * progress)
	return sqrt(close_x * close_x + close_y * close_y)


# {
#   責務: [nearest_opponents: 点に近い順（距離の二乗、同値は名簿順）に退場していない相手を指定人数まで返します]
#   処理: [1: 相手を一度だけ走査し、距離の二乗の順に上位人数だけを選抜して入れる（同値は名簿順の先）]
#   引数: [state: 試合状態; player: 基準の選手（その相手を集める）; point: 点[x,y]; count: 人数]
#   戻り値: [Array: 相手選手]
# }
static func nearest_opponents(state: MatchState, player: PlayerState, point: Array, count: int) -> Array:
	var items: Array = []
	var keys: Array = []
	var px: float = point[0] as float
	var py: float = point[1] as float
	for opponent: PlayerState in (state.away if player.identity.begins_with("HOME:") else state.home).players:
		if opponent.sent_off:
			continue
		var dx: float = opponent.position.x - px
		var dy: float = opponent.position.y - py
		NearestRanking.insert_nearest(items, keys, opponent, dx * dx + dy * dy, count)
	return items


# {
#   責務: [nearest_opponent_to: 選手に最も近い（距離の二乗、同値は名簿順の先）退場していない相手を返します]
#   処理: [1: 相手を順に調べ、より近い時だけ置き換える]
#   引数: [state: 試合状態; player: 選手]
#   戻り値: [PlayerState: 最も近い相手（いなければnull）]
# }
static func nearest_opponent_to(state: MatchState, player: PlayerState) -> PlayerState:
	var best: PlayerState = null
	var best_value: float = 0.0
	var px: float = player.position.x
	var py: float = player.position.y
	for opponent: PlayerState in (state.away if player.identity.begins_with("HOME:") else state.home).players:
		if opponent.sent_off:
			continue
		var dx: float = opponent.position.x - px
		var dy: float = opponent.position.y - py
		var value: float = dx * dx + dy * dy
		if best == null or value < best_value:
			best = opponent
			best_value = value
	return best


# {
#   責務: [spread_attacking_target: 停滞した保持や混雑の時に幅を保ち、味方と重なる攻撃目標を押し離します]
#   処理: [1: 停滞と混雑から広げる必要度を求める; 2: 順位2以上なら横位置に応じたレーンへ寄せ、前後の役割で保持者の前後へ寄せる; 3: 本人・保持者・退場者以外の味方が最小間隔より近ければ押し返しを足す（ほぼ同位置なら上下へ）; 4: 押し返しを知性に応じて加え、場内へ丸める]
#   引数: [state: 試合状態; player: 選手; owner: 保持者; target: 目標[x,y]; support_rank: サポート順位; congestion: 混雑]
#   戻り値: [Array: 調整した目標[x,y]]
# }
static func spread_attacking_target(state: MatchState, player: PlayerState, owner: PlayerState, target: Array, support_rank: int, congestion: float) -> Array:
	var f: Array = field()
	var stagnation: float = (maxf(0.0, minf(1.0, float((state.possession_stagnation - 1.2) / 4.8))))  # 展開: _clamp
	var spread_need: float = maxf(congestion, stagnation)
	var rx: float = target[0] as float
	var ry: float = target[1] as float
	var grid_x: int = player.definition.position_x
	if support_rank >= 2 and spread_need > 0.0:
		var width_ratio: float = (maxf(0.0, minf(1.0, float((grid_x - 1) / 14.0))))  # 展開: _clamp
		var width_lane: float = (f[1] as float) + 42.0 + width_ratio * ((f[6] as float) - 84.0)
		ry += (width_lane - ry) * (0.34 + spread_need * 0.46)
		var lane_role: int = (grid_x + support_rank) % 3
		var longitudinal: float = ([-84.0, 72.0, 132.0] as Array)[lane_role] as float
		var desired_x: float = owner.position.x + player.direction * longitudinal
		rx += (desired_x - rx) * (0.24 + spread_need * 0.36)
	var push_x: float = 0.0
	var push_y: float = 0.0
	var minimum: float = 78.0 if support_rank < 2 else 112.0
	for teammate: PlayerState in PassDecisionSystem.team_of(state, player).players:
		if teammate == player or teammate == owner or teammate.sent_off:
			continue
		var dx: float = rx - teammate.position.x
		var dy: float = ry - teammate.position.y
		var gap: float = sqrt(dx * dx + dy * dy)
		if gap < minimum:
			var ux: float
			var uy: float
			if gap < 0.01:
				ux = 0.0
				uy = -1.0 if (grid_x + support_rank) % 2 != 0 else 1.0
			else:
				ux = dx / gap
				uy = dy / gap
			push_x += ux * (minimum - gap)
			push_y += uy * (minimum - gap)
	var scale: float = 0.34 + PlayerBodySystem.effective_intelligence(player) * 0.30
	rx += push_x * scale
	ry += push_y * scale
	return [(maxf(float((f[0] as float) + 20.0), minf(float((f[2] as float) - 20.0), float(rx)))), (maxf(float((f[1] as float) + 20.0), minf(float((f[3] as float) - 20.0), float(ry))))]  # 展開: _clamp


# {
#   責務: [most_alert_opponent: 警戒度・距離・味方のマークの重複から、マークすべき相手を返します]
#   処理: [1: 退場していない相手ごとに、警戒度×1.18から距離の罰と、同じ相手をマーク中の味方の数の罰を引く; 2: 最大（同値は先）を返す。相手がいなければ代わりの選手]
#   引数: [state: 試合状態; player: 選手; fallback: 相手がいない時の選手]
#   戻り値: [PlayerState: マークする相手]
# }
static func most_alert_opponent(state: MatchState, player: PlayerState, fallback: PlayerState) -> PlayerState:
	var best: PlayerState = null
	var best_value: float = 0.0
	var intelligence: float = PlayerBodySystem.effective_intelligence(player)
	var team: TeamState = PassDecisionSystem.team_of(state, player)
	for opponent: PlayerState in PassDecisionSystem.opponents_of(state, player):
		var marked: int = 0
		for teammate: PlayerState in team.players:
			if teammate != player and teammate.body.action_command == "MARK" \
					and sqrt((teammate.body.command_target.x - opponent.position.x) * (teammate.body.command_target.x - opponent.position.x) + (teammate.body.command_target.y - opponent.position.y) * (teammate.body.command_target.y - opponent.position.y)) < 72.0:  # PlaneMath.distance の展開
				marked += 1
		var value: float = (player.alertness.get(opponent.identity, 0.50) as float) * 1.18 \
			- _clamp(distance(player, opponent) / 900.0, 0.0, 0.72) - marked * (0.20 + intelligence * 0.20)
		if best == null or value > best_value:
			best = opponent
			best_value = value
	return fallback if best == null else best


# {
#   責務: [_quality: TackleSystem.behavior_quality と同じ値を、疲労・会場・知性を呼出しごとに求め直さず一度だけ求めた値から作ります]
#   処理: [1: 行動の個人値を取り、疲労と会場の倍率を掛けて0..1へ丸める; 2: 専門の能力があれば0.58と0.42で混ぜる（能力も同じ倍率で丸める）; 3: 判断の混合（0.66）で知性と混ぜる]
#   引数: [player: 選手; behavior_name: 行動名; specialist_key: 専門の能力名（空なら混ぜない）; fatigue: 疲労倍率; venue: 会場倍率; intelligence: 実効知性]
#   戻り値: [float: 質（0..1）]
#   補足: [TackleSystem.behavior_quality・PlayerBodySystem.effective_stat と同じ式・同じ演算順で、結果はビット単位で一致します。乱数は使いません]
# }
static func _quality(player: PlayerState, behavior_name: String, specialist_key: String, fatigue: float, venue: float, intelligence: float) -> float:
	var preference: float = clampf(PlayerBodySystem.behavior(player, behavior_name) * fatigue * venue, 0.0, 1.0)
	if not specialist_key.is_empty():
		preference = preference * 0.58 + clampf((player.definition.normalized_stats[specialist_key] as float) * fatigue * venue, 0.0, 1.0) * 0.42
	return IntelligenceRules.blended_judgment(preference, intelligence, 0.66)


# {
#   責務: [_posture_dx: 攻撃の姿勢によるずれを、世界のx方向の距離に直します（保持中のずれで、攻撃の向きに掛けます）]
#   処理: [1: チームの表が無ければ0を返す; 2: 選手の保持中のずれ（進行度）を求める; 3: 攻撃の向きと横幅を掛けて距離にする]
#   引数: [team: 選手のチーム; player: 選手]
#   戻り値: [float: x方向の距離（標準の戦術では0）]
# }
static func _posture_dx(team: TeamState, player: PlayerState) -> float:
	var tactics: MatchTacticsTable = MatchTacticsTable.of(team)
	if tactics == null:
		return 0.0
	var f: Array = field()
	return float(team.direction) * tactics.posture_shift(player, true) * ((f[2] as float) - (f[0] as float))


# {
#   責務: [choose_attacking_run: 味方が保持している時の、ボールを持たない選手の動き（行動・目標・移動）を選びます]
#   処理: [1: 進行度・ゴールの切迫度・温存・サポート順位と混雑・停滞を求め、サポートと三角形の候補位置と限界効用を作る; 2: 背後の狩人（FW・MFで進行度0.54以上）を試し、成功なら最寄りの相手の背後へダッシュ; 3: オーバーロードを検討できれば空いた場所の数的優位を数え、1以上なら試して成功なら歩いて向かう; 4: 7つの行動の質と効用を作り、役割・限界効用・重複の再配分・切迫度・ボールとの横ずれ・温存で調整して選ぶ; 5: 行動ごとの目標を作り、質が低いほど徘徊を足して幅と間隔を調整; 6: 激しい行動はダッシュできればDASH、他はWALK]
#   引数: [state: 試合状態; player: 選手; shape: 陣形の基準位置[x,y]; owner: 保持者; rng: 試合専用乱数]
#   戻り値: [Array: [行動, 目標[x,y], 移動]]
#   副作用: [スキルの検討・発動・スタミナ・集計・shadow_striker_timer・support_context_cacheを更新し、乱数を消費します]
# }
static func choose_attacking_run(state: MatchState, player: PlayerState, shape: Array, owner: PlayerState, rng: Object) -> Array:
	var f: Array = field()
	var team: TeamState = PassDecisionSystem.team_of(state, player)
	var intelligence: float = PlayerBodySystem.effective_intelligence(player)
	var conservation: float = PlayerBodySystem.conservation(player)
	var attacking_progress: float = _clamp(PassDecisionSystem.team_progress(team.direction, player.position.x), 0.0, 1.0)
	var owner_point: Array = PlaneMath.point_of(owner.position)
	var goal_urgency: float = goal_event_urgency(state, team, owner_point, player)[0] as float
	var effective_conservation: float = conservation * (1.0 - goal_urgency * 0.92)
	var support: Array = attacking_support_context(state, player, owner)
	var support_rank: int = support[0] as int
	var friendly_congestion: float = support[1] as float
	var stale_possession: float = (maxf(0.0, minf(1.0, float((state.possession_stagnation - 1.2) / 4.8))))  # 展開: _clamp
	var grid_x: int = player.definition.position_x
	var side: float = -1.0 if grid_x <= 8 else 1.0
	if support_rank == 1:
		side *= -1.0
	var support_radius: float = 58.0 if support_rank == 0 else 92.0 + mini(4, support_rank) * 12
	var support_target: Array = [owner.position.x + -player.direction * support_radius, owner.position.y + side * (54 + mini(3, support_rank) * 18)]
	var triangle_radius: float = 82.0 if support_rank <= 1 else 116.0 + mini(4, support_rank) * 10
	var triangle_target: Array = [owner.position.x + -player.direction * triangle_radius, owner.position.y + side * (96 + mini(3, support_rank) * 16)]
	# 攻撃の姿勢のずれ（保持中の中盤・前線、押し上げの外側の守備）は、ボール保持者を基準にしたサポートと三角の目標へ足します。陣形の基準位置を使わないこれらの動きで、ずれを消さないためです（表が無い時は0）。
	var posture_dx: float = _posture_dx(team, player)
	support_target[0] = (support_target[0] as float) + posture_dx
	triangle_target[0] = (triangle_target[0] as float) + posture_dx
	var location_values: Array = support_location_pair(state, player, owner, support_target, triangle_target)
	var support_value: Array = location_values[0] as Array
	var triangle_value: Array = location_values[1] as Array
	var player_role: String = role(player)
	if CarrySkillRules.can_consider_skill(player, BACKLINE_HUNTER) and player_role in ["FW", "MF"] and attacking_progress >= 0.54:
		var marker: PlayerState = nearest_opponent_to(state, player)
		var behind: Array = [marker.position.x + player.direction * (38.0 + PlayerBodySystem.behavior(player, "goal_poaching") * 48.0), marker.position.y + 0.0]
		var shadow_situation: float = (maxf(0.0, minf(1.0, float((attacking_progress - 0.48) * 1.5))))  # 展開: _clamp
		shadow_situation += _clamp((110.0 - distance(player, marker)) / 220.0, 0.0, 0.34)
		var shadow_execution: float = TackleSystem.behavior_quality(player, "lose_mark", "ShootingTechnique")
		if SkillSystem.try_activate(state, player, BACKLINE_HUNTER, shadow_situation, shadow_execution, rng, 1.15):
			behind[1] = (behind[1] as float) + (-1.0 if grid_x <= 8 else 1.0) * 34.0
			player.body.shadow_striker_timer = 3.0
			behind[0] = (maxf(float((f[0] as float) + 20.0), minf(float((f[2] as float) - 20.0), float(behind[0] as float))))
			behind[1] = (maxf(float((f[1] as float) + 24.0), minf(float((f[3] as float) - 24.0), float(behind[1] as float))))  # 展開: _clamp
			return ["SKILL_BACKLINE_HUNTER", behind, "DASH"]
	var numerical_target: Array = shape
	var number_edge: int = -1
	if CarrySkillRules.can_consider_skill(player, OVERLOAD):
		numerical_target = OpenSpaceSearch.find(state, player, shape, 82.0, rng)
		var friends: int = 0
		for teammate: PlayerState in team.players:
			if teammate != player and not teammate.sent_off and sqrt((teammate.position.x - (numerical_target[0] as float)) * (teammate.position.x - (numerical_target[0] as float)) + (teammate.position.y - (numerical_target[1] as float)) * (teammate.position.y - (numerical_target[1] as float))) < 150.0:  # PlaneMath.distance の展開
				friends += 1
		var foes: int = 0
		for opponent: PlayerState in PassDecisionSystem.opponents_of(state, player):
			if sqrt((opponent.position.x - (numerical_target[0] as float)) * (opponent.position.x - (numerical_target[0] as float)) + (opponent.position.y - (numerical_target[1] as float)) * (opponent.position.y - (numerical_target[1] as float))) < 150.0:  # PlaneMath.distance の展開
				foes += 1
		number_edge = friends - foes
	if number_edge >= 1:
		var numerical_execution: float = TackleSystem.behavior_quality(player, "support", "PassingTechnique")
		if SkillSystem.try_activate(state, player, OVERLOAD, 0.38 + mini(3, number_edge) * 0.16, numerical_execution, rng, 1.05):
			return ["SKILL_OVERLOAD", numerical_target, "WALK"]
	var fatigue: float = PlayerBodySystem.fatigue_factor(player)
	var venue: float = PlayerBodySystem.venue_factor(player)
	var execution_intelligence: float = PlayerBodySystem.effective_intelligence(player)
	var qualities: Dictionary = {
		"SUPPORT": _quality(player, "support", "PassingTechnique", fatigue, venue, execution_intelligence),
		"TRIANGLE_SUPPORT": _quality(player, "triangle", "PassingTechnique", fatigue, venue, execution_intelligence),
		"LOSE_MARK": _quality(player, "lose_mark", "DashSpeed", fatigue, venue, execution_intelligence),
		"OVERLAP": _quality(player, "overlap", "DashSpeed", fatigue, venue, execution_intelligence),
		"DIAGONAL_RUN": _quality(player, "diagonal_run", "DashSpeed", fatigue, venue, execution_intelligence),
		"RUN_INTO_SPACE": _quality(player, "run_into_space", "DashSpeed", fatigue, venue, execution_intelligence),
		"WAIT_IN_FRONT_OF_GOAL": _quality(player, "goal_poaching", "ShootingTechnique", fatigue, venue, execution_intelligence),
	}
	var utilities: Dictionary = {}
	for command: String in qualities:
		utilities[command] = 0.18 + (qualities[command] as float) * 0.76
	if player_role == "DF":
		utilities["SUPPORT"] += 0.16
		utilities["OVERLAP"] -= 0.10
		utilities["WAIT_IN_FRONT_OF_GOAL"] -= 0.42
	elif player_role == "FW":
		utilities["WAIT_IN_FRONT_OF_GOAL"] += 0.22
		utilities["RUN_INTO_SPACE"] += 0.14
	utilities["SUPPORT"] += support_value[0] as float
	utilities["TRIANGLE_SUPPORT"] += triangle_value[0] as float
	var duplicate_pressure: float = maxf(support_value[1] as float, triangle_value[1] as float)
	var redistribute: float = (maxf(0.0, minf(0.78, float(duplicate_pressure * 0.34 + friendly_congestion * 0.20 + stale_possession * 0.30))))  # 展開: _clamp
	utilities["RUN_INTO_SPACE"] += redistribute * 0.46
	utilities["DIAGONAL_RUN"] += redistribute * 0.38
	utilities["LOSE_MARK"] += redistribute * 0.28
	if player_role in ["MF", "DF"]:
		utilities["OVERLAP"] += redistribute * 0.22
	if goal_urgency > 0.0:
		utilities["RUN_INTO_SPACE"] += goal_urgency * (0.28 + intelligence * 0.20)
		utilities["LOSE_MARK"] += goal_urgency * 0.24
		utilities["WAIT_IN_FRONT_OF_GOAL"] += goal_urgency * 0.26
		utilities["SUPPORT"] += goal_urgency * 0.12
	if absf((shape[1] as float) - state.ball.position.y) > 145.0:
		utilities["DIAGONAL_RUN"] += 0.12
		utilities["RUN_INTO_SPACE"] += 0.08
	for command: String in INTENSE_RUNS:
		utilities[command] -= effective_conservation * 0.48
	utilities["SUPPORT"] += effective_conservation * 0.18
	utilities["TRIANGLE_SUPPORT"] += effective_conservation * 0.20
	var chosen: String = IntelligenceRules.choose_utility_action(utilities, intelligence, rng)
	var quality: float = qualities[chosen] as float
	var target: Array
	if chosen == "SUPPORT":
		target = support_target
	elif chosen == "TRIANGLE_SUPPORT":
		target = triangle_target
	elif chosen == "LOSE_MARK":
		var marker: PlayerState = nearest_opponent_to(state, player)
		var escape: Array = PlaneMath.safe_normalize(PlaneMath.sub(PlaneMath.point_of(player.position), PlaneMath.point_of(marker.position)))
		var reach: float = 48.0 + quality * 58.0
		target = [(shape[0] as float) + (escape[0] as float) * reach + player.direction * 34, (shape[1] as float) + (escape[1] as float) * reach + 0.0]
	elif chosen == "OVERLAP":
		var overlap_x: float = maxf(shape[0] as float, owner.position.x + 88.0) if player.direction == 1 else minf(shape[0] as float, owner.position.x - 88.0)
		target = [overlap_x, shape[1] as float]
	elif chosen == "DIAGONAL_RUN":
		target = [player.position.x + player.direction * 112 + posture_dx, player.position.y + side * -104.0]
	elif chosen == "RUN_INTO_SPACE":
		target = OpenSpaceSearch.find(state, player, shape, 112.0, rng)
	else:
		var goal_x: float = (f[2] as float) if player.direction == 1 else (f[0] as float)
		target = [goal_x - player.direction * (76.0 + (1.0 - quality) * 58.0), (f[5] as float) + side * 72.0]
	target = [(target[0] as float) + player.roam.x * (1.0 - quality) * 0.22, (target[1] as float) + player.roam.y * (1.0 - quality) * 0.22]
	target = spread_attacking_target(state, player, owner, target, support_rank, friendly_congestion)
	var locomotion: String = "DASH" if chosen in INTENSE_RUNS and PlayerBodySystem.can_dash(player, chosen, goal_urgency > 0.48) else "WALK"
	return [chosen, target, locomotion]
