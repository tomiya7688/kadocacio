# {
#   責務: [CarrySkillRules: ボール保持者のキャリー・ドリブルのスキル選択と、その周辺の空間評価（空いた走路・シュートコース・ゴールライン際の切り返し）を行います]
#   補足: [Pythonのmatch_engine.pyのopen_space_target・shot_lane_quality・enforce_goal_line_cutback・choose_owner_carry_skill・Player.can_consider_skillと同じ式・順序・乱数消費です。スキルの発動可否はSkillSystem（実スキル）で判定します。choose_owner_carry_skillの結果は保持者の毎刻み更新（update_player_movement）が使うため、呼出側の配線は後続の単位です]
# }
class_name CarrySkillRules
extends RefCounted
## Owner carry-skill choice and open-space helpers ported from Match (#128).

const ILLUSION_STEP: String = "幻惑ステップ"
const HEEL_REVERSE_TURN: String = "反転ヒールターン"
const TIGHT_TOUCH: String = "タイトタッチ"
const SPRINT_CARRY: String = "スプリントキャリー"
const ENERGY_KEEP: String = "エナジーキープ"
const PIVOT_KEEP: String = "楔のキープ"
const GOAL_HALF_HEIGHT: float = 76.0


# {
#   責務: [_field: 競技場の左・上・右・下・中央yを返します]
#   処理: [1: 契約の競技場から端を求め; 2: 中央yは上端+高さの半分（切り捨て）]
#   引数: []
#   戻り値: [Array: [left, top, right, bottom, center_y]]
# }
static func _field() -> Array:
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var left: float = field[0] as float
	var top: float = field[1] as float
	return [left, top, left + (field[2] as float), top + (field[3] as float), top + floorf((field[3] as float) / 2.0)]


# {
#   責務: [can_consider_skill: 通常の判断でスキルの発動を検討できるかを返します]
#   処理: [1: 所持・スキル未実行・再使用待ちなし・検討間隔なしを全て満たすか]
#   引数: [player: 選手; skill: スキル名]
#   戻り値: [bool: 検討できるならtrue]
# }
static func can_consider_skill(player: PlayerState, skill: String) -> bool:
	return SkillSystem.holds(player, skill) and player.body.skill_command == "IDLE" \
		and (player.body.skill_cooldowns.get(skill, 0.0) as float) <= 0.0 \
		and (player.body.skill_consider_cooldowns.get(skill, 0.0) as float) <= 0.0


