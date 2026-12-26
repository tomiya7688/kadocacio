# {
#   責務: [リーグ戦を開始の画面を一時フォルダだけで操作して検査します]
#   フィールド: [_failures: 失敗した検査の数; _assertions: 実行した検査の数]
#   補足: [--data-rootの一時フォルダだけを読み書きします]
# }
extends SceneTree
## リーグ戦を開始する画面の検査です。--data-rootの一時フォルダだけを読み書きします。

const BOOTSTRAP_SCENE: PackedScene = preload("res://scenes/app/bootstrap.tscn")
const TEAM_SOURCE_FOLDER: String = "teams/kadoka_original_A"

var _failures: int = 0
var _assertions: int = 0


# {
#   責務: [_initialize: 引数を読み、リーグ戦を開始する画面の検査を開始します]
#   処理: [1: 検査を次のフレームに実行します]
#   引数: []
#   戻り値: [void: 検査の結果は_runが決めます]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: メニューから画面を開き、一覧・新規・再開・削除・戻るを順に確かめます]
#   処理: [1: 一時フォルダをデータ基準にし有効なチームを2件以上コピーします; 2: メニューから開き空の一覧を確かめます; 3: 作成・重複・壊れたファイル・再開・削除を操作します; 4: 戻るで終了します]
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
	var data_root: String = args[at + 1].replace("\\", "/")
	_copy_teams(data_root)
	var saves: String = data_root.path_join("user_data/saves")
	OS.set_environment("KADOCALCIO_DATA_ROOT", data_root)
	var app: KadocalcioBootstrap = BOOTSTRAP_SCENE.instantiate() as KadocalcioBootstrap
	root.add_child(app)
	await _settle()
	_expect(app.catalog.teams.size() >= 2, "two valid teams are loaded")
	await _click((app.page as GodotMainMenuView).route_buttons[0])
	_expect(app.current_route == "league_start" and app.page is GodotLeagueStartView, "menu opens the league start screen")
	var view: GodotLeagueStartView = app.page as GodotLeagueStartView
	_expect(view.name_field.has_focus(), "the name field has focus")
	_expect(view.save_list.item_count == 0 and view.message_label.text.contains("セーブデータはまだありません"), "empty list is explained")
	_expect(not DirAccess.dir_exists_absolute(saves), "listing does not write saves")
	await _check_create(view, saves)
	await _check_broken_and_resume(view, saves)
	await _check_delete(view, saves)
	await _check_stale_delete(view, saves)
	await _click(view.back_button)
	_expect(app.current_route == "menu", "back returns to the menu")
	app.queue_free()
	await _settle()
	if _failures == 0:
		print("KADOCALCIO_LEAGUE_START_SCREEN_TESTS: ok %d" % _assertions)
	else:
		print("KADOCALCIO_LEAGUE_START_SCREEN_TESTS: %d failures" % _failures)
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_copy_teams: リポジトリの既定チームから有効なJSONを一時フォルダへ写します]
#   処理: [1: 既定の探索元を実パスで求めます（データ基準の環境変数は使いません）; 2: 先頭の2件のJSONを写します]
#   引数: [data_root: 一時のデータ基準]
#   戻り値: [void: 一時フォルダにteams/を作ります]
# }
func _copy_teams(data_root: String) -> void:
	var repository: String = ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	var source: String = repository.path_join(TEAM_SOURCE_FOLDER)
	var target: String = data_root.path_join("teams")
	DirAccess.make_dir_recursive_absolute(target)
	var names: Array = []
	for name: String in DirAccess.get_files_at(source):
		if name.ends_with(".json"):
			names.append(name)
	names.sort()
	for name: String in names.slice(0, 2):
		var file: FileAccess = FileAccess.open(target.path_join(name), FileAccess.WRITE)
		file.store_buffer(FileAccess.get_file_as_bytes(source.path_join(name)))
		file.close()


# {
#   責務: [_check_create: 新規開始と同名の重複、概要の表示を確かめます]
#   処理: [1: 名前「テスト」で作ると テスト.json ができ一覧が1件になります; 2: 同じ名前で作ると テスト_2.json ができます]
#   引数: [view: 画面; saves: セーブ置き場]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_create(view: GodotLeagueStartView, saves: String) -> void:
	view.name_field.text = "テスト"
	await _click(view.create_button)
	_expect(FileAccess.file_exists(saves.path_join("テスト.json")), "create writes the save")
	_expect(view.save_list.item_count == 1 and view.message_label.text == "新しいリーグ戦を作成しました", "created save is listed: " + view.message_label.text)
	_expect(view.detail.text.contains("リーグ数") and view.detail.text.contains("参加チーム数"), "summary shows counts")
	await _click(view.create_button)
	_expect(FileAccess.file_exists(saves.path_join("テスト_2.json")) and view.save_list.item_count == 2, "same name gets a new file")


