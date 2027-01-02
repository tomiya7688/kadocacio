# {
#   責務: [KadocalcioBootstrap: 起動の入口として、メニューと各画面の切り替え、設定画面、閉じる操作の扱いを行います。データの読み書きは持ちません]
#   フィールド: [preferences: 表示設定; catalog: 読込済みのチーム一覧; page: 表示中の画面; settings: 設定の重ね表示; current_route: 表示中の画面の名前; _content: 画面を載せる領域; _previous_focus: 設定を開く前のフォーカス; _pending_session: 観戦画面へ渡す試合（渡したら持ちません）; _league_session: リーグ開始と進行の画面をまたいで持つ状態（メニューへ戻ると捨てます）; _league_match: リーグから観戦中の試合（それ以外はnull）; _league_match_id: リーグから観戦中の試合ID; auto_progress: リーグのオート進行の状態（画面をまたいで持ち、メニューかセーブ選択へ移ると止めます）; _unsaved_watch_error: 保存できなかった観戦の結果の理由（別の画面へ移るまで保持）; _unsaved_watch_shown: 理由を見せたか（見せた後の次の閉じる操作は保存せずに終了します）; league_play: 進行画面の裏の計算関数（空なら実際の計算。検査で差し替えます）; quit_action: 終了の処理（検査で差し替えます）; _repository: 表示設定の保存口]
#   補足: [試合の進行はmatch_view/が担当します]
# }
class_name KadocalcioBootstrap
extends Control
## UI route orchestration only. Repositories own I/O; match stepping lives in match_view/.

const ROUTES: Dictionary = {
	"menu": preload("res://scenes/app/main_menu.tscn"),
	"league_start": preload("res://scenes/app/league_start.tscn"),
	"league_progress": preload("res://scenes/app/league_progress.tscn"),
	"league_editor": preload("res://scenes/app/league_editor.tscn"),
	"team_editor": preload("res://scenes/app/team_editor.tscn"),
	"match_test": preload("res://scenes/app/match_test.tscn"),
	"match_view": preload("res://scenes/app/match_view.tscn"),
}

var preferences: UiPreferences
var catalog: TeamCatalog
var page: Control
var settings: GodotSettingsOverlay
var current_route: String = "menu"
var _content: Control
var _previous_focus: WeakRef
# 次に開く観戦画面へ渡す試合です。画面へ渡した後は持ち続けません。
var _pending_session: MatchViewSession
# 進行画面から戻った時に、読み込んだセーブを保つための状態です。
var _league_session: LeagueStartSession
# リーグ編集で最後に開いたテンプレートID（開始画面の既定の選択に使います）
var _editor_template_id: String = ""
# エディタで開いたテンプレートが、まだ開始画面へ伝わっていないか（伝えたら偽に戻し、利用者の選び直しを上書きしません）
var _editor_template_pending: bool = false
# リーグの進行画面から観戦している間の試合です。進行画面は作り直すので、ここで持ちます。
var _league_match: MatchViewSession
var _league_match_id: String = ""
# オート進行の状態です。設定はPython版と同じくアプリの実行中だけ保持します。
var auto_progress: LeagueAutoProgress = LeagueAutoProgress.new()
# 観戦の結果を保存できなかった理由です。別の画面（メニュー・リーグ開始）へ移るか、終了するまで保持します。
var _unsaved_watch_error: String = ""
# 理由を進行画面か設定の案内欄に見せたかです。
var _unsaved_watch_shown: bool = false
# 進行画面の裏の計算関数です。空のままなら実際の試合計算を使います。
var league_play: Callable = Callable()
# 閉じる操作で終了する処理です。検査では記録用へ差し替えます。
var quit_action: Callable = _request_exit
var _repository: UiPreferencesRepository = UiPreferencesRepository.new()
# 試合テストで選んだチームと会場です。アプリの実行中だけ保ち、画面を作り直しても戻します。
var _match_setup: Dictionary = {}


