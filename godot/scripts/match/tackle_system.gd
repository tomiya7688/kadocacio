# {
#   責務: [TackleSystem: ボール保持者へのタックル・スライディングの判定と、スライディングで奪った直後のキックの選択を行います]
#   フィールド: [STANDING_TACKLE_REACHとSLIDE_TACKLE_REACH: 立ちとスライドの接触距離; SLIDE_START_MIN_DISTANCEとSLIDE_START_MAX_DISTANCE: スライドを始める距離の範囲; DRIBBLING_ACTIONS: ドリブル中とみなす行動名]
#   補足: [Pythonのmatch_engine.pyのtry_tackles・choose_slide_kick・choose_shot_skill・shoot・behavior_qualityと同じ式・順序・乱数消費です。ファウルはFoulSystem、GKの足元確保はKeeperContactSystemを使います]
# }
class_name TackleSystem
extends RefCounted
## Tackle and slide-kick resolution ported from Match.try_tackles / choose_slide_kick (#128).

const PLAYER_VISUAL_SCALE: float = 0.72
const STANDING_TACKLE_REACH: float = 17.0 * PLAYER_VISUAL_SCALE
const SLIDE_TACKLE_REACH: float = 23.0 * PLAYER_VISUAL_SCALE
const SLIDE_START_MIN_DISTANCE: float = 28.0 * PLAYER_VISUAL_SCALE
const SLIDE_START_MAX_DISTANCE: float = 72.0 * PLAYER_VISUAL_SCALE
const DRIBBLING_ACTIONS: Array[String] = ["DRIBBLE", "KEEP_BALL", "SKILL_SPIN_TURN", "SKILL_HEEL_REVERSE_TURN", "SKILL_PIVOT_KEEP",
	"SKILL_TIGHT_TOUCH", "SKILL_SPRINT_CARRY", "SKILL_ENERGY_KEEP", "SKILL_ILLUSION_STEP"]
const POWER_SLIDE: String = "パワースライド"
const CLOSE_LOCK: String = "密着封鎖"
const SLIDE_FINISH: String = "スライドフィニッシュ"
const ARC_CURVE: String = "アークカーブ"
const WOBBLE_BALL: String = "揺らぎ弾"
const CHANCE_SENSOR: String = "決定機センサー"


# {
#   責務: [behavior_quality: 行動傾向と専門能力を知性で混ぜた実行の質を返します]
#   処理: [1: 行動傾向の実効値を求め; 2: 専門能力があれば0.58と0.42で混ぜ; 3: 知性と0.66で合成する]
#   引数: [player: 選手; behavior_name: 傾向名（man_markingなど）; specialist_key: 専門能力のキー（空なら使わない）]
#   戻り値: [float: 実行の質]
# }
static func behavior_quality(player: PlayerState, behavior_name: String, specialist_key: String = "") -> float:
	var preference: float = PlayerBodySystem.effective_stat(player, PlayerBodySystem.behavior(player, behavior_name))
	if not specialist_key.is_empty():
		preference = preference * 0.58 + PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats[specialist_key] as float)) * 0.42  # 展開: stat
	return IntelligenceRules.blended_judgment(preference, PlayerBodySystem.effective_intelligence(player), 0.66)


# {
#   責務: [_sorted_by_distance: 相手選手を保持者に近い順に安定して並べます]
#   処理: [1: 距離の二乗を求め; 2: 同値は元の順を保つ挿入ソートで並べる]
#   引数: [players: 相手選手; owner: 保持者]
#   戻り値: [Array[PlayerState]: 近い順の選手]
# }
static func _sorted_by_distance(players: Array[PlayerState], owner: PlayerState) -> Array[PlayerState]:
	var result: Array[PlayerState] = []
	var keys: Array[float] = []
	for player: PlayerState in players:
		var dx: float = player.position.x - owner.position.x
		var dy: float = player.position.y - owner.position.y
		var key: float = dx * dx + dy * dy
		var slot: int = result.size()
		while slot > 0 and keys[slot - 1] > key:
			slot -= 1
		result.insert(slot, player)
		keys.insert(slot, key)
	return result


