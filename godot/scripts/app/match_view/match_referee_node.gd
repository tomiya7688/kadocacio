# {
#   責務: [MatchRefereeNode: 審判1人（黄色の胴・黒い短パン・脚・腕・頭・地面の影）と頭上のカードの3D部品を持ち、読み取り値の位置・歩き・カードを反映します]
#   フィールド: [shadow: 地面の影; torso: 胴; legs・arms: 左右の脚と腕; head: 頭（位置だけ動かす）; card: 頭上のカード（提示中だけ見せる）]
#   補足: [体格は選手（MatchPlayerNode・Pythonのdraw_player）と同じ寸法にします。胴の幅・高さ・奥行き、腰と肩と頭の高さ、脚と腕の太さを選手に合わせ、カードの高さだけPythonのdraw_refereeの70を使います。部品は起動時に作り、位置・向き・色だけを毎フレーム変えます。試合の状態と乱数には触れません]
# }
class_name MatchRefereeNode
extends Node3D

const SHIRT: Color = Color8(210, 229, 67)
const SHORTS: Color = Color8(28, 33, 43)
const SKIN: Color = Color8(239, 188, 143)
const HAIR: Color = Color8(91, 58, 42)
const SHADOW: Color = Color8(31, 57, 39)
const CARD_RED: Color = Color8(222, 68, 66)
const CARD_YELLOW: Color = Color8(246, 190, 49)
# 寸法（試合座標。選手のdraw_playerの値と同じです）。胴は選手の上下の幅18と22の平均を使い、頭と腕と脚の位置も選手に合わせます。
const SHADOW_RADIUS: float = 10.5
const HIP_HEIGHT: float = 16.0
const SHOULDER_HEIGHT: float = 36.0
const HEAD_HEIGHT: float = 45.0
const CARD_HEIGHT: float = 70.0
const BODY_WIDTH: float = 20.0
const BODY_DEPTH: float = 9.0
const HEAD_SIZE: float = 10.0
const CARD_SIZE: Vector2 = Vector2(8.0, 14.0)
const LIMB_WIDTH: float = 5.0 * MatchPitchSpace.PLAYER_VISUAL_SCALE
# 脚の付け根と足元、腕の付け根（肩）と手の高さ、左右の位置（選手のdraw_playerの値）。
const HIP_X: float = 5.0
const HIP_ROW: float = 17.0
const FOOT_ROW: float = 1.0
const SHOULDER_X: float = 11.0
const SHOULDER_ROW: float = 32.0
const HAND_X: float = 17.0
const HAND_ROW: float = 23.0
# 歩きの動き。歩幅は片脚の前後の量、腕は脚と逆に振ります（試合座標）。位相は試合の経過秒で進みます。
const STRIDE: float = 7.0
const ARM_SWING: float = 4.0
const WALK_RATE: float = 7.0

var shadow: MeshInstance3D
var torso: MeshInstance3D
var legs: Array[MeshInstance3D] = []
var arms: Array[MeshInstance3D] = []
var head: Node3D
var card: MeshInstance3D
var _card_surface: StandardMaterial3D


