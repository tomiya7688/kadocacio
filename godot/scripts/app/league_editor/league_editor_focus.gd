# {
#   責務: [LeagueEditorFocus: 行を作り直しても、キーボードのフォーカスを同じ操作の部品へ戻す補助です]
#   補足: [部品にはmarkで操作の名前（種類と対象）を付けます。作り直す前にrememberで名前を覚え、作った後にrestoreで同じ名前の部品へ戻します。無ければ何もしません]
# }
class_name LeagueEditorFocus
extends RefCounted

const META_KEY: String = "league_editor_focus_key"


# {
#   責務: [mark: 部品に操作の名前を付けます]
#   処理: [1: 部品の付加情報に名前を入れます]
#   引数: [control: 名前を付ける部品; key: 操作の名前（種類:対象 の形）]
#   戻り値: [Control: 同じ部品（続けて使えるように返します）]
# }
static func mark(control: Control, key: String) -> Control:
	control.set_meta(META_KEY, key)
	return control


# {
#   責務: [remember: 根の中でフォーカスを持つ部品の操作の名前を返します]
#   処理: [1: フォーカスの持ち主が根の中にあるか調べます; 2: あれば付けた名前を返します]
#   引数: [root: 作り直す範囲の根]
#   戻り値: [String: 操作の名前（無ければ空）]
# }
static func remember(root: Node) -> String:
	if root == null or not root.is_inside_tree():
		return ""
	var owner: Control = root.get_viewport().gui_get_focus_owner()
	if owner == null or not _is_under(owner, root):
		return ""
	return str(owner.get_meta(META_KEY, ""))


# {
#   責務: [restore: 同じ名前の部品が作り直した根にあれば、そこへフォーカスを移します]
#   処理: [1: 名前が空なら何もしません; 2: 根の中から同じ名前で、フォーカスを受けられる部品を探します; 3: 見つかれば移します]
#   引数: [root: 作り直した範囲の根; key: remember が返した名前]
#   戻り値: [bool: 移せたらtrue]
# }
static func restore(root: Node, key: String) -> bool:
	if key.is_empty() or root == null:
		return false
	var found: Control = _find(root, key)
	if found == null:
		return false
	found.grab_focus()
	return true


# {
#   責務: [_find: 根の下から同じ名前でフォーカスを受けられる部品を探します]
#   処理: [1: 子を順に調べます; 2: 名前が同じで、フォーカスを受けられ、表示されているものを返します]
#   引数: [node: 調べる部品; key: 操作の名前]
#   戻り値: [Control: 見つけた部品（無ければnull）]
# }
static func _find(node: Node, key: String) -> Control:
	for child: Node in node.get_children():
		if child is Control and str(child.get_meta(META_KEY, "")) == key and (child as Control).focus_mode != Control.FOCUS_NONE and (child as Control).is_visible_in_tree():
			return child as Control
		var deeper: Control = _find(child, key)
		if deeper != null:
			return deeper
	return null


# {
#   責務: [_is_under: 部品が根の下にあるかを返します]
#   処理: [1: 親をたどって根と同じものがあるか調べます]
#   引数: [node: 調べる部品; root: 根]
#   戻り値: [bool: 根の下ならtrue]
# }
static func _is_under(node: Node, root: Node) -> bool:
	var current: Node = node
	while current != null:
		if current == root:
			return true
		current = current.get_parent()
	return false
