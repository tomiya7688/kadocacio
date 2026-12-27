# {
#   責務: [MatchPanelChecks: キックオフ前の予想・右側の統計とログ・選手一覧（Lキー）と、960x540・1280x720・1920x1080での配置を実Godotで検査します]
#   フィールド: [_failures: 失敗した検査の名前]
#   補足: [試合の状態は検査のために一時的に設定し、終わったら元に戻します。選手一覧を開いても試合が進むことを確かめます。能力ランクの表示はGodot側に無いため検査しません]
# }
class_name MatchPanelChecks
extends RefCounted

const SIZES: Array[Vector2i] = [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1920, 1080)]

var _failures: Array[String] = []


# {
#   責務: [run: 全ての検査を順に行い、失敗の名前を返します]
#   処理: [1: 予想の表示と消去; 2: 統計とログ; 3: 選手一覧の開閉と進行; 4: 三つの大きさでの配置]
#   引数: [view: 開始済みの観戦画面; root: 画面の根（大きさとキー入力に使う）]
#   戻り値: [Array[String]: 失敗した検査の名前（空なら全て合格）]
# }
func run(view: GodotMatchView, root: Window) -> Array[String]:
	_check_forecast(view)
	await _check_log_and_stats(view)
	await _check_player_list(view, root)
	await _check_player_list_rank(view, root)
	await _check_list_side_and_fit(view, root)
	await _check_sizes(view, root)
	await _check_result_closes_list(view, root)
	root.size = Vector2i(1280, 720)
	await _settle(view)
	return _failures


# {
#   責務: [_expect: 条件を確かめ、失敗なら名前を残します]
#   処理: [1: 条件が偽なら名前を追加する]
#   引数: [condition: 条件; label: 検査の名前]
#   戻り値: [void]
# }
func _expect(condition: bool, label: String) -> void:
	if not condition:
		_failures.append(label)


# {
#   責務: [_settle: 画面の配置と入力の反映を待ちます]
#   処理: [1: 数フレーム進める]
#   引数: [view: 画面（木の取得に使う）]
#   戻り値: [void]
# }
func _settle(view: Node) -> void:
	for index: int in 4:
		await view.get_tree().process_frame


# {
#   責務: [_key: キーの押下を画面の根へ送ります]
#   処理: [1: 押下のイベントを作って送る]
#   引数: [root: 画面の根; code: キー]
#   戻り値: [void]
# }
func _key(root: Window, code: Key) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event)


# {
#   責務: [_force_kickoff: キックオフ前の条件を一時的に作り、元の値を返します]
#   処理: [1: 試合の時計の状態・案内・残り秒・時間を書き換える; 2: 書き換え前の値を返す]
#   引数: [view: 観戦画面]
#   戻り値: [Array]: 元の値（状態・案内・残り秒・時間）
# }
func _force_kickoff(view: GodotMatchView) -> Array:
	var clock: MatchClock = view.session.kernel._state.clock
	var saved: Array = [clock.state, clock.banner, clock.banner_timer, clock.game_time]
	clock.state = "PLAYING"
	clock.banner = "KICK OFF"
	clock.banner_timer = 2.0
	clock.game_time = 0.0
	view.refresh(0.0)
	return saved


# {
#   責務: [_restore_clock: 一時的に作った時計の値を元に戻します]
#   処理: [1: 保存した四つの値を書き戻す; 2: 画面を更新する]
#   引数: [view: 観戦画面; saved: _force_kickoffが返した値]
#   戻り値: [void]
# }
func _restore_clock(view: GodotMatchView, saved: Array) -> void:
	var clock: MatchClock = view.session.kernel._state.clock
	clock.state = saved[0] as String
	clock.banner = saved[1] as String
	clock.banner_timer = saved[2] as float
	clock.game_time = saved[3] as float
	view.refresh(0.0)


