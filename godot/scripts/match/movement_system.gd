# {
#   責務: [MovementSystem: 全選手の一刻みぶんの行動選択（GK・保持者・受け手・パスカット・ルーズボール・連携・プレス・攻守のオフボール）と移動・スタミナ更新を行います]
#   補足: [Pythonのscripts/match/match_engine.pyのupdate_player_movement（2140行）と、補助のshape_position（キャッシュ付き）・keeper_attack_is_safe・clamp_to_goalkeeper_area・Player.update_roaming・Player.start_rouletteと同じ式・順序・乱数消費順です。陣形・サポート・プレス順の共有キャッシュは0.10秒か保持者の変化で作り直します]
# }
class_name MovementSystem
extends RefCounted
## Player movement step ported from Match.update_player_movement (#130).

const PENALTY_AREA_DEPTH: float = 400.0
const PENALTY_AREA_WIDTH: float = 760.0
const FORTRESS_BLOCK: String = "城塞ブロック"
const COOLDOWN_REST: String = "クールダウン休息"
const SWEEPER_KEEPER: String = "スイーパーキーパー"
const UNBREAKABLE_HEART: String = "不屈の心"
const SPIN_TURN: String = "スピンターン"
const AIRBORNE_ACTIONS: Array[String] = ["HEADER", "SKILL_AERIAL_HEADER", "SKILL_OVERHEAD_VOLLEY", "INTERCEPT_PASS", "BLOCK_SHOT", "SAVE", "SKILL_EARLY_READ_SAVE"]
const INTENSE_ACTIONS: Array[String] = ["PRESS", "INTERCEPT_PASS", "FOLLOW_BALL", "RECOVER_LOOSE_BALL", "CREATE_PASS_LANE", "OVERLAP", "LOSE_MARK", "DIAGONAL_RUN",
	"RUN_INTO_SPACE", "SKILL_RELENTLESS_PRESS"]
const BALL_PURSUIT: Array[String] = ["INTERCEPT_PASS", "FOLLOW_BALL", "RECOVER_LOOSE_BALL", "RECEIVE_PASS"]
const DRIBBLE_ACTIONS: Array[String] = ["DRIBBLE", "KEEP_BALL", "SKILL_HEEL_REVERSE_TURN", "SKILL_PIVOT_KEEP", "SKILL_TIGHT_TOUCH", "SKILL_SPRINT_CARRY", "SKILL_ENERGY_KEEP",
	"SKILL_ILLUSION_STEP"]


# {
#   責務: [movement_speed: 移動コマンドと能力から毎秒の速さを返します（Pythonのmovement_speed）]
#   処理: [1: 能力を0..1へ丸め; 2: DASHとWALKの式、それ以外は0]
#   引数: [command: 移動コマンド; ability: 能力]
#   戻り値: [float: 速さ]
# }
static func movement_speed(command: String, ability: float) -> float:
	var clamped: float = clampf(ability, 0.0, 1.0)
	if command == "DASH":
		return 36.0 + 164.0 * pow(clamped, 1.30)
	if command == "WALK":
		return 24.0 + 86.0 * pow(clamped, 1.20)
	return 0.0


# {
#   責務: [dribble_movement_speed: ドリブル中の毎秒の速さを返します（Pythonのdribble_movement_speed）]
#   処理: [1: 能力を0..1へ丸めて式に入れる]
#   引数: [ability: ドリブル速度の能力]
#   戻り値: [float: 速さ]
# }
static func dribble_movement_speed(ability: float) -> float:
	return 29.0 + 126.0 * pow(clampf(ability, 0.0, 1.0), 1.30)


# {
#   責務: [interception_reach: パスカットに届く距離を返します（Pythonのinterception_reach）]
#   処理: [1: 能力を0..1へ丸めて線形に変える]
#   引数: [ability: 読みの質]
#   戻り値: [float: 届く距離]
# }
static func interception_reach(ability: float) -> float:
	return 72.0 + clampf(ability, 0.0, 1.0) * 188.0


# {
#   責務: [shape_position: 陣形の基準位置を、共有キャッシュがあればそれを使って返します（Pythonのshape_positionのキャッシュ部分）]
#   処理: [1: キャッシュに（選手, 保持）があれば複製を返す; 2: 無ければPositioningSystem.shape_positionで求め、キャッシュがあれば保存]
#   引数: [state: 試合状態; player: 選手; has_possession: 自チームが保持しているか]
#   戻り値: [Array: 基準位置[x,y]（複製）]
#   副作用: [shape_position_cacheを更新します]
# }
static func shape_position(state: MatchState, player: PlayerState, has_possession: bool) -> Array:
	var key: String = player.identity + ("|1" if has_possession else "|0")
	if state.shape_position_cache != null and (state.shape_position_cache as Dictionary).has(key):
		var cached: Array = (state.shape_position_cache as Dictionary)[key] as Array
		return [cached[0], cached[1]]
	var computed: SimulationCoordinate = PositioningSystem.shape_position(state, player, has_possession)
	var result: Array = [computed.x, computed.y]
	if state.shape_position_cache != null:
		(state.shape_position_cache as Dictionary)[key] = [result[0], result[1]]
	return result


# {
#   責務: [shape_coordinate: shape_positionの結果を座標で返します（セットプレー・スローインの配置用）]
#   処理: [1: キャッシュ付きの基準位置を座標へ詰める]
#   引数: [state: 試合状態; player: 選手; has_possession: 自チームが保持しているか]
#   戻り値: [SimulationCoordinate: 基準位置]
# }
static func shape_coordinate(state: MatchState, player: PlayerState, has_possession: bool) -> SimulationCoordinate:
	var point: Array = shape_position(state, player, has_possession)
	var result: SimulationCoordinate = SimulationCoordinate.new()
	result.set_values(point[0] as float, point[1] as float)
	return result


# {
#   責務: [clear_shared_caches: 陣形・サポート・プレス順の共有キャッシュを空にします（交代時。期限は変えません）]
#   処理: [1: 三つのキャッシュを空の辞書にする]
#   引数: [state: 試合状態]
#   戻り値: [void]
#   副作用: [shape_position_cache・support_context_cache・pressure_context_cacheを置き換えます]
# }
static func clear_shared_caches(state: MatchState) -> void:
	state.shape_position_cache = {}
	state.support_context_cache = {}
	state.pressure_context_cache = {}


# {
#   責務: [clamp_to_goalkeeper_area: 点を自陣ペナルティエリアの内側（余白inset）へ丸めます]
#   処理: [1: 攻撃方向から範囲を作る; 2: 各軸を丸める]
#   引数: [direction: チームの攻撃方向; point: 点[x,y]; inset: 内側の余白]
#   戻り値: [Array: 丸めた点[x,y]]
# }
static func clamp_to_goalkeeper_area(direction: int, point: Array, inset: float = 12.0) -> Array:
	var f: Array = OffBallSystem.field()
	var top: float = (f[5] as float) - PENALTY_AREA_WIDTH * 0.5 + inset
	var bottom: float = (f[5] as float) + PENALTY_AREA_WIDTH * 0.5 - inset
	var left: float
	var right: float
	if direction == 1:
		left = (f[0] as float) + inset
		right = (f[0] as float) + PENALTY_AREA_DEPTH - inset
	else:
		left = (f[2] as float) - PENALTY_AREA_DEPTH + inset
		right = (f[2] as float) - inset
	return [(maxf(float(left), minf(float(right), float(point[0] as float)))), (maxf(float(top), minf(float(bottom), float(point[1] as float))))]  # 展開: _clamp


