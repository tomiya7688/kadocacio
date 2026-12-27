# {
#   責務: [team_rank_tests: 能力ランクの換算と目標値の換算を、Python参照のfixtureと実エンジンで照合します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _oracle: 読込済みのPython参照fixture]
# }
extends SceneTree

var _assertions: int = 0
var _failures: int = 0
var _oracle: Dictionary = {}


# {
#   責務: [_initialize: fixtureを読み込み、換算・一選手・目標値・失敗する入力の照合を順に実行します]
#   処理: [1: --oracleの指定を確認して読み込みます; 2: 読込失敗は失敗として記録します; 3: 各領域の照合を呼び、結果を出力します]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	# 読込に失敗した場合は、後続の照合を行わず失敗として終えます。
	if not _load_oracle():
		_expect(false, "team rank oracle must load")
		_finish()
		return
	_test_categories()
	_test_averages()
	_test_entities()
	_test_targets()
	_test_invalid_inputs()
	_finish()


# {
#   責務: [_load_oracle: コマンド引数で指定されたfixtureを厳密なJSONとして読み込みます]
#   処理: [1: 引数が--oracleと1件だけか確認します; 2: StrictJsonReaderで読み、辞書であることを確かめます]
#   引数: []
#   戻り値: [bool: 読込に成功した場合true]
# }
func _load_oracle() -> bool:
	# 引数の誤りや非標準JSONは、空の検査で成功扱いにしません。
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != "--oracle":
		push_error("--oracleにPython参照fixtureを指定してください")
		return false
	var result: Dictionary = StrictJsonReader.read_file(args[1])
	if result["error"] != "" or not result["data"] is Dictionary:
		push_error("fixtureを読めません: " + str(result["error"]))
		return false
	_oracle = result["data"] as Dictionary
	return true


# {
#   責務: [_test_categories: 分類の識別子と短い名前が、Python参照と契約の両方で一致することを確かめます]
#   処理: [1: fixtureの分類を契約の分類と順に比べる; 2: 件数が0ならば失敗にする]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_categories() -> void:
	var expected: Array = _oracle["categories"] as Array
	var actual: Array = TeamRank.categories()
	_expect(not expected.is_empty() and expected.size() == actual.size(), "category count must match the oracle")
	for index: int in mini(expected.size(), actual.size()):
		var want: Dictionary = expected[index] as Dictionary
		var have: Dictionary = actual[index] as Dictionary
		_expect(str(want["id"]) == str(have["id"]) and str(want["short"]) == str(have["short"]),
			"category %s must match the oracle" % str(want["id"]))


# {
#   責務: [_test_averages: 平均値からランクへの換算が、しきい値ちょうど・1つ下・負数・上限超えでPythonと一致することを確かめます]
#   処理: [1: 事例ごとに換算を呼ぶ; 2: 期待のランクと比べる]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_averages() -> void:
	var cases: Array = _oracle["averages"] as Array
	_expect(not cases.is_empty(), "average cases must exist")
	for case: Variant in cases:
		var entry: Dictionary = case as Dictionary
		var value: float = TeamEditorNumber.as_float(entry["value"])
		_expect(TeamRank.rank_for_average(value) == str(entry["rank"]),
			"rank for average %s must be %s" % [str(value), str(entry["rank"])])


# {
#   責務: [_test_entities: 一選手分の表示文字と分類ごとのランクが、欠け・文字列・正準キーの優先を含めてPythonと一致することを確かめます]
#   処理: [1: 事例ごとに表示文字を比べる; 2: 分類ごとに平均からランクを求めて比べる]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_entities() -> void:
	var cases: Array = _oracle["entities"] as Array
	_expect(not cases.is_empty(), "entity cases must exist")
	for case: Variant in cases:
		var entry: Dictionary = case as Dictionary
		var raw: Dictionary = entry["raw"] as Dictionary
		var name: String = str(entry["name"])
		_expect(TeamRank.compact_text(raw) == str(entry["text"]), "compact text must match the oracle: " + name)
		var grades: Dictionary = entry["grades"] as Dictionary
		for category: Variant in TeamRank.categories():
			var definition: Dictionary = category as Dictionary
			var id: String = str(definition["id"])
			var grade: String = TeamRank.rank_for_average(TeamRank.category_average(raw, definition))
			_expect(grade == str(grades.get(id, "")), "grade of %s must match the oracle: %s" % [id, name])


# {
#   責務: [_test_targets: ランクから目標値への換算が、製品のしきい値と合成のしきい値（.5の丸め・上限の収め）でPythonと一致することを確かめます]
#   処理: [1: 事例のしきい値が空なら製品の目標値用を使い、名前があれば合成のしきい値を使う; 2: 目標値を比べる]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_targets() -> void:
	var synthetic: Dictionary = _oracle["synthetic_thresholds"] as Dictionary
	var cases: Array = _oracle["targets"] as Array
	_expect(not cases.is_empty(), "target cases must exist")
	for case: Variant in cases:
		var entry: Dictionary = case as Dictionary
		var rank: String = str(entry["rank"])
		var thresholds: Array = []
		if entry["thresholds"] != null:
			thresholds = synthetic[str(entry["thresholds"])] as Array
		var target: int = TeamRank.target_for_rank(rank, thresholds)
		var want: int = TeamEditorNumber.as_int(entry["target"])
		_expect(target == want, "target for %s (%s) must match the oracle" % [rank, str(entry["thresholds"])])
	_expect(TeamRank.rank_labels().size() == TeamRank.target_thresholds().size(), "rank labels must follow the target thresholds")


# {
#   責務: [_test_invalid_inputs: 解釈できない値と未知のランクが、黙って別の値にならず既定の扱いになることを確かめます]
#   処理: [1: NaNと数値でない文字列を0・E-として扱うことを確かめる; 2: 未知のランクは能力の範囲の中央を返すことを確かめる]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_invalid_inputs() -> void:
	_expect(TeamRank.rank_for_average(NAN) == "E-", "NaN average must fall back to E-")
	_expect(TeamRank.number_or_zero("abc") == 0.0, "non-numeric text must count as 0")
	_expect(TeamRank.number_or_zero(null) == 0.0, "null must count as 0")
	_expect(TeamRank.target_for_rank("ZZ") == TeamEditorNumber.py_round((0.0 + 5500.0) / 2.0),
		"unknown rank must use the centre of the stat range")
	_expect(TeamRank.raw_value({}, "ShotPower", "シュート力") == 0.0, "missing key must count as 0")


# {
#   責務: [_expect: 条件を記録し、満たされなければ失敗として表示します]
#   処理: [1: 検査数を増やす; 2: 条件が偽なら失敗数を増やして表示する]
#   引数: [condition: 満たすべき条件; message: 失敗時の説明]
#   戻り値: [void]
# }
func _expect(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("FAILED: " + message)


# {
#   責務: [_finish: 件数を出力し、失敗の有無を終了コードへ反映します]
#   処理: [1: 検査数と失敗数を表示する; 2: 失敗が0なら0で終了する]
#   引数: []
#   戻り値: [void: 終了コードを設定して終了します]
# }
func _finish() -> void:
	print("KADOCALCIO_TEAM_RANK_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
