# {
#   責務: [AiEvaluatorCli: 引数を読み、描画なしの試合で選手パラメータの差を比べ、JSONとCSVを書いて終了コードでプロセスを終えます]
#   処理: [1: 引数を解釈する（誤りは2）; 2: 対象・相手・パラメータ・比較値・並列数を検査して計画を作る（誤りは2）; 3: dry-runなら計画だけを表示する; 4: 仕事を本数と稼働割合で動かし、比較値ごとに集計して報告を作る; 5: 重ならない名前でJSONとCSVを書く; 6: 結果を表示して終了コードを返す]
#   補足: [使い方: godot --headless --path godot --script res://scripts/evaluator/ai_evaluator_cli.gd -- --team 名前 --opponent 名前 --parameter インテリジェンス --values 0,2750,5500 [--matches 2] [--full-match] [--wall-seconds 秒] [--json] [--dry-run]。--wall-secondsの既定は30秒（--full-match時は0=無制限）。終了コード: 0=成功・dry-run、2=入力の誤り、3=実行・保存の失敗。既存のファイルは上書きしません]
# }
extends SceneTree

const COMMAND: String = "ai-evaluator"
const FLAGS: PackedStringArray = ["json", "dry-run", "debug", "full-match"]
const OPTIONS: PackedStringArray = [
	"team", "opponent", "parameter", "values", "matches", "game-minutes", "wall-seconds",
	"processes", "max-processes", "cpu-limit", "seed", "output-dir",
]


# {
#   責務: [_init: 引数から評価を実行し、終了コードでプロセスを終えます]
#   処理: [1: 引数を解釈する; 2: 実行して結果を表示する; 3: 終了コードを返す]
#   引数: []
#   戻り値: [void: 終了コードでプロセスを終えます]
#   副作用: [通常実行は試合を計算し、保存先フォルダにJSONとCSVを書きます（dry-runは書きません）]
# }
func _init() -> void:
	quit(run(OS.get_cmdline_user_args()))


# {
#   責務: [run: 引数の配列から評価を行い、終了コードを返します]
#   処理: [1: 引数を解釈する（誤りは2）; 2: 計画を作る（誤りは2）; 3: dry-runなら計画だけ表示して0; 4: 評価を行い保存する（失敗は3）; 5: 結果を表示する]
#   引数: [args: CLI引数（「--」より後ろ）]
#   戻り値: [int: 0は成功、2は入力の誤り、3は実行・保存の失敗]
# }
static func run(args: PackedStringArray) -> int:
	var parsed: CliOptions = CliOptions.parse(args, FLAGS, OPTIONS)
	var json_mode: bool = parsed.has("json")
	if not parsed.error.is_empty():
		return _show(_failure("invalid-usage", CliExitCode.USAGE, parsed.error), json_mode)
	var numbers: Dictionary = _numbers(parsed)
	if not numbers["ok"]:
		return _show(_failure("invalid-value", CliExitCode.USAGE, str(numbers["message"])), json_mode)
	var choices: Array = AiEvaluatorTeams.team_choices()
	var request: Dictionary = _request(parsed, numbers, choices)
	var planned: Dictionary = AiEvaluatorPlan.build(request)
	if not planned["ok"]:
		return _show(_failure(str(planned["rule"]), CliExitCode.USAGE, str(planned["message"])), json_mode)
	var plan: Dictionary = planned["plan"] as Dictionary
	var output_dir: String = _output_dir(parsed)
	var stem: String = "ai_evaluation_" + _timestamp()
	if parsed.has("dry-run"):
		return _show(_dry_run(plan, output_dir, stem), json_mode)
	return _execute(plan, numbers, parsed, output_dir, stem, json_mode)


