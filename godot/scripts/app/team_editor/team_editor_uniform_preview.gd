# {
#   責務: [TeamEditorUniformPreview: 試合表示の選手の見た目として、胸・左腕・右腕・左脚・右脚の5部位をPython版の試合表示プレビューと同じ配置の比率で描きます]
#   フィールド: [rows_source: 部位名から行一覧の辞書を返す関数; resolve_color: 色の文字列を描画色へ変える関数]
#   補足: [画素の塗り・色の変更・読込・元に戻すの後は、呼び出し側が refresh を呼んで描き直します]
# }
class_name TeamEditorUniformPreview
extends Control

const AREA: Vector2i = Vector2i(286, 235)
const TITLE_HEIGHT: float = 24.0
const INK: Color = Color(28.0 / 255.0, 33.0 / 255.0, 43.0 / 255.0)

var rows_source: Callable = Callable()
var resolve_color: Callable = Callable()


# {
#   責務: [_init: 大きさと見出しを設定します]
#   処理: [1: 試合表示の領域の大きさを確保します; 2: 操作の対象外にし、見出しを上に置きます]
#   引数: []
#   戻り値: [void: 部品の設定だけを行います]
# }
func _init() -> void:
	custom_minimum_size = Vector2(AREA)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	accessibility_name = "試合表示プレビュー"
	var title: Label = Label.new()
	title.text = "試合表示プレビュー"
	title.position = Vector2(0.0, 0.0)
	title.size = Vector2(AREA.x, TITLE_HEIGHT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title)


# {
#   責務: [refresh: 保存内容が変わったので、プレビューを描き直します]
#   処理: [1: 再描画を要求します]
#   引数: []
#   戻り値: [void: 表示だけを更新します]
# }
func refresh() -> void:
	queue_redraw()


# {
#   責務: [py_round: Pythonのround（偶数への丸め）と同じ整数化をします]
#   処理: [1: 小数部がちょうど0.5なら偶数側へ丸めます; 2: それ以外は四捨五入します]
#   引数: [value: 丸める値]
#   戻り値: [int: 丸めた整数]
# }
static func py_round(value: float) -> int:
	var floored: float = floorf(value)
	if is_equal_approx(value - floored, 0.5):
		var low: int = int(floored)
		return low if low % 2 == 0 else low + 1
	return roundi(value)


# {
#   責務: [part_rects: 試合表示の5部位の位置を、領域の左上を原点にした矩形で返します]
#   処理: [1: 領域の中央の横位置を求めます; 2: 胸を置き、腕と脚をその相対位置に置きます]
#   引数: []
#   戻り値: [Dictionary: 部位名をキー、Rect2iを値とする辞書]
# }
static func part_rects() -> Dictionary:
	var center_x: int = AREA.x / 2
	var chest: Rect2i = Rect2i(center_x - 42, 34, 84, 84)
	return {
		"胸": chest,
		"左腕": Rect2i(chest.position.x - 31, chest.position.y + 6, 28, 65),
		"右腕": Rect2i(chest.end.x + 3, chest.position.y + 6, 28, 65),
		"左脚": Rect2i(center_x - 38, chest.end.y + 3, 34, 72),
		"右脚": Rect2i(center_x + 4, chest.end.y + 3, 34, 72),
	}


# {
#   責務: [cell_rect: 部位の矩形の中で、(x, y)の画素の矩形を返します]
#   処理: [1: 画素の左端と右端を比率で丸めて求めます; 2: 幅と高さは最低1にします]
#   引数: [rect: 部位の矩形; x: 横の画素位置; y: 縦の画素位置; width: 横の画素数; height: 縦の画素数]
#   戻り値: [Rect2i: 画素の矩形]
# }
static func cell_rect(rect: Rect2i, x: int, y: int, width: int, height: int) -> Rect2i:
	var left: int = rect.position.x + py_round(float(x * rect.size.x) / float(width))
	var right: int = rect.position.x + py_round(float((x + 1) * rect.size.x) / float(width))
	var top: int = rect.position.y + py_round(float(y * rect.size.y) / float(height))
	var bottom: int = rect.position.y + py_round(float((y + 1) * rect.size.y) / float(height))
	return Rect2i(left, top, maxi(1, right - left), maxi(1, bottom - top))


# {
#   責務: [_draw: 5部位の画素を、チームの色で描きます]
#   処理: [1: 部位ごとに行一覧を読みます; 2: 空の部位は描かずに飛ばします; 3: 画素を塗り、部位の枠を重ねます]
#   引数: []
#   戻り値: [void: 描画だけを行います]
# }
func _draw() -> void:
	var parts: Dictionary = rows_source.call() as Dictionary if rows_source.is_valid() else {}
	var rects: Dictionary = part_rects()
	for part: String in rects:
		var rows: Array = parts.get(part, []) as Array
		if rows.is_empty() or (rows[0] as Array).is_empty():
			continue
		_draw_part(rects[part] as Rect2i, rows)


# {
#   責務: [_draw_part: 1部位の画素を塗り、枠を描きます]
#   処理: [1: 行と列の数を求めます; 2: 各画素の矩形を cell_rect で求めて描色で塗ります; 3: 部位の枠を描きます]
#   引数: [rect: 部位の矩形; rows: 画素の行一覧]
#   戻り値: [void: 描画だけを行います]
# }
func _draw_part(rect: Rect2i, rows: Array) -> void:
	var height: int = rows.size()
	var width: int = (rows[0] as Array).size()
	for y: int in height:
		var row: Array = rows[y] as Array
		for x: int in mini(row.size(), width):
			var color: Color = Color.MAGENTA
			if resolve_color.is_valid():
				color = resolve_color.call(str(row[x])) as Color
			draw_rect(Rect2(cell_rect(rect, x, y, width, height)), color)
	draw_rect(Rect2(rect), INK, false, 1.0)
