# {
#   責務: [WorkerJobPool: 仕事の配列を計算用の子プロセスへ1件ずつ配り、入力と同じ順番の結果を返す汎用の親です。子が落ちた仕事は1回だけやり直し、2回目は error の結果にして他の仕事は続けます。子を起動できない時は同じプロセス内の計算へ落とします]
#   フィールド: [engine_path: 子を起動する実行ファイル（既定は今の実行ファイル。試験で差し替えます）; child_extra_args: 子へ渡す追加の引数（試験用の印など）; _kind: 仕事の種類（WorkerJobRegistry の値）; _workers: 子の本数の上限（1以上）; _duty: 1本の稼働割合（仕事の辞書の cpu_duty_cycle へ入れて渡す）; _local: 同じプロセス内で1件計算する関数（子を起動できない時の代替）; _jobs: 仕事の封筒の配列（番号順）; _results: 番号順の結果（未完了は null）; _queue: まだ割り当てていない番号の待ち行列（やり直しの番号も含む）; _attempts: 番号ごとの試行回数; _children: 起動中の子の管理（プロセス・割り当て中の仕事・準備完了の印・end 送信済みの印 ending）; _pids: 今回起動した子の番号; _spawns: 起動を試みた回数; _spawn_limit: 起動回数の上限; _local_mode: 同じプロセス内の計算へ落ちたか; _cancelled: 中止されたか; _notice: 代替へ落ちた時の説明]
#   処理: [1: begin で仕事を封筒に入れ、本数まで子を起動する; 2: poll で子の行を読み、結果を番号順に入れ、求められた仕事を渡す; 3: 子が落ちたら割り当て中の仕事を1回だけやり直す; 4: 子を起動できなければ残りを同じプロセス内で1件ずつ計算する; 5: cancel と dispose で子を必ず終わらせる]
#   補足: [主スレッドだけが触ります。子の行の読取りは WorkerProcess の別スレッドで行い、主スレッドは待ちません。子は仕事を1件ずつ求める（want）ので、仕事の時間が違っても負荷が均されます。begin は前の仕事を片付けてから始めるため、同じ箱を繰り返し使えます。終わった時と中止した時は、全ての子が残らないようにします]
# }
class_name WorkerJobPool
extends RefCounted

const MAX_ATTEMPTS: int = 2
const READY_TIMEOUT_MSEC: int = 60000
const JOIN_TIMEOUT_MSEC: int = 3000
const WAIT_STEP_MSEC: int = 5
const CRASHED_ERROR: String = "計算用プロセスが異常終了しました"
const UNFINISHED_ERROR: String = "未完了"
const LOCAL_MISSING_ERROR: String = "代替の計算関数がありません"
const FALLBACK_NOTICE: String = "計算用プロセスを起動できないため、同じプロセス内で1件ずつ計算しました"

var engine_path: String = OS.get_executable_path()
var child_extra_args: PackedStringArray = PackedStringArray()

var _kind: String = ""
var _workers: int = 1
var _duty: float = 1.0
var _local: Callable = Callable()
var _jobs: Array = []
var _results: Array = []
var _queue: Array = []
var _attempts: Array = []
var _children: Array = []
var _pids: Array = []
var _spawns: int = 0
var _spawn_limit: int = 0
var _local_mode: bool = false
var _cancelled: bool = false
var _notice: String = ""


# {
#   責務: [_init: 仕事の種類・本数・稼働割合・代替の計算関数を受け取り、空のプールを作ります]
#   処理: [1: 本数を1以上へ丸める; 2: 稼働割合を 0.05〜1 へ収める; 3: 種類と代替の計算関数を覚える]
#   引数: [kind: 仕事の種類（WorkerJobRegistry の値）; workers: 子の本数の上限; duty: 1本の稼働割合; local: 同じプロセス内で1件計算する関数（仕事の辞書を受け、結果の辞書を返す）]
#   戻り値: [void（コンストラクタ）]
# }
func _init(kind: String, workers: int = 1, duty: float = 1.0, local: Callable = Callable()) -> void:
	_kind = kind
	_workers = maxi(1, workers)
	_duty = clampf(duty, LeagueWorkerBudget.DUTY_MIN, 1.0)
	_local = local


