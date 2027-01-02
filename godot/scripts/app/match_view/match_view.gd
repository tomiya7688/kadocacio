# {
#   責務: [GodotMatchView: 3Dの観戦画面を組み立て、進行の操作を中継し、毎フレーム状態を読んで表示します（演算はしません）]
#   フィールド: [session: 開始済みの試合（画面をツリーへ入れる前に設定）; playback: 実時間からSTEPを決める進行役; stage: 3Dの試合場; hud: 表示と操作; frame: 直近の読み取り値; prediction・side・player_list: 予想・右側の観戦欄・選手一覧; _forecast: 開始前に一度だけ求めた予想; _log_sequence: 表示済みの最後のイベント連番; league_watch: リーグの観戦かどうか（戻り先と案内の文に使います）; _abort_dialog: 途中でやめる前の確認欄; dialog_open: 確認欄を出している間（試合を止めます）; skip: スキップの進行役（動いていない時はnull）; render_quality: 描画品質の保存値（高・標準・軽量。既定は高）; _viewport: 試合場を描く表示面（画面を作る前はnull）]
# }
class_name GodotMatchView
extends Control

signal back_requested
# 確認の後に中断が決まった時に出します（結果は記録しません）。
signal abort_requested
# スキップが試合終了まで進んだ時に出します（リーグの観戦は結果の記録へ進みます）。
signal skip_completed
# 結果欄から同じ組合せの再戦を頼まれた時に出します（リーグの観戦では出しません）。
signal rematch_requested

var session: MatchViewSession
var playback: MatchPlayback
var stage: MatchStage
var hud: MatchHud
var frame: MatchFrame
var prediction: MatchPredictionPanel
var side: MatchSidePanel
var player_list: MatchPlayerList
var league_watch: bool = false
var _forecast: Dictionary = {}
var _log_sequence: int = 0
var league_session: LeagueProgressSession = null
var other_matches: MatchOtherMatches = null
var _abort_dialog: MatchAbortDialog
var dialog_open: bool = false
var skip: MatchSkipRunner = null
var render_quality: String = MatchRenderQuality.DEFAULT
var _viewport: SubViewport = null
# スキップ中に時計の表示を更新する間隔（フレーム数）。
const SKIP_REFRESH_EVERY: int = 6

var skip_frames: int = 0
var _keys: MatchKeyRouter = null


# {
#   責務: [_ready: 試合場と表示を作り、最初の状態を映します]
#   処理: [1: 試合が無ければ理由を表示します; 2: 3Dの画面と進行役を作り、描画品質を反映します; 3: 操作を接続します]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	_keys = MatchKeyRouter.new(self)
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
	_viewport = viewport
	container.add_child(viewport)
	stage = MatchStage.new()
	viewport.add_child(stage)
	stage.setup(MatchTeamColors.from_choices(session.home_choice, session.away_choice))
	apply_render_quality(render_quality)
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
	side.player_list_pressed.connect(_keys.toggle_player_list)
	player_list = MatchPlayerList.new()
	add_child(player_list)
	player_list.close_pressed.connect(_keys.toggle_player_list)
	player_list.rank_toggled.connect(_keys.refresh_player_list)
	hud.pause_pressed.connect(toggle_pause)
	hud.speed_selected.connect(set_speed)
	hud.zoom_requested.connect(change_zoom)
	hud.back_pressed.connect(request_leave)
	# 結果欄の「もう一度」は、マウスでもキーでも同じ再戦の頼みへつなぎます（リーグの観戦は request_rematch 側で断ります）。
	hud.rematch_pressed.connect(request_rematch)
	# 確認欄は最後に足し、どの部品よりも手前に出します。
	_abort_dialog = MatchAbortDialog.new()
	add_child(_abort_dialog)
	_abort_dialog.continue_pressed.connect(cancel_leave)
	_abort_dialog.abort_pressed.connect(_on_abort_pressed)
	playback = MatchPlayback.new(session.kernel)
	refresh(0.0)


# {
#   責務: [apply_render_quality: 描画品質を観戦中の表示へ反映します（設定を変えて観戦へ戻った時にも呼びます）]
#   処理: [1: 保存値を高・標準・軽量のいずれかに直して控えます; 2: 表示面のアンチエイリアスと太陽光の影へ反映します（試合場が無い時は控えるだけです）]
#   引数: [quality: 描画品質の保存値（未知の値や欠けた値は高）]
#   戻り値: [void]
#   副作用: [表示面のMSAAと太陽光の影を書き換えます。足元の丸い影は変えません]
# }
func apply_render_quality(quality: String) -> void:
	render_quality = MatchRenderQuality.normalize(quality)
	MatchRenderQuality.apply(_viewport, stage.sun if stage != null else null, render_quality)


