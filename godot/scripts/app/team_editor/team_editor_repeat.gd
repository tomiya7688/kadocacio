# {
#   責務: [TeamEditorRepeat: 増減ボタンを押し続けた時に、Python版と同じ間隔（最初の待ち0.38秒、1.6秒までは0.070秒ごと、その後は0.035秒ごと）で増減を繰り返します]
#   フィールド: [_button: 見張る増減ボタン; _step: 1回増減する関数; _can_step: まだ範囲内なら true を返す関数; _active: 押し続けの途中か; _elapsed: 押してからの経過秒; _carry: 次の増減までに溜まった秒]
#   補足: [1回押しの増減はボタン自身の押下で行います。この部品は押し続けた時の追加分だけを受け持ちます]
# }
class_name TeamEditorRepeat
extends Node

const INITIAL_DELAY: float = 0.38
const FAST_AFTER: float = 1.6
const SLOW_INTERVAL: float = 0.070
const FAST_INTERVAL: float = 0.035
# 1回の進みで増減する最大回数です。Python版と同じ16回に抑えます。
const MAX_REPEATS_PER_CALL: int = 16
# 1フレームで進める秒の上限です。一時的な止まりで一度に多く増えないよう抑えます。
const MAX_FRAME_DELTA: float = 0.05

var _button: Button
var _step: Callable = Callable()
var _can_step: Callable = Callable()
var _active: bool = false
var _elapsed: float = 0.0
var _carry: float = 0.0


# {
#   責務: [attach: 増減ボタンに押し続けた時の繰返しを付けます]
#   処理: [1: 繰返しの部品を作ってボタンの子にします; 2: 左ボタンの押下で始め、離す・フォーカス喪失・非表示・削除で止まるよう信号をつなぎます]
#   引数: [button: 増減ボタン; step: 1回増減する関数（戻り値なし）; can_step: まだ範囲内なら true を返す関数]
#   戻り値: [TeamEditorRepeat: 付けた部品（ボタンが持つので保持は不要）]
# }
static func attach(button: Button, step: Callable, can_step: Callable) -> TeamEditorRepeat:
	var repeat: TeamEditorRepeat = TeamEditorRepeat.new()
	repeat._button = button
	repeat._step = step
	repeat._can_step = can_step
	button.add_child(repeat)
	button.gui_input.connect(repeat._on_gui_input)
	button.button_up.connect(repeat.stop)
	button.focus_exited.connect(repeat.stop)
	button.visibility_changed.connect(repeat.stop)
	button.tree_exiting.connect(repeat.stop)
	return repeat


# {
#   責務: [_on_gui_input: 左ボタンの押下で繰返しを始め、離した時に止めます]
#   処理: [1: 左ボタン以外は無視します; 2: 押下なら start、離しなら stop を呼びます]
#   引数: [event: 入力イベント]
#   戻り値: [void: 状態だけを変えます]
# }
func _on_gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton:
		return
	var mouse: InputEventMouseButton = event as InputEventMouseButton
	if mouse.button_index != MOUSE_BUTTON_LEFT:
		return
	if mouse.pressed:
		start()
	else:
		stop()


# {
#   責務: [start: 押し続けの計測を始めます]
#   処理: [1: 無効・非表示のボタンでは始めません; 2: 経過と溜まりを0にして有効にします]
#   引数: []
#   戻り値: [void: 状態だけを変えます]
# }
func start() -> void:
	if _button == null or _button.disabled or not _button.is_visible_in_tree():
		return
	_active = true
	_elapsed = 0.0
	_carry = 0.0


# {
#   責務: [stop: 押し続けの計測を止めて、状態を初期に戻します]
#   処理: [1: 有効フラグを外します; 2: 経過と溜まりを0にします]
#   引数: []
#   戻り値: [void: 状態だけを変えます]
# }
func stop() -> void:
	_active = false
	_elapsed = 0.0
	_carry = 0.0


# {
#   責務: [is_active: 押し続けの繰返しが動いているかを返します]
#   処理: [1: 有効フラグをそのまま返します]
#   引数: []
#   戻り値: [bool: 動いていれば true]
# }
func is_active() -> bool:
	return _active


# {
#   責務: [_process: 実時間の経過を繰返しへ渡します]
#   処理: [1: フレームの経過秒を上限で抑えます; 2: advance に渡します]
#   引数: [delta: 前フレームからの経過秒]
#   戻り値: [void: 増減を行う場合があります]
# }
func _process(delta: float) -> void:
	advance(minf(delta, MAX_FRAME_DELTA))


# {
#   責務: [advance: 押し続けた経過秒を進め、間隔ごとに増減します]
#   処理: [1: 無効・非表示・範囲外なら止めます; 2: 最初の待ちを過ぎたら溜まりを増やします; 3: 間隔ごとに範囲を確かめてから1回増減し、範囲外で止めます]
#   引数: [delta: 進める秒（0以下は0として扱う）]
#   戻り値: [void: 増減を行う場合があります]
# }
func advance(delta: float) -> void:
	if not _active:
		return
	if _button == null or _button.disabled or not _button.is_visible_in_tree():
		stop()
		return
	var step_time: float = maxf(delta, 0.0)
	var previous: float = _elapsed
	_elapsed += step_time
	if _elapsed < INITIAL_DELAY:
		return
	# 待ちを越えた時は、越えた分だけを溜めます。
	_carry += step_time if previous >= INITIAL_DELAY else _elapsed - INITIAL_DELAY
	var interval: float = SLOW_INTERVAL if _elapsed < FAST_AFTER else FAST_INTERVAL
	var repeats: int = 0
	while _active and _carry >= interval and repeats < MAX_REPEATS_PER_CALL:
		_carry -= interval
		if not _can_step.is_valid() or not (_can_step.call() as bool):
			stop()
			return
		_step.call()
		repeats += 1