# {
#   責務: [keeper_attack_is_safe: GKが攻撃参加してよいかと、その状況の質を返します]
#   処理: [1: 味方が保持していなければ不可; 2: ボールの進行度・相手の最も深い進行度・最寄りの相手の距離を求める; 3: GK自身が保持中なら配球できるだけの安全を判定; 4: それ以外は前進度と相手の位置から判定]
#   引数: [state: 試合状態; keeper: GK]
#   戻り値: [Array: [安全か(bool), 状況の質(0..1)]]
# }
static func keeper_attack_is_safe(state: MatchState, keeper: PlayerState) -> Array:
	var owner: PlayerState = state.ball.owner
	var team: TeamState = PassDecisionSystem.team_of(state, keeper)
	if owner == null or PassDecisionSystem.team_of(state, owner) != team:
		return [false, 0.0]
	var ball_progress: float = OffBallSystem._clamp(PassDecisionSystem.team_progress(team.direction, state.ball.position.x), 0.0, 1.0)
	var deepest_threat: float = 1.0
	var nearest_threat: float = 999.0
	var first: bool = true
	for opponent: PlayerState in PassDecisionSystem.opponents_of(state, keeper):
		var progress: float = PassDecisionSystem.team_progress(team.direction, opponent.position.x)
		var gap: float = OffBallSystem.distance(keeper, opponent)
		deepest_threat = progress if first else minf(deepest_threat, progress)
		nearest_threat = gap if first else minf(nearest_threat, gap)
		first = false
	if owner == keeper:
		var own_safety: float = (maxf(0.0, minf(0.70, float((ball_progress - 0.12) * 1.6))))
		own_safety += (maxf(0.0, minf(0.30, float((nearest_threat - 115.0) / 600.0))))
		return [ball_progress > 0.14 and nearest_threat > 115.0, (maxf(0.0, minf(1.0, float(own_safety))))]
	var safety: float = (maxf(0.0, minf(0.65, float((ball_progress - 0.54) * 1.55))))
	safety += (maxf(0.0, minf(0.28, float((deepest_threat - 0.24) * 1.30))))
	safety += (maxf(0.0, minf(0.16, float((nearest_threat - 260.0) / 900.0))))
	return [ball_progress > 0.60 and deepest_threat > 0.20 and nearest_threat > 250.0, (maxf(0.0, minf(1.0, float(safety))))]  # 展開: _clamp


# {
#   責務: [update_roaming: 戦術の自由度・積極性・忠実さから徘徊のずれを更新します（Pythonのupdate_roaming）]
#   処理: [1: GKはずれを0にして終える; 2: 自由度を求める; 3: 残り秒を減らし、尽きたら前後（保持中は前寄り）と左右の目標を抽選し残り秒を1.1〜2.8秒で抽選; 4: 目標へ割合で寄せる]
#   引数: [state: 試合状態; player: 選手; dt: 経過秒; has_possession: 自チームが保持しているか; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [roam・roam_target・roam_timer・戦術係数キャッシュを更新し、乱数を消費します]
# }
static func update_roaming(state: MatchState, player: PlayerState, dt: float, has_possession: bool, rng: Object) -> void:
	if PassDecisionSystem.is_keeper(player):
		player.roam.set_values(0, 0)
		return
	var settings: Dictionary = PassDecisionSystem.team_of(state, player).tactical_settings(player)
	var freedom: float = settings["freedom"] as float
	freedom *= 0.68 + player.aggressiveness * 0.74
	freedom *= 1.18 - player.tactical_loyalty * 0.28
	var player_role: String = OffBallSystem.role(player)
	# 役割ごとの基準幅は毎回辞書を作らず、条件分岐で同じ値を返します（未知の役割は既定値）。
	var lateral_base: float = 62.0 if player_role == "DF" else (88.0 if player_role == "MF" else (104.0 if player_role == "FW" else 70.0))
	var forward_base: float = 34.0 if player_role == "DF" else (52.0 if player_role == "MF" else (68.0 if player_role == "FW" else 42.0))
	player.roam_timer -= dt
	if player.roam_timer <= 0.0:
		var lateral_limit: float = lateral_base * freedom
		var forward_limit: float = forward_base * freedom
		var forward_low: float = -forward_limit * (0.55 if has_possession else 0.85)
		var forward_high: float = forward_limit * (1.15 if has_possession else 0.70)
		var roam_x: float = rng.call("uniform", forward_low, forward_high) as float
		var roam_y: float = rng.call("uniform", -lateral_limit, lateral_limit) as float
		player.roam_target.set_values(roam_x, roam_y)
		player.roam_timer = rng.call("uniform", 1.1, 2.8) as float
	var blend: float = minf(1.0, dt * (0.85 + freedom * 0.35))
	player.roam.set_values(player.roam.x + (player.roam_target.x - player.roam.x) * blend, player.roam.y + (player.roam_target.y - player.roam.y) * blend)


