# {
#   責務: [team_formation_screen_tests: 陣形の格子とユニフォームの格子を、マウス・ドラッグ・キーボードで操作し、下書きと書出し・読込の結果を確かめます]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _root_dir: 一時フォルダ（--data-root）]
# }
extends SceneTree

var _assertions: int = 0
var _failures: int = 0
var _root_dir: String = ""
const BOOTSTRAP_SCENE: PackedScene = preload("res://scenes/app/bootstrap.tscn")


# {
#   責務: [_initialize: 一時フォルダを受け取り、画面の検査を順に実行します]
#   処理: [1: --data-rootを読みます; 2: 陣形の格子・ユニフォームの格子・書出し読込・部品の大きさを順に検査します; 3: 結果を出力します]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 各検査を順に実行し、結果を出力して終了します]
#   処理: [1: 引数を確かめます; 2: 検査を順に呼びます; 3: 件数を出して終了します]
#   引数: []
#   戻り値: [void: 終了コードを設定します]
# }
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var at: int = args.find("--data-root")
	if at < 0 or at + 1 >= args.size():
		push_error("--data-root is required")
		quit(2)
		return
	_root_dir = args[at + 1].replace("\\", "/").path_join("formation_screen")
	DirAccess.make_dir_recursive_absolute(_root_dir.path_join("uniforms"))
	await _test_formation_mouse_and_drag()
	await _test_formation_keyboard()
	await _test_drag_cancel()
	await _test_uniform_paint()
	_test_uniform_files()
	_test_uniform_swatches()
	_test_linked_uniforms()
	_test_placement_numbers()
	_test_sizes()
	await _test_real_view()
	print("KADOCALCIO_FORMATION_SCREEN_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_draft: 検査用の小さなチームの下書きと、その下書きを持つ一覧セッションを作ります]
#   処理: [1: 選手3人（GKなし）のチームを作ります; 2: 場所を一時フォルダにしたセッションへ下書きを入れます]
#   引数: []
#   戻り値: [TeamEditorSession: 下書きを持つセッション]
# }
func _session() -> TeamEditorSession:
	# 選手の配置は保存形式の文字列にし、画面の操作だけが値を変えるようにします。
	var team: Dictionary = {
		"チーム情報": {"チーム名": "試験チーム"},
		"選手一覧": [
			{"名前": "甲", "背番号": "1", "ポジション": "MF", "ポジションX": "3", "ポジションY": "4"},
			{"名前": "乙", "背番号": "2", "ポジション": "FW", "ポジションX": "7", "ポジションY": "2"},
			{"名前": "丙", "背番号": "3", "ポジション": "控え", "ポジションX": "0", "ポジションY": "0"},
		],
	}
	var session: TeamEditorSession = TeamEditorSession.new(TeamEditorLocations.new(_root_dir))
	session.draft = TeamEditorDraft.new(team)
	return session


# {
#   責務: [_click_at: 指定の位置へ左ボタンの押下と離しを送ります]
#   処理: [1: 押下を送ります; 2: 離しを送ります; 3: 反映を一フレーム待ちます]
#   引数: [point: 画面上の位置]
#   戻り値: [void: 入力を送ります]
# }
func _click_at(point: Vector2) -> void:
	await _mouse(point, true)
	await _mouse(point, false)


# {
#   責務: [_mouse: 左ボタンの押下・離しを1件送ります]
#   処理: [1: イベントを作ります; 2: 画面へ送り一フレーム待ちます]
#   引数: [point: 位置; pressed: 押下ならtrue]
#   戻り値: [void: 入力を送ります]
# }
func _mouse(point: Vector2, pressed: bool) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.global_position = point
	event.pressed = pressed
	root.push_input(event, true)
	await process_frame


# {
#   責務: [_drag_to: 押下した位置から指定の位置まで、左ボタンを押したまま動かします]
#   処理: [1: 押下を送ります; 2: 移動を送ります; 3: 離しを送ります]
#   引数: [from: 押下の位置; to: 離す位置]
#   戻り値: [void: 入力を送ります]
# }
func _drag_to(from: Vector2, to: Vector2) -> void:
	await _mouse(from, true)
	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.position = to
	motion.global_position = to
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion, true)
	await process_frame
	await _mouse(to, false)


