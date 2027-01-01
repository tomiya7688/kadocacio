# {
#   責務: [team_file_store_tests: チームファイルの保存・改名・移動・削除・一覧・旧ID置換を、Python参照のfixtureと実エンジンで照合します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _oracle: 読込済みのPython参照fixture; _id_counter: 固定IDの採番; _known: Pythonと意図的に違う結果の一覧]
# }
extends SceneTree

const RUN_ROOT: String = "user://team_file_tests"
const TEAM_ID_PATTERN: String = "^team:[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$"

var _assertions: int = 0
var _failures: int = 0
var _oracle: Dictionary = {}
var _id_counter: int = 0
var _known: Dictionary = {}
var _skipped: int = 0


# {
#   責務: [_initialize: fixtureを読み、保存処理の各検査を順に実行します]
#   処理: [1: --oracleの指定を読み込みます; 2: 書式・ID・旧ID置換・パス制限を検査します; 3: 各ケースをPython参照と照合します; 4: 結果を出力します]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	# 読込に失敗した場合は、後続の照合を行わず失敗として終えます。
	if not _load_oracle():
		_expect(false, "team file oracle must load")
		_finish()
		return
	for entry: Dictionary in _oracle["known_differences"] as Array:
		_known[entry["name"]] = entry
	_test_writer()
	_test_writer_layout()
	_test_writer_round_trip()
	_test_identity()
	for case: Dictionary in _oracle["cases"] as Array:
		_run_case(case)
	_test_readable_by_repository()
	_test_reference_updater()
	_test_path_guards()
	_test_same_entry()
	_test_atomic_writes()
	_test_content_checks()
	_test_case_names_on_disk()
	_test_links_and_hidden()
	TeamIdentity.set_id_generator(Callable())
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
#   責務: [_test_writer: JSON書式の関数が、Pythonの json.dump と同じ文字列を作ることを確かめます]
#   処理: [1: 空の配列・辞書・改行・引用符・制御文字を含む値を書きます; 2: 期待する文字列と比べます]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_writer() -> void:
	# 期待文字列は Python の json.dumps(indent=2, ensure_ascii=False) の出力を手で写したものです。
	var value: Dictionary = {"b": 1, "a": [], "c": {}, "d": "日本/\"x\"\n\t\u0001", "e": 11.0}
	var expected: String = "{\n  \"b\": 1,\n  \"a\": [],\n  \"c\": {},\n  \"d\": \"日本/\\\"x\\\"\\n\\t\\u0001\",\n  \"e\": 11\n}"
	_expect(TeamFileStore.to_json_text(value) == expected, "writer matches python json.dump layout")


# {
#   責務: [_test_writer_layout: 入れ子・空の要素・エスケープ・数値・真偽・nullの書式が、期待する行の並びと一致することを確かめます]
#   処理: [1: 期待する行を一行ずつ書いた配列を作ります; 2: 同じ値を書き、行を改行で連結した文字列と比べます]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_writer_layout() -> void:
	# 期待する行は Python の json.dumps(indent=2, ensure_ascii=False) の書式を手で写したものです。
	var value: Dictionary = {
		"入れ子": {"配列": [1, -2, {"空": {}}, []], "日本": "漢字かな"},
		"文字": "a\"b\\c\nd\te\bf\fg\u0001h\u001fi/j",
		"数": [50.0, 0.1, NAN, 3, true, false, null],
	}
	var lines: PackedStringArray = [
		"{",
		"  \"入れ子\": {",
		"    \"配列\": [",
		"      1,",
		"      -2,",
		"      {",
		"        \"空\": {}",
		"      },",
		"      []",
		"    ],",
		"    \"日本\": \"漢字かな\"",
		"  },",
		"  \"文字\": \"a\\\"b\\\\c\\nd\\te\\bf\\fg\\u0001h\\u001fi/j\",",
		"  \"数\": [",
		"    50,",
		"    0.1,",
		"    null,",
		"    3,",
		"    true,",
		"    false,",
		"    null",
		"  ]",
		"}",
	]
	_expect(TeamFileStore.to_json_text(value) == "\n".join(lines), "writer lays out nested values and escapes like python")
	_expect(TeamFileStore.to_json_text({}) == "{}", "empty dictionary is written as {}")
	_expect(TeamFileStore.to_json_text([]) == "[]", "empty array is written as []")
	_expect(TeamFileStore.to_json_text("\"") == "\"\\\"\"", "a top-level string is quoted and escaped")


# {
#   責務: [_test_writer_round_trip: 数千要素の文書を書いて読み戻すと、元の値と一致することを確かめます]
#   処理: [1: 入れ子の辞書・配列・日本語・エスケープ・実数を含む文書を作ります; 2: to_json_textで書きStrictJsonReaderで読みます; 3: 読めた値を元の値と比べます]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_writer_round_trip() -> void:
	# 文字列の書き換えと数値の書式が大きな文書でも崩れないことを、読み戻しで確かめます。
	var items: Array = []
	for index: int in 3000:
		items.append({
			"id": index,
			"名前": "選手%d \"x\"\n\t\\" % index,
			"値": index * 0.5,
			"割合": 1.0 / 3.0,
			"tags": ["a", "日本", ""],
			"空": {},
		})
	var doc: Dictionary = {"data": items}
	var parsed: Dictionary = StrictJsonReader.parse(TeamFileStore.to_json_text(doc))
	var read_error: String = str(parsed["error"])
	_expect(read_error.is_empty(), "large document is read back without an error")
	if read_error.is_empty():
		_expect(_same_json(parsed["data"], doc), "large document round-trips to the same values")