# {
#   責務: [_team_context: チームごとのプレス順・距離順位・プレス役・ルーズボールの走者・パスカット役を求め、カテナチオを試します]
#   処理: [1: キャッシュに無ければ、ボールへの到達しやすさ・プレス傾向・保持者への警戒でプレス順、保持者（無ければボール）への距離の二乗で順位を安定して並べて保存; 2: 戦術からプレス人数と許可を決める; 3: タックル直後の回収役とゴール付近のルーズボールの走者を選ぶ; 4: 飛んでいる相手のパスの先へ届く選手を最大2人選ぶ; 5: 相手保持でカテナチオが空いていれば城塞ブロックの持ち主を試す]
#   引数: [state: 試合状態; team: チーム; outfield: GKと退場者を除く選手; owner: 保持者; pressure_cache: プレス順のキャッシュ; rng: 試合専用乱数]
#   戻り値: [Dictionary: nearest・rank・pressing・press_allowed・recovery・goal_runners・intercepts・settings・ball_progress]
#   副作用: [pressure_cacheとカテナチオの残り秒・再検討秒、スキルとスタミナ・集計を更新し、乱数を消費します]
# }
static func _team_context(state: MatchState, team: TeamState, outfield: Array, owner: PlayerState, owner_team: TeamState, pressure_cache: Dictionary, rng: Object) -> Dictionary:
	var ball: BallState = state.ball
	var ball_point: Array = [ball.position.x, ball.position.y]
	var cached: Variant = pressure_cache.get(team.side)
	var pressure_order: Array
	var distance_rank: Dictionary
	if cached == null:
		var keys: Array = []
		for player: PlayerState in outfield:
			var alert: float = 0.0
			if owner != null and owner_team != team:
				alert = (player.alertness.get(owner.identity, 0.50) as float) * 74.0
			keys.append(sqrt((player.position.x - (ball_point[0] as float)) * (player.position.x - (ball_point[0] as float)) + (player.position.y - (ball_point[1] as float)) * (player.position.y - (ball_point[1] as float)))  # PlaneMath.distance の展開
				/ maxf(0.55, 0.72 + PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["DashSpeed"] as float)) * 0.58)
				- PlayerBodySystem.behavior(player, "pressing") * 92.0 - alert)
		pressure_order = OffBallSystem.stable_sort(outfield, keys)
		var anchor: Array = PlaneMath.point_of(owner.position) if owner != null else ball_point
		var distance_keys: Array = []
		for player: PlayerState in outfield:
			distance_keys.append(OffBallSystem.distance_squared(player, anchor))
		distance_rank = {}
		var by_distance: Array = OffBallSystem.stable_sort(outfield, distance_keys)
		for index: int in by_distance.size():
			distance_rank[(by_distance[index] as PlayerState).identity] = index
		pressure_cache[team.side] = [pressure_order, distance_rank]
	else:
		pressure_order = (cached as Array)[0] as Array
		distance_rank = (cached as Array)[1] as Dictionary
	var nearest: PlayerState = pressure_order[0] as PlayerState
	var ball_progress: float = OffBallSystem._clamp(PassDecisionSystem.team_progress(team.direction, ball.position.x), 0.0, 1.0)
	var settings: Dictionary = team.tactical_settings(nearest)
	var press_count: int = maxi(2, int(settings["pressers"] as float))
	if owner_team != null and owner_team != team and ball_progress < 0.46:
		press_count = maxi(press_count, 3)
	var pressing: Array = pressure_order.slice(0, mini(4, press_count))
	var press_limit: float = (maxf(0.0, minf(0.96, float(maxf(0.78, (settings["press_trigger"] as float) + 0.18)))))  # 展開: _clamp
	var tackle_recovery: bool = owner == null and ball.recovery_timer > 0.0 and ball.recovery_team == team
	var recovery: Array = pressure_order.slice(0, 2) if tackle_recovery else []
	var goal_base: Array = OffBallSystem.goal_urgency_base(state, team)
	var urgency: Array = OffBallSystem.goal_urgency_for_player(goal_base, ball_point, null)
	var attacking_urgency: float = urgency[0] as float
	var defending_urgency: float = urgency[1] as float
	var loose_urgency: float = maxf(attacking_urgency, defending_urgency) if owner == null else 0.0
	var goal_runners: Array = []
	if loose_urgency > 0.18:
		var rush_keys: Array = []
		for candidate: PlayerState in outfield:
			rush_keys.append(_goal_rush_score(candidate, ball_point, attacking_urgency, defending_urgency))
		goal_runners = OffBallSystem.stable_sort(outfield, rush_keys).slice(0, 3 if loose_urgency > 0.58 else 2)
	var intercepts: Dictionary = _intercept_targets(state, team, outfield, owner)
	if owner_team != null and owner_team != team and (state.catenaccio_timer[team.side] as float) <= 0.0 and (state.catenaccio_cooldown[team.side] as float) <= 0.0:
		_try_fortress(state, team, outfield, ball_progress, rng)
	return {"nearest": nearest, "rank": distance_rank, "pressing": pressing, "press_allowed": ball_progress <= press_limit, "recovery": recovery,
		"goal_runners": goal_runners, "intercepts": intercepts, "settings": settings, "ball_progress": ball_progress,
		"goal_base": goal_base, "goal_key": _ball_key(state)}


# {
#   責務: [_ball_key: ボールの位置・速さ・保持者を、共通の切迫度を作り直すかの照合用に並べます]
#   処理: [1: ボールの位置x・y、速さx・y、保持者を順に並べる]
#   引数: [state: 試合状態]
#   戻り値: [Array: [位置x, 位置y, 速さx, 速さy, 保持者]]
# }
static func _ball_key(state: MatchState) -> Array:
	var ball: BallState = state.ball
	return [ball.position.x, ball.position.y, ball.velocity.x, ball.velocity.y, ball.owner]


# {
#   責務: [_goal_urgency_for: 選手から見たゴールの切迫度を、チームの文脈に保存した共通部分から求めます]
#   処理: [1: ボールの照合用の並びが保存時と同じならその共通部分を使い、違えば共通部分を求め直して文脈へ保存する; 2: 選手を指定したら到達しやすさを掛けて切迫度を返す]
#   引数: [state: 試合状態; team: チーム; player: 選手（nullなら到達しやすさを掛けない）; context: チームの文脈]
#   戻り値: [Array: [攻撃の切迫度, 守備の切迫度]]
#   副作用: [context の goal_base と goal_key を、共通部分を求め直した時だけ更新します]
# }
static func _goal_urgency_for(state: MatchState, team: TeamState, player: PlayerState, context: Dictionary) -> Array:
	var key: Array = _ball_key(state)
	if context["goal_key"] != key:
		context["goal_base"] = OffBallSystem.goal_urgency_base(state, team)
		context["goal_key"] = key
	var at: Array = [key[0], key[1]]
	return OffBallSystem.goal_urgency_for_player(context["goal_base"] as Array, at, player)


# {
#   責務: [_goal_rush_score: ゴール付近のルーズボールへ走る選手の評価（小さいほど優先）を返します]
#   処理: [1: ボールまでの到達時間を全力走の速さ（下限45）から求める; 2: 守備の切迫度が攻撃以上ならブロックと奪取、そうでなければシュートとゴール前の傾向を専門値にし、役割の加点を決める; 3: 知性と混ぜた判断を引く]
#   引数: [candidate: 選手; ball_point: ボール[x,y]; attacking_urgency: 攻撃の切迫度; defending_urgency: 守備の切迫度]
#   戻り値: [float: 評価]
# }
static func _goal_rush_score(candidate: PlayerState, ball_point: Array, attacking_urgency: float, defending_urgency: float) -> float:
	var arrival: float = sqrt((candidate.position.x - (ball_point[0] as float)) * (candidate.position.x - (ball_point[0] as float)) + (candidate.position.y - (ball_point[1] as float)) * (candidate.position.y - (ball_point[1] as float))) / maxf(45.0,  # PlaneMath.distance の展開
		movement_speed("DASH", PlayerBodySystem.effective_stat(candidate, (candidate.definition.normalized_stats["DashSpeed"] as float))))
	var specialist: float
	var role_bonus: float
	var candidate_role: String = OffBallSystem.role(candidate)
	if defending_urgency >= attacking_urgency:
		specialist = PlayerBodySystem.effective_stat(candidate, PlayerBodySystem.behavior(candidate, "shot_blocking")) * 0.52 \
			+ PlayerBodySystem.effective_stat(candidate, (candidate.definition.normalized_stats["StealTechnique"] as float)) * 0.48
		role_bonus = 0.22 if candidate_role == "DF" else (0.08 if candidate_role == "MF" else 0.0)
	else:
		specialist = PlayerBodySystem.effective_stat(candidate, (candidate.definition.normalized_stats["ShootingTechnique"] as float)) * 0.58 \
			+ PlayerBodySystem.effective_stat(candidate, PlayerBodySystem.behavior(candidate, "goal_poaching")) * 0.42
		role_bonus = 0.22 if candidate_role == "FW" else (0.09 if candidate_role == "MF" else 0.0)
	var judgment: float = IntelligenceRules.blended_judgment(specialist, PlayerBodySystem.effective_intelligence(candidate), 0.68)
	return arrival - judgment * 0.42 - role_bonus