# {
#   責務: [_notification: 破棄の直前に、動いている子を全て終わらせます（破棄の途中では他のメソッドを呼べないため、ここで直接片付けます）]
#   処理: [1: 破棄の通知なら残っている子を強制終了する; 2: パイプを閉じて一覧を空にする]
#   引数: [what: 通知の種類]
#   戻り値: [void]
# }
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for child_value: Variant in _children:
			((child_value as Dictionary)["process"] as WorkerProcess).kill()
		for child_value: Variant in _children:
			((child_value as Dictionary)["process"] as WorkerProcess).close()
		_children = []


# {
#   責務: [begin: 仕事の配列を受け取り、本数まで子を起動して計算を始めます（前の仕事は片付けてから始めます）]
#   処理: [1: dispose で前の仕事を片付ける; 2: 各仕事を番号つきの封筒にして稼働割合を入れる; 3: 結果の枠と待ち行列を仕事の数だけ用意する; 4: 本数まで子を起動する; 5: 1本も起動できず仕事が残れば同じプロセス内の計算へ落とす]
#   引数: [jobs: 仕事の辞書の配列（各辞書は計算関数へそのまま渡されます）]
#   戻り値: [void]
#   副作用: [子プロセスを起動することがあります。前の仕事の子は全て終わらせます]
# }
func begin(jobs: Array) -> void:
	dispose()
	_cancelled = false
	_local_mode = false
	_notice = ""
	_pids = []
	_spawns = 0
	_spawn_limit = jobs.size() * MAX_ATTEMPTS + _workers + 2
	_jobs = []
	_results = []
	_attempts = []
	_queue = []
	for index: int in jobs.size():
		var job: Dictionary = (jobs[index] as Dictionary).duplicate(true)
		job["cpu_duty_cycle"] = _duty
		_jobs.append({"fixture_id": str(index), "index": index, "job": job})
		_results.append(null)
		_attempts.append(0)
		_queue.append(index)
	var started: int = 0
	for slot: int in mini(_workers, jobs.size()):
		if _spawn_child():
			started += 1
	if started == 0 and not _queue.is_empty():
		_start_local()


# {
#   責務: [poll: 子の行を読んで結果を番号順に入れ、求められた仕事を渡し、終わった子の後始末と再起動をします（主スレッドから呼びます。待ちません）]
#   処理: [1: 同じプロセス内の計算へ落ちていれば1件進める; 2: 子ごとに出力の終わりを見て行を処理する; 3: 終わった子は割り当て中の仕事をやり直すか失敗にして片付ける; 4: 仕事が残っていて子が足りなければ起こし直す（起こせなければ代替へ）; 5: 準備が遅すぎる子は強制終了する]
#   引数: []
#   戻り値: [bool: 全仕事が終わった（または中止された）ならtrue]
# }
func poll() -> bool:
	if _local_mode:
		_run_local_one()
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
	return _is_done()


# {
#   責務: [results: 仕事と同じ順番の結果の配列を返します（未完了の枠は error を持つ辞書になります）]
#   処理: [1: 枠を順に見て、結果が無ければ未完了の辞書にする]
#   引数: []
#   戻り値: [Array: 仕事と同じ数の結果の辞書]
# }
func results() -> Array:
	var ordered: Array = []
	for value: Variant in _results:
		ordered.append(value if value is Dictionary else {"error": UNFINISHED_ERROR})
	return ordered