# {
#   責務: [_key: キーを1回押して離します]
#   処理: [1: 押下のイベントを送ります; 2: 離しのイベントを送ります]
#   引数: [code: キーコード]
#   戻り値: [void: 入力を送ります]
# }
func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventKey = InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		root.push_input(event, true)
		await process_frame


# {
#   責務: [_test_formation_mouse_and_drag: 陣形の格子のクリック・ドラッグ・入れ替えを、下書きの結果と照合します]
#   処理: [1: 格子を画面へ置きます; 2: クリックで選択中の選手が移ることを確かめます; 3: ドラッグで別の選手が移ることを確かめます; 4: 使用中のマスへの移動で入れ替わることを確かめます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_formation_mouse_and_drag() -> void:
	var session: TeamEditorSession = _session()
	var grid: TeamEditorFormationGrid = _grid(session)
	var draft: TeamEditorDraft = session.draft
	draft.selected_player = 0
	await _click_at(grid.cell_rect(Vector2i(5, 5)).get_center())
	_expect(_position(draft, 0) == Vector2i(5, 5), "click moves the selected player to the cell")
	_expect(draft.dirty, "click on a new cell marks the draft dirty")
	# 選んでいない時に印を押すと、その選手を選んでドラッグします。
	draft.selected_player = -1
	await _drag_to(grid.cell_rect(Vector2i(7, 2)).get_center(), grid.cell_rect(Vector2i(2, 2)).get_center())
	_expect(_position(draft, 1) == Vector2i(2, 2), "drag moves the player to the released cell")
	_expect(draft.selected_player == 1, "pressing a player without a selection selects it")
	await _click_at(grid.cell_rect(Vector2i(2, 2)).get_center())
	_expect(_position(draft, 1) == Vector2i(2, 2), "placing on the same cell keeps the position")
	# 選手を選んでいる時は、使用中のマスを押すと入れ替えになります（Python参照と同じ）。
	draft.selected_player = 2
	await _click_at(grid.cell_rect(Vector2i(5, 5)).position + Vector2(1, 1))
	_expect(_position(draft, 2) == Vector2i(5, 5) and _position(draft, 0) == Vector2i(0, 0), "placing on an occupied cell swaps with the occupant")
	grid.queue_free()


# {
#   責務: [_test_formation_keyboard: キーボードだけでマスと選手を選び、配置できることを確かめます]
#   処理: [1: 格子へ焦点を当てます; 2: 矢印でマスを動かします; 3: Enterで選択中の選手を置き、[ ]で選手を選びます; 4: Gで GK 枠へ置きます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_formation_keyboard() -> void:
	var session: TeamEditorSession = _session()
	var grid: TeamEditorFormationGrid = _grid(session)
	var draft: TeamEditorDraft = session.draft
	grid.grab_focus()
	await process_frame
	draft.selected_player = 0
	grid.cursor = Vector2i(1, 1)
	await _key(KEY_RIGHT)
	await _key(KEY_DOWN)
	_expect(grid.cursor == Vector2i(2, 2), "arrow keys move the cursor")
	await _key(KEY_ENTER)
	_expect(_position(draft, 0) == Vector2i(2, 2), "enter places the selected player at the cursor")
	await _key(KEY_BRACKETRIGHT)
	_expect(draft.selected_player == 1, "] selects the next player")
	await _key(KEY_BRACKETLEFT)
	_expect(draft.selected_player == 0, "[ selects the previous player")
	await _key(KEY_G)
	_expect(_position(draft, 0) == Vector2i(8, 11), "G places the selected player in the keeper slot")
	grid.queue_free()


