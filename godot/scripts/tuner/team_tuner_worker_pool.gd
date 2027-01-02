# {
#   責務: [TeamTunerWorkerPool: 探索の評価の仕事を、計算用の子プロセス（WorkerJobPool）で同時に計算し、子を使えない時は裏のスレッドで計算します。主スレッドのpollで結果を受け取ります]
#   フィールド: [_concurrency: 同時に動かす本数の上限（子プロセスの本数・スレッドの数。1以上）; use_processes: 子プロセスで計算するか（偽なら最初から裏のスレッドだけで計算します。結果の比較の試験に使います）; engine_path: 子を起動する実行ファイル（既定は今の実行ファイル。試験で差し替えます）; _mutex: 中止の印を排他して読み書きする鍵; _stop: 裏のスレッドへ中止が要求されたか; _process: 子プロセスの仕事（WorkerJobPool。使っていなければnull。後始末の後も起動した番号を確かめるために残します）; _process_active: 今の仕事を子プロセスで計算しているか（偽なら裏のスレッドの経路）; _notice: 子を使えず裏のスレッドへ落ちた時の説明（無ければ空文字）; _jobs: 今回の仕事の配列（複製）; _results: 仕事の順に並べた結果（裏のスレッドの経路で使う。未完了はnull）; _pending: まだ起動していない仕事の番号（子から落ちた分を含む）; _running: 動いているスレッドと仕事の番号; _warmed: 裏のスレッドの前に主スレッドで先行計算を済ませたか]
#   処理: [1: begin で子プロセスへ仕事を渡し、子を起動できなければ裏のスレッドへ落とす; 2: poll で子の結果を受け取り、子が使えなくなったら完了分を残して残りを裏のスレッドへ移す; 3: 裏のスレッドは同時実行数まで起動し、終わったものを結果の枠へ入れる; 4: cancel と dispose で子とスレッドを全て待ち合わせて片付ける]
#   補足: [結果は仕事の順に並べ直すので、同時実行数が変わっても集計の順は変わりません。子と裏のスレッドは同じ計算を行うため、どちらの経路でも結果は同じです。主スレッドでは試合を計算しません。中止は子を即座に強制終了します（試合の途中では止まれないため）]
# }
class_name TeamTunerWorkerPool
extends RefCounted

const CONCURRENCY_DEFAULT: int = 1
const THREAD_START_ERROR: String = "スレッドを起動できません"
# 子プロセスを使えない時の裏のスレッドは、同時に1本だけ動かします（試合の関数の初回実行が同時に起きるのを防ぐため）。
const THREAD_LIMIT: int = 1
# 主スレッドで先に1試合を通す時の刻み上限（短く抑え、100ms以内を目安にします）。
const WARM_STEP_LIMIT: int = 200
const UNFINISHED_ERROR: String = "未完了"

var use_processes: bool = true
var engine_path: String = OS.get_executable_path()

var _concurrency: int = CONCURRENCY_DEFAULT
# 主スレッドで先行計算を済ませたかを表す（裏のスレッドを始める前に1回だけ行います）。
var _warmed: bool = false
var _mutex: Mutex = Mutex.new()
var _stop: bool = false
var _process: WorkerJobPool = null
var _process_active: bool = false
var _notice: String = ""
var _jobs: Array = []
var _results: Array = []
var _pending: Array = []
var _running: Array = []


# {
#   責務: [_init: 同時実行数を1以上に制限して、プールを作ります]
#   処理: [1: 指定値を1以上へ丸める]
#   引数: [concurrency: 同時実行数（1未満なら1）]
#   戻り値: [void]
# }
func _init(concurrency: int = CONCURRENCY_DEFAULT) -> void:
	_concurrency = maxi(1, concurrency)


# {
#   責務: [_notification: 破棄の直前に、子プロセスと動いているスレッドを全て片付けます]
#   処理: [1: 破棄の通知なら中止を要求する; 2: 子プロセスを強制終了して片付ける; 3: 動いている全スレッドの終わりを待つ]
#   引数: [what: 通知の種類]
#   戻り値: [void]
#   副作用: [子プロセスを終わらせ、スレッドの終わりを主スレッドで待ちます]
# }
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_mutex.lock()
		_stop = true
		_mutex.unlock()
		if _process != null:
			_process.cancel(0)
			_process.dispose()
		for entry_value: Variant in _running:
			var thread: Thread = (entry_value as Dictionary)["thread"] as Thread
			thread.wait_to_finish()
		_running = []