# {
#   責務: [_intercept_targets: 相手が出して飛んでいるパスの先へ届く選手と、その狙う地点を返します]
#   処理: [1: 保持者なし・受け手が相手・ボール速さ55超の時だけ; 2: 各選手の読み（パスカット能力と傾向を知性と混ぜる）から先の地点を求め、届く距離内なら候補へ; 3: 評価で安定して並べ、先頭の読みが0.72以上なら2人、それ以外は1人]
#   引数: [state: 試合状態; team: チーム; outfield: GKと退場者を除く選手; owner: 保持者]
#   戻り値: [Dictionary: 識別名から地点[x,y]]
# }
static func _intercept_targets(state: MatchState, team: TeamState, outfield: Array, owner: PlayerState) -> Dictionary:
	var result: Dictionary = {}
	var ball: BallState = state.ball
	var speed: float = sqrt(ball.velocity.x * ball.velocity.x + ball.velocity.y * ball.velocity.y)
	if owner != null or ball.intended == null or PassDecisionSystem.team_of(state, ball.intended) == team or speed <= 55.0:
		return result
	var flight: Array = PlaneMath.safe_normalize([ball.velocity.x, ball.velocity.y])
	var candidates: Array = []
	var keys: Array = []
	for candidate: PlayerState in outfield:
		var interception: float = PlayerBodySystem.effective_stat(candidate, (candidate.definition.normalized_stats["PassInterception"] as float))
		var intelligence: float = PlayerBodySystem.effective_intelligence(candidate)
		var behavior: float = PlayerBodySystem.effective_stat(candidate, PlayerBodySystem.behavior(candidate, "interception"))
		var reading: float = IntelligenceRules.blended_judgment(interception * 0.62 + behavior * 0.38, intelligence, 0.70)
		var reach: float = 42.0 + reading * 112.0
		var future_ball: Array = [ball.position.x + (flight[0] as float) * reach, ball.position.y + (flight[1] as float) * reach]
		var distance_to_lane: float = sqrt((candidate.position.x - (future_ball[0] as float)) * (candidate.position.x - (future_ball[0] as float)) + (candidate.position.y - (future_ball[1] as float)) * (candidate.position.y - (future_ball[1] as float)))  # PlaneMath.distance の展開
		if distance_to_lane <= (72.0 + clampf(float(reading), 0.0, 1.0) * 188.0):  # 展開: interception_reach
			candidates.append([candidate, future_ball, reading])
			keys.append(distance_to_lane - reading * 82.0)
	var ordered: Array = OffBallSystem.stable_sort(candidates, keys)
	var limit: int = 2 if not ordered.is_empty() and ((ordered[0] as Array)[2] as float) >= 0.72 else 1
	for entry: Variant in ordered.slice(0, limit):
		result[((entry as Array)[0] as PlayerState).identity] = (entry as Array)[1]
	return result


# {
#   責務: [_try_fortress: 城塞ブロックの持ち主のうち最も適した選手でカテナチオを試します]
#   処理: [1: スキルを持ち再使用待ちが無くスキル未実行の選手を集める; 2: 身体の使い方と知性の判断が最大（同値は先）の選手を呼び手にする; 3: 自陣の危険度から状況、奪取と身体から実行の質を作って試す; 4: 成功なら再検討15秒・残り5秒、失敗なら再検討2秒]
#   引数: [state: 試合状態; team: チーム; outfield: GKと退場者を除く選手; ball_progress: ボールの進行度; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [catenaccio_cooldown・catenaccio_timer・スキル・スタミナ・集計・乱数を更新します]
# }
static func _try_fortress(state: MatchState, team: TeamState, outfield: Array, ball_progress: float, rng: Object) -> void:
	var caller: PlayerState = null
	var best: float = 0.0
	for player: PlayerState in outfield:
		if not SkillSystem.holds(player, FORTRESS_BLOCK) or (player.body.skill_cooldowns.get(FORTRESS_BLOCK, 0.0) as float) > 0.0 or player.body.skill_command != "IDLE":
			continue
		var value: float = IntelligenceRules.blended_judgment(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["PhysicalPlayQuality"] as float)),
			PlayerBodySystem.effective_intelligence(player), 0.52)
		if caller == null or value > best:
			caller = player
			best = value
	if caller == null:
		return
	var defensive_danger: float = (maxf(0.0, minf(1.0, float((0.62 - ball_progress) / 0.50))))  # 展開: _clamp
	var execution: float = IntelligenceRules.blended_judgment(
		(PlayerBodySystem.effective_stat(caller, (caller.definition.normalized_stats["StealTechnique"] as float))
			+ PlayerBodySystem.effective_stat(caller, (caller.definition.normalized_stats["PhysicalPlayQuality"] as float))) * 0.5,
		PlayerBodySystem.effective_intelligence(caller), 0.64)
	var activated: bool = SkillSystem.try_activate(state, caller, FORTRESS_BLOCK, 0.22 + defensive_danger * 0.66, execution, rng, 3.2)
	state.catenaccio_cooldown[team.side] = 15.0 if activated else 2.0
	if activated:
		state.catenaccio_timer[team.side] = 5.0


# {
#   責務: [update_player_movement: 全選手の行動・目標・移動を一刻み進めます（Pythonのupdate_player_movement）]
#   処理: [1: 演算経過が期限以上か保持者が変わったら共有キャッシュを作り直す（期限+0.10秒）; 2: HOME→AWAYの順にチームの文脈（プレス順・走者・パスカット役・カテナチオ）を求める; 3: 名簿順に各選手のタイマー・徘徊・再判断秒を進め、休息の解除と開始を判断し、状態に応じた行動と目標を決め; 4: 激しい行動の可否とダッシュの可否で調整し、行動を発行して移動・場内への丸め・GKのエリア制限・速度・スタミナを更新]
#   引数: [state: 試合状態; dt: 経過秒; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [全選手の位置・速度・目標・行動・移動・タイマー・スタミナ・スキル・判断キャッシュ・徘徊と、共有キャッシュ・カテナチオ・集計・乱数を更新します]
# }
static func update_player_movement(state: MatchState, dt: float, rng: Object) -> void:
	var owner: PlayerState = state.ball.owner
	if state.clock.simulation_elapsed >= state.shared_movement_context_expiry or owner != state.shared_movement_context_owner:
		clear_shared_caches(state)
		state.shared_movement_context_expiry = state.clock.simulation_elapsed + 0.10
		state.shared_movement_context_owner = owner
	# Pythonはキャッシュが無い時だけ使い捨ての辞書を使います（getattrの既定値）。
	var pressure_cache: Dictionary = state.pressure_context_cache as Dictionary if state.pressure_context_cache != null else {}
	var owner_team: TeamState = null if owner == null else PassDecisionSystem.team_of(state, owner)
	for team: TeamState in [state.home, state.away]:
		var outfield: Array = []
		for player: PlayerState in team.players:
			if not PassDecisionSystem.is_keeper(player) and not player.sent_off:
				outfield.append(player)
		if outfield.is_empty():
			continue
		var context: Dictionary = _team_context(state, team, outfield, owner, owner_team, pressure_cache, rng)
		for player: PlayerState in team.players:
			if player.sent_off:
				player.velocity.set_values(0, 0)
				continue
			_move_player(state, team, player, owner, owner_team, context, dt, rng)


