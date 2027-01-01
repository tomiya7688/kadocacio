# {
#   責務: [run_team_tuner_runtime_checks: 実試合の評価・裏の実行・中止の確かめを、実エンジンの試合で行います]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _team: 候補のチームデータ; _opponent: 相手の選択データ]
#   補足: [--team と --opponent（チームのJSONファイル）を引数で受けます。試合は刻みを絞って短くします]
# }
extends SceneTree

const SHORT_GAME_SECONDS: float = 120.0
const SHORT_STEP_LIMIT: int = 4000
const SEEDS: Array[int] = [12345, 987654321]

var _assertions: int = 0
var _failures: int = 0
var _team: Dictionary = {}
var _opponent: Dictionary = {}


# {
#   責務: [_initialize: 引数のチームを読み、各検査を順に行います]
#   処理: [1: --teamと--opponentを読んで検証する; 2: 同じ種の同時実行数1と3の一致を確かめる; 3: 中止でスレッドが残らないことを確かめる; 4: 完了マーカーを出す]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	var args: Dictionary = _arguments()
	if not _load_teams(str(args.get("team", "")), str(args.get("opponent", ""))):
		_expect(false, "チームの読込み")
		_finish()
		return
	TeamTunerWorkerPool.prewarm()
	if OS.get_cmdline_user_args().has("--full-match"):
		_measure_full_match()
		_finish()
		return
	_test_same_seed_across_concurrency()
	_test_cancel_leaves_no_threads()
	_test_stop_before_match()
	_test_sampling_reads_body_actions()
	_test_wall_time_limit_stops_match()
	_test_default_limit_completes_full_match()
	_test_all_failed_candidates_finish()
	_test_time_limit_stops_pool()
	_test_time_limit_stops_driver()
	_finish()


# {
#   責務: [_measure_full_match: 5400秒の1試合の評価時間を1回測って表示します（--full-match を付けた時だけ動きます）]
#   処理: [1: 刻み上限18000・評価区間5400秒の仕事を1件評価する; 2: 所要時間・完走・刻み数・得点を表示する]
#   引数: []
#   戻り値: [void]
# }
func _measure_full_match() -> void:
	var started: int = Time.get_ticks_msec()
	var result: Dictionary = TeamTunerMatchRunner.evaluate_job(_job(true, 12345, 18000, 5400.0))
	var elapsed_ms: int = Time.get_ticks_msec() - started
	print("KADOCALCIO_TEAM_TUNER_RUNTIME: 5400秒の1試合 %dms（完走=%d 刻み=%s 試合時間=%s 得点=%s）" % [elapsed_ms, TeamEditorNumber.as_int(result.get("completed_matches", -1)), str(result.get("steps", "")), str(result.get("game_time", "")), str(result.get("score", ""))])
	_expect(TeamEditorNumber.as_int(result.get("completed_matches", 0)) == 1, "full match must complete")


# {
#   責務: [_arguments: --名前 値 の組を辞書にします]
#   処理: [1: ユーザー引数を先頭から二つずつ読む]
#   引数: []
#   戻り値: [Dictionary: 名前から値]
# }
func _arguments() -> Dictionary:
	var parsed: Dictionary = {}
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var index: int = 0
	while index + 1 < args.size():
		parsed[args[index].trim_prefix("--")] = args[index + 1]
		index += 2
	return parsed


# {
#   責務: [_load_teams: 候補と相手のチームを読み、相手の選択データを作ります]
#   処理: [1: 両方のJSONを厳密に読む; 2: 候補はそのまま、相手は選択データへ変換する]
#   引数: [team_path: 候補のJSON; opponent_path: 相手のJSON]
#   戻り値: [bool: 両方読めたらtrue]
# }
func _load_teams(team_path: String, opponent_path: String) -> bool:
	var team_result: Dictionary = StrictJsonReader.read_file(team_path)
	var opponent_result: Dictionary = StrictJsonReader.read_file(opponent_path)
	if not team_result.get("data") is Dictionary or not opponent_result.get("data") is Dictionary:
		return false
	_team = team_result["data"] as Dictionary
	_opponent = TeamTunerMatchRunner.choice_from_payload(opponent_result["data"] as Dictionary, opponent_path)
	return true


