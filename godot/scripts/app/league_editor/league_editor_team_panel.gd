# {
#   責務: [LeagueEditorTeamPanel: 表示中のリーグへチームを追加・解除・優先させる一覧です。999件でも画面の窓の中の行だけを作ります]
#   フィールド: [folder_selector: フォルダの絞込; filter_edit: チーム名の絞込; count_label: 件数; detail_box: チームの詳細（開いた時だけ見せる）; detail_title: 詳細の名前; detail_info: 詳細の基本情報; detail_text: 詳細の紹介; scroll: 縦の表示領域; content: 行を置く領域（全行の高さを持つ）; _session: 画面の状態; _actions: 操作の中継; _rows: 絞込後の行; _folder_values: フォルダの絞込の値; _first: 作った行の最初の番号; _last: 作った行の次の番号]
#   補足: [行の高さは固定です（LeagueEditorRows.ROW_HEIGHT）。窓の外の行は作らず、表示位置が変わった時だけ作り直します]
# }
class_name LeagueEditorTeamPanel
extends VBoxContainer

var folder_selector: OptionButton
var filter_edit: LineEdit
var count_label: Label
var priority_note: Label
var detail_box: PanelContainer
var detail_title: Label
var detail_info: Label
var detail_text: Label
var scroll: ScrollContainer
var content: Control
var _session: LeagueEditorSession
var _actions: LeagueEditorActions
var _rows: Array = []
var _folder_values: Array = []
var _first: int = -1
var _last: int = -1


# {
#   責務: [_init: 操作する状態と中継を受け取ります]
#   処理: [1: 状態と中継を覚えます]
#   引数: [session: 画面の状態; actions: 操作の中継]
#   戻り値: [void: 部品はまだ作りません]
# }
func _init(session: LeagueEditorSession, actions: LeagueEditorActions) -> void:
	_session = session
	_actions = actions


# {
#   責務: [_ready: 絞込・詳細・縦の一覧を作り、状態の変化と表示位置の変化をつなぎます]
#   処理: [1: フォルダと名前の絞込を並べます; 2: 詳細の枠を作り隠します; 3: 縦の一覧と全行の高さの領域を作ります; 4: 表示位置・大きさ・キー操作をつなぎ、一度写します]
#   引数: []
#   戻り値: [void: 子部品を追加します]
# }
func _ready() -> void:
	# 残りの高さをチーム一覧へ渡します（画面の下まで一覧を伸ばします）。
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var bar: HFlowContainer = HFlowContainer.new()
	add_child(bar)
	priority_note = UiLayout.label(LeagueEditorSession.PRIORITY_TEMPLATE_NOTE, 12)
	priority_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(priority_note)
	bar.add_child(TeamEditorWidgets.caption("フォルダ"))
	folder_selector = OptionButton.new()
	folder_selector.accessibility_name = "フォルダで絞込"
	folder_selector.custom_minimum_size = Vector2(220, 36)
	folder_selector.item_selected.connect(_on_folder_selected)
	bar.add_child(folder_selector)
	bar.add_child(TeamEditorWidgets.caption("名前"))
	filter_edit = LineEdit.new()
	filter_edit.placeholder_text = "チーム名・IDで絞込"
	filter_edit.accessibility_name = "チーム名で絞込"
	filter_edit.custom_minimum_size = Vector2(220, 36)
	filter_edit.text_changed.connect(_on_filter_changed)
	bar.add_child(filter_edit)
	count_label = UiLayout.label("", 13)
	bar.add_child(count_label)
	detail_box = PanelContainer.new()
	detail_box.visible = false
	add_child(detail_box)
	var detail: VBoxContainer = VBoxContainer.new()
	detail_box.add_child(detail)
	detail_title = UiLayout.label("", 18)
	detail.add_child(detail_title)
	detail_info = UiLayout.label("", 13)
	detail.add_child(detail_info)
	detail_text = UiLayout.label("", 13)
	detail_text.max_lines_visible = 4
	detail.add_child(detail_text)
	detail.add_child(TeamEditorWidgets.button("閉じる", _session.open_detail.bind("")))
	scroll = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 200)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.focus_mode = Control.FOCUS_ALL
	scroll.gui_input.connect(_on_list_input)
	scroll.resized.connect(_render.bind(false))
	add_child(scroll)
	content = Control.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	scroll.get_v_scroll_bar().value_changed.connect(_on_scrolled)
	_session.changed.connect(refresh)
	refresh()


