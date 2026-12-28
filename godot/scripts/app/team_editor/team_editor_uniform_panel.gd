# {
#   責務: [TeamEditorUniformPanel: ユニフォームの部位選択・色選択・描画・全面塗り・反転・初期化・書出し・読込を画面に並べ、操作を編集処理へ渡します]
#   フィールド: [session: 表示と操作の対象; part_buttons: 部位の切替; grid: 画素の格子; preview: 試合表示のプレビュー; palette_buttons: 色の切替; picked: 抽出した色の見本（パレットに無い時だけ表示）; selected_label: 選択中の描画色の表示; status: 案内; export_button: 書出し; files: 読込の一覧（スクロール内）; _part: 選択中の部位; _color: 選択中の描画色; _picked_value: 抽出した色の値; _listed: 一覧に出した保存先; _shown_colors: 色見本に出しているPとSの描画色]
# }
class_name TeamEditorUniformPanel
extends VBoxContainer

var session: TeamEditorSession
var part_buttons: Array[Button] = []
var grid: TeamEditorUniformGrid
var preview: TeamEditorUniformPreview
var palette_buttons: Array[Button] = []
var picked: Button
var selected_label: Label
var status: Label
var export_button: Button
var files: VBoxContainer
var _part: String = "胸"
var _color: String = "P"
var _picked_value: String = ""
var _listed: PackedStringArray = PackedStringArray()
var _palette_values: Array = []
var _shown_colors: Array = []
# 色見本の枠の色です。明るい色にも暗い色にも枠が見えるよう、金と濃い紺を使います。
const GOLD_BORDER: Color = Color(0.965, 0.745, 0.192)
const INK_BORDER: Color = Color(0.110, 0.129, 0.169)


# {
#   責務: [_init: 編集対象を受け取り、画面の部品を組み立てます]
#   処理: [1: 部位の切替・格子・色・操作ボタン・書出しと読込を並べます; 2: 部位の表示を初期状態にします]
#   引数: [target_session: 表示と操作の対象]
#   戻り値: [void: 部品を組み立てます]
# }
func _init(target_session: TeamEditorSession = null) -> void:
	session = target_session
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var parts: HBoxContainer = HBoxContainer.new()
	add_child(parts)
	for part: String in TeamUniformEdit.part_sizes():
		var button: Button = TeamEditorWidgets.button(part, _select_part.bind(part))
		button.toggle_mode = true
		parts.add_child(button)
		part_buttons.append(button)
	var body: HBoxContainer = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(body)
	grid = TeamEditorUniformGrid.new()
	grid.rows_source = func() -> Array: return _rows()
	grid.resolve_color = _resolve
	grid.paint_requested.connect(func(x: int, y: int) -> void: _run("paint", x, y))
	grid.pick_requested.connect(_pick)
	body.add_child(grid)
	var side: VBoxContainer = VBoxContainer.new()
	body.add_child(side)
	preview = TeamEditorUniformPreview.new()
	preview.rows_source = _parts
	preview.resolve_color = _resolve
	body.add_child(preview)
	var palette: GridContainer = GridContainer.new()
	palette.columns = 6
	side.add_child(palette)
	var swatches: Array = ["P", "S"]
	swatches.append_array(palette_colors())
	for value: String in swatches:
		var swatch: Button = Button.new()
		swatch.toggle_mode = true
		_palette_values.append(value)
		swatch.custom_minimum_size = Vector2(36, 28)
		swatch.text = value if value in ["P", "S"] else ""
		swatch.tooltip_text = "色 " + value
		_paint_swatch(swatch, _resolve(value), false)
		swatch.pressed.connect(_select_color.bind(value))
		palette.add_child(swatch)
		palette_buttons.append(swatch)
	# パレットに無い色を抽出した時だけ見せる見本です。押すと、その色を描画色にします。
	picked = Button.new()
	picked.toggle_mode = true
	picked.custom_minimum_size = Vector2(36, 28)
	picked.accessibility_name = "抽出した色"
	picked.visible = false
	picked.pressed.connect(func() -> void: _select_color(_picked_value))
	palette.add_child(picked)
	selected_label = TeamEditorWidgets.caption("")
	side.add_child(selected_label)
	var actions: HBoxContainer = HBoxContainer.new()
	side.add_child(actions)
	actions.add_child(TeamEditorWidgets.button("全面を塗る", _run.bind("fill", 0, 0)))
	actions.add_child(TeamEditorWidgets.button("左右反転", _run.bind("mirror", 0, 0)))
	actions.add_child(TeamEditorWidgets.button("パーツ初期化", _run.bind("reset", 0, 0)))
	export_button = TeamEditorWidgets.button("現在の模様を書出し", _export)
	side.add_child(export_button)
	status = TeamEditorWidgets.caption("")
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(status)
	# 読込の一覧は件数が増えてもはみ出さないよう、スクロールの中に入れます。
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 96)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(scroll)
	files = VBoxContainer.new()
	files.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(files)
	_select_part("胸")
	_select_color("P")


