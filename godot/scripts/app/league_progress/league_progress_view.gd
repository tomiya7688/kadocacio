# {
#   責務: [GodotLeagueProgressView: リーグを進める画面です。大会の切替・日付進行・観戦予約・保存を状態クラスへ中継し、順位表と日程を表示します]
#   フィールド: [session: 画面の状態（add_childの前に設定します）; date_label: 年と日; competition_box: 大会の切替の置き場; competition_checks: 大会のキーから切替; day_button: 1日進める; matchday_button: 次の試合日まで; pending_button: 未消化の計算; watch_button: 予約の試合を観戦する; save_button: 途中保存; back_button: 保存してセーブ選択へ; progress_box: 計算中の表示; progress_label: 進み具合; progress_bar: 進み具合の棒; cancel_button: 中止; message_label: 操作の結果; tabs: 成績と日程の切替; standings_tab: 成績の置き場（順位表と戦績を切り替えます）; history_button: 順位表とチーム別の戦績を切り替える押しボタン; standings: 順位表; team_history: チーム別の戦績; schedule: 日程と結果; _return_focus: 計算後にフォーカスを戻す先; _leave_confirm: 保存に失敗したまま戻る確認待ちか; _show_history: チーム別の戦績を表示中か; auto: オート進行の状態（add_childの前に設定すると画面をまたいで続きます）; auto_button: オート進行の設定を開く・停止する押しボタン; auto_dialog: オート進行の設定欄; body: 通常の操作と表（設定欄の表示中は隠します）]
# }
class_name GodotLeagueProgressView
extends Control

signal back_requested
signal watch_requested(fixture_id: String)

const LEAVE_CONFIRM: String = "もう一度押すと、保存せずにセーブ選択へ戻ります"
const HISTORY_SHOW_TEXT: String = "チーム別の戦績を見る"
const HISTORY_HIDE_TEXT: String = "順位表に戻る"
const AUTO_OPEN_TEXT: String = "オート進行…"
const AUTO_STOP_TEXT: String = "オート進行を停止"

var session: LeagueProgressSession
var date_label: Label
var competition_box: VBoxContainer
var competition_checks: Dictionary = {}
var day_button: Button
var matchday_button: Button
var pending_button: Button
var watch_button: Button
var save_button: Button
var back_button: Button
var progress_box: VBoxContainer
var progress_label: Label
var progress_bar: ProgressBar
var cancel_button: Button
var message_label: RichTextLabel
var tabs: TabContainer
var auto: LeagueAutoProgress = LeagueAutoProgress.new()
var auto_button: Button
var auto_dialog: GodotLeagueAutoDialog
var body: HBoxContainer
var standings_tab: VBoxContainer
var history_button: Button
var standings: GodotLeagueStandingsPanel
var team_history: GodotLeagueTeamHistoryPanel
var schedule: GodotLeagueSchedulePanel
var edit_tab: GodotLeagueProgressEditTab
var _return_focus: Control = null
var _leave_confirm: bool = false
var _show_history: bool = false