# {
#   責務: [_check_broken_and_resume: 壊れたセーブの行が再開できないことと、正常なセーブの再開を確かめます]
#   処理: [1: 壊れたJSONを置いて再読込し、その行を選ぶと再開が無効になることを確かめます; 2: 正常なテスト.jsonを選んで再開し、状態が入ることを確かめます]
#   引数: [view: 画面; saves: セーブ置き場]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_broken_and_resume(view: GodotLeagueStartView, saves: String) -> void:
	var broken: FileAccess = FileAccess.open(saves.path_join("壊れた.json"), FileAccess.WRITE)
	broken.store_string("{invalid")
	broken.close()
	view.refresh()
	_expect(view.save_list.item_count == 3, "broken save is listed")
	await _select(view, "壊れた.json")
	_expect(view.resume_button.disabled, "error row cannot be resumed")
	_expect(view.save_list.get_item_text(_row(view, "壊れた.json")).contains("エラー"), "error row says why")
	await _select(view, "テスト.json")
	_expect(not view.resume_button.disabled, "loadable row can be resumed")
	await _click(view.resume_button)
	_expect(view.session.current_state != null and view.message_label.text == "セーブデータを読み込みました", "resume loads the save: " + view.message_label.text)
	var direct: Dictionary = view.session.resume("テスト.json")
	_expect(direct["ok"] == true and direct["saved"] == true, "normal resume reports saved: " + str(direct))
	_expect(view.detail.text.contains("テスト"), "summary follows the loaded save")


# {
#   責務: [_check_delete: 削除が確認を挟み、2回目で消えることを確かめます]
#   処理: [1: テスト_2.jsonを選んで1回押すと残り「削除する」表示になります; 2: 2回目で消えます]
#   引数: [view: 画面; saves: セーブ置き場]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_delete(view: GodotLeagueStartView, saves: String) -> void:
	await _select(view, "テスト_2.json")
	await _click(view.delete_button)
	_expect(FileAccess.file_exists(saves.path_join("テスト_2.json")), "first delete only asks")
	_expect(view.delete_button.text == "削除する" and view.message_label.text.contains("もう一度"), "confirmation is shown")
	await _click(view.delete_button)
	_expect(not FileAccess.file_exists(saves.path_join("テスト_2.json")), "second delete removes the save")
	_expect(view.message_label.text == "セーブデータを削除しました" and view.save_list.item_count == 2, "deleted save leaves the list")


# {
#   責務: [_check_stale_delete: 保存先が読込中の枠からずれた後でも、読込中の枠の削除で現在の状態が外れることを確かめます]
#   処理: [1: 読込中のテスト.jsonがあることを確かめます; 2: セッションの保存先を置き場に無い「他.json」へ書き換えて、失敗後の状態を模擬します; 3: テスト.jsonを選んで2回押し、消えて現在の状態が空になることを確かめます]
#   引数: [view: 画面; saves: セーブ置き場]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_stale_delete(view: GodotLeagueStartView, saves: String) -> void:
	_expect(view.session.current_state != null, "a save is loaded before the stale check")
	view.session.store.save_path = saves.path_join("他.json")
	await _select(view, "テスト.json")
	await _click(view.delete_button)
	await _click(view.delete_button)
	_expect(not FileAccess.file_exists(saves.path_join("テスト.json")), "stale check removes the loaded save")
	_expect(view.session.current_state == null, "deleting the loaded save clears the current state")


# {
#   責務: [_row: ファイル名の行番号を返します]
#   処理: [1: 一覧の情報のファイル名を比べます]
#   引数: [view: 画面; file_name: 置き場直下のファイル名]
#   戻り値: [int: 行番号（無ければ-1）]
# }
func _row(view: GodotLeagueStartView, file_name: String) -> int:
	for index: int in view.save_list.item_count:
		if str((view.save_list.get_item_metadata(index) as Dictionary)["file_name"]) == file_name:
			return index
	return -1


# {
#   責務: [_select: 一覧の行を選び、選択の反映を待ちます]
#   処理: [1: 行を選んで選択イベントを送ります; 2: 反映を待ちます]
#   引数: [view: 画面; file_name: 選ぶファイル名]
#   戻り値: [void: 選択を変えます]
# }
func _select(view: GodotLeagueStartView, file_name: String) -> void:
	var row: int = _row(view, file_name)
	_expect(row >= 0, "listed " + file_name)
	view.save_list.select(row)
	view.save_list.item_selected.emit(row)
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
#   責務: [_expect: 条件を数え、失敗を報告します]
#   処理: [1: 件数を増やします; 2: trueでなければ失敗にします]
#   引数: [condition: 判定値; description: 失敗時の説明]
#   戻り値: [void: 結果を記録します]
# }
func _expect(condition: Variant, description: String) -> void:
	_assertions += 1
	if not (condition is bool and condition as bool):
		_failures += 1
		push_error("Assertion failed: " + description)
