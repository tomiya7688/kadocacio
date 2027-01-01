# {
#   責務: [KeeperSaveSystem: 飛来球に対するGKの読み位置の決定（prepare_keeper_read）と、接触距離内での反応（keeper_save）を決めます]
#   補足: [Pythonのball_is_shot・prepare_keeper_read・keeper_saveと同じ式・順序・乱数消費順です。keeper_saveの呼出し元（update内の判定と描画への連動）は未移行で、関数単体のみです。コーナー局面の反撃情報は辞書{"players","timer","side"}で受け取ります]
# }
class_name KeeperSaveSystem
extends RefCounted
## Keeper save rules ported from Match.keeper_save / prepare_keeper_read (#128, third step).


# {
#   責務: [ball_is_shot: ボールの飛行種別がシュートを含むかを返します]
#   処理: [1: 飛行種別に「シュート」が含まれるか判定]
#   引数: [ball: ボール状態]
#   戻り値: [bool: シュート系の飛行ならtrue]
# }
static func ball_is_shot(ball: BallState) -> bool:
	return ball.flight_type.contains("シュート")


# {
#   責務: [prepare_keeper_read: シュートごとに一度だけGKの読み位置を決め、先読みセーブを試みます]
#   処理: [1: 読み済みのシュート通番なら何もしない; 2: ゴール線までの到達時間と到達予想位置を求める; 3: スキルが空きなら先読みセーブを判定; 4: 読みの質・読み違い確率から読み位置を乱数で決める; 5: 先読み中ならジャンプと行動・技を発行]
#   引数: [state: 試合状態; keeper: GK; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [GKの読み位置・読み済み通番・読み違い・スキル・ジャンプ・行動・技・乱数を更新します]
# }
static func prepare_keeper_read(state: MatchState, keeper: PlayerState, rng: Object) -> void:
	var ball: BallState = state.ball
	var body: PlayerBodyState = keeper.body
	if body.keeper_read_shot_serial == ball.shot_serial:
		return
	body.keeper_read_shot_serial = ball.shot_serial
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var field_left: float = field[0] as float
	var field_right: float = field_left + (field[2] as float)
	var center_y: float = (field[1] as float) + floorf((field[3] as float) / 2.0)
	var goal_x: float = field_left + 8.0 if keeper.direction == 1 else field_right - 8.0
	var flight_time: float
	var true_y: float
	if absf(ball.velocity.x) < 0.001:
		flight_time = 0.0
		true_y = ball.position.y
	else:
		flight_time = maxf(0.0, (goal_x - ball.position.x) / ball.velocity.x)
		true_y = ball.position.y + ball.velocity.y * flight_time
	var stopping: float = PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["GoalStopping"] as float))
	if body.skill_command == "IDLE":
		var early_window: float = clampf(flight_time / 1.20, 0.0, 1.0)
		var super_execution: float = IntelligenceRules.blended_judgment(
			stopping * 0.62 + PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["JumpJudgment"] as float)) * 0.38,
			PlayerBodySystem.effective_intelligence(keeper), 0.76)
		var super_duration: float = maxf(0.82, minf(1.55, flight_time + 0.32))
		if SkillSystem.try_activate(state, keeper, "先読みセーブ", 0.38 + early_window * 0.46 + ball.shot_deception * 0.10,
				super_execution, rng, super_duration):
			body.super_save_timer = super_duration
	var super_active: bool = body.super_save_timer > 0.0
	var deception_weight: float = 0.24 if super_active else 0.52
	var keeper_friendly: bool = ball.shot_outcome == KickOutcomeRules.SHOT_KEEPER_FRIENDLY
	var read_quality: float = clampf(
		stopping + (0.24 if super_active else 0.0) - ball.shot_deception * deception_weight + 0.30
		+ (0.22 if keeper_friendly else 0.0), 0.0, 1.0)
	var wrong_chance: float = clampf(
		0.48 - stopping * 0.43 + ball.shot_deception * (0.07 if super_active else 0.17) - (0.24 if super_active else 0.0), 0.01, 0.58)
	if keeper_friendly:
		wrong_chance *= 0.18
	body.keeper_wrong_read = (rng.call("random") as float) < wrong_chance
	var predicted_y: float
	if body.keeper_wrong_read:
		predicted_y = center_y - (true_y - center_y)
	else:
		predicted_y = true_y
	var read_error: float = (18.0 + (1.0 - read_quality) * 132.0) * PlayerBodySystem.mistake_error_factor(keeper)
	if super_active:
		read_error *= 0.42
	if keeper_friendly:
		read_error *= 0.44
	predicted_y += rng.call("gauss", 0.0, read_error) as float
	body.keeper_read_y = clampf(predicted_y, center_y - 122.0, center_y + 122.0)
	if super_active:
		PlayerBodySystem.jump(keeper, 28.0 + stopping * 38.0, rng)
		PlayerBodySystem.issue_action(keeper, "SKILL_EARLY_READ_SAVE", [goal_x, body.keeper_read_y], body.super_save_timer, true)
		PlayerBodySystem.use_technique(keeper, "SAVE", body.super_save_timer)


