# {
#   責務: [LeagueEvaluatorCli: 実際の試合でリーグを放置運転し、日程・順位・試合の記録をフォルダへ書く開発者CLIの入口です。Python版 developer_league_evaluator.py の Godot 版にあたります]
#   処理: [1: 引数を解釈する（誤りは2）; 2: テンプレート一覧なら表示して終える; 3: 再開か新規かを決め、設定と保存先を検査する; 4: dry-runなら計画だけ表示する; 5: 評価を実行し、結果を表示して --output があれば結果JSONを書く; 6: 終了コードを返す]
#   補足: [使い方: godot --headless --path godot --script res://scripts/evaluator/league_evaluator_cli.gd -- --leagues all --hours 0 --seasons 1 [--json] [--dry-run] [--resume <フォルダ>]。終了コード: 0=成功・dry-run、1=入力データの不正（チェックポイントが壊れている）、2=入力の誤り、3=実行・保存の失敗、4=一部を書いた後の失敗・中断]
# }
extends SceneTree

const COMMAND: String = LeagueEvalOptions.COMMAND
const DEVELOPMENT_EVALUATION_DIR_NAME: String = "development_evaluation"


# {
#   責務: [_init: 引数から評価を実行し、終了コードでプロセスを終えます]
#   処理: [1: 利用者の引数を取る; 2: run で実行して終了コードを得る; 3: その終了コードで終える]
#   引数: []
#   戻り値: [void: 終了コードでプロセスを終えます]
#   副作用: [保存先フォルダに評価の記録を書きます（dry-runと一覧は書きません）]
# }
func _init() -> void:
	quit(run(OS.get_cmdline_user_args()))


# {
#   責務: [run: 引数の配列から評価を行い、終了コードを返します]
#   処理: [1: 引数を解釈する（誤りは2）; 2: 一覧なら表示する; 3: 数値・並列・品質を検査する; 4: 再開か新規かで設定と保存先を決める（誤りは1か2）; 5: 出力先の誤りを2にする; 6: dry-runは計画を表示する; 7: 実行し、結果を表示して --output を書く]
#   引数: [args: CLI引数（「--」より後ろ）]
#   戻り値: [int: 0は成功、1は入力データの不正、2は入力の誤り、3は実行・保存の失敗、4は一部の結果を書いた後の失敗・中断]
# }
static func run(args: PackedStringArray) -> int:
	var parsed: CliOptions = CliOptions.parse(args, LeagueEvalOptions.FLAGS, LeagueEvalOptions.OPTIONS)
	var json_mode: bool = parsed.has("json")
	if not parsed.error.is_empty():
		return _show(_failure("invalid-usage", CliExitCode.USAGE, parsed.error), json_mode)
	if parsed.has("list-templates"):
		return _list_templates(json_mode)
	var numbers: Dictionary = LeagueEvalOptions.parse_numbers(parsed)
	if not numbers["ok"]:
		return _show(_failure("invalid-value", CliExitCode.USAGE, str(numbers["message"])), json_mode)
	var processes_problem: String = LeagueEvalOptions.check_processes(parsed.text("processes", ""))
	if not processes_problem.is_empty():
		return _show(_failure("invalid-processes", CliExitCode.USAGE, processes_problem), json_mode)
	if parsed.has("quality") and not LeagueEvalOptions.is_known_quality(parsed.text("quality", "")):
		return _show(_failure("invalid-value", CliExitCode.USAGE, "--quality は ULTRA_PRECISE / PRECISE / NORMAL / LIGHT のいずれかです: " + parsed.text("quality", "")), json_mode)
	var locations: LeagueEditorLocations = _locations()
	var output_dir: String = ""
	var checkpoint: Dictionary = {}
	var config: Dictionary = {}
	if parsed.has("resume"):
		var resumed: Dictionary = _resume_payload(parsed.text("resume", ""))
		if not resumed["ok"]:
			return _show(_failure(str(resumed["rule"]), JsonValue.integer(resumed["code"]), str(resumed["message"])), json_mode)
		output_dir = str(resumed["folder"])
		checkpoint = resumed["payload"] as Dictionary
		config = LeagueEvalOptions.resume_config(checkpoint["config"] as Dictionary, parsed, numbers)
	else:
		output_dir = _new_output_dir(parsed)
		var planned: Dictionary = _new_config(parsed, numbers, locations)
		if not planned["ok"]:
			return _show(_failure(str(planned["rule"]), CliExitCode.USAGE, str(planned["message"])), json_mode)
		config = planned["config"] as Dictionary
	var checkpoint_path: String = output_dir.path_join("checkpoint.json")
	var issue: Dictionary = _output_issue(parsed)
	if not issue.is_empty():
		return _show(_failure(str(issue["rule"]), CliExitCode.USAGE, str(issue["reason"])), json_mode)
	var conflict: String = _output_conflict(parsed, output_dir, checkpoint_path)
	if not conflict.is_empty():
		return _show(_failure("output-conflicts", CliExitCode.USAGE, "変更対象と重なります: " + conflict), json_mode)
	if parsed.has("dry-run"):
		return _show(_plan_result(output_dir, config, checkpoint_path, parsed.text("output", ""), not checkpoint.is_empty()), json_mode)
	var result: Dictionary = _run_result(output_dir, config, checkpoint, json_mode, locations)
	if parsed.has("output"):
		result = _write_output(parsed.text("output", ""), result)
	if json_mode:
		CliConsole.emit(result, true)
	else:
		_print_text_tail(result)
	return result["exit_code"] as int


