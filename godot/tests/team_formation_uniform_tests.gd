# {
#   責務: [team_formation_uniform_tests: 陣形の配置・ユニフォームの編集・単体の書出し読込を、Python参照のfixtureと照合します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _oracle: 読込済みのPython参照fixture; _root: 一時フォルダ（検査ごとに作り直します）]
# }
extends SceneTree

const RUN_ROOT: String = "user://formation_uniform_tests"

var _assertions: int = 0
var _failures: int = 0
var _oracle: Dictionary = {}


# {
#   責務: [_initialize: fixtureを読み、配置・ユニフォーム・単体の入出力の検査を順に実行します]
#   処理: [1: --oracleの指定を読み込みます; 2: 配置・ユニフォーム・入出力の各検査を実行します; 3: 結果を出力します]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	# 読込に失敗した場合は、後続の照合を行わず失敗として終えます。
	if not _load_oracle():
		_expect(false, "formation uniform oracle must load")
		_finish()
		return
	_test_placement()
	_test_placement_dirty()
	_test_uniform_edits()
	_test_uniform_open_is_clean()
	_test_export_text()
	_test_loads()
	_test_writes()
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
#   責務: [_test_placement: 配置の処理をPython参照の選手一覧と案内文へ照合します]
#   処理: [1: 条件ごとに入力の選手一覧を作ります; 2: TeamEditorFormationPlace.place を呼びます; 3: 選手一覧と案内文を期待値と比べます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_placement() -> void:
	for case: Dictionary in _oracle["placement"] as Array:
		var players: Array = (case["players"] as Array).duplicate(true)
		var result: Dictionary = TeamEditorFormationPlace.place(players, (case["selected"] as int), (case["x"] as int), (case["y"] as int))
		_expect(players == (case["expected_players"] as Array), "placement players: %s" % case["name"])
		_expect(str(result["message"]) == str(case["expected_message"]), "placement message: %s" % case["name"])


# {
#   責務: [_test_placement_dirty: 陣形の配置で未保存の印が変化した時だけ付くことを確かめます]
#   処理: [1: 同じマスへ既に居る選手を置くと未保存にならないことを確かめます; 2: 別のマスへ置くと未保存になることを確かめます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_placement_dirty() -> void:
	var team: Dictionary = {"チーム情報": {}, "選手一覧": [{"名前": "A", "ポジションX": "3", "ポジションY": "4", "ポジション": "MF"}]}
	var draft: TeamEditorDraft = TeamEditorDraft.new(team)
	draft.selected_player = 0
	draft.place_player(3, 4)
	_expect(not draft.dirty, "placing a player on its own cell keeps the draft clean")
	draft.place_player(5, 5)
	_expect(draft.dirty, "placing a player on another cell marks the draft dirty")
	_expect(draft.place_player(5, 5) == "A を X5 / Y5 に配置しました", "placement message is kept on a repeated placement")


# {
#   責務: [_test_uniform_edits: ユニフォームの描画・全面塗り・反転・初期化を、Python参照の結果と照合します]
#   処理: [1: 条件ごとに空のチームでTeamEditorDraftを作ります; 2: 操作の列をedit_uniformへ渡します; 3: 結果を期待値と比べます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_uniform_edits() -> void:
	for case: Dictionary in _oracle["uniform"] as Array:
		var draft: TeamEditorDraft = TeamEditorDraft.new((case["team"] as Dictionary).duplicate(true))
		var part: String = "胸"
		var color: String = "P"
		for operation: Variant in case["ops"] as Array:
			var step: Array = operation as Array
			match str(step[0]):
				"part":
					part = str(step[1])
				"color":
					color = str(step[1])
				"pixel":
					var target: Array = step[1] as Array
					draft.edit_uniform("paint", str(target[0]), color, (target[1] as int), (target[2] as int))
				"fill":
					draft.edit_uniform("fill", part, color)
				"mirror":
					draft.edit_uniform("mirror", part, color)
				"reset":
					draft.edit_uniform("reset", part, color)
		_expect(draft.uniform() == (case["expected"] as Dictionary), "uniform edit result: %s" % case["name"])