# {
#   責務: [_test_uniform_paint: ユニフォームの格子をクリックして描き、未保存の印を変化時だけ付けることを確かめます]
#   処理: [1: 胸の格子を画面へ置きます; 2: 色を変えずに描いても未保存にならないことを確かめます; 3: 色を変えて描くと未保存になり内容が変わることを確かめます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_uniform_paint() -> void:
	var session: TeamEditorSession = _session()
	var draft: TeamEditorDraft = session.draft
	var grid: TeamEditorUniformGrid = TeamEditorUniformGrid.new()
	var color: Array = ["P"]
	grid.rows_source = func() -> Array: return (draft.uniform()["パーツ"] as Dictionary)["胸"] as Array
	grid.resolve_color = func(value: String) -> Color: return Color(value) if value.begins_with("#") else Color(0.8, 0.2, 0.2)
	grid.paint_requested.connect(func(x: int, y: int) -> void: draft.edit_uniform("paint", "胸", str(color[0]), x, y))
	grid.position = Vector2.ZERO
	root.add_child(grid)
	grid.size = grid.get_combined_minimum_size()
	await process_frame
	var point: Vector2 = grid.position + Vector2(0.0, 0.0) + Vector2(grid.size.x / 12.0, grid.size.y / 12.0)
	await _click_at(point)
	_expect(not draft.dirty, "painting with the same default color keeps the draft clean")
	color[0] = "#2463A7"
	await _click_at(point)
	var rows: Array = (draft.uniform()["パーツ"] as Dictionary)["胸"] as Array
	_expect(str((rows[0] as Array)[0]) == "#2463A7" and draft.dirty, "painting with a new color changes the pixel and marks the draft")
	grid.queue_free()


# {
#   責務: [_test_uniform_files: 書出しの上書き確認、読込、壊れたファイルの拒否を確かめます]
#   処理: [1: 新規の書出しが成功することを確かめます; 2: 同名は確認なしで置き換えないことを確かめます; 3: 置き換えの許可で成功することを確かめます; 4: 読込で内容が入り、壊れたファイルは内容を変えないことを確かめます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_uniform_files() -> void:
	var session: TeamEditorSession = _session()
	var first: Dictionary = session.export_uniform()
	_expect((first["ok"] as bool), "first export writes the file")
	var again: Dictionary = session.export_uniform()
	_expect((again["exists"] as bool) and not (again["ok"] as bool), "an existing file is not replaced without confirmation")
	var replaced: Dictionary = session.export_uniform()
	_expect((replaced["ok"] as bool), "confirmed export replaces the file")
	var files: PackedStringArray = session.uniform_files()
	_expect(files.size() == 1 and files[0].get_file() == "試験チーム.uniform.json", "the exported file is listed")
	var broken: String = session.uniform_root().path_join("broken.uniform.json")
	var handle: FileAccess = FileAccess.open(broken, FileAccess.WRITE)
	handle.store_string("{\"形式\": \"カドカルチョユニフォーム\", \"ユニフォーム\": {}}")
	handle.close()
	var before: Variant = session.draft.info().get("ユニフォーム")
	_expect(not session.import_uniform(broken), "a broken uniform is refused")
	_expect(session.draft.info().get("ユニフォーム") == before, "a refused import keeps the content")
	# 既定の模様から変えておき、読込で内容が変わった時だけ未保存になることを確かめます。
	session.draft.edit_uniform("fill", "胸", "S")
	session.draft.dirty = false
	_expect(session.import_uniform(files[0]) and session.draft.dirty, "a valid uniform is imported and marks the draft")
	# 上書きの確認待ちは、一覧へ戻った時と新しい下書きを始めた時に持ち越しません。
	session.draft = _session().draft
	_expect((session.export_uniform()["exists"] as bool), "an existing export asks for confirmation first")
	_expect(session.back(), "going back to the list is allowed without unsaved changes")
	session.draft = _session().draft
	var after_back: Dictionary = session.export_uniform()
	_expect((after_back["exists"] as bool) and not (after_back["ok"] as bool), "going back clears the pending overwrite")
	session._start(_session().draft)
	_expect((session.export_uniform()["exists"] as bool), "a new draft clears the pending overwrite")


