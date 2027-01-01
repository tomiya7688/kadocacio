# {
#   責務: [LeagueStressCli: 90試合の負荷試験を画面つきで起動し、計測の結果を終了コードと表示・保存へ変える開発者CLIの入口です。Python版 scripts/tools/league_stress_test.py の Godot 版にあたります]
#   処理: [1: 引数を解釈する（誤りは2）; 2: --help なら使い方を出して終える; 3: 試合数・速度・秒を下限つきで決める; 4: 保存先の誤りを起動の前に2にする; 5: dry-runなら設定だけ表示する; 6: 実行部品へ設定を渡して開始し、結果を受けて表示・保存し終了コードで終える]
#   補足: [使い方: godot --path godot --script res://scripts/evaluator/league_stress_cli.gd -- [--matches 90] [--speed 1] [--seconds 30] [--json] [--output <ファイル> [--overwrite]] [--dry-run]。画面を使うため --headless は付けません。終了コード: 0=成功・dry-run、2=入力の誤り、3=起動の失敗・--outputの書込み失敗、4=計測の上限・未完了・試合のエラー・計算方式の切り替えのいずれかを含む実行]
# }
extends SceneTree

const COMMAND: String = "league-stress-test"
const RUN_SCRIPT: String = "res://scripts/evaluator/league_stress_run.gd"
const DEFAULT_MATCHES: int = 90
const DEFAULT_SPEED: int = 1
const DEFAULT_SECONDS: float = 30.0
const MIN_MATCHES: int = 2
const MIN_SPEED: int = 1
const MIN_SECONDS: float = 5.0
const FLAGS: PackedStringArray = ["json", "dry-run", "overwrite", "help"]
const OPTIONS: PackedStringArray = ["matches", "speed", "seconds", "output"]

var _json_mode: bool = false
var _output: String = ""
var _overwrite: bool = false


# {
#   責務: [_initialize: 引数を解釈し、dry-runか誤りなら結果を出して終え、そうでなければ負荷試験を始めます]
#   処理: [1: 利用者の引数を解釈する（誤りは2）; 2: --help は使い方を出して0で終える; 3: 設定と保存先を検査する; 4: dry-run は計画を出して終える; 5: 実行部品を画面に載せて開始する]
#   引数: []
#   戻り値: [void: 完了は _on_finished で終了します。誤りや dry-run は、ここで終了コードを設定して終えます]
#   副作用: [実行時は画面を開き、--output の指定があれば結果ファイルを書きます]
# }
func _initialize() -> void:
	var parsed: CliOptions = parse_arguments(OS.get_cmdline_user_args())
	_json_mode = parsed.has("json")
	if not parsed.error.is_empty():
		_finish_with(_failure("invalid-usage", CliExitCode.USAGE, parsed.error))
		return
	if parsed.has("help"):
		print(_usage_text())
		quit(CliExitCode.SUCCESS)
		return
	var read: Dictionary = parse_settings(parsed)
	if not read["ok"]:
		_finish_with(_failure("invalid-value", CliExitCode.USAGE, str(read["message"])))
		return
	var issue: Dictionary = output_issue(parsed)
	if not issue.is_empty():
		_finish_with(_failure(str(issue["rule"]), CliExitCode.USAGE, str(issue["reason"])))
		return
	_output = _absolute(parsed.text("output", "")) if parsed.has("output") else ""
	_overwrite = parsed.has("overwrite")
	var settings: Dictionary = read["settings"] as Dictionary
	if parsed.has("dry-run"):
		_finish_with(_plan_result(settings, _output))
		return
	_start_run(settings)


