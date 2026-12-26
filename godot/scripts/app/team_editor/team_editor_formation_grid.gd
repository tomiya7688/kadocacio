# {
#   責務: [TeamEditorFormationGrid: 15×10の陣形マスとGK枠を描き、マウスのクリック・ドラッグとキーボードで選手の配置を要求します]
#   フィールド: [players_source: 選手一覧を返す関数; selected_source: 選択中の選手の添字を返す関数; cursor: キーボードで動かすマス; _drag_index: ドラッグ中の選手の添字（なければ-1）; _dragging: 移動したらtrue; _press_point: 押した位置; _pointer: 今の位置]
#   信号: [place_requested: 配置先のマスを要求; select_requested: 選手の選択を要求]
# }
class_name TeamEditorFormationGrid
extends Control

signal place_requested(x: int, y: int)
signal select_requested(index: int)

const COLUMNS: int = 15
const ROWS: int = 10
const CELL_W: float = 40.0
const CELL_H: float = 34.0
const GK_HEIGHT: float = 26.0
const DRAG_THRESHOLD: float = 6.0
const TOKEN_RADIUS: float = 9.0
const OCCUPANT_OFFSETS: Array = [Vector2(-4.0, 0.0), Vector2(5.0, 0.0), Vector2(-4.0, 8.0), Vector2(5.0, 8.0)]

var players_source: Callable = Callable()
var selected_source: Callable = Callable()
var cursor: Vector2i = Vector2i(1, 1)
var _drag_index: int = -1
var _dragging: bool = false
var _press_point: Vector2 = Vector2.ZERO
var _pointer: Vector2 = Vector2.ZERO
var _press_cell: Vector2i = Vector2i.ZERO


# {
#   責務: [_init: 操作を受けるための設定を行います]
#   処理: [1: キーボードで操作できるようフォーカスを受けます; 2: 必要な大きさを固定します]
#   引数: []
#   戻り値: [void: 部品の設定だけを行います]
# }
func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(COLUMNS * CELL_W + 40, ROWS * CELL_H + GK_HEIGHT + 40)
	accessibility_name = "陣形の配置（矢印キーでマスを選び、Enterで配置、[ ]で選手を選択、Gキーで GK 枠）"


# {
#   責務: [grid_origin: 陣形マスの左上の位置を返します]
#   処理: [1: 左と上に余白を取った位置を返します]
#   引数: []
#   戻り値: [Vector2: マス全体の左上]
# }
func grid_origin() -> Vector2:
	# 上端の目盛りの分だけ余白を取ります。
	return Vector2(24.0, 18.0)


# {
#   責務: [gk_rect: GK枠の矩形を返します]
#   処理: [1: マス全体の下に、幅を中央にそろえた帯を作ります]
#   引数: []
#   戻り値: [Rect2: GK枠]
# }
func gk_rect() -> Rect2:
	var origin: Vector2 = grid_origin()
	var width: float = 220.0
	return Rect2(origin.x + COLUMNS * CELL_W / 2.0 - width / 2.0, origin.y + ROWS * CELL_H + 8.0, width, GK_HEIGHT)


# {
#   責務: [cell_rect: 指定のマスの矩形を返します]
#   処理: [1: 1始まりの座標を0始まりに直して位置を求めます]
#   引数: [cell: 陣形のマス（X 1〜15、Y 1〜10）]
#   戻り値: [Rect2: マスの矩形]
# }
func cell_rect(cell: Vector2i) -> Rect2:
	var origin: Vector2 = grid_origin()
	return Rect2(origin.x + (cell.x - 1) * CELL_W, origin.y + (cell.y - 1) * CELL_H, CELL_W, CELL_H)


# {
#   責務: [cell_at: 画面上の位置にあるマスを返します]
#   処理: [1: 位置をマス全体の中の座標に直します; 2: 範囲外なら(0,0)を返します]
#   引数: [point: 画面上の位置]
#   戻り値: [Vector2i: マス（範囲外は(0,0)、GK枠は(8,11)）]
# }
func cell_at(point: Vector2) -> Vector2i:
	if gk_rect().has_point(point):
		return Vector2i(8, 11)
	var local: Vector2 = point - grid_origin()
	if local.x < 0.0 or local.y < 0.0 or local.x >= COLUMNS * CELL_W or local.y >= ROWS * CELL_H:
		return Vector2i.ZERO
	return Vector2i(int(local.x / CELL_W) + 1, int(local.y / CELL_H) + 1)


