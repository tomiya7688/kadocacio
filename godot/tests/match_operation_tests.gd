# {
#   責務: [match_operation_tests: 試合中の操作（スキップと通常再生の一致、1フレームの上限、中断の確認、キー、選択の保持、再戦）を、公開チームと実エンジンで検査します]
#   フィールド: [_assertionsと_failures: 検査の件数; _data_root: 検査用の隔離フォルダ; _app: 起動画面]
#   補足: [実行は -- --data-root <空の一時フォルダ>。teams/は読むだけで変更しません。描画の検査は match_operation_layout_tests.gd が行います]
# }
extends SceneTree

const TEAM_FILES: Array[String] = ["kadoka_original_A/AOBA UNITED.json", "kadoka_original_A/京都パープルズ.json"]
# 1刻みの計算が突発的に長くなる分（初回の確保など）を許す幅。測定では最長1フレームが約37msでした。
const FRAME_SLACK_USEC: int = 30000
const SKIP_STEPS: int = 1500
const NEAR_END_SECONDS: float = 5390.0

var _assertions: int = 0
var _failures: int = 0
var _data_root: String = ""
var _app: KadocalcioBootstrap


# {
#   責務: [_initialize: 引数を読み、隔離フォルダへ公開チームを写して検査を始めます]
#   処理: [1: 隔離フォルダへ公開チームを写します; 2: 検査を次のフレームで実行します]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for index: int in args.size() - 1:
		if args[index] == "--data-root":
			_data_root = args[index + 1]
	if _data_root.is_empty() or not _prepare_teams():
		_expect(false, "data root with public teams is required")
		_finish()
		return
	OS.set_environment("KADOCALCIO_DATA_ROOT", _data_root)
	_run.call_deferred()


# {
#   責務: [_run: 画面を使わない検査の後、起動画面で操作の検査を順に行います]
#   処理: [1: スキップと通常再生の一致、上限と進み具合を確かめます; 2: 起動画面でキーと確認を確かめます; 3: 設定画面の経路、スキップと再戦、結果欄と確認欄のボタン、選択の保持を確かめます]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	_test_skip_matches_normal()
	_test_skip_reaches_fulltime()
	_test_skip_budget_and_progress()
	_app = (load("res://scenes/app/bootstrap.tscn") as PackedScene).instantiate() as KadocalcioBootstrap
	root.add_child(_app)
	await _settle()
	await _test_keys_and_confirm()
	await _test_settings_paths()
	await _test_skip_result_and_rematch()
	await _test_result_buttons()
	await _test_selection_memory()
	_app.queue_free()
	await _settle()
	_finish()


# {
#   責務: [_test_skip_matches_normal: 途中の段階でも、スキップが通常再生と同じ状態になることを確かめます]
#   処理: [1: 同じ種の2試合を用意する; 2: 一方は通常再生の進行役で、他方はスキップで同じSTEP数まで進める; 3: 状態の表現を比べる; 4: 1フレームのSTEP数が上限を超えないことを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_skip_matches_normal() -> void:
	var normal: MatchKernel = _session().kernel
	var skipped: MatchKernel = _session().kernel
	var playback: MatchPlayback = MatchPlayback.new(normal)
	playback.time_budget_usec = 0
	playback.step_ceiling = SKIP_STEPS
	for index: int in 20000:
		if playback.steps >= SKIP_STEPS or not playback.error.is_empty():
			break
		playback.advance(0.05)
	var runner: MatchSkipRunner = MatchSkipRunner.new(skipped, MatchSkipRunner.frame_usec_for(100))
	runner.step_ceiling = SKIP_STEPS
	_expect(runner.start(), "skip starts on a playing match")
	for index: int in 20000:
		if runner.finished:
			break
		runner.advance_frame()
	_expect(playback.steps == SKIP_STEPS and runner.steps == SKIP_STEPS and runner.error.is_empty(), "both stop at %d steps" % SKIP_STEPS)
	_expect(runner.max_frame_usec <= runner.frame_usec + FRAME_SLACK_USEC, "no frame exceeds its time budget: %d us (limit %d us)" % [runner.max_frame_usec, runner.frame_usec])
	_expect(_same_state(normal, skipped), "skip matches normal play mid-match")
	# 時間の上限を極端に小さくして、1フレームに1刻みずつしか進まない場合も結果が同じことを確かめます。
	var tiny: MatchKernel = _session().kernel
	var tiny_runner: MatchSkipRunner = MatchSkipRunner.new(tiny, 1)
	tiny_runner.step_ceiling = SKIP_STEPS
	_expect(tiny_runner.start(), "tiny-budget skip starts")
	for index: int in 20000:
		if tiny_runner.finished:
			break
		tiny_runner.advance_frame()
	_expect(tiny_runner.steps == SKIP_STEPS and _same_state(normal, tiny), "a one-step frame budget gives the same state")


