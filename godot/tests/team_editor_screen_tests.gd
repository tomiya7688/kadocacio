extends SceneTree
## チームエディタの画面の検査です。指定された一時フォルダだけを読み書きします。--capture指定で描画画像を保存します。

const BOOTSTRAP_SCENE: PackedScene = preload("res://scenes/app/bootstrap.tscn")
# 目標ランクの切替を出した一覧を確かめる窓の大きさです。
const RANK_FIT_SIZES: Array[Vector2i] = [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1920, 1080)]

var _failures: int = 0
var _assertions: int = 0
var _capture_dir: String = ""


# {
#   責務: [_initialize: 引数を読み、画面の検査を開始します]
#   処理: [1: 一時データ基準と画像の保存先を読みます; 2: 検査を実行して終了コードを返します]
#   引数: []
#   戻り値: [void: 失敗があれば終了コード1]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: メニューから画面を開き、主要な操作で状態が変わることを確かめます]
#   処理: [1: 一時フォルダをデータ基準にします; 2: 作成・入力・保存・選手・問題・戻るを順に操作します; 3: 件数を表示して終了します]
#   引数: []
#   戻り値: [void: 失敗があれば終了コード1にします]
# }
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var at: int = args.find("--data-root")
	if at < 0 or at + 1 >= args.size():
		push_error("--data-root is required")
		quit(2)
		return
	var data_root: String = args[at + 1].replace("\\", "/").path_join("screen")
	var capture_at: int = args.find("--capture")
	_capture_dir = args[capture_at + 1] if capture_at >= 0 and capture_at + 1 < args.size() else ""
	DirAccess.make_dir_recursive_absolute(data_root.path_join("teams/サンプルフォルダ"))
	var broken: FileAccess = FileAccess.open(data_root.path_join("teams/broken.json"), FileAccess.WRITE)
	broken.store_string("{invalid")
	broken.close()
	OS.set_environment("KADOCALCIO_DATA_ROOT", data_root)
	var app: KadocalcioBootstrap = BOOTSTRAP_SCENE.instantiate() as KadocalcioBootstrap
	root.add_child(app)
	await _settle()
	await _click((app.page as GodotMainMenuView).route_buttons[2])
	_expect(app.current_route == "team_editor" and app.page is GodotTeamEditorView, "menu opens the editor")
	var view: GodotTeamEditorView = app.page as GodotTeamEditorView
	var list: TeamEditorListPanel = view.list_panel
	_expect(list.list.has_focus() and list.list.item_count == 2, "list shows folder and unreadable file")
	_expect(list.select_path("broken.json") and list.details.text.contains("読み込み失敗"), "unreadable reason")
	_check_bounds(view)
	await _check_target_modes(list)
	await _capture("list.png")
	list.create_button.grab_focus()
	await _key(KEY_ENTER)
	_expect(view.session.draft != null and view.editor.visible and not list.visible, "keyboard creates a team")
	var name_field: TeamEditorField = view.info_panel.fields["チーム名"] as TeamEditorField
	_expect(name_field.line.has_focus() and name_field.line.accessibility_name == "チーム名", "focus and name")
	await _key(KEY_A, true)
	await _text("画面")
	_expect(name_field.line.text == "画面" and view.session.draft.info()["チーム名"] == "画面", "typing reaches the draft")
	var stepper: TeamEditorField = view.info_panel.fields["ゾーン手前"] as TeamEditorField
	await _click(stepper.plus)
	_expect(stepper.line.text == "4" and view.session.draft.info()["ゾーン手前"] == "4", "step button")
	view.info_panel.description.grab_focus()
	await _text("紹介")
	_expect(view.session.draft.info()["チーム紹介"] == "紹介", "description")
	_check_bounds(view)
	await _capture("team-info.png")
	await _click(view.save_button)
	_expect(FileAccess.file_exists(data_root.path_join("teams/画面.json")), "save button writes: " + view.message.text)
	_expect(not view.session.draft.dirty and view.save_button.text == "JSONへ上書き", "saved state")
	await _click(view.tab_buttons[1])
	var players: TeamEditorPlayerPanel = view.player_panel
	_expect(players.visible and players.list.item_count == 11, "player list")
	players.list.select(2)
	players.list.item_selected.emit(2)
	_expect((players.fields["名前"] as TeamEditorField).line.text == "選手3", "player selection")
	_check_bounds(view)
	await _capture("player-basic.png")
	await _click(players.section_buttons[1])
	var shot: TeamEditorField = players.fields["シュート力"] as TeamEditorField
	await _click(shot.plus)
	_expect(view.session.draft.current_player()["シュート力"] == "230" and view.session.draft.dirty, "stat step")
	_check_bounds(view)
	await _capture("player-stats.png")
	# 陣形の区分を末尾に足したため、スキルは末尾から2番目です。
	await _click(players.section_buttons[players.sections.size() - 2])
	var skill: String = TeamEditorDraft.skill_names()[0] as String
	await _click(players.skills[skill] as CheckBox)
	_expect((view.session.draft.current_player()["スキル"] as Array).has(skill), "skill check")
	_check_bounds(view)
	await _capture("skills.png")
	await _click(players.add_button)
	_expect(players.list.item_count == 12, "add player")
	await _click(players.delete_button)
	_expect(players.list.item_count == 11, "delete player")
	await _click(players.apply_button)
	(players.fields["名前"] as TeamEditorField).line.text_changed.emit("")
	await _click(view.tab_buttons[2])
	_expect(view.issue_panel.visible and view.issue_panel.text.text.contains("空欄にはできません"), "issues are listed")
	_check_bounds(view)
	await _capture("issues.png")
	await _click(view.issue_panel.repair_button)
	_expect(view.session.draft.issues().is_empty() and view.tab_buttons[2].text == "問題 0件", "repair button")
	_expect(view.issue_panel.summary.text.contains("試合に読み込めます"), "a valid team is shown as loadable: " + view.issue_panel.summary.text)
	await _key(KEY_ESCAPE)
	_expect(app.settings.visible, "Esc opens settings")
	await _key(KEY_ESCAPE)
	_expect(app.page == view and view.session.draft != null, "settings keep the draft")
	await _click(view.back_button)
	_expect(view.session.draft != null and view.back_button.text == "破棄して戻る", "unsaved back asks")
	await _click(view.back_button)
	_expect(view.session.draft == null and list.visible, "second back discards")
	_expect(list.select_path("画面.json"), "saved team listed")
	await _check_open_stays_clean(view, data_root)
	_expect(list.select_path("画面.json"), "saved team selected for the title")
	await _check_title(view)
	await _check_pending_input(view, data_root)
	await _check_player_rows(view)
	await _check_issue_claim(view, data_root)
	await _check_window_close(app, view)
	_expect(list.select_path("画面.json"), "saved team selected again")
	await _click(list.delete_button)
	_expect(view.session.message.contains("最後の試合可能チーム"), "last team protected on screen")
	await _click(list.menu_button)
	_expect(app.current_route == "menu" and app.catalog.teams.size() == 1, "menu reloads the catalog")
	app.queue_free()
	await _settle()
	print("KADOCALCIO_TEAM_EDITOR_SCREEN_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_open_stays_clean: 既存のチームを開いただけでは未保存にならないことを確かめます]
#   処理: [1: 通常・長い紹介文・紹介文なしのチームを用意します; 2: 開いて未保存でないことと、1回で戻れることを確かめます; 3: 足したファイルを消します]
#   引数: [view: 一覧表示中の画面; data_root: 一時のデータ基準]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_open_stays_clean(view: GodotTeamEditorView, data_root: String) -> void:
	var teams: String = data_root.path_join("teams")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(teams.path_join("画面.json"))) as Dictionary
	var variants: Dictionary = {"長文.json": "長い紹介文。\r\n".repeat(700), "紹介なし.json": null}
	for name: String in variants:
		var team: Dictionary = saved.duplicate(true)
		var info: Dictionary = team["チーム情報"] as Dictionary
		info.erase("チーム紹介")
		if variants[name] != null:
			info["チーム紹介"] = variants[name]
		team["チームID"] = "screen-" + name
		var file: FileAccess = FileAccess.open(teams.path_join(name), FileAccess.WRITE)
		file.store_string(JSON.stringify(team))
		file.close()
	view.session.refresh()
	view.refresh()
	for name: String in ["画面.json", "長文.json", "紹介なし.json"]:
		_expect(view.list_panel.select_path(name), "listed " + name)
		await _click(view.list_panel.open_button)
		_expect(view.session.draft != null and not view.session.draft.dirty, "opening keeps clean: " + name)
		await _click(view.back_button)
		_expect(view.session.draft == null, "clean draft returns at once: " + name)
	for name: String in variants:
		DirAccess.remove_absolute(teams.path_join(name))
	view.session.refresh()
	view.refresh()


