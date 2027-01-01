# {
#   責務: [MatchFramePlayer: 表示に使う選手1人の読み取り値を保持します]
#   フィールド: [side: HOMEかAWAY; number: 背番号; position: 試合座標（x, y, 高さ）; velocity: 平面の速度; direction: 攻撃方向（1か-1）; sent_off: 退場済みか; owner: ボールの保持者か; name: 保持者の名前（保持者以外は空）; action_label: 保持者の行動の表示名（保持者以外は空）; stamina_ratio: 体力の残量比（保持者以外は既定の1）; kick_progress: キックの進み（0から1。0は未実行）; heading_motion・heading_timer・heading_direction: ヘディングの種別（空・STANDING・DIVING・FALLEN）と残り秒と向き; fallen_timer・relax_timer・slide_timer・slide_direction・knockback_timer・knockback_velocity: 転倒・脱力・スライディング・弾き飛ばしの残り秒と向き（姿勢の計算に使う。試合状態の写し）]
# }
class_name MatchFramePlayer
extends RefCounted

var side: String = "HOME"
var number: int = 0
var position: Vector3 = Vector3.ZERO
var velocity: Vector2 = Vector2.ZERO
var direction: int = 1
var sent_off: bool = false
var owner: bool = false
var name: String = ""
var action_label: String = ""
var stamina_ratio: float = 1.0
# 姿勢の計算に要る身体の値（試合状態の写し。表示の計算だけが使います）。
var kick_progress: float = 0.0
var heading_motion: String = ""
var heading_timer: float = 0.0
var heading_direction: Vector2 = Vector2.ZERO
var fallen_timer: float = 0.0
var relax_timer: float = 0.0
var slide_timer: float = 0.0
var slide_direction: Vector2 = Vector2.ZERO
var knockback_timer: float = 0.0
var knockback_velocity: Vector2 = Vector2.ZERO
