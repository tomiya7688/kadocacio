# {
#   責務: [AiEvaluatorVariant: 評価対象のチームの選手パラメータを一つ書き換えた複製を作ります]
#   補足: [Python版 _with_parameter と同じ規則です。値は0から5500の範囲に収め、四捨五入した整数の文字列で記録します。元のチームは変えません]
# }
class_name AiEvaluatorVariant
extends RefCounted


# {
#   責務: [with_parameter: 先発と控えの全選手の指定パラメータを書き換えたチームの複製を返します]
#   処理: [1: チームを深く複製する; 2: 先発と控えの生データに値を入れる（範囲内・四捨五入・文字列）; 3: 名前に「[パラメータ=値]」を付ける]
#   引数: [choice: 元のチームの選択データ; parameter: 正式名の選手パラメータ; value: 比較値（整数）]
#   戻り値: [Dictionary: 複製したチームの選択データ]
# }
static func with_parameter(choice: Dictionary, parameter: String, value: int) -> Dictionary:
	var changed: Dictionary = choice.duplicate(true)
	var clamped: int = TeamEditorNumber.as_int(round(clampf(TeamEditorNumber.as_float(value), TeamEditorNumber.as_float(AiEvaluatorOptions.STAT_MIN), TeamEditorNumber.as_float(AiEvaluatorOptions.STAT_MAX))))
	for list_key: String in ["starters", "bench"]:
		for record_value: Variant in changed.get(list_key, []) as Array:
			var record: Dictionary = record_value as Dictionary
			(record["raw"] as Dictionary)[parameter] = str(clamped)
	changed["name"] = "%s [%s=%d]" % [str(choice["name"]), parameter, value]
	return changed
