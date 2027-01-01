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
	_test_pending_description()
	_test_partial_save_recovery()
	_test_partial_save_identity()
	_test_partial_save_back()
	_test_partial_save_leftover()
	_test_partial_save_case()
	_test_last_playable_delete()
	_test_resume_padded_id()
	_test_partial_retry_after_leftover()
	_test_partial_blank_id("empty", "")
	_test_partial_blank_id("spaces", "   ")
	_test_description_single_cr()
	_test_list_playable_reason()
	_test_delete_target_change()
	_test_uniform_user_root()
	_test_uniform_same_root()
	_test_tuner_undo_added_and_removed()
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
#   責務: [_test_pending_description: 通知が遅れて届く紹介文の入力が、同じ入力の他の変更で失われないことを確かめます]
#   処理: [1: 紹介文だけを通知なしで書き換えます; 2: 増減・他の欄・戦術・フォルダの変更をそれぞれ行います; 3: 紹介文が下書きに残るかを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_pending_description() -> void:
	_check_pending_description("増減", func(panel: TeamEditorInfoPanel) -> void: panel._stepped("戦術への忠実さ", 1))
	_check_pending_description("他の欄", func(panel: TeamEditorInfoPanel) -> void: panel._typed("チーム名", "乙"))
	_check_pending_description("戦術", _select_tactic)
	# 入力欄の代入では通知が出ないため、利用者の入力と同じ通知を送ります。
	_check_pending_description("フォルダ", func(panel: TeamEditorInfoPanel) -> void: panel.folder.text_changed.emit("新しい"))


# {
#   責務: [_check_pending_description: 紹介文を通知なしで入れた状態で一つの操作を行い、紹介文が残るかを確かめます]
#   処理: [1: 新規の下書きと情報パネルを作ります; 2: 紹介文の欄だけを通知なしで書き換えます; 3: 操作を行い、紹介文を照合します]
#   引数: [label: 検査名; action: パネルへ行う操作]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_pending_description(label: String, action: Callable) -> void:
	var session: TeamEditorSession = _session("pending_%d" % _assertions)
	session.create("initial", "", "中", "balanced")
	var panel: TeamEditorInfoPanel = TeamEditorInfoPanel.new(session)
	session.changed.connect(panel.refresh)
	panel.refresh()
	# 通知より前に入力が届いた状態を作るため、紹介文の欄の変更だけを通知なしで行います。
	panel.description.set_block_signals(true)
	panel.description.text = "途中の紹介"
	panel.description.set_block_signals(false)
	action.call(panel)
	_expect(session.draft.info().get("チーム紹介", "") == "途中の紹介", "pending description survives " + label)
	panel.free()


# {
#   責務: [_select_tactic: 戦術の選択を、通知が出る操作として再現します]
#   処理: [1: 選択肢を変えてから選択の通知を出します]
#   引数: [panel: 操作する情報パネル]
#   戻り値: [void: 下書きを変えます]
# }
func _select_tactic(panel: TeamEditorInfoPanel) -> void:
	panel.tactic.select(1)
	panel.tactic.item_selected.emit(1)


# {
#   責務: [_use_store: 以後の保存で使う保存庫に、削除の代役を入れます]
#   処理: [1: 保存庫の生成を差し替えます; 2: 削除の代役が空なら本物の削除を使います]
#   引数: [session: 対象の状態; remover: 削除の代役（空なら本物）]
#   戻り値: [void: 状態の保存庫生成を変えます]
# }
func _use_store(session: TeamEditorSession, remover: Callable) -> void:
	session.store_factory = func(root: String, references: PackedStringArray) -> TeamFileStore:
		var store: TeamFileStore = TeamFileStore.new(root, references)
		# 削除の代役は試験専用の差し替え口で、本物の保存庫の挙動を変えません。
		store.remove_file = remover
		return store


# {
#   責務: [_json_names: フォルダ直下のJSONの名前を並べて返します]
#   処理: [1: 直下のファイルを列挙します; 2: JSONだけを残して並べます]
#   引数: [dir: 列挙するフォルダのOS絶対パス]
#   戻り値: [PackedStringArray: JSONの名前の一覧]
# }
func _json_names(dir: String) -> PackedStringArray:
	var names: PackedStringArray = PackedStringArray()
	for name: String in DirAccess.get_files_at(dir):
		if name.ends_with(".json"):
			names.append(name)
	names.sort()
	return names


