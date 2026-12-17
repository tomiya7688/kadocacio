# {
#   責務: [team_data_tests: 実Godotのチーム読込値をPython参照と照合し、データ境界の回帰検査を実行します]
#   フィールド: [_failures: 不成立の比較・検査数; _assertions: 実行した比較・検査数]
# }
extends SceneTree

var _failures: int = 0
var _assertions: int = 0


# {
#   責務: [_initialize: SceneTreeの初期化後に照合手順を開始します]
#   処理: [1: 照合手順を遅延呼出しへ登録します]
#   引数: []
#   戻り値: [void: 初期化中の終了操作を避け、照合処理へ制御を渡します]
# }
func _initialize() -> void:
	# 既存のライフサイクルを保ち、SceneTreeが起動してから検査します。
	_run.call_deferred()


# {
#   責務: [_run: 参照fixtureを受理した後だけ、各照合・回帰検査を順に実行します]
#   処理: [1: fixture読込結果を確認し失敗時は停止します; 2: 参照・ファイル・診断・JSON・能力・モデルの検査を呼びます; 3: 集計結果で終了します]
#   引数: []
#   戻り値: [void: 正常な検査結果を終了コード0または1へ反映し、入力不正は2で終了します]
# }
func _run() -> void:
	# 入力不正で検査が始まらない状態を、0ケースの成功やtimeoutにしません。
	var document: Dictionary = _load_requested_fixture()
	if not (document["error"] as String).is_empty():
		_report_fixture_error(document)
		return
	var fixture: Dictionary = document["data"] as Dictionary
	var repository: TeamJsonRepository = TeamJsonRepository.new()
	_test_fixture_validation(document["source"] as String, (fixture["catalog_root"] as String).path_join("invalid.json"))
	_test_reference_cases(repository, fixture["cases"] as Array)
	_test_reference_files(repository, fixture["files"] as Array)
	_test_repository(repository, fixture["catalog_root"] as String)
	_test_diagnostics(repository)
	_test_strict_json()
	_test_stat_scale()
	_test_model_type()
	_finish((fixture["cases"] as Array).size())


# {
#   責務: [_load_requested_fixture: CLIで指定された参照fixtureを厳密JSON読込と構造検査へ渡します]
#   処理: [1: --oracleの指定を確認します; 2: 指定パスをfixture読込へ渡します]
#   引数: []
#   戻り値: [Dictionary: data・error・line・sourceを持つ結果です。比較可能なfixtureだけdataを持ちます]
# }
func _load_requested_fixture() -> Dictionary:
	# 読込するファイルを必ず明示し、壊れた入力から未検証の型へ変換しません。
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != "--oracle":
		return {"data": null, "error": "--oracleにPython参照fixtureを指定してください", "line": 0, "source": "<arguments>"}
	return _load_fixture(args[1])


# {
#   責務: [_load_fixture: 一つの参照ファイルを読込み、比較可能な構造だけを返します]
#   処理: [1: 厳密JSON読込を呼びます; 2: 解析成功時だけfixture構造を確認します; 3: 出所付きの成功またはエラーを返します]
#   引数: [path: 開発者またはrunnerが明示した参照ファイルのパス]
#   戻り値: [Dictionary: data・error・line・sourceを持つ結果です。読込・構造不正はdata=nullです]
# }
func _load_fixture(path: String) -> Dictionary:
	# CLIと回帰試験が同じ読込経路を使い、検査器を使わない別の入口を残しません。
	var document: Dictionary = StrictJsonReader.read_file(path)
	document["source"] = path
	if not (document["error"] as String).is_empty():
		return document
	# メタデータの検査は専用クラスへ任せ、チームの受理判定は本来の比較へ残します。
	var schema_error: String = TeamOracleFixtureValidator.validate(document["data"])
	if not schema_error.is_empty():
		return {"data": null, "error": schema_error, "line": 0, "source": path}
	return document


# {
#   責務: [_report_fixture_error: 参照入力の問題を出所付きで報告し、比較を開始せず停止します]
#   処理: [1: エラー用マーカー・出所・行・説明を出力します; 2: 終了コード2で終了します]
#   引数: [document: 読込または構造検査が返したエラー結果]
#   戻り値: [void: 正常完了マーカーを出さず、参照入力の修正が必要なことを示します]
# }
func _report_fixture_error(document: Dictionary) -> void:
	# 検査途中の例外でSceneTreeを残さず、runnerへ明確な失敗を伝えます。
	printerr("KADOCALCIO_TEAM_FIXTURE_ERROR: %s:%d: %s" % [document["source"], document["line"], document["error"]])
	quit(2)


