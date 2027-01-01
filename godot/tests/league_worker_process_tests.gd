# {
#   責務: [LeagueWorkerProcessTests: 計算用プロセスの試験です。通信の形式、親の死亡、中止、異常終了からの回復、起動失敗の戻し、1・2・3プロセスの一致を確かめます。汎用の親（WorkerJobPool）で動くAI評価の仕事も同じ子で確かめます]
#   フィールド: [STEP_LIMIT: 試験に使う刻み上限（全体の時間を抑えるため短くします）; MATCH_FILES: 公開チームの選択データのファイル名; _assertions: 検査数; _failures: 失敗数; _teams: 読み込んだ公開チーム]
#   補足: [子プロセスは実行中のエンジン自身です。並列と逐次の一致は同じGodot内で検査します]
# }
extends SceneTree

const STEP_LIMIT: int = 600
const WAIT_MSEC: int = 120000
const MATCH_FILES: Array[String] = [
	"kadoka_original_A/AOBA UNITED.json", "kadoka_original_A/LOAD SPIn.json",
	"kadoka_original_A/トルテポルテ.json", "kadoka_original_A/京都パープルズ.json",
]
const COMPARED_KEYS: Array[String] = ["home_score", "away_score", "home_shots", "away_shots", "home_possession",
	"away_possession", "goal_scorers", "game_time", "engine_steps", "fulltime", "finish_reason"]
const AI_GAME_SECONDS: float = 30.0
const AI_FULL_MATCH: float = -1.0

var _assertions: int = 0
var _failures: int = 0
var _teams: Array[Dictionary] = []


# {
#   責務: [_initialize: 試験を次のフレームで始めます]
#   処理: [1: 検査の本体を遅らせて呼ぶ]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_expect: 1件の検査を数え、失敗なら名前を出します]
#   処理: [1: 検査数を増やす; 2: 偽なら失敗数を増やしてエラーを出す]
#   引数: [condition: 真偽; label: 検査の名前]
#   戻り値: [void]
# }
func _expect(condition: Variant, label: String) -> void:
	_assertions += 1
	if not (condition as bool):
		_failures += 1
		push_error(label)