# {
#   責務: [refresh: フォルダ・件数・行・詳細を今の状態に合わせます]
#   処理: [1: フォルダの一覧を作り直します; 2: 絞込後の行を作り、見出しの配置数を数えます; 3: 全行の高さを決めて窓を作り直します; 4: 詳細を写します]
#   引数: []
#   戻り値: [void: 表示だけを変えます]
# }
func refresh() -> void:
	if folder_selector == null or _session.state == null:
		return
	priority_note.visible = not _session.season_mode
	_sync_folders()
	_rows = _session.team_rows()
	_count_placed()
	content.custom_minimum_size.y = _rows.size() * LeagueEditorRows.ROW_HEIGHT
	_render(true)
	_show_detail()


# {
#   責務: [_sync_folders: フォルダの絞込の一覧を作り、今の選択を選びます]
#   処理: [1: すべてのフォルダと各フォルダを並べます; 2: 今の絞込のフォルダを選びます]
#   引数: []
#   戻り値: [void: 一覧を作り直します]
# }
func _sync_folders() -> void:
	folder_selector.clear()
	_folder_values = [LeagueEditorRows.ALL_FOLDERS]
	_folder_values.append_array(LeagueEditorRows.folder_names(_session.state.team_choices))
	for value: Variant in _folder_values:
		folder_selector.add_item(str(value))
	var index: int = _folder_values.find(_session.team_folder)
	folder_selector.select(maxi(index, 0))


# {
#   責務: [_count_placed: 各フォルダの見出しに、表示中のリーグへ配置済みの数と総数を入れます]
#   処理: [1: 行を順に見て、見出しの後のチームの配置を数えます; 2: 見出しに数を書きます; 3: 全体の件数を表示します]
#   引数: []
#   戻り値: [void: 行の辞書へ数を書き足します]
# }
func _count_placed() -> void:
	var header: Dictionary = {}
	var total_teams: int = 0
	for row: Dictionary in _rows:
		if row["kind"] == "folder":
			header = row
			header["placed"] = 0
			total_teams += JsonValue.integer(row["total"])
			continue
		for team: Variant in row["teams"]:
			if _session.state.team_in_league(str((team as Dictionary)["id"]), _session.view_league):
				header["placed"] = JsonValue.integer(header["placed"]) + 1
	count_label.text = "%d チーム（%s）" % [total_teams, _session.view_league if not _session.view_league.is_empty() else "リーグなし"]


# {
#   責務: [_render: 窓の範囲が変わった時だけ、その範囲の行を作り直します]
#   処理: [1: 表示位置から窓を求めます; 2: 前と同じ範囲で強制でなければ何もしません; 3: 古い行を外して窓の行だけを作ります]
#   引数: [force: 範囲が同じでも作り直すか]
#   戻り値: [void: 行の子を作り直します]
# }
func _render(force: bool) -> void:
	if content == null:
		return
	var range: Vector2i = LeagueEditorRows.window(_rows.size(), scroll.scroll_vertical, scroll.size.y)
	if not force and range.x == _first and range.y == _last:
		return
	_first = range.x
	_last = range.y
	var focus_key: String = LeagueEditorFocus.remember(content)
	for child: Node in content.get_children():
		content.remove_child(child)
		child.queue_free()
	for index: int in range(range.x, range.y):
		content.add_child(_build_row(_rows[index] as Dictionary, index))
	LeagueEditorFocus.restore(content, focus_key)