# {
#   責務: [_test_identity: 新規IDの書式、旧パスIDの作り方、別名の重複除去を確かめます]
#   処理: [1: 既定の生成でUUID4の書式を確かめます; 2: 旧パスIDの区切りと.の扱いを確かめます; 3: 別名に新しい旧IDを足し、重複と空を除くことを確かめます; 4: 不正な永続IDを拒否することを確かめます]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_identity() -> void:
	# 試験の固定IDを使わず、既定の生成の書式だけを確かめます。
	TeamIdentity.set_id_generator(Callable())
	var pattern: RegEx = RegEx.create_from_string(TEAM_ID_PATTERN)
	var generated: String = TeamIdentity.new_team_id()
	_expect(pattern.search(generated) != null, "default team id is uuid4 shape")
	_expect(TeamIdentity.normalize_team_id(generated)["ok"] as bool, "generated id is accepted")
	_expect(TeamIdentity.legacy_team_id("sub\\A.json") == "json:sub/A.json", "legacy id uses forward slashes")
	_expect(TeamIdentity.legacy_team_id("./sub//A.json") == "json:sub/A.json", "legacy id drops empty and dot parts")
	var payload: Dictionary = {"チーム情報": {}, "チームID別名": ["json:a.json", " json:a.json ", ""]}
	var ensured: Dictionary = TeamIdentity.ensure_team_identity(payload, "json:b.json")
	_expect(ensured["ok"] as bool, "ensure accepts a payload without id")
	_expect(_equal(payload[TeamIdentity.ID_KEY], ensured["id"]), "ensure writes the new id")
	_expect(_equal(payload[TeamIdentity.ALIASES_KEY], ["json:a.json", "json:b.json"]), "aliases are unique and keep order")
	var rejected: Dictionary = TeamIdentity.ensure_team_identity({"チームID": "bad id"}, "")
	_expect(not (rejected["ok"] as bool), "invalid stored id is rejected")


# {
#   責務: [_run_case: 一つのケースの初期状態を作り、操作列を実行してPython参照と比べます]
#   処理: [1: 一時フォルダを作り直し初期ファイルを書きます; 2: 固定IDと保存先を設定します; 3: 操作を順に行い結果を照合します; 4: 最終的なファイルとフォルダを照合します]
#   引数: [case: fixtureの一ケース]
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _run_case(case: Dictionary) -> void:
	# 既知の差があるケースは、Godotの期待値と違うことも同時に確かめます。
	var name: String = case["name"]
	var base: String = ProjectSettings.globalize_path(RUN_ROOT + "/" + name)
	_remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base + "/teams")
	_write_seed(base, case["seed"] as Dictionary)
	_id_counter = 0
	TeamIdentity.set_id_generator(Callable(self, "_next_id"))
	var references: PackedStringArray = PackedStringArray([base + "/leagues.json", base + "/league_state.json"])
	var store: TeamFileStore = TeamFileStore.new(base + "/teams", references)
	var expected_steps: Array = case["steps"] as Array
	var operations: Array = case["operations"] as Array
	for index: int in operations.size():
		var actual: Dictionary = _run_operation(store, operations[index] as Dictionary)
		_check_step("%s step %d" % [name, index], expected_steps[index] as Dictionary, actual)
	var actual_tree: Array = _collect_tree(base)
	var expected_files: Dictionary = case["files"] as Dictionary
	var expected_dirs: Array = case["dirs"] as Array
	if _known.has(name):
		var known: Dictionary = _known[name] as Dictionary
		expected_files = known["godot_files"] as Dictionary
		expected_dirs = known["godot_dirs"] as Array
		_expect(not _same_files(expected_files, case["files"] as Dictionary), name + " known difference differs from python")
	_expect(_same_files(actual_tree[0] as Dictionary, expected_files), name + " final files match")
	_expect(_same_dirs(actual_tree[1] as Array, expected_dirs), name + " final folders match")
	_remove_tree(base)


# {
#   責務: [_run_operation: 一つの操作をTeamFileStoreで行い、比べやすい形の結果にします]
#   処理: [1: 保存では所有権の複製を渡します; 2: 削除と一覧は戻り値をそのまま形を揃えます; 3: 一覧の検証結果は辞書の配列にします]
#   引数: [store: 操作対象のストア; operation: fixtureの操作]
#   戻り値: [Dictionary: 操作結果]
# }
func _run_operation(store: TeamFileStore, operation: Dictionary) -> Dictionary:
	# 入力のfixtureを書き換えないよう、保存には必ず複製を渡します。
	var kind: String = operation["op"]
	if kind == "save":
		var payload: Dictionary = (operation["payload"] as Dictionary).duplicate(true)
		var source: String = str(operation.get("source", ""))
		var folder: Variant = operation.get("folder", null)
		var saved: Dictionary = store.save(payload, source, folder)
		return {"ok": saved["ok"], "path": saved["path"], "id": saved["id"], "error": saved["error"]}
	if kind == "delete":
		var removed: Dictionary = store.delete(str(operation["path"]))
		return {"ok": removed["ok"], "error": removed["error"]}
	var scanned: Dictionary = store.scan_folder(str(operation["folder"]))
	var entries: Array = []
	for entry: Dictionary in scanned["entries"] as Array:
		var issues: Array = []
		for issue_value: Variant in entry["issues"] as Array:
			var issue: TeamEditorIssue = issue_value as TeamEditorIssue
			issues.append({"path": issue.path, "message": issue.message, "fixable": issue.fixable})
		entries.append({"path": entry["path"], "payload": entry["payload"], "issues": issues})
	return {"ok": scanned["ok"], "error": scanned["error"], "folders": scanned["folders"], "entries": entries}


# {
#   責務: [_check_step: 一つの操作の結果を、Python参照の結果と照合します]
#   処理: [1: 成否を比べます; 2: 成功なら相対パス・ID・一覧の内容を比べます; 3: 失敗なら説明文を比べ、ioの失敗は失敗が記録されたことだけ確かめます]
#   引数: [label: 検査の名前; expected: Python参照の結果; actual: Godotの結果]
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _check_step(label: String, expected: Dictionary, actual: Dictionary) -> void:
	# 期待する鍵だけを比べ、Python側にない鍵の扱いは各操作の形に合わせます。
	_expect((actual["ok"] as bool) == (expected["ok"] as bool), label + " ok")
	if expected["ok"] as bool:
		if expected.has("path"):
			_expect(_equal(actual["path"], expected["path"]), label + " path")
		if expected.has("id"):
			_expect(_equal(actual["id"], expected["id"]), label + " id")
		if expected.has("folders"):
			_expect(_same_json(actual["folders"], expected["folders"]), label + " folders")
			_expect(_same_json(actual["entries"], expected["entries"]), label + " entries")
		return
	if expected.has("error"):
		_expect(_equal(actual["error"], expected["error"]), label + " error text")
	else:
		_expect(not (actual["error"] as String).is_empty(), label + " io failure recorded")


