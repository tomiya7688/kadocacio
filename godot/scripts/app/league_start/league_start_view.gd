# {
#   責務: [GodotLeagueStartView: リーグ戦を開始する画面です。セーブの一覧と新規作成・再開・削除を、状態クラスへ中継して表示します]
#   フィールド: [session: 画面の状態（add_childの前に設定します）; name_field: 新しいセーブ名; create_button: 新規開始; save_list: セーブの一覧; resume_button: 途中から再開; delete_button: 削除; progress_button: 進行画面へ移る; message_label: 操作の結果; detail: 現在のセーブの概要; back_button: メニューへ戻る]
# }
class_name GodotLeagueStartView
extends Control

signal back_requested
signal progress_requested

const HEADING: String = "リーグ戦を開始"
const EMPTY_TEXT: String = "セーブデータはまだありません"

var session: LeagueStartSession
var name_field: LineEdit
var template_bar: LeagueEditorTemplateBar
var create_button: Button
var save_list: ItemList
var resume_button: Button
var delete_button: Button
var progress_button: Button
var message_label: Label
var detail: RichTextLabel
var back_button: Button


# {
#   責務: [_ready: 部品を組み立て、操作をつなぎ、一覧を一度読みます]
#   処理: [1: 状態が無ければ既定のデータ基準で作ります; 2: 入力・一覧・操作・概要を作ります; 3: 一覧を読みます]
#   引数: []
#   戻り値: [void: 画面を作ります]
# }
func _ready() -> void:
	if session == null:
		session = LeagueStartSession.new(MigrationPaths.data_root(), null, "", MigrationPaths.user_root())
	var column: VBoxContainer = UiLayout.page(self, HEADING)
	# 新規作成に使うテンプレートを選びます（編集画面と同じ帯。保存と読込は出しません）
	template_bar = LeagueEditorTemplateBar.new(session.templates, true)
	column.add_child(template_bar)
	var entry: HBoxContainer = HBoxContainer.new()
	entry.add_theme_constant_override("separation", 12)
	column.add_child(entry)
	name_field = LineEdit.new()
	name_field.placeholder_text = "新しいセーブ名"
	name_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_field.custom_minimum_size.y = 48
	entry.add_child(name_field)
	create_button = UiLayout.button("新規開始")
	create_button.custom_minimum_size.x = 160
	create_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	entry.add_child(create_button)
	save_list = ItemList.new()
	save_list.custom_minimum_size.y = 160
	save_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(save_list)
	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	column.add_child(actions)
	resume_button = UiLayout.button("途中から再開")
	actions.add_child(resume_button)
	delete_button = UiLayout.button("削除")
	actions.add_child(delete_button)
	progress_button = UiLayout.button("リーグを進める")
	actions.add_child(progress_button)
	message_label = UiLayout.label("", 16)
	column.add_child(message_label)
	detail = UiLayout.text_area(120)
	column.add_child(detail)
	back_button = UiLayout.button("メニューに戻る")
	column.add_child(back_button)
	create_button.pressed.connect(_on_create_pressed)
	resume_button.pressed.connect(_on_resume_pressed)
	delete_button.pressed.connect(_on_delete_pressed)
	progress_button.pressed.connect(progress_requested.emit)
	save_list.item_selected.connect(_on_item_selected)
	back_button.pressed.connect(back_requested.emit)
	refresh()
	# 旧版のセーブを引き継いだ結果は、一覧の表示の後で案内欄に出します。
	if not session.adoption_notice.is_empty():
		message_label.text = session.adoption_notice


# {
#   責務: [refresh: 一覧と概要を読み直します。選んでいた行は、残っていれば選び直します]
#   処理: [1: 選択中のファイル名を覚えます; 2: 一覧を作り直します; 3: 空なら案内を出し、覚えた行を選び直します; 4: 操作の有効・無効と概要を更新します]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func refresh() -> void:
	var previous: String = str(_selected_info().get("file_name", ""))
	save_list.clear()
	var saves: Array = session.list_saves()
	for info: Dictionary in saves:
		var index: int = save_list.add_item(_row_text(info))
		save_list.set_item_metadata(index, info)
		var errors: Array = info["errors"]
		if not errors.is_empty():
			save_list.set_item_tooltip(index, "\n".join(PackedStringArray(errors)))
	if saves.is_empty():
		message_label.text = EMPTY_TEXT
	for index: int in save_list.item_count:
		if str((save_list.get_item_metadata(index) as Dictionary).get("file_name", "")) == previous:
			save_list.select(index)
			break
	_update_buttons()
	detail.text = session.summary_text()


