# {
#   責務: [MatchLimbMesh: 腕・脚の単位の箱を、模様の画素が長さ方向（付け根が上）に並び、見る人から見て読める向きに貼られるメッシュとして作ります]
#   フィールド: [_cached: 作ったメッシュ（全選手で1つを共有する）]
#   補足: [箱は1辺1の立方体（中心原点）で、局所のZ軸が長さ方向です（-Zが付け根、+Zが先）。MatchMeshes.segment_transform の置き方と一致します。模様は幅3・長さ5の画素で、見る面ごとに左右が読める向きになるよう座標を割り当てます（胸の板と同じ向き）]
# }
class_name MatchLimbMesh
extends RefCounted

static var _cached: ArrayMesh = null


# {
#   責務: [unit: 腕・脚の単位の箱のメッシュを返します（一度作ったものを全選手で共有します）]
#   処理: [1: まだ作っていなければ6面の箱を作る; 2: 作ったものを返す]
#   引数: []
#   戻り値: [ArrayMesh: 1辺1の箱（模様用の座標を持つ）]
# }
static func unit() -> ArrayMesh:
	if _cached == null:
		_cached = _build()
	return _cached


# {
#   責務: [uv_for: 箱の表面の点に対する模様の座標を求めます]
#   処理: [1: 長さ方向（Z）を縦にし、付け根（-Z）を上（v=0）にする; 2: 側面は、面の外向きに見た時に見る人から左が u=0 になるよう横の座標を選ぶ; 3: 先端と付け根の面は x と y で割り当てる]
#   引数: [point: 表面の点（局所。-0.5から0.5）; normal: その面の外向きの単位ベクトル]
#   戻り値: [Vector2: 模様の座標（0から1）]
# }
static func uv_for(point: Vector3, normal: Vector3) -> Vector2:
	var v: float = point.z + 0.5
	if absf(normal.x) > 0.5:
		return Vector2(0.5 - point.y if normal.x > 0.0 else point.y + 0.5, v)
	if absf(normal.y) > 0.5:
		return Vector2(point.x + 0.5 if normal.y > 0.0 else 0.5 - point.x, v)
	return Vector2(point.x + 0.5, point.y + 0.5)


# {
#   責務: [_build: 1辺1の箱を6面の三角形として組み立てます]
#   処理: [1: 軸ごとに正と負の面を作る; 2: 四隅に模様の座標を付ける; 3: 外から見て表になる巻き方（Godotの表）に揃える]
#   引数: []
#   戻り値: [ArrayMesh: 組み立てた箱]
# }
static func _build() -> ArrayMesh:
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var axes: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	for axis_index: int in 3:
		var first: Vector3 = axes[(axis_index + 1) % 3]
		var second: Vector3 = axes[(axis_index + 2) % 3]
		for sign_value: float in [-1.0, 1.0]:
			var normal: Vector3 = axes[axis_index] * sign_value
			var corners: Array[Vector3] = []
			for corner: Vector2 in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
				corners.append(normal * 0.5 + first * corner.x + second * corner.y)
			# 外から見て表になるかを、最初の三角形の巻きで判定します（Godotの表は時計回り）。
			var flip: bool = (corners[1] - corners[0]).cross(corners[2] - corners[0]).dot(normal) > 0.0
			var order: Array = [0, 2, 1, 0, 3, 2] if flip else [0, 1, 2, 0, 2, 3]
			for index: int in order:
				var point: Vector3 = corners[index]
				tool.set_normal(normal)
				tool.set_uv(uv_for(point, normal))
				tool.add_vertex(point)
	return tool.commit()
