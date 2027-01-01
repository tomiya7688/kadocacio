# {
#   責務: [MatchStandBuilder: ピッチの奥の観客席（段・座席の背・屋根・支柱）と両端の段（手すり付き）の3D部品を組み立てます]
#   フィールド: [CONCRETE_A・CONCRETE_B: 段の色; SEAT_COLOR: 座席の背の色; ROOF_COLOR: 屋根の色; RAIL_COLOR: 支柱と手すりの色; PILLAR_WIDTH: 支柱の太さ（試合座標）; ROOF_TILT_DEGREES: 屋根の傾き]
#   補足: [寸法は MatchStandLayout の値に合わせます。観客の人形は MatchCrowdView が置きます。建物は MatchBoxBatch で1つのメッシュにまとめ、描画呼出しを増やしません。支柱は観客の後ろ（屋根の下の奥）に置き、観客の前に立たないようにします]
# }
class_name MatchStandBuilder
extends RefCounted

const CONCRETE_A: Color = Color(0.204, 0.247, 0.302)
const CONCRETE_B: Color = Color(0.231, 0.278, 0.337)
const SEAT_COLOR: Color = Color(0.157, 0.259, 0.361)
const ROOF_COLOR: Color = Color(0.118, 0.161, 0.212)
const RAIL_COLOR: Color = Color(0.45, 0.49, 0.53)
const PILLAR_SPACING: float = 420.0
# 支柱の太さ（試合座標）。以前の18から細くし、観客の見通しを確保します。
const PILLAR_WIDTH: float = 8.0
const ROOF_THICKNESS: float = 14.0
const ROOF_TILT_DEGREES: float = 10.0
const ROOF_LIFT: float = 0.7
# 両端の段の段数と、段の奥行き（1段は列の奥行きと同じ）。手すりの高さと太さは段の天端からの値（メートル）。
const END_STEPS: int = 4
const END_RAIL_HEIGHT: float = 0.5
const END_RAIL_WIDTH: float = 0.04
const TREAD_BACK_RAIL_DEPTH: float = 0.08
const TREAD_BACK_RAIL_HEIGHT: float = 0.02


# {
#   責務: [build: 奥の観客席の段・座席の背・屋根・支柱と、両端の段・手すりを1つのメッシュにまとめて作ります]
#   処理: [1: 奥の段の箱を集める; 2: 屋根と支柱を集める; 3: 両端の段と手すりを集める; 4: まとめて1つの部品にして親へ入れる]
#   引数: []
#   戻り値: [Node3D: 観客席の親ノード]
# }
static func build() -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Stands"
	var batch: MatchBoxBatch = MatchBoxBatch.new()
	_tiers(batch)
	_roof(batch)
	_ends(batch)
	root.add_child(batch.build("StandMass"))
	return root


# {
#   責務: [_tiers: 奥の観客席の段と座席の背の帯を集めます]
#   処理: [1: 列ごとに、床から天端までの箱（段）を入れる（列で色を交互にし、蹴上げの面を陰影で見せる）; 2: 段の前縁に座席の背の帯を入れる; 3: 最前列の上に縁の手すりを入れる]
#   引数: [batch: 追加先]
#   戻り値: [void]
# }
static func _tiers(batch: MatchBoxBatch) -> void:
	var span: Vector2 = MatchStandLayout.stand_span()
	var length: float = span.y - span.x
	var mid_x: float = (span.x + span.y) * 0.5
	var depth: float = MatchStandLayout.ROW_DEPTH * MatchPitchSpace.UNIT
	for row: int in MatchStandLayout.ROW_COUNT:
		var top: float = MatchStandLayout.row_top(row)
		var front: float = MatchStandLayout.stand_front_z() - float(row) * depth
		var color: Color = CONCRETE_A if row % 2 == 0 else CONCRETE_B
		batch.add_box(Vector3(length, top, depth), Vector3(mid_x, top * 0.5, front - depth * 0.5), color)
		batch.add_box(Vector3(length, TREAD_BACK_RAIL_HEIGHT, TREAD_BACK_RAIL_DEPTH),
			Vector3(mid_x, top + TREAD_BACK_RAIL_HEIGHT * 0.5, front - TREAD_BACK_RAIL_DEPTH * 0.5), SEAT_COLOR)
	var crown: float = MatchStandLayout.row_top(MatchStandLayout.ROW_COUNT - 1)
	batch.add_box(Vector3(length, 0.12, 0.25), Vector3(mid_x, crown + 0.06, MatchStandLayout.stand_front_z()), RAIL_COLOR)


