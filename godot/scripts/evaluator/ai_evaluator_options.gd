# {
#   責務: [AiEvaluatorOptions: AI評価の入力（チーム・選手パラメータ・比較値・並列数）を検査し、誤りを分類名つきで返します]
#   処理: [1: チーム名を完全一致・部分一致で探す; 2: パラメータ名を正式名か別名から決める; 3: 比較値を整数の範囲で検査する; 4: 並列数を auto か1以上の整数にする]
#   補足: [Python版 scripts/tools/ai_evaluator.py の _find_team・_canonical_parameter・_parse_values・_parse_processes と同じ判定です。例外の代わりに {ok, value, rule, message} の辞書を返します]
# }
class_name AiEvaluatorOptions
extends RefCounted

const STAT_MIN: int = 0
const STAT_MAX: int = 5500


# {
#   責務: [ok_result: 成功の結果の辞書を作ります]
#   処理: [1: ok=true と値を入れる]
#   引数: [value: 成功時の値]
#   戻り値: [Dictionary: ok・value・rule・message]
# }
static func ok_result(value: Variant) -> Dictionary:
	return {"ok": true, "value": value, "rule": "", "message": ""}


# {
#   責務: [fail_result: 失敗の結果の辞書を作ります]
#   処理: [1: ok=false と分類名・理由を入れる]
#   引数: [rule: 安定した分類名; message: 人向けの理由]
#   戻り値: [Dictionary: ok・value・rule・message]
# }
static func fail_result(rule: String, message: String) -> Dictionary:
	return {"ok": false, "value": null, "rule": rule, "message": message}


# {
#   責務: [find_team: チーム名（完全一致、次に部分一致）から評価対象を選びます]
#   処理: [1: 空欄なら指定の位置のチームを返す; 2: 完全一致（大文字小文字を無視）を探す; 3: 部分一致を探す; 4: 見つからなければ unknown-team]
#   引数: [choices: チームの選択データの配列; text: 指定のチーム名; fallback_index: 空欄の時の位置]
#   戻り値: [Dictionary: 成功時は選んだチーム（value）、失敗時は分類名と理由]
# }
static func find_team(choices: Array, text: String, fallback_index: int) -> Dictionary:
	if choices.is_empty():
		return fail_result("unknown-team", "評価できるチームがありません")
	var query: String = text.strip_edges().to_lower()
	if query.is_empty():
		return ok_result(choices[mini(fallback_index, choices.size() - 1)])
	for choice_value: Variant in choices:
		if str((choice_value as Dictionary)["name"]).to_lower() == query:
			return ok_result(choice_value)
	for choice_value: Variant in choices:
		if str((choice_value as Dictionary)["name"]).to_lower().contains(query):
			return ok_result(choice_value)
	return fail_result("unknown-team", "チームが見つかりません: " + text)


# {
#   責務: [canonical_parameter: 選手パラメータの名前（別名も可）を正式名にします]
#   処理: [1: 前後の空白を除く; 2: 正式名と一致するものを探す; 3: 別名と一致するものを探す; 4: 無ければ unknown-parameter]
#   引数: [name: 指定の名前; aliases: 正式名から別名の配列への辞書（TeamContractの player_aliases）]
#   戻り値: [Dictionary: 成功時は正式名（value）、失敗時は分類名と理由]
# }
static func canonical_parameter(name: String, aliases: Dictionary) -> Dictionary:
	var query: String = name.strip_edges()
	for canonical: Variant in aliases.keys():
		if query == str(canonical) or (aliases[canonical] as Array).has(query):
			return ok_result(str(canonical))
	return fail_result("unknown-parameter", "選手パラメータが見つかりません: " + name)


# {
#   責務: [parse_values: 比較値の文字列を、範囲内の整数の配列にします]
#   処理: [1: カンマで分け空欄を除く; 2: 整数にできない値は invalid-value; 3: 0から5500の範囲外は invalid-value; 4: 一つも無ければ invalid-value]
#   引数: [text: --valuesの文字列]
#   戻り値: [Dictionary: 成功時は整数の配列（value）、失敗時は分類名と理由]
# }
static func parse_values(text: String) -> Dictionary:
	var values: Array[int] = []
	for part: String in text.split(","):
		if part.strip_edges().is_empty():
			continue
		if not part.strip_edges().is_valid_int():
			return fail_result("invalid-value", "比較値は整数で指定してください: " + part)
		var number: int = part.strip_edges().to_int()
		if number < STAT_MIN or number > STAT_MAX:
			return fail_result("invalid-value", "比較値は%d～%dで指定してください: %d" % [STAT_MIN, STAT_MAX, number])
		values.append(number)
	if values.is_empty():
		return fail_result("invalid-value", "比較する値を1つ以上指定してください")
	return ok_result(values)


# {
#   責務: [parse_processes: --processesを "auto" か1以上の整数にします]
#   処理: [1: autoはそのまま返す; 2: 整数にできない値は invalid-processes; 3: 1未満は invalid-processes]
#   引数: [text: --processesの文字列]
#   戻り値: [Dictionary: 成功時は "auto" または整数（value）、失敗時は分類名と理由]
# }
static func parse_processes(text: String) -> Dictionary:
	if text == "auto":
		return ok_result("auto")
	if not text.strip_edges().is_valid_int():
		return fail_result("invalid-processes", "--processesは auto か整数で指定してください: " + text)
	var count: int = text.strip_edges().to_int()
	if count < 1:
		return fail_result("invalid-processes", "--processesは1以上で指定してください: " + text)
	return ok_result(count)
