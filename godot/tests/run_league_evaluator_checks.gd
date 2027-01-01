# {
#   責務: [run_league_evaluator_checks: リーグ評価CLIの集計・CSV（計測欄のある行を含む）・小数表記・--processes の検査をPython参照fixtureと照合し、試合の仕事の一致・子プロセスの一致と後始末・観測の間隔・評価の失敗で止めるかの違い・通し・再開・失敗の記録を確かめます]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _scratch: 検査の出力先の絶対パス]
#   補足: [--oracle にPython参照fixtureのパスを渡します。試合は決まった計算の差し込み（play_override）で置き換え、子プロセスは使いません。子プロセスの検査はCLI検査側で行います]
# }
extends SceneTree

const MARKER: String = "KADOCALCIO_LEAGUE_EVALUATOR_TESTS"
const CLI_SCRIPT: String = "res://scripts/evaluator/league_evaluator_cli.gd"
const IGNORED_KEYS: Array[String] = ["recorded_at", "created_at"]
const CHECK_STEP_LIMIT: int = 600
const FULL_STEP_LIMIT: int = 18000
const CHILD_WAIT_MSEC: int = 5
const CHILD_TIMEOUT_MSEC: int = 600000
const TIMED_KEYS: Array[String] = ["wall_seconds", "recorded_at", "created_at"]

var _assertions: int = 0
var _failures: int = 0
var _scratch: String = ""


# {
#   責務: [_initialize: fixtureを読み、各検査を順に行って完了マーカーを出します]
#   処理: [1: --oracle を読む; 2: 集計・CSV（計測あり・なし）・小数表記・--processes を照合する; 3: 試合の仕事と逐次の試合の一致、子プロセスの一致と中断後の後始末、観測の間隔を確かめる; 4: 評価の失敗で止めるかの違い・通し・再開・失敗の記録を確かめる; 5: 件数を出して終了する]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
#   副作用: [検査用の出力フォルダ（user:// の下）に結果を書きます]
# }
func _initialize() -> void:
	var oracle_path: String = str(_arguments().get("oracle", ""))
	var loaded: Dictionary = StrictJsonReader.read_file(oracle_path)
	if not loaded.get("data") is Dictionary:
		_expect(false, "fixtureの読込み")
		_finish()
		return
	var oracle: Dictionary = loaded["data"] as Dictionary
	_scratch = ProjectSettings.globalize_path("user://league_evaluator_checks")
	_remove_tree(_scratch)
	DirAccess.make_dir_recursive_absolute(_scratch)
	_check_report(oracle)
	_check_py_float(oracle)
	_check_processes(oracle)
	var cli: Script = load(CLI_SCRIPT) as Script
	var choices: Array = cli.call("_base_choices") as Array
	var competition: Dictionary = cli.call("_competition", "default", cli.call("_locations")) as Dictionary
	_check_job(choices)
	_check_sampling(choices)
	_check_children(choices)
	_check_stop_on_error(choices, competition)
	_check_runs()
	_check_write_failures(choices, competition)
	_check_resume_truncation(choices, competition)
	_check_trim_rows()
	_check_step_limit_override()
	_remove_tree(_scratch)
	_finish()


# {
#   責務: [_arguments: 引数の名前と値の組を辞書にします]
#   処理: [1: 先頭から二つずつ読む; 2: 名前の「--」を外して入れる]
#   引数: []
#   戻り値: [Dictionary: 名前から値]
# }
func _arguments() -> Dictionary:
	var parsed: Dictionary = {}
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var index: int = 0
	while index + 1 < args.size():
		parsed[args[index].trim_prefix("--")] = args[index + 1]
		index += 2
	return parsed


# {
#   責務: [_check_report: 集計（summary）とCSV三種をPython参照値と照合します]
#   処理: [1: 行から summary を作り参照と比べる; 2: チーム表・コマンド表・試合表のCSV全文を比べる]
#   引数: [oracle: fixtureの本体]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_report(oracle: Dictionary) -> void:
	_check_report_set(oracle, "rows", "summary", "csv", "")
	_check_report_set(oracle, "telemetry_rows", "telemetry_summary", "telemetry_csv", "計測あり: ")


# {
#   責務: [_check_report_set: 一組の試合の行について、集計と三つのCSVがPython参照と一致するかを照合します]
#   処理: [1: 行と参照の欄を取り出す; 2: 集計を作って照合する; 3: 三つのCSVを作って照合する]
#   引数: [oracle: fixtureの本体; rows_key: 行の欄の名前; summary_key: 集計の参照の欄; csv_key: CSVの参照の欄; label: 表示の接頭辞]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_report_set(oracle: Dictionary, rows_key: String, summary_key: String, csv_key: String, label: String) -> void:
	var rows: Array = oracle[rows_key] as Array
	var seasons: Array = oracle["seasons"] as Array
	var summary: Dictionary = LeagueEvalReport.build_summary(rows, seasons, "completed", 0.0)
	_expect(_same(oracle[summary_key], summary), label + "summaryがPython参照と一致する")
	var csv: Dictionary = oracle[csv_key] as Dictionary
	var team_text: String = LeagueEvalReport.csv_text(LeagueEvalReport.team_rows(rows), LeagueEvalReport.TEAM_CSV_KEYS)
	_expect_text(str(csv["team_summary"]), team_text, label + "team_summary.csvがPython参照と一致する")
	var command_text: String = LeagueEvalReport.csv_text(LeagueEvalReport.command_rows(rows), [])
	_expect_text(str(csv["commands"]), command_text, label + "commands.csvがPython参照と一致する")
	var performance_text: String = LeagueEvalReport.csv_text(LeagueEvalReport.performance_rows(rows), LeagueEvalReport.PERFORMANCE_CSV_KEYS)
	_expect_text(str(csv["performance"]), performance_text, label + "performance.csvがPython参照と一致する")