# {
#   責務: [try_tackles: 保持者の近くの相手が、スライディングの開始・ファウル・奪取を順に試します]
#   処理: [1: GK保持なら何もしない; 2: 相手を近い順に並べ; 3: GKは足元確保を試し; 4: 保持者の保持力を求め; 5: 最寄りの相手はスライドを始め; 6: 接触距離内ならパワースライド・ファウル・立ちタックル・密着封鎖・片道封鎖を反映し奪取を抽選; 7: 奪取ならスライドのキックを選ぶ]
#   引数: [state: 試合状態; dt: 経過秒; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [選手・ボール・保持・集計・反則・通知・乱数を更新します。ファウルが出たら以降の相手は処理しません]
# }
static func try_tackles(state: MatchState, dt: float, rng: ObservedMatchRandom) -> void:
	var owner: PlayerState = state.ball.owner
	if owner == null or PassDecisionSystem.is_keeper(owner):
		return
	var opponents: Array[PlayerState] = _sorted_by_distance(PassDecisionSystem.opponents_of(state, owner), owner)
	var owner_body: PlayerBodyState = owner.body
	var defender_index: int = -1
	for defender: PlayerState in opponents:
		defender_index += 1
		var body: PlayerBodyState = defender.body
		if body.fallen_timer > 0.0 or defender.sent_off:
			continue
		if PassDecisionSystem.is_keeper(defender):
			KeeperContactSystem.try_keeper_claim_from_dribbler(state, defender, owner, dt, rng)
			if state.ball.owner != owner:
				return
			continue
		var distance: float = sqrt((defender.position.x - owner.position.x) * (defender.position.x - owner.position.x) + (defender.position.y - owner.position.y) * (defender.position.y - owner.position.y))  # PlaneMath.distance の展開
		var ball_control: float
		var vulnerable_bonus: float
		if owner_body.action_command == "TRAP" or owner_body.technique_command == "TRAP":
			ball_control = PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["TrapTechnique"] as float))
			vulnerable_bonus = 1.18
		else:
			var dribble_control: float = PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["DribbleTechnique"] as float))
			var body_control: float = PhysicalRules.dribble_protection(
				PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["DribblePhysical"] as float)),
				PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["PhysicalPlayQuality"] as float)))
			ball_control = dribble_control * 0.68 + body_control * 0.32
			vulnerable_bonus = 1.0
			if owner_body.roulette_timer > 0.0:
				ball_control = clampf(ball_control + 0.16 + owner_body.roulette_success * 0.34, 0.0, 1.35)
				vulnerable_bonus = 0.72
			if owner_body.cruyff_timer > 0.0:
				ball_control = clampf(ball_control + 0.30, 0.0, 1.35)
				vulnerable_bonus *= 0.76
			if owner_body.post_play_timer > 0.0:
				ball_control = clampf(ball_control + PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["DribblePhysical"] as float)) * 0.26, 0.0, 1.35)
				vulnerable_bonus *= 0.84
			if owner_body.razor_dribble_timer > 0.0:
				ball_control = clampf(ball_control + 0.38, 0.0, 1.35)
				vulnerable_bonus *= 0.70
			if owner_body.tricky_feint_timer > 0.0:
				ball_control = clampf(ball_control + 0.32, 0.0, 1.35)
				vulnerable_bonus *= 0.73
			if owner_body.high_speed_dribble_timer > 0.0:
				ball_control = clampf(ball_control + 0.10, 0.0, 1.35)
		# 展開: slide_active
		if not (defender.body.slide_timer > 0.0) and defender_index == 0 \
				and SLIDE_START_MIN_DISTANCE < distance and distance < SLIDE_START_MAX_DISTANCE \
				and PlayerBodySystem.can_use_intense_action(defender):
			var closing_speed: float = sqrt((defender.velocity.x - owner.velocity.x) * (defender.velocity.x - owner.velocity.x) + (defender.velocity.y - owner.velocity.y) * (defender.velocity.y - owner.velocity.y))  # PlaneMath.length の展開
			var steal_start: float = PlayerBodySystem.effective_stat(defender, (defender.definition.normalized_stats["StealTechnique"] as float))
			var intelligence: float = PlayerBodySystem.effective_intelligence(defender)
			var attacking_progress: float = clampf(PassDecisionSystem.team_progress(owner.direction, owner.position.x), 0.0, 1.0)
			var goal_danger: float = clampf((attacking_progress - 0.58) / 0.32, 0.0, 1.0)
			var utility: float = IntelligenceRules.slide_tackle_utility(distance, closing_speed, steal_start, ball_control,
				PlayerBodySystem.effective_stat(defender, (defender.definition.normalized_stats["SafePlay"] as float)), intelligence, goal_danger, rng)
			if (rng.call("random") as float) < IntelligenceRules.slide_start_probability(utility, dt) \
					and PlayerBodySystem.start_slide(defender, owner.position.x, owner.position.y):
				PlayerBodySystem.spend_stamina(defender, "SLIDE_TACKLE")
				PlayerBodySystem.issue_action(defender, "SLIDE_TACKLE", PlaneMath.point_of(owner.position), body.slide_duration, true)
				PlayerBodySystem.use_technique(defender, "SLIDE_TACKLE", body.slide_duration)
				state.slide_attempts += 1
		var use_slide: bool = (defender.body.slide_timer > 0.0)  # 展開: slide_active
		var contact_range: float = SLIDE_TACKLE_REACH if use_slide else STANDING_TACKLE_REACH
		if distance >= contact_range:
			continue
		var killer_slide: bool = false
		if use_slide and body.skill_command == "IDLE":
			var killer_execution: float = IntelligenceRules.blended_judgment(
				PlayerBodySystem.effective_stat(defender, (defender.definition.normalized_stats["StealTechnique"] as float)) * 0.55
				+ PlayerBodySystem.effective_stat(defender, (defender.definition.normalized_stats["PhysicalPlayQuality"] as float)) * 0.45,
				PlayerBodySystem.effective_intelligence(defender), 0.70)
			killer_slide = SkillSystem.try_activate(state, defender, POWER_SLIDE,
				0.40 + clampf((SLIDE_TACKLE_REACH - distance) / maxf(1.0, SLIDE_TACKLE_REACH), 0.0, 0.34), killer_execution, rng, 0.76)
			if killer_slide:
				owner_body.fallen_timer = maxf(owner_body.fallen_timer, 0.78)
				var spill: Array = PlaneMath.safe_normalize(PlaneMath.sub(PlaneMath.point_of(owner.position), PlaneMath.point_of(defender.position)))
				BallPossessionSystem.release_knockback(state, owner, spill[0] as float, spill[1] as float, PassDecisionSystem.team_of(state, defender))
		var tackle_command: String = "SLIDE_TACKLE" if use_slide else "TACKLE"
		if use_slide and not body.slide_foul_checked:
			body.slide_foul_checked = true
			var foul_closing: float = sqrt((defender.velocity.x - owner.velocity.x) * (defender.velocity.x - owner.velocity.x) + (defender.velocity.y - owner.velocity.y) * (defender.velocity.y - owner.velocity.y))  # PlaneMath.length の展開
			var dangerousness: float = clampf(0.55 + foul_closing / 440.0 + (0.16 if (owner.body.z > 0.5) else 0.0), 0.48, 1.30)  # 展開: airborne
			var foul_probability: float = PhysicalRules.foul_chance(
				PlayerBodySystem.effective_stat(defender, (defender.definition.normalized_stats["SafePlay"] as float)), dangerousness,
				PlayerBodySystem.effective_stat(defender, (defender.definition.normalized_stats["PhysicalPlayQuality"] as float)))
			if (rng.call("random") as float) < foul_probability:
				FoulSystem.call_foul(state, defender, owner, dangerousness, rng)
				return
		if not use_slide:
			if body.technique_command != tackle_command:
				PlayerBodySystem.spend_stamina(defender, tackle_command)
			PlayerBodySystem.issue_action(defender, tackle_command, PlaneMath.point_of(owner.position), -1.0, true)
			PlayerBodySystem.use_technique(defender, tackle_command)
			PlayerBodySystem.set_movement(defender, "WALK")
		var press: float = PassDecisionSystem.team_of(state, defender).tactical_settings(defender)["press"] as float
		var tackle_factor: float = 1.0 if use_slide else 0.58
		var steal: float = PlayerBodySystem.effective_stat(defender, (defender.definition.normalized_stats["StealTechnique"] as float))
		var owner_is_dribbling: bool = owner_body.action_command in DRIBBLING_ACTIONS
		if not use_slide and owner_is_dribbling and distance < 21.0 and body.skill_command == "IDLE":
			var marking_execution: float = IntelligenceRules.blended_judgment(steal, PlayerBodySystem.effective_intelligence(defender), 0.68)
			SkillSystem.try_activate(state, defender, CLOSE_LOCK, 0.44 + clampf((21.0 - distance) / 21.0, 0.0, 1.0) * 0.46, marking_execution, rng, 1.15)
		if owner_is_dribbling and body.skill_command == "SKILL_CLOSE_LOCK":
			var marking_quality: float = IntelligenceRules.blended_judgment(steal, PlayerBodySystem.effective_intelligence(defender), 0.68)
			steal = clampf(steal + 0.12 + marking_quality * 0.20, 0.0, 1.30)
			tackle_factor += 0.10 + marking_quality * 0.12
		if owner_is_dribbling and body.one_side_cut_timer > 0.0:
			var cut_quality: float = behavior_quality(defender, "man_marking", "StealTechnique")
			steal = clampf(steal + 0.10 + cut_quality * 0.16, 0.0, 1.30)
			tackle_factor += 0.08 + cut_quality * 0.10
		if killer_slide:
			tackle_factor += 0.28
		if body.demon_press_timer > 0.0:
			steal = clampf(steal + 0.18, 0.0, 1.30)
			tackle_factor += 0.22
		var steal_force: float = 0.25 + pow(steal, 1.25) * 1.25
		var control_force: float = 0.25 + pow(ball_control, 1.25) * 1.25
		var technique_contest: float = clampf(steal_force / control_force, 0.28, 2.40)
		var mistake_contest: float = PlayerBodySystem.technique_success_factor(defender) / maxf(0.48, PlayerBodySystem.technique_success_factor(owner))
		var contact_rate: float = 4.8 if use_slide else 1.15
		var chance: float = dt * contact_rate * press * defender.skill / maxf(0.35, owner.skill)
		chance *= PlayerBodySystem.fatigue_factor(defender) * technique_contest * mistake_contest * vulnerable_bonus
		chance *= tackle_factor
		if (rng.call("random") as float) < chance:
			BallPossessionSystem.change_owner(state, defender, rng)
			# 構造化の記録（奪った側が主体、奪われた側を副次の選手にします）。
			MatchActionRecorder.record(state, &"tackle", PassDecisionSystem.team_of(state, defender), defender, owner, {"slide": use_slide})
			state.events.append("%sがスライディングで奪取" % defender.definition.name if use_slide else "%sがボール奪取" % defender.definition.name, state.clock)
			if use_slide:
				choose_slide_kick(state, defender, rng)
			return
		if killer_slide:
			return


