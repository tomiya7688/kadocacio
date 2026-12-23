# {
#   責務: [UniformDecoder: パーツ別のユニフォーム画素を、Python参照と同じ固定サイズ・色トークンへ正規化します]
#   フィールド: []
# }
class_name UniformDecoder
extends RefCounted


# {
#   責務: [normalize: 不足・不正なパーツ画素を補い、元入力を共有しないユニフォーム定義を作ります]
#   処理: [1: ユニフォーム本体とパーツを取り出します; 2: 契約のサイズを走査し画素を正規化・補完します]
#   引数: [value: ユニフォーム辞書、入れ子のユニフォーム項目、または未指定値]
#   戻り値: [Dictionary: 現行バージョンと全パーツを持つ新しい辞書。余分な画素は出力せず、不足は上半身P・脚Sで補います]
# }
static func normalize(value: Variant) -> Dictionary:
	# 外側のラッパーがある形式も受け付け、元パーツを読み取り専用で参照します。
	var source: Dictionary = value as Dictionary if value is Dictionary else {}
	if source.get("ユニフォーム") is Dictionary:
		source = source["ユニフォーム"] as Dictionary
	var parts: Dictionary = source.get("パーツ", {}) as Dictionary if source.get("パーツ") is Dictionary else {}
	var definition: Dictionary = TeamContract.values()["uniform"] as Dictionary
	var sizes: Dictionary = definition["parts"] as Dictionary
	var result: Dictionary = {"バージョン": definition["version"], "パーツ": {}}
	var hex: RegEx = RegEx.create_from_string("\\A#[0-9A-Fa-f]{6}\\z")
	# サイズの正本は導出契約で、入力の行数や幅に応じて形状を変更しません。
	for part: String in sizes:
		var size: Array = sizes[part] as Array
		var fallback: String = "S" if part.ends_with("脚") else "P"
		var input: Array = parts.get(part) as Array if parts.get(part) is Array else []
		var rows: Array[Array] = []
		for y: int in range(size[1] as int):
			var input_row: Array = input[y] as Array if y < input.size() and input[y] is Array else []
			var row: Array[String] = []
			for x: int in range(size[0] as int):
				# 許可トークンと色だけを大文字化し、不足・不正画素には部位の既定色を使います。
				var cell: String = JsonValue.text(input_row[x]) if x < input_row.size() else ""
				row.append(cell.to_upper() if cell.to_upper() in ["P", "S"] or hex.search(cell) != null else fallback)
			rows.append(row)
		(result["パーツ"] as Dictionary)[part] = rows
	return result
