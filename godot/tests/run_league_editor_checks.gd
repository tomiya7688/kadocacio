# {
#   責務: [run_league_editor_checks: リーグの編集操作とテンプレートの読み書きを、Python参照の操作列と照合します]
#   フィールド: [_assertions: 検査の数; _failures: 失敗の数; _oracle: Python参照の期待値; _work: 一時フォルダ]
# }
extends SceneTree

# 期待値のJSONは型を持たないため、この試験では未型付け引数の警告を抑止します。
@warning_ignore_start("unsafe_call_argument")

const FIXED_ID: String = "0123456789abcdef0123456789abcdef"
const KNOWN_MESSAGES: Array = [
	"テンプレートIDが不正です",
	"テンプレートJSONの一番外側はオブジェクトにしてください",
	"テンプレート名が空です",
	"同じ名前のテンプレートが既にあります",
	"標準テンプレートは削除できません",
	"テンプレートが見つかりません",
]

var _assertions: int = 0
var _failures: int = 0
var _oracle: Dictionary = {}
var _work: String = ""


# {
#   責務: [_initialize: 期待値を読み、テンプレートと編集の全場面を照合して終了コードを返します]
#   処理: [1: 引数の期待値を読みます; 2: 作業フォルダを作り直します; 3: テンプレートの操作、編集の場面の順に照合します]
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
	_work = args[1].replace("\\", "/").get_base_dir() + "/godot_editor_work"
	_remove_tree(_work)
	DirAccess.make_dir_recursive_absolute(_work)
	_check_template_ops()
	_check_rename_guard()
	_check_upper_save_failure()
	for scenario: Variant in _oracle["scenarios"]:
		_check_scenario(scenario as Dictionary)
	print("KADOCALCIO_LEAGUE_EDITOR_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_template_ops: テンプレートの読み書きの操作ごとに、結果と書かれたファイルを照合します]
#   処理: [1: 初期ファイルを書きます; 2: 操作を1つずつ実行します; 3: 結果とファイルの中身を比べます]
#   引数: []
#   戻り値: [void: 検査の結果を記録します]
# }
func _check_template_ops() -> void:
	var folder: String = _work + "/templates_case"
	_reset(folder)
	var ops: Dictionary = _oracle["template_ops"]
	_write_files(folder, ops["initial_files"] as Dictionary)
	var default_path: String = folder + "/leagues.json"
	var template_dir: String = folder + "/templates"
	var steps: Array = ops["steps"]
	var records: Array = ops["records"]
	for index: int in steps.size():
		var step: Dictionary = steps[index]
		var record: Dictionary = records[index]
		var actual: Variant = _template_step(step, default_path, template_dir)
		_expect(_same(actual, record["result"]), "テンプレート %d %s: 結果 実%s 参照%s" % [index, step["op"], JSON.stringify(actual).left(300), JSON.stringify(record["result"]).left(300)])
		_expect_files(_snapshot(folder), record["files"] as Dictionary, "テンプレート %d %s: 書かれたファイル" % [index, step["op"]])


# {
#   責務: [_check_rename_guard: 一覧が配列でない標準テンプレートの改名を拒否してファイルを変えないこと、一覧のキーが無い時は改名して空の配列で保存することを確かめます]
#   処理: [1: 一覧がオブジェクトのleagues.jsonで改名し、失敗とバイト列の不変を確かめます; 2: 一覧のキーが無いleagues.jsonで改名し、名前と空の一覧を確かめます]
#   引数: []
#   戻り値: [void: 検査の結果を記録します]
# }
func _check_rename_guard() -> void:
	var folder: String = _work + "/rename_guard"
	_reset(folder)
	var default_path: String = folder + "/leagues.json"
	var template_dir: String = folder + "/templates"
	_write_files(folder, {"leagues.json": "{\"テンプレート名\": \"旧\", \"リーグ一覧\": {\"x\": 1}, \"トーナメント一覧\": []}"})
	var before: PackedByteArray = FileAccess.get_file_as_bytes(default_path)
	var error: String = LeagueTemplateFiles.rename_template("default", "新名", default_path, template_dir)
	_expect(not error.is_empty(), "非配列の一覧: 改名を拒否する")
	_expect(FileAccess.get_file_as_bytes(default_path) == before, "非配列の一覧: ファイルのバイト列が変わらない")
	_write_files(folder, {"leagues.json": "{\"テンプレート名\": \"旧\", \"トーナメント一覧\": []}"})
	error = LeagueTemplateFiles.rename_template("default", "新名", default_path, template_dir)
	var saved: Variant = JSON.parse_string(_read_text(default_path))
	_expect(error.is_empty() and saved is Dictionary and saved["テンプレート名"] == "新名" and saved["リーグ一覧"] is Array and (saved["リーグ一覧"] as Array).is_empty(), "キーが無い一覧: 改名でき、一覧は空の配列で保存される")


# {
#   責務: [_check_upper_save_failure: 上位リーグの保存が失敗した時に、その理由を返し次の候補で状態を上書きしないことを確かめます]
#   処理: [1: 保存先をフォルダにして保存を必ず失敗させます; 2: 循環しない最初の候補で循環の戻り値を取ります; 3: 理由が返り、状態が最初の候補のままであることを確かめます]
#   引数: []
#   戻り値: [void: 検査の結果を記録します]
# }
func _check_upper_save_failure() -> void:
	var folder: String = _work + "/upper_save_failure"
	_reset(folder)
	var default_path: String = folder + "/leagues.json"
	var template_dir: String = folder + "/templates"
	# 標準の保存先をフォルダにして、テンプレートの書込みだけを失敗させます。
	DirAccess.make_dir_recursive_absolute(default_path)
	var template: Dictionary = {"テンプレート名": "標準", "リーグ一覧": LeagueTemplateFiles.default_leagues(), "トーナメント一覧": []}
	var store: LeagueSaveStore = LeagueSaveStore.new(folder + "/saves", template, [])
	var created: Dictionary = store.create_new_save("テスト枠")
	_expect(created["ok"], "保存失敗: 初期の枠を作れる")
	if not created["ok"]:
		return
	var state: LeagueSeasonState = created["state"]
	var editing: LeagueEditing = LeagueEditing.new(state, default_path, template_dir, null)
	# Eリーグの現在の上位はDリーグです。候補の先頭は空（上位無し）で、保存が失敗します。
	var result: String = editing.cycle_upper_league("Eリーグ", 1)
	_expect(not result.is_empty(), "保存失敗: 循環は失敗を返す")
	_expect(result != "有効な上位リーグを設定できません", "保存失敗: 保存の理由をそのまま返し、汎用の文言にしない（実%s）" % result)
	_expect(editing.upper_league("Eリーグ").is_empty(), "保存失敗: 次の候補で上書きされず、最初の候補のまま（実%s）" % editing.upper_league("Eリーグ"))


# {
#   責務: [_template_step: テンプレートの操作1件をLeagueTemplateFilesで実行し、Python参照と比べる形にそろえて返します]
#   処理: [1: 操作名で関数を選びます; 2: 失敗は既知の文言に分類します; 3: 成功は参照と同じ形の辞書や配列にします]
#   引数: [step: 操作名と引数; default_path: 標準の保存先; template_dir: 個別のフォルダ]
#   戻り値: [Variant: 結果]
# }
func _template_step(step: Dictionary, default_path: String, template_dir: String) -> Variant:
	var args: Dictionary = step.get("args", {})
	match step["op"]:
		"entries":
			var entries: Array = []
			for entry: Dictionary in LeagueTemplateFiles.list_templates(default_path, template_dir):
				entries.append([entry["id"], entry["name"], entry["is_default"]])
			return entries
		"load":
			var loaded: Dictionary = LeagueTemplateFiles.load_template(str(args["id"]), default_path, template_dir)
			if loaded["ok"]:
				return {"ok": true, "template": loaded["template"]}
			return {"ok": false, "error": _classify(str(loaded["error"]))}
		"load_competition":
			return LeagueTemplateFiles.load_competition(str(args["id"]), default_path, template_dir)
		"create":
			var created: Dictionary = LeagueTemplateFiles.create_template(
				str(args["name"]), args["source"] as Dictionary, default_path, template_dir, Callable(self, "_fixed_id"),
			)
			if created["ok"]:
				return {"ok": true, "id": created["id"]}
			return {"ok": false, "error": _classify(str(created["error"]))}
		"rename":
			return _classify_or_empty(LeagueTemplateFiles.rename_template(str(args["id"]), str(args["name"]), default_path, template_dir))
		"delete":
			return _classify_or_empty(LeagueTemplateFiles.delete_template(str(args["id"]), template_dir))
	return "未知の操作"


# {
#   責務: [_check_scenario: 編集の場面1つを、操作ごとに結果・状態・保存回数・書かれたファイルで照合します]
#   処理: [1: 初期テンプレートとチームで状態を作ります; 2: 操作を1つずつ実行します; 3: 4つの値を比べます]
#   引数: [scenario: 場面の期待値]
#   戻り値: [void: 検査の結果を記録します]
# }
func _check_scenario(scenario: Dictionary) -> void:
	var name: String = str(scenario["name"])
	var folder: String = _work + "/" + name
	_reset(folder)
	_write_files(folder, scenario["initial_files"] as Dictionary)
	var default_path: String = folder + "/leagues.json"
	var template_dir: String = folder + "/templates"
	var store: LeagueSaveStore = LeagueSaveStore.new(folder + "/saves", scenario["default_template"] as Dictionary, _choices(scenario["teams"]))
	var template: Dictionary = {}
	if str(scenario["template_id"]) != "default":
		template = LeagueTemplateFiles.load_template(str(scenario["template_id"]), default_path, template_dir)["template"]
	var created: Dictionary = store.create_new_save("テスト枠", template)
	_expect(created["ok"], "%s: 初期の枠を作れる" % name)
	if not created["ok"]:
		return
	var state: LeagueSeasonState = created["state"]
	var saves: LeagueSaveStore = store if scenario["save_path"] else null
	var editing: LeagueEditing = LeagueEditing.new(state, default_path, template_dir, saves)
	var steps: Array = scenario["steps"]
	var records: Array = scenario["records"]
	for index: int in steps.size():
		var step: Dictionary = steps[index]
		var record: Dictionary = records[index]
		var before: int = state.save_requests
		var result: Variant = _editor_step(editing, state, step)
		var saved: int = state.save_requests - before
		var label: String = "%s %d %s" % [name, index, step["op"]]
		_expect(_same(result, record["result"]), "%s: 結果" % label)
		_expect_dict(_state_payload(state), record["state"] as Dictionary, "%s: 状態" % label)
		_expect(saved == int(record["save_calls"]), "%s: 保存の回数" % label)
		_expect_files(_snapshot(folder), record["files"] as Dictionary, "%s: 書かれたファイル" % label)


# {
#   責務: [_editor_step: 編集操作1件をLeagueEditingで実行して戻り値を返します]
#   処理: [1: 操作名で呼び分けます; 2: 試合は並びの番号から試合IDを引きます; 3: テスト用の印付けは状態に直接書きます]
#   引数: [editing: 編集クラス; state: 状態; step: 操作名と引数]
#   戻り値: [Variant: 文字列（失敗の説明）または判定の値]
# }
func _editor_step(editing: LeagueEditing, state: LeagueSeasonState, step: Dictionary) -> Variant:
	var args: Dictionary = step.get("args", {})
	match step["op"]:
		"add_league":
			return editing.add_league(str(args["name"]))
		"add_tournament":
			return editing.add_tournament(str(args["name"]))
		"delete_tournament":
			return editing.delete_tournament(str(args["name"]))
		"rename_tournament":
			return editing.rename_tournament(str(args["old"]), str(args["new"]))
		"configure_tournament":
			return editing.configure_tournament(str(args["name"]), args.get("source_league"), args.get("source_leagues"),
				args.get("participation"), args.get("rank_limit"), args.get("preferred_day"))
		"toggle_tournament_source":
			return editing.toggle_tournament_source(str(args["tournament"]), str(args["league"]))
		"assign_team":
			return editing.assign_team_to_league(str(args["team"]), str(args["league"]))
		"set_priority":
			return editing.set_priority_league(str(args["team"]), str(args["league"]))
		"rename_league":
			return editing.rename_league(str(args["old"]), str(args["new"]))
		"delete_league":
			return editing.delete_league(str(args["name"]))
		"set_upper":
			return editing.set_upper_league(str(args["league"]), str(args["upper"]))
		"cycle_upper":
			return editing.cycle_upper_league(str(args["league"]), int(args["amount"]))
		"set_fixture_day":
			var index: int = int(args["index"])
			var fixture_id: String = str(state.fixtures[index]["id"]) if index < state.fixtures.size() else "missing"
			return editing.set_fixture_day(fixture_id, int(args["day"]))
		"mark_played":
			state.fixtures[int(args["index"])]["played"] = true
			return ""
		"season_has_started":
			return editing.season_has_started()
	return "未知の操作"


# {
#   責務: [_state_payload: 状態をPython参照の_state_payloadと同じ内容のセーブ辞書にします]
#   処理: [1: スナップショットを取り直します; 2: 保存時刻を除いて書き出し形にします]
#   引数: [state: 状態]
#   戻り値: [Dictionary: 比較用の辞書]
# }
func _state_payload(state: LeagueSeasonState) -> Dictionary:
	LeagueTeamRefresh.update_snapshots(state)
	var payload: Dictionary = LeagueSaveCodec.encode(state, "")
	payload.erase("saved_at")
	return payload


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
#   責務: [_snapshot: テンプレートの中身を、Python参照と同じ相対パスと文字列で集めます]
#   処理: [1: leagues.jsonを読みます; 2: templates直下の*.jsonを読みます; 3: セーブは対象外にします]
#   引数: [folder: 一時フォルダ]
#   戻り値: [Dictionary: 相対パスと中身]
# }
func _snapshot(folder: String) -> Dictionary:
	var files: Dictionary = {}
	if FileAccess.file_exists(folder + "/leagues.json"):
		files["leagues.json"] = _read_text(folder + "/leagues.json")
	var directory: DirAccess = DirAccess.open(folder + "/templates")
	if directory != null:
		var names: Array = []
		for name: String in directory.get_files():
			if name.ends_with(".json"):
				names.append(name)
		names.sort()
		for name: Variant in names:
			files["templates/" + str(name)] = _read_text(folder + "/templates/" + str(name))
	return files


# {
#   責務: [_classify: 失敗の文言を、Python参照の分類と同じ形にします]
#   処理: [1: 既知の文言ならそのまま返します; 2: それ以外はOTHERにします]
#   引数: [message: 失敗の文言]
#   戻り値: [String: 分類した文言]
# }
func _classify(message: String) -> String:
	return message if KNOWN_MESSAGES.has(message) else "OTHER"


# {
#   責務: [_classify_or_empty: 空の成功を保ち、失敗だけを分類します]
#   処理: [1: 空なら空を返します; 2: それ以外は分類します]
#   引数: [message: 操作の戻り値]
#   戻り値: [String: 分類後の文言または空]
# }
func _classify_or_empty(message: String) -> String:
	return "" if message.is_empty() else _classify(message)


# {
#   責務: [_fixed_id: テンプレートの作成で使うIDを、Python参照と同じ固定値にします]
#   処理: [1: 固定のIDを返します]
#   引数: []
#   戻り値: [String: 32字の16進ID]
# }
func _fixed_id() -> String:
	return FIXED_ID


# {
#   責務: [_expect_files: 書かれたファイルの一致を検査し、違う時は違う鍵と先頭の差分を説明に加えます]
#   処理: [1: 鍵の一覧を比べます; 2: 同じ鍵の中身を比べ、最初の差分の位置を求めます]
#   引数: [actual: Godotの中身; expected: Python参照の中身; message: 説明]
#   戻り値: [void: 結果を記録します]
# }
func _expect_files(actual: Dictionary, expected: Dictionary, message: String) -> void:
	var detail: String = ""
	for key: Variant in expected.keys():
		if not actual.has(key):
			detail += " 欠: %s" % str(key)
		elif _plain(actual[key]) != _plain(expected[key]):
			var left: String = str(actual[key])
			var right: String = str(expected[key])
			var index: int = 0
			while index < mini(left.length(), right.length()) and left[index] == right[index]:
				index += 1
			detail += " 差: %s 位置%d 実%s 参照%s" % [str(key), index, left.substr(maxi(0, index - 8), 24), right.substr(maxi(0, index - 8), 24)]
	for key: Variant in actual.keys():
		if not expected.has(key):
			detail += " 余: %s" % str(key)
	_expect(detail.is_empty(), message + detail)

# {
#   責務: [_expect_dict: 状態などの辞書の一致を検査し、違う鍵を説明に加えます]
#   処理: [1: 全体が同じなら成功にします; 2: 違う鍵の値をJSON文字列の先頭で並べます]
#   引数: [actual: Godotの値; expected: Python参照の値; message: 説明]
#   戻り値: [void: 結果を記録します]
# }
func _expect_dict(actual: Dictionary, expected: Dictionary, message: String) -> void:
	var left: Dictionary = _plain(actual)
	var right: Dictionary = _plain(expected)
	if left == right:
		_expect(true, message)
		return
	var detail: String = ""
	for key: Variant in right.keys():
		if not left.has(key) or left[key] != right[key]:
			detail += " [%s] %s" % [str(key), _describe_difference(left.get(key), right[key])]
	for key: Variant in left.keys():
		if not right.has(key):
			detail += " 余[%s]" % str(key)
	_expect(false, message + detail)

# {
#   責務: [_describe_difference: 違う値の説明を作ります。配列は件数と最初に違う要素を示します]
#   処理: [1: 両方が配列なら件数と最初の違う要素を示します; 2: それ以外はJSONの先頭を並べます]
#   引数: [actual: Godotの値; expected: Python参照の値]
#   戻り値: [String: 説明]
# }
func _describe_difference(actual: Variant, expected: Variant) -> String:
	if actual is Array and expected is Array:
		var left: Array = _plain(actual)
		var right: Array = _plain(expected)
		for index: int in mini(left.size(), right.size()):
			if left[index] != right[index]:
				return "件数%d/%d 位置%d 実%s 参照%s" % [left.size(), right.size(), index, JSON.stringify(left[index]).left(200), JSON.stringify(right[index]).left(200)]
		return "件数%d/%d" % [left.size(), right.size()]
	return "実%s 参照%s" % [JSON.stringify(actual).left(160), JSON.stringify(expected).left(160)]

# {
#   責務: [_same: 期待値と実際の値が同じかを比べます]
#   処理: [1: 型の差を無視して==で比べます]
#   引数: [actual: 実際の値; expected: 期待値]
#   戻り値: [bool: 同じならtrue]
# }
func _same(actual: Variant, expected: Variant) -> bool:
	return _plain(actual) == _plain(expected)


# {
#   責務: [_plain: 型付き配列などを、JSONを通した同じ形の値にそろえます]
#   処理: [1: JSON文字列にして読み直し、型の付いた配列や辞書を素の形にします]
#   引数: [value: 比べる値]
#   戻り値: [Variant: 素の形の値]
# }
func _plain(value: Variant) -> Variant:
	return JSON.parse_string(JSON.stringify(value))


# {
#   責務: [_expect: 条件を1件の検査として数え、失敗なら説明を出します]
#   処理: [1: 検査の数を増やします; 2: 失敗なら失敗の数を増やして説明を出します]
#   引数: [condition: 満たすべき条件; message: 説明]
#   戻り値: [void: 結果を記録します]
# }
func _expect(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		if _failures <= 20:
			print("失敗: %s" % message)


# {
#   責務: [_reset: 作業フォルダを空にして作り直します]
#   処理: [1: 既存を消します; 2: 作ります]
#   引数: [folder: 作業フォルダ]
#   戻り値: [void: フォルダを作ります]
# }
func _reset(folder: String) -> void:
	_remove_tree(folder)
	DirAccess.make_dir_recursive_absolute(folder)


# {
#   責務: [_write_files: 初期ファイルを、文字列のバイト列のまま書きます]
#   処理: [1: 親フォルダを作ります; 2: UTF-8のバイト列を書きます]
#   引数: [folder: 作業フォルダ; files: 相対パスと中身]
#   戻り値: [void: ファイルを作ります]
# }
func _write_files(folder: String, files: Dictionary) -> void:
	for relative: Variant in files:
		var target: String = folder + "/" + str(relative)
		DirAccess.make_dir_recursive_absolute(target.get_base_dir())
		var file: FileAccess = FileAccess.open(target, FileAccess.WRITE)
		file.store_buffer(str(files[relative]).to_utf8_buffer())
		file.close()


# {
#   責務: [_read_text: ファイルの中身を改行を変えずにUTF-8の文字列として読みます]
#   処理: [1: バイト列を読みます; 2: UTF-8として文字列にします]
#   引数: [path: OS絶対パス]
#   戻り値: [String: 中身]
# }
func _read_text(path: String) -> String:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	var bytes: PackedByteArray = file.get_buffer(file.get_length())
	var text: String = bytes.get_string_from_utf8()
	# Godotの変換はBOMを落とすため、Python参照（utf-8で読んだ文字列）と同じくBOMを前に付けます。
	if bytes.size() >= 3 and bytes[0] == 0xEF and bytes[1] == 0xBB and bytes[2] == 0xBF:
		text = "\ufeff" + text
	return text


# {
#   責務: [_remove_tree: フォルダを中身ごと消します]
#   処理: [1: ファイルを消します; 2: 子フォルダを再帰で消します; 3: 自身を消します]
#   引数: [path: 消すフォルダ]
#   戻り値: [void: 消せるものを消します]
# }
func _remove_tree(path: String) -> void:
	var directory: DirAccess = DirAccess.open(path)
	if directory == null:
		return
	directory.include_hidden = true
	for name: String in directory.get_files():
		directory.remove(name)
	for name: String in directory.get_directories():
		_remove_tree(path + "/" + name)
	DirAccess.remove_absolute(path)