# {
#   責務: [_new_config: 新規の評価の設定を、テンプレートとリーグ名を検査して作ります]
#   処理: [1: テンプレートIDを決めて既知か見る; 2: リーグ名を分けて検査する; 3: 既定値つきの設定を作る]
#   引数: [parsed: 解釈済みの引数; numbers: 数値の検査結果; locations: 既定の場所]
#   戻り値: [Dictionary: ok・config（設定）または rule・message（誤り）]
# }
static func _new_config(parsed: CliOptions, numbers: Dictionary, locations: LeagueEditorLocations) -> Dictionary:
	var template_id: String = parsed.text("template", LeagueEvalOptions.DEFAULT_TEMPLATE)
	var known: bool = false
	for entry_value: Variant in _template_entries(locations):
		if str((entry_value as Dictionary).get("id", "")) == template_id:
			known = true
	if not known:
		return {"ok": false, "rule": "unknown-template", "message": "リーグテンプレートが見つかりません: " + template_id}
	var leagues: Array = LeagueEvalOptions.leagues_from(parsed.text("leagues", "all"))
	if leagues != ["all"] and not leagues.is_empty():
		var names: Array = []
		var competition: Dictionary = _competition(template_id, locations)
		for entry_value: Variant in competition.get("リーグ一覧", []) as Array:
			names.append(str((entry_value as Dictionary).get("リーグ名", "")))
		var unknown: Array = []
		for name: Variant in leagues:
			if not names.has(str(name)):
				unknown.append(str(name))
		if not unknown.is_empty():
			return {"ok": false, "rule": "unknown-league", "message": "リーグが見つかりません: " + ", ".join(PackedStringArray(unknown))}
	if leagues.is_empty():
		leagues = ["all"]
	return {"ok": true, "config": LeagueEvalOptions.new_config(parsed, numbers, template_id, leagues)}


