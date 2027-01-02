# {
#   責務: [ShotReleaseSystem: 接触時点に達したシュートの結果・狙い・速度・高さ・曲がりを決めてボールを放ちます]
#   補足: [Pythonの_release_shotと同じ式と乱数消費順です。スキル（アークカーブ等）と背後の狩人の分岐を含みます。自信度の更新は#130で移します]
# }
class_name ShotReleaseSystem
extends RefCounted
## Shot release ported from Match._release_shot including skill branches (#127/#132).


# スキルごとのシュート種類と高さ・ふくらみの係数（種類名, 高さ基準, 高さの能力係数, ふくらみ基準, ふくらみの能力係数）。
const SHOT_SKILLS: Dictionary = {
	"SKILL_ARC_CURVE": ["アークカーブ", 0.43, 0.18, 18.0, 20.0],
	"SKILL_WOBBLE_BALL": ["揺らぎ弾", 0.40, 0.18, 9.0, 14.0],
	"SKILL_MAGIC_PLACE_KICK": ["魔術師のプレースキック", 0.46, 0.18, 20.0, 24.0],
	"SKILL_SLIDE_FINISH": ["スライドフィニッシュ", 0.30, 0.18, 0.0, 7.0],
	"SKILL_CHANCE_SENSOR": ["嗅覚シュート", 0.34, 0.19, 0.0, 9.0],
	"SKILL_CARRY_SHOT": ["キャリーショット", 0.31, 0.18, 5.0, 8.0],
	"SKILL_HALFWAY_CANNON": ["ハーフウェイ砲", 0.52, 0.15, 24.0, 28.0],
	"SKILL_CANNON_MIDDLE": ["キャノンミドル", 0.40, 0.16, 12.0, 16.0],
	"SKILL_LAST_CHANCE_CANNON": ["ラストチャンス砲", 0.48, 0.16, 20.0, 24.0],
	"SKILL_DIRECT_VOLLEY": ["ダイレクトボレー", 0.42, 0.17, 16.0, 20.0],
	"SKILL_SET_AND_SHOOT": ["セット＆シュート", 0.38, 0.17, 9.0, 14.0]}
const DECEPTIVE_SKILLS: Array[String] = ["SKILL_CHANCE_SENSOR", "SKILL_WOBBLE_BALL", "SKILL_ARC_CURVE", "SKILL_MAGIC_PLACE_KICK", "SKILL_CARRY_SHOT",
	"SKILL_HALFWAY_CANNON", "SKILL_CANNON_MIDDLE", "SKILL_LAST_CHANCE_CANNON", "SKILL_DIRECT_VOLLEY", "SKILL_SET_AND_SHOOT"]


# {
#   責務: [keeper_of: チームのゴールキーパーを返します]
#   処理: [1: 名簿順で最初のGKを選ぶ]
#   引数: [team: チーム]
#   戻り値: [PlayerState: GK。いなければnull]
# }
static func keeper_of(team: TeamState) -> PlayerState:
	for player: PlayerState in team.players:
		if (player.definition.slot as Array)[0] == "GK":
			return player
	return null


