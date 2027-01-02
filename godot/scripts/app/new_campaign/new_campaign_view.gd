# {
#   責務: [NewCampaignView: 新規クラブの画面です。入力→確認（選手の一覧と種）→作成の順に、状態クラス（NewCampaignSession）へ中継して表示します]
#   フィールド: [session: 画面の状態（add_childの前に設定できます）; inputs: 欄の名前から入力欄; color_pickers: 色の欄から ColorPickerButton; input_column: 入力段階の列（左）; confirm_column: 確認段階の内容の列（左）; side_column: 右の列（入力段階は見本、確認段階は選手の一覧）; sample_panel: 見本の枠; sample_primary: メインの色の見本; sample_secondary: サブの色の見本; roster_column: 選手の一覧の列; roster_title: 選手の一覧の見出し; confirm_button: 確認する; create_button: 作成する（確認の後だけ表示）; reroll_button: 別の選手で作り直す; edit_button: 入力に戻る; back_button: 戻る; message_label: 問題や結果の文言; summary: 確認の入力内容; roster_grid: 選手の一覧（名前・ポジション・年齢・総合）; seed_label: 確認で決めた種; busy: 作成中の印（二重押しを防ぎます）]
#   補足: [画面は2列で、スクロールさせません。次の画面（行き先）は出しません。メニューからは開かず、open から開きます（メニューへの追加は #171 の後に行います）]
# }
class_name NewCampaignView
extends Control

signal back_requested
signal created(directory: String)

const HEADING: String = "新規クラブ"
const INPUT_HINT: String = "クラブを作るための情報を入力します。Enterで確認、Escで戻ります。"
const CONFIRM_HINT: String = "内容と選手を確かめてください。問題なければ『作成する』、選手を替えるなら『別の選手で作り直す』、直すなら『入力に戻る』を押します。"
const SEED_TEMPLATE: String = "選手の番号: %d（同じ番号なら同じ選手になります）"
const SUCCESS: String = "クラブを作成しました"
const PLACEHOLDERS: Dictionary = {
	"manager_name": "例: 山田 太郎",
	"club_name": "例: ミナトヶ丘FC",
	"club_short_name": "例: ミナト",
	"home_town": "例: 港町",
}
const ROSTER_HEADERS: Array[String] = ["名前", "ポジション", "年齢", "総合"]
const ROSTER_FONT: int = 14
const SAMPLE_TITLE: String = "見本（選んだ色の組み合わせ）"

var session: NewCampaignSession = null
var inputs: Dictionary = {}
var color_pickers: Dictionary = {}
var side_column: VBoxContainer = null
var sample_panel: PanelContainer = null
var sample_primary: ColorRect = null
var sample_secondary: ColorRect = null
var roster_column: VBoxContainer = null
var roster_title: Label = null
var hint_label: Label = null
var confirm_swatches: Dictionary = {}
var input_column: VBoxContainer = null
var confirm_column: VBoxContainer = null
var confirm_button: Button = null
var create_button: Button = null
var reroll_button: Button = null
var edit_button: Button = null
var back_button: Button = null
var message_label: Label = null
var summary: RichTextLabel = null
var roster_grid: GridContainer = null
var seed_label: Label = null
var busy: bool = false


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
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(view)
	return view


# {
#   責務: [_ready: 部品を組み立て、操作をつなぎ、入力の段階を表示します]
#   処理: [1: 状態が無ければ既定の保存先で作る; 2: 見出し・案内を作る; 3: 2列の本体（入力・確認）と、固定の下部（ボタン・文言）を作る; 4: 入力の段階にして監督名へ初期フォーカスを置く]
#   引数: []
#   戻り値: [void: 画面を作ります]
# }
func _ready() -> void:
	if session == null:
		session = NewCampaignSession.new(CampaignSaveStore.default_saves_dir())
	var column: VBoxContainer = UiLayout.page(self, HEADING)
	hint_label = UiLayout.label(INPUT_HINT, 16)
	column.add_child(hint_label)
	var body: HBoxContainer = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 24)
	column.add_child(body)
	body.add_child(_build_input_column())
	body.add_child(_build_confirm_column())
	body.add_child(_build_side_column())
	column.add_child(_build_footer())
	_show_stage(false)
	_sync_from_session()
	call_deferred("_focus_first_input")


