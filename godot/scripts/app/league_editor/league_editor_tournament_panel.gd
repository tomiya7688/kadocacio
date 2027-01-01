# {
#   責務: [LeagueEditorTournamentPanel: トーナメントの追加・改名・削除・参加元・参加方式・前年順位・開始希望日を操作する表示です]
#   フィールド: [selector: トーナメントの一覧; name_edit: 名前の入力; sources_grid: 参加元リーグの切替; mode_button: 参加方式; rank_row: 前年順位の行; day_label: 開始希望日の表示; count_label: 参加予定の人数; _session: 画面の状態; _actions: 操作の中継; _ids: 一覧の名前]
#   補足: [1回の操作で変える値は1つだけです。見た目の配置は表示のみで、値の検査は編集側が行います]
# }
class_name LeagueEditorTournamentPanel
extends VBoxContainer

var selector: OptionButton
var name_edit: LineEdit
var sources_grid: GridContainer
var mode_button: Button
var rank_row: HBoxContainer
var rank_label: Label
var day_label: Label
var count_label: Label
var delete_button: Button
var _session: LeagueEditorSession
var _actions: LeagueEditorActions
var _ids: Array = []
var _shown_tournament: String = ""
var _source_buttons: Dictionary = {}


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
#   責務: [_ready: トーナメントの操作列と設定の行を作り、状態の変化をつなぎます]
#   処理: [1: 選択と前後の送り・名前欄・追加・改名・削除を並べます; 2: 参加元の切替の格子を作ります; 3: 参加方式・前年順位・開始希望日の行を作ります; 4: changedをつないで写します]
#   引数: []
#   戻り値: [void: 子部品を追加します]
# }
func _ready() -> void:
	var row: HFlowContainer = HFlowContainer.new()
	add_child(row)
	row.add_child(TeamEditorWidgets.caption("トーナメント"))
	row.add_child(TeamEditorWidgets.button("◀", _cycle.bind(-1)))
	selector = OptionButton.new()
	selector.accessibility_name = "表示するトーナメント"
	selector.custom_minimum_size = Vector2(200, 36)
	selector.item_selected.connect(_on_selected)
	row.add_child(selector)
	row.add_child(TeamEditorWidgets.button("▶", _cycle.bind(1)))
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "トーナメント名"
	name_edit.accessibility_name = "トーナメント名"
	name_edit.custom_minimum_size = Vector2(200, 36)
	name_edit.max_length = LeagueEditing.TOURNAMENT_NAME_LIMIT
	row.add_child(name_edit)
	row.add_child(TeamEditorWidgets.button("名前変更", _on_rename))
	row.add_child(TeamEditorWidgets.button("新規追加", _on_add))
	delete_button = TeamEditorWidgets.button("削除", _on_delete)
	row.add_child(delete_button)
	add_child(TeamEditorWidgets.caption("参加元リーグ（複数選択・1つ以上）"))
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 120)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	sources_grid = GridContainer.new()
	sources_grid.columns = 3
	sources_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(sources_grid)
	var settings: HFlowContainer = HFlowContainer.new()
	add_child(settings)
	settings.add_child(TeamEditorWidgets.caption("参加方式"))
	mode_button = TeamEditorWidgets.button("", _actions.toggle_mode)
	mode_button.custom_minimum_size = Vector2(200, 36)
	settings.add_child(mode_button)
	rank_row = HBoxContainer.new()
	settings.add_child(rank_row)
	rank_label = UiLayout.label("", 14)
	rank_row.add_child(rank_label)
	rank_row.add_child(TeamEditorWidgets.button("−", _actions.shift_rank.bind(-1)))
	rank_row.add_child(TeamEditorWidgets.button("＋", _actions.shift_rank.bind(1)))
	var day_row: HFlowContainer = HFlowContainer.new()
	add_child(day_row)
	day_row.add_child(TeamEditorWidgets.caption("開始希望日（リーグ開催日を自動回避）"))
	day_label = UiLayout.label("", 14)
	day_row.add_child(day_label)
	for amount: int in [-7, -1, 1, 7]:
		day_row.add_child(TeamEditorWidgets.button("%+d" % amount, _actions.shift_day.bind(amount)))
	count_label = UiLayout.label("", 13)
	add_child(count_label)
	add_child(UiLayout.label("各ラウンドは前ラウンド後の最短の空き日に進行します。year1は現在の配置順を使用します", 12))
	_session.changed.connect(refresh)
	refresh()


# {
#   責務: [refresh: 一覧・名前欄・参加元・設定の表示を今の状態に合わせます]
#   処理: [1: 一覧を作り直して選びます; 2: 表示中が変わった時だけ名前欄を写します; 3: 参加元の格子を作り直します; 4: 参加方式・前年順位・開始希望日・人数を写します]
#   引数: []
#   戻り値: [void: 表示だけを変えます]
# }
func refresh() -> void:
	if selector == null or _session.state == null:
		return
	selector.clear()
	_ids.clear()
	for tournament_name: String in _session.tournament_names():
		selector.add_item(tournament_name)
		_ids.append(tournament_name)
	var index: int = _ids.find(_session.view_tournament)
	if index >= 0:
		selector.select(index)
	if _session.view_tournament != _shown_tournament:
		_shown_tournament = _session.view_tournament
		name_edit.text = _shown_tournament
	delete_button.text = "削除する" if _session.is_pending("delete_tournament:" + _session.view_tournament) else "削除"
	delete_button.disabled = index < 0
	_refresh_sources()
	_refresh_settings()