# {
#   責務: [palette_colors: 色見本のうちPとS以外の色を、契約のユニフォーム色の列から文字列の配列で返します]
#   処理: [1: 契約の編集オプションを読みます; 2: 色の列が配列でなければ空にします; 3: 各値を文字列にして順序を保って返します]
#   引数: []
#   戻り値: [Array: #RRGGBB形式の文字列の配列（契約が無ければ空）]
# }
static func palette_colors() -> Array:
	# PとSは契約に含めず、チームカラーから描画するため、ここでは加えません。
	var options: Variant = TeamEditorContract.values().get("editor_options", {})
	if not options is Dictionary:
		return []
	var source: Variant = (options as Dictionary).get("uniform_palette", [])
	var colors: Array = []
	if source is Array:
		for value: Variant in source as Array:
			colors.append(str(value))
	return colors


# {
#   責務: [_parts: 5部位の行一覧の辞書を、保存内容から返します]
#   処理: [1: 下書きが無ければ空を返します; 2: 正規化済みのユニフォームの部位一覧を返します]
#   引数: []
#   戻り値: [Dictionary: 部位名をキー、行一覧を値とする辞書]
# }
func _parts() -> Dictionary:
	if session == null or session.draft == null:
		return {}
	return session.draft.uniform()["パーツ"] as Dictionary


# {
#   責務: [_rows: 選択中の部位の行一覧を、保存内容から返します]
#   処理: [1: 正規化済みのユニフォームを取り出します; 2: 選択中の部位の行を返します]
#   引数: []
#   戻り値: [Array: 行の配列（セッションがなければ空）]
# }
func _rows() -> Array:
	if session == null or session.draft == null:
		return []
	return (session.draft.uniform()["パーツ"] as Dictionary).get(_part, []) as Array


# {
#   責務: [_resolve: 色の文字列を描画色にします（Pの色はチームカラー、Sはそれを暗くした色）]
#   処理: [1: PとSはチームカラーから求めます; 2: 16進の色はそのまま使います]
#   引数: [value: P・S・#RRGGBB]
#   戻り値: [Color: 描画色]
# }
func _resolve(value: String) -> Color:
	var primary: Color = Color("#D84442")
	if session != null and session.draft != null:
		var team_color: String = str(session.draft.info().get("チームカラー", "#D84442"))
		primary = Color(team_color) if TeamUniformEdit.is_color(team_color) and team_color.begins_with("#") else primary
	if value == "P":
		return primary
	if value == "S":
		return Color(primary.r * 0.66, primary.g * 0.66, primary.b * 0.66)
	return Color(value) if TeamUniformEdit.is_color(value) else primary


