# {
#   責務: [run_league_evaluator_checks: リーグ評価CLIの集計・CSV・小数表記・--processes の検査をPython参照fixtureと照合し、通し・再開・失敗の記録・本数による一致を確かめます]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _scratch: 検査の出力先の絶対パス]
#   補足: [--oracle にPython参照fixtureのパスを渡します。試合は決まった計算の差し込み（play_override）で置き換え、子プロセスは使いません。子プロセスの検査はCLI検査側で行います]
# }
extends SceneTree

const MARKER: String = "KADOCALCIO_LEAGUE_EVALUATOR_TESTS"
const CLI_SCRIPT: String = "res://scripts/evaluator/league_evaluator_cli.gd"
const IGNORED_KEYS: Array[String] = ["recorded_at", "created_at"]

var _assertions: int = 0
var _failures: int = 0
var _scratch: String = ""


# {
#   責務: [_initialize: fixtureを読み、各検査を順に行って完了マーカーを出します]
#   処理: [1: --oracle を読む; 2: 集計・CSV・小数表記・--processes を照合する; 3: 通し・本数による一致・再開・失敗の記録を確かめる; 4: 件数を出して終了する]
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
	_check_runs()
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
	var rows: Array = oracle["rows"] as Array
	var seasons: Array = oracle["seasons"] as Array
	var summary: Dictionary = LeagueEvalReport.build_summary(rows, seasons, "completed", 0.0)
	_expect(_same(oracle["summary"], summary), "summaryがPython参照と一致する")
	var csv: Dictionary = oracle["csv"] as Dictionary
	var team_text: String = LeagueEvalReport.csv_text(LeagueEvalReport.team_rows(rows), LeagueEvalReport.TEAM_CSV_KEYS)
	_expect_text(str(csv["team_summary"]), team_text, "team_summary.csvがPython参照と一致する")
	var command_text: String = LeagueEvalReport.csv_text(LeagueEvalReport.command_rows(rows), [])
	_expect_text(str(csv["commands"]), command_text, "commands.csvがPython参照と一致する")
	var performance_text: String = LeagueEvalReport.csv_text(LeagueEvalReport.performance_rows(rows), LeagueEvalReport.PERFORMANCE_CSV_KEYS)
	_expect_text(str(csv["performance"]), performance_text, "performance.csvがPython参照と一致する")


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