# {
#   責務: [_refresh_sources: 参加元リーグの切替を、今の参加元に合わせて作り直します]
#   処理: [1: 格子の子を外します; 2: 各リーグの切替を作り、参加中なら押下の印を付けます]
#   引数: []
#   戻り値: [void: 格子の子を作り直します]
# }
func _refresh_sources() -> void:
	for child: Node in sources_grid.get_children():
		sources_grid.remove_child(child)
		child.queue_free()
	_source_buttons.clear()
	var definition: Dictionary = _session.tournament_definition(_session.view_tournament)
	var sources: Array = _sources_of(definition)
	for league_name: String in _session.league_names():
		var selected: bool = sources.has(league_name)
		var button: Button = TeamEditorWidgets.button(("✓ " if selected else "　") + LeagueEditorRows.shorten(league_name, 12), _actions.toggle_source.bind(league_name))
		button.toggle_mode = true
		button.button_pressed = selected
		button.tooltip_text = league_name
		button.disabled = _session.view_tournament.is_empty()
		sources_grid.add_child(button)
		_source_buttons[league_name] = button


# {
#   責務: [_sources_of: 定義の参加元リーグの一覧を返します（無ければ単独の参加元）]
#   処理: [1: 対象リーグ一覧が空でなければそれを返します; 2: 無ければ対象リーグの単独の値を返します]
#   引数: [definition: トーナメント定義]
#   戻り値: [Array: 参加元リーグ名の配列]
# }
func _sources_of(definition: Dictionary) -> Array:
	var listed: Variant = definition.get("対象リーグ一覧")
	if listed is Array and not (listed as Array).is_empty():
		return listed as Array
	var single: String = str(definition.get("対象リーグ", ""))
	return [single] if not single.is_empty() else []


# {
#   責務: [_refresh_settings: 参加方式・前年順位・開始希望日・参加予定の人数を写します]
#   処理: [1: 参加方式の文字を写します; 2: 前年順位の行は前年順位の時だけ見せます; 3: 開始希望日と人数を写します]
#   引数: []
#   戻り値: [void: 表示だけを変えます]
# }
func _refresh_settings() -> void:
	var definition: Dictionary = _session.tournament_definition(_session.view_tournament)
	var has_tournament: bool = not definition.is_empty()
	mode_button.text = str(definition.get("参加方式", "リーグ全体")) if has_tournament else "―"
	mode_button.disabled = not has_tournament
	var by_rank: bool = definition.get("参加方式") == "前年順位"
	rank_row.visible = by_rank
	rank_label.text = "各リーグ前年 %d位まで" % JsonValue.integer(definition.get("前年順位上限", LeagueEditorSession.DEFAULT_RANK_LIMIT))
	day_label.text = "%d日目" % JsonValue.integer(definition.get("開始希望日", LeagueEditorSession.DEFAULT_PREFERRED_DAY))
	var participants: int = LeagueTournamentRules.participants(_session.state, definition).size() if has_tournament else 0
	count_label.text = "現在の参加予定：%dチーム　同点はPK戦で決着" % participants


# {
#   責務: [_on_selected: 一覧で選んだトーナメントを表示します]
#   処理: [1: 番号から名前を得て状態へ渡します]
#   引数: [index: 選んだ番号]
#   戻り値: [void: 表示は状態から更新します]
# }
func _on_selected(index: int) -> void:
	if index >= 0 and index < _ids.size():
		_session.select_tournament(str(_ids[index]))


# {
#   責務: [_cycle: 表示中のトーナメントを前後へ回します]
#   処理: [1: 状態へ前後の数を渡します]
#   引数: [amount: 前後の数]
#   戻り値: [void: 表示は状態から更新します]
# }
func _cycle(amount: int) -> void:
	_session.cycle_tournament(amount)


# {
#   責務: [_on_rename: 名前欄の名前へトーナメントを改名します]
#   処理: [1: 改名を試し、成功なら名前欄を写し直します]
#   引数: []
#   戻り値: [void: 案内は状態から出します]
# }
func _on_rename() -> void:
	if _actions.rename_tournament(name_edit.text):
		_shown_tournament = ""
		refresh()


# {
#   責務: [_on_add: 名前欄の名前で新しいトーナメントを追加します]
#   処理: [1: 追加を試し、成功なら表示を写し直します]
#   引数: []
#   戻り値: [void: 案内は状態から出します]
# }
func _on_add() -> void:
	if _actions.add_tournament(name_edit.text):
		_shown_tournament = ""
		refresh()


# {
#   責務: [_on_delete: 表示中のトーナメントを削除します（二度押しで確認します）]
#   処理: [1: 削除を試し、成功なら表示を写し直します]
#   引数: []
#   戻り値: [void: 案内は状態から出します]
# }
func _on_delete() -> void:
	if _actions.delete_tournament():
		_shown_tournament = ""
		refresh()
