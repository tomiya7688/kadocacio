# {
#   責務: [LeagueMatchFallback: 子プロセスを起動できない時の代替として、1本のスレッドで試合を逐次（同じ仕事の処理で）計算します]
#   フィールド: [_control: 共有の待ち行列・中止・箱・時計; _thread: 計算の1本のスレッド; _play: 試験用の計算関数（空なら実際の計算）]
#   処理: [1: start で仕事の一覧を受け取り、1本のスレッドを始める; 2: スレッドは LeagueMatchChildSession へ指示を送って進める; 3: 途中経過と結果を箱へ入れる; 4: 中止・目標秒は共有の印から読む]
#   補足: [計算の中身は子プロセスと同じ LeagueMatchChildSession なので、結果は同じになります。複数スレッドでは計算しません（効果が無いため）。主スレッドのSceneTreeとLeagueSeasonStateには触れません]
# }
class_name LeagueMatchFallback
extends RefCounted

const IDLE_USEC: int = 2000
# 主スレッドで先に1試合を通す時の刻み上限（短く抑えます）。
const WARM_STEP_LIMIT: int = 200
# 先行計算の回数の上限（仕事が終わらなくても無限に回さないための安全弁）。
const WARM_ROUND_LIMIT: int = 100000

var _control: LeagueMatchControl
var _thread: Thread = null
var _jobs: Array = []
var _play: Callable = Callable()
var _config: Dictionary = {}


# {
#   責務: [_init: 共有の待ち行列・箱・時計を受け取ります]
#   処理: [1: 共有の待ち行列を保存する]
#   引数: [control: 共有の待ち行列と箱と時計]
#   戻り値: [void（コンストラクタ）]
# }
func _init(control: LeagueMatchControl) -> void:
	_control = control


# {
#   責務: [start: 仕事の一覧を受け取り、1本のスレッドで計算を始めます]
#   処理: [1: 設定と仕事を保存する; 2: スレッドの起動の前に共有の遅延読込みを主スレッドで済ませる（用意できなければ始めない）; 3: スレッドを始める]
#   引数: [jobs: 仕事の配列; play: 試験用の計算関数（空なら実際の計算）; step_limit: 刻み上限; multiplier: AI判断の倍率; duty: 稼働割合]
#   戻り値: [bool: 始められた時はtrue]
# }
func start(jobs: Array, play: Callable, step_limit: int, multiplier: float, duty: float) -> bool:
	_jobs = jobs
	_play = play
	_config = {"step_limit": maxi(1, step_limit), "multiplier": multiplier, "duty": duty, "fast": true}
	# スレッドの中で初回の読込みを競合させないため、起動の前に主スレッドで用意します。
	if not MatchSharedData.prepare():
		return false
	# 関数の初回実行を裏のスレッドと同時に起こさないため、先に主スレッドで短い試合を1件通します。
	_warm_first_job()
	_thread = Thread.new()
	if _thread.start(_run) != OK:
		_thread = null
		return false
	return true


# {
#   責務: [_warm_first_job: 裏のスレッドを始める前に、主スレッドで先頭の仕事を刻み上限の短い試合として1件計算します（結果は捨てます）]
#   処理: [1: 試験用の計算関数があれば何もしない; 2: 刻み上限を WARM_STEP_LIMIT に抑えた設定で子の計算器を作る; 3: 先頭の仕事を渡し、終わるまで短く進める; 4: 結果は箱へ送らず捨てる]
#   引数: []
#   戻り値: [void: 結果は返さない]
#   副作用: [主スレッドで短い試合を1件計算します（共有の箱・待ち行列・時計には触れません）]
# }
func _warm_first_job() -> void:
	if _jobs.is_empty() or _play.is_valid():
		return
	var config: Dictionary = _config.duplicate()
	config["step_limit"] = mini(WARM_STEP_LIMIT, config["step_limit"] as int)
	var session: LeagueMatchChildSession = LeagueMatchChildSession.new()
	session.accept({"type": "start", "payload": config})
	session.accept({"type": "jobs", "payload": [_jobs[0]]})
	session.accept({"type": "target", "payload": {"target": 0.0, "fast": true}})
	var rounds: int = 0
	while not session.is_idle() and rounds < WARM_ROUND_LIMIT:
		session.work()
		session.take_outbox()
		rounds += 1


