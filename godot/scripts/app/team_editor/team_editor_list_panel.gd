# {
#   責務: [TeamEditorListPanel: 場所とフォルダの移動、チームの選択・削除・新規作成と、読めないファイルの理由を表示します]
#   フィールド: [session: 表示と操作の対象; root_select: 場所; up_button: 上へ; list: フォルダとチーム; details: 選択中の詳細; open_button: 開く; delete_button: 削除; template_select: ひな形; target: 目標値; spread_select: ばらつき; profile_select: 生成プロファイル; create_button: 作成; menu_button: メインメニューへ; _keys: 一覧の各行の識別子]
# }
class_name TeamEditorListPanel
extends VBoxContainer

signal menu_requested

var session: TeamEditorSession
var root_select: OptionButton
var up_button: Button
var list: ItemList
var details: RichTextLabel
var open_button: Button
var delete_button: Button
var template_select: OptionButton
var target: LineEdit
var spread_select: OptionButton
var profile_select: OptionButton
var create_button: Button
var menu_button: Button
var _keys: PackedStringArray = PackedStringArray()


# {
#   責務: [_init: 表示対象を受け取り、部品を組み立てます]
#   処理: [1: 場所の行・一覧と詳細・新規作成の行を作ります]
#   引数: [target_session: 表示と操作の対象]
#   戻り値: [void: 子部品を追加します]
# }
func _init(target_session: TeamEditorSession = null) -> void:
	session = target_session
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var top: HBoxContainer = HBoxContainer.new()
	add_child(top)
	menu_button = TeamEditorWidgets.button("メインメニューに戻る", menu_requested.emit)
	top.add_child(menu_button)
	root_select = TeamEditorWidgets.options("表示する場所", [])
	root_select.custom_minimum_size.x = 340
	var roots: PackedStringArray = session.locations.roots()
	for index: int in roots.size():
		var name: String = roots[index].trim_prefix(session.locations.data_root + "/")
		TeamEditorWidgets.add_value(root_select, str(index), name + ("（保存先）" if index == 0 else "（読み取り専用）"))
	root_select.item_selected.connect(session.select_root)
	top.add_child(root_select)
	up_button = TeamEditorWidgets.button("上のフォルダ", session.folder_up)
	top.add_child(up_button)
	_build_browser()
	_build_creation()


# {
#   責務: [_build_browser: 一覧と詳細と開く・削除の行を作ります]
#   処理: [1: 左に一覧、右に詳細を並べます; 2: 下に操作ボタンを置きます]
#   引数: []
#   戻り値: [void: 子部品を追加します]
# }
func _build_browser() -> void:
	var middle: HBoxContainer = HBoxContainer.new()
	middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(middle)
	list = ItemList.new()
	list.accessibility_name = "フォルダとチームの一覧"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.item_selected.connect(func(_index: int) -> void: _show_details())
	list.item_activated.connect(_activate)
	middle.add_child(list)
	details = UiLayout.text_area(120)
	details.accessibility_name = "選択中の詳細"
	middle.add_child(details)
	var actions: HBoxContainer = HBoxContainer.new()
	add_child(actions)
	open_button = TeamEditorWidgets.button("開く", func() -> void: _activate(_selected()))
	actions.add_child(open_button)
	delete_button = TeamEditorWidgets.button("削除", func() -> void: session.delete(_selected_team()))
	actions.add_child(delete_button)


# {
#   責務: [_build_creation: 新規作成の行を作ります]
#   処理: [1: 契約のひな形・ばらつき・プロファイルを選択欄にします; 2: 目標値の入力欄と作成ボタンを置きます]
#   引数: []
#   戻り値: [void: 子部品を追加します]
# }
func _build_creation() -> void:
	var contract: Dictionary = TeamEditorContract.values()
	var source: Dictionary = contract["editor_options"] as Dictionary
	var row: HBoxContainer = HBoxContainer.new()
	add_child(row)
	row.add_child(TeamEditorWidgets.caption("新規作成"))
	template_select = TeamEditorWidgets.options("ひな形", [])
	template_select.custom_minimum_size.x = 260
	for entry: Dictionary in source["team_templates"] as Array:
		TeamEditorWidgets.add_value(template_select, str(entry.get("id")), str(entry.get("label")))
	TeamEditorWidgets.add_value(template_select, TeamEditorTemplate.MODE_TARGET, "目標値テンプレート")
	row.add_child(template_select)
	row.add_child(TeamEditorWidgets.caption("目標値"))
	target = LineEdit.new()
	target.accessibility_name = "目標値"
	target.custom_minimum_size.x = 100
	target.max_length = 4
	target.text = str(TeamEditorNumber.as_int((contract["stat"] as Dictionary)["default_target"]))
	row.add_child(target)
	row.add_child(TeamEditorWidgets.caption("ばらつき"))
	spread_select = TeamEditorWidgets.options("ばらつき", source["spread_options"] as Array)
	spread_select.custom_minimum_size.x = 80
	spread_select.select(mini(1, spread_select.item_count - 1))
	row.add_child(spread_select)
	profile_select = TeamEditorWidgets.options("生成プロファイル", [])
	for entry: Dictionary in source["generation_profiles"] as Array:
		TeamEditorWidgets.add_value(profile_select, str(entry.get("id")), str(entry.get("label")))
	row.add_child(profile_select)
	create_button = TeamEditorWidgets.button("作成", func() -> void:
		session.create(TeamEditorWidgets.value_of(template_select), target.text,
			TeamEditorWidgets.value_of(spread_select), TeamEditorWidgets.value_of(profile_select)))
	row.add_child(create_button)


