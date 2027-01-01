# {
#   責務: [MatchPlayerNode: 四角い選手1人（脚・胴・腕・頭・縦線の目・背番号・影・速い走りの線）の3D部品を持ち、読み取り値の姿勢を反映します]
#   フィールド: [torso: 胴; legs・arms: 左右の脚と腕; trail: 速い走りの後ろの線; head: 頭と縦線の目（位置だけ動かし回転させない）; number_label: 背番号; shadow: 地面の影; owner_label: 保持者の頭上の名前と行動; stamina_back・stamina_fill: 保持者の体力バーの背景と中身; pattern_front・pattern_back: 胴の前後の画素模様（水平の時は上と下の面。チームで共有する材質。模様が無い時は作らない）]
#   補足: [寸法はPythonのdraw_playerの値にPLAYER_VISUAL_SCALEを掛けたものです。姿勢の点はMatchPlayerPoseが求め、部品は起動時に作ったものの位置・向き・寸法（transform）だけを毎フレーム変えます。部品や材質は毎フレーム作りません。腕と脚は模様の座標を持つ箱（MatchLimbMesh）で、チームの部位ごとの材質を選手で共有します]
# }
class_name MatchPlayerNode
extends Node3D

const SKIN: Color = Color(0.937, 0.737, 0.561)
const HAIR: Color = Color(0.357, 0.227, 0.165)
const EYE: Color = Color(0.11, 0.129, 0.169)
const HEAD_SIZE: float = 10.0
# 脚・腕の太さと胴の奥行き（試合座標。Pythonの太さ5と奥行き9に縮尺を掛けた値）と、速い走りの線の太さ（試合座標）。
const LIMB_WIDTH: float = 5.0 * MatchPitchSpace.PLAYER_VISUAL_SCALE
const TORSO_DEPTH: float = 9.0
const TRAIL_WIDTH: float = 2.0
# 速い走りの線の不透明度（Pythonの線の色の透明度150/255）。
const TRAIL_ALPHA: float = 150.0 / 255.0
# 影の横長の比（Pythonの水平姿勢の影の幅48と高さ13を、直立の幅21と高さ8で割った値）。
const SHADOW_LONG: float = 48.0 / 21.0
const SHADOW_SHORT: float = 13.0 / 8.0
# 保持者の頭上の文字の高さ（試合座標。Pythonのdraw_player_labelの63に縮尺を掛けたもの）。
const OWNER_LABEL_HEIGHT: float = 63.0 * MatchPitchSpace.PLAYER_VISUAL_SCALE * MatchPitchSpace.UNIT
# 体力バーの幅と高さ（試合座標）と、文字の下からバーまでの距離（試合座標）。
const STAMINA_BAR_WIDTH: float = 48.0
const STAMINA_BAR_HEIGHT: float = 5.0
const STAMINA_BAR_GAP: float = 9.0
# 向きの長さがこれ未満（3D単位）なら、既定の向きを使います。
const WORLD_EPS: float = 1e-10
# 胴の面から模様の板をずらす量（試合座標の0.2。同じ面での重なりを避けるための表示だけの値）。
const PATTERN_OFFSET: float = 0.2 * MatchPitchSpace.UNIT
# 部位の名前（模様の辞書の鍵）。インデックス0が左、1が右です。
const CHEST_PART: String = "胸"
const TORSO_PART: String = "胴"
const ARM_PARTS: Array[String] = ["左腕", "右腕"]
const LEG_PARTS: Array[String] = ["左脚", "右脚"]

var torso: MeshInstance3D
var legs: Array[MeshInstance3D] = []
var arms: Array[MeshInstance3D] = []
var trail: MeshInstance3D
var head: Node3D
var number_label: Label3D
var shadow: MeshInstance3D
var owner_label: Label3D
var stamina_back: MeshInstance3D
var stamina_fill: MeshInstance3D
var pattern_front: MeshInstance3D
var pattern_back: MeshInstance3D
# 選手の足元の試合座標（_localの基準。試合座標のx・y）。
var _origin: Vector2 = Vector2.ZERO


