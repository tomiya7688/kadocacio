# {
#   責務: [TeamEditorField: 1行の入力欄と、数値項目の増減ボタンを1組にし、確定した文字だけを知らせます。増減ボタンは押し続けると繰り返します]
#   フィールド: [key: 項目名; line: 入力欄（日本語変換中の文字は確定までtextに入りません）; minus: 減らすボタン（数値以外はnull）; plus: 増やすボタン（数値以外はnull）]
# }
class_name TeamEditorField
extends HBoxContainer

signal typed(key: String, value: String)
signal stepped(key: String, delta: int)

var key: String = ""
var line: LineEdit
var minus: Button
var plus: Button


# {
#   責務: [_init: 項目名と種類に合わせて部品を作ります]
#   処理: [1: 入力欄を作ります; 2: 数値項目は前後に増減ボタンを置きます]
#   引数: [field_key: 項目名]
#   戻り値: [void: 子部品を追加します]
# }
func _init(field_key: String = "") -> void:
	key = field_key
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line = LineEdit.new()
	line.accessibility_name = key
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.select_all_on_focus = TeamEditorDraft.is_numeric(key)
	line.text_changed.connect(_on_text)
	if TeamEditorDraft.is_numeric(key):
		minus = TeamEditorWidgets.button("－", func() -> void: stepped.emit(key, -1))
		minus.accessibility_name = key + "を減らす"
		_arm_stepper(minus, -1)
		add_child(minus)
	add_child(line)
	if TeamEditorDraft.is_numeric(key):
		plus = TeamEditorWidgets.button("＋", func() -> void: stepped.emit(key, 1))
		plus.accessibility_name = key + "を増やす"
		_arm_stepper(plus, 1)
		add_child(plus)


# {
#   責務: [show_value: 保持している値を入力欄へ反映します]
#   処理: [1: 違う時だけ書き換え、入力中のキャレット位置を保ちます]
#   引数: [value: 値]
#   戻り値: [void: シグナルは出ません]
# }
func show_value(value: String) -> void:
	if line.text == value:
		return
	var caret: int = line.caret_column
	line.text = value
	line.caret_column = mini(caret, value.length())


# {
#   責務: [_on_text: 打鍵で確定した文字を整えて知らせます]
#   処理: [1: 規則で整えます; 2: 変わる場合は入力欄も直します; 3: 値を知らせます]
#   引数: [text: 入力欄の文字列]
#   戻り値: [void: typedを送ります]
# }
func _on_text(text: String) -> void:
	var cleaned: String = TeamEditorDraft.clean_input(key, text)
	show_value(cleaned)
	typed.emit(key, cleaned)


# {
#   責務: [_arm_stepper: 増減ボタンに、押下の1回増減と押し続けの繰返しを付けます]
#   処理: [1: 押下で1回増減するよう押下モードを決めます; 2: 押し続けの繰返しを付け、範囲内の時だけ増減させます]
#   引数: [button: 増減ボタン; delta: 増減の向き（1か-1）]
#   戻り値: [void: ボタンに部品を付けます]
# }
func _arm_stepper(button: Button, delta: int) -> void:
	# 押した時に1回だけ増減させ、離した時には増減させないためにPRESSモードにします。
	button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	TeamEditorRepeat.attach(button, func() -> void: stepped.emit(key, delta), _can_step.bind(delta))


# {
#   責務: [_can_step: 数値項目を指定の向きへまだ動かせるかを返します]
#   処理: [1: 整数でない入力は範囲内とみなします（増減で範囲へ収まります）; 2: 下限・上限に達していなければ true を返します]
#   引数: [delta: 増減の向き（正は増やす、負は減らす）]
#   戻り値: [bool: まだ動かせるなら true]
# }
func _can_step(delta: int) -> bool:
	if not line.text.is_valid_int():
		return true
	var bounds: Vector2i = TeamEditorDraft.bounds(key)
	var current: int = line.text.to_int()
	return current > bounds.x if delta < 0 else current < bounds.y