# {
#   責務: [token_at: 画面上の位置にある選手の印の添字を返します]
#   処理: [1: 各選手の印の中心を求めます; 2: 後から並んだ選手（上に描く印）から順に半径の範囲を調べます]
#   引数: [point: 画面上の位置]
#   戻り値: [int: 選手の添字。なければ-1]
# }
func token_at(point: Vector2) -> int:
	var centers: Array = _centers()
	for index: int in range(centers.size() - 1, -1, -1):
		var center: Variant = centers[index]
		if center != null and point.distance_to(center as Vector2) <= TOKEN_RADIUS + 2.0:
			return index
	return -1


# {
#   責務: [_centers: 選手ごとの印の中心を、同じマスの人数に応じてずらして求めます]
#   処理: [1: 選手を順に読み、配置のマスごとの出現順を数えます; 2: 2人目以降は Python 参照と同じずらし量で並べます; 3: 表示しない選手はnullにします]
#   引数: []
#   戻り値: [Array: 選手の添字と同じ並びの中心（Vector2 または null）]
# }
func _centers() -> Array:
	var result: Array = []
	var counts: Dictionary = {}
	for player: Variant in _players():
		if not player is Dictionary:
			result.append(null)
			continue
		var base: Variant = _token_center(player as Dictionary)
		if base == null:
			result.append(null)
			continue
		var key: String = "%s,%s" % [str(_int_of((player as Dictionary).get("ポジションX"))), str(_int_of((player as Dictionary).get("ポジションY")))]
		var count: int = counts.get(key, 0) as int
		counts[key] = count + 1
		var offset: Vector2 = OCCUPANT_OFFSETS[count % OCCUPANT_OFFSETS.size()] as Vector2
		result.append((base as Vector2) + offset)
	return result


# {
#   責務: [_token_center: 選手の印の中心を求めます]
#   処理: [1: 配置を整数として読みます; 2: GK枠か陣形のマスなら中心を、控えなら無しを返します]
#   引数: [player: 選手辞書]
#   戻り値: [Variant: 中心のVector2、表示しない選手ならnull]
# }
func _token_center(player: Dictionary) -> Variant:
	var x: Variant = _int_of(player.get("ポジションX"))
	var y: Variant = _int_of(player.get("ポジションY"))
	if x == null or y == null:
		return null
	if (y as int) == 11:
		return gk_rect().get_center()
	if (y as int) < 1 or (y as int) > ROWS or (x as int) < 1 or (x as int) > COLUMNS:
		return null
	return cell_rect(Vector2i(x as int, y as int)).get_center()


# {
#   責務: [_int_of: 配置の値を整数にします（読めなければnull）]
#   処理: [1: 文字列や数値を、整数として読めるものだけ返します]
#   引数: [value: 配置の値]
#   戻り値: [Variant: 整数、読めなければnull]
# }
func _int_of(value: Variant) -> Variant:
	var number: Variant = TeamEditorNumber.optional_number(value)
	if number == null:
		return null
	return TeamEditorNumber.as_int(number)


# {
#   責務: [_players: 選手一覧を返します]
#   処理: [1: 登録された関数があれば呼びます; 2: なければ空を返します]
#   引数: []
#   戻り値: [Array: 選手一覧]
# }
func _players() -> Array:
	return players_source.call() as Array if players_source.is_valid() else []


# {
#   責務: [_selected: 選択中の選手の添字を返します]
#   処理: [1: 登録された関数があれば呼びます; 2: なければ-1を返します]
#   引数: []
#   戻り値: [int: 選択中の添字]
# }
func _selected() -> int:
	return (selected_source.call() as int) if selected_source.is_valid() else -1


# {
#   責務: [_gui_input: マウスの押下・移動・離しとキーボードの操作を、配置と選択の要求へ変えます]
#   処理: [1: 押下で選手なら選択とドラッグを始め、マスならその場で配置を要求します; 2: 移動で一定距離を超えたらドラッグとして扱います; 3: 離しでドラッグの着地点へ配置します; 4: キーは矢印でマスを動かし、Enterで配置、[ ]で選手を選び、Gで GK 枠にします]
#   引数: [event: 入力イベント]
#   戻り値: [void: 要求の信号を出します]
# }
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion and _drag_index >= 0:
		_pointer = (event as InputEventMouseMotion).position
		if not _dragging and _pointer.distance_to(_press_point) > DRAG_THRESHOLD:
			_dragging = true
		queue_redraw()
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		_key(event as InputEventKey)


