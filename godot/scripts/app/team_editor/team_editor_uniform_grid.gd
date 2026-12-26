# {
#   責務: [TeamEditorUniformGrid: 選択中の部位の画素を格子で描き、クリック・ドラッグ・キーボードで描画を、右クリックとIキーで色の抽出を要求します]
#   フィールド: [rows_source: 部位の行一覧を返す関数; resolve_color: 色の文字列を描画色へ変える関数; part_size: 部位の幅と高さ; cursor: キーボードで動かす画素; _painting: ドラッグ描画中か; _last: 直前に描いた画素]
#   信号: [paint_requested: 画素の描画を要求（x, y の順）; pick_requested: 画素の色の抽出を要求（x, y の順）]
# }
class_name TeamEditorUniformGrid
extends Control

signal paint_requested(x: int, y: int)
signal pick_requested(x: int, y: int)

const CANVAS: float = 380.0

var rows_source: Callable = Callable()
var resolve_color: Callable = Callable()
var part_size: Vector2i = Vector2i(6, 6)
var cursor: Vector2i = Vector2i.ZERO
var _painting: bool = false
var _last: Vector2i = Vector2i(-1, -1)


# {
#   責務: [_init: 操作を受ける設定と大きさを行います]
#   処理: [1: キーボードで操作できるようフォーカスを受けます; 2: 最大の格子の大きさを確保します]
#   引数: []
#   戻り値: [void: 部品の設定だけを行います]
# }
func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(CANVAS, CANVAS)
	accessibility_name = "ユニフォームの画素（矢印キーで選び、Enterで描画、Iで色を抽出）"


# {
#   責務: [_cell_size: 1画素の一辺を、格子が枠に収まる大きさで返します]
#   処理: [1: 幅と高さのうち小さい方に合わせて割り切れる大きさを求めます]
#   引数: []
#   戻り値: [float: 1画素の一辺]
# }
func _cell_size() -> float:
	# 画素が正方形に収まるよう、幅と高さの小さい方で一辺を決めます。
	return floorf(minf(CANVAS / part_size.x, CANVAS / part_size.y))


# {
#   責務: [_origin: 格子の左上の位置を返します]
#   処理: [1: 枠の中央に格子を置く位置を求めます]
#   引数: []
#   戻り値: [Vector2: 格子の左上]
# }
func _origin() -> Vector2:
	var size: float = _cell_size()
	return Vector2((CANVAS - size * part_size.x) / 2.0, (CANVAS - size * part_size.y) / 2.0)


# {
#   責務: [cell_at: 画面上の位置にある画素を返します]
#   処理: [1: 格子の左上からの位置を一辺で割ります; 2: 範囲外なら(-1,-1)を返します]
#   引数: [point: 画面上の位置]
#   戻り値: [Vector2i: 画素の座標（範囲外は(-1,-1)）]
# }
func cell_at(point: Vector2) -> Vector2i:
	var local: Vector2 = point - _origin()
	var size: float = _cell_size()
	if local.x < 0.0 or local.y < 0.0 or local.x >= size * part_size.x or local.y >= size * part_size.y:
		return Vector2i(-1, -1)
	return Vector2i(int(local.x / size), int(local.y / size))


# {
#   責務: [_gui_input: 押下とドラッグと矢印・Enterの操作を、描画の要求へ変えます]
#   処理: [1: 押下で画素を描き、ドラッグ中は通った画素を描きます; 2: 矢印キーでカーソルを動かし、Enterで描きます]
#   引数: [event: 入力イベント]
#   戻り値: [void: 要求の信号を出します]
# }
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_mouse(event as InputEventMouseButton)
	elif event is InputEventMouseMotion and _painting:
		_paint_at((event as InputEventMouseMotion).position)
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		_key(event as InputEventKey)


# {
#   責務: [_mouse: 左ボタンで描画を、右ボタンで色の抽出を始めます]
#   処理: [1: 右ボタンの押下なら、その画素の色の抽出を要求します; 2: 左ボタンは押下・離しに合わせてドラッグ描画の状態を切り替えます]
#   引数: [button: マウスボタンのイベント]
#   戻り値: [void: 要求の信号を出し、描画の状態を変えます]
# }
func _mouse(button: InputEventMouseButton) -> void:
	if button.button_index == MOUSE_BUTTON_RIGHT:
		if button.pressed:
			grab_focus()
			_pick_at(button.position)
		return
	if button.button_index != MOUSE_BUTTON_LEFT:
		return
	grab_focus()
	_painting = button.pressed
	_last = Vector2i(-1, -1)
	if button.pressed:
		_paint_at(button.position)