# {
#   責務: [_test_partial_save_recovery: 旧ファイルの削除だけが失敗した部分保存を、名前を変えて再保存しても回収することを確かめます]
#   処理: [1: 削除だけ失敗させて改名保存し部分保存を残します; 2: 別名で失敗させても両方を残します; 3: 正常な再保存で部分保存が残らないことを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_partial_save_recovery() -> void:
	var session: TeamEditorSession = _session("partial")
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム名", "甲")
	_expect(session.save(), "partial: first save " + session.message)
	var teams: String = session.locations.write_root
	var stubborn: Callable = func(path: String) -> int:
		return FAILED if path.ends_with("/甲.json") else DirAccess.remove_absolute(path)
	_use_store(session, stubborn)
	session.draft.set_team_field("チーム名", "乙")
	_expect(not session.save() and session.is_error, "partial: old removal fails: " + session.message)
	_expect(FileAccess.file_exists(teams.path_join("乙.json")), "partial: the new file is kept")
	session.draft.set_team_field("チーム名", "丙")
	_expect(not session.save(), "partial: second failure")
	_expect(_json_names(teams) == PackedStringArray(["丙.json", "乙.json", "甲.json"]), "partial: both partial files are kept: %s" % str(_json_names(teams)))
	_use_store(session, Callable())
	session.draft.set_team_field("チーム名", "丁")
	_expect(session.save(), "partial: retry after two failures: " + session.message)
	_expect(_json_names(teams) == PackedStringArray(["丁.json"]), "partial: retry leaves only the saved team: %s" % str(_json_names(teams)))


# {
#   責務: [_test_partial_save_identity: 同じ名前に別IDのファイルがある時は上書きせず、部分保存の回収も行わないことを確かめます]
#   処理: [1: 部分保存を残します; 2: 同じ名前へ別IDのチームを置きます; 3: 再保存で番号付きの新ファイルになり、別IDが残ることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_partial_save_identity() -> void:
	var session: TeamEditorSession = _session("partial_id")
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム名", "甲")
	_expect(session.save(), "identity: first save " + session.message)
	var teams: String = session.locations.write_root
	_use_store(session, func(path: String) -> int:
		return FAILED if path.ends_with("/甲.json") else DirAccess.remove_absolute(path))
	session.draft.set_team_field("チーム名", "乙")
	_expect(not session.save(), "identity: partial save fails")
	_write(teams.path_join("乙.json"), _team_text("乙", "team:other-1"))
	_use_store(session, Callable())
	_expect(session.save(), "identity: retry with another id present: " + session.message)
	var kept: String = FileAccess.get_file_as_string(teams.path_join("乙.json"))
	_expect(kept.contains("team:other-1"), "identity: the other team is not overwritten")
	_expect(FileAccess.file_exists(teams.path_join("乙 (2).json")), "identity: the save takes a numbered name")
	_expect(not FileAccess.file_exists(teams.path_join("甲.json")), "identity: the old file is removed")


# {
#   責務: [_test_partial_save_back: 下書きを閉じた後は、部分保存の持ち越しで別のチームを上書きしないことを確かめます]
#   処理: [1: 部分保存を残して一覧へ戻ります; 2: 同じ名前の新規チームを保存します; 3: 既存の部分保存を上書きせず番号付きになることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_partial_save_back() -> void:
	var session: TeamEditorSession = _session("partial_back")
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム名", "甲")
	_expect(session.save(), "back: first save " + session.message)
	var teams: String = session.locations.write_root
	_use_store(session, func(path: String) -> int:
		return FAILED if path.ends_with("/甲.json") else DirAccess.remove_absolute(path))
	session.draft.set_team_field("チーム名", "乙")
	_expect(not session.save(), "back: partial save fails")
	_use_store(session, Callable())
	_expect(not session.back() and session.back(), "back: discard after the confirmation")
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム名", "乙")
	_expect(session.save(), "back: new team saved: " + session.message)
	_expect(FileAccess.file_exists(teams.path_join("乙 (2).json")), "back: the next team does not take the partial file")