# {
#   責務: [_roof: 奥の観客席の屋根を傾けて集め、その奥に支柱を立てます]
#   処理: [1: 傾いた屋根の箱を入れる; 2: 支柱を一定間隔で、観客の後ろ（屋根の奥の端）に置く; 3: 支柱の高さは屋根の裏側の高さまでにする]
#   引数: [batch: 追加先]
#   戻り値: [void]
# }
static func _roof(batch: MatchBoxBatch) -> void:
	var span: Vector2 = MatchStandLayout.stand_span()
	var length: float = span.y - span.x
	var front_z: float = MatchStandLayout.stand_front_z()
	var back_z: float = MatchStandLayout.stand_back_z()
	var center_z: float = (front_z + back_z) * 0.5
	var depth: float = absf(front_z - back_z)
	var height: float = MatchStandLayout.row_top(MatchStandLayout.ROW_COUNT - 1) + ROOF_LIFT
	var tilt: Basis = Basis(Vector3.RIGHT, deg_to_rad(-ROOF_TILT_DEGREES))
	var thickness: float = ROOF_THICKNESS * MatchPitchSpace.UNIT
	batch.add_box(Vector3(length, thickness, depth + 0.6), Vector3((span.x + span.y) * 0.5, height, center_z), ROOF_COLOR, tilt)
	var pillar_count: int = int(length / (PILLAR_SPACING * MatchPitchSpace.UNIT)) + 1
	var width: float = PILLAR_WIDTH * MatchPitchSpace.UNIT
	var pillar_z: float = back_z - width * 0.5
	var top: float = _roof_underside(height, thickness, center_z, pillar_z)
	for index: int in pillar_count + 1:
		var x: float = span.x + float(index) * (length / float(pillar_count))
		batch.add_box(Vector3(width, top, width), Vector3(x, top * 0.5, pillar_z), RAIL_COLOR)


# {
#   責務: [_roof_underside: 傾いた屋根の裏側の高さを、指定の奥行きで求めます]
#   処理: [1: 屋根の中心から裏側の角へのずれを、傾きの回転で求める; 2: 中心の高さに加えて返す]
#   引数: [height: 屋根の中心の高さ; thickness: 屋根の厚さ; center_z: 屋根の中心の奥行き; z: 求める奥行き]
#   戻り値: [float: 裏側の高さ（メートル）]
# }
static func _roof_underside(height: float, thickness: float, center_z: float, z: float) -> float:
	var angle: float = deg_to_rad(-ROOF_TILT_DEGREES)
	return height - thickness * 0.5 * cos(angle) - (z - center_z) * sin(angle)


# {
#   責務: [_ends: ゴール裏の両端に、手すり付きの低い段を集めます]
#   処理: [1: ピッチの左右の外側に、段を外へ向かって1段ずつ高くする; 2: 各段の内側の縁に手すりを置く]
#   引数: [batch: 追加先]
#   戻り値: [void]
# }
static func _ends(batch: MatchBoxBatch) -> void:
	var area: Rect2 = MatchPitchSpace.field()
	var step_depth: float = MatchStandLayout.ROW_DEPTH * MatchPitchSpace.UNIT
	var span: float = (area.size.y + MatchStandLayout.STAND_EDGE * 2.0) * MatchPitchSpace.UNIT
	var center_z: float = MatchPitchSpace.to_world(0.0, area.get_center().y, 0.0).z
	for side: float in [-1.0, 1.0]:
		var inner_x: float = MatchPitchSpace.to_world(area.get_center().x + side * (area.size.x * 0.5 + MatchStandLayout.GAP), 0.0, 0.0).x
		for step: int in END_STEPS:
			var top: float = MatchStandLayout.row_top(step)
			var edge_x: float = inner_x + side * float(step) * step_depth
			var color: Color = CONCRETE_A if step % 2 == 0 else CONCRETE_B
			batch.add_box(Vector3(step_depth, top, span), Vector3(edge_x + side * step_depth * 0.5, top * 0.5, center_z), color)
			batch.add_box(Vector3(END_RAIL_WIDTH, END_RAIL_WIDTH, span), Vector3(edge_x, top + END_RAIL_HEIGHT, center_z), RAIL_COLOR)


# {
#   責務: [block: 3D座標（メートル）で指定した箱を親へ追加します。観客の人形と照明の部品で使います]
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