# {
#   責務: [_build_input_column: 入力段階の列（4つの文字欄と2つの色の欄、見本）を作ります]
#   処理: [1: 文字欄を監督名から順に作りEnterをつなぐ; 2: 色の欄に ColorPickerButton と見本を作る; 3: 見本の列を右に置く]
#   引数: []
#   戻り値: [VBoxContainer: 入力段階の列]
# }
func _build_input_column() -> VBoxContainer:
	input_column = VBoxContainer.new()
	input_column.custom_minimum_size.x = 460.0
	input_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input_column.add_theme_constant_override("separation", 8)
	for field: String in NewCampaignSession.TEXT_FIELDS:
		input_column.add_child(UiLayout.label(str(NewCampaignSession.FIELD_LABELS[field]), 16))
		var input: LineEdit = LineEdit.new()
		input.name = "field_" + field
		input.placeholder_text = str(PLACEHOLDERS[field])
		input.custom_minimum_size.y = 38
		input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# 例文は入力した文字と見分けられるように薄くします。
		input.add_theme_color_override("font_placeholder_color", Color(1.0, 1.0, 1.0, 0.38))
		input.text_changed.connect(_on_text_changed.bind(field))
		input.text_submitted.connect(_on_submitted)
		input_column.add_child(input)
		inputs[field] = input
	for field: String in NewCampaignSession.COLOR_FIELDS:
		input_column.add_child(UiLayout.label(str(NewCampaignSession.FIELD_LABELS[field]), 16))
		var picker: ColorPickerButton = ColorPickerButton.new()
		picker.name = "color_" + field
		picker.edit_alpha = false
		picker.custom_minimum_size = Vector2(160, 38)
		picker.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		picker.color_changed.connect(_on_color_changed.bind(field))
		input_column.add_child(picker)
		color_pickers[field] = picker
	return input_column


# {
#   責務: [_build_confirm_column: 確認段階の列（入力の内容、種、選手の一覧）を作ります]
#   処理: [1: 入力の内容の文字欄を作る; 2: 種の表示を作る; 3: 選手の一覧を4列の格子で作る（スクロールさせない）]
#   引数: []
#   戻り値: [VBoxContainer: 確認段階の列]
# }
func _build_confirm_column() -> VBoxContainer:
	confirm_column = VBoxContainer.new()
	confirm_column.custom_minimum_size.x = 460.0
	confirm_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirm_column.add_theme_constant_override("separation", 8)
	summary = UiLayout.text_area(150.0)
	summary.name = "summary"
	summary.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	confirm_column.add_child(summary)
	seed_label = UiLayout.label("", 15)
	seed_label.name = "seed"
	confirm_column.add_child(seed_label)
	# 色は記号ではなく色の見本で見せます（メインとサブの帯と名前・記号）。
	var swatch_row: HBoxContainer = HBoxContainer.new()
	swatch_row.name = "confirm_colors"
	swatch_row.add_theme_constant_override("separation", 14)
	confirm_column.add_child(swatch_row)
	for field: String in NewCampaignSession.COLOR_FIELDS:
		var chip: ColorRect = ColorRect.new()
		chip.name = "swatch_" + field
		chip.custom_minimum_size = Vector2(56, 28)
		swatch_row.add_child(chip)
		confirm_swatches[field] = chip
		swatch_row.add_child(UiLayout.label(str(NewCampaignSession.FIELD_LABELS[field]), 15))
	return confirm_column


