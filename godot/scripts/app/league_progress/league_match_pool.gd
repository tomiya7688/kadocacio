# {
#   責務: [LeagueMatchPool: 裏の計算スレッドの組（複数）を起動し、結果の受取りと待ち合わせを受け持ちます]
#   フィールド: [_control: 仕事の待ち行列・中止・箱を束ねた共有の対象; _workers: 起動したスレッドの一覧]
#   補足: [計算スレッドは必ずjoin_allで待ち合わせてから破棄します。主スレッドだけが結果を記録します]
# }
class_name LeagueMatchPool
extends RefCounted

var _control: LeagueMatchControl
var _workers: Array = []


# {
#   責務: [_init: 速報の箱と同期時計を受け取り、共有の対象を作ります]
#   処理: [1: 箱を作る; 2: 共有の待ち行列を作る]
#   引数: [board: 速報と結果の箱; clock: 同期時計]
#   戻り値: [void]
# }
func _init(board: LeagueLiveBoard, clock: LeagueSyncClock) -> void:
	_control = LeagueMatchControl.new(board, clock)


# {
#   責務: [start_full: 試合を共有の待ち行列に並べ、指定の数のスレッドで最後まで計算させます]
#   処理: [1: 仕事を並べる; 2: 並列数ぶんスレッドを起動する; 3: 1本も起動できなければ全件を拒否の結果にする]
#   引数: [jobs: 仕事の配列; workers: 並列数; duty: 稼働割合; play: 計算関数（空なら実際の計算）; step_limit: 刻み上限; multiplier: AI倍率]
#   戻り値: [int: 起動できたスレッド数]
# }
func start_full(jobs: Array, workers: int, duty: float, play: Callable, step_limit: int, multiplier: float) -> int:
	# スレッドを始める前に、共有の遅延読込みを主スレッドで済ませます。
	LeagueThreadWarmup.prepare()
	_control.set_jobs(jobs)
	var started: int = 0
	for index: int in range(maxi(1, workers)):
		var worker: LeagueMatchWorker = LeagueMatchWorker.new(_control)
		if worker.start(false, [], play, step_limit, multiplier, duty):
			_workers.append(worker)
			started += 1
	if started == 0:
		_control.fail_remaining(LeagueMatchBatch.NOT_STARTED)
	return started


# {
#   責務: [start_synced: 観戦に合わせる試合を、スレッドへ順番に割り当てて起動します]
#   処理: [1: 試合を並列数の枠へ交互に割り当てる; 2: 枠ごとにスレッドを起動する; 3: 起動できない枠の試合は拒否の結果にする]
#   引数: [jobs: 仕事の配列; workers: 並列数; duty: 稼働割合; step_limit: 刻み上限; multiplier: AI倍率]
#   戻り値: [int: 起動できたスレッド数]
# }
func start_synced(jobs: Array, workers: int, duty: float, step_limit: int, multiplier: float) -> int:
	# スレッドを始める前に、共有の遅延読込みを主スレッドで済ませます。
	LeagueThreadWarmup.prepare()
	var count: int = maxi(1, mini(workers, jobs.size()))
	var buckets: Array = []
	for index: int in range(count):
		buckets.append([])
	for index: int in range(jobs.size()):
		(buckets[index % count] as Array).append(jobs[index])
	var started: int = 0
	var play: Callable = Callable()
	for bucket_value: Variant in buckets:
		var bucket: Array = bucket_value as Array
		var worker: LeagueMatchWorker = LeagueMatchWorker.new(_control)
		if worker.start(true, bucket, play, step_limit, multiplier, duty):
			_workers.append(worker)
			started += 1
		else:
			for job_value: Variant in bucket:
				var job: Dictionary = job_value as Dictionary
				_control.board.push_result({"fixture_id": job["fixture_id"], "label": job["label"],
					"result": {"fixture_id": job["fixture_id"], "fulltime": false, "finish_reason": "rejected", "failure": LeagueMatchBatch.NOT_STARTED}})
	return started


# {
#   責務: [drain: 完了した結果の封筒を取り出します（主スレッドから呼びます）]
#   処理: [1: 箱から全件取り出す]
#   引数: []
#   戻り値: [Array: 封筒の配列]
# }
func drain() -> Array:
	return _control.board.drain_results()


# {
#   責務: [is_running: 計算スレッドのどれかが動いているかを返します]
#   処理: [1: 各スレッドの生存を調べる]
#   引数: []
#   戻り値: [bool: 動いているものがあればtrue]
# }
func is_running() -> bool:
	for worker_value: Variant in _workers:
		if (worker_value as LeagueMatchWorker).is_running():
			return true
	return false


# {
#   責務: [cancel: 中止を要求します（待ちません。待ち合わせはjoin_allで行います）]
#   処理: [1: 共有の対象へ中止を伝える]
#   引数: []
#   戻り値: [void]
# }
func cancel() -> void:
	_control.cancel()


# {
#   責務: [join_all: 全スレッドの終わりを待ち合わせて、参照を外します（主スレッドから必ず呼びます）]
#   処理: [1: 各スレッドを待つ; 2: 一覧を空にする]
#   引数: []
#   戻り値: [void]
# }
func join_all() -> void:
	for worker_value: Variant in _workers:
		(worker_value as LeagueMatchWorker).join()
	_workers.clear()


# {
#   責務: [board: 速報と結果の箱を返します（表示用に読みます）]
#   処理: [1: 箱への参照を返す]
#   引数: []
#   戻り値: [LeagueLiveBoard: 速報の箱]
# }
func board() -> LeagueLiveBoard:
	return _control.board