# {
#   責務: [_test_readable_by_repository: 保存したチームを、既存の試合側の読込口で読めることを確かめます]
#   処理: [1: 七人の選手を持つ最小のチームを保存します; 2: TeamJsonRepositoryで同じパスを読みます; 3: 有効で、IDが保存時と一致することを確かめます]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_readable_by_repository() -> void:
	# 読込の入口は既存の TeamJsonRepository だけを使い、保存側の都合で読み方を変えないようにします。
	var base: String = ProjectSettings.globalize_path(RUN_ROOT + "/readable")
	_remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base + "/teams")
	TeamIdentity.set_id_generator(Callable())
	var players: Array = []
	for index: int in 7:
		players.append({"選手名": "選手%d" % index, "ポジションX": index + 1, "ポジションY": 11 if index == 0 else 8})
	var store: TeamFileStore = TeamFileStore.new(base + "/teams")
	var saved: Dictionary = store.save({"チーム情報": {"チーム名": "読込", "チームの略称": "RD"}, "選手一覧": players})
	_expect(saved["ok"] as bool, "save for repository read")
	var repository: TeamJsonRepository = TeamJsonRepository.new()
	var loaded: TeamLoadResult = repository.load_file(base + "/teams/" + str(saved["path"]), base + "/teams")
	_expect(loaded.is_valid(), "repository reads the saved team")
	if loaded.is_valid():
		_expect(_equal(loaded.team.team_id, saved["id"]), "repository keeps the saved team id")
	_remove_tree(base)


# {
#   責務: [_test_reference_updater: 旧ID置換が一覧のファイルだけを対象にし、読めない・書けないファイルを理由付きで返すことを確かめます]
#   処理: [1: 旧IDを含むファイル・壊れたファイル・書けないファイル・対象外のファイルを作ります; 2: 置換を実行します; 3: 更新・報告・書けなかったファイルの内容を照合します]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_reference_updater() -> void:
	# 書けないファイルは、一時ファイルの場所をフォルダで塞いで再現します。
	var base: String = ProjectSettings.globalize_path(RUN_ROOT + "/references")
	_remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base)
	var good: String = base + "/good.json"
	var broken: String = base + "/broken.json"
	var stuck: String = base + "/stuck.json"
	var clean: String = base + "/clean.json"
	var missing: String = base + "/missing.json"
	_write_text(good, "{\"所属\": [\"json:old.json\", \"x\"], \"json:old.json\": \"keep\", \"n\": 1}\n")
	_write_text(broken, "{broken")
	_write_text(stuck, "{\"v\": \"json:old.json\"}\n")
	_write_text(clean, "{\"v\": 1}\n")
	# 書込みの改名だけを失敗させ、書けないファイルの扱いを確かめます。
	var stuck_fails: Callable = func(from: String, to: String) -> int:
		if to == stuck and from.ends_with(".tmp"):
			return ERR_FILE_CANT_WRITE
		return DirAccess.rename_absolute(from, to)
	var paths: PackedStringArray = PackedStringArray([good, broken, stuck, clean, missing])
	var result: Dictionary = TeamReferenceUpdater.replace_in_files(paths, "json:old.json", "team:new", stuck_fails)
	var updated: PackedStringArray = result["updated"]
	_expect(updated.size() == 1 and updated[0] == good, "only the changed readable file is updated")
	var skipped: Array = result["skipped"] as Array
	_expect(skipped.size() == 2, "unreadable and unwritable files are reported")
	if skipped.size() == 2:
		_expect(_equal((skipped[0] as Dictionary)["path"], broken) and ((skipped[0] as Dictionary)["reason"] as String).begins_with("読めません"), "broken json reason")
		_expect(_equal((skipped[1] as Dictionary)["path"], stuck) and ((skipped[1] as Dictionary)["reason"] as String).begins_with("書けません"), "unwritable file reason")
	var good_text: String = FileAccess.get_file_as_string(good)
	_expect(good_text.contains("team:new") and not good_text.contains("json:old.json"), "old id replaced in keys and values")
	_expect(FileAccess.get_file_as_string(stuck) == "{\"v\": \"json:old.json\"}\n", "unwritable file keeps its content")
	_expect(not FileAccess.file_exists(good + ".tmp"), "no temporary file remains")
	var unchanged: Dictionary = TeamReferenceUpdater.replace_in_files(paths, "team:new", "team:new")
	_expect((unchanged["updated"] as PackedStringArray).is_empty(), "same old and new id changes nothing")
	_remove_tree(base)


# {
#   責務: [_test_path_guards: ルート外の指定、ドライブ指定、兄弟フォルダ、リンクを拒否し、外のファイルに触れないことを確かめます]
#   処理: [1: 通常の範囲外の相対パスを削除・保存・一覧で拒否します; 2: Windowsではルート内の接合点を作り、その先を拒否します; 3: 拒否後に外のファイルが残ることを確かめます]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_path_guards() -> void:
	# 外の位置にあるファイルは、拒否後も残っていることを確かめます。
	var base: String = ProjectSettings.globalize_path(RUN_ROOT + "/guards")
	_remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base + "/teams/sub")
	DirAccess.make_dir_recursive_absolute(base + "/teams2")
	DirAccess.make_dir_recursive_absolute(base + "/outside")
	_write_text(base + "/teams2/x.json", "{}\n")
	_write_text(base + "/outside/keep.json", "{}\n")
	var store: TeamFileStore = TeamFileStore.new(base + "/teams")
	var payload: Dictionary = {"チーム情報": {"チーム名": "G"}, "選手一覧": []}
	for path: String in ["../teams2/x.json", "C:/x.json", "/x.json", "sub/../../x.json"]:
		var removed: Dictionary = store.delete(path)
		_expect(not (removed["ok"] as bool) and _equal(removed["error"], TeamFileStore.OUTSIDE_OPERATION), "delete rejects " + path)
	_expect(FileAccess.file_exists(base + "/teams2/x.json"), "sibling folder file is kept")
	var saved: Dictionary = store.save(payload.duplicate(true), "../teams2/x.json")
	_expect(not (saved["ok"] as bool), "save rejects a sibling folder source")
	var listed: Dictionary = store.scan_folder("../teams2")
	_expect(not (listed["ok"] as bool) and _equal(listed["error"], TeamFileStore.OUTSIDE_LIST), "scan rejects a sibling folder")
	if OS.get_name() == "Windows":
		var link: String = base + "/teams/link"
		var target: String = (base + "/outside").replace("/", "\\")
		var output: Array = []
		var code: int = OS.execute("cmd", PackedStringArray(["/c", "mklink", "/J", link.replace("/", "\\"), target]), output, true)
		if code == 0:
			var listed_link: Dictionary = store.scan_folder("link")
			_expect(not (listed_link["ok"] as bool) and _equal(listed_link["error"], TeamFileStore.OUTSIDE_LIST), "scan rejects a junction leading outside")
			var deleted: Dictionary = store.delete("link/keep.json")
			_expect(not (deleted["ok"] as bool) and _equal(deleted["error"], TeamFileStore.OUTSIDE_OPERATION), "delete rejects a junction leading outside")
			var saved_link: Dictionary = store.save(payload.duplicate(true), "", "link")
			_expect(not (saved_link["ok"] as bool) and _equal(saved_link["error"], TeamFileStore.OUTSIDE_SAVE), "save rejects a junction leading outside")
			_expect(FileAccess.file_exists(base + "/outside/keep.json"), "file behind the junction is kept")
			DirAccess.remove_absolute(link)
		else:
			_expect(false, "junction fixture could not be created: " + str(output))
	_remove_tree(base)