# {
#   責務: [_build_side_column: 右の列を作ります（入力の段階は色の見本、確認の段階は選手の一覧。段階で切り替えます）]
#   処理: [1: 見本の枠（メインとサブの色の帯）を作る; 2: 選手の一覧の見出しと格子を作る（スクロールさせない）; 3: 両方を同じ列に入れる]
#   引数: []
#   戻り値: [VBoxContainer: 右の列]
# }
func _build_side_column() -> VBoxContainer:
	side_column = VBoxContainer.new()
	side_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side_column.add_theme_constant_override("separation", 10)
	sample_panel = PanelContainer.new()
	sample_panel.name = "sample"
	var sample_box: VBoxContainer = VBoxContainer.new()
	sample_box.add_theme_constant_override("separation", 8)
	sample_panel.add_child(sample_box)
	sample_box.add_child(UiLayout.label(SAMPLE_TITLE, 16))
	sample_primary = ColorRect.new()
	sample_primary.custom_minimum_size = Vector2(0, 150)
	sample_primary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sample_box.add_child(sample_primary)
	sample_secondary = ColorRect.new()
	sample_secondary.custom_minimum_size = Vector2(0, 40)
	sample_secondary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sample_box.add_child(sample_secondary)
	side_column.add_child(sample_panel)
	roster_column = VBoxContainer.new()
	roster_column.name = "roster_column"
	roster_column.add_theme_constant_override("separation", 4)
	roster_title = UiLayout.label("", 16)
	roster_column.add_child(roster_title)
	roster_grid = GridContainer.new()
	roster_grid.name = "roster"
	roster_grid.columns = ROSTER_HEADERS.size()
	roster_grid.add_theme_constant_override("h_separation", 16)
	roster_grid.add_theme_constant_override("v_separation", 0)
	roster_column.add_child(roster_grid)
	side_column.add_child(roster_column)
	return side_column


# {
#   責務: [_update_samples: 見本の色帯を、選ばれている色に合わせます]
#   処理: [1: 状態の色を Color にする（形が違えば黒）; 2: メインとサブの帯に入れる]
#   引数: []
#   戻り値: [void: 見本の色を変えます]
# }
func _update_samples() -> void:
	sample_primary.color = _color_from(str(session.values["primary_color"]))
	sample_secondary.color = _color_from(str(session.values["secondary_color"]))


# {
#   責務: [_color_from: #RRGGBB の文字列を色にします（形が違えば黒）]
#   処理: [1: 形を確かめる; 2: 合えば Color.html、違えば黒]
#   引数: [hex: 色の文字列]
#   戻り値: [Color: 色]
# }
func _color_from(hex: String) -> Color:
	if hex.is_valid_html_color():
		return Color.html(hex)
	return Color(0.0, 0.0, 0.0, 1.0)


# {
#   責務: [_build_footer: 下部の固定の領域（文言と操作のボタン）を作ります]
#   処理: [1: 文言を作る; 2: 段階ごとのボタン（確認する・入力に戻る・別の選手で作り直す・作成する・戻る）を作って押下をつなぐ]
#   引数: []
#   戻り値: [VBoxContainer: 下部の領域]
# }
func _build_footer() -> VBoxContainer:
	var footer: VBoxContainer = VBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	message_label = UiLayout.label("", 16)
	message_label.name = "message"
	footer.add_child(message_label)
	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	footer.add_child(actions)
	confirm_button = _action("確認する", _on_confirm_pressed, actions)
	edit_button = _action("入力に戻る", _on_edit_pressed, actions)
	reroll_button = _action("別の選手で作り直す", _on_reroll_pressed, actions)
	create_button = _action("作成する", _on_create_pressed, actions)
	back_button = _action("戻る", _on_back_pressed, actions)
	return footer


