# {
#   責務: [LeagueEditorTemplateBar: テンプレートの一覧・切替・保存・読込・複製・改名・削除を操作する帯の表示です。操作は状態クラスへ中継します]
#   フィールド: [selector: テンプレートの一覧; name_edit: 改名と複製の名前の入力; _session: 画面の状態; _ids: 一覧の番号に対応するテンプレートID; _shown_id: 名前欄に写したテンプレートID]
#   補足: [未保存の確認は状態クラスが行います。この帯は結果を表示へ写すだけです]
# }
class_name LeagueEditorTemplateBar
extends VBoxContainer

signal back_requested

var selector: OptionButton
var name_edit: LineEdit
var _session: LeagueEditorSession
var _ids: Array = []
var _shown_id: String = ""


# {
#   責務: [_init: 操作する状態を受け取ります]
#   処理: [1: 状態を覚えます]
#   引数: [session: 画面の状態]
#   戻り値: [void: 部品はまだ作りません]
# }
func _init(session: LeagueEditorSession) -> void:
	_session = session


# {
#   責務: [_ready: 帯の部品を作り、状態の変化を表示へつなぎます]
#   処理: [1: 一覧と名前欄を作ります; 2: 操作ボタンを折り返せる並びに置きます; 3: changedをつないで一度写します]
#   引数: []
#   戻り値: [void: 子部品を追加します]
# }
func _ready() -> void:
	var row: HFlowContainer = HFlowContainer.new()
	add_child(row)
	row.add_child(TeamEditorWidgets.caption("テンプレート"))
	selector = OptionButton.new()
	selector.accessibility_name = "テンプレート一覧"
	selector.custom_minimum_size = Vector2(260, 36)
	selector.item_selected.connect(_on_selected)
	row.add_child(selector)
	row.add_child(TeamEditorWidgets.button("保存", _on_save))
	row.add_child(TeamEditorWidgets.button("読込（保存済みへ戻す）", _on_reload))
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "テンプレート名・新しい名前"
	name_edit.accessibility_name = "テンプレート名"
	name_edit.custom_minimum_size = Vector2(240, 36)
	name_edit.max_length = LeagueTemplateFiles.MAX_NAME_LENGTH
	row.add_child(name_edit)
	row.add_child(TeamEditorWidgets.button("名前変更", _on_rename))
	row.add_child(TeamEditorWidgets.button("複製して新規作成", _on_duplicate))
	row.add_child(TeamEditorWidgets.button("削除", _on_delete))
	var leave: HFlowContainer = HFlowContainer.new()
	add_child(leave)
	leave.add_child(TeamEditorWidgets.button("メニューへ戻る", _on_back))
	_session.changed.connect(refresh)
	refresh()


# {
#   責務: [refresh: 一覧・選択・名前欄を今の状態に合わせます]
#   処理: [1: 一覧を作り直し、開いているテンプレートを選びます; 2: テンプレートが変わった時だけ名前欄に名前を写します]
#   引数: []
#   戻り値: [void: 表示だけを変えます]
# }
func refresh() -> void:
	if selector == null:
		return
	selector.clear()
	_ids.clear()
	for entry: Dictionary in _session.entries:
		selector.add_item(str(entry["name"]))
		_ids.append(str(entry["id"]))
	var index: int = _ids.find(_session.template_id)
	if index >= 0:
		selector.select(index)
	if _session.template_id != _shown_id:
		_shown_id = _session.template_id
		name_edit.text = _session.state.template_name if _session.state != null else ""


# {
#   責務: [_on_selected: 一覧で選んだテンプレートを開きます]
#   処理: [1: 番号からIDを得ます; 2: 状態へ開くよう依頼します（未保存なら確認が出て、開けなければ選択を戻します）]
#   引数: [index: 選んだ番号]
#   戻り値: [void: 表示を更新します]
# }
func _on_selected(index: int) -> void:
	if index < 0 or index >= _ids.size():
		return
	if not _session.select_template(str(_ids[index])):
		refresh()


# {
#   責務: [_on_save: 編集中の内容を保存します]
#   処理: [1: 状態の保存を呼びます]
#   引数: []
#   戻り値: [void: 案内は状態から出します]
# }
func _on_save() -> void:
	_session.save_template()


# {
#   責務: [_on_reload: 保存済みの内容を読み直します]
#   処理: [1: 未保存の確認つきで読み直します]
#   引数: []
#   戻り値: [void: 案内は状態から出します]
# }
func _on_reload() -> void:
	_session.reload_template()


# {
#   責務: [_on_rename: 名前欄の名前へテンプレートを改名します]
#   処理: [1: 入力を渡して改名します; 2: 成功したら名前欄を新しい名前に合わせます]
#   引数: []
#   戻り値: [void: 案内は状態から出します]
# }
func _on_rename() -> void:
	if _session.rename_template(name_edit.text):
		_shown_id = ""
		refresh()


# {
#   責務: [_on_duplicate: 編集中の内容を新しい名前のテンプレートとして複製します]
#   処理: [1: 名前欄の入力（空なら提案名）で複製します; 2: 成功したら名前欄を写し直します]
#   引数: []
#   戻り値: [void: 案内は状態から出します]
# }
func _on_duplicate() -> void:
	if _session.duplicate_template(name_edit.text):
		_shown_id = ""
		refresh()


# {
#   責務: [_on_delete: 今のテンプレートを削除します（二度押しで確認します）]
#   処理: [1: 状態の削除を呼びます; 2: 成功したら名前欄を写し直します]
#   引数: []
#   戻り値: [void: 案内は状態から出します]
# }
func _on_delete() -> void:
	if _session.delete_template():
		_shown_id = ""
		refresh()


# {
#   責務: [_on_back: 未保存の確認をしてから、メニューへ戻ることを知らせます]
#   処理: [1: 状態の閉じる判定を確かめます; 2: 許されたらback_requestedを出します]
#   引数: []
#   戻り値: [void: 画面の切替は受け手に任せます]
# }
func _on_back() -> void:
	if _session.request_close():
		back_requested.emit()