# {
#   責務: [_process: 表示中だけ実時間を進行役へ渡し、スキップ中は固定刻みの進め方へ切り替えて状態を映します]
#   処理: [1: 設定画面などで隠れている間と確認欄の表示中は進めません; 2: スキップ中はスキップの進行役で1フレーム分進めます; 3: それ以外は実時間を進行役へ渡し、表示を更新します]
#   引数: [delta: 経過秒]
#   戻り値: [void]
# }
func _process(delta: float) -> void:
	if playback == null or not is_visible_in_tree() or dialog_open:
		return
	if skip != null:
		_advance_skip()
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
#   処理: [1: 一覧が開いていれば隠す; 2: もう一度の表示を観戦の種類で決める; 3: 結果欄の戻るボタンへフォーカスを移す（一覧の背後の操作へ移さない）]
#   引数: []
#   戻り値: [void]
# }
func _close_list_for_result() -> void:
	if player_list != null:
		_keys.hide_list()
	# もう一度の案内は観戦の種類で決めます（リーグの観戦では出しません）。
	hud.result_rematch_button.visible = not league_watch
	hud.result_back_button.grab_focus()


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
	_keys.refresh_player_list()


# {
#   責務: [can_operate: 一時停止・速度などの試合の操作を受け付けてよいかを返します]
#   処理: [1: 進行役があり、結果欄・確認欄・スキップのどれも出ていなければtrue]
#   引数: []
#   戻り値: [bool: 操作してよければtrue]
# }
func can_operate() -> bool:
	return playback != null and skip == null and not dialog_open and not hud.result_panel.visible


# {
#   責務: [_is_paused: 試合が一時停止中かを返します]
#   処理: [1: 試合核の停止状態を読みます]
#   引数: []
#   戻り値: [bool: 停止中ならtrue]
# }
func _is_paused() -> bool:
	return session.kernel.is_paused()


# {
#   責務: [_is_finished: 試合が終わった（結果欄・終了・進行の拒否のいずれか）かを返します]
#   処理: [1: 結果欄が出ているか; 2: 最後の読み取りが終了か; 3: 進行が拒否されたか]
#   引数: []
#   戻り値: [bool: 終わっていればtrue]
# }
func _is_finished() -> bool:
	return hud.result_panel.visible or (frame != null and frame.phase == "FULLTIME") or (playback != null and not playback.error.is_empty())


# {
#   責務: [can_skip: 今スキップを始めてよいかを返します（設定画面の表示に使います）]
#   処理: [1: 試合核があり、終わっておらず、スキップも確認も動いていないか調べます]
#   引数: []
#   戻り値: [bool: 始めてよければtrue]
# }
func can_skip() -> bool:
	return session != null and session.kernel != null and playback != null and skip == null and not dialog_open and not _is_finished()


# {
#   責務: [can_leave: 途中でやめる操作を出せるか（試合が続いていて確認の表示中でないか）を返します]
#   処理: [1: 終わっておらず確認欄が出ていないかを調べます]
#   引数: []
#   戻り値: [bool: 出せればtrue]
# }
func can_leave() -> bool:
	return session != null and session.kernel != null and not dialog_open and not _is_finished()


# {
#   責務: [toggle_pause: 一時停止と再開を切り替えます]
#   処理: [1: 操作を受け付けられる時だけ切り替えて表示を更新します]
#   引数: []
#   戻り値: [void]
# }
func toggle_pause() -> void:
	if can_operate():
		playback.set_paused(not _is_paused())
		refresh(0.0)


# {
#   責務: [set_speed: 再生速度を変えて表示を合わせます]
#   処理: [1: 操作を受け付けられる時だけ進行役へ送り、表示を更新します]
#   引数: [value: 速度の倍率]
#   戻り値: [void]
# }
func set_speed(value: int) -> void:
	if can_operate():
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
#   処理: [1: 結果表示中なら戻るボタン、スキップ中は戻るボタン、それ以外は一時停止ボタンへ移します]
#   引数: []
#   戻り値: [void]
# }
func focus_start() -> void:
	if hud.result_panel.visible:
		hud.result_back_button.grab_focus()
	elif skip != null:
		hud.back_button.grab_focus()
	else:
		hud.pause_button.grab_focus()


# {
#   責務: [request_leave: 「戻る」やTの操作を受け、終わっていれば戻り、続いていれば確認欄を出します]
#   処理: [1: 確認欄が出ていれば何もしない; 2: 終わっていれば確認なしで戻る通知を出す; 3: 続いていれば確認欄を出して試合を止める]
#   引数: []
#   戻り値: [void]
# }
func request_leave() -> void:
	if dialog_open or session == null or session.kernel == null:
		return
	if _is_finished():
		back_requested.emit()
		return
	dialog_open = true
	_abort_dialog.open(league_watch)


# {
#   責務: [cancel_leave: 確認欄で「続ける」を選んだ時、または Escで確認を閉じた時に試合へ戻します]
#   処理: [1: 確認欄が出ていなければ何もしない; 2: 確認欄を隠して焦点を戻す]
#   引数: []
#   戻り値: [void]
# }
func cancel_leave() -> void:
	if not dialog_open:
		return
	dialog_open = false
	_abort_dialog.close()
	focus_start()


# {
#   責務: [is_leave_open: 途中でやめる確認欄が出ているかを返します（Escの扱いを決めるため）]
#   処理: [1: 確認欄の表示状態を返す]
#   引数: []
#   戻り値: [bool: 出ていればtrue]
# }
func is_leave_open() -> bool:
	return dialog_open


