# {
#   責務: [TeamEditorPlayerPanel: 選手の一覧・追加・削除・陣形の適用と、選択中の選手の基本情報・能力値・スキルを表示します]
#   フィールド: [session: 表示と操作の対象; list: 選手一覧; add_button: 追加; delete_button: 削除; formation: 陣形; apply_button: 陣形の適用; section_buttons: 区分の切替; sections: 区分ごとの表示; fields: 項目名ごとの入力欄; type_select: 選手タイプ; skills: スキル名ごとのチェック; position: 役割の表示; _type_count: 正しいタイプの数]
# }
class_name TeamEditorPlayerPanel
extends HBoxContainer

const BASIC_KEYS: PackedStringArray = ["名前", "選手ID", "背番号", "年齢", "性別", "戦術への忠実さ", "ポジションX", "ポジションY"]

var session: TeamEditorSession
var list: ItemList
var add_button: Button
var delete_button: Button
var formation: OptionButton
var apply_button: Button
var section_buttons: Array[Button] = []
var sections: Array[Control] = []
var fields: Dictionary = {}
var type_select: OptionButton
var skills: Dictionary = {}
var position_label: Label
var formation_grid: TeamEditorFormationGrid
var formation_template: OptionButton
var _type_count: int = 0


# {
#   責務: [_init: 表示対象を受け取り、左の一覧と右の区分を組み立てます]
#   処理: [1: 一覧側を作ります; 2: 基本情報・能力の区分・スキルの順に区分を作ります]
#   引数: [target_session: 表示と操作の対象]
#   戻り値: [void: 子部品を追加します]
# }
func _init(target_session: TeamEditorSession = null) -> void:
	session = target_session
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_sidebar()
	var right: VBoxContainer = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(right)
	var tabs: HFlowContainer = HFlowContainer.new()
	right.add_child(tabs)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	var stack: VBoxContainer = VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(stack)
	_add_section(tabs, stack, "基本", _build_basic())
	var groups: Dictionary = TeamEditorContract.values()["stat_groups"] as Dictionary
	for group: String in groups:
		var grid: GridContainer = _grid(4)
		for key: String in groups[group] as Array:
			_add_field(grid, key)
		_add_section(tabs, stack, group, grid)
	_add_section(tabs, stack, "スキル", _build_skills())
	_add_section(tabs, stack, "陣形", _build_formation())
	show_section(0)


# {
#   責務: [show_section: 指定の区分だけを表示します]
#   処理: [1: 表示と切替ボタンの状態を合わせます]
#   引数: [index: 区分の番号]
#   戻り値: [void: 表示を切り替えます]
# }
func show_section(index: int) -> void:
	for number: int in sections.size():
		sections[number].visible = number == index
		section_buttons[number].set_pressed_no_signal(number == index)


# {
#   責務: [refresh: 下書きの選手一覧と選択中の選手を表示へ反映します]
#   処理: [1: 一覧の行を合わせます; 2: 選択中の選手の欄を更新し、中身のある選手がいなければ編集を止めます; 3: 一覧が空の時だけ削除を止めます]
#   引数: []
#   戻り値: [void: 下書きが無ければ何もしません]
# }
func refresh() -> void:
	if session.draft == null:
		return
	formation_grid.queue_redraw()
	var player: Dictionary = session.draft.current_player()
	_refresh_list()
	var missing: bool = player.is_empty()
	# 空の行も削除できるようにします。
	delete_button.disabled = session.draft.players().is_empty()
	type_select.disabled = missing
	for key: String in fields:
		var field: TeamEditorField = fields[key] as TeamEditorField
		field.show_value(str(player.get(key, "")))
		field.line.editable = not missing
	TeamEditorWidgets.show_value(type_select, str(player.get("プレイヤータイプ", "")), _type_count)
	var held: Array = player["スキル"] as Array if player.get("スキル") is Array else []
	for skill: String in skills:
		var check: CheckBox = skills[skill] as CheckBox
		check.set_pressed_no_signal(held.has(skill))
		check.disabled = missing
	position_label.text = "役割: " + str(player.get("ポジション", "-"))