# {
#   責務: [choose_slide_kick: スライディングで奪った直後に、スライドフィニッシュ・パス・何もしないのいずれかを選びます]
#   処理: [1: 滑っていない・使用済み・予約あり・非保持なら何もしない; 2: ゴール距離と射程からスライドフィニッシュを試し; 3: 成功ならシュート; 4: 失敗なら受け手を選び、緊急時だけ抽選でパスする]
#   引数: [state: 試合状態; player: 奪った選手; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [スライド使用済みフラグ・スキル・予約キック・直近のスライドキック・通知・乱数を更新します]
# }
static func choose_slide_kick(state: MatchState, player: PlayerState, rng: Object) -> void:
	var body: PlayerBodyState = player.body
	if not (player.body.slide_timer > 0.0) or body.slide_kick_used or not state.pending_kick.is_empty() or state.ball.owner != player:  # 展開: slide_active
		return
	body.slide_kick_used = true
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var left: float = field[0] as float
	var right: float = left + (field[2] as float)
	var goal_x: float = right if player.direction == 1 else left
	var distance_to_goal: float = absf(goal_x - player.position.x)
	var shooting: float = PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["ShootingTechnique"] as float))
	var intelligence: float = PlayerBodySystem.effective_intelligence(player)
	var shooting_decision: float = IntelligenceRules.blended_judgment(shooting, intelligence, 0.70)
	var shot_limit: float = 150.0 + shooting_decision * 112.0 \
		+ KickOutcomeRules.kick_power_output(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["ShotPower"] as float))) * shooting_decision * 52.0  # 展開: kick_power_output
	var shot_situation: float = clampf(1.0 - distance_to_goal / maxf(1.0, shot_limit), 0.0, 1.0)
	var sliding_shot: bool = distance_to_goal <= shot_limit \
		and SkillSystem.try_activate(state, player, SLIDE_FINISH, 0.42 + shot_situation * 0.58,
			(shooting + PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["ShotAccuracy"] as float))) * 0.5, rng, 0.62)
	if sliding_shot:
		if shoot(state, player, rng):
			body.last_slide_kick = "スライドフィニッシュ"
			state.events.append("%sがスライドフィニッシュ！" % player.definition.name, state.clock)
		return
	var team: TeamState = PassDecisionSystem.team_of(state, player)
	var chosen: Dictionary = PassDecisionSystem.choose_pass_target(state, player, team.tactical_settings(player)["pass_forward"] as float, rng)
	var target: PlayerState = chosen["target"] as PlayerState
	var passing_decision: float = IntelligenceRules.blended_judgment(
		PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["PassingTechnique"] as float)), intelligence, 0.70)
	var nearest: float = INF
	for opponent: PlayerState in (state.away if team == state.home else state.home).players:
		nearest = minf(nearest, sqrt((opponent.position.x - player.position.x) * (opponent.position.x - player.position.x) + (opponent.position.y - player.position.y) * (opponent.position.y - player.position.y)))  # PlaneMath.distance の展開
	var emergency_release: bool = nearest < 27.0
	if target != null and emergency_release and (rng.call("random") as float) < 0.06 + passing_decision * 0.12:
		if PassDecisionSystem.pass_ball(state, player, target, rng):
			body.last_slide_kick = "スライディングパス"
			state.events.append("%sがスライディングからパス" % player.definition.name, state.clock)


