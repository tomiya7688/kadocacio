# {
#   責務: [MatchPlayback: 実時間と速度から固定STEPの回数を決め、一時停止と速度の操作を試合核へ送ります]
#   フィールド: [error: STEPが拒否された理由（以後は進めません）; steps: 実行したSTEP数; step_ceiling: このSTEP数で止める上限（0なら無制限。検査用）; time_budget_usec: 1フレームで演算に使う時間の上限（0なら無制限）; _kernel: 操作先の試合核; _driver: 実時間を固定STEPへ変換する既存の駆動部]
#   補足: [表示は持ちません。速度と描画間隔はSTEP回数だけを変え、STEP1回の内容は変えません。上限値はPythonのRealtimeSimulationDriver（未処理1.5秒・予算8ミリ秒）に合わせます]
# }
class_name MatchPlayback
extends RefCounted

const MAX_BACKLOG_SECONDS: float = 1.5
const MAX_STEPS_PER_FRAME: int = 30
const DEFAULT_TIME_BUDGET_USEC: int = 8000

var error: String = ""
var steps: int = 0
var step_ceiling: int = 0
var time_budget_usec: int = DEFAULT_TIME_BUDGET_USEC
var _kernel: MatchKernel
var _driver: FixedStepDriver


# {
#   責務: [_init: 開始済みの試合核を受け取り、駆動部を用意します]
#   処理: [1: 試合核を保持します; 2: FixedStepDriverを作ります]
#   引数: [kernel: 開始と登録が済んだ試合核]
#   戻り値: [void: 試合は進めません]
# }
func _init(kernel: MatchKernel) -> void:
	_kernel = kernel
	_driver = FixedStepDriver.new(kernel)


# {
#   責務: [advance: 1フレーム分の実時間をSTEPへ変換して進めます]
#   処理: [1: 1回目で実時間を蓄積し、以後は蓄積分を1STEPずつ消化します; 2: STEP数と演算時間の上限で打ち切ります; 3: 残りは1.5秒までに切り詰めます]
#   引数: [real_dt: 経過した実時間の秒]
#   戻り値: [int: このフレームで実行したSTEP数。拒否された場合はerrorへ理由を残します]
# }
func advance(real_dt: float) -> int:
	if not error.is_empty() or not is_finite(real_dt) or real_dt < 0:
		return 0
	var started: int = Time.get_ticks_usec()
	var count: int = 0
	var elapsed: float = real_dt
	while count < MAX_STEPS_PER_FRAME and (step_ceiling <= 0 or steps < step_ceiling):
		var result: int = _driver.advance(elapsed, 1)
		elapsed = 0.0
		if result < 0:
			error = _kernel.error
			break
		if result == 0:
			break
		count += result
		steps += result
		if time_budget_usec > 0 and Time.get_ticks_usec() - started >= time_budget_usec:
			break
	# 追いつけない分は捨て、次のフレームで画面が固まらないようにします。
	_driver.pending_time = minf(_driver.pending_time, MAX_BACKLOG_SECONDS)
	return count


# {
#   責務: [set_paused: 一時停止と再開を切り替えます]
#   処理: [1: PAUSEまたはRESUMEを送ります]
#   引数: [value: 停止するならtrue]
#   戻り値: [bool: 受理されたらtrue]
# }
func set_paused(value: bool) -> bool:
	return _kernel.apply({"kind": "PAUSE" if value else "RESUME"})


# {
#   責務: [set_speed: 再生速度を変えます]
#   処理: [1: 契約の値だけを受けるSET_SPEEDを送ります]
#   引数: [value: 速度の倍率]
#   戻り値: [bool: 受理されたらtrue]
# }
func set_speed(value: int) -> bool:
	return _kernel.apply({"kind": "SET_SPEED", "value": value})