# {
#   責務: [_run: 全検査を順に実行し、結果の行を出して終了します]
#   処理: [1: 公開チームを読む; 2: 各検査を実行する; 3: 件数を表示して終了コードを返す]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	_teams = _load_teams()
	_expect(_teams.size() == MATCH_FILES.size(), "public teams load")
	_check_protocol()
	_check_float_round_trip()
	_check_child_exits_when_parent_dies()
	_check_equal_across_process_counts()
	_check_cancel_and_join()
	_check_pid_liveness_methods()
	_check_crash_recovery()
	_check_launch_failure_falls_back()
	_check_synced_launch_failure_keeps_every_job()
	_check_child_stderr_is_drained()
	_check_rejected_job_asks_again()
	_check_one_job_starts_one_child()
	_check_ai_pool()
	print("KADOCALCIO_LEAGUE_WORKER_PROCESS_TESTS: passed=%d failed=%d" % [_assertions - _failures, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_load_teams: 試験に使う公開チームを読みます]
#   処理: [1: teams フォルダの場所を作る; 2: 選んだ4件を読んで選択用の辞書にする]
#   引数: []
#   戻り値: [Array[Dictionary]: 読めたチーム]
# }
func _load_teams() -> Array[Dictionary]:
	var teams: Array[Dictionary] = []
	var root: String = ProjectSettings.globalize_path("res://../teams").simplify_path()
	for file: String in MATCH_FILES:
		var result: TeamLoadResult = TeamJsonRepository.new().load_file(root.path_join(file), root)
		if result.team != null:
			teams.append(result.team.to_choice())
	return teams


# {
#   責務: [_jobs: 公開チームの組から試合の仕事を作ります]
#   処理: [1: 2チームずつ組にする; 2: 識別子と対戦の辞書を付けた仕事を作る]
#   引数: [count: 作る試合数]
#   戻り値: [Array: 仕事の配列]
# }
func _jobs(count: int) -> Array:
	var jobs: Array = []
	for index: int in range(count):
		var home: Dictionary = _teams[(index * 2) % _teams.size()].duplicate(true)
		var away: Dictionary = _teams[(index * 2 + 1) % _teams.size()].duplicate(true)
		jobs.append({"fixture_id": "W%d" % index, "label": "w", "fixture": {"id": "W%d" % index, "home_name": home["name"], "away_name": away["name"], "league": "x"}, "home": home, "away": away})
	return jobs


# {
#   責務: [_collect: 仕事を計算プールで全件処理し、識別子ごとの結果を返します]
#   処理: [1: 計算を始める; 2: 完了まで結果を受け取る; 3: 待ち合わせて閉じる]
#   引数: [pool: 計算プール; jobs: 仕事; workers: 子の数; limit: 刻み上限]
#   戻り値: [Dictionary: 識別子から結果の辞書]
# }
func _collect(pool: LeagueMatchPool, jobs: Array, workers: int, limit: int) -> Dictionary:
	pool.start_full(jobs, workers, 1.0, Callable(), limit, 1.0)
	return _drain_all(pool)


# {
#   責務: [_drain_all: 計算プールの結果を全員終わるまで集め、最後に閉じます（開始は呼び出し側が行います）]
#   処理: [1: 実行中なら drain で結果を取る; 2: 終わるか上限時間を超えたら抜ける; 3: 待ち合わせて閉じる]
#   引数: [pool: 開始済みの計算プール]
#   戻り値: [Dictionary: 識別子から結果の辞書]
# }
func _drain_all(pool: LeagueMatchPool) -> Dictionary:
	var collected: Dictionary = {}
	var started: int = Time.get_ticks_msec()
	while true:
		var running: bool = pool.is_running()
		for envelope_value: Variant in pool.drain():
			var envelope: Dictionary = envelope_value as Dictionary
			collected[str(envelope["fixture_id"])] = envelope["result"]
		if not running or Time.get_ticks_msec() - started > WAIT_MSEC:
			break
		OS.delay_msec(2)
	pool.join_all()
	return collected


# {
#   責務: [_same: 2つの結果が比べる項目すべてで一致するかを返します]
#   処理: [1: 比べる項目を順に見る; 2: 1つでも違えば偽を返す]
#   引数: [left: 結果; right: 結果]
#   戻り値: [bool: 一致すれば真]
# }
func _same(left: Dictionary, right: Dictionary) -> bool:
	for key: String in COMPARED_KEYS:
		if left.get(key) != right.get(key):
			return false
	return true


# {
#   責務: [_new_pool: 試験用の計算プールを作ります]
#   処理: [1: 盤と時計を新しく作る; 2: プールに渡す]
#   引数: []
#   戻り値: [LeagueMatchPool: 新しい計算プール]
# }
func _new_pool() -> LeagueMatchPool:
	return LeagueMatchPool.new(LeagueLiveBoard.new(), LeagueSyncClock.new())


# {
#   責務: [_check_protocol: 行の形式が、壊れた行と大きな行を正しく扱うかを確かめます]
#   処理: [1: 空の行・壊れた行が無視されることを見る; 2: 30万字の日本語を含む行を往復させ、中身が一致するかを見る]
#   引数: []
#   戻り値: [void]
# }
func _check_protocol() -> void:
	_expect(WorkerProtocol.decode_line("").is_empty(), "empty line is ignored")
	_expect(WorkerProtocol.decode_line("plain banner").is_empty(), "banner line is ignored")
	_expect(WorkerProtocol.decode_line(WorkerProtocol.MARKER + "{broken").is_empty(), "broken json is ignored")
	var parts: PackedStringArray = PackedStringArray()
	for index: int in range(30000):
		parts.append("日本語テキスト")
	var big: String = "".join(parts)
	var line: String = WorkerProtocol.encode_line("result", {"text": big, "ja": "かどカルチョ"}).trim_suffix("\n")
	var back: Dictionary = WorkerProtocol.decode_line(line)
	_expect(not back.is_empty() and str(back["type"]) == "result", "large line decodes")
	if not back.is_empty():
		var payload: Dictionary = back["payload"] as Dictionary
		_expect(str(payload["text"]) == big and str(payload["ja"]) == "かどカルチョ", "large line keeps its text")


# {
#   責務: [_check_float_round_trip: 小数2万個を1行の往復で送ったとき、1ビットも変わらないことを確かめます]
#   処理: [1: 乱数（固定の種）で2万個の小数を作る; 2: 1件ずつ encode_line と decode_line で往復させる; 3: 型と値が完全に同じかを数え、0件であることを見る]
#   引数: []
#   戻り値: [void]
# }
func _check_float_round_trip() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20260101
	var mismatches: int = 0
	for index: int in range(20000):
		var value: float = float(rng.randi_range(0, 9999999)) / 100000.0 + rng.randf() * 0.000001
		var line: String = WorkerProtocol.encode_line("float", value).trim_suffix("\n")
		var back: Dictionary = WorkerProtocol.decode_line(line)
		if back.is_empty() or typeof(back["payload"]) != TYPE_FLOAT or (back["payload"] as float) != value:
			mismatches += 1
	_expect(mismatches == 0, "20000 floats round trip exactly (mismatches=%d)" % mismatches)
	var exact: Dictionary = WorkerProtocol.decode_line(WorkerProtocol.encode_line("float", 11.950000000000035).trim_suffix("\n"))
	_expect(not exact.is_empty() and (exact["payload"] as float) == 11.950000000000035, "the one-bit case 11.950000000000035 keeps its last bit")


# {
#   責務: [_check_child_exits_when_parent_dies: 親のパイプが全部閉じた子プロセスが自分で終わることを確かめます（Windows でも動くよう sh と /dev/null は使いません）]
#   処理: [1: execute_with_pipe で子を直接起動する; 2: ready の行が来るまで標準出力を読む（上限あり・子が死んだら抜ける）; 3: ready の後に標準入出力と標準エラーを閉じ、親が死んだ状態を再現する; 4: WAIT_MSEC 以内に子が終わるかを見る; 5: 終わらなければ強制終了する]
#   引数: []
#   戻り値: [void]
# }
func _check_child_exits_when_parent_dies() -> void:
	var launched: Dictionary = OS.execute_with_pipe(OS.get_executable_path(), WorkerLaunch.child_arguments(WorkerJobRegistry.KIND_LEAGUE_MATCH, PackedStringArray()))
	var launched_ok: bool = launched.has("pid") and launched.has("stdio") and launched.has("stderr")
	_expect(launched_ok, "child starts for the parent-death check")
	if not launched_ok:
		return
	var pid: int = launched["pid"] as int
	var stdio: FileAccess = launched["stdio"] as FileAccess
	var stderr: FileAccess = launched["stderr"] as FileAccess
	var ready: bool = false
	var started: int = Time.get_ticks_msec()
	while not ready and Time.get_ticks_msec() - started < WAIT_MSEC:
		var line: String = stdio.get_line()
		if line.is_empty():
			# 空の行が続く時は子の生死を見てから少し待ちます（子が死んでいれば読み続けません）。
			if not WorkerProcess.pid_is_alive(pid):
				break
			OS.delay_msec(1)
			continue
		ready = str(WorkerProtocol.decode_line(line).get("type", "")) == "ready"
	_expect(ready, "the child reports ready before the parent side closes")
	if not ready:
		if WorkerProcess.pid_is_alive(pid):
			OS.kill(pid)
		stdio.close()
		stderr.close()
		return
	# 親が死んで全パイプが閉じた状態を再現します。子は標準入力の EOF で終わるはずです。
	stdio.close()
	stderr.close()
	started = Time.get_ticks_msec()
	while WorkerProcess.pid_is_alive(pid) and Time.get_ticks_msec() - started < WAIT_MSEC:
		OS.delay_msec(20)
	_expect(not WorkerProcess.pid_is_alive(pid), "child exits when its stdin reaches EOF")
	if WorkerProcess.pid_is_alive(pid):
		OS.kill(pid)


# {
#   責務: [_check_equal_across_process_counts: 逐次（本体で1本ずつ計算）と1・2・3プロセスの結果が、辞書の全項目で完全に一致することを確かめます]
#   処理: [1: 逐次で基準の結果を作る; 2: 1プロセスで同じ仕事を計算して基準と比べる; 3: 2プロセスと3プロセスでも同じく比べる]
#   引数: []
#   戻り値: [void]
# }
func _check_equal_across_process_counts() -> void:
	var jobs: Array = _jobs(4)
	var sequential: Dictionary = _sequential(jobs)
	_expect(sequential.size() == jobs.size(), "sequential returns every match")
	for workers: int in [1, 2, 3]:
		var got: Dictionary = _collect(_new_pool(), jobs, workers, STEP_LIMIT)
		_expect(got.size() == jobs.size(), "%d processes return every match" % workers)
		for key: Variant in sequential.keys():
			_expect(got.has(key) and (got[key] as Dictionary) == (sequential[key] as Dictionary), "%d processes equal sequential in every field: %s" % [workers, str(key)])


# {
#   責務: [_sequential: 同じ仕事を親の中で1本ずつ計算し、識別子ごとの結果を返します（基準の値）]
#   処理: [1: 仕事ごとに LeagueMatchSimulator.play_match を刻み上限つきで呼ぶ; 2: 識別子をキーに辞書へ入れる]
#   引数: [jobs: 仕事の配列]
#   戻り値: [Dictionary: 識別子から結果の辞書]
# }
func _sequential(jobs: Array) -> Dictionary:
	var results: Dictionary = {}
	for job_value: Variant in jobs:
		var job: Dictionary = job_value as Dictionary
		results[str(job["fixture_id"])] = LeagueMatchSimulator.play_match(job["fixture"] as Dictionary, job["home"] as Dictionary, job["away"] as Dictionary, STEP_LIMIT, 1.0)
	return results


# {
#   責務: [_check_cancel_and_join: 中止の後に、すべての子プロセスが残らず終わることを確かめます]
#   処理: [1: 長い仕事を2つの子で始める; 2: 子が準備できてから中止する; 3: 計算が止まるまで待つ; 4: 記録された子のプロセスが動いていないことを見る]
#   引数: []
#   戻り値: [void]
# }
func _check_cancel_and_join() -> void:
	var pool: LeagueMatchPool = _new_pool()
	pool.start_full(_jobs(4), 2, 1.0, Callable(), 18000, 1.0)
	var started: int = Time.get_ticks_msec()
	while pool.spawn_stats().size() < 2 and Time.get_ticks_msec() - started < WAIT_MSEC:
		pool.pump()
		OS.delay_msec(10)
	var pids: Array = []
	for stat_value: Variant in pool.spawn_stats():
		pids.append((stat_value as Dictionary)["pid"])
	_expect(pids.size() == 2, "both children report ready before cancel")
	pool.cancel()
	started = Time.get_ticks_msec()
	while pool.is_running() and Time.get_ticks_msec() - started < WAIT_MSEC:
		pool.pump()
		pool.drain()
		OS.delay_msec(10)
	_expect(not pool.is_running(), "cancel stops the pool")
	pool.join_all()
	for pid_value: Variant in pids:
		_expect(not WorkerProcess.pid_is_alive(pid_value as int), "no child survives cancel and join")


# {
#   責務: [_check_pid_liveness_methods: 生存確認の経路が、生きている子と終わった子で正しい答えを返すことを確かめます（Linux は /proc の経路と OS の経路の両方、それ以外は OS の経路だけ）]
#   処理: [1: 子を起動して生きていることを確かめる; 2: Linux では両経路で生きていることを見て、子を止めて /proc の経路で終わったことを見る; 3: それ以外は OS の経路で生きていることを見て、子を止めて5秒以内に偽になることを見る; 4: 子を閉じる]
#   引数: []
#   戻り値: [void]
# }
func _check_pid_liveness_methods() -> void:
	var child: WorkerProcess = WorkerProcess.spawn(OS.get_executable_path(), WorkerLaunch.child_arguments(WorkerJobRegistry.KIND_LEAGUE_MATCH, PackedStringArray()))
	_expect(child != null, "a child starts for the liveness check")
	if child == null:
		return
	var pid: int = child.pid
	if OS.get_name() == "Linux":
		_expect(WorkerProcess.pid_is_alive_by(pid, true) and WorkerProcess.pid_is_alive_by(pid, false), "both checks see a live child")
		child.kill()
		var limit: int = Time.get_ticks_msec() + 5000
		while WorkerProcess.pid_is_alive_by(pid, true) and Time.get_ticks_msec() < limit:
			OS.delay_msec(10)
		_expect(not WorkerProcess.pid_is_alive_by(pid, true), "the /proc check sees a killed child as ended")
	else:
		# /proc の無い環境（Windows など）では OS の経路だけを確かめます。
		_expect(WorkerProcess.pid_is_alive_by(pid, false), "the OS check sees a live child")
		child.kill()
		var limit_os: int = Time.get_ticks_msec() + 5000
		while WorkerProcess.pid_is_alive_by(pid, false) and Time.get_ticks_msec() < limit_os:
			OS.delay_msec(10)
		_expect(not WorkerProcess.pid_is_alive_by(pid, false), "the OS check sees a killed child as ended within 5 seconds")
	child.close()


# {
#   責務: [_check_crash_recovery: 子が一度だけ異常終了しても、その試合が再試行されて同じ結果になることを確かめます]
#   処理: [1: 基準の結果を作る; 2: 1回だけ異常終了させる印を置いて同じ仕事を計算する; 3: 結果が基準と一致し、印が消えたかを見る]
#   引数: []
#   戻り値: [void]
# }
func _check_crash_recovery() -> void:
	var jobs: Array = _jobs(2)
	var baseline: Dictionary = _collect(_new_pool(), jobs, 1, STEP_LIMIT)
	var flag: String = ProjectSettings.globalize_path("user://league_worker_crash_once.flag")
	var file: FileAccess = FileAccess.open(flag, FileAccess.WRITE)
	_expect(file != null, "crash flag can be written")
	if file != null:
		file.store_string("once")
		file.close()
	var pool: LeagueMatchPool = _new_pool()
	pool.child_extra_args = PackedStringArray(["--crash-once-file=" + flag])
	var got: Dictionary = _collect(pool, jobs, 1, STEP_LIMIT)
	_expect(got.size() == jobs.size(), "crash recovery returns every match")
	_expect(not FileAccess.file_exists(flag), "the crash happened once and the flag was consumed")
	for key: Variant in baseline.keys():
		var result: Dictionary = got.get(key, {}) as Dictionary
		_expect(str(result.get("finish_reason", "")) != "crashed" and _same(baseline[key] as Dictionary, result), "retried match equals baseline: %s" % str(key))


# {
#   責務: [_check_launch_failure_falls_back: 子を起動できない時に、1本の計算へ戻り、案内を出すことを確かめます]
#   処理: [1: 存在しないエンジンの場所を指定する; 2: 計算して結果を受け取る; 3: 基準と一致し、案内が出ているかを見る]
#   引数: []
#   戻り値: [void]
# }
func _check_launch_failure_falls_back() -> void:
	var jobs: Array = _jobs(2)
	var baseline: Dictionary = _collect(_new_pool(), jobs, 1, STEP_LIMIT)
	var pool: LeagueMatchPool = _new_pool()
	pool.engine_path = "/nonexistent/kadocalcio-engine"
	var got: Dictionary = _collect(pool, jobs, 2, STEP_LIMIT)
	_expect(got.size() == jobs.size(), "fallback returns every match")
	_expect(not pool.notice().is_empty(), "fallback leaves a notice")
	for key: Variant in baseline.keys():
		var same: bool = got.has(key) and _same(baseline[key] as Dictionary, got[key] as Dictionary)
		_expect(same, "fallback equals processes: %s" % str(key))


# {
#   責務: [_check_synced_launch_failure_keeps_every_job: 観戦の組の起動が全部失敗しても、組ごとの仕事の戻しで1件も欠けず、全件が結果になることを確かめます]
#   処理: [1: 全件計算の結果を基準にする; 2: 時計を最高速にし、起動できない（実行ファイルが空）設定で2組の観戦の計算を始める; 3: 代替で全件が完了し、基準と一致することを見る]
#   引数: []
#   戻り値: [void]
# }
func _check_synced_launch_failure_keeps_every_job() -> void:
	var jobs: Array = _jobs(4)
	var baseline: Dictionary = _collect(_new_pool(), jobs, 1, STEP_LIMIT)
	var clock: LeagueSyncClock = LeagueSyncClock.new()
	clock.finish_fast()
	var pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), clock)
	# 空の実行ファイルは起動の戻りが null になるため、組ごとの起動の失敗として扱われます（存在しない実行ファイルは pid が返り、子が直ぐ落ちるため対象外です）。
	pool.engine_path = ""
	pool.start_synced(jobs, 2, 1.0, STEP_LIMIT, 1.0)
	var got: Dictionary = _drain_all(pool)
	_expect(got.size() == jobs.size(), "synced fallback returns every match after every launch failed (got %d)" % got.size())
	for key: Variant in baseline.keys():
		_expect(got.has(key) and _same(baseline[key] as Dictionary, got.get(key, {}) as Dictionary), "synced fallback equals processes: %s" % str(key))