# {
#   責務: [_check_pending_input: 反映待ちの紹介文が、戻る・保存の前に確定し、切り詰め後も編集位置が残ることを確かめます]
#   処理: [1: 入力直後に戻ると確認になることを確かめます; 2: 入力直後の保存が内容を含むことを確かめます; 3: 上限を超える入力の後の位置を確かめます]
#   引数: [view: 一覧表示中の画面; data_root: 一時のデータ基準]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_pending_input(view: GodotTeamEditorView, data_root: String) -> void:
	await _open(view, "画面.json")
	var description: TextEdit = view.info_panel.description
	description.text = "戻る直前の紹介"
	view.back_button.pressed.emit()
	_expect(view.session.draft != null and view.session.confirm_back, "back sees the pending description")
	await _settle()
	await _discard(view)
	await _open(view, "画面.json")
	description.text = "保存直前の紹介"
	view.save_button.pressed.emit()
	_expect(FileAccess.get_file_as_string(data_root.path_join("teams/画面.json")).contains("保存直前の紹介"), "save includes the pending description")
	await _settle()
	_expect(not view.session.draft.dirty, "nothing is left pending after save")
	description.text = "あ\n".repeat(1500)
	await _settle()
	description.grab_focus()
	description.set_caret_line(1000)
	description.set_caret_column(0)
	description.center_viewport_to_caret()
	await _settle()
	var scrolled: float = description.scroll_vertical
	description.insert_text_at_caret("x".repeat(1500))
	await _settle()
	_expect(description.text.length() == TeamEditorDraft.DESCRIPTION_LIMIT, "description is cut at the limit")
	_expect(description.get_caret_line() == 1000 and description.get_caret_column() == 1500, "caret survives the cut: %d,%d" % [description.get_caret_line(), description.get_caret_column()])
	_expect(scrolled > 0.0 and description.scroll_vertical > 0.0, "scroll survives the cut: %s -> %s" % [scrolled, description.scroll_vertical])
	await _discard(view)


