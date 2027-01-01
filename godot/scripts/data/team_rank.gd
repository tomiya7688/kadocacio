class_name TeamRank
extends RefCounted

# {
#   責務: [TeamRank: 能力ランクの計算と、ランクから目標値への換算をPython（team_rating・team_template_profile）と同じ規則で行います]
#   フィールド: []
#   補足: [Nodeを使わない静的関数だけを持ちます。しきい値と分類は契約JSONのrankから読み、Godot側に写しを持ちません。数値文字列の"nan"など、Pythonだけが受理する表記は未対応で、欠けとして0になります]
# }


# {
#   責務: [rank_labels: 目標値の入力で選べるランクの表示名を、上（最も高い）から順に返します]
#   処理: [1: 契約の目標値用のしきい値を読みます; 2: ランク名だけを契約の順序のまま集めます]
#   引数: []
#   戻り値: [PackedStringArray: ランク名の一覧]
# }
static func rank_labels() -> PackedStringArray:
	var labels: PackedStringArray = PackedStringArray()
	for entry: Variant in target_thresholds():
		labels.append(str((entry as Dictionary).get("rank", "E-")))
	return labels


# {
#   責務: [display_thresholds: 能力ランクの表示に使うしきい値を契約から返します]
#   処理: [1: 契約のrankからthresholdsを読みます]
#   引数: []
#   戻り値: [Array: 上から順の{rank, minimum}の辞書の配列]
# }
static func display_thresholds() -> Array:
	return (TeamEditorContract.values()["rank"] as Dictionary)["thresholds"] as Array


# {
#   責務: [target_thresholds: 目標値の換算に使うしきい値を契約から返します]
#   処理: [1: 契約のrankからtarget_thresholdsを読みます]
#   引数: []
#   戻り値: [Array: 上から順の{rank, minimum}の辞書の配列]
# }
static func target_thresholds() -> Array:
	return (TeamEditorContract.values()["rank"] as Dictionary)["target_thresholds"] as Array


# {
#   責務: [categories: 能力の分類（表示名・短い名前・項目名と正準キー）を契約から返します]
#   処理: [1: 契約のrankからcategoriesを読みます]
#   引数: []
#   戻り値: [Array: 分類の辞書の配列（Pythonの TUNER_CATEGORIES と同じ順序と内容）]
# }
static func categories() -> Array:
	return (TeamEditorContract.values()["rank"] as Dictionary)["categories"] as Array


# {
#   責務: [number_or_zero: 数値として解釈できない値を0として扱います（Pythonのnumeric_valueと同じ）]
#   処理: [1: 編集用の数値変換で実数にします; 2: NaNなら0にします]
#   引数: [value: 能力の値、またはしきい値の下限]
#   戻り値: [float: 実数。解釈できなければ0]
# }
static func number_or_zero(value: Variant) -> float:
	var number: float = TeamEditorNumber.to_number(value)
	return 0.0 if is_nan(number) else number


# {
#   責務: [rank_for_average: 平均値を、しきい値の上から最初に届いたランクへ換算します]
#   処理: [1: thresholdsが空なら表示用のしきい値を使います; 2: 上から順に平均値がminimum以上か確かめ、最初に当たったランクを返します; 3: どれにも届かなければE-を返します]
#   引数: [value: 能力の平均値; thresholds: 空なら表示用のしきい値]
#   戻り値: [String: ランク名。しきい値ちょうどは上のランク、届かなければE-]
# }
static func rank_for_average(value: float, thresholds: Array = []) -> String:
	var ordered: Array = thresholds if not thresholds.is_empty() else display_thresholds()
	for entry: Variant in ordered:
		var minimum: float = number_or_zero((entry as Dictionary).get("minimum"))
		if value >= minimum:
			return str((entry as Dictionary).get("rank", "E-"))
	return "E-"


# {
#   責務: [raw_value: 一選手の能力の値を、正準キーを優先して取り出します（無ければ日本語の項目名、どちらも無ければ0）]
#   処理: [1: 正準キーがあればその値; 2: 無ければ項目名の値; 3: 両方無ければ0を返す]
#   引数: [raw: 選手の元の能力の辞書; key: 正準キー; field: 日本語の項目名]
#   戻り値: [float: 数値として解釈した能力の値]
# }
static func raw_value(raw: Dictionary, key: String, field: String) -> float:
	if raw.has(key):
		return number_or_zero(raw[key])
	if raw.has(field):
		return number_or_zero(raw[field])
	return 0.0


# {
#   責務: [category_average: 一つの分類に属する項目の平均を求めます]
#   処理: [1: 項目が無ければ0を返す; 2: 各項目の値を取り出して合計する; 3: 項目数で割る]
#   引数: [raw: 選手の元の能力の辞書; category: 分類の辞書]
#   戻り値: [float: 平均値。欠けた項目は0として数えます]
# }
static func category_average(raw: Dictionary, category: Dictionary) -> float:
	var fields: Array = category.get("fields", []) as Array
	var keys: Array = category.get("keys", []) as Array
	if fields.is_empty():
		return 0.0
	var total: float = 0.0
	for index: int in fields.size():
		var field: String = str(fields[index])
		var key: String = str(keys[index]) if index < keys.size() else field
		total += raw_value(raw, key, field)
	return total / float(fields.size())


# {
#   責務: [compact_text: 一選手の全分類のランクを、短い名前と並べた一行の文字にします]
#   処理: [1: 分類ごとに平均からランクを求める; 2: 短い名前とランクを続けて作る; 3: 二つの空白で連結する]
#   引数: [raw: 選手の元の能力の辞書]
#   戻り値: [String: 例「キD  速E-」の形の文字（Pythonのcompact_entity_grade_textと同じ並び）]
# }
static func compact_text(raw: Dictionary) -> String:
	var text: String = ""
	for index: int in categories().size():
		var entry: Dictionary = categories()[index] as Dictionary
		# 区切りは分類の間だけに入れ、先頭や末尾に余分な空白を残しません。
		if index > 0:
			text += "  "
		text += "%s%s" % [str(entry.get("short", "?")), rank_for_average(category_average(raw, entry))]
	return text


# {
#   責務: [target_for_rank: ランクを目標値（整数）へ換算します]
#   処理: [1: thresholdsが空なら目標値用のしきい値を使う; 2: ランクの下限と一つ上の下限（最上位は能力の上限）の中間を求める; 3: 能力の範囲へ収めてPythonのroundと同じ偶数丸めで整数にする; 4: ランクが無ければ能力の範囲の中央を返す]
#   引数: [rank: ランク名; thresholds: 空なら目標値用のしきい値]
#   戻り値: [int: 目標値（能力の範囲内の整数）]
# }
static func target_for_rank(rank: String, thresholds: Array = []) -> int:
	var entries: Array = thresholds if not thresholds.is_empty() else target_thresholds()
	var stat: Dictionary = TeamEditorContract.values()["stat"] as Dictionary
	var low: float = TeamEditorNumber.as_float(stat["min"])
	var high: float = TeamEditorNumber.as_float(stat["max"])
	for index: int in entries.size():
		var entry: Dictionary = entries[index] as Dictionary
		if str(entry.get("rank")) != rank:
			continue
		var lower: float = number_or_zero(entry.get("minimum", low))
		var upper: float = high if index == 0 else number_or_zero((entries[index - 1] as Dictionary).get("minimum", high))
		return TeamEditorNumber.py_round(clampf((lower + upper) / 2.0, low, high))
	return TeamEditorNumber.py_round((low + high) / 2.0)