# {
#   責務: [_move_player: 一人の選手の行動を決めて移動させます]
#   処理: [1: タイマー・徘徊・再判断秒を進める; 2: ボールとゴールの切迫度から休息を解除・開始; 3: 状態ごとの分岐で行動・目標・移動を決める; 4: 激しい行動とダッシュを調整; 5: 行動を発行し、弾き飛ばし・スライド・転倒・通常移動で位置を進め、場内とGKのエリアへ丸め、速度とスタミナを更新]
#   引数: [state: 試合状態; team: チーム; player: 選手; owner: 保持者; owner_team: 保持者のチーム; context: チームの文脈; dt: 経過秒; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [選手の状態と乱数を更新します]
# }
static func _move_player(state: MatchState, team: TeamState, player: PlayerState, owner: PlayerState, owner_team: TeamState, context: Dictionary, dt: float, rng: Object) -> void:
	var body: PlayerBodyState = player.body
	var previous_x: float = player.position.x
	var previous_y: float = player.position.y
	PlayerBodySystem.tick_timers(player, dt)
	update_roaming(state, player, dt, owner_team == team, rng)
	player.ai_rethink_timer = maxf(0.0, player.ai_rethink_timer - dt)
	var ball_x: float = state.ball.position.x
	var ball_y: float = state.ball.position.y
	var ball_distance: float = sqrt((player.position.x - ball_x) * (player.position.x - ball_x) + (player.position.y - ball_y) * (player.position.y - ball_y))  # PlaneMath.distance の展開
	var urgency: Array = _goal_urgency_for(state, team, player, context)
	var attack_urgency: float = urgency[0] as float
	var defense_urgency: float = urgency[1] as float
	var goal_urgency: float = maxf(attack_urgency, defense_urgency)
	if body.relax_timer > 0.0 and (ball_distance < 250.0 or goal_urgency > 0.16):
		body.relax_timer = 0.0
		if body.skill_command == "SKILL_COOLDOWN_REST":
			body.skill_command = "IDLE"
			body.skill_timer = 0.0
	if not PassDecisionSystem.is_keeper(player) and player != owner and body.relax_timer <= 0.0 and body.skill_command == "IDLE" \
			and PlayerBodySystem.conservation(player) > 0.34 and ball_distance > 390.0 and not (player in (context["pressing"] as Array)) and goal_urgency < 0.16:
		var relax_execution: float = IntelligenceRules.blended_judgment(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["StaminaManagement"] as float)),
			PlayerBodySystem.effective_intelligence(player), 0.64)
		if SkillSystem.try_activate(state, player, COOLDOWN_REST, 0.34 + PlayerBodySystem.conservation(player) * 0.52, relax_execution, rng, 3.2):
			body.relax_timer = 3.2
	var decided: Array = _decide(state, team, player, owner, owner_team, context, attack_urgency, defense_urgency, goal_urgency, rng)
	var action: String = decided[0] as String
	var locomotion: String = decided[1] as String
	if action in INTENSE_ACTIONS and not (player.body.z > 0.5) and not PlayerBodySystem.can_use_intense_action(player):  # 展開: airborne
		if goal_urgency > 0.34 and PlayerBodySystem.can_use_intense_action(player, true):
			pass
		elif not (action in BALL_PURSUIT):
			var fallback: Array = shape_position(state, player, owner_team == team)
			player.target.set_values(fallback[0] as float, fallback[1] as float)
			action = "COVER" if owner != null and owner_team != team else "RETURN_POSITION"
			locomotion = "WALK"
		else:
			locomotion = "WALK"
	if locomotion == "DASH" and not PlayerBodySystem.can_dash(player, action, goal_urgency > 0.34):
		locomotion = "WALK"
	var move_x: float = player.target.x - player.position.x
	var move_y: float = player.target.y - player.position.y
	var distance: float = sqrt(move_x * move_x + move_y * move_y)
	PlayerBodySystem.issue_action(player, action, [player.target.x, player.target.y])
	if body.knockback_timer > 0.0:
		PlayerBodySystem.set_movement(player, "IDLE")
		player.position.set_values(player.position.x + body.knockback_velocity.x * dt, player.position.y + body.knockback_velocity.y * dt)
		var decay: float = pow(0.08, dt)
		body.knockback_velocity.set_values(body.knockback_velocity.x * decay, body.knockback_velocity.y * decay)
	elif (player.body.slide_timer > 0.0):  # 展開: slide_active
		PlayerBodySystem.set_movement(player, "IDLE")
		var progress: float = 1.0 - body.slide_timer / body.slide_duration if body.slide_duration > 0.0 else 1.0
		var slide_speed: float = 232.0 - progress * 126.0
		player.position.set_values(player.position.x + body.slide_direction_x * slide_speed * dt, player.position.y + body.slide_direction_y * slide_speed * dt)
	elif body.fallen_timer > 0.0 and not (player.body.z > 0.5):  # 展開: airborne
		PlayerBodySystem.set_movement(player, "IDLE")
	elif distance > 1.0:
		if locomotion == "WALK" and distance > 165.0 and PlayerBodySystem.can_dash(player, action):
			locomotion = "DASH"
		PlayerBodySystem.set_movement(player, locomotion, goal_urgency > 0.34)
		var speed: float = _speed(state, team, player, owner, owner_team)
		var step: float = minf(distance, speed * dt)
		# distance は 1.0 超なので、PlaneMath.safe_normalize の長さ（同じ式の平方根）で割る（配列を作らない）
		player.position.set_values(player.position.x + (move_x / distance) * step, player.position.y + (move_y / distance) * step)
	else:
		PlayerBodySystem.set_movement(player, "IDLE")
	# OffBallSystem.field() と同じ境界（左・上・左+幅・上+高さ）を配列なしで求める
	var rect: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var field_left: float = rect[0] as float
	var field_top: float = rect[1] as float
	var field_right: float = field_left + (rect[2] as float)
	var field_bottom: float = field_top + (rect[3] as float)
	player.position.set_values((maxf(float(field_left + 10.0), minf(float(field_right - 10.0), float(player.position.x)))),
		(maxf(float(field_top + 10.0), minf(float(field_bottom - 10.0), float(player.position.y)))))  # 展開: _clamp
	if PassDecisionSystem.is_keeper(player):
		var may_leave_area: bool = body.keeper_attack_timer > 0.0 and (keeper_attack_is_safe(state, player)[0] as bool)
		if not may_leave_area:
			var inside: Array = clamp_to_goalkeeper_area(team.direction, PlaneMath.point_of(player.position), 7.0)
			player.position.set_values(inside[0] as float, inside[1] as float)
	var span: float = maxf(0.001, dt)
	player.velocity.set_values((player.position.x - previous_x) / span, (player.position.y - previous_y) / span)
	PlayerBodySystem.update_stamina(player, dt)