# {
#   責務: [_action: ボタンを1つ作って列に足し、押下を処理へつなぎます]
#   処理: [1: 共通の見た目のボタンを作る; 2: 押下を処理へつなぐ; 3: 親の並びへ足す]
#   引数: [text: 表示の文字; handler: 押下の処理; parent: 追加先]
#   戻り値: [Button: 作ったボタン]
# }
func _action(text: String, handler: Callable, parent: Control) -> Button:
	var button: Button = UiLayout.button(text)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(handler)
	parent.add_child(button)
	return button


# {
#   責務: [_show_stage: 入力段階か確認段階かで表示を切り替えます]
#   処理: [1: 入力の列と確認の列の表示を切り替える; 2: 段階ごとのボタンを出し分ける（作成は確認の後だけ）]
#   引数: [confirming: 確認段階なら真]
#   戻り値: [void: 表示を変えます]
# }
func _show_stage(confirming: bool) -> void:
	input_column.visible = not confirming
	confirm_column.visible = confirming
	sample_panel.visible = not confirming
	roster_column.visible = confirming
	hint_label.text = CONFIRM_HINT if confirming else INPUT_HINT
	confirm_button.visible = not confirming
	edit_button.visible = confirming
	reroll_button.visible = confirming
	create_button.visible = confirming
	create_button.disabled = busy


# {
#   責務: [_sync_from_session: 状態の入力を欄に写します（初期表示用）]
#   処理: [1: 文字欄に値を入れる; 2: 色の欄に色を入れて見本を更新する]
#   引数: []
#   戻り値: [void: 表示を変えます]
# }
func _sync_from_session() -> void:
	for field: String in NewCampaignSession.TEXT_FIELDS:
		(inputs[field] as LineEdit).text = str(session.values[field])
	for field: String in NewCampaignSession.COLOR_FIELDS:
		var hex: String = str(session.values[field])
		if not hex.is_empty() and hex.is_valid_html_color():
			(color_pickers[field] as ColorPickerButton).color = Color.html(hex)
	_update_samples()


# {
#   責務: [_focus_first_input: 初期フォーカスを監督名の欄に置きます]
#   処理: [1: 監督名の欄があれば、そこへフォーカスする]
#   引数: []
#   戻り値: [void: フォーカスを変えます]
# }
func _focus_first_input() -> void:
	(inputs["manager_name"] as LineEdit).grab_focus()


# {
#   責務: [_input: Escで段階を戻します（確認→入力へ。入力段階では画面を閉じる要求を出す）。入力欄に先に消費されないよう、入力の段階で受け取ります]
#   処理: [1: ui_cancel でなければ何もしない; 2: 確認段階なら入力へ戻す; 3: 入力段階なら戻る要求を出す。作成中は無視する]
#   引数: [event: 入力イベント]
#   戻り値: [void: 状態か画面の要求を変えます]
# }
func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") or busy:
		return
	get_viewport().set_input_as_handled()
	if confirm_column.visible:
		_on_edit_pressed()
	else:
		back_requested.emit()


# {
#   責務: [_on_text_changed: 文字欄の変更を状態へ渡し、確認の印を外します]
#   処理: [1: 状態へ値を渡す; 2: 確認の印が外れたので作成ボタンを隠す]
#   引数: [text: 入力文字列; field: 欄の名前]
#   戻り値: [void: 表示を更新します]
# }
func _on_text_changed(text: String, field: String) -> void:
	session.set_value(field, text)
	create_button.visible = false


# {
#   責務: [_on_color_changed: 色の欄の変更を状態へ渡し、見本の表示を更新します]
#   処理: [1: 色を #RRGGBB にして状態へ渡す; 2: 確認の印を外す]
#   引数: [color: 選ばれた色; field: 欄の名前]
#   戻り値: [void: 表示を更新します]
# }
func _on_color_changed(color: Color, field: String) -> void:
	session.set_value(field, NewCampaignSession.hex_text(color))
	_update_samples()
	create_button.visible = false


