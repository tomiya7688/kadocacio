class_name MatchPlayerList
extends PanelContainer
# {
#   責務: [MatchPlayerList: 両チームのピッチ上の選手を一覧で表示し、閉じる操作を持ちます]
#   フィールド: [close_button: 閉じるボタン; rank_button: 通常表示と能力ランク表示の切替; rank_mode: 能力ランク表示中か（閉じても保持します）; _title・_subtitle: 見出しと分類の説明; _columns: チームごとの欄; _rows: チームごとの行の表示]
#   補足: [開いていても試合は止めません（Pythonの選手一覧と同じ）。表示中だけ親が選手の値を読んで渡します。能力ランクは元の能力（raw）から求めるため、試合中の消耗では変わりません]
# }

signal close_pressed
signal rank_toggled

const ROW_HEIGHT: float = 22.0

var close_button: Button
var rank_button: Button
var rank_mode: bool = false
var _title: Label
var _subtitle: Label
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
	# 上端は得点表示の帯（高さ74まで）の下、下端は操作の帯（下から74まで）の上に置きます。
	offset_top = 84.0
	offset_right = -32.0
	offset_bottom = -84.0
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	add_child(column)
	var header: HBoxContainer = HBoxContainer.new()
	column.add_child(header)
	_title = Label.new()
	_title.accessibility_name = "選手一覧"
	_title.add_theme_font_size_override("font_size", 20)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	rank_button = Button.new()
	rank_button.custom_minimum_size = Vector2(220, 34)
	rank_button.pressed.connect(toggle_rank_mode)
	header.add_child(rank_button)
	_subtitle = Label.new()
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle.add_theme_font_size_override("font_size", 12)
	column.add_child(_subtitle)
	close_button = Button.new()
	close_button.text = "閉じる (L)"
	close_button.accessibility_name = "選手一覧を閉じる"
	close_button.custom_minimum_size = Vector2(140, 34)
	close_button.pressed.connect(close_pressed.emit)
	header.add_child(close_button)
	var teams: HBoxContainer = HBoxContainer.new()
	teams.add_theme_constant_override("separation", 24)
	teams.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 行が窓の高さに収まらない時も操作の帯に重ならないよう、チームの欄は縦に送れる器へ入れます。
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	scroll.add_child(teams)
	_refresh_mode_labels()
	for index: int in 2:
		var team_column: VBoxContainer = VBoxContainer.new()
		team_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		teams.add_child(team_column)
		_columns.append(team_column)
	hide()


# {
#   責務: [show_rows: 両チームの選手の行を表示します]
#   処理: [1: チームごとに数えながら行を作る・取り出す; 2: 各行に背番号・役割・名前・状態・スタミナを書く（能力ランク表示なら二段目にランク）; 3: 余った行は空にする; 4: 行の高さを表示の状態に合わせる]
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
	_apply_row_height()
	show()


# {
#   責務: [toggle_rank_mode: 通常表示と能力ランク表示を切り替え、親に選手の値を読み直させます]
#   処理: [1: 表示の状態を反転する; 2: 見出しと切替ボタンを合わせる; 3: rank_toggledを出す]
#   引数: []
#   戻り値: [void: 表示を更新します（親が次の描画で行を作り直します）]
# }
func toggle_rank_mode() -> void:
	rank_mode = not rank_mode
	_refresh_mode_labels()
	rank_toggled.emit()


# {
#   責務: [_refresh_mode_labels: 表示の状態に合わせて見出し・分類の説明・切替ボタンの文字を書きます]
#   処理: [1: 能力ランク表示なら分類の説明（短い名前と表示名）を出す; 2: 通常表示なら説明を隠す; 3: 切替ボタンの文字と案内の名前を合わせる]
#   引数: []
#   戻り値: [void: 表示だけを更新します]
# }
func _refresh_mode_labels() -> void:
	if _title == null:
		return
	_title.text = "選手一覧・能力ランク（試合は進行中）" if rank_mode else "選手一覧・状態（試合は進行中）"
	_subtitle.visible = rank_mode
	if rank_mode:
		var text: String = ""
		for index: int in TeamRank.categories().size():
			var entry: Dictionary = TeamRank.categories()[index] as Dictionary
			# 区切りは分類の間だけに入れます。
			if index > 0:
				text += "  "
			text += "%s=%s" % [str(entry.get("short", "?")), str(entry.get("label", ""))]
		_subtitle.text = text
	rank_button.text = "表示 (G)：能力ランク" if rank_mode else "表示 (G)：試合中状態"
	rank_button.accessibility_name = "能力ランク表示の切替（キー G）"


# {
#   責務: [_apply_row_height: 能力ランク表示の時だけ、行を二段の高さにします]
#   処理: [1: 両チームの全ての行を数える; 2: 能力ランク表示なら二段分、通常なら一段分の高さにする]
#   引数: []
#   戻り値: [void: 行の高さを更新します]
# }
func _apply_row_height() -> void:
	var height: float = ROW_HEIGHT * 2.0 if rank_mode else ROW_HEIGHT
	for side: String in ["HOME", "AWAY"]:
		for node: Variant in _rows[side] as Array:
			(node as Label).custom_minimum_size = Vector2(0, height)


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
	var text: String = "%s%2d %s %s（%s） %s  スタミナ %.0f/%.0f %.0f%%" % [
		mark, row["number"] as int, row["role"] as String, row["name"] as String, row["player_type"] as String,
		status, stamina, stamina_max, (row["stamina_ratio"] as float) * 100.0,
	]
	# 能力ランクは二段目に分け、一段目の状態の文字を切らないようにします。
	if rank_mode:
		text += "\n" + str(row["grade_text"])
	return text