# {
#   責務: [_resume_payload: 再開元のチェックポイントを読み、保存フォルダと内容を返します]
#   処理: [1: 指定がチェックポイントか親フォルダかを決める; 2: 無ければ入力の誤り（2）にする; 3: JSONを読み、設定を持つ辞書か確かめる（壊れていれば1）]
#   引数: [path: --resume の値]
#   戻り値: [Dictionary: ok・folder・payload（成功時）または rule・code・message（誤り時）]
# }
static func _resume_payload(path: String) -> Dictionary:
	var checkpoint_path: String = path if path.get_file().to_lower() == "checkpoint.json" else path.path_join("checkpoint.json")
	if not FileAccess.file_exists(checkpoint_path):
		return {"ok": false, "rule": "resume-not-found", "code": CliExitCode.USAGE, "message": "再開するチェックポイントがありません: " + checkpoint_path}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(checkpoint_path))
	if not parsed is Dictionary:
		return {"ok": false, "rule": "invalid-json", "code": CliExitCode.VALIDATION, "message": "チェックポイントのJSONを読めません: " + checkpoint_path}
	var payload: Dictionary = parsed as Dictionary
	if not payload.get("config") is Dictionary:
		return {"ok": false, "rule": "invalid-data", "code": CliExitCode.VALIDATION, "message": "有効な評価チェックポイントではありません"}
	return {"ok": true, "folder": checkpoint_path.get_base_dir(), "payload": payload}


# {
#   責務: [_new_output_dir: 新規評価の保存先を決めます（作らない。dry-runでも使うため）]
#   処理: [1: --output-dir か既定の開発用フォルダを基にする; 2: 名前（--output-name か日時）から使えない文字を外す; 3: 既存と重ならない名前を連番で選ぶ]
#   引数: [parsed: 解釈済みの引数]
#   戻り値: [String: 保存先フォルダの絶対パス（まだ作っていない）]
# }
static func _new_output_dir(parsed: CliOptions) -> String:
	var base: String = parsed.text("output-dir", "")
	if base.is_empty():
		base = MigrationPaths.user_root().path_join("logs").path_join(DEVELOPMENT_EVALUATION_DIR_NAME)
	var stamp: String = _timestamp_name()
	var stem: String = parsed.text("output-name", stamp).strip_edges()
	var safe: String = ""
	for character: String in stem:
		safe += "_" if "<>:\"/\\|?*".contains(character) else character
	safe = safe.strip_edges().trim_prefix(".").trim_suffix(".").strip_edges()
	var output: String = base.path_join(safe if not safe.is_empty() else stamp)
	var candidate: String = output
	var suffix: int = 2
	while DirAccess.dir_exists_absolute(candidate) or FileAccess.file_exists(candidate):
		candidate = output + "_%d" % suffix
		suffix += 1
	return candidate


# {
#   責務: [_output_issue: --output の指定が書けるかを、評価を始める前に確かめます]
#   処理: [1: フォルダ指定は誤り; 2: 上書き指定の無い既存ファイルは誤り]
#   引数: [parsed: 解釈済みの引数]
#   戻り値: [Dictionary: 問題があれば rule・reason、無ければ空]
# }
static func _output_issue(parsed: CliOptions) -> Dictionary:
	if not parsed.has("output"):
		return {}
	var path: String = _absolute(parsed.text("output", ""))
	if DirAccess.dir_exists_absolute(path):
		return {"rule": "output-is-directory", "reason": "ファイルを指定してください"}
	if FileAccess.file_exists(path) and not parsed.has("overwrite"):
		return {"rule": "output-exists", "reason": "上書きするには--overwriteを指定してください"}
	return {}


# {
#   責務: [_output_conflict: --output が変更対象（保存先の中の全て）と重なるかを確かめます]
#   処理: [1: 結果の絶対パスを決める; 2: チェックポイントと同じか、保存先の中なら重なりとして名前を返す]
#   引数: [parsed: 解釈済みの引数; folder: 保存先; checkpoint_path: チェックポイントのパス]
#   戻り値: [String: 重なる場合はそのパス、無ければ空]
# }
static func _output_conflict(parsed: CliOptions, folder: String, checkpoint_path: String) -> String:
	if not parsed.has("output"):
		return ""
	var path: String = _absolute(parsed.text("output", ""))
	if path == _absolute(checkpoint_path) or path.begins_with(_absolute(folder) + "/"):
		return path
	return ""


