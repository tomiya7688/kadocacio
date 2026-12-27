# {
#   責務: [PlayerBodyState: 一人の選手の身体状態（行動・タイマー・ジャンプ・転倒・弾き飛ばし）を保持します]
#   フィールド: [action_commandとmovement_command: 現在の行動と移動; action_timer: 行動の拘束秒; technique_timerとskill_timer: 技・スキルコマンドの残り秒（尽きるとIDLEへ戻る）; command_target: 行動の目標点; kick_motion_*とkick_recovery_timer: キックモーションの進行と事後硬直; last_pass_typeとlast_shot_type: 直近のパス・シュートの種類; venue_role: HOME/AWAY/NEUTRAL; zとvertical_speedとjump_*: 垂直運動; fall_after_landing: 着地後に転倒するか; fallen_timer: 転倒の残り秒; heading_motion: 空文字・STANDING・DIVING・FALLEN; knockback_*: 弾き飛ばし; roulette_direction・cruyff_direction・tricky_feint_direction: ルーレット・ヒール反転・幻惑ステップの向き（保持者の判断が使う）; collision_cooldown等: 各タイマー]
#   補足: [値のみを持ち、更新規則はPlayerBodySystemが担当します。スキルの効果本体・スライディング開始は各システムが担当します。スキルの再使用待ちと効果タイマーはここに保持します]
# }
class_name PlayerBodyState
extends RefCounted
## Runtime body values for #126, separate from rules and rendering Nodes.

var action_command: String = "HOLD_POSITION"
var movement_command: String = "IDLE"
var technique_command: String = "IDLE"
var skill_command: String = "IDLE"
var action_timer: float = 0.0
var technique_timer: float = 0.0
var skill_timer: float = 0.0
var command_target: SimulationCoordinate = SimulationCoordinate.new()
var kick_motion_active: bool = false
var kick_motion_elapsed: float = 0.0
var kick_motion_duration: float = 0.0
var kick_motion_progress: float = 0.0
var kick_recovery_timer: float = 0.0
var last_pass_type: String = ""
var last_shot_type: String = ""
var venue_role: String = "NEUTRAL"
var z: float = 0.0
var vertical_speed: float = 0.0
var jump_cooldown: float = 0.0
var jump_ascending: bool = false
var jump_peak_height: float = 0.0
var jump_ascent_time: float = 0.0
var jump_ascent_gravity: float = 320.0
var fall_after_landing: bool = false
var fallen_timer: float = 0.0
var heading_motion: String = ""
var heading_motion_timer: float = 0.0
# ヘディングの目的（Pythonのheading_purpose）。既定はIDLEです。
var heading_purpose: String = "IDLE"
# ヘディングの向き（単位ベクトル。Pythonのheading_direction）と、直近のヘディング種別（Pythonのlast_header_type）。
var heading_direction_x: float = 1.0
var heading_direction_y: float = 0.0
var last_header_type: String = ""
# 直近のトラップの型（Pythonのlast_trap_style）。表示用で、接触の解決が設定します。
var last_trap_style: String = ""
var slide_timer: float = 0.0
var knockback_timer: float = 0.0
var knockback_velocity: SimulationCoordinate = SimulationCoordinate.new()
var collision_cooldown: float = 0.0
var slide_cooldown: float = 0.0
# スライディングの全長秒と向き（単位ベクトル）。向きは開始時に目標方向へ更新されます。
var slide_duration: float = 0.62
var slide_direction_x: float = 1.0
var slide_direction_y: float = 0.0
# この滑りで予約キックを撃ったか、反則確認を済ませたか。開始時に両方とも未済へ戻します。
var slide_kick_used: bool = false
var slide_foul_checked: bool = false
# 直近のスライドキックの種類（Pythonのlast_slide_kick。未実行は空文字）。
var last_slide_kick: String = ""
var relax_timer: float = 0.0
var toughness_dynamo_timer: float = 0.0
var steel_heart_timer: float = 0.0
# スキルのクールダウン（再使用待ち）と検討間隔、スキル効果の残り秒。キーはスキル名。
var skill_cooldowns: Dictionary = {}
var skill_consider_cooldowns: Dictionary = {}
var roulette_timer: float = 0.0
var roulette_direction: SimulationCoordinate = SimulationCoordinate.new()
var cruyff_direction: SimulationCoordinate = SimulationCoordinate.new()
var tricky_feint_direction: SimulationCoordinate = SimulationCoordinate.new()
var roulette_success: float = 0.0
var cruyff_timer: float = 0.0
var razor_dribble_timer: float = 0.0
var high_speed_dribble_timer: float = 0.0
var post_play_timer: float = 0.0
var shadow_striker_timer: float = 0.0
var chasing_timer: float = 0.0
var one_side_cut_timer: float = 0.0
var tricky_feint_timer: float = 0.0
var demon_press_timer: float = 0.0
var simulation_timer: float = 0.0
var one_trap_shot_timer: float = 0.0
var super_save_timer: float = 0.0
var keeper_attack_timer: float = 0.0
# GKの読み位置（Pythonのkeeper_read_y）、読み済みのシュート通番、読み違いの有無。既定はPythonのPlayer初期化と同じです。
var keeper_read_y: float = 0.0
var keeper_read_shot_serial: int = -1
var keeper_wrong_read: bool = false
var combination_timer: float = 0.0
var combination_quality: float = 0.0
# {
#   責務: [combination_partner: 連携相手の選手を、相手の身体状態からの参照を強参照にせず保持します]
#   処理: [1: 設定時は相手をWeakRefで包んで保持する; 2: 取得時は生存中の相手を返し、解放済みや未設定ならnullを返す]
#   引数: [設定: PlayerState or null（連携相手）]
#   戻り値: [取得: PlayerState or null（生存中の連携相手）]
#   補足: [選手は試合の選手配列が強参照で持つため、試合中に相手が消えることはありません。強参照にすると連携した2人が互いを指して輪になり、試合を捨てても解放されません]
# }
var combination_partner: PlayerState:
	get:
		return _get_combination_partner()
	set(value):
		_set_combination_partner(value)