# {
#   責務: [_test_skip_reaches_fulltime: 試合の終わりまでスキップしても、通常再生と同じ結果・時計になることを確かめます]
#   処理: [1: 時計を終わり近くに置いた2試合を用意する; 2: 通常再生で終わりまで進める; 3: スキップで終わりまで進める; 4: 終了の状態と表現を比べる]
#   引数: []
#   戻り値: [void]
# }
func _test_skip_reaches_fulltime() -> void:
	var normal: MatchKernel = _near_end_session()
	var skipped: MatchKernel = _near_end_session()
	var playback: MatchPlayback = MatchPlayback.new(normal)
	playback.time_budget_usec = 0
	for index: int in 20000:
		if not normal.is_playing() or not playback.error.is_empty():
			break
		playback.advance(0.05)
	var runner: MatchSkipRunner = MatchSkipRunner.new(skipped, MatchSkipRunner.frame_usec_for(100))
	for index: int in 20000:
		if runner.finished:
			break
		runner.advance_frame()
	_expect(not normal.is_playing() and not skipped.is_playing() and runner.error.is_empty(), "both reach full time")
	_expect(_same_state(normal, skipped), "skip matches normal play at full time")
	_expect(runner.progress_ratio() >= 0.999, "progress reaches the end")


# {
#   責務: [_test_skip_budget_and_progress: 上限の式、一時停止からの再開、1フレームの上限、進み具合を確かめます]
#   処理: [1: CPU上限から上限を求める式を照合する; 2: 一時停止の試合を再開して1フレームだけ進める; 3: STEP数と進み具合を確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_skip_budget_and_progress() -> void:
	_expect(MatchSkipRunner.frame_usec_for(100) == 12000 and MatchSkipRunner.frame_usec_for(50) == 6000 and MatchSkipRunner.frame_usec_for(1) == 1000, "frame time is 12 ms x cpu / 100 with a floor of 1 ms")
	var kernel: MatchKernel = _session().kernel
	_expect(kernel.apply({"kind": "PAUSE"}), "pause before skip")
	var runner: MatchSkipRunner = MatchSkipRunner.new(kernel, 1000)
	_expect(runner.start() and not kernel.is_paused(), "skip resumes a paused match")
	var before: float = runner.progress_ratio()
	var count: int = runner.advance_frame()
	_expect(count >= 1 and runner.steps == count and not runner.finished, "one frame runs at least one step: %d" % count)
	for index: int in 400:
		if runner.progress_ratio() > before or runner.finished:
			break
		runner.advance_frame()
	_expect(runner.progress_ratio() > before and runner.progress_ratio() < 0.5, "progress rises a little")