# {
#   責務: [_refresh_swatches: PとSの色見本の背景を、現在のチームカラーに合わせて更新します]
#   処理: [1: PとSの現在の描画色を求めます; 2: 前回と同じ色なら何もしません; 3: 変わった時だけ色見本の背景を差し替えます]
#   引数: []
#   戻り値: [void: 色見本の表示だけを変えます]
# }
func _refresh_swatches() -> void:
	var colors: Array = [_resolve("P"), _resolve("S")]
	if colors == _shown_colors:
		return
	_shown_colors = colors
	for index: int in 2:
		_paint_swatch(palette_buttons[index], colors[index] as Color, _is_selected(str(_palette_values[index])))


# {
#   責務: [_paint_swatch: 色見本の背景と枠を、通常・ホバー・押下の全状態で同じ色にし、選択中は太い金の枠、非選択は細い暗い枠で示します]
#   処理: [1: 枠の色と太さを選択の有無で決めます; 2: 4つの状態（normal・hover・pressed・hover_pressed）に同じ背景と枠の stylebox を付けます]
#   引数: [button: 色見本のボタン; color: 背景色; selected: 選択中ならtrue]
#   戻り値: [void: ボタンの見た目だけを変えます]
# }
func _paint_swatch(button: Button, color: Color, selected: bool) -> void:
	var border: Color = GOLD_BORDER if selected else INK_BORDER
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var style: StyleBoxFlat = StyleBoxFlat.new()
		style.bg_color = color
		style.border_color = border
		style.set_border_width_all(3 if selected else 1)
		button.add_theme_stylebox_override(state, style)


# {
#   責務: [_is_selected: 値が今の描画色かを返します（P・S・#RRGGBBは大文字小文字を区別しません）]
#   処理: [1: 両方を大文字にして比べます]
#   引数: [value: 色の値]
#   戻り値: [bool: 選択中ならtrue]
# }
func _is_selected(value: String) -> bool:
	return value.to_upper() == _color.to_upper()


# {
#   責務: [_select_part: 描く部位を切り替えます]
#   処理: [1: 切替の表示を合わせます; 2: 格子の大きさを部位に合わせて描き直します]
#   引数: [part: 部位名]
#   戻り値: [void: 表示だけを切り替えます]
# }
func _select_part(part: String) -> void:
	_part = part
	var sizes: Dictionary = TeamUniformEdit.part_sizes()
	var size: Array = sizes.get(part, [6, 6]) as Array
	grid.part_size = Vector2i(size[0] as int, size[1] as int)
	grid.cursor = Vector2i.ZERO
	var names: Array = sizes.keys()
	for index: int in part_buttons.size():
		part_buttons[index].set_pressed_no_signal(str(names[index]) == part)
	grid.queue_redraw()


# {
#   責務: [_select_color: 描画色を切り替えます。パレットに無い色は抽出した色の見本で示します]
#   処理: [1: 選んだ色を保存します; 2: パレットの選択の枠を付け替えます; 3: 無い色なら抽出の見本を出し、選択中の色を表示します]
#   引数: [value: P・S・#RRGGBB]
#   戻り値: [void: 表示だけを変えます]
# }
func _select_color(value: String) -> void:
	_color = value
	var listed: bool = false
	for index: int in palette_buttons.size():
		var same: bool = _is_selected(str(_palette_values[index]))
		palette_buttons[index].set_pressed_no_signal(same)
		_paint_swatch(palette_buttons[index], _resolve(str(_palette_values[index])), same)
		listed = listed or same
	_show_picked(value, not listed)
	selected_label.text = "描画色: " + value


# {
#   責務: [_show_picked: パレットに無い抽出色の見本を出したり隠したりします]
#   処理: [1: 出す時は値と色を覚えて押下状態にします; 2: 隠す時は見本を非表示にします]
#   引数: [value: 抽出した色の値; show: 見本を出すならtrue]
#   戻り値: [void: 見本の表示だけを変えます]
# }
func _show_picked(value: String, show: bool) -> void:
	picked.visible = show
	if not show:
		return
	_picked_value = value
	picked.tooltip_text = "抽出した色 " + value
	_paint_swatch(picked, _resolve(value), true)
	picked.set_pressed_no_signal(true)


