# {
#   責務: [run_team_repair_checks: チームのひな形・選手追加・修復を、Python参照fixtureと実エンジンで照合します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _oracle: 読込済みのPython参照fixture; _fixed_id: チームIDの固定値]
# }
extends SceneTree

const FIXED_ID: String = "team:fixture"
const NUMBER_TOLERANCE: float = 1e-9

var _assertions: int = 0
var _failures: int = 0
var _oracle: Dictionary = {}


# {
#   責務: [_initialize: fixtureを読み込み、ひな形・選手追加・修復・保存往復の照合を順に実行します]
#   処理: [1: --oracleの指定を確認して読み込みます; 2: 各領域の照合を呼びます; 3: 完了マーカーを出して終えます]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	# 読込に失敗した場合は、空の検査を成功扱いにせず失敗として終えます。
	if not _load_oracle():
		_expect(false, "repair oracle must load")
		_finish()
		return
	TeamIdentity.set_id_generator(Callable(self, "_fixed_id"))
	_test_counts()
	_test_templates()
	_test_add_player()
	_test_repairs()
	_test_round_trip()
	_finish()


# {
#   責務: [_fixed_id: チームIDの生成を固定値へ置き換え、Python参照と一致させます]
#   処理: [1: 固定値を返します]
#   引数: []
#   戻り値: [String: 固定のチームID]
# }
func _fixed_id() -> String:
	return FIXED_ID


# {
#   責務: [_load_oracle: コマンド引数で指定されたfixtureを厳密なJSONとして読み込みます]
#   処理: [1: 引数が--oracleと1件だけか確認します; 2: StrictJsonReaderで読み、辞書であることを確かめます]
#   引数: []
#   戻り値: [bool: 読込に成功した場合true]
# }
func _load_oracle() -> bool:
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
#   責務: [_test_counts: 各領域の件数が空でないことを確かめ、空の検査を成功扱いにしないようにします]
#   処理: [1: 文書の件数欄を読みます; 2: 各領域の配列長と一致するかを照合します]
#   引数: []
#   戻り値: [void: 失敗は記録します]
# }
func _test_counts() -> void:
	var counts: Dictionary = _oracle["counts"] as Dictionary
	for key: String in ["template", "add_player", "repair"]:
		var items: Array = _oracle[key] as Array
		_expect(not items.is_empty() and TeamEditorNumber.as_int(counts[key]) == items.size(), "fixture count must match " + key)


# {
#   責務: [_test_templates: ひな形の3モードを、乱数の後続値とともに照合します]
#   処理: [1: 各ケースで種を使ってひな形を作ります; 2: 出力と後続の乱数を比べます]
#   引数: []
#   戻り値: [void: 失敗は記録します]
# }
func _test_templates() -> void:
	for case_value: Variant in _oracle["template"] as Array:
		var case: Dictionary = case_value as Dictionary
		var rng: PythonRandomStream = PythonRandomStream.new(str(case["seed"]))
		var team: Dictionary = TeamEditorTemplate.create(
			str(case["mode"]), case["target"], str(case["spread"]), rng, {}, str(case["profile"]),
		)
		var label: String = "template %s seed=%s spread=%s target=%s profile=%s" % [case["mode"], case["seed"], case["spread"], str(case["target"]), case["profile"]]
		_expect(_same(case["output"], team), label + " output")
		_expect(_same(case["after"], _probe(rng)), label + " rng state")


# {
#   責務: [_test_add_player: 選手追加の結果と、乱数を引かないことを照合します]
#   処理: [1: 入力を複製して追加します; 2: 戻り値・一覧・後続の乱数を比べます]
#   引数: []
#   戻り値: [void: 失敗は記録します]
# }
func _test_add_player() -> void:
	for case_value: Variant in _oracle["add_player"] as Array:
		var case: Dictionary = case_value as Dictionary
		var payload: Dictionary = (case["input"] as Dictionary).duplicate(true)
		var rng: PythonRandomStream = PythonRandomStream.new(str(case["seed"]))
		var index: int = TeamEditorTemplate.add_default_player(payload, rng)
		var label: String = "add_player " + str(case["label"])
		_expect(index == TeamEditorNumber.as_int(case["index"]), label + " index")
		_expect(_same(case["output"], payload), label + " output")
		_expect(_same(case["after"], _probe(rng)), label + " rng state")


