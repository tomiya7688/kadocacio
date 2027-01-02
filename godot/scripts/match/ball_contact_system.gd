# {
#   責務: [BallContactSystem: 自由ボールに触れられる選手一人分の接触（ヘディング・受け手のスキル・キーパーのセーブ・トラップ・インターセプト・ブロック・回収・失敗時の触れ直し）を解決します]
#   フィールド: []
#   補足: [Pythonのmatch_engine.pyのupdate_loose_ballの接触ループ（for player in nearby の本体）を一人分ずつ解決します。候補の列挙・並び順はBallContactQuery、呼び出しはBallSimulationSystemが担当し、ここは成功・失敗とその後の状態更新だけを持ちます。対象外はtry_tackles・choose_slide_kick・choose_owner_carry_skill・ドリブルで、接触ループはこれらを呼びません。乱数はPythonと同じ順序で消費します]
# }
class_name BallContactSystem
extends RefCounted
## Loose-ball touch resolution ported from Match.update_loose_ball (#128).

const DIRECT_VOLLEY: String = "ダイレクトボレー"
const SET_AND_SHOOT: String = "セット＆シュート"
const ONE_TOUCH_RELAY: String = "ワンタッチリレー"
const HEADER_PURPOSES: Array[String] = ["SKILL_AERIAL_HEADER", "SKILL_OVERHEAD_VOLLEY", "INTERCEPT_PASS", "BLOCK_SHOT"]


# {
#   責務: [connect_to: 接触の解決器をBallSimulationSystemへ接続します]
#   処理: [1: セーブ候補と通常接触の解決をこの対象のメソッドとして接続する]
#   引数: [simulation: 接続先のボール更新]
#   戻り値: [bool: 接続できたらtrue]
# }
func connect_to(simulation: BallSimulationSystem) -> bool:
	return simulation.connect_contacts(save, touch)


# {
#   責務: [save: BallSimulationSystemのセーブ候補の解決器として、コーナー局面を加えてGKのセーブを解決します]
#   処理: [1: 試合状態のコーナー情報を作り; 2: KeeperSaveSystem.keeper_saveへ渡す]
#   引数: [state: 試合状態; _candidate: セーブ候補（GKは状態から選び直される）; rng: 試合専用乱数]
#   戻り値: [bool: GKが接触を解決したらtrue]
# }
func save(state: MatchState, _candidate: BallContactCandidate, rng: Object) -> bool:
	return KeeperSaveSystem.keeper_save(state, rng, corner_context(state))


# {
#   責務: [touch: BallSimulationSystemの通常接触の解決器として接触を解決します]
#   処理: [1: resolve_touchへ渡す]
#   引数: [state: 試合状態; candidate: 接触候補; rng: 試合専用乱数]
#   戻り値: [bool: 接触ループを終える（Pythonのreturn）ならtrue]
# }
func touch(state: MatchState, candidate: BallContactCandidate, rng: Object) -> bool:
	return resolve_touch(state, candidate, rng)


# {
#   責務: [corner_context: 試合状態のコーナー局面を、GKのパンチ後の反撃選びが受け取る辞書にします]
#   処理: [1: 反撃候補・残り秒・守備側を取り出す]
#   引数: [state: 試合状態]
#   戻り値: [Dictionary: {"players","timer","side"}。コーナー局面でなければ守備側は空]
# }
static func corner_context(state: MatchState) -> Dictionary:
	var corner: Dictionary = state.corner
	var defending: TeamState = corner["defending"] as TeamState
	return {"players": corner["counter_players"], "timer": corner["phase_timer"], "side": defending.side if defending != null else ""}


