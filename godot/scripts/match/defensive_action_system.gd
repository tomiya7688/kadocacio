# {
#   責務: [DefensiveActionSystem: 相手が保持している時の、ボールを持たない選手の守備行動（カバー・マーク・プレス・シュートブロック・パスカットと関連スキル）を選びます]
#   補足: [Pythonのscripts/match/match_engine.pyのchoose_defensive_action（1866行）とdefensive_intercept_target（1573行）と同じ式・順序・乱数消費順です]
# }
class_name DefensiveActionSystem
extends RefCounted
## Off-ball defensive decisions ported from Match.choose_defensive_action (#130).

const VACANT_COVER: String = "空白カバー"
const RECOVERY_CHASE: String = "リカバリーチェイス"
const ONE_WAY_BLOCK: String = "片道封鎖"
const RELENTLESS_PRESS: String = "猛追プレス"


# {
#   責務: [defensive_intercept_target: 保持者からのパスコースのうち、受け手の危険度と到達のしやすさで狙う地点を選びます]
#   処理: [1: 保持者以外の退場していない味方（保持者側）を受け手とし、いなければ保持者の位置; 2: 受け手ごとにコース上で最も近い点（0.20..0.78）を求め、前進・ゴールの脅威・受け手の空き・警戒度・到達距離・味方の重複から評価し、知性に応じたぶれを加える; 3: 最大の地点を返す（同値は先）]
#   引数: [state: 試合状態; player: 守備側の選手; owner: 保持者; rng: 試合専用乱数]
#   戻り値: [Array: 狙う地点[x,y]]
#   副作用: [評価した受け手一人につき乱数を1回消費します]
# }
static func defensive_intercept_target(state: MatchState, player: PlayerState, owner: PlayerState, rng: Object) -> Array:
	var owner_team: TeamState = PassDecisionSystem.team_of(state, owner)
	var team: TeamState = PassDecisionSystem.team_of(state, player)
	var receivers: Array[PlayerState] = []
	for candidate: PlayerState in owner_team.players:
		if candidate != owner and not candidate.sent_off:
			receivers.append(candidate)
	var owner_point: Array = PlaneMath.point_of(owner.position)
	if receivers.is_empty():
		return owner_point
	var f: Array = OffBallSystem.field()
	var intelligence: float = PlayerBodySystem.effective_intelligence(player)
	var interception: float = TackleSystem.behavior_quality(player, "interception", "PassInterception")
	var own_goal: Array = [(f[0] as float) if player.direction == 1 else (f[2] as float), f[5] as float]
	var best_score: float = -9999.0
	var best_target: Array = owner_point
	var player_point: Array = PlaneMath.point_of(player.position)
	for receiver: PlayerState in receivers:
		var receiver_point: Array = PlaneMath.point_of(receiver.position)
		var lane: Array = PlaneMath.sub(receiver_point, owner_point)
		var lane_squared: float = ((lane[0] as float) * (lane[0] as float) + (lane[1] as float) * (lane[1] as float))  # PlaneMath.dot の展開
		if lane_squared < 16.0:
			continue
		# 展開: _clamp
		var fraction: float = (maxf(0.20, minf(0.78, float((((player_point[0] as float) - (owner_point[0] as float)) * (lane[0] as float) + ((player_point[1] as float) - (owner_point[1] as float)) * (lane[1] as float)) / lane_squared))))  # PlaneMath.dot の展開
		var intercept_point: Array = PlaneMath.add(owner_point, PlaneMath.scale(lane, fraction))
		var arrival_distance: float = sqrt(((player_point[0] as float) - (intercept_point[0] as float)) * ((player_point[0] as float) - (intercept_point[0] as float)) + ((player_point[1] as float) - (intercept_point[1] as float)) * ((player_point[1] as float) - (intercept_point[1] as float)))  # PlaneMath.distance の展開
		var receiver_progress: float = (maxf(-0.25, minf(1.0, float((receiver.position.x - owner.position.x) * owner_team.direction / 280.0))))
		# 展開: _clamp
		var goal_threat: float = (maxf(0.0, minf(1.0, float(1.0 - sqrt(((receiver_point[0] as float) - (own_goal[0] as float)) * ((receiver_point[0] as float) - (own_goal[0] as float)) + ((receiver_point[1] as float) - (own_goal[1] as float)) * ((receiver_point[1] as float) - (own_goal[1] as float))) / 760.0))))  # PlaneMath.distance の展開
		var receiver_space: float = 180.0
		var first: bool = true
		for defender: PlayerState in team.players:
			if defender == player or defender.sent_off:
				continue
			var gap: float = sqrt(((receiver_point[0] as float) - defender.position.x) * ((receiver_point[0] as float) - defender.position.x) + ((receiver_point[1] as float) - defender.position.y) * ((receiver_point[1] as float) - defender.position.y))  # PlaneMath.distance の展開
			receiver_space = gap if first else minf(receiver_space, gap)
			first = false
		var claimed: int = 0
		for teammate: PlayerState in team.players:
			if teammate != player and teammate.body.action_command == "INTERCEPT_PASS" \
					and sqrt((teammate.body.command_target.x - (intercept_point[0] as float)) * (teammate.body.command_target.x - (intercept_point[0] as float)) + (teammate.body.command_target.y - (intercept_point[1] as float)) * (teammate.body.command_target.y - (intercept_point[1] as float))) < 82.0:  # PlaneMath.distance の展開
				claimed += 1
		var score: float = receiver_progress * 72.0 + goal_threat * 94.0
		score += (maxf(0.0, minf(1.0, float(receiver_space / 180.0)))) * 34.0  # 展開: _clamp
		score += (player.alertness.get(receiver.identity, 0.50) as float) * 42.0
		score -= arrival_distance * (0.34 + (1.0 - interception) * 0.18)
		score -= claimed * (38.0 + intelligence * 54.0)
		score = IntelligenceRules.perceived_utility(score, intelligence, rng, 31.0)
		if score > best_score:
			best_score = score
			best_target = intercept_point
	return best_target