# {
#   責務: [_execute: 計画どおりに仕事を動かし、集計したJSONとCSVを重ならない名前で書きます]
#   処理: [1: 仕事を本数（CPU上限で絞った後）と稼働割合で動かす; 2: 行の誤りを実行失敗にする; 3: 実際の本数と代替の説明を計画と警告に入れる; 4: 集計と報告を作る; 5: 保存先を作り、JSONとCSVを書く; 6: 成功の結果を表示する]
#   引数: [plan: 計画; numbers: 検査済みの数値; parsed: 解釈済みの引数; output_dir: 保存先; stem: 名前の基; json_mode: JSON表示か]
#   戻り値: [int: 終了コード]
#   副作用: [試合を計算し、保存先フォルダの作成とJSON・CSVの書込みを行います。代替へ落ちた時は標準エラーへ一行書きます]
# }
static func _execute(plan: Dictionary, numbers: Dictionary, parsed: CliOptions, output_dir: String, stem: String, json_mode: bool) -> int:
	var outcome: Dictionary = AiEvaluatorJobRunner.run_all(plan["jobs"] as Array, TeamEditorNumber.as_int(plan["process_count"]), TeamEditorNumber.as_float(plan["duty_cycle"]))
	var rows: Array = outcome["rows"] as Array
	var warnings: Array = _notice_warnings(str(outcome["notice"]))
	var actual_plan: Dictionary = plan.duplicate()
	actual_plan["process_count"] = outcome["process_count"]
	for row_value: Variant in rows:
		var row: Dictionary = row_value as Dictionary
		if row.has("error"):
			return _show(_failure("kernel-rejected", CliExitCode.EXECUTION, str(row["error"])), json_mode)
	var values: Array = plan["values"] as Array
	var grouped: Dictionary = AiEvaluatorAggregate.grouped(rows, values)
	var options: Dictionary = {"parameter": parsed.text("parameter", "インテリジェンス"),
		"game_minutes": numbers["game_minutes"], "wall_seconds": numbers["wall_seconds"]}
	var report: Dictionary = AiEvaluatorReport.build(actual_plan, rows, grouped, options, _created_at())
	var paths: Dictionary = CliOutputFiles.free_pair(output_dir, stem)
	var mkdir_error: Error = DirAccess.make_dir_recursive_absolute(output_dir)
	if mkdir_error != OK:
		return _show(_failure("io-error", CliExitCode.EXECUTION, "保存先を作れません: " + output_dir), json_mode)
	var write_error: Error = CliOutputFiles.write_pair(str(paths["json"]), JSON.stringify(report, "  "),
		str(paths["csv"]), AiEvaluatorReport.csv_text(grouped, values))
	if write_error != OK:
		return _show(_failure("io-error", CliExitCode.EXECUTION, "JSONとCSVを書けません（既存の同名ファイルは上書きしません）: %s" % error_string(write_error)), json_mode)
	var summary: Dictionary = {
		"message": "AI評価が終わりました", "dry_run": false, "changed": 2,
		"target_team": report["target_team"], "parameter": report["parameter"], "values": values,
		"matches_per_value": report["matches_per_value"], "measured_matches": report["measured_matches"],
		"truncated_matches": report["truncated_matches"], "process_count": report["process_count"],
		"json_path": paths["json"], "csv_path": paths["csv"],
	}
	var artifacts: Array = [{"path": paths["json"], "action": "modified"}, {"path": paths["csv"], "action": "modified"}]
	var result: Dictionary = CliResult.make(COMMAND, CliExitCode.SUCCESS, summary, warnings, [], artifacts)
	CliConsole.emit(result, json_mode)
	return CliExitCode.SUCCESS


# {
#   責務: [_notice_warnings: 子プロセスを起動できず同じプロセス内で計算した時に、警告の一件を作り、標準エラーにも書きます]
#   処理: [1: 説明が空なら警告なし; 2: 説明があれば警告の一件を作り、標準エラーへ一行書く; 3: 警告の配列を返す]
#   引数: [notice: 代替へ落ちた時の説明（無ければ空文字）]
#   戻り値: [Array: 警告の配列（無ければ空）]
#   副作用: [代替へ落ちた時は標準エラーへ一行書きます]
# }
static func _notice_warnings(notice: String) -> Array:
	if notice.is_empty():
		return []
	printerr("注意: " + notice)
	return [CliResult.issue("execution", "--processes", "process-fallback", notice)]