# {
#   責務: [_test_drag_cancel: ドラッグ中に選択が変わったら、離しても配置せず取り消すことを確かめます]
#   処理: [1: 選手0を選んで空いたマスを押します; 2: ドラッグ中に選択を選手1へ変えます; 3: 印の表示が止まり、離しても誰も配置されず未保存にならないことを確かめます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_drag_cancel() -> void:
	var session: TeamEditorSession = _session()
	var grid: TeamEditorFormationGrid = _grid(session)
	var draft: TeamEditorDraft = session.draft
	draft.selected_player = 0
	await _mouse(grid.cell_rect(Vector2i(5, 5)).get_center(), true)
	draft.selected_player = 1
	var to: Vector2 = grid.cell_rect(Vector2i(6, 6)).get_center()
	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.position = to
	motion.global_position = to
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion, true)
	await process_frame
	_expect(not grid._drag_is_current(), "the dragged token is not shown once the selection changes")
	await _mouse(to, false)
	_expect(_position(draft, 0) == Vector2i(3, 4) and _position(draft, 1) == Vector2i(7, 2), "a drag cancelled by a selection change places nobody")
	_expect(not draft.dirty, "a cancelled drag keeps the draft clean")
	grid.queue_free()


# {
#   責務: [_test_uniform_swatches: PとSの色見本が、チームの切り替えでチームカラーに合わせて変わり、同じ色では作り直さないことを確かめます]
#   処理: [1: チームカラーを決めて色見本を更新します; 2: 同じ色で更新した時に背景の枠が同じ物のままか確かめます; 3: チームを切り替えて色見本が変わることを確かめます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_uniform_swatches() -> void:
	var session: TeamEditorSession = _session()
	session.draft = TeamEditorDraft.new({"チーム情報": {"チーム名": "色", "チームカラー": "#2463A7"}, "選手一覧": []})
	var panel: TeamEditorUniformPanel = TeamEditorUniformPanel.new(session)
	root.add_child(panel)
	panel.refresh()
	var primary: StyleBoxFlat = panel.palette_buttons[0].get_theme_stylebox("normal") as StyleBoxFlat
	_expect(primary.bg_color.is_equal_approx(Color("#2463A7")), "the P swatch follows the team color")
	var secondary: StyleBoxFlat = panel.palette_buttons[1].get_theme_stylebox("normal") as StyleBoxFlat
	_expect(secondary.bg_color.is_equal_approx(panel._resolve("S")), "the S swatch is the darker team color")
	panel.refresh()
	_expect(panel.palette_buttons[0].get_theme_stylebox("normal") == primary, "an unchanged color keeps the swatch as it is")
	session.draft = TeamEditorDraft.new({"チーム情報": {"チーム名": "別", "チームカラー": "#F1C232"}, "選手一覧": []})
	panel.refresh()
	var switched: StyleBoxFlat = panel.palette_buttons[0].get_theme_stylebox("normal") as StyleBoxFlat
	_expect(switched.bg_color.is_equal_approx(Color("#F1C232")), "switching teams changes the P swatch")
	# 色見本は P・S に契約の uniform_palette を続けた列と一致し、直書きの色へ戻っていないことを確かめます。
	var contract_palette: Array = (TeamEditorContract.values()["editor_options"] as Dictionary)["uniform_palette"] as Array
	var expected_swatches: Array = ["P", "S"]
	for value: Variant in contract_palette:
		expected_swatches.append(str(value))
	_expect(panel._palette_values == expected_swatches, "the swatches are P, S and the contract uniform_palette")
	_expect(panel.palette_buttons.size() == expected_swatches.size(), "each swatch has one button")
	_expect(panel._palette_values.size() <= 18, "the swatches fit the 18 slot limit")
	panel.queue_free()


