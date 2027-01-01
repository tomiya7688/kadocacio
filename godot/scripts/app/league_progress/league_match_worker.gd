# {
#   責務: [LeagueMatchWorker: 裏の1スレッドとして、仕事の待ち行列から試合を取り出して計算し、結果を箱へ入れます（通常は試合を最後まで、観戦中は割り当てた試合を目標の時計に合わせて進めます）]
#   フィールド: [_control: 共有の待ち行列と箱; _thread: 計算スレッド; _synced: 観戦に合わせて進めるか; _jobs: 観戦中に割り当てた試合; _play: 計算関数（空なら実際の試合計算）; _step_limit: 刻み上限; _multiplier: AI倍率; _duty: 稼働割合]
#   補足: [主スレッドのSceneTreeとLeagueSeasonStateには触れません。GDScriptには例外の捕捉がないため、失敗は結果の形で返します]
# }
class_name LeagueMatchWorker
extends RefCounted

const FULL_CHUNK_STEPS: int = 240
const SYNCED_LIVE_BUDGET: int = 20
const SYNCED_FAST_BUDGET: int = 240
const LIVE_REPORT_SECONDS: float = 5.0
const FAST_REPORT_SECONDS: float = 60.0
const IDLE_USEC: int = 2000

var _control: LeagueMatchControl
var _thread: Thread = null
var _synced: bool = false
var _jobs: Array = []
var _play: Callable = Callable()
var _step_limit: int = 1
var _multiplier: float = 1.0
var _duty: float = 1.0


# {
#   責務: [_init: 共有の待ち行列と箱を受け取ります]
#   処理: [1: 参照を保持する]
#   引数: [control: 共有の待ち行列と箱]
#   戻り値: [void]
# }
func _init(control: LeagueMatchControl) -> void:
	_control = control


# {
#   責務: [start: 計算スレッドを始めます（主スレッドから呼びます）]
#   処理: [1: 設定を保持する; 2: 通常は仕事の待ち行列から、観戦中は割り当てた試合を進める関数でスレッドを起動する]
#   引数: [synced: 観戦に合わせて進めるか; jobs: 観戦中に割り当てた仕事（通常は空）; play: 計算関数（空なら実際の試合計算）; step_limit: 刻み上限; multiplier: AI倍率; duty: 稼働割合]
#   戻り値: [bool: 起動できればtrue]
# }
func start(synced: bool, jobs: Array, play: Callable, step_limit: int, multiplier: float, duty: float) -> bool:
	_synced = synced
	_jobs = jobs
	_play = play
	_step_limit = maxi(1, step_limit)
	_multiplier = multiplier
	_duty = duty
	_thread = Thread.new()
	if _thread.start(_run) != OK:
		_thread = null
		return false
	return true


# {
#   責務: [is_running: スレッドがまだ動いているかを返します]
#   処理: [1: 起動済みで生きているかを調べる]
#   引数: []
#   戻り値: [bool: 動いていればtrue]
# }
func is_running() -> bool:
	return _thread != null and _thread.is_alive()


# {
#   責務: [join: スレッドの終わりを待ち合わせます（主スレッドから呼びます）]
#   処理: [1: 起動していれば待つ; 2: 参照を外す]
#   引数: []
#   戻り値: [void]
# }
func join() -> void:
	if _thread != null:
		_thread.wait_to_finish()
	_thread = null


# {
#   責務: [_run: スレッドの本体です。通常か観戦中かで進め方を選びます]
#   処理: [1: 観戦中なら目標に合わせて進める; 2: それ以外は仕事を取り出して最後まで計算する]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	if _synced:
		_run_synced()
	else:
		_run_full()


# {
#   責務: [_run_full: 仕事の待ち行列から試合を一つずつ取り出し、最後まで計算します]
#   処理: [1: 中止されていなければ仕事を取る; 2: 無ければ終える; 3: 1試合を計算して箱へ入れる]
#   引数: []
#   戻り値: [void]
# }
func _run_full() -> void:
	var limiter: LeagueCpuLimiter = LeagueCpuLimiter.new(_duty)
	while not _control.is_cancelled():
		var job: Dictionary = _control.take_job()
		if job.is_empty():
			return
		_control.board.push_result({"fixture_id": job["fixture_id"], "label": job["label"], "result": _compute(job, limiter)})


