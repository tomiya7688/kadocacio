# {
#   責務: [LeagueCpuLimiter: 1スレッドの仕事の時間を、指定の稼働割合に近づけるため短く眠らせます（PythonのCpuUsageLimiterの壁時計版）]
#   フィールド: [duty_cycle: 稼働割合（0.05〜1.0）; window_usec: 測る区間の長さ（マイクロ秒）; _window_started: 区間の開始時刻; _slept_usec: 区間内で眠った時間]
#   補足: [スレッドごとのCPU時間はGodotから取れないため、区間の壁時計から眠る時間の差し引きで近似します。設計書の既知の差です]
# }
class_name LeagueCpuLimiter
extends RefCounted

const WINDOW_USEC: int = 20000
const FULL_DUTY: float = 0.999

var duty_cycle: float = 1.0
var _window_started: int = 0
var _slept_usec: int = 0


# {
#   責務: [_init: 稼働割合を受け取り、測定を始めます]
#   処理: [1: 割合を0.05〜1に収める; 2: 区間の開始を今にする]
#   引数: [duty: 稼働割合]
#   戻り値: [void]
# }
func _init(duty: float = 1.0) -> void:
	duty_cycle = clampf(duty, LeagueWorkerBudget.DUTY_MIN, 1.0)
	_window_started = Time.get_ticks_usec()


# {
#   責務: [throttle: 区間が過ぎていれば、稼働割合に合うように眠ります（計算スレッドから呼びます）]
#   処理: [1: 割合が1なら何もしない; 2: 区間が短ければ何もしない; 3: 仕事の時間を割合で割った時間まで眠る; 4: 次の区間を始める]
#   引数: []
#   戻り値: [void]
# }
func throttle() -> void:
	if duty_cycle >= FULL_DUTY:
		return
	var now: int = Time.get_ticks_usec()
	var elapsed: int = now - _window_started
	if elapsed < WINDOW_USEC:
		return
	var busy: int = maxi(0, elapsed - _slept_usec)
	var required: int = int(float(busy) / duty_cycle)
	var delay: int = required - elapsed
	if delay > 0:
		OS.delay_usec(delay)
	_window_started = Time.get_ticks_usec()
	_slept_usec = 0