# {
#   責務: [_test_uniform_open_is_clean: 壊れたユニフォームを開いただけでは未保存にならず、内容が正規化されることを確かめます]
#   処理: [1: 壊れた内容のチームを作ります; 2: ユニフォームを取り出します; 3: 未保存でないこと・既定色で補われたことを確かめます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_uniform_open_is_clean() -> void:
	var team: Dictionary = {"チーム情報": {"ユニフォーム": {"パーツ": {"胸": "壊れた値"}}}}
	var draft: TeamEditorDraft = TeamEditorDraft.new(team)
	var uniform: Dictionary = draft.uniform()
	_expect(not draft.dirty, "opening a broken uniform keeps the draft clean")
	_expect(((uniform["パーツ"] as Dictionary)["胸"] as Array).size() == 6, "broken uniform is normalized to the part size")
	# 変化のない操作（既定色の左右反転）は未保存にせず、実際の変更だけ未保存にします。
	_expect(not draft.edit_uniform("mirror", "胸", "P"), "a no-change mirror is not reported as a change")
	_expect(not draft.dirty, "a no-change mirror keeps the draft clean")
	_expect(draft.edit_uniform("paint", "胸", "S", 0, 0) and draft.dirty, "a real paint is marked dirty")


# {
#   責務: [_test_export_text: 書き出す本文がPython参照のファイルと一致することを確かめます]
#   処理: [1: 既定のユニフォームを正規化して本文にします; 2: Python参照の本文と比べます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_export_text() -> void:
	var folder: Dictionary = _oracle["file"] as Dictionary
	var text: String = TeamUniformFile.encode(UniformDecoder.normalize({}))
	_expect(text.replace("\r", "") == str(folder["exports"]).replace("\r", ""), "export text matches the Python file")
	var names: Array = folder["names"] as Array
	for entry: Dictionary in names:
		var name: Variant = entry["name"]
		_expect(TeamUniformFile.safe_filename(name) == str(entry["file"]), "safe filename: %s" % str(name))


# {
#   責務: [_test_loads: 読込の成否と理由をPython参照の判定と照合し、フォルダ外の読込を拒否することを確かめます]
#   処理: [1: 一時フォルダへ本文を書きます; 2: 読込を試し、成否と理由を期待値と比べます; 3: フォルダ外のファイルは拒否されることを確かめます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_loads() -> void:
	var root: String = _fresh_root("loads")
	var uniforms: String = root.path_join("uniforms")
	DirAccess.make_dir_recursive_absolute(uniforms)
	for entry: Dictionary in (_oracle["file"] as Dictionary)["loads"] as Array:
		var file_name: String = str(entry["file"])
		var base: String = root if file_name.begins_with("outside") else uniforms
		_write_text(base.path_join(file_name), str(entry["text"]))
		var result: Dictionary = TeamUniformFile.read(uniforms, base.path_join(file_name))
		_expect((result["ok"] as bool) == (entry["ok"] as bool), "load result: %s" % file_name)
		if str(entry["kind"]) == "message":
			_expect(str(result["error"]) == str(entry["error"]), "load message: %s" % file_name)