# {
#   責務: [_working_directory: 起動時の作業フォルダの絶対パスを返します]
#   処理: [1: 現在のフォルダを開く; 2: 開けなければ相対の「.」を返す]
#   引数: []
#   戻り値: [String: 作業フォルダ]
# }
static func _working_directory() -> String:
	var folder: DirAccess = DirAccess.open(".")
	if folder == null:
		return "."
	return folder.get_current_dir()


# {
#   責務: [_absolute: 相対パスを起動時の場所から絶対パスにし、区切りを揃えます]
#   処理: [1: 絶対でなければ起動時の場所を足す; 2: 整理して区切りを/にする]
#   引数: [path: パス]
#   戻り値: [String: 絶対パス]
# }
static func _absolute(path: String) -> String:
	var full: String = path if path.is_absolute_path() else _working_directory().path_join(path)
	return full.simplify_path().replace("\\", "/")


# {
#   責務: [_plan_result: dry-runの計画を、試合もフォルダも作らずに結果にまとめます]
#   処理: [1: 設定と保存先の予定を要約にする; 2: --output は書かない旨の警告にする; 3: 予定の対象を would_modify にする]
#   引数: [output_dir: 保存先の予定; config: 設定; checkpoint_path: チェックポイントの予定; output: --outputの値（無ければ空）; resumed: 再開か]
#   戻り値: [Dictionary: 成功の結果]
# }
static func _plan_result(output_dir: String, config: Dictionary, checkpoint_path: String, output: String, resumed: bool) -> Dictionary:
	var summary: Dictionary = {
		"message": "評価の計画のみ（試合は始めず、フォルダも作りません）", "dry_run": true, "changed": 0,
		"template_id": config["template_id"], "leagues": config["leagues"], "hours": config["hours"],
		"seasons": config["seasons"], "quality": config["quality"], "cpu_limit": config["cpu_limit"],
		"processes": config["processes"], "resumed": resumed, "output_directory": output_dir,
	}
	var warnings: Array = []
	if not output.is_empty():
		warnings.append(CliResult.issue("output", output, "dry-run-no-output", "dry-runのため結果ファイルは書きません"))
	var artifacts: Array = [
		{"path": output_dir.path_join("summary.json"), "action": "would_modify"},
		{"path": checkpoint_path, "action": "would_modify"},
	]
	return CliResult.make(COMMAND, CliExitCode.SUCCESS, summary, warnings, [], artifacts)


# {
#   責務: [_run_result: 評価を実行し、終了状態を契約の終了コードと結果へ対応付けます]
#   処理: [1: 競技の内容を読み、runnerを作って準備する（失敗は入力データの不正）; 2: 開始の表示を出す; 3: 実行して集計を得る; 4: 書けたファイルだけを変更の対象にし、集計・保存先・状態を要約にする; 5: 書込みに失敗したら出力の失敗（書けた分があれば4、無ければ3）にする; 6: error と interrupted は一部を書いた後の失敗（4）にする]
#   引数: [output_dir: 保存先; config: 設定; checkpoint: 再開の内容（新規は空）; json_mode: JSON指定か; locations: 既定の場所]
#   戻り値: [Dictionary: 実行結果の CliResult]
#   副作用: [保存先フォルダに記録・チェックポイント・集計を書く]
#   エラー: [書込みの失敗は分類 output-write-failed・対象のパス・理由を一件のエラーにします]
# }
static func _run_result(output_dir: String, config: Dictionary, checkpoint: Dictionary, json_mode: bool, locations: LeagueEditorLocations) -> Dictionary:
	var runner: LeagueEvalRunner = LeagueEvalRunner.new(config, output_dir, checkpoint, json_mode)
	var prepared: Dictionary = runner.prepare(_base_choices(), _competition(str(config["template_id"]), locations))
	if not prepared["ok"]:
		return _failure(str(prepared["rule"]), CliExitCode.VALIDATION, str(prepared["message"]))
	_announce(output_dir, config, json_mode)
	var summary: Dictionary = runner.run()
	var artifacts: Array = []
	if runner.written_paths.has(runner.summary_path):
		artifacts.append({"path": runner.summary_path, "action": "modified"})
	if runner.written_paths.has(runner.checkpoint_path):
		artifacts.append({"path": runner.checkpoint_path, "action": "modified"})
	var result: Dictionary = CliResult.make(COMMAND, CliExitCode.SUCCESS, {
		"message": "評価が終わりました", "dry_run": false, "changed": artifacts.size(),
		"status": summary["status"], "completed_matches": summary["completed_matches"],
		"completed_seasons": summary["completed_seasons"], "failed_matches": summary["failed_matches"],
		"output_directory": output_dir, "summary_path": runner.summary_path, "checkpoint_path": runner.checkpoint_path,
	}, [], [], artifacts)
	var status: String = str(summary["status"])
	if runner.write_error != OK:
		var code: int = CliExitCode.PARTIAL if not artifacts.is_empty() else CliExitCode.EXECUTION
		_set_result(result, code, "評価の書き込みに失敗しました（書けた分だけ残しています）")
		_append_error(result, "file", runner.write_error_path, "output-write-failed", _write_failure_reason(runner))
	elif status == "error":
		_set_result(result, CliExitCode.PARTIAL, "評価がエラーで止まりました（途中まで保存しています）")
		_append_error(result, "file", runner.errors_path, "run-failed", "評価中にエラーが起きました。errors.jsonlを確認してください")
	elif status == "interrupted":
		_set_result(result, CliExitCode.PARTIAL, "中断されました（--resumeで再開できます）")
		_append_error(result, "file", runner.checkpoint_path, "interrupted", "中断されました。チェックポイントから--resumeで再開できます")
	return result