# {
#   責務: [cancel: 中止を全ての子へ伝え、子が終わるのを少し待ってから残りを強制終了し、未完了の仕事を捨てます]
#   処理: [1: 中止の印を立てる; 2: 子へ cancel と end を送る; 3: 終わった子から片付けつつ、待ち時間の上限まで待つ; 4: まだ残る子を強制終了して片付ける; 5: 待ち行列を空にする]
#   引数: [join_msec: 子が自分で終わるのを待つ上限（ミリ秒）。0なら待たずに全て強制終了します（既定は JOIN_TIMEOUT_MSEC）]
#   戻り値: [void]
#   補足: [画面の中止のように素早さが要る時は 0 を渡します。計算中の子は1件の計算が終わるまで自分では止まれないためです]
# }
func cancel(join_msec: int = JOIN_TIMEOUT_MSEC) -> void:
	_cancelled = true
	for child_value: Variant in _children:
		var process: WorkerProcess = (child_value as Dictionary)["process"] as WorkerProcess
		process.send("cancel", null)
		process.send("end", null)
	var started: int = Time.get_ticks_msec()
	while not _children.is_empty() and Time.get_ticks_msec() - started < join_msec:
		_reap_ended()
		if not _children.is_empty():
			OS.delay_msec(WAIT_STEP_MSEC)
	_terminate_all()
	_queue = []


# {
#   責務: [dispose: 動いている子が無くなるまで待ち合わせて、プールの仕事と結果を空にします]
#   処理: [1: 子が残っているか仕事が残っていれば中止する; 2: 仕事・結果・試行回数を空にする]
#   引数: []
#   戻り値: [void]
# }
func dispose() -> void:
	if not _children.is_empty() or not _queue.is_empty():
		cancel()
	_jobs = []
	_results = []
	_attempts = []
	_queue = []
	_local_mode = false


# {
#   責務: [running_count: 今動いている子の数を返します]
#   処理: [1: 起動中の子の一覧の数を返す]
#   引数: []
#   戻り値: [int: 子の数]
# }
func running_count() -> int:
	return _children.size()


# {
#   責務: [spawned_pids: 今回の仕事で起動した子の番号を返します（試験で子が残らないことを確かめるために使います）]
#   処理: [1: 番号の配列の複製を返す]
#   引数: []
#   戻り値: [Array: 子の番号（起動できた順）]
# }
func spawned_pids() -> Array:
	return _pids.duplicate()


# {
#   責務: [spawn_count: 子を起動しようとした回数を返します（起動回数の上限の検査に使います）]
#   処理: [1: 起動回数を返す]
#   引数: []
#   戻り値: [int: 起動を試みた回数]
# }
func spawn_count() -> int:
	return _spawns


# {
#   責務: [notice: 同じプロセス内の計算へ落ちた時の説明を返します（落ちていなければ空文字）]
#   処理: [1: 説明を返す]
#   引数: []
#   戻り値: [String: 説明]
# }
func notice() -> String:
	return _notice


# {
#   責務: [_spawn_child: 子プロセスを1本起動し、割り当て中の一覧に加えます（仕事は子が求めた時に渡します）]
#   処理: [1: 起動回数の上限を確かめる; 2: 引数を作って子を起動する; 3: 番号と管理の辞書（end を送っていない印を含む）を記録する]
#   引数: []
#   戻り値: [bool: 起動できた時はtrue]
# }
func _spawn_child() -> bool:
	if _spawns >= _spawn_limit:
		return false
	_spawns += 1
	var args: PackedStringArray = WorkerLaunch.child_arguments(_kind, child_extra_args)
	var process: WorkerProcess = WorkerProcess.spawn(engine_path, args)
	if process == null:
		return false
	_pids.append(process.pid)
	_children.append({"process": process, "assigned": {}, "ready": false, "started_msec": Time.get_ticks_msec(), "ending": false})
	return true