# {
#   責務: [_test_partial_save_leftover: 部分保存の回収だけが消せなかった時、保存は成功のまま残ったファイルを案内することを確かめます]
#   処理: [1: 部分保存を残します; 2: 旧ファイルは消せ、部分保存だけ消せない代役で再保存します; 3: 成功と案内を確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_partial_save_leftover() -> void:
	var session: TeamEditorSession = _session("partial_leftover")
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム名", "甲")
	_expect(session.save(), "leftover: first save " + session.message)
	var teams: String = session.locations.write_root
	_use_store(session, func(path: String) -> int:
		return FAILED if path.ends_with("/甲.json") else DirAccess.remove_absolute(path))
	session.draft.set_team_field("チーム名", "乙")
	_expect(not session.save(), "leftover: partial save fails")
	_use_store(session, func(path: String) -> int:
		return FAILED if path.ends_with("/乙.json") else DirAccess.remove_absolute(path))
	session.draft.set_team_field("チーム名", "丁")
	_expect(session.save(), "leftover: save succeeds even if a partial file stays: " + session.message)
	_expect(session.is_error and session.message.contains("残った退避ファイル"), "leftover: the remaining file is reported")
	_expect(FileAccess.file_exists(teams.path_join("乙.json")), "leftover: the partial file was not removed")


# {
#   責務: [_test_partial_save_case: 部分保存のファイルと大文字小文字だけ違う名前で再保存しても、保存先を消さず余分な同IDのファイルを残さないことを確かめます]
#   処理: [1: 新/元.json を作り、削除だけ失敗させて新/Foo.json を部分保存で残します; 2: 別名の部分保存も残して、同じIDのファイルを二つにします; 3: 大文字小文字だけ違う新/foo.json へ、Barの削除だけ失敗させて再保存し、保存先の内容・余分なファイル・leftoverを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_partial_save_case() -> void:
	var session: TeamEditorSession = _session("partial_case")
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム名", "元")
	session.draft.set_folder("新")
	_expect(session.save(), "case: first save " + session.message)
	var teams: String = session.locations.write_root
	var folder: String = teams.path_join("新")
	_use_store(session, func(path: String) -> int:
		return FAILED if path.ends_with("/元.json") else DirAccess.remove_absolute(path))
	session.draft.set_team_field("チーム名", "Foo")
	_expect(not session.save(), "case: partial Foo fails")
	_expect(FileAccess.file_exists(folder.path_join("Foo.json")), "case: partial Foo.json exists")
	_use_store(session, func(path: String) -> int:
		return FAILED if path.ends_with("/元.json") or path.ends_with("/Foo.json") else DirAccess.remove_absolute(path))
	session.draft.set_team_field("チーム名", "Bar")
	_expect(not session.save(), "case: second partial Bar fails")
	_use_store(session, func(path: String) -> int:
		return FAILED if path.ends_with("/Bar.json") else DirAccess.remove_absolute(path))
	# 大文字小文字だけ違う名前で再保存します。Windowsでは Foo.json と同じ実体です。
	session.draft.set_team_field("チーム名", "foo")
	_expect(session.save(), "case: save as foo succeeds even if the leftover stays: " + session.message)
	var saved: String = folder.path_join("foo.json")
	_expect(FileAccess.file_exists(saved), "case: the saved file exists")
	_expect(FileAccess.get_file_as_string(saved).contains("\"チーム名\": \"foo\""), "case: the saved file has the new content")
	_expect(session.is_error and session.message.contains("残った退避ファイル") and session.message.contains("Bar.json"), "case: the file that cannot be removed is reported: " + session.message)
	_expect(FileAccess.file_exists(folder.path_join("Bar.json")), "case: the undeletable partial stays")
	_expect(_json_names(folder).size() == 2, "case: no extra file for the same id: %s" % str(_json_names(folder)))


# {
#   責務: [_test_last_playable_delete: 試合で読めるチームが1件だけの時、読めないIDのチームが削除できることを確かめます]
#   処理: [1: 試合で読めるチームと、IDだけ試合で読めないチームを置きます; 2: 読めるチームは削除を拒否されることを確かめます; 3: 読めないチームは二度の操作で削除できることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_last_playable_delete() -> void:
	var base: String = _root.path_join("playable")
	DirAccess.make_dir_recursive_absolute(base.path_join("teams"))
	_write(base.path_join("teams/甲.json"), _team_text("甲", "team:playable-1"))
	# 編集用の検証は通るが、試合側では全角空白のIDとして読めないチームです。
	_write(base.path_join("teams/不正.json"), _team_text("不正", "team:bad-1\u3000"))
	var session: TeamEditorSession = TeamEditorSession.new(TeamEditorLocations.new(base, false))
	_expect(not session.delete("甲.json") and session.message == TeamEditorSession.DELETE_LAST, "last playable team is protected")
	_expect(not session.delete("不正.json") and session.pending_delete == "不正.json", "unplayable team asks first")
	_expect(session.delete("不正.json"), "unplayable team can be deleted")
	_expect(FileAccess.file_exists(base.path_join("teams/甲.json")), "playable team stays")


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


