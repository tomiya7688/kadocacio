extends SceneTree
## チームエディタの画面の検査です。指定された一時フォルダだけを読み書きします。--capture指定で描画画像を保存します。

const BOOTSTRAP_SCENE: PackedScene = preload("res://scenes/app/bootstrap.tscn")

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
	await _click(players.section_buttons[players.sections.size() - 1])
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
