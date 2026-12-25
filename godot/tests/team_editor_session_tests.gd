extends SceneTree
## チームエディタの状態クラスの検査です。指定された一時フォルダだけを読み書きします。

const FAILING: GDScript = preload("res://tests/support/failing_team_file_store.gd")

var _failures: int = 0
var _assertions: int = 0
var _root: String = ""


# {
#   責務: [_initialize: 引数の一時フォルダを受け取り、全ての検査を実行して終了します]
#   処理: [1: --data-rootを読みます; 2: 検査を順に実行します; 3: 件数を表示して終了します]
#   引数: []
#   戻り値: [void: 失敗があれば終了コード1にします]
# }
func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var at: int = args.find("--data-root")
	if at < 0 or at + 1 >= args.size():
		push_error("--data-root is required")
		quit(2)
		return
	_root = args[at + 1].replace("\\", "/").path_join("session")
	_expect(DirAccess.make_dir_recursive_absolute(_root.path_join("teams")) == OK, "fixture root")
	_test_locations()
	_test_create_save_reload()
	_test_rename_and_move()
	_test_editing()
	_test_save_failure()
	_test_delete()
	_test_read_only()
	_test_shadowed_paths()
	_test_unchanged_operations()
	_test_loadable_claim()
	print("KADOCALCIO_TEAM_EDITOR_SESSION_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_test_locations: 書込先と読み取り専用の区別を確かめます]
#   処理: [1: 開発版と配布版の書込先を比べます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_locations() -> void:
	var dev: TeamEditorLocations = TeamEditorLocations.new(_root, false)
	_expect(dev.write_root == _root.path_join("teams") and dev.read_only_roots.is_empty(), "source run writes teams")
	var exported: TeamEditorLocations = TeamEditorLocations.new(_root, true)
	_expect(exported.write_root == _root.path_join("user_data/teams"), "export writes user_data/teams")
	_expect(exported.read_only_roots == PackedStringArray([_root.path_join("teams")]), "export keeps bundled teams read only")


# {
#   責務: [_test_create_save_reload: 新規作成から保存・読み直し・試合側の読込までを確かめます]
#   処理: [1: 作成し、未保存の破棄確認を確かめます; 2: 保存して別の状態で開き直します]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_create_save_reload() -> void:
	var session: TeamEditorSession = _session("create")
	session.create("initial", "2979", "中", "balanced")
	_expect(session.draft != null and session.draft.dirty and session.draft.source_relative.is_empty(), "new draft is unsaved")
	_expect(session.draft.issues().is_empty(), "initial template is valid: " + "\n".join(session.draft.issues()))
	_expect(not session.back() and session.confirm_back and session.message == TeamEditorSession.UNSAVED, "first back asks")
	session.edited(session.draft.set_team_field("チーム名", "検査チーム"))
	_expect(not session.confirm_back, "editing cancels the discard confirmation")
	_expect(session.save() and not session.draft.dirty and session.files_changed, "save: " + session.message)
	_expect(session.message.contains("試合に読込可能"), "a valid team is claimed loadable: " + session.message)
	_expect(session.draft.source_relative == "検査チーム.json", "file name follows team name")
	var saved: Dictionary = session.draft.payload.duplicate(true)
	_expect(session.back() and session.draft == null, "back without changes")
	var again: TeamEditorSession = TeamEditorSession.new(session.locations)
	_expect(again.open("検査チーム.json") and not again.draft.dirty, "reopen")
	_expect(TeamFileStore.to_json_text(again.draft.payload) == TeamFileStore.to_json_text(saved), "reload equals saved")
	var catalog: TeamCatalog = TeamJsonRepository.new().discover(PackedStringArray([session.locations.write_root]))
	_expect(catalog.teams.size() == 1 and catalog.diagnostics.is_empty(), "match side reads the saved team")
	_expect(again.back(), "clean draft returns immediately")
	for mode: String in ["random", "target"]:
		again.create(mode, "1000", "小", "balanced")
		_expect(again.draft.players().size() == 11 and again.draft.issues().is_empty(), "template " + mode)
		again.back()
		again.back()


# {
#   責務: [_test_rename_and_move: 改名とフォルダ移動で旧ファイルが消え、参照が置き換わることを確かめます]
#   処理: [1: 保存後にリーグ参照を置きます; 2: 名前とフォルダを変えて保存します]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_rename_and_move() -> void:
	var session: TeamEditorSession = _session("rename")
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム名", "改名前")
	_expect(session.save(), "first save")
	var leagues: String = session.locations.data_root.path_join("user_data/config/leagues.json")
	DirAccess.make_dir_recursive_absolute(leagues.get_base_dir())
	var legacy: String = TeamIdentity.legacy_team_id("改名前.json")
	_write(leagues, JSON.stringify({"teams": [legacy]}))
	session.draft.set_team_field("チーム名", "改名後")
	session.draft.set_folder("移動先")
	_expect(session.draft.dirty and session.save(), "rename and move: " + session.message)
	_expect(session.draft.source_relative == "移動先/改名後.json", "new relative path")
	_expect(not FileAccess.file_exists(session.locations.write_root.path_join("改名前.json")), "old file removed")
	_expect(session.folder == "移動先" and session.entries.size() == 1, "list follows the saved folder")
	_expect(not FileAccess.get_file_as_string(leagues).contains(legacy), "league reference replaced")
	session.back()
	session.folder_up()
	_expect(session.folder.is_empty() and session.folders == ["移動先"], "folder navigation")
	session.open_folder("移動先")
	_expect(session.open("移動先/改名後.json") and session.draft.folder == "移動先", "folder field keeps the source folder")


# {
#   責務: [_test_editing: 数値・配置・選手・スキル・陣形・修復の操作を確かめます]
#   処理: [1: 範囲外の入力と増減を確かめます; 2: 選手の操作を確かめます; 3: 壊した内容を修復します]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_editing() -> void:
	var session: TeamEditorSession = _session("edit")
	session.create("initial", "", "中", "balanced")
	var draft: TeamEditorDraft = session.draft
	_expect(TeamEditorDraft.clean_input("シュート力", "1a2-３") == "12３", "numeric input keeps digits only")
	_expect(TeamEditorDraft.clean_input("名前", "あ\nい".repeat(100)).length() == 80, "text limit")
	draft.set_player_field("シュート力", "9999")
	_expect(draft.current_player()["シュート力"] == "9999", "typed value is not clamped")
	_expect(_has_issue(draft, "選手1.シュート力: 0〜5500で指定してください"), "out of range is reported")
	draft.step(true, "シュート力", 1)
	_expect(draft.current_player()["シュート力"] == "5500", "step clamps to the upper bound")
	draft.set_team_field("ゾーン手前", "")
	draft.step(false, "ゾーン手前", -1)
	_expect(draft.info()["ゾーン手前"] == "1", "empty value steps from the lower bound")
	_expect(TeamEditorDraft.bounds("戦術への忠実さ") == Vector2i(0, 100) and TeamEditorDraft.bounds("背番号") == Vector2i(0, 999), "bounds from contract")
	draft.set_player_field("ポジションY", "2")
	_expect(draft.current_player()["ポジション"] == "FW", "role follows Y")
	draft.add_player()
	_expect(draft.players().size() == 12 and draft.selected_player == 11, "add player selects it")
	_expect(draft.delete_player() == "選手12" and draft.players().size() == 11, "delete player")
	var skill: String = TeamEditorDraft.skill_names()[0] as String
	_expect(draft.set_skill(skill, true) and draft.current_player()["スキル"] == [skill], "toggle skill on")
	_expect(not draft.set_skill(skill, true), "same state is not a change")
	draft.set_all_skills(true)
	_expect((draft.current_player()["スキル"] as Array).size() == TeamEditorDraft.skill_names().size(), "all skills")
	draft.set_all_skills(false)
	_expect((draft.current_player()["スキル"] as Array).is_empty(), "clear skills")
	draft.apply_formation("3-5-2")
	_expect(draft.issues().is_empty(), "formation keeps a valid team: " + "\n".join(draft.issues()))
	draft.set_team_field("チームカラー", "red")
	draft.set_player_field("年齢", "")
	draft.set_player_field("名前", "")
	_expect(not draft.issues().is_empty(), "broken draft has issues")
	session.repair()
	_expect(session.draft.issues().is_empty() and session.draft.dirty, "repair: " + "\n".join(session.draft.issues()))


# {
#   責務: [_test_save_failure: 保存に失敗しても編集内容が残り、理由と退避ファイルが案内されることを確かめます]
#   処理: [1: 保存だけ失敗する代役へ差し替えます; 2: 下書きと未保存を確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_save_failure() -> void:
	var session: TeamEditorSession = _session("failure")
	session.create("initial", "", "中", "balanced")
	var before: String = TeamFileStore.to_json_text(session.draft.payload)
	session.store_factory = func(root: String, references: PackedStringArray) -> TeamFileStore:
		return FAILING.new(root, references) as TeamFileStore
	_expect(not session.save() and session.is_error, "save fails")
	_expect(session.draft.dirty and session.draft.source_relative.is_empty(), "draft stays unsaved")
	_expect(TeamFileStore.to_json_text(session.draft.payload) == before, "draft content is unchanged")
	_expect(session.message.contains("書き込めません") and session.message.contains("C:/leftover/team.json.bak"), "reason and leftover shown")
	_expect(not session.files_changed, "nothing was written")
	session.store_factory = func(root: String, references: PackedStringArray) -> TeamFileStore:
		var store: TeamFileStore = FAILING.new(root, references) as TeamFileStore
		store.set("partial_path", "新しい.json")
		return store
	_expect(not session.save() and session.files_changed, "a created file is reported as a change")
	_expect(session.draft.dirty and session.draft.source_relative.is_empty(), "partial failure keeps the draft")


# {
#   責務: [_test_delete: 二度押しの削除、最後の試合可能チームの保護、読めないファイルの理由を確かめます]
#   処理: [1: 読めないファイルと1チームを置きます; 2: 2チーム目を足して削除します]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_delete() -> void:
	var session: TeamEditorSession = _session("delete")
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム名", "甲")
	session.save()
	session.back()
	_write(session.locations.write_root.path_join("broken.json"), "{invalid")
	session.refresh()
	var broken: Array = session.entries[0]["issues"] as Array
	_expect(broken.size() > 0 and (broken[0] as TeamEditorIssue).to_text().contains("読み込み失敗"), "unreadable file has a reason")
	_expect(not session.delete("甲.json") and session.message == TeamEditorSession.DELETE_LAST, "last playable team is protected")
	_expect(not session.delete("broken.json") and session.pending_delete == "broken.json", "first press asks")
	_expect(session.delete("broken.json") and session.entries.size() == 1, "second press deletes")
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム名", "乙")
	session.save()
	session.back()
	session.delete("甲.json")
	session.delete("乙.json")
	_expect(session.pending_delete == "乙.json" and session.entries.size() == 2, "another target restarts the confirmation")
	_expect(session.delete("乙.json") and session.entries.size() == 1, "delete confirmed")


# {
#   責務: [_test_read_only: 読み取り専用の場所は削除できず、保存が書込先の新規ファイルになることを確かめます]
#   処理: [1: 読み取り専用側にチームを置きます; 2: 開いて保存し、原本の不変を確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_read_only() -> void:
	var base: String = _root.path_join("readonly")
	var folder: String = base.path_join("user_data/teams/配下")
	DirAccess.make_dir_recursive_absolute(folder)
	DirAccess.make_dir_recursive_absolute(base.path_join("teams"))
	var team: Dictionary = TeamEditorTemplate.create("initial", null, "中", PythonRandomStream.new("1"), {}, "balanced")
	var original: String = TeamFileStore.to_json_text(team)
	_write(folder.path_join("配布.json"), original)
	var session: TeamEditorSession = TeamEditorSession.new(TeamEditorLocations.new(base, false))
	session.select_root(1)
	session.open_folder("配下")
	_expect(not session.writable() and session.entries.size() == 1, "read only list")
	_expect(not session.delete("配下/配布.json") and session.pending_delete.is_empty(), "read only delete refused")
	_expect(session.open("配下/配布.json") and session.draft.source_relative.is_empty(), "read only opens as new")
	_expect(session.save() and session.writable(), "saved into the write root: " + session.message)
	_expect(FileAccess.file_exists(base.path_join("teams/配下/新規チーム.json")), "new file in write root")
	_expect(FileAccess.get_file_as_string(folder.path_join("配布.json")) == original, "read only original untouched")
	# 同じIDのチームが両方の場所にあっても、試合側の読込が壊れないことを確かめます。
	var catalog: TeamCatalog = TeamJsonRepository.new().discover(PackedStringArray([
		base.path_join("user_data/teams"), base.path_join("teams")]))
	_expect(catalog.teams.size() == 2 and catalog.diagnostics.is_empty(), "the saved copy is not hidden by the original: %d teams" % catalog.teams.size())
	var exported: TeamEditorLocations = TeamEditorLocations.new(base, true)
	_expect(not exported.shadows_write_root(1), "export: the write root overrides bundled teams and keeps the id")


# {
#   責務: [_test_shadowed_paths: 試合側で優先される場所の相対パスと重ならずに保存され、編集結果が試合に出ることを確かめます]
#   処理: [1: 優先される場所と書込先にチームを置きます; 2: 開いて保存・再保存・改名・移動・新規作成をします; 3: 上書きの名前と原本の不変を確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_shadowed_paths() -> void:
	var base: String = _root.path_join("shadow")
	var priority: String = base.path_join("user_data/teams")
	DirAccess.make_dir_recursive_absolute(priority.path_join("配下"))
	DirAccess.make_dir_recursive_absolute(base.path_join("teams"))
	var originals: Dictionary = {}
	# IDは半角英数字だけが有効なので、順番の番号を使います。
	for name: String in ["甲", "丙", "配下/乙", "丁"]:
		originals[name] = _team_text(name.get_file(), "team:original-%d" % originals.size())
		_write(priority.path_join(name + ".json"), originals[name] as String)
	var session: TeamEditorSession = TeamEditorSession.new(TeamEditorLocations.new(base, false))
	session.select_root(1)
	_expect(session.open("甲.json") and session.save(), "save a copy of a priority team: " + session.message)
	_expect(session.draft.source_relative == "甲 (2).json", "the copy avoids the priority path: " + session.draft.source_relative)
	_expect_listed(base, session, "copy")
	session.edited(session.draft.set_team_field("ゾーン手前", "2"))
	_expect(session.save() and session.draft.source_relative == "甲 (2).json", "saving again keeps the name")
	session.draft.set_team_field("チーム名", "丙")
	_expect(session.save() and session.draft.source_relative == "丙 (2).json", "rename avoids the priority path: " + session.draft.source_relative)
	_expect_listed(base, session, "rename")
	session.draft.set_team_field("チーム名", "乙")
	session.draft.set_folder("配下")
	_expect(session.save() and session.draft.source_relative == "配下/乙 (2).json", "move avoids the priority path: " + session.draft.source_relative)
	_expect_listed(base, session, "move")
	session.back()
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム名", "甲")
	_expect(session.save() and session.draft.source_relative == "甲 (2).json", "create avoids the priority path: " + session.draft.source_relative)
	_expect_listed(base, session, "create")
	session.back()
	_write(base.path_join("teams/丁.json"), _team_text("丁", "team:local"))
	session.refresh()
	_expect(session.open("丁.json") and session.save() and session.draft.source_relative == "丁.json", "overwriting keeps its own name")
	for name: String in originals:
		_expect(FileAccess.get_file_as_string(priority.path_join(name + ".json")) == originals[name], "priority original untouched: " + name)


# {
#   責務: [_test_unchanged_operations: 内容が変わらない全選択・全解除・陣形の適用が、未保存にしないことを確かめます]
#   処理: [1: 一度適用して保存します; 2: 同じ操作を繰り返して状態を確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_unchanged_operations() -> void:
	var session: TeamEditorSession = _session("unchanged")
	session.create("initial", "", "中", "balanced")
	for enabled: bool in [false, true]:
		session.draft.set_all_skills(enabled)
		session.save()
		session.draft.set_all_skills(enabled)
		_expect(not session.draft.dirty, "repeating all skills %s is not a change" % enabled)
	session.draft.apply_formation("3-5-2")
	_expect(session.draft.dirty, "applying another formation is a change")
	session.save()
	session.draft.apply_formation("3-5-2")
	_expect(not session.draft.dirty, "repeating the formation is not a change")


# {
#   責務: [_test_loadable_claim: 試合側が拒否する内容を保存した時に、読込可能と案内しないことを確かめます]
#   処理: [1: 末尾に全角空白があるIDを持たせて保存します; 2: 試合側の読込結果と案内文を比べます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_loadable_claim() -> void:
	var session: TeamEditorSession = _session("loadable")
	session.create("initial", "", "中", "balanced")
	session.draft.payload["チームID"] = "team:wide\u3000"
	_expect(session.save(), "save: " + session.message)
	var catalog: TeamCatalog = TeamJsonRepository.new().discover(PackedStringArray([session.locations.write_root]))
	_expect(catalog.teams.is_empty(), "the match side rejects this id")
	_expect(not session.message.contains("試合に読込可能") and session.is_error, "save does not claim loadable: " + session.message)


# {
#   責務: [_team_text: 名前とIDを指定した試合可能チームのJSON文字列を作ります]
#   処理: [1: ひな形を作り、名前とIDを入れます]
#   引数: [name: チーム名; id: チームID]
#   戻り値: [String: JSON文字列]
# }
func _team_text(name: String, id: String) -> String:
	var team: Dictionary = TeamEditorTemplate.create("initial", null, "中", PythonRandomStream.new("1"), {}, "balanced")
	(team["チーム情報"] as Dictionary)["チーム名"] = name
	team["チームID"] = id
	return TeamFileStore.to_json_text(team)


# {
#   責務: [_expect_listed: 保存したチームが試合側の一覧に出ることを確かめます]
#   処理: [1: 試合側と同じ順で探索し、下書きのIDを探します]
#   引数: [base: データ基準; session: 保存後の状態; label: 検査名]
#   戻り値: [void: 検査結果を数えます]
# }
func _expect_listed(base: String, session: TeamEditorSession, label: String) -> void:
	var catalog: TeamCatalog = TeamJsonRepository.new().discover(PackedStringArray([
		base.path_join("user_data/teams"), base.path_join("teams")]))
	var id: String = str(session.draft.payload.get("チームID", ""))
	_expect(catalog.teams.any(func(team: TeamDefinition) -> bool: return team.team_id == id), "the match side lists the " + label)


# {
#   責務: [_session: 検査ごとに分けた一時フォルダの状態を作ります]
#   処理: [1: フォルダを作り、開発版の場所で状態を作ります]
#   引数: [name: 検査名]
#   戻り値: [TeamEditorSession: 新しい状態]
# }
func _session(name: String) -> TeamEditorSession:
	var base: String = _root.path_join(name)
	DirAccess.make_dir_recursive_absolute(base.path_join("teams"))
	return TeamEditorSession.new(TeamEditorLocations.new(base, false))


# {
#   責務: [_has_issue: 指定の指摘があるかを返します]
#   処理: [1: 指摘の一覧を調べます]
#   引数: [draft: 下書き; text: 「場所: 説明」]
#   戻り値: [bool: あればtrue]
# }
func _has_issue(draft: TeamEditorDraft, text: String) -> bool:
	return draft.issues().has(text)


# {
#   責務: [_write: 一時フォルダへ検査用のファイルを書きます]
#   処理: [1: 文字列を書いて閉じます]
#   引数: [path: 書き先; text: 内容]
#   戻り値: [void: 開けなければ失敗に数えます]
# }
func _write(path: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	_expect(file != null, "test write")
	if file != null:
		file.store_string(text)
		file.close()


# {
#   責務: [_expect: 条件を数え、外れたら説明を表示します]
#   処理: [1: 件数を加えます; 2: 失敗はエラーにします]
#   引数: [condition: 条件; description: 説明]
#   戻り値: [void: 件数を更新します]
# }
func _expect(condition: Variant, description: String) -> void:
	_assertions += 1
	# Variant同士の比較も受け取れるよう、真偽値のtrueだけを成功にします。
	if not (condition is bool and condition as bool):
		_failures += 1
		push_error("Assertion failed: " + description)