# {
#   責務: [_test_resume_padded_id: 前後に空白のあるチームIDの部分保存を、同じIDとして回収・上書きできることを確かめます]
#   処理: [1: 空白付きIDの部分保存を置き、そのファイルを部分保存として覚えます; 2: 同じIDで同じ名前へ保存します; 3: 番号付きの別ファイルが出来ず上書きされることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_resume_padded_id() -> void:
	var session: TeamEditorSession = _session("resume_padded")
	session.create("initial", "", "中", "balanced")
	session.draft.payload[TeamIdentity.ID_KEY] = "team:resume-1"
	var teams: String = session.locations.write_root
	_write(teams.path_join("乙.json"), _team_text("乙", " team:resume-1 "))
	session.partial_paths = PackedStringArray(["乙.json"])
	session.draft.set_team_field("チーム名", "乙")
	_expect(session.save(), "padded: the partial file is resumed: " + session.message)
	_expect(not FileAccess.file_exists(teams.path_join("乙 (2).json")), "padded: no numbered copy is made")
	_expect(FileAccess.get_file_as_string(teams.path_join("乙.json")).contains("\"チームID\": \"team:resume-1\""), "padded: the file has the team id")


# {
#   責務: [_test_partial_retry_after_leftover: 回収に失敗した部分保存を、後の保存で再試行して消せることを確かめます]
#   処理: [1: A→Bの改名で旧ファイルの削除を失敗させ、Bを部分保存で残します; 2: Cへ保存し、Bの回収だけを失敗させます; 3: 削除できる状態で再保存しBが消えることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_partial_retry_after_leftover() -> void:
	var session: TeamEditorSession = _session("partial_retry")
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム名", "甲")
	_expect(session.save(), "retry: first save " + session.message)
	var teams: String = session.locations.write_root
	_use_store(session, func(path: String) -> int:
		return FAILED if path.ends_with("/甲.json") else DirAccess.remove_absolute(path))
	session.draft.set_team_field("チーム名", "乙")
	_expect(not session.save(), "retry: A to B fails: " + session.message)
	_use_store(session, func(path: String) -> int:
		return FAILED if path.ends_with("/乙.json") else DirAccess.remove_absolute(path))
	session.draft.set_team_field("チーム名", "丙")
	_expect(session.save(), "retry: save to C succeeds with B left: " + session.message)
	_expect(FileAccess.file_exists(teams.path_join("乙.json")), "retry: B is left")
	_use_store(session, Callable())
	_expect(session.save(), "retry: save again: " + session.message)
	_expect(not FileAccess.file_exists(teams.path_join("乙.json")), "retry: B is removed on the next save")