# {
#   責務: [_test_repairs: 修復の結果・入力の不変・乱数の後続値・修復後の検証の指摘を照合します]
#   処理: [1: 入力の複製を修復します; 2: 入力が変わっていないことを確かめます; 3: 出力・指摘・後続の乱数を比べます]
#   引数: []
#   戻り値: [void: 失敗は記録します]
# }
func _test_repairs() -> void:
	for case_value: Variant in _oracle["repair"] as Array:
		var case: Dictionary = case_value as Dictionary
		var input: Variant = case["input"]
		var before: Variant = _copy(input)
		var rng: PythonRandomStream = PythonRandomStream.new(str(case["seed"]))
		var repaired: Dictionary = TeamEditorRepair.repair(input, rng)
		var label: String = "repair " + str(case["name"])
		_expect(_same(before, input), label + " must not change input")
		_expect(_same(case["output"], repaired), label + " output")
		_expect(_same(case["issues"], _issue_rows(repaired)), label + " validation issues")
		_expect(_same(case["after"], _probe(rng)), label + " rng state")


# {
#   責務: [_test_round_trip: 修復結果とひな形を一時フォルダへ保存し、試合側の読込で読めることを照合します]
#   処理: [1: 保存先の隔離フォルダを作ります; 2: 各チームを保存し直後に読み込みます; 3: 読込結果の検査が成功することを確かめます]
#   引数: []
#   戻り値: [void: 失敗は記録します]
# }
func _test_round_trip() -> void:
	var root: String = str(_oracle["round_trip_root"])
	var absolute_root: String = ProjectSettings.globalize_path(root.replace("\\", "/")).simplify_path().trim_suffix("/")
	var store: TeamFileStore = TeamFileStore.new(root)
	for item_value: Variant in _oracle["round_trip"] as Array:
		var item: Dictionary = item_value as Dictionary
		var payload: Dictionary = item["payload"] as Dictionary
		if item.has("input"):
			# 辞書でない入力は、Godotの修復結果そのものを保存します（参照との一致は _test_repairs で照合済み）。
			payload = TeamEditorRepair.repair(item["input"], PythonRandomStream.new(str(item["seed"])))
		var saved: Dictionary = store.save(payload)
		var saved_ok: bool = saved.get("ok", false) as bool
		_expect(saved_ok, "round trip save " + str(item["name"]) + ": " + str(saved.get("error", "")))
		if not saved_ok:
			continue
		# 保存結果の経路はルートからの相対なので、ルートと結合して絶対経路にします。
		var saved_path: String = absolute_root + "/" + str(saved["path"])
		var document: Dictionary = StrictJsonReader.read_file(saved_path)
		_expect(str(document["error"]).is_empty(), "round trip read file " + str(item["name"]))
		_expect(_same(payload, document["data"]), "round trip file content " + str(item["name"]))
		var loaded: TeamLoadResult = TeamJsonRepository.new().load_file(saved_path, root)
		_expect(loaded != null and loaded.is_valid(), "round trip load " + str(item["name"]))
		# 読み直して正規化しても能力値が変わらないことを確かめます（尺度情報が無いと再換算されます）。
		var reread: Variant = document["data"]
		_expect(reread is Dictionary and _stats_unchanged(payload, TeamEditorNormalizer.normalize_payload(reread as Dictionary)), "round trip stats " + str(item["name"]))


# {
#   責務: [_stats_unchanged: 保存前の選手の能力値と、読み直して正規化した後の能力値が同じかを照合します]
#   処理: [1: 選手の人数を照合します; 2: 契約の能力項目ごとに値を比べます]
#   引数: [payload: 保存前の修復結果; reread: 読み直して正規化した結果]
#   戻り値: [bool: 全選手の能力値が同じならtrue]
# }
func _stats_unchanged(payload: Dictionary, reread: Dictionary) -> bool:
	var fields: Array = TeamEditorContract.values()["stat_fields"] as Array
	var before: Array = payload.get("選手一覧", []) as Array
	var after: Array = reread.get("選手一覧", []) as Array
	if before.size() != after.size():
		return false
	for index: int in range(before.size()):
		var left: Dictionary = before[index] as Dictionary
		var right: Dictionary = after[index] as Dictionary
		for field: Variant in fields:
			if not _same(left.get(field), right.get(field)):
				return false
	return true