# {
#   責務: [_check_player_rows: 空の選手行も削除でき、選手がいない時だけ削除を止めることを確かめます]
#   処理: [1: 先頭を空の行にして削除します; 2: 一覧を空にします]
#   引数: [view: 一覧表示中の画面]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_player_rows(view: GodotTeamEditorView) -> void:
	await _open(view, "画面.json")
	await _click(view.tab_buttons[1])
	var players: TeamEditorPlayerPanel = view.player_panel
	view.session.draft.players()[0] = {}
	view.session.draft.selected_player = 0
	view.session.edited()
	await _settle()
	_expect(not players.delete_button.disabled, "an empty row can be deleted")
	await _click(players.delete_button)
	_expect(view.session.draft.players().size() == 10, "empty row removed")
	view.session.draft.players().clear()
	view.session.edited()
	await _settle()
	_expect(players.delete_button.disabled, "delete is disabled without players")
	await _discard(view)


# {
#   責務: [_check_issue_claim: 試合側が拒否するIDのチームで、読み込めると表示しないことを確かめます]
#   処理: [1: 不正なIDのファイルを置いて開きます; 2: 問題の見出しを確かめ、ファイルを消します]
#   引数: [view: 一覧表示中の画面; data_root: 一時のデータ基準]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_issue_claim(view: GodotTeamEditorView, data_root: String) -> void:
	var path: String = data_root.path_join("teams/不正ID.json")
	var team: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data_root.path_join("teams/画面.json"))) as Dictionary
	team["チームID"] = "bad"
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(team))
	file.close()
	view.session.refresh()
	view.refresh()
	await _open(view, "不正ID.json")
	await _click(view.tab_buttons[2])
	var summary: String = view.issue_panel.summary.text
	_expect(not summary.contains("試合に読み込めます") and summary.contains("チームID"), "invalid id is not claimed loadable: " + summary)
	await _discard(view)
	DirAccess.remove_absolute(path)
	view.session.refresh()
	view.refresh()


