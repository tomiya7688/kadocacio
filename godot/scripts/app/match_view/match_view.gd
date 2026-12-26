# {
#   責務: [GodotMatchView: 3Dの観戦画面を組み立て、進行の操作を中継し、毎フレーム状態を読んで表示します（演算はしません）]
#   フィールド: [session: 開始済みの試合（画面をツリーへ入れる前に設定）; playback: 実時間からSTEPを決める進行役; stage: 3Dの試合場; hud: 表示と操作; frame: 直近の読み取り値]
# }
class_name GodotMatchView
extends Control

signal back_requested

const ZOOM_OUT_KEYS: Array[int] = [KEY_MINUS, KEY_KP_SUBTRACT, KEY_BRACKETLEFT]
const ZOOM_IN_KEYS: Array[int] = [KEY_EQUAL, KEY_KP_ADD, KEY_BRACKETRIGHT]

var session: MatchViewSession
var playback: MatchPlayback
var stage: MatchStage
var hud: MatchHud
var frame: MatchFrame


# {
#   責務: [_ready: 試合場と表示を作り、最初の状態を映します]
#   処理: [1: 試合が無ければ理由を表示します; 2: 3Dの画面と進行役を作ります; 3: 操作を接続します]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	hud = MatchHud.new()
	if session == null or session.kernel == null:
		add_child(hud)
		hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		hud.back_pressed.connect(back_requested.emit)
		hud.show_result("試合を開始できません: " + ("試合がありません" if session == null else session.error))
		return
	var container: SubViewportContainer = SubViewportContainer.new()
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(container)
	container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var viewport: SubViewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_2X
	container.add_child(viewport)
	stage = MatchStage.new()
	viewport.add_child(stage)
	stage.setup(MatchTeamColors.from_choices(session.home_choice, session.away_choice))
	add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.set_names(session.home_choice["name"] as String, session.away_choice["name"] as String)
	hud.pause_pressed.connect(toggle_pause)
	hud.speed_selected.connect(set_speed)
	hud.zoom_requested.connect(change_zoom)
	hud.back_pressed.connect(back_requested.emit)
	playback = MatchPlayback.new(session.kernel)
	refresh(0.0)


# {
#   責務: [_process: 表示中だけ実時間を進行役へ渡し、状態を映します]
#   処理: [1: 設定画面などで隠れている間は進めません; 2: 進めて表示を更新します]
#   引数: [delta: 経過秒]
#   戻り値: [void]
# }
func _process(delta: float) -> void:
	if playback == null or not is_visible_in_tree():
		return
	playback.advance(delta)
	refresh(delta)


# {
#   責務: [refresh: 現在の状態を読み取り、3Dと表示へ反映します]
#   処理: [1: 状態を読み取ります; 2: 試合場と表示へ渡します; 3: 進行が拒否されていれば理由を表示します]
#   引数: [delta: カメラ追従に使う経過秒]
#   戻り値: [void]
# }
func refresh(delta: float) -> void:
	frame = MatchFrameReader.read(session.kernel)
	stage.show_frame(frame, delta)
	hud.show_frame(frame, stage.follow.zoom())
	if not playback.error.is_empty():
		hud.show_result("試合の進行を停止しました: " + playback.error)


# {
#   責務: [toggle_pause: 一時停止と再開を切り替えます]
#   処理: [1: 結果表示中でなければ切り替えて表示を更新します]
#   引数: []
#   戻り値: [void]
# }
func toggle_pause() -> void:
	if playback != null and not hud.result_panel.visible:
		playback.set_paused(not session.kernel.is_paused())
		refresh(0.0)


# {
#   責務: [set_speed: 再生速度を変えて表示を合わせます]
#   処理: [1: 進行役へ送り、表示を更新します]
#   引数: [value: 速度の倍率]
#   戻り値: [void]
# }
func set_speed(value: int) -> void:
	if playback != null and not hud.result_panel.visible:
		playback.set_speed(value)
		refresh(0.0)


# {
#   責務: [change_zoom: ズームを一段変えます]
#   処理: [1: 追従カメラへ段数を渡して表示を更新します]
#   引数: [step: 段数（正で拡大）]
#   戻り値: [void]
# }
func change_zoom(step: int) -> void:
	if stage != null:
		stage.follow.change_zoom(step)
		refresh(0.0)


# {
#   責務: [focus_start: 画面を開いた時のフォーカスを置きます]
#   処理: [1: 結果表示中なら戻るボタン、それ以外は一時停止ボタンへ移します]
#   引数: []
#   戻り値: [void]
# }
func focus_start() -> void:
	(hud.result_back_button if hud.result_panel.visible else hud.pause_button).grab_focus()


# {
#   責務: [_unhandled_key_input: 停止・速度・ズームのキー操作を扱います]
#   処理: [1: 表示中の押下だけを扱います; 2: P・数字1〜6・-と=を各操作へ振り分けます]
#   引数: [event: 入力イベント]
#   戻り値: [void: 扱った入力は消費します]
# }
func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey or not event.is_pressed() or event.is_echo():
		return
	var key: int = (event as InputEventKey).keycode
	var speeds: Array = MatchProtocol.values()["speeds"] as Array
	if key == KEY_P:
		toggle_pause()
	elif key >= KEY_1 and key < KEY_1 + speeds.size():
		set_speed(int(speeds[key - KEY_1] as float))
	elif ZOOM_OUT_KEYS.has(key):
		change_zoom(-1)
	elif ZOOM_IN_KEYS.has(key):
		change_zoom(1)
	else:
		return
	get_viewport().set_input_as_handled()