# {
#   責務: [_expect_text: 二つの文章が同じかを比べ、違う時は最初に違う行を表示します]
#   処理: [1: 改行で行に分ける; 2: 先頭から比べて最初に違う行を探す; 3: 条件を数え、違えば期待と実際の行を表示する]
#   引数: [expected: 期待の文章（Python参照）; actual: 実際の文章; label: 検査の名前]
#   戻り値: [void: 件数を更新します]
# }
func _expect_text(expected: String, actual: String, label: String) -> void:
	var same: bool = expected == actual
	_expect(same, label)
	if same:
		return
	var expected_lines: PackedStringArray = expected.split("\n")
	var actual_lines: PackedStringArray = actual.split("\n")
	for index: int in range(maxi(expected_lines.size(), actual_lines.size())):
		var left: String = expected_lines[index] if index < expected_lines.size() else "<なし>"
		var right: String = actual_lines[index] if index < actual_lines.size() else "<なし>"
		if left != right:
			print("  行 ", index + 1, " 期待: ", left.c_escape(), " 実際: ", right.c_escape())
			return


# {
#   責務: [_check_py_float: 小数の表記をPython（repr）の表記と照合します]
#   処理: [1: 参照の各値を py_float に通す; 2: 表記が参照と同じかを数える]
#   引数: [oracle: fixtureの本体]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_py_float(oracle: Dictionary) -> void:
	for item_value: Variant in oracle["py_float"] as Array:
		var item: Dictionary = item_value as Dictionary
		var value: float = float(JsonValue.number(item["value"], 0.0))
		_expect(LeagueEvalReport.py_float(value) == str(item["text"]), "小数の表記 " + str(item["text"]))


# {
#   責務: [_check_processes: --processes の受け入れ・拒否をPython参照と照合します]
#   処理: [1: 各値を check_processes に通す; 2: 空文字（受け入れ）の真偽を参照と比べる]
#   引数: [oracle: fixtureの本体]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_processes(oracle: Dictionary) -> void:
	var cases: Dictionary = oracle["processes"] as Dictionary
	for text: String in cases.keys():
		var accepted: bool = LeagueEvalOptions.check_processes(text).is_empty()
		_expect(accepted == (cases[text] as bool), "--processes の受け入れ: '" + text + "'")


# {
#   責務: [_check_runs: 通し・本数による一致・再開・失敗の記録を、実際の計算の経路（差し込みの計算）で確かめます]
#   処理: [1: 設定と全体の情報を用意する; 2: 2日で止める通しを1本数と2本数で行い、結果が一致するか比べる; 3: 1日で止めて再開し、通しと一致するか比べる; 4: 未完走の試合が errors.jsonl に残り、日が記録されないことを確かめる]
#   引数: []
#   戻り値: [void: 照合の結果を数えます]
#   副作用: [検査用の出力フォルダに結果を書きます]
# }
func _check_runs() -> void:
	var cli: Script = load(CLI_SCRIPT) as Script
	var choices: Array = cli.call("_base_choices") as Array
	_expect(not choices.is_empty(), "チームの選択肢を読める")
	if choices.is_empty():
		return
	var competition: Dictionary = cli.call("_competition", "default", cli.call("_locations")) as Dictionary
	var straight: Dictionary = _run_case("straight", choices, competition, 2, "1", Callable(self, "_fake_play"), {})
	var parallel: Dictionary = _run_case("parallel", choices, competition, 2, "2", Callable(self, "_fake_play"), {})
	_expect(str(straight.get("status", "")) == "matchday_limit", "通しの状態が matchday_limit")
	_expect(_same(_matches(straight), _matches(parallel)), "本数1と2で試合の結果が一致する")
	_expect(_same(_teams(straight), _teams(parallel)), "本数1と2で順位表が一致する")
	var first: Dictionary = _run_case("interrupted", choices, competition, 1, "1", Callable(self, "_fake_play"), {})
	_expect(str(first.get("status", "")) == "matchday_limit", "途中停止の状態が matchday_limit")
	var resumed: Dictionary = _resume_case("resumed", choices, competition, 2, Callable(self, "_fake_play"), str(first.get("folder", "")))
	_expect(str(resumed.get("status", "")) == "matchday_limit", "再開後の状態が matchday_limit")
	_expect(_same(_matches(straight), _matches(resumed)), "再開と通しで試合の結果が一致する（二重計上なし）")
	_expect(_same(_teams(straight), _teams(resumed)), "再開と通しで順位表が一致する")
	var failed: Dictionary = _run_case("failed", choices, competition, 1, "1", Callable(self, "_failing_play"), {})
	_expect(str(failed.get("status", "")) == "error", "未完走の試合があると状態が error")
	_expect(_matches(failed).is_empty(), "未完走の日は試合の行を残さない")
	var errors: Array = LeagueEvalStore.read_rows(str(failed.get("folder", "")).path_join("errors.jsonl"))
	_expect(not errors.is_empty(), "未完走の試合が errors.jsonl に残る")
	var incomplete_ok: bool = true
	for entry_value: Variant in errors:
		var entry: Dictionary = entry_value as Dictionary
		if str(entry.get("event", "")) != "match_incomplete_after_retry":
			continue
		if str(entry.get("fixture_id", "")).is_empty() or str(entry.get("finish_reason", "")).is_empty():
			incomplete_ok = false
	_expect(incomplete_ok, "未完走の試合の行に試合IDと終了理由がある")


