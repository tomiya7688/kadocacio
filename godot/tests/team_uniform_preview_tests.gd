extends SceneTree
## ユニフォームの試合表示プレビュー・色の抽出・増減ボタンの長押しの検査です。--data-root の下の一時フォルダだけを使います。

const BOOTSTRAP_SCENE: PackedScene = preload("res://scenes/app/bootstrap.tscn")

var _failures: int = 0
var _assertions: int = 0
var _root_dir: String = ""


# {
#   責務: [_initialize: 検査を次のフレームで始めます]
#   処理: [1: _run を呼び出し待ちに登録します]
#   引数: []
#   戻り値: [void: 検査の開始だけを行います]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 引数の一時フォルダを読み、各検査を順に実行して結果を出力します]
#   処理: [1: --data-root を読みます; 2: 配置・色の抽出・長押し・増減ボタン・実画面の検査を順に行います; 3: 件数を出力して終了コードを返します]
#   引数: []
#   戻り値: [void: 失敗が1つでもあれば終了コード1で終わります]
# }
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var at: int = args.find("--data-root")
	if at < 0 or at + 1 >= args.size():
		push_error("--data-root is required")
		quit(2)
		return
	_root_dir = args[at + 1].replace("\\", "/").path_join("uniform_preview")
	DirAccess.make_dir_recursive_absolute(_root_dir.path_join("uniforms"))
	_test_preview_layout()
	_test_grid_line_width()
	_test_pick_with_panel()
	_test_repeat_timing()
	_test_repeat_stops()
	_test_field_stepper()
	await _test_real_view_pick()
	print("KADOCALCIO_UNIFORM_PREVIEW_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_test_preview_layout: 試合表示の5部位の位置と、画素の丸め（Pythonのround）を確かめます]
#   処理: [1: 胸・腕・脚の矩形をPython版の式から求めた値と比べます; 2: 偶数への丸めと画素の最低1pxを確かめます]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _test_preview_layout() -> void:
	var rects: Dictionary = TeamEditorUniformPreview.part_rects()
	_expect(rects["胸"] == Rect2i(101, 34, 84, 84), "chest rectangle matches the Python preview")
	_expect(rects["左腕"] == Rect2i(70, 40, 28, 65), "left arm rectangle matches the Python preview")
	_expect(rects["右腕"] == Rect2i(188, 40, 28, 65), "right arm rectangle matches the Python preview")
	_expect(rects["左脚"] == Rect2i(105, 121, 34, 72), "left leg rectangle matches the Python preview")
	_expect(rects["右脚"] == Rect2i(147, 121, 34, 72), "right leg rectangle matches the Python preview")
	_expect(TeamEditorUniformPreview.py_round(2.5) == 2 and TeamEditorUniformPreview.py_round(3.5) == 4, "halves round to even like Python")
	_expect(TeamEditorUniformPreview.py_round(2.4) == 2 and TeamEditorUniformPreview.py_round(2.6) == 3, "other values round to nearest")
	_expect(TeamEditorUniformPreview.cell_rect(Rect2i(0, 0, 10, 4), 1, 0, 4, 1) == Rect2i(2, 0, 3, 4), "a half-pixel edge follows Python rounding")
	_expect(TeamEditorUniformPreview.cell_rect(Rect2i(0, 0, 2, 2), 0, 0, 5, 5) == Rect2i(0, 0, 1, 1), "a cell is at least one pixel")


# {
#   責務: [_test_grid_line_width: 960x540と1280x720で、格子の枠線が画面で1画素以上あることを確かめます]
#   処理: [1: 設計の1280x720に対する縮尺を各画面の大きさから求めます; 2: 枠線の太さと縮尺の積が1以上か確かめます; 3: 実際の表示の縮尺でも同じ条件を確かめます]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _test_grid_line_width() -> void:
	for size: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720)]:
		var scale: float = minf(float(size.x) / 1280.0, float(size.y) / 720.0)
		var physical: float = TeamEditorUniformGrid.line_width_for_scale(scale) * scale
		_expect(physical >= 1.0, "grid lines are at least one pixel at %dx%d: %.3f" % [size.x, size.y, physical])
	var grid: TeamEditorUniformGrid = TeamEditorUniformGrid.new()
	root.add_child(grid)
	var final: Transform2D = grid.get_viewport().get_final_transform()
	var live: float = minf(final.get_scale().x, final.get_scale().y)
	_expect(grid._line_width() * live >= 1.0, "the live grid line is at least one pixel: %.3f" % (grid._line_width() * live))
	root.remove_child(grid)
	grid.free()


