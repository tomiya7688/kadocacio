# {
#   責務: [LeagueEditorLeaguePanel: リーグの選択・追加・改名・削除・上位リーグ・表示の切替（チーム配置と日程）を操作する表示です]
#   フィールド: [selector: 表示中のリーグの一覧; name_edit: リーグ名の入力; upper_label: 上位リーグの表示; mode_buttons: チーム配置と日程の切替; delete_button: 削除（確認中は文字が変わる）; _session: 画面の状態; _actions: 操作の中継; _shown_league: 名前欄に写したリーグ名]
#   補足: [操作の結果と確認の文は状態クラスが持ち、この部品は写すだけです]
# }
class_name LeagueEditorLeaguePanel
extends VBoxContainer

var selector: OptionButton
var name_edit: LineEdit
var upper_label: Label
var delete_button: Button
var mode_buttons: Array[Button] = []
var _session: LeagueEditorSession
var _actions: LeagueEditorActions
var _league_ids: Array = []
var _shown_league: String = ""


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
#   責務: [_ready: リーグの操作列と表示の切替を作り、状態の変化をつなぎます]
#   処理: [1: 選択と前後の送りを並べます; 2: 名前欄と追加・改名・削除を並べます; 3: 表示の切替と上位リーグの操作を並べます; 4: changedをつないで写します]
#   引数: []
#   戻り値: [void: 子部品を追加します]
# }
func _ready() -> void:
	var row: HFlowContainer = HFlowContainer.new()
	add_child(row)
	row.add_child(TeamEditorWidgets.caption("リーグ"))
	row.add_child(TeamEditorWidgets.button("◀", _cycle.bind(-1)))
	selector = OptionButton.new()
	selector.accessibility_name = "表示するリーグ"
	selector.custom_minimum_size = Vector2(200, 36)
	selector.item_selected.connect(_on_selected)
	row.add_child(selector)
	row.add_child(TeamEditorWidgets.button("▶", _cycle.bind(1)))
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "リーグ名"
	name_edit.accessibility_name = "リーグ名"
	name_edit.custom_minimum_size = Vector2(200, 36)
	name_edit.max_length = LeagueEditing.LEAGUE_NAME_LIMIT
	row.add_child(name_edit)
	row.add_child(TeamEditorWidgets.button("名前変更", _on_rename))
	row.add_child(TeamEditorWidgets.button("新規追加", _on_add))
	delete_button = TeamEditorWidgets.button("削除", _on_delete)
	row.add_child(delete_button)
	var modes: HFlowContainer = HFlowContainer.new()
	add_child(modes)
	for title: String in ["チーム配置", "試合日程編集"]:
		var button: Button = TeamEditorWidgets.button(title, _set_mode.bind(LeagueEditorSession.MODE_TEAMS if mode_buttons.is_empty() else LeagueEditorSession.MODE_SCHEDULE))
		button.toggle_mode = true
		modes.add_child(button)
		mode_buttons.append(button)
	# 上位リーグは「◀ 名前 ▶」を1つの並びにして、離れないようにします。
	var upper_box: HBoxContainer = HBoxContainer.new()
	upper_box.add_theme_constant_override("separation", 4)
	modes.add_child(upper_box)
	upper_box.add_child(TeamEditorWidgets.caption("上位リーグ"))
	upper_box.add_child(TeamEditorWidgets.button("◀", _cycle_upper.bind(-1)))
	upper_label = UiLayout.label("", 14)
	upper_label.custom_minimum_size = Vector2(120, 0)
	upper_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	upper_label.clip_text = true
	upper_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	upper_box.add_child(upper_label)
	upper_box.add_child(TeamEditorWidgets.button("▶", _cycle_upper.bind(1)))
	_session.changed.connect(refresh)
	refresh()