# {
#   責務: [_check_child_stderr_is_drained: 子が標準エラーへ大量に書いても落ちず、最後の数行だけが残ることを確かめます]
#   処理: [1: 標準エラーへ5000行書く子を起動する; 2: 準備の報告と標準エラーの末尾を待つ（上限付き）; 3: 末尾の行数と中身を見る; 4: 終わりの指示で子が終わり、出力の終わりが真になることを見る]
#   引数: []
#   戻り値: [void]
# }
func _check_child_stderr_is_drained() -> void:
	var args: PackedStringArray = WorkerLaunch.child_arguments(WorkerJobRegistry.KIND_LEAGUE_MATCH, PackedStringArray(["--stderr-noise=5000"]))
	var process: WorkerProcess = WorkerProcess.spawn(OS.get_executable_path(), args)
	_expect(process != null, "a child that writes to stderr starts")
	if process == null:
		return
	var ready: bool = false
	var limit: int = Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < limit and not process.is_output_ended():
		for message_value: Variant in process.poll():
			ready = ready or str((message_value as Dictionary)["type"]) == "ready"
		var tail: PackedStringArray = process.error_tail()
		if ready and tail.size() == WorkerProcess.TAIL_LINES and tail[tail.size() - 1].contains("4999"):
			break
		OS.delay_msec(5)
	_expect(ready, "the child reports ready after writing 5000 stderr lines")
	var tail: PackedStringArray = process.error_tail()
	_expect(tail.size() == WorkerProcess.TAIL_LINES, "only the last %d stderr lines are kept (got %d)" % [WorkerProcess.TAIL_LINES, tail.size()])
	_expect(tail.size() > 0 and tail[tail.size() - 1].contains("4999"), "the newest stderr line is kept")
	process.send("end", null)
	limit = Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < limit and not process.is_output_ended():
		process.poll()
		OS.delay_msec(5)
	_expect(process.is_output_ended(), "the child ends and both output readers finish")
	process.kill()
	process.close()


