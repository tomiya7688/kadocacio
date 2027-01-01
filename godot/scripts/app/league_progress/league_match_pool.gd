# {
#   責務: [LeagueMatchPool: 裏試合を計算用プロセスへ割り振り、結果を完了順に箱へ入れる親側の管理です。子が落ちた試合は1回だけやり直し、起動できない時は1本のスレッドへ落とします]
#   フィールド: [engine_path: 子を起動する実行ファイル（既定は今の実行ファイル。試験で差し替えます）; child_extra_args: 子へ渡す追加の引数（試験用の印など）; _control: 共有の待ち行列・中止・箱・時計; _children: 起動中の子の管理（プロセス・割り当て中の仕事・準備完了の時刻）; _fallback: 1本のスレッドの代替（使う時だけ作る）; _attempts: 試合ごとの試行回数; _launch_failures: 準備完了の前に終わった子の数（起動に失敗した子の数。代替へ落とす判断に使います）; _notice: 代替へ落ちた時の説明]
#   処理: [1: start_full / start_synced で仕事を分け、子を起動する; 2: pump で子の行を読み、結果・途中経過を箱へ送り、仕事を渡す; 3: 子が落ちたら割り当て中の仕事を戻すか失敗として返す; 4: cancel と join_all で子を必ず終わらせる]
#   補足: [子の行は別スレッドで読みますが、主スレッドは待ちません。計算は子プロセスが行うので、複数スレッドの計算はしません]
# }
class_name LeagueMatchPool
extends RefCounted

const MAX_ATTEMPTS: int = 2
const READY_TIMEOUT_MSEC: int = 60000
const JOIN_TIMEOUT_MSEC: int = 3000
const CRASHED_REASON: String = "計算用プロセスが異常終了しました"
const FALLBACK_NOTICE: String = "計算用プロセスを起動できないため、1本のスレッドで計算しました"

var engine_path: String = OS.get_executable_path()
var child_extra_args: PackedStringArray = PackedStringArray()

var _control: LeagueMatchControl
var _children: Array = []
var _fallback: LeagueMatchFallback = null
var _attempts: Dictionary = {}
var _launch_failures: int = 0
var _notice: String = ""
var _sync: bool = false
var _workers: int = 1
var _spawns: int = 0
var _spawn_limit: int = 1
var _config: Dictionary = {}
var _stats: Array = []
var _target_sent: Variant = null
var _test_play: Callable = Callable()


# {
#   責務: [_init: 共有の箱と時計を受け取り、待ち行列を作ります]
#   処理: [1: 共有の待ち行列（箱・時計を含む）を作る]
#   引数: [board: 箱（途中経過と結果）; clock: 同期の時計]
#   戻り値: [void（コンストラクタ）]
# }
func _init(board: LeagueLiveBoard, clock: LeagueSyncClock) -> void:
	_control = LeagueMatchControl.new(board, clock)


# {
#   責務: [start_full: 試合を共有の待ち行列に並べ、子プロセスを並列数ぶん起動して最後まで計算させます]
#   処理: [1: 計算の前に共有の遅延読込みを済ませる; 2: 仕事を並べる; 3: 試験用の計算関数があれば代替で計算する; 4: 子を並列数ぶん起動し、1つも起動できなければ代替へ落とす]
#   引数: [jobs: 仕事の配列; workers: 並列数; duty: 稼働割合; play: 試験用の計算関数（空なら子プロセス）; step_limit: 刻み上限; multiplier: AI判断の倍率]
#   戻り値: [int: 起動できた子（代替の時は1）]
# }
func start_full(jobs: Array, workers: int, duty: float, play: Callable, step_limit: int, multiplier: float) -> int:
	LeagueThreadWarmup.prepare()
	_sync = false
	_config = _make_config(step_limit, multiplier, duty, true)
	_control.set_jobs(jobs)
	if play.is_valid():
		_start_fallback(play)
		return 1
	_prepare_limits(jobs.size(), workers)
	var started: int = 0
	for index: int in range(mini(_workers, maxi(1, jobs.size()))):
		if _spawn_child([]):
			started += 1
	if started == 0:
		_start_fallback(Callable())
	return maxi(started, 1 if _fallback != null else 0)


