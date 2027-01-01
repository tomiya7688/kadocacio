# {
#   責務: [WorkerChildSession: 計算用の仕事の基底です。受け取った行を処理し、結果や途中経過を送り出す箱を持ちます（仕事の種類ごとに継承します）]
#   フィールド: [_outbox: 親へ送る行（種類と中身の辞書）の待ち行列]
#   処理: [1: accept で親からの行を受け取る; 2: work で1回分の計算を進める; 3: take_outbox で送る行を取り出す]
#   補足: [この基底は仕事を持たず、各メソッドは既定の動きだけをします。試合の仕事は LeagueMatchChildSession が継承します]
# }
class_name WorkerChildSession
extends RefCounted

var _outbox: Array = []


# {
#   責務: [accept: 親からの1件（種類と中身）を処理します（既定では何もしません）]
#   処理: [1: 継承先で種類ごとに分岐する]
#   引数: [message: {"type": 種類, "payload": 中身}]
#   戻り値: [void]
# }
func accept(_message: Dictionary) -> void:
	pass


# {
#   責務: [work: 1回分の計算を進めます（既定では何もしません）]
#   処理: [1: 継承先で進める]
#   引数: []
#   戻り値: [bool: 何かを進めた時はtrue。進めなかった時は呼び出し側が少し待ちます]
# }
func work() -> bool:
	return false


# {
#   責務: [is_idle: 仕事が無く、新しい仕事を待っているかを返します]
#   処理: [1: 既定では待機中とする]
#   引数: []
#   戻り値: [bool: 待機中ならtrue]
# }
func is_idle() -> bool:
	return true


# {
#   責務: [emit_message: 親へ送る1件を待ち行列へ入れます]
#   処理: [1: 種類と中身を辞書にして追加する]
#   引数: [message_type: 種類; payload: 中身]
#   戻り値: [void]
# }
func emit_message(message_type: String, payload: Variant) -> void:
	_outbox.append({"type": message_type, "payload": payload})


# {
#   責務: [take_outbox: 待ち行列に溜まった送信分を取り出して空にします]
#   処理: [1: 複製を返す; 2: 待ち行列を空にする]
#   引数: []
#   戻り値: [Array: {"type", "payload"} の辞書の配列]
# }
func take_outbox() -> Array:
	var taken: Array = _outbox.duplicate()
	_outbox.clear()
	return taken