# {
#   責務: [_check_rejected_job_asks_again: 開始を拒否された仕事の後でも、子がもう一度仕事を求めることを確かめます（拒否だけで待ち続けないため）]
#   処理: [1: 最高速で開始し、最初の want を受け取る; 2: 開始できない仕事を渡す; 3: 拒否の結果と、次の want が出ることを見る]
#   引数: []
#   戻り値: [void]
# }
func _check_rejected_job_asks_again() -> void:
	var session: LeagueMatchChildSession = LeagueMatchChildSession.new()
	session.accept({"type": "start", "payload": {"step_limit": STEP_LIMIT, "multiplier": 1.0, "duty": 1.0, "fast": true}})
	session.work()
	session.take_outbox()
	var rejected: Dictionary = {"fixture_id": "R0", "label": "r", "fixture": {}, "home": {}, "away": {}}
	session.accept({"type": "jobs", "payload": [rejected]})
	session.work()
	var types: Array = []
	for item_value: Variant in session.take_outbox():
		types.append(str((item_value as Dictionary)["type"]))
	_expect(types == ["result", "want"], "a rejected job is reported and the child asks for work again (got %s)" % str(types))


# {
#   責務: [_check_one_job_starts_one_child: 仕事が1件しか無い時は、並列数が多くても子を1本しか起動しないことを確かめます（仕事を求める前の子を増やさないため）]
#   処理: [1: 並列数4・仕事1件の汎用の親を作る; 2: 完了まで動かす; 3: 起動回数が1で、結果が1件であることを見る]
#   引数: []
#   戻り値: [void]
# }
func _check_one_job_starts_one_child() -> void:
	var pool: WorkerJobPool = WorkerJobPool.new(WorkerJobRegistry.KIND_AI_EVALUATOR, 4, 1.0, Callable(AiEvaluatorJob, "run"))
	pool.begin(_ai_jobs(1, AI_GAME_SECONDS))
	_drive(pool)
	_expect(pool.spawn_count() == 1, "one job starts one child even with 4 workers (spawned %d)" % pool.spawn_count())
	_expect(pool.results().size() == 1 and not (pool.results()[0] as Dictionary).has("error"), "the single job finishes with a result")
	pool.dispose()