# {
#   責務: [open_space_target: 前方の5候補から、相手との間隔・味方との間隔・走路の被りで最も良い空き地を選びます]
#   処理: [1: 起点に近い相手6人と味方を集め; 2: 5方向の候補を場内へ丸め; 3: 空き・友軍間隔・味方の狙い・前進度を評価して知性に応じたぶれを加え; 4: 最大を返す（同値は先）]
#   引数: [state: 試合状態; player: 選手; origin: 起点[x,y]; forward: 前進距離; rng: 試合専用乱数]
#   戻り値: [Array: 目標点[x,y]]
#   副作用: [候補ごとに乱数を1回(uniform)消費します]
# }
static func open_space_target(state: MatchState, player: PlayerState, origin: Array, forward: float, rng: Object) -> Array:
	var field: Array = _field()
	var indexed: Array = []
	var opponents: Array[PlayerState] = PassDecisionSystem.opponents_of(state, player)
	for index: int in opponents.size():
		var delta: Array = PlaneMath.sub(PlaneMath.point_of(opponents[index].position), origin)
		indexed.append([((delta[0] as float) * (delta[0] as float) + (delta[1] as float) * (delta[1] as float)), index, opponents[index]])  # PlaneMath.dot の展開
	# 距離の二乗の小さい順に並べ、同値は名簿順のままにします（Pythonの安定ソートと同じ）。
	indexed.sort_custom(func(a: Array, b: Array) -> bool: return (a[0] as float) < (b[0] as float) or ((a[0] as float) == (b[0] as float) and (a[1] as int) < (b[1] as int)))
	var close: Array[PlayerState] = []
	for entry: Array in indexed.slice(0, 6):
		close.append(entry[2] as PlayerState)
	var teammates: Array[PlayerState] = []
	for teammate: PlayerState in PassDecisionSystem.team_of(state, player).players:
		if teammate != player and not teammate.sent_off:
			teammates.append(teammate)
	var intelligence: float = PlayerBodySystem.effective_intelligence(player)
	var run_quality: float = TackleSystem.behavior_quality(player, "run_into_space", "DashSpeed")
	var best_score: float = -INF
	var best_point: Array = []
	for pair: Array in [[1.0, -1.0], [1.0, 1.0], [0.65, -1.45], [0.65, 1.45], [1.35, 0.0]]:
		var candidate: Array = [(origin[0] as float) + player.direction * forward * (pair[0] as float), (origin[1] as float) + 68.0 * (pair[1] as float)]
		candidate[0] = clampf(candidate[0] as float, (field[0] as float) + 24.0, (field[2] as float) - 24.0)
		candidate[1] = clampf(candidate[1] as float, (field[1] as float) + 24.0, (field[3] as float) - 24.0)
		var openness: float = 160.0
		var first: bool = true
		for opponent: PlayerState in close:
			var gap: float = sqrt(((candidate[0] as float) - opponent.position.x) * ((candidate[0] as float) - opponent.position.x) + ((candidate[1] as float) - opponent.position.y) * ((candidate[1] as float) - opponent.position.y))  # PlaneMath.distance の展開
			if first or gap < openness:
				openness = gap
				first = false
		var friendly_clearance: float = 180.0
		first = true
		for teammate: PlayerState in teammates:
			var gap: float = sqrt(((candidate[0] as float) - teammate.position.x) * ((candidate[0] as float) - teammate.position.x) + ((candidate[1] as float) - teammate.position.y) * ((candidate[1] as float) - teammate.position.y))  # PlaneMath.distance の展開
			if first or gap < friendly_clearance:
				friendly_clearance = gap
				first = false
		var target_claims: int = 0
		for teammate: PlayerState in teammates:
			# PlaneMath.distance の展開
			if sqrt((teammate.target.x - (candidate[0] as float)) * (teammate.target.x - (candidate[0] as float)) + (teammate.target.y - (candidate[1] as float)) * (teammate.target.y - (candidate[1] as float))) < 96.0 \
					and teammate.body.action_command in ["SUPPORT", "TRIANGLE_SUPPORT", "OVERLAP", "DIAGONAL_RUN", "RUN_INTO_SPACE"]:
				target_claims += 1
		var progress: float = PassDecisionSystem.team_progress(player.direction, candidate[0] as float)
		var score: float = openness * (0.58 + run_quality * 0.54) + progress * 70.0
		score += clampf(friendly_clearance, 0.0, 170.0) * (0.24 + intelligence * 0.20)
		score -= float(target_claims) * (42.0 + intelligence * 48.0)
		score = IntelligenceRules.perceived_utility(score, intelligence, rng, 38.0)
		if best_point.is_empty() or score > best_score:
			best_score = score
			best_point = candidate
	return best_point


# {
#   責務: [shot_lane_quality: ゴール前の3本のコースを調べ、中央の遮りだけで判断しないシュートコースの質を返します]
#   処理: [1: ゴール中央と上下0.62の3点への最短コース間隔（GKを除く相手）を92で割って0..1へ; 2: 中央の質へ、最良との差を判断力で加える]
#   引数: [owner: 保持者; opponents: 相手選手（退場を除く）]
#   戻り値: [float: コースの質]
# }
static func shot_lane_quality(owner: PlayerState, opponents: Array[PlayerState]) -> float:
	var field: Array = _field()
	var goal_x: float = field[2] as float if owner.direction == 1 else field[0] as float
	var qualities: Array[float] = []
	for offset: float in [-0.62, 0.0, 0.62]:
		var target: Array = [goal_x, (field[4] as float) + GOAL_HALF_HEIGHT * offset]
		var clearance: float = 150.0
		var first: bool = true
		for opponent: PlayerState in opponents:
			if PassDecisionSystem.is_keeper(opponent):
				continue
			var gap: float = PlaneMath.lane_distance(PlaneMath.point_of(opponent.position), PlaneMath.point_of(owner.position), target)
			if first or gap < clearance:
				clearance = gap
				first = false
		qualities.append(clampf(clearance / 92.0, 0.0, 1.0))
	var center_quality: float = qualities[1]
	var judgment: float = IntelligenceRules.blended_judgment(PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["ShootingTechnique"] as float)),
		PlayerBodySystem.effective_intelligence(owner), 0.60)
	return center_quality + (maxf(qualities[0], maxf(qualities[1], qualities[2])) - center_quality) * (0.18 + judgment * 0.78)


# {
#   責務: [goal_line_cutback: ゴールラインに近い保持者の、中へ戻る切り返しの目標点を返します]
#   処理: [1: 中央yへの差を±105で丸め; 2: 後ろへ34+食い込み*0.34、横へ中央方向0.62で点を決める]
#   引数: [player: 保持者; goal_line_distance: 相手ゴールラインまでの距離]
#   戻り値: [Array: 目標点[x,y]]
# }
static func goal_line_cutback(player: PlayerState, goal_line_distance: float) -> Array:
	var center_y: float = _field()[4] as float
	var inward_y: float = clampf(center_y - player.position.y, -105.0, 105.0)
	return [player.position.x - player.direction * (34.0 + (72.0 - goal_line_distance) * 0.34), player.position.y + inward_y * 0.62]