# {
#   責務: [_next_id: 試験中の新規IDを順番に返します]
#   処理: [1: 採番を一つ進めます; 2: Python参照と同じ書式で文字列を作ります]
#   引数: []
#   戻り値: [String: team:で始まる固定ID]
# }
func _next_id() -> String:
	# Python参照の ID_TEMPLATE と同じ桁数の固定IDを返します。
	_id_counter += 1
	return "team:00000000-0000-4000-8000-%012d" % _id_counter


# {
#   責務: [_write_seed: fixtureの初期ファイルとフォルダを作ります]
#   処理: [1: 末尾が/の項目はフォルダにします; 2: それ以外は親フォルダを作って本文を書きます]
#   引数: [base: 作業フォルダ; seed: 相対パスから本文への辞書]
#   戻り値: [void: 作業フォルダの中だけに書きます]
# }
func _write_seed(base: String, seed: Dictionary) -> void:
	# 初期状態はPython側と同じ本文を使い、差が出ない前提を作ります。
	for key: Variant in seed.keys():
		var relative: String = str(key)
		var target: String = base + "/" + relative
		if relative.ends_with("/"):
			DirAccess.make_dir_recursive_absolute(target.trim_suffix("/"))
		else:
			DirAccess.make_dir_recursive_absolute(target.get_base_dir())
			_write_text(target, str(seed[key]))


# {
#   責務: [_write_text: 本文をUTF-8のまま書きます]
#   処理: [1: ファイルを書き込みで開きます; 2: 本文を書き、閉じます]
#   引数: [path: OS絶対パス; text: 書く本文]
#   戻り値: [void: 作業フォルダの中のファイルだけを書きます]
# }
func _write_text(path: String, text: String) -> void:
	# 改行や日本語を変換せず、読み取り側と同じバイト列を書きます。
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_expect(false, "write fixture file: " + path)
		return
	file.store_string(text)
	file.close()


# {
#   責務: [_test_same_entry: 同じ実体かどうかの判定を、一覧だけで確かめます。どのOSでも同じ結果になります]
#   処理: [1: 完全一致・大文字小文字だけの違い・フォルダの違い・一覧に両方ある場合を並べて比べます]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_same_entry() -> void:
	# 判定は与えられた一覧だけで決まるため、ファイルシステムの大文字小文字の扱いに依存しません。
	_expect(TeamFileStore.is_same_entry("a.json", "a.json", PackedStringArray()), "exact name is the same entry")
	_expect(TeamFileStore.is_same_entry("foo.json", "Foo.json", PackedStringArray(["Foo.json"])), "case-only name with one listed entry is the same")
	_expect(not TeamFileStore.is_same_entry("foo.json", "Foo.json", PackedStringArray(["Foo.json", "foo.json"])), "case-only names listed together are separate")
	_expect(not TeamFileStore.is_same_entry("x.json", "Foo.json", PackedStringArray(["Foo.json"])), "different names are separate")
	_expect(not TeamFileStore.is_same_entry("sub/foo.json", "Sub/Foo.json", PackedStringArray(["Foo.json"])), "case-only folder difference is separate")
	_expect(not TeamFileStore.is_same_entry("foo.json", "", PackedStringArray()), "no source is never the same")