# {
#   責務: [_set_result: 結果の終了コードと要約の文言を置き換えます（辞書の結果を直接変えます）]
#   処理: [1: 終了コードを入れ、状態語を合わせる; 2: 要約の文言を入れる]
#   引数: [result: 結果の辞書; code: 終了コード; message: 文言]
#   戻り値: [void]
# }
static func _set_result(result: Dictionary, code: int, message: String) -> void:
	var payload: Dictionary = result["payload"] as Dictionary
	result["exit_code"] = code
	payload["status"] = CliResult.status_of(code)
	(payload["summary"] as Dictionary)["message"] = message


# {
#   責務: [_write_failure_reason: 書込みに失敗した時の理由の文言を作ります（runner の last_error は書込みの失敗では空のままのため使いません）]
#   処理: [1: 「書き込みに失敗しました: 」に書込みの失敗の文字列を続ける]
#   引数: [runner: 評価を実行した runner（write_error を持つ）]
#   戻り値: [String: 理由の文言]
# }
static func _write_failure_reason(runner: LeagueEvalRunner) -> String:
	return "書き込みに失敗しました: " + error_string(runner.write_error)


# {
#   責務: [_append_error: 結果のエラーの一覧に一件足します]
#   処理: [1: 対象・パス・分類名・理由の一件を作って足す]
#   引数: [result: 結果の辞書; target: 対象の種類; path: パス; rule: 分類名; reason: 理由]
#   戻り値: [void]
# }
static func _append_error(result: Dictionary, target: String, path: String, rule: String, reason: String) -> void:
	((result["payload"] as Dictionary)["errors"] as Array).append(CliResult.issue(target, path, rule, reason))


# {
#   責務: [_write_output: 結果JSONを --output へ書き、書けなければ分類を付け直します]
#   処理: [1: 結果の辞書に report の項目を足す; 2: JSONを原子的に書く; 3: 失敗時は報告を外し、変更の有無で終了コードを4か3にする]
#   引数: [path: --output の値; result: 結果の辞書]
#   戻り値: [Dictionary: 書いた後の結果]
#   副作用: [--output のファイルを書きます]
# }
static func _write_output(path: String, result: Dictionary) -> Dictionary:
	var payload: Dictionary = result["payload"] as Dictionary
	var report: Dictionary = {"path": path, "action": "report"}
	(payload["artifacts"] as Array).append(report)
	var error: Error = LeagueEvalStore.write_json(_absolute(path), payload)
	if error != OK:
		(payload["artifacts"] as Array).erase(report)
		var changed: bool = false
		for item_value: Variant in payload["artifacts"] as Array:
			if str((item_value as Dictionary).get("action", "")) == "modified":
				changed = true
		result["exit_code"] = CliExitCode.PARTIAL if changed else CliExitCode.EXECUTION
		payload["status"] = CliResult.status_of(result["exit_code"] as int)
		_append_error(result, "output", path, "output-write-failed", "書き込みに失敗しました: " + error_string(error))
	return result


