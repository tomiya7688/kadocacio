# {
#   責務: [MatchPitchBuilder: ピッチの芝・ライン・両ゴールの3D部品を組み立てます]
#   フィールド: []
#   補足: [寸法と芝の色はPythonのrendering.py（draw_turf・draw_pitch・draw_goal）と同じです。線の太さはPythonの画素幅を試合座標へ換算した値です。部品は材質の種類ごとに MatchBoxBatch で1つのメッシュにまとめ、描画呼出しを減らします（芝と外周は陰影あり、線とゴールは陰影なしの頂点色）。地面の部品は影を落としません]
# }
class_name MatchPitchBuilder
extends RefCounted

const LINE_COLOR: Color = Color(0.91, 0.937, 0.855)
const FRAME_COLOR: Color = Color(0.937, 0.949, 0.914)
const NET_COLOR: Color = Color(0.69, 0.773, 0.757)
const BORDER_COLOR: Color = Color(0.098, 0.349, 0.263)
const BORDER: float = 16.0
const LINE_Y: float = 0.8
const TURF_BANDS: Array = [
	[Color8(40, 132, 88), Color8(34, 123, 82)], [Color8(43, 137, 90), Color8(37, 128, 84)],
	[Color8(46, 141, 92), Color8(40, 132, 86)], [Color8(48, 143, 93), Color8(42, 134, 87)],
	[Color8(47, 142, 92), Color8(41, 133, 86)], [Color8(45, 139, 90), Color8(39, 130, 84)],
	[Color8(42, 136, 88), Color8(36, 127, 82)], [Color8(39, 133, 86), Color8(33, 124, 80)],
]
const TURF_COLUMNS: int = 12


# {
#   責務: [build: ピッチ一式を作ります]
#   処理: [1: 外周と芝を1つのメッシュにします; 2: ラインと円と点を1つのメッシュにします; 3: 両ゴールをそれぞれ1つのメッシュにします]
#   引数: []
#   戻り値: [Node3D: ピッチの親ノード。子はGoalHome・GoalAwayを含みます]
# }
static func build() -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Pitch"
	root.add_child(_turf())
	root.add_child(_lines())
	var area: Rect2 = MatchPitchSpace.field()
	root.add_child(_goal("GoalHome", area.position.x, -MatchPitchSpace.GOAL_DEPTH))
	root.add_child(_goal("GoalAway", area.end.x, MatchPitchSpace.GOAL_DEPTH))
	return root


# {
#   責務: [_box: 箱を1つ、試合座標の寸法と位置でバッチへ追加します]
#   処理: [1: 寸法と位置を試合座標から3D単位へ変える; 2: バッチへ色付きの箱として追加する]
#   引数: [batch: 追加先; size: 大きさ（試合座標・X・高さ・Z）; position: 中心（試合座標・X・高さ・Z）; color: 頂点色]
#   戻り値: [void]
# }
static func _box(batch: MatchBoxBatch, size: Vector3, position: Vector3, color: Color) -> void:
	batch.add_box(size * MatchPitchSpace.UNIT, position * MatchPitchSpace.UNIT, color)


# {
#   責務: [_turf: 外周と刈り目の芝を1つのメッシュにします]
#   処理: [1: 外周の板を1つ入れる; 2: 12列×8段の色違いの板を入れる; 3: 陰影ありの1つのメッシュにし、影は落とさない]
#   引数: []
#   戻り値: [MeshInstance3D: 芝と外周の部品]
# }
static func _turf() -> MeshInstance3D:
	var batch: MatchBoxBatch = MatchBoxBatch.new()
	var area: Rect2 = MatchPitchSpace.field()
	var center: Vector2 = area.get_center()
	_box(batch, Vector3(area.size.x + BORDER * 2, 1.0, area.size.y + BORDER * 2), Vector3(0, -2.0, 0), BORDER_COLOR)
	var cell: Vector2 = Vector2(area.size.x / TURF_COLUMNS, area.size.y / TURF_BANDS.size())
	for row: int in TURF_BANDS.size():
		var colors: Array = TURF_BANDS[row] as Array
		for column: int in TURF_COLUMNS:
			var color: Color = colors[column % 2] as Color
			var middle: Vector2 = area.position + cell * Vector2(column + 0.5, row + 0.5) - center
			_box(batch, Vector3(cell.x, 1.0, cell.y), Vector3(middle.x, -0.5, middle.y), color)
	var mesh: MeshInstance3D = batch.build("Turf", false, 1.0)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mesh


