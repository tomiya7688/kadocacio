# {
#   責務: [LeagueSyncClock: 観戦中の表の試合の演算秒を、裏の試合のスレッドへ渡す目標の時計です（排他して読み書きします）]
#   フィールド: [_mutex: 目標の排他; _target: 目標の演算秒（0以上）; _fast: 最高速で残りを完走するか; _stop: 中止が要求されたか]
#   補足: [主スレッドが書き、計算スレッドは読むだけです。観戦が終わったら最高速に切り替えます（Pythonのfinish_remaining_as_fast_as_possibleと同じ）]
# }
class_name LeagueSyncClock
extends RefCounted

var _mutex: Mutex = Mutex.new()
var _target: float = 0.0
var _fast: bool = false
var _stop: bool = false


# {
#   責務: [set_target: 目標の演算秒を更新します（最高速の後は変えません）]
#   処理: [1: 排他する; 2: 最高速でなければ0以上の値を目標にする]
#   引数: [elapsed: 表の試合の演算秒]
#   戻り値: [void]
# }
func set_target(elapsed: float) -> void:
	_mutex.lock()
	if not _fast:
		_target = maxf(0.0, elapsed)
	_mutex.unlock()


# {
#   責務: [finish_fast: 目標の制限を外し、残りを最高速で完走させます]
#   処理: [1: 排他して最高速の印を立てる]
#   引数: []
#   戻り値: [void]
# }
func finish_fast() -> void:
	_mutex.lock()
	_fast = true
	_mutex.unlock()


# {
#   責務: [target: 計算スレッドが使う目標の演算秒を返します]
#   処理: [1: 排他して読む; 2: 最高速なら無限大を返す]
#   引数: []
#   戻り値: [float: 目標の演算秒（最高速ならINF）]
# }
func target() -> float:
	_mutex.lock()
	var value: float = INF if _fast else _target
	_mutex.unlock()
	return value


# {
#   責務: [is_fast: 最高速に切り替わったかを返します]
#   処理: [1: 排他して印を読む]
#   引数: []
#   戻り値: [bool: 最高速ならtrue]
# }
func is_fast() -> bool:
	_mutex.lock()
	var value: bool = _fast
	_mutex.unlock()
	return value


# {
#   責務: [request_stop: 計算スレッドへ中止を要求します（待ちません）]
#   処理: [1: 排他して中止の印を立てる]
#   引数: []
#   戻り値: [void]
# }
func request_stop() -> void:
	_mutex.lock()
	_stop = true
	_mutex.unlock()


# {
#   責務: [is_stopped: 中止が要求されたかを返します（計算スレッドから呼びます）]
#   処理: [1: 排他して印を読む]
#   引数: []
#   戻り値: [bool: 要求されていればtrue]
# }
func is_stopped() -> bool:
	_mutex.lock()
	var value: bool = _stop
	_mutex.unlock()
	return value
