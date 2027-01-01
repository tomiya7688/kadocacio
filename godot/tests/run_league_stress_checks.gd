# {
#   責務: [run_league_stress_checks: 90試合の負荷試験の集計・対戦表の並び・終了コード・引数の解釈を、Python参照fixtureと単体の値で照合します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数]
#   補足: [--oracle にPython参照fixtureのパスを渡します。画面は開かず、CLIの実プロセスの検査は godot_evaluator_cli_checks.py 側で行います]
# }
extends SceneTree

const MARKER: String = "KADOCALCIO_LEAGUE_STRESS_TESTS"
const CLI_SCRIPT: String = "res://scripts/evaluator/league_stress_cli.gd"
const TOLERANCE: float = 0.0005

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_PlayingRun: 試合中の判定だけを常に真にした負荷試験の部品です。画面を開かずに描画の信号の処理を試すために使います]
#   補足: [_is_playingだけを上書きします。他の処理は LeagueStressRun のものをそのまま使います]
# }
class _PlayingRun extends LeagueStressRun:
	func _is_playing() -> bool:
		return true


# {
#   責務: [_initialize: fixtureを読み、各検査を順に行って完了マーカーを出します]
#   処理: [1: --oracle を読む; 2: 集計の式を照合する; 3: 描画と処理の時間の要約を照合する; 4: 対戦表の並びを照合する; 5: 終了コードを照合する; 6: 代替への切り替えの通知を照合する; 7: 引数の解釈を照合する; 8: 常駐メモリの読みを照合する; 9: 出力ファイルの置換と新規書込みを照合する; 10: JSONのASCII化を照合する; 11: 件数を出して終える]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	var loaded: Dictionary = StrictJsonReader.read_file(str(_arguments().get("oracle", "")))
	if not loaded.get("data") is Dictionary:
		_expect(false, "fixtureの読込み")
		_finish()
		return
	var oracle: Dictionary = loaded["data"] as Dictionary
	_check_timing(oracle)
	_check_draw_timing()
	_check_fixtures(oracle)
	_check_exit_codes()
	_check_worker_fallback()
	_check_arguments()
	_check_process_memory()
	_check_output_files()
	_check_ascii_json()
	_finish()


# {
#   責務: [_arguments: 引数の名前と値の組を辞書にします]
#   処理: [1: 「--」より後ろを二つずつ読む; 2: 名前の「--」を外して辞書に入れる]
#   引数: []
#   戻り値: [Dictionary: 名前から値の辞書]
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
#   責務: [_check_timing: 計測の集計をPython参照の値（平均・百分位・閾値の件数）と照合します]
#   処理: [1: 参照fixtureの各標本を秒の配列にする; 2: LeagueStressTiming.summary の結果を参照と比べる]
#   引数: [oracle: fixtureの本体]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_timing(oracle: Dictionary) -> void:
	for entry_value: Variant in oracle["timing"] as Array:
		var entry: Dictionary = entry_value as Dictionary
		var samples: PackedFloat64Array = PackedFloat64Array()
		for value: Variant in entry["samples"] as Array:
			var number: float = value
			samples.append(number)
		var actual: Dictionary = LeagueStressTiming.summary(samples)
		var same: bool = _same(entry["summary"], actual, TOLERANCE)
		if not same:
			print("  期待: ", JSON.stringify(entry["summary"]), " 実際: ", JSON.stringify(actual))
		_expect(same, "計測の集計: " + str(entry["name"]))


