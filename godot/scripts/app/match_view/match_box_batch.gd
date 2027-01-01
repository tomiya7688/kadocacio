# {
#   責務: [MatchBoxBatch: 同じ材質の箱を1つのメッシュにまとめ、描画呼出しを1回にします（観客席の建物の部品で使います）]
#   フィールド: [_vertices・_normals・_colors: 三角形の頂点・法線・色（頂点色を材質の色に使う）]
#   補足: [箱の寸法と位置はメートルで渡します。面ごとの法線を持つため、段の上面と蹴上げの面で陰影が変わります。生成は起動時だけで、毎フレームは作りません]
# }
class_name MatchBoxBatch
extends RefCounted

var _vertices: PackedVector3Array = PackedVector3Array()
var _normals: PackedVector3Array = PackedVector3Array()
var _colors: PackedColorArray = PackedColorArray()


# {
#   責務: [add_box: 箱を1つ、頂点の列へ追加します]
#   処理: [1: 6面それぞれについて、接線の2軸から4隅を作る; 2: 寸法と回転を掛けて位置を求める; 3: 2つの三角形にし、面の外向きに向くように頂点の順を揃える]
#   引数: [size: 大きさ（メートル）; center: 中心（メートル）; color: 頂点色; basis: 回転（省略時は回転なし）]
#   戻り値: [void]
# }
func add_box(size: Vector3, center: Vector3, color: Color, basis: Basis = Basis.IDENTITY) -> void:
	for normal: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
		var side_a: Vector3 = normal.cross(Vector3.UP) if absf(normal.y) < 0.9 else normal.cross(Vector3.RIGHT)
		var side_b: Vector3 = normal.cross(side_a)
		var corners: Array[Vector3] = [
			normal * 0.5 - side_a * 0.5 - side_b * 0.5,
			normal * 0.5 + side_a * 0.5 - side_b * 0.5,
			normal * 0.5 + side_a * 0.5 + side_b * 0.5,
			normal * 0.5 - side_a * 0.5 + side_b * 0.5,
		]
		var world_normal: Vector3 = (basis * normal).normalized()
		var points: Array[Vector3] = []
		for corner: Vector3 in corners:
			points.append(center + basis * (corner * size))
		_add_triangle(points[0], points[1], points[2], world_normal, color)
		_add_triangle(points[0], points[2], points[3], world_normal, color)


# {
#   責務: [_add_triangle: 三角形を1つ、法線の向きに合う頂点の順で追加します]
#   処理: [1: 頂点の順から求めた面の向きが法線と逆なら2つ目と3つ目を入れ替える; 2: 3頂点へ法線と色を付ける]
#   引数: [a: 頂点1; b: 頂点2; c: 頂点3; normal: 面の法線; color: 頂点色]
#   戻り値: [void]
# }
func _add_triangle(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, color: Color) -> void:
	var order: Array[Vector3] = [a, b, c]
	# 描画の表面（時計回り）と法線が合うように、頂点の順を揃えます。
	if (b - a).cross(c - a).dot(normal) > 0.0:
		order = [a, c, b]
	for point: Vector3 in order:
		_vertices.append(point)
		_normals.append(normal)
		_colors.append(color)


# {
#   責務: [triangle_count: 追加済みの三角形の数を返します（検査用）]
#   処理: [1: 頂点数を3で割る]
#   引数: []
#   戻り値: [int: 三角形の数]
# }
func triangle_count() -> int:
	return _vertices.size() / 3


# {
#   責務: [build: 追加した箱を1つのメッシュにし、親の下に置く部品を作ります]
#   処理: [1: 頂点・法線・色の配列から面を1つ作る; 2: 頂点色を色として使う材質を付ける（陰影の有無と粗さは引数で選ぶ）]
#   引数: [part_name: 部品の名前; unshaded: 線など陰影を付けない時 true（既定は陰影あり）; roughness: 陰影ありの時の粗さ（既定はスタンドの0.9）]
#   戻り値: [MeshInstance3D: 1回で描く部品（箱が無い時は空の面）]
# }
func build(part_name: String, unshaded: bool = false, roughness: float = 0.9) -> MeshInstance3D:
	var mesh: ArrayMesh = ArrayMesh.new()
	if not _vertices.is_empty():
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _vertices
		arrays[Mesh.ARRAY_NORMAL] = _normals
		arrays[Mesh.ARRAY_COLOR] = _colors
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var surface: StandardMaterial3D = StandardMaterial3D.new()
	surface.vertex_color_use_as_albedo = true
	surface.roughness = roughness
	if unshaded:
		surface.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.name = part_name
	instance.mesh = mesh
	instance.material_override = surface
	return instance