# {
#   責務: [_test_fixture_validation: fixture構造検査の回帰結果をこの照合プロセスの集計へ統合します]
#   処理: [1: 専用の回帰試験を実行します; 2: 検査数と失敗数を集計して内訳を出力します]
#   引数: [fixture_path: 現在の正常fixture; broken_json_path: runnerが生成した意図的に壊れた隔離JSON]
#   戻り値: [void: fixture検査の失敗も最終終了コードへ反映します]
# }
func _test_fixture_validation(fixture_path: String, broken_json_path: String) -> void:
	# テスト入力の型検査を常設の入口から確認し、単独の手動検査だけにしません。
	var result: Dictionary = TeamOracleFixtureValidatorTests.new().run(_load_fixture, fixture_path, broken_json_path)
	_assertions += result["assertions"] as int
	_failures += result["failures"] as int
	print("KADOCALCIO_TEAM_FIXTURE_TESTS: %d assertions, %d failures" % [result["assertions"], result["failures"]])


# {
#   責務: [_test_reference_cases: fixtureの全ケースを元の順に照合します]
#   処理: [1: 構造検証済みの各ケースを一件比較へ渡します]
#   引数: [repository: 読み取り専用の読込境界; cases: 型検証済みの参照ケース一覧]
#   戻り値: [void: 各ケースの比較結果を集計します]
# }
func _test_reference_cases(repository: TeamJsonRepository, cases: Array) -> void:
	# 成功・失敗ケースを除外せず、全参照入力を一度ずつ扱います。
	for item: Variant in cases:
		_test_reference_case(repository, item as Dictionary)


# {
#   責務: [_test_reference_case: 一ケースの受理結果と全出力値をPython参照へ照合します]
#   処理: [1: 期待成否を比較します; 2: 正常ケースは選択値・元JSON・全能力を比較します; 3: 不正ケースは診断を確認します]
#   引数: [repository: 読み取り専用の読込境界; row: 構造検証済みの一ケース]
#   戻り値: [void: 成否・値・診断の違いを失敗へ反映します]
# }
func _test_reference_case(repository: TeamJsonRepository, row: Dictionary) -> void:
	# 不正チームの期待ケースも、実装の診断があることまで確認します。
	var source: String = row["source"] as String
	var result: TeamLoadResult = repository.load_payload(row["payload"], source)
	_expect(result.is_valid() == (row["valid"] as bool), source + ": validity")
	if not result.is_valid() or not (row["valid"] as bool):
		_expect(not result.diagnostics.is_empty(), source + ": diagnostics")
		return
	# 表示用の選択値だけでなく、未知項目と全選手の正規化能力も照合します。
	_assert_json_equal(result.team.to_choice(), row["choice"], source)
	_assert_json_equal(result.team.original_payload, row["payload"], source + ": original payload")
	var parameters: Array[Dictionary] = []
	for player: PlayerDefinition in result.team.starters + result.team.bench:
		parameters.append(player.to_parameters())
	_assert_json_equal(parameters, row["parameters"], source + ": parameters")


# {
#   責務: [_test_reference_files: 公開参照ファイルを読んで成功と相対sourceを照合します]
#   処理: [1: 型検証済みの各ファイルを指定ルートから読みます; 2: 読込成功と相対sourceを確認します]
#   引数: [repository: 読み取り専用の読込境界; files: 型検証済みの公開ファイル一覧]
#   戻り値: [void: 読込失敗または相対sourceの違いを失敗へ反映します]
# }
func _test_reference_files(repository: TeamJsonRepository, files: Array) -> void:
	# 原本を読むだけで保存せず、書換えの照合はrunnerのfinallyが担当します。
	for file_item: Variant in files:
		var file: Dictionary = file_item as Dictionary
		var loaded: TeamLoadResult = repository.load_file(file["path"] as String, file["root"] as String)
		_expect(loaded.is_valid(), (file["source"] as String) + ": file read")
		if loaded.is_valid():
			_expect(loaded.team.source == (file["source"] as String), "relative folder source")


