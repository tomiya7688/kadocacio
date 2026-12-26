# {
#   責務: [TeamEditorUniformPanel: ユニフォームの部位選択・色選択・描画・全面塗り・反転・初期化・書出し・読込を画面に並べ、操作を編集処理へ渡します]
#   フィールド: [session: 表示と操作の対象; part_buttons: 部位の切替; grid: 画素の格子; palette_buttons: 色の切替; status: 案内; export_button: 書出し; files: 読込の一覧（スクロール内）; _part: 選択中の部位; _color: 選択中の描画色; _listed: 一覧に出した保存先; _shown_colors: 色見本に出しているPとSの描画色]
# }
class_name TeamEditorUniformPanel
extends VBoxContainer

const PALETTE: Array = [
	"#FFFFFF", "#111827", "#D84442", "#2463A7", "#F1C232", "#2E8B57",
	"#8E44AD", "#F28C28", "#74C0FC", "#F4A6C1", "#7F8C8D", "#7A4B2A",
	"#00A6A6", "#EDE6D6", "#B8E986", "#F5F5F5",
]

var session: TeamEditorSession
var part_buttons: Array[Button] = []
var grid: TeamEditorUniformGrid
var palette_buttons: Array[Button] = []
var status: Label
var export_button: Button
var files: VBoxContainer
var _part: String = "胸"
var _color: String = "P"
var _listed: PackedStringArray = PackedStringArray()
var _palette_values: Array = []
var _shown_colors: Array = []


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
	body.add_child(grid)
	var side: VBoxContainer = VBoxContainer.new()
	body.add_child(side)
	var palette: GridContainer = GridContainer.new()
	palette.columns = 6
	side.add_child(palette)
	var swatches: Array = ["P", "S"]
	swatches.append_array(PALETTE)
	for value: String in swatches:
		var swatch: Button = Button.new()
		swatch.toggle_mode = true
		_palette_values.append(value)
		swatch.custom_minimum_size = Vector2(36, 28)
		swatch.text = value if value in ["P", "S"] else ""
		swatch.tooltip_text = "色 " + value
		swatch.add_theme_stylebox_override("normal", _swatch_style(_resolve(value)))
		swatch.pressed.connect(_select_color.bind(value))
		palette.add_child(swatch)
		palette_buttons.append(swatch)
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
		palette_buttons[index].add_theme_stylebox_override("normal", _swatch_style(colors[index] as Color))


# {
#   責務: [_swatch_style: 色見本の背景の枠を作ります]
#   処理: [1: 描画色で背景の枠を作ります]
#   引数: [color: 背景色]
#   戻り値: [StyleBoxFlat: 色見本の枠]
# }
func _swatch_style(color: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = color
	return style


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
#   責務: [_select_color: 描画色を切り替えます]
#   処理: [1: 選んだ色を保存します; 2: 選択の枠を付け替えます]
#   引数: [value: P・S・#RRGGBB]
#   戻り値: [void: 表示だけを変えます]
# }
func _select_color(value: String) -> void:
	_color = value
	for index: int in palette_buttons.size():
		palette_buttons[index].set_pressed_no_signal(str(_palette_values[index]) == value)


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
	grid.queue_redraw()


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
#   責務: [refresh: 保存内容・読込の一覧・格子を現在の状態へ合わせます]
#   処理: [1: 格子の再描画を要求します; 2: 読込の一覧を作り直します]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func refresh() -> void:
	if grid == null:
		return
	grid.queue_redraw()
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
	grid.queue_redraw()
