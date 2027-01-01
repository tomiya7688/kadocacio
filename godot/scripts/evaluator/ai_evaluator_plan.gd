# {
#   責務: [AiEvaluatorPlan: 試合を動かさずに、対象・相手・比較値・試合数・仕事の一覧・並列数の計画を作ります]
#   処理: [1: チームとパラメータと比較値と試合数と並列数を検査する; 2: 種と試合の長さ（目標時間）を決める; 3: 比較値ごとに試合の仕事を作る; 4: 要求された並列数をCPU上限で絞り、実際の本数と稼働割合を決める（Python版と同じ式）; 5: 各仕事に稼働割合（cpu_duty_cycle）を入れる]
#   補足: [Python版 _plan と同じ順序で誤りを見つけます。要求された並列数は requested_process_count に、CPU上限で絞った実際の本数は process_count に記録します。本数と稼働割合は LeagueWorkerBudget の式（Python の limited_worker_count・worker_duty_cycle と同じ）で求めます]
# }
class_name AiEvaluatorPlan
extends RefCounted

const MATCH_SECONDS: float = 5400.0
const MIN_EVALUATION_SECONDS: float = 60.0


# {
#   責務: [build: 入力の文字列と選択データから計画を作り、誤りなら分類名つきの辞書を返します]
#   処理: [1: 対象と相手を探す; 2: パラメータ・比較値・試合数・並列数を検査する; 3: 種（seed+試合番号）と目標時間を決める; 4: 比較値ごとに仕事を作る; 5: 並列数とCPUの上限を決める]
#   引数: [request: 入力（team・opponent・parameter・values・matches・game_minutes・full_match・wall_seconds・processes・max_processes・seed・cpu_limit・choices・aliases・cpu_count）]
#   戻り値: [Dictionary: 成功時は計画（ok=true、plan）、失敗時は ok=false・rule・message]
# }
static func build(request: Dictionary) -> Dictionary:
	var choices: Array = request["choices"] as Array
	var target_found: Dictionary = AiEvaluatorOptions.find_team(choices, str(request["team"]), 0)
	if not target_found["ok"]:
		return target_found
	var opponent_found: Dictionary = AiEvaluatorOptions.find_team(choices, str(request["opponent"]), 1)
	if not opponent_found["ok"]:
		return opponent_found
	var parameter_found: Dictionary = AiEvaluatorOptions.canonical_parameter(str(request["parameter"]), request["aliases"] as Dictionary)
	if not parameter_found["ok"]:
		return parameter_found
	var values_found: Dictionary = AiEvaluatorOptions.parse_values(str(request["values"]))
	if not values_found["ok"]:
		return values_found
	var matches: int = TeamEditorNumber.as_int(request["matches"])
	if matches < 1:
		return AiEvaluatorOptions.fail_result("invalid-value", "--matchesは1以上で指定してください: %d" % matches)
	var processes_found: Dictionary = AiEvaluatorOptions.parse_processes(str(request["processes"]))
	if not processes_found["ok"]:
		return processes_found
	var target: Dictionary = target_found["value"] as Dictionary
	var opponent: Dictionary = opponent_found["value"] as Dictionary
	var parameter: String = str(parameter_found["value"])
	var values: Array = values_found["value"] as Array
	var seeds: Array[int] = []
	for index: int in matches:
		seeds.append(TeamEditorNumber.as_int(request["seed"]) + index)
	var full_match: bool = TeamEditorNumber.truthy(request["full_match"])
	var target_game_time: float = -1.0 if full_match else minf(MATCH_SECONDS, maxf(MIN_EVALUATION_SECONDS, TeamEditorNumber.as_float(request["game_minutes"]) * 60.0))
	var wall_seconds: float = TeamEditorNumber.as_float(request["wall_seconds"])
	var jobs: Array = []
	for value: Variant in values:
		var variant: Dictionary = AiEvaluatorVariant.with_parameter(target, parameter, TeamEditorNumber.as_int(value))
		for index: int in seeds.size():
			jobs.append({
				"target": variant, "opponent": opponent, "value": TeamEditorNumber.as_int(value), "seed": seeds[index],
				"target_is_home": index % 2 == 0, "wall_time_limit": maxf(0.0, wall_seconds), "target_game_time": target_game_time,
			})
	var cpu_count: int = TeamEditorNumber.as_int(request["cpu_count"])
	var cpu_limit: int = clampi(TeamEditorNumber.as_int(request["cpu_limit"]), 10, 100)
	var processes: Variant = processes_found["value"]
	var requested: int = 0
	if processes is String:
		requested = maxi(1, mini(maxi(cpu_count - 1, 1), mini(TeamEditorNumber.as_int(request["max_processes"]), jobs.size())))
	else:
		requested = maxi(1, mini(TeamEditorNumber.as_int(processes), mini(TeamEditorNumber.as_int(request["max_processes"]), jobs.size())))
	var process_count: int = LeagueWorkerBudget.limited_worker_count(requested, cpu_limit)
	var duty_cycle: float = LeagueWorkerBudget.worker_duty_cycle(requested, cpu_limit, process_count)
	for job_value: Variant in jobs:
		(job_value as Dictionary)["cpu_duty_cycle"] = duty_cycle
	return {"ok": true, "value": null, "rule": "", "message": "", "plan": {
		"target": target, "opponent": opponent, "parameter": parameter, "values": values, "seeds": seeds,
		"jobs": jobs, "target_game_time": target_game_time, "full_match": full_match,
		"cpu_count": cpu_count, "cpu_limit_percent": cpu_limit,
		"requested_process_count": requested, "process_count": process_count, "duty_cycle": duty_cycle,
		"processes_text": str(request["processes"]),
	}}