# {
#   責務: [_test_linked_uniforms: uniformsフォルダ自体がリンクの時、一覧・読込・書出しを拒否することを確かめます]
#   処理: [1: 本物のフォルダとリンクを作ります（作れなければ理由を出して飛ばします）; 2: 一覧が空で、読込と書出しが拒否されることを確かめます; 3: リンクを外し、本物のフォルダを消します]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_linked_uniforms() -> void:
	var base: String = _root_dir.path_join("link_case")
	var link: String = base.path_join("uniforms")
	var target: String = base.path_join("real_target")
	# 前回の残りを消します。リンクは外してから消し、リンク先の中身は触りません。
	_drop_link(link)
	_remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base)
	DirAccess.make_dir_recursive_absolute(target)
	var made: Dictionary = TeamUniformFile.write(target, "リンク先", UniformDecoder.normalize({}), false)
	_expect((made["ok"] as bool), "the real folder gets a valid uniform for the link check")
	var code: int = _make_link(link, target)
	if code != 0 or not DirAccess.dir_exists_absolute(link):
		print("SKIP: junction cannot be created here (mklink exit %d); link checks not run" % code)
		_drop_link(link)
		_remove_tree(base)
		return
	_expect(TeamUniformFile.is_linked_folder(link), "a junction is seen as a linked folder")
	var session: TeamEditorSession = TeamEditorSession.new(TeamEditorLocations.new(base))
	_expect(session.uniform_files().is_empty(), "a linked uniforms folder lists nothing")
	var read: Dictionary = TeamUniformFile.read(link, link.path_join("リンク先.uniform.json"))
	_expect(not (read["ok"] as bool), "reading through a linked uniforms folder is refused")
	var written: Dictionary = TeamUniformFile.write(link, "新規", UniformDecoder.normalize({}), false)
	_expect(not (written["ok"] as bool) and not FileAccess.file_exists(target.path_join("新規.uniform.json")), "writing through a linked uniforms folder is refused")
	_drop_link(link)
	_remove_tree(base)


# {
#   責務: [_make_link: 検査用のリンクを、このOSの方法で作ります]
#   処理: [1: Windowsはジャンクション（mklink /J）、それ以外はシンボリックリンク（ln -s）で作ります; 2: 終了コードを返します]
#   引数: [link: 作るリンクの絶対パス; target: リンク先の絶対パス]
#   戻り値: [int: 作成コマンドの終了コード（0で成功）]
# }
func _make_link(link: String, target: String) -> int:
	if OS.get_name() == "Windows":
		return OS.execute("cmd", PackedStringArray(["/c", "mklink", "/J", link.replace("/", "\\"), target.replace("/", "\\")]))
	return OS.execute("ln", PackedStringArray(["-s", target, link]))


# {
#   責務: [_drop_link: テストが作ったリンクだけを外します（リンク先の中身は消しません）]
#   処理: [1: リンクでなければ何もしません（実フォルダは消しません）; 2: Windowsはrmdir、それ以外はリンクだけを削除します]
#   引数: [link: 外すリンクの絶対パス]
#   戻り値: [void: リンクを外します]
# }
func _drop_link(link: String) -> void:
	if not DirAccess.dir_exists_absolute(link) or not TeamUniformFile.is_linked_folder(link):
		return
	if OS.get_name() == "Windows":
		OS.execute("cmd", PackedStringArray(["/c", "rmdir", link.replace("/", "\\")]))
	else:
		DirAccess.remove_absolute(link)


# {
#   責務: [_remove_tree: 検査用フォルダの中身を再帰的に消します]
#   処理: [1: 項目を列挙して順に消します; 2: フォルダは再帰で消します]
#   引数: [path: 消すフォルダの絶対パス]
#   戻り値: [void: フォルダを消します]
# }
func _remove_tree(path: String) -> void:
	# 呼び出し側で、検査用の一時フォルダだけを渡します。
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return
	for entry: String in dir.get_files():
		DirAccess.remove_absolute(path.path_join(entry))
	for folder: String in dir.get_directories():
		_remove_tree(path.path_join(folder))
	DirAccess.remove_absolute(path)


# {
#   責務: [_test_placement_numbers: 配置の整数の読み方が、Pythonのint()と同じく数字の間の_だけを許すことを確かめます]
#   処理: [1: 数字の間の_を含む値を整数にします; 2: 先頭・末尾・連続の_や小数などを拒否することを確かめます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_placement_numbers() -> void:
	_expect(TeamEditorFormationPlace._py_int("1_0") == 10, "an underscore between digits is read as Python int() does")
	_expect(TeamEditorFormationPlace._py_int("-1_0") == -10, "a signed number with an underscore is read")
	_expect(TeamEditorFormationPlace._py_int(" 1_0 ") == 10, "surrounding spaces are still ignored")
	for text: String in ["_10", "10_", "1__0", "10.0", "1 0", "1_ 0"]:
		_expect(TeamEditorFormationPlace._py_int(text) == null, "a malformed integer is refused: " + text)