# {
#   責務: [_run_case: 設定を作って新規のリーグ評価を一度実行し、保存先と状態を返します]
#   処理: [1: 保存先を作る; 2: 設定を作る; 3: 実行器へ計算の差し込みを渡して準備と実行をする; 4: summary の状態と保存先を返す]
#   引数: [name: 保存先の名前; choices: チームの選択肢; competition: テンプレート; max_matchdays: 試合日の上限; processes: 並列の指定; play: 計算の差し込み; checkpoint: 再開元（空なら新規）]
#   戻り値: [Dictionary: folder（保存先）・status（状態）・summary]
#   副作用: [保存先に評価の記録を書きます]
# }
func _run_case(name: String, choices: Array, competition: Dictionary, max_matchdays: int, processes: String, play: Callable, checkpoint: Dictionary) -> Dictionary:
	var folder: String = _scratch.path_join(name)
	DirAccess.make_dir_recursive_absolute(folder)
	var config: Dictionary = _config(max_matchdays, processes)
	var runner: LeagueEvalRunner = LeagueEvalRunner.new(config, folder, checkpoint, false)
	runner.play_override = play
	var prepared: Dictionary = runner.prepare(choices, competition)
	_expect(prepared.get("ok", false) as bool, "実行の準備（" + name + "）")
	if prepared.get("ok", false) != true:
		return {"folder": folder, "status": "prepare-failed"}
	runner.run()
	return _result_of(folder)


# {
#   責務: [_resume_case: 途中停止した保存先のチェックポイントから再開して実行し、保存先と状態を返します]
#   処理: [1: checkpoint.json を読む; 2: 同じ保存先で設定を上限つきに作り直す; 3: 実行器を再開元つきで作って実行する; 4: 状態を返す]
#   引数: [name: 保存先の名前（未使用の予備）; choices: チームの選択肢; competition: テンプレート; max_matchdays: 試合日の上限; play: 計算の差し込み; folder: 途中停止した保存先]
#   戻り値: [Dictionary: folder・status・summary]
#   副作用: [保存先に評価の記録を追記します]
# }
func _resume_case(name: String, choices: Array, competition: Dictionary, max_matchdays: int, play: Callable, folder: String) -> Dictionary:
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("checkpoint.json")))
	if not saved is Dictionary:
		_expect(false, "チェックポイントを読める（" + name + "）")
		return {"folder": folder, "status": "no-checkpoint"}
	var config: Dictionary = _config(max_matchdays, "1")
	var runner: LeagueEvalRunner = LeagueEvalRunner.new(config, folder, saved as Dictionary, false)
	runner.play_override = play
	var prepared: Dictionary = runner.prepare(choices, competition)
	_expect(prepared.get("ok", false) as bool, "再開の準備（" + name + "）")
	runner.run()
	return _result_of(folder)


# {
#   責務: [_config: 検査用の設定（既定のテンプレート・全リーグ・刻みの上限は既定値）を作ります]
#   処理: [1: 既定値で辞書を作る; 2: 試合日の上限と並列の指定を入れる]
#   引数: [max_matchdays: 試合日の上限（0は無制限）; processes: 並列の指定]
#   戻り値: [Dictionary: 評価の設定]
# }
func _config(max_matchdays: int, processes: String) -> Dictionary:
	return {
		"template_id": "default", "leagues": ["all"], "hours": 0.0, "seasons": 0, "quality": "PRECISE",
		"cpu_limit": 100, "processes": processes, "max_processes": 8, "sample_every_steps": 18,
		"max_matchdays": max_matchdays, "stop_on_error": false, "step_limit": 18000,
	}


# {
#   責務: [_result_of: 保存先の summary.json を読み、状態と保存先を返します]
#   処理: [1: summary.json を読む; 2: 状態・summary・保存先をまとめる]
#   引数: [folder: 保存先]
#   戻り値: [Dictionary: folder・status・summary]
# }
func _result_of(folder: String) -> Dictionary:
	var summary: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("summary.json")))
	if not summary is Dictionary:
		return {"folder": folder, "status": "no-summary", "summary": {}}
	return {"folder": folder, "status": str((summary as Dictionary).get("status", "")), "summary": summary}


# {
#   責務: [_check_job: 1試合の仕事（LeagueEvalJob）と逐次の試合（LeagueMatchSimulator）が、同じ試合で同じ結果になることを確かめます]
#   処理: [1: 同じ試合の入力を作る; 2: 刻み上限つきで両方を計算する; 3: 得点・シュート・支配・得点者・歩数・完走・終了理由を比べる; 4: 計測の欄（行動・体力・再開）が入っていることを見る]
#   引数: [choices: チームの選択肢の配列]
#   戻り値: [void: 照合の結果を数えます]
#   副作用: [試合を計算します（ファイルは書きません）]
# }
func _check_job(choices: Array) -> void:
	var fixture: Dictionary = _check_fixture(0)
	var home: Dictionary = choices[0] as Dictionary
	var away: Dictionary = choices[1] as Dictionary
	var job: Dictionary = LeagueEvalJob.run(_job(fixture, home, away, CHECK_STEP_LIMIT, LeagueEvalJob.DEFAULT_SAMPLE_EVERY_STEPS))
	var simulated: Dictionary = LeagueMatchSimulator.play_match(fixture, home, away, CHECK_STEP_LIMIT, 1.0)
	for key: String in ["home_score", "away_score", "home_shots", "away_shots", "home_possession", "away_possession", "goal_scorers", "game_time", "engine_steps", "fulltime", "finish_reason"]:
		_expect(job.has(key) and simulated.has(key) and _same(job[key], simulated[key]), "LeagueEvalJob と LeagueMatchSimulator の " + key + " が一致する")
	_expect(not (job.get("home_telemetry", {}) as Dictionary).is_empty(), "計測の欄 home_telemetry が入る")
	_expect(job.has("restart_counts") and job.has("simulation_elapsed") and job.has("home_remaining_stamina"), "再開と体力の欄が入る")