# {
#   責務: [_test_atomic_writes: 上書きの途中で改名が失敗しても、元の内容が必ずどこかに残ることを確かめます]
#   処理: [1: 退避の改名が失敗する場合; 2: 配置が失敗し元へ戻せる場合; 3: 配置と戻しの両方が失敗する場合; 4: 成功時に退避先と一時ファイルが残らない場合を、改名を差し替えて確かめます]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_atomic_writes() -> void:
	# 改名の差し替えは、目的のパスへの改名と退避先への改名だけを狙って失敗させます。
	var base: String = ProjectSettings.globalize_path(RUN_ROOT + "/atomic")
	var target: String = base + "/A.json"
	_remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base)
	_reset_base(base, target)
	var copy_fails: Callable = func(from: String, to: String) -> int:
		if to.begins_with(target + ".bak"):
			return ERR_FILE_CANT_WRITE
		return DirAccess.copy_absolute(from, to)
	var result: Dictionary = TeamFileStore.write_json_atomic(target, {"x": 2}, Callable(), copy_fails)
	_expect(not (result["ok"] as bool), "failure to copy the original aside is reported")
	_expect(FileAccess.get_file_as_string(target) == "old\n", "original survives a failed copy")
	_expect(_sorted_names(base) == PackedStringArray(["A.json"]), "no copy or temporary file remains after a failed copy")

	_reset_base(base, target)
	var truncating_copy: Callable = func(from: String, to: String) -> int:
		var whole: PackedByteArray = FileAccess.get_file_as_bytes(from)
		var file: FileAccess = FileAccess.open(to, FileAccess.WRITE)
		file.store_buffer(whole.slice(0, whole.size() / 2))
		file.close()
		return OK
	result = TeamFileStore.write_json_atomic(target, {"x": 2}, Callable(), truncating_copy)
	_expect(not (result["ok"] as bool), "a copy that is cut short is reported as a failure")
	_expect(FileAccess.get_file_as_string(target) == "old\n", "original stays when the copy is cut short")
	_expect(_sorted_names(base) == PackedStringArray(["A.json"]), "truncated copy and temporary file are removed")

	_reset_base(base, target)
	var seen: Array = []
	var record_then_rename: Callable = func(from: String, to: String) -> int:
		if to == target:
			seen.append(FileAccess.get_file_as_string(target))
		return DirAccess.rename_absolute(from, to)
	result = TeamFileStore.write_json_atomic(target, {"x": 2}, record_then_rename)
	_expect(result["ok"] as bool, "overwrite with the recording rename succeeds")
	_expect(seen == ["old\n"], "original content is still at the target when the rename is called")
	_expect(_sorted_names(base) == PackedStringArray(["A.json"]), "success leaves only the target after the copy is removed")

	_reset_base(base, target)
	var place_fails: Callable = func(from: String, to: String) -> int:
		if to == target and from.ends_with(".tmp"):
			return ERR_FILE_CANT_WRITE
		return DirAccess.rename_absolute(from, to)
	result = TeamFileStore.write_json_atomic(target, {"x": 2}, place_fails)
	_expect(not (result["ok"] as bool), "failure to place the new file is reported")
	_expect(FileAccess.get_file_as_string(target) == "old\n", "original stays in place when placing the new file fails")
	_expect(_sorted_names(base) == PackedStringArray(["A.json"]), "temporary file and copy are removed after the failed placing")

	_reset_base(base, target)
	var place_removes_then_fails: Callable = func(from: String, to: String) -> int:
		if to == target and from.ends_with(".tmp"):
			DirAccess.remove_absolute(target)
			return ERR_FILE_CANT_WRITE
		return DirAccess.rename_absolute(from, to)
	result = TeamFileStore.write_json_atomic(target, {"x": 2}, place_removes_then_fails)
	_expect(not (result["ok"] as bool), "failure is reported when the placing removed the target first")
	_expect(FileAccess.get_file_as_string(target) == "old\n", "the copy is moved back to the target")
	_expect(_sorted_names(base) == PackedStringArray(["A.json"]), "only the target remains after the restore")

	_reset_base(base, target)
	var place_and_restore_fail: Callable = func(from: String, to: String) -> int:
		if to == target and from.ends_with(".tmp"):
			DirAccess.remove_absolute(target)
			return ERR_FILE_CANT_WRITE
		if to == target:
			return ERR_FILE_CANT_WRITE
		return DirAccess.rename_absolute(from, to)
	result = TeamFileStore.write_json_atomic(target, {"x": 2}, place_and_restore_fail)
	var kept: Array = result["kept"] as Array
	_expect(not (result["ok"] as bool), "failure is reported when the restore also fails")
	_expect(kept.size() == 2, "copy and temporary file are kept and reported")
	_expect(not FileAccess.file_exists(target), "target is absent only while the restore fails")
	if kept.size() == 2:
		_expect(FileAccess.get_file_as_string(kept[0] as String) == "old\n", "original content is kept at the reported copy")
		_expect(FileAccess.file_exists(kept[1] as String), "the reported temporary file exists")

	_reset_base(base, target)
	result = TeamFileStore.write_json_atomic(target, {"x": 2})
	_expect(result["ok"] as bool, "overwrite succeeds")
	_expect((result["kept"] as Array).is_empty(), "success leaves no backup")
	_expect(_sorted_names(base) == PackedStringArray(["A.json"]), "success leaves only the target")
	_expect(FileAccess.get_file_as_string(target) == "{\n  \"x\": 2\n}\n", "overwrite writes the new content")


# {
#   責務: [_test_content_checks: 書いた内容と複製の照合が、一致・切れた内容・同じ長さで違う内容・無いファイルを正しく区別することを確かめます]
#   処理: [1: _holds_bytesに一致・切れた・同じ長さの別内容・無いファイルを渡す; 2: _same_contentに同じ・違う・無い元を渡す]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_content_checks() -> void:
	var base: String = ProjectSettings.globalize_path(RUN_ROOT + "/content_checks")
	_remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base)
	var path: String = base + "/c.json"
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string("abcd")
	file.close()
	_expect(TeamFileStore._holds_bytes(path, "abcd".to_utf8_buffer()), "matching bytes are accepted")
	_expect(not TeamFileStore._holds_bytes(path, "abc".to_utf8_buffer()), "a cut-short file is rejected")
	_expect(not TeamFileStore._holds_bytes(path, "wxyz".to_utf8_buffer()), "same-length different content is rejected")
	_expect(not TeamFileStore._holds_bytes(base + "/missing.json", "abcd".to_utf8_buffer()), "a missing file is rejected")
	var copy_path: String = base + "/copy.json"
	DirAccess.copy_absolute(path, copy_path)
	_expect(TeamFileStore._same_content(path, copy_path), "identical files are the same content")
	file = FileAccess.open(copy_path, FileAccess.WRITE)
	file.store_string("wxyz")
	file.close()
	_expect(not TeamFileStore._same_content(path, copy_path), "same-length different files are not the same content")
	_expect(not TeamFileStore._same_content(base + "/missing.json", copy_path), "a missing original is not the same content")
	_remove_tree(base)


