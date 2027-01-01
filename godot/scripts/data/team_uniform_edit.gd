# {
#   責務: [TeamUniformEdit: ユニフォームの1マス描画・全面塗り・左右反転・部位の初期化を、画面に依存せず行います]
#   フィールド: []
# }
class_name TeamUniformEdit
extends RefCounted

const PALETTE_TOKENS: Array = ["P", "S"]


# {
#   責務: [part_sizes: 部位名と幅・高さの一覧を契約から返します]
#   処理: [1: 契約のユニフォーム定義を読みます; 2: 部位名から[幅, 高さ]への辞書を複製して返します]
#   引数: []
#   戻り値: [Dictionary: 部位名から[幅, 高さ]への辞書]
# }
static func part_sizes() -> Dictionary:
	var definition: Dictionary = TeamContract.values()["uniform"] as Dictionary
	return (definition["parts"] as Dictionary).duplicate(true)


# {
#   責務: [is_color: 画素の値がP・S・#RRGGBBのいずれかかを返します]
#   処理: [1: 大文字化してP・Sと比べます; 2: それ以外は#RRGGBBの形式か確かめます]
#   引数: [value: 判定する色の文字列]
#   戻り値: [bool: 使える色ならtrue]
# }
static func is_color(value: String) -> bool:
	var upper: String = value.to_upper()
	if upper in PALETTE_TOKENS:
		return true
	var hex: RegEx = RegEx.create_from_string("\\A#[0-9A-Fa-f]{6}\\z")
	return hex.search(value) != null


# {
#   責務: [paint: 指定の部位の1マスへ色を書きます]
#   処理: [1: 部位と座標が範囲内か確かめます; 2: 色の文字列が使えるか確かめます; 3: 値が違う時だけ書き換えます]
#   引数: [uniform: 正規化済みのユニフォーム（直接書き換えます）; part: 部位名; x: 横の位置; y: 縦の位置; color: P・S・#RRGGBB]
#   戻り値: [bool: 書き換えた場合true。範囲外や不正な色なら何もせずfalse]
# }
static func paint(uniform: Dictionary, part: String, x: int, y: int, color: String) -> bool:
	var rows: Array = _rows(uniform, part)
	if rows.is_empty() or y < 0 or y >= rows.size() or x < 0 or x >= (rows[y] as Array).size() or not is_color(color):
		return false
	var row: Array = rows[y] as Array
	var stored: String = color.to_upper()
	if str(row[x]) == stored:
		return false
	row[x] = stored
	return true


# {
#   責務: [fill: 指定の部位を1色で塗りつぶします]
#   処理: [1: 部位と色を確かめます; 2: 全マスが同じ色なら何もしません; 3: 全マスへ色を書きます]
#   引数: [uniform: 正規化済みのユニフォーム（直接書き換えます）; part: 部位名; color: P・S・#RRGGBB]
#   戻り値: [bool: 書き換えた場合true]
# }
static func fill(uniform: Dictionary, part: String, color: String) -> bool:
	var rows: Array = _rows(uniform, part)
	if rows.is_empty() or not is_color(color):
		return false
	var stored: String = color.to_upper()
	var changed: bool = false
	for row_value: Variant in rows:
		var row: Array = row_value as Array
		for x: int in row.size():
			if str(row[x]) != stored:
				row[x] = stored
				changed = true
	return changed


# {
#   責務: [mirror: 指定の部位を左右反転します]
#   処理: [1: 各行を逆順にします; 2: 逆順にして変わる行があった時だけtrueにします]
#   引数: [uniform: 正規化済みのユニフォーム（直接書き換えます）; part: 部位名]
#   戻り値: [bool: 書き換えた場合true。左右対称の部位はfalse]
# }
static func mirror(uniform: Dictionary, part: String) -> bool:
	var rows: Array = _rows(uniform, part)
	var changed: bool = false
	for row_value: Variant in rows:
		var row: Array = row_value as Array
		var reversed: Array = row.duplicate()
		reversed.reverse()
		if reversed != row:
			changed = true
			row.assign(reversed)
	return changed


# {
#   責務: [reset_part: 指定の部位を既定の色（胸・腕はP、脚はS）へ戻します]
#   処理: [1: 部位の既定の行を作ります; 2: 現在と違えば差し替えます]
#   引数: [uniform: 正規化済みのユニフォーム（直接書き換えます）; part: 部位名]
#   戻り値: [bool: 書き換えた場合true]
# }
static func reset_part(uniform: Dictionary, part: String) -> bool:
	var sizes: Dictionary = part_sizes()
	if not sizes.has(part) or not uniform.get("パーツ") is Dictionary:
		return false
	var size: Array = sizes[part] as Array
	var fallback: String = "S" if part.ends_with("脚") else "P"
	var rows: Array = []
	for _y: int in size[1] as int:
		var row: Array = []
		for _x: int in size[0] as int:
			row.append(fallback)
		rows.append(row)
	var parts: Dictionary = uniform["パーツ"] as Dictionary
	if parts.get(part) == rows:
		return false
	parts[part] = rows
	return true


# {
#   責務: [_rows: 指定の部位の行の配列を返します]
#   処理: [1: パーツ辞書と部位名を確かめます; 2: 行の配列を返します]
#   引数: [uniform: ユニフォーム; part: 部位名]
#   戻り値: [Array: 行の配列（部位がなければ空）]
# }
static func _rows(uniform: Dictionary, part: String) -> Array:
	if not uniform.get("パーツ") is Dictionary:
		return []
	var parts: Dictionary = uniform["パーツ"] as Dictionary
	if not parts.get(part) is Array:
		return []
	return parts[part] as Array