# 連携相手への弱参照。nullなら連携相手なし。相手が解放済みならget_refがnullを返す。
var _combination_partner_ref: WeakRef = null
var combination_target: SimulationCoordinate = SimulationCoordinate.new()


# {
#   責務: [_get_combination_partner: 保持中の連携相手を生存確認して返します]
#   処理: [1: WeakRefが無ければnullを返す; 2: WeakRefから相手を取り出し、解放済みならnullを返す]
#   引数: []
#   戻り値: [PlayerState or null: 生存中の連携相手]
# }
func _get_combination_partner() -> PlayerState:
	if _combination_partner_ref == null:
		return null
	return _combination_partner_ref.get_ref() as PlayerState


# {
#   責務: [_set_combination_partner: 連携相手を弱参照で保存します]
#   処理: [1: 相手がnullなら参照を消す; 2: 相手をWeakRefで包んで保存する]
#   引数: [value: PlayerState or null（連携相手）]
#   戻り値: []
# }
func _set_combination_partner(value: PlayerState) -> void:
	_combination_partner_ref = weakref(value) if value != null else null


# {
#   責務: [to_payload: 観測用に身体状態を独立したJSON値へ写します]
#   処理: [1: 垂直・転倒・弾き飛ばし・衝突待ちの値を辞書へ詰める; 2: 行動AIに依存する行動・移動コマンドは含めない]
#   引数: []
#   戻り値: [Dictionary: 状態参照を共有しない現在値。Pythonの観測と同じキーです]
# }
func to_payload() -> Dictionary:
	return {"z": z, "vertical_speed": vertical_speed, "jump_cooldown": jump_cooldown, "jump_ascending": jump_ascending,
		"fallen_timer": fallen_timer, "heading_motion": heading_motion, "knockback_timer": knockback_timer,
		"knockback_velocity": [knockback_velocity.x, knockback_velocity.y], "collision_cooldown": collision_cooldown}
