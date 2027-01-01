# {
#   責務: [WorkerFunctionSession: 計算用プロセスで、1件の仕事を関数1つで計算して結果を返す汎用の仕事です。親から求められた時だけ1件ずつ受け取ります]
#   フィールド: [_function: 1件の仕事の辞書を受けて結果の辞書を返す関数; _queue: 親から受け取った封筒の待ち行列; _wanted: 仕事を求めた後で、まだ受け取っていない印; _cancelled: 中止を受けた印]
#   処理: [1: accept で封筒（jobs）を待ち行列へ入れる、中止なら空にする; 2: work で先頭を1件計算して結果を送る、無ければ want を1回送る; 3: is_idle で待ち行列が空かを返す]
#   補足: [親は want の後にだけ jobs を送るため、子は仕事を1件ずつ受け取ります。中止を受けると残りは計算せず、計算中の1件だけは終えてから結果を送ります（親は中止後の結果を捨てます）]
# }
class_name WorkerFunctionSession
extends WorkerChildSession

const JOBS_TYPE: String = "jobs"
const CANCEL_TYPE: String = "cancel"
const WANT_TYPE: String = "want"
const RESULT_TYPE: String = "result"

var _function: Callable = Callable()
var _queue: Array = []
var _wanted: bool = false
var _cancelled: bool = false


# {
#   責務: [_init: 1件の仕事を計算する関数を受け取ります]
#   処理: [1: 関数を覚える]
#   引数: [function: 仕事の辞書を受けて結果の辞書を返す関数]
#   戻り値: [void（コンストラクタ）]
# }
func _init(function: Callable = Callable()) -> void:
	_function = function


# {
#   責務: [accept: 親からの1件（jobs か cancel）を処理します]
#   処理: [1: jobs なら封筒を待ち行列の後ろへ入れる; 2: cancel なら中止の印を立てて待ち行列を空にする]
#   引数: [message: {"type": 種類, "payload": 中身}]
#   戻り値: [void]
# }
func accept(message: Dictionary) -> void:
	var payload: Variant = message["payload"]
	match str(message["type"]):
		JOBS_TYPE:
			if not _cancelled:
				for envelope_value: Variant in payload as Array:
					_queue.append(envelope_value)
		CANCEL_TYPE:
			_cancelled = true
			_queue.clear()


# {
#   責務: [work: 待ち行列の先頭の仕事を1件計算し、結果を親へ送ります。仕事が無ければ want を1回送ります]
#   処理: [1: 中止なら何もしない; 2: 仕事が無ければ、まだ求めていない時だけ want を送る; 3: 先頭の封筒を取り出して関数で計算する; 4: 封筒の番号と結果を result として送る]
#   引数: []
#   戻り値: [bool: 何かを進めた時はtrue]
# }
func work() -> bool:
	if _cancelled:
		return false
	if _queue.is_empty():
		if not _wanted:
			_wanted = true
			emit_message(WANT_TYPE, null)
			return true
		return false
	_wanted = false
	var envelope: Dictionary = _queue.pop_front() as Dictionary
	var result: Dictionary = _function.call(envelope["job"] as Dictionary) as Dictionary
	emit_message(RESULT_TYPE, {"fixture_id": envelope["fixture_id"], "index": envelope["index"], "result": result})
	return true


# {
#   責務: [is_idle: 待ち行列が空で、計算中の仕事が無いかを返します]
#   処理: [1: 待ち行列が空かを返す]
#   引数: []
#   戻り値: [bool: 空ならtrue]
# }
func is_idle() -> bool:
	return _queue.is_empty()
