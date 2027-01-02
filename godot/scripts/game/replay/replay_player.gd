# {
#   責務: [ReplayPlayer: 保存された試合の記録だけを使い、出来事の前後と順番を送り・戻し・速度つきで表示用の場面を返します（試合を再実行しません）]
#   フィールド: [record: 表示する試合の記録; SPEEDS: 選べる速さ（0.5・1・2・4）; FRAME_SECONDS: 1倍速で一場面を出す実時間の秒; TEXT_HOLD_SECONDS: 場面の無い出来事を文だけで見せる秒; _event_index: 今の出来事の添字; _frame_cursor: 今の出来事の場面の位置（小数を含む）; _speed_index: 今の速さの添字; _hold: 文だけの出来事を見せた時間]
#   補足: [試合核・試合状態には触れません。再生しても試合のキャンペーンの状態は変わりません。場面が無い出来事は文だけを返します]
# }
class_name ReplayPlayer
extends RefCounted

const SPEEDS: Array[float] = [0.5, 1.0, 2.0, 4.0]
const FRAME_SECONDS: float = 0.25
# 場面の無い出来事を文だけで見せる時間（1倍速の実時間の秒）です。
const TEXT_HOLD_SECONDS: float = 2.0

var record: MatchReplayRecord = null
var _event_index: int = 0
var _frame_cursor: float = 0.0
var _speed_index: int = 1
var _hold: float = 0.0


# {
#   責務: [_init: 表示する記録を受け取ります]
#   処理: [1: 記録を保持する; 2: 出来事の添字と場面の位置を先頭にする]
#   引数: [source: 読み直した試合の記録]
#   戻り値: [void: 再生の状態を作ります]
# }
func _init(source: MatchReplayRecord) -> void:
	record = source


# {
#   責務: [current_event: 今の出来事を返します]
#   処理: [1: 出来事が無ければ null; 2: 今の添字の出来事を返す]
#   引数: []
#   戻り値: [MatchTimelineEvent: 今の出来事（無ければ null）]
# }
func current_event() -> MatchTimelineEvent:
	if record == null or record.timeline.is_empty():
		return null
	return record.timeline[_event_index]


# {
#   責務: [event_index: 今の出来事の添字を返します]
#   処理: [1: 添字を返す]
#   引数: []
#   戻り値: [int: 今の出来事の添字（0始まり）]
# }
func event_index() -> int:
	return _event_index


# {
#   責務: [select: 出来事を添字で選びます（範囲外は選べません）]
#   処理: [1: 添字が範囲内か確かめる; 2: 場面の位置を先頭へ戻して添字を変える]
#   引数: [index: 選ぶ出来事の添字]
#   戻り値: [bool: 選べたらtrue]
#   副作用: [今の出来事と場面の位置を変えます]
# }
func select(index: int) -> bool:
	if record == null or index < 0 or index >= record.timeline.size():
		return false
	_event_index = index
	_frame_cursor = 0.0
	_hold = 0.0
	return true


# {
#   責務: [next_event: 次の出来事へ進みます（最後なら止まる）]
#   処理: [1: 次の添字へ選ぶ; 2: 最後なら何もしない]
#   引数: []
#   戻り値: [bool: 進めたらtrue]
# }
func next_event() -> bool:
	return select(_event_index + 1)


# {
#   責務: [prev_event: 前の出来事へ戻ります（先頭なら止まる）]
#   処理: [1: 前の添字へ選ぶ; 2: 先頭なら何もしない]
#   引数: []
#   戻り値: [bool: 戻れたらtrue]
# }
func prev_event() -> bool:
	return select(_event_index - 1)


# {
#   責務: [set_speed_index: 速さを選択肢の添字で変えます]
#   処理: [1: 添字が範囲内か確かめる; 2: 添字を変える]
#   引数: [index: SPEEDS の添字]
#   戻り値: [bool: 変えられたらtrue]
#   副作用: [再生の速さを変えます]
# }
func set_speed_index(index: int) -> bool:
	if index < 0 or index >= SPEEDS.size():
		return false
	_speed_index = index
	return true


