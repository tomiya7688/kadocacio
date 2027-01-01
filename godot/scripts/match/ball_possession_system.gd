# {
#   責務: [BallPossessionSystem: ボールの飛行情報の解除・保持開始・ノックバック時の解放を反映します]
#   フィールド: []
# }
class_name BallPossessionSystem
extends RefCounted
## Ball-only claim/reset/spill effects. Decision timing/skills stay with later units.


# {
#   責務: [reset_flight: 次の保持に引き継がない飛行情報を初期化します]
#   処理: [1: 受取予定・再取得待ち・速度と曲がりを解除します; 2: パス・シュート・GK応答・回収優先の情報を解除します]
#   引数: [ball: 初期化対象; x: 新しい予定先の横座標; y: 新しい予定先の縦座標]
#   戻り値: [void: owner・last_touch・現在位置と飛行通番は変更しません]
# }
static func reset_flight(ball: BallState, x: float, y: float) -> void:
	# 所有者や最終接触者の変更は、この関数を使う保持・再配置処理が担当します。
	ball.intended = null
	ball.pickup_lock = 0.0
	ball.velocity.set_values(0, 0)
	ball.curve_acceleration = 0.0
	ball.curve_vector.set_values(0, 0)
	ball.knuckle_amplitude = 0.0
	ball.flight_type = ""
	ball.shot_deception = 0.0
	ball.shot_outcome = ""
	ball.shot_miss_announced = false
	ball.pass_outcome = ""
	ball.pass_brake = 0.0
	ball.intended_destination.set_values(x, y)
	ball.eye_contact_bonus = 0.0
	ball.catch_forbidden = false
	ball.last_keeper_response = ""
	ball.recovery_team = null
	ball.recovery_timer = 0.0


# {
#   責務: [claim: 取得が決まった選手へボールの保持を移します]
#   処理: [1: 既存の再取得待ち時間を保存して飛行情報を解除します; 2: 所有者・最終接触者・高さ・保持オフセットを設定します]
#   引数: [ball: 保持対象; player: 取得が成立した選手; offset_x: 保持時の横オフセット; offset_y: 保持時の縦オフセット]
#   戻り値: [void: 平面位置と取得の成功率は決めません。選手AIや動作も変更しません]
# }
static func claim(ball: BallState, player: PlayerState, offset_x: float, offset_y: float = 0.0) -> void:
	# claimだけで待ち時間を消さず、Pythonのchange_ownerと同じ値を引き継ぎます。
	var lock: float = ball.pickup_lock
	reset_flight(ball, player.position.x, player.position.y)
	ball.pickup_lock = lock
	ball.owner = player
	ball.last_touch = player
	ball.position.z = 5.0
	ball.control_offset = offset_x
	ball.control_offset_y = offset_y


# {
#   責務: [release_knockback: 弾き飛ばされた保持者からボールを解放します]
#   処理: [1: 保持者以外の要求を無視します; 2: その選手の予約キックと保持情報を解除します; 3: こぼれ球の位置・速度・回収優先を設定します]
#   引数: [state: ボールと予約キックを持つ試合状態; player: 弾き飛ばされた選手; direction_x: 呼出元で決定した方向の横成分; direction_y: 方向の縦成分; recovery: タックル側の回収優先チーム。通常はnull]
#   戻り値: [void: こぼれ球を反映します。接触やタックルの成否・選手のノックバックは判定しません]
# }
static func release_knockback(state: MatchState, player: PlayerState, direction_x: float, direction_y: float, recovery: TeamState = null) -> void:
	var ball: BallState = state.ball
	# 他の選手のボールや予約キックを解除しません。
	if ball.owner != player:
		return
	# Pythonのcancel_pending_kickと同じく、予約キックの動作も取り消してから予約を消します。
	if state.pending_kick.get("player") == player.identity:
		PlayerBodySystem.cancel_kick_motion(player)
		state.pending_kick.clear()
	ball.owner = null
	ball.last_touch = player
	ball.intended = null
	ball.eye_contact_bonus = 0.0
	ball.catch_forbidden = false
	ball.last_keeper_response = ""
	ball.pickup_lock = 0.16 if recovery != null else 0.34
	# タックル側の回収優先が指定された時は、ボールを後方へ短くこぼす規則を維持します。
	var offset: float = -6.0 if recovery != null else 12.0
	var power: float = 46.0 if recovery != null else 82.0
	ball.position.set_values(player.position.x + direction_x * offset, player.position.y + direction_y * offset, 6.0)
	ball.velocity.set_values(player.velocity.x * 0.16 + direction_x * power, player.velocity.y * 0.16 + direction_y * power, 18.0)
	ball.curve_acceleration = 0.0
	ball.curve_vector.set_values(0, 0)
	ball.knuckle_amplitude = 0.0
	ball.flight_type = "フィジカルこぼれ球"
	ball.recovery_team = recovery
	ball.recovery_timer = 1.25 if recovery != null else 0.0
	# 弾き飛ばし直後は次の判断を0.28秒待ちます（Pythonのdecision_timerと同じ値）。
	state.decision_timer = 0.28