# {
#   責務: [_check_forecast: 予想が有効で、キックオフ前だけ表示されることを確かめます]
#   処理: [1: 百分率の合計を確かめる; 2: キックオフ前の条件で表示されることを確かめる; 3: 元に戻して隠れることを確かめる]
#   引数: [view: 観戦画面]
#   戻り値: [void]
# }
func _check_forecast(view: GodotMatchView) -> void:
	var valid: bool = view._forecast.get("valid", false) as bool
	_expect(valid, "forecast is valid for the started match")
	if valid:
		var percentages: Array[int] = view._forecast["percentages"] as Array[int]
		_expect(percentages[0] + percentages[1] + percentages[2] == 100, "forecast percentages sum to 100")
	var saved: Array = _force_kickoff(view)
	_expect(view.frame.kickoff_preview and view.prediction.visible, "forecast shows before kick off")
	_expect(view.prediction._values[0].text.ends_with("%"), "forecast shows a percentage")
	# 開始直後の試合もキックオフ案内中なので、時間を進めた状態で隠れることを確かめます。
	var clock: MatchClock = view.session.kernel._state.clock
	clock.game_time = 1.0
	view.refresh(0.0)
	_expect(not view.prediction.visible, "forecast hides after kick off")
	_restore_clock(view, saved)


# {
#   責務: [_check_log_and_stats: ログが新しい順で8件以内に保たれ、統計が表示されることを確かめます]
#   処理: [1: イベントが増えるまで進める（上限つき）; 2: 件数と順序を確かめる; 3: 統計の文字を確かめる]
#   引数: [view: 観戦画面]
#   戻り値: [void]
# }
func _check_log_and_stats(view: GodotMatchView) -> void:
	var state: MatchState = view.session.kernel._state
	var guard: int = 0
	while state.events.last_sequence() < 3 and guard < 600 and not view.hud.result_panel.visible:
		view._process(0.5)
		guard += 1
	var entries: Array = view.side.log._entries
	_expect(entries.size() <= MatchLogBlock.HISTORY, "log keeps at most 8 entries")
	_expect(entries.size() == mini(MatchLogBlock.HISTORY, state.events.last_sequence()), "log keeps the newest entries")
	_expect(view._log_sequence == state.events.last_sequence() or state.events.last_sequence() == 0, "log sequence follows the events")
	var ordered: bool = true
	for index: int in range(1, entries.size()):
		if (entries[index - 1]["minute"] as int) < (entries[index]["minute"] as int):
			ordered = false
	_expect(ordered, "log lists the newest minute first")
	_expect(view.side.stats._shots.text.begins_with("シュート "), "stats show shots")
	_expect(view.side.stats._percent.text.begins_with("支配率 "), "stats show possession")


# {
#   責務: [_check_player_list: Lキーで選手一覧を開閉し、開いている間も試合が進むことを確かめます]
#   処理: [1: 一時停止中なら再開する; 2: Lで開き、行の数を確かめる; 3: 進むことを確かめる; 4: Lで閉じる]
#   引数: [view: 観戦画面; root: 画面の根]
#   戻り値: [void]
# }
func _check_player_list(view: GodotMatchView, root: Window) -> void:
	if view.session.kernel.is_paused():
		view.toggle_pause()
	_key(root, KEY_L)
	await _settle(view)
	_expect(view.player_list.visible, "L opens the player list")
	var expected_rows: int = MatchFrameReader.read_player_rows(view.session.kernel).size()
	var shown: int = 0
	for side: String in ["HOME", "AWAY"]:
		for label: Label in view.player_list._rows[side] as Array:
			if not label.text.is_empty():
				shown += 1
	_expect(shown == expected_rows and expected_rows > 0, "player list shows every on-pitch player")
	if not view.hud.result_panel.visible:
		var before: int = view.session.kernel._state.step
		view._process(0.5)
		_expect(view.session.kernel._state.step > before, "the match keeps running while the list is open")
	_key(root, KEY_L)
	await _settle(view)
	_expect(not view.player_list.visible, "L closes the player list")