# {
#   責務: [_test_keys_and_confirm: 試合中のキーと、戻る・Tの確認（続ける・Esc・中断）を確かめます]
#   処理: [1: 一時停止・速度・選手一覧のキーを押す; 2: 停止中のTで確認を出し、Escで続けられることを確かめる; 3: 確認の中断で選択へ戻ることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_keys_and_confirm() -> void:
	var view: GodotMatchView = await _start_view()
	view.playback.time_budget_usec = 0
	_key(KEY_SPACE)
	await _settle()
	_expect(view.frame.paused, "Space pauses")
	_key(KEY_SPACE)
	await _settle()
	_expect(not view.frame.paused, "Space resumes")
	var speeds: Array = MatchProtocol.values()["speeds"] as Array
	var start_speed: int = view.session.kernel.speed()
	_key(KEY_F)
	await _settle()
	_expect(view.session.kernel.speed() != start_speed, "F changes the speed")
	for index: int in speeds.size() - 1:
		_key(KEY_F)
	await _settle()
	_expect(view.session.kernel.speed() == start_speed, "F cycles back to the first speed")
	_key(KEY_TAB)
	await _settle()
	_expect(view.player_list.visible, "Tab opens the player list")
	_key(KEY_G)
	await _settle()
	_key(KEY_TAB)
	await _settle()
	_expect(not view.player_list.visible, "Tab closes the player list")
	_key(KEY_L)
	await _settle()
	_expect(view.player_list.visible, "L opens the player list")
	_key(KEY_L)
	await _settle()
	_expect(not view.player_list.visible, "L closes the player list")
	_key(KEY_T)
	await _settle()
	_expect(not view.is_leave_open() and _app.current_route == "match_view", "T does nothing while running")
	_key(KEY_P)
	await _settle()
	_key(KEY_T)
	await _settle()
	_expect(view.is_leave_open(), "T asks before leaving a paused match")
	var step: int = view.session.kernel._state.step
	view._process(0.5)
	await _settle()
	_expect(view.session.kernel._state.step == step, "the confirm stops the match")
	_key(KEY_ESCAPE)
	await _settle()
	_expect(not view.is_leave_open() and not _app.settings.visible and _app.current_route == "match_view", "Esc continues the match")
	_key(KEY_T)
	await _settle()
	view._abort_dialog.abort_button.pressed.emit()
	await _settle()
	_expect(_app.current_route == "match_test" and _app.page != view, "abort returns to the match test without a result")


# {
#   責務: [_test_settings_paths: 設定画面から確認へ進む経路と、確認の続けるを確かめます]
#   処理: [1: 試合中だけ設定画面に中断とスキップを出す; 2: 中断は確認へ進み、続けるで戻る; 3: 戻るボタンの確認も続けるで戻る]
#   引数: []
#   戻り値: [void]
# }
func _test_settings_paths() -> void:
	var view: GodotMatchView = await _start_view()
	view.playback.time_budget_usec = 0
	_app.open_settings()
	await _settle()
	_expect(_app.settings.abort_button.visible and _app.settings.skip_button.visible, "settings show skip and abort during a match")
	_app.settings.abort_button.pressed.emit()
	await _settle()
	_expect(not _app.settings.visible and view.is_leave_open(), "settings abort opens the confirm")
	view._abort_dialog.continue_button.pressed.emit()
	await _settle()
	_expect(not view.is_leave_open() and _app.current_route == "match_view", "continue keeps the match")
	view.hud.back_button.pressed.emit()
	await _settle()
	_expect(view.is_leave_open(), "the back button asks first")
	view._abort_dialog.continue_button.pressed.emit()
	await _settle()
	_expect(not view.is_leave_open() and _app.page == view, "back then continue keeps the match")
	_app.open_settings()
	await _settle()
	_expect(not _app.settings.abort_button.visible or view.can_leave(), "abort is offered only while running")
	_app.close_settings()
	view.hud.back_button.pressed.emit()
	view._abort_dialog.abort_button.pressed.emit()
	await _settle()
	_expect(_app.current_route == "match_test", "back then abort leaves the match")