# {
#   責務: [change_owner: 選手へボールの保持を移し、判断待ち・自信・奪取カウンター・ヘディング解除まで反映します（Pythonのchange_ownerと同じ順序）]
#   処理: [1: 別の選手の予約キックを取り消す; 2: 所有・飛行情報・オフセットを設定; 3: 判断待ちを乱数で決め温存で短縮; 4: GK以外で相手ゴール近くなら切り返しを設定; 5: 相手から奪った時は自信を増減し奪取カウンターを試す; 6: ヘディング関連の行動を解除]
#   引数: [state: 試合状態; player: 新しい保持者; rng: 試合専用乱数; offset: 保持オフセット[x, y]（nullなら攻撃方向に10, 0）]
#   戻り値: [void]
#   副作用: [ボール・判断待ち・選手の行動・自信・カウンター残り秒・予約キック・乱数を更新します]
# }
static func change_owner(state: MatchState, player: PlayerState, rng: Object, offset: Variant = null) -> void:
	var ball: BallState = state.ball
	var previous_owner: PlayerState = ball.owner
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for member: PlayerState in team.players:
			players[member.identity] = member
	# 別の選手の予約キックが残っていれば取り消します。
	if not state.pending_kick.is_empty() and state.pending_kick["player"] != player.identity:
		PendingKickSystem.cancel(state, players)
	var control: Array = [player.direction * 10, 0] if offset == null else offset as Array
	claim(ball, player, control[0] as float, control[1] as float)
	state.decision_timer = rng.call("uniform", 0.42, 0.9) as float
	var conservation: float = PlayerBodySystem.conservation(player)
	if conservation > 0.0:
		state.decision_timer *= 1.0 - conservation * (0.48 + (player.definition.normalized_stats["StaminaManagement"] as float) * 0.28)
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var left: float = field[0] as float
	var top: float = field[1] as float
	var opponent_goal_x: float = (left + (field[2] as float)) if player.direction == 1 else left
	var goal_line_distance: float = absf(opponent_goal_x - player.position.x)
	if not PassDecisionSystem.is_keeper(player) and goal_line_distance < 72.0:
		var center_y: float = top + floorf((field[3] as float) / 2.0)
		var inward_y: float = clampf(center_y - player.position.y, -105.0, 105.0)
		var cutback: Array = [player.position.x - player.direction * (34.0 + (72.0 - goal_line_distance) * 0.34), player.position.y + inward_y * 0.62]
		player.target.set_values(cutback[0] as float, cutback[1] as float)
		PlayerBodySystem.issue_action(player, "DRIBBLE", cutback, 0.12, true)
		state.decision_timer = minf(state.decision_timer, 0.035)
	if previous_owner != null and PassDecisionSystem.team_of(state, previous_owner) != PassDecisionSystem.team_of(state, player):
		PlayerBodySystem.adjust_confidence(player, 0.014)
		PlayerBodySystem.adjust_confidence(previous_owner, -0.010)
		var counter_quality: float = IntelligenceRules.blended_judgment(
			PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["PassingTechnique"] as float)) * 0.52
			+ PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["DashSpeed"] as float)) * 0.48,
			PlayerBodySystem.effective_intelligence(player), 0.66)
		if SkillSystem.try_activate(state, player, "奪取カウンター", 0.70, counter_quality, rng, 0.78):
			state.counterattack_timer[PassDecisionSystem.team_of(state, player).side] = 4.6
	var body: PlayerBodyState = player.body
	if body.technique_command == "HEADER" or body.action_command in ["HEADER", "SKILL_AERIAL_HEADER", "BLOCK_SHOT", "INTERCEPT_PASS"]:
		body.heading_purpose = "IDLE"
		if body.heading_motion == "STANDING":
			body.heading_motion = ""
		body.technique_command = "IDLE"
		body.technique_timer = 0.0
		PlayerBodySystem.issue_action(player, "KEEP_BALL", [player.position.x, player.position.y], 0.18, true)