# {
#   責務: [_check_player_list_rank: Gキーで能力ランク表示へ切り替え、閉じている時は無視し、各行が元の能力のランクを表すことを確かめます]
#   処理: [1: 閉じている時のGが状態を変えないことを確かめる; 2: 開いてGで切り替え、見出し・行の二段目を照合する; 3: 試合中の消耗で値が変わらないことを確かめる; 4: 閉じて開いても表示の状態が残ることを確かめる; 5: 通常表示へ戻す]
#   引数: [view: 観戦画面; root: 画面の根]
#   戻り値: [void]
# }
func _check_player_list_rank(view: GodotMatchView, root: Window) -> void:
	var list: MatchPlayerList = view.player_list
	_expect(not list.visible and not list.rank_mode, "rank starts off with the list closed")
	_key(root, KEY_G)
	await _settle(view)
	_expect(not list.visible and not list.rank_mode, "G does nothing while the list is closed")
	_key(root, KEY_L)
	await _settle(view)
	_key(root, KEY_G)
	await _settle(view)
	_expect(list.rank_mode, "G turns on the rank view while the list is open")
	_expect(list._title.text.contains("能力ランク") and list.rank_button.text.contains("(G)"), "rank view has a title and a G label")
	_expect(list._subtitle.visible and list._subtitle.text.contains("キ=キック系"), "rank view explains the short names")
	var kernel_state: MatchState = view.session.kernel._state
	var players: Array[PlayerState] = []
	for team: TeamState in [kernel_state.home, kernel_state.away]:
		players.append_array(team.players)
	var labels: Array[Label] = []
	for side: String in ["HOME", "AWAY"]:
		labels.append_array(list._rows[side] as Array)
	var matched: int = 0
	for index: int in mini(players.size(), labels.size()):
		var expected: String = TeamRank.compact_text(players[index].definition.raw)
		_expect(labels[index].text.ends_with("\n" + expected), "row %d shows its rank line" % index)
		matched += 1
	_expect(matched == players.size() and players.size() > 0, "every on-pitch player has a rank line")
	var sample: PlayerState = players[0]
	# 一段目はスタミナを含むため、ランクの二段目だけを比べます。
	var before_grade: String = labels[0].text.get_slice("\n", 1)
	var saved_stamina: float = sample.stamina
	sample.stamina = 0.0
	view.refresh(0.0)
	_expect(labels[0].text.get_slice("\n", 1) == before_grade, "rank line ignores stamina loss")
	sample.stamina = saved_stamina
	_key(root, KEY_L)
	await _settle(view)
	_key(root, KEY_L)
	await _settle(view)
	_expect(list.visible and list.rank_mode, "the rank view stays on after closing and reopening")
	_key(root, KEY_G)
	await _settle(view)
	_expect(not list.rank_mode and not labels[0].text.contains("\n"), "G returns to the normal rows")
	_key(root, KEY_L)
	await _settle(view)
	_expect(not list.visible, "L closes the list again")