# {
#   責務: [_handle: 子からの1件を処理します]
#   処理: [1: ready なら準備完了の印を立てる; 2: result なら割り当て中の仕事だけを番号の場所へ入れて割り当てを外す; 3: want なら次の仕事を渡すか end を送る]
#   引数: [child: 子の管理; message: {"type", "payload"}]
#   戻り値: [void]
# }
func _handle(child: Dictionary, message: Dictionary) -> void:
	var payload: Variant = message["payload"]
	match str(message["type"]):
		"ready":
			child["ready"] = true
		"result":
			var entry: Dictionary = payload as Dictionary
			var assigned: Dictionary = child["assigned"] as Dictionary
			var id: String = str(entry["fixture_id"])
			if assigned.has(id):
				assigned.erase(id)
				_results[entry["index"] as int] = entry["result"]
		"want":
			_give_next(child)


# {
#   責務: [_give_next: 子が仕事を求めた時に、待ち行列から1件渡します。無ければ（または中止なら）end を送ります]
#   処理: [1: 中止か待ち行列が空なら end を送り、end を送った印を立てる; 2: 待ち行列の先頭の番号を取り出して割り当てる]
#   引数: [child: 子の管理]
#   戻り値: [void]
# }
func _give_next(child: Dictionary) -> void:
	if _cancelled or _queue.is_empty():
		child["ending"] = true
		(child["process"] as WorkerProcess).send("end", null)
		return
	_assign(child, _queue.pop_front() as int)


# {
#   責務: [_assign: 番号の仕事を子へ送り、割り当て中として記録します]
#   処理: [1: 割り当て中の一覧へ番号を入れる; 2: 封筒を jobs として送る]
#   引数: [child: 子の管理; index: 仕事の番号]
#   戻り値: [void]
# }
func _assign(child: Dictionary, index: int) -> void:
	var envelope: Dictionary = _jobs[index] as Dictionary
	(child["assigned"] as Dictionary)[envelope["fixture_id"]] = index
	(child["process"] as WorkerProcess).send("jobs", [envelope])


# {
#   責務: [_finish_child: 出力が終わった子を片付けます。割り当て中の仕事が残っていた（異常終了）なら、1回だけやり直し、超えたら error の結果にします]
#   処理: [1: 割り当て中の仕事を試行回数で分ける; 2: 中止中は何もしない; 3: やり直せるものは待ち行列の後ろへ戻す; 4: 超えたものは異常終了の結果を入れる; 5: 子の一覧から外してパイプを閉じる]
#   引数: [child: 子の管理]
#   戻り値: [void]
# }
func _finish_child(child: Dictionary) -> void:
	var process: WorkerProcess = child["process"] as WorkerProcess
	var assigned: Dictionary = child["assigned"] as Dictionary
	for index_value: Variant in assigned.values():
		if _cancelled:
			break
		var index: int = index_value as int
		_attempts[index] = (_attempts[index] as int) + 1
		if (_attempts[index] as int) < MAX_ATTEMPTS:
			_queue.append(index)
		else:
			_results[index] = {"error": CRASHED_ERROR}
	assigned.clear()
	process.close()
	_children.erase(child)


# {
#   責務: [_reap_ended: 中止の後で出力の終わった子を片付けつつ、残りの行は結果として受け取ります]
#   処理: [1: 子ごとに出力の終わりを見る; 2: 行を処理する; 3: 終わった子は _finish_child で片付ける]
#   引数: []
#   戻り値: [void]
# }
func _reap_ended() -> void:
	for child_value: Variant in _children.duplicate():
		var child: Dictionary = child_value as Dictionary
		var process: WorkerProcess = child["process"] as WorkerProcess
		var ended: bool = process.is_output_ended()
		for message_value: Variant in process.poll():
			_handle(child, message_value as Dictionary)
		if ended:
			_finish_child(child)


# {
#   責務: [_terminate_all: 残っている子を全て強制終了し、パイプを閉じて一覧を空にします（中止の最後の手段）]
#   処理: [1: 残りの子を強制終了する; 2: 全員を後始末する; 3: 一覧を空にする]
#   引数: []
#   戻り値: [void]
# }
func _terminate_all() -> void:
	for child_value: Variant in _children:
		((child_value as Dictionary)["process"] as WorkerProcess).kill()
	for child_value: Variant in _children.duplicate():
		_finish_child(child_value as Dictionary)
	_children = []