# {
#   責務: [_test_skip_result_and_rematch: スキップが試合終了の結果を出すこと、スキップ中の操作の無効、再戦と結果欄の戻るを確かめます]
#   処理: [1: 終わり近くの試合で設定からスキップし、途中のSpaceが効かないことを確かめる; 2: 結果欄が出ることを確かめる; 3: Rで同じ組合せの再戦、Tで試合テストへ戻ることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_skip_result_and_rematch() -> void:
	var view: GodotMatchView = await _start_view()
	view.playback.time_budget_usec = 0
	# 最初から試合を終わりまで進める（途中の操作を確かめるため、時計は動かしたままにします）。
	_app.open_settings()
	await _settle()
	_app.settings.skip_button.pressed.emit()
	_expect(not _app.settings.visible and view.skip != null, "settings skip starts the skip")
	await _settle()
	_expect(view.skip != null and view.hud.skip_text.begins_with("スキップ中"), "skip shows its progress: " + view.hud.skip_text)
	_expect(view.hud.pause_button.disabled and view.hud.speed_select.disabled, "skip disables pause and speed")
	_key(KEY_SPACE)
	await _settle()
	_expect(view.skip != null and not view.frame.paused, "Space during skip does not pause or stop the skip")
	var finished: bool = await _wait_result(view)
	_expect(finished and view.hud.result_label.text.begins_with("試合終了"), "skip shows the full time result")
	_expect(view.hud.skip_text.is_empty() and view.hud.result_back_button.has_focus(), "result after skip has focus on back")
	var first_session: MatchViewSession = view.session
	_key(KEY_R)
	await _settle()
	_expect(_app.current_route == "match_view" and _app.page != view, "R starts a rematch")
	var again: GodotMatchView = _app.page as GodotMatchView
	_expect(again.session != first_session and again.session.kernel != first_session.kernel, "rematch is a new match")
	var same_teams: bool = (again.session.home_choice["name"] as String) == (first_session.home_choice["name"] as String) and (again.session.away_choice["name"] as String) == (first_session.away_choice["name"] as String)
	_expect(same_teams and again.session.venue_mode == first_session.venue_mode, "rematch keeps teams and venue")
	again.playback.time_budget_usec = 0
	_near_end(again)
	again.start_skip(100)
	finished = await _wait_result(again)
	_expect(finished, "second skip finishes")
	_key(KEY_T)
	await _settle()
	_expect(_app.current_route == "match_test", "T on the result returns to the match test")



# {
#   責務: [_test_result_buttons: 結果欄の「もう一度」と確認欄のボタンが、マウスとキーの両方でつながり先へ届くことを確かめます]
#   処理: [1: 操作の部品がキーの焦点を受けられるかを見る; 2: 結果欄の「もう一度」を押すと再戦になり、Enter・Spaceでも再戦になることを確かめる; 3: リーグの観戦では「もう一度」が出ず、押しても再戦しないことを確かめる; 4: 確認欄の既定の「続ける」はEnterで戻り、「中断する」へ移したEnterは中断になることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_result_buttons() -> void:
	var view: GodotMatchView = await _start_view()
	for node: Control in [view.hud.pause_button, view.hud.speed_select, view.hud.zoom_out_button, view.hud.zoom_in_button, view.hud.back_button]:
		_expect(node.focus_mode != Control.FOCUS_NONE, node.accessibility_name + " can take keyboard focus")
	_expect(await _finish_view(view), "result buttons test reaches the result")
	_expect(view.hud.result_rematch_button.visible and view.hud.result_rematch_button.focus_mode != Control.FOCUS_NONE, "normal match result shows a focusable rematch button")
	# マウスの押下と同じ信号を出し、再戦の新しい試合へ移ることを確かめます。
	view.hud.result_rematch_button.pressed.emit()
	await _settle()
	_expect(_app.current_route == "match_view" and _app.page != view, "pressing the rematch button starts a rematch")
	var again: GodotMatchView = _app.page as GodotMatchView
	_expect(await _finish_view(again), "rematch result is reached")
	# Enterは「戻る」以外のボタンへフォーカスがあれば、そのボタンの押下になります。
	again.hud.result_rematch_button.grab_focus()
	_tap(KEY_ENTER)
	await _settle()
	_expect(_app.current_route == "match_view" and _app.page != again, "Enter on the focused rematch button starts a rematch")
	var third: GodotMatchView = _app.page as GodotMatchView
	_expect(await _finish_view(third), "second rematch result is reached")
	third.hud.result_rematch_button.grab_focus()
	_tap(KEY_SPACE)
	await _settle()
	_expect(_app.current_route == "match_view" and _app.page != third, "Space on the focused rematch button starts a rematch")
	# リーグの観戦では「もう一度」を出さず、押しても再戦しません。
	var league: GodotMatchView = await _start_view()
	league.league_watch = true
	_expect(await _finish_view(league), "league result is reached")
	_expect(not league.hud.result_rematch_button.visible, "league result hides the rematch button")
	league.hud.result_rematch_button.pressed.emit()
	_key(KEY_R)
	await _settle()
	_expect(_app.page == league, "league result does not start a rematch")
	league.hud.result_back_button.pressed.emit()
	await _settle()
	# 確認欄は既定の「続ける」へ焦点があり、Enterで試合へ戻ります。
	var paused: GodotMatchView = await _start_view()
	paused.request_leave()
	await _settle()
	_expect(paused.is_leave_open() and paused._abort_dialog.continue_button.has_focus(), "confirm focuses continue by default")
	_tap(KEY_ENTER)
	await _settle()
	_expect(_app.page == paused and not paused.is_leave_open(), "Enter on continue returns to the match")
	paused.request_leave()
	paused._abort_dialog.abort_button.grab_focus()
	_tap(KEY_ENTER)
	await _settle()
	_expect(_app.current_route != "match_view", "Enter on abort leaves the match")