# {
#   責務: [_check_list_side_and_fit: 一覧を開いている間は右の観戦欄を隠し、閉じると元の表示に戻すこと、能力ランク表示の11人目まで送らずに見え、得点表示と操作の帯に重ならないことを確かめます]
#   処理: [1: 観戦欄が出ている時に開くと隠れ、L・閉じるボタン（閉じる）で戻り、フォーカスが観戦欄の一覧ボタンにあることを確かめる; 2: 元から隠れていた観戦欄は閉じても隠れたままであることを確かめる; 3: 1280x720でランク表示にし、両チームの最後の行の下端・見出しの上端・欄の下端を帯と比べる; 4: 上下キーが縦の送りだけを動かすことを確かめる; 5: 元の状態へ戻す]
#   引数: [view: 観戦画面; root: 画面の根]
#   戻り値: [void: 結果を_failuresへ残します]
# }
func _check_list_side_and_fit(view: GodotMatchView, root: Window) -> void:
	var list: MatchPlayerList = view.player_list
	var side: MatchSidePanel = view.side
	_expect(not list.visible and side.visible, "side panel is shown while the list is closed")
	_key(root, KEY_L)
	await _settle(view)
	_expect(list.visible and not side.visible, "opening the list hides the side panel")
	_key(root, KEY_L)
	await _settle(view)
	_expect(not list.visible and side.visible and side.list_button.has_focus(), "L closes the list and shows the side panel with focus on its list button")
	# 閉じるボタンからの閉鎖でも同じように戻ることを確かめます。
	_key(root, KEY_L)
	await _settle(view)
	list.close_button.pressed.emit()
	await _settle(view)
	_expect(not list.visible and side.visible and side.list_button.has_focus(), "the close button shows the side panel again")
	# 元から隠れていた観戦欄は、一覧を閉じても隠れたままにします。
	side.visible = false
	_key(root, KEY_L)
	await _settle(view)
	_key(root, KEY_L)
	await _settle(view)
	_expect(not side.visible, "a side panel hidden before the list stays hidden")
	side.visible = true
	# 観戦欄が隠れている間も、統計と予想は今の値で更新されます（隠すのは表示だけ）。
	_key(root, KEY_L)
	await _settle(view)
	_expect(not side.visible, "the side panel stays hidden while the list is open")
	view.refresh(0.0)
	_expect(list.visible and not side.visible, "refreshing with the list open keeps the side panel hidden")
	# 一覧を開いたまま試合を進め、隠れた観戦欄の文字が今の試合の値になることを文字で確かめます。
	var shots_label: Label = side.stats._shots
	var percent_label: Label = side.stats._percent
	var shots_before: String = shots_label.text
	var percent_before: String = percent_label.text
	var saved_budget: int = view.playback.time_budget_usec
	view.playback.time_budget_usec = MatchPlayback.DEFAULT_TIME_BUDGET_USEC
	for index: int in 400:
		view.playback.advance(0.05)
		view.refresh(0.0)
		if shots_label.text != shots_before or percent_label.text != percent_before:
			break
	view.playback.time_budget_usec = saved_budget
	_expect(shots_label.text != shots_before or percent_label.text != percent_before, "the hidden stats changed while the match moved")
	_expect(list.visible and not side.visible, "the list stays open and the side panel stays hidden while the match moves")
	var expected_shots: String = "シュート %d - %d" % [view.frame.home_shots, view.frame.away_shots]
	_expect(shots_label.text == expected_shots, "hidden shots text is current: %s / %s" % [shots_label.text, expected_shots])
	var home_percent: int = MatchPredictionRules.possession_percent(view.frame.home_possession, view.frame.away_possession)
	var expected_percent: String = "支配率 ホーム %d%% / アウェイ %d%%" % [home_percent, 100 - home_percent]
	_expect(percent_label.text == expected_percent, "hidden possession text is current: %s / %s" % [percent_label.text, expected_percent])
	_key(root, KEY_G)
	await _settle(view)
	root.size = Vector2i(1280, 720)
	await _settle(view)
	_expect(list.rank_mode, "rank view is on for the fit check")
	var scoreboard_bottom: float = view.hud.scoreboard.get_global_rect().end.y
	var controls_top: float = view.hud.controls.get_global_rect().position.y
	_expect(list._title.get_global_rect().position.y >= scoreboard_bottom, "the list title is below the scoreboard band")
	_expect(list._scroll.get_global_rect().end.y <= controls_top, "the list stays above the control band")
	var rows: Array[Label] = []
	for side_name: String in ["HOME", "AWAY"]:
		rows.append_array(list._rows[side_name] as Array)
	var labels_ok: bool = true
	for label: Label in rows:
		var needed: float = float(label.get_line_height(0) * 2 + label.get_theme_constant("line_spacing"))
		if needed > label.size.y + 0.5:
			labels_ok = false
	_expect(labels_ok, "each rank row is tall enough for its two lines (no cut text)")
	_expect(rows.size() >= 22, "both teams have rows in the rank view")
	var last_home: Label = (list._rows["HOME"] as Array)[10] as Label
	var last_away: Label = (list._rows["AWAY"] as Array)[10] as Label
	var scroll_bottom: float = list._scroll.get_global_rect().end.y
	_expect(last_home.get_global_rect().end.y <= scroll_bottom + 0.5, "the 11th home row is visible without scrolling")
	_expect(last_away.get_global_rect().end.y <= scroll_bottom + 0.5, "the 11th away row is visible without scrolling")
	# 両チームが収まる時は上下キーを使い切らず、送れません（フォーカス移動に任せます）。
	# 欄が収まる時は、下キーで閉じるボタンから下の操作の帯（戻るボタン）へフォーカスが移り、一覧の中へは移りません。
	list.close_button.grab_focus()
	await _settle(view)
	_key(root, KEY_DOWN)
	await _settle(view)
	var moved_to: Control = root.gui_get_focus_owner()
	_expect(moved_to == view.hud.back_button, "down arrow moves focus from the close button to the bottom back button: %s" % str(moved_to))
	_expect(moved_to != null and moved_to.is_visible_in_tree() and not list.is_ancestor_of(moved_to), "the focused control is visible and outside the list")
	list.close_button.grab_focus()
	await _settle(view)
	_expect(not list.can_scroll(), "the rows fit, so the list cannot scroll")
	_expect(not list.scroll_by_key(KEY_DOWN) and not list.scroll_by_key(KEY_UP) and list._scroll.scroll_vertical == 0,
		"arrow keys do not scroll when the rows fit")
	# 窓の下端を上へ縮めて送れる状態を作り、下で送り、上で元へ戻ることを確かめます。
	var saved_top: float = list.offset_top
	list.offset_top = 300.0
	await _settle(view)
	_expect(list.can_scroll(), "a shortened list can scroll")
	var start_at: int = list._scroll.scroll_vertical
	# 送れる時は下キーで欄が送られ、フォーカスは閉じるボタンのまま動きません。
	list.close_button.grab_focus()
	await _settle(view)
	_key(root, KEY_DOWN)
	await _settle(view)
	_expect(list._scroll.scroll_vertical > start_at, "the down arrow scrolls the teams down")
	_expect(root.gui_get_focus_owner() == list.close_button, "when the teams scroll, the arrow key does not move the focus")
	_key(root, KEY_UP)
	await _settle(view)
	_expect(list._scroll.scroll_vertical == start_at, "the up arrow scrolls back to the top")
	_expect(root.gui_get_focus_owner() == list.close_button, "the up arrow keeps the focus on the close button too")
	list.offset_top = saved_top
	await _settle(view)
	_key(root, KEY_G)
	await _settle(view)
	_key(root, KEY_L)
	await _settle(view)
	_expect(not list.visible and side.visible, "the side panel returns after the fit check")