# {
#   責務: [_check_window_close: 未保存の間はウィンドウを閉じる操作が一度止まり、理由が見えることを確かめます]
#   処理: [1: 終了を記録する関数へ差し替えます; 2: 未変更・未保存・設定画面の表示中・反映待ちを順に閉じます]
#   引数: [app: 起動中の画面全体; view: 一覧表示中の画面]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_window_close(app: KadocalcioBootstrap, view: GodotTeamEditorView) -> void:
	_expect((app.get("quit_action") as Callable) == Callable(app, "_request_exit"), "closing uses the normal exit")
	var quits: Array = []
	app.set("quit_action", func() -> void: quits.append(true))
	_expect(not auto_accept_quit, "the app decides how to close the window")
	await _open(view, "画面.json")
	await _close(app)
	_expect(quits.size() == 1, "a clean draft closes at once")
	var plus: Button = (view.info_panel.fields["ゾーン手前"] as TeamEditorField).plus
	await _click(plus)
	await _close(app)
	_expect(quits.size() == 1 and view.session.draft != null, "the first close keeps the unsaved draft")
	_expect(view.message.text.contains("閉じる") and view.back_button.text == "破棄して戻る", "the reason is shown: " + view.message.text)
	await _close(app)
	_expect(quits.size() == 2, "the second close quits")
	await _click(plus)
	await _key(KEY_ESCAPE)
	await _close(app)
	_expect(quits.size() == 2, "editing restarts the confirmation")
	_expect((view.message.is_visible_in_tree() and view.message.text.contains("閉じる")) or (app.settings.visible and app.settings.status.text.contains("閉じる")), "the reason is visible over settings")
	if app.settings.visible:
		await _key(KEY_ESCAPE)
	await _click(view.save_button)
	view.info_panel.description.text = "閉じる直前の紹介"
	app.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_expect(quits.size() == 2 and view.session.draft != null and view.session.draft.dirty, "close sees the pending description")
	await _settle()
	await _discard(view)


# {
#   責務: [_open: 一覧のファイルを選んで開きます]
#   処理: [1: 選択して開くボタンを押します]
#   引数: [view: 一覧表示中の画面; name: 相対パス]
#   戻り値: [void: 編集状態になります]
# }
func _open(view: GodotTeamEditorView, name: String) -> void:
	_expect(view.list_panel.select_path(name), "listed " + name)
	await _click(view.list_panel.open_button)


# {
#   責務: [_discard: 編集中なら、確認を含めて一覧へ戻ります]
#   処理: [1: 一覧へ戻るまで最大2回押します]
#   引数: [view: 画面]
#   戻り値: [void: 一覧表示になります]
# }
func _discard(view: GodotTeamEditorView) -> void:
	for attempt: int in 2:
		if view.session.draft != null:
			await _click(view.back_button)


# {
#   責務: [_close: ウィンドウを閉じる要求を送ります]
#   処理: [1: エンジンと同じ通知を配り、反映を待ちます]
#   引数: [app: 起動中の画面全体]
#   戻り値: [void: 通知を送ります]
# }
func _close(app: KadocalcioBootstrap) -> void:
	app.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await _settle()