# {
#   責務: [_start_run: 実行部品（画面を持つNode）を読み、設定を渡して根に載せ、終わりの通知を受けるようにします]
#   処理: [1: 実行部品を読む（読めなければ起動の失敗）; 2: 設定を渡す; 3: 終わりの通知を _on_finished へつなぐ; 4: 根に載せて実行を始める]
#   引数: [settings: 決まった設定（matches・speed・seconds）]
#   戻り値: [void: 結果は _on_finished で出します]
#   副作用: [画面の部品を根に追加します]
# }
func _start_run(settings: Dictionary) -> void:
	# 実行部品は別の担当が作るため、コンパイルの時点では参照せず動的に読みます。
	var run_script: GDScript = load(RUN_SCRIPT) as GDScript
	if run_script == null:
		_finish_with(_failure("start-failed", CliExitCode.EXECUTION, "負荷試験の実行部品を読めません: " + RUN_SCRIPT))
		return
	var run: Node = run_script.new() as Node
	run.set("settings", {
		"matches": settings["matches"], "speed": settings["speed"],
		"seconds": settings["seconds"], "progress_to_stderr": _json_mode,
	})
	run.connect("finished", Callable(self, "_on_finished"))
	root.add_child(run)


# {
#   責務: [_on_finished: 負荷試験の終わりの集計を受けて、終了コードを決め、結果を表示・保存して終えます]
#   処理: [1: 集計から終了コードを決める; 2: 結果の辞書を作る; 3: --output があれば保存する（失敗は3）; 4: 表示して終了する]
#   引数: [summary: 負荷試験の集計（Python版 _write_summary と同じ項目。起動に失敗した時は start_error を持つ）]
#   戻り値: [void: 終了コードを設定して終了します]
#   副作用: [--output の指定があればファイルを書きます。標準出力か標準エラーへ結果を書きます]
# }
func _on_finished(summary: Dictionary) -> void:
	var result: Dictionary = _result(summary, exit_code_for(summary))
	if not _output.is_empty():
		result = _write_output(result)
	_finish_with(result)


# {
#   責務: [exit_code_for: 負荷試験の集計から終了コードを決めます（単体で検査できるように分けています）]
#   処理: [1: 起動に失敗したら3（通知があっても3を優先）; 2: 計測の上限・エラー・未完了の試合・代替への切り替えの通知のいずれかがあれば4; 3: それ以外は0]
#   引数: [summary: 負荷試験の集計（notice は代替の計算へ落ちた時の説明で、無ければ空）]
#   戻り値: [int: 0は成功、3は起動の失敗、4は一部の結果で終わった実行（代替の計算へ落ちた実行を含む）]
# }
static func exit_code_for(summary: Dictionary) -> int:
	if summary.has("start_error"):
		return CliExitCode.EXECUTION
	var run_errors: Variant = summary.get("errors", [])
	var has_errors: bool = run_errors is Array and not (run_errors as Array).is_empty()
	var limited: bool = summary.get("measurement_limit_reached", false)
	var unplayed: int = JsonValue.integer(summary.get("unplayed_matches", 0))
	var notice: String = str(summary.get("notice", ""))
	if limited or has_errors or unplayed > 0 or not notice.is_empty():
		return CliExitCode.PARTIAL
	return CliExitCode.SUCCESS


# {
#   責務: [parse_arguments: コマンドライン引数を、この CLI の名前と値とフラグに分けます]
#   処理: [1: 共通の解釈器へ、このCLIのフラグと値の名前を渡す]
#   引数: [args: 引数の配列（「--」より後ろ）]
#   戻り値: [CliOptions: 解釈の結果（誤りは error と rule に入る）]
# }
static func parse_arguments(args: PackedStringArray) -> CliOptions:
	return CliOptions.parse(args, FLAGS, OPTIONS)


# {
#   責務: [parse_settings: 解釈済みの引数から試合数・速度・計測の秒を読み、下限を適用して決めます]
#   処理: [1: 試合数を整数として読む（誤りは ok を偽にする）; 2: 速度を整数として読む; 3: 秒を小数として読む; 4: 下限未満は下限にする]
#   引数: [parsed: 解釈済みの引数（CliOptions）]
#   戻り値: [Dictionary: ok・message（誤りの理由）と settings（matches・speed・seconds）]
# }
static func parse_settings(parsed: CliOptions) -> Dictionary:
	var matches: Dictionary = _integer_option(parsed, "matches", DEFAULT_MATCHES)
	if not matches["ok"]:
		return {"ok": false, "message": "--matches は整数で指定してください: " + parsed.text("matches", "")}
	var speed: Dictionary = _integer_option(parsed, "speed", DEFAULT_SPEED)
	if not speed["ok"]:
		return {"ok": false, "message": "--speed は整数で指定してください: " + parsed.text("speed", "")}
	var seconds: Dictionary = _decimal_option(parsed, "seconds", DEFAULT_SECONDS)
	if not seconds["ok"]:
		return {"ok": false, "message": "--seconds は数字で指定してください: " + parsed.text("seconds", "")}
	return {
		"ok": true, "message": "",
		"settings": {
			"matches": maxi(MIN_MATCHES, JsonValue.integer(matches["value"])),
			"speed": maxi(MIN_SPEED, JsonValue.integer(speed["value"])),
			"seconds": maxf(MIN_SECONDS, JsonValue.number(seconds["value"], DEFAULT_SECONDS)),
		},
	}


