extends SceneTree
## リーグ編集画面の表示の検査です。表示・操作・未保存の確認・999件の窓・1280x720と小さい画面での重なりを、一時フォルダだけで確かめます。

var _failures: int = 0
var _assertions: int = 0
var _root: String = ""
var _holder: Control = null


# {
#   責務: [_initialize: 引数の一時フォルダを受け取り、画面の検査を順に実行して終了します]
#   処理: [1: --data-rootを読みます; 2: 表示・操作・未保存・999件・画面の大きさの検査を順に待ちながら行います; 3: 件数を表示して終了します]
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
	_root = args[at + 1].replace("\\", "/").path_join("editor_screen")
	DirAccess.make_dir_recursive_absolute(_root)
	_holder = Control.new()
	_holder.size = Vector2(1280, 720)
	root.add_child(_holder)
	await _test_basic_screen()
	await _test_unsaved_back()
	await _test_large_list()
	await _test_layout(Vector2(1280, 720))
	await _test_layout(Vector2(800, 600))
	await _test_fill_height()
	await _test_no_tournament()
	await _test_template_note()
	await _test_progress_edit_tab()
	await _test_progress_leave_after_edit()
	await _test_focus_restored()
	await _test_broken_template_screen()
	await _test_priority_note()
	await _test_single_line_labels()
	print("KADOCALCIO_LEAGUE_EDITOR_SCREEN_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_mount: 指定の状態で画面を作り、保持用の箱へ載せて描画させます]
#   処理: [1: 前の画面を外します; 2: 状態を渡して画面を作ります; 3: 数フレーム待って配置を確定させます]
#   引数: [session: 画面の状態]
#   戻り値: [GodotLeagueEditorView: 載せた画面]
# }
func _mount(session: LeagueEditorSession) -> GodotLeagueEditorView:
	for child: Node in _holder.get_children():
		_holder.remove_child(child)
		child.queue_free()
	var view: GodotLeagueEditorView = GodotLeagueEditorView.new()
	view.session = session
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_holder.add_child(view)
	await _settle()
	return view


# {
#   責務: [_settle: 描画と配置が確定するまでフレームを進めます]
#   処理: [1: 3フレーム待ちます]
#   引数: []
#   戻り値: [void: 待つだけです]
# }
func _settle() -> void:
	for index: int in 3:
		await process_frame


# {
#   責務: [_expect: 条件を数え、偽なら失敗を表示します]
#   処理: [1: 検査の数を増やします; 2: 偽なら失敗を出します]
#   引数: [condition: 期待する条件; label: 検査の名前]
#   戻り値: [void: 結果を数えます]
# }
func _expect(condition: bool, label: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("FAILED: " + label)


# {
#   責務: [_session: 一時フォルダの状態を、指定の人数のチームで作ります]
#   処理: [1: 保存先の一時フォルダを空にします; 2: チーム選択肢を作ります; 3: 状態を開きます]
#   引数: [name: 一時フォルダの名前; count: チームの人数]
#   戻り値: [LeagueEditorSession: 状態]
# }
func _session(name: String, count: int) -> LeagueEditorSession:
	var folder: String = _root.path_join(name)
	var templates: String = folder.path_join("user_data/config/league_templates")
	if DirAccess.dir_exists_absolute(templates):
		for file_name: String in DirAccess.get_files_at(templates):
			DirAccess.remove_absolute(templates.path_join(file_name))
	var choices: Array = []
	for index: int in count:
		var team_id: String = "team%03d" % index
		choices.append({
			"id": team_id, "legacy_ids": [], "source": "teams/group%d/%s.json" % [index % 4, team_id],
			"name": "チーム%03d　長い名前の確認用の文字列です" % index, "short": "T%03d" % index, "description": "紹介",
			"manager": "監督", "manager_tactic_aggression": 0.5, "manager_substitution_aggression": 0.5,
			"manager_intelligence": 0.5, "primary": "#4C83D1", "uniform_data": {}, "tactic": "balanced",
			"tactic_label": "バランス", "zone_near": 0, "zone_far": 0, "tactical_discipline": 0,
			"home_court": "本拠地", "starters": [], "bench": [],
		})
	return LeagueEditorSession.new(LeagueEditorLocations.new(folder), choices)


# {
#   責務: [_buttons: 画面の中のボタンを集めます]
#   処理: [1: 子を再帰的にたどり、ボタンを集めます]
#   引数: [node: 起点; out: 集める配列]
#   戻り値: [void: outへ追加します]
# }
func _buttons(node: Node, out: Array) -> void:
	for child: Node in node.get_children():
		if child is Button:
			out.append(child)
		_buttons(child, out)


# {
#   責務: [_inside_list: ボタンが999件の行の領域（窓で作り直される部分）の中かを返します]
#   処理: [1: 上へたどり、行の領域に当たれば真を返します]
#   引数: [node: 調べるボタン; list: 行の領域]
#   戻り値: [bool: 行の領域の中ならtrue]
# }
func _inside_list(node: Node, list: Node) -> bool:
	var current: Node = node
	while current != null:
		if current == list:
			return true
		current = current.get_parent()
	return false


# {
#   責務: [_test_basic_screen: 切替・フォーカス・エラーの案内・種類と表示の切替を確かめます]
#   処理: [1: 画面を作って初期の表示を確かめます; 2: 空名の追加で理由が出ることを確かめます; 3: トーナメントへ切り替えると表示が変わることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_basic_screen() -> void:
	var session: LeagueEditorSession = _session("basic", 6)
	var view: GodotLeagueEditorView = await _mount(session)
	_expect(view.body.league_panel.visible and view.body.team_panel.visible and not view.body.tournament_panel.visible, "league team view is the first screen")
	_expect(not view.body.schedule_panel.visible, "schedule is hidden in team view")
	view.focus_start()
	await _settle()
	_expect(view.template_bar.selector.has_focus(), "focus starts on the template list")
	view.body.league_panel.name_edit.text = " "
	view.body.league_panel._on_add()
	await _settle()
	_expect(view.message.text == "リーグ名が空です" and session.message_is_error, "empty league name reason is shown on screen")
	session.set_kind(LeagueEditorSession.KIND_TOURNAMENT)
	await _settle()
	_expect(view.body.tournament_panel.visible and not view.body.league_panel.visible, "tournament view replaces league view")
	session.set_kind(LeagueEditorSession.KIND_LEAGUE)
	session.set_mode(LeagueEditorSession.MODE_SCHEDULE)
	await _settle()
	_expect(view.body.schedule_panel.visible and not view.body.team_panel.visible, "schedule view replaces team view")


# {
#   責務: [_test_unsaved_back: 未保存の時のメニューへ戻る操作とEscの二段確認を確かめます]
#   処理: [1: 未保存の状態を作ります; 2: 戻るの一度目は出ず、二度目で出ることを確かめます; 3: Escで詳細を閉じてから戻ることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_unsaved_back() -> void:
	var session: LeagueEditorSession = _session("back", 6)
	var view: GodotLeagueEditorView = await _mount(session)
	var emitted: Array = [0]
	view.back_requested.connect(func() -> void: emitted[0] = JsonValue.integer(emitted[0]) + 1)
	session.state.definitions.append({"リーグ名": "未保存", "所属チーム": [], "色": "#000000", "開幕日": 1, "最終節日": 2, "上位リーグ": ""})
	session.say("変更", false)
	await _settle()
	_expect(view.heading.text.ends_with("●未保存"), "dirty state shows the unsaved mark")
	view._on_back()
	var held: int = emitted[0]
	_expect(held == 0, "first back press is held while dirty")
	view._on_back()
	var left: int = emitted[0]
	_expect(left == 1, "second back press leaves")
	session.open_detail("team001")
	await _settle()
	_expect(view.body.team_panel.detail_box.visible, "detail box opens")
	var escape: InputEventAction = InputEventAction.new()
	escape.action = "ui_cancel"
	escape.pressed = true
	view._unhandled_input(escape)
	await _settle()
	_expect(session.detail_team_id == "" and not view.body.team_panel.detail_box.visible, "escape closes the detail first")


# {
#   責務: [_test_large_list: 999件のチームで、作る行が窓の数だけで、キーと位置で全件に届くことを確かめます]
#   処理: [1: 999件の画面を作ります; 2: 作った行の数を確かめます; 3: 下へ送って別の行が作り直されることを確かめ、下キーの移動も確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_large_list() -> void:
	var session: LeagueEditorSession = _session("large", 999)
	var view: GodotLeagueEditorView = await _mount(session)
	var panel: LeagueEditorTeamPanel = view.body.team_panel
	var rows: int = session.team_rows().size()
	_expect(panel.content.custom_minimum_size.y == rows * LeagueEditorRows.ROW_HEIGHT, "list height covers every row")
	_expect(panel.content.get_child_count() > 0 and panel.content.get_child_count() <= 30, "only a window of rows is built")
	var first_count: int = panel.content.get_child_count()
	panel.scroll.scroll_vertical = int(rows * LeagueEditorRows.ROW_HEIGHT / 2.0)
	await _settle()
	_expect(panel.content.get_child_count() <= 30 and panel.content.get_child_count() > 0, "the window stays small after scrolling")
	_expect(panel._first > 0, "the window moves with the scroll position")
	var before: int = panel.scroll.scroll_vertical
	var down: InputEventKey = InputEventKey.new()
	down.keycode = KEY_DOWN
	down.pressed = true
	panel._on_list_input(down)
	await _settle()
	_expect(panel.scroll.scroll_vertical == before + LeagueEditorRows.ROW_HEIGHT, "down key moves the list by a row")
	_expect(first_count >= 1, "initial window is not empty")


# {
#   責務: [_test_fill_height: 1280x720で、チーム一覧が画面の下まで伸びることを確かめます]
#   処理: [1: 6チームの画面を1280x720で開きます; 2: チーム一覧の下端が画面の下端の近くまで届くことを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_fill_height() -> void:
	var session: LeagueEditorSession = _session("fill", 6)
	_holder.size = Vector2(1280, 720)
	var view: GodotLeagueEditorView = await _mount(session)
	_holder.size = Vector2(1280, 720)
	await _settle()
	var list_bottom: float = view.body.team_panel.scroll.get_global_rect().end.y
	var screen_bottom: float = _holder.global_position.y + 720.0
	_expect(list_bottom >= screen_bottom - 40.0, "the team list fills the rest of the 1280x720 screen (bottom %d)" % int(list_bottom))


# {
#   責務: [_test_no_tournament: トーナメントが無い時の案内と、効かないボタンの無効化を確かめます]
#   処理: [1: トーナメントを空にして画面を開きます; 2: 案内が出て名前変更・◀▶・日付・前年順位が無効なことを確かめます; 3: 名前を入れて新規追加すると案内が消え、ボタンが使えることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_no_tournament() -> void:
	var session: LeagueEditorSession = _session("notournament", 6)
	session.state.tournaments.clear()
	session.view_tournament = ""
	session.set_kind(LeagueEditorSession.KIND_TOURNAMENT)
	var view: GodotLeagueEditorView = await _mount(session)
	var panel: LeagueEditorTournamentPanel = view.body.tournament_panel
	_expect(panel.empty_label.visible and panel.empty_label.text.find("『新規追加』") >= 0, "a notice explains how to add a tournament")
	_expect(panel.rename_button.disabled, "rename is disabled without a tournament")
	var all_disabled: bool = true
	for button: Button in panel.cycle_buttons + panel.day_buttons + panel.rank_buttons:
		all_disabled = all_disabled and button.disabled
	_expect(all_disabled, "cycle, day and rank buttons are disabled without a tournament")
	_expect(panel.name_edit.editable, "the name field stays usable for adding")
	panel.name_edit.text = "大会A"
	panel._on_add()
	await _settle()
	_expect(not panel.empty_label.visible and not panel.rename_button.disabled, "adding a tournament enables the controls")
	_expect(session.view_tournament == "大会A", "the added tournament is shown")


# {
#   責務: [_test_template_note: テンプレートの日程で、試合日の変更が確認用だと明示されることを確かめます]
#   処理: [1: 日程の表示に切り替えます; 2: テンプレートでは注意の文が見えることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_template_note() -> void:
	var session: LeagueEditorSession = _session("note", 6)
	var view: GodotLeagueEditorView = await _mount(session)
	session.set_mode(LeagueEditorSession.MODE_SCHEDULE)
	await _settle()
	var note: Label = view.body.schedule_panel.template_note
	_expect(note.visible and note.text.find("テンプレートには保存されません") >= 0, "the template schedule says the change is not saved")


# {
#   責務: [_test_progress_edit_tab: 進行画面の『リーグ戦編集』で、テンプレートを変えずにセーブへ書き、計算中は隠すことを確かめます]
#   処理: [1: チームを配置したテンプレートから進行中のセーブを作ります; 2: 進行画面を開き、リーグ戦編集のタブがあることを確かめます; 3: 試合日の変更がセーブに残りテンプレートが変わらないことを確かめます; 4: オート中は本体を隠して案内を出すことを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_progress_edit_tab() -> void:
	var session: LeagueEditorSession = _session("progress_tab", 6)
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
	var template: Dictionary = LeagueTemplateFiles.load_competition(LeagueTemplateFiles.DEFAULT_ID, template_path, session.locations.template_dir)
	var store: LeagueSaveStore = LeagueSaveStore.new(session.locations.data_root.path_join("user_data/saves"), template, session.base_choices)
	var created: Dictionary = store.create_new_save("画面テスト", template)
	var created_ok: bool = created["ok"]
	_expect(created_ok, "a season save is created for the progress screen")
	var progress: LeagueProgressSession = LeagueProgressSession.new(store, created["state"] as LeagueSeasonState)
	var progress_view: GodotLeagueProgressView = GodotLeagueProgressView.new()
	progress_view.session = progress
	_holder.add_child(progress_view)
	await _settle()
	_expect(progress_view.tabs.get_tab_count() == 3 and progress_view.tabs.get_tab_title(2) == "リーグ戦編集", "the progress screen has the league edit tab")
	var tab: GodotLeagueProgressEditTab = progress_view.edit_tab
	_expect(tab.edit.state == progress.state and tab.edit.season_mode, "the tab edits the season state")
	var fixture: Dictionary = {}
	for item: Variant in progress.state.fixtures:
		var candidate: Dictionary = item as Dictionary
		if str(candidate.get("league", "")) == "A" and candidate.get("played", false) != true and str(candidate.get("fixture_type", "REGULAR")) == "REGULAR":
			fixture = candidate
			break
	_expect(not fixture.is_empty(), "the progress edit has an unplayed fixture to move")
	var moved: bool = LeagueEditorActions.new(tab.edit).shift_fixture(str(fixture.get("id", "")), 1)
	_expect(moved and not tab.edit.message_is_error, "the fixture day can be moved from the progress screen")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(store.save_path)) as Dictionary
	var saved_day: int = -1
	for saved: Variant in data.get("fixtures", []) as Array:
		if str((saved as Dictionary).get("id", "")) == str(fixture.get("id", "")):
			saved_day = JsonValue.integer((saved as Dictionary).get("day", -1))
	_expect(saved_day == JsonValue.integer(fixture.get("day", 0)), "the moved day is written to the season save")
	_expect(FileAccess.get_file_as_string(template_path) == template_before, "the template is not changed by the progress edit")
	progress.auto_running = true
	progress_view.refresh()
	await _settle()
	_expect(not tab.body.visible and tab.notice.visible, "the edit is hidden while auto progress runs")
	progress.auto_running = false
	progress_view.refresh()
	await _settle()
	_expect(tab.body.visible and not tab.notice.visible, "the edit comes back after auto progress stops")
	_holder.remove_child(progress_view)
	progress_view.queue_free()
	await _settle()


# {
#   責務: [_test_layout: 指定の大きさで、ボタンが重ならず、横にはみ出さないことを確かめます]
#   処理: [1: 箱の大きさを変えて描画させます; 2: 行の領域の外の表示中のボタンを集めます; 3: 互いの重なりと横のはみ出しを確かめます]
#   引数: [size: 画面の大きさ]
#   戻り値: [void: 検査結果を数えます]
# }
func _test_layout(size: Vector2) -> void:
	var session: LeagueEditorSession = _session("layout%d" % int(size.x), 40)
	session.state.definitions[0]["リーグ名"] = "とても長いリーグ名の確認用Aリーグ"
	_holder.size = size
	var view: GodotLeagueEditorView = await _mount(session)
	_holder.size = size
	await _settle()
	var buttons: Array = []
	_buttons(view, buttons)
	var visible_buttons: Array = []
	for button: Button in buttons:
		if button.is_visible_in_tree() and not _inside_list(button, view.body.team_panel.content):
			visible_buttons.append(button)
	var overlaps: int = 0
	for index: int in visible_buttons.size():
		var left: Button = visible_buttons[index]
		var rect: Rect2 = Rect2(left.global_position, left.size)
		for other_index: int in range(index + 1, visible_buttons.size()):
			var right: Button = visible_buttons[other_index]
			var other: Rect2 = Rect2(right.global_position, right.size)
			if rect.intersection(other).get_area() > 4.0:
				overlaps += 1
	_expect(overlaps == 0, "buttons do not overlap at %dx%d" % [int(size.x), int(size.y)])
	var limit: float = _holder.global_position.x + size.x + 1.0
	var overflow: int = 0
	for button: Button in visible_buttons:
		if button.global_position.x + button.size.x > limit:
			overflow += 1
	_expect(overflow == 0, "buttons stay inside the width at %dx%d" % [int(size.x), int(size.y)])
	_expect(view.heading.size.x <= size.x + 1.0, "the heading is kept inside the width at %dx%d" % [int(size.x), int(size.y)])


# {
#   責務: [_test_progress_leave_after_edit: 保存に失敗した後の編集で、もう一度の戻る操作が保存せず戻る確認に戻ることを確かめます]
#   処理: [1: 進行中のセーブを作って画面を開きます; 2: 保存を失敗させて戻るを押し、確認を出します; 3: 編集すると確認が消え、次の戻るは再び確認になることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_progress_leave_after_edit() -> void:
	var session: LeagueEditorSession = _session("progress_leave", 6)
	var actions: LeagueEditorActions = LeagueEditorActions.new(session)
	actions.add_league("A")
	session.save_template()
	var template: Dictionary = LeagueTemplateFiles.load_competition(LeagueTemplateFiles.DEFAULT_ID, session.locations.save_path, session.locations.template_dir)
	var store: LeagueSaveStore = LeagueSaveStore.new(session.locations.data_root.path_join("user_data/saves"), template, session.base_choices)
	var created: Dictionary = store.create_new_save("離脱テスト", template)
	var progress: LeagueProgressSession = LeagueProgressSession.new(store, created["state"] as LeagueSeasonState)
	var progress_view: GodotLeagueProgressView = GodotLeagueProgressView.new()
	progress_view.session = progress
	_holder.add_child(progress_view)
	await _settle()
	var leaves: Array[int] = [0]
	progress_view.back_requested.connect(func() -> void: leaves[0] = leaves[0] + 1)
	progress.store.failed_save_path = progress.store.save_path
	progress_view._on_back_pressed()
	_expect(leaves[0] == 0 and progress_view._leave_confirm, "a back press after a failed save asks for confirmation")
	var edit_actions: LeagueEditorActions = LeagueEditorActions.new(progress_view.edit_tab.edit)
	_expect(edit_actions.add_league("画面離脱"), "an edit in the progress tab is applied in memory")
	_expect(not progress_view._leave_confirm, "an edit clears the leave confirmation")
	progress_view._on_back_pressed()
	_expect(leaves[0] == 0 and progress_view._leave_confirm, "the back press after an edit asks again instead of leaving")
	progress.store.failed_save_path = ""
	_holder.remove_child(progress_view)
	progress_view.queue_free()


# {
#   責務: [_test_focus_restored: 行を作り直した後も、キーボードのフォーカスが同じ操作の部品へ戻ることを確かめます]
#   処理: [1: チームの追加ボタンにフォーカスを置きます; 2: 押して行が作り直された後のフォーカスを見ます; 3: 同じ操作の部品に戻っていることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_focus_restored() -> void:
	var session: LeagueEditorSession = _session("focus", 12)
	LeagueEditorActions.new(session).add_league("A")
	var view: GodotLeagueEditorView = await _mount(session)
	var buttons: Array = []
	_buttons(view, buttons)
	var target: Button = null
	for item: Variant in buttons:
		if str((item as Node).get_meta(LeagueEditorFocus.META_KEY, "")) == "team:team000:assign":
			target = item as Button
	_expect(target != null, "the first team row has a marked add button")
	if target == null:
		return
	target.grab_focus()
	await _settle()
	target.pressed.emit()
	await _settle()
	var owner: Control = view.get_viewport().gui_get_focus_owner()
	_expect(owner != null and str(owner.get_meta(LeagueEditorFocus.META_KEY, "")) == "team:team000:assign", "focus returns to the same team button after the rows are rebuilt")


# {
#   責務: [_test_broken_template_screen: 開けない標準テンプレートの画面が、一覧を出し、編集の操作を無効にし、落ちないことを確かめます]
#   処理: [1: 壊れた標準テンプレートを置いて画面を開きます; 2: 一覧に項目があり、保存と名前変更が無効なことを確かめます; 3: 理由が案内に出ることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_broken_template_screen() -> void:
	var folder: String = _root.path_join("broken_screen")
	var config: String = folder.path_join("user_data/config")
	DirAccess.make_dir_recursive_absolute(config)
	var writer: FileAccess = FileAccess.open(config.path_join("leagues.json"), FileAccess.WRITE)
	writer.store_string("{ 壊れ")
	writer.close()
	var session: LeagueEditorSession = LeagueEditorSession.new(LeagueEditorLocations.new(folder), [])
	var view: GodotLeagueEditorView = await _mount(session)
	_expect(view.template_bar.selector.item_count >= 1, "the unavailable template is still listed")
	var buttons: Array = []
	_buttons(view.template_bar, buttons)
	var save_disabled: bool = false
	for item: Variant in buttons:
		if (item as Button).text == "保存":
			save_disabled = (item as Button).disabled
	_expect(save_disabled, "the save button is disabled while the template is unavailable")
	_expect(session.message_is_error and session.message.find("開けない") >= 0, "the reason for the unavailable template is shown")


# {
#   責務: [_test_priority_note: テンプレートでは優先ボタンを出さず、注記を出すことを確かめます]
#   処理: [1: チームを入れたリーグを開きます; 2: 注記が出て、優先ボタンが無いことを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_priority_note() -> void:
	var session: LeagueEditorSession = _session("priority_note", 12)
	var actions: LeagueEditorActions = LeagueEditorActions.new(session)
	actions.add_league("A")
	actions.add_league("B")
	session.select_league("A")
	actions.assign_team("team000")
	session.select_league("B")
	actions.assign_team("team000")
	var view: GodotLeagueEditorView = await _mount(session)
	_expect(view.body.team_panel.priority_note.visible, "the template shows that priority is not saved")
	var buttons: Array = []
	_buttons(view.body.team_panel, buttons)
	var priority_buttons: int = 0
	for item: Variant in buttons:
		if (item as Button).text == "優先":
			priority_buttons += 1
	_expect(priority_buttons == 0, "no priority button is shown in the template")


# {
#   責務: [_test_single_line_labels: 「第N節」と前年順位の文字が縦に折り返さないことを確かめます]
#   処理: [1: 日程の行と前年順位の行を作って画面を開きます; 2: それぞれの文字が1行に収まることを確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_single_line_labels() -> void:
	var session: LeagueEditorSession = _session("single_line", 12)
	var actions: LeagueEditorActions = LeagueEditorActions.new(session)
	actions.add_league("A")
	for index: int in 4:
		session.select_league("A")
		actions.assign_team("team%03d" % index)
	var view: GodotLeagueEditorView = await _mount(session)
	session.set_mode(LeagueEditorSession.MODE_SCHEDULE)
	await _settle()
	var round_lines_ok: bool = true
	var labels: Array = []
	_labels(view.body.schedule_panel, labels)
	var round_count: int = 0
	for item: Variant in labels:
		var text: String = (item as Label).text
		if text.begins_with("第") and text.ends_with("節"):
			round_count += 1
			round_lines_ok = round_lines_ok and (item as Label).get_line_count() == 1
	_expect(round_count > 0 and round_lines_ok, "the round label stays on one line")
	session.set_mode(LeagueEditorSession.MODE_TEAMS)
	session.set_kind(LeagueEditorSession.KIND_TOURNAMENT)
	actions.add_tournament("T")
	actions.toggle_mode()
	await _settle()
	var rank_lines: int = view.body.tournament_panel.rank_label.get_line_count()
	_expect(rank_lines == 1, "the previous-year rank text stays on one line")


# {
#   責務: [_labels: 根の下のLabelを集めます]
#   処理: [1: 子を順にたどり、Labelを出力に入れます]
#   引数: [node: 探す根; out: 集める配列]
#   戻り値: [void: 配列に追加します]
# }
func _labels(node: Node, out: Array) -> void:
	for child: Node in node.get_children():
		if child is Label:
			out.append(child)
		_labels(child, out)