# {
#   責務: [_test_partial_blank_id: 下書きのIDが空または空白だけの時に、部分保存で採用されたIDを再保存でも保つことを確かめます]
#   処理: [1: 保存済みの下書きのIDを指定の空値にし、改名で旧ファイルの削除だけを失敗させる; 2: 部分保存のIDが下書きに採用されたことと、残ったファイルのIDが同じことを確かめる; 3: 削除できる状態で別名に再保存し、同じIDのファイルだけが残ることを確かめる]
#   引数: [label: 検査名に使う識別子; blank: 下書きに入れる空のIDの文字列（空文字または空白のみ）]
#   戻り値: [void: 検査結果を数えます]
# }
func _test_partial_blank_id(label: String, blank: String) -> void:
	var session: TeamEditorSession = _session("blank_id_" + label)
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム名", "甲")
	_expect(session.save(), "blank %s: first save %s" % [label, session.message])
	var teams: String = session.locations.write_root
	session.draft.payload[TeamIdentity.ID_KEY] = blank
	_use_store(session, func(path: String) -> int:
		return FAILED if path.ends_with("/甲.json") else DirAccess.remove_absolute(path))
	session.draft.set_team_field("チーム名", "乙")
	_expect(not session.save() and session.is_error, "blank %s: old removal fails: %s" % [label, session.message])
	var adopted: Dictionary = TeamIdentity.normalize_team_id(session.draft.payload.get(TeamIdentity.ID_KEY, ""))
	var adopted_id: String = adopted["id"] as String
	_expect(adopted["ok"] as bool and not adopted_id.is_empty(), "blank %s: the partial id is adopted" % label)
	_expect(FileAccess.get_file_as_string(teams.path_join("乙.json")).contains("\"チームID\": \"%s\"" % adopted_id), "blank %s: the partial file has the adopted id" % label)
	_use_store(session, Callable())
	session.draft.set_team_field("チーム名", "丙")
	_expect(session.save(), "blank %s: retry with the same id: %s" % [label, session.message])
	_expect(_json_names(teams) == PackedStringArray(["丙.json"]), "blank %s: no extra file is left: %s" % [label, str(_json_names(teams))])
	_expect(FileAccess.get_file_as_string(teams.path_join("丙.json")).contains("\"チームID\": \"%s\"" % adopted_id), "blank %s: the id is kept" % label)


# {
#   責務: [_test_description_single_cr: 単独のCRを含む紹介文を開いて確定しても、未保存にならず元の値も変わらないことを確かめます]
#   処理: [1: 単独のCRを含む紹介文を下書きに置き、情報パネルへ反映します; 2: 変更の無い確定を行います; 3: 未保存でなく値が同じことを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_description_single_cr() -> void:
	var session: TeamEditorSession = _session("description_cr")
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム紹介", "a\rb")
	var panel: TeamEditorInfoPanel = TeamEditorInfoPanel.new(session)
	session.changed.connect(panel.refresh)
	panel.refresh()
	session.draft.dirty = false
	panel.commit_input()
	_expect(not session.draft.dirty, "cr: confirming an unedited single CR description makes no change")
	_expect(session.draft.info().get("チーム紹介", "") == "a\rb", "cr: the stored description is kept as it was")
	panel.free()


# {
#   責務: [_test_list_playable_reason: 編集用の指摘が無くても試合側の検証で弾かれるチームは、読込可能と表示しないことを確かめます]
#   処理: [1: 試合側で読めないIDのチームを置きます; 2: 一覧で選び詳細を見ます; 3: 読み込めないという理由を表示し、読込可能と出ないことを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_list_playable_reason() -> void:
	var session: TeamEditorSession = _session("list_playable")
	_write(session.locations.write_root.path_join("乙.json"), _team_text("乙", "x"))
	session.refresh()
	var panel: TeamEditorListPanel = TeamEditorListPanel.new(session)
	panel.refresh()
	_expect(panel.select_path("乙.json"), "list: the team is listed")
	_expect(panel.details.text.contains("試合には読み込めません"), "list: a team the match rejects is not called playable: " + panel.details.text)
	_expect(not panel.details.text.contains("試合に読込可能"), "list: no playable line for a team the match rejects")
	panel.free()


# {
#   責務: [_test_delete_target_change: 削除の確認後に別のチームを選び直したら、確認が取り消されることを確かめます]
#   処理: [1: 甲の削除を一度押します; 2: 乙を選び甲を選び直します; 3: 一度目は消えず、もう一度で消えることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_delete_target_change() -> void:
	var session: TeamEditorSession = _session("delete_target")
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム名", "甲")
	_expect(session.save(), "target: save first team " + session.message)
	session.create("initial", "", "中", "balanced")
	session.draft.set_team_field("チーム名", "乙")
	_expect(session.save(), "target: save second team " + session.message)
	var teams: String = session.locations.write_root
	_expect(session.back(), "target: back to the list")
	var panel: TeamEditorListPanel = TeamEditorListPanel.new(session)
	session.changed.connect(panel.refresh)
	panel.refresh()
	panel.select_path("甲.json")
	_expect(not session.delete("甲.json") and session.pending_delete == "甲.json", "target: the first press asks for confirmation")
	panel.select_path("乙.json")
	panel.select_path("甲.json")
	_expect(not session.delete("甲.json") and FileAccess.file_exists(teams.path_join("甲.json")), "target: after reselecting, one press does not delete")
	_expect(session.delete("甲.json") and not FileAccess.file_exists(teams.path_join("甲.json")), "target: the second press deletes")
	panel.free()


