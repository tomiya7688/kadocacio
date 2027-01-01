# {
#   責務: [PlayerState: 保存用の選手定義から独立した一人の試合内状態を所有します]
#   フィールド: [confidence: 試合中の自信; definition: 試合用定義; identity: 所属側と番号から作る試合内ID; direction: 攻撃方向; positionとvelocityとtarget: 現在の座標・速度・目標; staminaとstamina_max: 現在残量と最大容量; command: 現在の行動; sent_off: 退場状態; personal_tactic_timerとskillとroam_timer: 判断タイマーと個人倍率; personal_tacticとtactical_loyaltyとzone_awarenessとposition_awarenessとzone_rankとroam: 陣形の基準位置に使う個人戦術・忠実さ・ゾーン認識・位置認識・ゾーン内の相対位置・徘徊のずれ; contact_jump_accuracy: 接触候補で使う現在の実効精度; body: 垂直・転倒・弾き飛ばし等の身体状態。疲労の更新はPlayerBodySystemが担当します]
# }
class_name PlayerState
extends RefCounted
## Runtime player values, separate from saved definitions and rendering Nodes.

var definition: PlayerDefinition
var identity: String
var direction: int
var position: SimulationCoordinate = SimulationCoordinate.new()
var velocity: SimulationCoordinate = SimulationCoordinate.new()
var target: SimulationCoordinate = SimulationCoordinate.new()
var stamina: float
var stamina_max: float
var command: String = "HOLD_POSITION"
var sent_off: bool = false
# イエローカードの枚数（Pythonのyellow_cardsと同じ初期値0）。2枚目でRED扱いになります。
var yellow_cards: int = 0
var personal_tactic_timer: float
var skill: float
var roam_timer: float
# 陣形の基準位置（shape_position）が使う値。初期値はPythonのPlayer初期化と同じです。
var personal_tactic: String = "BALANCE"
var tactical_loyalty: float = 0.5
var zone_awareness: float = 0.5
var position_awareness: float = 0.5
var zone_rank: float = 0.0
var roam: SimulationCoordinate = SimulationCoordinate.new()
# 戦術係数の選手別キャッシュ（Pythonの_tactical_cache_*と同じ。nullはPythonのNone）。
var _tactical_cache_key: Variant = null
var _tactical_cache_raw_key: Variant = null
var _tactical_cache_value: Variant = null
# 生の入力（戦術・個人戦術・規律・忠誠）の照合値。配列を作らず比べるため4つの値に分けて持ちます。
var _tactical_raw_set: bool = false
var _tactical_raw_tactic: String = ""
var _tactical_raw_personal: String = ""
var _tactical_raw_discipline: float = 0.0
var _tactical_raw_loyalty: float = 0.0
# 行動傾向の選手別キャッシュ（傾向名→値）。定義が変わった時は_behavior_cache_definitionと比べて作り直します。
var _behavior_cache: Dictionary = {}
var _behavior_cache_definition: Object = null
# {
#   フィールド: [alertness: 相手選手のidentityから警戒度（float）への辞書。初期値は空でPythonのplayer.py 105行と同じ; ai_rethink_timer: 判断を見直すまでの残り秒。初期値は0.0でPythonのplayer.py 193行と同じ]
#   補足: [交代でalertnessは相手側へ引き継がれ、戦術変更でai_rethink_timerは0.0へ戻ります]
# }
var alertness: Dictionary = {}
var ai_rethink_timer: float = 0.0
# {
#   フィールド: [aggressiveness: 積極性（初期値0.50、動的状態の更新で変化）; roam_target: 徘徊のずれの目標; ai_decision_context: 前回のオフボール判断の文脈（[種別, 保持者のインスタンスID, 付加値]。nullは未判断）; ai_cached_action・ai_cached_target・ai_cached_locomotion: 前回のオフボール判断の行動・目標・移動]
#   補足: [初期値はPythonのplayer.pyと同じです。reset_positionでroam_targetとai_decision_contextを戻します]
# }
var aggressiveness: float = 0.50
var roam_target: SimulationCoordinate = SimulationCoordinate.new()
var ai_decision_context: Variant = null
var ai_cached_action: String = "HOLD_POSITION"
var ai_cached_target: SimulationCoordinate = SimulationCoordinate.new()
var ai_cached_locomotion: String = "WALK"
# 試合中に変化する自信（0..1）。開始時は能力の基準値で、adjust_confidenceで増減します。
var confidence: float
# Current effective contact value; body/fatigue system #126 owns later updates.
var contact_jump_accuracy: float
# {
#   責務: [ns_*: 正規化能力の写し。試合中に変わらないため、開始時に1回だけ definition.normalized_stats から写し、stat(player, キー) の代わりに読みます]
#   補足: [名前はnormalized_statsのキーに ns_ を付けたもの。値は辞書の値と同一で、選手の交代時は新しい PlayerState が写し直します]
# }
var ns_CollisionPhysical: float
var ns_Confidence: float
var ns_CornerKickSkill: float
var ns_DashSpeed: float
var ns_DribblePhysical: float
var ns_DribbleSpeed: float
var ns_DribbleTechnique: float
var ns_FatigueResistance: float
var ns_FreeKickSkill: float
var ns_GoalKickSkill: float
var ns_GoalStopping: float
var ns_HeadingAccuracy: float
var ns_HeadingJudgment: float
var ns_HeadingPower: float
var ns_Intelligence: float
var ns_JumpAccuracy: float
var ns_JumpHeight: float
var ns_JumpJudgment: float
var ns_JumpSpeed: float
var ns_KickMotionSpeed: float
var ns_Mental: float
var ns_MistakeAvoidance: float
var ns_PassAccuracy: float
var ns_PassInterception: float
var ns_PassPower: float
var ns_PassingTechnique: float
var ns_PenaltyKickSkill: float
var ns_PhysicalPlayQuality: float
var ns_SafePlay: float
var ns_ShootingTechnique: float
var ns_ShotAccuracy: float
var ns_ShotPower: float
var ns_StaminaManagement: float
var ns_StaminaRecovery: float
var ns_StealTechnique: float
var ns_ThrowInSkill: float
var ns_TrapTechnique: float
var ns_WalkSpeed: float

