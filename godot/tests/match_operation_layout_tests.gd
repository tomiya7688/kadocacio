# {
#   責務: [match_operation_layout_tests: 試合中の操作の画面（通常の試合・中断の確認・スキップ中・試合終了）が4つの画面サイズで重ならず、指定があれば撮影もします]
#   フィールド: [_assertionsと_failures: 検査の件数; _data_root: 検査用の隔離フォルダ; _shot: 撮影先（空なら撮らない）; _app: 起動画面]
#   補足: [実行は -- --data-root <空の一時フォルダ> [--shot <出力先>]。撮影は描画のある実行（xvfb-runとgl_compatibility）でだけ行われます]
# }
extends SceneTree

const TEAM_FILES: Array[String] = ["kadoka_original_A/AOBA UNITED.json", "kadoka_original_A/京都パープルズ.json"]
const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(960, 540), Vector2i(1024, 768)]
const SHOT_SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(960, 540)]
const NEAR_END_SECONDS: float = 5390.0

var _assertions: int = 0
var _failures: int = 0
var _data_root: String = ""
var _shot: String = ""
const MID_SECONDS: float = 1200.0
var _app: KadocalcioBootstrap


# {
#   責務: [_initialize: 引数を読み、隔離フォルダを整えてから画面の検査を始めます]
#   処理: [1: 引数を読む; 2: 公開チームを写す; 3: 検査を次のフレームで実行する]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for index: int in args.size() - 1:
		if args[index] == "--data-root":
			_data_root = args[index + 1]
		elif args[index] == "--shot":
			_shot = args[index + 1]
	if _data_root.is_empty() or not _prepare_teams():
		_expect(false, "data root with public teams is required")
		_finish()
		return
	OS.set_environment("KADOCALCIO_DATA_ROOT", _data_root)
	_run.call_deferred()


# {
#   責務: [_run: 起動画面を作り、画面サイズごとに通常・確認・スキップ・終了の画面を検査します]
#   処理: [1: 起動画面を作る; 2: 各サイズで4つの画面を作って配置を確かめる; 3: 指定があれば撮影する]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	_app = (load("res://scenes/app/bootstrap.tscn") as PackedScene).instantiate() as KadocalcioBootstrap
	root.add_child(_app)
	await _settle()
	for size: Vector2i in SIZES:
		root.size = size
		await _settle()
		await _check_screens(size)
	_app.queue_free()
	await _settle()
	_finish()


# {
#   責務: [_check_screens: 1つのサイズで、通常・確認・スキップ中・試合終了の配置を確かめ、撮影の指定があれば撮ります]
#   処理: [1: 試合を始めて通常の配置を確かめる; 2: 確認欄を出して確認欄の中の配置を確かめる; 3: 続けてスキップを始め、途中の配置を確かめる; 4: 終わり近くの試合を終わらせ、試合終了の配置を確かめる]
#   引数: [size: 画面の大きさ]
#   戻り値: [void]
# }
func _check_screens(size: Vector2i) -> void:
	var label: String = "%dx%d" % [size.x, size.y]
	var shoot: bool = not _shot.is_empty() and SHOT_SIZES.has(size)
	_app.show_route("match_test")
	await _settle()
	_app.start_match(_session())
	await _settle()
	var view: GodotMatchView = _app.page as GodotMatchView
	view.playback.time_budget_usec = 0
	view.playback.set_speed(1)
	for index: int in 120:
		view.playback.advance(0.05)
	view.refresh(0.0)
	await _settle()
	_check_layout(view, label + " playing", 8)
	if shoot:
		await _capture("%s_playing.png" % label)
	view.request_leave()
	await _settle()
	_check_layout(view._abort_dialog, label + " confirm", 4)
	if shoot:
		await _capture("%s_confirm.png" % label)
	view.cancel_leave()
	await _settle()
	# 途中の時刻から最小の刻み数で始め、スキップの途中の画面を撮ります。
	view.session.kernel._state.clock.game_time = MID_SECONDS
	view.start_skip(1)
	for index: int in 3:
		await process_frame
	_check_layout(view, label + " skipping", 6)
	if shoot:
		await _capture("%s_skipping.png" % label)
	if shoot:
		# 撮影では時計を直接動かさず、実際のスキップで最後まで進めて終了画面を撮ります（既定の上限で進めます）。
		view.skip.frame_usec = MatchSkipRunner.frame_usec_for(100)
		for index: int in 20000:
			if view.hud.result_panel.visible or not is_instance_valid(view):
				break
			await process_frame
	else:
		_near_end(view)
		for index: int in 400:
			if view.hud.result_panel.visible or not is_instance_valid(view):
				break
			await process_frame
	await _settle()
	_expect(view.hud.result_panel.visible and view.hud.result_rematch_button.visible and not view.league_watch, label + " result offers a rematch")
	_check_layout(view, label + " result", 4)
	if shoot:
		await _capture("%s_result.png" % label)
	view.hud.result_back_button.pressed.emit()
	await _settle()