# {
#   責務: [_mouse_button: マウスボタンの押下と離しを処理します]
#   処理: [1: 左の押下で、GK枠は即配置、選手が未選択なら印を選んでドラッグ、選手選択中はマスを押して配置か移動の準備をします; 2: 空いたマスは即配置します; 3: 離しでドラッグなら着地点へ、クリックなら押したマスへ配置します]
#   引数: [event: マウスボタンのイベント]
#   戻り値: [void: 要求の信号を出します]
# }
func _mouse_button(event: InputEventMouseButton) -> void:
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	grab_focus()
	if event.pressed:
		# Python参照と同じく、GK枠は後から登録された操作として選手の印より先に当たります。
		if gk_rect().has_point(event.position):
			cursor = Vector2i(8, 11)
			place_requested.emit(8, 11)
			return
		var cell: Vector2i = cell_at(event.position)
		var index: int = token_at(event.position)
		var selected: int = _selected()
		if index >= 0 and selected < 0:
			select_requested.emit(index)
			_begin_drag(index, cell, event.position)
			return
		if selected >= 0 and cell != Vector2i.ZERO:
			# 選択中の選手を押したマスへ置きます。別の選手の上なら入れ替えになります。
			cursor = cell
			_begin_drag(selected, cell, event.position)
			return
		if cell != Vector2i.ZERO:
			cursor = cell
			place_requested.emit(cell.x, cell.y)
		return
	if _drag_index < 0:
		return
	var target: Vector2i = cell_at(event.position)
	var was_dragging: bool = _dragging
	var pressed_cell: Vector2i = _press_cell
	# 押した時の選手と今の選択が違うなら、別の選手を置かないよう取り消します。
	var stale: bool = _selected() != _drag_index
	_drag_index = -1
	_dragging = false
	queue_redraw()
	if stale:
		return
	if was_dragging:
		if target != Vector2i.ZERO:
			cursor = target
			place_requested.emit(target.x, target.y)
	elif pressed_cell != Vector2i.ZERO:
		cursor = pressed_cell
		place_requested.emit(pressed_cell.x, pressed_cell.y)


# {
#   責務: [_drag_is_current: ドラッグ中の選手が今も選択中かを返します]
#   処理: [1: ドラッグ中でなければfalseを返します; 2: 押した時の選手と現在の選択が同じならtrueを返します]
#   引数: []
#   戻り値: [bool: ドラッグ中で、押した選手が今も選択中ならtrue]
# }
func _drag_is_current() -> bool:
	return _dragging and _drag_index >= 0 and _selected() == _drag_index


# {
#   責務: [_begin_drag: 押した選手と押したマスを覚えて、ドラッグの準備をします]
#   処理: [1: 押した位置と選手を記録します; 2: 移動が無ければ離しで押したマスへ置きます]
#   引数: [index: 動かす選手の添字; cell: 押したマス; point: 押した位置]
#   戻り値: [void: 状態だけを記録します]
# }
func _begin_drag(index: int, cell: Vector2i, point: Vector2) -> void:
	_drag_index = index
	_dragging = false
	_press_cell = cell
	_press_point = point
	_pointer = point
	queue_redraw()


# {
#   責務: [_key: キーボードの操作を、マスの移動・配置・選手の選択へ変えます]
#   処理: [1: 矢印キーでカーソルを動かし範囲内に収めます; 2: Enterと空白で配置します; 3: [と]で前後の選手を選びます; 4: Gで GK 枠へ配置します]
#   引数: [event: キーのイベント]
#   戻り値: [void: 要求の信号を出し、カーソルを更新します]
# }
func _key(event: InputEventKey) -> void:
	var code: Key = event.keycode
	var moved: Vector2i = Vector2i.ZERO
	match code:
		KEY_LEFT:
			moved = Vector2i(-1, 0)
		KEY_RIGHT:
			moved = Vector2i(1, 0)
		KEY_UP:
			moved = Vector2i(0, -1)
		KEY_DOWN:
			moved = Vector2i(0, 1)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			place_requested.emit(cursor.x, cursor.y)
			accept_event()
			return
		KEY_G:
			place_requested.emit(8, 11)
			accept_event()
			return
		KEY_BRACKETLEFT, KEY_BRACKETRIGHT:
			var count: int = _players().size()
			if count == 0:
				return
			var step: int = -1 if code == KEY_BRACKETLEFT else 1
			select_requested.emit(posmod(_selected() + step, count))
			accept_event()
			return
		_:
			return
	cursor = Vector2i(clampi(cursor.x + moved.x, 1, COLUMNS), clampi(cursor.y + moved.y, 1, ROWS))
	accept_event()
	queue_redraw()


