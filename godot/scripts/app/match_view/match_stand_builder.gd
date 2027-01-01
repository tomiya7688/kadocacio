# {
#   責務: [MatchStandBuilder: ピッチの奥の観客席（段・屋根・支柱）と両端の観客席の3D部品を組み立てます]
#   フィールド: [CONCRETE_A・CONCRETE_B: 段の色; SEAT_COLOR: 座席の背の色; ROOF_COLOR: 屋根の色; PILLAR_COLOR: 支柱の色; PILLAR_SPACING: 支柱の間隔（試合座標）]
#   補足: [寸法は MatchStandLayout の値に合わせます。観客の人形は MatchCrowdView が置き、ここは建物だけを作ります]
# }
class_name MatchStandBuilder
extends RefCounted

const CONCRETE_A: Color = Color(0.204, 0.247, 0.302)
const CONCRETE_B: Color = Color(0.231, 0.278, 0.337)
const SEAT_COLOR: Color = Color(0.157, 0.259, 0.361)
const ROOF_COLOR: Color = Color(0.118, 0.161, 0.212)
const PILLAR_COLOR: Color = Color(0.267, 0.314, 0.369)
const PILLAR_SPACING: float = 420.0
const PILLAR_WIDTH: float = 18.0
const ROOF_THICKNESS: float = 14.0
const ROOF_TILT_DEGREES: float = 10.0


# {
#   責務: [build: 奥の観客席の段・座席の背・屋根・支柱と、両端の低い段を作ります]
#   処理: [1: 段ごとに箱を置きます; 2: 座席の背の帯を段の前に置きます; 3: 屋根と支柱を置きます; 4: 両端の段を置きます]
#   引数: []
#   戻り値: [Node3D: 観客席の親ノード]
# }
static func build() -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Stands"
	_tiers(root)
	_roof(root)
	_ends(root)
	return root


# {
#   責務: [_tiers: 奥の観客席の段と座席の背の帯を置きます]
#   処理: [1: 列ごとに、床から天端までの箱（段）を置きます; 2: 段の前縁に座席の背の帯を置きます]
#   引数: [root: 追加先]
#   戻り値: [void]
# }
static func _tiers(root: Node3D) -> void:
	var span: Vector2 = MatchStandLayout.stand_span()
	var length: float = span.y - span.x
	var seat_surface: Material = MatchMeshes.material(SEAT_COLOR)
	for row: int in MatchStandLayout.ROW_COUNT:
		var top: float = MatchStandLayout.row_top(row)
		var front: float = MatchStandLayout.stand_front_z() - float(row) * MatchStandLayout.ROW_DEPTH * MatchPitchSpace.UNIT
		var surface: Material = MatchMeshes.material(CONCRETE_A if row % 2 == 0 else CONCRETE_B)
		var tread: MeshInstance3D = block(root, Vector3(length, top, MatchStandLayout.ROW_DEPTH * MatchPitchSpace.UNIT),
			Vector3((span.x + span.y) * 0.5, top * 0.5, front - MatchStandLayout.ROW_DEPTH * MatchPitchSpace.UNIT * 0.5), surface)
		tread.name = "Tier%d" % row
		var back_rail: MeshInstance3D = block(root, Vector3(length, 0.02, 0.08),
			Vector3((span.x + span.y) * 0.5, top + 0.01, front - 0.04), seat_surface)
		back_rail.name = "Step%d" % row
	var crown: float = MatchStandLayout.row_top(MatchStandLayout.ROW_COUNT - 1)
	var rail: MeshInstance3D = block(root, Vector3(length, 0.12, 0.25),
		Vector3((span.x + span.y) * 0.5, crown + 0.06, MatchStandLayout.stand_front_z()), MatchMeshes.material(PILLAR_COLOR))
	rail.name = "CrownRail"


# {
#   責務: [_roof: 奥の観客席の屋根を傾けて置き、支柱で支えます]
#   処理: [1: 傾いた屋根の箱を置きます; 2: 屋根の下へ一定間隔で支柱を立てます]
#   引数: [root: 追加先]
#   戻り値: [void]
# }
static func _roof(root: Node3D) -> void:
	var span: Vector2 = MatchStandLayout.stand_span()
	var length: float = span.y - span.x
	var front_z: float = MatchStandLayout.stand_front_z()
	var back_z: float = MatchStandLayout.stand_back_z()
	var depth: float = absf(front_z - back_z)
	var height: float = MatchStandLayout.row_top(MatchStandLayout.ROW_COUNT - 1) + 0.7
	var roof: MeshInstance3D = block(root, Vector3(length, ROOF_THICKNESS * MatchPitchSpace.UNIT, depth + 0.6),
		Vector3((span.x + span.y) * 0.5, height, (front_z + back_z) * 0.5), MatchMeshes.material(ROOF_COLOR))
	roof.name = "Roof"
	roof.rotation_degrees = Vector3(-ROOF_TILT_DEGREES, 0, 0)
	var pillar_count: int = int(length / (PILLAR_SPACING * MatchPitchSpace.UNIT)) + 1
	var pillar_surface: Material = MatchMeshes.material(PILLAR_COLOR)
	for index: int in pillar_count + 1:
		var x: float = span.x + float(index) * (length / float(pillar_count))
		var pillar: MeshInstance3D = block(root, Vector3(PILLAR_WIDTH * MatchPitchSpace.UNIT, height, PILLAR_WIDTH * MatchPitchSpace.UNIT),
			Vector3(x, height * 0.5, front_z - 0.25), pillar_surface)
		pillar.name = "Pillar%d" % index


# {
#   責務: [_ends: ゴール裏の両端に低い観客席の段を置きます]
#   処理: [1: ピッチの左右の外側に、奥行きの短い段を置きます; 2: 縦方向はピッチの縁より余白分だけ長くします]
#   引数: [root: 追加先]
#   戻り値: [void]
# }
static func _ends(root: Node3D) -> void:
	var area: Rect2 = MatchPitchSpace.field()
	var depth: float = MatchStandLayout.ROW_DEPTH * 4.0 * MatchPitchSpace.UNIT
	var height: float = MatchStandLayout.row_top(3)
	var span: float = (area.size.y + MatchStandLayout.STAND_EDGE * 2.0) * MatchPitchSpace.UNIT
	var center: Vector3 = MatchPitchSpace.to_world(area.get_center().x, area.get_center().y, 0.0)
	for side: float in [-1.0, 1.0]:
		var x: float = MatchPitchSpace.to_world(area.get_center().x + side * (area.size.x * 0.5 + MatchStandLayout.GAP + 120.0), 0.0, 0.0).x
		var block: MeshInstance3D = block(root, Vector3(depth, height, span), Vector3(x, height * 0.5, center.z),
			MatchMeshes.material(CONCRETE_A))
		block.name = "EndStand%s" % ("L" if side < 0.0 else "R")


# {
#   責務: [block: 3D座標（メートル）で指定した箱を親へ追加します。観客席と照明の部品で共有します]
#   処理: [1: 大きさを指定の値のまま箱にします; 2: 中心の位置と材質を付けて追加します]
#   引数: [parent: 追加先; size: 大きさ（メートル）; center: 中心の3D座標; surface: 材質]
#   戻り値: [MeshInstance3D: 追加した部品]
# }
static func block(parent: Node3D, size: Vector3, center: Vector3, surface: Material) -> MeshInstance3D:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = surface
	instance.position = center
	parent.add_child(instance)
	return instance