# {
#   責務: [_speed: 通常移動の毎秒の速さを求めます]
#   処理: [1: 保持者がドリブル系の行動ならドリブル速度、それ以外は移動コマンドの能力で速さを出す; 2: 戦術の速さ・個人倍率・疲労・会場を掛ける; 3: 高速ドリブル・追走・猛追プレス・カウンター中の倍率を掛ける]
#   引数: [state: 試合状態; team: チーム; player: 選手; owner: 保持者; owner_team: 保持者のチーム]
#   戻り値: [float: 速さ]
# }
static func _speed(state: MatchState, team: TeamState, player: PlayerState, owner: PlayerState, owner_team: TeamState) -> float:
	var body: PlayerBodyState = player.body
	var speed: float
	if player == owner and body.action_command in DRIBBLE_ACTIONS:
		speed = (29.0 + 126.0 * pow(clampf(float((player.definition.normalized_stats["DribbleSpeed"] as float)), 0.0, 1.0), 1.30))  # 展開: dribble_movement_speed
	else:
		var ability: float = (player.definition.normalized_stats["DashSpeed"] as float) if body.movement_command == "DASH" else (player.definition.normalized_stats["WalkSpeed"] as float)
		speed = movement_speed(body.movement_command, ability)
	speed *= (team.tactical_settings(player)["speed"] as float) * player.skill * PlayerBodySystem.fatigue_factor(player) * PlayerBodySystem.venue_factor(player)
	if body.high_speed_dribble_timer > 0.0:
		speed *= 1.24 + PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["DribbleSpeed"] as float)) * 0.18
	if body.chasing_timer > 0.0:
		speed *= 1.26 + PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["DashSpeed"] as float)) * 0.18
	if body.demon_press_timer > 0.0:
		speed *= 1.18 + PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["DashSpeed"] as float)) * 0.12
	if (state.counterattack_timer.get(team.side, 0.0) as float) > 0.0 and owner_team == team:
		speed *= 1.07
	return speed


# {
#   責務: [_set_target: 選手の目標を点[x,y]にします]
#   処理: [1: 目標座標を置き換える]
#   引数: [player: 選手; point: 点[x,y]]
#   戻り値: [void]
# }
static func _set_target(player: PlayerState, point: Array) -> void:
	player.target.set_values(point[0] as float, point[1] as float)


# {
#   責務: [_decide: 選手の状態に応じて行動と移動を決め、目標を設定します]
#   処理: [0: 判断の文脈の保持者は参照の循環を避けるためインスタンスIDで持ち、Pythonのisと同じく同一の物かを比べる; 1: 弾き飛ばし・転倒・休息・スライド・予約キック・空中の継続を優先; 2: GK・保持者・パスの受け手・パスカット・ルーズボール・連携の順に分岐; 3: 相手保持でプレス役ならプレス判断; 4: それ以外は陣形位置へ向かい、味方保持なら攻撃のラン、相手保持なら守備の判断、ルーズなら戻る]
#   引数: [state: 試合状態; team: チーム; player: 選手; owner: 保持者; owner_team: 保持者のチーム; context: チームの文脈; attack_urgency・defense_urgency・goal_urgency: 選手から見た切迫度; rng: 試合専用乱数]
#   戻り値: [Array: [行動, 移動]]
#   副作用: [選手の目標・スキル・判断キャッシュと乱数を更新します]
# }
static func _decide(state: MatchState, team: TeamState, player: PlayerState, owner: PlayerState, owner_team: TeamState, context: Dictionary,
		attack_urgency: float, defense_urgency: float, goal_urgency: float, rng: Object) -> Array:
	var body: PlayerBodyState = player.body
	var pending_player: Variant = state.pending_kick.get("player") if not state.pending_kick.is_empty() else null
	if body.knockback_timer > 0.0:
		_set_target(player, [player.position.x + body.knockback_velocity.x * 0.08, player.position.y + body.knockback_velocity.y * 0.08])
		return ["STAGGER", "IDLE"]
	if body.fallen_timer > 0.0 and not (player.body.z > 0.5):  # 展開: airborne
		_set_target(player, PlaneMath.point_of(player.position))
		return ["HOLD_POSITION", "IDLE"]
	if body.relax_timer > 0.0:
		_set_target(player, PlaneMath.point_of(player.position))
		return ["SKILL_COOLDOWN_REST", "IDLE"]
	if (player.body.slide_timer > 0.0):  # 展開: slide_active
		_set_target(player, [player.position.x + body.slide_direction_x * 40.0, player.position.y + body.slide_direction_y * 40.0])
		return [state.pending_kick["command"] as String if pending_player == player.identity else "SLIDE_TACKLE", "IDLE"]
	if pending_player == player.identity:
		_set_target(player, PlaneMath.point_of(player.position))
		return [state.pending_kick["command"] as String, "IDLE"]
	if (player.body.z > 0.5) and body.action_command in AIRBORNE_ACTIONS:  # 展開: airborne
		_set_target(player, PlaneMath.point_of(body.command_target))
		return [body.action_command, "WALK"]
	if PassDecisionSystem.is_keeper(player):
		return _keeper(state, team, player, owner, owner_team, context["ball_progress"] as float, defense_urgency, rng)
	if player == owner:
		return _owner(state, team, player, context["settings"] as Dictionary, attack_urgency, rng)
	var ball: BallState = state.ball
	if owner == null and ball.intended == player:
		var reception: Array = PlaneMath.point_of(ball.intended_destination)
		var remaining: Array = [(reception[0] as float) - ball.position.x, (reception[1] as float) - ball.position.y]
		# 展開: dot
		if ((remaining[0] as float) * (remaining[0] as float) + (remaining[1] as float) * (remaining[1] as float)) < 18.0 * 18.0 or ((remaining[0] as float) * (([ball.velocity.x, ball.velocity.y])[0] as float) + (remaining[1] as float) * (([ball.velocity.x, ball.velocity.y])[1] as float)) <= 0.0:  # PlaneMath.dot の展開
			reception = [ball.position.x, ball.position.y]
		_set_target(player, reception)
		return ["RECEIVE_PASS", "DASH"]
	var intercepts: Dictionary = context["intercepts"] as Dictionary
	if intercepts.has(player.identity):
		_set_target(player, intercepts[player.identity] as Array)
		return ["INTERCEPT_PASS", "DASH"]
	var recovery: Array = context["recovery"] as Array
	var goal_runners: Array = context["goal_runners"] as Array
	var nearest: PlayerState = context["nearest"] as PlayerState
	if owner == null and (player == nearest or player in recovery or player in goal_runners):
		return _loose_ball(state, player, player in recovery, player in goal_runners, defense_urgency, goal_urgency)
	var partner: PlayerState = body.combination_partner
	if body.combination_timer > 0.0 and partner != null and ((owner == partner and owner_team == team) or (owner == null and ball.intended == partner)):
		_set_target(player, PlaneMath.point_of(body.combination_target))
		return ["CREATE_PASS_LANE", "DASH" if body.combination_quality >= 0.52 and PlayerBodySystem.can_dash(player, "CREATE_PASS_LANE") else "WALK"]
	var press_allowed: bool = context["press_allowed"] as bool
	var rank: Dictionary = context["rank"] as Dictionary
	if owner != null and owner_team != team and player in (context["pressing"] as Array) and (press_allowed or player == nearest):
		var press_shape: Array = shape_position(state, player, false)
		var allowed: bool = press_allowed or player == nearest
		var pressed_context: Array = ["press", owner.get_instance_id(), allowed]
		var pressed: Array = OffBallSystem.reuse_cached_decision(player, pressed_context)
		if pressed.is_empty():
			pressed = OffBallSystem.cached_off_ball_decision(state, player, pressed_context,
				func() -> Array: return DefensiveActionSystem.choose_defensive_action(state, player, press_shape, owner, true, allowed, rank, rng))
		_set_target(player, pressed[1] as Array)
		return [pressed[0], pressed[2]]
	var shape: Array = shape_position(state, player, owner_team == team)
	_set_target(player, shape)
	if owner_team == team:
		if owner != null:
			var run_context: Array = ["attack", owner.get_instance_id(), int(state.possession_stagnation * 2.0)]
			var run: Array = OffBallSystem.reuse_cached_decision(player, run_context)
			if run.is_empty():
				run = OffBallSystem.cached_off_ball_decision(state, player, run_context,
					func() -> Array: return OffBallSystem.choose_attacking_run(state, player, shape, owner, rng))
			_set_target(player, run[1] as Array)
			return [run[0], run[2]]
		return ["SUPPORT", "WALK"]
	if owner != null:
		var defended_context: Array = ["defend", owner.get_instance_id(), press_allowed]
		var defended: Array = OffBallSystem.reuse_cached_decision(player, defended_context)
		if defended.is_empty():
			defended = OffBallSystem.cached_off_ball_decision(state, player, defended_context,
				func() -> Array: return DefensiveActionSystem.choose_defensive_action(state, player, shape, owner, false, press_allowed, rank, rng))
		_set_target(player, defended[1] as Array)
		return [defended[0], defended[2]]
	return ["RETURN_POSITION", "WALK"]