# {
#   責務: [setup: チームの色で選手の部品を作ります]
#   処理: [1: 影を作ります（地面の影は影を落とさない）; 2: 胴・脚・腕・速い走りの線を作ります（脚と腕は部位の材質、無ければ単色）; 3: 頭と縦線の目を作ります; 4: 背番号・保持者の文字と体力バーを作ります（影を落とさない）; 5: 胸の模様があれば胴の前後に板を置きます]
#   引数: [primary: 胴と腕の色; secondary: 脚の色; number_color: 背番号の色; materials: 部位名から材質への辞書（模様の無い部位は含まない）]
#   戻り値: [void]
# }
func setup(primary: Color, secondary: Color, number_color: Color, materials: Dictionary = {}) -> void:
	var scale_factor: float = MatchPitchSpace.PLAYER_VISUAL_SCALE
	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = 10.5 * scale_factor * MatchPitchSpace.UNIT
	disc.bottom_radius = disc.top_radius
	disc.height = 0.4 * MatchPitchSpace.UNIT
	shadow = MeshInstance3D.new()
	shadow.mesh = disc
	shadow.material_override = MatchMeshes.material(Color(0.078, 0.176, 0.114), true)
	shadow.position.y = 1.2 * MatchPitchSpace.UNIT
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shadow)
	var shirt: Material = MatchMeshes.material(primary)
	var shorts: Material = MatchMeshes.material(secondary)
	torso = _part(materials.get(TORSO_PART, shirt) as Material)
	for index: int in 2:
		legs.append(_limb(materials.get(LEG_PARTS[index], shorts) as Material))
		arms.append(_limb(materials.get(ARM_PARTS[index], shirt) as Material))
	var trail_surface: StandardMaterial3D = MatchMeshes.material(Color(secondary.r, secondary.g, secondary.b, TRAIL_ALPHA))
	trail_surface.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	trail = _part(trail_surface)
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trail.visible = false
	head = Node3D.new()
	add_child(head)
	MatchMeshes.box(head, Vector3.ONE * HEAD_SIZE, Vector3.ZERO, MatchMeshes.material(SKIN))
	MatchMeshes.box(head, Vector3(HEAD_SIZE + 0.4, 2.4, HEAD_SIZE + 0.4), Vector3(0, 4.0, 0), MatchMeshes.material(HAIR))
	var eye: Material = MatchMeshes.material(EYE, true)
	for side: float in [-1.0, 1.0]:
		MatchMeshes.box(head, Vector3(1.2, 3.6, 0.6), Vector3(side * 2.2, -0.5, HEAD_SIZE / 2.0 + 0.2), eye)
	number_label = Label3D.new()
	number_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	number_label.no_depth_test = true
	number_label.font_size = 48
	number_label.outline_size = 8
	number_label.outline_modulate = EYE if number_color.get_luminance() > 0.5 else Color.WHITE
	number_label.pixel_size = 10.0 * MatchPitchSpace.UNIT / 48.0
	number_label.modulate = number_color
	number_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(number_label)
	owner_label = Label3D.new()
	owner_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	owner_label.no_depth_test = true
	owner_label.font_size = 26
	owner_label.outline_size = 8
	owner_label.outline_modulate = Color8(28, 33, 43)
	owner_label.pixel_size = 14.0 * MatchPitchSpace.UNIT / 26.0
	owner_label.modulate = Color8(255, 250, 232)
	owner_label.visible = false
	owner_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(owner_label)
	stamina_back = _add_stamina_bar(Color8(28, 33, 43), 0)
	stamina_fill = _add_stamina_bar(Color8(73, 190, 103), 1)
	var chest: Material = materials.get(CHEST_PART) as Material
	if chest != null:
		pattern_front = _pattern_plate(chest)
		pattern_back = _pattern_plate(chest)


# {
#   責務: [_pattern_plate: 胴の面に貼る模様の板を1枚作ります（寸法は置く時に決めます）]
#   処理: [1: 1辺1の板を作る; 2: 材質を付けて子へ追加し、既定では隠す]
#   引数: [surface: 模様の材質（チームで共有する）]
#   戻り値: [MeshInstance3D: 追加した板]
# }
func _pattern_plate(surface: Material) -> MeshInstance3D:
	var plate: QuadMesh = QuadMesh.new()
	plate.size = Vector2.ONE
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = plate
	instance.material_override = surface
	instance.visible = false
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	return instance


# {
#   責務: [_limb: 腕・脚の1本を、模様の座標を持つ単位の箱として子に作ります（寸法と位置は後から transform で決めます）]
#   処理: [1: MatchLimbMeshの共有メッシュを使う; 2: 材質を付けて子へ追加する]
#   引数: [surface: 部位の材質（チームで共有する）]
#   戻り値: [MeshInstance3D: 追加した箱]
# }
func _limb(surface: Material) -> MeshInstance3D:
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = MatchLimbMesh.unit()
	instance.material_override = surface
	add_child(instance)
	return instance