# {
#   責務: [_ready: 設定と一覧を読み、最初の画面と設定画面を作ります]
#   処理: [1: ウィンドウを閉じる操作を自分で扱います; 2: 画面を組み立てます; 3: smoke指定なら終了します]
#   引数: []
#   戻り値: [void: 画面を作ります]
# }
func _ready() -> void:
	if WorkerLaunch.is_child():
		# 計算用プロセスとして起動された時は、画面・設定・利用者データに触れず仕事だけを行います。
		var code: int = WorkerChildMain.new().run(WorkerLaunch.child_kind())
		get_tree().quit(code)
		return
	get_tree().auto_accept_quit = false
	theme = MenuTheme.build()
	preferences = _repository.load_preferences(MigrationPaths.preferences_path())
	catalog = TeamJsonRepository.new().discover(MigrationPaths.team_roots())
	_content = Control.new()
	add_child(_content)
	_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	show_route("menu")
	settings = GodotSettingsOverlay.new()
	settings.preferences = preferences
	add_child(settings)
	settings.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	settings.hide()
	settings.close_requested.connect(close_settings)
	settings.display_changed.connect(_apply_display)
	settings.auto_stop_requested.connect(_stop_auto_from_settings)
	settings.skip_requested.connect(_skip_from_settings)
	settings.abort_requested.connect(_abort_from_settings)
	if not _repository.diagnostic.is_empty():
		settings.status.text = _repository.diagnostic
	elif not MigrationPaths.fallback_notice().is_empty():
		settings.status.text = MigrationPaths.fallback_notice()
	_apply_display()
	print("KADOCALCIO_BOOTSTRAP_READY")
	if OS.get_cmdline_user_args().has("--smoke-exit"):
		_request_exit.call_deferred()
	if DistributionSmoke.requested(OS.get_cmdline_user_args()):
		var smoke_start: Callable = DistributionSmoke.start.bind(self)
		smoke_start.call_deferred()


# {
#   責務: [_process: 進行画面を外れている間の裏の計算を記録し、オート中の観戦が終わったら、結果を短い間見せてから進行画面へ戻ります]
#   処理: [0: 裏の計算中で進行画面でなければ、終わった結果を記録する; 1: オート中のリーグの観戦で、設定画面が閉じている時だけ扱います; 2: 進行が拒否された試合はオートを止めて画面に残します; 3: 結果欄が出て規定の秒がたてば、手動の「戻る」と同じ処理で記録して戻ります]
#   引数: [delta: 経過秒]
#   戻り値: [void]
# }
func _process(delta: float) -> void:
	# 進行画面を外していても、裏の計算の結果を記録します（観戦中は観戦画面の時計が進めます）。
	if _league_session != null and _league_session.is_batch_busy() and not page is GodotLeagueProgressView:
		_league_session.poll_batch()
	if not auto_progress.running or _league_match == null or not page is GodotMatchView or settings.visible:
		return
	var watching: GodotMatchView = page as GodotMatchView
	if watching.playback != null and not watching.playback.error.is_empty():
		auto_progress.stop(null, LeagueAutoProgress.PLAYBACK_STOPPED)
		return
	if (watching.playback == null or watching.hud.result_panel.visible) and auto_progress.wait_result(delta):
		_return_from_league_match()


# {
#   責務: [_notification: ウィンドウを閉じる操作を受け取ります]
#   処理: [1: 閉じる要求の通知を閉じる処理へ渡します]
#   引数: [what: 通知の番号]
#   戻り値: [void: 他の通知は扱いません]
# }
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_close_window()


# {
#   責務: [_exit_tree: 画面を解放する時に、裏の計算の子プロセスを止めて待ち合わせます（閉じる操作以外の終了や解放でも子を残さないための保険）]
#   処理: [1: リーグの状態が無ければ何もしない; 2: stop_batchで計算を中止して全スレッドを待ち合わせる（完了分は記録される）]
#   引数: []
#   戻り値: [void]
#   補足: [通常の閉じる操作は_close_windowで先に止めます。ここは直接の解放などの別経路のための保険です。二重に止めても計算の組が空なら何もしません]
# }
func _exit_tree() -> void:
	if _league_session != null:
		_league_session.stop_batch()