# {
#   責務: [_check_sampling: 観測の刻み間隔を変えても試合結果は変わらず、行動の欄だけが変わることを確かめます]
#   処理: [1: 同じ試合を既定の間隔と5刻みの間隔で計算する; 2: 得点・シュート・支配・歩数が一致することを見る; 3: 行動の欄が変わることを見る]
#   引数: [choices: チームの選択肢の配列]
#   戻り値: [void: 照合の結果を数えます]
#   副作用: [試合を二度計算します（ファイルは書きません）]
# }
func _check_sampling(choices: Array) -> void:
	var fixture: Dictionary = _check_fixture(0)
	var home: Dictionary = choices[0] as Dictionary
	var away: Dictionary = choices[1] as Dictionary
	var sparse: Dictionary = LeagueEvalJob.run(_job(fixture, home, away, CHECK_STEP_LIMIT, 18))
	var dense: Dictionary = LeagueEvalJob.run(_job(fixture, home, away, CHECK_STEP_LIMIT, 5))
	var same_result: bool = _same(sparse["home_score"], dense["home_score"]) and _same(sparse["home_shots"], dense["home_shots"])
	same_result = same_result and _same(sparse["home_possession"], dense["home_possession"]) and _same(sparse["engine_steps"], dense["engine_steps"])
	same_result = same_result and _same(sparse["goal_scorers"], dense["goal_scorers"])
	_expect(same_result, "観測の間隔を変えても試合結果は変わらない")
	_expect(not _same(sparse["home_telemetry"], dense["home_telemetry"]), "観測の間隔を変えると行動の欄が変わる")


# {
#   責務: [_check_children: 試合の仕事を子プロセスの本数1と2で動かし、同じ結果になること・中断後に子が残らないことを確かめます]
#   処理: [1: 三つの仕事を本数1と2で動かす; 2: 結果を同じプロセス内の計算と比べる（時刻の欄は除く）; 3: 本数1と2の結果を比べる; 4: 長い仕事を二つ始めて中断し、子が残らないことを見る]
#   引数: [choices: チームの選択肢の配列]
#   戻り値: [void: 照合の結果を数えます]
#   副作用: [子プロセスを起動し、終わった後に片付けます]
# }
func _check_children(choices: Array) -> void:
	var jobs: Array = []
	for index: int in range(3):
		jobs.append(_job(_check_fixture(index + 1), choices[index] as Dictionary, choices[index + 1] as Dictionary, CHECK_STEP_LIMIT, 18))
	var single: Dictionary = _pool_run(jobs, 1)
	var pair: Dictionary = _pool_run(jobs, 2)
	var direct: Array = []
	for job_value: Variant in jobs:
		direct.append(LeagueEvalJob.run(job_value as Dictionary))
	_expect(_same_rows(single["results"] as Array, direct), "子1本の結果が同じプロセス内の計算と一致する（時刻の欄は除く）")
	_expect(_same_rows(single["results"] as Array, pair["results"] as Array), "子1本と2本の結果が一致する（時刻の欄は除く）")
	_expect(_pids_gone(single["pids"] as Array) and _pids_gone(pair["pids"] as Array), "計算の終了後に子が残らない")
	var long_jobs: Array = [
		_job(_check_fixture(10), choices[0] as Dictionary, choices[1] as Dictionary, FULL_STEP_LIMIT, 18),
		_job(_check_fixture(11), choices[1] as Dictionary, choices[2] as Dictionary, FULL_STEP_LIMIT, 18),
	]
	var pool: WorkerJobPool = WorkerJobPool.new(WorkerJobRegistry.KIND_LEAGUE_EVAL, 2, 1.0, Callable(LeagueEvalJob, "run"))
	pool.begin(long_jobs)
	OS.delay_msec(CHILD_WAIT_MSEC * 20)
	pool.poll()
	var started: Array = pool.spawned_pids()
	pool.cancel()
	_expect(pool.running_count() == 0 and _pids_gone(started), "中断の後に子が残らない")
	pool.dispose()


# {
#   責務: [_check_stop_on_error: 評価の失敗で止める時と続ける時の違い（記録・停止の理由）を確かめます]
#   処理: [1: 一日目の一試合を拒否する差し込みで、止める設定と続ける設定の二つを実行する; 2: 止める時は停止の理由が出て未完走の記録が無いことを見る; 3: 続ける時は従来どおり未完走の記録が残ることを見る]
#   引数: [choices: チームの選択肢の配列; competition: テンプレート]
#   戻り値: [void: 照合の結果を数えます]
#   副作用: [保存先に評価の記録を書きます]
# }
func _check_stop_on_error(choices: Array, competition: Dictionary) -> void:
	var stopped: Dictionary = _stop_case("stop_on", true, choices, competition)
	var continued: Dictionary = _stop_case("stop_off", false, choices, competition)
	_expect(str(stopped.get("status", "")) == "error", "評価の失敗で止める時は状態が error")
	_expect(str(stopped.get("message", "")).begins_with("試合評価に失敗しました: "), "評価の失敗で止める時は最初の試合IDを理由にする")
	_expect(not _has_event(stopped.get("errors", []) as Array, "match_incomplete_after_retry"), "評価の失敗で止める時は未完走の記録を残さない")
	_expect(str(continued.get("status", "")) == "error", "評価の失敗で続ける時も状態は error")
	_expect(_has_event(continued.get("errors", []) as Array, "match_incomplete_after_retry"), "評価の失敗で続ける時は未完走の記録を残す")