# {
#   責務: [_test_case_names_on_disk: 大文字小文字だけ違う二つの名前が実際にあるファイルシステムでは、別のチームを上書きしないことを確かめます]
#   処理: [1: Foo.jsonとfoo.jsonを作り、一つしか残らないなら確かめずに終えます; 2: 二つ残るなら、foo.jsonへ保存して番号付きになり既存のfoo.jsonが残ることを確かめます]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _test_case_names_on_disk() -> void:
	# Windowsのように一つしか作れない環境では、同じ実体として扱う既存の経路で確かめます。
	var root: String = ProjectSettings.globalize_path(RUN_ROOT + "/case_names")
	var base: String = root + "/teams"
	_remove_tree(root)
	DirAccess.make_dir_recursive_absolute(base)
	_write_text(base + "/Foo.json", "{\n  \"チーム情報\": {\"チーム名\": \"Foo\"}\n}\n")
	_write_text(base + "/foo.json", "{\n  \"チーム情報\": {\"チーム名\": \"other\"}\n}\n")
	if _sorted_names(base).size() != 2:
		_expect(_sorted_names(base).size() == 1, "a case-insensitive file system keeps one entry")
		return
	var store: TeamFileStore = TeamFileStore.new(base, PackedStringArray())
	var payload: Dictionary = {"チーム情報": {"チーム名": "foo"}, "チームID": "team:00000000-0000-4000-8000-000000000001"}
	var saved: Dictionary = store.save(payload, "Foo.json")
	_expect(saved["ok"] as bool, "save from Foo.json succeeds when foo.json is another team")
	_expect(str(saved["path"]) == "foo (2).json", "the new name avoids the other team's file")
	_expect(FileAccess.get_file_as_string(base + "/foo.json").contains("other"), "the other team's foo.json is untouched")
	_expect(not FileAccess.file_exists(base + "/Foo.json"), "the old Foo.json is removed after moving")


# {
#   責務: [_reset_base: 試験フォルダを空にし、元のファイルを一つだけ書き直します]
#   処理: [1: 試験フォルダを消して作り直します; 2: 元の内容を書きます]
#   引数: [base: 試験フォルダのOS絶対パス; target: 元ファイルのOS絶対パス]
#   戻り値: [void: 前のケースの退避先や一時ファイルを残さないための準備です]
# }
func _reset_base(base: String, target: String) -> void:
	# ケースごとに残りを持ち越さないよう、毎回フォルダを作り直します。
	_remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base)
	_write_text(target, "old\n")


# {
#   責務: [_make_link: 試験フォルダの中にファイルへのリンクを作ります。作れない環境では理由を返します]
#   処理: [1: Windowsはmklink、それ以外はlnを実行します; 2: 終了コードが0なら空の理由を、それ以外は理由を返します]
#   引数: [link: 作るリンクのOS絶対パス; target: リンク先のOS絶対パス（存在しなくてもよい）]
#   戻り値: [String: 作れた時は空、作れなかった時は終了コードを含む理由]
# }
func _make_link(link: String, target: String) -> String:
	# Linuxでは作れないことを失敗として扱い、Windowsでは権限不足の場合だけ飛ばせるようにします。
	var code: int = -1
	if OS.get_name() == "Windows":
		code = OS.execute("cmd", ["/c", "mklink", link.replace("/", "\\"), target.replace("/", "\\")])
	else:
		code = OS.execute("ln", ["-s", target, link])
	if code == 0:
		return ""
	return "リンクを作れません（終了コード %d）" % code


# {
#   責務: [_test_links_and_hidden: リンク先をルート外へ書いたり消したりしないことと、隠し項目の一覧を確かめます]
#   処理: [1: 一時名が壊れたリンクでも外へ書かないことを確かめます; 2: 保存先の壊れたリンクは番号付けで避けることを確かめます; 3: リンクの削除と元ファイルへの指定を拒否することを確かめます; 4: Windowsの隠し属性の項目が一覧に出ることを確かめます]
#   引数: []
#   戻り値: [void: 失敗時は試験失敗を記録し、飛ばした検査の数を出力します]
# }
func _test_links_and_hidden() -> void:
	var root: String = ProjectSettings.globalize_path(RUN_ROOT + "/links")
	var teams: String = root + "/teams"
	var outside: String = root + "/outside"
	_remove_tree(root)
	DirAccess.make_dir_recursive_absolute(teams)
	DirAccess.make_dir_recursive_absolute(outside)
	var outside_new: String = outside + "/new.json"
	var reason: String = _make_link(teams + "/A.json.tmp", outside_new)
	if reason.is_empty():
		var written: Dictionary = TeamFileStore.write_json_atomic(teams + "/A.json", {"x": 1})
		_expect(written["ok"] as bool, "write succeeds when the usual temporary name is a dangling link")
		_expect(not FileAccess.file_exists(outside_new), "a dangling temporary link does not lead the write outside the root")
	else:
		_link_check_unavailable(reason, "temporary link")
	var store: TeamFileStore = TeamFileStore.new(teams, PackedStringArray())
	var id_one: String = "team:00000000-0000-4000-8000-000000000001"
	var id_two: String = "team:00000000-0000-4000-8000-000000000002"
	reason = _make_link(teams + "/Q.json", outside + "/q.json")
	if reason.is_empty():
		var saved: Dictionary = store.save({"チーム情報": {"チーム名": "Q"}, "チームID": id_one}, "")
		_expect(saved["ok"] as bool and str(saved["path"]) == "Q (2).json", "a dangling candidate link is not overwritten")
		_expect(not FileAccess.file_exists(outside + "/q.json"), "saving does not write through a dangling candidate link")
	else:
		_link_check_unavailable(reason, "candidate link")
	_write_text(outside + "/keep.json", "keep\n")
	reason = _make_link(teams + "/L.json", outside + "/keep.json")
	if reason.is_empty():
		var removed: Dictionary = store.delete("L.json")
		_expect(not (removed["ok"] as bool), "delete refuses a file that is a link")
		_expect(FileAccess.get_file_as_string(outside + "/keep.json") == "keep\n", "the outside target survives a refused delete")
	else:
		_link_check_unavailable(reason, "delete link")
	reason = _make_link(teams + "/S.json", outside + "/keep.json")
	if reason.is_empty():
		var from_link: Dictionary = store.save({"チーム情報": {"チーム名": "S"}, "チームID": id_two}, "S.json")
		_expect(not (from_link["ok"] as bool), "save refuses a link as its source")
		_expect(FileAccess.get_file_as_string(outside + "/keep.json") == "keep\n", "the outside target survives a refused save")
	else:
		_link_check_unavailable(reason, "save source link")
	_check_hidden_attribute(store, teams)
	# 後始末が隠し項目を残すと、フォルダを消せずに残るため、ここで確かめます。
	_remove_tree(root)
	_expect(not DirAccess.dir_exists_absolute(root), "cleanup removes hidden items so the test folder is gone")