# {
#   責務: [_announce: 開始時の保存先と設定を、従来どおりの表示で出します（JSON指定時は標準エラー）]
#   処理: [1: 保存先を一行書く; 2: 設定の要点を一行書く]
#   引数: [output_dir: 保存先; config: 設定; json_mode: JSON指定か]
#   戻り値: [void]
# }
static func _announce(output_dir: String, config: Dictionary, json_mode: bool) -> void:
	var stream_is_error: bool = json_mode
	var line: String = "評価ログ: " + output_dir
	var settings: String = "設定: template=%s leagues=%s hours=%s seasons=%d quality=%s cpu=%d%% processes=%s" % [
		config["template_id"], ",".join(PackedStringArray(config["leagues"] as Array)),
		LeagueEvalReport.py_float(JsonValue.number(config["hours"], 0.0)), JsonValue.integer(config["seasons"]), config["quality"],
		JsonValue.integer(config["cpu_limit"]), str(config["processes"]),
	]
	if stream_is_error:
		printerr(line)
		printerr(settings)
	else:
		print(line)
		print(settings)


# {
#   責務: [_print_text_tail: 従来どおりの終了表示のあとに、警告・エラーを標準エラーへ一行ずつ書きます]
#   処理: [1: 状態・件数・年度・失敗を一行にする; 2: 集計の場所を書く; 3: エラーを標準エラーへ書く]
#   引数: [result: 実行結果]
#   戻り値: [void]
# }
static func _print_text_tail(result: Dictionary) -> void:
	var summary: Dictionary = (result["payload"] as Dictionary)["summary"] as Dictionary
	print("終了: %s / %d試合 / %d年度 / 失敗%d試合" % [
		summary.get("status", "-"), JsonValue.integer(summary.get("completed_matches", 0)),
		JsonValue.integer(summary.get("completed_seasons", 0)), JsonValue.integer(summary.get("failed_matches", 0)),
	])
	if summary.has("summary_path"):
		print("集計: " + str(summary["summary_path"]))
	for issue_value: Variant in (result["payload"] as Dictionary)["errors"] as Array:
		var issue: Dictionary = issue_value as Dictionary
		printerr("エラー: [%s] %s" % [issue["rule"], issue["reason"]])


# {
#   責務: [_list_templates: テンプレート一覧を表示します（通常は「id<TAB>名前」、--json では機械可読）]
#   処理: [1: 一覧を読む; 2: JSON指定なら id と名前の配列の結果を出す; 3: 通常は一行ずつ書く]
#   引数: [json_mode: JSON指定か]
#   戻り値: [int: 0]
# }
static func _list_templates(json_mode: bool) -> int:
	var locations: LeagueEditorLocations = _locations()
	var templates: Array = []
	for entry_value: Variant in _template_entries(locations):
		var entry: Dictionary = entry_value as Dictionary
		templates.append({"id": str(entry["id"]), "name": str(entry["name"])})
	if json_mode:
		CliConsole.emit(CliResult.make(COMMAND, CliExitCode.SUCCESS, {"message": "テンプレート一覧", "dry_run": false, "changed": 0, "templates": templates}), true)
		return CliExitCode.SUCCESS
	for template: Variant in templates:
		print("%s\t%s" % [(template as Dictionary)["id"], (template as Dictionary)["name"]])
	return CliExitCode.SUCCESS