# {
#   責務: [refresh: 選択・名前欄・上位リーグ・切替の表示を今の状態に合わせます]
#   処理: [1: 一覧を作り直して選びます; 2: 表示中が変わった時だけ名前欄を写します; 3: 上位リーグと削除の文字を写します; 4: 切替の押下状態を合わせます]
#   引数: []
#   戻り値: [void: 表示だけを変えます]
# }
func refresh() -> void:
	if selector == null or _session.state == null:
		return
	selector.clear()
	_league_ids.clear()
	for league_name: String in _session.league_names():
		selector.add_item(league_name)
		_league_ids.append(league_name)
	var index: int = _league_ids.find(_session.view_league)
	if index >= 0:
		selector.select(index)
	if _session.view_league != _shown_league:
		_shown_league = _session.view_league
		name_edit.text = _shown_league
	var has_league: bool = index >= 0
	var upper: String = _session.state.upper_league(_session.view_league) if has_league else ""
	upper_label.text = upper if not upper.is_empty() else ("なし（最上位）" if has_league else "リーグなし")
	upper_label.tooltip_text = upper_label.text
	delete_button.text = "削除する" if _session.is_pending("delete_league:" + _session.view_league) else "削除"
	for button: Button in mode_buttons:
		button.button_pressed = false
	mode_buttons[0].button_pressed = _session.mode == LeagueEditorSession.MODE_TEAMS
	mode_buttons[1].button_pressed = _session.mode == LeagueEditorSession.MODE_SCHEDULE
	delete_button.disabled = not has_league


# {
#   責務: [_on_selected: 一覧で選んだリーグを表示します]
#   処理: [1: 番号からリーグ名を得て状態へ渡します]
#   引数: [index: 選んだ番号]
#   戻り値: [void: 表示は状態から更新します]
# }
func _on_selected(index: int) -> void:
	if index >= 0 and index < _league_ids.size():
		_session.select_league(str(_league_ids[index]))


# {
#   責務: [_cycle: 表示中のリーグを前後へ回します]
#   処理: [1: 状態へ前後の数を渡します]
#   引数: [amount: 前後の数]
#   戻り値: [void: 表示は状態から更新します]
# }
func _cycle(amount: int) -> void:
	_session.cycle_league(amount)


# {
#   責務: [_set_mode: チーム配置か日程の表示に切り替えます]
#   処理: [1: 状態へ表示の種類を渡します]
#   引数: [value: 表示の種類]
#   戻り値: [void: 表示は状態から更新します]
# }
func _set_mode(value: String) -> void:
	_session.set_mode(value)


# {
#   責務: [_on_rename: 名前欄の名前へ表示中のリーグを改名します]
#   処理: [1: 改名を試し、成功なら名前欄を合わせます]
#   引数: []
#   戻り値: [void: 案内は状態から出します]
# }
func _on_rename() -> void:
	if _actions.rename_league(name_edit.text):
		_shown_league = ""
		refresh()


# {
#   責務: [_on_add: 名前欄の名前で新しいリーグを追加します]
#   処理: [1: 追加を試し、成功なら表示を新しいリーグに合わせます]
#   引数: []
#   戻り値: [void: 案内は状態から出します]
# }
func _on_add() -> void:
	if _actions.add_league(name_edit.text):
		_shown_league = ""
		refresh()


# {
#   責務: [_on_delete: 表示中のリーグを削除します（二度押しで確認します）]
#   処理: [1: 削除を試します; 2: 成功なら表示を写し直します]
#   引数: []
#   戻り値: [void: 案内は状態から出します]
# }
func _on_delete() -> void:
	if _actions.delete_league():
		_shown_league = ""
		refresh()


# {
#   責務: [_cycle_upper: 表示中のリーグの上位リーグを前後へ回します]
#   処理: [1: 上位リーグの操作へ渡します]
#   引数: [amount: 回す数（負で上位側）]
#   戻り値: [void: 案内は状態から出します]
# }
func _cycle_upper(amount: int) -> void:
	_actions.cycle_upper(amount)
