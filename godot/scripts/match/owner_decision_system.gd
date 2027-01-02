# {
#   責務: [OwnerDecisionSystem: ボール保持者の毎刻みの判断（ボールの追従・GKの配球・クリア・スキルシュート・シュート/パス/ドリブルの効用選択）を行います]
#   補足: [Pythonのmatch_engine.pyのupdate_owner_decisionと同じ式・順序・乱数消費です。シュート・パス・クリア・GK配球・スキル発動は移植済みの各システム（TackleSystem.shoot・PassDecisionSystem・KeeperDistributionSystem・SkillSystem）を使います。毎刻み更新の decisions 段階（MatchKernel.register_system）へは、updateを登録する口として用意しただけで、まだ接続していません]
# }
class_name OwnerDecisionSystem
extends RefCounted
## Ball owner decision update ported from Match.update_owner_decision (#128).

const PLAYER_VISUAL_SCALE: float = 0.72
const GOAL_HALF_HEIGHT: float = 76.0
const LAST_CHANCE_CANNON: String = "ラストチャンス砲"
const FUTURE_READ: String = "フューチャーリード"
const CARRY_SHOT: String = "キャリーショット"
const HALFWAY_CANNON: String = "ハーフウェイ砲"
const CANNON_MIDDLE: String = "キャノンミドル"
const BLIND_FEED: String = "ブラインドフィード"


# {
#   責務: [update: MatchKernelのdecisions段階へ登録できる形で保持者の判断を一刻み進めます]
#   処理: [1: update_ownerへ委譲]
#   引数: [state: 試合状態; dt: 経過秒; rng: 試合専用乱数]
#   戻り値: [void]
#   補足: [register_system("decisions", ...)の呼び出し先です。現時点では未接続です]
# }
static func update(state: MatchState, dt: float, rng: Object) -> void:
	update_owner(state, dt, rng)


# {
#   責務: [_follow_ball: 保持者の動きに応じてボールの保持位置の差を寄せ、ボールを保持者へ追従させます]
#   処理: [1: ヒール反転・タイトタッチ・ルーレット・通常の順で目標の差を決めて寄せ; 2: ボールを保持者+差へ置き高さ5; 3: GKが抱えているなら足元ではなく手の位置と高さへ; 4: 垂直速度を0]
#   引数: [state: 試合状態; owner: 保持者; dt: 経過秒]
#   戻り値: [void]
#   副作用: [ボールの位置・高さ・保持位置の差・垂直速度を更新します]
# }
static func _follow_ball(state: MatchState, owner: PlayerState, dt: float) -> void:
	var ball: BallState = state.ball
	var body: PlayerBodyState = owner.body
	var normal_offset: Array = [owner.direction * 10.0, 0.0]
	var target_offset: Array = normal_offset
	var rate: float = 6.5
	if body.cruyff_timer > 0.0:
		var phase: float = clampf(1.0 - body.cruyff_timer / 0.72, 0.0, 1.0)
		target_offset = PlaneMath.rotate_degrees(normal_offset, (180.0 if body.cruyff_direction.y >= 0.0 else -180.0) * phase)
		rate = 14.0
	elif body.razor_dribble_timer > 0.0:
		target_offset = [owner.direction * 4.2, 0.0]
		rate = 15.0
	elif body.roulette_timer > 0.0:
		var roulette_phase: float = clampf(1.0 - body.roulette_timer / 0.68, 0.0, 1.0)
		var rotation_sign: float = 1.0 if body.roulette_direction.y >= 0.0 else -1.0
		target_offset = PlaneMath.rotate_degrees(normal_offset, rotation_sign * 360.0 * roulette_phase)
		rate = 13.0
	var blend: float = minf(1.0, dt * rate)
	ball.control_offset += ((target_offset[0] as float) - ball.control_offset) * blend
	ball.control_offset_y += ((target_offset[1] as float) - ball.control_offset_y) * blend
	ball.position.x = owner.position.x + ball.control_offset
	ball.position.y = owner.position.y + ball.control_offset_y
	ball.position.z = 5.0
	if PassDecisionSystem.is_keeper(owner) and ball.last_keeper_response == "CATCH":
		ball.position.x = owner.position.x + owner.direction * 2.5
		ball.position.y = owner.position.y
		ball.position.z = 30.0 * PLAYER_VISUAL_SCALE
	ball.velocity.z = 0.0