# {
#   責務: [_ai_jobs: AI評価の仕事を試験用に作ります（試合の長さは目標秒で決め、実時間の打ち切りは使いません）]
#   処理: [1: 公開チームの先頭2件を対象と相手にする; 2: 比較値と種を変えた仕事を並べる; 3: 稼働割合は1.0にする]
#   引数: [count: 仕事の数; game_seconds: 目標の試合時間（負なら全試合）]
#   戻り値: [Array: AiEvaluatorJob.run に渡す仕事の辞書の配列]
# }
func _ai_jobs(count: int, game_seconds: float) -> Array:
	var jobs: Array = []
	for index: int in range(count):
		jobs.append({"target": _teams[0].duplicate(true), "opponent": _teams[1].duplicate(true), "value": 2750 * index,
			"seed": 72401 + index, "target_is_home": index % 2 == 0, "wall_time_limit": 0.0,
			"target_game_time": game_seconds, "cpu_duty_cycle": 1.0})
	return jobs


# {
#   責務: [_drive: 汎用の親を完了（または待ち時間の上限）まで poll します]
#   処理: [1: poll が真を返すまで短く待って繰り返す; 2: 上限の時間を過ぎたら打ち切る]
#   引数: [pool: 汎用の親]
#   戻り値: [void]
# }
func _drive(pool: WorkerJobPool) -> void:
	var started: int = Time.get_ticks_msec()
	while not pool.poll() and Time.get_ticks_msec() - started < WAIT_MSEC:
		OS.delay_msec(5)