# {
#   責務: [_loose_ball: 保持者がいない時に、最寄り・回収役・ゴール付近の走者がボールへ向かう行動を決めます]
#   処理: [1: 知性に応じた先読み秒（回収役は0.14以上）でボールの先へ目標を置き場内へ丸める; 2: 守備の切迫度0.52超でシュート中ならブロック; 3: 回収役・走者は回収; 4: ボールが速ければ追従; 5: それ以外は歩いて回収]
#   引数: [state: 試合状態; player: 選手; is_recovery: 回収役か; is_runner: 走者か; defense_urgency: 守備の切迫度; goal_urgency: 切迫度の大きい方]
#   戻り値: [Array: [行動, 移動]]
#   副作用: [選手の目標を更新します]
# }
static func _loose_ball(state: MatchState, player: PlayerState, is_recovery: bool, is_runner: bool, defense_urgency: float, goal_urgency: float) -> Array:
	var f: Array = OffBallSystem.field()
	var ball: BallState = state.ball
	var lead: float = 0.08 + PlayerBodySystem.effective_intelligence(player) * 0.10
	if is_recovery:
		lead = maxf(lead, 0.14)
	_set_target(player, [(maxf(float((f[0] as float) + 8.0), minf(float((f[2] as float) - 8.0), float(ball.position.x + ball.velocity.x * lead)))),
		(maxf(float((f[1] as float) + 8.0), minf(float((f[3] as float) - 8.0), float(ball.position.y + ball.velocity.y * lead))))])  # 展開: _clamp
	if defense_urgency > 0.52 and KeeperSaveSystem.ball_is_shot(ball):
		return ["BLOCK_SHOT", "DASH" if PlayerBodySystem.can_dash(player, "BLOCK_SHOT", true) else "WALK"]
	if is_recovery or is_runner:
		return ["RECOVER_LOOSE_BALL", "DASH" if PlayerBodySystem.can_dash(player, "RECOVER_LOOSE_BALL", goal_urgency > 0.34) else "WALK"]
	if sqrt(ball.velocity.x * ball.velocity.x + ball.velocity.y * ball.velocity.y) > 60.0:
		return ["FOLLOW_BALL", "DASH" if PlayerBodySystem.can_dash(player, "FOLLOW_BALL", goal_urgency > 0.34) else "WALK"]
	return ["RECOVER_LOOSE_BALL", "WALK"]


# {
#   責務: [_keeper: GKの行動（先読みセーブ・セーブ・保持・エリア内のルーズボール・角度を詰める・攻撃参加・巡回）を決めます]
#   処理: [1: 巡回位置を求める; 2: 向かってくるシュートなら読みを準備; 3: 攻撃参加の安全を判定し、危険なら残り秒を0、空きならスイーパーキーパーを試す; 4: 状況の優先順に目標と行動を決める]
#   引数: [state: 試合状態; team: チーム; player: GK; owner: 保持者; owner_team: 保持者のチーム; ball_progress: ボールの進行度; defense_urgency: 守備の切迫度; rng: 試合専用乱数]
#   戻り値: [Array: [行動, 移動]]
#   副作用: [GKの目標・読み・スキル・攻撃参加の残り秒と乱数を更新します]
# }
static func _keeper(state: MatchState, team: TeamState, player: PlayerState, owner: PlayerState, owner_team: TeamState, ball_progress: float, defense_urgency: float,
		rng: Object) -> Array:
	var f: Array = OffBallSystem.field()
	var body: PlayerBodyState = player.body
	var ball: BallState = state.ball
	var center_y: float = f[5] as float
	var goal_x: float = (f[0] as float) + 24.0 if team.direction == 1 else (f[2] as float) - 24.0
	var goal_center: Array = [goal_x, center_y]
	var patrol_depth: float = (maxf(42.0, minf(float(PENALTY_AREA_DEPTH * 0.68), float(46.0 + ball_progress * (PENALTY_AREA_DEPTH * 0.48) + (30.0 if owner_team == team else 0.0)))))  # 展開: _clamp
	var patrol_target: Array = clamp_to_goalkeeper_area(team.direction, [goal_x + team.direction * patrol_depth, center_y + (ball.position.y - center_y) * 0.56])
	var incoming_shot: bool = owner == null and KeeperSaveSystem.ball_is_shot(ball) and ball.velocity.x * team.direction < 0
	if incoming_shot:
		KeeperSaveSystem.prepare_keeper_read(state, player, rng)
	var safe: Array = keeper_attack_is_safe(state, player)
	var safe_attack: bool = safe[0] as bool
	if not safe_attack:
		body.keeper_attack_timer = 0.0
	elif body.keeper_attack_timer <= 0.0 and body.skill_command == "IDLE":
		var attack_execution: float = IntelligenceRules.blended_judgment(
			PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["PassingTechnique"] as float)) * 0.44
			+ PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["GoalStopping"] as float)) * 0.24
			+ player.position_awareness * 0.32, PlayerBodySystem.effective_intelligence(player), 0.78)
		if SkillSystem.try_activate(state, player, SWEEPER_KEEPER, safe[1] as float, attack_execution, rng, 4.5):
			body.keeper_attack_timer = 4.5
	if body.super_save_timer > 0.0 and incoming_shot:
		_set_target(player, [goal_x, body.keeper_read_y])
		return ["SKILL_EARLY_READ_SAVE", "DASH"]
	if incoming_shot:
		_set_target(player, [goal_x, body.keeper_read_y])
		return ["SAVE", "DASH" if PlayerBodySystem.can_dash(player, "SAVE", true) else "WALK"]
	if owner == player:
		_set_target(player, clamp_to_goalkeeper_area(team.direction, PlaneMath.point_of(player.position)))
		return ["HOLD_POSITION", "WALK"]
	if owner == null and KeeperContactSystem.point_in_own_penalty_area(team.direction, ball.position.x, ball.position.y):
		var prediction_time: float = OffBallSystem._clamp(PlaneMath.distance(PlaneMath.point_of(player.position), [ball.position.x, ball.position.y]) / 520.0, 0.05, 0.32)
		var predicted: Array = [ball.position.x + ball.velocity.x * prediction_time, ball.position.y + ball.velocity.y * prediction_time]
		_set_target(player, clamp_to_goalkeeper_area(team.direction, predicted, 7.0))
		return ["RECOVER_LOOSE_BALL", "DASH" if PlayerBodySystem.can_dash(player, "RECOVER_LOOSE_BALL", defense_urgency > 0.34) else "WALK"]
	if owner != null and owner_team != team and KeeperContactSystem.point_in_own_penalty_area(team.direction, owner.position.x, owner.position.y, 26.0):
		var owner_point: Array = PlaneMath.point_of(owner.position)
		var approach: Array = OffBallSystem.lerp_point(goal_center, owner_point, 0.78)
		var retreat: Array = PlaneMath.safe_normalize(PlaneMath.sub(goal_center, owner_point))
		_set_target(player, clamp_to_goalkeeper_area(team.direction, [(approach[0] as float) + (retreat[0] as float) * 18.0, (approach[1] as float) + (retreat[1] as float) * 18.0], 7.0))
		return ["GUARD_GOAL", "DASH" if PlayerBodySystem.can_dash(player, "GUARD_GOAL") else "WALK"]
	if body.keeper_attack_timer > 0.0 and safe_attack:
		var attack_progress: float = minf(0.40, maxf(0.22, ball_progress - 0.28))
		_set_target(player, [PositioningSystem.progress_to_world_x(team.direction, attack_progress),
			(maxf(float(center_y - 150.0), minf(float(center_y + 150.0), float(center_y + (ball.position.y - center_y) * 0.34))))])  # 展開: _clamp
		return ["SKILL_SWEEPER_KEEPER", "DASH" if PlayerBodySystem.can_dash(player, "SKILL_SWEEPER_KEEPER") else "WALK"]
	_set_target(player, patrol_target)
	return ["GUARD_GOAL", "WALK"]