# {
#   責務: [_check_draw_timing: 描画の信号の処理を直接呼び、試合中のコマの script_time と draw_time が要約に入ること、描画の信号が無ければ draw_time が null で未計測の理由が残ること、終わった後は記録しないことを確かめます]
#   処理: [1: 試合中の部品で処理と描画の信号の処理を順に呼び、script_time と draw_time の件数を照合する; 2: unmeasured から draw_time が外れていることを照合する; 3: 終わった後に呼んでも件数が増えないことを照合する; 4: 試合外の部品で描画の標本が無く draw_time が null で理由が残ることを照合する]
#   引数: []
#   戻り値: [void: 照合の結果を数えます]
#   補足: [画面は開かず、信号の処理関数を直接呼びます（描画の信号は headless では来ないため）]
# }
func _check_draw_timing() -> void:
	var playing: LeagueStressRun = _PlayingRun.new()
	playing.call("_on_frame_process")
	playing.call("_on_frame_pre_draw")
	playing.call("_on_frame_post_draw")
	var played: Dictionary = playing.call("_summary", false) as Dictionary
	_expect(_sample_count(played["script_time"]) == 1, "script_time: 試合中の1コマが入る")
	_expect(_sample_count(played["draw_time"]) == 1, "draw_time: 試合中の1コマが入る")
	_expect(not (played["unmeasured"] as Dictionary).has("draw_time"), "draw_time を計測できた時は unmeasured に入らない")
	playing._done = true
	playing.call("_on_frame_process")
	playing.call("_on_frame_pre_draw")
	playing.call("_on_frame_post_draw")
	var after: Dictionary = playing.call("_summary", false) as Dictionary
	_expect(_sample_count(after["script_time"]) == 1, "終わった後のコマは script_time に記録しない")
	_expect(_sample_count(after["draw_time"]) == 1, "終わった後のコマは draw_time に記録しない")
	playing.free()
	var idle: LeagueStressRun = LeagueStressRun.new()
	idle.call("_on_frame_process")
	idle.call("_on_frame_pre_draw")
	idle.call("_on_frame_post_draw")
	var quiet: Dictionary = idle.call("_summary", false) as Dictionary
	_expect(quiet["draw_time"] == null, "描画の信号が無ければ draw_time は null")
	_expect(str((quiet["unmeasured"] as Dictionary).get("draw_time", "")) == LeagueStressRun.UNMEASURED_DRAW, "draw_time が未計測の時は unmeasured に理由が残る")
	_expect(_sample_count(quiet["script_time"]) == 0, "試合外のコマは script_time に入らない")
	idle.free()


# {
#   責務: [_sample_count: 要約の辞書の件数（samples）を返します（辞書でなければ -1）]
#   処理: [1: 値が辞書か確かめる; 2: 件数を整数として読む; 3: 辞書でなければ -1を返す]
#   引数: [summary: LeagueStressTiming.summary の結果、またはnull]
#   戻り値: [int: 件数（辞書でなければ -1）]
# }
func _sample_count(summary: Variant) -> int:
	if not summary is Dictionary:
		return -1
	var count: int = (summary as Dictionary)["samples"]
	return count


# {
#   責務: [_check_fixtures: 対戦表の並びと項目をPython参照の対戦表と照合します（選択肢が2つ未満なら空）]
#   処理: [1: 参照fixtureの各場合の選択肢と件数を読む; 2: LeagueStressFixtures.build の結果を参照と比べる]
#   引数: [oracle: fixtureの本体]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_fixtures(oracle: Dictionary) -> void:
	for entry_value: Variant in oracle["fixtures"] as Array:
		var entry: Dictionary = entry_value as Dictionary
		var match_count: int = entry["match_count"]
		var year: int = entry["year"]
		var day: int = entry["day"]
		var actual: Array = LeagueStressFixtures.build(entry["choices"] as Array, match_count, year, day, str(entry["league"]))
		_expect(_same(entry["expected"], actual, TOLERANCE), "対戦表: " + str(entry["name"]))


# {
#   責務: [_check_exit_codes: 集計から終了コード（0・3・4）を決める規則を単体の例で照合します]
#   処理: [1: 起動の失敗・計測の上限・エラー・未完了・代替への切り替え・正常の例を作る; 2: exit_code_for の結果を期待値と比べる]
#   引数: []
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_exit_codes() -> void:
	var cli: Script = load(CLI_SCRIPT) as Script
	var cases: Array = [
		[{"start_error": "起動できません", "errors": []}, 3, "起動の失敗は3"],
		[{"start_error": "起動できません", "errors": [], "notice": "代替へ落ちました"}, 3, "起動の失敗は通知があっても3"],
		[{"measurement_limit_reached": true, "unplayed_matches": 0, "errors": []}, 4, "計測の上限は4"],
		[{"measurement_limit_reached": false, "unplayed_matches": 0, "errors": ["試合のエラー"]}, 4, "試合のエラーは4"],
		[{"measurement_limit_reached": false, "unplayed_matches": 2, "errors": []}, 4, "未完了の試合は4"],
		[{"measurement_limit_reached": false, "unplayed_matches": 0, "errors": [], "notice": "代替へ落ちました"}, 4, "代替への切り替えは4"],
		[{"measurement_limit_reached": false, "unplayed_matches": 0, "errors": [], "notice": ""}, 0, "通知が空文字なら0"],
		[{"measurement_limit_reached": false, "unplayed_matches": 0, "errors": []}, 0, "正常は0"],
	]
	for case_value: Variant in cases:
		var item: Array = case_value as Array
		var expected_code: int = item[1]
		var actual_code: int = cli.call("exit_code_for", item[0])
		_expect(actual_code == expected_code, "終了コード: " + str(item[2]))