# {
#   責務: [_on_submitted: Enterで確認を行います（入力欄の共通の動き）]
#   処理: [1: 確認と同じ処理を行う]
#   引数: [_text: 入力文字列（未使用）]
#   戻り値: [void: 表示を更新します]
# }
func _on_submitted(_text: String) -> void:
	_on_confirm_pressed()


# {
#   責務: [_on_confirm_pressed: 入力を検査し、問題があれば欄ごとに日本語で示し、無ければ選手を作って確認段階へ進みます]
#   処理: [1: 状態で確認する; 2: 問題があれば文言に並べて入力段階に留まる; 3: 無ければ選手を作る; 4: 作れたら確認段階で内容・種・選手を出す。作れなければ理由を出す]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func _on_confirm_pressed() -> void:
	if busy:
		return
	var found: Array[Dictionary] = session.confirm()
	if not found.is_empty():
		var lines: PackedStringArray = []
		for problem: Dictionary in found:
			lines.append(str(problem["text"]))
		message_label.text = "\n".join(lines)
		_show_stage(false)
		return
	var preview: Dictionary = session.preview()
	if not (preview["ok"] as bool):
		message_label.text = _reason_text(str(preview["error"]), preview.get("problems", []) as Array)
		_show_stage(false)
		return
	_fill_confirm(preview)
	message_label.text = ""
	_show_stage(true)
	create_button.grab_focus()


# {
#   責務: [_fill_confirm: 確認段階の内容（入力の要約・種・選手の一覧）を表示します]
#   処理: [1: 入力の要約を出す; 2: 種を出す; 3: 既存の格子を空にして、見出しと選手の行を並べる]
#   引数: [preview: 工場の preview の結果]
#   戻り値: [void: 表示を更新します]
# }
func _fill_confirm(preview: Dictionary) -> void:
	summary.text = session.summary_text()
	seed_label.text = SEED_TEMPLATE % session.seed_value
	for field: String in NewCampaignSession.COLOR_FIELDS:
		(confirm_swatches[field] as ColorRect).color = _color_from(str(session.values[field]))
	roster_title.text = "選手の一覧（%d人）" % (preview["players"] as Array).size()
	for child: Node in roster_grid.get_children():
		child.queue_free()
	for header: String in ROSTER_HEADERS:
		roster_grid.add_child(_cell(header, true, HORIZONTAL_ALIGNMENT_LEFT if header == "名前" else HORIZONTAL_ALIGNMENT_RIGHT))
	for row: Dictionary in preview["players"] as Array:
		roster_grid.add_child(_cell(str(row["name"]), false, HORIZONTAL_ALIGNMENT_LEFT))
		roster_grid.add_child(_cell(str(row["position"]), false))
		roster_grid.add_child(_cell(str(row["age"]), false))
		roster_grid.add_child(_cell(str(row["overall"]), false))


# {
#   責務: [_cell: 選手の一覧の1つの欄を作ります]
#   処理: [1: 文字を置いた小さいラベルを作る; 2: 見出しなら太めの色にする]
#   引数: [text: 表示の文字; is_header: 見出しなら真; align: 文字の寄せ]
#   戻り値: [Label: 作ったラベル]
# }
func _cell(text: String, is_header: bool = false, align: int = HORIZONTAL_ALIGNMENT_RIGHT) -> Label:
	var node: Label = Label.new()
	node.text = text
	node.horizontal_alignment = align as HorizontalAlignment
	node.add_theme_font_size_override("font_size", ROSTER_FONT)
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if is_header:
		node.modulate = Color(0.75, 0.85, 1.0, 1.0)
	return node


