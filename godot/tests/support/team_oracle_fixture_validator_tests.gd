# {
#   責務: [TeamOracleFixtureValidatorTests: 参照fixtureの欠落・型不正・正常な異常系ケースと、実際の読込経路を検査します]
#   フィールド: [_assertions: 実行した検査数; _failures: 不成立の検査数]
# }
class_name TeamOracleFixtureValidatorTests
extends RefCounted

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [run: fixture構造検査の回帰試験を実行し、呼び出し元へ集計を返します]
#   処理: [1: 集計を初期化します; 2: 構造・入力不変・実際の読込経路の検査を実行します; 3: 件数を返します]
#   引数: [read_fixture: 照合入口と同じ読込メソッド; fixture_path: 正常な参照fixture; broken_json_path: 意図的に壊れた隔離JSON]
#   戻り値: [Dictionary: assertionsとfailuresの整数件数です。プロセスの終了は呼び出し元が担当します]
# }
func run(read_fixture: Callable, fixture_path: String, broken_json_path: String) -> Dictionary:
	# 繰り返し実行でも前回の件数を引き継がず、同じ条件を確認します。
	_assertions = 0
	_failures = 0
	_test_top_level()
	_test_case_entries()
	_test_file_entries()
	_test_read_only_validation()
	_test_fixture_loading(read_fixture, fixture_path, broken_json_path)
	return {"assertions": _assertions, "failures": _failures}


# {
#   責務: [_build_fixture: 型検査に必要な最小の正常fixture構造を作ります]
#   処理: [1: 一ケース・一ファイル・catalog_rootを新しい可変値で組み立てます]
#   引数: []
#   戻り値: [Dictionary: 構造上有効なfixtureです。チーム自体の有効性やファイル実在は保証しません]
# }
func _build_fixture() -> Dictionary:
	# 本検査はメタデータの構造だけを対象にし、ゲームデータやファイルを作りません。
	return {"cases": [{"source": "case.json", "payload": {}, "valid": true, "choice": {}, "parameters": []}], "files": [{"path": "/fixture/file.json", "root": "/fixture", "source": "file.json"}], "catalog_root": "/fixture"}


# {
#   責務: [_test_top_level: 上位の型・必須項目・空ケースの拒否を検査します]
#   処理: [1: オブジェクト以外を拒否させます; 2: 各必須項目の欠落と型不正・空値を確認します]
#   引数: []
#   戻り値: [void: 不正入力の見逃しや項目経路の違いを失敗へ反映します]
# }
func _test_top_level() -> void:
	# JSONとして正しくても、照合対象の構造がなければ比較へ進めません。
	for value: Variant in [null, [], 0, {}]:
		_expect(not TeamOracleFixtureValidator.validate(value).is_empty(), "invalid fixture object")
	for field: String in ["cases", "files", "catalog_root"]:
		var missing: Dictionary = _build_fixture()
		missing.erase(field)
		_expect(TeamOracleFixtureValidator.validate(missing).contains("fixture." + field), "missing " + field)
	# filesの空配列は合成ケースだけの検査に使用でき、casesの空配列は許可しません。
	for change: Array in [["cases", null], ["cases", {}], ["cases", []], ["files", null], ["files", {}], ["catalog_root", 0], ["catalog_root", " "]]:
		var invalid: Dictionary = _build_fixture()
		invalid[change[0]] = change[1]
		_expect(TeamOracleFixtureValidator.validate(invalid).contains("fixture." + (change[0] as String)), "invalid top-level field")
	var without_files: Dictionary = _build_fixture()
	without_files["files"] = []
	_expect(TeamOracleFixtureValidator.validate(without_files).is_empty(), "synthetic-only file list")


# {
#   責務: [_test_case_entries: ケースの期待成否と比較値が型安全に扱えることを検査します]
#   処理: [1: ケースと必須項目の欠落・型を検査します; 2: 成功ケースの比較値を検査します; 3: 不正チームの期待ケースはpayloadの型を制限しないことを確認します]
#   引数: []
#   戻り値: [void: ケースの誤受理・誤拒否または不正な項目経路を失敗へ反映します]
# }
func _test_case_entries() -> void:
	# 成否を数値1へ置き換えた入力を、trueとして見逃してはいけません。
	var no_case: Dictionary = _build_fixture()
	no_case["cases"] = [null]
	_expect(TeamOracleFixtureValidator.validate(no_case).contains("fixture.cases[0]"), "case must be an object")
	for field: String in ["source", "payload", "valid", "choice", "parameters"]:
		var missing: Dictionary = _build_fixture()
		((missing["cases"] as Array)[0] as Dictionary).erase(field)
		_expect(TeamOracleFixtureValidator.validate(missing).contains("fixture.cases[0]." + field), "missing case " + field)
	for change: Array in [["source", null], ["source", ""], ["valid", 1], ["choice", []], ["parameters", {}]]:
		var invalid: Dictionary = _build_fixture()
		((invalid["cases"] as Array)[0] as Dictionary)[change[0]] = change[1]
		_expect(TeamOracleFixtureValidator.validate(invalid).contains("fixture.cases[0]." + (change[0] as String)), "invalid case field")
	# 不正チームの期待ケースはchoice・parametersを持たず、payloadがnullでも構いません。
	var expected_failure: Dictionary = _build_fixture()
	expected_failure["cases"] = [{"source": "invalid.json", "payload": null, "valid": false}]
	_expect(TeamOracleFixtureValidator.validate(expected_failure).is_empty(), "invalid-team case is valid metadata")