# {
#   責務: [_link_check_unavailable: リンクを作れなかった検査を、Linuxでは失敗、Windowsでは飛ばして数えます]
#   処理: [1: Windows以外なら失敗として記録します; 2: Windowsなら飛ばした数を増やし理由を出力します]
#   引数: [reason: リンクを作れなかった理由; label: 検査の名前]
#   戻り値: [void: 飛ばした数は_skippedに加えます]
# }
func _link_check_unavailable(reason: String, label: String) -> void:
	# CIのLinuxでは必ず実行されるため、作れないことを失敗として検出します。
	if OS.get_name() != "Windows":
		_expect(false, label + ": " + reason)
		return
	_skipped += 1
	print("SKIPPED (%s): %s" % [label, reason])


# {
#   責務: [_check_hidden_attribute: Windowsで隠し属性を付けたチームJSONが一覧に出ることを確かめます]
#   処理: [1: Windows以外は飛ばして数えます; 2: 属性を付けたファイルを一覧し、名前が出るか確かめます]
#   引数: [store: 一覧に使うストア; teams: teamsのOS絶対パス]
#   戻り値: [void: 失敗時は試験失敗を記録します]
# }
func _check_hidden_attribute(store: TeamFileStore, teams: String) -> void:
	# 隠し属性は Windows だけの概念なので、他のOSでは飛ばして件数に入れます。
	if OS.get_name() != "Windows":
		_skipped += 1
		print("SKIPPED (hidden attribute): Windowsではありません")
		return
	# 属性を付けたことを確かめてから一覧を調べ、付かなければ失敗にします。
	# （以前は attrib を実行して終了コードも属性も確かめず、属性が付かないまま通っていました。）
	var path: String = teams + "/Attr.json"
	_write_text(path, "{\"チーム情報\": {\"チーム名\": \"Attr\"}}\n")
	var set_error: Error = FileAccess.set_hidden_attribute(path, true)
	_expect(set_error == OK and FileAccess.get_hidden_attribute(path), "the hidden attribute is set on Attr.json (error %d)" % set_error)
	_expect(_listed_in(store.scan_folder("")["entries"] as Array, "Attr.json"), "a file with the hidden attribute is listed")
	# 隠し属性のフォルダの中のチームも、全体の一覧に出ることを確かめます。
	var folder: String = teams + "/HiddenDir"
	DirAccess.make_dir_recursive_absolute(folder)
	_write_text(folder + "/Inner.json", "{\"チーム情報\": {\"チーム名\": \"Inner\"}}\n")
	var folder_error: Error = FileAccess.set_hidden_attribute(folder, true)
	_expect(folder_error == OK and FileAccess.get_hidden_attribute(folder), "the hidden attribute is set on HiddenDir (error %d)" % folder_error)
	_expect(_listed_in(store.scan_all()["entries"] as Array, "HiddenDir/Inner.json"), "a team inside a hidden folder is in scan_all")


# {
#   責務: [_listed_in: 一覧の結果に指定の相対パスが含まれるかを返します]
#   処理: [1: 各項目のpathを順に比べます; 2: 一致があればtrueを返します]
#   引数: [entries: scan_folder・scan_allのentries; path: 探す相対パス]
#   戻り値: [bool: 含まれればtrue]
# }
func _listed_in(entries: Array, path: String) -> bool:
	# 一覧の項目はDictionaryなので、pathの値だけを文字列として比べます。
	for entry: Dictionary in entries:
		if str(entry["path"]) == path:
			return true
	return false


# {
#   責務: [_sorted_names: フォルダ直下のファイル名を並べ替えて返します]
#   処理: [1: ファイル名を取得します; 2: 並べ替えます]
#   引数: [folder: OS絶対パス]
#   戻り値: [PackedStringArray: 並べ替えたファイル名]
# }
func _sorted_names(folder: String) -> PackedStringArray:
	# 比較のたびに順番が変わらないよう並べ替えてから返します。
	# 隠し項目も含めるため、既定の列挙ではなくDirAccessで直接読みます。
	var names: PackedStringArray = []
	var dir: DirAccess = DirAccess.open(folder)
	if dir == null:
		return names
	dir.include_hidden = true
	dir.list_dir_begin()
	var name: String = dir.get_next()
	while not name.is_empty():
		if name != "." and name != ".." and not dir.current_is_dir():
			names.append(name)
		name = dir.get_next()
	dir.list_dir_end()
	names.sort()
	return names


# {
#   責務: [_collect_tree: 作業フォルダの中のファイル本文とフォルダを、相対パスの形で集めます]
#   処理: [1: リンクでないフォルダを再帰的に読みます; 2: ファイルは本文を、フォルダは一覧へ入れます]
#   引数: [base: 作業フォルダのOS絶対パス]
#   戻り値: [Array]: 0番目はファイル本文の辞書、1番目はフォルダの相対パスの配列
# }
func _collect_tree(base: String) -> Array:
	# 比較のため、フォルダの一覧は後で並べ直します。
	var files: Dictionary = {}
	var folders: Array = []
	_collect_into(base, "", files, folders)
	return [files, folders]


# {
#   責務: [_collect_into: 一フォルダの内容を再帰的に集めます]
#   処理: [1: 名前を順に読みます; 2: リンクのフォルダは一覧に入れるだけで辿りません; 3: 通常のフォルダは再帰し、ファイルは本文を読みます]
#   引数: [abs_dir: 読むフォルダのOS絶対パス; rel: 作業フォルダからの相対パス; files: 結果の辞書; folders: 結果の配列]
#   戻り値: [void: 引数の結果へ追加します]
# }
func _collect_into(abs_dir: String, rel: String, files: Dictionary, folders: Array) -> void:
	# リンク先の内容を集めないよう、リンクは名前だけ確認します。
	var dir: DirAccess = DirAccess.open(abs_dir)
	if dir == null:
		return
	# 隠し項目も比較に含めます（既定では隠し項目が一覧に出ないため）。
	dir.include_hidden = true
	dir.list_dir_begin()
	var name: String = dir.get_next()
	while not name.is_empty():
		if name != "." and name != "..":
			var child_rel: String = name if rel.is_empty() else rel + "/" + name
			if dir.current_is_dir():
				if not dir.is_link(name):
					folders.append(child_rel)
					_collect_into(abs_dir + "/" + name, child_rel, files, folders)
			else:
				files[child_rel] = FileAccess.get_file_as_string(abs_dir + "/" + name)
		name = dir.get_next()
	dir.list_dir_end()


