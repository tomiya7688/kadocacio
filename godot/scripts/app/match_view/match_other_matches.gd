# {
#   責務: [MatchOtherMatches: 他会場の現在の得点・時間を3列のスクロール一覧で描きます（演算や記録はしません）]
#   フィールド: [_rows: 表示用の速報の配列（主スレッドで複製したもの）; _scroll: 表示中の行の位置; _close_rect: 閉じる操作の領域; _track_rect: スクロールバーの領域]
#   補足: [キーの操作は親の観戦画面が受け取り、show_rows・scroll_by・refresh_rowsを呼びます。マウスホイールとクリックだけこの画面で扱います]
# }
class_name MatchOtherMatches
extends Control

const BACKGROUND: Color = Color(0.05, 0.08, 0.11, 0.92)
const PANEL: Color = Color(0.09, 0.13, 0.17, 1.0)
const CARD: Color = Color(0.13, 0.18, 0.23, 1.0)
const TEXT: Color = Color(0.92, 0.94, 0.96, 1.0)
const MUTED: Color = Color(0.6, 0.66, 0.72, 1.0)
const ACCENT: Color = Color(0.95, 0.8, 0.3, 1.0)

var _rows: Array = []
var _scroll: int = 0
var _close_rect: Rect2 = Rect2()


# {
#   責務: [_init: 入力を受ける全面の領域として作ります]
#   処理: [1: 全面の領域にしてマウスを受ける]
#   引数: []
#   戻り値: [void]
# }
func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


# {
#   責務: [show_rows: 速報を表示し、一覧を先頭へ戻して見せます]
#   処理: [1: 行を保存する; 2: 先頭へ戻す; 3: 表示して描き直す]
#   引数: [rows: 表示用の速報の配列]
#   戻り値: [void]
# }
func show_rows(rows: Array) -> void:
	_rows = rows
	_scroll = 0
	visible = true
	queue_redraw()


# {
#   責務: [refresh_rows: 表示中の速報を更新し、スクロールの範囲を収めて描き直します]
#   処理: [1: 行を保存する; 2: 位置を範囲内へ収める; 3: 描き直す]
#   引数: [rows: 表示用の速報の配列]
#   戻り値: [void]
# }
func refresh_rows(rows: Array) -> void:
	_rows = rows
	_scroll = LeagueLiveRows.clamp_scroll(_scroll, _rows.size())
	queue_redraw()


# {
#   責務: [scroll_by: 行の位置を指定の行数だけ動かします]
#   処理: [1: 位置を足して範囲内へ収める; 2: 描き直す]
#   引数: [delta: 動かす行数（負は上）]
#   戻り値: [void]
# }
func scroll_by(delta: int) -> void:
	_scroll = LeagueLiveRows.clamp_scroll(_scroll + delta, _rows.size())
	queue_redraw()


# {
#   責務: [_gui_input: マウスホイールのスクロールと閉じる操作を扱います]
#   処理: [1: ホイールなら行を動かす; 2: 閉じる領域のクリックなら閉じる信号を出す]
#   引数: [event: 入力イベント]
#   戻り値: [void]
# }
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var button: MouseButton = (event as InputEventMouseButton).button_index
		if button == MOUSE_BUTTON_WHEEL_UP:
			scroll_by(-1)
		elif button == MOUSE_BUTTON_WHEEL_DOWN:
			scroll_by(1)
		elif button == MOUSE_BUTTON_LEFT and _close_rect.has_point((event as InputEventMouseButton).position):
			visible = false
		accept_event()


