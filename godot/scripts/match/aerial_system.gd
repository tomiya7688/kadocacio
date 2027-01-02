# {
#   責務: [AerialSystem: 空中のボールへのジャンプ判断（consider_aerial_jumps）とヘディング・オーバーヘッドの打ち出し（header_ball）を行います]
#   補足: [Pythonのmatch_engine.pyのconsider_aerial_jumpsとheader_ballと同じ式・同じ乱数消費順です。接触ループ（update_loose_ballの接触部分）からのheader_ball呼び出しの配線は、ball_contactの解決の移植と一緒に行います]
# }
class_name AerialSystem
extends RefCounted
## Aerial jump decisions and header release ported from scripts/match/match_engine.py (#128).


# {
#   責務: [_field: フィールドの左端・上端・右端・下端・縦中央を返します]
#   処理: [1: 契約のfieldから求める; 2: 縦中央は整数除算（Pythonのcentery）と同じく切り捨てる]
#   引数: []
#   戻り値: [Array: [左, 上, 右, 下, 縦中央]]
# }
static func _field() -> Array:
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var left: float = field[0] as float
	var top: float = field[1] as float
	return [left, top, left + (field[2] as float), top + (field[3] as float), top + floorf((field[3] as float) / 2.0)]


# {
#   責務: [aerial_reading_technique: 空中のボールを読む技術の実効値を返します]
#   処理: [1: 受取予定者・相手への予定・シュート・相手の最終接触・その他の順に使う能力を選び; 2: 実効能力へ換算する]
#   引数: [state: 試合状態; player: 選手]
#   戻り値: [float: 実効の読み技術]
# }
static func aerial_reading_technique(state: MatchState, player: PlayerState) -> float:
	var ball: BallState = state.ball
	var key: String
	if ball.intended == player:
		key = "TrapTechnique"
	elif ball.intended != null and PassDecisionSystem.team_of(state, ball.intended) != PassDecisionSystem.team_of(state, player):
		key = "PassInterception"
	elif KeeperSaveSystem.ball_is_shot(ball):
		key = "GoalStopping" if PassDecisionSystem.is_keeper(player) else "PassInterception"
	elif ball.last_touch != null and PassDecisionSystem.team_of(state, ball.last_touch) != PassDecisionSystem.team_of(state, player):
		key = "PassInterception"
	else:
		key = "TrapTechnique"
	return PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats[key] as float))  # 展開: stat


# {
#   責務: [_nearest_three: 退場していない選手のうちボールに近い最大3人を、距離の昇順（同距離は名簿順）で返します]
#   処理: [1: 退場者を除き; 2: 二乗距離で安定な挿入並べ替え; 3: 先頭3人を返す]
#   引数: [team: チーム; ball: ボール]
#   戻り値: [Array[PlayerState]: 最大3人]
# }
static func _nearest_three(team: TeamState, ball: BallState) -> Array[PlayerState]:
	var ordered: Array[PlayerState] = []
	var keys: Array[float] = []
	for player: PlayerState in team.players:
		if player.sent_off:
			continue
		var dx: float = player.position.x - ball.position.x
		var dy: float = player.position.y - ball.position.y
		var key: float = dx * dx + dy * dy
		# 同距離は後ろへ並べ、Pythonのsortedと同じ安定順にする。
		var index: int = ordered.size()
		while index > 0 and keys[index - 1] > key:
			index -= 1
		ordered.insert(index, player)
		keys.insert(index, key)
	var nearest: Array[PlayerState] = []
	for index: int in mini(3, ordered.size()):
		nearest.append(ordered[index])
	return nearest


