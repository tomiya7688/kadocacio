# {
#   責務: [AiEvaluatorAggregate: 試合の行を比較値ごとにまとめ、平均・完走数・平均の所要時間・行動の平均回数を作ります]
#   補足: [Python版 _aggregate と同じ項目です。平均は行数で割り、行動の平均回数は多い順（同数は名前順）に並べます]
# }
class_name AiEvaluatorAggregate
extends RefCounted

const NUMERIC_KEYS: Array[String] = [
	"goals_for", "goals_against", "shots_for", "shots_against", "possession_share", "remaining_stamina",
	"action_diversity", "active_ratio", "average_nearest_teammate_distance", "crowded_player_ratio",
	"average_team_width", "average_distance_to_ball", "takeaways", "turnovers",
]


# {
#   責務: [aggregate: 一つの比較値の行をまとめた要約の辞書を作ります]
#   処理: [1: 数値の項目の平均を行数で割って作る（欠けた項目は0）; 2: 完走数・評価した試合数・平均の所要時間を入れる; 3: 行動の回数の平均を多い順に並べる]
#   引数: [rows: 同じ比較値の試合の行の配列（空なら空の辞書）]
#   戻り値: [Dictionary: 平均の項目・completed_matches・evaluated_matches・average_runtime_seconds・average_command_counts・measured_matches・truncated_matches]
# }
static func aggregate(rows: Array) -> Dictionary:
	if rows.is_empty():
		return {}
	var summary: Dictionary = {}
	for key: String in NUMERIC_KEYS:
		var total: float = 0.0
		for row_value: Variant in rows:
			total += TeamEditorNumber.as_float(((row_value as Dictionary)["metrics"] as Dictionary).get(key, 0.0))
		summary[key] = total / TeamEditorNumber.as_float(rows.size())
	var completed: int = 0
	var measured: int = 0
	var runtime_total: float = 0.0
	var command_totals: Dictionary = {}
	for row_value: Variant in rows:
		var row: Dictionary = row_value as Dictionary
		var simulation: Dictionary = row["simulation"] as Dictionary
		if TeamEditorNumber.truthy(simulation["fulltime"]):
			completed += 1
		if str(row["status"]) == "measured":
			measured += 1
		runtime_total += TeamEditorNumber.as_float(simulation["elapsed_seconds"])
		var counts: Dictionary = (row["metrics"] as Dictionary).get("command_counts", {}) as Dictionary
		for name: Variant in counts.keys():
			command_totals[name] = TeamEditorNumber.as_float(command_totals.get(name, 0.0)) + TeamEditorNumber.as_float(counts[name])
	summary["completed_matches"] = completed
	summary["evaluated_matches"] = rows.size()
	summary["measured_matches"] = measured
	summary["truncated_matches"] = rows.size() - measured
	summary["average_runtime_seconds"] = runtime_total / TeamEditorNumber.as_float(rows.size())
	var averages: Dictionary = {}
	for name: Variant in command_totals.keys():
		averages[name] = TeamEditorNumber.as_float(command_totals[name]) / TeamEditorNumber.as_float(rows.size())
	summary["average_command_counts"] = _sorted_averages(averages)
	return summary


# {
#   責務: [_sorted_averages: 行動の平均回数を多い順（同数は名前順）に並べた辞書にします]
#   処理: [1: 名前の一覧を作る; 2: 平均の多い順、同数なら名前の昇順に並べる; 3: 並んだ順に辞書へ入れる]
#   引数: [averages: 行動名から平均回数の辞書]
#   戻り値: [Dictionary: 並べ直した辞書]
# }
static func _sorted_averages(averages: Dictionary) -> Dictionary:
	var names: Array = averages.keys()
	names.sort_custom(func(left: Variant, right: Variant) -> bool:
		if TeamEditorNumber.as_float(averages[left]) != TeamEditorNumber.as_float(averages[right]):
			return TeamEditorNumber.as_float(averages[left]) > TeamEditorNumber.as_float(averages[right])
		return str(left) < str(right))
	var sorted: Dictionary = {}
	for name: Variant in names:
		sorted[name] = averages[name]
	return sorted


# {
#   責務: [grouped: 比較値ごとの要約を、値の文字列（キー）の辞書にまとめます]
#   処理: [1: 比較値の順に、その値の行だけを集める; 2: 値の文字列をキーにして要約を入れる]
#   引数: [rows: 全試合の行; values: 比較値の配列]
#   戻り値: [Dictionary: 値の文字列から要約の辞書]
# }
static func grouped(rows: Array, values: Array) -> Dictionary:
	var result: Dictionary = {}
	for value: Variant in values:
		var matching: Array = []
		for row_value: Variant in rows:
			if TeamEditorNumber.as_int((row_value as Dictionary)["value"]) == TeamEditorNumber.as_int(value):
				matching.append(row_value)
		result[str(TeamEditorNumber.as_int(value))] = aggregate(matching)
	return result