# {
#   責務: [_check_worker_fallback: 代替へ落ちた通知が警告と文言に入ること、締めた後も通知が残ること、進行が無い時は空文字になることを確かめます]
#   処理: [1: 通知つきの集計から結果を作り、警告 worker-fallback と終了コード4を照合する; 2: 4の文言に計算方式の切り替えが入ることを照合する; 3: 締めた後の裏の計算の部品が通知を残すことを照合する; 4: 進行の無い要約の notice が空文字であることを照合する]
#   引数: []
#   戻り値: [void: 照合の結果を数えます]
#   補足: [実際の代替スレッドは起動せず、部品の通知を直接設定します（子プロセスの起動失敗はWindowsでERRORを出すため）]
# }
func _check_worker_fallback() -> void:
	var cli: Script = load(CLI_SCRIPT) as Script
	var notice: String = "計算用プロセスを起動できないため、1本のスレッドで計算しました"
	var noticed: Dictionary = {"measurement_limit_reached": false, "unplayed_matches": 0, "errors": [], "notice": notice}
	var code: int = cli.call("exit_code_for", noticed)
	var result: Dictionary = cli.call("_result", noticed, code) as Dictionary
	var payload: Dictionary = result["payload"] as Dictionary
	var found: bool = false
	for issue_value: Variant in payload["warnings"] as Array:
		var issue: Dictionary = issue_value as Dictionary
		if str(issue["rule"]) == "worker-fallback" and str(issue["reason"]) == notice:
			found = true
	_expect(found, "代替への切り替えは警告 worker-fallback になる")
	var result_code: int = result["exit_code"]
	_expect(result_code == 4, "代替への切り替えの結果は終了コード4")
	var message: String = str(cli.call("_message_for", 4))
	_expect(message.contains("計算方式の切り替え"), "終了コード4の文に計算方式の切り替えが入る")
	var batch: LeagueMatchBatch = LeagueMatchBatch.new(LeagueSeasonState.new(), Callable())
	batch.set("_notice", notice)
	batch.call("_finish")
	_expect(batch.notice() == notice, "締めた後も代替の通知を読める")
	var run: LeagueStressRun = LeagueStressRun.new()
	var idle: Dictionary = run.call("_summary", false) as Dictionary
	_expect(str(idle.get("notice", "未設定")) == "", "進行が無い時の要約の notice は空文字")
	run.free()


# {
#   責務: [_check_arguments: 引数の解釈（既定値・下限・数字でない値・未知の引数）を単体の例で照合します]
#   処理: [1: 既定値と下限の例を解釈して値を比べる; 2: 数字でない値と未知の引数が誤りになることを確かめる]
#   引数: []
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_arguments() -> void:
	var cli: Script = load(CLI_SCRIPT) as Script
	var defaults: Dictionary = _settings(cli, PackedStringArray([]))
	_expect(_ok(defaults), "既定の引数は受け入れる")
	var settings: Dictionary = defaults["settings"] as Dictionary
	_expect(_is_number(settings, "matches", 90) and _is_number(settings, "speed", 1), "既定の試合数と速度")
	_expect(_is_seconds(settings, 30.0), "既定の計測秒")
	var floored: Dictionary = _settings(cli, PackedStringArray(["--matches", "1", "--speed", "0", "--seconds", "1"]))
	var low: Dictionary = floored["settings"] as Dictionary
	_expect(_is_number(low, "matches", 2) and _is_number(low, "speed", 1), "試合数と速度は下限へ上げる")
	_expect(_is_seconds(low, 5.0), "計測秒は5へ上げる")
	var given: Dictionary = _settings(cli, PackedStringArray(["--matches", "7", "--speed", "3", "--seconds", "12.5"]))
	var high: Dictionary = given["settings"] as Dictionary
	_expect(_is_number(high, "matches", 7) and _is_number(high, "speed", 3) and _is_seconds(high, 12.5), "指定の値をそのまま使う")
	_expect(not _ok(_settings(cli, PackedStringArray(["--matches", "x"]))), "--matches の数字でない値は誤り")
	_expect(not _ok(_settings(cli, PackedStringArray(["--speed", "1.5"]))), "--speed の小数は誤り")
	_expect(not _ok(_settings(cli, PackedStringArray(["--seconds", "abc"]))), "--seconds の文字は誤り")
	var unknown: CliOptions = cli.call("parse_arguments", PackedStringArray(["--bogus"])) as CliOptions
	_expect(not unknown.error.is_empty(), "未知の引数は誤り")