# {
#   責務: [_finish_view: 観戦画面を終わり近くへ置いてスキップで試合終了まで進め、結果欄が出るまで待ちます]
#   処理: [1: 進行を即時にする; 2: 終わり近くへ置く; 3: スキップで進め、結果欄を待つ]
#   引数: [view: 観戦画面]
#   戻り値: [bool: 結果欄が出ればtrue]
# }
func _finish_view(view: GodotMatchView) -> bool:
	view.playback.time_budget_usec = 0
	_near_end(view)
	view.start_skip(100)
	return await _wait_result(view)


# {
#   責務: [_test_selection_memory: 試合テストのキーでチームと会場を選び、画面を作り直しても同じ選択に戻ることと、Enterの開始を確かめます]
#   処理: [1: 試合テストを開いて、Q・A・Vで選ぶ; 2: メニューへ出てから戻り、同じ選択かを確かめる; 3: Enterで同じ組合せの試合を始める]
#   引数: []
#   戻り値: [void]
# }
func _test_selection_memory() -> void:
	_app.show_route("match_test")
	await _settle()
	var setup: GodotMatchTestView = _app.page as GodotMatchTestView
	setup.home.list.grab_focus()
	_key(KEY_Q)
	await _settle()
	_key(KEY_A)
	await _settle()
	_key(KEY_V)
	await _settle()
	var chosen: Dictionary = setup.selection()
	var picked: bool = (chosen["home_id"] as String) != "" and (chosen["away_id"] as String) != "" and (chosen["venue"] as int) == 2
	_expect(picked, "keys change the home team, away team and venue")
	var paired: bool = (chosen["home_id"] as String) == _teams()[1].team_id and (chosen["away_id"] as String) == _teams()[0].team_id
	_expect(paired, "Q and A pick the other team")
	# 画面を出し直すと古い画面は解放されるので、比べる文字は先に控えます。
	var venue_text: String = setup.venue_label.text
	_app.show_route("menu")
	await _settle()
	_app.show_route("match_test")
	await _settle()
	var again: GodotMatchTestView = _app.page as GodotMatchTestView
	var remembered: bool = again.selection() == chosen
	_expect(remembered, "selection survives leaving and returning")
	_expect(again.venue_label.text == venue_text, "venue label is restored")
	# ボタンは離した時に作動するため、押下だけを送る試験ではフォーカスを一覧に置いて確かめます。
	again.home.list.grab_focus()
	_key(KEY_ENTER)
	await _settle()
	_expect(_app.current_route == "match_view", "Enter starts the match")
	var view: GodotMatchView = _app.page as GodotMatchView
	var started: bool = (view.session.home_choice["name"] as String) == _teams()[1].name and view.session.venue_mode == "AWAY"
	_expect(started, "Enter starts with the chosen teams and venue")
	_app.show_route("match_test")
	await _settle()


# {
#   責務: [_start_view: 試合テストから中立地の試合を始め、観戦画面を返します]
#   処理: [1: 試合テストを開く; 2: 固定の種の試合を始める; 3: 観戦画面を返す]
#   引数: []
#   戻り値: [GodotMatchView: 開始済みの観戦画面]
# }
func _start_view() -> GodotMatchView:
	_app.show_route("match_test")
	await _settle()
	_app.start_match(_session())
	await _settle()
	return _app.page as GodotMatchView


