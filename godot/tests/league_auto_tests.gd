# {
#   責務: [リーグのオート進行を、Python参照の規則と、実際の画面の進行・停止・失敗・観戦で検査します]
#   フィールド: [_oracle: Python版で求めた参照値; _shot: 画面の保存先（空なら撮りません）; _app: 起動した画面]
#   補足: [--data-rootの一時フォルダだけを読み書きします。補助の関数は進行画面の検査を引き継ぎます]
# }
extends "res://tests/league_progress_screen_tests.gd"

var _oracle: Dictionary = {}
var _shot: String = ""
var _app: KadocalcioBootstrap


# {
#   責務: [_run: 規則の照合の後に、進行と画面の検査を順に行います]
#   処理: [1: 参照値を読み照合します; 2: 一時フォルダで起動し、各場合を新しいセーブで確かめます]
#   引数: []
#   戻り値: [void: 失敗があれば終了コード1にします]
# }
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var data_at: int = args.find("--data-root")
	var oracle_at: int = args.find("--oracle")
	var shot_at: int = args.find("--shot")
	if data_at < 0 or oracle_at < 0:
		push_error("--data-root and --oracle are required")
		quit(2)
		return
	if shot_at >= 0:
		_shot = args[shot_at + 1].replace("\\", "/")
	_oracle = JSON.parse_string(FileAccess.get_file_as_string(args[oracle_at + 1])) as Dictionary
	_check_rules()
	var data_root: String = args[data_at + 1].replace("\\", "/")
	_copy_teams(data_root)
	OS.set_environment("KADOCALCIO_DATA_ROOT", data_root)
	_app = BOOTSTRAP_SCENE.instantiate() as KadocalcioBootstrap
	root.add_child(_app)
	await _settle()
	_write_template(data_root, _app.catalog)
	_app.league_play = _fake_play
	await _check_screen_and_year()
	await _check_long_year(data_root)
	await _check_stop_and_cancel()
	await _check_hidden_history()
	await _check_failures()
	await _check_missing_team_and_past()
	await _check_controller_stops()
	await _check_watch_modes()
	await _check_watch_interruptions()
	await _check_past_leftovers("過去7", 5, 5, 7)
	await _check_past_leftovers("過去3と5の当日", 3, 5, 5)
	await _check_past_leftovers("過去3と5の後日", 3, 5, 7)
	await _check_menu_transitions()
	_app.queue_free()
	await _settle()
	_finish()


# {
#   責務: [_finish: 件数を示して終了します]
#   処理: [1: 規定の目印と件数を出し、失敗があれば終了コード1にします]
#   引数: []
#   戻り値: [void]
# }
func _finish() -> void:
	print("KADOCALCIO_LEAGUE_AUTO_TESTS: %s %d" % ["ok" if _failures == 0 else "NG %d/" % _failures, _assertions])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_rules: 観戦の選択・速さ・指定チームをPython参照と照合します]
#   処理: [1: 参照の各場合を同じ入力で求めて比べます; 2: 件数を番号で割る選び方を注入します]
#   引数: []
#   戻り値: [void]
# }
func _check_rules() -> void:
	var speeds: Array = (_oracle["speeds"] as Array).map(func(value: float) -> int: return int(value))
	_expect(Array(LeagueAutoConfig.speeds()) == speeds, "speeds match SPEED_OPTIONS")
	var modes: Array = _oracle["modes"] as Array
	_expect(modes.size() == LeagueAutoConfig.WATCH_MODES.size(), "mode count")
	for index: int in modes.size():
		var entry: Dictionary = modes[index] as Dictionary
		_expect(LeagueAutoConfig.WATCH_MODES[index] == entry["mode"] and LeagueAutoConfig.WATCH_MODE_LABELS[entry["mode"]] == entry["label"], "mode %d" % index)
	for case: Dictionary in _oracle["choices"]:
		var config: LeagueAutoConfig = LeagueAutoConfig.new()
		config.watch_mode = case["mode"]
		config.speed_multiplier = 3
		config.focus_team_id = case["focus"]
		var ids: Array = LeagueAutoRules.watch_candidates(case["fixtures"] as Array, config).map(func(fixture: Dictionary) -> String: return fixture["id"])
		var index: int = int(case["index"] as float)
		var chosen: Dictionary = LeagueAutoRules.choose_watch_fixture(case["fixtures"] as Array, config, func(count: int) -> int: return index % count)
		var label: String = "%s %s %s %d" % [case["list"], case["mode"], case["focus"], index]
		_expect(ids == case["candidates"] and str(chosen.get("id", "")) == case["chosen"] and config.watch_mode == case["normalized_mode"], "choice " + label)
	for case: Dictionary in _oracle["speed_cases"]:
		var config: LeagueAutoConfig = LeagueAutoConfig.new()
		config.speed_multiplier = int(case["speed"] as float)
		config.normalize()
		_expect(config.speed_multiplier == int(case["normalized"] as float), "speed %s" % case["speed"])
	for case: Dictionary in _oracle["focus"]:
		var state: LeagueSeasonState = LeagueSeasonState.new()
		state.team_choices = case["choices"]
		state.fixtures = case["fixtures"]
		for name: String in case["leagues"]:
			state.selected_leagues[name] = true
		for name: String in case["tournaments"]:
			state.selected_tournaments[name] = true
		var choices: Array = LeagueAutoRules.focus_choices(state)
		var ids: Array = choices.map(func(choice: Dictionary) -> String: return choice["id"])
		var config: LeagueAutoConfig = LeagueAutoConfig.new()
		config.focus_team_id = case["focus"]
		var found: bool = LeagueAutoRules.resolve_focus(choices, config)
		_expect(ids == case["expected"] and config.focus_team_id == case["resolved"] and found == not ids.is_empty(), "focus " + str(case["name"]))