# {
#   責務: [_test_file_entries: ファイル照合指定の項目欠落と誤った文字列型を検査します]
#   処理: [1: オブジェクト以外を拒否させます; 2: path・root・sourceの欠落・空値・数値を拒否させます]
#   引数: []
#   戻り値: [void: 不正指定の見逃しや項目経路の違いを失敗へ反映します]
# }
func _test_file_entries() -> void:
	# ファイルを実際に開かず、I/O前の構造検査だけを確認します。
	var no_file: Dictionary = _build_fixture()
	no_file["files"] = [null]
	_expect(TeamOracleFixtureValidator.validate(no_file).contains("fixture.files[0]"), "file must be an object")
	for field: String in ["path", "root", "source"]:
		var missing: Dictionary = _build_fixture()
		((missing["files"] as Array)[0] as Dictionary).erase(field)
		_expect(TeamOracleFixtureValidator.validate(missing).contains("fixture.files[0]." + field), "missing file " + field)
		for value: Variant in ["", 1]:
			var invalid: Dictionary = _build_fixture()
			((invalid["files"] as Array)[0] as Dictionary)[field] = value
			_expect(TeamOracleFixtureValidator.validate(invalid).contains("fixture.files[0]." + field), "invalid file " + field)


# {
#   責務: [_test_read_only_validation: 構造検査が未知項目や入れ子の値を変えないことを確認します]
#   処理: [1: 拡張項目を持つ正常構造を作ります; 2: 検査前後の完全な値を比較します]
#   引数: []
#   戻り値: [void: 正常構造の拒否や入力の書換えを失敗へ反映します]
# }
func _test_read_only_validation() -> void:
	# 期待値や比較の入力は検査器から編集しません。
	var fixture: Dictionary = _build_fixture()
	fixture["extension"] = {"keep": [null, false, "日本語"]}
	var original: Dictionary = fixture.duplicate(true)
	_expect(TeamOracleFixtureValidator.validate(fixture).is_empty(), "valid fixture with extension")
	_expect(fixture == original, "fixture remains unchanged")


# {
#   責務: [_test_fixture_loading: 比較に使う実際の読込メソッドで成功・欠落・構文不正を検査します]
#   処理: [1: 正常fixtureの受理を確認します; 2: 欠落ファイルと壊れたJSONのdata・error・位置を確認します]
#   引数: [read_fixture: 照合入口の読込メソッド; fixture_path: 正常fixture; broken_json_path: runnerが生成した不正JSON]
#   戻り値: [void: 検査器と読込入口の接続漏れや、不正な成功値を失敗へ反映します]
# }
func _test_fixture_loading(read_fixture: Callable, fixture_path: String, broken_json_path: String) -> void:
	# 作成や保存はせず、正常・欠落・不正の参照値を同じ入口で読みます。
	var loaded: Dictionary = read_fixture.call(fixture_path) as Dictionary
	_expect((loaded["error"] as String).is_empty(), "valid fixture through real loader")
	_expect(loaded["data"] is Dictionary, "valid loader data")
	var missing_path: String = fixture_path + ".missing-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var missing: Dictionary = read_fixture.call(missing_path) as Dictionary
	_expect(not (missing["error"] as String).is_empty(), "missing fixture through real loader")
	_expect((missing["data"] == null) as bool, "missing fixture has no data")
	_expect((missing["source"] == missing_path) as bool, "missing fixture source")
	var broken: Dictionary = read_fixture.call(broken_json_path) as Dictionary
	_expect(not (broken["error"] as String).is_empty(), "broken JSON through real loader")
	_expect((broken["data"] == null) as bool, "broken JSON has no data")
	_expect((broken["line"] as int) >= 1, "broken JSON has a one-based line")


# {
#   責務: [_expect: 一つの回帰検査を集計し、不成立の条件を報告します]
#   処理: [1: 検査数を増やします; 2: 不成立なら失敗数と条件名を報告します]
#   引数: [condition: 成立が必要な条件; detail: 確認する条件名]
#   戻り値: [void: 呼び出し元へ返す集計値を更新します]
# }
func _expect(condition: bool, detail: String) -> void:
	# 問題を隠さず、他のケースも検査してから呼び出し元が終了を判定します。
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("Team fixture assertion: " + detail)