# {
#   責務: [_on_reroll_pressed: 種を振り直して選手を作り直します（確認の印は保ちます）]
#   処理: [1: 状態の種を振り直す; 2: 選手を作り直して一覧を出し直す; 3: 作れなければ理由を出す]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func _on_reroll_pressed() -> void:
	if busy:
		return
	session.reroll()
	var preview: Dictionary = session.preview()
	if not (preview["ok"] as bool):
		_on_preview_failed(preview)
		return
	_fill_confirm(preview)
	message_label.text = "選手を作り直しました"


# {
#   責務: [_on_preview_failed: 作り直しなどで選手が作れなかった時に、確認の段階を終えて入力の段階へ戻します（作成ボタンは出しません）]
#   処理: [1: 確認済みの印を偽にする（作成できない状態にする）; 2: 入力の段階を表示し、作成ボタンを隠す; 3: 理由を日本語で出す]
#   引数: [preview: 選手を作れなかった結果（ok・error・problems を含む）]
#   戻り値: [void: 表示を更新します]
#   副作用: [session.confirmed を偽にします]
# }
func _on_preview_failed(preview: Dictionary) -> void:
	session.confirmed = false
	_show_stage(false)
	message_label.text = _reason_text(str(preview.get("error", "")), preview.get("problems", []) as Array)


# {
#   責務: [_on_edit_pressed: 確認段階から入力段階へ戻します（入力の値は保ちます）]
#   処理: [1: 状態の値を欄へ写す; 2: 入力の段階を表示する; 3: 監督名へフォーカスを戻す]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func _on_edit_pressed() -> void:
	if busy:
		return
	_show_stage(false)
	message_label.text = ""
	_focus_first_input()


# {
#   責務: [_on_create_pressed: 確認済みの入力からキャンペーンを作り、結果を文言で示します]
#   処理: [1: 作成中の表示にして押せなくする; 2: 描画の後に状態で作成する; 3: 失敗なら理由を示して押し直せるようにする; 4: 成功なら完了を示し、作成の完了を知らせる]
#   引数: []
#   戻り値: [void: 表示を更新します]
#   副作用: [成功した時だけ保存先に新しいキャンペーンを作ります]
# }
func _on_create_pressed() -> void:
	if busy:
		return
	busy = true
	_set_actions_enabled(false)
	message_label.text = NewCampaignSession.BUSY_TEXT
	await get_tree().process_frame
	var result: CampaignCreateResult = session.create()
	busy = false
	if not result.ok:
		message_label.text = _reason_text(result.error, result.problems)
		_set_actions_enabled(true)
		return
	message_label.text = SUCCESS + "（" + result.directory + "）"
	_set_actions_enabled(false)
	created.emit(result.directory)


# {
#   責務: [_set_actions_enabled: 操作ボタンを押せるか切り替えます（作成中の二重押しを防ぎます）]
#   処理: [1: 各ボタンの無効状態を切り替える]
#   引数: [enabled: 押せるなら真]
#   戻り値: [void: 表示を変えます]
# }
func _set_actions_enabled(enabled: bool) -> void:
	for button: Button in [confirm_button, edit_button, reroll_button, create_button, back_button]:
		button.disabled = not enabled


# {
#   責務: [_reason_text: 失敗の理由と問題の欄を、利用者向けの日本語の文言にします]
#   処理: [1: 理由を先頭に置く; 2: 問題の文言（text、無ければ message）を順に並べる]
#   引数: [reason: 理由の文言; problems: 問題の一覧]
#   戻り値: [String: 複数行の文言]
# }
func _reason_text(reason: String, problems: Array) -> String:
	var lines: PackedStringArray = [reason]
	for problem: Variant in problems:
		var entry: Dictionary = problem as Dictionary
		lines.append(str(entry.get("text", entry.get("message", ""))))
	return "\n".join(lines)


# {
#   責務: [_on_back_pressed: 戻る操作を中継します]
#   処理: [1: 作成中でなければ戻る要求を出す]
#   引数: []
#   戻り値: [void: 要求を出します]
# }
func _on_back_pressed() -> void:
	if busy:
		return
	back_requested.emit()