# {
#   責務: [_job: 短い試合の仕事1件を作ります]
#   処理: [1: 候補・相手・会場・種を入れる; 2: 評価区間と刻み上限を短く絞る]
#   引数: [is_home: 会場; seed: 種; step_limit: 刻み上限; game_seconds: 評価区間の秒]
#   戻り値: [Dictionary: 評価の仕事]
# }
func _job(is_home: bool, seed: int, step_limit: int, game_seconds: float) -> Dictionary:
	return {"candidate": _team.duplicate(true), "opponent": _opponent.duplicate(true), "opponent_key": "opponent",
		"is_home": is_home, "fixture_seed": seed, "target_game_time": game_seconds, "match_seconds": game_seconds,
		"step_limit": step_limit}


# {
#   責務: [_run_pool: 仕事を同時実行数でプールへ渡し、pollで全部の結果を受け取ります]
#   処理: [1: プールを作って仕事を渡す; 2: pollを待ち、待ちの間は短く眠る; 3: 結果を仕事の順に返す; 4: プールを破棄する]
#   引数: [jobs: 仕事の配列; concurrency: 同時実行数]
#   戻り値: [Array: 仕事の順の結果]
# }
func _run_pool(jobs: Array, concurrency: int) -> Array:
	var pool: TeamTunerWorkerPool = TeamTunerWorkerPool.new(concurrency)
	pool.begin(jobs)
	while not pool.poll():
		OS.delay_msec(1)
	var results: Array = pool.results()
	pool.dispose()
	return results


# {
#   責務: [_test_same_seed_across_concurrency: 同じ種・同じ候補の評価が、同時実行数1と3で完全に一致することを確かめます]
#   処理: [1: 会場と種を組み合わせた仕事を作る; 2: 同時実行数1と3で評価する; 3: 結果が完全に一致し、失敗がないことを確かめる; 4: 1試合の時間を表示する]
#   引数: []
#   戻り値: [void]
# }
func _test_same_seed_across_concurrency() -> void:
	var jobs: Array = []
	for seed: int in SEEDS:
		for venue: bool in [true, false]:
			jobs.append(_job(venue, seed, SHORT_STEP_LIMIT, SHORT_GAME_SECONDS))
	var started: int = Time.get_ticks_msec()
	var serial: Array = _run_pool(jobs, 1)
	var serial_ms: int = Time.get_ticks_msec() - started
	started = Time.get_ticks_msec()
	var parallel: Array = _run_pool(jobs, 3)
	var parallel_ms: int = Time.get_ticks_msec() - started
	_expect(serial == parallel, "同時実行数1と3の結果が完全に一致する")
	for result_value: Variant in serial:
		_expect(result_value is Dictionary and not (result_value as Dictionary).has("error"), "短い試合が拒否されずに計算される: %s" % str(result_value))
	print("KADOCALCIO_TEAM_TUNER_RUNTIME: 同時実行1=%dms 同時実行3=%dms（%d件）" % [serial_ms, parallel_ms, jobs.size()])


# {
#   責務: [_test_cancel_leaves_no_threads: 中止の後、動いているスレッドが残らず、未完了の結果が捨てられることを確かめます]
#   処理: [1: 長い試合を3件起動する; 2: 少し待ってから中止する; 3: 動いているスレッドが0になったことを確かめる; 4: 中止の後に成功の結果が残らないことを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_cancel_leaves_no_threads() -> void:
	var jobs: Array = [_job(true, 1, 18000, 5400.0), _job(false, 2, 18000, 5400.0), _job(true, 3, 18000, 5400.0)]
	var pool: TeamTunerWorkerPool = TeamTunerWorkerPool.new(3)
	pool.begin(jobs)
	OS.delay_msec(50)
	pool.cancel()
	_expect(pool.running_count() == 0, "中止の後に動いているスレッドが残らない")
	for result_value: Variant in pool.results():
		_expect(not (result_value is Dictionary and not (result_value as Dictionary).has("error")), "中止された試合は成功の結果にならない")
	pool.dispose()