# {
#   責務: [output_issue: --output の指定が書けるかを、負荷試験を始める前に確かめます]
#   処理: [1: 指定が無ければ問題なし; 2: フォルダは誤り; 3: 親フォルダが無ければ誤り; 4: 既存ファイルは --overwrite が無ければ誤り]
#   引数: [parsed: 解釈済みの引数]
#   戻り値: [Dictionary: 問題があれば rule と reason、無ければ空]
# }
static func output_issue(parsed: CliOptions) -> Dictionary:
	if not parsed.has("output"):
		return {}
	var path: String = _absolute(parsed.text("output", ""))
	if DirAccess.dir_exists_absolute(path):
		return {"rule": "output-is-directory", "reason": "ファイルを指定してください"}
	if not DirAccess.dir_exists_absolute(path.get_base_dir()):
		return {"rule": "output-parent-missing", "reason": "保存先の親フォルダが存在しません"}
	if FileAccess.file_exists(path) and not parsed.has("overwrite"):
		return {"rule": "output-exists", "reason": "上書きするには--overwriteを指定してください"}
	return {}


# {
#   責務: [_integer_option: 整数の引数を読みます（未指定は既定値、誤りは ok を偽にします）]
#   処理: [1: 指定が無ければ既定値; 2: 整数の表記なら値を入れる; 3: それ以外は ok を偽にする]
#   引数: [parsed: 解釈済みの引数; key: 引数の名前; fallback: 既定値]
#   戻り値: [Dictionary: ok（真偽）と value（整数）]
# }
static func _integer_option(parsed: CliOptions, key: String, fallback: int) -> Dictionary:
	if not parsed.has(key):
		return {"ok": true, "value": fallback}
	var text: String = parsed.text(key, "").strip_edges()
	if not text.is_valid_int():
		return {"ok": false, "value": fallback}
	return {"ok": true, "value": text.to_int()}


# {
#   責務: [_decimal_option: 小数の引数を読みます（未指定は既定値、誤りは ok を偽にします）]
#   処理: [1: 指定が無ければ既定値; 2: 数値の表記なら値を入れる; 3: それ以外は ok を偽にする]
#   引数: [parsed: 解釈済みの引数; key: 引数の名前; fallback: 既定値]
#   戻り値: [Dictionary: ok（真偽）と value（小数）]
# }
static func _decimal_option(parsed: CliOptions, key: String, fallback: float) -> Dictionary:
	if not parsed.has(key):
		return {"ok": true, "value": fallback}
	var text: String = parsed.text(key, "").strip_edges()
	if not text.is_valid_float():
		return {"ok": false, "value": fallback}
	return {"ok": true, "value": text.to_float()}


# {
#   責務: [_plan_result: dry-runの計画を、画面も結果ファイルも作らずに結果にまとめます]
#   処理: [1: 決まった設定を要約にする; 2: --output は書かない旨の警告にする]
#   引数: [settings: 決まった設定; output: 保存先の絶対パス（無ければ空）]
#   戻り値: [Dictionary: 成功の結果（CliResult）]
# }
static func _plan_result(settings: Dictionary, output: String) -> Dictionary:
	var summary: Dictionary = {
		"message": "負荷試験の計画のみ（画面は開かず、結果ファイルも書きません）", "dry_run": true, "changed": 0,
		"matches": settings["matches"], "speed": settings["speed"], "seconds": settings["seconds"],
	}
	var warnings: Array = []
	if not output.is_empty():
		warnings.append(CliResult.issue("output", output, "dry-run-no-output", "dry-runのため結果ファイルは書きません"))
	return CliResult.make(COMMAND, CliExitCode.SUCCESS, summary, warnings, [], [])