# {
#   責務: [start_synced: 観戦中の同じ日の試合を、子プロセスへ分けて表の試合の演算秒に合わせて進めます]
#   処理: [1: 計算の前に共有の遅延読込みを済ませる; 2: 計算関数が渡されたら（試験用）代替の1本へ渡す; 3: 試合を並列数の組に分ける; 4: 子を組ごとに起動し、組を最初の仕事として渡す; 5: 1つも起動できなければ代替へ落とす]
#   引数: [jobs: 仕事の配列; workers: 並列数; duty: 稼働割合; step_limit: 刻み上限; multiplier: AI判断の倍率; play: 計算関数（空なら子プロセスで計算する）]
#   戻り値: [int: 起動できた子（代替の時は1）]
# }
func start_synced(jobs: Array, workers: int, duty: float, step_limit: int, multiplier: float, play: Callable = Callable()) -> int:
	LeagueThreadWarmup.prepare()
	_sync = true
	_config = _make_config(step_limit, multiplier, duty, false)
	_control.set_jobs([])
	if play.is_valid():
		_control.set_jobs(jobs)
		_test_play = play
		_start_fallback(Callable(self, "_gated_play"))
		return 1
	_prepare_limits(jobs.size(), workers)
	var count: int = maxi(1, mini(_workers, jobs.size()))
	var buckets: Array = []
	for index: int in range(count):
		buckets.append([])
	for index: int in range(jobs.size()):
		(buckets[index % count] as Array).append(jobs[index])
	var started: int = 0
	var failed_jobs: Array = []
	for bucket_value: Variant in buckets:
		if _spawn_child(bucket_value as Array):
			started += 1
		else:
			failed_jobs.append_array(bucket_value as Array)
	# 起動に失敗した組の仕事は1回だけまとめて戻します（組ごとに戻すと後の失敗が前の仕事を消すため）。
	if not failed_jobs.is_empty():
		_control.set_jobs(failed_jobs)
	if started == 0:
		_start_fallback(Callable())
	return maxi(started, 1 if _fallback != null else 0)


# {
#   責務: [pump: 子の行を読んで箱へ送り、仕事を渡し、終わった子の後始末と再起動をします（主スレッドから毎フレーム呼びます。待ちません）]
#   処理: [1: 同期の目標秒が変わっていれば子へ送る; 2: 子ごとに出力の終わりを見て、行を処理する; 3: 終わった子は異常終了なら仕事を戻して片付ける; 4: 仕事が残っていて子が足りなければ起動し直す（起動できなければ代替へ）; 5: 中止から時間が経った子は強制終了する]
#   引数: []
#   戻り値: [void]
# }
func pump() -> void:
	_send_targets()
	for child_value: Variant in _children.duplicate():
		var child: Dictionary = child_value as Dictionary
		var process: WorkerProcess = child["process"] as WorkerProcess
		var ended: bool = process.is_output_ended()
		for message_value: Variant in process.poll():
			_handle(child, message_value as Dictionary)
		if ended:
			_finish_child(child)
		elif _is_overdue(child):
			process.kill()
	_restart_if_needed()


# {
#   責務: [drain: 箱に溜まった結果と途中経過の完了分を取り出します（主スレッドから呼びます）]
#   処理: [1: 子からの届いた分を先に処理する（pump）; 2: 箱の結果を取り出す]
#   引数: []
#   戻り値: [Array: 結果の辞書（fixture_id・label・result）の配列]
# }
func drain() -> Array:
	pump()
	return _control.board.drain_results()


# {
#   責務: [is_running: 計算が続いているかを返します（子が残っている・代替が動いている・仕事が残っている時は true）]
#   処理: [1: 代替のスレッドが動くか見る; 2: 子が残っているか見る; 3: 中止でなく仕事が残っているか見る]
#   引数: []
#   戻り値: [bool: 続いていればtrue]
# }
func is_running() -> bool:
	if _fallback != null and _fallback.is_running():
		return true
	if not _children.is_empty():
		return true
	return _control.pending_count() > 0 and not _control.is_cancelled()


# {
#   責務: [cancel: 中止を全ての子と代替へ伝えます（子は結果を返して自分で終わります）]
#   処理: [1: 共有の中止の印を立てる; 2: 子へ cancel と end を送る; 3: 中止の時刻を記録する]
#   引数: []
#   戻り値: [void]
# }
func cancel() -> void:
	_control.cancel()
	for child_value: Variant in _children:
		var process: WorkerProcess = (child_value as Dictionary)["process"] as WorkerProcess
		process.send("cancel", null)
		process.send("end", null)
	for child_value: Variant in _children:
		(child_value as Dictionary)["cancel_msec"] = Time.get_ticks_msec()