# {
#   責務: [_dry_run: 試合を動かさず、計画と予定の保存先だけを表示する結果を作ります]
#   処理: [1: 計画の要約（実測ではなく予定の値であることを planned で示す）を作る; 2: 重ならない予定の名前を決める（作らない）; 3: 書かない旨の警告を付ける]
#   引数: [plan: 計画; output_dir: 保存先; stem: 名前の基]
#   戻り値: [Dictionary: CliResultの辞書（終了コード0）]
# }
static func _dry_run(plan: Dictionary, output_dir: String, stem: String) -> Dictionary:
	var paths: Dictionary = CliOutputFiles.free_pair(output_dir, stem)
	var summary: Dictionary = {
		"message": "AI評価の計画のみ（試合は動かさず、ファイルも書きません）", "dry_run": true, "changed": 0,
		"kind": "planned", "target_team": (plan["target"] as Dictionary)["name"], "opponent_team": (plan["opponent"] as Dictionary)["name"],
		"parameter": plan["parameter"], "values": plan["values"], "matches_per_value": (plan["seeds"] as Array).size(),
		"jobs": (plan["jobs"] as Array).size(), "requested_process_count": plan["requested_process_count"],
		"process_count": plan["process_count"], "cpu_limit_percent": plan["cpu_limit_percent"],
	}
	var warnings: Array = [CliResult.issue("output", output_dir, "dry-run-no-output", "dry-runのためJSONとCSVは書きません")]
	var artifacts: Array = [{"path": paths["json"], "action": "would_modify"}, {"path": paths["csv"], "action": "would_modify"}]
	return CliResult.make(COMMAND, CliExitCode.SUCCESS, summary, warnings, [], artifacts)


# {
#   責務: [_numbers: 整数・小数の引数を読み、誤りなら理由を返します]
#   処理: [1: --matches・--seed・--max-processes・--cpu-limitを整数として読む; 2: --game-minutesを小数として読む（既定15）; 3: --wall-secondsを小数として読む（既定は--full-match時0＝無制限、それ以外30）; 4: 誤りは invalid-value にする]
#   引数: [parsed: 解釈済みの引数]
#   戻り値: [Dictionary: ok（真偽）・message・matches・seed・max_processes・cpu_limit・game_minutes・wall_seconds]
# }
static func _numbers(parsed: CliOptions) -> Dictionary:
	var result: Dictionary = {"ok": true, "message": ""}
	var integers: Dictionary = {"matches": ["matches", "2"], "seed": ["seed", "72401"], "max_processes": ["max-processes", "8"], "cpu_limit": ["cpu-limit", "100"]}
	for key: String in integers:
		var option: Array = integers[key] as Array
		var text: String = parsed.text(str(option[0]), str(option[1]))
		if not text.strip_edges().is_valid_int():
			return {"ok": false, "message": "--%s は整数で指定してください: %s" % [str(option[0]), text]}
		result[key] = text.strip_edges().to_int()
	for key: String in ["game_minutes", "wall_seconds"]:
		var option_name: String = key.replace("_", "-")
		var fallback: String = "15"
		if key == "wall_seconds":
			fallback = "0" if parsed.has("full-match") else "30"
		var decimal: String = parsed.text(option_name, fallback)
		if not decimal.strip_edges().is_valid_float():
			return {"ok": false, "message": "--%s は数字で指定してください: %s" % [option_name, decimal]}
		result[key] = decimal.strip_edges().to_float()
	return result