# {
#   責務: [_result: 負荷試験の集計を、終了コードつきの結果（CliResult）にまとめます]
#   処理: [1: 集計の項目に message・dry_run・changed を足す; 2: 計測の上限・起動の失敗・試合の未完了・代替への切り替え・エラーを警告かエラーにする]
#   引数: [summary: 負荷試験の集計; code: 終了コード]
#   戻り値: [Dictionary: 結果（CliResult）]
# }
static func _result(summary: Dictionary, code: int) -> Dictionary:
	var payload_summary: Dictionary = summary.duplicate()
	payload_summary["message"] = _message_for(code)
	payload_summary["dry_run"] = false
	payload_summary["changed"] = 0
	var warnings: Array = []
	var errors: Array = []
	var limited: bool = summary.get("measurement_limit_reached", false)
	var unplayed: int = JsonValue.integer(summary.get("unplayed_matches", 0))
	var notice: String = str(summary.get("notice", ""))
	if limited:
		warnings.append(CliResult.issue("run", "", "measurement-limit-reached", "計測の上限時間で打ち切りました"))
	if unplayed > 0:
		warnings.append(CliResult.issue("run", "", "unplayed-matches", "未完了の試合があります: %d件" % unplayed))
	if not notice.is_empty():
		warnings.append(CliResult.issue("run", "", "worker-fallback", notice))
	if summary.has("start_error"):
		errors.append(CliResult.issue("run", "", "start-failed", str(summary["start_error"])))
	var run_errors: Variant = summary.get("errors", [])
	if run_errors is Array:
		for entry: Variant in run_errors as Array:
			errors.append(CliResult.issue("match", "", "match-error", str(entry)))
	return CliResult.make(COMMAND, code, payload_summary, warnings, errors, [])


# {
#   責務: [_message_for: 終了コードから結果の一文を選びます]
#   処理: [1: 成功なら完了の文; 2: 起動の失敗なら開始できなかった文; 3: それ以外は一部の結果で終わった文（計算方式の切り替えを含む）]
#   引数: [code: 終了コード]
#   戻り値: [String: 結果の一文]
# }
static func _message_for(code: int) -> String:
	if code == CliExitCode.SUCCESS:
		return "負荷試験が終わりました"
	if code == CliExitCode.EXECUTION:
		return "負荷試験を始められませんでした"
	return "負荷試験が一部の結果で終わりました（計測の上限・未完了・エラー・計算方式の切り替えのいずれかを含みます）"


# {
#   責務: [_write_output: 結果を --output へ書き、書けなければ終了コードを3にします]
#   処理: [1: 結果の報告を足してJSONの文字列を作る; 2: --overwrite の時は置き換え、そうでなければ新規に書く; 3: 失敗なら報告を外し、終了コードを3にして理由を一件足す; 4: 変更の件数を合わせる]
#   引数: [result: 結果の辞書]
#   戻り値: [Dictionary: 書いた後の結果]
#   副作用: [--output のファイルを書きます（--overwrite の時は一時ファイルから置き換え、失敗時は既存の中身を残します）]
#   エラー: [書込みの失敗は分類 output-write-failed の一件のエラーにします]
# }
func _write_output(result: Dictionary) -> Dictionary:
	var payload: Dictionary = result["payload"] as Dictionary
	var artifacts: Array = payload["artifacts"] as Array
	var report: Dictionary = {"path": _output, "action": "report"}
	artifacts.append(report)
	var text: String = JSON.stringify(payload, "  ")
	var error: Error = CliOutputFiles.replace(_output, text) if _overwrite else CliOutputFiles.write_new(_output, text)
	if error != OK:
		artifacts.erase(report)
		result["exit_code"] = CliExitCode.EXECUTION
		payload["status"] = CliResult.status_of(CliExitCode.EXECUTION)
		(payload["errors"] as Array).append(CliResult.issue("output", _output, "output-write-failed", "書き込みに失敗しました: " + error_string(error)))
	(payload["summary"] as Dictionary)["changed"] = artifacts.size()
	return result