# {
#   責務: [_check_process_memory: 常駐メモリの読みが、Linuxでは正の値、それ以外では0になることを確かめます]
#   処理: [1: ProcessMemory.rss_kb を呼ぶ; 2: Linuxなら正の値、それ以外なら0であることを照合する]
#   引数: []
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_process_memory() -> void:
	var kb: int = ProcessMemory.rss_kb()
	if OS.get_name() == "Linux":
		_expect(kb > 0, "常駐メモリ（Linuxは正の値）: %d" % kb)
	else:
		_expect(kb == 0, "常駐メモリ（Linux以外は0）")


# {
#   責務: [_check_output_files: 出力ファイルの置換が成功で中身を変え、失敗で元を残し、新規書込みが既存を消さないことを確かめます]
#   処理: [1: 隔離フォルダを作る; 2: 既存のファイルを置換して中身が変わることを照合する; 3: 存在しないフォルダへの置換が失敗し、元が残ることを照合する; 4: 同名のフォルダへの置換が失敗し、フォルダが残ることを照合する; 5: 既存への新規書込みが失敗し、中身が残ることを照合する; 6: 隔離フォルダを片付ける]
#   引数: []
#   戻り値: [void: 照合の結果を数えます]
#   副作用: [OSの一時フォルダに隔離フォルダを作り、終わりに消します]
# }
func _check_output_files() -> void:
	var folder: String = OS.get_temp_dir().path_join("kadocalcio_stress_checks_%d" % randi())
	DirAccess.make_dir_recursive_absolute(folder)
	var target: String = folder.path_join("result.json")
	_write_text(target, "元")
	var replaced: Error = CliOutputFiles.replace(target, "新しい")
	_expect(replaced == OK and _read_text(target) == "新しい", "置換は成功で中身を変える")
	var missing: Error = CliOutputFiles.replace(folder.path_join("missing").path_join("x.json"), "新しい")
	_expect(missing != OK, "存在しないフォルダへの置換は失敗する")
	_expect(_read_text(target) == "新しい", "置換に失敗しても元の中身を残す")
	var blocker: String = folder.path_join("blocker.json")
	DirAccess.make_dir_recursive_absolute(blocker)
	_write_text(blocker.path_join("child.txt"), "子")
	var blocked: Error = CliOutputFiles.replace(blocker, "新しい")
	_expect(blocked != OK and DirAccess.dir_exists_absolute(blocker), "置換に失敗したら同名のフォルダを残す")
	_expect(_read_text(blocker.path_join("child.txt")) == "子", "置換に失敗したら中身を残す")
	var existing: Error = CliOutputFiles.write_new(target, "別")
	_expect(existing == ERR_ALREADY_EXISTS and _read_text(target) == "新しい", "新規書込みは既存を消さない")
	_remove_folder(folder)


# {
#   責務: [_check_ascii_json: U+FFFFを超える文字を含むJSONがASCIIだけになり、読み直すと元の文字に戻ることを確かめます]
#   処理: [1: 絵文字と日本語を含むJSON文字列を作る; 2: CliConsole.ascii_json で変換する; 3: 全ての文字がASCIIであることを照合する; 4: JSON.parse_string で読み直し、元の文字と同じことを照合する]
#   引数: []
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_ascii_json() -> void:
	var sample: String = "絵文字😀と日本語"
	var text: String = JSON.stringify({"text": sample})
	var ascii: String = CliConsole.ascii_json(text)
	var only_ascii: bool = true
	for index: int in ascii.length():
		if ascii.unicode_at(index) >= 128:
			only_ascii = false
	_expect(only_ascii, "JSONの変換後はASCIIだけになる")
	var parsed: Variant = JSON.parse_string(ascii)
	_expect(parsed is Dictionary and str((parsed as Dictionary).get("text", "")) == sample, "変換後のJSONは元の文字に戻る")