# {
#   責務: [_test_pick_with_panel: 格子の右クリックとIキーで色を抽出し、画素と未保存の状態を変えないことを確かめます]
#   処理: [1: 画素を用意して右クリックで抽出し、P・パレット色・パレット外の色を確かめます; 2: Iキーで抽出し、描画で抽出色を使えることを確かめます; 3: 抽出で未保存にならないことを確かめます]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _test_pick_with_panel() -> void:
	var session: TeamEditorSession = _session()
	var panel: TeamEditorUniformPanel = TeamEditorUniformPanel.new(session)
	# 格子が画面の木にあると、右クリックでフォーカスを受けられます。
	root.add_child(panel)
	var draft: TeamEditorDraft = session.draft
	var grid: TeamEditorUniformGrid = panel.grid
	draft.edit_uniform("paint", "胸", "#2463A7", 0, 0)
	draft.edit_uniform("paint", "胸", "P", 1, 0)
	draft.edit_uniform("paint", "胸", "#123456", 2, 0)
	draft.dirty = false
	_right_click_cell(grid, Vector2i(0, 0))
	_expect(panel._color == "#2463A7" and not panel.picked.visible, "right click picks a palette color without showing the extra swatch")
	_right_click_cell(grid, Vector2i(1, 0))
	_expect(panel._color == "P" and not panel.picked.visible, "a P pixel is picked as the symbol P")
	var p_style: StyleBoxFlat = panel.palette_buttons[0].get_theme_stylebox("pressed") as StyleBoxFlat
	_expect(p_style.border_width_top == 3 and p_style.bg_color == panel._resolve("P"), "the selected P swatch has the gold frame and the team color")
	var other_style: StyleBoxFlat = panel.palette_buttons[5].get_theme_stylebox("normal") as StyleBoxFlat
	_expect(other_style.border_width_top == 1 and other_style.bg_color == Color("#2463A7"), "an unselected palette swatch has the thin frame")
	_right_click_cell(grid, Vector2i(2, 0))
	_expect(panel._color == "#123456" and panel.picked.visible, "a color outside the palette is picked and shown")
	_expect(panel.selected_label.text == "描画色: #123456", "the selected color is shown as text")
	var picked_style: StyleBoxFlat = panel.picked.get_theme_stylebox("pressed") as StyleBoxFlat
	_expect(picked_style.bg_color == Color("#123456") and panel.picked.get_theme_stylebox("normal").get("bg_color") == Color("#123456"), "the picked swatch paints the picked color in pressed and normal states")
	_expect(picked_style.border_width_top == 3 and panel.picked.get_theme_stylebox("hover_pressed").get("border_width_top") == 3, "the picked swatch is framed while selected")
	_expect(not draft.dirty, "picking does not mark the draft as changed")
	_expect(_pixel(draft, 0, 0) == "#2463A7" and _pixel(draft, 1, 0) == "P" and _pixel(draft, 2, 0) == "#123456", "the pixels keep their values")
	_expect(not draft.dirty, "the pixels are unchanged after picking")
	# 抽出した色で描くと、画素に入ります。
	panel._run("paint", 3, 0)
	_expect(_pixel(draft, 3, 0) == "#123456" and draft.dirty, "the picked color paints a pixel")
	# Iキーは格子にフォーカスがある時、カーソルの画素を抽出します。
	grid.cursor = Vector2i(0, 0)
	panel._select_color("P")
	_key_on_grid(grid, KEY_I)
	_expect(panel._color == "#2463A7", "the I key picks the pixel under the cursor")
	root.remove_child(panel)
	panel.free()


# {
#   責務: [_test_repeat_timing: 押し続けの繰返しが、Python版の間隔と上限どおりに増減するかを確かめます]
#   処理: [1: 押下で始め、0.38秒までは増減しないことを確かめます; 2: 間隔ごとの増減と、1.6秒後の間隔、1回の上限16を確かめます; 3: 離すと止まることを確かめます]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _test_repeat_timing() -> void:
	var button: Button = Button.new()
	root.add_child(button)
	var steps: Array = [0]
	var repeat: TeamEditorRepeat = TeamEditorRepeat.attach(button, func() -> void: steps[0] += 1, func() -> bool: return true)
	button.gui_input.emit(_mouse(true))
	_expect(repeat.is_active(), "a press starts the repeat")
	repeat.advance(0.3)
	_expect(steps[0] == 0, "nothing repeats before the initial delay")
	repeat.advance(0.4)
	_expect(steps[0] == 4, "the repeat steps every 0.070 seconds after the delay: %d" % steps[0])
	repeat.advance(0.3)
	_expect(steps[0] == 8, "the next steps keep the same interval: %d" % steps[0])
	button.gui_input.emit(_mouse(false))
	_expect(not repeat.is_active(), "a release stops the repeat")
	repeat.advance(1.0)
	_expect(steps[0] == 8, "no steps after release")
	steps[0] = 0
	button.gui_input.emit(_mouse(true))
	repeat.advance(1.7)
	_expect(steps[0] == 16, "a long hold repeats at most 16 times per call: %d" % steps[0])
	button.gui_input.emit(_mouse(false))
	root.remove_child(button)
	button.free()


