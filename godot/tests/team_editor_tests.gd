# {
#   責務: [team_editor_tests: チーム編集サービスの正規化・検証・フォーメーション・名前変換を、Python参照のfixtureと実エンジンで照合します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _oracle: 読込済みのPython参照fixture]
# }
extends SceneTree

var _assertions: int = 0
var _failures: int = 0
var _oracle: Dictionary = {}


# {
#   責務: [_initialize: fixtureを読み込み、各編集サービスの照合を順に実行します]
#   処理: [1: --oracleの指定を確認して読み込みます; 2: 読込失敗は失敗として記録します; 3: 各領域の照合を呼び、結果を出力します]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	# 読込に失敗した場合は、後続の照合を行わず失敗として終えます。
	if not _load_oracle():
		_expect(false, "team editor oracle must load")
		_finish()
		return
	_test_contract_present()
	_test_normalize_and_validate()
	_test_uniform()
	_test_roles()
	_test_formation()
	_test_known_differences()
	_test_filename()
	_test_folder()
	_test_coverage()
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
#   責務: [_test_contract_present: 編集契約が読み込まれ、主要な領域を含むことを確かめます]
#   処理: [1: 契約の項目一覧と雛形の存在を確認します]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_contract_present() -> void:
	# 契約が空のまま照合すると、既定値の欠落を見逃すため先に確認します。
	var contract: Dictionary = TeamEditorContract.values()
	_expect(contract.has("team_fields") and contract.has("formation_templates"), "editor contract keys")
	_expect((contract["formation_templates"] as Dictionary).size() == 6, "six formation templates")


# {
#   責務: [_test_normalize_and_validate: 正規化と検証の結果、および入力の不変性をPython参照と照合します]
#   処理: [1: 各ケースを複製した入力で正規化します; 2: 出力と問題一覧を照合し、入力が変わっていないことを確かめます; 3: 生の入力の検証結果も照合します]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_normalize_and_validate() -> void:
	# 入力の書き換えは後続の検証結果を汚すため、各照合の前後で同じ内容を比べます。
	var rows: Array = _oracle["normalize"] as Array
	for row: Dictionary in rows:
		var name: String = row["name"]
		var input: Variant = row["input"]
		var before: Variant = _copy(input)
		var output: Variant = TeamEditorNormalizer.normalize_payload(input)
		_expect(_same(output, row["normalized"]), "normalize matches Python: " + name)
		_expect(_same(input, before), "normalize leaves input unchanged: " + name)
		_expect(_same_issues(TeamEditorValidator.validate_payload(output), row["issues"] as Array), "issues after normalize match Python: " + name)
		var raw_before: Variant = _copy(input)
		_expect(_same_issues(TeamEditorValidator.validate_payload(input), row["raw_issues"] as Array), "raw issues match Python: " + name)
		_expect(_same(input, raw_before), "validate leaves input unchanged: " + name)


# {
#   責務: [_test_uniform: ユニフォームの正規化と検証の文言を、Python参照と照合します]
#   処理: [1: 既存の正規化を通した結果を比べます; 2: 検証の文言を発生順に比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_uniform() -> void:
	# 色や寸法の判定は既存の規則に一致させ、編集側でも同じ結果であることを確かめます。
	for row: Dictionary in _oracle["uniform"] as Array:
		var input: Variant = row["input"]
		_expect(_same(UniformDecoder.normalize(input), row["normalized"]), "uniform normalize: " + str(row["name"]))
		_expect(_same(TeamEditorValidator.validate_uniform(input), row["issues"] as Array), "uniform issues: " + str(row["name"]))


# {
#   責務: [_test_roles: 配置Yから役割名への対応をPython参照と照合します]
#   処理: [1: 各Yの値で役割を求めます; 2: 期待値と比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_roles() -> void:
	# 控えの表記は試合用の綴りと異なるため、この照合で取り違えを防ぎます。
	for row: Dictionary in _oracle["role"] as Array:
		var y: int = row["y"] as int
		var role: String = row["role"] as String
		_expect(TeamEditorFormation.role_for_position_y(y) == role, "role y=%d" % y)