# {
#   責務: [_new_save: セーブ選択から新しいセーブを作り、進行画面を開きます]
#   処理: [1: オートの設定を方法に合わせ、選ぶ試合を先頭にします; 2: 一時フォルダの前のセーブを消し、作成して進行画面へ移ります]
#   引数: [name: セーブ名; mode: 観戦の方法]
#   戻り値: [GodotLeagueProgressView: 進行画面]
# }
func _new_save(name: String, mode: String) -> GodotLeagueProgressView:
	_set_mode("ok")
	_app.auto_progress.stop(null)
	_app.auto_progress.config = LeagueAutoConfig.new()
	_app.auto_progress.config.watch_mode = mode
	_app.auto_progress.pick = func(_count: int) -> int: return 0
	# 開始画面は全セーブを読むため、前の場合のセーブを一時フォルダから消して検査の時間を抑えます。
	var folder: String = OS.get_environment("KADOCALCIO_DATA_ROOT").path_join("user_data/saves")
	if DirAccess.dir_exists_absolute(folder):
		for file_name: String in DirAccess.get_files_at(folder):
			DirAccess.remove_absolute(folder.path_join(file_name))
	_app.show_route("league_start")
	await _settle()
	var start: GodotLeagueStartView = _app.page as GodotLeagueStartView
	start.name_field.text = name
	await _click(start.create_button)
	await _click(start.progress_button)
	return _app.page as GodotLeagueProgressView


# {
#   責務: [_view: 今の進行画面を返します]
#   処理: [1: 画面を型付きで返します]
#   引数: []
#   戻り値: [GodotLeagueProgressView: 進行画面（違う画面ならnull）]
# }
func _view() -> GodotLeagueProgressView:
	return _app.page as GodotLeagueProgressView


# {
#   責務: [_start_auto: 設定欄を開いて開始します]
#   処理: [1: オートのボタンを押し、開始を押します]
#   引数: []
#   戻り値: [void]
# }
func _start_auto() -> void:
	await _click(_view().auto_button)
	await _click(_view().auto_dialog.start_button)


# {
#   責務: [_frames: 指定の数だけ画面を進めます]
#   処理: [1: フレームを待ちます]
#   引数: [count: フレーム数]
#   戻り値: [void]
# }
func _frames(count: int) -> void:
	for frame: int in count:
		await process_frame


# {
#   責務: [_capture: 指定があれば画面を1280x720と960x540で保存します]
#   処理: [1: 大きさを変えて描画を待ち、画像を保存します]
#   引数: [name: ファイル名の元]
#   戻り値: [void]
# }
func _capture(name: String) -> void:
	if _shot.is_empty():
		return
	var original: Vector2i = root.size
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(960, 540)]:
		root.size = size
		await _settle()
		await RenderingServer.frame_post_draw
		DirAccess.make_dir_recursive_absolute(_shot)
		_expect(root.get_texture().get_image().save_png(_shot.path_join("%s_%d.png" % [name, size.y])) == OK, "screenshot " + name)
	root.size = original
	await _settle()