# 身体状態（スタミナ以外の移動・ジャンプ・転倒）は別クラスへ分離する。
var body: PlayerBodyState = PlayerBodyState.new()


# {
#   責務: [_init: 定義から満タンの選手状態と初期配置を構成します]
#   処理: [1: 定義・ID・方向を保持します; 2: 正規化能力から容量と接触精度を設定します; 3: Pythonと同順で初期乱数を取得して配置します]
#   引数: [player: 試合用選手定義; side: 所属側の識別名; index: 名簿内番号; team_direction: 攻撃方向; rng: 試合専用乱数; team_tactic: 生成時のチーム戦術。基本戦術でなければ個人戦術はBALANCEで始まります]
#   戻り値: [void: 新しい試合内選手を構成します。元のJSONは変更しません]
# }
func _init(player: PlayerDefinition, side: String, index: int, team_direction: int, rng: ObservedMatchRandom, team_tactic: String = "BALANCE") -> void:
	# 容量は契約の基準と能力幅から決め、疲労更新を先取りしません。
	definition = player
	identity = "%s:%d" % [side, index]
	direction = team_direction
	# スライディングの初期向きは攻撃方向の横（Pythonの初期化と同じ）です。
	body.slide_direction_x = float(team_direction)
	body.roulette_direction.set_values(float(team_direction), 0.0)
	body.cruyff_direction.set_values(-float(team_direction), 0.0)
	body.tricky_feint_direction.set_values(float(team_direction), 0.0)
	body.heading_direction_x = float(team_direction)
	var rules: Dictionary = MatchProtocol.values()["kernel"] as Dictionary
	stamina_max = (rules["stamina_base"] as float) + (player.normalized_stats["MaxStamina"] as float) * (rules["stamina_span"] as float)
	stamina = stamina_max
	contact_jump_accuracy = player.normalized_stats["JumpAccuracy"] as float
	confidence = player.normalized_stats["Confidence"] as float
	ns_CollisionPhysical = player.normalized_stats["CollisionPhysical"] as float
	ns_Confidence = player.normalized_stats["Confidence"] as float
	ns_CornerKickSkill = player.normalized_stats["CornerKickSkill"] as float
	ns_DashSpeed = player.normalized_stats["DashSpeed"] as float
	ns_DribblePhysical = player.normalized_stats["DribblePhysical"] as float
	ns_DribbleSpeed = player.normalized_stats["DribbleSpeed"] as float
	ns_DribbleTechnique = player.normalized_stats["DribbleTechnique"] as float
	ns_FatigueResistance = player.normalized_stats["FatigueResistance"] as float
	ns_FreeKickSkill = player.normalized_stats["FreeKickSkill"] as float
	ns_GoalKickSkill = player.normalized_stats["GoalKickSkill"] as float
	ns_GoalStopping = player.normalized_stats["GoalStopping"] as float
	ns_HeadingAccuracy = player.normalized_stats["HeadingAccuracy"] as float
	ns_HeadingJudgment = player.normalized_stats["HeadingJudgment"] as float
	ns_HeadingPower = player.normalized_stats["HeadingPower"] as float
	ns_Intelligence = player.normalized_stats["Intelligence"] as float
	ns_JumpAccuracy = player.normalized_stats["JumpAccuracy"] as float
	ns_JumpHeight = player.normalized_stats["JumpHeight"] as float
	ns_JumpJudgment = player.normalized_stats["JumpJudgment"] as float
	ns_JumpSpeed = player.normalized_stats["JumpSpeed"] as float
	ns_KickMotionSpeed = player.normalized_stats["KickMotionSpeed"] as float
	ns_Mental = player.normalized_stats["Mental"] as float
	ns_MistakeAvoidance = player.normalized_stats["MistakeAvoidance"] as float
	ns_PassAccuracy = player.normalized_stats["PassAccuracy"] as float
	ns_PassInterception = player.normalized_stats["PassInterception"] as float
	ns_PassPower = player.normalized_stats["PassPower"] as float
	ns_PassingTechnique = player.normalized_stats["PassingTechnique"] as float
	ns_PenaltyKickSkill = player.normalized_stats["PenaltyKickSkill"] as float
	ns_PhysicalPlayQuality = player.normalized_stats["PhysicalPlayQuality"] as float
	ns_SafePlay = player.normalized_stats["SafePlay"] as float
	ns_ShootingTechnique = player.normalized_stats["ShootingTechnique"] as float
	ns_ShotAccuracy = player.normalized_stats["ShotAccuracy"] as float
	ns_ShotPower = player.normalized_stats["ShotPower"] as float
	ns_StaminaManagement = player.normalized_stats["StaminaManagement"] as float
	ns_StaminaRecovery = player.normalized_stats["StaminaRecovery"] as float
	ns_StealTechnique = player.normalized_stats["StealTechnique"] as float
	ns_ThrowInSkill = player.normalized_stats["ThrowInSkill"] as float
	ns_TrapTechnique = player.normalized_stats["TrapTechnique"] as float
	ns_WalkSpeed = player.normalized_stats["WalkSpeed"] as float
	# 忠実さ・ゾーン認識・位置認識は選手のTacticalDisciplineで始まり、個人戦術は基本戦術のときだけチーム戦術と同じです。
	tactical_loyalty = player.tactical_discipline
	zone_awareness = player.tactical_discipline
	position_awareness = player.tactical_discipline
	personal_tactic = team_tactic if team_tactic in TeamState.BASE_TACTIC_KEYS else "BALANCE"
	# 初期化の乱数順を維持し、観測や描画用の抽選を加えません。
	personal_tactic_timer = rng.uniform(1.5, 4.0)
	skill = rng.uniform(0.88, 1.12)
	roam_timer = rng.uniform(0.4, 1.8)
	reset_position(rng)