# {
#   責務: [join_all: 残っている子を強制終了して片付け、代替のスレッドも待ち合わせます（終わった後に呼びます）]
#   処理: [1: 残った子をすべて先に強制終了する（他の子が同じパイプを持っていても読取りが止まらないように）; 2: その後で全員のパイプを閉じる; 3: 代替のスレッドを待つ]
#   引数: []
#   戻り値: [void]
# }
func join_all() -> void:
	for child_value: Variant in _children:
		var killed: WorkerProcess = (child_value as Dictionary)["process"] as WorkerProcess
		killed.kill()
	for child_value: Variant in _children:
		var closed: WorkerProcess = (child_value as Dictionary)["process"] as WorkerProcess
		closed.close()
	_children.clear()
	if _fallback != null:
		_fallback.join()
		_fallback = null


# {
#   責務: [board: 途中経過と結果の箱を返します（他会場速報の表示が読みます）]
#   処理: [1: 箱を返す]
#   引数: []
#   戻り値: [LeagueLiveBoard: 箱]
# }
func board() -> LeagueLiveBoard:
	return _control.board


# {
#   責務: [notice: 代替へ落ちた時の説明を返します（無ければ空文字）]
#   処理: [1: 説明を返す]
#   引数: []
#   戻り値: [String: 説明]
# }
func notice() -> String:
	return _notice


# {
#   責務: [spawn_stats: 起動した子ごとの準備完了までの時間と常駐メモリ（実測用）を返します]
#   処理: [1: 複製を返す]
#   引数: []
#   戻り値: [Array: {"ready_msec", "rss_kb"} の辞書の配列]
# }
func spawn_stats() -> Array:
	return _stats.duplicate()


# {
#   責務: [spawn_count: これまでに子プロセスを起動しようとした回数を返します（本数の上限の検査に使います）]
#   処理: [1: 起動回数を返す]
#   引数: []
#   戻り値: [int: 起動を試みた回数]
# }
func spawn_count() -> int:
	return _spawns


# {
#   責務: [spawn_limit: 子プロセスの起動回数の上限を返します（仕事の数と試行回数と並列数から決まります）]
#   処理: [1: 上限を返す]
#   引数: []
#   戻り値: [int: 起動回数の上限]
# }
func spawn_limit() -> int:
	return _spawn_limit


# {
#   責務: [_make_config: 子へ送る開始の設定を作ります]
#   処理: [1: 刻み上限（1以上）・倍率・稼働割合・最高速の印を辞書にする]
#   引数: [step_limit: 刻み上限; multiplier: 倍率; duty: 稼働割合; fast: 最高速か]
#   戻り値: [Dictionary: 設定]
# }
func _make_config(step_limit: int, multiplier: float, duty: float, fast: bool) -> Dictionary:
	return {"step_limit": maxi(1, step_limit), "multiplier": multiplier, "duty": duty, "fast": fast}


# {
#   責務: [_prepare_limits: 並列数の上限と、子の起動回数の上限を決めます（無限に起こし続けないため）]
#   処理: [1: 並列数は1以上・仕事数以下にする; 2: 起動回数は仕事数の試行回数ぶん＋並列数＋2にする; 3: 準備前に落ちた子の数を0に戻す]
#   引数: [job_count: 仕事数; workers: 希望の並列数]
#   戻り値: [void]
# }
func _prepare_limits(job_count: int, workers: int) -> void:
	_workers = maxi(1, mini(workers, maxi(1, job_count)))
	_spawn_limit = job_count * MAX_ATTEMPTS + _workers + 2
	_spawns = 0
	_launch_failures = 0


# {
#   責務: [_spawn_child: 子プロセスを1つ起動し、開始の設定と最初の仕事を送ります]
#   処理: [1: 起動回数の上限を確かめる; 2: 引数を作って子を起動する; 3: 開始の設定を送る; 4: 同期中で目標を送った後なら、その目標も新しい子へ送る（前と同じ目標は送り直さないため届かないことがあるため）; 5: 最初の仕事（同期の組）があれば送り、割り当て中として記録する]
#   引数: [initial: 最初の仕事の配列（同期の組。全件計算なら空）]
#   戻り値: [bool: 起動できた時はtrue]
# }
func _spawn_child(initial: Array) -> bool:
	if _spawns >= _spawn_limit:
		return false
	_spawns += 1
	var args: PackedStringArray = WorkerLaunch.child_arguments(WorkerJobRegistry.KIND_LEAGUE_MATCH, child_extra_args)
	var process: WorkerProcess = WorkerProcess.spawn(engine_path, args)
	if process == null:
		return false
	var child: Dictionary = {"process": process, "jobs": {}, "ready": false, "started_msec": Time.get_ticks_msec(), "ending": false, "cancel_msec": -1}
	_children.append(child)
	process.send("start", _config)
	# 同期の目標は変わった時だけ送るため、後から起こした子へは送り直します。
	if _sync and _target_sent != null:
		process.send("target", _target_sent)
	if not initial.is_empty():
		_assign(child, initial)
	return true


