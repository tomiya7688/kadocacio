# {
#   責務: [KeeperContactSystem: GKの手の使用可否・足元への飛び込み・ボール接触時の応答（キャッチ・足元トラップ・パンチング）を決めます]
#   補足: [Pythonのkeeper_can_use_hands・point_in_own_penalty_area・try_keeper_claim_from_dribbler・resolve_keeper_contactと同じ式・順序・乱数消費順です。keeper_save（飛来球への反応）は未移行です。コーナー局面の反撃情報は辞書{"players","timer","side"}で受け取ります]
# }
class_name KeeperContactSystem
extends RefCounted
## Keeper contact rules ported from Match.resolve_keeper_contact (#128, second step).

const PLAYER_VISUAL_SCALE: float = 0.72
const KEEPER_BALL_REACH: float = 18.0 * PLAYER_VISUAL_SCALE
const PENALTY_AREA_DEPTH: float = 400.0
const PENALTY_AREA_WIDTH: float = 760.0
const NO_CORNER: Dictionary = {"players": [], "timer": 0.0, "side": ""}


# {
#   責務: [point_in_own_penalty_area: 点が自陣ペナルティエリア（余白を内側へ取った範囲）にあるかを返します]
#   処理: [1: 縦の範囲を求める; 2: 攻撃方向で左右の範囲を決める; 3: 範囲内か判定]
#   引数: [direction: チームの攻撃方向（1か-1）; x: 点の横座標; y: 点の縦座標; margin: 範囲を広げる余白]
#   戻り値: [bool: 範囲内ならtrue]
# }
static func point_in_own_penalty_area(direction: int, x: float, y: float, margin: float = 0.0) -> bool:
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var field_left: float = field[0] as float
	var field_top: float = field[1] as float
	var field_right: float = field_left + (field[2] as float)
	var center_y: float = field_top + floorf((field[3] as float) / 2.0)
	# Pythonのgoalkeeper_penalty_bounds(team, -margin)と同じ（insetは-margin）。
	var inset: float = -margin
	var top: float = center_y - PENALTY_AREA_WIDTH * 0.5 + inset
	var bottom: float = center_y + PENALTY_AREA_WIDTH * 0.5 - inset
	var left: float
	var right: float
	if direction == 1:
		left = field_left + inset
		right = field_left + PENALTY_AREA_DEPTH - inset
	else:
		left = field_right - PENALTY_AREA_DEPTH + inset
		right = field_right - inset
	return left <= x and x <= right and top <= y and y <= bottom


# {
#   責務: [keeper_can_use_hands: GKがボールを手で扱えるかを返します（エリア内で、味方の意図的なバックパスでない時だけ可）]
#   処理: [1: エリア外は不可; 2: 最終接触者がいない・本人・相手なら可; 3: 受け手がGK本人またはパス・スローイン・ゴールキック・コーナーキック由来の飛行なら不可]
#   引数: [state: 試合状態; keeper: GK]
#   戻り値: [bool: 手を使えるならtrue]
# }
static func keeper_can_use_hands(state: MatchState, keeper: PlayerState) -> bool:
	var ball: BallState = state.ball
	if not point_in_own_penalty_area(keeper.direction, ball.position.x, ball.position.y):
		return false
	var last_touch: PlayerState = ball.last_touch
	if last_touch == null or last_touch == keeper or PassDecisionSystem.team_of(state, last_touch) != PassDecisionSystem.team_of(state, keeper):
		return true
	var deliberate_back_pass: bool = ball.intended == keeper
	if not deliberate_back_pass:
		for token: String in ["パス", "スローイン", "ゴールキック", "コーナーキック"]:
			if ball.flight_type.contains(token):
				deliberate_back_pass = true
				break
	return not deliberate_back_pass