# {
#   責務: [setup: 審判の部品を作ります]
#   処理: [1: 影を作る; 2: 胴・脚・腕を単位の箱で作る; 3: 頭と髪を作る; 4: カードを提示用の板として作り、隠しておく]
#   引数: []
#   戻り値: [void]
# }
func setup() -> void:
	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = SHADOW_RADIUS * MatchPitchSpace.PLAYER_VISUAL_SCALE * MatchPitchSpace.UNIT
	disc.bottom_radius = disc.top_radius
	disc.height = 0.4 * MatchPitchSpace.UNIT
	shadow = MeshInstance3D.new()
	shadow.mesh = disc
	shadow.material_override = MatchMeshes.material(SHADOW, true)
	shadow.position.y = 1.2 * MatchPitchSpace.UNIT
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shadow)
	var shirt: Material = MatchMeshes.material(SHIRT)
	var shorts: Material = MatchMeshes.material(SHORTS)
	torso = _part(shirt)
	for index: int in 2:
		legs.append(_part(shorts))
		arms.append(_part(shirt))
	head = Node3D.new()
	add_child(head)
	MatchMeshes.box(head, Vector3.ONE * HEAD_SIZE, Vector3.ZERO, MatchMeshes.material(SKIN))
	MatchMeshes.box(head, Vector3(HEAD_SIZE + 0.4, 2.4, HEAD_SIZE + 0.4), Vector3(0, 4.0, 0), MatchMeshes.material(HAIR))
	_card_surface = MatchMeshes.material(CARD_YELLOW, true)
	_card_surface.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_card_surface.billboard_keep_scale = true
	_card_surface.no_depth_test = true
	var plate: QuadMesh = QuadMesh.new()
	plate.size = CARD_SIZE * MatchPitchSpace.UNIT
	card = MeshInstance3D.new()
	card.mesh = plate
	card.material_override = _card_surface
	card.position = Vector3(0.0, CARD_HEIGHT * MatchPitchSpace.UNIT, 0.0)
	card.visible = false
	add_child(card)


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
#   責務: [show_state: 読み取った審判の位置・歩き・カードを部品へ反映します]
#   処理: [1: 足元の位置を置く; 2: 歩いている時だけ脚と腕を位相で振る; 3: 胴・頭・脚・腕を置く; 4: 提示中で種類がある時だけカードを見せ、色を種類で変える]
#   引数: [frame: 読み取り値（referee・referee_walking・referee_active・referee_card・simulation_elapsedを使う）]
#   戻り値: [void]
# }
func show_state(frame: MatchFrame) -> void:
	position = MatchPitchSpace.to_world(frame.referee.x, frame.referee.y, 0.0)
	var phase: float = frame.simulation_elapsed * WALK_RATE
	var stride: float = sin(phase) * STRIDE if frame.referee_walking else 0.0
	var swing: float = sin(phase) * ARM_SWING if frame.referee_walking else 0.0
	var fallback: Vector3 = Vector3.FORWARD
	for index: int in 2:
		var side: float = -1.0 if index == 0 else 1.0
		var foot_z: float = stride * -side
		var hip: Vector3 = _body_point(Vector3(side * HIP_X, HIP_ROW, 0.0))
		var foot: Vector3 = _body_point(Vector3(side * HIP_X, FOOT_ROW, foot_z))
		legs[index].transform = MatchMeshes.segment_transform(hip, foot, LIMB_WIDTH * MatchPitchSpace.UNIT, fallback)
		var shoulder: Vector3 = _body_point(Vector3(side * SHOULDER_X, SHOULDER_ROW, 0.0))
		var hand: Vector3 = _body_point(Vector3(side * HAND_X, HAND_ROW, swing * side))
		arms[index].transform = MatchMeshes.segment_transform(shoulder, hand, LIMB_WIDTH * MatchPitchSpace.UNIT, fallback)
	var body_center: Vector3 = _body_point(Vector3(0.0, (HIP_HEIGHT + SHOULDER_HEIGHT) * 0.5, 0.0))
	var body_size: Vector3 = Vector3(BODY_WIDTH * _scale(), (SHOULDER_HEIGHT - HIP_HEIGHT) * _scale(), BODY_DEPTH) * MatchPitchSpace.UNIT
	torso.transform = Transform3D(Basis.from_scale(body_size), body_center)
	head.position = _body_point(Vector3(0.0, HEAD_HEIGHT, 0.0))
	_show_card(frame)


# {
#   責務: [_body_point: 選手と同じ縮尺で、審判の寸法（試合座標の高さ・左右）を3D単位の点にします]
#   処理: [1: 寸法に選手の縮尺を掛ける; 2: 試合座標の単位を掛ける]
#   引数: [point: 寸法（x＝左右、y＝高さ、z＝前後）]
#   戻り値: [Vector3: 3Dの点]
# }
func _body_point(point: Vector3) -> Vector3:
	return point * _scale() * MatchPitchSpace.UNIT


# {
#   責務: [_scale: 選手と同じ縮尺（PLAYER_VISUAL_SCALE）を返します]
#   処理: [1: 定数を返す]
#   引数: []
#   戻り値: [float: 縮尺]
# }
func _scale() -> float:
	return MatchPitchSpace.PLAYER_VISUAL_SCALE


# {
#   責務: [_show_card: 反則の提示中で種類がある時だけ、頭上のカードを見せ、色を種類で変えます]
#   処理: [1: 見せる条件を求める（提示中かつ種類が空でない）; 2: RED なら赤、それ以外は黄色にする]
#   引数: [frame: 読み取り値]
#   戻り値: [void]
# }
func _show_card(frame: MatchFrame) -> void:
	var shown: bool = frame.referee_active and not frame.referee_card.is_empty()
	card.visible = shown
	if not shown:
		return
	var color: Color = CARD_RED if frame.referee_card == "RED" else CARD_YELLOW
	if _card_surface.albedo_color != color:
		_card_surface.albedo_color = color


# {
#   責務: [card_color: 今のカードの色を返します（検査用）]
#   処理: [1: 材質の色を返す]
#   引数: []
#   戻り値: [Color: カードの色]
# }
func card_color() -> Color:
	return _card_surface.albedo_color