# {
#   責務: [consider_aerial_jumps: 空中のボールに対し、各チームのボールに近い選手がジャンプして競るかを判断し、実行します]
#   処理: [1: 保持者あり・低いボールは何もしない; 2: チームごとに同じ飛行で請求済みなら飛ばす; 3: 近い3人を順に、目的（SAVE・BLOCK_SHOT・INTERCEPT_PASS・オーバーヘッド・エアリアルヘッド）を決める; 4: 激しい行動の可否・到達時間・予測誤差・効用・スキル発動・実行誤差・届く範囲・高さを確かめる; 5: ジャンプを始めたら行動と技を発行し、そのチームの探索を終える]
#   引数: [state: 試合状態; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [選手のジャンプ・ヘディング状態・スキル・スタミナ・行動・技、チームの請求通番・インターセプト待ち、ヘディング集計、乱数（gauss・random・uniform）を更新します]
# }
static func consider_aerial_jumps(state: MatchState, rng: Object) -> void:
	var ball: BallState = state.ball
	if ball.owner != null or ball.position.z < 22.0:
		return
	var field: Array = _field()
	var gravity: float = (MatchProtocol.values()["ball_rules"] as Dictionary)["gravity"] as float
	var ball_speed: float = maxf(125.0, sqrt(ball.velocity.x * ball.velocity.x + ball.velocity.y * ball.velocity.y))
	for team: TeamState in [state.home, state.away]:
		if (state.header_claim_serial.get(team.side, -1) as int) == ball.flight_serial:
			continue
		for player: PlayerState in _nearest_three(team, ball):
			if (player.body.z > 0.5) or player.body.jump_cooldown > 0.0:  # 展開: airborne
				continue
			var keeper: bool = PassDecisionSystem.is_keeper(player)
			var last_touch_team: TeamState = null if ball.last_touch == null else PassDecisionSystem.team_of(state, ball.last_touch)
			var incoming_shot: bool = KeeperSaveSystem.ball_is_shot(ball) and ball.last_touch != null and last_touch_team != team and ball.velocity.x * team.direction < 0
			var purpose: String
			if keeper:
				purpose = "SAVE" if incoming_shot else "IDLE"
			elif incoming_shot:
				purpose = "BLOCK_SHOT"
			elif ball.last_touch != null and last_touch_team != team:
				var defensive_third: bool = PassDecisionSystem.team_progress(team.direction, ball.position.x) <= 0.40
				purpose = "INTERCEPT_PASS" if defensive_third and (state.header_intercept_cooldown[team.side] as float) <= 0.0 else "IDLE"
			elif ball.intended == player and ball.last_touch != null and last_touch_team == team:
				var own_goal_x: float = field[2] as float if team.direction == 1 else field[0] as float
				var goal_distance_now: float = absf(own_goal_x - player.position.x)
				var attacking_zone: bool = PassDecisionSystem.team_progress(team.direction, player.position.x) >= 0.70
				var bicycle_setup: bool = ball.position.z >= 40 and (ball.position.x - player.position.x) * team.direction < 24 and SkillSystem.holds(player, "オーバーヘッドボレー")
				if goal_distance_now <= 315 and attacking_zone and bicycle_setup:
					purpose = "SKILL_OVERHEAD_VOLLEY"
				elif goal_distance_now <= 315 and attacking_zone and SkillSystem.holds(player, "エアリアルヘッド"):
					purpose = "SKILL_AERIAL_HEADER"
				else:
					purpose = "IDLE"
			else:
				purpose = "IDLE"
			if purpose == "IDLE":
				continue
			var shooting_purpose: bool = purpose in ["SKILL_AERIAL_HEADER", "SKILL_OVERHEAD_VOLLEY"]
			if not keeper and not PlayerBodySystem.can_use_intense_action(player, purpose in ["BLOCK_SHOT", "SKILL_AERIAL_HEADER", "SKILL_OVERHEAD_VOLLEY"]):
				continue
			var reading: float = aerial_reading_technique(state, player)
			var intelligence: float = PlayerBodySystem.effective_intelligence(player)
			var judgment: float = IntelligenceRules.blended_judgment(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["JumpJudgment"] as float)), intelligence, 0.74)
			var quality: float = (clampf(float(judgment), 0.0, 1.0) * 0.64 + clampf(float(reading), 0.0, 1.0) * 0.36)  # 展開: prediction_quality
			var distance: float = _distance(player.position.x, player.position.y, ball.position.x, ball.position.y)
			var time_to_ball: float = clampf(distance / ball_speed, 0.06, 0.78)
			var ascent_time: float = JumpRules.apex_time(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["JumpSpeed"] as float)))  # 展開: apex_time
			var anticipation: float = 0.16 + judgment * 0.19
			if time_to_ball > ascent_time + anticipation:
				continue
			var true_x: float = ball.position.x + ball.velocity.x * time_to_ball
			var true_y: float = ball.position.y + ball.velocity.y * time_to_ball
			var true_height: float = maxf(0.0, ball.position.z + ball.velocity.z * time_to_ball - 0.5 * gravity * time_to_ball * time_to_ball)
			var errors: Array = JumpRules.prediction_error_scales(quality, PlayerBodySystem.mistake_error_factor(player))
			var horizontal_error: float = errors[0] as float
			var vertical_error: float = errors[1] as float
			# 乱数は横・縦・高さの順に消費する（Pythonと同じ）。
			var predicted_x: float = true_x + (rng.call("gauss", 0.0, horizontal_error) as float)
			var predicted_y: float = true_y + (rng.call("gauss", 0.0, horizontal_error) as float)
			var predicted_height: float = true_height + (rng.call("gauss", 0.0, vertical_error) as float)
			if purpose != "SAVE":
				var goal_x: float = field[2] as float if team.direction == 1 else field[0] as float
				var goal_distance: float = absf(goal_x - predicted_x)
				var header_reading: float = IntelligenceRules.blended_judgment(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["HeadingJudgment"] as float)), intelligence, 0.70)
				var purpose_label: String = "SHOOT" if shooting_purpose else ("BLOCK" if purpose == "BLOCK_SHOT" else "INTERCEPT")
				var utility: float = IntelligenceRules.header_attempt_utility(purpose_label, distance, predicted_height, header_reading, intelligence, goal_distance, rng)
				var threshold: float = 0.60 if purpose in ["SKILL_AERIAL_HEADER", "SKILL_OVERHEAD_VOLLEY", "BLOCK_SHOT"] else 0.82
				if utility < threshold:
					continue
				if purpose == "SKILL_AERIAL_HEADER" and not SkillSystem.try_activate(state, player, "エアリアルヘッド", utility,
						(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["HeadingAccuracy"] as float)) + PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["HeadingPower"] as float))) * 0.5,
						rng, 0.85):
					continue
				if purpose == "SKILL_OVERHEAD_VOLLEY" and not SkillSystem.try_activate(state, player, "オーバーヘッドボレー", utility,
						(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["ShotAccuracy"] as float)) + PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["ShotPower"] as float))
						+ PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["ShootingTechnique"] as float))) / 3.0,
						rng, 0.92):
					continue
			var execution_accuracy: float = PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["JumpAccuracy"] as float))
			var execution_error: float = (1.0 - execution_accuracy) * (7.0 + distance * 0.10) * PlayerBodySystem.mistake_error_factor(player)
			predicted_x += rng.call("gauss", 0.0, execution_error) as float
			predicted_y += rng.call("gauss", 0.0, execution_error) as float
			var jump_range: float = 58 + judgment * 58 + reading * 28
			if player == ball.intended:
				jump_range += 18
			var predicted_distance: float = _distance(player.position.x, player.position.y, predicted_x, predicted_y)
			if predicted_distance > jump_range:
				continue
			var contact_height: float = 58.0 if keeper else 47.0
			var desired_apex: float = maxf(7.0, predicted_height - contact_height)
			var maximum_height: float = JumpRules.maximum_height(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["JumpHeight"] as float)))  # 展開: maximum_height
			if predicted_height > contact_height + maximum_height + 10:
				continue
			if not PlayerBodySystem.jump(player, desired_apex, rng):
				continue
			if not keeper:
				var diving_header: bool = predicted_distance > 31 + execution_accuracy * 10
				PlayerBodySystem.start_heading_motion(player, diving_header, predicted_x, predicted_y)
				player.body.heading_purpose = purpose
				state.header_attempts += 1
				var count_key: String = "SHOOT" if shooting_purpose else ("BLOCK" if purpose == "BLOCK_SHOT" else "INTERCEPT")
				state.header_attempt_counts[count_key] = (state.header_attempt_counts[count_key] as int) + 1
				if purpose == "INTERCEPT_PASS":
					state.header_intercept_cooldown[team.side] = 18.0
				state.header_claim_serial[team.side] = ball.flight_serial
			var action: String
			var technique: String
			if keeper:
				action = "SAVE"
				technique = "SAVE"
			else:
				action = purpose
				technique = "HEADER"
			PlayerBodySystem.spend_stamina(player, "SAVE" if keeper else "HEADER")
			PlayerBodySystem.issue_action(player, action, [predicted_x, predicted_y], 0.85, true)
			PlayerBodySystem.use_technique(player, technique, 0.85)
			break