# {
#   責務: [_stop_case: 一日目の一試合を拒否する差し込みで、評価の失敗で止めるかの設定を変えて実行し、状態・記録・理由を返します]
#   処理: [1: 保存先を作り、設定の stop_on_error を入れる; 2: 差し込みつきで準備と実行をする; 3: 状態・errors.jsonl の行・最後の理由をまとめる]
#   引数: [name: 保存先の名前; stop: stop_on_error の値; choices: チームの選択肢; competition: テンプレート]
#   戻り値: [Dictionary: status・errors（行の配列）・message（最後の理由）]
#   副作用: [保存先に評価の記録を書きます]
# }
func _stop_case(name: String, stop: bool, choices: Array, competition: Dictionary) -> Dictionary:
	var folder: String = _scratch.path_join(name)
	DirAccess.make_dir_recursive_absolute(folder)
	var config: Dictionary = _config(1, "1")
	config["stop_on_error"] = stop
	var runner: LeagueEvalRunner = LeagueEvalRunner.new(config, folder, {}, false)
	runner.play_override = Callable(self, "_rejecting_play")
	var prepared: Dictionary = runner.prepare(choices, competition)
	_expect(prepared.get("ok", false) as bool, "実行の準備（" + name + "）")
	if prepared.get("ok", false) != true:
		return {"status": "prepare-failed", "errors": [], "message": ""}
	runner.run()
	return {
		"status": str(_result_of(folder).get("status", "")),
		"errors": LeagueEvalStore.read_rows(folder.path_join("errors.jsonl")),
		"message": runner.last_error,
	}


# {
#   責務: [_check_write_failures: 書けない保存先で評価が止まり、状態が error になり、最初の設定の書込みに失敗したら一試合も計算せず、CLIが0以外の終了コードと分類を返すことを確かめます]
#   処理: [1: 保存先をファイルにして実行し、状態・理由・計算の件数を見る; 2: checkpoint.json の場所にフォルダを置いて実行し、失敗の場所を見る; 3: summary.json の場所だけにフォルダを置き、最後の書込みだけ失敗した時も理由が空でないかを見る; 4: 保存先がファイルのCLIの結果が終了コード3と分類 output-write-failed になるかを見る]
#   引数: [choices: チームの選択肢の配列; competition: テンプレート]
#   戻り値: [void: 照合の結果を数えます]
#   副作用: [検査用フォルダに書けない保存先を作ります（後始末は _remove_tree が行います）]
# }
func _check_write_failures(choices: Array, competition: Dictionary) -> void:
	var blocked_file: String = _scratch.path_join("blocked_file")
	var handle: FileAccess = FileAccess.open(blocked_file, FileAccess.WRITE)
	handle.store_string("not a folder")
	handle.close()
	var computed: Array = []
	var runner: LeagueEvalRunner = LeagueEvalRunner.new(_config(1, "1"), blocked_file, {}, false)
	runner.play_override = Callable(self, "_counting_play").bind(computed)
	var prepared: Dictionary = runner.prepare(choices, competition)
	_expect(prepared.get("ok", false) as bool, "書けない保存先でも実行の準備はできる")
	var summary: Dictionary = runner.run()
	_expect(str(summary.get("status", "")) == "error", "保存先が書けない時は状態が error")
	_expect(runner.write_error != OK, "保存先が書けない時は書込みの失敗を控える")
	_expect(runner.last_error.begins_with("書き込みに失敗しました: "), "書込みの失敗の理由を last_error に入れる")
	_expect(computed.is_empty(), "最初の設定の書込みに失敗したら一試合も計算しない")
	_expect(runner.written_paths.is_empty(), "書けなかったファイルを書けた一覧に入れない")
	var blocked_checkpoint: String = _scratch.path_join("blocked_checkpoint")
	DirAccess.make_dir_recursive_absolute(blocked_checkpoint.path_join("checkpoint.json"))
	var second: LeagueEvalRunner = LeagueEvalRunner.new(_config(2, "1"), blocked_checkpoint, {}, false)
	second.play_override = Callable(self, "_fake_play")
	second.prepare(choices, competition)
	var second_summary: Dictionary = second.run()
	_expect(str(second_summary.get("status", "")) == "error", "checkpoint.json の場所がフォルダだと状態が error")
	_expect(second.write_error_path.ends_with("checkpoint.json"), "書けなかった場所は checkpoint.json として控える")
	# 集計（summary.json）の場所だけにフォルダを置き、最後の書込みだけ失敗させます。
	var blocked_summary: String = _scratch.path_join("blocked_summary")
	DirAccess.make_dir_recursive_absolute(blocked_summary.path_join(LeagueEvalRunner.SUMMARY_NAME))
	var last: LeagueEvalRunner = LeagueEvalRunner.new(_config(1, "1"), blocked_summary, {}, false)
	last.play_override = Callable(self, "_fake_play")
	last.prepare(choices, competition)
	last.run()
	_expect(last.write_error != OK and last.write_error_path.ends_with("summary.json"), "最後の集計だけ書けない時は集計の場所を控える")
	var reason_cli: Script = load(CLI_SCRIPT) as Script
	var last_reason: String = str(reason_cli.call("_write_failure_reason", last))
	_expect(last_reason.begins_with("書き込みに失敗しました: ") and last_reason.length() > "書き込みに失敗しました: ".length(), "最後の集計だけ書けない時も書込みの理由が空でない")
	var cli: Script = load(CLI_SCRIPT) as Script
	var result: Dictionary = cli.call("_run_result", blocked_file, _config(1, "1"), {}, false, cli.call("_locations")) as Dictionary
	_expect(JsonValue.integer(result.get("exit_code", 0)) == CliExitCode.EXECUTION, "保存先が書けないCLIの終了コードは3")
	var payload: Dictionary = result.get("payload", {}) as Dictionary
	_expect(str(payload.get("status", "")) != "pass", "保存先が書けないCLIの状態は pass にならない")
	var has_rule: bool = false
	for issue_value: Variant in payload.get("errors", []) as Array:
		if str((issue_value as Dictionary).get("rule", "")) == "output-write-failed":
			has_rule = true
	_expect(has_rule, "保存先が書けないCLIの分類は output-write-failed")