# {
#   責務: [フォーメーション適用の結果を、同点の順序と未割り当ての扱いを含めてPython参照と照合します]
#   処理: [1: 入力の選手一覧を複製して適用します; 2: 結果の選手一覧を期待値と比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_formation() -> void:
	# 同点やGK判定の差は配置の結果として現れるため、全件を照合します。
	for row: Dictionary in _oracle["formation"] as Array:
		var payload: Dictionary = {"選手一覧": _copy(row["input"])}
		var formation: String = row["formation"] as String
		TeamEditorFormation.apply_formation(payload, formation)
		_expect(_same(payload["選手一覧"], row["output"]), "formation: " + str(row["name"]))


# {
#   責務: [_test_known_differences: Godotで再現できないPython表記の差を、記録どおりに検査します]
#   処理: [1: 文字表記の行ごとにGodotの結果がGodotの期待値と一致し、Pythonの値とは異なることを確かめます; 2: 配置の行も同じ規則で確かめます]
#   引数: []
#   戻り値: [void: 差分や差が無い場合に試験失敗を記録します]
# }
func _test_known_differences() -> void:
	# 既知の差は黙って期待値を合わせず、Pythonと異なることまで確かめます。
	var known: Dictionary = _oracle["known_differences"] as Dictionary
	for row: Dictionary in known["text"] as Array:
		var actual: String = TeamEditorNumber.py_text(row["input"])
		_expect(actual == str(row["godot"]), "known text (godot): " + str(row["name"]))
		_expect(str(row["python"]) != str(row["godot"]), "known text differs from python: " + str(row["name"]))
	for row: Dictionary in known["formation"] as Array:
		var payload: Dictionary = {"選手一覧": _copy(row["input"])}
		TeamEditorFormation.apply_formation(payload, str(row["formation"]))
		_expect(_same(payload["選手一覧"], row["godot_output"]), "known formation (godot): " + str(row["name"]))
		_expect(not _same(row["python_output"], row["godot_output"]), "known formation differs from python: " + str(row["name"]))


# {
#   責務: [保存名の変換をPython参照と照合します]
#   処理: [1: 各入力を変換し、期待値と比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_filename() -> void:
	# 偽値や禁止文字の置換は、保存名の衝突や空名を生むため全件を確かめます。
	for row: Dictionary in _oracle["filename"] as Array:
		var output: String = row["output"] as String
		var name: String = TeamEditorFilename.safe_team_filename(row["input"])
		_expect(name == output, "filename: " + JSON.stringify(row["input"]))


# {
#   責務: [フォルダ名の検査結果を、成功時の部分列と失敗時の文言までPython参照と照合します]
#   処理: [1: 各入力を検査し、成否・部分列・文言を比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_folder() -> void:
	# 例外の代わりに返す結果の形も、Python側の成否と一致させます。
	for row: Dictionary in _oracle["folder"] as Array:
		var result: Dictionary = TeamEditorFilename.safe_team_folder(row["input"])
		var label: String = JSON.stringify(row["input"])
		var ok: bool = row["ok"] as bool
		var path: String = row["path"] as String
		var error: String = row["error"] as String
		_expect((result["ok"] as bool) == ok, "folder ok: " + label)
		_expect((result["path"] as String) == path, "folder path: " + label)
		_expect((result["error"] as String) == error, "folder error: " + label)