# {
#   責務: [key_markers: 重点の相手に寄る味方を、相手に近い順に人数まで選びます]
#   処理: [1: 相手と同じ側のGK以外・退場していない選手を、相手との距離の二乗で並べる; 2: 先頭から人数分を返す]
#   引数: [state: 試合状態; key_player: 重点の相手の選手; count: 寄る人数（1以上）]
#   戻り値: [Array: 寄る味方の選手（PlayerState）の並び]
#   副作用: [無し（並べ替えは複製した配列で行います）]
# }
static func key_markers(state: MatchState, key_player: PlayerState, count: int) -> Array:
	var marker_team: TeamState = state.away if state.home.players.has(key_player) else state.home
	var ranked: Array = []
	for mate: PlayerState in marker_team.players:
		if mate.sent_off or PassDecisionSystem.is_keeper(mate):
			continue
		var dx: float = mate.position.x - key_player.position.x
		var dy: float = mate.position.y - key_player.position.y
		ranked.append([dx * dx + dy * dy, mate])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return (a[0] as float) < (b[0] as float))
	var result: Array = []
	for index: int in mini(count, ranked.size()):
		result.append((ranked[index] as Array)[1])
	return result


# {
#   責務: [_key_opponent: 防ぐ側の選手から見て、監督が重点に選んだ相手の選手を返します]
#   処理: [1: 相手の選手を順に見る; 2: 選手IDのメタ情報が重点のIDと同じ選手を返す; 3: 無ければnull]
#   引数: [state: 試合状態; player: 守る選手; key_id: 重点の相手の選手ID（空なら探さない）]
#   戻り値: [PlayerState: 重点の相手。居なければnull]
# }
static func _key_opponent(state: MatchState, player: PlayerState, key_id: String) -> PlayerState:
	if key_id.is_empty():
		return null
	for opponent: PlayerState in PassDecisionSystem.opponents_of(state, player):
		if (opponent.get_meta(JudgementTable.PLAYER_META_KEY, "") as String) == key_id and not opponent.sent_off:
			return opponent
	return null