# {
#   責務: [speed: 今の速さ（倍率）を返します]
#   処理: [1: 添字から倍率を返す]
#   引数: []
#   戻り値: [float: 倍率（0.5・1・2・4のいずれか）]
# }
func speed() -> float:
	return SPEEDS[_speed_index]


# {
#   責務: [advance: 実時間に応じて今の出来事の場面の位置を進めます（場面の末尾で止まります）]
#   処理: [1: 実時間と速さから場面の進みを求める; 2: 場面の末尾を超えないようにする]
#   引数: [real_dt: 実時間の秒（負や非有限は無視）]
#   戻り値: [void: 場面の位置を変えます]
# }
func advance(real_dt: float) -> void:
	if not is_finite(real_dt) or real_dt < 0.0:
		return
	var frames: Array = record.frames_for(current_event()) if current_event() != null else []
	if frames.is_empty():
		_hold += real_dt * speed()
		return
	_frame_cursor = minf(_frame_cursor + real_dt * speed() / FRAME_SECONDS, float(frames.size() - 1))


# {
#   責務: [is_at_end: 今の出来事の再生が終わったか（場面の末尾か、文だけの出来事の表示時間が過ぎたか）を返します]
#   処理: [1: 出来事が無ければ真; 2: 場面があれば末尾の位置かを見る; 3: 場面が無ければ文の表示時間を過ぎたかを見る]
#   引数: []
#   戻り値: [bool: 終わったらtrue]
# }
func is_at_end() -> bool:
	var event: MatchTimelineEvent = current_event()
	if event == null:
		return true
	var frames: Array = record.frames_for(event)
	if frames.is_empty():
		return _hold >= TEXT_HOLD_SECONDS
	return _frame_cursor >= float(frames.size() - 1)


# {
#   責務: [current_frame: 今の場面の数値を返します（場面が無い出来事は空）]
#   処理: [1: 場面の列を取る; 2: 位置を整数にして範囲内の場面を返す]
#   引数: []
#   戻り値: [PackedFloat32Array: 今の場面の数値（無ければ空）]
# }
func current_frame() -> PackedFloat32Array:
	var event: MatchTimelineEvent = current_event()
	if event == null:
		return PackedFloat32Array()
	var frames: Array = record.frames_for(event)
	if frames.is_empty():
		return PackedFloat32Array()
	return frames[clampi(floori(_frame_cursor), 0, frames.size() - 1)] as PackedFloat32Array


# {
#   責務: [text: 今の出来事の文を返します（場面が無くても表示できます）]
#   処理: [1: 出来事が無ければ空; 2: 記録の名前の辞書を合わせて文を作る]
#   引数: []
#   戻り値: [String: 日本語の一行の文]
# }
func text() -> String:
	var event: MatchTimelineEvent = current_event()
	if event == null:
		return ""
	return event.text(_names())


# {
#   責務: [_names: 選手IDとチームIDから表示名の辞書を作ります]
#   処理: [1: 選手の名前を入れる; 2: チームの略称を入れる]
#   引数: []
#   戻り値: [Dictionary: IDから表示名への辞書]
# }
func _names() -> Dictionary:
	var names: Dictionary = record.player_names.duplicate()
	for key: Variant in record.team_names.keys():
		names[key] = record.team_names[key]
	return names


# {
#   責務: [seek_scene_end: 今の出来事の場面の最後の枠へ位置を移します（得点の瞬間を見せる時に使います）]
#   処理: [1: 出来事が無ければ何もしない; 2: 場面があれば末尾の枠の位置にする]
#   引数: []
#   戻り値: [void: 位置を変えます（記録と試合は変えません）]
# }
func seek_scene_end() -> void:
	var event: MatchTimelineEvent = current_event()
	if event == null:
		return
	var frames: Array = record.frames_for(event)
	if not frames.is_empty():
		_frame_cursor = float(frames.size() - 1)
