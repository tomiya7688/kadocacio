# {
#   責務: [MatchPlayerNode: 四角い選手1人（脚・胴・腕・頭・縦線の目・背番号・影）の3D部品を持ち、読み取り値を反映します]
#   フィールド: [body: 進行方向へ回る胴と脚と腕; head: 常にカメラ側を向く頭と目; number_label: 背番号; shadow: 地面の影; owner_label: 保持者の頭上の名前と行動; stamina_back・stamina_fill: 保持者の体力バーの背景と中身]
#   補足: [寸法はPythonのdraw_playerの値にPLAYER_VISUAL_SCALEを掛けたものです。歩行や蹴りの動作は未実装です。名前・行動・体力バーはボール保持者の時だけ表示します（Pythonのdraw_player_labelと同じ位置の考え方）]
# }
class_name MatchPlayerNode
extends Node3D

const SKIN: Color = Color(0.937, 0.737, 0.561)
const HAIR: Color = Color(0.357, 0.227, 0.165)
const EYE: Color = Color(0.11, 0.129, 0.169)
const MOVING_SPEED: float = 4.0
const HEAD_SIZE: float = 10.0
const HEAD_HEIGHT: float = 32.4
# 保持者の頭上の文字の高さ（試合座標。Pythonのdraw_player_labelの63に縮尺を掛けたもの）。
const OWNER_LABEL_HEIGHT: float = 63.0 * MatchPitchSpace.PLAYER_VISUAL_SCALE * MatchPitchSpace.UNIT
# 体力バーの幅と高さ（試合座標）と、文字の下からバーまでの距離（試合座標）。
const STAMINA_BAR_WIDTH: float = 48.0
const STAMINA_BAR_HEIGHT: float = 5.0
const STAMINA_BAR_GAP: float = 9.0

var body: Node3D
var head: Node3D
var number_label: Label3D
var shadow: MeshInstance3D
var owner_label: Label3D
var stamina_back: MeshInstance3D
var stamina_fill: MeshInstance3D


# {
#   責務: [setup: チームの色で選手の部品を作ります]
#   処理: [1: 影を作ります; 2: 脚・胴・腕を作ります; 3: 頭と縦線の目を作ります; 4: 背番号を作ります]
#   引数: [primary: 胴と腕の色; secondary: 脚の色; number_color: 背番号の色]
#   戻り値: [void]
# }
func setup(primary: Color, secondary: Color, number_color: Color) -> void:
	var scale_factor: float = MatchPitchSpace.PLAYER_VISUAL_SCALE
	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = 10.5 * scale_factor * MatchPitchSpace.UNIT
	disc.bottom_radius = disc.top_radius
	disc.height = 0.4 * MatchPitchSpace.UNIT
	shadow = MeshInstance3D.new()
	shadow.mesh = disc
	shadow.material_override = MatchMeshes.material(Color(0.078, 0.176, 0.114), true)
	shadow.position.y = 1.2 * MatchPitchSpace.UNIT
	add_child(shadow)
	body = Node3D.new()
	add_child(body)
	var shirt: Material = MatchMeshes.material(primary)
	var shorts: Material = MatchMeshes.material(secondary)
	for side: float in [-1.0, 1.0]:
		MatchMeshes.box(body, Vector3(4.0, 12.0, 4.0), Vector3(0, 6.5, side * 3.6), shorts)
		MatchMeshes.box(body, Vector3(3.6, 12.0, 3.6), Vector3(0, 19.0, side * 10.0), shirt)
	MatchMeshes.box(body, Vector3(9.0, 15.0, 15.0), Vector3(0, 19.0, 0), shirt)
	head = Node3D.new()
	add_child(head)
	MatchMeshes.box(head, Vector3.ONE * HEAD_SIZE, Vector3(0, HEAD_HEIGHT, 0), MatchMeshes.material(SKIN))
	MatchMeshes.box(head, Vector3(HEAD_SIZE + 0.4, 2.4, HEAD_SIZE + 0.4), Vector3(0, HEAD_HEIGHT + 4.0, 0), MatchMeshes.material(HAIR))
	var eye: Material = MatchMeshes.material(EYE, true)
	for side: float in [-1.0, 1.0]:
		MatchMeshes.box(head, Vector3(1.2, 3.6, 0.6), Vector3(side * 2.2, HEAD_HEIGHT - 0.5, HEAD_SIZE / 2.0 + 0.2), eye)
	number_label = Label3D.new()
	number_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	number_label.no_depth_test = true
	number_label.font_size = 48
	number_label.outline_size = 8
	number_label.outline_modulate = EYE if number_color.get_luminance() > 0.5 else Color.WHITE
	number_label.pixel_size = 10.0 * MatchPitchSpace.UNIT / 48.0
	number_label.modulate = number_color
	number_label.position.y = 19.0 * MatchPitchSpace.UNIT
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
	add_child(owner_label)
	stamina_back = _add_stamina_bar(Color8(28, 33, 43), 0)
	stamina_fill = _add_stamina_bar(Color8(73, 190, 103), 1)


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
#   責務: [show_state: 読み取った選手の位置・向き・背番号を反映します]
#   処理: [1: 退場なら隠します; 2: 足元の位置とジャンプの高さを反映します; 3: 移動中は速度、停止中は攻撃方向へ胴を向けます; 4: ボール保持者だけ頭上の名前・行動と体力バーを出します]
#   引数: [player: 選手の読み取り値]
#   戻り値: [void]
# }
func show_state(player: MatchFramePlayer) -> void:
	visible = not player.sent_off
	position = MatchPitchSpace.to_world(player.position.x, player.position.y, 0.0)
	var lift: float = player.position.z * MatchPitchSpace.UNIT
	body.position.y = lift
	head.position.y = lift
	number_label.position.y = 19.0 * MatchPitchSpace.UNIT + lift
	number_label.text = str(player.number)
	var forward: Vector2 = player.velocity if player.velocity.length() > MOVING_SPEED else Vector2(player.direction, 0)
	body.rotation.y = atan2(-forward.y, forward.x)
	var shown: bool = player.owner and not player.sent_off
	owner_label.visible = shown
	stamina_back.visible = shown
	if not shown:
		stamina_fill.visible = false
		return
	owner_label.position.y = OWNER_LABEL_HEIGHT + lift
	owner_label.text = MatchOwnerLabel.text(player.name, player.action_label)
	var bar_height: float = OWNER_LABEL_HEIGHT - STAMINA_BAR_GAP * MatchPitchSpace.UNIT + lift
	var ratio: float = clampf(player.stamina_ratio, 0.0, 1.0)
	stamina_fill.visible = ratio > 0.0
	var half_width: float = STAMINA_BAR_WIDTH * 0.5 * MatchPitchSpace.UNIT
	stamina_back.position = Vector3(0.0, bar_height, 0.0)
	stamina_fill.position = Vector3(-half_width * (1.0 - ratio), bar_height, 0.0)
	stamina_fill.scale = Vector3(ratio, 1.0, 1.0)
	(stamina_fill.material_override as StandardMaterial3D).albedo_color = MatchOwnerLabel.stamina_color(ratio)