# {
#   責務: [is_running: 計算のスレッドがまだ動いているかを返します]
#   処理: [1: スレッドが無ければ false; 2: 生きているかを返す]
#   引数: []
#   戻り値: [bool: 動いていればtrue]
# }
func is_running() -> bool:
	return _thread != null and _thread.is_alive()


# {
#   責務: [join: スレッドが終わるまで待ち合わせて、参照を外します（終わった後に呼びます）]
#   処理: [1: スレッドがあれば待つ; 2: 参照を外す]
#   引数: []
#   戻り値: [void]
# }
func join() -> void:
	if _thread != null:
		_thread.wait_to_finish()
	_thread = null


# {
#   責務: [_run: スレッドの本体です。試験用の計算関数があればそれを使い、無ければ LeagueMatchChildSession で進めます]
#   処理: [1: 試験用なら仕事ごとに関数を呼んで結果を箱へ入れる; 2: 通常は指示（開始・仕事・目標秒・中止）を送り、送信分を箱へ分配する; 3: 仕事が無くなったら終わる]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	if _play.is_valid():
		_run_with_play()
		return
	var session: LeagueMatchChildSession = LeagueMatchChildSession.new()
	session.accept({"type": "start", "payload": _config})
	session.accept({"type": "jobs", "payload": _jobs})
	var cancel_sent: bool = false
	while true:
		if _control.is_cancelled() and not cancel_sent:
			session.accept({"type": "cancel", "payload": null})
			cancel_sent = true
		session.accept({"type": "target", "payload": _target_payload()})
		var progressed: bool = session.work()
		for item_value: Variant in session.take_outbox():
			_route(item_value as Dictionary)
		if session.is_idle():
			return
		if not progressed:
			OS.delay_usec(IDLE_USEC)


# {
#   責務: [_target_payload: 子と同じ目標の指示を作ります。全件計算（開始の指示が最高速）の時は最高速のまま、観戦同期の時は時計の目標に合わせます]
#   処理: [1: 開始の指示の最高速か時計の最高速のどちらかなら最高速とする; 2: 最高速なら目標秒を 0.0 にする; 3: そうでなければ時計の目標秒を使う]
#   引数: []
#   戻り値: [Dictionary: {"target": 目標秒, "fast": 最高速の印}]
# }
func _target_payload() -> Dictionary:
	var fast: bool = (_config.get("fast", false) as bool) or _control.clock.is_fast()
	return {"target": 0.0 if fast else _control.clock.target(), "fast": fast}


# {
#   責務: [_route: 子プロセスと同じ送信分を、箱（途中経過と結果）へ振り分けます]
#   処理: [1: status なら途中経過として箱へ; 2: result なら結果として箱へ; 3: want は無視する（代替は全件を一度に受け取るため）]
#   引数: [item: {"type", "payload"}]
#   戻り値: [void]
# }
func _route(item: Dictionary) -> void:
	match str(item["type"]):
		"status":
			_control.board.publish(item["payload"] as Dictionary)
		"result":
			_control.board.push_result(item["payload"] as Dictionary)


# {
#   責務: [_run_with_play: 試験用の計算関数で仕事を1件ずつ計算します（中止の印を見て止まります）]
#   処理: [1: 仕事ごとに中止を確かめる; 2: 関数を呼んで結果を箱へ入れる]
#   引数: []
#   戻り値: [void]
# }
func _run_with_play() -> void:
	for job_value: Variant in _jobs:
		if _control.is_cancelled():
			return
		var job: Dictionary = job_value as Dictionary
		var value: Variant = _play.call(job["fixture"], job["home"], job["away"], Callable(_control, "is_cancelled"))
		var result: Dictionary = value as Dictionary if value is Dictionary else {}
		_control.board.push_result({"fixture_id": job["fixture_id"], "label": job["label"], "result": result})