# {
#   責務: [reset_tactical_cache: 戦術係数の選手別キャッシュを無効にします（Pythonの監督による戦術変更時の初期化と同じ）]
#   処理: [1: _tactical_cache_key・_tactical_cache_raw_key・_tactical_cache_valueをnullへ戻し、生の入力の照合値も無効にする]
#   引数: []
#   戻り値: [void]
#   副作用: [キャッシュ項目と生の入力の照合値を消す。監督AIによる呼び出しは#131で配線する]
# }
func reset_tactical_cache() -> void:
	_tactical_cache_key = null
	_tactical_cache_raw_key = null
	_tactical_raw_set = false
	_tactical_cache_value = null


# {
#   責務: [reset_position: 定義の配置比率から再開時の位置と行動を設定します]
#   処理: [1: 攻撃方向に合わせて配置を反転します; 2: 座標・速度・目標を初期化します; 3: Pythonのreset_positionと同じく、ジャンプ・スライド・弾き飛ばし・転倒・スキルのタイマー・連携・戦術キャッシュ・徘徊・判断タイマーを初期値へ戻します; 4: 徘徊タイマーを抽選して行動コマンドを初期化します]
#   引数: [rng: 徘徊時間を抽選する試合専用乱数]
#   戻り値: [void: スタミナ残量・選手定義・イエローカード数・退場状態は変更しません（Pythonも変更しません）]
#   副作用: [bodyの多数のタイマーを0へ戻し、乱数を1回だけ消費します]
# }
func reset_position(rng: ObservedMatchRandom) -> void:
	# 同じ比率の配置を、両側の自陣で利用します。
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var slot: Array = definition.slot as Array
	var home_x: float = slot[1] as float
	var world_x: float = home_x if direction == 1 else 1.0 - home_x
	position.set_values((field[0] as float) + world_x * (field[2] as float), (field[1] as float) + (slot[2] as float) * (field[3] as float))
	velocity.set_values(0, 0)
	target.set_values(position.x, position.y)
	command = "GUARD_GOAL" if slot[0] == "GK" else "HOLD_POSITION"
	# 試合中の身体・スキル状態を再配置後へ持ち越しません（Pythonのreset_positionと同じ項目）。
	body.z = 0.0
	body.vertical_speed = 0.0
	body.jump_cooldown = 0.0
	body.jump_ascending = false
	body.jump_peak_height = 0.0
	body.jump_ascent_time = 0.0
	body.jump_ascent_gravity = 320.0
	body.slide_timer = 0.0
	body.slide_cooldown = 0.0
	body.slide_direction_x = float(direction)
	body.slide_direction_y = 0.0
	body.slide_kick_used = false
	body.knockback_timer = 0.0
	body.knockback_velocity.set_values(0, 0)
	body.heading_motion = ""
	body.heading_purpose = "IDLE"
	body.heading_motion_timer = 0.0
	body.heading_direction_x = float(direction)
	body.heading_direction_y = 0.0
	body.fall_after_landing = false
	body.fallen_timer = 0.0
	body.roulette_timer = 0.0
	body.roulette_direction.set_values(float(direction), 0.0)
	body.cruyff_direction.set_values(-float(direction), 0.0)
	body.tricky_feint_direction.set_values(float(direction), 0.0)
	body.roulette_success = 0.0
	body.cruyff_timer = 0.0
	body.razor_dribble_timer = 0.0
	body.high_speed_dribble_timer = 0.0
	body.toughness_dynamo_timer = 0.0
	body.steel_heart_timer = 0.0
	body.post_play_timer = 0.0
	body.shadow_striker_timer = 0.0
	body.chasing_timer = 0.0
	body.one_side_cut_timer = 0.0
	body.relax_timer = 0.0
	body.tricky_feint_timer = 0.0
	body.demon_press_timer = 0.0
	body.simulation_timer = 0.0
	body.one_trap_shot_timer = 0.0
	body.super_save_timer = 0.0
	body.keeper_attack_timer = 0.0
	ai_rethink_timer = 0.0
	ai_decision_context = null
	body.combination_timer = 0.0
	body.combination_partner = null
	body.combination_target.set_values(position.x, position.y)
	body.combination_quality = 0.0
	reset_tactical_cache()
	roam.set_values(0, 0)
	roam_target.set_values(0, 0)
	roam_timer = rng.uniform(0.4, 1.8)
	# コマンド類（Pythonのreset_commands）を初期化します。
	body.action_command = "GUARD_GOAL" if slot[0] == "GK" else "HOLD_POSITION"
	body.movement_command = "IDLE"
	body.technique_command = "IDLE"
	body.skill_command = "IDLE"
	body.action_timer = 0.0
	body.technique_timer = 0.0
	body.skill_timer = 0.0
	body.kick_motion_active = false
	body.kick_motion_elapsed = 0.0
	body.kick_motion_duration = 0.0
	body.kick_motion_progress = 0.0
	body.kick_recovery_timer = 0.0
	body.command_target.set_values(position.x, position.y)
