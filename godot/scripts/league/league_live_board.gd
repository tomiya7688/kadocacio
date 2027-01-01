# {
#   責務: [LeagueLiveBoard: 計算スレッドの現在の得点・時間と、完了した結果の受け渡し箱を排他して持ちます]
#   フィールド: [_mutex: 排他; _order: 会場（試合ID）の追加順; _statuses: 試合IDから速報の辞書; _outbox: 完了した結果の封筒の待ち行列]
#   補足: [計算スレッドは書くだけ、主スレッドは読んで記録します。主スレッドは速報を複製して受け取るため、表示中も計算は止まりません]
# }
class_name LeagueLiveBoard
extends RefCounted

var _mutex: Mutex = Mutex.new()
var _order: Array[String] = []
var _statuses: Dictionary = {}
var _outbox: Array = []


# {
#   責務: [seed: 会場の初期の速報（会場名・リーグ名など）を登録します（計算を始める前に主スレッドが呼びます）]
#   処理: [1: 排他する; 2: 未登録の試合IDは順番に加える; 3: 辞書を複製して保存する]
#   引数: [status: fixture_idを含む速報の辞書]
#   戻り値: [void]
# }
func seed(status: Dictionary) -> void:
	var fixture_id: String = str(status.get("fixture_id", ""))
	_mutex.lock()
	if not _statuses.has(fixture_id):
		_order.append(fixture_id)
	_statuses[fixture_id] = status.duplicate(true)
	_mutex.unlock()


# {
#   責務: [publish: 計算スレッドの現在の得点・時間を速報へ反映します（計算スレッドから呼びます）]
#   処理: [1: 排他する; 2: 既存の会場情報へ新しい値を上書きする; 3: 未登録なら追加する]
#   引数: [status: fixture_idと得点・時間・状態の辞書]
#   戻り値: [void]
# }
func publish(status: Dictionary) -> void:
	var fixture_id: String = str(status.get("fixture_id", ""))
	_mutex.lock()
	if not _statuses.has(fixture_id):
		_order.append(fixture_id)
		_statuses[fixture_id] = {}
	(_statuses[fixture_id] as Dictionary).merge(status.duplicate(true), true)
	_mutex.unlock()


# {
#   責務: [push_result: 完了した結果の封筒を受け渡し箱へ入れます（計算スレッドから呼びます）]
#   処理: [1: 排他する; 2: 封筒の複製を末尾へ加える]
#   引数: [envelope: fixture_id・label・resultを含む封筒]
#   戻り値: [void]
# }
func push_result(envelope: Dictionary) -> void:
	_mutex.lock()
	_outbox.append(envelope.duplicate(true))
	_mutex.unlock()


# {
#   責務: [drain_results: 受け渡し箱の封筒をすべて取り出します（主スレッドから呼びます）]
#   処理: [1: 排他して中身を複製し、箱を空にする]
#   引数: []
#   戻り値: [Array: 取り出した封筒の配列（到着順）]
# }
func drain_results() -> Array:
	_mutex.lock()
	var taken: Array = _outbox.duplicate(true)
	_outbox.clear()
	_mutex.unlock()
	return taken


# {
#   責務: [statuses: 会場の速報を追加順の複製で返します（表示用。読取元を変えません）]
#   処理: [1: 排他して順に複製を作る]
#   引数: []
#   戻り値: [Array: 速報の辞書の配列]
# }
func statuses() -> Array:
	_mutex.lock()
	var rows: Array = []
	for fixture_id: String in _order:
		rows.append((_statuses[fixture_id] as Dictionary).duplicate(true))
	_mutex.unlock()
	return rows