# {
#   責務: [keeper_save: 飛来球が守備側GKの接触範囲に入った時、セーブの成否を決め、成功なら接触を解決します]
#   処理: [1: 持ち主がいる・球速が低い・手が使えない時は不可; 2: 近ければセービングオーラを判定; 3: 接触半径・到達高さを外れたら不可; 4: 能力・読みのずれ・球速・惑わし・状況からセーブ確率を求め乱数で判定; 5: 成功なら接触を解決し、失敗なら自信を下げる]
#   引数: [state: 試合状態; rng: 試合専用乱数; corner: コーナー局面の反撃情報{"players","timer","side"}]
#   戻り値: [bool: GKが接触を解決したらtrue]
#   副作用: [スキル・ボール・GKの状態・自信・集計・通知・乱数を更新します]
# }
static func keeper_save(state: MatchState, rng: Object, corner: Dictionary = KeeperContactSystem.NO_CORNER) -> bool:
	var ball: BallState = state.ball
	var speed: float = sqrt(ball.velocity.x * ball.velocity.x + ball.velocity.y * ball.velocity.y)  # PlaneMath.length の展開
	if ball.owner != null or speed < 170.0:
		return false
	var defending: TeamState = state.home if ball.velocity.x < 0.0 else state.away
	var keeper: PlayerState = ShotReleaseSystem.keeper_of(defending)
	if not KeeperContactSystem.keeper_can_use_hands(state, keeper):
		return false
	var scale: float = KeeperContactSystem.PLAYER_VISUAL_SCALE
	var distance: float = sqrt((keeper.position.x - ball.position.x) * (keeper.position.x - ball.position.x) + (keeper.position.y - ball.position.y) * (keeper.position.y - ball.position.y))  # PlaneMath.distance の展開
	var guardian: bool = false
	var guardian_consider_range: float = 50.0 * scale
	if distance < guardian_consider_range and keeper.body.skill_command == "IDLE":
		var guardian_execution: float = IntelligenceRules.blended_judgment(
			PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["GoalStopping"] as float)) * 0.72
			+ PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["JumpAccuracy"] as float)) * 0.28,
			PlayerBodySystem.effective_intelligence(keeper), 0.76)
		guardian = SkillSystem.try_activate(state, keeper, "セービングオーラ",
			0.40 + clampf((guardian_consider_range - distance) / maxf(1.0, guardian_consider_range), 0.0, 0.42),
			guardian_execution, rng, 0.72)
	var contact_radius: float = (48.0 if guardian else 32.0) * scale
	var reach_extra: float = 88.0 if guardian else (70.0 if (keeper.body.z > 0.5) else 54.0)  # 展開: airborne
	var keeper_reach: float = keeper.body.z + reach_extra * scale
	if distance >= contact_radius or ball.position.z > keeper_reach:
		return false
	var stopping: float = PlayerBodySystem.effective_stat(keeper, (keeper.definition.normalized_stats["GoalStopping"] as float))
	var read_error: float = absf(keeper.body.keeper_read_y - ball.position.y)
	var read_alignment: float = 1.0 - clampf(read_error / 145.0, 0.0, 0.82)
	var save_chance: float = 0.28 + stopping * 0.48 + read_alignment * 0.18 + keeper.skill * 0.07
	save_chance -= speed / 2150.0
	save_chance -= ball.shot_deception * 0.08
	if ball_is_shot(ball) and ball.shot_outcome == KickOutcomeRules.SHOT_KEEPER_FRIENDLY:
		save_chance += 0.20
	save_chance += 0.19 if guardian else 0.0
	save_chance += 0.13 if keeper.body.super_save_timer > 0.0 else 0.0
	save_chance *= PlayerBodySystem.technique_success_factor(keeper)
	save_chance = clampf(save_chance, 0.10, 0.98 if guardian else 0.94)
	if (rng.call("random") as float) < save_chance:
		return KeeperContactSystem.resolve_keeper_contact(state, keeper, speed, guardian, rng, corner)
	PlayerBodySystem.adjust_confidence(keeper, -0.018)
	return false
