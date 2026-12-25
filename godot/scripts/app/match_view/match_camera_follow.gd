# {
#   責務: [MatchCameraFollow: ボールを滑らかに追うカメラの注視点と焦点距離を計算します（描画はしません）]
#   フィールド: [focus: 注視点（試合座標）; velocity: 注視点の速度; focal_length: 焦点距離（高さ720の画面基準の画素数）; zoom_index: ZOOM_LEVELSの現在位置]
#   補足: [数値と式はPythonのgame_app.update_camera・settings.pyと同じです。小さな動きは追わず、速度と最大速度で酔いを抑えます]
# }
class_name MatchCameraFollow
extends RefCounted

const ZOOM_LEVELS: Array[float] = [0.70, 0.84, 1.00, 1.18, 1.40, 1.65]
const DEFAULT_ZOOM_INDEX: int = 2
const FOCAL_LENGTHS: Dictionary = {1: 520.0, 2: 500.0, 3: 480.0, 5: 445.0, 10: 395.0, 100: 305.0}
const BACK: float = 800.0
const HEIGHT: float = 390.0
const MAX_SPEED: float = 300.0
const MARGIN: Vector2 = Vector2(300.0, 230.0)
const LOGICAL_HALF_HEIGHT: float = 360.0

var focus: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
var focal_length: float = 520.0
var zoom_index: int = DEFAULT_ZOOM_INDEX


# {
#   責務: [reset: 注視点を競技場の中央へ戻し、速度に合った焦点距離にします]
#   処理: [1: 注視点と速度を初期化します; 2: 焦点距離を設定します]
#   引数: [speed: 速度倍率]
#   戻り値: [void]
# }
func reset(speed: int = 1) -> void:
	focus = MatchPitchSpace.field().get_center()
	velocity = Vector2.ZERO
	focal_length = target_focal(speed)


func zoom() -> float:
	return ZOOM_LEVELS[zoom_index]


# {
#   責務: [change_zoom: ズームの段を移動します]
#   処理: [1: 範囲内に丸めて移動します]
#   引数: [step: 移動する段数（正で拡大）]
#   戻り値: [void]
# }
func change_zoom(step: int) -> void:
	zoom_index = clampi(zoom_index + step, 0, ZOOM_LEVELS.size() - 1)


# {
#   責務: [target_focal: 速度とズームから目標の焦点距離を返します]
#   処理: [1: 速度の基準値にズーム倍率を掛けます]
#   引数: [speed: 速度倍率]
#   戻り値: [float: 焦点距離]
# }
func target_focal(speed: int) -> float:
	return (FOCAL_LENGTHS.get(speed, FOCAL_LENGTHS[1]) as float) * zoom()


# {
#   責務: [blend_focal: 焦点距離だけを目標へ指数的に近付けます（注視点は動かしません）]
#   処理: [1: 目標の焦点距離へ一定の割合で近付けます]
#   引数: [dt: 経過秒; speed: 速度倍率]
#   戻り値: [void]
#   補足: [一時停止中もズーム変更を画角へ反映するため、Pythonのupdate_cameraと同じく毎フレーム呼びます]
# }
func blend_focal(dt: float, speed: int) -> void:
	focal_length += (target_focal(speed) - focal_length) * (1.0 - exp(-dt * 2.4))


# {
#   責務: [update: 1フレーム分だけカメラをボールへ近付けます]
#   処理: [1: 焦点距離を指数的に近付けます; 2: 中央の不感帯を超えた分だけ追います; 3: 速度を上限内にしてピッチ内へ収めます]
#   引数: [dt: 経過秒; ball: ボールの試合座標（x, y）; speed: 速度倍率]
#   戻り値: [void]
# }
func update(dt: float, ball: Vector2, speed: int) -> void:
	var area: Rect2 = MatchPitchSpace.field()
	var low: Vector2 = area.position + MARGIN
	var high: Vector2 = area.end - MARGIN
	var desired: Vector2 = ball.clamp(low, high)
	blend_focal(dt, speed)
	var zoom_out: float = (FOCAL_LENGTHS[1] as float) - focal_length
	var dead_zone: Vector2 = Vector2(clampf(88.0 + zoom_out * 0.48, 40.0, 205.0), clampf(68.0 + zoom_out * 0.36, 32.0, 160.0))
	var error: Vector2 = desired - focus
	var correction: Vector2 = Vector2(
		signf(error.x) * maxf(0.0, absf(error.x) - dead_zone.x),
		signf(error.y) * maxf(0.0, absf(error.y) - dead_zone.y))
	var wanted: Vector2 = (correction * 2.0).limit_length(MAX_SPEED)
	velocity += (wanted - velocity) * (1.0 - exp(-dt * 4.0))
	focus = (focus + velocity * dt).clamp(low, high)


# {
#   責務: [vertical_fov: 焦点距離を3Dカメラの垂直画角へ変換します]
#   処理: [1: 高さ720の画面の半分と焦点距離から角度を求めます]
#   引数: []
#   戻り値: [float: 度]
# }
func vertical_fov() -> float:
	return rad_to_deg(2.0 * atan(LOGICAL_HALF_HEIGHT / focal_length))


# {
#   責務: [apply: 計算結果を3Dカメラへ反映します]
#   処理: [1: 注視点の手前上方に置いて注視点を向けます; 2: 画角を設定します]
#   引数: [camera: 対象のカメラ（ツリーに入っていること）]
#   戻り値: [void]
# }
func apply(camera: Camera3D) -> void:
	camera.position = MatchPitchSpace.to_world(focus.x, focus.y + BACK, HEIGHT)
	camera.look_at(MatchPitchSpace.to_world(focus.x, focus.y, 0.0), Vector3.UP)
	camera.fov = vertical_fov()
