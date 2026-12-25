# {
#   責務: [TeamEditorInfoPanel: チーム情報・監督能力・紹介文・保存フォルダの入力欄を表示します]
#   フィールド: [session: 表示と操作の対象; fields: 項目名ごとの入力欄; tactic: 戦術; folder: 保存フォルダ; description: 紹介文; _tactic_count: 正しい戦術の数]
# }
class_name TeamEditorInfoPanel
extends VBoxContainer

const KEYS: PackedStringArray = [
	"チーム名", "チームの略称", "監督名", "チームカラー", "ホームコート", "ゾーン手前", "ゾーン奥",
	"戦術への忠実さ", "戦術変更への積極性", "選手交代への積極性", "インテリジェンス",
]

var session: TeamEditorSession
var fields: Dictionary = {}
var tactic: OptionButton
var folder: LineEdit
var description: TextEdit
var _tactic_count: int = 0


# {
#   責務: [_init: 表示対象を受け取り、入力欄を2列に並べます]
#   処理: [1: 項目欄・戦術・保存フォルダを作ります; 2: 紹介文を複数行欄にします]
#   引数: [target_session: 表示と操作の対象]
#   戻り値: [void: 子部品を追加します]
# }
func _init(target_session: TeamEditorSession = null) -> void:
	session = target_session
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var grid: GridContainer = GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	add_child(grid)
	for key: String in KEYS:
		var field: TeamEditorField = TeamEditorField.new(key)
		field.typed.connect(_typed)
		field.stepped.connect(_stepped)
		fields[key] = field
		grid.add_child(TeamEditorWidgets.caption(key))
		grid.add_child(field)
	var source: Dictionary = TeamEditorContract.values()["editor_options"] as Dictionary
	var known: Array = TeamEditorContract.values()["tactic_names"] as Array
	var tactics: Array = (source["tactics"] as Array).filter(func(value: Variant) -> bool: return known.has(value))
	tactic = TeamEditorWidgets.options("戦術", tactics if not tactics.is_empty() else known)
	_tactic_count = tactic.item_count
	tactic.item_selected.connect(_tactic_selected)
	grid.add_child(TeamEditorWidgets.caption("戦術"))
	grid.add_child(tactic)
	folder = LineEdit.new()
	folder.accessibility_name = "保存フォルダ"
	folder.placeholder_text = "空欄は直下"
	folder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	folder.text_changed.connect(_folder_typed)
	grid.add_child(TeamEditorWidgets.caption("保存フォルダ"))
	grid.add_child(folder)
	add_child(TeamEditorWidgets.caption("チーム紹介"))
	description = TextEdit.new()
	description.accessibility_name = "チーム紹介"
	description.size_flags_vertical = Control.SIZE_EXPAND_FILL
	description.custom_minimum_size.y = 90
	description.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	description.text_changed.connect(_described)
	add_child(description)


# {
#   責務: [refresh: 下書きの値を入力欄へ反映します]
#   処理: [1: 各欄を違う時だけ書き換えます]
#   引数: []
#   戻り値: [void: 下書きが無ければ何もしません]
# }
func refresh() -> void:
	if session.draft == null:
		return
	var info: Dictionary = session.draft.info()
	for key: String in KEYS:
		(fields[key] as TeamEditorField).show_value(str(info.get(key, "")))
	TeamEditorWidgets.show_value(tactic, str(info.get("戦術", "")), _tactic_count)
	if folder.text != session.draft.folder:
		folder.text = session.draft.folder
	var text: String = _stored_description()
	if description.text != text:
		description.text = text


# {
#   責務: [commit_input: 通知が遅れて届く紹介文の入力を、判定の前に下書きへ書きます]
#   処理: [1: 紹介文の変更を今すぐ反映します]
#   引数: []
#   戻り値: [void: 下書きが無ければ何もしません]
# }
func commit_input() -> void:
	_described()


# {
#   責務: [_typed: 打鍵で確定した値を下書きへ書きます]
#   処理: [1: チーム情報の項目を書き換えます; 2: 通知の遅れた紹介文を同じ下書きへ書きます; 3: 両方の結果を見て一度だけ通知します]
#   引数: [key: 項目名; value: 値]
#   戻り値: [void: 変更を通知します]
# }
func _typed(key: String, value: String) -> void:
	var field_changed: bool = session.draft.set_team_field(key, value)
	var described_changed: bool = _write_description()
	session.edited(field_changed or described_changed)


