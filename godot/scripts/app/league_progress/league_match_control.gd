# {
#   責務: [LeagueMatchControl: 計算スレッドが共有する仕事の待ち行列・中止の印・速報と結果の箱・同期時計を、排他して束ねます]
#   フィールド: [board: 速報と結果の受け渡し箱; clock: 観戦中の目標の時計（通常の計算では使いません）; _mutex: 仕事の待ち行列と中止の排他; _jobs: 未着手の仕事; _cancelled: 中止が要求されたか]
#   補足: [スレッドは主スレッドの状態（SceneTreeやLeagueSeasonState）へ触れず、この箱だけを介して受け渡します]
# }
class_name LeagueMatchControl
extends RefCounted

var board: LeagueLiveBoard = null
var clock: LeagueSyncClock = null
var _mutex: Mutex = Mutex.new()
var _jobs: Array = []
var _cancelled: bool = false


# {
#   責務: [_init: 速報の箱と同期時計を受け取ります]
#   処理: [1: 参照を保持する]
#   引数: [shared_board: 速報と結果の箱; sync_clock: 同期時計]
#   戻り値: [void]
# }
func _init(shared_board: LeagueLiveBoard, sync_clock: LeagueSyncClock) -> void:
	board = shared_board
	clock = sync_clock


# {
#   責務: [set_jobs: 未着手の仕事を並べます（スレッドを始める前に主スレッドが呼びます）]
#   処理: [1: 排他して複製を置く]
#   引数: [jobs: 仕事の辞書の配列]
#   戻り値: [void]
# }
func set_jobs(jobs: Array) -> void:
	_mutex.lock()
	_jobs = jobs.duplicate(true)
	_mutex.unlock()


# {
#   責務: [take_job: 次の仕事を一つ取り出します（計算スレッドから呼びます）]
#   処理: [1: 排他して先頭を取り除く; 2: 無ければ空を返す]
#   引数: []
#   戻り値: [Dictionary: 仕事（無ければ空）]
# }
func take_job() -> Dictionary:
	_mutex.lock()
	var job: Dictionary = {} if _jobs.is_empty() else _jobs.pop_front() as Dictionary
	_mutex.unlock()
	return job


# {
#   責務: [requeue: 失敗した仕事を待ち行列の先頭へ戻し、やり直せるようにします]
#   処理: [1: 鍵を取る; 2: 先頭へ入れる; 3: 鍵を返す]
#   引数: [job: 仕事の辞書]
#   戻り値: [void]
# }
func requeue(job: Dictionary) -> void:
	_mutex.lock()
	_jobs.push_front(job)
	_mutex.unlock()


# {
#   責務: [pending_count: 待ち行列に残っている仕事の数を返します]
#   処理: [1: 鍵を取って件数を数える]
#   引数: []
#   戻り値: [int: 残りの件数]
# }
func pending_count() -> int:
	_mutex.lock()
	var count: int = _jobs.size()
	_mutex.unlock()
	return count


# {
#   責務: [is_cancelled: 中止が要求されたかを返します（計算スレッドから呼びます）]
#   処理: [1: 排他して印を読む]
#   引数: []
#   戻り値: [bool: 要求されていればtrue]
# }
func is_cancelled() -> bool:
	_mutex.lock()
	var value: bool = _cancelled
	_mutex.unlock()
	return value


# {
#   責務: [cancel: 中止の印を立て、未着手の仕事を捨てます（待ちません）]
#   処理: [1: 排他して印を立てる; 2: 未着手を空にする; 3: 同期時計にも中止を伝える]
#   引数: []
#   戻り値: [void]
# }
func cancel() -> void:
	_mutex.lock()
	_cancelled = true
	_jobs.clear()
	_mutex.unlock()
	if clock != null:
		clock.request_stop()


# {
#   責務: [fail_remaining: 未着手の仕事をすべて、理由つきの失敗の封筒として返します（スレッドを始められなかった時に主スレッドが呼びます）]
#   処理: [1: 排他して仕事を取り出す; 2: 各仕事に拒否の結果を付けて箱へ入れる]
#   引数: [reason: 失敗の理由]
#   戻り値: [void]
# }
func fail_remaining(reason: String) -> void:
	for job: Dictionary in take_all():
		board.push_result({"fixture_id": job["fixture_id"], "label": job["label"],
			"result": {"fixture_id": job["fixture_id"], "fulltime": false, "finish_reason": "rejected", "failure": reason}})


# {
#   責務: [take_all: 未着手の仕事をすべて取り出します]
#   処理: [1: 排他して全件を複製して空にする]
#   引数: []
#   戻り値: [Array: 取り出した仕事の配列]
# }
func take_all() -> Array:
	_mutex.lock()
	var taken: Array = _jobs.duplicate(true)
	_jobs.clear()
	_mutex.unlock()
	return taken