# {
#   責務: [_pick: 格子の画素の色を描画色に選びます。画素は変えず、未保存にもしません]
#   処理: [1: 下書きが無い、または範囲外なら何もしません; 2: 画素の値（P・S・#RRGGBB）をそのまま描画色にします; 3: 案内を出します]
#   引数: [x: 横の位置; y: 縦の位置]
#   戻り値: [void: 描画色と案内の表示だけを変えます]
# }
func _pick(x: int, y: int) -> void:
	var rows: Array = _rows()
	if y < 0 or y >= rows.size():
		return
	var row: Array = rows[y] as Array
	if x < 0 or x >= row.size():
		return
	var value: String = str(row[x])
	_select_color(value)
	status.text = "描画色を " + value + " にしました（画素は変わりません）"


# {
#   責務: [_run: 描画の操作を1つ行い、変わった時だけ未保存にします]
#   処理: [1: 編集処理へ渡します; 2: 変わったら編集の通知を出し、書出しの確認待ちを解除します（セッション側）]
#   引数: [action: paint・fill・mirror・reset; x: 横の位置; y: 縦の位置]
#   戻り値: [void: 下書きを書き換えます]
# }
func _run(action: String, x: int, y: int) -> void:
	if session == null or session.draft == null:
		return
	session.edited(session.draft.edit_uniform(action, _part, _color, x, y))
	_redraw()


# {
#   責務: [_export: 模様を書き出します。同じ名前の既存ファイルは、確認の二度押しで置き換えます]
#   処理: [1: 下書きが無ければ何もしません; 2: セッションの書出し処理を呼びます; 3: 案内を更新します]
#   引数: []
#   戻り値: [void: 案内を更新します]
# }
func _export() -> void:
	if session == null or session.draft == null:
		return
	var result: Dictionary = session.export_uniform()
	status.text = str(result.get("message", ""))
	# 書出しで一覧が変わるので、次の表示で作り直します。
	_listed = PackedStringArray()
	refresh()


# {
#   責務: [_redraw: 格子と試合表示のプレビューを、現在の内容で描き直します]
#   処理: [1: 格子の再描画を要求します; 2: プレビューの再描画を要求します]
#   引数: []
#   戻り値: [void: 描画を要求します]
# }
func _redraw() -> void:
	grid.queue_redraw()
	preview.refresh()


# {
#   責務: [refresh: 保存内容・読込の一覧・格子を現在の状態へ合わせます]
#   処理: [1: 格子の再描画を要求します; 2: 読込の一覧を作り直します]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func refresh() -> void:
	if grid == null:
		return
	_redraw()
	_refresh_swatches()
	if session == null:
		return
	# 一覧が変わった時だけ作り直し、編集のたびに焦点やボタンを失わないようにします。
	var listed: PackedStringArray = session.uniform_files()
	if listed == _listed:
		return
	_listed = listed
	for child: Node in files.get_children():
		child.queue_free()
	for path: String in listed:
		var row: HBoxContainer = HBoxContainer.new()
		var label: Label = TeamEditorWidgets.caption(path.get_file().replace(".uniform.json", ""))
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		row.add_child(TeamEditorWidgets.button("読込", _import.bind(path)))
		files.add_child(row)


# {
#   責務: [_import: 選んだユニフォームを読み込み、下書きへ入れます]
#   処理: [1: 読込を試します; 2: 成功なら内容を入れて変わった時だけ未保存にします; 3: 失敗なら理由を示します]
#   引数: [path: 読むファイルの絶対パス]
#   戻り値: [void: 下書きと案内を更新します]
# }
func _import(path: String) -> void:
	if session == null or session.draft == null:
		return
	session.import_uniform(path)
	status.text = session.message
	_redraw()
