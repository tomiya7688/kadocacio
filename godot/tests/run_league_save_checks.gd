# {
#   責務: [run_league_save_checks: リーグのセーブの移行・適用・一覧・保存・削除を、Python参照と守る条件について照合します]
#   フィールド: [_assertions: 検査の数; _failures: 失敗の数; _skipped: 環境の都合で飛ばした数; _oracle: Python参照の期待値; _work: 作業フォルダ; _outputs: Pythonが読み返す保存先]
# }
extends SceneTree

# 期待値のJSONは型を持たないため、この試験では未型付け引数の警告を抑止します。
@warning_ignore_start("unsafe_call_argument")

const STALE_KEY: String = "saved_at"

var _assertions: int = 0
var _failures: int = 0
var _skipped: int = 0
var _oracle: Dictionary = {}
var _work: String = ""
var _outputs: String = ""


# {
#   責務: [_initialize: 期待値を読み、全ての検査を実行して終了コードを返します]
#   処理: [1: 引数の期待値を読みます; 2: 作業フォルダを作り直します; 3: 各検査を実行して結果を出力します]
#   引数: []
#   戻り値: [void: 失敗があれば終了コード1]
# }
func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var read: Dictionary = StrictJsonReader.read_file(args[1]) if args.size() == 2 and args[0] == "--oracle" else {"data": null}
	if not read["data"] is Dictionary:
		push_error("--oracleにPython参照fixtureを指定してください")
		quit(1)
		return
	_oracle = read["data"]
	_work = args[1].replace("\\", "/").get_base_dir() + "/work"
	_outputs = args[1].replace("\\", "/").get_base_dir() + "/godot_saves"
	_remove_tree(_work)
	_remove_tree(_outputs)
	DirAccess.make_dir_recursive_absolute(_work)
	DirAccess.make_dir_recursive_absolute(_outputs)
	_test_format()
	_test_apply()
	_test_names_and_snapshots()
	_test_legacy()
	_test_season()
	_test_listing()
	_test_broken_saves()
	_test_backup()
	_test_delete_and_scope()
	_test_links()
	_test_new_and_write_failure()
	_test_large()
	_remove_tree(_work)
	print("KADOCALCIO_LEAGUE_SAVE_TESTS: %d assertions, %d failures, %d skipped" % [_assertions, _failures, _skipped])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_expect: 一つの条件を記録します]