# {
#   責務: [prewarm: 子プロセスと裏のスレッドより前に主スレッドで、静的な契約と共有の対象の遅延読込みを済ませます]
#   処理: [1: 共有の遅延読込みを MatchSharedData.prepare へ任せる]
#   引数: []
#   戻り値: [void]
#   副作用: [静的な既定値を初期化します（主スレッドでだけ行います）]
# }
static func prewarm() -> void:
	MatchSharedData.prepare()


# {
#   責務: [begin: 仕事の一覧を受け取り、子プロセスへ渡します（子を起動できなければ裏のスレッドで計算します）]
#   処理: [1: 前の仕事を片付ける; 2: 仕事を複製して結果の枠を仕事の数だけ用意する; 3: 子プロセスが使えるなら WorkerJobPool へ渡す（起動できなければ裏のスレッドへ落とす）; 4: 子を使わない時は全仕事を裏のスレッドへ並べて起動する]
#   引数: [jobs: 評価の仕事の辞書の配列（呼び出し側の配列は書き換えません）]
#   戻り値: [void]
#   副作用: [子プロセスかスレッドを起動します。中止の要求を解除します]
# }
func begin(jobs: Array) -> void:
	dispose()
	_mutex.lock()
	_stop = false
	_mutex.unlock()
	_jobs = jobs.duplicate(true)
	_results = []
	_results.resize(_jobs.size())
	_pending = []
	_notice = ""
	if use_processes and not _jobs.is_empty():
		_start_process()
		return
	_queue_threads()
	_fill()


# {
#   責務: [poll: 終わった結果を受け取り、空きができた分だけ次の仕事を起動します（主スレッドから呼びます。待ちはしません）]
#   処理: [1: 子プロセスの経路なら子のpollを行い、子が使えなくなったら裏のスレッドへ移す; 2: 裏のスレッドの経路なら終わったスレッドを待ち合わせて結果の枠へ入れ、空きに次の仕事を起動する; 3: 全仕事が終わったかを返す]
#   引数: []
#   戻り値: [bool: 全仕事が終わったならtrue]
# }
func poll() -> bool:
	if _process_active:
		var done: bool = _process.poll()
		if not _process.notice().is_empty():
			_fall_back()
			return _poll_threads()
		return done
	return _poll_threads()


# {
#   責務: [results: 仕事の順に並んだ結果を返します（中止や失敗で得られなかった枠は error を持つ辞書になります）]
#   処理: [1: 子プロセスの経路ならその結果を返す; 2: 裏のスレッドの経路なら枠を順に見て、空なら未完了の辞書にする]
#   引数: []
#   戻り値: [Array: 仕事と同じ数の結果の辞書]
# }
func results() -> Array:
	if _process_active:
		return _process.results()
	var ordered: Array = []
	for value: Variant in _results:
		ordered.append(value if value is Dictionary else {"error": UNFINISHED_ERROR})
	return ordered


# {
#   責務: [cancel: 中止を要求し、子プロセスとスレッドを全て片付けて、未完了の仕事を捨てます]
#   処理: [1: 中止フラグを立てる; 2: 子プロセスを待たずに強制終了して片付ける; 3: 待ち行列を空にする; 4: 動いているスレッドを全て待ち合わせて結果を捨てる]
#   引数: []
#   戻り値: [void]
#   副作用: [子プロセスを強制終了します。スレッドの終わりを主スレッドで待ちます]
# }
func cancel() -> void:
	_mutex.lock()
	_stop = true
	_mutex.unlock()
	if _process != null:
		# 計算中の子は1件の試合が終わるまで自分では止まれないため、待たずに終わらせます。
		_process.cancel(0)
		_process.dispose()
	_process_active = false
	_pending = []
	for entry_value: Variant in _running:
		var thread: Thread = (entry_value as Dictionary)["thread"] as Thread
		thread.wait_to_finish()
	_running = []