# {
#   責務: [_check_layout: 見えている部品が画面内にあり、互いに重ならないことを確かめます]
#   処理: [1: 表示中の文字と操作部品を集める; 2: 画面の範囲と相互の重なりを調べる; 3: 件数が足りなければ失敗にする]
#   引数: [node: 調べる画面の部品の親; label: 失敗時の表示名; minimum: 部品の最低件数]
#   戻り値: [void]
# }
func _check_layout(node: Node, label: String, minimum: int) -> void:
	var bounds: Rect2 = root.get_visible_rect().grow(1)
	var rects: Array[Rect2] = []
	var names: Array[String] = []
	for found: Node in node.find_children("*", "Control", true, false):
		var control: Control = found as Control
		if not control.is_visible_in_tree() or not (control is BaseButton or control is Label or control is LineEdit or control is ItemList or control is RichTextLabel):
			continue
		if control is Label and (control as Label).text.is_empty():
			continue
		var rect: Rect2 = control.get_global_rect()
		var item_name: String = control.accessibility_name if not control.accessibility_name.is_empty() else control.get_class()
		_expect(bounds.encloses(rect), "%s inside canvas: %s %s" % [label, item_name, rect])
		for index: int in rects.size():
			_expect(not rects[index].grow(-1).intersects(rect), "%s overlap: %s / %s" % [label, names[index], item_name])
		rects.append(rect)
		names.append(item_name)
	_expect(rects.size() >= minimum, "%s has controls: %d" % [label, rects.size()])


# {
#   責務: [_capture: 撮影先がある時だけ画面をPNGで保存します]
#   処理: [1: 描画の完了を待つ; 2: 撮影先を作って保存する]
#   引数: [file: ファイル名]
#   戻り値: [void]
# }
func _capture(file: String) -> void:
	if _shot.is_empty() or DisplayServer.get_name() == "headless":
		return
	await _settle()
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(_shot)
	_expect(root.get_texture().get_image().save_png(_shot.path_join(file)) == OK, "screenshot " + file)


# {
#   責務: [_near_end: 時計を終わり近くに置き、スキップや終了の画面を短い時間で出せるようにします]
#   処理: [1: 前半終了済みにして時計を終わり近くへ置く]
#   引数: [view: 観戦画面]
#   戻り値: [void]
# }
func _near_end(view: GodotMatchView) -> void:
	view.session.kernel._state.clock.halftime_done = true
	view.session.kernel._state.clock.game_time = NEAR_END_SECONDS


# {
#   責務: [_session: 固定の種で中立地の試合を作ります]
#   処理: [1: 隔離フォルダの公開チームを読む; 2: 中立地で開始する]
#   引数: []
#   戻り値: [MatchViewSession: 開始済みの試合]
# }
func _session() -> MatchViewSession:
	var teams: Array[TeamDefinition] = TeamJsonRepository.new().discover(PackedStringArray([_data_root.path_join("teams")])).teams
	return MatchViewSession.create(teams[0], teams[1], "NEUTRAL", "424242")


# {
#   責務: [_expect: 条件を1件数え、失敗なら名前を出力します]
#   処理: [1: 件数を増やし、条件が偽なら失敗を数えて出力する]
#   引数: [condition: 条件; label: 失敗時の名前]
#   戻り値: [void]
# }
func _expect(condition: bool, label: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("FAIL: " + label)


# {
#   責務: [_finish: 件数を出して終了します]
#   処理: [1: 件数の行を出す; 2: 失敗が無ければ0で終わる]
#   引数: []
#   戻り値: [void]
# }
func _finish() -> void:
	print("KADOCALCIO_MATCH_OPERATION_LAYOUT_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_settle: 画面の配置と入力の反映を待ちます]
#   処理: [1: 数フレーム進める]
#   引数: []
#   戻り値: [void]
# }
func _settle() -> void:
	for index: int in 4:
		await process_frame


# {
#   責務: [_prepare_teams: 公開チームを隔離フォルダへ写します]
#   処理: [1: フォルダを作って複製する]
#   引数: []
#   戻り値: [bool: 成功ならtrue]
# }
func _prepare_teams() -> bool:
	var source: String = ProjectSettings.globalize_path("res://../teams").simplify_path()
	for file: String in TEAM_FILES:
		var target: String = _data_root.path_join("teams").path_join(file)
		DirAccess.make_dir_recursive_absolute(target.get_base_dir())
		if DirAccess.copy_absolute(source.path_join(file), target) != OK:
			return false
	return true