# {
#   責務: [_probe: 生成後の乱数状態を、続く値で読み取ります]
#   処理: [1: 一様乱数を引きます; 2: 正規乱数を引きます; 3: 両方を辞書で返します]
#   引数: [rng: 乱数源]
#   戻り値: [Dictionary: randomとgaussの値]
# }
func _probe(rng: PythonRandomStream) -> Dictionary:
	return {"random": rng.random(), "gauss": rng.gauss(0.0, 1.0)}


# {
#   責務: [_issue_rows: 検証の指摘を、Python参照と同じ形の行へ直します]
#   処理: [1: 修復済みの辞書を検証します; 2: パスと説明の組にします]
#   引数: [payload: 検証するチームJSON]
#   戻り値: [Array: パスと説明の行]
# }
func _issue_rows(payload: Dictionary) -> Array:
	var rows: Array = []
	for issue: TeamEditorIssue in TeamEditorValidator.validate_payload(payload):
		rows.append({"path": issue.path, "message": issue.message})
	return rows


# {
#   責務: [_copy: 検査用の値を深く複製します]
#   処理: [1: 辞書と配列は複製します; 2: それ以外は値をそのまま返します]
#   引数: [value: 複製する値]
#   戻り値: [Variant: 複製した値]
# }
func _copy(value: Variant) -> Variant:
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	if value is Array:
		return (value as Array).duplicate(true)
	return value


# {
#   責務: [_same: 二つの値をJSONの意味で比べます。数値は値で比べ、真偽値と文字列は型まで比べます]
#   処理: [1: 数値同士は許容差で比べます; 2: 辞書と配列は鍵と順序を含めて再帰的に比べます; 3: それ以外は型と値を比べます]
#   引数: [expected: fixtureの値; actual: 実行結果]
#   戻り値: [bool: 同じならtrue]
# }
func _same(expected: Variant, actual: Variant) -> bool:
	if _is_number(expected) and _is_number(actual):
		return absf(TeamEditorNumber.as_float(expected) - TeamEditorNumber.as_float(actual)) <= NUMBER_TOLERANCE
	if expected is Dictionary and actual is Dictionary:
		var left: Dictionary = expected as Dictionary
		var right: Dictionary = actual as Dictionary
		if left.size() != right.size() or left.keys() != right.keys():
			return false
		for key: Variant in left.keys():
			if not right.has(key) or not _same(left[key], right[key]):
				return false
		return true
	if expected is Array and actual is Array:
		var left_list: Array = expected as Array
		var right_list: Array = actual as Array
		if left_list.size() != right_list.size():
			return false
		for index: int in range(left_list.size()):
			if not _same(left_list[index], right_list[index]):
				return false
		return true
	if expected is bool or actual is bool:
		return expected is bool and actual is bool and expected == actual
	return typeof(expected) == typeof(actual) and expected == actual


# {
#   責務: [_is_number: 値が整数か実数かを判定します]
#   処理: [1: 型を見ます]
#   引数: [value: 判定する値]
#   戻り値: [bool: 数値ならtrue]
# }
func _is_number(value: Variant) -> bool:
	return value is int or value is float


# {
#   責務: [_expect: 条件を数え、偽なら失敗として記録します]
#   処理: [1: 検査数を増やします; 2: 偽なら失敗数を増やし、説明を出力します]
#   引数: [condition: 満たすべき条件; detail: 失敗時の説明]
#   戻り値: [void: 出力と内部の数を更新します]
# }
func _expect(condition: bool, detail: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("Team repair assertion: " + detail)


# {
#   責務: [_finish: 完了マーカーを出力し、失敗の有無を終了コードに反映します]
#   処理: [1: 検査数と失敗数を出力します; 2: 失敗が0なら終了コード0で終えます]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _finish() -> void:
	print("KADOCALCIO_TEAM_REPAIR_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
