# {
#   責務: [MatchFramePlayer: 表示に使う選手1人の読み取り値を保持します]
#   フィールド: [side: HOMEかAWAY; number: 背番号; position: 試合座標（x, y, 高さ）; velocity: 平面の速度; direction: 攻撃方向（1か-1）; sent_off: 退場済みか; owner: ボールの保持者か; name: 保持者の名前（保持者以外は空）; action_label: 保持者の行動の表示名（保持者以外は空）; stamina_ratio: 体力の残量比（保持者以外は既定の1）]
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