# {
#   責務: [_refresh_list: 選手一覧の行を現在の内容へ合わせます]
#   処理: [1: 件数が違えば作り直します; 2: 違う行の文字だけを書き換えます; 3: 選択を合わせます]
#   引数: []
#   戻り値: [void: 一覧を更新します]
# }
func _refresh_list() -> void:
	var players: Array = session.draft.players()
	if list.item_count != players.size():
		list.clear()
		for index: int in players.size():
			list.add_item("")
	for index: int in players.size():
		var player: Dictionary = players[index] as Dictionary if players[index] is Dictionary else {}
		var text: String = "%s %s %s" % [player.get("背番号", "-"), player.get("ポジション", "-"), player.get("名前", "（不正な選手）")]
		if list.get_item_text(index) != text:
			list.set_item_text(index, text)
	if not players.is_empty() and not list.is_selected(session.draft.selected_player):
		list.select(session.draft.selected_player)
		list.ensure_current_is_visible()


# {
#   責務: [_build_sidebar: 選手一覧と追加・削除・陣形の部品を作ります]
#   処理: [1: 一覧と操作を縦に並べます]
#   引数: []
#   戻り値: [void: 子部品を追加します]
# }
func _build_sidebar() -> void:
	var column: VBoxContainer = VBoxContainer.new()
	column.custom_minimum_size.x = 280
	add_child(column)
	list = ItemList.new()
	list.accessibility_name = "選手一覧"
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.item_selected.connect(func(index: int) -> void:
		session.draft.selected_player = index
		session.edited(false))
	column.add_child(list)
	var actions: HBoxContainer = HBoxContainer.new()
	column.add_child(actions)
	add_button = TeamEditorWidgets.button("選手を追加", func() -> void:
		session.draft.add_player()
		session.edited())
	actions.add_child(add_button)
	delete_button = TeamEditorWidgets.button("選手を削除", func() -> void:
		session.draft.delete_player()
		session.edited())
	actions.add_child(delete_button)
	var shape: HBoxContainer = HBoxContainer.new()
	column.add_child(shape)
	formation = TeamEditorWidgets.options("陣形", (TeamEditorContract.values()["formation_templates"] as Dictionary).keys())
	shape.add_child(formation)
	apply_button = TeamEditorWidgets.button("陣形を適用", func() -> void:
		session.edited(session.draft.apply_formation(TeamEditorWidgets.value_of(formation))))
	shape.add_child(apply_button)


# {
#   責務: [_build_basic: 基本情報の区分を作ります]
#   処理: [1: 基本の入力欄と選手タイプと役割を並べます]
#   引数: []
#   戻り値: [Control: 区分の部品]
# }
func _build_basic() -> Control:
	var grid: GridContainer = _grid(4)
	for key: String in BASIC_KEYS:
		_add_field(grid, key)
	type_select = TeamEditorWidgets.options("プレイヤータイプ", TeamEditorContract.values()["player_types"] as Array)
	_type_count = type_select.item_count
	type_select.item_selected.connect(func(_index: int) -> void:
		session.edited(session.draft.set_player_field("プレイヤータイプ", TeamEditorWidgets.value_of(type_select))))
	grid.add_child(TeamEditorWidgets.caption("プレイヤータイプ"))
	grid.add_child(type_select)
	position_label = TeamEditorWidgets.caption("")
	grid.add_child(position_label)
	return grid