# {
#   責務: [_assign: 仕事を子へ送り、割り当て中として記録します]
#   処理: [1: 仕事ごとに割り当て中の一覧へ入れる; 2: 子へ jobs として送る]
#   引数: [child: 子の管理; jobs: 仕事の配列]
#   戻り値: [void]
# }
func _assign(child: Dictionary, jobs: Array) -> void:
	var assigned: Dictionary = child["jobs"] as Dictionary
	for job_value: Variant in jobs:
		var job: Dictionary = job_value as Dictionary
		assigned[str(job["fixture_id"])] = job
	(child["process"] as WorkerProcess).send("jobs", jobs)


# {
#   責務: [_handle: 子からの1件を処理します]
#   処理: [1: ready なら準備完了を記録する; 2: status なら途中経過を箱へ; 3: result なら割り当てを外して結果を箱へ; 4: want なら次の仕事を渡すか end を送る]
#   引数: [child: 子の管理; message: {"type", "payload"}]
#   戻り値: [void]
# }
func _handle(child: Dictionary, message: Dictionary) -> void:
	var payload: Variant = message["payload"]
	match str(message["type"]):
		"ready":
			child["ready"] = true
			var values: Dictionary = payload as Dictionary
			_stats.append({"pid": values["pid"] as int, "ready_msec": Time.get_ticks_msec() - (child["started_msec"] as int), "rss_kb": values["rss_kb"] as int})
		"status":
			_control.board.publish(payload as Dictionary)
		"result":
			var result_entry: Dictionary = payload as Dictionary
			(child["jobs"] as Dictionary).erase(str(result_entry["fixture_id"]))
			_control.board.push_result(result_entry)
		"want":
			_give_next(child)


# {
#   責務: [_give_next: 子が仕事を求めた時に、待ち行列から1件渡します。無ければ end を送ります]
#   処理: [1: 中止なら end を送る; 2: 待ち行列から1件取る; 3: 無ければ end と終了の印; 4: あれば割り当てる]
#   引数: [child: 子の管理]
#   戻り値: [void]
# }
func _give_next(child: Dictionary) -> void:
	var process: WorkerProcess = child["process"] as WorkerProcess
	if _control.is_cancelled():
		process.send("end", null)
		return
	var job: Dictionary = _control.take_job()
	if job.is_empty():
		child["ending"] = true
		process.send("end", null)
		return
	_assign(child, [job])


# {
#   責務: [_finish_child: 出力が終わった子を片付けます。準備完了の前に終わった子は起動の失敗として数え、仕事は試行回数を増やさずに戻します。準備後に割り当て中の仕事が残っていた（異常終了）なら、1回だけやり直し、超えたら失敗として返します]
#   処理: [1: 中止でなく準備前に終わった子は起動の失敗を1増やす; 2: 割り当て中の仕事を順に見る; 3: 中止なら何もしない; 4: 起動の失敗なら試行回数を数えずに待ち行列へ戻す; 5: やり直せるものは待ち行列へ戻す; 6: 超えたものは失敗の結果を箱へ入れる; 7: 子の一覧から外してパイプを閉じる]
#   引数: [child: 子の管理]
#   戻り値: [void]
# }
func _finish_child(child: Dictionary) -> void:
	var process: WorkerProcess = child["process"] as WorkerProcess
	# 準備前に終わった子は仕事のせいではないため、試行回数を増やさずに戻します。
	var launch_failed: bool = not (child["ready"] as bool) and not _control.is_cancelled()
	if launch_failed:
		_launch_failures += 1
	for job_value: Variant in (child["jobs"] as Dictionary).values():
		var job: Dictionary = job_value as Dictionary
		if _control.is_cancelled():
			break
		if launch_failed:
			_control.requeue(job)
			continue
		var id: String = str(job["fixture_id"])
		_attempts[id] = (_attempts.get(id, 0) as int) + 1
		if (_attempts[id] as int) < MAX_ATTEMPTS:
			_control.requeue(job)
		else:
			_control.board.push_result({"fixture_id": job["fixture_id"], "label": job["label"],
				"result": {"fixture_id": job["fixture_id"], "fulltime": false, "finish_reason": "crashed", "failure": CRASHED_REASON}})
	(child["jobs"] as Dictionary).clear()
	process.close()
	_children.erase(child)