# {
#   責務: [_test_stop_before_match: 中止の確認が真なら試合を計算せず中止の理由を返すことを確かめます]
#   処理: [1: 常に中止と答える確認を渡す; 2: 中止の理由が返ることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_stop_before_match() -> void:
	var result: Dictionary = TeamTunerMatchRunner.evaluate_job(_job(true, 5, SHORT_STEP_LIMIT, SHORT_GAME_SECONDS), Callable(self, "_always_stop"))
	_expect(str(result.get("error", "")) == "中止", "中止の確認が真なら中止として返す")


# {
#   責務: [_test_sampling_reads_body_actions: 試合の途中の標本が、選手の身体の現在の行動（body.action_command）を数えることを確かめます]
#   処理: [1: 試合を開始して途中まで進める; 2: 標本を1回取る; 3: 身体の行動から期待の件数を作る; 4: 標本と期待が一致することを確かめる; 5: 開始時の行動と違う行動が含まれることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_sampling_reads_body_actions() -> void:
	var home: Dictionary = TeamTunerMatchRunner._tuner_choice(_team.duplicate(true))
	var kernel: MatchKernel = MatchKernel.from_input(TeamTunerMatchRunner._payload(home, _opponent.duplicate(true), "7", SHORT_STEP_LIMIT))
	_expect(kernel.error.is_empty() and kernel.apply({"kind": "START"}) and MatchTickSchedule.register(kernel), "試合の開始と刻み表の登録")
	var state: MatchState = kernel._state
	var dt: float = MatchProtocol.values()["max_dt"] as float
	for _step: int in range(600):
		kernel.apply({"kind": "STEP", "dt": dt})
	var sample: Dictionary = {"counts": {}, "active": 0, "samples": 0}
	TeamTunerMatchRunner._sample_team(state, true, sample)
	var expected: Dictionary = {}
	var changed: bool = false
	for player: PlayerState in state.home.players:
		var action: String = str(player.body.action_command)
		expected[action] = TeamEditorNumber.as_int(expected.get(action, 0)) + 1
		if action != str(player.command):
			changed = true
	print("KADOCALCIO_TEAM_TUNER_RUNTIME: 標本=%s 身体の行動=%s" % [str(sample["counts"]), str(expected)])
	_expect((sample["counts"] as Dictionary) == expected, "標本の件数が選手の身体の行動と一致する")
	_expect(changed, "試合の途中では身体の行動が開始時の行動と違う")


# {
#   責務: [_session: 検査用の探索を作ります（相手は1チーム・既定の設定に差分を足します）]
#   処理: [1: 既定の設定（収束まで・精度重視・刻み上限4000）を作る; 2: 差分を上書きする; 3: 候補・相手・分野の定義から探索を作る]
#   引数: [extra: 既定の設定へ上書きする項目]
#   戻り値: [TeamTunerSession: 作った探索]
# }
func _session(extra: Dictionary) -> TeamTunerSession:
	var options: Dictionary = {"time_limit": null, "include_hidden": true, "stagnant_limit": 6, "evaluation_mode": "accuracy", "match_seconds": 5400.0, "step_limit": 18000}
	options.merge(extra, true)
	var categories: Array = (TeamEditorContract.values()["tuner"] as Dictionary)["categories"] as Array
	return TeamTunerSession.new(_team.duplicate(true), [_opponent.duplicate(true)], {}, categories, options, PythonRandomStream.new("7"))