# {
#   責務: [_on_abort_pressed: 確認欄で「中断する」を選んだ時、確認欄を隠して中断の通知を出します]
#   処理: [1: 確認欄を隠す; 2: 中断を通知する（結果は記録しません。記録の判断は受け取る側が行います）]
#   引数: []
#   戻り値: [void]
# }
func _on_abort_pressed() -> void:
	dialog_open = false
	_abort_dialog.close()
	abort_requested.emit()


# {
#   責務: [start_skip: 残りの試合を固定刻みのSTEPだけで、1フレームの上限つきに試合終了まで進めます]
#   処理: [1: 始められない時は何もしない; 2: 進行役を作って始める（停止中なら再開する）; 3: 選手一覧を閉じ、一時停止と速度の操作を無効にする; 4: 戻るへ焦点を移して表示する]
#   引数: [cpu_limit: 設定のCPU演算枠の上限（%）。1フレームのSTEP上限に使います]
#   戻り値: [void]
# }
func start_skip(cpu_limit: int) -> void:
	if not can_skip():
		return
	var runner: MatchSkipRunner = MatchSkipRunner.new(session.kernel, MatchSkipRunner.frame_usec_for(cpu_limit))
	if not runner.start():
		if not runner.error.is_empty():
			hud.show_result("スキップを開始できません: " + runner.error)
		return
	skip = runner
	skip_frames = 0
	_keys.hide_list()
	hud.set_operation_enabled(false)
	hud.set_skip_progress(0.0)
	hud.back_button.grab_focus()
	refresh(0.0)


# {
#   責務: [_advance_skip: スキップの1フレーム分を進め、進み具合を出し、終わりや拒否を処理します]
#   処理: [1: 進行役を1フレーム分動かす; 2: 進み具合を案内に出す; 3: 時計の表示は数フレームに一度だけ更新する（終わりと拒否の時は必ず更新する）; 4: 拒否されたら理由を結果欄に出して止める; 5: 終わったら通知して止める]
#   引数: []
#   戻り値: [void]
# }
func _advance_skip() -> void:
	skip.advance_frame()
	skip_frames += 1
	hud.set_skip_progress(skip.progress_ratio())
	if skip.finished or skip_frames % SKIP_REFRESH_EVERY == 0:
		refresh(0.0)
	if not skip.error.is_empty():
		_end_skip()
		hud.show_result("スキップを停止しました: " + skip.error)
		# 結果欄が出た時の「もう一度」の表示と戻るへの焦点を、通常の結果と同じにします。
		_close_list_for_result()
	elif skip.finished:
		_end_skip()
		skip_completed.emit()


# {
#   責務: [_end_skip: スキップの状態を片付け、一時停止と速度の操作を戻します]
#   処理: [1: 進行役を外す; 2: 進み具合の案内を消す; 3: 操作を戻す（結果欄が出ていれば無効のまま）]
#   引数: []
#   戻り値: [void]
# }
func _end_skip() -> void:
	skip = null
	hud.set_skip_progress(-1.0)
	hud.set_operation_enabled(true)


# {
#   責務: [request_rematch: 結果欄からの再戦を頼みます（リーグの観戦では頼みません）]
#   処理: [1: リーグの観戦・確認中・結果欄以外では何もしない; 2: 結果欄が出ていれば再戦を通知する]
#   引数: []
#   戻り値: [void]
# }
func request_rematch() -> void:
	if not league_watch and hud.result_panel.visible and not dialog_open:
		rematch_requested.emit()


# {
#   責務: [_input: パネルや部品より先に、Space・Tab・結果欄の決定キーを扱います（振り分けは MatchKeyRouter が行います）]
#   処理: [1: 画面を取っておく; 2: 振り分けが扱った時だけ入力を消費する]
#   引数: [event: 入力イベント]
#   戻り値: [void: 扱ったキーは消費します]
# }
func _input(event: InputEvent) -> void:
	var viewport: Viewport = get_viewport()
	if _keys != null and _keys.handle_input(event):
		viewport.set_input_as_handled()


# {
#   責務: [_unhandled_key_input: 停止・速度・ズーム・選手一覧・戻る・再戦のキー操作を扱います（振り分けは MatchKeyRouter が行います）]
#   処理: [1: 画面を取っておく; 2: 振り分けが扱った時だけ入力を消費する]
#   引数: [event: 入力イベント]
#   戻り値: [void: 扱った入力は消費します]
# }
func _unhandled_key_input(event: InputEvent) -> void:
	var viewport: Viewport = get_viewport()
	if _keys != null and _keys.handle_unhandled(event):
		viewport.set_input_as_handled()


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
#   責務: [close_on_escape: Escで閉じるもの（開いている他会場の速報）があれば閉じます。bootstrapのEsc処理から呼ばれます]
#   処理: [1: 速報を開いていなければfalseを返す; 2: 開いていれば閉じてtrueを返す]
#   引数: []
#   戻り値: [bool: 閉じたらtrue（設定は開きません）]
# }
func close_on_escape() -> bool:
	if other_matches == null or not other_matches.visible:
		return false
	other_matches.visible = false
	return true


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


