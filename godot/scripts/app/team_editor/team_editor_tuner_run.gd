# {
#   責務: [TeamEditorTunerRun: チューナーの探索を画面の毎フレームの予算の内で進め、候補の仕事と結果の受け渡しを受け持ちます]
#   フィールド: [tuner: 進めている探索（TeamTunerSession）。無ければnull; evaluator: 仕事1件を評価するCallable（試験の差込み口。空なら裏のプールを使う）; cpu_limit_percent: CPU上限（%）; _pool: 裏のプール（無ければnull）; _counted: 今の候補で完走を数えた件数; _jobs: 評価待ちの仕事の一覧; _results: 今の候補で成功した結果; _batch_open: 今の候補の仕事を配って評価中か]
#   補足: [試合の実体は評価関数に任せます。同期の評価なら予算の時間内に仕事を進め、別スレッドの評価なら未完了の間は次の候補へ進みません]
# }
class_name TeamEditorTunerRun
extends RefCounted

var tuner: TeamTunerSession = null
var evaluator: Callable = Callable()
var cpu_limit_percent: int = 100
var _pool: TeamTunerWorkerPool = null
var _counted: int = 0
var _batch_total: int = 0
var _pending_jobs: Array = []
var _batch_started_ms: int = 0
var _jobs: Array = []
var _results: Array = []
var _batch_open: bool = false


# {
#   責務: [start: 探索を始めます。評価関数が無い時は始めません]
#   処理: [1: 評価関数が有効か確かめる; 2: 探索と評価関数を保持する; 3: 仕事と結果の一覧を空にする]
#   引数: [session: 作成済みの探索（TeamTunerSession）; evaluate: 仕事の辞書を受けて結果の辞書（error があれば失敗）を返すCallable]
#   戻り値: [bool: 始めたらtrue。評価関数が無ければfalse]
#   副作用: [探索の状態を保持します]
# }
func start(session: TeamTunerSession, evaluate: Callable) -> bool:
	if not evaluate.is_valid():
		return false
	tuner = session
	evaluator = evaluate
	_jobs = []
	_results = []
	_batch_open = false
	return true


# {
#   責務: [start_pool: 裏のプールで探索を始めます。主スレッドで静的な契約を先に読み込みます]
#   処理: [1: 探索とプールを保持する; 2: 主スレッドで prewarm を行う; 3: 仕事と結果の一覧を空にする]
#   引数: [session: 作成済みの探索（TeamTunerSession）; pool: 同時実行数を決めたプール（TeamTunerWorkerPool）]
#   戻り値: [bool: 始めたらtrue。探索かプールが無ければfalse]
#   副作用: [プールの仕事はpollの中で起動します（ここではスレッドを起こしません）]
# }
func start_pool(session: TeamTunerSession, pool: TeamTunerWorkerPool) -> bool:
	if session == null or pool == null:
		return false
	TeamTunerWorkerPool.prewarm()
	tuner = session
	evaluator = Callable()
	_pool = pool
	_jobs = []
	_results = []
	_batch_open = false
	_pending_jobs = []
	_counted = 0
	return true


# {
#   責務: [is_busy: 探索が続いている、または評価の仕事が残っているかを返します]
#   処理: [1: 探索が無ければ偽; 2: 探索が終わっていても評価の仕事が残っていれば真; 3: 終わっていて仕事も無ければ偽]
#   引数: []
#   戻り値: [bool: 計算が続いていればtrue]
# }
func is_busy() -> bool:
	if tuner == null:
		return false
	return not tuner.finished or _batch_open or not _jobs.is_empty()


# {
#   責務: [poll: 予算の時間の内で仕事を評価し、候補の仕事が揃ったら探索へ結果を渡します]
#   処理: [1: 計算が無ければ何もしない; 2: 候補の仕事が無ければ次の候補の仕事を作る; 3: 予算の内で仕事を1件ずつ評価する（1件は必ず評価する）; 4: 候補の仕事が全て終わったら成功した結果を探索へ渡す]
#   引数: [budget_ms: 1フレームで使ってよい時間（ミリ秒）]
#   戻り値: [void: 探索の状態を更新します]
#   副作用: [探索の候補・完走数・採用数を進めます]
# }
func poll(budget_ms: float) -> void:
	if not is_busy():
		return
	if _pool != null:
		_poll_pool()
		return
	var deadline_us: int = Time.get_ticks_usec() + int(maxf(0.0, budget_ms) * 1000.0)
	# 次の候補の仕事を作ります。終了した探索なら仕事は空のままです。
	if not _batch_open:
		_jobs = tuner.begin_candidate()
		_results = []
		if _jobs.is_empty():
			return
		_batch_open = true
	var evaluated_once: bool = false
	while not _jobs.is_empty():
		# 予算を使い切ったら次のフレームへ回し、画面を止めません。
		if evaluated_once and Time.get_ticks_usec() >= deadline_us:
			return
		evaluated_once = true
		var job: Dictionary = _jobs.pop_front() as Dictionary
		var result: Variant = evaluator.call(job)
		if result is Dictionary and not (result as Dictionary).has("error"):
			_results.append(result)
		tuner.candidate_done += 1
	# 候補の仕事が全て終わったので、成功した結果だけを探索へ渡します。
	_batch_open = false
	var finished_results: Array = _results
	_results = []
	tuner.accept_results(finished_results)


