# {
#   責務: [ReplayView: 記録の出来事を、場面（球と選手の位置）と文つきで順に見せるダイジェストの画面です（試合を再実行しません）]
#   フィールド: [closed: 閉じる操作（Escか閉じるボタン）の信号; _player: 記録を送る再生器; _pitch: 場面を描く部品; _title: 出来事の文; _progress: 何件目かの表示; _speed_buttons: 速さの選択ボタン; _play: 再生と一時停止のボタン; _playing: 自動で送っているか]
#   補足: [キー: 左右で前後の出来事、上下で速さ、Spaceで再生と一時停止、Escで閉じる。再生の状態（試合のキャンペーンの状態）は変えません]
# }
class_name ReplayView
extends Control

signal closed

var _player: ReplayPlayer = null
var _pitch: ReplayPitch = null
var _legend: Label = null
var _title: Label = null
var _progress: Label = null
var _speed_buttons: Array[Button] = []
var _play: Button = null
var _playing: bool = true
var _status: Label = null
# 今の速さの添字です（再生器を作る前でも選択を保つため、画面で持ちます）。
var _speed: int = 1


# {
#   責務: [_ready: 画面の部品（文・場面・件数・速さ・前後・再生・閉じる）を作ります]
#   処理: [1: 見出しと文を作る; 2: 場面の部品を広く取る; 3: 操作のボタンを一列に並べ、速さは0.5・1・2・4の4つ]
#   引数: []
#   戻り値: [void: 子の部品を作ります]
# }
func _ready() -> void:
	var column: VBoxContainer = UiLayout.page(self, "ダイジェスト / VTR")
	column.add_theme_constant_override("separation", 8)
	_title = UiLayout.label("", 24)
	column.add_child(_title)
	# 赤と青がどのチームかを示す表示です（ピッチの色と名前の対応）。
	_legend = UiLayout.label("", 16)
	column.add_child(_legend)
	_pitch = ReplayPitch.new()
	_pitch.custom_minimum_size = Vector2(0, 200)
	_pitch.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_pitch)
	_progress = UiLayout.label("", 16)
	column.add_child(_progress)
	_status = UiLayout.label("", 16)
	column.add_child(_status)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	column.add_child(row)
	var previous: Button = UiLayout.button("前へ")
	previous.pressed.connect(_step.bind(-1))
	row.add_child(previous)
	_play = UiLayout.button("一時停止")
	_play.pressed.connect(_toggle)
	row.add_child(_play)
	var next: Button = UiLayout.button("次へ")
	next.pressed.connect(_step.bind(1))
	row.add_child(next)
	for index: int in ReplayPlayer.SPEEDS.size():
		var speed: float = ReplayPlayer.SPEEDS[index] as float
		var button: Button = UiLayout.button(("%s倍" % ("%d" % int(speed) if speed == floorf(speed) else "%.1f" % speed)))
		# 選んでいる速さは押下状態で示します（押せなくするのではなく、選択中を明るく見せる）。
		button.toggle_mode = true
		button.pressed.connect(_set_speed.bind(index))
		row.add_child(button)
		_speed_buttons.append(button)
	var close: Button = UiLayout.button("閉じる（Esc）")
	close.pressed.connect(closed.emit)
	row.add_child(close)
	_set_speed(1)


# {
#   責務: [show_record: 記録の出来事を先頭か指定の出来事から見せ始めます]
#   処理: [1: 記録を送る再生器を作る; 2: 指定の出来事を選ぶ; 3: 表示を更新する]
#   引数: [record: 読み直した試合の記録; start: 最初に見せる出来事の添字]
#   戻り値: [void: 表示を更新します]
#   副作用: [再生器を作り直します（記録は変えません）]
# }
func show_record(record: MatchReplayRecord, start: int = 0) -> void:
	_player = ReplayPlayer.new(record)
	_legend.text = _legend_text(record)
	_player.select(clampi(start, 0, maxi(record.timeline.size() - 1, 0)))
	_playing = true
	# 開き直した時も、ボタンの文字と速さの選択は今の状態（再生中・選んだ速さ）に合わせます。
	_play.text = "一時停止"
	_set_speed(_speed)


# {
#   責務: [_legend_text: 赤（ホーム）と青（アウェイ）のチーム名の対応の文を作ります]
#   処理: [1: 両チームの略称（無ければ名前）を取る; 2: 「赤 ホーム ／ 青 アウェイ」の形にする]
#   引数: [record: 記録]
#   戻り値: [String: 対応の文。チームが2つ無ければ空文字]
# }
static func _legend_text(record: MatchReplayRecord) -> String:
	if record.teams.size() < 2:
		return ""
	var home: Dictionary = record.teams[0] as Dictionary
	var away: Dictionary = record.teams[1] as Dictionary
	return "赤 %s ／ 青 %s" % [str(home.get("short", home.get("name", ""))), str(away.get("short", away.get("name", "")))]


# {
#   責務: [_focus_of: 得点の場面で輪を付ける選手（チームの側と背番号）を返します]
#   処理: [1: 得点以外や得点者が無ければ側 -1 を返す; 2: 得点者のIDから背番号を引く; 3: 得点のチームの側を決める]
#   引数: [record: 記録; event: 今の出来事（無ければ null）]
#   戻り値: [Array: [側（0がホーム・1がアウェイ・-1は無し）, 背番号（-1は無し）]]
# }
static func _focus_of(record: MatchReplayRecord, event: MatchTimelineEvent) -> Array:
	if record == null or event == null or event.event_type != "goal" or event.player_ids.is_empty():
		return [-1, -1]
	var number: int = record.player_numbers.get(event.player_ids[0], -1) as int
	var side: int = 0 if record.teams.size() > 0 and str((record.teams[0] as Dictionary).get("id", "")) == event.team_id else 1
	return [side, number]