# {
#   責務: [_test_repeat_stops: 範囲・フォーカス・無効化・非表示・削除の各場合に、押し続けが止まることを確かめます]
#   処理: [1: 範囲の端で止まることを確かめます; 2: フォーカス喪失・無効化・非表示・削除で止まることを確かめます]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _test_repeat_stops() -> void:
	var steps: Array = [0]
	var ranged: Button = _shown_button()
	var repeat: TeamEditorRepeat = TeamEditorRepeat.attach(ranged, func() -> void: steps[0] += 1, func() -> bool: return steps[0] < 2)
	ranged.gui_input.emit(_mouse(true))
	repeat.advance(1.0)
	_expect(steps[0] == 2 and not repeat.is_active(), "the repeat stops at the range end")
	ranged.gui_input.emit(_mouse(false))
	root.remove_child(ranged)
	ranged.free()
	var focus: Button = _shown_button()
	steps[0] = 0
	repeat = TeamEditorRepeat.attach(focus, func() -> void: steps[0] += 1, func() -> bool: return true)
	focus.gui_input.emit(_mouse(true))
	focus.focus_exited.emit()
	_expect(not repeat.is_active(), "losing focus stops the repeat")
	root.remove_child(focus)
	focus.free()
	var disabled: Button = _shown_button()
	repeat = TeamEditorRepeat.attach(disabled, func() -> void: steps[0] += 1, func() -> bool: return true)
	disabled.gui_input.emit(_mouse(true))
	disabled.disabled = true
	repeat.advance(1.0)
	_expect(not repeat.is_active() and steps[0] == 0, "a disabled button stops the repeat")
	root.remove_child(disabled)
	disabled.free()
	var hidden: Button = _shown_button()
	repeat = TeamEditorRepeat.attach(hidden, func() -> void: steps[0] += 1, func() -> bool: return true)
	hidden.gui_input.emit(_mouse(true))
	hidden.hide()
	_expect(not repeat.is_active(), "hiding the button stops the repeat")
	root.remove_child(hidden)
	hidden.free()
	var removed: Button = _shown_button()
	repeat = TeamEditorRepeat.attach(removed, func() -> void: steps[0] += 1, func() -> bool: return true)
	removed.gui_input.emit(_mouse(true))
	root.remove_child(removed)
	_expect(not repeat.is_active(), "leaving the tree stops the repeat")
	removed.free()


# {
#   責務: [_shown_button: 表示中のボタンを木へ追加して返します]
#   処理: [1: ボタンを作ります; 2: 画面の木へ追加します]
#   引数: []
#   戻り値: [Button: 木へ追加した表示中のボタン]
# }
func _shown_button() -> Button:
	var button: Button = Button.new()
	root.add_child(button)
	return button


# {
#   責務: [_test_field_stepper: 数値の増減ボタンが1回押しで1回増減し、範囲の端で押し続けを止めることを確かめます]
#   処理: [1: ＋の押下モードを確かめます; 2: 上限では増やせないことを確かめます; 3: 上限で押し続けても増減しないことを確かめます]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _test_field_stepper() -> void:
	var field: TeamEditorField = TeamEditorField.new("ゾーン手前")
	root.add_child(field)
	var bounds: Vector2i = TeamEditorDraft.bounds("ゾーン手前")
	var counted: Array = [0]
	field.stepped.connect(func(_key: String, _delta: int) -> void: counted[0] += 1)
	_expect(field.plus.action_mode == BaseButton.ACTION_MODE_BUTTON_PRESS, "stepper buttons act on press")
	field.plus.pressed.emit()
	_expect(counted[0] == 1, "a single press steps once")
	field.line.text = str(bounds.y)
	_expect(not field._can_step(1) and field._can_step(-1), "the upper bound stops increasing only")
	var repeat: TeamEditorRepeat = field.plus.get_child(field.plus.get_child_count() - 1) as TeamEditorRepeat
	field.plus.gui_input.emit(_mouse(true))
	repeat.advance(1.0)
	_expect(counted[0] == 1 and not repeat.is_active(), "a hold at the bound does not step and stops")
	field.plus.gui_input.emit(_mouse(false))
	root.remove_child(field)
	field.free()