# {
#   責務: [focus_start: 最初の操作へ focus を移します。読込中のセーブがあれば進行のボタンにします]
#   処理: [1: 読込中が無ければ入力欄にします; 2: あればその行を選び直して「リーグを進める」にします]
#   引数: []
#   戻り値: [void: フォーカスを移します]
# }
func focus_start() -> void:
	if session.current_state == null:
		name_field.grab_focus()
		return
	for index: int in save_list.item_count:
		if str((save_list.get_item_metadata(index) as Dictionary).get("file_name", "")) == session.current_file:
			save_list.select(index)
			break
	_update_buttons()
	progress_button.grab_focus()


# {
#   責務: [_row_text: 一覧の一行分の文字を作ります]
#   処理: [1: 名前・テンプレート・年日を並べます; 2: 保存日時があれば空白に直して添えます; 3: エラーがあれば先頭の理由と件数を添えます]
#   引数: [info: LeagueSaveDiagnostics.inspectの結果]
#   戻り値: [String: 一行の文字]
# }
func _row_text(info: Dictionary) -> String:
	var text: String = "%s / %s / year%d %d日目" % [str(info["name"]), str(info["template_name"]), info["year"], info["day"]]
	var saved_at: String = str(info["saved_at"]).replace("T", " ")
	if not saved_at.is_empty():
		text += " 保存 " + saved_at
	var errors: Array = info["errors"]
	if not errors.is_empty():
		var more: String = "（ほか%d件）" % (errors.size() - 1) if errors.size() > 1 else ""
		text += " / エラー: %s%s" % [str(errors[0]), more]
	return text


# {
#   責務: [_selected_info: 一覧で選んでいる一件の情報を返します]
#   処理: [1: 選択が無ければ空を返します; 2: 選択行の情報を返します]
#   引数: []
#   戻り値: [Dictionary: 情報（選択が無ければ空）]
# }
func _selected_info() -> Dictionary:
	var selected: PackedInt32Array = save_list.get_selected_items()
	if selected.is_empty():
		return {}
	return save_list.get_item_metadata(selected[0]) as Dictionary


# {
#   責務: [_update_buttons: 選択に応じて再開と削除の有効・無効と、削除の文言を決めます]
#   処理: [1: 選択が無ければ両方無効にします; 2: エラー行は再開を無効にします; 3: 確認待ちの行は削除を「削除する」にします]
#   引数: []
#   戻り値: [void: 操作部品を更新します]
# }
func _update_buttons() -> void:
	var info: Dictionary = _selected_info()
	var has_selection: bool = not info.is_empty()
	var loadable: bool = has_selection and (info["errors"] as Array).is_empty()
	resume_button.disabled = not loadable
	# 開けないテンプレートからは新規作成しません
	create_button.disabled = session.templates.state == null
	delete_button.disabled = not has_selection
	progress_button.disabled = session.current_state == null
	var confirming: bool = has_selection and session.pending_delete == str(info["file_name"])
	delete_button.text = "削除する" if confirming else "削除"


# {
#   責務: [_show_message: 操作の結果を案内欄へ出します]
#   処理: [1: 文字を入れ替えます]
#   引数: [text: 表示する文]
#   戻り値: [void: 案内欄を更新します]
# }
func _show_message(text: String) -> void:
	message_label.text = text


# {
#   責務: [_on_item_selected: 一覧の選択が変わった時に操作の有効・無効を更新します]
#   処理: [1: 操作部品を更新します]
#   引数: [_index: 選んだ行（使いません）]
#   戻り値: [void: 操作部品を更新します]
# }
func _on_item_selected(_index: int) -> void:
	_update_buttons()


# {
#   責務: [_on_create_pressed: 名前を使って新しいセーブを作ります]
#   処理: [1: 状態に作成を依頼します; 2: 一覧を読み直します; 3: 結果を出します]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func _on_create_pressed() -> void:
	var result: Dictionary = session.create(name_field.text)
	refresh()
	_show_message(str(result["message"]))
	if result["ok"]:
		progress_button.grab_focus()


# {
#   責務: [_on_resume_pressed: 選んだセーブを読み込みます]
#   処理: [1: 選択が無い・エラー行なら何もしません; 2: 状態に再開を依頼します; 3: 一覧を読み直して結果を出します]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func _on_resume_pressed() -> void:
	var info: Dictionary = _selected_info()
	if info.is_empty() or not (info["errors"] as Array).is_empty():
		return
	var result: Dictionary = session.resume(str(info["file_name"]))
	refresh()
	_show_message(str(result["message"]))
	if result["ok"]:
		progress_button.grab_focus()


# {
#   責務: [_on_delete_pressed: 選んだセーブの削除を、確認を挟んで依頼します]
#   処理: [1: 選択が無ければ何もしません; 2: 状態に削除を依頼します; 3: 一覧を読み直して結果を出します]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func _on_delete_pressed() -> void:
	var info: Dictionary = _selected_info()
	if info.is_empty():
		return
	var result: Dictionary = session.request_delete(str(info["file_name"]))
	refresh()
	_show_message(str(result["message"]))