# {
#   責務: [_check_sizes: 三つの大きさで、予想と選手一覧の部品が画面内にあり、互いに重ならないことを確かめます]
#   処理: [1: 試合を止める; 2: 大きさを変えて待つ; 3: 予想を出して、見えていることを確かめ部品の矩形を集め比べる; 4: 選手一覧を開いて同様に比べる; 5: 停止状態を元に戻す]
#   引数: [view: 観戦画面; root: 画面の根]
#   戻り値: [void]
# }
func _check_sizes(view: GodotMatchView, root: Window) -> void:
	# 配置の検査中は試合を止め、予想が時間の進みで消えて検査が素通りしないようにします。
	var was_paused: bool = view.session.kernel.is_paused()
	_expect(not view.hud.result_panel.visible, "layout checks run before the result shows")
	view.playback.set_paused(true)
	view.refresh(0.0)
	for size: Vector2i in SIZES:
		root.size = size
		await _settle(view)
		var saved: Array = _force_kickoff(view)
		await _settle(view)
		_expect(view.prediction.visible, "%s forecast is visible for the layout check" % str(size))
		_check_rects(_visible_rects(view.hud), root, "forecast %s" % str(size))
		_check_side_panel(view, root, "side %s" % str(size))
		_restore_clock(view, saved)
		await _settle(view)
		_key(root, KEY_L)
		await _settle(view)
		_check_rects(_visible_rects(view.player_list), root, "player list %s" % str(size))
		# 能力ランク表示は行が二段になるため、同じ大きさで文字と重なりを確かめます。
		_key(root, KEY_G)
		await _settle(view)
		_check_rects(_visible_rects(view.player_list), root, "player list rank %s" % str(size))
		_key(root, KEY_G)
		await _settle(view)
		_key(root, KEY_L)
		await _settle(view)
	# 元の停止状態へ戻します（結果欄の有無にかかわらず、再生の状態だけを直接戻します）。
	view.playback.set_paused(was_paused)
	view.refresh(0.0)