# {
#   責務: [_close_window: 未保存の編集があれば一度だけ止め、それ以外は終了します]
#   処理: [0: オート進行を止めます; 1: チームエディタが拒否したら理由の見える状態にします; 2: 設定画面は閉じ、閉じられなければその案内欄にも理由を出します; 3: 前回の保存の失敗が未表示なら進行画面で理由を見せて留まります; 4: リーグの進行画面では計算のスレッドを待ち合わせます; 5: リーグの観戦が最後まで進んでいれば結果を記録し、保存に失敗したら理由を見せて留まります; 6: 拒否されなければ終了します]
#   引数: []
#   戻り値: [void: 終了するか、画面に理由を示します]
# }
func _close_window() -> void:
	# 閉じる操作の後に次の試合日へ進まないように、先にオートを止めます。
	var stopping: LeagueProgressSession = (page as GodotLeagueProgressView).session if page is GodotLeagueProgressView else null
	auto_progress.stop(stopping, LeagueAutoProgress.STOPPED)
	if page is GodotLeagueEditorView and not (page as GodotLeagueEditorView).request_close():
		# 設定を閉じてから案内を出し、設定の裏に隠れないようにします（チームエディタと同じ扱いです）。
		if settings.visible:
			close_settings()
		if settings.visible:
			settings.status.text = LeagueEditorSession.UNSAVED_CLOSE
		return
	if page is GodotTeamEditorView and not (page as GodotTeamEditorView).request_close():
		if settings.visible:
			close_settings()
		if settings.visible:
			settings.status.text = TeamEditorSession.UNSAVED_CLOSE
		return
	if not _unsaved_watch_error.is_empty():
		if not _unsaved_watch_shown:
			# 理由をまだ見せていなければ、進行画面か設定の案内欄に見せて留まります。
			_show_unsaved_watch_error()
			return
		# 理由を見せた後の閉じる操作は、保存せずに終了します（案内の文どおりです）。
		_unsaved_watch_error = ""
	if page is GodotLeagueProgressView:
		var progress_view: GodotLeagueProgressView = page as GodotLeagueProgressView
		progress_view.session.shutdown()
		progress_view.refresh()
	if _league_match != null:
		# 終了するので、残りの試合の計算は始めません（次回「未消化の試合を計算」で計算します）。
		var watch_session: LeagueProgressSession = _league_session.open_progress()
		var recorded: bool = watch_session.finish_watch(_league_match_id, _league_match.kernel, false)
		_league_match = null
		_league_match_id = ""
		# 記録しなかった時（途中で閉じた時など）は、古い保存の失敗を理由にしません。
		if recorded and not watch_session.save_error.is_empty():
			# 保存できなかった結果はメモリ上の状態に残したまま、進行画面で理由を見せます。
			_unsaved_watch_error = watch_session.save_error
			_show_unsaved_watch_error()
			return
	if _league_session != null:
		_league_session.stop_batch()
	quit_action.call()


# {
#   責務: [_show_unsaved_watch_error: 保存できなかった観戦の結果を、理由と再試行の案内とともに見せます]
#   処理: [1: 設定画面が開いていれば閉じます（閉じられなければ設定の案内欄に理由を出し、見せた印を付けて留まります）; 2: 進行画面を作り直し、保存の失敗と案内を写します; 3: 見せた印を付けます（理由は別の画面へ移るまで残します）]
#   引数: []
#   戻り値: [void: 画面を切り替えるか、設定の案内欄に理由を出します]
# }
func _show_unsaved_watch_error() -> void:
	if settings.visible:
		close_settings()
	if settings.visible:
		settings.status.text = LeagueProgressSession.UNSAVED_WATCH_NOTICE + "\n" + _unsaved_watch_error
		_unsaved_watch_shown = true
		return
	show_route("league_progress")
	if not page is GodotLeagueProgressView:
		return
	var progress: GodotLeagueProgressView = page as GodotLeagueProgressView
	progress.session.save_error = _unsaved_watch_error
	progress.session.message = LeagueProgressSession.UNSAVED_WATCH_NOTICE
	_unsaved_watch_shown = true
	progress.refresh()
	progress.focus_start()