# {
#   責務: [_check_dialog_fits: 設定欄の部品が画面に収まり、重ならないことを確かめます]
#   処理: [1: 3つの大きさで矩形を調べます]
#   引数: []
#   戻り値: [void]
# }
func _check_dialog_fits() -> void:
	var dialog: GodotLeagueAutoDialog = _view().auto_dialog
	var original: Vector2i = root.size
	for size: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = size
		await _settle()
		var screen: Rect2 = _view().get_global_rect().grow(0.5)
		var controls: Array = [dialog.mode_select, dialog.speed_select, dialog.team_select, dialog.cancel_button, dialog.start_button]
		for index: int in controls.size():
			var rect: Rect2 = (controls[index] as Control).get_global_rect()
			_expect(screen.encloses(rect) and not (controls[index] as Control).accessibility_name.is_empty() if controls[index] is OptionButton else screen.encloses(rect), "dialog fits %s %d" % [size, index])
			for other: int in range(index + 1, controls.size()):
				_expect(not rect.grow(-0.5).intersects((controls[other] as Control).get_global_rect()), "dialog parts do not overlap %s" % size)
	root.size = original
	await _settle()


# {
#   責務: [_check_screen_and_year: 設定欄のキーボード操作と、オート中の画面を確かめます]
#   処理: [1: 設定欄を開いて閉じ、選択を確かめます; 2: Enterで開始し、手動の操作が無効なことを確かめます; 3: 設定画面の表示中は進まないことを確かめて停止します]
#   引数: []
#   戻り値: [void]
# }
func _check_screen_and_year() -> void:
	var view: GodotLeagueProgressView = await _new_save("通し", LeagueAutoConfig.WATCH_RANDOM)
	view.auto_button.grab_focus()
	await _key(KEY_ENTER)
	_expect(view.auto_dialog.visible and not view.body.visible and view.auto_dialog.mode_select.has_focus(), "enter opens the dialog and focuses the first choice")
	_expect(view.auto_dialog.team_select.disabled, "team choice is disabled unless focus mode")
	view.auto_dialog.mode_select.select(2)
	view.auto_dialog.mode_select.item_selected.emit(2)
	_expect(not view.auto_dialog.team_select.disabled and view.auto_dialog.team_select.item_count == 4, "focus mode enables the four teams")
	view.auto_dialog.speed_select.select(3)
	view.auto_dialog.speed_select.item_selected.emit(3)
	view.auto_dialog.team_select.select(1)
	view.auto_dialog.team_select.item_selected.emit(1)
	await _check_dialog_fits()
	await _capture("dialog")
	await _click(view.auto_dialog.cancel_button)
	var config: LeagueAutoConfig = _app.auto_progress.config
	_expect(view.body.visible and not _app.auto_progress.running and config.watch_mode == "FOCUS" and config.speed_multiplier == 5 and not config.focus_team_id.is_empty(), "cancel keeps the choices and does not start")
	await _click(view.auto_button)
	view.auto_dialog.mode_select.select(1)
	view.auto_dialog.mode_select.item_selected.emit(1)
	view.auto_dialog.start_button.grab_focus()
	_set_mode("gate")
	await _key(KEY_ENTER)
	await _wait_until(func() -> bool: return view.session.is_busy())
	_expect(_app.auto_progress.running and view.auto_button.text == view.AUTO_STOP_TEXT and not view.auto_button.disabled, "stop is enabled while computing")
	for button: Button in [view.day_button, view.matchday_button, view.pending_button, view.save_button, view.back_button, view.watch_button, view.schedule.reserve_button]:
		_expect(button.disabled, "manual operations are disabled: " + button.text)
	for check: CheckBox in view.competition_checks.values():
		_expect(check.disabled, "competition switches are disabled")
	var day: int = view.session.state.day
	view.session.advance_day()
	view.session.compute_pending()
	view.session.toggle("league", "Aリーグ")
	_expect(view.session.state.day == day and view.session.state.selected_leagues.has("Aリーグ"), "session refuses manual operations during auto")
	await _capture("running")
	# 設定画面の表示中は進みません。
	_app.open_settings()
	_expect(_app.settings.auto_stop_button.visible, "settings offers auto stop")
	_set_mode("ok")
	await _wait_until(func() -> bool: return not view.session.is_busy())
	day = view.session.state.day
	await _frames(20)
	_expect(view.session.state.day == day and _app.auto_progress.running, "settings pauses auto")
	_app.close_settings()
	await _click(view.auto_button)
	_expect(not _app.auto_progress.running and view.session.message == LeagueAutoProgress.STOPPED, "stop message: " + view.session.message)