# {
#   責務: [choose_shot_skill: シュート前に、通常シュートとシュート系スキルから効用で一つ選び、スキルなら発動を試みます]
#   処理: [1: スキル実行中なら何もしない; 2: 通常と所持スキルの効用を作り; 3: 乱数付きで選び; 4: スキルが選ばれたら発動を試みる]
#   引数: [state: 試合状態; owner: 蹴る選手; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [スキル状態・スタミナ・集計・乱数を更新します]
# }
static func choose_shot_skill(state: MatchState, owner: PlayerState, rng: Object) -> void:
	if owner.body.skill_command != "IDLE":
		return
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var left: float = field[0] as float
	var right: float = left + (field[2] as float)
	var center_y: float = (field[1] as float) + floorf((field[3] as float) / 2.0)
	var goal_x: float = right if owner.direction == 1 else left
	var distance: float = absf(goal_x - owner.position.x)
	var intelligence: float = PlayerBodySystem.effective_intelligence(owner)
	var shooting: float = PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["ShootingTechnique"] as float))
	var accuracy: float = PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["ShotAccuracy"] as float))
	var options: Dictionary = {"SHOOT": 0.48}
	if SkillSystem.holds(owner, ARC_CURVE):
		var angle: float = clampf(absf(owner.position.y - center_y) / 250.0, 0.0, 1.0)
		options["SKILL_ARC_CURVE"] = 0.36 + angle * 0.30 + shooting * 0.18
	if SkillSystem.holds(owner, WOBBLE_BALL):
		var long_range: float = clampf((distance - 150.0) / 260.0, 0.0, 1.0)
		options["SKILL_WOBBLE_BALL"] = 0.34 + long_range * 0.34 + shooting * 0.16
	if SkillSystem.holds(owner, CHANCE_SENSOR):
		var good_range: float = clampf(1.0 - distance / 360.0, 0.0, 1.0)
		options["SKILL_CHANCE_SENSOR"] = 0.38 + good_range * 0.30 + intelligence * 0.15
	var selected: String = IntelligenceRules.choose_utility_action(options, intelligence, rng)
	var skill_by_command: Dictionary = {"SKILL_ARC_CURVE": ARC_CURVE, "SKILL_WOBBLE_BALL": WOBBLE_BALL, "SKILL_CHANCE_SENSOR": CHANCE_SENSOR}
	if skill_by_command.has(selected):
		SkillSystem.try_activate(state, owner, skill_by_command[selected] as String, options[selected] as float, (shooting + accuracy) * 0.5, rng,
			PlayerBodySystem.kick_contact_time(owner) + 0.42)


# {
#   責務: [shoot: シュート系スキルを選んでから、ゴール中央へのシュートを予約します]
#   処理: [1: choose_shot_skillを実行; 2: ゴール外側8の中央を狙う予約キックを開始]
#   引数: [state: 試合状態; owner: 蹴る選手; rng: 試合専用乱数]
#   戻り値: [bool: 予約できたらtrue]
#   副作用: [スキル・予約キック・選手の行動・スタミナ・乱数を更新します]
# }
static func shoot(state: MatchState, owner: PlayerState, rng: Object) -> bool:
	choose_shot_skill(state, owner, rng)
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var left: float = field[0] as float
	var right: float = left + (field[2] as float)
	var center_y: float = (field[1] as float) + floorf((field[3] as float) / 2.0)
	var goal_x: float = right + 8.0 if owner.direction == 1 else left - 8.0
	return PendingKickSystem.begin(state, owner, "SHOOT", null, [goal_x, center_y])