# {
#   責務: [_test_wall_time_limit_stops_match: 試合の壁時計の上限を過ぎたら、途中までを採点して返し（errorにせず）完走数を0にすることを確かめます]
#   処理: [1: 完走に長い時間がかかる試合に0.5秒の上限を付けて評価する; 2: errorが無く、採点（score・metrics）と timed_out が付き、completed_matches が0であることを確かめる; 3: 上限の後すぐに戻ることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_wall_time_limit_stops_match() -> void:
	var job: Dictionary = _job(true, 9, 18000, 5400.0)
	job["wall_time_limit"] = 0.5
	var started: int = Time.get_ticks_msec()
	var result: Dictionary = TeamTunerMatchRunner.evaluate_job(job)
	var elapsed_ms: int = Time.get_ticks_msec() - started
	print("KADOCALCIO_TEAM_TUNER_RUNTIME: 壁時計の上限の試合 %dms（timed_out=%s 完走=%s 刻み=%s）" % [elapsed_ms, str(result.get("timed_out", "なし")), str(result.get("completed_matches", "なし")), str(result.get("steps", ""))])
	_expect(not result.has("error"), "壁時計の上限では失敗（error）にせず、途中までを返す")
	var timed_out: bool = result.get("timed_out", false) as bool
	_expect(timed_out, "壁時計の上限で止めたことを timed_out で示す")
	_expect(TeamEditorNumber.as_int(result.get("completed_matches", -1)) == 0, "壁時計で止めた試合は完走数に数えない")
	_expect(result.has("score") and result.has("metrics"), "途中までの試合も採点（score・metrics）を持つ")
	_expect(elapsed_ms < 2500, "壁時計の上限の後はすぐ戻る（%dms）" % elapsed_ms)


# {
#   責務: [_test_default_limit_completes_full_match: 上限を何も指定しない既定の設定（収束まで・精度重視）で、90分の実試合が1つ完走することを確かめます]
#   処理: [1: 既定の設定の探索を作り、1候補の仕事（相手1・会場2）を得る; 2: 先頭の仕事（ホーム）を1試合として評価する; 3: 既定の上限が仕事に入っていること、完走・採点を確かめる; 4: 結果を探索へ渡し、完走数が1以上になることを確かめる]
#   引数: []
#   戻り値: [void]
#   補足: [手元で約20秒。上限（既定の180秒）に当たって止まるとこの試験は失敗します]
# }
func _test_default_limit_completes_full_match() -> void:
	var session: TeamTunerSession = _session({})
	var jobs: Array = session.begin_candidate()
	_expect(not jobs.is_empty(), "既定の設定で候補の仕事が作られる")
	if jobs.is_empty():
		return
	var job: Dictionary = jobs[0] as Dictionary
	_expect(is_equal_approx(TeamTunerField.number(job.get("wall_time_limit", 0.0)), TeamTunerSession.DEFAULT_WORKER_MATCH_TIME_LIMIT), "既定の壁時計の上限が仕事に入る")
	var started: int = Time.get_ticks_msec()
	var result: Dictionary = TeamTunerMatchRunner.evaluate_job(job)
	var elapsed_ms: int = Time.get_ticks_msec() - started
	print("KADOCALCIO_TEAM_TUNER_RUNTIME: 既定の上限での90分の試合 %dms（完走=%s 刻み=%s）" % [elapsed_ms, str(result.get("completed_matches", "なし")), str(result.get("steps", ""))])
	var full_timed_out: bool = result.get("timed_out", true) as bool
	_expect(not result.has("error") and not full_timed_out, "既定の上限の中で90分の試合が止まらずに終わる")
	session.accept_results([result])
	_expect(session.completed_matches >= 1, "完走した試合が探索の完走数に入る（%d）" % session.completed_matches)


# {
#   責務: [_test_all_failed_candidates_finish: 完走0の候補が続いたら、収束を待たず失敗の理由で終えることを確かめます]
#   処理: [1: 候補の仕事を作り、結果を空（全試合が失敗）として渡すことを50件まで繰り返す; 2: 探索が終わったことを確かめる; 3: 理由に完走が無いことの文があることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_all_failed_candidates_finish() -> void:
	var session: TeamTunerSession = _session({})
	var rounds: int = 0
	while not session.finished and rounds < 50:
		if session.begin_candidate().is_empty():
			break
		session.accept_results([])
		rounds += 1
	print("KADOCALCIO_TEAM_TUNER_RUNTIME: 完走0の候補 %d件で終了理由=%s" % [rounds, session.finish_reason])
	_expect(session.finished, "完走0の候補が続いたら探索を終える（%d件）" % rounds)
	_expect(session.finish_reason.contains("完走"), "完走0で終えた理由を文で示す: " + session.finish_reason)