# {
#   責務: [_check_result_closes_list: 選手一覧を開いたまま結果欄が出ると、一覧が閉じ、結果欄の戻るボタンへフォーカスが移ることを確かめます]
#   処理: [1: 一覧を開く; 2: 試合終了の状態にして更新し、結果欄の表示と一覧の閉鎖・フォーカスを確かめて元に戻す; 3: 進行エラーで同様に確かめて元に戻す]
#   引数: [view: 観戦画面; root: 画面の根]
#   戻り値: [void]
# }
func _check_result_closes_list(view: GodotMatchView, root: Window) -> void:
	var clock: MatchClock = view.session.kernel._state.clock
	var saved: Array = [clock.state, clock.banner, clock.banner_timer, clock.game_time]
	_key(root, KEY_L)
	await _settle(view)
	_expect(view.player_list.visible, "result: list opens before the match ends")
	clock.state = "FULLTIME"
	view.refresh(0.0)
	await _settle(view)
	_expect_result_closed_list(view, "result at fulltime")
	_reset_result(view, saved)
	await _settle(view)
	# 一覧が開いていることを確かめてから進行エラーを起こします（前の検査で閉じていれば開き直します）。
	if not view.player_list.visible:
		_key(root, KEY_L)
		await _settle(view)
	_expect(view.player_list.visible, "result: list is open before the playback error")
	view.playback.error = "test: stopped"
	view.refresh(0.0)
	await _settle(view)
	_expect_result_closed_list(view, "result on playback error")
	view.playback.error = ""
	_reset_result(view, saved)
	await _settle(view)


# {
#   責務: [_expect_result_closed_list: 結果欄が見え、一覧が閉じ、結果欄の戻るボタンがフォーカスを持つことを確かめます]
#   処理: [1: 一覧が閉じているか確かめる; 2: 結果欄が見えるか確かめる; 3: フォーカスが結果欄の戻るボタンにあるか確かめる]
#   引数: [view: 観戦画面; label: 失敗時に出す検査名]
#   戻り値: [void]
# }
func _expect_result_closed_list(view: GodotMatchView, label: String) -> void:
	_expect(not view.player_list.visible, "%s closes the list" % label)
	_expect(view.hud.result_panel.visible, "%s shows the result" % label)
	_expect(view.hud.result_back_button.has_focus(), "%s focuses the result back button" % label)


# {
#   責務: [_reset_result: 検査で出した結果欄と操作の状態を元に戻します]
#   処理: [1: 結果欄を隠し、操作を有効に戻す; 2: 時計の値を元に戻して画面を更新する]
#   引数: [view: 観戦画面; saved: 時計の元の値]
#   戻り値: [void]
# }
func _reset_result(view: GodotMatchView, saved: Array) -> void:
	view.hud.result_panel.hide()
	view.hud.pause_button.disabled = false
	view.hud.speed_select.disabled = false
	view.playback.error = ""
	_restore_clock(view, saved)


# {
#   責務: [_check_side_panel: 右側の観戦欄の高さ・余白・文字の収まり・操作帯との重なりを確かめます]
#   処理: [1: 長い試合ログを6行足す; 2: 板の下端がボタンの下端＋8pxにほぼ一致するか確かめる; 3: 板が画面内で操作帯と重ならないか確かめる; 4: 表示中の文字とボタンの左右に余白があり、幅に収まるか確かめる（ログは全文が見えるか）]
#   引数: [view: 観戦画面; root: 画面の根; size_name: 失敗時に出す大きさ名]
#   戻り値: [void]
# }
func _check_side_panel(view: GodotMatchView, root: Window, size_name: String) -> void:
	var side: MatchSidePanel = view.side
	_add_long_log(side)
	await _settle(view)
	var panel: Rect2 = side.get_global_rect()
	var button: Rect2 = side.list_button.get_global_rect()
	_expect(absf(panel.end.y - (button.end.y + 8.0)) <= 2.0, "%s side panel bottom matches button + margin" % size_name)
	_expect(root.get_visible_rect().grow(1).encloses(panel), "%s side panel inside canvas" % size_name)
	_expect(not panel.grow(-1).intersects(view.hud.controls.get_global_rect()), "%s side panel clear of control band" % size_name)
	var items: Array[Control] = []
	for node: Node in side.find_children("*", "Control", true, false):
		var control: Control = node as Control
		if not control.is_visible_in_tree():
			continue
		if (control is Label and not (control as Label).text.is_empty()) or control is Button:
			items.append(control)
	for item: Control in items:
		var rect: Rect2 = item.get_global_rect()
		var item_name: String = item.accessibility_name if not item.accessibility_name.is_empty() else item.get_class()
		_expect(rect.position.x - panel.position.x >= 6.0, "%s side left margin: %s" % [size_name, item_name])
		_expect(panel.end.x - rect.end.x >= 6.0, "%s side right margin: %s" % [size_name, item_name])
		_expect(_text_fits(item), "%s side text fits: %s" % [size_name, item_name])
		if side.log.is_ancestor_of(item):
			_expect((item as Label).get_line_count() == (item as Label).get_visible_line_count(), "%s log shows all lines: %s" % [size_name, item_name])