# {
#   責務: [_ready: 左の操作列と右の表を組み立てて、表示を更新します]
#   処理: [1: 日付と大会の切替を作ります; 2: 進行・進み具合・保存の操作を作ります; 3: 順位表と日程のタブ、観戦とオート進行の操作、隠した設定欄を作り、表示します]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	var column: VBoxContainer = UiLayout.page(self, "リーグ戦")
	body = HBoxContainer.new()
	body.add_theme_constant_override("separation", 20)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	var side: VBoxContainer = VBoxContainer.new()
	side.custom_minimum_size.x = 340
	side.add_theme_constant_override("separation", 6)
	body.add_child(side)
	date_label = UiLayout.label("", 22)
	side.add_child(date_label)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.accessibility_name = "シミュレーションする大会"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.custom_minimum_size.y = 48
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(scroll)
	competition_box = VBoxContainer.new()
	competition_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(competition_box)
	day_button = _button(side, "1日進める")
	matchday_button = _button(side, "次の試合日まで進める")
	pending_button = _button(side, "未消化の試合を計算")
	progress_box = VBoxContainer.new()
	side.add_child(progress_box)
	progress_label = UiLayout.label("", 14)
	progress_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	progress_label.clip_text = true
	progress_box.add_child(progress_label)
	progress_bar = ProgressBar.new()
	progress_bar.accessibility_name = "試合の計算の進み具合"
	progress_box.add_child(progress_bar)
	cancel_button = _button(progress_box, "中止")
	save_button = _button(side, "途中保存")
	back_button = _button(side, "保存してセーブ選択へ")
	message_label = UiLayout.text_area(64)
	message_label.accessibility_name = "操作の結果"
	message_label.size_flags_vertical = Control.SIZE_FILL
	side.add_child(message_label)
	var main: VBoxContainer = VBoxContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 6)
	body.add_child(main)
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(tabs)
	standings_tab = VBoxContainer.new()
	standings_tab.name = "成績"
	standings_tab.add_theme_constant_override("separation", 8)
	tabs.add_child(standings_tab)
	history_button = UiLayout.button(HISTORY_SHOW_TEXT)
	history_button.custom_minimum_size.y = 40
	history_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	history_button.pressed.connect(_on_history_pressed)
	standings_tab.add_child(history_button)
	standings = GodotLeagueStandingsPanel.new()
	# 成績タブの残りの高さいっぱいに広げます（ボタンの下の余りを埋めます）。
	standings.size_flags_vertical = Control.SIZE_EXPAND_FILL
	standings_tab.add_child(standings)
	team_history = GodotLeagueTeamHistoryPanel.new()
	team_history.visible = false
	team_history.size_flags_vertical = Control.SIZE_EXPAND_FILL
	standings_tab.add_child(team_history)
	schedule = GodotLeagueSchedulePanel.new()
	schedule.name = "日程と結果"
	tabs.add_child(schedule)
	# 進行中のセーブのリーグ戦編集（テンプレートは書きません）。
	edit_tab = GodotLeagueProgressEditTab.new()
	tabs.add_child(edit_tab)
	edit_tab.edited.connect(_on_edit_changed)
	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	main.add_child(actions)
	watch_button = _button(actions, "観戦する")
	auto_button = _button(actions, AUTO_OPEN_TEXT)
	auto_button.clip_text = false
	auto_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	auto_button.custom_minimum_size.x = 220
	auto_dialog = GodotLeagueAutoDialog.new()
	auto_dialog.visible = false
	auto_dialog.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(auto_dialog)
	day_button.pressed.connect(_on_day_pressed)
	matchday_button.pressed.connect(_on_matchday_pressed)
	pending_button.pressed.connect(_on_pending_pressed)
	cancel_button.pressed.connect(_on_cancel_pressed)
	save_button.pressed.connect(_on_save_pressed)
	back_button.pressed.connect(_on_back_pressed)
	watch_button.pressed.connect(_on_watch_pressed)
	auto_button.pressed.connect(_on_auto_pressed)
	auto_dialog.start_requested.connect(_on_auto_start)
	auto_dialog.cancelled.connect(_close_auto_dialog)
	schedule.reserve_requested.connect(_on_reserve_requested)
	tabs.tab_changed.connect(_on_tab_changed)
	refresh()


# {
#   責務: [_process: 計算の終わった試合を受け取り、オート中なら1段階進めて、表示を更新します]
#   処理: [1: 計算は隠れている間も受け取ります; 2: オートは画面が見えている間だけ1段階進めます; 3: 変化があれば読み直してフォーカスを整え、観戦の要求があれば最後に通知します]
#   引数: [_delta: 経過秒（使いません）]
#   戻り値: [void]
# }
func _process(_delta: float) -> void:
	if session == null:
		return
	var changed: bool = session.poll()
	if is_visible_in_tree() and auto.step(session):
		changed = true
	if not changed:
		return
	refresh()
	if auto.running:
		_keep_auto_focus()
	elif not session.is_busy():
		_restore_focus()
	_emit_watch_request()


# {
#   責務: [_exit_tree: 画面を外しても裏の計算を止めません（観戦へ移る時も他会場が進み続けるため）]
#   処理: [1: 何もしません。計算の中止はリーグの画面を離れる時にbootstrapのshow_routeで行います]
#   引数: []
#   戻り値: [void]
# }
func _exit_tree() -> void:
	pass


# {
#   責務: [focus_start: 最初の操作へフォーカスを移します]
#   処理: [1: オート中は停止、計算中は中止、観戦できる予約があれば観戦、それ以外は次の試合日のボタンにします]
#   引数: []
#   戻り値: [void]
# }
func focus_start() -> void:
	if auto.running:
		auto_button.grab_focus()
		return
	if session.is_busy():
		cancel_button.grab_focus()
		return
	(matchday_button if watch_button.disabled else watch_button).grab_focus()