# {
#   責務: [resolve_touch: 接触候補一人分の接触を解決します]
#   処理: [1: 空中のヘディングが届けばheader_ballを呼び終了; 2: 受け手のスキル（ダイレクトボレー・セット＆シュート）と直接のワンタッチリレーを試す; 3: 状況から成功確率を決め（GKのセーブ・本人のトラップ・敵のインターセプト・ブロック・回収）; 4: 型を選んで乱数で成否を判定; 5: 成功なら保持を移し、失敗でトラップ系ならボールを弾いて触れ直す]
#   引数: [state: 試合状態; candidate: 接触候補（距離・高さ・再取得待ちはBallContactQueryが判定済み）; rng: 試合専用乱数]
#   戻り値: [bool: Pythonのreturn（ループを終える）ならtrue。何も起きない・回収やブロックの失敗ならfalse（次の候補へ）]
#   副作用: [ボール・選手の行動・技・スキル・スタミナ・保持・集計・通知・判断待ち・乱数を更新します]
# }
static func resolve_touch(state: MatchState, candidate: BallContactCandidate, rng: Object) -> bool:
	var player: PlayerState = candidate.player
	var ball: BallState = state.ball
	var keeper_hands_legal: bool = candidate.hands_legal
	var is_keeper: bool = PassDecisionSystem.is_keeper(player)
	var scale: float = (MatchProtocol.values()["ball_rules"] as Dictionary)["visual_scale"] as float
	var airborne: bool = (player.body.z > 0.5)  # 展開: airborne
	var body: PlayerBodyState = player.body
	if not is_keeper and airborne and body.technique_command == "HEADER" and body.heading_purpose in HEADER_PURPOSES:
		var head_height: float = body.z + 45.0 * scale
		var contact_tolerance: float = (13.0 + PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["JumpAccuracy"] as float)) * 17.0) * scale
		if absf(ball.position.z - head_height) <= contact_tolerance:
			AerialSystem.header_ball(state, player, rng)
			return true
	var intended: PlayerState = ball.intended
	var incoming_speed: float = sqrt(ball.velocity.x * ball.velocity.x + ball.velocity.y * ball.velocity.y)  # PlaneMath.length の展開
	var last_touch: PlayerState = ball.last_touch
	if keeper_hands_legal and KeeperSaveSystem.ball_is_shot(ball) and incoming_speed >= 170.0:
		# keeper_saveがこの接触を一度解決済みです。
		return false
	var team: TeamState = PassDecisionSystem.team_of(state, player)
	var trap_ability: float = PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["TrapTechnique"] as float))
	var mistake_ability: float = PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["MistakeAvoidance"] as float))
	var fatigue: float = PlayerBodySystem.fatigue_factor(player)
	if intended == player and not is_keeper and body.skill_command == "IDLE":
		if _receiver_skill_shot(state, player, trap_ability, incoming_speed, rng):
			return true
	if intended == player and not is_keeper and ball.position.z <= 30.0:
		if _one_touch_relay(state, player, last_touch, trap_ability, incoming_speed, rng):
			return true
	var recovery_team: TeamState = ball.recovery_team if ball.recovery_timer > 0.0 else null
	var command: String
	var control: float
	if keeper_hands_legal:
		command = "SAVE"
		var stopping: float = PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["GoalStopping"] as float))
		control = clampf(0.50 + stopping * 0.43 - incoming_speed / 1650.0, 0.12, 0.96)
		control *= PlayerBodySystem.technique_success_factor(player)
	elif is_keeper:
		# エリア外や意図的なバックパスの後は、GKも足でボールを扱います。
		command = "TRAP"
		control = TrapRules.trap_success_chance(trap_ability, mistake_ability, fatigue, incoming_speed, ball.position.z)
	elif intended == player:
		command = "TRAP"
		control = TrapRules.trap_success_chance(trap_ability, mistake_ability, fatigue, incoming_speed, ball.position.z)
		control = clampf(control + ball.eye_contact_bonus, 0.0, 0.98)
	elif intended != null and team != PassDecisionSystem.team_of(state, intended):
		command = "INTERCEPT_PASS"
		control = TrapRules.trap_success_chance(trap_ability, mistake_ability, fatigue, incoming_speed, ball.position.z,
			PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["PassInterception"] as float)))
	elif intended == null and last_touch != null and PassDecisionSystem.team_of(state, last_touch) != team and incoming_speed > 250.0:
		command = "BLOCK_SHOT"
		control = TrapRules.trap_success_chance(trap_ability, mistake_ability, fatigue, incoming_speed, ball.position.z,
			PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["PassInterception"] as float)) * 0.60)
	else:
		command = "RECOVER_LOOSE_BALL"
		control = clampf(0.62 + trap_ability * 0.27 - incoming_speed / 1900.0, 0.22, 0.96)
		control *= PlayerBodySystem.technique_success_factor(player)
		if recovery_team != null and team == recovery_team:
			control = clampf(control + 0.20, 0.0, 0.99)
	if ball.position.z > 22.0:
		control *= 0.90 if airborne else 0.35
	var trap_command: bool = command == "TRAP" or command == "INTERCEPT_PASS"
	var style: String = TrapRules.choose_trap_style(ball.position.z, ball.velocity.y, rng) if trap_command else ""
	if (rng.call("random") as float) < control:
		if keeper_hands_legal:
			KeeperContactSystem.resolve_keeper_contact(state, player, incoming_speed, false, rng, corner_context(state))
			return true
		if not style.is_empty():
			var touch_offset: Array = TrapRules.trap_touch_offset(style, player.direction, ball.velocity.y)
			body.last_trap_style = style
			BallPossessionSystem.change_owner(state, player, rng, touch_offset)
		else:
			BallPossessionSystem.change_owner(state, player, rng)
		PlayerBodySystem.spend_stamina(player, command)
		PlayerBodySystem.issue_action(player, command, [ball.position.x, ball.position.y], -1.0, true)
		PlayerBodySystem.use_technique(player, "TRAP" if command != "SAVE" else "SAVE")
		# 構造化の記録（パスを受けて奪った時。表示用の文章の乱数とは別に、既存の接触の結果だけを見ます）。
		if command == "INTERCEPT_PASS":
			MatchActionRecorder.record(state, &"interception", team, player, null, {"command": command})
		if command == "INTERCEPT_PASS" and (rng.call("random") as float) < 0.55:
			state.events.append("%sがパスカット" % player.definition.name, state.clock)
		return true
	if not style.is_empty():
		# 失敗した最初のタッチでもボールには触れ、型ごとに小さく弾きます。
		var failed_offset: Array = TrapRules.trap_touch_offset(style, player.direction, ball.velocity.y)
		body.last_trap_style = style
		var direction: Array = PlaneMath.safe_normalize(failed_offset)
		var push: float = 38.0 + incoming_speed * 0.10
		ball.velocity.x = ball.velocity.x * 0.30 + (direction[0] as float) * push
		ball.velocity.y = ball.velocity.y * 0.30 + (direction[1] as float) * push
		ball.velocity.z *= 0.32
		ball.curve_acceleration *= 0.35
		ball.last_touch = player
		ball.intended = null
		ball.pickup_lock = 0.14
		PlayerBodySystem.spend_stamina(player, "TRAP")
		PlayerBodySystem.issue_action(player, command, [ball.position.x, ball.position.y], -1.0, true)
		PlayerBodySystem.use_technique(player, "TRAP")
		return true
	return false