# {
#   責務: [_distance: 二点間の距離を返します]
#   処理: [1: 差の二乗和の平方根]
#   引数: [ax: 点Aのx; ay: 点Aのy; bx: 点Bのx; by: 点Bのy]
#   戻り値: [float: 距離]
# }
static func _distance(ax: float, ay: float, bx: float, by: float) -> float:
	var dx: float = ax - bx
	var dy: float = ay - by
	return sqrt(dx * dx + dy * dy)


# {
#   責務: [header_ball: ヘディング（目的がシュート・オーバーヘッド・カット・ブロック）でボールを打ち出します]
#   処理: [1: 目的が空中の4種以外なら何もしない; 2: シュート系はGKの逆側を抽選して狙い、カット・ブロックは前方の広い範囲へ狙う; 3: 速度・方向誤差・縦速度を抽選しボールの状態を更新; 4: 選手のヘディング状態と行動・技を発行; 5: シュート系はシュート数・騙し度・通番・通知を更新; 6: 判断待ちを抽選]
#   引数: [state: 試合状態; player: ヘディングする選手; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [ボール・選手・チームのシュート数・通知・判断待ち・乱数（random・uniform・gauss）を更新します]
# }
static func header_ball(state: MatchState, player: PlayerState, rng: Object) -> void:
	var purpose: String = player.body.heading_purpose
	if not purpose in ["SKILL_AERIAL_HEADER", "SKILL_OVERHEAD_VOLLEY", "INTERCEPT_PASS", "BLOCK_SHOT"]:
		return
	var ball: BallState = state.ball
	var field: Array = _field()
	var ball_rules: Dictionary = MatchProtocol.values()["ball_rules"] as Dictionary
	var gravity: float = ball_rules["gravity"] as float
	var goal_height: float = ball_rules["goal_height"] as float
	var goal_half: float = ball_rules["goal_half_width"] as float
	var bicycle: bool = purpose == "SKILL_OVERHEAD_VOLLEY"
	var judgment: float = PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats[("ShootingTechnique" if bicycle else "HeadingJudgment")] as float))  # 展開: stat
	var intelligence: float = PlayerBodySystem.effective_intelligence(player)
	var decision: float = IntelligenceRules.blended_judgment(judgment, intelligence, 0.70)
	var accuracy: float = PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats[("ShotAccuracy" if bicycle else "HeadingAccuracy")] as float))
	var power: float = PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats[("ShotPower" if bicycle else "HeadingPower")] as float))  # 展開: stat
	var team: TeamState = PassDecisionSystem.team_of(state, player)
	# 構造化の記録（空中で頭が届いた＝空中戦に勝った）。
	MatchActionRecorder.record(state, &"aerial_duel", team, player, null, {"purpose": purpose})
	var goal_x: float = (field[2] as float) + 8 if team.direction == 1 else (field[0] as float) - 8
	var shooting: bool = purpose in ["SKILL_AERIAL_HEADER", "SKILL_OVERHEAD_VOLLEY"]
	var target_x: float
	var target_y: float
	var header_type: String
	var target_height: float
	if shooting:
		var keeper: PlayerState = ShotReleaseSystem.keeper_of(state.away if team == state.home else state.home)
		var open_side: float = -1.0 if keeper.position.y >= (field[4] as float) else 1.0
		if (rng.call("random") as float) > 0.48 + decision * 0.47:
			open_side *= -1.0
		target_x = goal_x
		target_y = (field[4] as float) + open_side * goal_half * (0.30 + decision * 0.42)
		header_type = "オーバーヘッドボレー" if bicycle else "シュート・ヘディング"
		target_height = goal_height * ((0.48 + decision * 0.22) if bicycle else (0.30 + decision * 0.28))
	else:
		var spread: float = 215 - decision * 150
		target_x = player.position.x + team.direction * (220 + power * 185)
		target_y = clampf((field[4] as float) + (rng.call("uniform", -spread, spread) as float), (field[1] as float) + 32, (field[3] as float) - 32)
		header_type = "ヘディングブロック" if purpose == "BLOCK_SHOT" else "ヘディングカット"
		target_height = 15.0
	var desired_distance: float = _distance(player.position.x, player.position.y, target_x, target_y)
	var speed: float = JumpRules.heading_ball_speed(power, judgment, desired_distance, rng)
	if bicycle:
		speed *= 1.18
	var base: Array = PlaneMath.safe_normalize([target_x - player.position.x, target_y - player.position.y])
	var perpendicular_x: float = -(base[1] as float)
	var perpendicular_y: float = base[0] as float
	var direction_error: float = rng.call("gauss", 0.0, JumpRules.heading_error_sigma(accuracy, desired_distance, PlayerBodySystem.mistake_error_factor(player))) as float
	var destination_x: float = target_x + perpendicular_x * direction_error
	var destination_y: float = target_y + perpendicular_y * direction_error
	var direction: Array = PlaneMath.safe_normalize([destination_x - player.position.x, destination_y - player.position.y])
	var direction_x: float = direction[0] as float
	var direction_y: float = direction[1] as float
	ball.owner = null
	ball.flight_serial += 1
	ball.last_touch = player
	ball.intended = null
	ball.catch_forbidden = false
	ball.last_keeper_response = ""
	ball.pickup_lock = 0.16
	ball.position.x = player.position.x + direction_x * 10
	ball.position.y = player.position.y + direction_y * 10
	ball.velocity.x = direction_x * speed
	ball.velocity.y = direction_y * speed
	var flight_time: float = maxf(0.18, desired_distance / maxf(120.0, speed))
	var ideal_vertical: float = (target_height - ball.position.z + 0.5 * gravity * flight_time * flight_time) / flight_time
	var vertical_error: float = rng.call("gauss", 0.0, (1.0 - accuracy) * 34 * PlayerBodySystem.mistake_error_factor(player)) as float
	ball.velocity.z = clampf(ideal_vertical + vertical_error, -105, 145)
	ball.curve_acceleration = 0.0
	ball.curve_vector.set_values(0, 0)
	ball.knuckle_amplitude = 0.0
	ball.flight_type = header_type
	ball.shot_deception = 0.0
	ball.eye_contact_bonus = 0.0
	player.body.last_header_type = header_type
	player.body.heading_purpose = "IDLE"
	if bicycle:
		PlayerBodySystem.start_heading_motion(player, true, destination_x, destination_y)
	elif player.body.heading_motion != "DIVING":
		PlayerBodySystem.start_heading_motion(player, false, destination_x, destination_y)
	PlayerBodySystem.issue_action(player, "SKILL_OVERHEAD_VOLLEY" if bicycle else "HEADER", [player.position.x, player.position.y], 0.48 if bicycle else 0.38, true)
	PlayerBodySystem.use_technique(player, "HEADER", 0.38)
	if shooting:
		team.shots += 1
		ball.shot_deception = clampf(decision * PlayerBodySystem.technique_success_factor(player) * 0.78, 0.0, 1.0)
		ball.shot_serial += 1
		state.events.append("%sの%s！" % [player.definition.name, "オーバーヘッドボレー" if bicycle else "エアリアルヘッド"], state.clock)
	state.decision_timer = rng.call("uniform", 0.32, 0.62) as float
