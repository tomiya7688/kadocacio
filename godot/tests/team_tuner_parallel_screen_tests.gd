extends SceneTree
## チューナー画面の実試合の検査です。試合の評価の差込み口を空のままにして、裏のプールで実試合を走らせ、刻み上限を小さくして完走・適用・取消し・中止・離脱・閉じるを確かめます。一時フォルダだけを使います。

const BOOTSTRAP_SCENE: PackedScene = preload("res://scenes/app/bootstrap.tscn")
const TUNER_TAB: int = 4
const FRAME_BUDGET_MS: float = 16.0

var _failures: int = 0
var _assertions: int = 0
var _view: GodotTeamEditorView
var _max_frame_ms: float = 0.0
var _frames_measured: int = 0
var _over_budget: int = 0


# {
#   責務: [_initialize: 検査を次のフレームで始めます]
#   処理: [1: _run を遅延して呼ぶ]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 実試合のチューナーを、開始・完走・適用と取消し・中止・離脱・閉じるの順に確かめます]
#   処理: [1: 一時フォルダをデータ基準にして起動する; 2: 3チームを保存して自チームを開く; 3: 刻み上限を小さくして開始し、主スレッドの1フレームの時間を測る; 4: 各経路を確かめる]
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
	var data_root: String = args[at + 1].replace("\\", "/").path_join("tuner_parallel")
	DirAccess.make_dir_recursive_absolute(data_root.path_join("teams"))
	OS.set_environment("KADOCALCIO_DATA_ROOT", data_root)
	var app: KadocalcioBootstrap = BOOTSTRAP_SCENE.instantiate() as KadocalcioBootstrap
	root.add_child(app)
	await _settle()
	await _click((app.page as GodotMainMenuView).route_buttons[2])
	_view = app.page as GodotTeamEditorView
	_expect(_view != null, "menu opens the editor")
	_expect(not _view.tuner.evaluator.is_valid(), "production path has no injected evaluator")
	var profile: String = TeamEditorWidgets.value_of(_view.list_panel.profile_select)
	await _make_team("相手A", profile)
	var own: String = await _make_team("自チーム", profile)
	_expect(_view.session.open(own), "own team opens")
	await _settle()
	await _click(_view.tab_buttons[TUNER_TAB])
	_small_matches()
	await _check_note()
	await _check_full_real_run()
	await _check_cancel_real_run(own)
	await _check_leave_real_run(own)
	await _check_close_real_run(own)
	app.queue_free()
	await _settle()
	print("KADOCALCIO_TEAM_TUNER_PARALLEL_SCREEN_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	print("KADOCALCIO_TEAM_TUNER_PARALLEL_FRAME: max %.2f ms over %d frames (budget %.0f ms), over budget %d frames" % [_max_frame_ms, _frames_measured, FRAME_BUDGET_MS, _over_budget])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_small_matches: 試験用に刻み上限と試合の長さを小さくした設定を、チューナーの設定へ入れます]
#   処理: [1: 契約の設定の写しを作る; 2: 試合の長さ・刻み上限（60秒の評価が完走する1300刻み）・1件の上限時間・速度重視・最大試行数（2件）を入れる; 3: 写しをチューナーへ戻す]
#   引数: []
#   戻り値: [void: 設定を変えます（契約の原本は変えません）]
#   副作用: [チューナーの設定の写しを差し替えます]
# }
func _small_matches() -> void:
	var options: Dictionary = (_view.tuner.options as Dictionary).duplicate(true)
	options["match_seconds"] = 600.0
	options["step_limit"] = 1300
	options["worker_match_time_limit_seconds"] = 30.0
	options["speed_evaluation_minutes"] = 1.0
	options["speed_max_trials"] = 2
	_view.tuner.options = options
	var config: Dictionary = _view.tuner.settings()
	if config["評価モード"] != "速度重視":
		_view.tuner.toggle_evaluation()
	if config["終了条件"] != "収束まで":
		_view.tuner.toggle_end_mode()


# {
#   責務: [_check_note: 編集中のチームを相手から外す理由の案内が出ていることを確かめます]
#   処理: [1: 案内の文字を読む; 2: 相手から外す理由の言い回しが含まれるかを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _check_note() -> void:
	var note: Label = _view.tuner_panel.run_panel.exclusion_note
	_expect(note.text.contains("相手に含めません"), "own team exclusion note is shown")


# {
#   責務: [_check_full_real_run: 実試合で開始し、進み具合が動いて完走し、最良案を適用して取り消せることを確かめます]
#   処理: [1: 開始の案内にCPU上限とコア数が出ることを確かめる; 2: 終わるまで1フレームずつ進め、主スレッドの時間を測る; 3: 完走の数と最良案の適用、取消しを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を数えます]
# }
func _check_full_real_run() -> void:
	var panel: TeamEditorTunerPanel = _view.tuner_panel
	var before: Dictionary = _view.session.draft.payload.duplicate(true)
	await _click(panel.run_panel.start_button)
	_expect(_view.tuner.message.contains("CPU上限") and _view.tuner.message.contains("コアでヘッドレス試合を開始しました"), "start message shows the CPU limit and cores: " + _view.tuner.message)
	_expect(not _view.tuner.message.contains("未接続"), "start is not refused as unconnected")
	var frames: int = await _run_until_idle(20000)
	_expect(frames < 20000 and not _view.tuner.is_busy(), "real search finishes: %d frames" % frames)
	_expect(_view.tuner.message.begins_with("チューニング完了"), "finish message: " + _view.tuner.message)
	var search: TeamTunerSession = _view.tuner.run.tuner
	_expect(search.completed_matches > 0 and search.trials >= 1, "real matches completed: %d matches, %d trials" % [search.completed_matches, search.trials])
	_expect(search.candidate_done == search.candidate_expected or search.finished, "progress reached the end of the candidate")
	_expect(search.progress() >= 1.0 or search.finished, "search progress reached the end")
	_expect(_view.session.draft.payload == search.best_payload and _view.session.draft.dirty, "the best plan is applied to the draft")
	await _click(panel.run_panel.undo_button)
	_expect(_view.session.draft.payload == before, "undo returns to the plan before the real search")


# {
#   責務: [_check_cancel_real_run: 実試合の途中で中止し、スレッドが残らず、最良案が適用されないことを確かめます]
#   処理: [1: 完走が1件になるまで進める; 2: 中止を押して待ち合わせの時間を測る; 3: 全スレッドが終わり、変更が無いことを確かめる]
#   引数: [own: 自チームの相対パス]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_cancel_real_run(own: String) -> void:
	var panel: TeamEditorTunerPanel = _view.tuner_panel
	var before: Dictionary = _view.session.draft.payload.duplicate(true)
	await _click(panel.run_panel.start_button)
	var guard: int = 0
	while _view.tuner.run.tuner.completed_matches < 1 and _view.tuner.is_busy() and guard < 20000:
		await _frame_measured()
		guard += 1
	var pool: TeamTunerWorkerPool = _view.tuner.run._pool
	var started: int = Time.get_ticks_usec()
	await _click(panel.run_panel.start_button)
	var wait_ms: float = float(Time.get_ticks_usec() - started) / 1000.0
	_expect(not _view.tuner.is_busy(), "cancel stops the search")
	_expect(_view.tuner.run._pool == null, "cancel releases the worker pool")
	_expect(pool == null or pool.running_count() == 0, "no worker thread remains after cancel")
	_expect(pool == null or _pids_gone(pool.spawned_pids()), "no child process remains after cancel")
	_expect(_view.session.draft.payload == before, "cancel does not apply the unfinished best plan")
	print("KADOCALCIO_TEAM_TUNER_PARALLEL_CANCEL: wait %.1f ms (click to idle)" % wait_ms)
	_expect(_view.session.open(own), "reopen own team after cancel")
	await _settle()
	await _click(_view.tab_buttons[TUNER_TAB])


# {
#   責務: [_check_leave_real_run: 実試合の途中で一覧へ戻っても、待ち合わせてからスレッドが残らないことを確かめます]
#   処理: [1: 開始して完走が1件になるまで進める; 2: 一覧へ戻るを押す; 3: 探索が終わり一覧へ移り、プールが空であることを確かめる]
#   引数: [own: 自チームの相対パス]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_leave_real_run(own: String) -> void:
	var panel: TeamEditorTunerPanel = _view.tuner_panel
	await _click(panel.run_panel.start_button)
	var guard: int = 0
	while _view.tuner.run.tuner.completed_matches < 1 and _view.tuner.is_busy() and guard < 20000:
		await _frame_measured()
		guard += 1
	var pool: TeamTunerWorkerPool = _view.tuner.run._pool
	var started: int = Time.get_ticks_usec()
	await _click(_view.back_button)
	var frames: int = await _run_until_idle(20000)
	var wait_ms: float = float(Time.get_ticks_usec() - started) / 1000.0
	_expect(_view.session.entries.size() > 0 and not _view.editor.visible, "leaving returns to the list after the stop")
	_expect(pool == null or pool.running_count() == 0, "leaving leaves no worker thread")
	_expect(pool == null or _pids_gone(pool.spawned_pids()), "leaving leaves no child process")
	print("KADOCALCIO_TEAM_TUNER_PARALLEL_LEAVE: %d frames, wait %.1f ms" % [frames, wait_ms])
	_expect(_view.session.open(own), "reopen own team after leaving")
	await _settle()
	await _click(_view.tab_buttons[TUNER_TAB])


# {
#   責務: [_check_close_real_run: 実試合の途中で閉じても、待ち合わせてからスレッドが残らないことを確かめます]
#   処理: [1: 開始して完走が1件になるまで進める; 2: 閉じる要求をして、計算を止めるまで進める; 3: プールが空であることを確かめる]
#   引数: [own: 自チームの相対パス]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_close_real_run(own: String) -> void:
	await _click(_view.tuner_panel.run_panel.start_button)
	var guard: int = 0
	while _view.tuner.run.tuner.completed_matches < 1 and _view.tuner.is_busy() and guard < 20000:
		await _frame_measured()
		guard += 1
	var pool: TeamTunerWorkerPool = _view.tuner.run._pool
	var started: int = Time.get_ticks_usec()
	var closed: bool = _view.request_close()
	var wait_ms: float = float(Time.get_ticks_usec() - started) / 1000.0
	_expect(not _view.tuner.is_busy(), "closing stops the search before the window closes")
	_expect(pool == null or pool.running_count() == 0, "closing leaves no worker thread")
	_expect(pool == null or _pids_gone(pool.spawned_pids()), "closing leaves no child process")
	print("KADOCALCIO_TEAM_TUNER_PARALLEL_CLOSE: closed=%s, wait %.1f ms" % [str(closed), wait_ms])
	_expect(_view.session.open(own), "reopen own team after closing")
	await _settle()


# {
#   責務: [_run_until_idle: 計算が終わるまで1フレームずつ進め、各フレームの主スレッドの時間を測ります]
#   処理: [1: 計算が続く間、フレームを進めて見送る; 2: 進んだフレーム数を返す]
#   引数: [limit: 上限のフレーム数]
#   戻り値: [int: 進めたフレーム数]
# }
func _run_until_idle(limit: int) -> int:
	var frames: int = 0
	while _view.tuner.is_busy() and frames < limit:
		await _frame_measured()
		frames += 1
	await _settle()
	return frames


# {
#   責務: [_frame_measured: 1フレーム進め、その間の画面の処理（_process）の主スレッドの時間を測ります]
#   処理: [1: 次のフレームを待つ; 2: 画面の_processを1回だけ時間を測って呼ぶ; 3: 最大の時間を更新する]
#   引数: []
#   戻り値: [void: 測った値を記録します]
# }
func _frame_measured() -> void:
	await process_frame
	var started: int = Time.get_ticks_usec()
	_view._process(0.0)
	var elapsed_ms: float = float(Time.get_ticks_usec() - started) / 1000.0
	_max_frame_ms = maxf(_max_frame_ms, elapsed_ms)
	if elapsed_ms > FRAME_BUDGET_MS:
		_over_budget += 1
	_frames_measured += 1


# {
#   責務: [_make_team: 名前を付けたチームを新規に作って保存し、一覧へ戻ります]
#   処理: [1: 初期のひな形で作る; 2: 名前を入れる; 3: 保存して一覧へ戻る; 4: 保存先の相対パスを返す]
#   引数: [team_name: チーム名; profile: 生成プロファイル]
#   戻り値: [String: 保存したチームの相対パス]
# }
func _make_team(team_name: String, profile: String) -> String:
	_view.session.create(TeamEditorTemplate.MODE_INITIAL, "", "中", profile)
	_view.session.draft.set_team_field("チーム名", team_name)
	_view.session.save()
	var relative: String = _view.session.draft.source_relative
	_view.session.back()
	await _settle()
	return relative


# {
#   責務: [_settle: 画面の配置と入力の反映を待ちます]
#   処理: [1: 数フレームを進める]
#   引数: []
#   戻り値: [void]
# }
func _settle() -> void:
	for frame: int in 4:
		await process_frame
		await process_frame


# {
#   責務: [_click: 部品の中央をマウスで押し、反映を待ちます]
#   処理: [1: 部品が入っているスクロールを動かす; 2: 押下と解放を送る]
#   引数: [control: 押す部品]
#   戻り値: [void: 入力を送ります]
# }
func _click(control: Control) -> void:
	var scroll: Node = control.get_parent()
	while scroll != null and not scroll is ScrollContainer:
		scroll = scroll.get_parent()
	if scroll is ScrollContainer:
		(scroll as ScrollContainer).ensure_control_visible(control)
		await _settle()
	var point: Vector2 = control.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.pressed = pressed
		root.push_input(event, true)
		await _settle()


# {
#   責務: [_pids_gone: 番号の全ての子プロセスが終わっているかを返します（画面を離れた後に子が残らないことを確かめます）]
#   処理: [1: 番号を順に調べ、1つでも生きていれば偽]
#   引数: [pids: 子プロセスの番号の配列]
#   戻り値: [bool: 全て終わっていればtrue]
# }
func _pids_gone(pids: Array) -> bool:
	for value: Variant in pids:
		if WorkerProcess.pid_is_alive(value as int):
			return false
	return true


# {
#   責務: [_expect: 条件を数え、失敗を報告します]
#   処理: [1: 件数を増やす; 2: 真でなければ失敗にする]
#   引数: [condition: 判定値; description: 失敗時の説明]
#   戻り値: [void: 結果を記録します]
# }
func _expect(condition: Variant, description: String) -> void:
	_assertions += 1
	if not (condition is bool and condition as bool):
		_failures += 1
		push_error("Assertion failed: " + description)