# {
#   責務: [_receiver_skill_shot: 受け手がダイレクトボレー・セット＆シュートで直接狙えるかを判断して実行します]
#   処理: [1: ゴールまでの距離・進行度・シュート力から状況を作り; 2: 条件を満たすスキルを選択肢にして効用で選び; 3: 発動に成功すれば保持を移してシュートまたはセットを始める]
#   引数: [state: 試合状態; player: 受け手; trap_ability: トラップ実効能力; incoming_speed: 球速; rng: 試合専用乱数]
#   戻り値: [bool: スキルが成功して接触ループを終えるならtrue]
#   副作用: [スキル・保持・ボール・選手の行動と技・判断待ち・乱数を更新します]
# }
static func _receiver_skill_shot(state: MatchState, player: PlayerState, trap_ability: float, incoming_speed: float, rng: Object) -> bool:
	var ball: BallState = state.ball
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var left: float = field[0] as float
	var right: float = left + (field[2] as float)
	var center_y: float = (field[1] as float) + floorf((field[3] as float) / 2.0)
	var goal_x: float = right if player.direction == 1 else left
	var goal_distance: float = absf(goal_x - player.position.x)
	var attacking_progress: float = PassDecisionSystem.team_progress(player.direction, player.position.x)
	var shooting: float = PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["ShootingTechnique"] as float))
	var quality: float = IntelligenceRules.blended_judgment(shooting * 0.58 + trap_ability * 0.42, PlayerBodySystem.effective_intelligence(player), 0.72)
	var options: Dictionary = {}
	if SkillSystem.holds(player, DIRECT_VOLLEY) and 6.0 <= ball.position.z and ball.position.z <= 72.0 and incoming_speed > 72.0 and goal_distance < 390.0 and attacking_progress > 0.58:
		options[DIRECT_VOLLEY] = 0.30 + clampf((390.0 - goal_distance) / 430.0, 0.0, 0.36) + clampf(incoming_speed / 1000.0, 0.0, 0.18)
	if SkillSystem.holds(player, SET_AND_SHOOT) and ball.position.z <= 34.0 and incoming_speed > 42.0 and goal_distance < 355.0 and attacking_progress > 0.60:
		options[SET_AND_SHOOT] = 0.36 + clampf((355.0 - goal_distance) / 420.0, 0.0, 0.40)
	if options.is_empty():
		return false
	var chosen: String = IntelligenceRules.choose_utility_action(options, PlayerBodySystem.effective_intelligence(player), rng)
	if not SkillSystem.try_activate(state, player, chosen, options[chosen] as float, quality, rng, 0.82):
		return false
	var incoming_height: float = ball.position.z
	BallPossessionSystem.change_owner(state, player, rng)
	if chosen == DIRECT_VOLLEY:
		PlayerBodySystem.issue_action(player, "SKILL_DIRECT_VOLLEY", [goal_x, center_y], -1.0, true)
		ShotReleaseSystem.release(state, player, 0.0, rng)
		ball.position.z = maxf(8.0, incoming_height)
	else:
		player.body.one_trap_shot_timer = 0.44
		PlayerBodySystem.issue_action(player, "SKILL_SET_AND_SHOOT", [ball.position.x, ball.position.y], 0.44, true)
		PlayerBodySystem.use_technique(player, "TRAP", 0.30)
		state.decision_timer = 0.08
	return true


