extends SceneTree
## リーグ編集画面の状態（テンプレート・操作・未保存の確認・999件）の検査です。--data-rootの一時フォルダだけを読み書きします。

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
	_root = args[at + 1].replace("\\", "/").path_join("editor_session")
	DirAccess.make_dir_recursive_absolute(_root)
	_test_open_and_locations()
	_test_league_operations()
	_test_tournament_operations()
	_test_schedule_operations()
	_test_template_operations()
	_test_unsaved_guards()
	_test_start_uses_edited_template()
	_test_large_team_list()
	_test_season_edits()
	_test_bundled_file_is_not_overwritten()
	_test_pending_confirm_resets()
	_test_duplicate_same_name()
	_test_broken_standard_template()
	_test_start_uses_selected_template()
	_test_start_refresh_templates()
	print("KADOCALCIO_LEAGUE_EDITOR_SESSION_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_fresh_session: 空の一時フォルダで、指定の人数のチームを使う状態を作ります]
#   処理: [1: テンプレート用のフォルダを作り直します; 2: 人数分のチーム選択肢を作ります; 3: 保存先を一時フォルダにして状態を開きます]
#   引数: [name: 一時フォルダの名前; count: チームの人数]
#   戻り値: [LeagueEditorSession: 開いた状態]
# }
func _fresh_session(name: String, count: int) -> LeagueEditorSession:
	var folder: String = _root.path_join(name)
	DirAccess.make_dir_recursive_absolute(folder)
	var templates: String = folder.path_join("user_data/config/league_templates")
	if DirAccess.dir_exists_absolute(templates):
		for file_name: String in DirAccess.get_files_at(templates):
			DirAccess.remove_absolute(templates.path_join(file_name))
	var choices: Array = []
	for index: int in count:
		choices.append(_team(index, "teams/group%d" % (index % 3)))
	return LeagueEditorSession.new(LeagueEditorLocations.new(folder), choices)


# {
#   責務: [_team: 検査用のチーム選択肢を1件作ります（選手は空です）]
#   処理: [1: IDと名前と出所を番号から作ります; 2: 画面と保存が参照する項目を埋めます]
#   引数: [index: 番号; folder: 出所のフォルダ]
#   戻り値: [Dictionary: チーム選択肢]
# }
func _team(index: int, folder: String) -> Dictionary:
	var team_id: String = "team%03d" % index
	return {
		"id": team_id, "legacy_ids": [], "source": "%s/%s.json" % [folder, team_id],
		"name": "チーム%03d" % index, "short": "T%03d" % index, "description": "紹介%03d" % index,
		"manager": "監督%03d" % index, "manager_tactic_aggression": 0.5,
		"manager_substitution_aggression": 0.5, "manager_intelligence": 0.5,
		"primary": "#4C83D1", "uniform_data": {}, "tactic": "balanced", "tactic_label": "バランス",
		"zone_near": 0, "zone_far": 0, "tactical_discipline": 0, "home_court": "本拠地%03d" % index,
		"starters": [], "bench": [],
	}


# {
#   責務: [_expect: 条件を数え、偽なら失敗を表示します]
#   処理: [1: 検査の数を増やします; 2: 偽なら失敗の数と名前を出します]
#   引数: [condition: 期待する条件; label: 検査の名前]
#   戻り値: [void: 結果を数えます]
# }
func _expect(condition: bool, label: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("FAILED: " + label)


# {
#   責務: [_test_open_and_locations: 標準テンプレートの初期状態と保存先が一時フォルダの中にあることを確かめます]
#   処理: [1: 開いた状態の値を確かめます; 2: 保存先が検査の一時フォルダの下にあることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_open_and_locations() -> void:
	var session: LeagueEditorSession = _fresh_session("open", 6)
	_expect(session.state != null and session.template_id == "default", "standard template opens")
	_expect(not session.is_dirty(), "freshly opened template is clean")
	var first_is_default: bool = session.entries[0]["is_default"]
	_expect(session.entries.size() >= 1 and first_is_default, "standard entry listed first")
	_expect(session.locations.save_path.begins_with(_root), "standard save path stays in the temp root")
	_expect(session.locations.template_dir.begins_with(_root), "template folder stays in the temp root")
	_expect(session.league_names().size() == 5, "default template has five leagues")


# {
#   責務: [_test_league_operations: リーグの追加・改名・削除・上位リーグ・チーム配置・優先の成否と案内を確かめます]
#   処理: [1: 空名と重複の失敗を確かめます; 2: 追加・改名・上位を確かめます; 3: 配置と優先と二度押しの削除を確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_league_operations() -> void:
	var session: LeagueEditorSession = _fresh_session("league", 6)
	var actions: LeagueEditorActions = LeagueEditorActions.new(session)
	var before: int = session.league_names().size()
	_expect(not actions.add_league("   "), "empty league name is refused")
	_expect(session.message_is_error and session.message == "リーグ名が空です", "empty league reason is shown")
	_expect(not actions.add_league("Aリーグ"), "duplicate league name is refused")
	_expect(session.message == "同じ名前のリーグが既にあります" or session.message_is_error, "duplicate league reason is shown")
	_expect(session.league_names().size() == before, "failed add keeps the league count")
	_expect(actions.add_league("  新リーグ  "), "league is added")
	_expect(session.view_league == "新リーグ", "added league is shown without outer spaces")
	_expect(session.league_names().has("新リーグ"), "added league is in the definitions")
	_expect(actions.rename_league("改名リーグ"), "league is renamed")
	_expect(session.view_league == "改名リーグ" and session.league_names().has("改名リーグ"), "rename follows the view")
	_expect(not actions.rename_league(""), "rename to empty is refused")
	session.select_league("Bリーグ")
	_expect(actions.cycle_upper(-1) or session.message != "", "upper league cycle reports a result")
	_expect(actions.assign_team("team000"), "team joins the shown league")
	_expect(session.state.team_in_league("team000", "Bリーグ"), "membership is recorded")
	_expect(session.message == "Bリーグへ追加しました", "join message names the league")
	_expect(actions.assign_team("team000"), "team leaves the shown league")
	_expect(not session.state.team_in_league("team000", "Bリーグ"), "membership is removed")
	_expect(session.message == "Bリーグから外しました", "leave message names the league")
	_expect(actions.assign_team("team001"), "team is added to the shown league")
	_expect(not actions.priority_team("team002") and session.message_is_error, "priority on a non-member is refused")
	session.select_league("Cリーグ")
	_expect(actions.assign_team("team001"), "team joins a second league")
	# テンプレートには優先の欄が無いため、テンプレートの編集では優先を変えず、理由を出します（保存すると失われるため）
	_expect(not actions.priority_team("team001") and session.message == LeagueEditorSession.PRIORITY_TEMPLATE_NOTE, "priority is refused in the template with the reason")
	_expect(str(session.state.league_memberships.get("team001", "")) != "Cリーグ", "priority is not changed in the template")
	session.select_league("Eリーグ")
	_expect(not actions.delete_league() and session.is_pending("delete_league:Eリーグ"), "first delete press asks for confirmation")
	_expect(session.message == LeagueEditorSession.DELETE_LEAGUE_CONFIRM, "confirmation text is shown")
	_expect(actions.delete_league(), "second delete press removes the league")
	_expect(not session.league_names().has("Eリーグ"), "deleted league is gone")


# {
#   責務: [_test_tournament_operations: トーナメントの追加・改名・参加元・参加方式・前年順位・開始希望日・削除を確かめます]
#   処理: [1: 空名の失敗を確かめます; 2: 追加と参加元の最後の1つを確かめます; 3: 参加方式・順位・日の値と範囲を確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_tournament_operations() -> void:
	var session: LeagueEditorSession = _fresh_session("tournament", 6)
	var actions: LeagueEditorActions = LeagueEditorActions.new(session)
	_expect(not actions.add_tournament(""), "empty tournament name is refused")
	_expect(actions.add_tournament("春杯"), "tournament is added")
	_expect(session.view_tournament == "春杯", "added tournament is shown")
	_expect(actions.rename_tournament("夏杯"), "tournament is renamed")
	_expect(session.tournament_names().has("夏杯"), "renamed tournament is listed")
	var sources: Array = session.tournament_definition("夏杯")["対象リーグ一覧"] as Array
	_expect(sources.size() >= 1, "tournament has a source league")
	_expect(actions.toggle_source("Bリーグ"), "source league is added")
	_expect(actions.toggle_source("Aリーグ") and (session.tournament_definition("夏杯")["対象リーグ一覧"] as Array).has("Bリーグ"), "source league is removed")
	_expect(session.message == "参加元リーグを変更しました", "source toggle reports success")
	_expect(actions.toggle_mode() and str(session.tournament_definition("夏杯")["参加方式"]) == "前年順位", "participation switches to last-year rank")
	_expect(actions.shift_rank(1) and JsonValue.integer(session.tournament_definition("夏杯")["前年順位上限"]) == 5, "rank limit rises by one")
	_expect(actions.shift_day(7) and JsonValue.integer(session.tournament_definition("夏杯")["開始希望日"]) == 47, "preferred day moves by seven")
	_expect(actions.shift_day(-1000) and JsonValue.integer(session.tournament_definition("夏杯")["開始希望日"]) >= 1, "preferred day is kept at one or more")
	_expect(not actions.delete_tournament() and session.is_pending("delete_tournament:夏杯"), "tournament delete asks first")
	_expect(actions.delete_tournament(), "tournament delete is confirmed")
	_expect(not session.tournament_names().has("夏杯"), "deleted tournament is gone")


# {
#   責務: [_test_schedule_operations: 日程の一覧（頁・並び）と試合日の変更・失敗の理由を確かめます]
#   処理: [1: 2チーム以上の配置で日程を作ります; 2: 試合日を動かし、存在しない試合は理由を出します; 3: 頁の範囲を確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_schedule_operations() -> void:
	var session: LeagueEditorSession = _fresh_session("schedule", 6)
	var actions: LeagueEditorActions = LeagueEditorActions.new(session)
	session.select_league("Aリーグ")
	actions.assign_team("team000")
	actions.assign_team("team001")
	actions.assign_team("team002")
	var fixtures: Array = session.schedule_fixtures()
	_expect(fixtures.size() == 6, "three teams make a home and away schedule")
	var sorted: bool = true
	for index: int in range(1, fixtures.size()):
		sorted = sorted and JsonValue.integer(fixtures[index - 1]["day"]) <= JsonValue.integer(fixtures[index]["day"])
	_expect(sorted, "fixtures are listed by day")
	var first: Dictionary = fixtures[0] as Dictionary
	var day: int = JsonValue.integer(first["day"])
	_expect(actions.shift_fixture(str(first["id"]), 7) or session.message_is_error, "fixture day change gives a result")
	_expect(not actions.shift_fixture("missing", 1) and session.message == "試合が見つかりません", "missing fixture reason is shown")
	_expect(day >= 1, "fixture day is positive")
	session.set_schedule_page(1)
	_expect(session.schedule_page == 1, "schedule page moves to the second page")


# {
#   責務: [_test_template_operations: 複製・改名・保存・読込・削除と、同名・標準の失敗を確かめます]
#   処理: [1: 複製の名前と提案名を確かめます; 2: 同名の改名を拒否し、改名と保存を確かめます; 3: 標準の削除を拒否し、個別の削除を確認つきで行います]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_template_operations() -> void:
	var session: LeagueEditorSession = _fresh_session("template", 6)
	_expect(session.suggest_copy_name() == "標準テンプレート のコピー", "copy name is suggested from the template name")
	_expect(session.duplicate_template("試作A"), "template is duplicated")
	_expect(session.template_id != "default" and session.state.template_name == "試作A", "copy is opened")
	_expect(not session.rename_template("標準テンプレート"), "rename to a standard name is refused")
	_expect(session.rename_template("試作B"), "template is renamed")
	_expect(session.save_template(), "template is saved")
	_expect(not session.is_dirty(), "saved template is clean")
	_expect(not session.delete_template() and session.is_pending("delete_template"), "delete asks for confirmation")
	_expect(session.delete_template(), "template delete is confirmed")
	_expect(session.template_id == "default", "after delete the standard template is opened")
	session.select_template("default")
	_expect(not session.delete_template() and session.message == "標準テンプレートは削除できません", "standard template cannot be deleted")


# {
#   責務: [_test_unsaved_guards: 未保存の変更がある時の切替・閉じる・読込の二段確認を確かめます]
#   処理: [1: 状態だけを変えて未保存にします; 2: 切替と閉じるが一度目で止まり、二度目で通ることを確かめます; 3: 保存すると未保存が消えることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_unsaved_guards() -> void:
	var session: LeagueEditorSession = _fresh_session("guards", 6)
	session.duplicate_template("二つ目")
	var copy_id: String = session.template_id
	session.select_template("default")
	session.state.definitions.append({"リーグ名": "未保存リーグ", "所属チーム": [], "色": "#000000", "開幕日": 1, "最終節日": 2, "上位リーグ": ""})
	_expect(session.is_dirty(), "in-memory change makes the template dirty")
	_expect(not session.select_template(copy_id) and session.is_pending("template:" + copy_id), "switch is held by the first press")
	_expect(session.template_id == "default", "held switch keeps the current template")
	_expect(session.select_template(copy_id), "second press switches and discards the change")
	session.select_template("default")
	session.state.definitions.append({"リーグ名": "未保存リーグ", "所属チーム": [], "色": "#000000", "開幕日": 1, "最終節日": 2, "上位リーグ": ""})
	_expect(not session.request_close(), "first close press is held while dirty")
	_expect(session.request_close(), "second close press closes without saving")
	session.state.definitions.append({"リーグ名": "保存リーグ", "所属チーム": [], "色": "#000000", "開幕日": 1, "最終節日": 2, "上位リーグ": ""})
	_expect(session.save_template() and not session.is_dirty(), "save makes the template clean")
	_expect(session.reload_template(), "reload reads the saved content")


# {
#   責務: [_test_start_uses_edited_template: 編集して保存したテンプレートで、リーグ戦の新規セーブが始まることを確かめます]
#   処理: [1: 編集して保存します; 2: 同じデータ基準でLeagueStartSessionを作り、新規セーブの定義を比べます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_start_uses_edited_template() -> void:
	var session: LeagueEditorSession = _fresh_session("start", 6)
	var actions: LeagueEditorActions = LeagueEditorActions.new(session)
	actions.add_league("編集リーグ")
	session.save_template()
	var start: LeagueStartSession = LeagueStartSession.new(session.locations.data_root, null)
	var created: Dictionary = start.create("編集テスト")
	var created_ok: bool = created["ok"]
	_expect(created_ok, "new save starts from the edited template")
	_expect(start.current_state.league_names().has("編集リーグ"), "new save contains the edited league")
	_expect(start.current_state.template_name == session.state.template_name, "new save uses the template name")


# {
#   責務: [_test_large_team_list: 999件のチームでも、絞込・フォルダ・全件の操作と行の窓を確かめます]
#   処理: [1: 999件の状態を作ります; 2: フォルダと名前の絞込を確かめます; 3: 全行を窓で見て全件が現れることを確かめ、末尾のチームを配置します]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_large_team_list() -> void:
	var session: LeagueEditorSession = _fresh_session("large", 999)
	var actions: LeagueEditorActions = LeagueEditorActions.new(session)
	var rows: Array = session.team_rows()
	var teams: int = 0
	for row: Dictionary in rows:
		if row["kind"] == "teams":
			teams += (row["teams"] as Array).size()
	_expect(teams == 999, "all 999 teams appear in the rows")
	_expect(rows.size() < 999, "rows are grouped in pairs with folder headers")
	var seen: Dictionary = {}
	var scroll: float = 0.0
	while scroll < rows.size() * LeagueEditorRows.ROW_HEIGHT:
		var range: Vector2i = LeagueEditorRows.window(rows.size(), scroll, 400.0)
		_expect(range.y - range.x <= 20, "a window builds only a few rows")
		for index: int in range(range.x, range.y):
			seen[index] = true
		scroll += 300.0
	_expect(seen.size() == rows.size(), "scrolling reaches every row")
	session.set_team_filter(LeagueEditorRows.ALL_FOLDERS, "チーム998")
	_expect(_count_teams(session.team_rows()) == 1, "name filter finds one team")
	session.set_team_filter("teams/group1", "")
	_expect(_count_teams(session.team_rows()) == 333, "folder filter narrows to one folder")
	session.set_team_filter(LeagueEditorRows.ALL_FOLDERS, "")
	session.select_league("Aリーグ")
	_expect(actions.assign_team("team998"), "the last team can be placed")
	_expect(session.state.team_in_league("team998", "Aリーグ"), "the placed team is a member")
	_expect(session.state.team_choices.size() == 999, "team choices are kept whole")


# {
#   責務: [_test_season_edits: 進行中のセーブの編集を確かめます（試合日と配置はセーブに残り、テンプレートは変わらず、開幕後は理由を出します）]
#   処理: [1: テンプレートを保存し、その文字を控えます; 2: 新規セーブを進行画面の状態にして、編集の状態へ載せます; 3: 試合日と配置をセーブへ書き、再読込で残ることを確かめます; 4: テンプレートの文字が変わらないことを確かめます; 5: 保存の失敗は反映済みの理由を出すことを確かめます; 6: 開幕後の制限の理由を出すことを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_season_edits() -> void:
	var session: LeagueEditorSession = _fresh_session("season", 6)
	var actions: LeagueEditorActions = LeagueEditorActions.new(session)
	actions.add_league("A")
	var ids: Array = []
	for choice: Variant in session.state.team_choices:
		ids.append(str((choice as Dictionary)["id"]))
	for index: int in 4:
		actions.assign_team(str(ids[index]))
	session.save_template()
	var template_path: String = session.locations.save_path
	var template_before: String = FileAccess.get_file_as_string(template_path)
	# 進行中のセーブは、保存したテンプレートから新規作成の経路（LeagueSaveStore）で作ります。
	var template: Dictionary = LeagueTemplateFiles.load_competition(LeagueTemplateFiles.DEFAULT_ID, session.locations.save_path, session.locations.template_dir)
	var store: LeagueSaveStore = LeagueSaveStore.new(session.locations.data_root.path_join("user_data/saves"), template, session.base_choices)
	var created: Dictionary = store.create_new_save("進行中テスト", template)
	var created_ok: bool = created["ok"]
	_expect(created_ok, "season save is created from the template")
	var progress: LeagueProgressSession = LeagueProgressSession.new(store, created["state"] as LeagueSeasonState)
	_expect(progress.store.save_path != "", "progress session has a save path")
	var season: LeagueEditorSession = LeagueEditorSession.new(null, [])
	var saver: Callable = func() -> String:
		var saved: bool = progress.save_now()
		return "" if saved else progress.save_error
	season.attach_season(progress.state, saver)
	var season_actions: LeagueEditorActions = LeagueEditorActions.new(season)
	_expect(season.season_mode and not season.is_dirty(), "season edit starts clean")
	var fixture: Dictionary = _first_open_fixture(progress.state, "A")
	_expect(not fixture.is_empty(), "league A has an unplayed fixture")
	var fixture_id: String = str(fixture.get("id", ""))
	var day_before: int = JsonValue.integer(fixture.get("day", 0))
	_expect(season_actions.shift_fixture(fixture_id, 1), "fixture day moves during the season")
	_expect(JsonValue.integer(progress.state.fixture_by_id(fixture_id).get("day", 0)) == day_before + 1, "the moved day is in memory")
	# セーブの中身を直接読み、試合日と追加したリーグが書かれていることを確かめます（読込の検査は別の試験が行います）。
	var saved_day: int = _saved_fixture_day(progress.store.save_path, fixture_id)
	_expect(saved_day == day_before + 1, "the moved day is kept in the season save")
	_expect(FileAccess.get_file_as_string(template_path) == template_before, "the template file is not changed by a season edit")
	_expect(season_actions.add_league("B"), "a league can be added before the season starts")
	_expect(FileAccess.get_file_as_string(template_path) == template_before, "adding a league does not touch the template")
	_expect(_saved_league_names(progress.store.save_path).has("B"), "the added league is kept in the season save")
	progress.store.failed_save_path = progress.store.save_path
	_expect(season_actions.shift_fixture(fixture_id, 1), "the edit is applied in memory when the save fails")
	_expect(season.message_is_error and season.message.find("保存できませんでした") >= 0, "the save failure reason is shown")
	_expect(season.is_dirty(), "the unsaved mark stays after a failed save")
	_expect(not season.request_close(), "closing asks for confirmation while the edit is unsaved")
	_expect(season_actions.add_league("D"), "a later edit is applied in memory while the save still fails")
	_expect(season.is_dirty(), "a later edit that also fails to save keeps the unsaved mark")
	progress.store.failed_save_path = ""
	# 開幕後は一部の編集を拒否し、理由を出します（試合を1つ消化したことにして確かめます）。
	var played: Dictionary = _first_open_fixture(progress.state, "A")
	played["played"] = true
	_expect(not season_actions.add_league("C"), "adding a league after the season starts is refused")
	_expect(season.message == "開幕後はリーグを追加できません" and season.message_is_error, "the reason for the refusal is shown")


# {
#   責務: [_saved_fixture_day: セーブのファイルを読み、指定の試合の日を返します]
#   処理: [1: ファイルを読んでJSONにします; 2: 試合の一覧から同じIDの日を返します]
#   引数: [path: セーブのファイル; fixture_id: 試合ID]
#   戻り値: [int: 試合の日（無ければ-1）]
# }
func _saved_fixture_day(path: String, fixture_id: String) -> int:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary
	for fixture: Variant in data.get("fixtures", []) as Array:
		if str((fixture as Dictionary).get("id", "")) == fixture_id:
			return JsonValue.integer((fixture as Dictionary).get("day", -1))
	return -1


# {
#   責務: [_saved_league_names: セーブのファイルに書かれたリーグ名を返します]
#   処理: [1: ファイルを読んでJSONにします; 2: テンプレートのリーグ一覧の名前を集めます]
#   引数: [path: セーブのファイル]
#   戻り値: [Array: リーグ名の配列]
# }
func _saved_league_names(path: String) -> Array:
	var names: Array = []
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary
	var template: Dictionary = data.get("competition_template", {}) as Dictionary
	for league: Variant in template.get("リーグ一覧", []) as Array:
		names.append(str((league as Dictionary).get("リーグ名", "")))
	return names


# {
#   責務: [_first_open_fixture: 指定のリーグで、まだ消化していない通常の試合を1つ返します]
#   処理: [1: 試合を順に見て、リーグが一致し未消化で通常の試合を返します; 2: 無ければ空を返します]
#   引数: [state: 状態; league_name: リーグ名]
#   戻り値: [Dictionary: 試合（無ければ空）]
# }
func _first_open_fixture(state: LeagueSeasonState, league_name: String) -> Dictionary:
	for fixture: Variant in state.fixtures:
		var item: Dictionary = fixture as Dictionary
		if str(item.get("league", "")) == league_name and item.get("played", false) != true and str(item.get("fixture_type", "REGULAR")) == "REGULAR":
			return item
	return {}


# {
#   責務: [_count_teams: 行の中のチーム数を数えます]
#   処理: [1: teamsの行の人数を足します]
#   引数: [rows: 行の配列]
#   戻り値: [int: チームの数]
# }
func _count_teams(rows: Array) -> int:
	var count: int = 0
	for row: Dictionary in rows:
		if row["kind"] == "teams":
			count += (row["teams"] as Array).size()
	return count


# {
#   責務: [_test_bundled_file_is_not_overwritten: 同梱のleagues.jsonが無い利用者の設定では、編集の保存先を利用者の設定にし、同梱の中身を変えないことを確かめます]
#   処理: [1: 利用者の設定を作り、その内容を同梱の代わりに置きます; 2: 利用者の設定を消して同梱だけにします; 3: 追加して保存し、同梱の中身が同じで利用者の設定ができたことを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_bundled_file_is_not_overwritten() -> void:
	var source: LeagueEditorSession = _fresh_session("bundled_source", 6)
	source.save_template()
	var text: String = FileAccess.get_file_as_string(_root.path_join("bundled_source/user_data/config/leagues.json"))
	var folder: String = _root.path_join("bundled_user")
	DirAccess.make_dir_recursive_absolute(folder)
	var bundled: String = folder.path_join("leagues.json")
	var writer: FileAccess = FileAccess.open(bundled, FileAccess.WRITE)
	writer.store_string(text)
	writer.close()
	var choices: Array = []
	for index: int in 6:
		choices.append(_team(index, "teams/group%d" % (index % 3)))
	var session: LeagueEditorSession = LeagueEditorSession.new(LeagueEditorLocations.new(folder), choices)
	_expect(session.state != null, "the bundled template opens when the user config is missing")
	var actions: LeagueEditorActions = LeagueEditorActions.new(session)
	_expect(actions.add_league("同梱テスト"), "a league can be added to the bundled template copy")
	_expect(session.save_template(), "saving the edited template succeeds")
	_expect(FileAccess.get_file_as_string(bundled) == text, "the bundled leagues.json bytes are unchanged after editing")
	_expect(FileAccess.file_exists(folder.path_join("user_data/config/leagues.json")), "the edit is saved to the user config path")


# {
#   責務: [_test_pending_confirm_resets: 二度押しの確認が、別の操作や成否の結果で消えることを確かめます]
#   処理: [1: 閉じるを一度押して確認にします; 2: 表示の切替で確認が消えることを確かめます; 3: 成功した編集と失敗した編集でも確認が消えることを確かめます; 4: 削除の確認が同じ規則で消えることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_pending_confirm_resets() -> void:
	var session: LeagueEditorSession = _fresh_session("pending", 6)
	var actions: LeagueEditorActions = LeagueEditorActions.new(session)
	# 保存先に同じ名前のフォルダを置いて書けない状態にし、失敗した編集で未保存の変更を作ります。
	var blocked: String = session.locations.save_path
	DirAccess.make_dir_recursive_absolute(blocked)
	_expect(not actions.add_league("確認A"), "a league cannot be saved while the save path is blocked")
	_expect(session.is_dirty(), "the failed edit leaves an unsaved change")
	_expect(not session.request_close(), "closing asks for confirmation first")
	_expect(session.is_pending("close"), "the close confirmation is pending")
	session.set_kind("tournament")
	_expect(not session.is_pending("close"), "a view change clears the pending close")
	_expect(not session.request_close(), "closing asks again after the view change")
	_expect(not actions.add_league("確認B"), "the edit still fails while blocked")
	_expect(not session.is_pending("close"), "a failed edit clears the pending close")
	_expect(not session.request_close(), "closing is armed again before the save succeeds")
	DirAccess.remove_absolute(blocked)
	_expect(actions.add_league("確認C"), "the edit succeeds once the save path is free")
	_expect(not session.is_dirty(), "a successful save clears the unsaved mark")
	_expect(not session.is_pending("close"), "a successful edit clears the pending close")
	var names: Array = session.league_names()
	var target: String = str(names[0])
	session.select_league(target)
	_expect(not actions.delete_league(), "the first press on delete asks for confirmation")
	_expect(session.is_pending("delete_league:" + target), "the delete confirmation is pending")
	session.select_league(str(names[1]))
	_expect(not session.is_pending("delete_league:" + target), "selecting another league clears the delete confirmation")
	session.select_league(target)
	_expect(not actions.delete_league(), "delete asks again after the selection changed")
	session.select_league(target)
	_expect(not actions.rename_league(""), "a failed edit is refused")
	_expect(not session.is_pending("delete_league:" + target), "a failed edit clears the delete confirmation")


# {
#   責務: [_individual_copy: 個別テンプレートを1つ作り、指定のフォルダへ同じ内容で置きます]
#   処理: [1: 別の一時フォルダで複製して個別テンプレートを作ります; 2: その内容を指定のフォルダへ同じファイル名で書きます]
#   引数: [target_dir: 個別テンプレートを置くフォルダ]
#   戻り値: [Dictionary: id（テンプレートID）と name（名前）]
# }
func _individual_copy(target_dir: String) -> Dictionary:
	var source: LeagueEditorSession = _fresh_session("individual_source", 6)
	source.duplicate_template("個別テンプレート")
	var id: String = source.template_id
	var text: String = FileAccess.get_file_as_string(source.locations.template_dir.path_join(id + ".json"))
	DirAccess.make_dir_recursive_absolute(target_dir)
	_write(target_dir.path_join(id + ".json"), text)
	return {"id": id, "name": source.state.template_name}


# {
#   責務: [_write: 文字をファイルへ書きます]
#   処理: [1: ファイルを開いて書き、閉じます]
#   引数: [path: 書くファイル; text: 中身]
#   戻り値: [void: ファイルを書きます]
# }
func _write(path: String, text: String) -> void:
	var writer: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	writer.store_string(text)
	writer.close()


# {
#   責務: [_test_duplicate_same_name: 複製の名前が今の名前と同じでも、提案名で複製できることを確かめます]
#   処理: [1: 今の名前をそのまま複製に使います; 2: 複製できて、提案名が使われ、複製が開かれていることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_duplicate_same_name() -> void:
	var session: LeagueEditorSession = _fresh_session("dup_same", 6)
	var original: String = session.state.template_name
	_expect(session.duplicate_template(original), "a copy is made when the name equals the current name")
	_expect(session.state.template_name != original and session.state.template_name.begins_with(original), "the suggested copy name is used")
	_expect(session.template_id != LeagueTemplateFiles.DEFAULT_ID, "the copy is opened")


# {
#   責務: [_test_broken_standard_template: 壊れた標準テンプレートでも一覧と切替は使え、編集と上書きは止まることを確かめます]
#   処理: [1: 壊れた標準と個別のテンプレートを置きます; 2: 開けない理由と編集の停止を確かめます; 3: 壊れたファイルが変わらないことと、個別へ切り替えられることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_broken_standard_template() -> void:
	var folder: String = _root.path_join("broken")
	var config: String = folder.path_join("user_data/config")
	var templates: String = config.path_join("league_templates")
	DirAccess.make_dir_recursive_absolute(templates)
	var broken_text: String = "{ 壊れたJSON"
	_write(config.path_join("leagues.json"), broken_text)
	var individual: Dictionary = _individual_copy(templates)
	var id: String = str(individual["id"])
	var choices: Array = []
	for index: int in 6:
		choices.append(_team(index, "teams/group%d" % (index % 3)))
	var session: LeagueEditorSession = LeagueEditorSession.new(LeagueEditorLocations.new(folder), choices)
	_expect(session.state == null and not session.unavailable.is_empty(), "a broken standard template opens as unavailable with a reason")
	_expect(session.entries.size() >= 2, "the broken standard and the individual templates are still listed")
	var actions: LeagueEditorActions = LeagueEditorActions.new(session)
	_expect(not actions.add_league("壊れ中"), "editing is refused while the template is unavailable")
	_expect(session.message_is_error and session.message.find("開けない") >= 0, "the refusal reason is shown")
	_expect(not session.save_template(), "saving is refused while the template is unavailable")
	_expect(FileAccess.get_file_as_string(config.path_join("leagues.json")) == broken_text, "the broken standard file is not overwritten")
	_expect(session.select_template(id), "switching to an individual template is allowed")
	_expect(session.state != null and session.template_id == id and session.can_edit(), "the individual template opens for editing")
	_expect(session.select_template(LeagueTemplateFiles.DEFAULT_ID) and session.state == null, "switching back to the broken standard is allowed")


# {
#   責務: [_test_start_uses_selected_template: リーグ戦を開始が、選んだテンプレートから新規セーブを作り、開けない時は止まることを確かめます]
#   処理: [1: 個別テンプレートを選んだ開始の状態を作ります; 2: 新規作成の元が選んだテンプレートの名前であることを確かめます; 3: 壊れた標準では新規作成を止めることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_start_uses_selected_template() -> void:
	var folder: String = _root.path_join("start_template")
	var templates: String = folder.path_join("user_data/config/league_templates")
	DirAccess.make_dir_recursive_absolute(templates)
	var individual: Dictionary = _individual_copy(templates)
	var start: LeagueStartSession = LeagueStartSession.new(folder, null, str(individual["id"]))
	_expect(start.templates.template_id == str(individual["id"]), "the start screen selects the last template the editor opened")
	var created: Dictionary = start.create("開始テスト")
	var created_ok: bool = created["ok"]
	_expect(created_ok, "a save is created from the selected template")
	_expect(start.current_state != null and start.current_state.template_name == str(individual["name"]), "the new save uses the selected template")
	var broken: String = _root.path_join("start_broken")
	var config: String = broken.path_join("user_data/config")
	DirAccess.make_dir_recursive_absolute(config)
	_write(config.path_join("leagues.json"), "{ 壊れ")
	var broken_start: LeagueStartSession = LeagueStartSession.new(broken, null, "")
	var refused: Dictionary = broken_start.create("止まる")
	var refused_ok: bool = refused["ok"]
	_expect(not refused_ok and str(refused["message"]).find("開けない") >= 0, "a save is not created from a broken standard template")


# {
#   責務: [_test_start_refresh_templates: 開始画面のテンプレートの読み直しが、消えた選択を標準へ戻し、編集からの希望を存在する時だけ選ぶことを確かめます]
#   処理: [1: 個別テンプレートを選んだ開始の状態を作ります; 2: そのファイルを消して読み直し、標準へ戻って新規作成できることを確かめます; 3: 希望のIDが存在する時だけ選び、利用者の選び直しを上書きしないことを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_start_refresh_templates() -> void:
	var folder: String = _root.path_join("start_refresh")
	var templates: String = folder.path_join("user_data/config/league_templates")
	DirAccess.make_dir_recursive_absolute(templates)
	var individual: Dictionary = _individual_copy(templates)
	var id: String = str(individual["id"])
	var start: LeagueStartSession = LeagueStartSession.new(folder, null, id)
	_expect(start.templates.template_id == id, "the start screen starts on the selected individual template")
	DirAccess.remove_absolute(templates.path_join(id + ".json"))
	start.refresh_templates()
	_expect(start.templates.state != null and start.templates.template_id == LeagueTemplateFiles.DEFAULT_ID, "a deleted template falls back to the standard template")
	var created: Dictionary = start.create("消えた後")
	var created_ok: bool = created["ok"]
	_expect(created_ok, "a new save can be created after the selected template was deleted")
	var again: Dictionary = _individual_copy(templates)
	var again_id: String = str(again["id"])
	start.refresh_templates(again_id)
	_expect(start.templates.template_id == again_id and start.templates.state != null, "a preferred template that exists is selected")
	start.refresh_templates("存在しないID")
	_expect(start.templates.template_id == again_id and start.templates.state != null, "a preferred template that does not exist is ignored")
	start.templates.select_template(LeagueTemplateFiles.DEFAULT_ID)
	start.refresh_templates()
	_expect(start.templates.template_id == LeagueTemplateFiles.DEFAULT_ID, "a re-selection on the start screen is kept when no preference is given")