# {
#   責務: [_check_resume_truncation: 記録の後・チェックポイントの前で止まった状態から再開しても、先へ進んだ行を切り詰めて、通しの実行と試合・順位表が一致することを確かめます]
#   処理: [1: 通し（二日）・一日目で止めた保存先・二日の保存先を作る; 2: 二日の保存先のチェックポイントを一日目の時点のものに戻す（行は残す）; 3: 再開して、通しと試合の行・順位表・状態を比べる]
#   引数: [choices: チームの選択肢の配列; competition: テンプレート]
#   戻り値: [void: 照合の結果を数えます]
#   副作用: [検査用フォルダに試合を計算して書きます]
# }
func _check_resume_truncation(choices: Array, competition: Dictionary) -> void:
	var straight: Dictionary = _run_case("trim_straight", choices, competition, 2, "1", Callable(self, "_fake_play"), {})
	var cut: Dictionary = _run_case("trim_cut", choices, competition, 1, "1", Callable(self, "_fake_play"), {})
	var crashed: Dictionary = _run_case("trim_crashed", choices, competition, 2, "1", Callable(self, "_fake_play"), {})
	DirAccess.copy_absolute(str(cut.get("folder", "")).path_join("checkpoint.json"), str(crashed.get("folder", "")).path_join("checkpoint.json"))
	var resumed: Dictionary = _resume_case("trim_resumed", choices, competition, 2, Callable(self, "_fake_play"), str(crashed.get("folder", "")))
	_expect(_matches(resumed).size() == _matches(straight).size(), "切り詰めて再開した試合の行数が通しと一致する（二重の行なし）")
	_expect(_same(_matches(straight), _matches(resumed)), "切り詰めて再開すると試合の行が通しと一致する")
	_expect(_same(_teams(straight), _teams(resumed)), "切り詰めて再開すると順位表が通しと一致する")
	_expect(str(resumed.get("status", "")) == "matchday_limit", "切り詰めて再開した状態が matchday_limit")


# {
#   責務: [_check_trim_rows: LeagueEvalStore.trim_rows が先頭の行だけを残し、途中で切れた末尾を数えずに落とすことを確かめます]
#   処理: [1: 三行と途中で切れた末尾の一行を書く; 2: 五行まで指定して、あるだけの三行と末尾の除去を確かめる; 3: 二行まで指定して、先頭の二行だけになることを確かめる]
#   引数: []
#   戻り値: [void: 照合の結果を数えます]
#   副作用: [検査用フォルダにファイルを書きます]
# }
func _check_trim_rows() -> void:
	var path: String = _scratch.path_join("trim.jsonl")
	var handle: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	handle.store_string('{"a":1}\n{"a":2}\n{"a":3}\n{"a":4\n')
	handle.close()
	_expect(LeagueEvalStore.trim_rows(path, 5) == OK, "行数より多い指定の切り詰めは成功する")
	_expect(LeagueEvalStore.count_lines(path) == 3, "途中で切れた末尾は数えずに落とし、あるだけの三行を残す")
	_expect(LeagueEvalStore.trim_rows(path, 2) == OK, "二行までの切り詰めは成功する")
	var kept: Array = LeagueEvalStore.read_rows(path)
	_expect(kept.size() == 2 and JsonValue.integer((kept[1] as Dictionary).get("a", 0)) == 2, "二行まで指定すると先頭の二行だけが残る")


# {
#   責務: [_check_step_limit_override: 再開のとき --step-limit があれば保存された刻みの上限を上書きし、0以下は1にすることを確かめます]
#   処理: [1: 保存された刻みの上限を600にした設定を作る; 2: --step-limit 50 で50になることを見る; 3: --step-limit 0 で1になることを見る; 4: 指定が無ければ保存された値のままを見る]
#   引数: []
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_step_limit_override() -> void:
	var saved: Dictionary = _config(0, "1")
	saved["step_limit"] = 600
	var flags: PackedStringArray = LeagueEvalOptions.FLAGS
	var options: PackedStringArray = LeagueEvalOptions.OPTIONS
	var fifty: CliOptions = CliOptions.parse(PackedStringArray(["--step-limit", "50"]), flags, options)
	var zero: CliOptions = CliOptions.parse(PackedStringArray(["--step-limit", "0"]), flags, options)
	var none: CliOptions = CliOptions.parse(PackedStringArray([]), flags, options)
	var fifty_config: Dictionary = LeagueEvalOptions.resume_config(saved, fifty, LeagueEvalOptions.parse_numbers(fifty))
	var zero_config: Dictionary = LeagueEvalOptions.resume_config(saved, zero, LeagueEvalOptions.parse_numbers(zero))
	var none_config: Dictionary = LeagueEvalOptions.resume_config(saved, none, LeagueEvalOptions.parse_numbers(none))
	_expect(JsonValue.integer(fifty_config.get("step_limit", 0)) == 50, "再開で --step-limit 50 があれば刻みの上限を50にする")
	_expect(JsonValue.integer(zero_config.get("step_limit", 0)) == 1, "再開で --step-limit 0 なら刻みの上限を1にする")
	_expect(JsonValue.integer(none_config.get("step_limit", 0)) == 600, "再開で --step-limit が無ければ保存された刻みの上限のままにする")


