# {
#   責務: [LeagueMatchChildSession: リーグの試合を計算用プロセス（または1本の代替スレッド）で進める仕事です。指示（開始・仕事・目標秒・中止・終了）を受け、1回分ずつ試合を進めます]
#   フィールド: [_step_limit: 刻み上限; _multiplier: AI判断の倍率; _limiter: 稼働割合の抑え役; _fast: 最高速か（目標に合わせず完走するか）; _target: 表の試合の演算秒（同期の目標）; _cancelled: 中止の印; _active: 計算中の試合（job・runner・次の報告時刻）; _wanted: 仕事を求めた後かの印]
#   処理: [1: start で刻み上限・倍率・稼働割合を受け取る; 2: jobs で試合を計算中の一覧へ加える; 3: target で目標秒と最高速の印を更新する; 4: work で各試合を予算ぶん進め、途中経過と結果を送る; 5: 仕事が無い時は want を1回送り、親の返答を待つ]
#   補足: [同期の予算（20刻み）・最高速の予算（240刻み）・報告の間隔（5秒・60秒）は Python の _run_synchronized_match_batch と同じです。全試合を最高速で進める時は fast=true にします]
# }
class_name LeagueMatchChildSession
extends WorkerChildSession

const SYNCED_LIVE_BUDGET: int = 20
const SYNCED_FAST_BUDGET: int = 240
const LIVE_REPORT_SECONDS: float = 5.0
const FAST_REPORT_SECONDS: float = 60.0
const STATUS_TYPE: String = "status"
const RESULT_TYPE: String = "result"
const WANT_TYPE: String = "want"

var _step_limit: int = LeagueMatchSimulator.DEFAULT_STEP_LIMIT
var _multiplier: float = 1.0
var _limiter: LeagueCpuLimiter = LeagueCpuLimiter.new(1.0)
var _fast: bool = true
var _target: float = 0.0
var _cancelled: bool = false
var _active: Array = []
var _wanted: bool = false


# {
#   責務: [accept: 親からの1件を処理します]
#   処理: [1: start なら刻み上限・倍率・稼働割合を設定する; 2: jobs なら各試合を始め、求めた印を戻す（開始を拒否された試合だけでも次の want を出すため）; 3: target なら目標秒と最高速の印を更新する; 4: cancel なら中止の印を立てる]
#   引数: [message: {"type": 種類, "payload": 中身}]
#   戻り値: [void]
# }
func accept(message: Dictionary) -> void:
	var payload: Variant = message["payload"]
	match str(message["type"]):
		"start":
			_configure(payload as Dictionary)
		"jobs":
			var jobs: Array = payload as Array
			# 親から仕事を受けたので、次の want は改めて出せるようにします。
			_wanted = false
			for job_value: Variant in jobs:
				_start_job(job_value as Dictionary)
		"target":
			var values: Dictionary = payload as Dictionary
			_target = values["target"] as float
			_fast = values["fast"] as bool
		"cancel":
			_cancelled = true


# {
#   責務: [_configure: 開始の指示から刻み上限・倍率・稼働割合・最高速の印を設定します]
#   処理: [1: 各値を取り出す; 2: 稼働割合の抑え役を作り直す]
#   引数: [values: {"step_limit", "multiplier", "duty", "fast"}]
#   戻り値: [void]
# }
func _configure(values: Dictionary) -> void:
	_step_limit = maxi(1, values["step_limit"] as int)
	_multiplier = values["multiplier"] as float
	_limiter = LeagueCpuLimiter.new(values["duty"] as float)
	_fast = values["fast"] as bool


# {
#   責務: [_start_job: 1試合を計算中の一覧へ加えます。開始できない試合は結果として直ちに送ります]
#   処理: [1: 仕事の任意項目record_actions（既定false）を読み、試合の計算器を作る; 2: 開始できなければ結果を送る; 3: 開始できれば一覧へ加える]
#   引数: [job: {"fixture_id", "label", "fixture", "home", "away", 任意でrecord_actions（自クラブの試合の時だけtrue。結果にmatch_actionsを足す）}]
#   戻り値: [void]
# }
func _start_job(job: Dictionary) -> void:
	# 構造化の記録は、仕事の辞書で明示された時だけ作ります（既定は作らず、通信量と結果の形を変えません）。
	var record_actions: bool = job.get("record_actions", false) == true
	var runner: LeagueMatchRunner = LeagueMatchRunner.new(job["fixture"] as Dictionary, job["home"] as Dictionary, job["away"] as Dictionary, _step_limit, _multiplier, record_actions)
	if not runner.start():
		_emit_result(job, runner.result())
		return
	_active.append({"job": job, "runner": runner, "next_report": 0.0})


# {
#   責務: [work: 計算中の全試合を1回分ずつ進め、途中経過と結果を送ります]
#   処理: [1: 中止なら計算器の結果を送って一覧を空にする; 2: 仕事が無ければ want を1回送る; 3: 目標秒（最高速なら無限大）まで予算ぶん進める; 4: 報告の時刻なら status を送る; 5: 終わった試合は result を送って一覧から外す]
#   引数: []
#   戻り値: [bool: 何かを進めた時はtrue]
# }
func work() -> bool:
	if _cancelled:
		for entry_value: Variant in _active:
			var entry: Dictionary = entry_value as Dictionary
			_emit_result(entry["job"] as Dictionary, (entry["runner"] as LeagueMatchRunner).result())
		var was_busy: bool = not _active.is_empty()
		_active.clear()
		return was_busy
	if _active.is_empty():
		if not _wanted:
			_wanted = true
			emit_message(WANT_TYPE, null)
			return true
		return false
	_wanted = false
	var target: float = INF if _fast else _target
	var budget: int = SYNCED_FAST_BUDGET if _fast else SYNCED_LIVE_BUDGET
	var interval: float = FAST_REPORT_SECONDS if _fast else LIVE_REPORT_SECONDS
	var progressed: bool = false
	var still: Array = []
	for entry_value: Variant in _active:
		var entry: Dictionary = entry_value as Dictionary
		var runner: LeagueMatchRunner = entry["runner"] as LeagueMatchRunner
		var taken: int = runner.advance(budget, target, Callable())
		progressed = progressed or taken > 0
		_limiter.throttle()
		var status: Dictionary = runner.status()
		if (status["game_time"] as float) >= (entry["next_report"] as float) or runner.is_done():
			emit_message(STATUS_TYPE, status)
			entry["next_report"] = (status["game_time"] as float) + interval
		if runner.is_done():
			_emit_result(entry["job"] as Dictionary, runner.result())
			progressed = true
		else:
			still.append(entry)
	_active = still
	return progressed


# {
#   責務: [is_idle: 計算中の試合が無く、新しい仕事を待つ状態かを返します]
#   処理: [1: 一覧が空かを返す]
#   引数: []
#   戻り値: [bool: 空ならtrue]
# }
func is_idle() -> bool:
	return _active.is_empty()


# {
#   責務: [_emit_result: 1試合の結果を送ります（試合の識別子と表示名を付けます）]
#   処理: [1: 識別子・表示名・結果の辞書を作る; 2: result として送る]
#   引数: [job: 試合の仕事; result: 計算器の結果]
#   戻り値: [void]
# }
func _emit_result(job: Dictionary, result: Dictionary) -> void:
	emit_message(RESULT_TYPE, {"fixture_id": job["fixture_id"], "label": job["label"], "result": result})