# {
#   責務: [_test_real_view_pick: 実際の画面で、画素の右クリックによる抽出と、画素の不変を確かめます]
#   処理: [1: 一時フォルダをデータ基準にして画面を開きます; 2: チームを作り、ユニフォームの画素を左クリックで描きます; 3: 同じ画素を右クリックして描画色が変わり、未保存にならないことを確かめます]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _test_real_view_pick() -> void:
	var data_root: String = _root_dir.path_join("real_view").replace("\\", "/")
	DirAccess.make_dir_recursive_absolute(data_root.path_join("teams"))
	OS.set_environment("KADOCALCIO_DATA_ROOT", data_root)
	var app: KadocalcioBootstrap = BOOTSTRAP_SCENE.instantiate() as KadocalcioBootstrap
	root.add_child(app)
	await _settle()
	await _click_at(((app.page as GodotMainMenuView).route_buttons[2] as Button).get_global_rect().get_center())
	var view: GodotTeamEditorView = app.page as GodotTeamEditorView
	_expect(view != null, "the menu opens the team editor for the picker check")
	if view == null:
		app.queue_free()
		return
	await _click_at(view.list_panel.create_button.get_global_rect().get_center())
	await _click_at(view.tab_buttons[3].get_global_rect().get_center())
	var panel: TeamEditorUniformPanel = view.uniform_panel
	await _click_at(panel.palette_buttons[5].get_global_rect().get_center())
	var grid: TeamEditorUniformGrid = panel.grid
	var cell: Vector2 = grid._origin() + Vector2.ONE * grid._cell_size() * 0.5
	await _click_at(grid.get_global_transform() * cell)
	_check_preview_layout(panel)
	view.session.draft.dirty = false
	await _press_at(grid.get_global_transform() * cell, MOUSE_BUTTON_RIGHT)
	_expect(panel._color == "#2463A7", "a right click in the real view picks the pixel color")
	_expect(not view.session.draft.dirty, "the right click leaves the draft unchanged")
	# 画像の確認用に、パレット外の色の画素を抽出した状態を作ります。
	view.session.draft.edit_uniform("paint", "胸", "#123456", 1, 0)
	await _press_at(grid.get_global_transform() * (grid._origin() + Vector2(grid._cell_size() * 1.5, grid._cell_size() * 0.5)), MOUSE_BUTTON_RIGHT)
	await _capture_sizes()
	_expect(_pixel(view.session.draft, 0, 0) == "#2463A7", "the real view keeps the pixel")
	app.queue_free()
	await _settle()


# {
#   責務: [_capture_sizes: --capture が指定されていれば、960x540と1280x720のウィンドウで画面を保存します]
#   処理: [1: 保存先が無ければ何もしません; 2: 各大きさにウィンドウを変えて描画を待ち、PNGを書きます]
#   引数: []
#   戻り値: [void: 画像を保存し、保存の成否を検査に数えます]
# }
func _capture_sizes() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var at: int = args.find("--capture")
	if at < 0 or at + 1 >= args.size():
		return
	var folder: String = args[at + 1].replace("\\", "/")
	DirAccess.make_dir_recursive_absolute(folder)
	for size: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720)]:
		DisplayServer.window_set_size(size)
		await _settle()
		await RenderingServer.frame_post_draw
		var image: Image = root.get_texture().get_image()
		var path: String = folder.path_join("uniform-%dx%d.png" % [size.x, size.y])
		_expect(image.save_png(path) == OK, "the screenshot is saved: " + path)
	DisplayServer.window_set_size(Vector2i(1280, 720))


# {
#   責務: [_check_preview_layout: 試合表示のプレビューが1280x720の画面内にあり、ボタン・格子と重ならないことを確かめます]
#   処理: [1: プレビューの矩形を画面と比べます; 2: 表示中のボタンと格子の矩形と重ならないことを確かめます]
#   引数: [panel: ユニフォームの部品（木に入っている）]
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_preview_layout(panel: TeamEditorUniformPanel) -> void:
	var preview_rect: Rect2 = panel.preview.get_global_rect()
	_expect(Rect2(Vector2.ZERO, Vector2(1280, 720)).encloses(preview_rect), "the preview fits the 1280x720 canvas: %s" % preview_rect)
	_expect(not preview_rect.intersects(panel.grid.get_global_rect()), "the preview does not overlap the pixel grid")
	for node: Node in panel.find_children("*", "BaseButton", true, false):
		var button: BaseButton = node as BaseButton
		if button.is_visible_in_tree():
			_expect(not preview_rect.intersects(button.get_global_rect()), "the preview does not overlap %s" % button.accessibility_name)