# {
#   責務: [_test_sizes: 陣形の格子とユニフォームの格子が、最小の画面（1280x720）に収まる大きさであることを確かめます]
#   処理: [1: 陣形の格子の最小の大きさを求めます; 2: ユニフォームの格子の大きさを求めます; 3: どちらも画面の中に収まることを確かめます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_sizes() -> void:
	var grid: TeamEditorFormationGrid = TeamEditorFormationGrid.new()
	var minimum: Vector2 = grid.get_combined_minimum_size()
	_expect(minimum.x <= 1280.0 and minimum.y <= 720.0, "formation grid fits 1280x720")
	grid.queue_free()
	var uniform: TeamEditorUniformGrid = TeamEditorUniformGrid.new()
	_expect(uniform.get_combined_minimum_size().x <= 1280.0 and uniform.get_combined_minimum_size().y <= 720.0, "uniform grid fits 1280x720")
	uniform.queue_free()


# {
#   責務: [_grid: 陣形の格子を画面へ置き、下書きと結び付けます]
#   処理: [1: 格子を作ります; 2: 選手一覧と選択、配置と選択の要求を結びます; 3: 画面へ置いて一フレーム待ちます]
#   引数: [session: 下書きを持つセッション]
#   戻り値: [TeamEditorFormationGrid: 画面に置いた格子]
# }
func _grid(session: TeamEditorSession) -> TeamEditorFormationGrid:
	var grid: TeamEditorFormationGrid = TeamEditorFormationGrid.new()
	grid.players_source = func() -> Array: return session.draft.players()
	grid.selected_source = func() -> int: return session.draft.selected_player
	grid.place_requested.connect(func(x: int, y: int) -> void: session.place_player(x, y))
	grid.select_requested.connect(func(index: int) -> void: session.draft.selected_player = index)
	grid.position = Vector2.ZERO
	root.add_child(grid)
	grid.size = grid.get_combined_minimum_size()
	return grid


# {
#   責務: [_position: 選手の配置を整数の座標で返します]
#   処理: [1: 選手の配置の文字列を整数にします]
#   引数: [draft: 下書き; index: 選手の添字]
#   戻り値: [Vector2i: 配置（X, Y）]
# }
func _position(draft: TeamEditorDraft, index: int) -> Vector2i:
	var player: Dictionary = draft.players()[index] as Dictionary
	return Vector2i(int(str(player["ポジションX"])), int(str(player["ポジションY"])))