# {
#   責務: [try_keeper_claim_from_dribbler: エリア内で相手のドリブルの足元の低いボールへ飛び込み、確保を試みます]
#   処理: [1: 味方・エリア外・高いボールは不可; 2: 間合い外は不可; 3: 能力から接触の強さを求め飛び込みの行動を発行; 4: 乱数で成否を判定; 5: 成功なら接触を解決し通知]
#   引数: [state: 試合状態; keeper: GK; owner: ボール保持者; dt: 経過秒; rng: 試合専用乱数; corner: コーナー局面の反撃情報]
#   戻り値: [bool: ボールを確保したらtrue]
#   副作用: [GKの行動・技・ボール・集計・通知・乱数を更新します（間合い外・不可の時は変更なし）]
# }
static func try_keeper_claim_from_dribbler(state: MatchState, keeper: PlayerState, owner: PlayerState, dt: float, rng: Object, corner: Dictionary = NO_CORNER) -> bool:
	var ball: BallState = state.ball
	if PassDecisionSystem.team_of(state, owner) == PassDecisionSystem.team_of(state, keeper) \
			or not point_in_own_penalty_area(keeper.direction, ball.position.x, ball.position.y) \
			or ball.position.z > 24.0 * PLAYER_VISUAL_SCALE:
		return false
	var distance: float = sqrt((keeper.position.x - owner.position.x) * (keeper.position.x - owner.position.x) + (keeper.position.y - owner.position.y) * (keeper.position.y - owner.position.y))  # PlaneMath.distance の展開
	var claim_range: float = KEEPER_BALL_REACH * 0.92
	if distance > claim_range:
		return false
	var stopping: float = PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["GoalStopping"] as float))
	var trapping: float = PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["TrapTechnique"] as float))
	var intelligence: float = PlayerBodySystem.effective_intelligence(keeper)
	var claim_quality: float = stopping * 0.55 + trapping * 0.23 + intelligence * 0.22
	var owner_control: float = PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["DribbleTechnique"] as float)) * 0.70
	owner_control += PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["DribblePhysical"] as float)) * 0.30
	var contest: float = clampf((0.50 + claim_quality) / maxf(0.48, 0.54 + owner_control), 0.46, 1.75)
	var contact_rate: float = (1.20 + claim_quality * 2.35) * contest
	PlayerBodySystem.issue_action(keeper, "SAVE", PlaneMath.point_of(owner.position), 0.18, true)
	PlayerBodySystem.use_technique(keeper, "SAVE", 0.18)
	if (rng.call("random") as float) >= dt * contact_rate:
		return false
	var incoming_speed: float = maxf(35.0, sqrt(owner.velocity.x * owner.velocity.x + owner.velocity.y * owner.velocity.y))  # PlaneMath.length の展開
	if resolve_keeper_contact(state, keeper, incoming_speed, false, rng, corner):
		state.events.append("%sが足元へ飛び込みボールを確保" % keeper.definition.name, state.clock)
		return true
	return false