# {
#   責務: [_test_uniform_user_root: 配布版でユニフォームを利用者データ側へ書き出し、同梱と利用者の両方を一覧・読込できることを確かめます]
#   処理: [1: 同梱と利用者の別フォルダで状態を作る; 2: 書出しが利用者側の uniforms に入ることを確かめる; 3: 一覧に両方が出て、同梱を読めることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_uniform_user_root() -> void:
	var base: String = _root.path_join("uniform_split")
	var bundle: String = base.path_join("bundle")
	var user: String = base.path_join("user")
	DirAccess.make_dir_recursive_absolute(bundle.path_join("uniforms"))
	var bundled: Dictionary = TeamUniformFile.write(bundle.path_join("uniforms"), "同梱", UniformDecoder.normalize({}), false)
	_expect(bundled["ok"] as bool, "a bundled uniform fixture is written")
	var session: TeamEditorSession = TeamEditorSession.new(TeamEditorLocations.new(bundle, true, user))
	session.create("initial", "", "中", "balanced")
	var result: Dictionary = session.export_uniform()
	_expect(result["ok"] as bool, "export succeeds in a distributed layout")
	var written: String = user.path_join("uniforms").path_join(TeamUniformFile.safe_filename(session.draft.info().get("チーム名", "")))
	_expect(FileAccess.file_exists(written), "the export goes to the user side")
	_expect(DirAccess.get_files_at(bundle.path_join("uniforms")).size() == 1, "the bundled folder gets no export")
	var files: PackedStringArray = session.uniform_files()
	_expect(files.has(written), "the list includes the user uniform")
	_expect(files.has(bundled["path"] as String), "the list includes the bundled uniform")
	_expect(files.size() == 2, "the list has no duplicates across the two folders")
	_expect(session.import_uniform(bundled["path"] as String), "a bundled uniform can be imported")


# {
#   責務: [_test_uniform_same_root: 利用者と同梱が同じフォルダの時、一覧に同じファイルを重複させないことを確かめます]
#   処理: [1: 開発版の場所（同じフォルダ）で一件書く; 2: 一覧が一件だけになることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_uniform_same_root() -> void:
	var base: String = _root.path_join("uniform_same")
	DirAccess.make_dir_recursive_absolute(base.path_join("uniforms"))
	TeamUniformFile.write(base.path_join("uniforms"), "同一", UniformDecoder.normalize({}), false)
	var session: TeamEditorSession = TeamEditorSession.new(TeamEditorLocations.new(base, false))
	_expect(session.uniform_files().size() == 1, "the same folder is listed once")


# {
#   責務: [_test_tuner_undo_added_and_removed: 最良案の適用で新しく入った項目と消えた項目が、取消しで元どおりになることを確かめます]
#   処理: [1: 新しい項目と消える項目を持つ下書きと最良案を作る; 2: 適用して両方の変化を確かめる; 3: 取消しで新しい項目が消え、消えた項目が戻ることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_tuner_undo_added_and_removed() -> void:
	var start: Dictionary = {"選手一覧": [{"選手ID": "a", "速度": 50, "旧能力": 1}]}
	var tuner: TeamEditorTuner = TeamEditorTuner.new()
	tuner.draft = TeamEditorDraft.new(start.duplicate(true), [], "", "", PythonRandomStream.new("1"))
	tuner.start_payload = start.duplicate(true)
	var best: Dictionary = {"選手一覧": [{"選手ID": "a", "速度": 60, "新能力": 7}]}
	var reason: String = TeamEditorTunerFlow._apply(tuner, best)
	_expect(reason.is_empty(), "the best plan with an added and a removed item is applied")
	var applied: Dictionary = tuner.draft.players()[0] as Dictionary
	_expect(applied.get("新能力") == 7 and applied.get("速度") == 60 and not applied.has("旧能力"), "the apply adds, changes and removes items")
	TeamEditorTunerFlow.undo(tuner)
	var restored: Dictionary = tuner.draft.players()[0] as Dictionary
	_expect(not restored.has("新能力"), "undo removes the item that the apply created")
	_expect(restored.get("速度") == 50 and restored.get("旧能力") == 1, "undo restores the changed and removed items")
	_expect(tuner.message.contains("取り消し"), "undo reports success")