# {
#   責務: [_test_repository: 隔離した参照ファイルで読込・探索・出力のコピー分離を順に検査します]
#   処理: [1: ファイル読込を検査します; 2: 再帰探索と診断を検査します; 3: 正常定義の出力が元状態を変更しないことを確認します]
#   引数: [repository: 読み取り専用の読込境界; folder: runnerが生成した隔離fixtureのルート]
#   戻り値: [void: 読込・探索・出力の不整合を集計します]
# }
func _test_repository(repository: TeamJsonRepository, folder: String) -> void:
	# データ生成や削除はせず、元と同じfixtureの各検査を指揮します。
	var good: TeamLoadResult = _test_file_reads(repository, folder)
	_test_catalog_discovery(repository, folder)
	if good.is_valid():
		_test_export_isolation(good.team)


# {
#   責務: [_test_file_reads: BOM・欠落・ルート外・区切り表記のファイル読込を検査します]
#   処理: [1: BOM付き正常ファイルと各失敗入力を読みます; 2: 結果と相対sourceを確認します]
#   引数: [repository: 読み取り専用の読込境界; folder: 隔離fixtureのルート]
#   戻り値: [TeamLoadResult: コピー分離検査にも使う正常ファイルの結果です。失敗時も結果を返します]
# }
func _test_file_reads(repository: TeamJsonRepository, folder: String) -> TeamLoadResult:
	# エラー診断が消えた場合にも配列外アクセスせず、比較失敗として報告します。
	var good: TeamLoadResult = repository.load_file(folder.path_join("nested/good.json"), folder)
	_expect(good.is_valid(), "BOM/team read")
	var missing: TeamLoadResult = repository.load_file(folder.path_join("missing.json"), folder)
	_expect(not missing.is_valid() and not missing.diagnostics.is_empty() and missing.diagnostics[0].code == "json_read", "missing file diagnostic")
	var outside: TeamLoadResult = repository.load_file(folder.path_join("../outside.json"), folder)
	_expect(not outside.diagnostics.is_empty() and outside.diagnostics[0].code == "outside_root", "path outside root")
	var mixed: TeamLoadResult = repository.load_file(folder.replace("\\", "/").path_join("nested/good.json"), folder)
	_expect(mixed.is_valid() and mixed.team.source == "nested/good.json", "mixed Windows/POSIX separators")
	return good


# {
#   責務: [_test_catalog_discovery: 再帰探索・重複・優先ルート・フォルダ診断を検査します]
#   処理: [1: 隔離ルートを探索します; 2: 優先ルートと欠落ルートの結果を確認します]
#   引数: [repository: 読み取り専用の読込境界; folder: 隔離fixtureのルート]
#   戻り値: [void: 一覧や診断の相違を失敗へ反映します]
# }
func _test_catalog_discovery(repository: TeamJsonRepository, folder: String) -> void:
	# 正常チームを残しつつ不正ファイルと重複を診断する既存条件を保持します。
	var catalog: TeamCatalog = repository.discover(PackedStringArray([folder]))
	_expect(catalog.teams.size() == 1, "recursive discovery/duplicate exclusion")
	var codes: PackedStringArray = []
	for diagnostic: TeamDataDiagnostic in catalog.diagnostics:
		codes.append(diagnostic.code)
	_expect("json_read" in codes and "duplicate_team_id" in codes, "catalog diagnostics")
	var overrides: TeamCatalog = repository.discover(PackedStringArray([folder, folder.path_join("nested")]))
	_expect(overrides.teams.size() == 1, "first root wins stable ID")
	var absent: TeamCatalog = repository.discover(PackedStringArray([folder.path_join("missing")]))
	_expect(not absent.diagnostics.is_empty() and absent.diagnostics[0].code == "directory_read", "directory error")