# {
#   責務: [_session: 検査用の小さなチームの下書きと、一時フォルダを場所にしたセッションを作ります]
#   処理: [1: 選手3人のチームを作ります; 2: 一時フォルダを場所にしたセッションへ下書きを入れます]
#   引数: []
#   戻り値: [TeamEditorSession: 下書きを持つセッション]
# }
func _session() -> TeamEditorSession:
	var team: Dictionary = {
		"チーム情報": {"チーム名": "試験チーム"},
		"選手一覧": [
			{"名前": "甲", "背番号": "1", "ポジション": "MF", "ポジションX": "3", "ポジションY": "4"},
		],
	}
	var session: TeamEditorSession = TeamEditorSession.new(TeamEditorLocations.new(_root_dir))
	session.draft = TeamEditorDraft.new(team)
	return session


# {
#   責務: [_pixel: 下書きのユニフォームの胸の画素の値を返します]
#   処理: [1: 胸の行一覧を読みます; 2: 指定の位置の値を返します]
#   引数: [draft: 下書き; x: 横の位置; y: 縦の位置]
#   戻り値: [String: 画素の値（P・S・#RRGGBB）]
# }
func _pixel(draft: TeamEditorDraft, x: int, y: int) -> String:
	var rows: Array = (draft.uniform()["パーツ"] as Dictionary)["胸"] as Array
	return str((rows[y] as Array)[x])


# {
#   責務: [_mouse: 左ボタンの押下または離しのイベントを作ります]
#   処理: [1: 左ボタンのイベントを作ります; 2: 押下の状態を入れます]
#   引数: [pressed: 押下ならtrue]
#   戻り値: [InputEventMouseButton: 作ったイベント]
# }
func _mouse(pressed: bool) -> InputEventMouseButton:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	return event


# {
#   責務: [_right_click_cell: 格子の画素の中央で右クリックを送ります]
#   処理: [1: 画素の中央の位置を求めます; 2: 押下のイベントを格子へ直接渡します]
#   引数: [grid: 画素の格子; cell: 画素の座標]
#   戻り値: [void: 格子へイベントを渡します]
# }
func _right_click_cell(grid: TeamEditorUniformGrid, cell: Vector2i) -> void:
	var size: float = grid._cell_size()
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = true
	event.position = grid._origin() + Vector2(cell.x * size + size * 0.5, cell.y * size + size * 0.5)
	grid._gui_input(event)


# {
#   責務: [_key_on_grid: 格子へキーの押下を直接渡します]
#   処理: [1: 押下のイベントを作ります; 2: 格子の入力処理へ渡します]
#   引数: [grid: 画素の格子; code: キー]
#   戻り値: [void: 格子へイベントを渡します]
# }
func _key_on_grid(grid: TeamEditorUniformGrid, code: Key) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.pressed = true
	grid._gui_input(event)


# {
#   責務: [_click_at: 指定の位置へ左ボタンの押下と離しを画面に送ります]
#   処理: [1: 押下と離しを送ります; 2: 反映を待ちます]
#   引数: [point: 画面上の位置]
#   戻り値: [void: 入力を送ります]
# }
func _click_at(point: Vector2) -> void:
	await _press_at(point, MOUSE_BUTTON_LEFT)


# {
#   責務: [_press_at: 指定の位置へ指定のボタンの押下と離しを画面に送ります]
#   処理: [1: 押下と離しを送ります; 2: 反映を待ちます]
#   引数: [point: 画面上の位置; button: マウスボタン]
#   戻り値: [void: 入力を送ります]
# }
func _press_at(point: Vector2, button: MouseButton) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = button
		event.position = point
		event.pressed = pressed
		root.push_input(event, true)
		await _settle()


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
#   責務: [_expect: 条件を数え、満たさなければ失敗として報告します]
#   処理: [1: 件数を増やします; 2: trueでなければ失敗を数えて説明を出します]
#   引数: [condition: 判定値; detail: 失敗時の説明]
#   戻り値: [void: 結果を記録します]
# }
func _expect(condition: Variant, detail: String) -> void:
	_assertions += 1
	if not (condition is bool and condition as bool):
		_failures += 1
		push_error("Assertion failed: " + detail)