# {
#   責務: [_poll_pool: 裏のプールの結果を主スレッドで受け取り、完走数を進み具合へ反映します（試行の評価は主スレッドでは行いません）]
#   処理: [0: 時間上限を過ぎたら仕事を捨ててプールを止め、探索を終える; 1: 候補の仕事が無ければ次の候補をプールへ渡す; 2: プールのpollで終わった分を受け取り、空きへ次の仕事を起動する; 3: 完走の増えた分を探索の進みへ足す; 4: 候補が全て終わったら成功の結果だけを探索へ渡し、終わっていればプールを空にする]
#   引数: []
#   戻り値: [void: 探索の状態を更新します]
#   副作用: [スレッドを起動・待ち合わせします（終わったものだけ）]
# }
func _poll_pool() -> void:
	if tuner.time_is_up():
		# 時間上限を過ぎたら裏の仕事を止め、途中の候補は採用せず最良案で終えます。
		_jobs = []
		tuner.stop_for_deadline()
		dispose()
		return
	if not _batch_open:
		# 重い処理（候補の作成・試合の仕事の登録）は、1フレームに1つだけ行います。
		if _pending_jobs.is_empty():
			_pending_jobs = tuner.begin_candidate()
			return
		_pool.begin(_pending_jobs)
		_batch_open = true
		_counted = 0
		_batch_total = _pending_jobs.size()
		_batch_started_ms = Time.get_ticks_msec()
		_pending_jobs = []
		return
	var all_done: bool = _pool.poll()
	var values: Array = _pool.results()
	var finished: int = _finished_count(values)
	tuner.candidate_done += finished - _counted
	_counted = finished
	if not all_done:
		return
	_batch_open = false
	tuner.accept_results(_successful(values))
	if tuner.finished:
		dispose()


# {
#   責務: [_finished_count: 結果の枠のうち、既に終わった（未完了でない）数を数えます]
#   処理: [1: 未完了の印（error が「未完了」）以外を数える]
#   引数: [values: プールの結果（仕事の順）]
#   戻り値: [int: 終わった数]
# }
static func _finished_count(values: Array) -> int:
	var count: int = 0
	for value: Variant in values:
		if not (value is Dictionary and str((value as Dictionary).get("error", "")) == "未完了"):
			count += 1
	return count


# {
#   責務: [_successful: 結果のうち、失敗（errorを持つ）を除いた成功の結果だけを返します（TeamTunerParallelDriverと同じ扱いです）]
#   処理: [1: 辞書でerrorを持たないものを順に残す]
#   引数: [values: 仕事の順に並んだ結果]
#   戻り値: [Array: 成功の結果（順序は保つ）]
# }
static func _successful(values: Array) -> Array:
	var successful: Array = []
	for value: Variant in values:
		if value is Dictionary and not (value as Dictionary).has("error"):
			successful.append(value)
	return successful


# {
#   責務: [dispose: 裏のプールを待ち合わせて空にします（動いているスレッドを残しません）]
#   処理: [1: プールが無ければ何もしない; 2: プールの中止と待ち合わせを行い、参照を外す]
#   引数: []
#   戻り値: [void: 裏のスレッドを全て終わらせます]
#   副作用: [動いているスレッドが終わるまで主スレッドで待ちます]
# }
func dispose() -> void:
	if _pool != null:
		_pool.dispose()
		_pool = null
	_batch_open = false
	_pending_jobs = []


# {
#   責務: [activity_text: 裏のプールで評価中の試合数・完了数・経過秒を一行で返します（毎フレーム呼んでも、秒が変わるまで同じ文です）]
#   処理: [1: プールの候補の評価が無ければ空文字; 2: 動いている数・完了数・経過の整数秒を並べる]
#   引数: []
#   戻り値: [String: 表示用の一行。評価中でなければ空]
# }
func activity_text() -> String:
	if _pool == null or not _batch_open:
		return ""
	var elapsed: int = (Time.get_ticks_msec() - _batch_started_ms) / 1000
	return "評価中 %d試合（完了 %d/%d試合）・経過 %d秒" % [_pool.running_count(), _counted, _batch_total, elapsed]


# {
#   責務: [cancel: 探索を中止し、残っている仕事を捨てます]
#   処理: [1: 探索が無ければ何もしない; 2: 探索を中止する; 3: 残りの仕事と結果を捨てる]
#   引数: []
#   戻り値: [void: 中止の状態を作ります]
#   副作用: [探索の終了フラグを立てます。結果は採用しません]
# }
func cancel() -> void:
	if tuner == null:
		return
	tuner.cancel()
	_jobs = []
	_results = []
	_pending_jobs = []
	dispose()


# {
#   責務: [progress: 探索の進み具合を0..1で返します]
#   処理: [1: 探索が無ければ0; 2: 探索の進みを返す]
#   引数: []
#   戻り値: [float: 0..1]
# }
func progress() -> float:
	if tuner == null:
		return 0.0
	return tuner.progress()
