# {
#   責務: [TeamTunerWorkerPool: 探索の評価の仕事を、同時実行数を上限に裏のスレッドで実行し、主スレッドのpollで結果を受け取ります]
#   フィールド: [_concurrency: 同時に動かすスレッドの上限（1以上）; _jobs: 今回の仕事の配列; _results: 仕事の順に並べた結果（未完了はnull）; _running: 動いているスレッドと仕事の番号; _next: 次に起動する仕事の番号; _stop: 中止が要求されたか（排他して読み書き）]
#   補足: [結果は仕事の順に並べ直すので、同時実行数が変わっても集計の順は変わりません。中止と破棄は必ず動いている全スレッドを待ち合わせます]
# }
class_name TeamTunerWorkerPool
extends RefCounted

var _concurrency: int = 1
var _mutex: Mutex = Mutex.new()
var _stop: bool = false
var _jobs: Array = []
var _results: Array = []
var _next: int = 0
var _running: Array = []


# {
#   責務: [_init: 同時実行数を1以上に制限して、プールを作ります]
#   処理: [1: 指定値を1以上へ丸める]
#   引数: [concurrency: 同時実行数（1未満なら1）]
#   戻り値: [void]
# }
func _init(concurrency: int = 1) -> void:
	_concurrency = maxi(1, concurrency)


# {
#   責務: [_notification: 破棄の直前に、動いているスレッドを全て待ち合わせます]
#   処理: [1: 破棄の通知なら中止を要求してから、動いている全スレッドの終わりを待つ]
#   引数: [what: 通知の種類]
#   戻り値: [void]
# }
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_mutex.lock()
		_stop = true
		_mutex.unlock()
		for entry_value: Variant in _running:
			var thread: Thread = (entry_value as Dictionary)["thread"] as Thread
			thread.wait_to_finish()
		_running = []


# {
#   責務: [prewarm: スレッドより前に主スレッドで、静的な契約と共有の対象の遅延読込みを済ませます]
#   処理: [1: 共有の対象と各契約を一度読む; 2: 厳密JSON解析の入口を一度通す]
#   引数: []
#   戻り値: [void]
#   副作用: [静的な既定値を初期化します（主スレッドでだけ行います）]
# }
static func prewarm() -> void:
	LooseBallSystem.shared()
	MatchProtocol.values()
	TeamContract.values()
	UiContract.values()
	TeamEditorContract.values()
	StatScale.current_bounds()
	StrictJsonReader.parse("{}")


# {
#   責務: [begin: 仕事の一覧を受け取り、同時実行数まで裏のスレッドを起動します]
#   処理: [1: 前の仕事が残っていれば中止して待つ; 2: 結果の枠を仕事の数だけ用意する; 3: 起動できる数だけスレッドを始める]
#   引数: [jobs: 評価の仕事の辞書の配列]
#   戻り値: [void]
#   副作用: [スレッドを起動します。中止の要求を解除します]
# }
func begin(jobs: Array) -> void:
	dispose()
	_mutex.lock()
	_stop = false
	_mutex.unlock()
	_jobs = jobs.duplicate(true)
	_results = []
	_results.resize(_jobs.size())
	_next = 0
	_fill()


# {
#   責務: [poll: 終わったスレッドの結果を受け取り、空きができた分だけ次の仕事を起動します（主スレッドから呼びます）]
#   処理: [1: 動いていないスレッドを待ち合わせて結果の枠へ入れる; 2: 空きに次の仕事を起動する; 3: 全仕事が終わったかを返す]
#   引数: []
#   戻り値: [bool: 全仕事が終わったならtrue]
# }
func poll() -> bool:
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
	return _running.is_empty() and _next >= _jobs.size()


# {
#   責務: [results: 仕事の順に並んだ結果を返します（中止や失敗で得られなかった枠はerrorを持つ辞書になります）]
#   処理: [1: 枠を順に見て、空なら未完了の辞書にする]
#   引数: []
#   戻り値: [Array: 仕事と同じ数の結果の辞書]
# }
func results() -> Array:
	var ordered: Array = []
	for value: Variant in _results:
		ordered.append(value if value is Dictionary else {"error": "未完了"})
	return ordered


# {
#   責務: [cancel: 中止を要求し、動いている全スレッドを待ち合わせて、未完了の仕事を捨てます]
#   処理: [1: 中止フラグを立てる; 2: 未起動の仕事を空にする; 3: 動いているスレッドを全て待ち合わせて結果を捨てる]
#   引数: []
#   戻り値: [void]
# }
func cancel() -> void:
	_mutex.lock()
	_stop = true
	_mutex.unlock()
	_next = _jobs.size()
	for entry_value: Variant in _running:
		var thread: Thread = (entry_value as Dictionary)["thread"] as Thread
		thread.wait_to_finish()
	_running = []


# {
#   責務: [dispose: 動いているスレッドが無くなるまで待ち合わせて、プールを空にします]
#   処理: [1: 動いているスレッドがあれば中止して待つ; 2: 仕事と結果を空にする]
#   引数: []
#   戻り値: [void]
# }
func dispose() -> void:
	if not _running.is_empty() or _next < _jobs.size():
		cancel()
	_jobs = []
	_results = []
	_next = 0


# {
#   責務: [running_count: 動いているスレッドの数を返します]
#   処理: [1: 記録している起動中の数を数える]
#   引数: []
#   戻り値: [int: 動いているスレッドの数]
# }
func running_count() -> int:
	return _running.size()


# {
#   責務: [_fill: 同時実行数まで、未起動の仕事をスレッドで起動します]
#   処理: [1: 空きがあり仕事が残る間、仕事ごとにスレッドを作って起動する]
#   引数: []
#   戻り値: [void]
# }
func _fill() -> void:
	while _running.size() < _concurrency and _next < _jobs.size():
		var index: int = _next
		var thread: Thread = Thread.new()
		var status: Error = thread.start(_run_job.bind(index, _jobs[index] as Dictionary))
		if status != OK:
			_results[index] = {"error": "スレッドを起動できません"}
		else:
			_running.append({"thread": thread, "index": index})
		_next += 1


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
