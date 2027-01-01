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
	_expect(view.league_panel.visible and view.team_panel.visible and not view.tournament_panel.visible, "league team view is the first screen")
	_expect(not view.schedule_panel.visible, "schedule is hidden in team view")
	view.focus_start()
	await _settle()
	_expect(view.template_bar.selector.has_focus(), "focus starts on the template list")
	view.league_panel.name_edit.text = " "
	view.league_panel._on_add()
	await _settle()
	_expect(view.message.text == "リーグ名が空です" and session.message_is_error, "empty league name reason is shown on screen")
	session.set_kind(LeagueEditorSession.KIND_TOURNAMENT)
	await _settle()
	_expect(view.tournament_panel.visible and not view.league_panel.visible, "tournament view replaces league view")
	session.set_kind(LeagueEditorSession.KIND_LEAGUE)
	session.set_mode(LeagueEditorSession.MODE_SCHEDULE)
	await _settle()
	_expect(view.schedule_panel.visible and not view.team_panel.visible, "schedule view replaces team view")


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
	view.template_bar._on_back()
	var held: int = emitted[0]
	_expect(held == 0, "first back press is held while dirty")
	view.template_bar._on_back()
	var left: int = emitted[0]
	_expect(left == 1, "second back press leaves")
	session.open_detail("team001")
	await _settle()
	_expect(view.team_panel.detail_box.visible, "detail box opens")
	var escape: InputEventAction = InputEventAction.new()
	escape.action = "ui_cancel"
	escape.pressed = true
	view._unhandled_input(escape)
	await _settle()
	_expect(session.detail_team_id == "" and not view.team_panel.detail_box.visible, "escape closes the detail first")


# {
#   責務: [_test_large_list: 999件のチームで、作る行が窓の数だけで、キーと位置で全件に届くことを確かめます]
#   処理: [1: 999件の画面を作ります; 2: 作った行の数を確かめます; 3: 下へ送って別の行が作り直されることを確かめ、下キーの移動も確かめます]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _test_large_list() -> void:
	var session: LeagueEditorSession = _session("large", 999)
	var view: GodotLeagueEditorView = await _mount(session)
	var panel: LeagueEditorTeamPanel = view.team_panel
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
		if button.is_visible_in_tree() and not _inside_list(button, view.team_panel.content):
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