# {
#   責務: [dispose: 子プロセスとスレッドが無くなるまで待ち合わせて、プールの仕事と結果を空にします]
#   処理: [1: 中止して片付ける; 2: 仕事・結果・待ち行列を空にする]
#   引数: []
#   戻り値: [void]
#   副作用: [子プロセスを強制終了し、スレッドの終わりを待ちます]
# }
func dispose() -> void:
	cancel()
	_jobs = []
	_results = []
	_pending = []


# {
#   責務: [running_count: 今動いている子プロセスかスレッドの数を返します]
#   処理: [1: 子プロセスの経路なら子の数を返す; 2: 裏のスレッドの経路ならスレッドの数を返す]
#   引数: []
#   戻り値: [int: 動いている数]
# }
func running_count() -> int:
	if _process_active:
		return _process.running_count()
	return _running.size()


# {
#   責務: [spawned_pids: 今回の仕事で起動した子プロセスの番号を返します（子が残らないことを確かめる試験に使います）]
#   処理: [1: 子プロセスを使っていなければ空の配列; 2: 起動できた番号を返す]
#   引数: []
#   戻り値: [Array: 子プロセスの番号]
# }
func spawned_pids() -> Array:
	if _process == null:
		return []
	return _process.spawned_pids()


# {
#   責務: [notice: 子プロセスを使えず裏のスレッドへ落ちた時の説明を返します（落ちていなければ空文字）]
#   処理: [1: 説明を返す]
#   引数: []
#   戻り値: [String: 説明]
# }
func notice() -> String:
	return _notice


# {
#   責務: [_start_process: 子プロセスの仕事を始めます（子を起動できなければ裏のスレッドへ落とします）]
#   処理: [1: WorkerJobPool を作って実行ファイルを渡す; 2: 仕事を渡して子を起動する; 3: 起動できなかった時は裏のスレッドへ落とす]
#   引数: []
#   戻り値: [void]
#   副作用: [子プロセスを起動します]
# }
func _start_process() -> void:
	_process = WorkerJobPool.new(WorkerJobRegistry.KIND_TEAM_TUNER, _concurrency)
	_process.engine_path = engine_path
	_process.begin(_jobs)
	_process_active = true
	if not _process.notice().is_empty():
		_fall_back()


# {
#   責務: [_fall_back: 子プロセスを使えなくなった時に、完了した結果を残して、残りを裏のスレッドで計算し直します（主スレッドでは計算しません）]
#   処理: [1: 子の結果のうち完了したもの（未完了とやり直し対象の異常終了以外）を結果の枠へ入れる; 2: 子プロセスを強制終了して片付ける; 3: 結果の無い枠を待ち行列へ並べて起動する]
#   引数: []
#   戻り値: [void]
#   副作用: [子プロセスを強制終了し、裏のスレッドを起動します]
# }
func _fall_back() -> void:
	var kept: Array = _process.results()
	_notice = _process.notice()
	_results = []
	for value: Variant in kept:
		_results.append(value if _is_finished(value) else null)
	_process.cancel(0)
	_process.dispose()
	_process_active = false
	_pending = []
	for index: int in _results.size():
		if _results[index] == null:
			_pending.append(index)
	_fill()


# {
#   責務: [_is_finished: 子の結果の枠が、計算を終えた結果かを返します（未完了と異常終了の印は計算を終えていません）]
#   処理: [1: 辞書でなければ偽; 2: error が未完了か異常終了の印なら偽; 3: それ以外は真]
#   引数: [value: 子の結果の枠]
#   戻り値: [bool: 計算を終えた結果ならtrue]
# }
static func _is_finished(value: Variant) -> bool:
	if not (value is Dictionary):
		return false
	var error: String = str((value as Dictionary).get("error", ""))
	return error != UNFINISHED_ERROR and error != WorkerJobPool.CRASHED_ERROR


# {
#   責務: [_queue_threads: 全ての仕事を裏のスレッドの待ち行列へ並べます]
#   処理: [1: 仕事の番号を順に待ち行列へ入れる]
#   引数: []
#   戻り値: [void]
# }
func _queue_threads() -> void:
	_pending = []
	for index: int in _jobs.size():
		_pending.append(index)