# {
#   責務: [_finish_with: 結果を表示し、その終了コードで終えます]
#   処理: [1: JSON指定なら CliConsole で出す; 2: 通常は日本語の文で出す; 3: 終了コードで終える]
#   引数: [result: 結果の辞書]
#   戻り値: [void: 終了コードを設定して終了します]
#   副作用: [標準出力と標準エラーへ書きます]
# }
func _finish_with(result: Dictionary) -> void:
	if _json_mode:
		CliConsole.emit(result, true)
	else:
		_print_text(result)
	quit(result["exit_code"] as int)


# {
#   責務: [_print_text: 通常指定の結果を、日本語の文と警告・エラーの行にして表示します]
#   処理: [1: 一文を出す; 2: 完了・設定の行を出す; 3: 結果ファイルの場所を出す; 4: 警告は標準出力、エラーは標準エラーへ一行ずつ出す]
#   引数: [result: 結果の辞書]
#   戻り値: [void]
#   副作用: [標準出力と標準エラーへ書きます]
# }
func _print_text(result: Dictionary) -> void:
	var payload: Dictionary = result["payload"] as Dictionary
	var summary: Dictionary = payload["summary"] as Dictionary
	print(str(summary.get("message", payload["status"])))
	var dry_run: bool = summary.get("dry_run", false)
	if dry_run:
		print("設定: 試合%d / 速度%d倍 / 計測の上限%s秒" % [JsonValue.integer(summary["matches"]), JsonValue.integer(summary["speed"]), str(summary["seconds"])])
	if summary.has("played_matches"):
		print("完了: %d試合 / 表示: %d試合 / 未完了: %d試合" % [
			JsonValue.integer(summary.get("played_matches", 0)), JsonValue.integer(summary.get("rendered_matches", 0)), JsonValue.integer(summary.get("unplayed_matches", 0)),
		])
	for artifact_value: Variant in payload["artifacts"] as Array:
		var artifact: Dictionary = artifact_value as Dictionary
		print("%s: %s" % [str(artifact["action"]), str(artifact["path"])])
	for issue_value: Variant in payload["warnings"] as Array:
		var issue: Dictionary = issue_value as Dictionary
		print("警告: [%s] %s" % [issue["rule"], issue["reason"]])
	for issue_value: Variant in payload["errors"] as Array:
		var issue: Dictionary = issue_value as Dictionary
		printerr("エラー: [%s] %s" % [issue["rule"], issue["reason"]])


# {
#   責務: [_failure: 入力・起動の失敗を、契約の形の結果にまとめます]
#   処理: [1: 終了コードから対象と文言を選ぶ; 2: 分類名と理由を一件のエラーにする]
#   引数: [rule: 分類名; code: 終了コード; reason: 理由]
#   戻り値: [Dictionary: 結果（CliResult）]
# }
static func _failure(rule: String, code: int, reason: String) -> Dictionary:
	var target: String = "argument" if code == CliExitCode.USAGE else "run"
	var message: String = "入力に誤りがあります" if code == CliExitCode.USAGE else "負荷試験を始められませんでした"
	return CliResult.make(COMMAND, code, {"message": message, "dry_run": false, "changed": 0}, [], [CliResult.issue(target, "", rule, reason)], [])


# {
#   責務: [_usage_text: 使い方と終了コードの一覧の文字列を返します]
#   処理: [1: 使い方の行と終了コードの行をつなぐ]
#   引数: []
#   戻り値: [String: 使い方]
# }
static func _usage_text() -> String:
	return "使い方: godot --path godot --script res://scripts/evaluator/league_stress_cli.gd -- [--matches 90] [--speed 1] [--seconds 30] [--json] [--output <ファイル> [--overwrite]] [--dry-run]\n" \
		+ "終了コード: 0=成功・dry-run、2=入力の誤り、3=起動の失敗・--outputの書込み失敗、4=計測の上限・未完了・試合のエラー・計算方式の切り替えを含む実行"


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