# {
#   責務: [jump_to_scene_end: 今の出来事の場面の最後の枠へ移します（得点の瞬間を確かめる時に使います）]
#   処理: [1: 再生器が無ければ何もしない; 2: 再生器の位置を場面の末尾にする; 3: 表示を更新する]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func jump_to_scene_end() -> void:
	if _player == null:
		return
	_player.seek_scene_end()
	_refresh()


# {
#   責務: [_process: 再生中は場面の位置を進め、終わった出来事は次へ送ります]
#   処理: [1: 再生中でなければ何もしない; 2: 実時間で再生器を進める; 3: 出来事の終わりなら次へ送り、最後なら止める; 4: 表示を更新する]
#   引数: [delta: 前の描画からの実時間の秒]
#   戻り値: [void: 表示を更新します]
# }
func _process(delta: float) -> void:
	# 隠れている時は再生も進めません（閉じた画面が裏で進まないように）。
	if _player == null or not _playing or not is_visible_in_tree():
		return
	_player.advance(delta)
	if _player.is_at_end() and not _player.next_event():
		# 最後の出来事まで見たら止め、ボタンの文字を戻します。
		_playing = false
		_play.text = "再生"
	_refresh()


# {
#   責務: [_unhandled_key_input: キーで前後・速さ・再生・閉じるを操作します]
#   処理: [1: 左右・上下・Space・Escの対応を見る; 2: 対応する操作を行う; 3: 行った時は入力を使い切る]
#   引数: [event: 入力]
#   戻り値: [void: 操作を行います]
# }
func _unhandled_key_input(event: InputEvent) -> void:
	# 隠れている画面はキーを受け付けません（下の画面の操作を奪わないように）。
	if not is_visible_in_tree() or not (event is InputEventKey) or not (event as InputEventKey).pressed or (event as InputEventKey).echo:
		return
	var key: int = (event as InputEventKey).keycode
	if key == KEY_LEFT:
		_step(-1)
	elif key == KEY_RIGHT:
		_step(1)
	elif key == KEY_UP:
		_set_speed(mini(ReplayPlayer.SPEEDS.size() - 1, _speed_index() + 1))
	elif key == KEY_DOWN:
		_set_speed(maxi(0, _speed_index() - 1))
	elif key == KEY_SPACE:
		_toggle()
	elif key == KEY_ESCAPE:
		closed.emit()
	else:
		return
	get_viewport().set_input_as_handled()


# {
#   責務: [_step: 前か次の出来事へ移ります（端では止まります）]
#   処理: [1: 再生器が無ければ何もしない; 2: 方向に応じて選ぶ; 3: 表示を更新する]
#   引数: [direction: -1で前、1で次]
#   戻り値: [void: 表示を更新します]
# }
func _step(direction: int) -> void:
	if _player == null:
		return
	if direction < 0:
		_player.prev_event()
	else:
		_player.next_event()
	_refresh()


# {
#   責務: [_toggle: 再生と一時停止を切り替えます]
#   処理: [1: 再生中なら止め、止まっていれば動かす（最後の出来事なら先頭から）]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func _toggle() -> void:
	if _player == null:
		return
	_playing = not _playing
	if _playing and _player.event_index() == _player.record.timeline.size() - 1 and _player.is_at_end():
		_player.select(0)
	_play.text = "一時停止" if _playing else "再生"


# {
#   責務: [_set_speed: 速さを選択肢の添字で変え、選んだボタンを押したままに見せます]
#   処理: [1: 再生器の速さを変える; 2: 選んだボタンを無効にして他を有効にする]
#   引数: [index: ReplayPlayer.SPEEDS の添字]
#   戻り値: [void: 表示を更新します]
# }
func _set_speed(index: int) -> void:
	_speed = index
	if _player != null:
		_player.set_speed_index(index)
	for position: int in _speed_buttons.size():
		_speed_buttons[position].button_pressed = position == index
	_refresh()


# {
#   責務: [_speed_index: 今の速さの添字を返します]
#   処理: [1: 保持している添字を返す]
#   引数: []
#   戻り値: [int: 速さの添字]
# }
func _speed_index() -> int:
	return _speed


# {
#   責務: [_refresh: 文・場面・件数を今の出来事に合わせて表示します]
#   処理: [1: 再生器が無ければ案内だけ出す; 2: 文を出す; 3: 場面を渡す; 4: 何件目かを出す]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func _refresh() -> void:
	if _player == null or _player.current_event() == null:
		_title.text = "記録された出来事がありません"
		_pitch.set_frame(PackedFloat32Array())
		_progress.text = ""
		return
	_title.text = _player.text()
	_pitch.set_frame(_player.current_frame())
	var focus: Array = _focus_of(_player.record, _player.current_event())
	_pitch.set_focus(focus[0] as int, focus[1] as int)
	_progress.text = "%d / %d件目　%d分" % [_player.event_index() + 1, _player.record.timeline.size(), floori(_player.current_event().match_time / 60.0)]
	var speed: float = ReplayPlayer.SPEEDS[_speed] as float
	var speed_text: String = "%d" % int(speed) if speed == floorf(speed) else "%.1f" % speed
	_status.text = "%s　速さ %s倍" % ["再生中" if _playing else "一時停止中", speed_text]