# {
#   責務: [refresh: 日付・大会・操作の有効無効・進み具合・表を読み直します]
#   処理: [1: 大会の切替を状態に合わせます; 2: 次の試合日と未消化の件数を文言にします; 3: 計算中とオート中は状態を変える操作を無効にします; 4: 表と結果の文を更新します]
#   引数: []
#   戻り値: [void]
# }
func refresh() -> void:
	var busy: bool = session.is_busy()
	var locked: bool = busy or session.auto_running
	date_label.text = "year%d　%d日目" % [session.state.year, session.state.day]
	_refresh_competitions(locked)
	var next_day: Variant = session.next_day()
	matchday_button.text = "次の試合日なし（1日進む）" if next_day == null else "次の試合日まで進める（%d日目）" % [next_day]
	var pending: int = session.pending_fixtures().size()
	pending_button.text = "未消化の試合を計算（%d件）" % pending
	pending_button.disabled = locked or pending == 0
	for button: Button in [day_button, matchday_button, save_button, back_button]:
		button.disabled = locked
	progress_box.visible = busy
	progress_label.text = session.batch.progress_text()
	progress_label.tooltip_text = progress_label.text
	progress_bar.max_value = maxi(1, session.batch.total)
	progress_bar.value = session.batch.completed
	cancel_button.disabled = session.batch.cancelling
	message_label.text = session.status_text()
	_refresh_watch_button()
	auto_button.text = AUTO_STOP_TEXT if auto.running else AUTO_OPEN_TEXT
	auto_button.accessibility_name = auto_button.text
	# 停止は計算中も押せます。設定を開くのは計算していない時だけです。
	auto_button.disabled = busy and not auto.running
	standings.show_session(session)
	# 戦績は見えている時だけ読み直します（隠れている間は試合が進んでも集計しません）。
	if _team_history_visible():
		team_history.show_session(session, standings.selected_league())
	schedule.show_session(session)
	edit_tab.show_session(session)


# {
#   責務: [_refresh_watch_button: 観戦ボタンに予約の対戦を出し、観戦できる時だけ有効にします]
#   処理: [1: 予約があれば対戦名を文言と読み上げ名に入れます; 2: オート中でなく、現在日までの未消化にある時だけ押せるようにします]
#   引数: []
#   戻り値: [void]
# }
func _refresh_watch_button() -> void:
	var fixture: Dictionary = session.state.fixture_by_id(session.state.watch_fixture_id)
	var text: String = "観戦する"
	if not fixture.is_empty():
		text += "（予約: %s vs %s）" % [str(fixture.get("home_name", "")), str(fixture.get("away_name", ""))]
	watch_button.text = text
	watch_button.tooltip_text = text
	watch_button.accessibility_name = text
	watch_button.disabled = session.auto_running or session.watchable_fixture_id().is_empty()


# {
#   責務: [_button: ボタンを置き場へ足します（読み上げ名は文言のままにします）]
#   処理: [1: ボタンを作り、長い文言は切り詰める設定にして追加します]
#   引数: [parent: 置き場; text: 文言]
#   戻り値: [Button: ボタン]
# }
func _button(parent: Control, text: String) -> Button:
	var button: Button = UiLayout.button(text)
	button.custom_minimum_size.y = 40
	button.clip_text = true
	parent.add_child(button)
	return button


# {
#   責務: [_refresh_competitions: 大会の切替を状態に合わせます。部品は大会が変わらなければ作り直しません]
#   処理: [1: 大会の一覧が変わった時だけ作り直します; 2: 選択と有効無効を反映します]
#   引数: [busy: 計算中かオート中か]
#   戻り値: [void]
# }
func _refresh_competitions(busy: bool) -> void:
	var keys: Array = []
	for name: String in session.state.league_names():
		keys.append("league|" + name)
	for name: String in LeagueSelectionRules.tournament_names(session.state):
		keys.append("tournament|" + name)
	if keys != competition_checks.keys():
		for check: CheckBox in competition_checks.values():
			competition_box.remove_child(check)
			check.queue_free()
		competition_checks.clear()
		for key: String in keys:
			var parts: PackedStringArray = key.split("|", true, 1)
			var check: CheckBox = CheckBox.new()
			check.text = ("リーグ　" if parts[0] == "league" else "トーナメント　") + parts[1]
			check.accessibility_name = check.text + "を進める"
			check.tooltip_text = check.text
			check.clip_text = true
			check.toggled.connect(_on_competition_toggled.bind(parts[0], parts[1]))
			competition_box.add_child(check)
			competition_checks[key] = check
	for key: String in competition_checks:
		var parts: PackedStringArray = key.split("|", true, 1)
		var selected: Dictionary = session.state.selected_leagues if parts[0] == "league" else session.state.selected_tournaments
		var check: CheckBox = competition_checks[key]
		check.set_pressed_no_signal(selected.has(parts[1]))
		check.disabled = busy