# {
#   責務: [_expect: 条件の成否を数え、満たされなければ詳細を残します]
#   処理: [1: 件数を増やします; 2: 満たされなければ失敗を増やし詳細を出します]
#   引数: [condition: 満たすべき条件; detail: 失敗時の説明]
#   戻り値: [void: 件数と失敗数を更新します]
# }
func _expect(condition: Variant, detail: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("Formation screen assertion: " + detail)


# {
#   責務: [_test_real_view: 実際のチームエディタ画面を開き、陣形とユニフォームの操作を画面の部品から行って確かめます]
#   処理: [1: メニューから開き、チームを作ります; 2: 陣形の区分でクリック・ドラッグ・キーボード・ひな形を操作します; 3: ユニフォームで描画・全面塗り・書出し・読込を操作します; 4: 保存して保存先を検査器に通し、画面の大きさを確かめます]
#   引数: []
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _test_real_view() -> void:
	var data_root: String = _root_dir.path_join("real_view").replace("\\", "/")
	DirAccess.make_dir_recursive_absolute(data_root.path_join("teams"))
	OS.set_environment("KADOCALCIO_DATA_ROOT", data_root)
	var app: KadocalcioBootstrap = BOOTSTRAP_SCENE.instantiate() as KadocalcioBootstrap
	root.add_child(app)
	await _settle()
	await _click_at(((app.page as GodotMainMenuView).route_buttons[2] as Button).get_global_rect().get_center())
	var view: GodotTeamEditorView = app.page as GodotTeamEditorView
	_expect(view != null, "the menu opens the team editor")
	if view == null:
		app.queue_free()
		return
	await _click_at(view.list_panel.create_button.get_global_rect().get_center())
	_expect(view.session.draft != null, "the list creates a team through the real button")
	await _click_at(view.tab_buttons[1].get_global_rect().get_center())
	var players: TeamEditorPlayerPanel = view.player_panel
	var draft: TeamEditorDraft = view.session.draft
	var section_count: int = players.sections.size()
	await _click_at(players.section_buttons[section_count - 1].get_global_rect().get_center())
	var grid: TeamEditorFormationGrid = players.formation_grid
	_expect(grid.is_visible_in_tree(), "the formation section shows the grid")
	# 選手を一覧から選び、マスをクリックして移動させます。
	players.list.select(0)
	players.list.item_selected.emit(0)
	await _click_at(_global_cell(grid, Vector2i(5, 5)))
	_expect(_position(draft, 0) == Vector2i(5, 5), "a click on a cell moves the selected player")
	# 別の選手を選んでから、ドラッグで移動させます。
	players.list.select(1)
	players.list.item_selected.emit(1)
	await _drag_to(_global_cell(grid, _position(draft, 1)), _global_cell(grid, Vector2i(2, 8)))
	_expect(_position(draft, 1) == Vector2i(2, 8), "a drag moves the selected player")
	# キーボードでマスを動かし、Enterで配置します。
	grid.grab_focus()
	await _key(KEY_RIGHT)
	await _key(KEY_ENTER)
	_expect(_position(draft, 1) == Vector2i(3, 8), "keyboard moves the cursor and places the player")
	await _key(KEY_BRACKETRIGHT)
	_expect(draft.selected_player == 2, "the bracket key selects the next player")
	# GK枠を押すと、選択中の選手がGKへ入ります。既にGKがいれば入れ替わります。
	players.list.select(2)
	players.list.item_selected.emit(2)
	var keeper_before: Vector2i = _position(draft, 2)
	await _click_at(grid.get_global_transform() * grid.gk_rect().get_center())
	_expect(_position(draft, 2) == Vector2i(8, 11), "a click on the GK box places the selected player as keeper")
	players.list.select(0)
	players.list.item_selected.emit(0)
	var keeper_now: Vector2i = _position(draft, 0)
	await _click_at(grid.get_global_transform() * grid.gk_rect().get_center())
	_expect(_position(draft, 0) == Vector2i(8, 11) and _position(draft, 2) == keeper_now, "a keeper already in the box is swapped out")
	_expect(keeper_before != Vector2i(8, 11), "the keeper test started from a non-keeper position")
	# ひな形を画面の部品から適用します。
	var before_template: Array = draft.players().duplicate(true)
	players.formation_template.select(1)
	await _click_at(_find_button(view, "ひな形を適用").get_global_rect().get_center())
	_expect(draft.players() != before_template and draft.dirty, "the template applies from the formation section")
	_check_bounds(view)
	# ユニフォームで色を選び、描いて全面を塗ります。
	await _click_at(view.tab_buttons[3].get_global_rect().get_center())
	var uniform_panel: TeamEditorUniformPanel = view.uniform_panel
	await _click_at(uniform_panel.palette_buttons[5].get_global_rect().get_center())
	var pixel_grid: TeamEditorUniformGrid = uniform_panel.grid
	await _click_at(pixel_grid.get_global_transform() * (pixel_grid.size / 12.0))
	var chest: Array = (draft.uniform()["パーツ"] as Dictionary)["胸"] as Array
	_expect(str((chest[0] as Array)[0]) == "#2463A7", "a click paints the pixel with the chosen color")
	await _click_at(_find_button(view, "全面を塗る").get_global_rect().get_center())
	chest = (draft.uniform()["パーツ"] as Dictionary)["胸"] as Array
	_expect(str((chest[5] as Array)[5]) == "#2463A7", "fill paints the whole part")
	_check_bounds(view)
	# 書出しは二度押しで置き換え、読込は一覧のボタンから行います。
	await _click_at(uniform_panel.export_button.get_global_rect().get_center())
	_expect(uniform_panel.status.text.contains("書き出し"), "the first export writes the file: " + uniform_panel.status.text)
	await _click_at(uniform_panel.export_button.get_global_rect().get_center())
	_expect(uniform_panel.status.text.contains("置き換え"), "the second press asks for confirmation")
	await _click_at(uniform_panel.export_button.get_global_rect().get_center())
	_expect(uniform_panel.status.text.contains("書き出し"), "the confirmed export replaces the file")
	var import_button: Button = _find_button(uniform_panel.files, "読込")
	await _click_at(import_button.get_global_rect().get_center())
	_expect(uniform_panel.status.text.contains("読み込み"), "a listed uniform is imported: " + uniform_panel.status.text)
	_check_bounds(view)
	# 保存したJSONを試合側の検証に通し、指摘が無いことを確かめます。
	_expect(draft.match_errors().is_empty(), "the draft passes the payload checks before saving")
	_expect(view.session.save(), "the team saves: " + view.session.message)
	var saved: String = view.session.locations.write_root.path_join(draft.source_relative)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(saved))
	_expect(parsed is Dictionary and TeamPayloadValidator.validate(parsed, draft.source_relative).is_empty(), "the saved JSON passes TeamPayloadValidator")
	# 画面の大きさは論理座標の1280x720に収めます（余白は stretch で吸収します）。
	_expect(view.get_combined_minimum_size().x <= 1280.0 and view.get_combined_minimum_size().y <= 720.0, "the editor minimum size fits 1280x720")
	app.queue_free()