# {
#   責務: [_one_touch_relay: 受け手が低いボールを直接味方へ繋ぐワンタッチリレーを試します]
#   処理: [1: パス先を選び; 2: 直前の触れ手でなければパス実行力と状況を作り; 3: 発動に成功すれば保持を移し、パスを放つ]
#   引数: [state: 試合状態; player: 受け手; last_touch: 直前に触れた選手; trap_ability: トラップ実効能力; incoming_speed: 球速; rng: 試合専用乱数]
#   戻り値: [bool: 成功して接触ループを終えるならtrue]
#   副作用: [パス先の選択・スキル・保持・ボール・選手の行動・スタミナ・乱数を更新します]
# }
static func _one_touch_relay(state: MatchState, player: PlayerState, last_touch: PlayerState, trap_ability: float, incoming_speed: float, rng: Object) -> bool:
	var ball: BallState = state.ball
	var team: TeamState = PassDecisionSystem.team_of(state, player)
	var chosen: Dictionary = PassDecisionSystem.choose_pass_target(state, player, team.tactical_settings(player)["pass_forward"] as float, rng)
	var direct_target: PlayerState = chosen["target"] as PlayerState
	if direct_target == null or direct_target == last_touch:
		return false
	var execution: float = IntelligenceRules.blended_judgment(
		PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["PassingTechnique"] as float)) * 0.58 + trap_ability * 0.42,
		PlayerBodySystem.effective_intelligence(player), 0.70)
	var situation: float = clampf(0.66 - incoming_speed / 1300.0 + ball.eye_contact_bonus * 0.34, 0.24, 0.78)
	if not SkillSystem.try_activate(state, player, ONE_TOUCH_RELAY, situation, execution, rng, 0.48):
		return false
	BallPossessionSystem.change_owner(state, player, rng)
	PlayerBodySystem.issue_action(player, "SKILL_ONE_TOUCH_RELAY", PlaneMath.point_of(direct_target.position), 0.42, true)
	PlayerBodySystem.spend_stamina(player, "PASS")
	PassReleaseSystem.release(state, player, direct_target, 0.0, null, PassDecisionSystem.evaluate_pass_route(state, player, direct_target), rng)
	ball.flight_type = "ワンタッチリレー"
	return true