# {
#   責務: [_after_operation: 状態を変える操作の後に、表示とフォーカスを整えます]
#   処理: [1: 表示を更新します; 2: 計算が始まれば戻り先を覚えて中止へ移ります]
#   引数: []
#   戻り値: [void]
# }
func _after_operation() -> void:
	var focused: Control = get_viewport().gui_get_focus_owner()
	_leave_confirm = false
	refresh()
	if session.is_busy():
		_return_focus = focused
		cancel_button.grab_focus()


# {
#   責務: [_restore_focus: 計算の後に、覚えた部品へフォーカスを戻します]
#   処理: [1: 非表示の時は何もしません; 2: 戻り先が使えなければ次の試合日のボタンにします]
#   引数: []
#   戻り値: [void]
# }
func _restore_focus() -> void:
	if not is_visible_in_tree():
		return
	var target: Control = _return_focus
	if target == null or not is_instance_valid(target) or not target.is_visible_in_tree() or (target is BaseButton and (target as BaseButton).disabled):
		target = matchday_button
	target.grab_focus()


# {
#   責務: [_on_history_pressed: 順位表とチーム別の戦績を切り替えます]
#   処理: [1: 表示の状態を反転させ、押したボタンの文言と読み上げ名を合わせます; 2: 表示する方の表だけを見せます]
#   引数: []
#   戻り値: [void]
# }
func _on_history_pressed() -> void:
	_show_history = not _show_history
	# 開く時は、隠れている間に進んだ試合を含めて最新の状態で読み直します。
	if _team_history_visible():
		team_history.show_session(session, standings.selected_league())
	history_button.text = HISTORY_HIDE_TEXT if _show_history else HISTORY_SHOW_TEXT
	history_button.accessibility_name = history_button.text
	standings.visible = not _show_history
	team_history.visible = _show_history


# {
#   責務: [_team_history_visible: チーム別の戦績が実際に見えているかを返します]
#   処理: [1: 戦績を表示する設定かを確かめます; 2: 「成績」タブが選ばれているかを確かめます; 3: 両方を満たす時だけtrueにします]
#   引数: []
#   戻り値: [bool: 見えていればtrue]
# }
func _team_history_visible() -> bool:
	return _show_history and tabs.get_current_tab_control() == standings_tab


# {
#   責務: [_on_tab_changed: タブを切り替えた時、戦績が見えるようになったら最新の内容に読み直します]
#   処理: [1: 見えている時だけ戦績を読み直します; 2: 見えていなければ何もしません]
#   引数: [_tab: 選ばれたタブの位置（使いません）]
#   戻り値: [void]
# }
func _on_tab_changed(_tab: int) -> void:
	if _team_history_visible():
		team_history.show_session(session, standings.selected_league())


# {
#   責務: [_on_competition_toggled: 大会の選択を切り替えます]
#   処理: [1: 状態に切替を依頼して表示を整えます]
#   引数: [_pressed: 切替後の値（使いません）; kind: leagueかtournament; competition: 大会名]
#   戻り値: [void]
# }
func _on_competition_toggled(_pressed: bool, kind: String, competition: String) -> void:
	session.toggle(kind, competition)
	_after_operation()


# {
#   責務: [_on_day_pressed: 1日進めます]
#   処理: [1: 状態に依頼して表示を整えます; 2: 予約の試合の日なら観戦を要求します]
#   引数: []
#   戻り値: [void]
# }
func _on_day_pressed() -> void:
	session.advance_day()
	_after_operation()
	_emit_watch_request()


# {
#   責務: [_on_matchday_pressed: 次の試合日まで進めます]
#   処理: [1: 状態に依頼して表示を整えます; 2: 予約の試合の日なら観戦を要求します]
#   引数: []
#   戻り値: [void]
# }
func _on_matchday_pressed() -> void:
	session.advance_matchday()
	_after_operation()
	_emit_watch_request()


# {
#   責務: [_emit_watch_request: 日付を進めて観戦の要求が出ていれば、画面の切替を依頼します]
#   処理: [1: 要求を受け取り、あれば通知します（通知で画面が外れるため、ハンドラの最後に呼びます）]
#   引数: []
#   戻り値: [void]
# }
func _emit_watch_request() -> void:
	var fixture_id: String = session.take_watch_request()
	if not fixture_id.is_empty():
		watch_requested.emit(fixture_id)