# {
#   責務: [show_route: 指定した画面へ切り替えます]
#   処理: [0: メニューとセーブ選択へ移る時はオート進行を止めます; 1: 前の画面を外します; 2: シーンを作り、画面ごとの状態とシグナルをつなぎます（観戦画面には預かった試合を渡し、戻る先は試合テストならチーム選択、リーグの観戦なら進行画面です）]
#   引数: [route: 画面の名前]
#   戻り値: [void: 画面を切り替えます]
# }
func show_route(route: String) -> void:
	if (settings != null and settings.visible) or not ROUTES.has(route):
		return
	if route == "league_progress" and (_league_session == null or _league_session.current_state == null):
		return
	if route == "menu" or route == "league_start":
		# 別のリーグやメニューへ移ったら、古い保存の失敗の理由は残しません。
		_unsaved_watch_error = ""
		_unsaved_watch_shown = false
		auto_progress.stop(null, LeagueAutoProgress.STOPPED)
	if route != "match_view" and route != "league_progress" and _league_session != null:
		# リーグの画面を離れる時は、裏の計算の子プロセスを止めて待ち合わせてから手放します（観戦へ移る時は続けます）。
		_league_session.stop_batch()
	if route == "menu":
		_league_session = null
	if page is GodotMatchTestView:
		_match_setup = (page as GodotMatchTestView).selection()
	if page != null:
		_content.remove_child(page)
		page.queue_free()
	if route != "match_view":
		_league_match = null
		_league_match_id = ""
	current_route = route
	page = (ROUTES[route] as PackedScene).instantiate() as Control
	if page is GodotMatchTestView:
		(page as GodotMatchTestView).catalog = catalog
	elif page is GodotMatchView:
		(page as GodotMatchView).session = _pending_session
		(page as GodotMatchView).render_quality = preferences.render_quality
		_pending_session = null
	elif page is GodotLeagueEditorView:
		var league_editor: GodotLeagueEditorView = page as GodotLeagueEditorView
		var editor_session: LeagueEditorSession = LeagueEditorSession.new(LeagueEditorLocations.new(MigrationPaths.data_root(), MigrationPaths.user_root()), LeagueStartSession.base_choices(catalog))
		league_editor.session = editor_session
		_editor_template_id = editor_session.template_id
		_editor_template_pending = true
		editor_session.changed.connect(func() -> void:
			_editor_template_id = editor_session.template_id
			_editor_template_pending = true
		)
	elif page is GodotTeamEditorView:
		var locations: TeamEditorLocations = TeamEditorLocations.new(MigrationPaths.data_root(), not OS.has_feature("editor"), MigrationPaths.user_root())
		(page as GodotTeamEditorView).session = TeamEditorSession.new(locations)
		# チューナーの同時実行数は、設定のCPU上限の値を使います。
		(page as GodotTeamEditorView).cpu_limit_percent = preferences.cpu_limit
	elif page is GodotLeagueStartView:
		if _league_session == null:
			_league_session = LeagueStartSession.new(MigrationPaths.data_root(), catalog, _editor_template_id, MigrationPaths.user_root())
		else:
			_league_session.refresh_templates(_editor_template_id if _editor_template_pending else "")
		_editor_template_pending = false
		(page as GodotLeagueStartView).session = _league_session
	elif page is GodotLeagueProgressView:
		var progress_session: LeagueProgressSession = _league_session.open_progress()
		progress_session.batch.play = league_play
		progress_session.configure_simulation(preferences.cpu_limit, preferences.simulation_mode)
		progress_session.auto_running = auto_progress.running
		(page as GodotLeagueProgressView).auto = auto_progress
		(page as GodotLeagueProgressView).session = progress_session
	_content.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if page is GodotMainMenuView:
		var menu: GodotMainMenuView = page as GodotMainMenuView
		menu.route_requested.connect(show_route)
		menu.settings_requested.connect(open_settings)
		menu.exit_requested.connect(_request_exit)
		menu.route_buttons[0].grab_focus()
	elif page is GodotMatchTestView:
		var match_view: GodotMatchTestView = page as GodotMatchTestView
		match_view.back_requested.connect(show_route.bind("menu"))
		match_view.start_requested.connect(start_match)
		match_view.restore_selection(_match_setup)
		match_view.home.search.grab_focus()
	elif page is GodotMatchView:
		var watching: GodotMatchView = page as GodotMatchView
		watching.league_watch = _league_match != null
		watching.abort_requested.connect(_abort_match)
		watching.skip_completed.connect(_on_skip_completed)
		watching.rematch_requested.connect(_rematch)
		if _league_match != null:
			# 観戦中の他会場の計算を、表の試合の演算秒に合わせるため進行の状態を渡します。
			watching.league_session = _league_session.open_progress()
			# 観戦画面は共通なので、戻る先の文言だけをリーグ向けに差し替えます。
			watching.back_requested.connect(_return_from_league_match)
			watching.hud.back_button.accessibility_name = "リーグの進行画面へ戻る"
			watching.hud.back_button.tooltip_text = watching.hud.back_button.accessibility_name
			if watching.hud.result_back_button != null:
				watching.hud.result_back_button.text = "リーグの進行画面へ戻る"
				watching.hud.result_back_button.accessibility_name = "結果画面からリーグの進行画面へ戻る"
		else:
			watching.back_requested.connect(show_route.bind("match_test"))
		watching.focus_start()
	elif page is GodotLeagueEditorView:
		var league_view: GodotLeagueEditorView = page as GodotLeagueEditorView
		league_view.back_requested.connect(show_route.bind("menu"))
		league_view.focus_start()
	elif page is GodotTeamEditorView:
		var editor_view: GodotTeamEditorView = page as GodotTeamEditorView
		editor_view.back_requested.connect(_leave_team_editor)
		editor_view.focus_start()
	elif page is GodotLeagueStartView:
		var start_view: GodotLeagueStartView = page as GodotLeagueStartView
		start_view.back_requested.connect(show_route.bind("menu"))
		start_view.progress_requested.connect(show_route.bind("league_progress"))
		start_view.focus_start()
	elif page is GodotLeagueProgressView:
		var progress: GodotLeagueProgressView = page as GodotLeagueProgressView
		progress.back_requested.connect(show_route.bind("league_start"))
		progress.watch_requested.connect(watch_league_fixture)
		progress.focus_start()
	else:
		var notice: MigrationNoticeView = page as MigrationNoticeView
		notice.back_requested.connect(show_route.bind("menu"))
		notice.back_button.grab_focus()