# {
#   責務: [_test_time_limit_stops_pool: 時間上限の探索を裏のプールで動かすと、候補の試合を待たずに時間で止めることを確かめます]
#   処理: [1: 時間上限1秒の探索を裏のプールで始める; 2: 探索が終わるまでpollする; 3: 時間上限の理由で終わり、所要時間が上限の近くに収まることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_time_limit_stops_pool() -> void:
	var session: TeamTunerSession = _session({"time_limit": 1.0})
	var pool: TeamTunerWorkerPool = TeamTunerWorkerPool.new(2)
	var run: TeamEditorTunerRun = TeamEditorTunerRun.new()
	var started: int = Time.get_ticks_msec()
	run.start_pool(session, pool)
	var guard: int = 0
	while run.is_busy() and guard < 60000:
		run.poll(5.0)
		OS.delay_msec(1)
		guard += 1
	var elapsed_ms: int = Time.get_ticks_msec() - started
	run.dispose()
	print("KADOCALCIO_TEAM_TUNER_RUNTIME: 裏のプールの時間上限 %dms（理由=%s）" % [elapsed_ms, session.finish_reason])
	_expect(session.finished and session.finish_reason.begins_with("時間上限"), "時間上限で探索を終える: " + session.finish_reason)
	_expect(elapsed_ms < 2500, "時間上限の後は候補の試合を待たずに止まる（%dms）" % elapsed_ms)


# {
#   責務: [_test_time_limit_stops_driver: 時間上限の探索を主スレッドの駆動で動かしても、候補の試合を待たずに止まることを確かめます]
#   処理: [1: 時間上限1秒の探索と2並列のプールを作る; 2: 駆動で探索を終わりまで進める; 3: 時間上限の理由で終わり、所要時間が上限の近くに収まることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_time_limit_stops_driver() -> void:
	var session: TeamTunerSession = _session({"time_limit": 1.0})
	var pool: TeamTunerWorkerPool = TeamTunerWorkerPool.new(2)
	var started: int = Time.get_ticks_msec()
	TeamTunerParallelDriver.run(session, pool, 50, Callable())
	var elapsed_ms: int = Time.get_ticks_msec() - started
	pool.dispose()
	print("KADOCALCIO_TEAM_TUNER_RUNTIME: 駆動の時間上限 %dms（理由=%s）" % [elapsed_ms, session.finish_reason])
	_expect(session.finished and session.finish_reason.begins_with("時間上限"), "駆動でも時間上限で探索を終える: " + session.finish_reason)
	_expect(elapsed_ms < 2500, "駆動でも候補の試合を待たずに止まる（%dms）" % elapsed_ms)


# {
#   責務: [_always_stop: 常に中止を答えます（中止の確認の検査用）]
#   処理: [1: 真を返す]
#   引数: []
#   戻り値: [bool: 常にtrue]
# }
func _always_stop() -> bool:
	return true


# {
#   責務: [_expect: 検査条件を記録し、満たさなければ失敗として数えます]
#   処理: [1: 検査数を増やす; 2: 満たさなければ失敗を増やして理由を出す]
#   引数: [condition: 検査条件; detail: 検査の名前]
#   戻り値: [void]
# }
func _expect(condition: bool, detail: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("KADOCALCIO_TEAM_TUNER_RUNTIME_FAILURE: %s" % detail)


# {
#   責務: [_finish: 完了マーカーを出力し、失敗の有無を終了コードに反映します]
#   処理: [1: 検査数と失敗数を出す; 2: 失敗が0なら終了コード0で終える]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _finish() -> void:
	print("KADOCALCIO_TEAM_TUNER_RUNTIME: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