# {
#   責務: [_global_cell: 陣形のマスの画面上の中心を求めます]
#   処理: [1: マスの中心を格子の座標から求めます; 2: 格子の変換で画面の座標へ直します]
#   引数: [grid: 陣形の格子; cell: マス]
#   戻り値: [Vector2: 画面上の位置]
# }
func _global_cell(grid: TeamEditorFormationGrid, cell: Vector2i) -> Vector2:
	return grid.get_global_transform() * grid.cell_rect(cell).get_center()


# {
#   責務: [_find_button: 指定の画面の中から、文字の一致する押しボタンを探します]
#   処理: [1: 画面の中の押しボタンを列挙します; 2: 文字が一致する最初の押しボタンを返します]
#   引数: [scope: 探す範囲の部品; text: ボタンの文字]
#   戻り値: [Button: 見つかったボタン（無ければ検査を失敗にして空のボタンを返します）]
# }
func _find_button(scope: Node, text: String) -> Button:
	for node: Node in scope.find_children("*", "Button", true, false):
		if (node as Button).text == text:
			return node as Button
	_expect(false, "button is present: " + text)
	return Button.new()


# {
#   責務: [_settle: 画面の配置と入力の反映を待ちます]
#   処理: [1: 数フレーム進めます]
#   引数: []
#   戻り値: [void: 反映後に戻ります]
# }
func _settle() -> void:
	for _frame: int in 4:
		await process_frame


# {
#   責務: [_check_bounds: 見えている操作部品が1280x720の内側にあることを確かめます]
#   処理: [1: 見えている操作部品の矩形を列挙します; 2: 画面外に出ているものを失敗にします; 3: スクロールの中の部品は横の範囲だけ確かめます]
#   引数: [view: 画面]
#   戻り値: [void: 結果は検査の件数に数えます]
# }
func _check_bounds(view: Control) -> void:
	var bounds: Rect2 = Rect2(Vector2.ZERO, Vector2(1280, 720))
	for node: Node in view.find_children("*", "Control", true, false):
		var control: Control = node as Control
		if not control.is_visible_in_tree() or not (control is BaseButton or control is LineEdit or control is ItemList or control is RichTextLabel or control is TextEdit or control is Label):
			continue
		var rect: Rect2 = control.get_global_rect()
		var inside: bool = bounds.grow(1).encloses(rect)
		var parent: Node = control.get_parent()
		while parent != null and parent != view and not parent is ScrollContainer:
			parent = parent.get_parent()
		if parent is ScrollContainer:
			inside = rect.position.x >= -1.0 and rect.end.x <= 1281.0
		_expect(inside, "control within canvas: %s %s" % [control.get_class(), rect])