# {
#   責務: [start_match: 開始済みの試合を観戦画面へ渡して切り替えます]
#   処理: [1: 設定画面の表示中は無視します; 2: 試合を預けて画面を切り替えます]
#   引数: [session: 開始済みの試合]
#   戻り値: [void]
# }
func start_match(session: MatchViewSession) -> void:
	if settings.visible:
		return
	_pending_session = session
	show_route("match_view")


# {
#   責務: [watch_league_fixture: 進行画面の予約の試合を観戦画面で始めます]
#   処理: [1: 設定画面の表示中・進行画面以外・裏の計算中は無視します; 2: 裏の計算と同じ入力で試合を開始し、オート中は指定の速さにします（開始できなければオートを止めます）; 3: 試合IDと試合核を控えて画面を切り替えます]
#   引数: [fixture_id: 観戦する試合ID]
#   戻り値: [void]
# }
func watch_league_fixture(fixture_id: String) -> void:
	if settings.visible or not page is GodotLeagueProgressView:
		return
	var progress_session: LeagueProgressSession = (page as GodotLeagueProgressView).session
	# 観戦の試合と他会場の計算で、設定の上限と再判断倍率をそろえます。
	progress_session.configure_simulation(preferences.cpu_limit, preferences.simulation_mode)
	var payload: Dictionary = progress_session.watch_payload(fixture_id)
	if payload.is_empty():
		if auto_progress.running:
			var progress_view: GodotLeagueProgressView = page as GodotLeagueProgressView
			auto_progress.stop(progress_view.session, LeagueAutoProgress.UNSTARTABLE)
			progress_view.refresh()
		return
	# 同じ日の他会場を、観戦の演算秒に合わせて裏で並列に進め始めます。
	progress_session.begin_watch(fixture_id)
	var match_session: MatchViewSession = MatchViewSession.from_payload(payload)
	if not auto_progress.running:
		# 以前の停止の文を、この観戦の後に出し直さないようにします。
		auto_progress.notice = ""
	if auto_progress.running and match_session.kernel != null:
		match_session.kernel.apply({"kind": "SET_SPEED", "value": auto_progress.config.speed_multiplier})
	_league_match = match_session
	_league_match_id = fixture_id
	start_match(match_session)