# {
#   責務: [_is_overdue: 準備が時間内に終わらない子かを判定します（準備後の計算は時間を見ません）]
#   処理: [1: 準備済みなら偽; 2: 準備前は起動からの時間を見る]
#   引数: [child: 子の管理]
#   戻り値: [bool: 強制終了すべきならtrue]
# }
func _is_overdue(child: Dictionary) -> bool:
	return not (child["ready"] as bool) and Time.get_ticks_msec() - (child["started_msec"] as int) > READY_TIMEOUT_MSEC


# {
#   責務: [_restart_if_needed: 仕事が残っているのに子が足りない時に、子を起こし直します。起こせなければ同じプロセス内の計算へ落とします]
#   処理: [1: 中止・代替の時と仕事が無い時は何もしない; 2: 子が本数に足りていれば何もしない; 3: これから仕事を求める子（仕事を割り当てられておらず end も送っていない子）が待ち行列の数以上いれば起こさない; 4: 起動できれば終わる; 5: 子が1本も無ければ代替へ落とす]
#   引数: []
#   戻り値: [void]
#   補足: [最初の子が仕事を求めるまでの間に、毎回の poll で子を増やさないための判定です]
# }
func _restart_if_needed() -> void:
	if _cancelled or _local_mode or _queue.is_empty():
		return
	if _children.size() >= _workers:
		return
	if _waiting_count() >= _queue.size():
		return
	if _spawn_child():
		return
	if _children.is_empty():
		_start_local()


# {
#   責務: [_waiting_count: これから仕事を求める子の数を返します（仕事を割り当てられておらず、end も送っていない子）]
#   処理: [1: 子ごとに割り当て中の仕事が無く、end の印が無いものを数える]
#   引数: []
#   戻り値: [int: 仕事を待つ子の数]
# }
func _waiting_count() -> int:
	var count: int = 0
	for child_value: Variant in _children:
		var child: Dictionary = child_value as Dictionary
		if not (child["assigned"] as Dictionary).is_empty() or (child["ending"] as bool):
			continue
		count += 1
	return count


# {
#   責務: [_start_local: 子を起動できない時に、残りを同じプロセス内で1件ずつ計算する状態へ切り替え、説明を残します]
#   処理: [1: 代替の印を立てる; 2: 説明を入れる]
#   引数: []
#   戻り値: [void]
# }
func _start_local() -> void:
	_local_mode = true
	_notice = FALLBACK_NOTICE


# {
#   責務: [_run_local_one: 同じプロセス内の計算で、待ち行列の先頭の仕事を1件計算します（主スレッドから1回の poll に1件）]
#   処理: [1: 中止か仕事が無ければ何もしない; 2: 計算関数があれば結果を入れる、無ければ誤りの結果を入れる]
#   引数: []
#   戻り値: [void]
# }
func _run_local_one() -> void:
	if _cancelled or _queue.is_empty():
		return
	var index: int = _queue.pop_front() as int
	var job: Dictionary = (_jobs[index] as Dictionary)["job"] as Dictionary
	if _local.is_valid():
		_results[index] = _local.call(job)
	else:
		_results[index] = {"error": LOCAL_MISSING_ERROR}


# {
#   責務: [_is_done: 全ての仕事が終わった（または中止された）かを返します]
#   処理: [1: 子が残っていないことと、仕事が残っていない（または中止）ことを確かめる]
#   引数: []
#   戻り値: [bool: 終わったならtrue]
# }
func _is_done() -> bool:
	return _children.is_empty() and (_queue.is_empty() or _cancelled)


# {
#   責務: [is_cancelled: 中止が要求されたかを返します]
#   処理: [1: 中止の印を返す]
#   引数: []
#   戻り値: [bool: 中止されたならtrue]
# }
func is_cancelled() -> bool:
	return _cancelled