# {
#   責務: [_add_long_log: 検査用に、40字前後の長い試合ログを6件足します]
#   処理: [1: 古い順に6件の連番つきイベントを作る; 2: 試合ログへ追加する]
#   引数: [side: 右側の観戦欄]
#   戻り値: [void]
# }
func _add_long_log(side: MatchSidePanel) -> void:
	var events: Array[Dictionary] = []
	for index: int in 6:
		events.append({"sequence": 900 + index, "game_time": 300.0 + float(index), "text": "ササキ ノゾミが遠目から強烈なシュートを放ったがゴールの右上へ外れた"})
	side.log.append(events)


# {
#   責務: [_text_fits: 文字の幅が表示欄の幅に収まるかを確かめます]
#   処理: [1: 文字と大きさを取り出す; 2: 折り返す文字は折り返し後の最小の高さを欄の高さと比べる; 3: 折り返さない文字はフォントで幅を求め、欄の幅と比べる]
#   引数: [control: 文字を表示する部品（Label または Button）]
#   戻り値: [bool: 収まれば真]
# }
func _text_fits(control: Control) -> bool:
	var text: String = (control as Label).text if control is Label else (control as Button).text
	var font: Font = control.get_theme_font("font")
	if font == null or text.is_empty():
		return true
	var font_size: int = control.get_theme_font_size("font_size")
	if control is Label and (control as Label).autowrap_mode != TextServer.AUTOWRAP_OFF:
		# 折り返す文字は、Labelが求める折り返し後の最小の高さが欄の高さに収まるかを見ます。
		return (control as Label).get_combined_minimum_size().y <= control.size.y + 1.0
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	return width <= control.size.x


# {
#   責務: [_visible_rects: 表示中の文字と操作部品の矩形を集めます]
#   処理: [1: 各根の子孫のうち、表示中で文字があるラベルと操作部品を集める]
#   引数: [root_a・root_b・root_c: 根になるノード（省略可。同じ子を二度数えないよう呼出し側が選ぶ）]
#   戻り値: [Array[Dictionary]: 名前と矩形]
# }
func _visible_rects(root_a: Node, root_b: Node = null, root_c: Node = null) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for root: Node in [root_a, root_b, root_c]:
		if root == null:
			continue
		for node: Node in root.find_children("*", "Control", true, false):
			var control: Control = node as Control
			if not control.is_visible_in_tree():
				continue
			if not (control is BaseButton or (control is Label and not (control as Label).text.is_empty())):
				continue
			result.append({"name": control.accessibility_name if not control.accessibility_name.is_empty() else control.get_class(), "rect": control.get_global_rect()})
	return result


# {
#   責務: [_check_rects: 矩形が画面内にあり、互いに重ならないことを確かめます]
#   処理: [1: 画面の範囲に入っているか調べる; 2: 組み合わせごとに重なりを調べる（縁の1pxは許容）]
#   引数: [items: 名前と矩形の一覧; root: 画面の根; label: 失敗時の大きさ名]
#   戻り値: [void]
# }
func _check_rects(items: Array[Dictionary], root: Window, label: String) -> void:
	var bounds: Rect2 = root.get_visible_rect().grow(1)
	for index: int in items.size():
		var rect: Rect2 = items[index]["rect"] as Rect2
		_expect(bounds.encloses(rect), "%s inside canvas: %s" % [label, items[index]["name"] as String])
		for other: int in index:
			var rect_other: Rect2 = items[other]["rect"] as Rect2
			_expect(not rect_other.grow(-1).intersects(rect), "%s overlap: %s / %s" % [label, items[other]["name"] as String, items[index]["name"] as String])
