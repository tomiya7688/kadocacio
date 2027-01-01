# {
#   責務: [TeamEditorTunerRun: チューナーの探索を画面の毎フレームの予算の内で進め、候補の仕事と結果の受け渡しを受け持ちます]
#   フィールド: [tuner: 進めている探索（TeamTunerSession）。無ければnull; evaluator: 仕事1件を評価するCallable; _jobs: 評価待ちの仕事の一覧; _results: 今の候補で成功した結果; _batch_open: 今の候補の仕事を配って評価中か]
#   補足: [試合の実体は評価関数に任せます。同期の評価なら予算の時間内に仕事を進め、別スレッドの評価なら未完了の間は次の候補へ進みません]
# }
class_name TeamEditorTunerRun
extends RefCounted

var tuner: TeamTunerSession = null
var evaluator: Callable = Callable()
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
	_batch_open = false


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