# {
#   責務: [_write_text: 文字列をファイルへ書きます（検査の準備用）]
#   処理: [1: 書込みを開く; 2: 文字列を書いて閉じる]
#   引数: [path: 書込み先の絶対パス; text: 書く文字列]
#   戻り値: [void]
#   副作用: [ファイルを作るか上書きします]
# }
func _write_text(path: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


# {
#   責務: [_read_text: ファイルの中身を文字列で返します（読めなければ空）]
#   処理: [1: 読めるか確かめる; 2: 中身を文字列で返す]
#   引数: [path: 読むファイルの絶対パス]
#   戻り値: [String: 中身（読めなければ空）]
# }
func _read_text(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)


# {
#   責務: [_remove_folder: 検査が作った隔離フォルダを、中身ごと消します（直下の一段のみ対応）]
#   処理: [1: 直下のファイルを消す; 2: 直下のフォルダの中のファイルを消してそのフォルダを消す; 3: 自分自身を消す]
#   引数: [folder: 隔離フォルダの絶対パス]
#   戻り値: [void]
#   副作用: [隔離フォルダの中身と自身を消します]
# }
func _remove_folder(folder: String) -> void:
	var dir: DirAccess = DirAccess.open(folder)
	if dir == null:
		return
	for name: String in dir.get_files():
		DirAccess.remove_absolute(folder.path_join(name))
	for name: String in dir.get_directories():
		var child: String = folder.path_join(name)
		for child_name: String in DirAccess.get_files_at(child):
			DirAccess.remove_absolute(child.path_join(child_name))
		DirAccess.remove_absolute(child)
	DirAccess.remove_absolute(folder)


# {
#   責務: [_settings: 引数の配列を解釈し、CLIの設定の解釈の結果を返します]
#   処理: [1: parse_arguments で解釈する; 2: parse_settings の結果を返す]
#   引数: [cli: CLIのスクリプト; args: 引数の配列]
#   戻り値: [Dictionary: parse_settings の結果（ok・message・settings）]
# }
func _settings(cli: Script, args: PackedStringArray) -> Dictionary:
	var parsed: CliOptions = cli.call("parse_arguments", args) as CliOptions
	return cli.call("parse_settings", parsed) as Dictionary


# {
#   責務: [_ok: 引数の解釈の結果が受け入れ（ok）かを返します]
#   処理: [1: 辞書の ok を真偽値として読む]
#   引数: [result: parse_settings の結果]
#   戻り値: [bool: 受け入れならtrue]
# }
func _ok(result: Dictionary) -> bool:
	var accepted: bool = result["ok"]
	return accepted


# {
#   責務: [_is_number: 設定の整数の項目が期待値と同じかを返します]
#   処理: [1: 項目を整数として読む; 2: 期待値と比べる]
#   引数: [settings: 設定の辞書; key: 項目の名前; expected: 期待の整数]
#   戻り値: [bool: 同じならtrue]
# }
func _is_number(settings: Dictionary, key: String, expected: int) -> bool:
	var value: int = JsonValue.integer(settings[key])
	return value == expected


# {
#   責務: [_is_seconds: 設定の計測秒が期待値と同じかを許容誤差つきで返します]
#   処理: [1: 項目を小数として読む; 2: 期待値と比べる]
#   引数: [settings: 設定の辞書; expected: 期待の秒]
#   戻り値: [bool: 同じならtrue]
# }
func _is_seconds(settings: Dictionary, expected: float) -> bool:
	var value: float = JsonValue.number(settings["seconds"], -1.0)
	return is_equal_approx(value, expected)


# {
#   責務: [_same: 期待値と実際の値が同じかを、数値は許容誤差つき・辞書と配列は中身まで比べて返します]
#   処理: [1: null は両方 null の時だけ同じ; 2: 数値同士は許容誤差で比べる; 3: 辞書は項目数と各項目を比べる; 4: 配列は件数と各要素を比べる; 5: それ以外は == で比べる]
#   引数: [expected: 参照の値; actual: 実際の値; tolerance: 数値の許容誤差]
#   戻り値: [bool: 同じならtrue]
# }
func _same(expected: Variant, actual: Variant, tolerance: float) -> bool:
	if expected == null or actual == null:
		return expected == actual
	if (expected is int or expected is float) and (actual is int or actual is float):
		var left_number: float = expected
		var right_number: float = actual
		return absf(left_number - right_number) <= tolerance
	if expected is Dictionary and actual is Dictionary:
		var left: Dictionary = expected as Dictionary
		var right: Dictionary = actual as Dictionary
		if left.size() != right.size():
			return false
		for key: Variant in left.keys():
			if not right.has(key) or not _same(left[key], right[key], tolerance):
				return false
		return true
	if expected is Array and actual is Array:
		var expected_items: Array = expected as Array
		var actual_items: Array = actual as Array
		if expected_items.size() != actual_items.size():
			return false
		for index: int in expected_items.size():
			if not _same(expected_items[index], actual_items[index], tolerance):
				return false
		return true
	return expected == actual


# {
#   責務: [_expect: 検査の条件を一件数え、満たされなければ名前を表示します]
#   処理: [1: 条件の件数を増やす; 2: 偽なら失敗の件数を増やして名前を表示する]
#   引数: [condition: 満たすべき条件; label: 検査の名前]
#   戻り値: [void]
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