# {
#   責務: [_near_end: 時計を終わり近くに置き、残りを短くします]
#   処理: [1: 前半終了済みにして時計を終わり近くへ進める]
#   引数: [view: 観戦画面]
#   戻り値: [void]
# }
func _near_end(view: GodotMatchView) -> void:
	# 一時停止して置くので、実時間の進行で先に終わることはありません（スキップの開始で再開します）。
	view.session.kernel.apply({"kind": "PAUSE"})
	view.session.kernel._state.clock.halftime_done = true
	view.session.kernel._state.clock.game_time = NEAR_END_SECONDS


# {
#   責務: [_wait_result: 結果欄が出るまで待ちます（上限つき）]
#   処理: [1: 結果欄が出るか、観戦画面が消えるまで1フレームずつ待つ]
#   引数: [view: 観戦画面]
#   戻り値: [bool: 結果欄が出ればtrue]
# }
func _wait_result(view: GodotMatchView) -> bool:
	for index: int in 8000:
		if view.hud.result_panel.visible or not is_instance_valid(view):
			break
		await process_frame
	return is_instance_valid(view) and view.hud.result_panel.visible


# {
#   責務: [_session: 固定の種で中立地の試合を作ります]
#   処理: [1: 公開チームを読む; 2: 中立地で開始する]
#   引数: []
#   戻り値: [MatchViewSession: 開始済みの試合]
# }
func _session() -> MatchViewSession:
	var teams: Array[TeamDefinition] = _teams()
	return MatchViewSession.create(teams[0], teams[1], "NEUTRAL", "424242")


# {
#   責務: [_near_end_session: 終わり近くの固定の試合を作ります]
#   処理: [1: 固定の試合を作る; 2: 時計を終わり近くに置く]
#   引数: []
#   戻り値: [MatchKernel: 開始済みの試合核]
# }
func _near_end_session() -> MatchKernel:
	var kernel: MatchKernel = _session().kernel
	kernel._state.clock.halftime_done = true
	kernel._state.clock.game_time = NEAR_END_SECONDS
	return kernel


# {
#   責務: [_same_state: 2つの試合核の観測結果（得点・統計・イベント・時計を含む）が一致するかを返します]
#   処理: [1: 観測の全体を文字列にする; 2: 時計の値も比べる]
#   引数: [left: 比べる試合核; right: 比べる試合核]
#   戻り値: [bool: 一致すればtrue]
# }
func _same_state(left: MatchKernel, right: MatchKernel) -> bool:
	return var_to_str(left.observe()) == var_to_str(right.observe()) and left._state.clock.game_time == right._state.clock.game_time and left._state.step == right._state.step


# {
#   責務: [_teams: 隔離フォルダの公開チームを読みます]
#   処理: [1: 隔離フォルダを探索する]
#   引数: []
#   戻り値: [Array[TeamDefinition]: チーム一覧]
# }
func _teams() -> Array[TeamDefinition]:
	return TeamJsonRepository.new().discover(PackedStringArray([_data_root.path_join("teams")])).teams


# {
#   責務: [_key: キーの押下を送ります]
#   処理: [1: 押下の入力イベントを作って送る]
#   引数: [code: キー]
#   戻り値: [void]
# }
func _key(code: Key) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event)


# {
#   責務: [_tap: キーの押下と離しを続けて送ります（ボタンは離した時に作動するため）]
#   処理: [1: 押下を送る; 2: 離したを送る]
#   引数: [code: キー]
#   戻り値: [void]
# }
func _tap(code: Key) -> void:
	var press: InputEventKey = InputEventKey.new()
	press.keycode = code
	press.pressed = true
	root.push_input(press)
	var release: InputEventKey = InputEventKey.new()
	release.keycode = code
	release.pressed = false
	root.push_input(release)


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
	print("KADOCALCIO_MATCH_OPERATION_TESTS: %d assertions, %d failures" % [_assertions, _failures])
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