# {
#   責務: [_counting_play: _fake_play と同じ結果を返し、計算した試合のIDを渡された配列へ足す計算の差し込みです（計算しなかったことの検査用）]
#   処理: [1: 試合のIDを counter に足す; 2: _fake_play の結果を返す]
#   引数: [fixture: 試合; home: ホーム; away: アウェイ; should_stop: 中止の問い合わせ; counter: 計算した試合IDを足す配列（束縛で渡す）]
#   戻り値: [Dictionary: 試合の結果]
# }
func _counting_play(fixture: Dictionary, home: Dictionary, away: Dictionary, should_stop: Callable, counter: Array) -> Dictionary:
	counter.append(str(fixture.get("id", "")))
	return _fake_play(fixture, home, away, should_stop)


# {
#   責務: [_check_fixture: 検査用の試合（ID だけを持つ）を作ります]
#   処理: [1: 番号つきの試合IDを作る; 2: 2チームのIDを入れた辞書を返す]
#   引数: [index: 試合の番号]
#   戻り値: [Dictionary: 試合]
# }
func _check_fixture(index: int) -> Dictionary:
	return {"id": "league-eval-check:R1:M%d" % (index + 1), "home_id": "h", "away_id": "a", "home_name": "", "away_name": ""}


# {
#   責務: [_job: LeagueEvalJob に渡す仕事の辞書を作ります]
#   処理: [1: 試合と2チームの入力を入れる; 2: 刻み上限・AI倍率・観測の間隔を入れる]
#   引数: [fixture: 試合; home: ホーム; away: アウェイ; step_limit: 刻み上限; sample: 観測の間隔]
#   戻り値: [Dictionary: 仕事の辞書]
# }
func _job(fixture: Dictionary, home: Dictionary, away: Dictionary, step_limit: int, sample: int) -> Dictionary:
	return {"fixture": fixture, "home": home, "away": away, "step_limit": step_limit, "ai_rethink_multiplier": 1.0, "sample_every_steps": sample}


# {
#   責務: [_pool_run: 試合の仕事を本数を指定して子プロセスで動かし、結果・使った子の番号を返します]
#   処理: [1: 親を作って仕事を渡す; 2: 完了まで待つ（時間の上限つき）; 3: 結果と子の番号を取り、親を片付ける]
#   引数: [jobs: 仕事の配列; workers: 子の本数]
#   戻り値: [Dictionary: results（仕事と同じ順の結果）・pids（起動した子の番号）]
#   副作用: [子プロセスを起動し、終わったら片付けます]
# }
func _pool_run(jobs: Array, workers: int) -> Dictionary:
	var pool: WorkerJobPool = WorkerJobPool.new(WorkerJobRegistry.KIND_LEAGUE_EVAL, workers, 1.0, Callable(LeagueEvalJob, "run"))
	pool.begin(jobs)
	var started: int = Time.get_ticks_msec()
	while not pool.poll():
		if Time.get_ticks_msec() - started > CHILD_TIMEOUT_MSEC:
			break
		OS.delay_msec(CHILD_WAIT_MSEC)
	var results: Array = pool.results()
	var pids: Array = pool.spawned_pids()
	pool.dispose()
	return {"results": results, "pids": pids}


# {
#   責務: [_pids_gone: 子の番号がすべて終わっているかを、少しの間待って確かめます]
#   処理: [1: 生きている番号が無くなるまで短く待つ（上限つき）; 2: 全て無ければ真を返す]
#   引数: [pids: 子の番号の配列]
#   戻り値: [bool: 全て終わっていれば真]
# }
func _pids_gone(pids: Array) -> bool:
	var started: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < 3000:
		var alive: bool = false
		for pid_value: Variant in pids:
			if WorkerProcess.pid_is_alive(pid_value as int):
				alive = true
		if not alive:
			return true
		OS.delay_msec(CHILD_WAIT_MSEC)
	return false


# {
#   責務: [_same_rows: 仕事の結果の配列を、時刻の欄を除いて比べます]
#   処理: [1: 件数を比べる; 2: 各行の時刻の欄を外して _same で比べる]
#   引数: [left: 結果の配列; right: 結果の配列]
#   戻り値: [bool: 一致すれば真]
# }
func _same_rows(left: Array, right: Array) -> bool:
	if left.size() != right.size():
		return false
	for index: int in range(left.size()):
		var a: Dictionary = (left[index] as Dictionary).duplicate(true)
		var b: Dictionary = (right[index] as Dictionary).duplicate(true)
		for key: String in TIMED_KEYS:
			a.erase(key)
			b.erase(key)
		if not _same(a, b):
			return false
	return true


# {
#   責務: [_has_event: 記録の行の中に、指定の出来事の行があるかを返します]
#   処理: [1: 行を順に見て event の欄を比べる]
#   引数: [rows: 記録の行の配列; event: 出来事の名前]
#   戻り値: [bool: あれば真]
# }
func _has_event(rows: Array, event: String) -> bool:
	for row_value: Variant in rows:
		if str((row_value as Dictionary).get("event", "")) == event:
			return true
	return false


# {
#   責務: [_rejecting_play: 一日目の一試合を拒否された結果にする計算の差し込みです（評価の失敗の検査用）]
#   処理: [1: 試合IDが一日目の試合なら拒否の結果を返す; 2: それ以外は _fake_play と同じ]
#   引数: [fixture: 試合; home: ホーム; away: アウェイ; should_stop: 中止の問い合わせ]
#   戻り値: [Dictionary: 試合の結果]
# }
func _rejecting_play(fixture: Dictionary, home: Dictionary, away: Dictionary, should_stop: Callable) -> Dictionary:
	if str(fixture.get("id", "")).contains(":R1:M1"):
		return {"fulltime": false, "finish_reason": "rejected", "failure": "検査用の拒否", "engine_steps": 0, "game_time": 0.0, "wall_seconds": 0.0}
	return _fake_play(fixture, home, away, should_stop)