# {
#   責務: [_test_export_isolation: 選択値・raw・配置の編集が元定義へ戻らないことを検査します]
#   処理: [1: 出力された選択値を編集します; 2: rawと配置の出力を編集します; 3: 元定義の不変を確認します]
#   引数: [team: 正常に読み込めた隔離fixtureのチーム定義]
#   戻り値: [void: コピー共有や不正な配置を失敗へ反映します]
# }
func _test_export_isolation(team: TeamDefinition) -> void:
	# 出力だけを編集し、JSON原本や定義自体を編集しません。
	var original_name: String = team.name
	var copy: Dictionary = team.to_choice()
	copy["name"] = "modified"
	(copy["starters"] as Array).clear()
	_expect(team.name == original_name and not team.starters.is_empty(), "export copy isolation")
	if team.starters.is_empty():
		return
	var raw_copy: Dictionary = team.starters[0].to_record()["raw"] as Dictionary
	raw_copy["Name"] = "changed"
	_expect((team.starters[0].raw.get("Name") != "changed") as bool, "raw export copy isolation")
	var record: Dictionary = team.starters[0].to_record()
	if not record["slot"] is Array or (record["slot"] as Array).size() < 2:
		_expect(false, "starter position must be an array")
		return
	(record["slot"] as Array)[1] = 42.0
	_expect(((team.starters[0].slot as Array)[1] != 42.0) as bool, "position export copy isolation")


# {
#   責務: [_test_diagnostics: 不正チームの診断が出所・項目・説明を保持することを検査します]
#   処理: [1: 不正な選手を含む値を読みます; 2: 部分定義を返さず、診断の各項目を出力できることを確認します]
#   引数: [repository: 読み取り専用の読込境界]
#   戻り値: [void: 不正な成功や診断欠落・内容の相違を失敗へ反映します]
# }
func _test_diagnostics(repository: TeamJsonRepository) -> void:
	# 診断がなくなってもスクリプト例外で検査を止めず、失敗として終了させます。
	var invalid: TeamLoadResult = repository.load_payload({"選手一覧": [null]}, "broken/team.json")
	_expect(not invalid.is_valid() and invalid.team == null, "invalid payload has no partial definition")
	if invalid.diagnostics.is_empty():
		_expect(false, "invalid payload diagnostic missing")
		return
	var error: Dictionary = invalid.diagnostics[0].to_dictionary()
	_expect((error["code"] == "player_type") as bool, "player error code")
	_expect((error["source"] == "broken/team.json") as bool, "player error source")
	_expect((error["field"] == "選手一覧[0]") as bool, "player error field")
	_expect(not (error["message"] as String).is_empty(), "human diagnostic")


# {
#   責務: [_test_strict_json: 非標準トークンの拒否と正常なUnicode・JSON位置を検査します]
#   処理: [1: 不正トークンを拒否させます; 2: 正常トークンとサロゲート対を確認します; 3: 診断行が1始まりであることを確認します]
#   引数: []
#   戻り値: [void: JSONの誤受理・誤拒否・位置の違いを失敗へ反映します]
# }
func _test_strict_json() -> void:
	# 字句・構文の条件を保ち、受理を緩めてPythonとの違いを隠しません。
	for text: String in ['{"x":1,}', '[1,]', '{"x":01}', '{"x":1.}', '"raw\nnewline"', '"\\ud800"', '"\\uXXXX"', '"\\q"', '{"x":+1}', '']:
		var parsed: Dictionary = StrictJsonReader.parse(text)
		_expect(not (parsed["error"] as String).is_empty(), "strict JSON rejection")
	var unicode: Dictionary = StrictJsonReader.parse('"\\ud83d\\ude42"')
	_expect((unicode["data"] == "🙂") as bool, "valid escaped surrogate pair")
	var valid: Dictionary = StrictJsonReader.parse('{"x": [true, false, null, -1.25e2], "s":"comma,} is a string"}')
	_expect((valid["error"] as String).is_empty(), "valid JSON tokens")
	var multiline: Dictionary = StrictJsonReader.parse('{\n"x": 1,\n}')
	_expect((multiline["line"] == 3) as bool, "JSON diagnostic line")


