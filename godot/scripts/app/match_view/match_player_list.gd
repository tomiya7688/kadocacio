class_name MatchPlayerList
extends PanelContainer
# {
#   責務: [MatchPlayerList: 両チームのピッチ上の選手を一覧で表示し、閉じる操作を持ちます]
#   フィールド: [close_button: 閉じるボタン; _columns: チームごとの欄; _rows: チームごとの行の表示]
#   補足: [開いていても試合は止めません（Pythonの選手一覧と同じ）。表示中だけ親が選手の値を読んで渡します。能力ランク表示はGodot側に同じ計算が無いため未実装です]
# }

signal close_pressed

const ROW_HEIGHT: float = 22.0

var close_button: Button
var _columns: Array[VBoxContainer] = []
var _rows: Dictionary = {"HOME": [], "AWAY": []}


# {
#   責務: [_ready: 閉じるボタンと二つのチーム欄を作り、最初は隠します]
#   処理: [1: 見出しと閉じるボタンを作る; 2: HOMEとAWAYの欄を横に並べる; 3: 隠す]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	offset_left = 32.0
	offset_top = 24.0
	offset_right = -32.0
	offset_bottom = -24.0
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	add_child(column)
	var header: HBoxContainer = HBoxContainer.new()
	column.add_child(header)
	var title: Label = Label.new()
	title.text = "選手一覧・状態（試合は進行中）"
	title.accessibility_name = "選手一覧"
	title.add_theme_font_size_override("font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	close_button = Button.new()
	close_button.text = "閉じる (L)"
	close_button.accessibility_name = "選手一覧を閉じる"
	close_button.custom_minimum_size = Vector2(140, 34)
	close_button.pressed.connect(close_pressed.emit)
	header.add_child(close_button)
	var teams: HBoxContainer = HBoxContainer.new()
	teams.add_theme_constant_override("separation", 24)
	teams.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(teams)
	for index: int in 2:
		var team_column: VBoxContainer = VBoxContainer.new()
		team_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		teams.add_child(team_column)
		_columns.append(team_column)
	hide()


# {
#   責務: [show_rows: 両チームの選手の行を表示します]
#   処理: [1: チームごとに数えながら行を作る・取り出す; 2: 各行に背番号・役割・名前・状態・スタミナを書く; 3: 余った行は空にする]
#   引数: [rows: MatchFrameReader.read_player_rowsの値（HOMEとAWAYの順）]
#   戻り値: [void]
# }
func show_rows(rows: Array[Dictionary]) -> void:
	var used: Dictionary = {"HOME": 0, "AWAY": 0}
	for row: Dictionary in rows:
		var side: String = row["side"] as String
		var index: int = used[side] as int
		used[side] = index + 1
		var label: Label = _label_for(side, index)
		label.text = _row_text(row)
		label.accessibility_name = "選手 %s %s" % [side, label.text]
	for side: String in ["HOME", "AWAY"]:
		var list: Array = _rows[side] as Array
		for index: int in range(used[side] as int, list.size()):
			(list[index] as Label).text = ""
	show()


# {
#   責務: [_label_for: チームの行の表示を取得し、無ければその欄に作ります]
#   処理: [1: 既存の行を返す; 2: 無ければチームの欄へ作って登録する]
#   引数: [side: HOMEかAWAY; index: そのチーム内の行の番号]
#   戻り値: [Label: 行の表示]
# }
func _label_for(side: String, index: int) -> Label:
	var list: Array = _rows[side] as Array
	if index < list.size():
		return list[index] as Label
	var node: Label = Label.new()
	node.add_theme_font_size_override("font_size", 13)
	node.clip_text = true
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.custom_minimum_size = Vector2(0, ROW_HEIGHT)
	_columns[0 if side == "HOME" else 1].add_child(node)
	list.append(node)
	return node


# {
#   責務: [_row_text: 一人分の表示文字を作ります]
#   処理: [1: 背番号と役割と名前を並べる; 2: 保持者・退場・警告・スタミナを付ける]
#   引数: [row: 選手の値]
#   戻り値: [String: 表示文字]
# }
func _row_text(row: Dictionary) -> String:
	var status: String = ""
	var cards: int = row["yellow_cards"] as int
	if row["sent_off"] as bool:
		status = "退場"
	elif cards > 0:
		status = "黄%d" % cards
	var mark: String = ""
	if row["owner"] as bool:
		mark = "● "
	var stamina: float = row["stamina"] as float
	var stamina_max: float = row["stamina_max"] as float
	return "%s%2d %s %s（%s） %s  スタミナ %.0f/%.0f %.0f%%" % [
		mark, row["number"] as int, row["role"] as String, row["name"] as String, row["player_type"] as String,
		status, stamina, stamina_max, (row["stamina_ratio"] as float) * 100.0,
	]