# {
#   責務: [_check_long_year: 4チーム1リーグと杯を観戦なしで1年以上動かし、消化数と順位表の試合数を照合します]
#   処理: [1: 定義を4チームの1リーグに置き換えて作成します; 2: 2年目まで待って停止します; 3: 履歴の結果・順位表・セーブの件数を照合し、定義を戻します]
#   引数: [data_root: 一時のデータ基準]
#   戻り値: [void]
# }
func _check_long_year(data_root: String) -> void:
	var path: String = data_root.path_join("leagues.json")
	var original: String = FileAccess.get_file_as_string(path)
	var ids: Array = []
	for team: TeamDefinition in _app.catalog.teams:
		ids.append(team.team_id)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"リーグ一覧": [{"リーグ名": "Aリーグ", "開幕日": 14, "最終節日": 330, "上位リーグ": "", "所属チーム": ids.slice(0, 4)}],
		"トーナメント一覧": [{"トーナメント名": "杯", "対象リーグ一覧": ["Aリーグ"], "開始希望日": 40}]}))
	file.close()
	# 定義は開始画面の状態が読み込んで持つため、メニューへ戻して読み直させます。
	_app.show_route("menu")
	await _settle()
	var view: GodotLeagueProgressView = await _new_save("年間", LeagueAutoConfig.WATCH_NONE)
	var computed: int = _computed
	await _start_auto()
	await _wait_until(func() -> bool: return view.session.state.year >= 2, 40000)
	_app.auto_progress.stop(view.session, LeagueAutoProgress.STOPPED)
	await _wait_until(func() -> bool: return not view.session.is_busy())
	var history: Dictionary = view.session.state.history[0] as Dictionary
	var entry: Dictionary = (history["leagues"] as Dictionary)["Aリーグ"] as Dictionary
	var regular: int = (entry["results"] as Array).size()
	var table_total: int = 0
	for row: Dictionary in entry["standings"]:
		table_total += int(JsonValue.number(row["played"], 0.0))
	var all_count: int = (history["results"] as Array).size()
	print("AUTO_RUN: year=%d matchdays=%d year1_results=%d regular=%d standings_games=%d computed=%d" % [view.session.state.year, _app.auto_progress.matchdays, all_count, regular, table_total / 2, _computed - computed])
	_expect(regular == 12 and table_total == regular * 2 and all_count == regular + 3, "standings count every regular result and the cup finishes")
	var saved: Dictionary = _saved_path("年間")
	_expect(_played(saved["fixtures"] as Array) == _played(view.session.state.fixtures), "the save file holds the results")
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(original)
	file.close()
	_app.show_route("menu")
	await _settle()


# {
#   責務: [_saved_path: 名前のセーブのJSONを読みます]
#   処理: [1: 置き場の下のファイルを読みます]
#   引数: [name: セーブ名]
#   戻り値: [Dictionary: セーブの内容]
# }
func _saved_path(name: String) -> Dictionary:
	return _saved(_app._league_session.store.save_dir.path_join(name + ".json"))


# {
#   責務: [_check_stop_and_cancel: 計算中の停止は最後まで記録し、中止はオートも止め、セーブ選択への移動は破棄することを確かめます]
#   処理: [1: 止まる計算で停止し、許可して結果を確かめます; 2: 中止とセーブ選択への移動を確かめます]
#   引数: []
#   戻り値: [void]
# }
func _check_stop_and_cancel() -> void:
	var view: GodotLeagueProgressView = await _new_save("停止", LeagueAutoConfig.WATCH_NONE)
	_set_mode("gate")
	await _start_auto()
	await _wait_until(func() -> bool: return view.session.is_busy())
	var total: int = view.session.batch.total
	var day: int = view.session.state.day
	await _click(view.auto_button)
	_expect(not _app.auto_progress.running and view.session.is_busy() and view.session.message == LeagueAutoProgress.STOPPED, "stop keeps the matches running")
	_set_mode("ok")
	await _wait_until(func() -> bool: return not view.session.is_busy())
	await _frames(10)
	_expect(view.session.pending_fixtures().is_empty() and view.session.batch.completed == total and view.session.state.day == day, "the day is finished and not advanced")
	_expect(view.session.message == LeagueAutoProgress.STOPPED and not view.day_button.disabled, "the stop message remains and manual buttons return: " + view.session.message)

	_set_mode("gate")
	await _start_auto()
	await _wait_until(func() -> bool: return view.session.is_busy())
	await _click(view.cancel_button)
	await _wait_until(func() -> bool: return not view.session.is_busy())
	await _frames(10)
	_expect(not _app.auto_progress.running and view.session.message.begins_with("中止しました"), "cancel stops auto: " + view.session.message)
	var pending: int = view.session.pending_fixtures().size()
	_expect(pending > 0, "cancelled matches remain unplayed")

	# 残った過去の試合は、次の試合日へ進む前に計算します。
	_set_mode("gate")
	await _start_auto()
	await _wait_until(func() -> bool: return view.session.is_busy())
	day = view.session.state.day
	_expect(view.session.batch.total == pending, "leftovers are computed before advancing")
	var left: LeagueProgressSession = view.session
	_app.show_route("league_start")
	await _settle()
	_expect(not _app.auto_progress.running and left.state.day == day and not left.is_busy(), "leaving the screen stops auto and joins the thread")