# {
#   責務: [_owner: 保持者の運び方（不屈の心・キャリーのスキル・スピンターン・通常のドリブルとキープ）を決めます]
#   処理: [1: 最寄りの相手と距離・横ずれを求める; 2: AWAYで鉄心が切れていれば不屈の心を試す; 3: キャリーのスキルを選ぶ; 4: 無ければ24〜78の圧力でスピンターンを試し、成功なら成功度を乱数込みで決めてルーレットを始める; 5: キャリー・ルーレット中・通常のドリブルの順に目標と行動を決める]
#   引数: [state: 試合状態; team: チーム; player: 保持者; settings: 最寄りのプレス役の戦術係数（Pythonと同じく運ぶ距離に使う）; attack_urgency: 攻撃の切迫度; rng: 試合専用乱数]
#   戻り値: [Array: [行動, 移動]]
#   副作用: [保持者の目標・スキル・鉄心・ルーレットの状態と乱数を更新します]
# }
static func _owner(state: MatchState, team: TeamState, player: PlayerState, settings: Dictionary, attack_urgency: float, rng: Object) -> Array:
	var f: Array = OffBallSystem.field()
	var body: PlayerBodyState = player.body
	var center_y: float = f[5] as float
	var nearest_opponent: PlayerState = OffBallSystem.nearest_opponent_to(state, player)
	var opponent_distance: float = OffBallSystem.distance(player, nearest_opponent)
	var lateral_gap: float = player.position.y - nearest_opponent.position.y
	if body.venue_role == "AWAY" and body.steel_heart_timer <= 0.0 and body.skill_command == "IDLE":
		var mental_execution: float = IntelligenceRules.blended_judgment(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["Mental"] as float)),
			PlayerBodySystem.effective_intelligence(player), 0.66)
		if SkillSystem.try_activate(state, player, UNBREAKABLE_HEART, 0.42 + (1.0 - PlayerBodySystem.venue_factor(player)) * 2.4, mental_execution, rng, 6.0):
			body.steel_heart_timer = 6.0
	var carry: Dictionary = CarrySkillRules.choose_owner_carry_skill(state, player, nearest_opponent, opponent_distance, rng)
	if carry.is_empty() and body.roulette_timer <= 0.0 and 24.0 < opponent_distance and opponent_distance < 78.0 and body.skill_command == "IDLE":
		var dribble_judgment: float = IntelligenceRules.blended_judgment(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["DribbleTechnique"] as float)),
			PlayerBodySystem.effective_intelligence(player), 0.68)
		var pressure_quality: float = (maxf(0.0, minf(1.0, float((78.0 - opponent_distance) / 54.0))))  # 展開: _clamp
		if SkillSystem.try_activate(state, player, SPIN_TURN, 0.28 + pressure_quality * 0.62, dribble_judgment, rng, 0.72):
			var defender_read: float = IntelligenceRules.blended_judgment(
				PlayerBodySystem.effective_stat(nearest_opponent, (nearest_opponent.definition.normalized_stats["StealTechnique"] as float)),
				PlayerBodySystem.effective_intelligence(nearest_opponent), 0.66)
			var roulette_success: float = OffBallSystem._clamp(0.48 + (dribble_judgment - defender_read) * 0.52 + (rng.call("uniform", -0.13, 0.13) as float), 0.08, 0.98)
			var side: float = 1.0 if lateral_gap >= 0 else -1.0
			if absf(lateral_gap) < 7.0:
				side = 1.0 if player.position.y < center_y else -1.0
			var turn: Array = PlaneMath.safe_normalize([float(team.direction), side * 0.62])
			body.roulette_timer = 0.68
			body.roulette_direction.set_values(turn[0] as float, turn[1] as float)
			body.roulette_success = clampf(roulette_success, 0.0, 1.0)
	if not carry.is_empty():
		_set_target(player, carry["target"] as Array)
		return [carry["command"], carry["locomotion"]]
	if body.roulette_timer > 0.0:
		var phase: float = (maxf(0.0, minf(1.0, float(1.0 - body.roulette_timer / 0.68))))  # 展開: _clamp
		var forward: float = team.direction * (28.0 + body.roulette_success * 52.0)
		var lateral: float = body.roulette_direction.y * sin(PI * phase) * 54.0
		var target_y: float = (maxf(float((f[1] as float) + 30.0), minf(float((f[3] as float) - 30.0), float(player.position.y + 0.0 + lateral))))  # 展開: _clamp
		_set_target(player, [player.position.x + forward + 0.0 * sin(PI * phase) * 54.0, target_y])
		return ["SKILL_SPIN_TURN", "WALK"]
	var lane_y: float
	if opponent_distance < 95.0:
		var avoid_side: float = 1.0 if lateral_gap >= 0 else -1.0
		if absf(lateral_gap) < 7.0:
			avoid_side = 1.0 if player.position.y < center_y else -1.0
		var protection: float = PhysicalRules.dribble_protection(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["DribblePhysical"] as float)),
			PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["PhysicalPlayQuality"] as float)))
		lane_y = player.position.y + avoid_side * (52.0 - protection * 32.0) + player.roam.y * 0.20
	else:
		lane_y = player.position.y + player.roam.y * 0.35
	lane_y = (maxf(float((f[1] as float) + 30.0), minf(float((f[3] as float) - 30.0), float(lane_y))))  # 展開: _clamp
	var carry_distance: float = 70.0 + (settings["push"] as float) * 28.0
	_set_target(player, [player.position.x + team.direction * carry_distance, lane_y])
	var action: String = "KEEP_BALL" if opponent_distance < 60.0 else "DRIBBLE"
	return [action, "DASH" if opponent_distance > 145.0 and PlayerBodySystem.can_dash(player, action, attack_urgency > 0.48) else "WALK"]