# {
#   責務: [_check_title: 見出しのチーム名と未保存の印が、編集と保存と破棄に合わせて変わることを確かめます]
#   処理: [1: 開いた直後は印なし; 2: 変更で出て保存で消えることを確かめます; 3: 長い名前でも画面内に収め、破棄して一覧の見出しへ戻します]
#   引数: [view: 画面.jsonを選んだ一覧表示中の画面]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_title(view: GodotTeamEditorView) -> void:
	var heading: Label = view.heading
	await _click(view.list_panel.open_button)
	_expect(heading.text == "画面" and heading.accessibility_name == heading.text, "title without mark after open: " + heading.text)
	var plus: Button = (view.info_panel.fields["ゾーン手前"] as TeamEditorField).plus
	await _click(plus)
	_expect(heading.text == "画面  ●未保存" and heading.accessibility_name == heading.text, "mark after a change")
	await _click(view.save_button)
	_expect(heading.text == "画面", "save clears the mark: " + heading.text)
	await _click(plus)
	_expect(heading.text == "画面  ●未保存", "mark after another change")
	view.session.edited(view.session.draft.set_team_field("チーム名", "長".repeat(80)))
	await _settle()
	_expect(heading.text.ends_with("…  ●未保存"), "long name keeps the mark")
	_expect(Rect2(Vector2.ZERO, Vector2(1280, 720)).grow(1).encloses(heading.get_global_rect()), "long title within canvas")
	_expect(heading.get_theme_font("font").get_string_size(heading.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x <= heading.size.x, "long title is not clipped")
	await _click(view.back_button)
	await _click(view.back_button)
	_expect(view.session.draft == null and heading.text == "チームエディタ", "list title after discard")


# {
#   責務: [_check_target_modes: 目標値の数値とランクの切替、ランク変更、不正な数値の扱い、作成の拒否を確かめます]
#   処理: [1: 初期値が数値とランクの両方で一致することを確かめる; 2: ランクへ切り替えて選ぶと目標値が変わる; 3: 数値へ戻しても値が残る; 4: 不正な数値ではランクへ切り替えず、作成もしない; 5: 目標値の検査は作成の前後で欄を変えない]
#   引数: [list: 一覧の部品]
#   戻り値: [void]
# }
func _check_target_modes(list: TeamEditorListPanel) -> void:
	var default_target: String = str(TeamEditorNumber.as_int((TeamEditorContract.values()["stat"] as Dictionary)["default_target"]))
	_expect(list.target.text == default_target and not list._rank_mode, "target starts as the number")
	_expect(list.rank_select.get_item_text(list.rank_select.selected) == TeamRank.rank_for_average(float(default_target)),
		"rank list starts at the rank of the default target")
	_expect(list.target.editable and list.rank_select.disabled, "number mode edits the number, not the rank")
	list.target_mode_button.pressed.emit()
	_expect(list._rank_mode and not list.target.editable and not list.rank_select.disabled, "rank mode locks the number field")
	# ランク指定中の行は、操作部品が窓の内側に収まり、行の最小幅も窓の幅を超えないことを確かめます。
	var rank_row: Control = list.target_mode_button.get_parent() as Control
	_expect(rank_row.get_combined_minimum_size().x <= 1280.0, "rank row fits the window width")
	_check_bounds(list)
	# 目標ランクの切替を出した状態を、3つの窓の大きさで確かめ、画像にも残します。
	await _check_rank_fit(list)
	await _capture("list-rank.png")
	_expect(list.target.text == str(TeamRank.target_for_rank(list.rank_select.get_item_text(list.rank_select.selected))),
		"switching to rank fills the target of the rank")
	_select_rank_item(list, "S")
	list.rank_select.item_selected.emit(list.rank_select.selected)
	_expect(list.target.text == "5250", "choosing S fills 5250: " + list.target.text)
	list.target_mode_button.pressed.emit()
	_expect(not list._rank_mode and list.target.text == "5250" and list.target.editable, "back to number keeps the value")
	list.target.text = "abc"
	list.target_mode_button.pressed.emit()
	_expect(not list._rank_mode and list.target.text == "abc" and not list.target_note.text.is_empty(),
		"invalid number refuses the rank switch and keeps the text")
	_expect(not TeamEditorListPanel._is_valid_target("-5") and not TeamEditorListPanel._is_valid_target("2.5")
		and not TeamEditorListPanel._is_valid_target("") and TeamEditorListPanel._is_valid_target("0")
		and TeamEditorListPanel._is_valid_target("5500"), "target text validity")
	var saved_template: int = list.template_select.selected
	_select_template(list, TeamEditorTemplate.MODE_TARGET)
	list.target.text = "-5"
	list._create()
	_expect(list.session.draft == null and list.target.text == "-5" and not list.target_note.text.is_empty(),
		"invalid target refuses to create and keeps the text")
	list.target.text = "1,5"
	list._create()
	_expect(list.session.draft == null and list.target.text == "1,5", "comma target is not converted")
	list.template_select.select(saved_template)
	list.target.text = str(TeamEditorNumber.as_int((TeamEditorContract.values()["stat"] as Dictionary)["default_target"]))
	list.target_note.text = ""


# {
#   責務: [_select_rank_item: 目標ランクの欄で、指定したランクの行を選びます]
#   処理: [1: 行の名前を順に比べる; 2: 一致した行を選ぶ]
#   引数: [list: 一覧の部品; rank: ランク名]
#   戻り値: [void]
# }
func _select_rank_item(list: TeamEditorListPanel, rank: String) -> void:
	for index: int in list.rank_select.item_count:
		if list.rank_select.get_item_text(index) == rank:
			list.rank_select.select(index)


# {
#   責務: [_select_template: ひな形の欄で、指定した識別子の行を選びます]
#   処理: [1: 行の識別子を順に比べる; 2: 一致した行を選ぶ]
#   引数: [list: 一覧の部品; value: ひな形の識別子]
#   戻り値: [void]
# }
func _select_template(list: TeamEditorListPanel, value: String) -> void:
	for index: int in list.template_select.item_count:
		if str(list.template_select.get_item_metadata(index)) == value:
			list.template_select.select(index)
			return


# {
#   責務: [_check_bounds: 見えている操作部品が1280x720の内側にあることを確かめます]
#   処理: [1: スクロール内の部品は横方向だけを確かめます]
#   引数: [view: 画面]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_bounds(view: Control) -> void:
	var bounds: Rect2 = Rect2(Vector2.ZERO, Vector2(1280, 720))
	for node: Node in view.find_children("*", "Control", true, false):
		var control: Control = node as Control
		if not control.is_visible_in_tree() or not (control is BaseButton or control is LineEdit or control is ItemList or control is RichTextLabel or control is TextEdit):
			continue
		var rect: Rect2 = control.get_global_rect()
		var parent: Node = control.get_parent()
		while parent != view and not parent is ScrollContainer:
			parent = parent.get_parent()
		var inside: bool = bounds.grow(1).encloses(rect)
		if parent is ScrollContainer:
			inside = rect.position.x >= -1.0 and rect.end.x <= 1281.0
		_expect(inside, "control within canvas: %s %s %s" % [control.get_class(), control.accessibility_name, rect])


# {
#   責務: [_check_rank_fit: 目標ランクの切替を出した一覧が、3つの窓の大きさで範囲内に収まり、部品が重ならず文字も切れないことを確かめます]
#   処理: [1: 窓の大きさを順に変えて反映を待つ; 2: 表示中の操作部品と文字の矩形を集める; 3: 範囲・重なり・文字の最小幅を調べる; 4: 元の窓の大きさへ戻す]
#   引数: [list: ランク指定中の一覧の部品]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_rank_fit(list: TeamEditorListPanel) -> void:
	var original: Vector2i = root.size
	for size: Vector2i in RANK_FIT_SIZES:
		root.size = size
		await _settle()
		var label: String = str(size)
		var items: Array[Dictionary] = _visible_controls(list)
		_expect(items.size() >= 8, "%s rank list has controls" % label)
		var bounds: Rect2 = root.get_visible_rect().grow(1)
		for index: int in items.size():
			var rect: Rect2 = items[index]["rect"] as Rect2
			var item_name: String = items[index]["name"] as String
			_expect(bounds.encloses(rect), "%s rank list inside canvas: %s %s" % [label, item_name, rect])
			_expect(items[index]["fits"] as bool, "%s rank list text is not cut: %s" % [label, item_name])
			for other: int in index:
				var rect_other: Rect2 = items[other]["rect"] as Rect2
				_expect(not rect_other.grow(-1).intersects(rect), "%s rank list overlap: %s / %s" % [label, items[other]["name"] as String, item_name])
	root.size = original
	await _settle()


# {
#   責務: [_visible_controls: 表示中の操作部品と文字の矩形と、文字が切れていないかを集めます]
#   処理: [1: 一覧の下の表示中のボタン・文字・入力欄・一覧を探す; 2: 画面上の矩形と名前を作る; 3: 文字の最小幅が欄の幅に収まるかを記録する]
#   引数: [root_node: 一覧の部品]
#   戻り値: [Array[Dictionary]: 名前・矩形・収まりの有無の一覧]
# }
func _visible_controls(root_node: Node) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for node: Node in root_node.find_children("*", "Control", true, false):
		var control: Control = node as Control
		if not control.is_visible_in_tree():
			continue
		if not (control is BaseButton or control is LineEdit or control is ItemList or (control is Label and not (control as Label).text.is_empty())):
			continue
		var fits: bool = true
		if control is Label:
			# 文字の最小幅が欄より広いと、文字が切れて見えるため収まらないとします。
			fits = (control as Label).get_minimum_size().x <= control.size.x + 1.0 or (control as Label).autowrap_mode != TextServer.AUTOWRAP_OFF
		result.append({
			"name": control.accessibility_name if not control.accessibility_name.is_empty() else control.get_class(),
			"rect": control.get_global_rect(),
			"fits": fits,
		})
	return result


# {
#   責務: [_settle: 画面の配置と入力の反映を待ちます]
#   処理: [1: 数フレーム進めます]
#   引数: []
#   戻り値: [void: 反映後に戻ります]
# }
func _settle() -> void:
	for frame: int in 4:
		await process_frame


# {
#   責務: [_key: キーの押下と解放を送ります]
#   処理: [1: 押下と解放を送り、反映を待ちます]
#   引数: [code: キー; control: Ctrlを併用するか]
#   戻り値: [void: 入力を送ります]
# }
func _key(code: Key, control: bool = false) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventKey = InputEventKey.new()
		event.keycode = code
		event.pressed = pressed
		event.ctrl_pressed = control and pressed
		Input.parse_input_event(event)
		await _settle()


# {
#   責務: [_text: 文字入力を送ります]
#   処理: [1: 1文字ずつキーイベントで送ります]
#   引数: [text: 入力する文字]
#   戻り値: [void: 入力を送ります]
# }
func _text(text: String) -> void:
	for character: String in text:
		var event: InputEventKey = InputEventKey.new()
		event.unicode = character.unicode_at(0)
		event.pressed = true
		Input.parse_input_event(event)
		await _settle()


# {
#   責務: [_click: 部品の中央をマウスで押します]
#   処理: [1: 押下と解放を送り、反映を待ちます]
#   引数: [control: 押す部品]
#   戻り値: [void: 入力を送ります]
# }
func _click(control: Control) -> void:
	var point: Vector2 = control.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.pressed = pressed
		root.push_input(event, true)
		await _settle()


# {
#   責務: [_capture: 指定があれば画面の画像を保存します]
#   処理: [1: 保存先があれば描画を待ってPNGを書きます]
#   引数: [name: ファイル名]
#   戻り値: [void: 画像を保存します]
# }
func _capture(name: String) -> void:
	if _capture_dir.is_empty():
		return
	await RenderingServer.frame_post_draw
	_expect(root.get_texture().get_image().save_png(_capture_dir.path_join(name)) == OK, "screenshot " + name)


# {
#   責務: [_expect: 条件を数え、失敗を報告します]
#   処理: [1: 件数を増やします; 2: trueでなければ失敗にします]
#   引数: [condition: 判定値; description: 失敗時の説明]
#   戻り値: [void: 結果を記録します]
# }
func _expect(condition: Variant, description: String) -> void:
	_assertions += 1
	# Variant同士の比較も受け取れるよう、真偽値のtrueだけを成功にします。
	if not (condition is bool and condition as bool):
		_failures += 1
		push_error("Assertion failed: " + description)