# {
#   責務: [_build_row: 1行（フォルダの見出しか、チームの並び）を作ります]
#   処理: [1: 行の高さと横幅を決めます; 2: 見出しなら名前と配置数を、チームの並びなら各チームの欄を入れます]
#   引数: [row: 行の辞書; index: 行の番号]
#   戻り値: [Control: 作った行]
# }
func _build_row(row: Dictionary, index: int) -> Control:
	var box: HBoxContainer = HBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	box.offset_top = index * LeagueEditorRows.ROW_HEIGHT
	box.offset_bottom = index * LeagueEditorRows.ROW_HEIGHT + LeagueEditorRows.ROW_HEIGHT - 4
	if row["kind"] == "folder":
		var title: Label = UiLayout.label("フォルダ　%s" % str(row["folder"]), 14)
		title.clip_text = true
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.tooltip_text = str(row["folder"])
		title.autowrap_mode = TextServer.AUTOWRAP_OFF
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(title)
		var counts: Label = UiLayout.label("%d/%d チーム配置" % [JsonValue.integer(row.get("placed", 0)), JsonValue.integer(row["total"])], 13)
		counts.autowrap_mode = TextServer.AUTOWRAP_OFF
		box.add_child(counts)
		return box
	for team: Variant in row["teams"]:
		box.add_child(_build_cell(team as Dictionary))
	return box


# {
#   責務: [_build_cell: チーム1人分の欄（名前・所属・追加か外す・優先・詳細）を作ります]
#   処理: [1: 名前と所属の文字を作ります（長い時は省略します）; 2: 追加か外すと、優先（参加中で優先でない時）と詳細の押しボタンを並べます]
#   引数: [team: チームの選択肢]
#   戻り値: [Control: 欄]
# }
func _build_cell(team: Dictionary) -> Control:
	var team_id: String = str(team.get("id", ""))
	var league: String = _session.view_league
	var state: LeagueSeasonState = _session.state
	var selected: bool = not league.is_empty() and state.team_in_league(team_id, league)
	var priority: String = str(state.league_memberships.get(team_id, ""))
	var participations: Array = state.league_participations.get(team_id, []) as Array
	var cell: HBoxContainer = HBoxContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var texts: VBoxContainer = VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.add_child(texts)
	# 名前は空きいっぱいまで出し、入りきらない時だけ省略記号にします（全文はツールチップで見せます）。
	var full_name: String = str(team.get("name", team_id))
	var name_label: Label = UiLayout.label(full_name, 14)
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.tooltip_text = full_name
	texts.add_child(name_label)
	var parts: PackedStringArray = []
	for league_name: Variant in participations:
		parts.append(("★" if str(league_name) == priority else "") + str(league_name))
	var status_text: String = " / ".join(parts) if not parts.is_empty() else "未所属"
	var status: Label = UiLayout.label(status_text, 11)
	status.autowrap_mode = TextServer.AUTOWRAP_OFF
	status.clip_text = true
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status.tooltip_text = status_text
	texts.add_child(status)
	var assign: Button = LeagueEditorFocus.mark(TeamEditorWidgets.button("外す" if selected else "追加", _actions.assign_team.bind(team_id)), "team:%s:assign" % team_id) as Button
	assign.custom_minimum_size.x = 64
	assign.disabled = league.is_empty()
	cell.add_child(assign)
	if selected and priority != league and _session.season_mode:
		var rank: Button = LeagueEditorFocus.mark(TeamEditorWidgets.button("優先", _actions.priority_team.bind(team_id)), "team:%s:rank" % team_id) as Button
		rank.custom_minimum_size.x = 60
		cell.add_child(rank)
	var detail: Button = LeagueEditorFocus.mark(TeamEditorWidgets.button("詳細", _session.open_detail.bind(team_id)), "team:%s:detail" % team_id) as Button
	detail.custom_minimum_size.x = 60
	cell.add_child(detail)
	return cell