# {
#   責務: [fixtureの件数が0でないことを確かめ、公開チームの実データが含まれることを保証します]
#   処理: [1: 各領域の件数を数えます; 2: 0件や公開チームなしを失敗にします]
#   引数: []
#   戻り値: [void: 不足があれば試験失敗を記録します]
# }
func _test_coverage() -> void:
	# 空のfixtureで全件成功に見えないよう、領域ごとの件数を必ず確かめます。
	for section: String in ["normalize", "uniform", "role", "formation", "filename", "folder"]:
		_expect((_oracle[section] as Array).size() > 0, "fixture section not empty: " + section)
	var public_rows: int = 0
	for row: Dictionary in _oracle["normalize"] as Array:
		if str(row["name"]).begins_with("public:"):
			public_rows += 1
	_expect(public_rows >= 1, "public team data is included")


# {
#   責務: [_copy: 検査用の入力を複製し、元のfixtureや被検査値と共有しないようにします]
#   処理: [1: 辞書と配列は深く複製します; 2: スカラーはそのまま返します]
#   引数: [value: 複製する値]
#   戻り値: [Variant: 独立した値]
# }
func _copy(value: Variant) -> Variant:
	# 比較前後の内容を保つため、入れ子の配列と辞書を分離します。
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	if value is Array:
		return (value as Array).duplicate(true)
	return value


# {
#   責務: [_same: 二つの値が型まで含めて同じかを、Python由来のJSON値の規則で判定します]
#   処理: [1: 辞書は鍵の順序と各値、配列は順序と各要素を比べます; 2: 数値は整数と実数を区別して比べます]
#   引数: [actual: 実際の値; expected: 期待値]
#   戻り値: [bool: 一致すればtrue]
# }
func _same(actual: Variant, expected: Variant) -> bool:
	# 1と1.0の区別や真偽値と数値の混同を、Python由来の表記差として見逃さないようにします。
	if actual is Dictionary and expected is Dictionary:
		var left: Dictionary = actual as Dictionary
		var right: Dictionary = expected as Dictionary
		if left.keys() != right.keys():
			return false
		for key: Variant in left.keys():
			if not _same(left[key], right[key]):
				return false
		return true
	if actual is Array and expected is Array:
		var left_array: Array = actual as Array
		var right_array: Array = expected as Array
		if left_array.size() != right_array.size():
			return false
		for index: int in left_array.size():
			if not _same(left_array[index], right_array[index]):
				return false
		return true
	return typeof(actual) == typeof(expected) and actual == expected


# {
#   責務: [_same_issues: 検証結果の問題一覧を、場所・説明・修正可否の順で期待値と比べます]
#   処理: [1: 件数を比べます; 2: 各問題の三項目を比べます]
#   引数: [actual: TeamEditorIssueの配列; expected: fixtureの行配列]
#   戻り値: [bool: 一致すればtrue]
# }
func _same_issues(actual: Array, expected: Array) -> bool:
	# 順序も検査の一部なので、並びの違いは不一致として扱います。
	if actual.size() != expected.size():
		return false
	for index: int in actual.size():
		var issue: TeamEditorIssue = actual[index] as TeamEditorIssue
		var row: Dictionary = expected[index] as Dictionary
		if issue.path != row["path"] or issue.message != row["message"] or issue.fixable != row["fixable"]:
			return false
	return true


# {
#   責務: [_expect: 検査条件を一件数え、満たされない場合は失敗として記録します]
#   処理: [1: 検査数を増やします; 2: 条件が偽なら失敗数を増やして詳細を出力します]
#   引数: [condition: 満たすべき条件; detail: 失敗時に示す説明]
#   戻り値: [void: 失敗は累積し、途中で止めません]
# }
func _expect(condition: bool, detail: String) -> void:
	# 複数の差分を一回の実行で見つけられるよう、失敗後も残りを照合します。
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("Team editor assertion: " + detail)


# {
#   責務: [_finish: 完了マーカーを出力し、失敗の有無を終了コードに反映します]
#   処理: [1: 検査数と失敗数を出力します; 2: 失敗が0なら終了コード0で終えます]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _finish() -> void:
	# 専用のマーカーがない実行は、途中終了として扱われます。
	print("KADOCALCIO_TEAM_EDITOR_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
