# {
#   責務: [TeamEditorWidgets: チームエディタの画面で共通に使う、小さめのボタンと見出しと選択欄を作ります]
#   フィールド: []
# }
class_name TeamEditorWidgets
extends RefCounted


# {
#   責務: [button: 名前を付けた小さめのボタンを作ります]
#   処理: [1: 共通部品の高さと横幅の広がりを抑え、アクセシビリティ名を付けます]
#   引数: [text: 表示文字; action: 押した時の処理]
#   戻り値: [Button: 親に追加していないボタン]
# }
static func button(text: String, action: Callable = Callable()) -> Button:
	var node: Button = UiLayout.button(text)
	node.custom_minimum_size.y = 36
	node.size_flags_horizontal = Control.SIZE_FILL
	node.accessibility_name = text
	if action.is_valid():
		node.pressed.connect(action)
	return node


# {
#   責務: [caption: 折り返さない項目名のラベルを作ります]
#   処理: [1: 文字だけを設定します]
#   引数: [text: 項目名]
#   戻り値: [Label: 親に追加していないラベル]
# }
static func caption(text: String) -> Label:
	var node: Label = Label.new()
	node.text = text
	return node


# {
#   責務: [options: 値の一覧を持つ選択欄を作ります]
#   処理: [1: 各値を表示文字とメタデータにします]
#   引数: [name: アクセシビリティ名; values: 選択肢]
#   戻り値: [OptionButton: 親に追加していない選択欄]
# }
static func options(name: String, values: Array) -> OptionButton:
	var node: OptionButton = OptionButton.new()
	node.accessibility_name = name
	node.fit_to_longest_item = false
	node.custom_minimum_size = Vector2(160, 36)
	for value: Variant in values:
		add_value(node, str(value))
	return node


# {
#   責務: [add_value: 選択欄へ値を1件足します]
#   処理: [1: 表示文字と値を同じにします]
#   引数: [node: 選択欄; value: 値; text: 表示文字（空なら値）]
#   戻り値: [void: 末尾へ追加します]
# }
static func add_value(node: OptionButton, value: String, text: String = "") -> void:
	node.add_item(value if text.is_empty() else text)
	node.set_item_metadata(node.item_count - 1, value)


# {
#   責務: [value_of: 選択中の値を返します]
#   処理: [1: 選択が無ければ空にします]
#   引数: [node: 選択欄]
#   戻り値: [String: 値]
# }
static func value_of(node: OptionButton) -> String:
	return str(node.get_item_metadata(node.selected)) if node.selected >= 0 else ""


# {
#   責務: [show_value: 保持している値を選択欄へ反映します。一覧に無い値は不正な値として見せます]
#   処理: [1: 一致する項目を選びます; 2: 無ければ末尾の不正値用の項目を作り直して選びます]
#   引数: [node: 選択欄; value: 現在の値; known: 正しい選択肢の数]
#   戻り値: [void: 選択だけを変えます（シグナルは出ません）]
# }
static func show_value(node: OptionButton, value: String, known: int) -> void:
	while node.item_count > known:
		node.remove_item(node.item_count - 1)
	for index: int in node.item_count:
		if str(node.get_item_metadata(index)) == value:
			node.select(index)
			return
	add_value(node, value, "不正な値: " + value)
	node.select(node.item_count - 1)