# {
#   責務: [_remove_tree: 作業フォルダを、リンクの先に触れずに消します]
#   処理: [1: 子を順に消します; 2: リンクは接合点そのものだけを消します; 3: 空になったフォルダを消します]
#   引数: [abs_dir: 消すフォルダのOS絶対パス]
#   戻り値: [void: 存在しないフォルダは何もしません]
# }
func _remove_tree(abs_dir: String) -> void:
	# 作業フォルダの外へ出ないよう、リンクの中身は辿りません。
	if not DirAccess.dir_exists_absolute(abs_dir):
		return
	var dir: DirAccess = DirAccess.open(abs_dir)
	# 隠し項目も消します。残すと親フォルダが空にならず、後始末が失敗します。
	dir.include_hidden = true
	dir.list_dir_begin()
	var name: String = dir.get_next()
	var children: Array[String] = []
	while not name.is_empty():
		if name != "." and name != "..":
			children.append(name)
		name = dir.get_next()
	dir.list_dir_end()
	for child: String in children:
		var child_path: String = abs_dir + "/" + child
		if dir.is_link(child):
			DirAccess.remove_absolute(child_path)
		elif DirAccess.dir_exists_absolute(child_path):
			_remove_tree(child_path)
		else:
			DirAccess.remove_absolute(child_path)
	DirAccess.remove_absolute(abs_dir)


# {
#   責務: [_same_files: 二つのファイル本文の辞書が、同じ名前の集合と同じ本文を持つかを比べます]
#   処理: [1: 鍵の集合を比べます; 2: 本文を一つずつ文字列として比べます]
#   引数: [actual: 実際の辞書; expected: 期待する辞書]
#   戻り値: [bool: 一致すればtrue]
# }
func _same_files(actual: Dictionary, expected: Dictionary) -> bool:
	# 本文は文字列として比べ、キーの順・エスケープ・改行の差を見逃さないようにします。
	if actual.size() != expected.size():
		return false
	for key: Variant in expected.keys():
		if not actual.has(key) or actual[key] != expected[key]:
			return false
	return true


# {
#   責務: [_same_dirs: 二つのフォルダ一覧を、並べ替えた上で比べます]
#   処理: [1: 両方を文字列の配列にして並べます; 2: 要素を順に比べます]
#   引数: [actual: 実際の一覧; expected: 期待する一覧]
#   戻り値: [bool: 一致すればtrue]
# }
func _same_dirs(actual: Array, expected: Array) -> bool:
	# 列挙順に依存しないよう、双方を同じ規則で並べ直します。
	var left: Array[String] = []
	for item: Variant in actual:
		left.append(str(item))
	var right: Array[String] = []
	for item: Variant in expected:
		right.append(str(item))
	left.sort()
	right.sort()
	return left == right


# {
#   責務: [_same_json: JSONとして読んだ値を、数の表記の違いを除いて比べます]
#   処理: [1: 辞書は鍵の順まで比べます; 2: 配列は要素を順に比べます; 3: 数は値だけを比べ、それ以外は型と値を比べます]
#   引数: [actual: 実際の値; expected: 期待する値]
#   戻り値: [bool: 一致すればtrue]
# }
func _same_json(actual: Variant, expected: Variant) -> bool:
	# 整数と実数の区別はJSONの読込で失われるため、数としての値だけを比べます。
	if actual is Dictionary and expected is Dictionary:
		var left: Dictionary = actual as Dictionary
		var right: Dictionary = expected as Dictionary
		if left.keys() != right.keys():
			return false
		for key: Variant in left.keys():
			if not _same_json(left[key], right[key]):
				return false
		return true
	if actual is Array and expected is Array:
		var left_array: Array = actual as Array
		var right_array: Array = expected as Array
		if left_array.size() != right_array.size():
			return false
		for index: int in left_array.size():
			if not _same_json(left_array[index], right_array[index]):
				return false
		return true
	if _is_number(actual) and _is_number(expected):
		var left_number: float = actual
		var right_number: float = expected
		return is_equal_approx(left_number, right_number)
	return typeof(actual) == typeof(expected) and actual == expected


# {
#   責務: [_equal: 二つの値が等しいかを、静的な型の警告を避けて判定します]
#   処理: [1: 変数へ受けてから真偽として返します]
#   引数: [left: 左の値; right: 右の値]
#   戻り値: [bool: 等しければtrue]
# }
func _equal(left: Variant, right: Variant) -> bool:
	# 比較結果をbool型の変数で受け、Variant同士の比較が条件式へ直接入らないようにします。
	var same: bool = left == right
	return same


# {
#   責務: [_is_number: 値が整数か実数かを判定します]
#   処理: [1: 型が整数か実数かを返します]
#   引数: [value: 判定する値]
#   戻り値: [bool: 数ならtrue]
# }
func _is_number(value: Variant) -> bool:
	# 数の比較だけに使う小さな判定です。
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT


# {
#   責務: [_expect: 条件を一件記録し、満たされなければ失敗として出力します]
#   処理: [1: 検査数を増やします; 2: 満たされなければ失敗数を増やし、詳細を出します]
#   引数: [condition: 満たすべき条件; detail: 失敗時に出す説明]
#   戻り値: [void: 検査の結果を内部の計数へ記録します]
# }
func _expect(condition: bool, detail: String) -> void:
	# 失敗の詳細を残し、後続の検査は継続して全体の失敗数を正しく出します。
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("Team file assertion: " + detail)


# {
#   責務: [_finish: 検査の件数を出力し、失敗の有無で終了コードを設定します]
#   処理: [1: 件数の行を出力します; 2: 失敗が無ければ0で終了します]
#   引数: []
#   戻り値: [void: 終了コードを設定して終了します]
# }
func _finish() -> void:
	# 出力の行は runner が照合する固定の見出しです。
	print("KADOCALCIO_TEAM_FILE_SKIPPED: %d" % _skipped)
	print("KADOCALCIO_TEAM_FILE_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