#   処理: [1: 数を増やし、偽なら説明を出力します]
#   引数: [condition: 条件; message: 説明]
#   戻り値: [void: 失敗数を更新します]
# }
func _expect(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("FAIL: " + message)


# {
#   責務: [_same: 数値の整数と実数を同一視して、二つの値を比べます]
#   処理: [1: 辞書は鍵の集合と各値、配列は長さと各要素を比べます; 2: 数値は誤差を許して比べます; 3: それ以外は型と値を比べます]
#   引数: [actual: 実際の値; expected: 期待値]
#   戻り値: [bool: 同じならtrue]
# }
func _same(actual: Variant, expected: Variant) -> bool:
	if actual is Dictionary and expected is Dictionary:
		var left: Dictionary = actual
		var right: Dictionary = expected
		return left.size() == right.size() and right.keys().all(func(key: Variant) -> bool: return left.has(key) and _same(left[key], right[key]))
	if actual is Array and expected is Array:
		var first: Array = actual
		var second: Array = expected
		return first.size() == second.size() and range(first.size()).all(func(index: int) -> bool: return _same(first[index], second[index]))
	if (actual is int or actual is float) and (expected is int or expected is float):
		return is_equal_approx(float(actual), float(expected))
	return typeof(actual) == typeof(expected) and actual == expected


# {
#   責務: [_expect_payload: 保存辞書を日時を除いて期待値と比べ、違う項目を出力します]
#   処理: [1: saved_atを除きます; 2: 項目ごとに比べます]
#   引数: [actual: 保存辞書; expected: 期待値; label: 検査の名前]
#   戻り値: [void: 結果を記録します]
# }
func _expect_payload(actual: Dictionary, expected: Dictionary, label: String) -> void:
	var left: Dictionary = actual.duplicate()
	left.erase(STALE_KEY)
	var keys: Dictionary = {}
	for key: String in left.keys() + expected.keys():
		keys[key] = true
	for key: String in keys:
		_expect(left.has(key) and expected.has(key) and _same(left[key], expected[key]), "%s: %s matches Python" % [label, key])


# {
#   責務: [_choices: 期待値の合成チームから、本番のチーム一覧と同じ項目の選択肢を作ります]
#   処理: [1: 各payloadを変換します; 2: 種類と略称を付けます]
#   引数: [teams: payloadとsourceの配列]
#   戻り値: [Array: 選択肢]
# }
func _choices(teams: Array) -> Array:
	var result: Array = []
	for team: Dictionary in teams:
		var choice: Dictionary = TeamPayloadDecoder.decode(team["payload"], team["source"]).to_choice()
		choice["kind"] = "JSON"
		if str(choice["short"]).is_empty():
			choice["short"] = str(choice["name"]).left(3)
		result.append(choice)
	return result


# {
#   責務: [_write: 作業フォルダへ文字列を書きます]
#   処理: [1: 親を作ります; 2: 書き込みます]
#   引数: [path: 絶対パス; text: 内容]
#   戻り値: [void: ファイルを作ります]
# }
func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


# {
#   責務: [_payload: 保存されたJSONを読みます]
#   処理: [1: 厳密に解析します]
#   引数: [path: 絶対パス]
#   戻り値: [Dictionary: 内容（読めなければ空）]
# }
func _payload(path: String) -> Dictionary:
	var data: Variant = StrictJsonReader.read_file(path)["data"]
	return data if data is Dictionary else {}


# {
#   責務: [_store: 検査用のセーブ置き場を作ります]
#   処理: [1: 作業フォルダの下の置き場を指定します]
#   引数: [name: 置き場の名前; teams: 合成チーム; template: テンプレート; rename: 改名の実装; copy: 複製の実装]
#   戻り値: [LeagueSaveStore: 置き場]
# }
func _store(name: String, teams: Array = [], template: Dictionary = {}, rename: Callable = Callable(), copy: Callable = Callable()) -> LeagueSaveStore:
	var used: Dictionary = template if not template.is_empty() else _oracle["default_template"] as Dictionary
	return LeagueSaveStore.new(_work + "/" + name, used, _choices(teams), rename, copy)


# {
#   責務: [_test_format: 形式の判定と移行を参照と比べ、入力が変わらないことを確かめます]
#   処理: [1: 各入力を移行します; 2: 成否・版・内容・失敗文を比べます]
#   引数: []
#   戻り値: [void: 結果を記録します]
# }
func _test_format() -> void:
	for case: Dictionary in _oracle["format_cases"]:
		var input: Variant = case["input"]
		var before: String = var_to_str(input)
		var result: Dictionary = LeagueSaveFormat.migrate(input)
		var label: String = "format " + JSON.stringify(input)
		# JSON上の1.0と1は区別できないため、整数値の実数は整数として受け付けます。
		_expect(result["ok"] == case["ok"], label + " acceptance")
		_expect(var_to_str(input) == before, label + " leaves input")
		if result["ok"] and case["ok"]:
			_expect(int(result["source_version"]) == int(case["version"]), label + " version")
			_expect(_same(result["payload"], case["payload"]), label + " payload")
		elif not result["ok"] and not case["ok"]:
			_expect(str(result["error"]).get_slice(":", 0) == str(case["error"]).get_slice(":", 0), label + " error: " + str(result["error"]))


# {
#   責務: [_test_apply: 型の選別・丸め・既定値を参照の状態適用と比べます]
#   処理: [1: 各入力を変換します; 2: 成否と、成功時の書き出し内容を比べます]
#   引数: []
#   戻り値: [void: 結果を記録します]
# }
func _test_apply() -> void:
	for case: Dictionary in _oracle["apply_cases"]:
		var label: String = "apply " + JSON.stringify(case["input"])
		var migrated: Dictionary = LeagueSaveFormat.migrate(case["input"])
		var result: Dictionary = {"ok": false}
		if migrated["ok"]:
			result = LeagueSaveCodec.decode(migrated["payload"], _oracle["default_template"], "元の名前")
		_expect(result["ok"] == case["ok"], label + " acceptance " + str(result.get("error", "")))
		if result["ok"] and case["ok"]:
			_expect_payload(LeagueSaveCodec.encode(result["state"], "x"), case["expected"], label)
	# 進行処理が落ちる形は、参照と違い読込前に拒否します。
	for broken: Dictionary in [{"league_participations": {"a": "x"}}, {"team_signature": {"a": 1}},
			{"season_standings_snapshot": {"a": [1]}}, {"season_standings_snapshot": {"a": 1}}, {"tournament_progress": {"a": 1}},
			{"competition_template": {"リーグ一覧": [1]}}, {"competition_template": {"リーグ一覧": [{"所属チーム": 1}]}},
			{"competition_template": {"リーグ一覧": [{}], "トーナメント一覧": [1]}}]:
		_expect(not LeagueSaveCodec.decode(broken, _oracle["default_template"], "")["ok"], "shape rejected " + JSON.stringify(broken))


# {
#   責務: [_test_names_and_snapshots: 枠名の整形とスナップショットの作成・復元を参照と比べます]
#   処理: [1: 名前を比べます; 2: 合成チームのスナップショットを比べます; 3: 復元の可否を比べます]
#   引数: []
#   戻り値: [void: 結果を記録します]
# }
func _test_names_and_snapshots() -> void:
	for case: Dictionary in _oracle["name_cases"]:
		_expect(LeagueSaveFiles.safe_stem(case["name"]) == case["stem"], "stem of " + JSON.stringify(case["name"]))
	var choices: Array = _choices(_oracle["season"]["teams"])
	for index: int in choices.size():
		var snapshot: Dictionary = LeagueTeamSnapshot.from_choice(choices[index])
		_expect(_same(snapshot, _oracle["snapshots"][index]), "snapshot %d matches Python" % index)
		var restored: Dictionary = LeagueTeamSnapshot.to_choice(snapshot)
		_expect(restored.get("id") == choices[index]["id"] and restored.get("kind") == "LEAGUE_SAVE", "snapshot %d restores" % index)
	for case: Dictionary in _oracle["snapshot_cases"]:
		_expect(not LeagueTeamSnapshot.to_choice(case["snapshot"]).is_empty() == case["godot_ok"], "restore " + JSON.stringify(case["snapshot"]).left(80))


# {
#   責務: [_test_legacy: 旧セーブの複製を読み、バックアップと保存結果を参照と比べます]
#   処理: [1: 旧セーブを置き場へ写します; 2: 起動時の読込を行います; 3: 結果とバックアップを確かめます]
#   引数: []
#   戻り値: [void: 結果を記録します]
# }
func _test_legacy() -> void:
	var scenario: Dictionary = _oracle["legacy"]
	var source: String = ProjectSettings.globalize_path("res://").path_join("../league_state.json").simplify_path()
	var original: PackedByteArray = FileAccess.get_file_as_bytes(source)
	var store: LeagueSaveStore = _store("legacy", scenario["teams"], scenario["template"])
	_expect(store.adopt_legacy_state(source).is_empty(), "legacy state is adopted")
	var loaded: Dictionary = store.load_default()
	_expect(loaded["ok"] as bool, "legacy save loads " + str(loaded["errors"]))
	var target: String = store.save_dir + "/自動セーブ.json"
	_expect_payload(_payload(target), scenario["expected"], "legacy")
	_expect(scenario["backups"] == ["自動セーブ.json.v0.bak"], "backup name equals Python")
	_expect(FileAccess.get_file_as_bytes(target + ".v0.bak") == original, "backup keeps the original bytes")
	_expect(FileAccess.get_file_as_bytes(source) == original, "the repository legacy save is untouched")
	DirAccess.copy_absolute(target, _outputs + "/legacy.json")
	# 既に自動セーブがある時は、旧セーブで上書きしません。
	var current: PackedByteArray = FileAccess.get_file_as_bytes(target)
	_expect(store.adopt_legacy_state(source).is_empty() and FileAccess.get_file_as_bytes(target) == current, "adopt never overwrites")
	_expect(store.adopt_legacy_state(_work + "/none.json").is_empty(), "missing legacy state is ignored")


# {
#   責務: [_test_season: 新規作成と、旧ID・保存能力・未知項目を持つセーブの読込を確かめます]
#   処理: [1: 新規枠を参照と比べます; 2: 合成セーブを読み、参照と未知項目を比べます; 3: 外部の能力を変えても保存能力が変わらないことを確かめます]
#   引数: []
#   戻り値: [void: 結果を記録します]
# }
func _test_season() -> void:
	var season: Dictionary = _oracle["season"]
	var store: LeagueSaveStore = _store("season", season["teams"], season["template"])
	var created: Dictionary = store.create_new_save("　テスト枠　")
	_expect(created["ok"] as bool and str(created["path"]).get_file() == season["created_name"], "new save is created")
	_expect_payload(_payload(created["path"]), season["new_expected"], "new")
	DirAccess.copy_absolute(created["path"], _outputs + "/new.json")
	# Pythonの保存が書いたバイト列そのものを読み、参照と同じ内容で開けることを確かめます。
	var reader: LeagueSaveStore = _store("python_text", season["teams"], season["template"])
	_write(reader.save_dir + "/python.json", season["new_text"] as String)
	var read_back: Dictionary = reader.load_save("python.json")
	_expect(read_back["ok"] as bool, "a save written by Python loads " + str(read_back["errors"]))
	_expect_payload(_payload(reader.save_dir + "/python.json"), season["new_expected"] as Dictionary, "python")
	var loader: LeagueSaveStore = _store("stale", season["teams"], season["template"])
	for index: int in loader._base_choices.size():
		if loader._base_choices[index]["id"] == "team:moved":
			(loader._base_choices[index]["legacy_ids"] as Array).append(season["stale_id"])
	var target: String = loader.save_dir + "/自動セーブ.json"
	_write(target, JSON.stringify(season["source"]))
	var loaded: Dictionary = loader.load_default()
	_expect(loaded["ok"] as bool, "stale save loads " + str(loaded["errors"]))
	var expected: Dictionary = (season["loaded_expected"] as Dictionary).duplicate()
	expected.merge(season["extra_keys"])
	_expect_payload(_payload(target), expected, "loaded")
	_expect(not FileAccess.file_exists(target + ".v0.bak"), "current format is not backed up")
	DirAccess.copy_absolute(target, _outputs + "/loaded.json")
	# 外部teamsの能力と名前を変えても、保存済みのスナップショットは変わりません。
	var saved: Variant = _payload(target)["チームスナップショット"]
	var changed: Array = (season["teams"] as Array).duplicate(true)
	for team: Dictionary in changed:
		team["payload"]["チーム情報"]["チーム名"] = "変更後"
		team["payload"]["選手一覧"][0]["シュート力"] = 1
	var later: LeagueSaveStore = _store("stale", changed, season["template"])
	_expect(later.load_save("自動セーブ.json")["ok"] as bool, "reload with changed teams")
	_expect(_same(_payload(target)["チームスナップショット"], saved), "snapshots ignore later team changes")
	_expect(_same(_payload(target)["未知の項目"], season["extra_keys"]["未知の項目"]), "unknown keys survive a second save")
	# スナップショット内の知らない項目も、作り直さずに書き戻します（参照は捨てます）。
	var edited: Dictionary = _payload(target)
	edited["チームスナップショット"]["team:moved"]["データ"]["チーム情報"]["独自"] = "残ります"
	_write(target, JSON.stringify(edited))
	_expect(later.load_save("自動セーブ.json")["ok"] as bool, "reload with an unknown snapshot field")
	var info: Dictionary = _payload(target)["チームスナップショット"]["team:moved"]["データ"]["チーム情報"]
	_expect(info.get("独自") == "残ります", "snapshot unknown field survives")


# {
#   責務: [_test_listing: 壊れた枠を含む一覧を参照と比べます]
#   処理: [1: ファイルを書きます; 2: 一覧の各項目を比べます]
#   引数: []
#   戻り値: [void: 結果を記録します]
# }
func _test_listing() -> void:
	var listing: Dictionary = _oracle["listing"]
	var store: LeagueSaveStore = _store("listing", _oracle["season"]["teams"], _oracle["season"]["template"])
	_expect(store.list_saves().is_empty(), "missing folder lists nothing")
	for name: String in listing["files"]:
		_write(store.save_dir + "/" + name, listing["files"][name])
	var saves: Array = store.list_saves()
	_expect(saves.size() == (listing["expected"] as Dictionary).size(), "every slot is listed")
	for item: Dictionary in saves:
		var expected: Dictionary = listing["expected"][item["file_name"]]
		for key: String in ["name", "year", "day", "template_name", "loadable"]:
			_expect(_same(item[key], expected[key]), "list %s %s" % [item["file_name"], key])
		var errors: Array = item["errors"]
		var wanted: Array = expected["errors"]
		# 解析器の文面は言語ごとに違うため、解析失敗は種類だけを比べます。
		_expect(errors.size() == wanted.size() and range(errors.size()).all(func(index: int) -> bool:
			return errors[index] == wanted[index] or (str(wanted[index]).begins_with("JSONを読み込めません") and str(errors[index]).begins_with("JSONを読み込めません"))), "list %s errors %s" % [item["file_name"], str(errors)])


# {
#   責務: [_test_broken_saves: 読めない・不正・未来版のセーブを上書きしないことを確かめます]
#   処理: [1: 壊れた内容ごとに読みます; 2: 保存先が変わらず失敗の枠だけが記録されることを確かめます; 3: 保存しても元のバイト列が残ることを確かめます]
#   引数: []
#   戻り値: [void: 結果を記録します]
# }
func _test_broken_saves() -> void:
	var cases: Dictionary = {"syntax": "{broken", "future": '{"format_version": 2}', "array": "[]", "nan": '{"year": NaN}',
		"year": '{"year": "abc"}', "shape": '{"league_participations": {"a": 1}}'}
	var store: LeagueSaveStore = _store("broken")
	_expect(store.create_new_save("良い枠")["ok"] as bool, "a good slot")
	var active: String = store.save_path
	for label: String in cases:
		var target: String = store.save_dir + "/" + label + ".json"
		_write(target, cases[label])
		var result: Dictionary = store.load_save(label + ".json")
		_expect(not result["ok"] and not (result["errors"] as Array).is_empty(), label + " is diagnosed")
		_expect(store.save_path == active and store.failed_save_path == target, label + " only records the failed slot")
		_expect(store.save(LeagueSeasonState.new()), label + " later save goes to the previous slot")
		_expect(FileAccess.get_file_as_string(target) == cases[label], label + " bytes are unchanged")
	var invalid: String = store.save_dir + "/utf8.json"
	for bytes: PackedByteArray in [PackedByteArray([123, 34, 97, 34, 58, 34, 0xff, 34, 125]), PackedByteArray([123, 125, 0, 120]),
			PackedByteArray([34, 0xed, 0xa0, 0x80, 34]), PackedByteArray([34, 0xe3, 34])]:
		var file: FileAccess = FileAccess.open(invalid, FileAccess.WRITE)
		file.store_buffer(bytes)
		file.close()
		_expect(not store.load_save("utf8.json")["ok"], "invalid bytes are rejected")
		_expect(FileAccess.get_file_as_bytes(invalid) == bytes, "invalid bytes are unchanged")
	# 使用中の枠が外部で壊れた場合も、同じ枠へは書きません。
	_write(active, "{damaged")
	_expect(not store.load_save(active.get_file())["ok"] and store.save_path == active, "damaged active slot keeps the path")
	_expect(not store.save(LeagueSeasonState.new()) and not store.last_save_error.is_empty(), "damaged active slot is not written")
	_expect(FileAccess.get_file_as_string(active) == "{damaged", "damaged active slot bytes are unchanged")
	_expect(not store.load_save("無い.json")["ok"], "missing slot is diagnosed")
	# 起動時の自動セーブが壊れている場合は、何も書きません。
	var fresh: LeagueSaveStore = _store("broken_default")
	var automatic: String = fresh.save_dir + "/自動セーブ.json"
	_write(automatic, "{broken")
	var started: Dictionary = fresh.load_default()
	_expect(not started["ok"] and fresh.save_path.is_empty() and fresh.failed_save_path == automatic, "broken default is not selected")
	_expect(not fresh.save(started["state"]) and FileAccess.get_file_as_string(automatic) == "{broken", "broken default is preserved")
	var first: LeagueSaveStore = _store("first_run")
	_expect(first.load_default()["ok"] as bool and FileAccess.file_exists(first.save_dir + "/自動セーブ.json"), "first run creates the default slot")


# {
#   責務: [_test_backup: バックアップが上書きされず、失敗時は移行も保存もしないことを確かめます]
#   処理: [1: 既存のバックアップを残します; 2: 複製の失敗とフォルダの衝突で読込を止めます]
#   引数: []
#   戻り値: [void: 結果を記録します]
# }
func _test_backup() -> void:
	var legacy: String = '{"year": 3}'
	var store: LeagueSaveStore = _store("backup")
	var target: String = store.save_dir + "/a.json"
	_write(target, legacy)
	_write(target + ".v0.bak", "older")
	_expect(store.load_save("a.json")["ok"] as bool, "legacy slot with a backup loads")
	_expect(FileAccess.get_file_as_string(target + ".v0.bak") == "older", "existing backup is never overwritten")
	var failing: LeagueSaveStore = _store("backup_failure", [], {}, Callable(), func(_from: String, _to: String) -> int: return ERR_CANT_CREATE)
	var second: String = failing.save_dir + "/b.json"
	_write(second, legacy)
	var result: Dictionary = failing.load_save("b.json")
	_expect(not result["ok"] and failing.save_path.is_empty() and failing.failed_save_path == second, "backup failure stops the load")
	_expect(FileAccess.get_file_as_string(second) == legacy and not FileAccess.file_exists(second + ".v0.bak"), "nothing is migrated or written")
	var blocked: LeagueSaveStore = _store("backup_blocked")
	var third: String = blocked.save_dir + "/c.json"
	_write(third, legacy)
	DirAccess.make_dir_recursive_absolute(third + ".v0.bak")
	_expect(not blocked.load_save("c.json")["ok"] and FileAccess.get_file_as_string(third) == legacy, "a folder at the backup name stops the load")


# {
#   責務: [_test_delete_and_scope: 削除した枠が復活せず、範囲外の指定を拒否することを確かめます]
#   処理: [1: 使用中と別の枠を削除します; 2: 範囲外の名前の読込と削除を拒否します]
#   引数: []
#   戻り値: [void: 結果を記録します]
# }
func _test_delete_and_scope() -> void:
	var store: LeagueSaveStore = _store("scope")
	var first: Dictionary = store.create_new_save("一")
	var second: Dictionary = store.create_new_save("二")
	_expect(store.delete_save("一.json").is_empty() and store.save_path == second["path"], "deleting another slot keeps the active one")
	_expect(store.delete_save("二.json").is_empty() and store.save_path.is_empty(), "deleting the active slot clears the path")
	_expect(not store.save(second["state"]) and not FileAccess.file_exists(second["path"]) and not FileAccess.file_exists(first["path"]), "a deleted slot stays deleted")
	_expect(not store.delete_save("二.json").is_empty(), "deleting a missing slot reports an error")
	var outside: String = _work + "/outside.json"
	_write(outside, "{}")
	_write(store.save_dir + "/sub/inner.json", "{}")
	_write(store.save_dir + "/note.txt", "{}")
	for name: String in ["../outside.json", "..\\outside.json", outside, "sub/inner.json", "C:outside.json", "..", ".", "note.txt", ""]:
		_expect(not store.load_save(name)["ok"] and store.failed_save_path.is_empty(), "load rejects " + name)
		_expect(not store.delete_save(name).is_empty(), "delete rejects " + name)
	_expect(FileAccess.get_file_as_string(outside) == "{}" and FileAccess.file_exists(store.save_dir + "/sub/inner.json") and FileAccess.file_exists(store.save_dir + "/note.txt"), "rejected files are kept")


# {
#   責務: [_test_links: リンク経由の読込・削除・書込みを拒否することを確かめます]
#   処理: [1: 置き場の中にジャンクションまたはリンクを作ります; 2: 各操作を拒否し、外の内容が残ることを確かめます]
#   引数: []
#   戻り値: [void: 作れない環境はWindowsだけ飛ばします]
# }
func _test_links() -> void:
	var store: LeagueSaveStore = _store("links")
	var outside: String = _work + "/linked"
	_write(outside + "/keep.json", "{}")
	DirAccess.make_dir_recursive_absolute(store.save_dir)
	var links: Array = [["dir.json", outside, true], ["file.json", outside + "/keep.json", false]]
	for entry: Array in links:
		var link: String = store.save_dir + "/" + str(entry[0])
		var target: String = entry[1]
		var arguments: Array = ["/c", "mklink"] + (["/J"] if entry[2] else []) + [link.replace("/", "\\"), target.replace("/", "\\")]
		var code: int = OS.execute("cmd", arguments) if OS.get_name() == "Windows" else OS.execute("ln", ["-s", target, link])
		if code != 0:
			_expect(OS.get_name() == "Windows", "link fixture must be created on this platform")
			_skipped += 1
			continue
		_expect(not store.load_save(entry[0])["ok"], "load rejects the link " + str(entry[0]))
		_expect(not store.delete_save(entry[0]).is_empty(), "delete rejects the link " + str(entry[0]))
		store.save_path = link
		_expect(not store.save(LeagueSeasonState.new()), "save rejects the link " + str(entry[0]))
		_expect(store.list_saves().any(func(item: Dictionary) -> bool: return item["file_name"] == entry[0] and not item["loadable"]), "list marks the link " + str(entry[0]))
		_expect(str(store.create_new_save(str(entry[0]).get_basename())["path"]).ends_with("_2.json"), "new save avoids the link " + str(entry[0]))
		DirAccess.remove_absolute(link)
	_expect(FileAccess.get_file_as_string(outside + "/keep.json") == "{}", "the outside target is unchanged")


# {
#   責務: [_test_new_and_write_failure: 同名を上書きしないことと、書込み失敗で元が残ることを確かめます]
#   処理: [1: 同じ名前で3回作ります; 2: 改名を失敗させて保存します]
#   引数: []
#   戻り値: [void: 結果を記録します]
# }
func _test_new_and_write_failure() -> void:
	var store: LeagueSaveStore = _store("naming")
	_write(store.save_dir + "/枠.json", "mine")
	var second: String = store.create_new_save("枠")["path"]
	var third: String = store.create_new_save("枠")["path"]
	_expect(second.get_file() == "枠_2.json" and third.get_file() == "枠_3.json", "new saves are numbered")
	_expect(FileAccess.get_file_as_string(store.save_dir + "/枠.json") == "mine", "existing file is not overwritten")
	var failing: LeagueSaveStore = _store("write_failure", [], {}, func(_from: String, _to: String) -> Error: return ERR_CANT_CREATE)
	var target: String = failing.save_dir + "/d.json"
	_write(target, "original")
	failing.save_path = target
	_expect(not failing.save(LeagueSeasonState.new()) and not failing.last_save_error.is_empty(), "write failure is reported")
	_expect(FileAccess.get_file_as_string(target) == "original", "the original survives a write failure")


# {
#   責務: [_test_large: 999リーグと多年の履歴を持つセーブを往復できることと時間を確かめます]
#   処理: [1: 大きなセーブを作ります; 2: 読込・保存・再読込して内容と時間を確かめます]
#   引数: []
#   戻り値: [void: 結果を記録し、時間を出力します]
# }
func _test_large() -> void:
	var leagues: Array = []
	for index: int in 999:
		leagues.append({"リーグ名": "L%03d" % index, "開幕日": 14, "最終節日": 330, "所属チーム": []})
	var history: Array = []
	for year: int in range(1, 11):
		var results: Array = []
		for index: int in 200:
			results.append({"fixture_id": "year%d:R%d" % [year, index], "home_name": "ホーム", "away_name": "アウェー", "home_score": 1, "away_score": 0, "home_penalties": null})
		history.append({"year": year, "results": results})
	var template: Dictionary = {"リーグ一覧": leagues, "トーナメント一覧": []}
	var store: LeagueSaveStore = _store("large", [], template)
	var target: String = store.save_dir + "/large.json"
	_write(target, TeamFileStore.to_json_text({"format_version": 1, "competition_template": template, "history": history}))
	var started: int = Time.get_ticks_msec()
	var first: Dictionary = store.load_save("large.json")
	var saved: Dictionary = _payload(target)
	var second: Dictionary = store.load_save("large.json")
	var elapsed: int = Time.get_ticks_msec() - started
	print("large save: %d bytes, round trip %d ms" % [FileAccess.get_file_as_bytes(target).size(), elapsed])
	_expect(first["ok"] as bool and second["ok"] as bool, "large save loads twice")
	_expect((saved["history"] as Array).size() == 10 and _same(saved["history"], history), "history is complete")
	_expect((saved["competition_template"]["リーグ一覧"] as Array).size() == 999, "999 leagues are kept")
	_expect(elapsed < 60000, "large save round trip stays within 60 seconds")


# {
#   責務: [_remove_tree: 作業フォルダを中身ごと消します（リンク先は消しません）]
#   処理: [1: ファイルとリンクを消します; 2: 子フォルダを再帰して消します]
#   引数: [path: 絶対パス]
#   戻り値: [void: フォルダを削除します]
# }
func _remove_tree(path: String) -> void:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true
	for name: String in dir.get_files():
		dir.remove(name)
	for name: String in dir.get_directories():
		if dir.is_link(name):
			dir.remove(name)
		else:
			_remove_tree(path + "/" + name)
	DirAccess.remove_absolute(path)