# {
#   責務: [_check_hidden_history: オート中も、見えていないチーム別の戦績は集計しないことを確かめます]
#   処理: [1: 戦績を開いて日程タブへ移り、オートで複数の試合を消化します; 2: 戦績が読まれないことと、成績タブへ戻ると読むことを確かめます]
#   引数: []
#   戻り値: [void]
# }
func _check_hidden_history() -> void:
	var view: GodotLeagueProgressView = await _new_save("隠れた戦績", LeagueAutoConfig.WATCH_NONE)
	await _click(view.history_button)
	view.tabs.current_tab = 1
	await _settle()
	var shows: int = view.team_history.show_count
	await _start_auto()
	await _wait_until(func() -> bool: return _played(view.session.state.fixtures) >= 2)
	_expect(_app.auto_progress.running and view.team_history.show_count == shows, "a hidden history is not read during auto")
	_app.auto_progress.stop(view.session, LeagueAutoProgress.STOPPED)
	await _wait_until(func() -> bool: return not view.session.is_busy())
	view.tabs.current_tab = 0
	await _settle()
	_expect(view.team_history.show_count > shows, "the history is read when it becomes visible")


# {
#   責務: [_check_failures: 計算の失敗と保存の失敗で止まり、繰り返さないことを確かめます]
#   処理: [1: 失敗する計算; 2: 開始の保存の失敗; 3: 計算中の保存の失敗]
#   引数: []
#   戻り値: [void]
# }
func _check_failures() -> void:
	var view: GodotLeagueProgressView = await _new_save("失敗", LeagueAutoConfig.WATCH_NONE)
	_set_mode("fail")
	await _start_auto()
	await _wait_until(func() -> bool: return not _app.auto_progress.running)
	var computed: int = _computed
	var day: int = view.session.state.day
	await _frames(20)
	_expect(_computed == computed and view.session.state.day == day and _played(view.session.state.fixtures) == 0, "a failed day is not repeated")
	_expect(view.session.message.begins_with("オート進行を停止しました: ") and view.session.message.contains("偽の失敗"), "failure reason: " + view.session.message)

	view = await _new_save("保存失敗", LeagueAutoConfig.WATCH_NONE)
	_app._league_session.store.failed_save_path = _app._league_session.store.save_path
	computed = _computed
	await _start_auto()
	await _wait_until(func() -> bool: return not _app.auto_progress.running)
	await _frames(10)
	_expect(_computed == computed and view.session.message == LeagueAutoProgress.SAVE_FAILED and view.message_label.text.contains("保存に失敗しました"), "a save failure stops before computing: " + view.message_label.text)
	_app._league_session.store.failed_save_path = ""

	view = await _new_save("計算中の保存失敗", LeagueAutoConfig.WATCH_NONE)
	_set_mode("gate")
	await _start_auto()
	await _wait_until(func() -> bool: return view.session.is_busy())
	_app._league_session.store.failed_save_path = _app._league_session.store.save_path
	_set_mode("ok")
	await _wait_until(func() -> bool: return not view.session.is_busy())
	await _frames(10)
	_expect(not _app.auto_progress.running and view.message_label.text.contains("保存に失敗しました"), "a failure while computing stops auto: " + view.message_label.text)
	var played: int = _played(view.session.state.fixtures)
	_expect(played > 0, "computed results stay in memory")
	_app._league_session.store.failed_save_path = ""
	await _click(view.save_button)
	_expect(_played(_saved_path("計算中の保存失敗")["fixtures"] as Array) == played, "a retry writes each result once")


# {
#   責務: [_check_missing_team_and_past: チームが欠けた試合は未消化で残して止まることを確かめます]
#   処理: [1: 次の試合日のチームを1つ欠けさせて開始します; 2: 他の試合だけ計算して止まり、繰り返さないことを確かめます]
#   引数: []
#   戻り値: [void]
# }
func _check_missing_team_and_past() -> void:
	var view: GodotLeagueProgressView = await _new_save("欠け", LeagueAutoConfig.WATCH_RANDOM)
	var first: Dictionary = view.session.next_fixtures()[0] as Dictionary
	var missing: String = str(first["id"])
	view.session.state.choices_by_id.erase(str(first["home_id"]))
	await _start_auto()
	await _wait_until(func() -> bool: return not _app.auto_progress.running)
	# 両チームがある試合を観戦している場合は、止まらないので先に終えます。
	await _frames(10)
	if _app.current_route == "match_view":
		await _finish_match(_app.page as GodotMatchView, 1, 0)
		await _wait_until(func() -> bool: return _app.current_route == "league_progress")
		await _wait_until(func() -> bool: return not _app.auto_progress.running)
		view = _view()
	await _wait_until(func() -> bool: return not view.session.is_busy())
	var day: int = view.session.state.day
	await _frames(20)
	_expect(view.session.state.fixture_by_id(missing).get("played") != true and view.session.state.day == day, "the teamless match stays unplayed")
	_expect(view.session.message.contains("チームデータが見つかりません"), "teamless reason: " + view.session.message)