# {
#   責務: [_on_watch_pressed: 予約の試合の観戦を要求します]
#   処理: [1: 観戦できる試合があれば通知します]
#   引数: []
#   戻り値: [void]
# }
func _on_watch_pressed() -> void:
	var fixture_id: String = session.watchable_fixture_id()
	if not fixture_id.is_empty():
		watch_requested.emit(fixture_id)


# {
#   責務: [_on_reserve_requested: 観戦予約を切り替えて表示を整えます]
#   処理: [1: 状態に依頼して表示を更新します]
#   引数: [fixture_id: 試合ID]
#   戻り値: [void]
# }
func _on_reserve_requested(fixture_id: String) -> void:
	session.toggle_watch(fixture_id)
	_after_operation()


# {
#   責務: [_on_pending_pressed: 残った試合を計算します]
#   処理: [1: 状態に依頼して表示を整えます]
#   引数: []
#   戻り値: [void]
# }
func _on_pending_pressed() -> void:
	session.compute_pending()
	_after_operation()


# {
#   責務: [_on_cancel_pressed: 計算の中止を要求します]
#   処理: [1: オートを止め、状態に中止を依頼して表示を更新します]
#   引数: []
#   戻り値: [void]
# }
func _on_cancel_pressed() -> void:
	# 中止した試合を続けて計算し直さないように、オートも止めます。
	auto.stop(session)
	session.cancel()
	refresh()


# {
#   責務: [_on_save_pressed: 途中保存します]
#   処理: [1: 状態に依頼して結果を表示します]
#   引数: []
#   戻り値: [void]
# }
func _on_save_pressed() -> void:
	session.save_now()
	_after_operation()


# {
#   責務: [_on_back_pressed: 保存してセーブ選択へ戻ります]
#   処理: [1: オート進行中は何もしません; 2: 保存できれば戻ります; 3: 失敗した1回目は理由を示して留まり、2回目は保存せず戻ります]
#   引数: []
#   戻り値: [void]
# }
func _on_back_pressed() -> void:
	if session.is_busy() or auto.running:
		return
	if _leave_confirm or session.save_now():
		back_requested.emit()
		return
	_leave_confirm = true
	session.message = LEAVE_CONFIRM
	refresh()


# {
#   責務: [_on_edit_changed: リーグ戦編集が行われた時に、離脱の確認を解いて表示を更新します]
#   処理: [1: 離脱の確認を解きます（保存に失敗した後の編集で、もう一度押すと保存せず戻る状態を消します）; 2: 表示を更新します]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func _on_edit_changed() -> void:
	_leave_confirm = false
	refresh()


# {
#   責務: [_keep_auto_focus: オート中にフォーカスが無い部品や無効な部品へ残らないようにします]
#   処理: [1: 見えていない時は何もしません; 2: 使える部品にあればそのまま、なければ停止のボタンへ移します]
#   引数: []
#   戻り値: [void]
# }
func _keep_auto_focus() -> void:
	if not is_visible_in_tree():
		return
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused == null or not focused.is_visible_in_tree() or (focused is BaseButton and (focused as BaseButton).disabled):
		auto_button.grab_focus()


# {
#   責務: [_on_auto_pressed: オート中なら停止し、そうでなければ設定欄を開きます]
#   処理: [1: 停止は計算を止めずオートだけを止めます; 2: 計算中でなければ通常の表示を隠して設定欄を開きます]
#   引数: []
#   戻り値: [void]
# }
func _on_auto_pressed() -> void:
	if auto.running:
		auto.stop(session, LeagueAutoProgress.STOPPED)
		refresh()
		return
	if session.is_busy():
		return
	body.visible = false
	auto_dialog.open(auto.config, LeagueAutoRules.focus_choices(session.state))


# {
#   責務: [_on_auto_start: 設定欄の内容でオート進行を始めます]
#   処理: [1: 設定欄を閉じます; 2: 開始を依頼して表示を整えます（最初の段階は次の更新で行います）]
#   引数: []
#   戻り値: [void]
# }
func _on_auto_start() -> void:
	_close_auto_dialog()
	auto.start(session)
	_leave_confirm = false
	refresh()


# {
#   責務: [_close_auto_dialog: 設定欄を閉じて通常の表示へ戻します]
#   処理: [1: 表示を入れ替え、オートのボタンへフォーカスを移します]
#   引数: []
#   戻り値: [void]
# }
func _close_auto_dialog() -> void:
	auto_dialog.hide()
	body.visible = true
	auto_button.grab_focus()