# {
#   責務: [_return_from_league_match: リーグの観戦から進行画面へ戻り、最後まで進んでいれば記録します]
#   処理: [1: 控えた試合を取り出して空にします（二重に記録しないためです）; 2: 進行画面を作り直します; 3: 記録できなければ理由を表示し、オート中なら止めます（保存の失敗も止めます）]
#   引数: []
#   戻り値: [void]
# }
func _return_from_league_match() -> void:
	if settings.visible:
		return
	if _league_match == null:
		# 設定を閉じられず残った保存の失敗は、「戻る」で進行画面に理由を見せます。
		if not _unsaved_watch_error.is_empty():
			_show_unsaved_watch_error()
		return
	var watched: MatchViewSession = _league_match
	var fixture_id: String = _league_match_id
	_league_match = null
	_league_match_id = ""
	show_route("league_progress")
	var progress: GodotLeagueProgressView = page as GodotLeagueProgressView
	if not progress.session.finish_watch(fixture_id, watched.kernel):
		progress.session.message = LeagueProgressSession.WATCH_UNRECORDED if watched.error.is_empty() else "観戦を開始できませんでした: " + watched.error
		# 同じ試合を自動で観戦し直し続けないように、オートを止めます。
		if auto_progress.running:
			auto_progress.stop(progress.session, progress.session.message + "\n" + LeagueAutoProgress.UNRECORDED)
	elif auto_progress.running and not progress.session.save_error.is_empty():
		auto_progress.stop(progress.session, LeagueAutoProgress.SAVE_FAILED)
	elif not auto_progress.running and auto_progress.notice == LeagueAutoProgress.STOPPED:
		progress.session.stop_notice = LeagueAutoProgress.STOPPED
		progress.session.message = LeagueAutoProgress.STOPPED
	progress.refresh()
	progress.focus_start()


# {
#   責務: [_abort_match: 途中でやめた試合を結果に記録せずに戻ります]
#   処理: [1: 設定画面の表示中は何もしない; 2: 試合テストからの試合なら試合テストへ戻る; 3: リーグの観戦なら控えた試合を捨てて進行画面へ戻り、オートを止めて理由を出す（記録はしません）]
#   引数: []
#   戻り値: [void: 画面を切り替えます]
# }
func _abort_match() -> void:
	if settings.visible:
		return
	if _league_match == null:
		show_route("match_test")
		return
	_league_match = null
	_league_match_id = ""
	# 途中でやめた観戦の他会場の計算も止めます（完了分だけ記録し、残りは未消化のまま）。
	if _league_session != null:
		_league_session.stop_watch_batch()
	show_route("league_progress")
	var progress: GodotLeagueProgressView = page as GodotLeagueProgressView
	if auto_progress.running:
		# 中断の後に同じ試合を自動で観戦し直さないように止め、理由を残します。
		auto_progress.stop(progress.session, LeagueAutoProgress.UNRECORDED)
	else:
		progress.session.message = MatchAbortDialog.LEAGUE_NOTICE
	progress.refresh()
	progress.focus_start()