# {
#   責務: [_pick_at: 画面上の位置の画素の色を、抽出の要求として知らせます]
#   処理: [1: 位置を画素へ直します; 2: 範囲内ならカーソルを動かして抽出を要求します]
#   引数: [point: 画面上の位置]
#   戻り値: [void: 要求の信号を出します]
# }
func _pick_at(point: Vector2) -> void:
	var cell: Vector2i = cell_at(point)
	if cell == Vector2i(-1, -1):
		return
	cursor = cell
	pick_requested.emit(cell.x, cell.y)
	queue_redraw()


# {
#   責務: [_paint_at: 画面上の位置の画素を、直前と違えば描画要求します]
#   処理: [1: 位置を画素へ直します; 2: 範囲内で直前と違う画素なら要求します]
#   引数: [point: 画面上の位置]
#   戻り値: [void: 要求の信号を出します]
# }
func _paint_at(point: Vector2) -> void:
	var cell: Vector2i = cell_at(point)
	if cell == Vector2i(-1, -1) or cell == _last:
		return
	_last = cell
	cursor = cell
	paint_requested.emit(cell.x, cell.y)
	queue_redraw()


# {
#   責務: [_key: 矢印キーで画素のカーソルを動かし、Enterと空白で描画、Iで色の抽出を要求します]
#   処理: [1: 矢印で範囲内に収めて動かします; 2: Enterと空白で今の画素を描きます]
#   引数: [event: キーのイベント]
#   戻り値: [void: 要求の信号を出し、カーソルを更新します]
# }
func _key(event: InputEventKey) -> void:
	var code: Key = event.keycode
	if code == KEY_ENTER or code == KEY_KP_ENTER or code == KEY_SPACE:
		paint_requested.emit(cursor.x, cursor.y)
		accept_event()
		return
	if code == KEY_I:
		pick_requested.emit(cursor.x, cursor.y)
		accept_event()
		return
	var step: Vector2i = Vector2i.ZERO
	match code:
		KEY_LEFT:
			step = Vector2i(-1, 0)
		KEY_RIGHT:
			step = Vector2i(1, 0)
		KEY_UP:
			step = Vector2i(0, -1)
		KEY_DOWN:
			step = Vector2i(0, 1)
		_:
			return
	cursor = Vector2i(clampi(cursor.x + step.x, 0, part_size.x - 1), clampi(cursor.y + step.y, 0, part_size.y - 1))
	accept_event()
	queue_redraw()


# {
#   責務: [line_width_for_scale: 画面で1画素以上になる枠線の太さを返します]
#   処理: [1: 画面の拡大率が1未満なら、その逆数で太さを広げます; 2: 1以上なら標準の1.0を返します]
#   引数: [scale: 画面上の拡大率（1.0が等倍、0.75は縮小）]
#   戻り値: [float: 枠線の太さ（部品の座標の単位）]
# }
static func line_width_for_scale(scale: float) -> float:
	# 縮小時は線が1画素未満になって消えるため、逆数で太さを補います。
	if scale <= 0.0:
		return 1.0
	return maxf(1.0, 1.0 / scale)


# {
#   責務: [_line_width: 現在の表示倍率で枠線の太さを返します]
#   処理: [1: 表示の変換から拡大率を求めます; 2: line_width_for_scaleへ渡します]
#   引数: []
#   戻り値: [float: 枠線の太さ]
# }
func _line_width() -> float:
	# canvas_itemsの縮尺は表示の最終変換に含まれるため、そこから拡大率を取ります。
	var final: Transform2D = get_viewport().get_final_transform()
	return line_width_for_scale(minf(final.get_scale().x, final.get_scale().y))


# {
#   責務: [_draw: 選択中の部位の画素を、色つきの格子と枠で描きます]
#   処理: [1: 行一覧を読みます; 2: 各画素を描色で塗ります; 3: 格子線とカーソルを重ねます]
#   引数: []
#   戻り値: [void: 描画だけを行います]
# }
func _draw() -> void:
	var rows: Array = rows_source.call() as Array if rows_source.is_valid() else []
	var size: float = _cell_size()
	var origin: Vector2 = _origin()
	var line: float = _line_width()
	for y: int in rows.size():
		var row: Array = rows[y] as Array
		for x: int in row.size():
			var color: Color = Color(0.85, 0.85, 0.85)
			if resolve_color.is_valid():
				color = resolve_color.call(str(row[x])) as Color
			draw_rect(Rect2(origin + Vector2(x * size, y * size), Vector2(size, size)), color)
			draw_rect(Rect2(origin + Vector2(x * size, y * size), Vector2(size, size)), Color(0.25, 0.27, 0.29), false, line)
	if has_focus():
		draw_rect(Rect2(origin + Vector2(cursor.x * size, cursor.y * size), Vector2(size, size)), Color(0.95, 0.80, 0.20), false, 3.0)