# {
#   責務: [_is_overdue: 準備が遅すぎる子、または中止から時間が経っても終わらない子かを判定します]
#   処理: [1: 中止後は中止からの時間を見る; 2: 準備前は起動からの時間を見る]
#   引数: [child: 子の管理]
#   戻り値: [bool: 強制終了すべきならtrue]
# }
func _is_overdue(child: Dictionary) -> bool:
	var now: int = Time.get_ticks_msec()
	var cancelled_at: int = child["cancel_msec"] as int
	if cancelled_at >= 0:
		return now - cancelled_at > JOIN_TIMEOUT_MSEC
	return not (child["ready"] as bool) and now - (child["started_msec"] as int) > READY_TIMEOUT_MSEC


# {
#   責務: [_restart_if_needed: 仕事が残っているのに子が足りない時に、子を起こし直します。準備完了した子が1つも無いまま起動の失敗が上限に達したら、代替へ落とします。起こせなければ代替へ落とします]
#   処理: [1: 中止・代替の時は何もしない; 2: 仕事が無ければ何もしない; 3: 起動の失敗が上限に達し準備完了の子が無ければ、子が残っていなければ代替へ落とし、残っていれば待つ; 4: 子が並列数に足りていれば何もしない; 5: 同期なら残りを組として渡し、全件なら空の子を起こす; 6: 起こせなければ代替へ]
#   引数: []
#   戻り値: [void]
# }
func _restart_if_needed() -> void:
	if _control.is_cancelled() or _fallback != null:
		return
	if _control.pending_count() == 0:
		return
	# 準備完了の子が1つも無いまま起動が失敗し続けた時は、子を起こし直さずに代替へ落とします（残っている子が準備を終えるまでは待ちます）。
	if _launch_failures >= MAX_ATTEMPTS and _stats.is_empty():
		if _children.is_empty():
			_start_fallback(Callable())
		return
	if _children.size() >= _workers:
		return
	var initial: Array = _control.take_all() if _sync else []
	if _spawn_child(initial):
		return
	if not initial.is_empty():
		_control.set_jobs(initial)
	if _children.is_empty():
		_start_fallback(Callable())


# {
#   責務: [_send_targets: 同期の目標秒と最高速の印が変わった時だけ、同期中の子へ送ります]
#   処理: [1: 今の目標を辞書にする（最高速なら目標は 0）; 2: 前に送ったものと違う子へ送る]
#   引数: []
#   戻り値: [void]
# }
func _send_targets() -> void:
	if not _sync:
		return
	var fast: bool = _control.clock.is_fast()
	var payload: Dictionary = {"target": 0.0 if fast else _control.clock.target(), "fast": fast}
	if _target_sent != null and _target_sent == payload:
		return
	_target_sent = payload
	for child_value: Variant in _children:
		var process: WorkerProcess = (child_value as Dictionary)["process"] as WorkerProcess
		process.send("target", payload)


# {
#   責務: [_gated_play: 試験用の計算関数を、表の試合が終わって最高速になるまで動かしません（子プロセスの計算が表の試合の進みに従うことの試験用の置き換えです）]
#   処理: [1: 時計が最高速になるまで待つ; 2: 中止されたら未完了の結果を返す; 3: 許されたら試験用の計算関数へ渡す]
#   引数: [fixture: 試合辞書; home: ホームの選択データ; away: アウェイの選択データ; should_stop: 中止の確認]
#   戻り値: [Dictionary: 試験用の計算関数の結果、または中止時の未完了の結果]
# }
func _gated_play(fixture: Dictionary, home: Dictionary, away: Dictionary, should_stop: Callable) -> Dictionary:
	while not _control.clock.is_fast():
		if should_stop.call():
			return {"fixture_id": fixture.get("id", ""), "fulltime": false}
		OS.delay_msec(2)
	return _test_play.call(fixture, home, away, should_stop) as Dictionary


# {
#   責務: [_start_fallback: 残りの仕事を1本のスレッドの代替で計算させます（子を起こせない時の最後の手段）]
#   処理: [1: 待ち行列の残りを取り出す; 2: 代替を作って始める; 3: 代替へ落ちた旨を記録する]
#   引数: [play: 試験用の計算関数（空なら実際の計算）]
#   戻り値: [void]
# }
func _start_fallback(play: Callable) -> void:
	var jobs: Array = _control.take_all()
	_fallback = LeagueMatchFallback.new(_control)
	_fallback.start(jobs, play, _config.get("step_limit", LeagueMatchSimulator.DEFAULT_STEP_LIMIT) as int, _config.get("multiplier", 1.0) as float, _config.get("duty", 1.0) as float)
	_notice = FALLBACK_NOTICE
