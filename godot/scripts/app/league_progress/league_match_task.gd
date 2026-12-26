# {
#   責務: [LeagueMatchTask: 1試合の計算を裏の1スレッドで行い、中止の要求と結果の受け渡しを受け持ちます]
#   フィールド: [_thread: 計算中のスレッド; _mutex: 中止フラグの排他; _stop: 中止が要求されたか]
#   補足: [計算へは入力の複製を渡します。結果はjoinの戻り値で受け取り、スレッド側から主スレッドは呼びません]
# }
class_name LeagueMatchTask
extends RefCounted

var _thread: Thread = null
var _mutex: Mutex = Mutex.new()
var _stop: bool = false


# {
#   責務: [start: 入力を複製して、裏のスレッドで1試合の計算を始めます]
#   処理: [1: 静的な値の遅延読込をスレッドより先に済ませます; 2: 試合とチームを深く複製して計算関数へ結び付けます; 3: スレッドを起動します]
#   引数: [play: 計算関数（fixture・home・away・should_stopを受けて結果の辞書を返す）; fixture: 試合辞書; home: ホームの選択データ; away: アウェイの選択データ]
#   戻り値: [bool: 起動できればtrue]
# }
func start(play: Callable, fixture: Dictionary, home: Dictionary, away: Dictionary) -> bool:
	MatchProtocol.values()
	_thread = Thread.new()
	var status: Error = _thread.start(play.bind(fixture.duplicate(true), home.duplicate(true), away.duplicate(true), should_stop))
	if status != OK:
		_thread = null
		return false
	return true


# {
#   責務: [is_running: スレッドがまだ計算中かを返します]
#   処理: [1: 起動済みで生きているかを調べます]
#   引数: []
#   戻り値: [bool: 計算中ならtrue]
# }
func is_running() -> bool:
	return _thread != null and _thread.is_alive()


# {
#   責務: [request_stop: 計算に中止を要求します（待ちません）]
#   処理: [1: 排他して中止フラグを立てます]
#   引数: []
#   戻り値: [void]
# }
func request_stop() -> void:
	_mutex.lock()
	_stop = true
	_mutex.unlock()


# {
#   責務: [should_stop: 中止が要求されたかを返します（計算スレッドから呼びます）]
#   処理: [1: 排他してフラグを読みます]
#   引数: []
#   戻り値: [bool: 要求されていればtrue]
# }
func should_stop() -> bool:
	_mutex.lock()
	var stop: bool = _stop
	_mutex.unlock()
	return stop


# {
#   責務: [join: スレッドを待ち合わせて、結果を受け取ります]
#   処理: [1: 起動していなければ空にします; 2: 待ち合わせて、辞書でなければ（計算の異常終了）空にします]
#   引数: []
#   戻り値: [Dictionary: 計算の結果（得られなければ空）]
# }
func join() -> Dictionary:
	if _thread == null:
		return {}
	var result: Variant = _thread.wait_to_finish()
	_thread = null
	return result as Dictionary if result is Dictionary else {}