# {
#   責務: [_check_controller_stops: 開始できない場合と、試合が無い・年が進まない場合の停止を確かめます]
#   処理: [1: 画面を介さず状態の管理を直接呼びます]
#   引数: []
#   戻り値: [void]
# }
func _check_controller_stops() -> void:
	var view: GodotLeagueProgressView = await _new_save("停止条件", LeagueAutoConfig.WATCH_NONE)
	var store: LeagueSaveStore = _app._league_session.store
	var auto: LeagueAutoProgress = LeagueAutoProgress.new()
	var empty: LeagueSeasonState = LeagueSeasonState.new()
	var session: LeagueProgressSession = LeagueProgressSession.new(store, empty)
	_expect(not auto.start(session) and session.message == LeagueAutoProgress.NEED_SELECTION and not auto.step(session), "no selection does not start")
	empty.selected_leagues["無い"] = true
	auto.config.watch_mode = LeagueAutoConfig.WATCH_FOCUS
	_expect(not auto.start(session) and session.message == LeagueAutoProgress.NO_FOCUS, "focus without teams does not start")
	auto.config.watch_mode = LeagueAutoConfig.WATCH_NONE
	store.save_path = ""
	_expect(auto.start(session) and not auto.start(session), "starts once")
	_expect(auto.step(session) and not auto.running, "a league without matches stops")
	_expect(session.message == LeagueAutoProgress.NO_FIXTURES or session.message == LeagueAutoProgress.SAVE_FAILED, "no fixtures: " + session.message)
	# 一時の置き場へ保存できる状態でも確かめます。
	store.save_path = store.save_dir.path_join("空.json")
	session = LeagueProgressSession.new(store, view.session.state)
	view.session.state.definitions = []
	view.session.state.tournaments = []
	view.session.state.fixtures = []
	_expect(auto.start(session) and auto.step(session), "step on an empty season")
	_expect(not auto.running and session.message == LeagueAutoProgress.NO_FIXTURES and view.session.state.year == 2, "no matches in the next year: " + session.message)
	var stuck: LeagueProgressSession = StuckSession.new(store, view.session.state)
	_expect(auto.start(stuck) and auto.step(stuck) and not auto.running and stuck.message == LeagueAutoProgress.NO_SEASON, "a season that does not advance stops: " + stuck.message)
	_expect(not auto.wait_result(10.0), "stopped auto does not count the result delay")
	auto.running = true
	_expect(not auto.wait_result(-1.0) and not auto.wait_result(1.0) and auto.wait_result(0.6) and not auto.wait_result(0.1), "result delay is 1.5 seconds")


# {
#   責務: [StuckSession: 年が進まないセッションの代用品です]
#   フィールド: []
# }
class StuckSession:
	extends LeagueProgressSession

	# {
	#   責務: [start_next_season: 翌年へ進めない場合を返します]
	#   処理: [1: 何もせずfalseを返します]
	#   引数: []
	#   戻り値: [bool: 常にfalse]
	# }
	func start_next_season() -> bool:
		return false


# {
#   責務: [_watch_started: 観戦画面が開くまで待ちます]
#   処理: [1: 画面の名前が観戦になるまで進めます]
#   引数: []
#   戻り値: [GodotMatchView: 観戦画面]
# }
func _watch_started() -> GodotMatchView:
	await _wait_until(func() -> bool: return _app.current_route == "match_view")
	return _app.page as GodotMatchView