# {
#   責務: [_failure: 入力・実行の失敗を、契約の形の結果にまとめます]
#   処理: [1: 終了コードから要約の文言を選ぶ; 2: 分類名と理由を一件のエラーにする（引数の誤りは argument、それ以外は file）]
#   引数: [rule: 分類名; code: 終了コード; reason: 理由]
#   戻り値: [Dictionary: 結果（CliResult）]
# }
static func _failure(rule: String, code: int, reason: String) -> Dictionary:
	var messages: Dictionary = {
		CliExitCode.USAGE: "入力に誤りがあります", CliExitCode.VALIDATION: "入力データが不正です",
		CliExitCode.PARTIAL: "一部の結果を書いた後で失敗しました",
	}
	var target: String = "argument" if code == CliExitCode.USAGE else "file"
	return CliResult.make(COMMAND, code, {"message": messages.get(code, "評価の実行に失敗しました"), "dry_run": false, "changed": 0},
		[], [CliResult.issue(target, "", rule, reason)], [])


# {
#   責務: [_show: 結果を表示して終了コードを返します]
#   処理: [1: 結果を表示する; 2: 終了コードを返す]
#   引数: [result: 結果; json_mode: JSONで出すか]
#   戻り値: [int: 終了コード]
# }
static func _show(result: Dictionary, json_mode: bool) -> int:
	CliConsole.emit(result, json_mode)
	return result["exit_code"] as int


# {
#   責務: [_locations: テンプレートとリーグ定義の既定の場所を返します（画面と同じ規則）]
#   処理: [1: 利用者のデータの場所とアプリの場所を取る; 2: 編集画面と同じ場所の決め方で作る]
#   引数: []
#   戻り値: [LeagueEditorLocations: 場所]
# }
static func _locations() -> LeagueEditorLocations:
	return LeagueEditorLocations.new(MigrationPaths.data_root(), MigrationPaths.user_root())


# {
#   責務: [_template_entries: 利用できるテンプレートの一覧を返します]
#   処理: [1: 場所の読み込み先と保存先のテンプレートフォルダで一覧を作る]
#   引数: [locations: 既定の場所]
#   戻り値: [Array: テンプレートの辞書（id・name を含む）]
# }
static func _template_entries(locations: LeagueEditorLocations) -> Array:
	return LeagueTemplateFiles.list_templates(locations.read_path(), locations.template_dir)


# {
#   責務: [_competition: 指定のテンプレートの競技の内容（リーグ一覧など）を返します]
#   処理: [1: 場所の読み込み先とテンプレートフォルダで読む; 2: 見つからなければ既定の内容]
#   引数: [template_id: テンプレートID; locations: 既定の場所]
#   戻り値: [Dictionary: 競技の内容]
# }
static func _competition(template_id: String, locations: LeagueEditorLocations) -> Dictionary:
	return LeagueTemplateFiles.load_competition(template_id, locations.read_path(), locations.template_dir)


# {
#   責務: [_base_choices: 読み込んだチームの選択肢を、リーグ用の形で返します]
#   処理: [1: チームの保存先を読んで目録を作る; 2: リーグ開始画面と同じ選択肢の形にする]
#   引数: []
#   戻り値: [Array: チームの選択肢の配列]
# }
static func _base_choices() -> Array:
	var catalog: TeamCatalog = TeamJsonRepository.new().discover(MigrationPaths.team_roots())
	return LeagueStartSession.base_choices(catalog)


# {
#   責務: [_timestamp_name: 既定の保存先の名前（league_eval_年月日_時分秒）を返します]
#   処理: [1: 現在時刻を取る; 2: 桁を揃えて並べる]
#   引数: []
#   戻り値: [String: 名前]
# }
static func _timestamp_name() -> String:
	var now: Dictionary = Time.get_datetime_dict_from_system()
	return "league_eval_%04d%02d%02d_%02d%02d%02d" % [now["year"], now["month"], now["day"], now["hour"], now["minute"], now["second"]]
