# {
#   責務: [GodotMatchView: 3Dの観戦画面を組み立て、進行の操作を中継し、毎フレーム状態を読んで表示します（演算はしません）]
#   フィールド: [session: 開始済みの試合（画面をツリーへ入れる前に設定）; playback: 実時間からSTEPを決める進行役; stage: 3Dの試合場; hud: 表示と操作; frame: 直近の読み取り値; prediction・side・player_list: 予想・右側の観戦欄・選手一覧; _side_before_list: 一覧を開く前の観戦欄の表示（閉じた時に戻します）; _forecast: 開始前に一度だけ求めた予想; _log_sequence: 表示済みの最後のイベント連番]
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
var prediction: MatchPredictionPanel
var side: MatchSidePanel
var player_list: MatchPlayerList
var _side_before_list: bool = true
var _forecast: Dictionary = {}
var _log_sequence: int = 0
var league_session: LeagueProgressSession = null
var other_matches: MatchOtherMatches = null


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
	# 予想は開始前の状態から一度だけ求め、以後は使い回します（試合の進行で変えません）。
	_forecast = MatchFrameReader.read_prediction(session.kernel)
	prediction = MatchPredictionPanel.new()
	hud.add_child(prediction)
	prediction.set_names(session.home_choice["name"] as String, session.away_choice["name"] as String)
	side = MatchSidePanel.new()
	hud.add_child(side)
	side.player_list_pressed.connect(toggle_player_list)
	player_list = MatchPlayerList.new()
	add_child(player_list)
	player_list.close_pressed.connect(toggle_player_list)
	player_list.rank_toggled.connect(_refresh_player_list)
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
#   処理: [1: 結果欄が出ていたかを控える; 2: 状態を読み取り、試合場と表示へ渡します; 3: 進行が拒否されていれば理由を表示します; 4: 結果欄が初めて出た時だけ一覧を閉じ、結果欄の戻るボタンへフォーカスを移します]
#   引数: [delta: カメラ追従に使う経過秒]
#   戻り値: [void]
# }
func refresh(delta: float) -> void:
	var was_result: bool = hud.result_panel.visible
	frame = MatchFrameReader.read(session.kernel)
	if league_session != null:
		# 観戦中は他会場を表の試合の演算秒に合わせ、終わった結果を記録します。
		league_session.watch_tick(frame.simulation_elapsed, frame.phase == "FULLTIME")
		if other_matches != null and other_matches.visible:
			other_matches.refresh_rows(_other_rows())
	stage.show_frame(frame, delta)
	hud.show_frame(frame, stage.follow.zoom())
	_show_panels()
	if not playback.error.is_empty():
		hud.show_result("試合の進行を停止しました: " + playback.error)
	if not was_result and hud.result_panel.visible:
		_close_list_for_result()


# {
#   責務: [_close_list_for_result: 結果欄が出た時、開いている選手一覧を閉じて結果欄の戻るボタンへフォーカスを置きます]
#   処理: [1: 一覧が開いていれば隠す; 2: 結果欄の戻るボタンへフォーカスを移す（一覧の背後の操作へ移さない）]
#   引数: []
#   戻り値: [void]
# }
func _close_list_for_result() -> void:
	if player_list != null:
		_hide_list()
	hud.result_back_button.grab_focus()


# {
#   責務: [_show_list: 選手一覧を開き、その間は右の観戦欄を隠して背後の文字と重ならないようにします]
#   処理: [1: 一覧が開いていれば何もしない; 2: 開く前の観戦欄の表示を覚える; 3: 観戦欄を隠す; 4: 今の選手の値を読んで一覧を開く]
#   引数: []
#   戻り値: [void]
# }
func _show_list() -> void:
	if player_list.visible:
		return
	_side_before_list = side.visible
	side.visible = false
	player_list.show_rows(MatchFrameReader.read_player_rows(session.kernel))


# {
#   責務: [_hide_list: 選手一覧を閉じ、開く前の観戦欄の表示へ戻します（経路によらず同じ戻し方にします）]
#   処理: [1: 一覧が閉じていれば何もしない; 2: 一覧を隠す; 3: 観戦欄を開く前の表示へ戻す]
#   引数: []
#   戻り値: [void]
# }
func _hide_list() -> void:
	if not player_list.visible:
		return
	player_list.hide()
	side.visible = _side_before_list