# {
#   責務: [_check_watch_modes: ランダム観戦と指定チームの観戦が、記録して次へ続くことを確かめます]
#   処理: [1: 速さを指定してランダム観戦し、結果の後に自動で戻り、次の観戦へ続くことを確かめます; 2: 指定チームの試合だけを観戦することを確かめます]
#   引数: []
#   戻り値: [void]
# }
func _check_watch_modes() -> void:
	await _new_save("観戦", LeagueAutoConfig.WATCH_RANDOM)
	_app.auto_progress.config.speed_multiplier = 5
	await _start_auto()
	var seen: Array = []
	for round_index: int in 3:
		var watching: GodotMatchView = await _watch_started()
		var id: String = _app._league_match_id
		seen.append(id)
		_expect(watching.session.kernel._state.speed_multiplier == 5, "watch speed")
		if round_index == 0:
			await _capture("watching")
		await _finish_match(watching, 2, 1)
		await _frames(5)
		_expect(_app.current_route == "match_view", "the result stays for a moment")
		await _wait_until(func() -> bool: return _app.current_route == "league_progress")
		_expect(_fixture_played(_app, id) and _result_count(_app, id) <= 1, "watched result is recorded once: " + id)
		_expect(_app.auto_progress.running, "auto continues")
	_expect(seen.size() == 3 and seen[0] != seen[1] and seen[1] != seen[2], "each day watches another match: %s" % [seen])
	_app.auto_progress.stop(null)

	await _new_save("指定", LeagueAutoConfig.WATCH_FOCUS)
	var state: LeagueSeasonState = _view().session.state
	var focus: String = str((state.fixtures[0] as Dictionary)["away_id"])
	_app.auto_progress.config.focus_team_id = focus
	await _start_auto()
	for round_index: int in 2:
		var watching: GodotMatchView = await _watch_started()
		var fixture: Dictionary = _app._league_session.current_state.fixture_by_id(_app._league_match_id)
		_expect(focus == str(fixture["home_id"]) or focus == str(fixture["away_id"]), "only the focus team is watched")
		await _finish_match(watching, 0, 0 if fixture.get("fixture_type") == "REGULAR" else 1)
		await _wait_until(func() -> bool: return _app.current_route == "league_progress")
	_app.auto_progress.stop(null)


# {
#   責務: [_check_past_leftovers: 現在日以前に残った2試合が、誤停止も繰り返しも無く消化されてから日付が進むことを確かめます]
#   処理: [1: リーグの試合を複製して2試合を指定の日へ置き、現在日を設定します; 2: 観戦を順に最後まで進めます; 3: 両方が1回ずつ記録されるまで日付が進まず、停止しないことを確かめます]
#   引数: [name: セーブ名; first_day: 1件目の日; second_day: 2件目の日; today: 現在日]
#   戻り値: [void]
# }
func _check_past_leftovers(name: String, first_day: int, second_day: int, today: int) -> void:
	await _new_save(name, LeagueAutoConfig.WATCH_RANDOM)
	var session: LeagueProgressSession = _view().session
	var first: Dictionary = {}
	for fixture: Dictionary in session.state.fixtures:
		if fixture.get("league", "") == "Aリーグ" and fixture.get("fixture_type", "") == "REGULAR":
			first = fixture
			break
	var second: Dictionary = first.duplicate(true)
	second["id"] = str(first["id"]) + "-2"
	first["day"] = first_day
	second["day"] = second_day
	session.state.fixtures.insert(session.state.fixtures.find(first) + 1, second)
	session.state.day = today
	var ids: Array = [str(first["id"]), str(second["id"])]
	var watched: Array = []
	await _start_auto()
	for round_index: int in 3:
		await _wait_until(func() -> bool: return _app.current_route == "match_view" or not _app.auto_progress.running)
		if not _app.auto_progress.running or not ids.has(_app._league_match_id):
			break
		watched.append(_app._league_match_id)
		_expect(_app._league_session.current_state.day == today, "the day does not advance while leftovers remain: " + name)
		await _finish_match(_app.page as GodotMatchView, 2, 1)
		await _wait_until(func() -> bool: return _app.current_route == "league_progress")
	var state: LeagueSeasonState = _app._league_session.current_state
	_expect(_app.auto_progress.running, "no false stop: %s %s" % [name, _view().session.message if _app.current_route == "league_progress" else ""])
	_expect(state.fixture_by_id(str(ids[0])).get("played") == true and state.fixture_by_id(str(ids[1])).get("played") == true, "both leftovers are played: " + name)
	_expect(not watched.is_empty() and watched[0] == ids[0] and (watched.size() < 2 or watched[1] == ids[1]), "each leftover is watched at most once: %s %s" % [name, watched])
	_app.auto_progress.stop(null)
	_app.show_route("menu")
	await _settle()