# {
#   責務: [_build_skills: スキルの区分を作ります]
#   処理: [1: 全選択と全解除を置きます; 2: スキルごとのチェックを格子に並べます]
#   引数: []
#   戻り値: [Control: 区分の部品]
# }
func _build_skills() -> Control:
	var column: VBoxContainer = VBoxContainer.new()
	var actions: HBoxContainer = HBoxContainer.new()
	column.add_child(actions)
	for entry: Array in [["全選択", true], ["全解除", false]]:
		var enabled: bool = entry[1] as bool
		actions.add_child(TeamEditorWidgets.button(entry[0] as String, func() -> void:
			session.edited(session.draft.set_all_skills(enabled))))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 4
	column.add_child(grid)
	for skill: String in TeamEditorDraft.skill_names():
		var check: CheckBox = CheckBox.new()
		check.text = skill
		check.accessibility_name = skill
		check.toggled.connect(func(pressed: bool) -> void: session.edited(session.draft.set_skill(skill, pressed)))
		skills[skill] = check
		grid.add_child(check)
	return column


# {
#   責務: [_build_formation: 陣形の区分を作ります（マスのドラッグ・クリック・キーボード配置と、ひな形の適用）]
#   処理: [1: 配置の格子を作り、選手一覧と選択を渡します; 2: ひな形の選択と適用を並べます]
#   引数: []
#   戻り値: [Control: 区分の部品]
# }
func _build_formation() -> Control:
	var column: VBoxContainer = VBoxContainer.new()
	formation_grid = TeamEditorFormationGrid.new()
	formation_grid.players_source = func() -> Array: return session.draft.players() if session.draft != null else []
	formation_grid.selected_source = func() -> int: return session.draft.selected_player if session.draft != null else -1
	formation_grid.place_requested.connect(func(x: int, y: int) -> void: session.place_player(x, y))
	formation_grid.select_requested.connect(func(index: int) -> void:
		session.draft.selected_player = index
		session.edited(false))
	# ひな形の行は格子の上に置き、下端で切れないようにします。
	var shape: HBoxContainer = HBoxContainer.new()
	column.add_child(shape)
	formation_template = TeamEditorWidgets.options("陣形", (TeamEditorContract.values()["formation_templates"] as Dictionary).keys())
	shape.add_child(formation_template)
	shape.add_child(TeamEditorWidgets.button("ひな形を適用", func() -> void:
		session.edited(session.draft.apply_formation(TeamEditorWidgets.value_of(formation_template)))))
	column.add_child(formation_grid)
	return column

# {
#   責務: [_grid: 区分に使う格子を作ります]
#   処理: [1: 列数と間隔を設定します]
#   引数: [columns: 列数]
#   戻り値: [GridContainer: 格子]
# }
func _grid(columns: int) -> GridContainer:
	var grid: GridContainer = GridContainer.new()
	grid.columns = columns
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	return grid


# {
#   責務: [_add_field: 項目名と入力欄を格子へ足します]
#   処理: [1: 入力欄を作ってシグナルをつなぎます]
#   引数: [grid: 足し先; key: 項目名]
#   戻り値: [void: fieldsへ登録します]
# }
func _add_field(grid: GridContainer, key: String) -> void:
	var field: TeamEditorField = TeamEditorField.new(key)
	field.typed.connect(func(edited_key: String, value: String) -> void: session.edited(session.draft.set_player_field(edited_key, value)))
	field.stepped.connect(func(edited_key: String, delta: int) -> void: session.edited(session.draft.step(true, edited_key, delta)))
	fields[key] = field
	grid.add_child(TeamEditorWidgets.caption(key))
	grid.add_child(field)


# {
#   責務: [_add_section: 区分と切替ボタンを登録します]
#   処理: [1: ボタンを押すとその区分を表示します]
#   引数: [tabs: ボタンの置き場; stack: 区分の置き場; title: 区分名; body: 区分の部品]
#   戻り値: [void: 区分を追加します]
# }
func _add_section(tabs: HFlowContainer, stack: VBoxContainer, title: String, body: Control) -> void:
	var button: Button = TeamEditorWidgets.button(title, show_section.bind(sections.size()))
	button.toggle_mode = true
	tabs.add_child(button)
	stack.add_child(body)
	section_buttons.append(button)
	sections.append(body)