# {
#   責務: [_draw: 陣形マス・選手の印・GK枠・カーソル・ドラッグ中の印を描きます]
#   処理: [1: マスを市松に塗ります; 2: 選手を配置位置ごとに円で描き、選択中は強調します; 3: カーソルとドラッグ中の印を重ねます]
#   引数: []
#   戻り値: [void: 描画だけを行います]
# }
func _draw() -> void:
	# 画面の見た目は既存のチームエディタの配色に合わせます。
	for y: int in range(1, ROWS + 1):
		for x: int in range(1, COLUMNS + 1):
			var rect: Rect2 = cell_rect(Vector2i(x, y))
			var shade: Color = Color(0.72, 0.85, 0.70) if (x + y) % 2 == 1 else Color(0.66, 0.80, 0.64)
			draw_rect(rect, shade)
			draw_rect(rect, Color(0.72, 0.85, 0.71), false, 1.0)
	draw_rect(gk_rect(), Color(0.22, 0.44, 0.28))
	_draw_keeper_label()
	var selected: int = _selected()
	var players: Array = _players()
	var centers: Array = _centers()
	for index: int in players.size():
		if not players[index] is Dictionary or centers[index] == null:
			continue
		var player: Dictionary = players[index] as Dictionary
		if _drag_is_current() and index == _drag_index:
			continue
		# GK枠の選手は枠の文字で示すため、印は描きません。
		if _is_keeper(player):
			continue
		_draw_token(centers[index] as Vector2, player, index == selected)
	var cursor_rect: Rect2 = gk_rect() if cursor == Vector2i(8, 11) else cell_rect(cursor)
	if has_focus():
		draw_rect(cursor_rect, Color(0.10, 0.10, 0.12), false, 2.0)
	if _drag_is_current() and _drag_index < players.size() and players[_drag_index] is Dictionary:
		_draw_token(_pointer, players[_drag_index] as Dictionary, true)


# {
#   責務: [_is_keeper: 選手がGK枠（配置Y=11）にいるかを返します]
#   処理: [1: 配置Yを整数として読みます; 2: 11なら真を返します]
#   引数: [player: 選手辞書]
#   戻り値: [bool: GK枠にいればtrue]
# }
func _is_keeper(player: Dictionary) -> bool:
	return _int_of(player.get("ポジションY")) == 11


# {
#   責務: [_draw_keeper_label: GK枠に「GK 背番号 名前」、または空の案内を描きます]
#   処理: [1: GK枠の選手を探します; 2: 見つかれば名前つきで描き、無ければ案内を描きます]
#   引数: []
#   戻り値: [void: 描画だけを行います]
# }
func _draw_keeper_label() -> void:
	var label: String = "GKゾーン（Xは中央固定）"
	for player: Variant in _players():
		if player is Dictionary and _is_keeper(player as Dictionary):
			var dict: Dictionary = player as Dictionary
			label = "GK  %s %s" % [TeamEditorNumber.py_text(dict.get("背番号", "?")), TeamEditorNumber.py_text(dict.get("名前", ""))]
			break
	var font: Font = get_theme_default_font()
	var rect: Rect2 = gk_rect()
	draw_string(font, rect.position + Vector2(0.0, 18.0), label, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 11, Color(0.96, 0.92, 0.80))


# {
#   責務: [_draw_token: 選手の印を背番号つきの円で描きます]
#   処理: [1: 円を描きます; 2: 選択中は金色の縁を付けます; 3: 背番号を中央に描きます]
#   引数: [center: 印の中心; player: 選手辞書; selected: 選択中ならtrue]
#   戻り値: [void: 描画だけを行います]
# }
func _draw_token(center: Vector2, player: Dictionary, selected: bool) -> void:
	# 選手の区別は背番号と選択の縁で示します。名前は選択中の案内に出します。
	draw_circle(center, TOKEN_RADIUS, Color(0.85, 0.27, 0.26))
	draw_arc(center, TOKEN_RADIUS, 0.0, TAU, 24, Color(0.96, 0.92, 0.80), 2.0 if not selected else 3.0)
	if selected:
		draw_arc(center, TOKEN_RADIUS + 3.0, 0.0, TAU, 24, Color(0.85, 0.66, 0.20), 2.0)
	var font: Font = get_theme_default_font()
	var label: String = TeamEditorNumber.py_text(player.get("背番号", "?"))
	draw_string(font, center + Vector2(-TOKEN_RADIUS, 4.0), label, HORIZONTAL_ALIGNMENT_CENTER, TOKEN_RADIUS * 2.0, 10, Color(0.1, 0.1, 0.1))
	# 名前は印の下に小さく出し、マスの幅に収めます。
	var name_text: String = TeamEditorNumber.py_text(player.get("名前", ""))
	draw_string(font, center + Vector2(-CELL_W / 2.0 + 2.0, 14.0), name_text, HORIZONTAL_ALIGNMENT_CENTER, CELL_W - 4.0, 9, Color(0.05, 0.08, 0.05))