# {
#   責務: [_request: 解釈済みの引数と検査済みの数値から、計画への入力の辞書を作ります]
#   処理: [1: 文字列の項目を既定値つきで入れる; 2: 数値の項目を入れる; 3: チームの一覧と別名の辞書を入れる; 4: CPUの数を入れる]
#   引数: [parsed: 解釈済みの引数; numbers: 検査済みの数値; choices: チームの選択データの配列]
#   戻り値: [Dictionary: AiEvaluatorPlan.buildの入力]
# }
static func _request(parsed: CliOptions, numbers: Dictionary, choices: Array) -> Dictionary:
	var aliases: Dictionary = TeamContract.values()["player_aliases"] as Dictionary
	return {
		"choices": choices, "aliases": aliases, "cpu_count": OS.get_processor_count(),
		"team": parsed.text("team", ""), "opponent": parsed.text("opponent", ""),
		"parameter": parsed.text("parameter", "インテリジェンス"), "values": parsed.text("values", "0,2750,5500"),
		"matches": numbers["matches"], "game_minutes": numbers["game_minutes"], "full_match": parsed.has("full-match"),
		"wall_seconds": numbers["wall_seconds"], "processes": parsed.text("processes", "1"),
		"max_processes": numbers["max_processes"], "cpu_limit": numbers["cpu_limit"], "seed": numbers["seed"],
	}


# {
#   責務: [_output_dir: 保存先フォルダを決めます（--output-dirの指定、無ければ利用者データの中）]
#   処理: [1: --output-dirがあればそれを使う; 2: 無ければ利用者データの ai_evaluation を使う]
#   引数: [parsed: 解釈済みの引数]
#   戻り値: [String: 保存先フォルダの絶対パス]
# }
static func _output_dir(parsed: CliOptions) -> String:
	var configured: String = parsed.text("output-dir", "")
	if not configured.is_empty():
		return configured
	return MigrationPaths.user_root().path_join("logs").path_join("ai_evaluation")


# {
#   責務: [_failure: 入力・実行の失敗を、Python版と同じ形の結果にまとめます]
#   処理: [1: 終了コードから要約の文言を選ぶ; 2: 分類名と理由を一件のエラーにする（引数の誤りは argument、それ以外は file）]
#   引数: [rule: 分類名; code: 終了コード; reason: 理由]
#   戻り値: [Dictionary: CliResultの辞書]
# }
static func _failure(rule: String, code: int, reason: String) -> Dictionary:
	var messages: Dictionary = {CliExitCode.USAGE: "入力に誤りがあります", CliExitCode.VALIDATION: "入力データが不正です"}
	var target: String = "argument" if code == CliExitCode.USAGE else "file"
	var summary: Dictionary = {"message": messages.get(code, "AI評価を実行できませんでした"), "dry_run": false, "changed": 0}
	return CliResult.make(COMMAND, code, summary, [], [CliResult.issue(target, "", rule, reason)], [])


# {
#   責務: [_show: 結果を表示して終了コードを返します]
#   処理: [1: 結果の辞書を表示する; 2: 終了コードを返す]
#   引数: [result: CliResultの辞書; json_mode: JSONで出すか]
#   戻り値: [int: 終了コード]
# }
static func _show(result: Dictionary, json_mode: bool) -> int:
	CliConsole.emit(result, json_mode)
	return TeamEditorNumber.as_int(result["exit_code"])


# {
#   責務: [_timestamp: 出力名に使う秒単位の時刻（YYYYMMDD_HHMMSS）を返します]
#   処理: [1: 現在時刻を辞書で取る; 2: 桁を揃えて並べる]
#   引数: []
#   戻り値: [String: 時刻の名前]
# }
static func _timestamp() -> String:
	var now: Dictionary = Time.get_datetime_dict_from_system()
	return "%04d%02d%02d_%02d%02d%02d" % [now["year"], now["month"], now["day"], now["hour"], now["minute"], now["second"]]


# {
#   責務: [_created_at: 報告の作成時刻を ISO 形式の文字列にします]
#   処理: [1: 現在時刻を辞書で取る; 2: 秒までの形式にする]
#   引数: []
#   戻り値: [String: 作成時刻]
# }
static func _created_at() -> String:
	var now: Dictionary = Time.get_datetime_dict_from_system()
	return "%04d-%02d-%02dT%02d:%02d:%02d" % [now["year"], now["month"], now["day"], now["hour"], now["minute"], now["second"]]