# {
#   責務: [_test_stat_scale: ランク境界・Python互換丸め・能力の正規化を検査します]
#   処理: [1: 導出契約の各ランク閾値を確認します; 2: 閾値直前・偶数丸め・0..5500の端点を確認します]
#   引数: []
#   戻り値: [void: 閾値・丸め・正規化の違いを失敗へ反映します]
# }
func _test_stat_scale() -> void:
	# ランク表の正本はTeamContractとし、数値比較の許容差を変えません。
	for entry: Variant in (TeamContract.values()["scale"] as Dictionary)["grades"] as Array:
		var row: Dictionary = entry as Dictionary
		_expect(StatScale.grade(row["minimum"] as float) == (row["rank"] as String), "grade threshold")
	_expect(StatScale.grade(499.0) == "E-" and StatScale.grade(4999.0) == "A+", "grade below thresholds")
	_expect(JsonValue.round_even(2062.5) == 2062 and JsonValue.round_even(687.5) == 688, "Python ties-to-even")
	_expect(StatScale.normalize(0, 0) == 0.0 and StatScale.normalize(5500, 0) == 1.0, "scale endpoints")


# {
#   責務: [_test_model_type: チーム定義がシーンのNodeに依存しないことを検査します]
#   処理: [1: 定義を生成してNodeでないことを確認します]
#   引数: []
#   戻り値: [void: データ境界にNode依存があれば失敗を記録します]
# }
func _test_model_type() -> void:
	# UIを起動しなくてもデータを扱える移行境界を確認します。
	var definition: Object = TeamDefinition.new()
	_expect(not definition is Node, "data model must not be a Node")


# {
#   責務: [_assert_json_equal: JSON相当の全値を構造と数値許容差を保って再帰照合します]
#   処理: [1: 数値は絶対差1e-9以内か確認します; 2: 辞書は件数・キー・値を、配列は長さと順番を比較します; 3: その他の値は等値を比較します]
#   引数: [actual: Godotが出力したJSON相当値; expected: Python参照値; path: 不一致を特定する項目経路]
#   戻り値: [void: 比較単位ごとに結果を記録します。欠落後も比較可能な範囲を検査します]
# }
func _assert_json_equal(actual: Variant, expected: Variant, path: String) -> void:
	# 互換検査のホットパスなので、要素ごとの別オブジェクトや追加I/Oは作りません。
	if (actual is int or actual is float) and (expected is int or expected is float):
		_expect(absf((actual as float) - (expected as float)) <= 1e-9, path + ": numeric")
	elif actual is Dictionary and expected is Dictionary:
		# キー数だけで済ませず、参照の全キーと入れ子の値を照合します。
		var left: Dictionary = actual as Dictionary
		var right: Dictionary = expected as Dictionary
		_expect(left.size() == right.size(), path + ": key count")
		for key: String in right:
			_expect(left.has(key), path + "." + key + ": key")
			if left.has(key):
				_assert_json_equal(left[key], right[key], path + "." + key)
	elif actual is Array and expected is Array:
		# 長さの違いを記録し、範囲内の要素を順番通り比較します。
		var left: Array = actual as Array
		var right: Array = expected as Array
		_expect(left.size() == right.size(), path + ": array size")
		for index: int in mini(left.size(), right.size()):
			_assert_json_equal(left[index], right[index], path + "[%d]" % index)
	else:
		_expect((actual == expected) as bool, path + ": value")


# {
#   責務: [_expect: 一つの比較結果を集計し、不成立の条件を上限付きで報告します]
#   処理: [1: 比較数を増やします; 2: 不成立なら失敗数を増やします; 3: 最初の15件だけ詳細を出力します]
#   引数: [condition: 成立が必要な比較条件; detail: 不一致を特定する項目経路または検査名]
#   戻り値: [void: ログ上限を超えても全失敗数を最終判定へ残します]
# }
func _expect(condition: bool, detail: String) -> void:
	# 大量の不一致でログを埋めても成功にはせず、件数は省略しません。
	_assertions += 1
	if not condition:
		_failures += 1
		if _failures <= 15:
			push_error("Team data assertion: " + detail)


# {
#   責務: [_finish: 完了した照合の集計と終了コードを呼び出し元へ返します]
#   処理: [1: 完了マーカーとケース・検査・失敗数を出力します; 2: 失敗があれば1、なければ0で終了します]
#   引数: [case_count: 実行した参照ケースの件数]
#   戻り値: [void: 入力不正の終了とは区別した検査結果でプロセスを終了します]
# }
func _finish(case_count: int) -> void:
	# 比較を完了した経路だけが正常完了マーカーを出します。
	print("KADOCALCIO_TEAM_TESTS: %d cases, %d assertions, %d failures" % [case_count, _assertions, _failures])
	quit(0 if _failures == 0 else 1)