# {
#   責務: [_ai_pool_run: AI評価の仕事を汎用の親で最後まで動かし、結果と使った親を返します]
#   処理: [1: 親を作って設定を入れる; 2: 仕事を渡して完了まで動かす; 3: 結果と親を辞書にする（破棄は呼び出し側）]
#   引数: [jobs: 仕事; workers: 子の本数; duty: 稼働割合; extra: 子へ渡す追加の引数; engine: 子の実行ファイル（空なら今のエンジン）]
#   戻り値: [Dictionary: results（仕事の順の結果）・pool（使った親）]
# }
func _ai_pool_run(jobs: Array, workers: int, duty: float, extra: PackedStringArray, engine: String = "") -> Dictionary:
	var pool: WorkerJobPool = WorkerJobPool.new(WorkerJobRegistry.KIND_AI_EVALUATOR, workers, duty, Callable(AiEvaluatorJob, "run"))
	if not engine.is_empty():
		pool.engine_path = engine
	pool.child_extra_args = extra
	pool.begin(jobs)
	_drive(pool)
	return {"results": pool.results(), "pool": pool}


# {
#   責務: [_without_timing: 行から実時間の欄（elapsed_seconds）を外した複製を返します（実時間は一致しないため比べません）]
#   処理: [1: 複製を作る; 2: 計算の時間の欄を消す]
#   引数: [row: 行の辞書]
#   戻り値: [Dictionary: 時間の欄を除いた行]
# }
func _without_timing(row: Dictionary) -> Dictionary:
	var copy: Dictionary = row.duplicate(true)
	if copy.has("simulation"):
		(copy["simulation"] as Dictionary).erase("elapsed_seconds")
	return copy


