# {
#   責務: [MatchMeshes: 試合の3D部品（箱・線・材質）を作る小さな生成関数です]
#   フィールド: []
#   補足: [引数の大きさと位置は試合座標の単位で、内部で3Dの縮尺へ変換します]
# }
class_name MatchMeshes
extends RefCounted


# {
#   責務: [material: 単色の材質を作ります]
#   処理: [1: 色を設定し、必要なら陰影なしにします]
#   引数: [color: 色; unshaded: 線など陰影を付けない場合true]
#   戻り値: [StandardMaterial3D: 新しい材質]
# }
static func material(color: Color, unshaded: bool = false) -> StandardMaterial3D:
	var result: StandardMaterial3D = StandardMaterial3D.new()
	result.albedo_color = color
	if unshaded:
		result.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return result


# {
#   責務: [box: 箱の部品を親へ追加します]
#   処理: [1: 大きさと位置を3Dの縮尺にします; 2: 材質を付けて追加します]
#   引数: [parent: 追加先; size: 大きさ（X・高さ・Z）; position: 中心（X・高さ・Z、親の原点基準）; surface: 材質]
#   戻り値: [MeshInstance3D: 追加した部品]
# }
static func box(parent: Node3D, size: Vector3, position: Vector3, surface: Material) -> MeshInstance3D:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size * MatchPitchSpace.UNIT
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = surface
	instance.position = position * MatchPitchSpace.UNIT
	parent.add_child(instance)
	return instance


# {
#   責務: [beam: 2点を結ぶ細い棒（線）を追加します]
#   処理: [1: 2点の中央に長さの箱を作ります; 2: 箱の長手を2点の方向へ向けます]
#   引数: [parent: 追加先; start: 始点の3D座標; end: 終点の3D座標; width: 太さ（試合座標）; surface: 材質]
#   戻り値: [MeshInstance3D: 追加した部品]
# }
static func beam(parent: Node3D, start: Vector3, end: Vector3, width: float, surface: Material) -> MeshInstance3D:
	var delta: Vector3 = end - start
	var mesh: BoxMesh = BoxMesh.new()
	var thickness: float = width * MatchPitchSpace.UNIT
	mesh.size = Vector3(thickness, thickness, delta.length())
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = surface
	var up: Vector3 = Vector3.UP if absf(delta.normalized().y) < 0.99 else Vector3.RIGHT
	instance.transform = Transform3D(Basis.looking_at(delta.normalized(), up), (start + end) * 0.5)
	parent.add_child(instance)
	return instance


# {
#   責務: [segment_transform: 単位の箱を2点を結ぶ棒として置く変換を求めます（毎フレームの位置更新に使い、部品は作りません）]
#   処理: [1: 2点の差から長手の向きを求める（長さ0なら既定の向き）; 2: 向きの3軸を作る; 3: 太さと長さを掛けて中心へ置く]
#   引数: [start: 始点（3D単位）; end: 終点（3D単位）; thickness: 太さ（3D単位）; fallback: 長さ0の時の向き]
#   戻り値: [Transform3D: 単位の箱を棒として置く変換]
# }
static func segment_transform(start: Vector3, end: Vector3, thickness: float, fallback: Vector3) -> Transform3D:
	var delta: Vector3 = end - start
	var length: float = delta.length()
	var axis_z: Vector3 = _direction(delta, fallback)
	var axis_x: Vector3 = _direction(axis_z.cross(Vector3.UP), axis_z.cross(Vector3.RIGHT))
	var axis_y: Vector3 = axis_z.cross(axis_x)
	return Transform3D(Basis(axis_x * thickness, axis_y * thickness, axis_z * length), (start + end) * 0.5)


# {
#   責務: [_direction: 長さのある向きを単位ベクトルにし、無い時は既定の向きを返します]
#   処理: [1: 長さの2乗が0に近いなら既定を返す; 2: それ以外は単位ベクトルにする]
#   引数: [vector: 向き; fallback: 既定の向き]
#   戻り値: [Vector3: 単位ベクトル]
# }
static func _direction(vector: Vector3, fallback: Vector3) -> Vector3:
	return vector.normalized() if vector.length_squared() > 1e-10 else fallback