# {
#   責務: [_part: 1辺1の単位の箱を子として作ります（寸法と位置は後から transform で決めます）]
#   処理: [1: 単位の箱のメッシュを作る; 2: 材質を付けて子へ追加する]
#   引数: [surface: 材質]
#   戻り値: [MeshInstance3D: 追加した箱]
# }
func _part(surface: Material) -> MeshInstance3D:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = Vector3.ONE
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = surface
	add_child(instance)
	return instance


# {
#   責務: [_add_stamina_bar: 保持者の体力バーの1枚（背景か中身）を、カメラ側へ向く四角として作ります]
#   処理: [1: 幅と高さを縮尺します; 2: 陰影なしの材質を作り、カメラ側へ向けて奥行きに関係なく描きます; 3: 表示順の値を材質に付けて子へ追加します]
#   引数: [color: 色; priority: 描く順（大きいほど後に描き、中身を背景の上にします）]
#   戻り値: [MeshInstance3D: 追加した四角（既定では隠れています）]
# }
func _add_stamina_bar(color: Color, priority: int) -> MeshInstance3D:
	var mesh: QuadMesh = QuadMesh.new()
	mesh.size = Vector2(STAMINA_BAR_WIDTH, STAMINA_BAR_HEIGHT) * MatchPitchSpace.UNIT
	var surface: StandardMaterial3D = MatchMeshes.material(color, true)
	surface.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	surface.billboard_keep_scale = true
	surface.no_depth_test = true
	surface.render_priority = priority
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = surface
	instance.visible = false
	add_child(instance)
	return instance


# {
#   責務: [show_state: 読み取った選手の姿勢・位置・背番号を反映します]
#   処理: [1: 退場なら隠す; 2: 足元の位置を置き、姿勢の点をMatchPlayerPoseから求める; 3: 胴・脚・腕・頭・速い走りの線を点に合わせる; 4: 背番号・影を姿勢に合わせる; 5: ボール保持者だけ頭上の名前・行動と体力バーを出す]
#   引数: [player: 選手の読み取り値; elapsed: 試合の演算経過秒（歩行と腕の振りの位相）]
#   戻り値: [void]
# }
func show_state(player: MatchFramePlayer, elapsed: float) -> void:
	visible = not player.sent_off
	_origin = Vector2(player.position.x, player.position.y)
	position = MatchPitchSpace.to_world(player.position.x, player.position.y, 0.0)
	var pose: Dictionary = MatchPlayerPose.compute(player, elapsed)
	var points: Dictionary = pose["points"]
	var horizontal: bool = pose["horizontal"]
	var forward: Vector2 = pose["forward"]
	var fallback: Vector3 = Vector3(forward.x, 0.0, forward.y)
	if horizontal:
		_place_quad(torso, _local(points["hip_l"] as Vector3), _local(points["hip_r"] as Vector3), _local(points["shoulder_l"] as Vector3), _local(points["shoulder_r"] as Vector3))
	else:
		_place_quad(torso, _local(points["torso_ll"] as Vector3), _local(points["torso_lr"] as Vector3), _local(points["torso_ul"] as Vector3), _local(points["torso_ur"] as Vector3))
	var hip_names: Array[String] = ["hip_l", "hip_r"]
	var foot_names: Array[String] = ["foot_l", "foot_r"]
	var hand_names: Array[String] = ["hand_l", "hand_r"]
	var shoulder_names: Array[String] = ["shoulder_l", "shoulder_r"]
	for index: int in 2:
		_place_segment(legs[index], _local(points[hip_names[index]] as Vector3), _local(points[foot_names[index]] as Vector3), LIMB_WIDTH * MatchPitchSpace.UNIT, fallback)
		_place_segment(arms[index], _local(points[shoulder_names[index]] as Vector3), _local(points[hand_names[index]] as Vector3), LIMB_WIDTH * MatchPitchSpace.UNIT, fallback)
	trail.visible = pose["trail"]
	if trail.visible:
		_place_segment(trail, _local(points["trail_a"] as Vector3), _local(points["trail_b"] as Vector3), TRAIL_WIDTH * MatchPitchSpace.UNIT, fallback)
	head.position = _local(points["head"] as Vector3)
	number_label.position = _local(pose["chest"] as Vector3)
	_place_pattern(torso.transform, horizontal, forward)
	var number_text: String = str(player.number)
	if number_label.text != number_text:
		number_label.text = number_text
	_place_shadow(forward, horizontal)
	var lift: float = player.position.z * MatchPitchSpace.UNIT
	var shown: bool = player.owner and not player.sent_off
	owner_label.visible = shown
	stamina_back.visible = shown
	if not shown:
		stamina_fill.visible = false
		return
	owner_label.position.y = OWNER_LABEL_HEIGHT + lift
	var owner_text: String = MatchOwnerLabel.text(player.name, player.action_label)
	if owner_label.text != owner_text:
		owner_label.text = owner_text
	var bar_height: float = OWNER_LABEL_HEIGHT - STAMINA_BAR_GAP * MatchPitchSpace.UNIT + lift
	var ratio: float = clampf(player.stamina_ratio, 0.0, 1.0)
	stamina_fill.visible = ratio > 0.0
	var half_width: float = STAMINA_BAR_WIDTH * 0.5 * MatchPitchSpace.UNIT
	stamina_back.position = Vector3(0.0, bar_height, 0.0)
	stamina_fill.position = Vector3(-half_width * (1.0 - ratio), bar_height, 0.0)
	stamina_fill.scale = Vector3(ratio, 1.0, 1.0)
	(stamina_fill.material_override as StandardMaterial3D).albedo_color = MatchOwnerLabel.stamina_color(ratio)


