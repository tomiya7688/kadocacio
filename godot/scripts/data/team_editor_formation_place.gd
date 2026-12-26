# {
#   責務: [TeamEditorFormationPlace: 選手の陣形上の配置（マス指定・入れ替え・GK枠）を、Python参照の_place_selectedと同じ結果で行います]
#   フィールド: []
# }
class_name TeamEditorFormationPlace
extends RefCounted


# {
#   責務: [place: 選択中の選手を指定のマスへ配置し、そのマスの既存の選手とは位置を入れ替えます]
#   処理: [1: 選択中の選手の現在位置を控えます; 2: GK枠(Y=11)なら同じY=11の選手を入れ替え相手にし、なければXとYが一致する選手を探します; 3: 相手へ旧位置を書き、役割を旧Yから決めます; 4: 選手をマスへ置きます（GK枠のXは8に固定）; 5: 値が変わった時だけchangedをtrueにします]
#   引数: [players: 選手辞書の一覧（直接書き換えます）; selected: 選択中の選手の添字; x: 配置先のX; y: 配置先のY（11はGK枠）]
#   戻り値: [Dictionary: changed（値が変わればtrue）とmessage（案内文）。選択が範囲外なら changed=false、message は空]
# }
static func place(players: Array, selected: int, x: int, y: int) -> Dictionary:
	if selected < 0 or selected >= players.size() or not players[selected] is Dictionary:
		return {"changed": false, "message": ""}
	var player: Dictionary = players[selected] as Dictionary
	var old_x: String = _text_of(player, "ポジションX", "0")
	var old_y: String = _text_of(player, "ポジションY", "0")
	var occupant: Dictionary = _find_occupant(players, selected, str(x), str(y))
	if y == 11:
		# GK枠は、Y=11の選手が既にいればXに関係なくその選手と入れ替えます（Python参照と同じ）。
		var keeper: Dictionary = _find_by_y(players, selected, "11")
		if not keeper.is_empty():
			occupant = keeper
	var changed: bool = false
	if not occupant.is_empty():
		changed = _put(occupant, "ポジションX", old_x) or changed
		changed = _put(occupant, "ポジションY", old_y) or changed
		var old_y_number: Variant = _py_int(old_y)
		var occupant_role: String = "控え" if old_y_number == null else TeamEditorFormation.role_for_position_y(old_y_number as int)
		changed = _put(occupant, "ポジション", occupant_role) or changed
	# GK枠へ置く時は、Pythonと同じくXを8へ固定します。
	changed = _put(player, "ポジションX", "8" if y == 11 else str(x)) or changed
	changed = _put(player, "ポジションY", str(y)) or changed
	changed = _put(player, "ポジション", TeamEditorFormation.role_for_position_y(y)) or changed
	var name: String = _text_of(player, "名前", "選手")
	return {"changed": changed, "message": "%s を X%d / Y%d に配置しました" % [name, x, y]}


# {
#   責務: [_find_occupant: 選択中以外で、指定のXとYの文字列が一致する最初の選手を返します]
#   処理: [1: 添字の順に選手を調べます; 2: 選択中の選手は除きます; 3: XとYの文字列が一致すれば返します]
#   引数: [players: 選手一覧; selected: 除く選手の添字; x_text: 比べるXの文字列; y_text: 比べるYの文字列]
#   戻り値: [Dictionary: 見つけた選手。なければ空の辞書]
# }
static func _find_occupant(players: Array, selected: int, x_text: String, y_text: String) -> Dictionary:
	for index: int in players.size():
		if index == selected or not players[index] is Dictionary:
			continue
		var other: Dictionary = players[index] as Dictionary
		if _text_of(other, "ポジションX", "") == x_text and _text_of(other, "ポジションY", "") == y_text:
			return other
	return {}


# {
#   責務: [_find_by_y: 選択中以外で、Yの文字列が一致する最初の選手を返します]
#   処理: [1: 添字の順に選手を調べます; 2: 選択中の選手は除き、Yの文字列が一致すれば返します]
#   引数: [players: 選手一覧; selected: 除く選手の添字; y_text: 比べるYの文字列]
#   戻り値: [Dictionary: 見つけた選手。なければ空の辞書]
# }
static func _find_by_y(players: Array, selected: int, y_text: String) -> Dictionary:
	for index: int in players.size():
		if index == selected or not players[index] is Dictionary:
			continue
		var other: Dictionary = players[index] as Dictionary
		if _text_of(other, "ポジションY", "") == y_text:
			return other
	return {}


# {
#   責務: [_put: 値が文字列として同じでなければ書き換え、変わったかを返します]
#   処理: [1: 既に同じ文字列ならfalseを返します; 2: 違えば書き換えてtrueを返します]
#   引数: [target: 書き換える選手辞書; key: 項目名; value: 新しい文字列]
#   戻り値: [bool: 書き換えた場合true]
# }
static func _put(target: Dictionary, key: String, value: String) -> bool:
	if target.has(key) and target[key] is String and str(target[key]) == value:
		return false
	target[key] = value
	return true


# {
#   責務: [_text_of: 項目をPythonのstr()に近い文字列で返し、欠けていれば既定値を返します]
#   処理: [1: 項目がなければ既定値を返します; 2: あれば TeamEditorNumber.py_text で文字列にします]
#   引数: [source: 選手辞書; key: 項目名; fallback: 欠けた時の文字列]
#   戻り値: [String: 項目の文字列]
# }
static func _text_of(source: Dictionary, key: String, fallback: String) -> String:
	if not source.has(key):
		return fallback
	return TeamEditorNumber.py_text(source[key])


# {
#   責務: [_py_int: Pythonのint()と同じく、空白と全角数字を許す整数の文字列だけを整数にします]
#   処理: [1: 前後の空白を除きます; 2: 全角数字を半角にします; 3: 符号と、数字の間の「_」1個ずつだけを許す整数の形なら、「_」を除いて整数にし、それ以外はnullを返します]
#   引数: [text: 変換する文字列]
#   戻り値: [Variant: 整数、変換できなければnull]
# }
static func _py_int(text: String) -> Variant:
	var normalized: String = ""
	for index: int in text.length():
		var code: int = text.unicode_at(index)
		# 全角数字（U+FF10〜U+FF19）は半角へ直します。
		normalized += char(code - 0xFF10 + 0x30) if code >= 0xFF10 and code <= 0xFF19 else char(code)
	normalized = TeamEditorNumber.py_strip(normalized)
	# Pythonのint()と同じく、数字と数字の間の「_」は1個ずつ許し、先頭・末尾・連続は拒否します。
	var regex: RegEx = RegEx.create_from_string("\\A[+-]?[0-9](_?[0-9])*\\z")
	if regex.search(normalized) == null:
		return null
	return normalized.replace("_", "").to_int()
