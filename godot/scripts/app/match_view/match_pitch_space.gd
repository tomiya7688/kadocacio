# {
#   責務: [MatchPitchSpace: ピッチとゴールの寸法、および試合座標から3D座標への変換を定義します]
#   フィールド: [UNIT: 試合座標1あたりの3D長さ; その他の定数: Pythonのscripts/core/settings.pyと同じ寸法（試合座標の単位）]
#   補足: [競技場の矩形とゴールの幅・高さは試合契約（MatchProtocol）を正とします。3Dは X=試合x、Y=高さ、Z=試合y で、中央を原点にします]
# }
class_name MatchPitchSpace
extends RefCounted

const UNIT: float = 0.01
const GOAL_DEPTH: float = 32.0
const CENTER_CIRCLE_RADIUS: float = 165.0
const PENALTY_AREA_DEPTH: float = 400.0
const PENALTY_AREA_WIDTH: float = 760.0
const GOAL_AREA_DEPTH: float = 135.0
const GOAL_AREA_WIDTH: float = 350.0
const PENALTY_SPOT_DISTANCE: float = 240.0
const PLAYER_VISUAL_SCALE: float = 0.72
const BALL_RADIUS: float = 6.0


# {
#   責務: [field: 競技場の矩形を試合座標で返します]
#   処理: [1: 試合契約のfieldを読みます]
#   引数: []
#   戻り値: [Rect2: 左上と幅・高さ]
# }
static func field() -> Rect2:
	var values: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	return Rect2(values[0] as float, values[1] as float, values[2] as float, values[3] as float)


# {
#   責務: [goal_half_width: ゴールの半分の幅を返します]
#   処理: [1: 試合契約のball_rulesを読みます]
#   引数: []
#   戻り値: [float: 試合座標の長さ]
# }
static func goal_half_width() -> float:
	return (MatchProtocol.values()["ball_rules"] as Dictionary)["goal_half_width"] as float


# {
#   責務: [goal_height: ゴールの高さを返します]
#   処理: [1: 試合契約のball_rulesを読みます]
#   引数: []
#   戻り値: [float: 試合座標の高さ]
# }
static func goal_height() -> float:
	return (MatchProtocol.values()["ball_rules"] as Dictionary)["goal_height"] as float


# {
#   責務: [to_world: 試合座標を3D座標へ変換します]
#   処理: [1: 競技場の中央を原点にずらします; 2: UNITで縮尺し、高さをY軸へ移します]
#   引数: [x: 試合x; y: 試合y; z: 高さ]
#   戻り値: [Vector3: 3D座標]
# }
static func to_world(x: float, y: float, z: float = 0.0) -> Vector3:
	var center: Vector2 = field().get_center()
	return Vector3(x - center.x, z, y - center.y) * UNIT