# {
#   責務: [enforce_goal_line_cutback: タックルや衝突の後に残った、前方・外側への古い目標を切り返しへ直します]
#   処理: [1: 保持者がいない・GK・予約キック中は何もしない; 2: ゴールラインから72以上なら何もしない; 3: 目標が前方でも外側でもなければ何もしない; 4: 目標を切り返しに更新しDRIBBLEを強制発行し、判断待ちを短くする]
#   引数: [state: 試合状態]
#   戻り値: [void]
#   副作用: [保持者の目標・行動と判断待ちを更新します]
# }
static func enforce_goal_line_cutback(state: MatchState) -> void:
	var owner: PlayerState = state.ball.owner
	if owner == null or PassDecisionSystem.is_keeper(owner) or not state.pending_kick.is_empty():
		return
	var field: Array = _field()
	var goal_x: float = field[2] as float if owner.direction == 1 else field[0] as float
	var goal_line_distance: float = absf(goal_x - owner.position.x)
	if goal_line_distance >= 72.0:
		return
	var target_forward: bool = (owner.target.x - owner.position.x) * owner.direction > 1.0
	var target_wider: bool = absf(owner.target.y - (field[4] as float)) > absf(owner.position.y - (field[4] as float)) + 1.0
	if not target_forward and not target_wider:
		return
	var cutback: Array = goal_line_cutback(owner, goal_line_distance)
	owner.target.set_values(cutback[0] as float, cutback[1] as float)
	PlayerBodySystem.issue_action(owner, "DRIBBLE", cutback, 0.12, true)
	state.decision_timer = minf(state.decision_timer, 0.035)


# {
#   責務: [_result: キャリー行動の結果の辞書を作ります]
#   処理: [1: 行動名・目標点・移動方法を詰める]
#   引数: [command: 行動名; target: 目標点[x,y]; locomotion: 移動方法（WALK・DASH）]
#   戻り値: [Dictionary: {"command","target","locomotion"}]
# }
static func _result(command: String, target: Array, locomotion: String) -> Dictionary:
	return {"command": command, "target": target, "locomotion": locomotion}