# {
#   責務: [_show_panels: 予想・統計・ログ・選手一覧を今の読み取り値で更新します]
#   処理: [1: キックオフ前だけ予想を出す; 2: 統計を書く; 3: 新しいイベントだけ足す; 4: 一覧を開いている時だけ選手の値を読む]
#   引数: []
#   戻り値: [void]
# }
func _show_panels() -> void:
	var valid: bool = _forecast.get("valid", false) as bool
	if frame.kickoff_preview and valid:
		prediction.show_forecast(_forecast["percentages"] as Array[int])
	else:
		prediction.hide_forecast()
	side.stats.show_frame(frame)
	var entries: Array[Dictionary] = MatchFrameReader.read_log_after(session.kernel, _log_sequence)
	if not entries.is_empty():
		_log_sequence = entries[entries.size() - 1]["sequence"] as int
		side.log.append(entries)
	_refresh_player_list()


# {
#   責務: [_refresh_player_list: 選手一覧を開いている時だけ、選手の値を読み直して行を作り直します]
#   処理: [1: 一覧が閉じていれば何もしない; 2: 開いていれば今の選手の値で行を描く]
#   引数: []
#   戻り値: [void]
# }
func _refresh_player_list() -> void:
	if player_list.visible:
		player_list.show_rows(MatchFrameReader.read_player_rows(session.kernel))


# {
#   責務: [toggle_player_list: 選手一覧を開閉します（開いても試合は止めません）]
#   処理: [1: 開いていれば閉じる; 2: 閉じていれば選手の値を読んで開き、閉じるボタンへフォーカスを移す]
#   引数: []
#   戻り値: [void]
# }
func toggle_player_list() -> void:
	if player_list == null:
		return
	if player_list.visible:
		_hide_list()
		# 観戦欄を戻してから、その中の「選手一覧」ボタンへフォーカスを移します（隠れた部品へ移さない）。
		side.list_button.grab_focus()
	else:
		_show_list()
		player_list.close_button.grab_focus()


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
	if other_matches != null and other_matches.visible and _other_matches_key(key):
		get_viewport().set_input_as_handled()
		return
	if key == KEY_P:
		toggle_pause()
	elif key >= KEY_1 and key < KEY_1 + speeds.size():
		set_speed(int(speeds[key - KEY_1] as float))
	elif key == KEY_L:
		toggle_player_list()
	elif key == KEY_O and league_session != null:
		toggle_other_matches()
	elif key == KEY_G and player_list.visible:
		# 能力ランク表示は選手一覧の表示中だけ切り替えます（閉じている時のGは何もしません）。
		player_list.toggle_rank_mode()
	elif ZOOM_OUT_KEYS.has(key):
		change_zoom(-1)
	elif ZOOM_IN_KEYS.has(key):
		change_zoom(1)
	else:
		return
	get_viewport().set_input_as_handled()


# {
#   責務: [toggle_other_matches: 他会場の速報を開閉します（リーグの観戦中だけ）]
#   処理: [1: 初めて開く時に速報の画面を作って重ねる; 2: 表示中なら閉じ、そうでなければ今の速報を出す]
#   引数: []
#   戻り値: [void]
# }
func toggle_other_matches() -> void:
	if league_session == null:
		return
	if other_matches == null:
		other_matches = MatchOtherMatches.new()
		add_child(other_matches)
		other_matches.visible = false
	if other_matches.visible:
		other_matches.visible = false
	else:
		other_matches.show_rows(_other_rows())


# {
#   責務: [_other_matches_key: 速報を開いている間のキーを扱います（閉じる・スクロール）]
#   処理: [1: OかEscなら閉じる; 2: 矢印・ページ・HomeとEndなら行を動かす; 3: それ以外は扱わない]
#   引数: [key: 押されたキー]
#   戻り値: [bool: 扱ったらtrue]
# }
func _other_matches_key(key: int) -> bool:
	if key == KEY_O or key == KEY_ESCAPE:
		other_matches.visible = false
	elif key == KEY_UP:
		other_matches.scroll_by(-1)
	elif key == KEY_DOWN:
		other_matches.scroll_by(1)
	elif key == KEY_PAGEUP:
		other_matches.scroll_by(-LeagueLiveRows.VISIBLE_ROWS)
	elif key == KEY_PAGEDOWN:
		other_matches.scroll_by(LeagueLiveRows.VISIBLE_ROWS)
	elif key == KEY_HOME:
		other_matches.scroll_by(-100000)
	elif key == KEY_END:
		other_matches.scroll_by(100000)
	else:
		return false
	return true


# {
#   責務: [_other_rows: 他会場の表示用の速報を、確定結果を重ねて作ります]
#   処理: [1: 計算の速報の複製を取る; 2: 直近の確定結果を重ねる]
#   引数: []
#   戻り値: [Array: 表示用の速報の配列]
# }
func _other_rows() -> Array:
	return LeagueLiveRows.merged(league_session.batch.live_statuses(), league_session.state.last_results)