# {
#   責務: [_test_writes: 書出しが既存のファイルを黙って消さず、上書きは許可された時だけ行うことを確かめます]
#   処理: [1: 新規の書出しが成功することを確かめます; 2: 同じ名前は上書きを拒否することを確かめます; 3: 許可した時だけ置き換えることを確かめます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_writes() -> void:
	var root: String = _fresh_root("writes")
	var uniforms: String = root.path_join("uniforms")
	DirAccess.make_dir_recursive_absolute(uniforms)
	var first: Dictionary = TeamUniformFile.write(uniforms, "チーム:A/B?", UniformDecoder.normalize({}), false)
	_expect((first["ok"] as bool) and str(first["path"]).get_file() == "チーム_A_B_.uniform.json", "new uniform file is written with a safe name")
	var again: Dictionary = TeamUniformFile.write(uniforms, "チーム:A/B?", UniformDecoder.normalize({}), false)
	_expect(not (again["ok"] as bool) and (again["exists"] as bool), "existing file is not overwritten without permission")
	var replaced: Dictionary = TeamUniformFile.write(uniforms, "チーム:A/B?", UniformDecoder.normalize({}), true)
	_expect((replaced["ok"] as bool), "existing file is replaced only with permission")
	# 書出し先のフォルダが無い時は作って成功し、作れない時は失敗として理由を返します。
	var fresh: String = root.path_join("created_later").replace("\\", "/")
	var made: Dictionary = TeamUniformFile.write(fresh, "新規", UniformDecoder.normalize({}), false)
	_expect((made["ok"] as bool) and FileAccess.file_exists(fresh.path_join("新規.uniform.json")), "a missing folder is created before writing")
	var blocked: String = root.path_join("blocked_by_file").replace("\\", "/")
	_write_text(blocked, "通常のファイル")
	var failed: Dictionary = TeamUniformFile.write(blocked, "新規", UniformDecoder.normalize({}), false)
	_expect(not (failed["ok"] as bool) and str(failed["error"]) == "フォルダを作れません", "a folder that cannot be created is reported")
	_expect(FileAccess.get_file_as_string(blocked) == "通常のファイル", "a failed write keeps the existing file")
	var leftover: Array = []
	for entry: String in DirAccess.get_files_at(uniforms):
		if entry.ends_with(".tmp") or entry.contains(".tmp"):
			leftover.append(entry)
	_expect(leftover.is_empty(), "a successful write leaves no temporary file")


# {
#   責務: [_fresh_root: 検査ごとの一時フォルダを空にして返します]
#   処理: [1: 既存の検査用フォルダを削除します; 2: 空のフォルダを作ります]
#   引数: [name: 検査の名前]
#   戻り値: [String: 絶対パスの一時フォルダ]
# }
func _fresh_root(name: String) -> String:
	# 検査の名前ごとに分け、前回の残りを混ぜないようにします。
	var absolute: String = ProjectSettings.globalize_path(RUN_ROOT.path_join(name))
	if DirAccess.dir_exists_absolute(absolute):
		_remove_tree(absolute)
	DirAccess.make_dir_recursive_absolute(absolute)
	return absolute


# {
#   責務: [_remove_tree: 検査用フォルダの中身を再帰的に消します]
#   処理: [1: 項目を列挙して順に消します; 2: フォルダは再帰で消します]
#   引数: [path: 消すフォルダの絶対パス]
#   戻り値: [void: フォルダを消します]
# }
func _remove_tree(path: String) -> void:
	# 検査用の一時フォルダだけを対象にし、呼び出し側で場所を限定します。
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return
	for entry: String in dir.get_files():
		DirAccess.remove_absolute(path.path_join(entry))
	for folder: String in dir.get_directories():
		_remove_tree(path.path_join(folder))
	DirAccess.remove_absolute(path)


# {
#   責務: [_write_text: 検査用の本文をUTF-8で書きます]
#   処理: [1: ファイルを書込みで開きます; 2: 本文を書いて閉じます]
#   引数: [path: 書くファイルの絶対パス; text: 本文]
#   戻り値: [void: ファイルを作ります]
# }
func _write_text(path: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(text)
		file.close()


# {
#   責務: [_expect: 条件の成否を数え、満たされなければ詳細を残します]
#   処理: [1: 検査の件数を増やします; 2: 満たされなければ失敗を増やし詳細を出します]
#   引数: [condition: 満たすべき条件; detail: 失敗時の説明]
#   戻り値: [void: 件数と失敗数を更新します]
# }
func _expect(condition: bool, detail: String) -> void:
	# 失敗の詳細を残し、後続の検査は継続して全体の失敗数を正しく出します。
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("Formation uniform assertion: " + detail)


# {
#   責務: [_finish: 件数を出力し、失敗の有無を終了コードにします]
#   処理: [1: 見出しの行を出します; 2: 失敗が無ければ0で終了します]
#   引数: []
#   戻り値: [void: 終了します]
# }
func _finish() -> void:
	# 出力の行は runner が照合する固定の見出しです。
	print("KADOCALCIO_FORMATION_UNIFORM_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