# {
#   責務: [_compute: 1試合を最後まで計算し、結果の辞書を返します]
#   処理: [1: 計算関数が指定されていれば呼ぶ（辞書でなければ空）; 2: 無ければLeagueMatchRunnerで刻みごとに進めて速報を出す]
#   引数: [job: 仕事（fixture・home・away・fixture_id・label）; limiter: 稼働割合の制限]
#   戻り値: [Dictionary: 試合の結果（異常終了は空）]
# }
func _compute(job: Dictionary, limiter: LeagueCpuLimiter) -> Dictionary:
	if _play.is_valid():
		var value: Variant = _play.call(job["fixture"], job["home"], job["away"], Callable(_control, "is_cancelled"))
		return value as Dictionary if value is Dictionary else {}
	var runner: LeagueMatchRunner = LeagueMatchRunner.new(job["fixture"] as Dictionary, job["home"] as Dictionary, job["away"] as Dictionary, _step_limit, _multiplier)
	if not runner.start():
		return runner.result()
	var next_report: float = 0.0
	var stop: Callable = Callable(_control, "is_cancelled")
	while not runner.is_done():
		runner.advance(FULL_CHUNK_STEPS, INF, stop)
		limiter.throttle()
		var status: Dictionary = runner.status()
		if (status["game_time"] as float) >= next_report or runner.is_done():
			_control.board.publish(status)
			next_report = (status["game_time"] as float) + FAST_REPORT_SECONDS
	return runner.result()


# {
#   責務: [_run_synced: 割り当てた試合を、同期時計の目標の演算秒まで時計をそろえて進めます（試合ごとに独立した時計で、他の会場の停止を待ちません）]
#   処理: [1: 試合ごとに計算を作る（作れなければ拒否の結果を入れる）; 2: 中止まで、目標に届いていない試合を枠の刻み数ずつ進める; 3: 終わった試合は結果を入れて外す; 4: 全員が進めなければ少し眠る]
#   引数: []
#   戻り値: [void]
# }
func _run_synced() -> void:
	var active: Array = []
	for job_value: Variant in _jobs:
		var job: Dictionary = job_value as Dictionary
		var runner: LeagueMatchRunner = LeagueMatchRunner.new(job["fixture"] as Dictionary, job["home"] as Dictionary, job["away"] as Dictionary, _step_limit, _multiplier)
		if not runner.start():
			_control.board.push_result({"fixture_id": job["fixture_id"], "label": job["label"], "result": runner.result()})
			continue
		active.append({"job": job, "runner": runner, "next_report": 0.0})
	var limiter: LeagueCpuLimiter = LeagueCpuLimiter.new(_duty)
	var stop: Callable = Callable(_control, "is_cancelled")
	while not _control.is_cancelled() and not active.is_empty():
		var target: float = _control.clock.target()
		var fast: bool = _control.clock.is_fast()
		var budget: int = SYNCED_FAST_BUDGET if fast else SYNCED_LIVE_BUDGET
		var interval: float = FAST_REPORT_SECONDS if fast else LIVE_REPORT_SECONDS
		var progressed: bool = false
		var still: Array = []
		for entry_value: Variant in active:
			var entry: Dictionary = entry_value as Dictionary
			var runner: LeagueMatchRunner = entry["runner"] as LeagueMatchRunner
			var taken: int = runner.advance(budget, target, stop)
			progressed = progressed or taken > 0
			limiter.throttle()
			var status: Dictionary = runner.status()
			if (status["game_time"] as float) >= (entry["next_report"] as float) or runner.is_done():
				_control.board.publish(status)
				entry["next_report"] = (status["game_time"] as float) + interval
			if runner.is_done():
				var job: Dictionary = entry["job"] as Dictionary
				_control.board.push_result({"fixture_id": job["fixture_id"], "label": job["label"], "result": runner.result()})
			else:
				still.append(entry)
		active = still
		if not progressed and not active.is_empty():
			OS.delay_usec(IDLE_USEC)