# {
#   責務: [_on_skip_completed: スキップが試合終了まで進んだ時、リーグの観戦なら通常の終了と同じく結果の記録へ進みます]
#   処理: [1: リーグの観戦でなければ何もしない（結果欄を見せます）; 2: リーグの観戦なら記録して戻る]
#   引数: []
#   戻り値: [void]
# }
func _on_skip_completed() -> void:
	if _league_match != null:
		_return_from_league_match()


# {
#   責務: [_rematch: 結果欄からの再戦として、同じ2チーム・同じ会場で新しい試合を始めます]
#   処理: [1: リーグの観戦・設定画面の表示中は何もしない; 2: 直前の試合から新しい試合を作り、観戦画面へ渡す]
#   引数: []
#   戻り値: [void]
# }
func _rematch() -> void:
	var watching: GodotMatchView = page as GodotMatchView
	if watching == null or _league_match != null or settings.visible:
		return
	start_match(MatchViewSession.rematch(watching.session))


# {
#   責務: [_skip_from_settings: 設定画面からスキップを始めます（設定を閉じられた時だけ始めます）]
#   処理: [1: 設定を閉じる; 2: 閉じられたら観戦画面でスキップを始める]
#   引数: []
#   戻り値: [void]
# }
func _skip_from_settings() -> void:
	close_settings()
	var watching: GodotMatchView = page as GodotMatchView
	if watching != null and not settings.visible:
		watching.start_skip(preferences.cpu_limit)


# {
#   責務: [_abort_from_settings: 設定画面から途中でやめる操作を始めます（確認欄へ進みます）]
#   処理: [1: 設定を閉じる; 2: 閉じられたら観戦画面の確認欄を出す]
#   引数: []
#   戻り値: [void]
# }
func _abort_from_settings() -> void:
	close_settings()
	var watching: GodotMatchView = page as GodotMatchView
	if watching != null and not settings.visible:
		watching.request_leave()


# {
#   責務: [_leave_team_editor: チームエディタからメニューへ戻り、書き換えがあれば試合テスト用の一覧を読み直します]
#   処理: [1: ファイルを書き換えた時だけ再探索します; 2: メニューを表示します]
#   引数: []
#   戻り値: [void: 画面を切り替えます]
# }
func _leave_team_editor() -> void:
	if (page as GodotTeamEditorView).session.files_changed:
		catalog = TeamJsonRepository.new().discover(MigrationPaths.team_roots())
	show_route("menu")


# {
#   責務: [open_settings: 今の画面を隠して設定画面を開きます]
#   処理: [1: オート進行中だけ停止のボタンを見せます; 2: 設定画面を表示してフォーカスを移します]
#   引数: []
#   戻り値: [void]
# }
func open_settings() -> void:
	if settings.visible:
		return
	settings.auto_stop_button.visible = auto_progress.running
	var watching: GodotMatchView = page as GodotMatchView
	settings.skip_button.visible = watching != null and watching.can_skip()
	settings.abort_button.visible = watching != null and watching.can_leave()
	var focused: Control = get_viewport().gui_get_focus_owner()
	_previous_focus = weakref(focused) if focused != null else null
	_content.hide()
	settings.show()
	settings.close_button.grab_focus()