# {
#   責務: [resolve_keeper_contact: GKとボールの接触を、キャッチ・足元トラップ・パンチングのいずれかで解決します]
#   処理: [1: 手が使えなければ不可; 2: 能力・自信・球速・高さ・捕球禁止から各応答の効用を作り乱数付きで選ぶ; 3: パンチなら反撃の受け手と方向を決めて弾く; 4: キャッチ・トラップなら保持を移す; 5: スタミナ・行動・技・自信・集計・通知を更新]
#   引数: [state: 試合状態; keeper: GK; incoming_speed: 接触時のボール速さ; guardian: セービングオーラによる接触か; rng: 試合専用乱数; corner: コーナー局面の反撃情報{"players","timer","side"}]
#   戻り値: [bool: 応答したらtrue。手が使えなければfalse]
#   副作用: [ボール・GKの状態・カウンター残り秒・応答集計・通知・乱数を更新します]
# }
static func resolve_keeper_contact(state: MatchState, keeper: PlayerState, incoming_speed: float, guardian: bool, rng: Object, corner: Dictionary = NO_CORNER) -> bool:
	if not keeper_can_use_hands(state, keeper):
		return false
	var ball: BallState = state.ball
	var stopping: float = PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["GoalStopping"] as float))
	var trapping: float = PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["TrapTechnique"] as float))
	var intelligence: float = PlayerBodySystem.effective_intelligence(keeper)
	var catch_allowed: bool = not ball.catch_forbidden
	var utilities: Dictionary = {
		"CATCH": 0.46 + stopping * 0.43 + keeper.confidence * 0.13 - incoming_speed / 1500.0,
		"PUNCH": 0.12 + stopping * 0.28 + incoming_speed / 1250.0 + ball.shot_deception * 0.18,
		"TRAP": 0.20 + trapping * 0.45 - incoming_speed / 1180.0,
	}
	if not catch_allowed:
		utilities["CATCH"] = -2.0
		utilities["TRAP"] = -1.0
		utilities["PUNCH"] = (utilities["PUNCH"] as float) + 0.46
	if ball.position.z > 28.0:
		utilities["PUNCH"] = (utilities["PUNCH"] as float) + 0.16
		utilities["TRAP"] = (utilities["TRAP"] as float) - 0.30
	else:
		utilities["CATCH"] = (utilities["CATCH"] as float) + 0.12
		utilities["PUNCH"] = (utilities["PUNCH"] as float) - 0.10
	if ball.position.z < 10.0 and incoming_speed < 180.0 and catch_allowed:
		utilities["TRAP"] = (utilities["TRAP"] as float) + 0.42
		utilities["CATCH"] = (utilities["CATCH"] as float) - 0.10
	var response: String = IntelligenceRules.choose_utility_action(utilities, intelligence, rng)
	var contact_point: Array = [ball.position.x, ball.position.y]
	if response == "PUNCH":
		# 型付き配列へ詰め替えて、反撃候補の選択へ渡します。
		var counter_players: Array[PlayerState] = []
		counter_players.assign(corner["players"] as Array)
		var counter_target: PlayerState = PassDecisionSystem.choose_corner_counter_target(
			state, keeper, counter_players, corner["timer"] as float, corner["side"] as String, rng)
		var outward: Array
		var keeper_point: Array = PlaneMath.point_of(keeper.position)
		if counter_target != null:
			var destination: Array = ClearReleaseSystem.destination(state, keeper, counter_target, rng)
			outward = PlaneMath.safe_normalize(PlaneMath.sub(destination, keeper_point))
		else:
			var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
			var center_y: float = (field[1] as float) + floorf((field[3] as float) / 2.0)
			var goal_y_delta: float = ball.position.y - center_y
			outward = PlaneMath.safe_normalize([float(keeper.direction), clampf(goal_y_delta / 95.0, -0.78, 0.78)])
		ball.owner = null
		ball.last_touch = keeper
		ball.intended = counter_target
		ball.pickup_lock = 0.24
		ball.position.set_values(keeper.position.x + (outward[0] as float) * 16.0, keeper.position.y + (outward[1] as float) * 16.0, ball.position.z)
		var punch_speed: float = 235.0 + stopping * 150.0 + incoming_speed * 0.16
		if counter_target != null:
			punch_speed = maxf(punch_speed, 390.0 + stopping * 110.0)
		var height: float = maxf(10.0, minf(ball.position.z, 48.0))
		ball.velocity.set_values((outward[0] as float) * punch_speed, (outward[1] as float) * punch_speed, 58.0 + stopping * 54.0)
		ball.position.z = height
		ball.curve_acceleration = 0.0
		ball.curve_vector.set_values(0, 0)
		ball.knuckle_amplitude = 0.0
		ball.flight_type = "GKカウンターパンチ" if counter_target != null else "GKパンチング"
		ball.shot_outcome = ""
		ball.shot_miss_announced = false
		ball.catch_forbidden = false
		ball.last_keeper_response = "PUNCH"
		state.keeper_response_counts["PUNCH"] = (state.keeper_response_counts["PUNCH"] as int) + 1
		# 構造化の記録（GKがパンチングで止めたセーブ）。
		MatchActionRecorder.record(state, &"save", PassDecisionSystem.team_of(state, keeper), keeper, null, {"response": "PUNCH"})
		PlayerBodySystem.spend_stamina(keeper, "PUNCH")
		if counter_target != null:
			PlayerBodySystem.issue_action(counter_target, "RECEIVE_PASS", PlaneMath.point_of(counter_target.position), 1.25, true)
			var side: String = PassDecisionSystem.team_of(state, keeper).side
			state.counterattack_timer[side] = maxf(state.counterattack_timer[side] as float, 3.4)
		PlayerBodySystem.issue_action(keeper, "SKILL_SAVING_AURA" if guardian else "PUNCH", contact_point, -1.0, true)
		PlayerBodySystem.use_technique(keeper, "PUNCH")
		PlayerBodySystem.adjust_confidence(keeper, 0.035)
		state.events.append("%sがパンチング！" % keeper.definition.name, state.clock)
		return true

	var control_offset: Variant = [keeper.direction * 7, 0] if response == "TRAP" else null
	BallPossessionSystem.change_owner(state, keeper, rng, control_offset)
	ball.last_keeper_response = "TRAP" if response == "TRAP" else "CATCH"
	state.keeper_response_counts[ball.last_keeper_response] = (state.keeper_response_counts[ball.last_keeper_response] as int) + 1
	# 構造化の記録（GKがキャッチかトラップで止めたセーブ）。
	MatchActionRecorder.record(state, &"save", PassDecisionSystem.team_of(state, keeper), keeper, null, {"response": ball.last_keeper_response})
	var action: String = "SKILL_SAVING_AURA" if guardian else response
	PlayerBodySystem.spend_stamina(keeper, "TRAP" if response == "TRAP" else "CATCH")
	PlayerBodySystem.issue_action(keeper, action, contact_point, -1.0, true)
	PlayerBodySystem.use_technique(keeper, "TRAP" if response == "TRAP" else "SAVE")
	PlayerBodySystem.adjust_confidence(keeper, 0.045 if response == "CATCH" else 0.025)
	state.events.append("%sが%s！" % [keeper.definition.name, "キャッチ" if response == "CATCH" else "足元へトラップ"], state.clock)
	return true