# {
#   責務: [_draw: 背景・見出し・3列の会場カード・スクロールバーを描きます]
#   処理: [1: 背景と枠を描く; 2: 表示範囲の会場をカードにする; 3: 件数と範囲とスクロールバーを描く]
#   引数: []
#   戻り値: [void]
# }
func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)
	var modal: Rect2 = Rect2(Vector2(32, 24), size - Vector2(64, 48))
	draw_rect(modal, PANEL)
	draw_string(font, modal.position + Vector2(20, 36), "他会場の速報", HORIZONTAL_ALIGNMENT_LEFT, -1, 23, TEXT)
	draw_string(font, modal.position + Vector2(20, 62), "現在の得点・時間を表示 · 会場の時計は独立", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, MUTED)
	_close_rect = Rect2(modal.end.x - 132, modal.position.y + 16, 112, 34)
	draw_rect(_close_rect, CARD)
	draw_string(font, _close_rect.position + Vector2(14, 22), "O / Esc 閉じる", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, TEXT)
	if _rows.is_empty():
		draw_string(font, modal.position + Vector2(20, 120), "同時開催の他の試合はありません", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, MUTED)
		return
	var view: Dictionary = LeagueLiveRows.visible(_rows, _scroll)
	var first: int = view["first"] as int
	var last: int = view["last"] as int
	draw_string(font, Vector2(modal.end.x - 200, modal.position.y + 100), "全%d試合 · 表示 %d～%d" % [_rows.size(), first + 1, last], HORIZONTAL_ALIGNMENT_RIGHT, 180, 12, TEXT)
	var grid: Rect2 = Rect2(modal.position + Vector2(20, 120), Vector2(modal.size.x - 60, 9 * 57))
	var gap: float = 8.0
	var width: float = (grid.size.x - gap * (LeagueLiveRows.COLUMNS - 1)) / LeagueLiveRows.COLUMNS
	var index: int = 0
	for status_value: Variant in view["items"] as Array:
		var column: int = index % LeagueLiveRows.COLUMNS
		var row: int = index / LeagueLiveRows.COLUMNS
		_draw_card(font, status_value as Dictionary, Rect2(grid.position + Vector2(column * (width + gap), row * 57), Vector2(width, 52)))
		index += 1
	_draw_scrollbar(Rect2(modal.end.x - 24, grid.position.y, 8, grid.size.y))


# {
#   責務: [_draw_card: 一会場の名称・時計・得点を一枚のカードに描きます]
#   処理: [1: 背景を描く; 2: リーグ名と時計を上段に描く; 3: 両チーム名と得点を下段に描く]
#   引数: [font: 文字の字体; status: 速報の辞書; rect: カードの領域]
#   戻り値: [void]
# }
func _draw_card(font: Font, status: Dictionary, rect: Rect2) -> void:
	draw_rect(rect, CARD)
	var name_width: float = rect.size.x / 2.0 - 50.0
	draw_string(font, rect.position + Vector2(10, 18), str(status.get("league", "")), HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 84, 11, MUTED)
	draw_string(font, rect.position + Vector2(rect.size.x - 80, 18), LeagueLiveRows.clock_text(status), HORIZONTAL_ALIGNMENT_RIGHT, 70, 11, ACCENT)
	draw_string(font, rect.position + Vector2(10, 42), str(status.get("home_name", "")), HORIZONTAL_ALIGNMENT_LEFT, name_width, 12, TEXT)
	draw_string(font, rect.position + Vector2(rect.size.x / 2.0 + 40, 42), str(status.get("away_name", "")), HORIZONTAL_ALIGNMENT_LEFT, name_width, 12, TEXT)
	draw_string(font, rect.position + Vector2(rect.size.x / 2.0 - 30, 52), "%s : %s" % [str(status.get("home_score", 0)), str(status.get("away_score", 0))], HORIZONTAL_ALIGNMENT_CENTER, 60, 15, ACCENT)


# {
#   責務: [_draw_scrollbar: 全会場数と表示位置をスクロールバーとして描きます]
#   処理: [1: 軌道を描く; 2: 範囲があれば位置からつまみを描く]
#   引数: [track: スクロールバーの領域]
#   戻り値: [void]
# }
func _draw_scrollbar(track: Rect2) -> void:
	draw_rect(track, CARD)
	var maximum: int = LeagueLiveRows.max_scroll(_rows.size())
	if maximum <= 0:
		return
	var total_rows: int = maximum + LeagueLiveRows.VISIBLE_ROWS
	var height: float = maxf(34.0, track.size.y * LeagueLiveRows.VISIBLE_ROWS / total_rows)
	var y: float = track.position.y + (track.size.y - height) * _scroll / maximum
	draw_rect(Rect2(track.position.x, y, track.size.x, height), ACCENT)