# {
#   責務: [_local: 試合座標の点を、この選手の原点（足元）基準の3D座標へ変えます]
#   処理: [1: 足元からの差を取る（to_worldの中心のずれは差で消える）; 2: 試合の縮尺と軸（x→X、高さ→Y、y→Z）で3D単位へ変える]
#   引数: [point: 試合座標（x, y, 高さ）]
#   戻り値: [Vector3: 足元基準の3D座標]
# }
func _local(point: Vector3) -> Vector3:
	return Vector3(point.x - _origin.x, point.z, point.y - _origin.y) * MatchPitchSpace.UNIT


# {
#   責務: [_place_segment: 箱を2点を結ぶ棒として置きます]
#   処理: [1: 2点の差から向きと長さを求める; 2: 長さが0なら既定の向きを使う; 3: 向きの3軸を作って寸法を掛け、中心へ置く]
#   引数: [part: 置く箱; start: 始点; end: 終点; thickness: 太さ（3D単位）; fallback: 長さ0の時の向き]
#   戻り値: [void]
# }
func _place_segment(part: MeshInstance3D, start: Vector3, end: Vector3, thickness: float, fallback: Vector3) -> void:
	var delta: Vector3 = end - start
	var length: float = delta.length()
	var axis_z: Vector3 = _unit(delta, fallback)
	var axis_x: Vector3 = _unit(axis_z.cross(Vector3.UP), axis_z.cross(Vector3.RIGHT))
	var axis_y: Vector3 = axis_z.cross(axis_x)
	var basis: Basis = Basis(axis_x * thickness, axis_y * thickness, axis_z * length)
	part.transform = Transform3D(basis, _above_ground(basis, (start + end) * 0.5))


# {
#   責務: [_place_quad: 胴の四角（下の2点と上の2点）を、その面に合う箱として置きます]
#   処理: [1: 左右の幅と上下の長さの平均を求める; 2: 幅の向きと上下の向きを直交させる; 3: 厚みは胴の奥行きで箱を置く]
#   引数: [part: 胴の箱; lower_left・lower_right: 下の左右の点; upper_left・upper_right: 上の左右の点]
#   戻り値: [void]
# }
func _place_quad(part: MeshInstance3D, lower_left: Vector3, lower_right: Vector3, upper_left: Vector3, upper_right: Vector3) -> void:
	var lower_mid: Vector3 = (lower_left + lower_right) * 0.5
	var upper_mid: Vector3 = (upper_left + upper_right) * 0.5
	var across: Vector3 = ((lower_right - lower_left) + (upper_right - upper_left)) * 0.5
	var along: Vector3 = upper_mid - lower_mid
	var axis_x: Vector3 = _unit(across, Vector3.RIGHT)
	var axis_y: Vector3 = _unit(along - axis_x * along.dot(axis_x), Vector3.UP)
	var axis_z: Vector3 = axis_x.cross(axis_y)
	var width: float = absf(across.dot(axis_x))
	var height: float = absf(along.dot(axis_y))
	var basis: Basis = Basis(axis_x * width, axis_y * height, axis_z * TORSO_DEPTH * MatchPitchSpace.UNIT)
	part.transform = Transform3D(basis, _above_ground(basis, (lower_mid + upper_mid) * 0.5))