# {
#   責務: [_fake_play: 試合の結果を試合IDから決まる値で返す計算の差し込みです（子プロセスを使わない検査用）]
#   処理: [1: 試合IDのハッシュから得点を決める; 2: 完走の結果を作る]
#   引数: [fixture: 試合; home: ホーム; away: アウェイ; should_stop: 中止の問い合わせ（未使用）]
#   戻り値: [Dictionary: 試合の結果]
# }
func _fake_play(fixture: Dictionary, _home: Dictionary, _away: Dictionary, _should_stop: Callable) -> Dictionary:
	var seed_value: int = absi(str(fixture.get("id", "")).hash())
	return {
		"fulltime": true, "finish_reason": "fulltime", "home_score": seed_value % 4, "away_score": (seed_value >> 3) % 3,
		"home_shots": 5 + seed_value % 6, "away_shots": 4 + (seed_value >> 2) % 5, "home_possession": 55.0, "away_possession": 45.0,
		"goal_scorers": [], "engine_steps": 120, "wall_seconds": 0.0,
	}


# {
#   責務: [_failing_play: 一日目の試合だけ完走しない結果を返す計算の差し込みです（未完走の記録の検査用）]
#   処理: [1: 試合IDが一日目の試合なら完走しない結果を返す; 2: それ以外は _fake_play と同じ]
#   引数: [fixture: 試合; home: ホーム; away: アウェイ; should_stop: 中止の問い合わせ]
#   戻り値: [Dictionary: 試合の結果]
# }
func _failing_play(fixture: Dictionary, home: Dictionary, away: Dictionary, should_stop: Callable) -> Dictionary:
	if str(fixture.get("id", "")).contains(":R1:M1"):
		return {"fulltime": false, "finish_reason": "step_limit", "engine_steps": 10, "wall_seconds": 0.0}
	return _fake_play(fixture, home, away, should_stop)


# {
#   責務: [_matches: 保存先の matches.jsonl の行を、時刻の項目を除いて返します]
#   処理: [1: 行を読む; 2: 時刻の項目を外す]
#   引数: [result: _run_case の結果]
#   戻り値: [Array: 試合の行]
# }
func _matches(result: Dictionary) -> Array:
	var rows: Array = LeagueEvalStore.read_rows(str(result.get("folder", "")).path_join("matches.jsonl"))
	var cleaned: Array = []
	for row_value: Variant in rows:
		var row: Dictionary = (row_value as Dictionary).duplicate(true)
		for key: String in IGNORED_KEYS:
			row.erase(key)
		cleaned.append(row)
	return cleaned


# {
#   責務: [_teams: 保存先の summary.json の順位表を返します]
#   処理: [1: summary の teams を取り出す]
#   引数: [result: _run_case の結果]
#   戻り値: [Array: チームの行]
# }
func _teams(result: Dictionary) -> Array:
	var summary: Dictionary = result.get("summary", {}) as Dictionary
	return summary.get("teams", []) as Array


# {
#   責務: [_remove_tree: 検査用のフォルダを中身ごと消します（検査の後始末）]
#   処理: [1: 中身を再帰的に消す; 2: 空のフォルダを消す]
#   引数: [path: 消す絶対パス]
#   戻り値: [void: 消せたら何もしない]
#   副作用: [検査用フォルダを削除します（利用者の保存先は対象外）]
# }
func _remove_tree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for entry: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(entry))
	for entry: String in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(entry))
	DirAccess.remove_absolute(path)


# {
#   責務: [_same: 二つの値が同じか（数の型の違いを無視して）を再帰的に比べます]
#   処理: [1: 数は差が小さければ同じとする; 2: 辞書と配列は中身を比べる; 3: それ以外は等しさを比べる]
#   引数: [left: 左の値; right: 右の値]
#   戻り値: [bool: 同じならtrue]
# }
func _same(left: Variant, right: Variant) -> bool:
	if left is int or left is float:
		if not (right is int or right is float):
			return false
		return absf(float(JsonValue.number(left, 0.0)) - float(JsonValue.number(right, 0.0))) < 0.000000001
	if left is Dictionary:
		if not right is Dictionary:
			return false
		var left_dict: Dictionary = left as Dictionary
		var right_dict: Dictionary = right as Dictionary
		if left_dict.size() != right_dict.size():
			return false
		for key: Variant in left_dict.keys():
			if not right_dict.has(key) or not _same(left_dict[key], right_dict[key]):
				return false
		return true
	if left is Array:
		if not right is Array:
			return false
		var left_array: Array = left as Array
		var right_array: Array = right as Array
		if left_array.size() != right_array.size():
			return false
		for index: int in range(left_array.size()):
			if not _same(left_array[index], right_array[index]):
				return false
		return true
	return left == right


# {
#   責務: [_expect: 一つの条件を数え、満たされなければ名前を表示します]
#   処理: [1: 件数を増やす; 2: 満たされなければ失敗の件数を増やし名前を表示する]
#   引数: [condition: 満たすべき条件; label: 検査の名前]
#   戻り値: [void: 件数を更新します]
# }
func _expect(condition: bool, label: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("FAILED: ", label)


# {
#   責務: [_finish: 件数を表示して終了コードを決めます]
#   処理: [1: 完了マーカーと件数を表示する; 2: 失敗が無ければ0、あれば1で終了する]
#   引数: []
#   戻り値: [void: 終了コードを設定して終了します]
# }
func _finish() -> void:
	print(MARKER, ": assertions=", _assertions, " failures=", _failures)
	quit(0 if _failures == 0 else 1)