# {
#   責務: [_lines: 競技の線・センターサークル・点を1つのメッシュにします]
#   処理: [1: 外周と中央線を引きます; 2: 円を36分割で引きます; 3: ペナルティ区域とゴール区域と点を置きます; 4: 陰影なしの1つのメッシュにし、影は落とさない]
#   引数: []
#   戻り値: [MeshInstance3D: 線と点の部品]
# }
static func _lines() -> MeshInstance3D:
	var batch: MatchBoxBatch = MatchBoxBatch.new()
	var area: Rect2 = MatchPitchSpace.field()
	var center: Vector2 = area.get_center()
	_outline(batch, area, 5.0, LINE_COLOR)
	_line(batch, Vector2(center.x, area.position.y), Vector2(center.x, area.end.y), 5.0, LINE_COLOR)
	for index: int in 36:
		var from: float = index / 36.0 * TAU
		var to: float = (index + 1) / 36.0 * TAU
		_line(batch, center + Vector2.from_angle(from) * MatchPitchSpace.CENTER_CIRCLE_RADIUS,
			center + Vector2.from_angle(to) * MatchPitchSpace.CENTER_CIRCLE_RADIUS, 5.0, LINE_COLOR)
	_spot(batch, center, 8.0, LINE_COLOR)
	for side: Array in [[area.position.x, 1.0], [area.end.x, -1.0]]:
		var edge: float = side[0] as float
		var inward: float = side[1] as float
		for box_size: Array in [[MatchPitchSpace.PENALTY_AREA_DEPTH, MatchPitchSpace.PENALTY_AREA_WIDTH, 5.0],
				[MatchPitchSpace.GOAL_AREA_DEPTH, MatchPitchSpace.GOAL_AREA_WIDTH, 3.5]]:
			var far: float = edge + inward * (box_size[0] as float)
			var half: float = (box_size[1] as float) / 2.0
			var width: float = box_size[2] as float
			_line(batch, Vector2(edge, center.y - half), Vector2(far, center.y - half), width, LINE_COLOR)
			_line(batch, Vector2(far, center.y - half), Vector2(far, center.y + half), width, LINE_COLOR)
			_line(batch, Vector2(far, center.y + half), Vector2(edge, center.y + half), width, LINE_COLOR)
		_spot(batch, Vector2(edge + inward * MatchPitchSpace.PENALTY_SPOT_DISTANCE, center.y), 7.0, LINE_COLOR)
	var mesh: MeshInstance3D = batch.build("Lines", true)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mesh


# {
#   責務: [_outline: 矩形の4辺を線で引きます]
#   処理: [1: 角を順に結びます]
#   引数: [batch: 追加先; area: 矩形; width: 太さ; color: 頂点色]
#   戻り値: [void]
# }
static func _outline(batch: MatchBoxBatch, area: Rect2, width: float, color: Color) -> void:
	var corners: Array[Vector2] = [area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)]
	for index: int in 4:
		_line(batch, corners[index], corners[(index + 1) % 4], width, color)


# {
#   責務: [_line: 地面の上の線を1本引きます]
#   処理: [1: 2点を3D座標へ変換して棒を追加します]
#   引数: [batch: 追加先; start: 始点; end: 終点; width: 太さ; color: 頂点色]
#   戻り値: [void]
# }
static func _line(batch: MatchBoxBatch, start: Vector2, end: Vector2, width: float, color: Color) -> void:
	_beam(batch, MatchPitchSpace.to_world(start.x, start.y, LINE_Y), MatchPitchSpace.to_world(end.x, end.y, LINE_Y), width, color)