# {
#   責務: [_stop_auto_from_settings: 設定画面の操作でオート進行を止めて閉じます]
#   処理: [1: 進行画面があれば理由を表示して止め、観戦中なら状態だけ止めます; 2: 停止ボタンを隠して設定を閉じます]
#   引数: []
#   戻り値: [void]
# }
func _stop_auto_from_settings() -> void:
	var progress: GodotLeagueProgressView = page as GodotLeagueProgressView
	auto_progress.stop(progress.session if progress != null else null, LeagueAutoProgress.STOPPED)
	if progress != null:
		progress.refresh()
	settings.auto_stop_button.visible = false
	settings.close_button.grab_focus()
	close_settings()


# {
#   責務: [close_settings: 設定を保存して設定画面を閉じ、進行画面の裏の計算へCPU上限と計算モードを渡します]
#   処理: [1: CPU欄の値を反映する; 2: 設定を保存し、失敗なら理由を出して閉じない; 3: 進行画面なら計算の設定を渡し、観戦画面なら描画品質を反映する; 4: 設定画面を隠して今の画面へ戻す]
#   引数: []
#   戻り値: [void]
#   副作用: [設定ファイルを書き、設定画面の表示とフォーカスを変えます]
#   補足: [計算中の値は変えず、次の試合日の計算の最初に反映されます]
# }
func close_settings() -> void:
	settings.cpu.apply()
	var status: Error = _repository.save_preferences(MigrationPaths.preferences_path(), preferences)
	if status != OK:
		settings.status.text = "設定の保存に失敗しました（%s）。閉じるを押して再試行してください。" % error_string(status)
		return
	if page is GodotLeagueProgressView:
		# 計算中は変えられないため、次の試合日の計算の最初に反映されるよう希望として渡します。
		(page as GodotLeagueProgressView).session.configure_simulation(preferences.cpu_limit, preferences.simulation_mode)
	if page is GodotMatchView:
		# 観戦中に変えた描画品質は、設定を閉じて観戦へ戻った時に反映します。
		(page as GodotMatchView).apply_render_quality(preferences.render_quality)
	settings.hide()
	_content.show()
	var focused: Control = _previous_focus.get_ref() as Control if _previous_focus != null else null
	if focused != null and focused.is_visible_in_tree():
		focused.grab_focus()


# {
#   責務: [_input: Escで設定画面を開閉します。今の画面が閉じるもの（開いた詳細など）を持つならそれを先に閉じます]
#   処理: [1: 変換中の入力欄では何もしません; 2: 設定を開いていれば閉じます; 3: 今の画面がclose_on_escapeで閉じたら設定は開きません; 4: それ以外は設定を開きます]
#   引数: [event: 入力イベント]
#   戻り値: [void: 扱った入力は消費します]
# }
func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.is_pressed() or event.is_echo():
		return
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused is LineEdit and (focused as LineEdit).has_ime_text():
		return
	if focused is TextEdit and (focused as TextEdit).has_ime_text():
		return
	if focused is OptionButton and (focused as OptionButton).get_popup().visible:
		return
	var key: InputEventKey = event as InputEventKey
	if key.keycode == KEY_ESCAPE and page is GodotMatchView and (page as GodotMatchView).is_leave_open():
		# 途中でやめる確認の表示中のEscは「続ける」として扱います（設定は開きません）。
		(page as GodotMatchView).cancel_leave()
		get_viewport().set_input_as_handled()
		return
	if key.keycode == KEY_ESCAPE:
		# 今の画面が閉じるもの（開いた詳細など）を持つなら、それだけを閉じて設定は開きません
		var closed: bool = false
		if not settings.visible and page != null and page.has_method("close_on_escape"):
			closed = page.call("close_on_escape") == true
		if settings.visible:
			close_settings()
		elif not closed:
			open_settings()
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_F11:
		preferences.fullscreen = not preferences.fullscreen
		settings.sync_display()
		_apply_display()
		get_viewport().set_input_as_handled()


func _apply_display() -> void:
	WindowPreferencesController.apply(get_window(), preferences)


func _request_exit() -> void:
	print("KADOCALCIO_BOOTSTRAP_STOP")
	get_tree().quit(0)