# {
#   責務: [_show_detail: チームの詳細を開いている時だけ、その内容を見せます]
#   処理: [1: 詳細のチームが無ければ枠を隠します; 2: 監督・戦術・参加・ホームコート・紹介を写します]
#   引数: []
#   戻り値: [void: 表示だけを変えます]
# }
func _show_detail() -> void:
	var team_id: String = _session.detail_team_id
	var choice: Variant = _session.state.choices_by_id.get(team_id) if not team_id.is_empty() else null
	detail_box.visible = choice is Dictionary
	if not choice is Dictionary:
		return
	var team: Dictionary = choice as Dictionary
	var leagues: Array = _session.state.league_participations.get(team_id, []) as Array
	detail_title.text = str(team.get("name", team_id)) + ("　" + str(team.get("short", "")) if not str(team.get("short", "")).is_empty() else "")
	detail_info.text = "監督 %s　/　戦術 %s　/　参加 %s\nホームコート　%s" % [
		str(team.get("manager", "未設定")) if not str(team.get("manager", "")).is_empty() else "未設定",
		str(team.get("tactic_label", "バランス")),
		"・".join(PackedStringArray(leagues)) if not leagues.is_empty() else "未所属",
		str(team.get("home_court", "未設定")) if not str(team.get("home_court", "")).is_empty() else "未設定",
	]
	var description: String = str(team.get("description", "")).strip_edges()
	detail_text.text = description if not description.is_empty() else "チーム紹介はまだ登録されていません。"


# {
#   責務: [_on_folder_selected: フォルダの絞込を変えます]
#   処理: [1: 選んだフォルダを状態へ渡し、一覧の先頭へ戻します]
#   引数: [index: 選んだ番号]
#   戻り値: [void: 表示は状態から更新します]
# }
func _on_folder_selected(index: int) -> void:
	if index < 0 or index >= _folder_values.size():
		return
	_session.set_team_filter(str(_folder_values[index]), filter_edit.text)
	scroll.scroll_vertical = 0


# {
#   責務: [_on_scrolled: 縦の表示位置が動いた時に、窓の範囲が変われば行を作り直します]
#   処理: [1: 範囲の変化の確認を_renderへ任せます]
#   引数: [_value: 新しい表示位置（使いません）]
#   戻り値: [void: 行の子を必要な時だけ作り直します]
# }
func _on_scrolled(_value: float) -> void:
	_render(false)


# {
#   責務: [_on_filter_changed: 名前の絞込を変えます]
#   処理: [1: 入力を状態へ渡し、一覧の先頭へ戻します]
#   引数: [text: 入力された文字]
#   戻り値: [void: 表示は状態から更新します]
# }
func _on_filter_changed(text: String) -> void:
	_session.set_team_filter(_session.team_folder, text)
	scroll.scroll_vertical = 0


# {
#   責務: [_on_list_input: 一覧にフォーカスがある時の上下・ページ送り・先頭と末尾のキーを扱います]
#   処理: [1: キーを表示位置の移動量へ変えます; 2: 行の大きさで表示位置を動かします]
#   引数: [event: 入力の出来事]
#   戻り値: [void: 表示位置だけを変えます]
# }
func _on_list_input(event: InputEvent) -> void:
	if not event is InputEventKey or not (event as InputEventKey).pressed or (event as InputEventKey).echo:
		return
	var step: float = 0.0
	if event.is_action("ui_down"):
		step = LeagueEditorRows.ROW_HEIGHT
	elif event.is_action("ui_up"):
		step = -LeagueEditorRows.ROW_HEIGHT
	elif event.is_action("ui_page_down"):
		step = scroll.size.y
	elif event.is_action("ui_page_up"):
		step = -scroll.size.y
	else:
		return
	scroll.scroll_vertical = int(scroll.scroll_vertical + step)
	scroll.accept_event()