# {
#   責務: [_nearest_distance: 点から選手群への最短距離を返します]
#   処理: [1: 全員との距離の最小]
#   引数: [point: 点[x,y]; players: 選手群]
#   戻り値: [float: 最短距離。群が空ならINF]
# }
static func _nearest_distance(point: Array, players: Array[PlayerState]) -> float:
	var result: float = INF
	for player: PlayerState in players:
		result = minf(result, sqrt(((point[0] as float) - player.position.x) * ((point[0] as float) - player.position.x) + ((point[1] as float) - player.position.y) * ((point[1] as float) - player.position.y)))  # PlaneMath.distance の展開
	return result


# {
#   責務: [update_owner: 保持者の判断を一刻み進めます]
#   処理: [1: ボールを追従; 2: 予約キック中は終了; 3: ワンタッチシュート・GK配球・コーナー守備のクリア; 4: 判断待ちを圧力・位置・停滞で短縮し、残っていれば終了; 5: ラストチャンス砲・フューチャーリード・スキルシュートを試す; 6: シュート・パス・ドリブルの効用を戦術・圧力・自信などで補正して選び; 7: シュートかパスを実行、できなければ判断待ちを抽選]
#   引数: [state: 試合状態; dt: 経過秒; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [ボール・選手・予約キック・判断待ち・スキル状態・集計・通知・乱数を更新します]
# }
static func update_owner(state: MatchState, dt: float, rng: Object) -> void:
	var owner: PlayerState = state.ball.owner
	if owner == null:
		return
	var kernel_rules: Dictionary = MatchProtocol.values()["kernel"] as Dictionary
	var field: Array = kernel_rules["field"] as Array
	var left: float = field[0] as float
	var right: float = left + (field[2] as float)
	var center_y: float = (field[1] as float) + floorf((field[3] as float) / 2.0)
	var decision_dt: float = dt / state.ai_rethink_multiplier
	_follow_ball(state, owner, dt)
	if not state.pending_kick.is_empty():
		return
	var body: PlayerBodyState = owner.body
	var goal_x: float = right if owner.direction == 1 else left
	if body.one_trap_shot_timer > 0.0 and not PassDecisionSystem.is_keeper(owner):
		if PendingKickSystem.begin(state, owner, "SHOOT", null, [goal_x, center_y], 0.0, "SKILL_SET_AND_SHOOT"):
			body.kick_motion_duration *= 0.72
			body.one_trap_shot_timer = 0.0
		return
	var corner: Dictionary = BallContactSystem.corner_context(state)
	var counter_players: Array[PlayerState] = []
	counter_players.assign(corner["players"] as Array)
	if PassDecisionSystem.is_keeper(owner):
		state.decision_timer -= decision_dt
		if state.decision_timer <= 0.0:
			KeeperDistributionSystem.distribute(state, owner, rng, counter_players, corner["timer"] as float, corner["side"] as String)
		return

	var opponents: Array[PlayerState] = PassDecisionSystem.opponents_of(state, owner)
	var owner_point: Array = PlaneMath.point_of(owner.position)
	var nearest_pressure: float = _nearest_distance(owner_point, opponents)
	var team: TeamState = PassDecisionSystem.team_of(state, owner)
	if (corner["timer"] as float) > 0.0 and team == (state.corner["defending"] as TeamState):
		# コーナーを守り切った選手は、混んだ area でドリブルせず早めにクリアしてよい。
		var urgent_corner_clear: bool = nearest_pressure < 92.0 or (rng.call("random") as float) < 0.22
		if urgent_corner_clear and PassDecisionSystem.clear_ball(state, owner, counter_players, corner["timer"] as float, corner["side"] as String, rng):
			return
	var distance_to_goal: float = right - owner.position.x if owner.direction == 1 else owner.position.x - left
	state.decision_timer -= decision_dt
	var intelligence: float = PlayerBodySystem.effective_intelligence(owner)
	if nearest_pressure < 110.0:
		# 脅かされた保持者はすぐ見直す。知性が高いほど反応が早い。
		var pressure_wait: float = 0.025 + (1.0 - intelligence) * 0.075
		pressure_wait += clampf(nearest_pressure / 110.0, 0.0, 1.0) * 0.055
		state.decision_timer = minf(state.decision_timer, pressure_wait)
	if distance_to_goal < 85.0:
		state.decision_timer = minf(state.decision_timer, 0.035)
	var stale_possession: float = clampf((state.possession_stagnation - 1.0) / 5.0, 0.0, 1.0)
	if stale_possession > 0.0:
		# 保持が前進しなくなったら早めに見直す（強制パスではなく効用選択のまま）。
		state.decision_timer = minf(state.decision_timer, 0.08 + (1.0 - intelligence) * 0.12)
	if state.decision_timer > 0.0:
		return
	var centrality: float = absf(owner.position.y - center_y)
	var settings: Dictionary = team.tactical_settings(owner)
	var shooting: float = PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["ShootingTechnique"] as float))
	var shot_power: float = PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["ShotPower"] as float))
	var shot_accuracy: float = PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["ShotAccuracy"] as float))
	var shooting_decision: float = IntelligenceRules.blended_judgment(shooting, intelligence, 0.72)
	var shoot_distance: float = (settings["shoot_distance"] as float) + shooting_decision * 70.0 \
		+ (0.06 + pow(clampf(float(shot_power), 0.0, 1.0), 1.35) * 0.88) * shooting_decision * 46.0  # 展開: kick_power_output
	var remaining_match_time: float = (kernel_rules["match_seconds"] as float) - state.clock.game_time
	if body.skill_command == "IDLE" and remaining_match_time <= 55.0:
		var buzzer_situation: float = clampf(0.54 + (55.0 - remaining_match_time) / 62.0, 0.54, 1.0)
		var buzzer_execution: float = (shooting + shot_accuracy + shot_power) / 3.0
		if SkillSystem.try_activate(state, owner, LAST_CHANCE_CANNON, buzzer_situation, buzzer_execution, rng, PlayerBodySystem.kick_contact_time(owner) + 0.82):
			if PendingKickSystem.begin(state, owner, "SHOOT", null, [goal_x, center_y], 0.0, "SKILL_LAST_CHANCE_CANNON"):
				return
	if body.skill_command == "IDLE":
		var simulation_execution: float = clampf(intelligence * 0.82 + owner.confidence * 0.18, 0.0, 1.0)
		if SkillSystem.try_activate(state, owner, FUTURE_READ, 0.62 + owner.confidence * 0.10, simulation_execution, rng, 0.92):
			body.simulation_timer = 0.92
	if body.skill_command == "IDLE":
		var special_shots: Dictionary = {}
		if SkillSystem.holds(owner, CARRY_SHOT) and distance_to_goal < shoot_distance + 58.0:
			special_shots[CARRY_SHOT] = 0.34 + shooting_decision * 0.40 + clampf((shoot_distance + 58.0 - distance_to_goal) / 240.0, 0.0, 0.22)
		if SkillSystem.holds(owner, HALFWAY_CANNON) and shoot_distance + 70.0 < distance_to_goal and distance_to_goal < (field[2] as float) * 0.62 and centrality < 185.0:
			var long_setup: float = clampf(1.0 - absf(distance_to_goal - (field[2] as float) * 0.47) / 360.0, 0.0, 1.0)
			special_shots[HALFWAY_CANNON] = 0.28 + long_setup * 0.38 + shooting_decision * 0.24
		if SkillSystem.holds(owner, CANNON_MIDDLE) and 235.0 < distance_to_goal and distance_to_goal < 470.0 and centrality < 205.0:
			var middle_setup: float = clampf(1.0 - absf(distance_to_goal - 335.0) / 210.0, 0.0, 1.0)
			special_shots[CANNON_MIDDLE] = 0.32 + middle_setup * 0.40 + shooting_decision * 0.22
		if not special_shots.is_empty():
			var selected_shot: String = IntelligenceRules.choose_utility_action(special_shots, intelligence, rng)
			if SkillSystem.try_activate(state, owner, selected_shot, special_shots[selected_shot] as float, (shooting + shot_accuracy + shot_power) / 3.0, rng,
					PlayerBodySystem.kick_contact_time(owner) + 0.62):
				var skill_goal_x: float = right + 8.0 if owner.direction == 1 else left - 8.0
				if PendingKickSystem.begin(state, owner, "SHOOT", null, [skill_goal_x, center_y]):
					if selected_shot == CARRY_SHOT:
						body.kick_motion_duration *= 0.48
					return
	# 監督の戦術（攻撃の姿勢）の係数は、シュートとリスクの効用へ掛けます（表が無ければ変えません）。
	var tactics_table: MatchTacticsTable = MatchTacticsTable.of(team)
	var shot_available: bool = distance_to_goal < shoot_distance and centrality < 210.0
	var shot_utility: float = -0.35
	var range_quality: float = 0.0
	if shot_available:
		range_quality = clampf(1.0 - distance_to_goal / maxf(1.0, shoot_distance), 0.0, 1.0)
		var angle_quality: float = clampf(1.0 - centrality / 235.0, 0.0, 1.0)
		var shot_bias: float = settings["shot_bias"] as float
		if tactics_table != null:
			shot_bias *= tactics_table.shot_factor
		shot_utility = (0.25 + range_quality * 0.55 + angle_quality * 0.15 + shooting_decision * 0.13) * shot_bias
		if body.shadow_striker_timer > 0.0:
			shot_utility += 0.28
		var lane_quality: float = CarrySkillRules.shot_lane_quality(owner, opponents)
		shot_utility += lane_quality * (0.10 + intelligence * 0.20)
		shot_utility -= (1.0 - lane_quality) * (0.12 + intelligence * 0.26)
		var goalkeeper: PlayerState = null
		for opponent: PlayerState in opponents:
			if PassDecisionSystem.is_keeper(opponent):
				goalkeeper = opponent
				break
		if goalkeeper != null:
			var keeper_position_error: float = clampf(absf(goalkeeper.position.y - center_y) / 125.0, 0.0, 1.0)
			var keeper_quality: float = PlayerBodySystem.effective_stat(goalkeeper, (goalkeeper.definition.normalized_stats["GoalStopping"] as float))
			shot_utility += keeper_position_error * shooting_decision * 0.14
			shot_utility -= keeper_quality * (1.0 - range_quality) * intelligence * 0.10

	var chosen: Dictionary = PassDecisionSystem.choose_pass_target(state, owner, settings["pass_forward"] as float, rng)
	var target: PlayerState = chosen["target"] as PlayerState
	var route: Dictionary = chosen["route"] as Dictionary
	var pass_utility: float = -0.30
	if target != null:
		var openness: float = _nearest_distance(PlaneMath.point_of(target.position), opponents)
		var progress: float = (target.position.x - owner.position.x) * owner.direction
		pass_utility = 0.34 + clampf(openness / 145.0, 0.0, 1.0) * 0.25
		pass_utility += clampf(progress / 260.0, -0.18, 0.22)
		pass_utility -= (route["interception_risk"] as float) * (0.20 + intelligence * 0.52)
		pass_utility += clampf((route["receiver_margin"] as float) + 0.12, -0.20, 0.42) * (0.12 + intelligence * 0.24)
		if (route["touchline_margin"] as float) < 54.0:
			pass_utility -= (54.0 - (route["touchline_margin"] as float)) / 150.0 * (0.12 + intelligence * 0.26)
	# 監督の攻撃の姿勢は、前へ進むパスの効用へ足します（表が無い時、または係数が0の時は変えません）。
	if target != null and tactics_table != null and tactics_table.forward_pass_bonus != 0.0:
		var forward_progress: float = (target.position.x - owner.position.x) * owner.direction
		pass_utility += tactics_table.forward_pass_bonus * clampf(forward_progress / 260.0, -1.0, 1.0)
	var conservation: float = PlayerBodySystem.conservation(owner)
	if target != null and conservation > 0.0:
		pass_utility += conservation * (0.38 + (owner.definition.normalized_stats["StaminaManagement"] as float) * 0.34)

	if body.skill_command == "IDLE" and nearest_pressure < 105.0:
		var no_look_target: PlayerState = PassDecisionSystem.choose_no_look_target(state, owner, rng)
		if no_look_target != null:
			var no_look_execution: float = IntelligenceRules.blended_judgment(
				PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["PassingTechnique"] as float)), intelligence, 0.72)
			if SkillSystem.try_activate(state, owner, BLIND_FEED, 0.38 + clampf((105.0 - nearest_pressure) / 145.0, 0.0, 0.42), no_look_execution, rng,
					PlayerBodySystem.kick_contact_time(owner) + 0.56) and PassDecisionSystem.pass_ball(state, owner, no_look_target, rng):
				return
	var dribble_quality: float = IntelligenceRules.blended_judgment(
		PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["DribbleTechnique"] as float)), intelligence, 0.72)
	var dribble_utility: float = 0.24 + (settings["dribble"] as float) * 0.72 + dribble_quality * 0.16
	dribble_utility += clampf((distance_to_goal - 260.0) / 500.0, 0.0, 0.16)
	dribble_utility -= clampf((72.0 - nearest_pressure) / 110.0, 0.0, 0.28)
	if conservation > 0.0:
		dribble_utility -= conservation * (0.42 + (owner.definition.normalized_stats["StaminaManagement"] as float) * 0.28)

	var pressure_urgency: float = clampf((110.0 - nearest_pressure) / 86.0, 0.0, 1.0)
	var risk: Array = IntelligenceRules.strategic_possession_risk(intelligence, PassDecisionSystem.team_progress(owner.direction, owner.position.x),
		pressure_urgency, dribble_quality, (route["interception_risk"] as float) if target != null else 0.0)
	var risk_scale: float = tactics_table.risk_factor if tactics_table != null else 1.0
	pass_utility -= (risk[0] as float) * risk_scale
	dribble_utility -= (risk[1] as float) * risk_scale
	if pressure_urgency > 0.0:
		# 圧力下では出口が急ぎになる。上手い選手は相手を抜きにいき、他は放す。
		pass_utility += pressure_urgency * (0.25 + intelligence * 0.12)
		dribble_utility += pressure_urgency * (dribble_quality * 0.30 - 0.10)
		if distance_to_goal < shoot_distance * 1.22 and centrality < 230.0:
			shot_utility += pressure_urgency * (0.18 + shooting_decision * 0.16)

	if distance_to_goal < 85.0:
		if centrality <= GOAL_HALF_HEIGHT * 1.35:
			shot_utility += 0.42
		else:
			# ゴール脇からはコーナーへ走らず、折り返しのパスか中へのターンを選ぶ。
			pass_utility += 0.34
			dribble_utility += 0.18 + dribble_quality * 0.12
			shot_utility -= 0.22
	if body.post_play_timer > 0.0 and target != null:
		pass_utility += 0.34
		dribble_utility -= 0.20

	if stale_possession > 0.0:
		if target != null:
			pass_utility += stale_possession * (0.22 + intelligence * 0.30)
		dribble_utility += stale_possession * (0.10 + dribble_quality * 0.18)
		if shot_available:
			shot_utility += stale_possession * shooting_decision * 0.16

	var confidence_drive: float = owner.confidence - 0.50
	shot_utility += confidence_drive * 0.30
	dribble_utility += confidence_drive * 0.20
	pass_utility -= confidence_drive * 0.06
	var decision_intelligence: float = intelligence
	if body.simulation_timer > 0.0:
		# 浅い先読み。次のドリブル地点と受け手の圧力を、探索木なしで見積もる。
		var projected: Array = CarrySkillRules.open_space_target(state, owner, owner_point, 86.0, rng)
		var future_pressure: float = _nearest_distance(projected, opponents)
		dribble_utility += clampf((future_pressure - nearest_pressure) / 230.0, -0.16, 0.22)
		if target != null:
			var receiver_pressure: float = _nearest_distance(PlaneMath.point_of(target.position), opponents)
			pass_utility += clampf((receiver_pressure - 54.0) / 360.0, -0.08, 0.18)
		var future_goal_distance: float = absf(goal_x - (projected[0] as float))
		shot_utility += clampf((distance_to_goal - future_goal_distance) / 420.0, -0.06, 0.14)
		decision_intelligence = clampf(intelligence + 0.24, 0.0, 1.0)

	var action: String = IntelligenceRules.choose_utility_action({"SHOOT": shot_utility, "PASS": pass_utility, "DRIBBLE": dribble_utility}, decision_intelligence, rng)
	if action == "SHOOT" and TackleSystem.shoot(state, owner, rng):
		return
	if action == "PASS" and target != null and PassDecisionSystem.pass_ball(state, owner, target, rng, route):
		return
	if pressure_urgency > 0.0 or distance_to_goal < 85.0:
		state.decision_timer = rng.call("uniform", 0.12, 0.28) as float
	else:
		state.decision_timer = (rng.call("uniform", 0.38, 0.72) as float) * (1.0 - conservation * 0.56)