# {
#   責務: [choose_owner_carry_skill: 保持者のキャリー・ドリブルの行動（ゴールライン際の切り返し・実行中スキルの継続・新規スキルの選択）を決めます]
#   処理: [1: ゴールラインから72未満なら切り返しのドリブル; 2: 実行中のスキルタイマーがあればその行動を返す; 3: 他のスキル実行中なら無し; 4: 検討できるスキルの効用を作り、知性付きで選び; 5: SkillSystemで発動を試み、成功したら各スキルのタイマーと向きを設定して再帰で行動を返す]
#   引数: [state: 試合状態; player: 保持者; nearest_opponent: 最寄りの相手; opponent_distance: その距離; rng: 試合専用乱数]
#   戻り値: [Dictionary: {"command","target","locomotion"}。行動がなければ空]
#   副作用: [スキル状態・スタミナ・集計・各スキルのタイマーと向き・乱数を更新します]
# }
static func choose_owner_carry_skill(state: MatchState, player: PlayerState, nearest_opponent: PlayerState, opponent_distance: float, rng: Object) -> Dictionary:
	var field: Array = _field()
	var body: PlayerBodyState = player.body
	var side: float = 1.0 if player.position.y <= (field[4] as float) else -1.0
	var goal_x: float = field[2] as float if player.direction == 1 else field[0] as float
	var goal_line_distance: float = absf(goal_x - player.position.x)
	var here: Array = PlaneMath.point_of(player.position)
	if goal_line_distance < 72.0:
		# ゴールライン際で端へ流れないよう、中へ戻ってゴール前を向く目標へ切り返します。
		return _result("DRIBBLE", goal_line_cutback(player, goal_line_distance), "WALK")
	if body.tricky_feint_timer > 0.0:
		return _result("SKILL_ILLUSION_STEP", PlaneMath.add(here, PlaneMath.scale(PlaneMath.point_of(body.tricky_feint_direction), 82.0)), "WALK")
	if body.cruyff_timer > 0.0:
		return _result("SKILL_HEEL_REVERSE_TURN", PlaneMath.add(here, PlaneMath.scale(PlaneMath.point_of(body.cruyff_direction), 72.0)), "WALK")
	if body.post_play_timer > 0.0:
		return _result("SKILL_PIVOT_KEEP", PlaneMath.add(here, [-player.direction * 26.0, side * 18.0]), "WALK")
	if body.razor_dribble_timer > 0.0:
		return _result("SKILL_TIGHT_TOUCH", PlaneMath.add(here, [player.direction * 76.0, side * 22.0]), "WALK")
	if body.high_speed_dribble_timer > 0.0:
		return _result("SKILL_SPRINT_CARRY", open_space_target(state, player, here, 138.0, rng), "DASH")
	if body.toughness_dynamo_timer > 0.0:
		var locomotion: String = "DASH" if PlayerBodySystem.can_dash(player, "DRIBBLE") else "WALK"
		return _result("SKILL_ENERGY_KEEP", PlaneMath.add(here, [player.direction * 82.0, side * 20.0]), locomotion)
	if body.skill_command != "IDLE":
		return {}
	var intelligence: float = PlayerBodySystem.effective_intelligence(player)
	var dribble_skills: Array[String] = []
	for skill: String in [ILLUSION_STEP, HEEL_REVERSE_TURN, TIGHT_TOUCH, SPRINT_CARRY, ENERGY_KEEP]:
		if can_consider_skill(player, skill):
			dribble_skills.append(skill)
	var post_ready: bool = can_consider_skill(player, PIVOT_KEEP)
	if dribble_skills.is_empty() and not post_ready:
		return {}
	var dribbling: float = 0.0
	if not dribble_skills.is_empty():
		dribbling = IntelligenceRules.blended_judgment(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["DribbleTechnique"] as float)), intelligence, 0.72)
	var passing: float = 0.0
	if post_ready:
		passing = IntelligenceRules.blended_judgment(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["PassingTechnique"] as float)), intelligence, 0.70)
	var options: Dictionary = {}
	if ILLUSION_STEP in dribble_skills and 18.0 < opponent_distance and opponent_distance < 92.0:
		options[ILLUSION_STEP] = 0.38 + dribbling * 0.40 + player.confidence * 0.16
	if HEEL_REVERSE_TURN in dribble_skills and 22.0 < opponent_distance and opponent_distance < 76.0:
		options[HEEL_REVERSE_TURN] = 0.42 + dribbling * 0.34 + clampf((76.0 - opponent_distance) / 110.0, 0.0, 0.22)
	if post_ready and opponent_distance < 64.0:
		options[PIVOT_KEEP] = 0.38 + passing * 0.32 + PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["DribblePhysical"] as float)) * 0.22
	if TIGHT_TOUCH in dribble_skills and opponent_distance < 92.0:
		options[TIGHT_TOUCH] = 0.34 + dribbling * 0.46
	if SPRINT_CARRY in dribble_skills and opponent_distance > 92.0:
		options[SPRINT_CARRY] = 0.31 + dribbling * 0.31 + clampf((opponent_distance - 92.0) / 240.0, 0.0, 0.24)
	if ENERGY_KEEP in dribble_skills and PlayerBodySystem.conservation(player) > 0.18:
		options[ENERGY_KEEP] = 0.26 + PlayerBodySystem.conservation(player) * 0.52 + dribbling * 0.18
	if options.is_empty():
		return {}
	var selected: String = IntelligenceRules.choose_utility_action(options, intelligence, rng)
	var execution: float = dribbling
	if selected == PIVOT_KEEP:
		execution = passing
	elif selected == ENERGY_KEEP:
		execution = PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["StaminaManagement"] as float))
	if not SkillSystem.try_activate(state, player, selected, options[selected] as float, execution, rng, 1.05):
		return {}
	var escape_side: Array = PlaneMath.safe_normalize(PlaneMath.sub(here, PlaneMath.point_of(nearest_opponent.position)))
	if selected == ILLUSION_STEP:
		var feint: Array = PlaneMath.safe_normalize(PlaneMath.add([float(player.direction), side * 0.78], PlaneMath.scale(escape_side, 0.72)))
		body.tricky_feint_direction.set_values(feint[0] as float, feint[1] as float)
		body.tricky_feint_timer = 0.82
	elif selected == HEEL_REVERSE_TURN:
		var turn: Array = PlaneMath.safe_normalize(PlaneMath.add(escape_side, [-player.direction * 0.85, side * 0.45]))
		body.cruyff_direction.set_values(turn[0] as float, turn[1] as float)
		body.cruyff_timer = 0.72
	elif selected == PIVOT_KEEP:
		body.post_play_timer = 0.92
	elif selected == TIGHT_TOUCH:
		body.razor_dribble_timer = 1.0
	elif selected == SPRINT_CARRY:
		body.high_speed_dribble_timer = 1.15
	elif selected == ENERGY_KEEP:
		body.toughness_dynamo_timer = 2.4
	return choose_owner_carry_skill(state, player, nearest_opponent, opponent_distance, rng)