# {
#   責務: [_same_rows: 2つの行の並びが、順番も全項目（実時間を除く）も一致するかを返します]
#   処理: [1: 件数を比べる; 2: 番号ごとに時間を除いて比べる]
#   引数: [got: 得られた行; expected: 基準の行]
#   戻り値: [bool: 一致すればtrue]
# }
func _same_rows(got: Array, expected: Array) -> bool:
	if got.size() != expected.size():
		return false
	for index: int in range(got.size()):
		if _without_timing(got[index] as Dictionary) != _without_timing(expected[index] as Dictionary):
			return false
	return true


# {
#   責務: [_pids_gone: 番号の子が全て終わっているかを返します]
#   処理: [1: 番号ごとに生存を確かめる; 2: 1つでも生きていれば偽]
#   引数: [pids: 子の番号の配列]
#   戻り値: [bool: 全て終わっていればtrue]
# }
func _pids_gone(pids: Array) -> bool:
	for pid_value: Variant in pids:
		if WorkerProcess.pid_is_alive(pid_value as int):
			return false
	return true


# {
#   責務: [_check_ai_pool: AI評価の仕事を汎用の親で動かし、本数・順番・落ちた子の隔離・再試行・代替・稼働割合・中止と終了後の後始末を確かめます]
#   処理: [1: 逐次の結果を基準にする; 2: 1・2・3本が基準と一致し、終わった後に子が残らないことを見る; 3: 同じ親で2回目の仕事を行えることを見る; 4: 常に落ちる仕事だけが error になり他は続くことを見る; 5: 一度だけ落ちた仕事の再試行が基準と一致することを見る; 6: 起動できない時は同じプロセス内で計算し説明を残すことを見る; 7: 稼働割合を下げても結果が同じことを見る; 8: 中止で子が残らないことを見る]
#   引数: []
#   戻り値: [void]
# }
func _check_ai_pool() -> void:
	var jobs: Array = _ai_jobs(4, AI_GAME_SECONDS)
	var baseline: Array = AiEvaluatorJobRunner.run_all(jobs, 1, 1.0)["rows"] as Array
	_expect(baseline.size() == jobs.size(), "AI sequential returns every job")
	for workers: int in [1, 2, 3]:
		var run: Dictionary = _ai_pool_run(jobs, workers, 1.0, PackedStringArray())
		var pool: WorkerJobPool = run["pool"] as WorkerJobPool
		_expect(_same_rows(run["results"] as Array, baseline), "AI %d processes equal sequential in every field and order" % workers)
		_expect(pool.running_count() == 0 and _pids_gone(pool.spawned_pids()), "AI %d processes leave no child after the jobs end" % workers)
		pool.dispose()
	var reused: WorkerJobPool = WorkerJobPool.new(WorkerJobRegistry.KIND_AI_EVALUATOR, 2, 1.0, Callable(AiEvaluatorJob, "run"))
	reused.begin(jobs)
	_drive(reused)
	reused.begin(jobs)
	_drive(reused)
	_expect(_same_rows(reused.results(), baseline), "the same pool runs begin twice with equal results")
	reused.dispose()
	var isolated: Dictionary = _ai_pool_run(jobs, 2, 1.0, PackedStringArray(["--crash-fixture=1"]))
	var isolated_rows: Array = isolated["results"] as Array
	_expect((isolated_rows[1] as Dictionary).has("error"), "a job whose child always crashes ends with an error row")
	for index: int in [0, 2, 3]:
		_expect(_without_timing(isolated_rows[index] as Dictionary) == _without_timing(baseline[index] as Dictionary), "other jobs survive a crashed child: %d" % index)
	(isolated["pool"] as WorkerJobPool).dispose()
	var flag: String = ProjectSettings.globalize_path("user://ai_worker_crash_once.flag")
	var file: FileAccess = FileAccess.open(flag, FileAccess.WRITE)
	_expect(file != null, "AI crash flag can be written")
	if file != null:
		file.store_string("once")
		file.close()
	var retried: Dictionary = _ai_pool_run(jobs, 2, 1.0, PackedStringArray(["--crash-once-file=" + flag]))
	_expect(_same_rows(retried["results"] as Array, baseline), "a job whose child crashed once is retried and equals the baseline")
	_expect(not FileAccess.file_exists(flag), "the AI crash happened once and the flag was consumed")
	(retried["pool"] as WorkerJobPool).dispose()
	var missing: Dictionary = _ai_pool_run(jobs, 2, 1.0, PackedStringArray(), "/nonexistent/kadocalcio-engine")
	var missing_pool: WorkerJobPool = missing["pool"] as WorkerJobPool
	_expect(_same_rows(missing["results"] as Array, baseline), "the fallback computes every job in this process and equals the baseline")
	_expect(not missing_pool.notice().is_empty() and _pids_gone(missing_pool.spawned_pids()), "the fallback leaves a notice and no started child survives")
	missing_pool.dispose()
	var throttled: Dictionary = _ai_pool_run(jobs, 2, 0.5, PackedStringArray())
	_expect(_same_rows(throttled["results"] as Array, baseline), "a lower CPU duty keeps every field equal (processes)")
	(throttled["pool"] as WorkerJobPool).dispose()
	var serial_throttled: Array = AiEvaluatorJobRunner.run_all(jobs, 1, 0.5)["rows"] as Array
	_expect(_same_rows(serial_throttled, baseline), "a lower CPU duty keeps every field equal (sequential)")
	_check_ai_cancel()


# {
#   責務: [_check_ai_cancel: 長い仕事の途中で中止しても、子が残らず、未完了の枠が残ることを確かめます]
#   処理: [1: 全試合の仕事を2本の親で始める; 2: 中止する; 3: 子が残らないこと・中止の印・未完了の枠を見る]
#   引数: []
#   戻り値: [void]
# }
func _check_ai_cancel() -> void:
	var pool: WorkerJobPool = WorkerJobPool.new(WorkerJobRegistry.KIND_AI_EVALUATOR, 2, 1.0, Callable(AiEvaluatorJob, "run"))
	pool.begin(_ai_jobs(4, AI_FULL_MATCH))
	_expect(pool.running_count() == 2, "two children run before cancel")
	var pids: Array = pool.spawned_pids()
	pool.cancel()
	_expect(pool.is_cancelled() and pool.running_count() == 0, "cancel leaves no child in the pool")
	_expect(_pids_gone(pids), "no child survives cancel")
	var unfinished: int = 0
	for row_value: Variant in pool.results():
		if str((row_value as Dictionary).get("error", "")) == WorkerJobPool.UNFINISHED_ERROR:
			unfinished += 1
	_expect(unfinished == 4, "jobs that were not finished stay unfinished after cancel")
	pool.dispose()