# {
#   責務: [release: シュートを放ちます]
#   処理: [1: 守備側GKの位置から空いている側を決め; 2: 読みの当否を抽選し狙いの隅を決め; 3: 結果を抽選して狙い・高さを決め; 4: 速度・種類・高さ・曲がりを抽選して設定; 5: 騙し度と集計を更新し、自信を0.008上げて通知する]
#   引数: [state: 試合状態; owner: 蹴る選手; set_piece_skill: セットプレー技術; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [ボール・シュート結果の集計・チームのシュート数・選手の直近シュート種類・自信・通知・乱数を更新します]
# }
static func release(state: MatchState, owner: PlayerState, set_piece_skill: float, rng: Object) -> void:
	var rules: Dictionary = MatchProtocol.values()
	var field: Array = (rules["kernel"] as Dictionary)["field"] as Array
	var ball_rules: Dictionary = rules["ball_rules"] as Dictionary
	var gravity: float = ball_rules["gravity"] as float
	var goal_height: float = ball_rules["goal_height"] as float
	var goal_half: float = ball_rules["goal_half_width"] as float
	var left: float = field[0] as float
	var right: float = left + (field[2] as float)
	var center_y: float = (field[1] as float) + floorf((field[3] as float) / 2.0)
	var home_owner: bool = owner.identity.begins_with("HOME:")
	var team: TeamState = state.home if home_owner else state.away
	var defending: TeamState = state.away if home_owner else state.home
	var ball: BallState = state.ball
	var goal_x: float = right + 8.0 if team.direction == 1 else left - 8.0
	var distance_to_goal: float = absf(goal_x - owner.position.x)
	var shot_accuracy: float = PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["ShotAccuracy"] as float))
	var shot_power: float = PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["ShotPower"] as float))
	var kick_output: float = (0.06 + pow(clampf(float(shot_power), 0.0, 1.0), 1.35) * 0.88)
	var shooting: float = maxf(PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["ShootingTechnique"] as float)), set_piece_skill)  # 展開: kick_power_output
	var intelligence: float = PlayerBodySystem.effective_intelligence(owner)
	var error_factor: float = PlayerBodySystem.mistake_error_factor(owner)
	var keeper: PlayerState = keeper_of(defending)
	var active: String = owner.body.skill_command
	# GKがいない編成でも落ちないよう、中央を守る前提で空いている側を決めます。
	var keeper_y: float = keeper.position.y if keeper != null else center_y
	var open_side: float = -1.0 if keeper_y >= center_y else 1.0
	var read_skill: float = clampf(shooting * 0.68 + intelligence * 0.32, 0.0, 1.0)
	var correct_read_chance: float = 0.50 + shooting * 0.45
	if active == "SKILL_CHANCE_SENSOR":
		correct_read_chance = 0.68 + read_skill * 0.29
	if (rng.call("random") as float) > correct_read_chance:
		open_side *= -1.0
	var planned_y: float = center_y + open_side * goal_half * (0.30 + read_skill * 0.40)
	var accuracy: float = (42.0 + distance_to_goal * 0.17) * (1.18 - shot_accuracy * 0.92) * error_factor
	var outcome: String = KickOutcomeRules.choose_shot_outcome(owner, shot_accuracy, shooting, distance_to_goal, rng)
	var target_y: float
	if outcome == KickOutcomeRules.SHOT_WIDE:
		var miss_side: float = open_side if (rng.call("random") as float) < 0.64 else -open_side
		target_y = center_y + miss_side * (goal_half + (rng.call("uniform", 14.0, 34.0 + accuracy * 0.28) as float))
	elif outcome == KickOutcomeRules.SHOT_POST:
		var post_side: float = open_side if (rng.call("random") as float) < 0.72 else -open_side
		target_y = center_y + post_side * goal_half
	elif outcome == KickOutcomeRules.SHOT_KEEPER_FRIENDLY:
		target_y = clampf(keeper_y + (rng.call("gauss", 0.0, 5.0 + accuracy * 0.06) as float), center_y - goal_half + 13.0, center_y + goal_half - 13.0)
	else:
		target_y = clampf(planned_y + (rng.call("gauss", 0.0, accuracy * (0.18 if outcome == KickOutcomeRules.SHOT_OVER else 0.28)) as float), center_y - goal_half + 10.0, center_y + goal_half - 10.0)
	var owner_point: Array = PlaneMath.point_of(owner.position)
	var direct_corner: bool = active == "SKILL_ARC_CURVE" and owner.body.action_command == "CORNER_KICK"
	var aim_x: float = goal_x - team.direction * 120.0 if direct_corner else goal_x
	var direction: Array = PlaneMath.safe_normalize(PlaneMath.sub([aim_x, target_y], owner_point))
	ball.owner = null
	ball.flight_serial += 1
	ball.last_touch = owner
	ball.intended = null
	ball.eye_contact_bonus = 0.0
	ball.shot_outcome = outcome
	ball.shot_miss_announced = false
	ball.pickup_lock = 0.22
	ball.position.set_values(owner.position.x + (direction[0] as float) * 13.0, owner.position.y + (direction[1] as float) * 13.0, ball.position.z)
	var ideal_power: float = clampf(0.54 + distance_to_goal / 520.0, 0.54, 1.0)
	var judged_power: float = ideal_power * shooting + (rng.call("uniform", 0.48, 1.0) as float) * (1.0 - shooting)
	var shot_speed: float = clampf(300.0 + kick_output * (135.0 + judged_power * 82.0) + (rng.call("uniform", -10.0, 10.0) as float), 310.0, 545.0)
	if active == "SKILL_HALFWAY_CANNON":
		shot_speed = clampf(shot_speed * (1.10 + kick_output * 0.09), 365.0, 620.0)
	elif active == "SKILL_CANNON_MIDDLE":
		shot_speed = clampf(shot_speed * (1.14 + kick_output * 0.11), 385.0, 645.0)
	elif active == "SKILL_LAST_CHANCE_CANNON":
		shot_speed = clampf(shot_speed * (1.07 + kick_output * 0.07), 350.0, 600.0)
	ball.velocity.set_values((direction[0] as float) * shot_speed * 0.93, (direction[1] as float) * shot_speed * 0.93, ball.velocity.z)
	ball.position.set_values(ball.position.x, ball.position.y, 6.0)
	ball.curve_vector.set_values(0, 0)
	ball.knuckle_amplitude = 0.0
	ball.knuckle_phase = 0.0
	var choice: float = rng.call("random") as float
	var lob_chance: float = shooting * (0.18 if distance_to_goal < 235.0 else 0.08)
	var curve_chance: float = shooting * 0.36
	var shot_type: String
	var target_height: float
	var arc_bonus: float
	var skilled: Array = SHOT_SKILLS.get(active, []) as Array
	if not skilled.is_empty():
		shot_type = skilled[0] as String
		target_height = goal_height * ((skilled[1] as float) + shooting * (skilled[2] as float))
		arc_bonus = (skilled[3] as float) + shooting * (skilled[4] as float)
	elif owner.body.shadow_striker_timer > 0.0:
		shot_type = "背後の狩人シュート"
		target_height = goal_height * (0.33 + shooting * 0.18)
		arc_bonus = 6.0 + shooting * 9.0
	elif choice < lob_chance:
		shot_type = "シュート・ループ"
		target_height = goal_height * 0.72
		arc_bonus = 82.0 + shooting * 54.0
	elif choice < lob_chance + curve_chance:
		shot_type = "シュート・カーブ"
		target_height = goal_height * (0.42 + shooting * 0.18)
		arc_bonus = 13.0 + shooting * 16.0
	elif shooting > 0.58 and shot_power > 0.58 and distance_to_goal > 205.0:
		shot_type = "シュート・ロング"
		target_height = goal_height * (0.48 + shooting * 0.16)
		arc_bonus = 8.0 + shooting * 13.0
	else:
		shot_type = "シュート・通常"
		target_height = goal_height * (0.34 + shooting * 0.19)
		arc_bonus = shooting * 9.0
	if outcome == KickOutcomeRules.SHOT_OVER:
		target_height = goal_height + (rng.call("uniform", 14.0, 40.0 + (1.0 - shot_accuracy) * 24.0) as float)
	elif outcome == KickOutcomeRules.SHOT_POST:
		target_height = goal_height * (rng.call("uniform", 0.24, 0.68) as float)
	elif outcome == KickOutcomeRules.SHOT_KEEPER_FRIENDLY:
		target_height = goal_height * (rng.call("uniform", 0.25, 0.43) as float)
	elif outcome == KickOutcomeRules.SHOT_WIDE:
		target_height = goal_height * (rng.call("uniform", 0.28, 0.62) as float)
	var flight_time: float = maxf(0.16, distance_to_goal / maxf(80.0, absf(ball.velocity.x)))
	var ideal_height: float = ((target_height + arc_bonus * 0.08) - ball.position.z + 0.5 * gravity * flight_time * flight_time) / flight_time
	var height_error: float = (1.0 - shot_accuracy) * 12.0 * error_factor
	if outcome == KickOutcomeRules.SHOT_POST or outcome == KickOutcomeRules.SHOT_OVER:
		height_error *= 0.22
	ball.velocity.set_values(ball.velocity.x, ball.velocity.y, clampf(ideal_height + (rng.call("gauss", 0.0, height_error) as float), 22.0, 320.0))
	ball.curve_acceleration = 0.0
	if shot_type == "シュート・カーブ":
		var curve_error: float = rng.call("gauss", 0.0, (1.0 - shot_accuracy) * 22.0 * error_factor) as float
		ball.curve_acceleration = open_side * clampf(24.0 + shooting * 58.0 + curve_error, 10.0, 90.0)
	elif shot_type == "アークカーブ" or shot_type == "魔術師のプレースキック":
		var arc_error: float = rng.call("gauss", 0.0, (1.0 - shot_accuracy) * 28.0 * error_factor) as float
		var perpendicular: Array = [-(direction[1] as float), direction[0] as float]
		var strength: float = clampf(48.0 + shooting * 88.0 + arc_error, 28.0, 145.0)
		var curve: Array = PlaneMath.scale(perpendicular, open_side * strength)
		if direct_corner:
			curve = [(curve[0] as float) + team.direction * (390.0 + shooting * 170.0), curve[1]]
		ball.curve_vector.set_values(curve[0] as float, curve[1] as float)
	elif shot_type == "揺らぎ弾":
		ball.knuckle_amplitude = 42.0 + shooting * 68.0
	owner.body.last_shot_type = shot_type
	ball.flight_type = shot_type
	var deception_bonus: float = 0.16 if active in DECEPTIVE_SKILLS else 0.0
	if owner.body.shadow_striker_timer > 0.0:
		deception_bonus += 0.12
		owner.body.shadow_striker_timer = 0.0
	ball.shot_deception = clampf(shooting * PlayerBodySystem.technique_success_factor(owner) + deception_bonus * read_skill, 0.0, 1.0)
	if outcome == KickOutcomeRules.SHOT_KEEPER_FRIENDLY:
		ball.shot_deception *= 0.32
	ball.catch_forbidden = active == "SKILL_CANNON_MIDDLE"
	ball.last_keeper_response = ""
	ball.shot_serial += 1
	state.shot_outcome_counts[outcome] = (state.shot_outcome_counts[outcome] as int) + 1
	# 構造化の記録（既存の判定の結果を書くだけで、試合の結果は変えません）。
	MatchActionRecorder.end_play(state)
	MatchActionRecorder.record(state, &"shot", team, owner, null, {"outcome": outcome, "shot_type": shot_type})
	if outcome == KickOutcomeRules.SHOT_ON_TARGET:
		MatchActionRecorder.record(state, &"shot_on_target", team, owner, null, {"outcome": outcome})
	team.shots += 1
	# Pythonの_release_shotと同じく、シュートを放った選手の自信を少し上げます。
	PlayerBodySystem.adjust_confidence(owner, 0.008)
	state.events.append("%sの%s！" % [owner.definition.name, shot_type], state.clock)
