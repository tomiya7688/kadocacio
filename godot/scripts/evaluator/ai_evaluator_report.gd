# {
#   責務: [AiEvaluatorReport: 計画と行から、JSONの報告とCSVの文字列を作ります（書込みは行いません）]
#   補足: [JSONの項目名はPython版 ai_evaluator.py と同じです。kind は measured（実測）に固定し、dry-runの計画だけの結果は CLI 側で planned と書きます]
# }
class_name AiEvaluatorReport
extends RefCounted

const FORMAT_VERSION: int = 1
const FIXED_PHYSICS_DT: float = 0.05
const CSV_EXCLUDED: String = "average_command_counts"


# {
#   責務: [build: 実測の報告の辞書を作ります]
#   処理: [1: 計画の項目（対象・相手・パラメータ・値・試合数・並列数・CPU）を入れる; 2: 比較値ごとの要約と試合の行を入れる; 3: 実測・途中打ち切りの数を入れる]
#   引数: [plan: AiEvaluatorPlan.buildのplan; rows: 試合の行; grouped: 比較値ごとの要約; options: 入力の値（full_match・game_minutes・wall_seconds・parameter）; created_at: 作成時刻の文字列]
#   戻り値: [Dictionary: 報告（JSONに書ける形）]
# }
static func build(plan: Dictionary, rows: Array, grouped: Dictionary, options: Dictionary, created_at: String) -> Dictionary:
	var full_match: bool = TeamEditorNumber.truthy(plan["full_match"])
	var wall_seconds: float = TeamEditorNumber.as_float(options["wall_seconds"])
	var truncated: int = 0
	for row_value: Variant in rows:
		if str((row_value as Dictionary)["status"]) != "measured":
			truncated += 1
	return {
		"format_version": FORMAT_VERSION,
		"engine": "godot",
		"kind": "measured",
		"created_at": created_at,
		"target_team": str((plan["target"] as Dictionary)["name"]),
		"opponent_team": str((plan["opponent"] as Dictionary)["name"]),
		"parameter": str(options["parameter"]),
		"canonical_parameter": str(plan["parameter"]),
		"values": plan["values"],
		"matches_per_value": (plan["seeds"] as Array).size(),
		"full_match": full_match,
		"target_game_minutes": 90 if full_match else TeamEditorNumber.as_float(options["game_minutes"]),
		"wall_time_limit_per_match": null if wall_seconds <= 0.0 else wall_seconds,
		"cpu_count": TeamEditorNumber.as_int(plan["cpu_count"]),
		"requested_process_count": TeamEditorNumber.as_int(plan["requested_process_count"]),
		"process_count": TeamEditorNumber.as_int(plan["process_count"]),
		"process_note": "process_count は実際に計算に使った子プロセスの本数です（1なら同じプロセス内で1件ずつ）。requested_process_count は要求された本数、cpu_limit_percent と worker_duty_cycle で CPU 上限を掛けます",
		"cpu_limit_percent": TeamEditorNumber.as_int(plan["cpu_limit_percent"]),
		"worker_duty_cycle": TeamEditorNumber.as_float(plan["duty_cycle"]),
		"fixed_physics_dt": FIXED_PHYSICS_DT,
		"truncated_matches": truncated,
		"measured_matches": rows.size() - truncated,
		"summary": grouped,
		"matches": rows,
	}


# {
#   責務: [csv_text: 比較値ごとの要約をCSVの文字列にします（BOM付き、改行はCRLF）]
#   処理: [1: 先頭行に parameter_value と要約の項目名（行動の平均回数を除く）を書く; 2: 比較値ごとに一行ずつ書く; 3: BOMを先頭に付ける]
#   引数: [grouped: 比較値ごとの要約; values: 比較値の配列]
#   戻り値: [String: CSVの中身]
# }
static func csv_text(grouped: Dictionary, values: Array) -> String:
	var fields: Array[String] = ["parameter_value"]
	var first: Dictionary = grouped[str(TeamEditorNumber.as_int(values[0]))] as Dictionary
	for key: Variant in first.keys():
		if str(key) != CSV_EXCLUDED:
			fields.append(str(key))
	var lines: Array[String] = [",".join(fields)]
	for value: Variant in values:
		var summary: Dictionary = grouped[str(TeamEditorNumber.as_int(value))] as Dictionary
		var cells: Array[String] = [str(TeamEditorNumber.as_int(value))]
		for field: String in fields.slice(1):
			cells.append(_cell(summary[field]))
		lines.append(",".join(cells))
	return "\ufeff" + "\r\n".join(lines) + "\r\n"


# {
#   責務: [_cell: CSVの一つの値を文字列にします（整数はそのまま、小数は桁を保つ）]
#   処理: [1: 整数ならそのまま; 2: 小数なら有効桁を保った文字列にする]
#   引数: [value: 書く値]
#   戻り値: [String: CSVの一つの値]
# }
static func _cell(value: Variant) -> String:
	if value is int:
		return str(value)
	return str(TeamEditorNumber.as_float(value))