# {
#   責務: [choose_defensive_action: 守備側の選手の行動・目標・移動を選びます]
#   処理: [1: 5つの守備の質・マークする相手・危険度・距離・直接のゴール危険を求める; 2: 空白カバー（DF・MF）で、持ち場から180超離れた味方の陣形位置が220以内にあれば試す; 3: リカバリーチェイス（保持者に抜かれ145未満）を試す; 4: 片道封鎖（プレス役で112未満）を試す; 5: 5行動の効用を危険度・距離・温存で調整して選び、プレスなら猛追プレスを試す; 6: 行動ごとの目標と移動を作り、ダッシュできなければWALK、目標を場内へ丸める]
#   引数: [state: 試合状態; player: 選手; shape: 陣形の基準位置[x,y]; owner: 保持者; is_presser: プレス役か; press_allowed: プレスしてよいか; pressure_rank: 識別名から距離順位（nullなら都度並べる）; rng: 試合専用乱数]
#   戻り値: [Array: [行動, 目標[x,y], 移動]]
#   副作用: [スキルの検討・発動・スタミナ・集計・chasing_timer・one_side_cut_timer・demon_press_timer・陣形キャッシュを更新し、乱数を消費します]
# }
static func choose_defensive_action(state: MatchState, player: PlayerState, shape: Array, owner: PlayerState, is_presser: bool, press_allowed: bool,
		pressure_rank: Variant, rng: Object) -> Array:
	var f: Array = OffBallSystem.field()
	var team: TeamState = PassDecisionSystem.team_of(state, player)
	var owner_team: TeamState = PassDecisionSystem.team_of(state, owner)
	# 監督の戦術（プレス・重点のマーク）の表は、無い試合では使いません。
	var tactics_table: MatchTacticsTable = MatchTacticsTable.of(team)
	var intelligence: float = PlayerBodySystem.effective_intelligence(player)
	var zone: float = TackleSystem.behavior_quality(player, "zone_marking", "PhysicalPlayQuality")
	var man: float = TackleSystem.behavior_quality(player, "man_marking", "StealTechnique")
	var press: float = TackleSystem.behavior_quality(player, "pressing", "StealTechnique")
	var block: float = TackleSystem.behavior_quality(player, "shot_blocking", "PassInterception")
	var intercept: float = TackleSystem.behavior_quality(player, "interception", "PassInterception")
	var marked_opponent: PlayerState = OffBallSystem.most_alert_opponent(state, player, owner)
	# 重点の相手が居て、マークの係数があれば、その選手を見る相手にします（居なければ従来どおり）。
	var key_marked: bool = false
	if tactics_table != null and tactics_table.key_mark_bonus > 0.0:
		var key_player: PlayerState = _key_opponent(state, player, tactics_table.key_opponent_id)
		# 重点の相手には、近い数人（data の marking.max_markers）だけが寄ります。残りは従来どおりの見方です。
		if key_player != null and key_markers(state, key_player, tactics_table.key_marker_count).has(player):
			marked_opponent = key_player
			key_marked = true
	var alertness: float = player.alertness.get(marked_opponent.identity, 0.50) as float
	var danger: float = OffBallSystem._clamp((0.58 - PassDecisionSystem.team_progress(team.direction, owner.position.x)) / 0.45, 0.0, 1.0)
	var owner_point: Array = PlaneMath.point_of(owner.position)
	var distance: float = OffBallSystem.distance(player, owner)
	var direct_goal_danger: float = OffBallSystem.goal_event_urgency(state, team, owner_point, player)[1] as float
	var goal_emergency: float = maxf(danger, direct_goal_danger)
	var player_role: String = OffBallSystem.role(player)
	if CarrySkillRules.can_consider_skill(player, VACANT_COVER) and player_role in ["DF", "MF"]:
		var best: Array = []
		for teammate: PlayerState in team.players:
			if teammate == player or PassDecisionSystem.is_keeper(teammate) or teammate.sent_off:
				continue
			var teammate_shape: Array = MovementSystem.shape_position(state, teammate, false)
			var displacement: float = sqrt((teammate.position.x - (teammate_shape[0] as float)) * (teammate.position.x - (teammate_shape[0] as float)) + (teammate.position.y - (teammate_shape[1] as float)) * (teammate.position.y - (teammate_shape[1] as float)))
			var cover_distance: float = sqrt((player.position.x - (teammate_shape[0] as float)) * (player.position.x - (teammate_shape[0] as float)) + (player.position.y - (teammate_shape[1] as float)) * (player.position.y - (teammate_shape[1] as float)))  # PlaneMath.distance の展開
			if displacement > 180.0 and cover_distance < 220.0:
				var value: float = displacement - cover_distance * 0.35
				if best.is_empty() or value > (best[0] as float):
					best = [value, teammate_shape, displacement, cover_distance]
		if not best.is_empty():
			var cover_execution: float = TackleSystem.behavior_quality(player, "zone_marking")
			var situation: float = (maxf(0.30, minf(0.76, float(0.30 + ((best[2] as float) - 180.0) / 300.0 + (220.0 - (best[3] as float)) / 550.0))))  # 展開: _clamp
			if SkillSystem.try_activate(state, player, VACANT_COVER, situation, cover_execution, rng, 1.0):
				return ["SKILL_VACANT_COVER", best[1], "DASH" if PlayerBodySystem.can_dash(player, "COVER") else "WALK"]
	var owner_has_passed: bool = (owner.position.x - player.position.x) * owner_team.direction > 24.0
	if CarrySkillRules.can_consider_skill(player, RECOVERY_CHASE) and owner_has_passed and distance < 145.0:
		var chase_execution: float = IntelligenceRules.blended_judgment(
			PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["DashSpeed"] as float)), intelligence, 0.70)
		if SkillSystem.try_activate(state, player, RECOVERY_CHASE, 0.48 + (145.0 - distance) / 330.0, chase_execution, rng, 1.15):
			player.body.chasing_timer = 1.15
			return ["SKILL_RECOVERY_CHASE", owner_point, "DASH"]
	if CarrySkillRules.can_consider_skill(player, ONE_WAY_BLOCK) and is_presser and distance < 112.0:
		var cut_execution: float = TackleSystem.behavior_quality(player, "man_marking", "StealTechnique")
		if SkillSystem.try_activate(state, player, ONE_WAY_BLOCK, 0.36 + (112.0 - distance) / 190.0, cut_execution, rng, 0.92):
			player.body.one_side_cut_timer = 0.92
			var cut_side: float = -1.0 if owner.position.y < (f[5] as float) else 1.0
			var cut_target: Array = [owner.position.x + owner_team.direction * 24, owner.position.y + cut_side * 28.0]
			return ["SKILL_ONE_WAY_BLOCK", cut_target, "DASH" if PlayerBodySystem.can_dash(player, "PRESS") else "WALK"]
	var utilities: Dictionary = {
		"COVER": 0.26 + zone * 0.72,
		"MARK": 0.24 + man * 0.64 + alertness * 0.18,
		"PRESS": 0.16 + press * 0.78 + (0.36 if is_presser and press_allowed else -0.24) + danger * 0.15,
		"BLOCK_SHOT": 0.10 + block * 0.64 + danger * 0.38,
		"INTERCEPT_PASS": 0.16 + intercept * 0.72 + (0.08 if is_presser else 0.0),
	}
	if goal_emergency > 0.35:
		var close_enough: float = (maxf(0.0, minf(1.0, float(1.15 - distance / 460.0))))  # 展開: _clamp
		utilities["BLOCK_SHOT"] += goal_emergency * (0.38 + close_enough * 0.34)
		utilities["PRESS"] += goal_emergency * close_enough * 0.42
		utilities["COVER"] -= goal_emergency * 0.16
		utilities["MARK"] -= goal_emergency * 0.08
	utilities["PRESS"] -= (maxf(0.0, minf(0.28, float(distance / 520.0))))  # 展開: _clamp
	if tactics_table != null:
		# 監督のプレスの係数と重点のマークの係数を、効用へ足します（表が無ければ足しません）。
		utilities["PRESS"] += tactics_table.press_bonus
		if key_marked:
			utilities["MARK"] += tactics_table.key_mark_bonus
	var stamina_conservation: float = PlayerBodySystem.conservation(player)
	if stamina_conservation > 0.0:
		var conservation: float = stamina_conservation * (1.0 - goal_emergency * 0.94)
		utilities["PRESS"] -= conservation * 0.22
		utilities["COVER"] += conservation * 0.16
	# 判断の係数（守備のカバー）を、カバーの効用へ掛けます（係数が1.0なら変えません）。
	var judgement: JudgementTable = JudgementTable.of(team)
	var cover_factor: float = judgement.cover_factor_of(player) if judgement != null else 1.0
	if cover_factor != 1.0:
		utilities["COVER"] = JudgementMultipliers.apply(utilities["COVER"] as float, cover_factor)
	var command: String = IntelligenceRules.choose_utility_action(utilities, intelligence, rng)
	if command == "PRESS" and CarrySkillRules.can_consider_skill(player, RELENTLESS_PRESS) and distance < 155.0:
		var press_execution: float = IntelligenceRules.blended_judgment(
			press * 0.58 + PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["StealTechnique"] as float)) * 0.42, intelligence, 0.72)
		if SkillSystem.try_activate(state, player, RELENTLESS_PRESS, 0.36 + press * 0.34 + (maxf(0.0, minf(0.24, float((155.0 - distance) / 240.0)))),  # 展開: _clamp
				press_execution, rng, 0.95):
			player.body.demon_press_timer = 0.95
			command = "SKILL_RELENTLESS_PRESS"
	var own_goal: Array = [(f[0] as float) if player.direction == 1 else (f[2] as float), f[5] as float]
	var target: Array
	var locomotion: String
	if command == "COVER":
		target = shape
		locomotion = "WALK"
	elif command == "MARK":
		var marked_point: Array = PlaneMath.point_of(marked_opponent.position)
		var toward: Array = PlaneMath.safe_normalize(PlaneMath.sub(own_goal, marked_point))
		var reach: float = 32.0 + man * 34.0
		target = OffBallSystem.lerp_point(shape, [(marked_point[0] as float) + (toward[0] as float) * reach, (marked_point[1] as float) + (toward[1] as float) * reach], 0.46 + man * 0.36)
		locomotion = "WALK"
	elif command in ["PRESS", "SKILL_RELENTLESS_PRESS"]:
		var rank: int = _pressure_rank(state, team, player, owner, pressure_rank)
		var lead: float = 0.04 + press * 0.10
		target = [owner.position.x + owner.velocity.x * lead, owner.position.y + owner.velocity.y * lead]
		if rank > 0:
			var side: float = -1.0 if (player.definition.position_x + rank) % 2 != 0 else 1.0
			var stale: float = (maxf(0.0, minf(1.0, float((state.possession_stagnation - 1.0) / 4.0))))  # 展開: _clamp
			target = [(target[0] as float) + -owner_team.direction * (18 + mini(3, rank) * 9),
				(target[1] as float) + side * (34 + mini(3, rank) * 15 + stale * 20.0)]
		locomotion = "DASH"
	elif command == "BLOCK_SHOT":
		target = OffBallSystem.lerp_point(owner_point, own_goal, (maxf(0.12, minf(0.27, float(0.12 + block * 0.15)))))  # 展開: _clamp
		locomotion = "DASH" if danger > 0.58 else "WALK"
	else:
		target = defensive_intercept_target(state, player, owner, rng)
		locomotion = "DASH"
	if not PlayerBodySystem.can_dash(player, command, goal_emergency > 0.46):
		locomotion = "WALK"
	target = [(maxf(float((f[0] as float) + 20.0), minf(float((f[2] as float) - 20.0), float(target[0] as float)))),
		(maxf(float((f[1] as float) + 20.0), minf(float((f[3] as float) - 20.0), float(target[1] as float))))]  # 展開: _clamp
	return [command, target, locomotion]


# {
#   責務: [_pressure_rank: 保持者への距離順位を返します]
#   処理: [1: 順位表があれば識別名で引き、無ければ表の大きさ; 2: 表が無ければGKと退場者を除く味方を距離の二乗で安定して並べ、位置（含まれなければ人数）を返す]
#   引数: [state: 試合状態; team: 選手のチーム; player: 選手; owner: 保持者; pressure_rank: 識別名から順位の表かnull]
#   戻り値: [int: 順位]
# }
static func _pressure_rank(_state: MatchState, team: TeamState, player: PlayerState, owner: PlayerState, pressure_rank: Variant) -> int:
	if pressure_rank != null:
		var table: Dictionary = pressure_rank as Dictionary
		return table.get(player.identity, table.size()) as int
	var candidates: Array = []
	var keys: Array = []
	var owner_point: Array = PlaneMath.point_of(owner.position)
	for candidate: PlayerState in team.players:
		if not PassDecisionSystem.is_keeper(candidate) and not candidate.sent_off:
			candidates.append(candidate)
			keys.append(OffBallSystem.distance_squared(candidate, owner_point))
	var ranked: Array = OffBallSystem.stable_sort(candidates, keys)
	var index: int = ranked.find(player)
	return ranked.size() if index < 0 else index