# {
#   責務: [_fill: 同時実行数まで、待ち行列の仕事を裏のスレッドで起動します]
#   処理: [1: 同時に1本まで（THREAD_LIMIT）、空きがあり仕事が残る間、起動の前に共有の遅延読込みを主スレッドで済ませる; 2: 共有データが用意できない時は起動せず error の結果にする; 3: 最初の1回は主スレッドで短い試合を1件通す; 4: 仕事ごとにスレッドを作って起動する; 5: 起動できなかった仕事は error の結果にする]
#   引数: []
#   戻り値: [void]
#   副作用: [共有の遅延読込みと先行計算を主スレッドで行います（スレッドの起動より前）]
# }
func _fill() -> void:
	while _running.size() < THREAD_LIMIT and not _pending.is_empty():
		var index: int = _pending.pop_front() as int
		# スレッドの中で初回の読込みを競合させないため、起動の前に主スレッドで用意します。
		if not MatchSharedData.prepare():
			_results[index] = {"error": THREAD_START_ERROR}
			continue
		# 関数の初回実行を同時に起こさないため、最初の1件だけ主スレッドで短く計算します（結果は捨てます）。
		if not _warmed:
			_warm_match(_jobs[index] as Dictionary)
			_warmed = true
		var thread: Thread = Thread.new()
		var status: Error = thread.start(_run_job.bind(index, _jobs[index] as Dictionary))
		if status != OK:
			_results[index] = {"error": THREAD_START_ERROR}
		else:
			_running.append({"thread": thread, "index": index})


# {
#   責務: [_warm_match: 裏のスレッドを始める前に、主スレッドで短い試合を1件計算して試合の関数の初回実行を済ませます]
#   処理: [1: 仕事を複製し刻み上限を WARM_STEP_LIMIT に抑える; 2: 試合を1件評価し、結果は使わず捨てる]
#   引数: [job: 先頭の仕事（入力は書き換えません）]
#   戻り値: [void: 結果は返さない]
#   副作用: [主スレッドで短い試合を1件計算します（共有の状態は残しません）]
# }
func _warm_match(job: Dictionary) -> void:
	var warm_job: Dictionary = job.duplicate(true)
	warm_job["step_limit"] = WARM_STEP_LIMIT
	TeamTunerMatchRunner.evaluate_job(warm_job)


# {
#   責務: [_poll_threads: 裏のスレッドの経路で、終わったスレッドの結果を受け取り、空きに次の仕事を起動します]
#   処理: [1: 動いていないスレッドを待ち合わせて結果の枠へ入れる; 2: 空きに次の仕事を起動する; 3: 全仕事が終わったかを返す]
#   引数: []
#   戻り値: [bool: 全仕事が終わったならtrue]
# }
func _poll_threads() -> bool:
	var still_running: Array = []
	for entry_value: Variant in _running:
		var entry: Dictionary = entry_value as Dictionary
		var thread: Thread = entry["thread"] as Thread
		if thread.is_alive():
			still_running.append(entry)
		else:
			_results[TeamEditorNumber.as_int(entry["index"])] = thread.wait_to_finish()
	_running = still_running
	_fill()
	return _running.is_empty() and _pending.is_empty()


# {
#   責務: [_run_job: 裏のスレッドで仕事1件を評価します]
#   処理: [1: 中止の確認を渡して1試合を評価する]
#   引数: [_index: 仕事の番号（結果の置き場所は主スレッドが決めます）; job: 評価の仕事]
#   戻り値: [Dictionary: 試合の結果（中止・失敗時は error を持つ）]
# }
func _run_job(_index: int, job: Dictionary) -> Dictionary:
	return TeamTunerMatchRunner.evaluate_job(job, Callable(self, "_is_stopped"))


# {
#   責務: [_is_stopped: 中止が要求されたかを返します（裏のスレッドから呼びます）]
#   処理: [1: 排他してフラグを読む]
#   引数: []
#   戻り値: [bool: 中止が要求されていればtrue]
# }
func _is_stopped() -> bool:
	_mutex.lock()
	var stopped: bool = _stop
	_mutex.unlock()
	return stopped