# {
#   責務: [_spot: 地面の上の点を置きます]
#   処理: [1: 中央基準の位置へ薄い箱を追加します]
#   引数: [batch: 追加先; point: 試合座標; size: 大きさ; color: 頂点色]
#   戻り値: [void]
# }
static func _spot(batch: MatchBoxBatch, point: Vector2, size: float, color: Color) -> void:
	var offset: Vector2 = point - MatchPitchSpace.field().get_center()
	_box(batch, Vector3(size, 1.0, size), Vector3(offset.x, LINE_Y, offset.y), color)


# {
#   責務: [_beam: 2点を結ぶ細い棒（線）を、バッチへ箱として追加します]
#   処理: [1: 2点の中央に長さの箱を作る; 2: 箱の長手を2点の方向へ向ける（MatchMeshes.beamと同じ向き）]
#   引数: [batch: 追加先; start: 始点の3D座標; end: 終点の3D座標; width: 太さ（試合座標）; color: 頂点色]
#   戻り値: [void]
# }
static func _beam(batch: MatchBoxBatch, start: Vector3, end: Vector3, width: float, color: Color) -> void:
	var delta: Vector3 = end - start
	var thickness: float = width * MatchPitchSpace.UNIT
	var up: Vector3 = Vector3.UP if absf(delta.normalized().y) < 0.99 else Vector3.RIGHT
	batch.add_box(Vector3(thickness, thickness, delta.length()), (start + end) * 0.5, color, Basis.looking_at(delta.normalized(), up))


# {
#   責務: [_goal: 片側のゴール（枠とネット）を1つのメッシュにします]
#   処理: [1: ポストと横木を頂点色の枠として入れる; 2: 奥行き方向と格子のネットを入れる; 3: 陰影なしの1つのメッシュにし、影は落とさない]
#   引数: [node_name: ノード名; goal_x: ゴールラインの試合x; outward: ネットの奥行き（外向きに符号付き）]
#   戻り値: [Node3D: ゴールの親ノード（子は1つの部品）]
# }
static func _goal(node_name: String, goal_x: float, outward: float) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = node_name
	var batch: MatchBoxBatch = MatchBoxBatch.new()
	var center_y: float = MatchPitchSpace.field().get_center().y
	var half: float = MatchPitchSpace.goal_half_width()
	var height: float = MatchPitchSpace.goal_height()
	var back: float = goal_x + outward
	for y: float in [center_y - half, center_y + half]:
		_bar(batch, Vector3(goal_x, y, 0), Vector3(goal_x, y, height), 6.0, FRAME_COLOR)
		_bar(batch, Vector3(goal_x, y, height), Vector3(back, y, height), 2.5, NET_COLOR)
		_bar(batch, Vector3(back, y, height), Vector3(back, y, 0), 2.5, NET_COLOR)
		for step: int in range(1, 4):
			var level: float = step * height / 4.0
			_bar(batch, Vector3(goal_x, y, level), Vector3(back, y, level), 1.2, NET_COLOR)
	_bar(batch, Vector3(goal_x, center_y - half, height), Vector3(goal_x, center_y + half, height), 6.0, FRAME_COLOR)
	for step: int in range(1, 6):
		var y: float = center_y - half + step * half * 2.0 / 6.0
		_bar(batch, Vector3(goal_x, y, 1), Vector3(back, y, 1), 1.2, NET_COLOR)
		_bar(batch, Vector3(back, y, 0), Vector3(back, y, height), 1.2, NET_COLOR)
	var mesh: MeshInstance3D = batch.build("Goal", true)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	return root


# {
#   責務: [_bar: 高さを持つ2点をゴールの棒で結び、バッチへ追加します]
#   処理: [1: 3D座標へ変換して棒を追加します]
#   引数: [batch: 追加先; start: 始点（x, y, 高さ）; end: 終点; width: 太さ; color: 頂点色]
#   戻り値: [void]
# }
static func _bar(batch: MatchBoxBatch, start: Vector3, end: Vector3, width: float, color: Color) -> void:
	_beam(batch, MatchPitchSpace.to_world(start.x, start.y, start.z), MatchPitchSpace.to_world(end.x, end.y, end.z), width, color)