# {
#   責務: [refresh: 一覧を現在の内容へ合わせます]
#   処理: [1: 選択を覚えます; 2: フォルダとチームの行を作り直します; 3: 同じ行を選び直します]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func refresh() -> void:
	var previous: String = _keys[_selected()] if _selected() >= 0 else ""
	list.clear()
	_keys.clear()
	for folder: String in session.folders:
		list.add_item("[フォルダ] " + folder)
		_keys.append("D" + folder)
	for entry: Dictionary in session.entries:
		var path: String = entry["path"] as String
		var count: int = (entry["issues"] as Array).size()
		var mark: String = "" if count == 0 else "【問題%d件】" % count
		list.add_item("%s%s（%s）" % [mark, _team_name(entry), path.get_file()])
		_keys.append("T" + path)
	if not _keys.is_empty():
		list.select(maxi(0, _keys.find(previous)))
	root_select.select(session.root_index)
	up_button.disabled = session.folder.is_empty()
	_show_details()


# {
#   責務: [select_path: 相対パスのチームかフォルダ名の行を選びます]
#   処理: [1: 識別子を探して選び、詳細を更新します]
#   引数: [path: チームの相対パスまたはフォルダ名]
#   戻り値: [bool: 見つかればtrue]
# }
func select_path(path: String) -> bool:
	for index: int in _keys.size():
		if _keys[index].substr(1) == path:
			list.select(index)
			_show_details()
			return true
	return false


# {
#   責務: [_show_details: 選択中の行の説明と、読めない理由を表示します]
#   処理: [1: 選ばれた対象が削除の確認中と違えば確認を解除します; 2: ボタンの可否と削除の確認表示を合わせます; 3: チームは場所と指摘を並べ、指摘が無い時は試合側の検証で読込可否を示します]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func _show_details() -> void:
	var relative: String = _selected_team()
	# 再描画で同じ対象が選び直されただけなら確認を残し、対象が変わった時だけ取り消します。
	session.select_target(relative)
	open_button.disabled = _selected() < 0
	delete_button.disabled = relative.is_empty() or not session.writable()
	delete_button.text = "削除を確定" if not relative.is_empty() and session.pending_delete == relative else "削除"
	delete_button.accessibility_name = delete_button.text
	var where: String = "表示中: " + (session.folder if not session.folder.is_empty() else "直下")
	details.text = where
	if _selected() < 0:
		details.text += "\nチームもフォルダもありません。"
		return
	for entry: Dictionary in session.entries:
		if str(entry["path"]) != relative:
			continue
		details.text += "\n%s\n%s" % [_team_name(entry), relative]
		var issues: Array = entry["issues"] as Array
		if issues.is_empty():
			# 編集用の指摘が無くても、試合側の検証で弾かれるものは読込可能と出しません。
			var reason: String = session.playable_reason(entry)
			details.text += "\n試合に読込可能です。" if reason.is_empty() else "\n試合には読み込めません: " + reason
		for issue: TeamEditorIssue in issues:
			details.text += "\n・" + issue.to_text()


# {
#   責務: [_activate: 選択した行を開きます]
#   処理: [1: フォルダは移動、チームは編集を始めます]
#   引数: [index: 行番号]
#   戻り値: [void: 範囲外は何もしません]
# }
func _activate(index: int) -> void:
	if index < 0 or index >= _keys.size():
		return
	var key: String = _keys[index]
	if key.begins_with("D"):
		session.open_folder(key.substr(1))
	else:
		session.open(key.substr(1))


# {
#   責務: [_selected: 選択中の行番号を返します]
#   処理: [1: 一覧の選択を読みます]
#   引数: []
#   戻り値: [int: 無ければ-1]
# }
func _selected() -> int:
	var chosen: PackedInt32Array = list.get_selected_items()
	return chosen[0] if not chosen.is_empty() and chosen[0] < _keys.size() else -1


# {
#   責務: [_selected_team: 選択中がチームならその相対パスを返します]
#   処理: [1: 識別子の種類を確かめます]
#   引数: []
#   戻り値: [String: チーム以外は空]
# }
func _selected_team() -> String:
	var index: int = _selected()
	return _keys[index].substr(1) if index >= 0 and _keys[index].begins_with("T") else ""


# {
#   責務: [_team_name: 一覧に出すチーム名を返します]
#   処理: [1: チーム情報が無ければ未設定にします]
#   引数: [entry: 一覧の項目]
#   戻り値: [String: チーム名]
# }
func _team_name(entry: Dictionary) -> String:
	var info: Variant = (entry["payload"] as Dictionary).get("チーム情報")
	return str((info as Dictionary).get("チーム名", "（名前なし）")) if info is Dictionary else "（名前なし）"