# {
#   責務: [_check_menu_transitions: 進行画面の計算中と観戦中にメニューへ移ると、オートが止まることを確かめます]
#   処理: [1: 計算中にメニューへ移り、停止・待ち合わせ・未記録を確かめます; 2: 観戦中にメニューへ移り、停止と未記録を確かめます]
#   引数: []
#   戻り値: [void]
# }
func _check_menu_transitions() -> void:
	var view: GodotLeagueProgressView = await _new_save("メニュー計算中", LeagueAutoConfig.WATCH_NONE)
	_set_mode("gate")
	await _start_auto()
	await _wait_until(func() -> bool: return view.session.is_busy())
	var left: LeagueProgressSession = view.session
	var day: int = left.state.day
	_app.show_route("menu")
	await _settle()
	await _frames(10)
	_expect(_app.current_route == "menu" and not _app.auto_progress.running and not left.is_busy() and left.state.day == day and _played(left.state.fixtures) == 0, "the menu stops auto while computing")
	_set_mode("ok")

	await _new_save("メニュー観戦中", LeagueAutoConfig.WATCH_RANDOM)
	await _start_auto()
	await _watch_started()
	var id: String = _app._league_match_id
	var watched_state: LeagueSeasonState = _app._league_session.current_state
	_app.show_route("menu")
	await _settle()
	await _frames(20)
	_expect(_app.current_route == "menu" and not _app.auto_progress.running and watched_state.fixture_by_id(id).get("played") != true, "the menu stops auto while watching")


# {
#   責務: [_check_watch_interruptions: 途中でやめる・停止・閉じる・保存の失敗・開始できない観戦で、二重記録と繰り返しが無いことを確かめます]
#   処理: [1: 各場合を新しいセーブで確かめます]
#   引数: []
#   戻り値: [void]
# }
func _check_watch_interruptions() -> void:
	await _new_save("中断", LeagueAutoConfig.WATCH_RANDOM)
	await _start_auto()
	var watching: GodotMatchView = await _watch_started()
	var id: String = _app._league_match_id
	await _click(watching.hud.back_button)
	# 途中の「戻る」は確認欄を出します。確認欄で中断した時だけ、記録せずに戻ります。
	_expect(watching.is_leave_open() and _app.current_route == "match_view", "back while running asks first")
	await _click(watching._abort_dialog.abort_button)
	await _frames(20)
	_expect(_app.current_route == "league_progress" and not _app.auto_progress.running and not _fixture_played(_app, id), "leaving midway stops auto without recording")
	_expect(_view().session.message.contains(LeagueAutoProgress.UNRECORDED), "midway message: " + _view().session.message)

	await _new_save("観戦中の停止", LeagueAutoConfig.WATCH_RANDOM)
	await _start_auto()
	watching = await _watch_started()
	id = _app._league_match_id
	_app.open_settings()
	await _click(_app.settings.auto_stop_button)
	_expect(not _app.settings.visible and not _app.auto_progress.running and _app.current_route == "match_view", "stop while watching keeps the match")
	await _finish_match(watching, 3, 0)
	await create_timer(1.8).timeout
	_expect(_app.current_route == "match_view", "a stopped auto does not leave the result")
	await _click(watching.hud.result_back_button)
	await _wait_until(func() -> bool: return not _view().session.is_busy())
	await _frames(10)
	_expect(_fixture_played(_app, id) and _result_count(_app, id) == 1 and _view().session.pending_fixtures().is_empty(), "the stopped match and the rest are recorded once")
	_expect(_view().session.message == LeagueAutoProgress.STOPPED, "stop message after watching: " + _view().session.message)

	await _new_save("閉じる", LeagueAutoConfig.WATCH_RANDOM)
	var quits: Array = []
	_app.quit_action = func() -> void: quits.append(true)
	await _start_auto()
	watching = await _watch_started()
	id = _app._league_match_id
	await _finish_match(watching, 1, 0)
	_app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await create_timer(1.8).timeout
	_expect(quits.size() == 1 and not _app.auto_progress.running and _app.current_route == "match_view", "closing stops auto")
	_expect(_played_in_file(_app._league_session.store.save_path, id) and _result_count(_app, id) == 1, "closing records the watched result once")

	await _new_save("観戦の保存失敗", LeagueAutoConfig.WATCH_RANDOM)
	await _start_auto()
	watching = await _watch_started()
	id = _app._league_match_id
	_app._league_session.store.failed_save_path = _app._league_session.store.save_path
	await _finish_match(watching, 1, 0)
	await _wait_until(func() -> bool: return _app.current_route == "league_progress")
	await _wait_until(func() -> bool: return not _view().session.is_busy())
	await _frames(20)
	_expect(not _app.auto_progress.running and _app.current_route == "league_progress" and _result_count(_app, id) == 1, "a save failure after watching stops auto")
	_expect(_view().message_label.text.contains("保存に失敗"), "save reason: " + _view().message_label.text)
	_app._league_session.store.failed_save_path = ""

	await _new_save("開始不可", LeagueAutoConfig.WATCH_NONE)
	_set_mode("gate")
	await _start_auto()
	_app.watch_league_fixture("無い試合")
	_expect(not _app.auto_progress.running and _view().session.message == LeagueAutoProgress.UNSTARTABLE, "an unstartable watch stops auto")
	_set_mode("ok")
	await _wait_until(func() -> bool: return not _view().session.is_busy())
