# {
#   責務: [NewCampaignView: 新規クラブの画面です。入力→確認→作成の順に、状態クラス（NewCampaignSession）へ中継して表示します]
#   フィールド: [session: 画面の状態（add_childの前に設定できます）; inputs: 欄の名前から入力欄; confirm_button: 確認する; create_button: 作成する（確認の後に押せます）; back_button: 戻る; message_label: 問題や結果の文言; summary: 確認の内容]
#   補足: [次の画面（行き先）はこの画面に出しません。メニューからは開かず、open から開きます（メニューへの追加は次の作業で行います）]
# }
class_name NewCampaignView
extends Control

signal back_requested
signal created(directory: String)

const HEADING: String = "新規クラブ"
const HINT: String = "クラブを作るための情報を入力します。Enterで確認できます。"
const PLACEHOLDERS: Dictionary = {
	"manager_name": "例: 山田 太郎",
	"club_name": "例: ミナトヶ丘FC",
	"club_short_name": "例: ミナト",
	"home_town": "例: 港町",
	"primary_color": "#1F4E96",
	"secondary_color": "#E6E6E6",
}
const SUCCESS: String = "クラブを作成しました"

var session: NewCampaignSession = null
var inputs: Dictionary = {}
var confirm_button: Button = null
var create_button: Button = null
var back_button: Button = null
var message_label: Label = null
var summary: RichTextLabel = null


# {
#   責務: [open: 新規クラブの画面を作り、指定の親へ追加して返します（メニューからは呼びません）]
#   処理: [1: 画面を作る; 2: 保存先を設定する（空なら既定の置き場）; 3: 親へ追加する]
#   引数: [host: 追加先の親ノード; saves_dir: キャンペーンの保存先（空なら既定）]
#   戻り値: [NewCampaignView: 追加した画面]
#   副作用: [親ノードに子を一つ追加します]
# }
static func open(host: Node, saves_dir: String = "") -> NewCampaignView:
	var view: NewCampaignView = NewCampaignView.new()
	var folder: String = saves_dir if not saves_dir.is_empty() else CampaignSaveStore.default_saves_dir()
	view.session = NewCampaignSession.new(folder)
	host.add_child(view)
	return view


# {
#   責務: [_ready: 部品を組み立て、操作をつなぎます]
#   処理: [1: 状態が無ければ既定の保存先で作る; 2: 見出し・案内・入力欄・ボタン・文言・確認の内容を作る; 3: 入力欄の変更とEnterをつなぐ]
#   引数: []
#   戻り値: [void: 画面を作ります]
# }
func _ready() -> void:
	if session == null:
		session = NewCampaignSession.new(CampaignSaveStore.default_saves_dir())
	var column: VBoxContainer = UiLayout.page(self, HEADING)
	column.add_child(UiLayout.label(HINT, 16))
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var body: VBoxContainer = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	scroll.add_child(body)
	for field: String in NewCampaignSession.FIELD_ORDER:
		body.add_child(UiLayout.label(str(NewCampaignSession.FIELD_LABELS[field]), 18))
		var input: LineEdit = LineEdit.new()
		input.name = "field_" + field
		input.placeholder_text = str(PLACEHOLDERS[field])
		input.text = str(session.values[field])
		input.custom_minimum_size.y = 40
		input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		input.text_changed.connect(_on_text_changed.bind(field))
		input.text_submitted.connect(_on_submitted)
		body.add_child(input)
		inputs[field] = input
	var footer: VBoxContainer = VBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	column.add_child(footer)
	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	footer.add_child(actions)
	confirm_button = UiLayout.button("確認する")
	confirm_button.pressed.connect(_on_confirm_pressed)
	actions.add_child(confirm_button)
	create_button = UiLayout.button("作成する")
	create_button.disabled = true
	create_button.pressed.connect(_on_create_pressed)
	actions.add_child(create_button)
	back_button = UiLayout.button("戻る")
	back_button.pressed.connect(_on_back_pressed)
	actions.add_child(back_button)
	message_label = UiLayout.label("", 16)
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_label.name = "message"
	footer.add_child(message_label)
	summary = UiLayout.text_area(120.0)
	summary.name = "summary"
	summary.visible = false
	body.add_child(summary)


# {
#   責務: [_unhandled_input: Escでメニューへ戻る操作を受け取ります（キーボードだけでも戻れるように）]
#   処理: [1: ui_cancel なら戻る要求を出す]
#   引数: [event: 入力イベント]
#   戻り値: [void: 要求を出します]
# }
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		back_requested.emit()
		get_viewport().set_input_as_handled()


# {
#   責務: [_on_text_changed: 入力の変更を状態へ渡し、確認の印を外します]
#   処理: [1: 状態へ値を渡す; 2: 作成ボタンを押せない状態に戻し、確認の内容を隠す]
#   引数: [text: 入力文字列; field: 欄の名前]
#   戻り値: [void: 表示を更新します]
# }
func _on_text_changed(text: String, field: String) -> void:
	session.set_value(field, text)
	create_button.disabled = true
	summary.visible = false


# {
#   責務: [_on_submitted: Enterで確認を行います（入力欄の共通の動き）]
#   処理: [1: 確認と同じ処理を行う]
#   引数: [_text: 入力文字列（未使用）]
#   戻り値: [void: 表示を更新します]
# }
func _on_submitted(_text: String) -> void:
	_on_confirm_pressed()


# {
#   責務: [_on_confirm_pressed: 入力を検査し、問題があれば欄ごとに日本語で示し、無ければ確認の内容を出します]
#   処理: [1: 状態で確認する; 2: 問題があれば文言に並べて作成を止める; 3: 無ければ内容を出し作成を押せるようにする]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func _on_confirm_pressed() -> void:
	var found: Array[Dictionary] = session.confirm()
	if not found.is_empty():
		var lines: PackedStringArray = []
		for problem: Dictionary in found:
			lines.append(str(problem["text"]))
		message_label.text = "\n".join(lines)
		summary.visible = false
		create_button.disabled = true
		return
	message_label.text = NewCampaignSession.CONFIRM_HINT
	summary.text = session.summary_text()
	summary.visible = true
	create_button.disabled = false
	create_button.grab_focus()


# {
#   責務: [_on_create_pressed: 確認済みの入力からキャンペーンを作り、結果を文言で示します]
#   処理: [1: 状態で作成する; 2: 失敗なら理由を示し、確認の印を外す; 3: 成功なら完了の文言を出し、作成の完了を知らせる]
#   引数: []
#   戻り値: [void: 表示を更新します]
#   副作用: [成功した時だけ保存先に新しいキャンペーンを作ります]
# }
func _on_create_pressed() -> void:
	var result: CampaignCreateResult = session.create()
	if not result.ok:
		var lines: PackedStringArray = [result.error]
		for problem: Dictionary in result.problems:
			lines.append(str(problem.get("text", problem.get("message", ""))))
		message_label.text = "\n".join(lines)
		create_button.disabled = true
		return
	message_label.text = SUCCESS
	create_button.disabled = true
	summary.visible = false
	created.emit(result.directory)


# {
#   責務: [_on_back_pressed: 戻る操作を中継します]
#   処理: [1: 戻る要求を出す]
#   引数: []
#   戻り値: [void: 要求を出します]
# }
func _on_back_pressed() -> void:
	back_requested.emit()