# {
#   責務: [_place_pattern: 胴の前後に模様の板を、胴の面に合わせて置きます（直立は体の前後、水平は上と下の面）]
#   処理: [1: 水平姿勢なら上の面（空を向く側）を前、下の面を後ろにし、肩の側を上の行にして置く; 2: 直立なら胴の軸から体の向きに合う面を選ぶ; 3: 前は向きの面、後ろは反対の面に、読める向きで置く]
#   引数: [torso_transform: 胴の変換; horizontal: 水平姿勢か; forward: 体の向きの単位ベクトル]
#   戻り値: [void]
# }
func _place_pattern(torso_transform: Transform3D, horizontal: bool, forward: Vector2) -> void:
	if pattern_front == null:
		return
	pattern_front.visible = true
	pattern_back.visible = true
	var across: float = torso_transform.basis.x.length()
	var height: float = torso_transform.basis.y.length()
	var depth: float = torso_transform.basis.z.length()
	var up: Vector3 = torso_transform.basis.y.normalized()
	var toward: Vector3 = torso_transform.basis.z.normalized()
	var normal: Vector3 = toward
	if horizontal:
		# 水平の胴は上の面（空を向く側）を前にする。上の行は肩の側（胴の軸の向き）
		normal = toward if toward.y >= 0.0 else -toward
	else:
		var facing: Vector3 = Vector3(forward.x, 0.0, forward.y)
		normal = toward if toward.dot(facing) >= 0.0 else -toward
	var right: Vector3 = up.cross(normal)
	var offset: Vector3 = normal * (depth * 0.5 + PATTERN_OFFSET)
	var origin: Vector3 = torso_transform.origin
	pattern_front.transform = Transform3D(Basis(right * across, up * height, normal), origin + offset)
	pattern_back.transform = Transform3D(Basis(-right * across, up * height, -normal), origin - offset)


# {
#   責務: [_place_shadow: 地面の影を姿勢に合わせます]
#   処理: [1: 水平姿勢なら体の向きに沿って横長にする; 2: 直立なら円のまま原点に置く]
#   引数: [forward: 体の向きの単位ベクトル; horizontal: 水平姿勢か]
#   戻り値: [void]
# }
func _place_shadow(forward: Vector2, horizontal: bool) -> void:
	var origin: Vector3 = Vector3(0.0, 1.2 * MatchPitchSpace.UNIT, 0.0)
	if not horizontal:
		shadow.transform = Transform3D(Basis.IDENTITY, origin)
		return
	var along: Vector3 = Vector3(forward.x, 0.0, forward.y)
	var across: Vector3 = Vector3(-forward.y, 0.0, forward.x)
	shadow.transform = Transform3D(Basis(along * SHADOW_LONG, Vector3.UP, across * SHADOW_SHORT), origin)


# {
#   責務: [_above_ground: 箱の最も低い角が地面より下に出ないように、中心の高さを上げます]
#   処理: [1: 箱の3辺（全長）のy成分の絶対値の和の半分を求める; 2: 中心の高さがそれ未満なら、その分だけ上げる]
#   引数: [basis: 箱の3辺（全長を掛けた向き）; center: 箱の中心（3D単位）]
#   戻り値: [Vector3: 地面より上に置いた中心]
#   補足: [表示だけの補正です。姿勢の点（MatchPlayerPose）は変えません。Pythonの線は平面の描画なので地面の概念が無く、この補正は差異として設計書に書きます]
# }
func _above_ground(basis: Basis, center: Vector3) -> Vector3:
	var reach: float = (absf(basis.x.y) + absf(basis.y.y) + absf(basis.z.y)) * 0.5
	return Vector3(center.x, maxf(center.y, reach), center.z)


# {
#   責務: [_unit: 長さのある向きを単位ベクトルにし、無い時は既定の向きを返します]
#   処理: [1: 長さの2乗が下限未満なら既定を返す; 2: それ以外は単位ベクトルにする]
#   引数: [vector: 向き; fallback: 既定の向き]
#   戻り値: [Vector3: 単位ベクトル]
# }
func _unit(vector: Vector3, fallback: Vector3) -> Vector3:
	return vector.normalized() if vector.length_squared() > WORLD_EPS else fallback