# {
#   責務: [_stepped: 増減ボタンの操作を下書きへ反映します]
#   処理: [1: 範囲内で増減します; 2: 通知の遅れた紹介文を同じ下書きへ書きます; 3: 両方の結果を見て一度だけ通知します]
#   引数: [key: 項目名; delta: 増減量]
#   戻り値: [void: 変更を通知します]
# }
func _stepped(key: String, delta: int) -> void:
	var stepped_changed: bool = session.draft.step(false, key, delta)
	var described_changed: bool = _write_description()
	session.edited(stepped_changed or described_changed)


# {
#   責務: [_tactic_selected: 戦術の選択を下書きへ反映します]
#   処理: [1: 選んだ戦術を書きます; 2: 通知の遅れた紹介文を同じ下書きへ書きます; 3: 両方の結果を見て一度だけ通知します]
#   引数: [_index: 選んだ項目の番号（値は欄から読みます）]
#   戻り値: [void: 変更を通知します]
# }
func _tactic_selected(_index: int) -> void:
	var tactic_changed: bool = session.draft.set_team_field("戦術", TeamEditorWidgets.value_of(tactic))
	var described_changed: bool = _write_description()
	session.edited(tactic_changed or described_changed)


# {
#   責務: [_folder_typed: 保存フォルダの入力を下書きへ反映します]
#   処理: [1: 入力を整えて保存フォルダへ書きます; 2: 通知の遅れた紹介文を同じ下書きへ書きます; 3: 両方の結果を見て一度だけ通知します]
#   引数: [text: 入力された保存フォルダ]
#   戻り値: [void: 変更を通知します]
# }
func _folder_typed(text: String) -> void:
	var folder_changed: bool = session.draft.set_folder(TeamEditorDraft.clean_input("フォルダ", text))
	var described_changed: bool = _write_description()
	session.edited(folder_changed or described_changed)


# {
#   責務: [_described: 紹介文の確定した内容を下書きへ書き、通知します]
#   処理: [1: 保持している値と同じなら何もしません（textの代入でもシグナルが出るため）; 2: 下書きへ書いた結果を通知します]
#   引数: []
#   戻り値: [void: 変更を通知します]
# }
func _described() -> void:
	# 開いただけで項目を足したり切り詰めたりして、未保存にしないようにします。
	if session.draft == null or description.text == _stored_description():
		return
	session.edited(_write_description())


# {
#   責務: [_write_description: 紹介文の欄の内容を下書きへ書き、値が変わったかを返します。通知はしません]
#   処理: [1: 下書きが無い時や保持している値と同じ時は何もしません; 2: 上限で切る時は、キャレットとスクロールを保って入力欄も直します; 3: 下書きへ書きます]
#   引数: []
#   戻り値: [bool: 下書きの紹介文が変わったならtrue。下書きが無い時はfalse]
#   補足: [通知は呼び出し側が、他の欄の書込みと合わせて1回だけ行います。refreshの先頭では呼ばず、別のチームの文が混ざるのを防ぎます]
# }
func _write_description() -> bool:
	if session.draft == null or description.text == _stored_description():
		return false
	var text: String = TeamEditorDraft.clean_input("チーム紹介", description.text)
	if text != description.text:
		_replace_description(text)
	return session.draft.set_team_field("チーム紹介", text)


# {
#   責務: [_replace_description: 紹介文の欄を書き換え、編集していた位置を保ちます]
#   処理: [1: キャレットとスクロールを控えます; 2: 書き換えます; 3: 有効な範囲へ収めて戻します]
#   引数: [text: 新しい紹介文]
#   戻り値: [void: 入力欄だけを変えます]
# }
func _replace_description(text: String) -> void:
	var line: int = description.get_caret_line()
	var column: int = description.get_caret_column()
	var vertical: float = description.scroll_vertical
	var horizontal: int = description.scroll_horizontal
	description.text = text
	# 切り落とした行にいた場合は、末尾の行の終わりへ置きます。
	var last: int = description.get_line_count() - 1
	if line > last:
		line = last
		column = description.get_line(last).length()
	description.set_caret_line(line)
	description.set_caret_column(mini(column, description.get_line(line).length()))
	description.scroll_vertical = vertical
	description.scroll_horizontal = horizontal


# {
#   責務: [_stored_description: 保持している紹介文を、入力欄と同じ改行表記で返します]
#   処理: [1: CRLFをLFへそろえます; 2: 単独のCRも、TextEditが入力欄で扱うLFへそろえます（欄と同じ表記で比べるため）]
#   引数: []
#   戻り値: [String: 紹介文。項目が無ければ空]
# }
func _stored_description() -> String:
	# 先にCRLFを一つのLFにしてから、残る単独のCRをLFにします。順を逆にすると改行が二つになります。
	return str(session.draft.info().get("チーム紹介", "")).replace("\r\n", "\n").replace("\r", "\n")
