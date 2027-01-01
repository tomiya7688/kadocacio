# {
#   責務: [リーグを進める画面を、一時フォルダと差し替えた短い試合計算で検査します]
#   フィールド: [_failures: 失敗した検査の数; _assertions: 実行した検査の数; _mode: 偽の計算の振る舞い（ok・gate・fail）; _permits: gateで完了を許した試合数; _mutex: 許可数の排他; _computed: 偽の計算が終えた試合数]
#   補足: [--data-rootの一時フォルダだけを読み書きします。実際の試合計算は刻み上限を小さくして1回だけ通します]
# }
extends SceneTree

const BOOTSTRAP_SCENE: PackedScene = preload("res://scenes/app/bootstrap.tscn")
const TEAM_SOURCE_FOLDER: String = "teams/kadoka_original_A"
const SAVE_FILE: String = "進行.json"

var _failures: int = 0
var _assertions: int = 0
var _mode: String = "ok"
var _permits: int = 0
var _mutex: Mutex = Mutex.new()
var _computed: int = 0


# {
#   責務: [FinishedKernel: 観戦の試合が終了したと答える偽の試合核です（finish_watchの記録の検査に使います）]
#   処理: [1: observeだけを上書きし、終了の状態と得点を返す]
#   補足: [実際の試合は動かさないため、検査は短く終わります]
# }
class FinishedKernel extends MatchKernel:
	func observe(_after_sequence: int = 0) -> Dictionary:
		return {"snapshot": {"status": {"state": "FULLTIME", "home_score": 2, "away_score": 1}}}


# {
#   責務: [_initialize: 検査を次のフレームに実行します]
#   処理: [1: _runを遅延呼出しします]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: メニューから進行画面まで開き、各操作を順に検査します]
#   処理: [1: チームと2リーグ・1トーナメントの定義を一時フォルダへ置きます; 2: 新規作成して進行画面へ移ります; 3: 配置・進行・中止・失敗・実計算・切替・年度・保存失敗・戻る・後始末を確かめます; 4: 別のセーブで観戦予約と観戦結果の記録を確かめます]
#   引数: []
#   戻り値: [void: 失敗があれば終了コード1にします]
# }
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var at: int = args.find("--data-root")
	if at < 0 or at + 1 >= args.size():
		push_error("--data-root is required")
		quit(2)
		return
	var data_root: String = args[at + 1].replace("\\", "/")
	_copy_teams(data_root)
	OS.set_environment("KADOCALCIO_DATA_ROOT", data_root)
	var app: KadocalcioBootstrap = BOOTSTRAP_SCENE.instantiate() as KadocalcioBootstrap
	root.add_child(app)
	await _settle()
	_expect(app.catalog.teams.size() >= 4, "four valid teams are loaded")
	_write_template(data_root, app.catalog)
	var saved: String = data_root.path_join("user_data/saves").path_join(SAVE_FILE)
	var view: GodotLeagueProgressView = await _open_progress(app)
	if view == null:
		_finish()
		return
	await _check_layout(view)
	await _check_progress_and_cancel(app, view, saved)
	await _check_failure_and_real_match(view)
	_check_cancelled_match(view)
	await _check_toggle_and_watch(view, saved)
	await _check_year_and_save_failure(app, view, saved)
	await _check_shutdown(app)
	await _check_watch(app, data_root.path_join("user_data/saves"))
	await _check_watch_children(app)
	await _check_watch_close_save(app, data_root.path_join("user_data/saves"))
	await _check_close_recovery(app, data_root.path_join("user_data/saves"))
	await _check_regressions(app)
	await _check_free_stops_children(app)
	_finish()


# {
#   責務: [_open_progress: メニューから新規作成して進行画面を開きます]
#   処理: [1: リーグ開始画面で作成します; 2: 進行のボタンが有効になることを確かめて押します; 3: 試合計算を差し替えます]
#   引数: [app: 起動した画面]
#   戻り値: [GodotLeagueProgressView: 進行画面（開けなければnull）]
# }
func _open_progress(app: KadocalcioBootstrap) -> GodotLeagueProgressView:
	await _click((app.page as GodotMainMenuView).route_buttons[0])
	var start: GodotLeagueStartView = app.page as GodotLeagueStartView
	_expect(start.progress_button.disabled, "progress is disabled before a save is loaded")
	start.name_field.text = "進行"
	await _click(start.create_button)
	_expect(not start.progress_button.disabled and start.progress_button.has_focus(), "create enables and focuses progress")
	await _click(start.progress_button)
	_expect(app.current_route == "league_progress" and app.page is GodotLeagueProgressView, "progress screen opens")
	var view: GodotLeagueProgressView = app.page as GodotLeagueProgressView
	if view == null:
		return null
	view.session.batch.play = _fake_play
	_expect(view.matchday_button.has_focus() and view.matchday_button.text.contains("14日目"), "next matchday is offered: " + view.matchday_button.text)
	_expect(view.competition_checks.size() == 3, "two leagues and one tournament are listed")
	return view


# {
#   責務: [_check_layout: 3つの窓の大きさで、操作部品が画面内に収まり重ならないことを確かめます]
#   処理: [1: 両方のタブと計算中の表示について、見えている部品の矩形を調べます]
#   引数: [view: 進行画面]
#   戻り値: [void]
# }
func _check_layout(view: GodotLeagueProgressView) -> void:
	var original: Vector2i = root.size
	for size: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = size
		for tab: int in 2:
			view.tabs.current_tab = tab
			for busy: bool in [false, true]:
				view.progress_box.visible = busy
				await _settle()
				_expect_fits(view, "%s tab%d busy=%s" % [size, tab, busy])
	root.size = original
	view.tabs.current_tab = 0
	view.refresh()
	await _settle()


# {
#   責務: [_expect_fits: 主要な部品が画面内にあり、互いに重ならないことを確かめます]
#   処理: [1: 見えている部品の矩形を画面の矩形と比べます; 2: 2つずつの重なりを調べます]
#   引数: [view: 進行画面; context: 失敗時の状況]
#   戻り値: [void]
# }
func _expect_fits(view: GodotLeagueProgressView, context: String) -> void:
	var controls: Array = [view.date_label, view.day_button, view.matchday_button, view.pending_button, view.progress_label,
		view.cancel_button, view.auto_button, view.save_button, view.back_button, view.message_label, view.tabs,
		view.standings.table, view.standings.league_select, view.schedule.fixture_list, view.schedule.result_list,
		view.schedule.reserve_button, view.watch_button, view.history_button, view.team_history.year_select,
		view.team_history.previous_button, view.team_history.next_button, view.team_history.team_select, view.team_history.ranks, view.team_history.results]
	var visible: Array = controls.filter(func(control: Control) -> bool: return control.is_visible_in_tree())
	var screen: Rect2 = view.get_global_rect().grow(0.5)
	for control: Control in visible:
		_expect(screen.encloses(control.get_global_rect()), "inside %s: %s %s" % [context, control.name, control.get_global_rect()])
	for first: int in visible.size():
		for second: int in range(first + 1, visible.size()):
			var a: Control = visible[first]
			var b: Control = visible[second]
			if a.is_ancestor_of(b) or b.is_ancestor_of(a):
				continue
			_expect(not a.get_global_rect().grow(-0.5).intersects(b.get_global_rect().grow(-0.5)), "no overlap %s: %s / %s" % [context, a.name, b.name])


# {
#   責務: [_check_progress_and_cancel: 1日進行、大会の追加、計算中の無効化、中止、残りの扱いを確かめます]
#   処理: [1: 1日進めて保存を確かめます; 2: Bリーグを足して次の試合日へ進め、1試合だけ完了させて中止します; 3: 進行の確認と残りの計算を確かめます]
#   引数: [app: 起動した画面; view: 進行画面; saved: セーブのパス]
#   戻り値: [void]
# }
func _check_progress_and_cancel(app: KadocalcioBootstrap, view: GodotLeagueProgressView, saved: String) -> void:
	await _click(view.day_button)
	_expect(view.session.state.day == 2 and (_saved(saved)["day"] as float) == 2.0, "one day is advanced and saved")
	await _click(view.competition_checks["league|Bリーグ"] as CheckBox)
	_expect(view.session.state.selected_leagues.has("Bリーグ") and not view.session.is_busy(), "adding a league before matches computes nothing")
	_set_mode("gate")
	await _click(view.matchday_button)
	_expect(view.session.state.day == 14 and view.session.is_busy(), "matchday starts calculating")
	_expect(view.progress_label.text.contains("0/2") and view.cancel_button.has_focus(), "progress and cancel: " + view.progress_label.text)
	_expect(view.day_button.disabled and view.matchday_button.disabled and view.pending_button.disabled and view.save_button.disabled
		and view.back_button.disabled and (view.competition_checks["league|Aリーグ"] as CheckBox).disabled, "state changing controls are disabled")
	view.session.advance_day()
	view.session.toggle("league", "Aリーグ")
	_expect(view.session.state.day == 14 and view.session.state.selected_leagues.has("Aリーグ"), "the session refuses changes while busy")
	_permit()
	await _wait_until(func() -> bool: return view.session.batch.completed >= 1)
	_expect(view.progress_label.text.contains("1/2"), "one of two is done: " + view.progress_label.text)
	_expect(_played(_saved(saved)["fixtures"] as Array) == 1, "each match is saved as soon as it ends")
	await _click(view.cancel_button)
	await _wait_until(func() -> bool: return not view.session.is_busy())
	_expect(view.message_label.text.contains("中止しました") and _played(view.session.state.fixtures) == 1, "cancel discards the running match: " + view.message_label.text)
	_expect(view.pending_button.text.contains("1件") and not view.pending_button.disabled, "the rest can be calculated: " + view.pending_button.text)
	await _click(view.matchday_button)
	_expect(view.session.state.day == 14 and view.message_label.text.contains("もう一度"), "advancing past unplayed matches asks first")
	_set_mode("ok")
	await _click(view.pending_button)
	await _wait_until(func() -> bool: return not view.session.is_busy())
	_expect(_played(view.session.state.fixtures) == 2 and view.pending_button.disabled, "the rest is calculated")
	_expect(view.schedule.result_list.item_count == 2 and view.standings.table.get_root().get_child_count() == 2, "results and table are shown")
	_expect(app.current_route == "league_progress", "still on progress")


# {
#   責務: [_check_failure_and_real_match: 失敗の表示と、実際の試合計算の短い通しを確かめます]
#   処理: [1: 失敗する計算でBリーグの外れた状態の試合を残します; 2: 実際のplay_matchを刻み上限2で通して未消化のままになることを確かめます; 3: 成功する計算で消化します]
#   引数: [view: 進行画面]
#   戻り値: [void]
# }
func _check_failure_and_real_match(view: GodotLeagueProgressView) -> void:
	await _click(view.competition_checks["league|Bリーグ"] as CheckBox)
	_set_mode("fail")
	await _click(view.matchday_button)
	await _wait_until(func() -> bool: return not view.session.is_busy())
	var day: int = view.session.state.day
	var left: int = view.session.pending_fixtures().size()
	_expect(left > 0 and view.message_label.text.contains("失敗しました") and view.message_label.text.contains("偽の失敗"), "failure is reported: " + view.message_label.text)
	view.session.batch.play = Callable()
	view.session.batch.step_limit = 2
	await _click(view.pending_button)
	await _wait_until(func() -> bool: return not view.session.is_busy(), 30000)
	_expect(view.session.pending_fixtures().size() == left and view.message_label.text.contains("最後まで進みません"), "a real short match stays unplayed: " + view.message_label.text)
	view.session.batch.play = _fake_play
	_set_mode("ok")
	await _click(view.pending_button)
	await _wait_until(func() -> bool: return not view.session.is_busy())
	_expect(view.session.pending_fixtures().is_empty() and view.session.state.day == day, "retry finishes the same day")


# {
#   責務: [_check_cancelled_match: 実際のplay_matchが中止の確認で止まり、結果が記録されないことを確かめます]
#   処理: [1: 未消化の試合を常に中止する確認で計算します; 2: 適用しても未消化のままであることを確かめます]
#   引数: [view: 進行画面]
#   戻り値: [void]
# }
func _check_cancelled_match(view: GodotLeagueProgressView) -> void:
	var state: LeagueSeasonState = view.session.state
	var open: Array = state.fixtures.filter(func(entry: Dictionary) -> bool: return entry.get("played") != true)
	var fixture: Dictionary = open[0]
	var result: Dictionary = LeagueMatchSimulator.play_match(fixture, state.choices_by_id[str(fixture["home_id"])] as Dictionary,
		state.choices_by_id[str(fixture["away_id"])] as Dictionary, 400, 1.0, func() -> bool: return true)
	_expect(result["finish_reason"] == "cancelled" and result["fulltime"] == false and result["engine_steps"] == 0, "a cancelled match stops early: " + str(result))
	LeagueSeasonProgress.apply_headless_results(state, [result])
	_expect(fixture.get("played") != true, "a cancelled result is not recorded")


# {
#   責務: [_check_toggle_and_watch: 大会を戻した時の過去の試合の計算と、観戦予約の扱いを確かめます]
#   処理: [1: Bリーグを足し直して過去の試合が計算されることを確かめます; 2: トーナメントを外して戻すと計算されることを確かめます]
#   引数: [view: 進行画面; saved: セーブのパス]
#   戻り値: [void]
# }
func _check_toggle_and_watch(view: GodotLeagueProgressView, saved: String) -> void:
	# Bリーグを外したまま最終節（330日目）を過ぎ、戻した時に過去の試合が残る状況を作ります。
	for attempt: int in 6:
		if view.session.state.day < 330:
			await _click(view.matchday_button)
			await _wait_until(func() -> bool: return not view.session.is_busy())
	var before: int = _played(view.session.state.fixtures)
	await _click(view.competition_checks["league|Bリーグ"] as CheckBox)
	await _wait_until(func() -> bool: return not view.session.is_busy())
	_expect(_played(view.session.state.fixtures) > before and view.session.pending_fixtures().is_empty(), "overdue matches are calculated")
	await _click(view.competition_checks["tournament|杯"] as CheckBox)
	_expect(not view.session.state.selected_tournaments.has("杯") and not (_saved(saved)["selected_tournaments"] as Array).has("杯"), "tournament is turned off and saved")
	await _click(view.competition_checks["tournament|杯"] as CheckBox)
	await _wait_until(func() -> bool: return not view.session.is_busy())
	_expect(view.session.state.selected_tournaments.has("杯") and view.session.pending_fixtures().is_empty(), "tournament is turned on again")


# {
#   責務: [_check_year_and_save_failure: 年度またぎ、年の切替、保存の失敗、戻る操作を確かめます]
#   処理: [1: 365日目から1日進めて前年の順位表を表示します; 2: 保存できない状態で途中保存と戻るを操作します; 3: 戻った画面の一覧とフォーカスを確かめます]
#   引数: [app: 起動した画面; view: 進行画面; saved: セーブのパス]
#   戻り値: [void]
# }
func _check_year_and_save_failure(app: KadocalcioBootstrap, view: GodotLeagueProgressView, saved: String) -> void:
	view.session.state.day = LeagueSeasonProgress.YEAR_DAYS
	for attempt: int in 2:
		if view.session.state.year == 1:
			await _click(view.day_button)
	await _wait_until(func() -> bool: return not view.session.is_busy())
	_expect(view.session.state.year == 2 and view.date_label.text.contains("year2"), "the year rolls over: " + view.date_label.text)
	_expect(view.standings.year_select.item_count == 2, "both years can be chosen")
	view.standings.year_select.select(1)
	view.standings.year_select.item_selected.emit(1)
	_expect(view.standings.table.get_root().get_child_count() == 2 and view.standings.year_select.get_item_text(1).contains("最終成績"), "last year's table is shown")
	await _check_team_history(view)
	view.session.store.failed_save_path = view.session.store.save_path
	await _click(view.save_button)
	_expect(view.message_label.text.contains("保存に失敗しました"), "save failure is shown: " + view.message_label.text)
	await _click(view.back_button)
	_expect(app.current_route == "league_progress" and view.message_label.text.contains("保存せず"), "the first back stays on failure")
	view.session.store.failed_save_path = ""
	await _click(view.save_button)
	_expect(view.message_label.text == "途中保存しました" and (_saved(saved)["year"] as float) == 2.0, "save works again")
	await _click(view.back_button)
	var start: GodotLeagueStartView = app.page as GodotLeagueStartView
	_expect(app.current_route == "league_start" and start != null, "back returns to the save screen")
	_expect(start.progress_button.has_focus() and start.save_list.get_item_text(0).contains("year2") and start.detail.text.contains("2年目"), "the list is refreshed and focus is kept")


# {
#   責務: [_check_team_history: チーム別の戦績の切替・年度とチームの保持・結果の更新・配置・キーボードでの切替を確かめます]
#   処理: [1: 表示の切替と文言を確かめ、既定のチームが一覧にあることを確かめます; 2: 次と前のチームを押し、末尾から先頭へ回ることを確かめます; 3: 過去の年を選んでも同じチームを保つことを確かめます; 4: 今季の未消化の試合を1件記録し、表が増えて年度とチームが保たれることを確かめます; 5: 2つの窓の大きさで収まりを確かめ、Enterで順位表へ戻します]
#   引数: [view: 進行画面]
#   戻り値: [void]
# }
func _check_team_history(view: GodotLeagueProgressView) -> void:
	var panel: GodotLeagueTeamHistoryPanel = view.team_history
	var ids: Array = []
	for team: Variant in LeagueTeamHistory.historical_teams(view.session.state):
		ids.append(str((team as Dictionary)["team_id"]))
	await _click(view.history_button)
	_expect(panel.visible and not view.standings.visible and view.history_button.text == "順位表に戻る", "the team history replaces the standings")
	_expect(view.history_button.has_focus(), "focus stays on the toggle")
	var first: String = panel.selected_team_id()
	_expect(ids.has(first), "the default team is one of the teams: " + first)
	var index: int = ids.find(first)
	await _click(panel.next_button)
	_expect(panel.selected_team_id() == ids[(index + 1) % ids.size()], "the next team is chosen")
	await _click(panel.previous_button)
	_expect(panel.selected_team_id() == first, "the previous team returns")
	await _click(panel.previous_button)
	_expect(panel.selected_team_id() == ids[(index - 1 + ids.size()) % ids.size()], "the previous team wraps around")
	_expect(_select_synced(panel, ids), "the team list shows the same team as the buttons")
	_expect(panel.team_select.accessibility_name == "戦績のチーム" and panel.team_select.item_count == ids.size(), "the team list has every team and a name")
	_expect(_no_null_label(panel.team_select), "the team list shows no <null> text")
	_expect(GodotLeagueTeamHistoryPanel.first_team_id([7, {"team_id": null}, {"team_id": "t9"}]) == "t9", "the top team skips non-dictionary and null rows")
	_expect(GodotLeagueTeamHistoryPanel.first_team_id([]) == "" and GodotLeagueTeamHistoryPanel.first_team_id([{"team_id": null}]) == "", "no top team gives an empty id")
	await _click(panel.next_button)
	var chosen: String = panel.selected_team_id()
	var past: int = view.session.state.year - 1
	panel.year_select.select(1)
	panel.year_select.item_selected.emit(1)
	_expect(panel.selected_year() == past and panel.selected_team_id() == chosen, "a past year keeps the chosen team")
	var past_rows: int = LeagueTeamHistory.team_standings_for_year(view.session.state, chosen, past).size()
	_expect(_tree_rows(panel.ranks) == past_rows, "the past year's ranks are listed in full")
	var current: int = view.session.state.year
	panel.year_select.select(0)
	panel.year_select.item_selected.emit(0)
	var fixture: Dictionary = _first_unplayed(view.session.state)
	var target: String = str(fixture.get("home_id", ""))
	_expect(ids.has(target), "an unplayed fixture of this season exists")
	await _select_team(panel, target, ids)
	var before: int = _tree_rows(panel.results)
	var builds: int = panel.team_list_build_count
	LeagueSeasonProgress.record_result(view.session.state, fixture, 1, 0, false)
	view.refresh()
	await _settle()
	_expect(_tree_rows(panel.results) == before + 1 and panel.selected_year() == current and panel.selected_team_id() == target, "a played result is shown after a refresh and the year and team are kept")
	_expect(panel.team_list_build_count == builds, "a played match does not rebuild the team list")
	_expect(_select_synced(panel, ids), "the team list follows the chosen team after a refresh")
	await _click(view.history_button)
	var shows: int = panel.show_count
	view.refresh()
	await _settle()
	_expect(panel.show_count == shows and not panel.visible, "a hidden history is not read on refresh")
	await _click(view.history_button)
	_expect(panel.show_count == shows + 1 and panel.visible and _tree_rows(panel.results) == before + 1, "opening the history reads the latest state")
	panel.team_select.grab_focus()
	var select_id: int = panel.team_select.get_instance_id()
	var select_count: int = panel.team_select.item_count
	view.refresh()
	await _settle()
	_expect(panel.team_select.has_focus() and panel.team_select.get_instance_id() == select_id and panel.team_select.item_count == select_count, "a refresh with the same teams keeps the list and its focus")
	# 日程タブを開いている間は、戦績を読まずに、成績タブへ戻った時に最新の結果を出します。
	var standings_index: int = view.tabs.get_tab_idx_from_control(view.standings_tab)
	var schedule_index: int = view.tabs.get_tab_idx_from_control(view.schedule)
	view.tabs.current_tab = schedule_index
	await _settle()
	var reads_on_schedule: int = panel.show_count
	var unplayed_for_target: Dictionary = _first_unplayed_of(view.session.state, target)
	_expect(not unplayed_for_target.is_empty(), "an unplayed fixture of the chosen team exists for the tab check")
	LeagueSeasonProgress.record_result(view.session.state, unplayed_for_target, 0, 1, false)
	view.refresh()
	await _settle()
	_expect(panel.show_count == reads_on_schedule, "the team history is not read while the schedule tab is open")
	var rows_before_tab: int = _tree_rows(panel.results)
	view.tabs.current_tab = standings_index
	await _settle()
	_expect(panel.show_count == reads_on_schedule + 1 and _tree_rows(panel.results) == rows_before_tab + 1, "returning to the standings tab shows the latest results")
	var original: Vector2i = root.size
	for size: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720)]:
		root.size = size
		view.tabs.current_tab = 0
		await _settle()
		_expect_fits(view, "team history %s" % size)
	root.size = original
	view.history_button.grab_focus()
	await _key(KEY_ENTER)
	_expect(view.standings.visible and not panel.visible and view.history_button.text == "チーム別の戦績を見る", "Enter returns to the standings")
	# 順位表は、成績タブの残りの高さいっぱいに広がります（下端が成績タブの下端と揃います）。
	for size: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720)]:
		root.size = size
		view.tabs.current_tab = 0
		await _settle()
		var tab_bottom: float = view.standings_tab.global_position.y + view.standings_tab.size.y
		var table_bottom: float = view.standings.global_position.y + view.standings.size.y
		_expect(absf(tab_bottom - table_bottom) <= 2.0, "the standings table fills the rest of the tab at %s" % size)
	root.size = original


# {
#   責務: [_first_unplayed_of: 指定のチームが関わる未消化の試合を最初の1件返します（無ければ空の辞書）]
#   処理: [1: 試合を順に調べ、消化済みでなく指定のチームが home か away のものを返します; 2: 無ければ空の辞書を返します]
#   引数: [state: リーグ進行の状態; team_id: チームID]
#   戻り値: [Dictionary: 試合の辞書（無ければ空）]
# }
func _first_unplayed_of(state: LeagueSeasonState, team_id: String) -> Dictionary:
	for fixture: Dictionary in state.fixtures:
		if fixture.get("played") != true and (str(fixture.get("home_id", "")) == team_id or str(fixture.get("away_id", "")) == team_id):
			return fixture
	return {}


# {
#   責務: [_first_unplayed: 今季の未消化の試合を最初の1件返します（無ければ空の辞書）]
#   処理: [1: 試合を順に調べ、消化済みでないものを返します; 2: 無ければ空の辞書を返します]
#   引数: [state: リーグ進行の状態]
#   戻り値: [Dictionary: 試合の辞書（無ければ空）]
# }
func _first_unplayed(state: LeagueSeasonState) -> Dictionary:
	for fixture: Dictionary in state.fixtures:
		if fixture.get("played") != true:
			return fixture
	return {}


# {
#   責務: [_select_team: 戦績のチームを次へ押して、指定のチームを選びます]
#   処理: [1: 選んでいるチームが指定と同じになるまで次へを押します; 2: 一覧の数を超えたら止めます]
#   引数: [panel: チーム別の戦績; team_id: 選ぶチームID; ids: 全チームのID]
#   戻り値: [void]
# }
func _select_team(panel: GodotLeagueTeamHistoryPanel, team_id: String, ids: Array) -> void:
	for _step: int in ids.size():
		if panel.selected_team_id() == team_id:
			return
		await _click(panel.next_button)


# {
#   責務: [_select_synced: チーム選択の行が、選んでいるチームと同じ位置かを返します]
#   処理: [1: 一覧の中の位置と選択の行を比べます]
#   引数: [panel: チーム別の戦績; ids: 全チームのID（一覧の順）]
#   戻り値: [bool: 同じならtrue]
# }
func _select_synced(panel: GodotLeagueTeamHistoryPanel, ids: Array) -> bool:
	return panel.team_select.selected == ids.find(panel.selected_team_id())


# {
#   責務: [_no_null_label: 選択の行に"<null>"が無いかを返します]
#   処理: [1: 全ての行の文字を調べます; 2: 1つでも含めば偽にします]
#   引数: [select: チーム選択]
#   戻り値: [bool: 含まなければtrue]
# }
func _no_null_label(select: OptionButton) -> bool:
	for index: int in select.item_count:
		if select.get_item_text(index).contains("<null>"):
			return false
	return true


# {
#   責務: [_tree_rows: 表の行数を返します（行が無い時は0）]
#   処理: [1: 根の項目が無ければ0; 2: 根の子の数を返します]
#   引数: [tree: 行数を数える表]
#   戻り値: [int: 行数]
# }
func _tree_rows(tree: Tree) -> int:
	var root_item: TreeItem = tree.get_root()
	return 0 if root_item == null else root_item.get_child_count()



# {
#   責務: [_check_shutdown: 計算中にアプリを終える・画面を外す時に、スレッドが残らないことを確かめます]
#   処理: [1: 計算中に閉じる操作を送り、終了の前に待ち合わせたことを確かめます; 2: 計算中に画面を切り替えて同じことを確かめます]
#   引数: [app: 起動した画面]
#   戻り値: [void]
# }
func _check_shutdown(app: KadocalcioBootstrap) -> void:
	var quits: Array = []
	app.quit_action = func() -> void: quits.append(true)
	for way: String in ["close", "route"]:
		await _click((app.page as GodotLeagueStartView).progress_button)
		var view: GodotLeagueProgressView = app.page as GodotLeagueProgressView
		var session: LeagueProgressSession = view.session
		session.batch.play = _fake_play
		_set_mode("gate")
		# 1回目の中止で残った試合は、2回目は「未消化の試合を計算」から始めます。
		await _click(view.matchday_button if session.pending_fixtures().is_empty() else view.pending_button)
		_expect(session.is_busy(), "busy before " + way)
		if way == "close":
			app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
			_expect(quits.size() == 1, "close quits after joining")
		else:
			app.show_route("league_start")
		_expect(not session.is_busy(), "the thread is joined on " + way)
		if way == "close":
			app.show_route("league_start")
		await _settle()


# {
#   責務: [_check_regressions: 観戦・速報・設定・速報のEscの不具合の回帰を、短い偽の計算で確かめます]
#   処理: [1: 計算の後も速報を残し次の計算で空にする; 2: 欠けたチームの試合を0-0で記録する; 3: 失敗した他会場を観戦の後に計算し直す; 4: 進行の開き直しで保存の失敗を引き継ぐ; 5: 計算中の設定変更を次の計算へ回す; 6: Escで速報だけを閉じる]
#   引数: [app: 起動した画面]
#   戻り値: [void]
# }
func _check_regressions(app: KadocalcioBootstrap) -> void:
	await _check_last_statuses(app)
	await _check_watch_walkover(app)
	await _check_watch_resume_after_failure(app)
	await _check_reopen_keeps_failure(app)
	await _check_settings_apply_next_batch(app)
	await _check_escape_closes_other_matches(app)


# {
#   責務: [_poll_idle: 進行のpollを1回呼び、計算の組が無くなったかを返します（待ち条件に使います）]
#   処理: [1: pollを呼ぶ; 2: 計算中でなければtrueを返す]
#   引数: [session: 進行の状態]
#   戻り値: [bool: 計算が終わったらtrue]
# }
func _poll_idle(session: LeagueProgressSession) -> bool:
	session.poll()
	return not session.is_busy()


# {
#   責務: [_watch_done: 観戦に合わせる計算へ表の試合の終了を渡し、計算の組が無くなったかを返します（待ち条件に使います）]
#   処理: [1: 表の試合が終わったものとして最高速にし、pollを呼ぶ; 2: 計算中でなければtrueを返す]
#   引数: [session: 進行の状態]
#   戻り値: [bool: 計算が終わったらtrue]
# }
func _watch_done(session: LeagueProgressSession) -> bool:
	session.watch_tick(0.0, true)
	return not session.is_busy()


# {
#   責務: [_check_last_statuses: 計算が終わった後も速報が残り、次の計算の開始で空に戻ることを確かめます]
#   処理: [1: 次の試合日の試合を偽の計算で終えるまで待つ; 2: 終わった後の速報の件数を見る; 3: 空の計算を始めて空に戻ることを見る]
#   引数: [app: 起動した画面]
#   戻り値: [void]
# }
func _check_last_statuses(app: KadocalcioBootstrap) -> void:
	var view: GodotLeagueProgressView = await _new_league_save(app, "回帰A")
	var session: LeagueProgressSession = view.session
	session.batch.play = _fake_play
	_set_mode("ok")
	var fixtures: Array = session.next_fixtures()
	_expect(not fixtures.is_empty(), "a matchday has fixtures for the regression")
	session.batch.start(fixtures)
	await _wait_until(_poll_idle.bind(session), 30000)
	_expect(not session.batch.is_busy() and session.batch.live_statuses().size() == fixtures.size(), "the statuses stay after the calculation ends: %d" % session.batch.live_statuses().size())
	session.batch.start([])
	_expect(session.batch.live_statuses().is_empty(), "the next start clears the statuses")


# {
#   責務: [_reserve_for_watch: 次の試合日の1試合を観戦に予約し、日を進めて観戦の要求を受け取ります]
#   処理: [1: 試合を予約する; 2: 日を進める; 3: 観戦の要求の試合IDを返す]
#   引数: [session: 進行の状態; fixture_id: 予約する試合ID]
#   戻り値: [String: 観戦へ移る要求の試合ID（無ければ空）]
# }
func _reserve_for_watch(session: LeagueProgressSession, fixture_id: String) -> String:
	session.toggle_watch(fixture_id)
	session.advance_matchday()
	return session.take_watch_request()


# {
#   責務: [_check_watch_walkover: 観戦の時に、欠けたチームの試合を0-0で記録することを確かめます]
#   処理: [1: 同じ日の2試合のうち1試合のチームを欠けさせる; 2: 観戦を始めて欠けた試合が0-0で記録されたかを見る]
#   引数: [app: 起動した画面]
#   戻り値: [void]
# }
func _check_watch_walkover(app: KadocalcioBootstrap) -> void:
	var view: GodotLeagueProgressView = await _new_league_save(app, "回帰B")
	var session: LeagueProgressSession = view.session
	session.batch.play = _fake_play
	_set_mode("ok")
	var day: Array = session.next_fixtures()
	_expect(day.size() >= 2, "the matchday has two matches")
	if day.size() < 2:
		return
	var watched_id: String = str((day[0] as Dictionary)["id"])
	var other: Dictionary = day[1] as Dictionary
	_expect(_reserve_for_watch(session, watched_id) == watched_id, "the watch request is taken")
	session.state.choices_by_id.erase(str(other["home_id"]))
	_expect(not session.begin_watch(watched_id) and not session.is_busy(), "no calculation starts for a teamless match")
	var recorded: Dictionary = session.state.fixture_by_id(str(other["id"]))
	_expect(recorded.get("played") == true and recorded.get("home_score") == 0 and recorded.get("away_score") == 0, "the teamless match is recorded as 0-0")


# {
#   責務: [_check_watch_resume_after_failure: 観戦の時に失敗した他会場を、観戦の後にもう一度計算することを確かめます]
#   処理: [1: 他会場を失敗させて観戦を始める; 2: 観戦を記録すると、残りの試合が計算されて直近の結果が揃うことを見る]
#   引数: [app: 起動した画面]
#   戻り値: [void]
# }
func _check_watch_resume_after_failure(app: KadocalcioBootstrap) -> void:
	var view: GodotLeagueProgressView = await _new_league_save(app, "回帰C")
	var session: LeagueProgressSession = view.session
	session.batch.play = _fake_play
	var day: Array = session.next_fixtures()
	if day.size() < 2:
		_expect(false, "the matchday has two matches")
		return
	var watched_id: String = str((day[0] as Dictionary)["id"])
	var other_id: String = str((day[1] as Dictionary)["id"])
	_expect(_reserve_for_watch(session, watched_id) == watched_id, "the watch request is taken (failure case)")
	_set_mode("fail")
	session.begin_watch(watched_id)
	# 観戦の画面が無いため、表の試合が終わったことを直接渡して他会場を最後まで進めます。
	await _wait_until(_watch_done.bind(session), 30000)
	_expect(session.state.fixture_by_id(other_id).get("played") != true and session.batch.failures().size() == 1, "the failed match stays unplayed")
	_set_mode("ok")
	_expect(session.finish_watch(watched_id, FinishedKernel.new()), "the watched match is recorded")
	await _wait_until(_poll_idle.bind(session), 30000)
	_expect(session.state.fixture_by_id(other_id).get("played") == true, "the failed match is calculated after the watch")
	_expect(session.state.last_results.size() == day.size(), "the results of the day are kept: %d" % session.state.last_results.size())


# {
#   責務: [_check_reopen_keeps_failure: 進行を開き直した時に、保存の失敗と失敗した試合の文を同じセーブで引き継ぎ、別のセーブでは引き継がないことを確かめます]
#   処理: [1: 失敗する計算を終えて保存の失敗を控える; 2: 同じ状態で開き直して引き継ぎを見る; 3: 別の状態で開いて引き継がないことを見る]
#   引数: [app: 起動した画面]
#   戻り値: [void]
# }
func _check_reopen_keeps_failure(app: KadocalcioBootstrap) -> void:
	var view: GodotLeagueProgressView = await _new_league_save(app, "回帰D")
	app._league_session.batch.play = _fake_play
	_set_mode("fail")
	var first: LeagueProgressSession = app._league_session.open_progress()
	first.batch.start(first.next_fixtures())
	await _wait_until(_poll_idle.bind(first), 30000)
	first.save_error = "偽の保存失敗"
	var second: LeagueProgressSession = app._league_session.open_progress()
	_expect(second.save_error == "偽の保存失敗", "the save error is carried over")
	_expect(second.message.contains("裏試合の処理に失敗しました"), "the failure message is carried over: " + second.message)
	var saved: LeagueSeasonState = app._league_session.current_state
	app._league_session.current_state = LeagueSeasonState.new()
	var other: LeagueProgressSession = app._league_session.open_progress()
	app._league_session.current_state = saved
	_expect(other.save_error.is_empty() and other.message.is_empty(), "another save does not carry over")
	_set_mode("ok")
	_expect(view != null, "the regression save is open")


# {
#   責務: [_check_settings_apply_next_batch: 計算中に設定を変えても計算は変わらず、次の計算の最初に新しい設定が入ることを確かめます]
#   処理: [1: 計算を待たせた状態で設定を変えて閉じる; 2: 計算中の値が変わらないことを見る; 3: 計算を終えて次を始め、新しい値が入ることを見る]
#   引数: [app: 起動した画面]
#   戻り値: [void]
# }
func _check_settings_apply_next_batch(app: KadocalcioBootstrap) -> void:
	var view: GodotLeagueProgressView = await _new_league_save(app, "回帰E")
	var session: LeagueProgressSession = view.session
	session.batch.play = _fake_play
	_set_mode("gate")
	session.batch.start(session.next_fixtures())
	_expect(session.is_busy(), "the calculation waits at the gate")
	var before_cpu: int = session.batch.cpu_limit_percent
	var before_mode: String = session.batch.simulation_mode
	var wanted_cpu: int = 50 if before_cpu != 50 else 60
	var wanted_mode: String = ""
	for mode_name: String in LeagueSimulationMode.modes().keys():
		if mode_name != before_mode:
			wanted_mode = mode_name
			break
	app.preferences.cpu_limit = wanted_cpu
	app.preferences.simulation_mode = wanted_mode
	app.close_settings()
	_expect(session.batch.cpu_limit_percent == before_cpu and session.batch.simulation_mode == before_mode, "the running calculation keeps its settings")
	_set_mode("ok")
	await _wait_until(_poll_idle.bind(session), 30000)
	session.batch.start([])
	_expect(session.batch.cpu_limit_percent == LeagueWorkerBudget.normalize_cpu_limit(wanted_cpu) and session.batch.simulation_mode == wanted_mode, "the next calculation applies the settings")


# {
#   責務: [_check_escape_closes_other_matches: 観戦中に速報を開いてEscを押すと速報だけが閉じ、無い時は何もしないことを確かめます]
#   処理: [1: 観戦の画面を開いて速報を開く; 2: close_on_escapeで閉じ、もう一度は偽を返すことを見る; 3: 観戦から戻る]
#   引数: [app: 起動した画面]
#   戻り値: [void]
# }
func _check_escape_closes_other_matches(app: KadocalcioBootstrap) -> void:
	var view: GodotLeagueProgressView = await _new_league_save(app, "回帰F")
	view.session.batch.play = _fake_play
	_set_mode("ok")
	await _reserve_and_advance(app)
	var watching: GodotMatchView = app.page as GodotMatchView
	if watching == null:
		_expect(false, "the watch opens for the escape check")
		return
	watching.toggle_other_matches()
	_expect(watching.other_matches != null and watching.other_matches.visible, "the other matches open")
	_expect(watching.close_on_escape() and not watching.other_matches.visible, "escape closes the other matches")
	_expect(not watching.close_on_escape(), "escape without the other matches does nothing")
	await _leave_match(watching)


# {
#   責務: [_check_free_stops_children: 計算中に閉じる操作を経ずに画面を解放しても、計算の組が止まり子が残らないことを確かめます]
#   処理: [1: 進行画面を開き（無ければ）計算を始める; 2: 画面を解放して待ち、計算が止まっていることを確かめる]
#   引数: [app: 起動した画面（この検査の後は使いません）]
#   戻り値: [void]
# }
func _check_free_stops_children(app: KadocalcioBootstrap) -> void:
	# 直前の閉じる検査の後は画面が無いことがあるため、進行画面を開き直します。
	if not app.page is GodotLeagueProgressView:
		app.show_route("league_progress")
		await _settle()
	var view: GodotLeagueProgressView = app.page as GodotLeagueProgressView
	var session: LeagueProgressSession = view.session
	session.batch.play = _fake_play
	_set_mode("gate")
	await _click(view.matchday_button if session.pending_fixtures().is_empty() else view.pending_button)
	_expect(session.is_busy(), "busy before the app is freed")
	var batch: LeagueMatchBatch = session.batch
	app.queue_free()
	await _settle()
	_expect(not batch.is_busy(), "freeing the app stops the batch without a close request")


# {
#   責務: [_check_watch: 観戦予約と、観戦して記録するまでの流れを新しいセーブで確かめます]
#   処理: [1: 予約・付け替え・拒否・保存と再開; 2: 途中で戻る・最後まで見る・二重記録; 3: PK・裏計算への切替・開始失敗・終了時・チーム欠け・入替戦]
#   引数: [app: セーブ選択の画面にある起動済みの画面; folder: セーブの置き場]
#   戻り値: [void]
# }
func _check_watch(app: KadocalcioBootstrap, folder: String) -> void:
	_set_mode("ok")
	app.league_play = _fake_play
	var start: GodotLeagueStartView = app.page as GodotLeagueStartView
	start.name_field.text = "観戦"
	await _click(start.create_button)
	await _click(start.progress_button)
	var view: GodotLeagueProgressView = app.page as GodotLeagueProgressView
	var saved: String = folder.path_join("観戦.json")
	await _click(view.competition_checks["league|Bリーグ"] as CheckBox)
	view = await _check_reservation(app, view, saved)
	await _check_watched_match(app, saved)
	await _check_watched_tournament(app)
	await _check_watch_fallbacks(app)
	await _check_watched_playoff(app, saved)
	app.league_play = Callable()
	await _check_match_test_return(app)
	app.show_route("league_start")
	await _settle()


# {
#   責務: [_check_watch_close_save: 観戦の最後で閉じた時の保存の成否で、終了と理由の表示が正しいことを確かめます]
#   処理: [1: 保存できる時は1回で終了し、結果が保存されることを確かめる; 2: 保存できない時は終了せず、進行画面に理由を出し、結果を状態に残すことを確かめる; 3: 次に閉じると保存せずに終了し、二重に記録しないことを確かめる; 4: 設定画面を開いたまま閉じても同じ案内を出し、途中保存で再試行できることを確かめる]
#   引数: [app: 起動した画面; folder: セーブの置き場]
#   戻り値: [void]
# }
func _check_watch_close_save(app: KadocalcioBootstrap, folder: String) -> void:
	_set_mode("ok")
	app.league_play = _fake_play
	var quits: Array = []
	app.quit_action = func() -> void: quits.append(true)
	var start: GodotLeagueStartView = app.page as GodotLeagueStartView
	start.name_field.text = "閉じる"
	await _click(start.create_button)
	await _click(start.progress_button)
	var view: GodotLeagueProgressView = app.page as GodotLeagueProgressView
	var saved: String = folder.path_join("閉じる.json")
	await _click(view.competition_checks["league|Bリーグ"] as CheckBox)
	view = app.page as GodotLeagueProgressView
	var store: LeagueSaveStore = app._league_session.store

	var first: String = await _reserve_league_fixture(app)
	await _finish_match(app.page as GodotMatchView, 2, 0)
	app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_expect(quits.size() == 1, "a successful save quits once")
	_expect(_played_in_file(saved, first) and _result_count(app, first) == 1, "the successful save records the result once")
	app.show_route("league_progress")
	await _settle()

	var second: String = await _reserve_league_fixture(app)
	await _finish_match(app.page as GodotMatchView, 1, 1)
	store.failed_save_path = store.save_path
	app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_expect(quits.size() == 1, "a failed save does not quit")
	view = app.page as GodotLeagueProgressView
	_expect(app.current_route == "league_progress" and view != null, "the progress screen opens with the failure")
	if view == null:
		_finish()
		return
	_expect(view.message_label.text.contains("保存できませんでした") and view.message_label.text.contains("保存に失敗しました") and view.message_label.text.contains("もう一度閉じると"), "the reason and the next step are shown: " + view.message_label.text)
	_expect(_result_count(app, second) == 1 and _fixture_played(app, second), "the failed result stays in memory")
	_expect(not _played_in_file(saved, second), "the failed result is not in the file")

	app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_expect(quits.size() == 2, "the next close quits without saving")
	_expect(_result_count(app, second) == 1 and not _played_in_file(saved, second), "the next close does not record twice or save")

	# 試合が残る別のセーブで、設定画面を開いたまま閉じる場合を確かめます。
	app.show_route("league_start")
	await _settle()
	var start_again: GodotLeagueStartView = app.page as GodotLeagueStartView
	start_again.name_field.text = "閉じる2"
	await _click(start_again.create_button)
	await _click(start_again.progress_button)
	view = app.page as GodotLeagueProgressView
	await _click(view.competition_checks["league|Bリーグ"] as CheckBox)
	view = app.page as GodotLeagueProgressView
	var saved_again: String = folder.path_join("閉じる2.json")
	store = app._league_session.store
	var third: String = await _reserve_league_fixture(app)
	await _finish_match(app.page as GodotMatchView, 0, 2)
	store.failed_save_path = store.save_path
	app.open_settings()
	app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await _settle()
	_expect(quits.size() == 2, "a failed save with settings open does not quit")
	view = app.page as GodotLeagueProgressView
	_expect(view != null and not app.settings.visible and view.message_label.text.contains("もう一度閉じると"), "settings close and the reason is shown")
	store.failed_save_path = ""
	await _click(view.save_button)
	_expect(view.message_label.text == "途中保存しました", "the retry reports the save: " + view.message_label.text)
	_expect(_played_in_file(saved_again, third), "the retry writes the result to " + saved_again)
	_expect(_result_count(app, third) == 1, "no result is duplicated after the retry")


# {
#   責務: [_reserve_league_fixture: 次の試合日の通常の試合を1件予約して、その日に観戦画面を開きます]
#   処理: [1: 次の試合日の試合から通常の試合を選ぶ; 2: 予約して日付を進める; 3: 観戦画面が開いたことを確かめる]
#   引数: [app: 起動した画面]
#   戻り値: [String: 予約した試合ID]
# }
func _reserve_league_fixture(app: KadocalcioBootstrap) -> String:
	var view: GodotLeagueProgressView = app.page as GodotLeagueProgressView
	# 既定で選ばれている大会を外し、次の試合日の通常の試合だけを対象にします。
	var tournament_box: CheckBox = view.competition_checks["tournament|杯"] as CheckBox
	if tournament_box.button_pressed:
		await _click(tournament_box)
	view = app.page as GodotLeagueProgressView
	var id: String = ""
	for fixture_value: Variant in view.session.next_fixtures():
		var fixture: Dictionary = fixture_value as Dictionary
		if fixture.get("fixture_type") == "REGULAR":
			id = str(fixture["id"])
			break
	_expect(not id.is_empty(), "a regular fixture is due: %s" % str(view.session.next_day()))
	view.session.toggle_watch(id)
	view.refresh()
	await _click(view.matchday_button)
	# 未消化の試合が残る日は、1回目は確認だけになるため、2回目で進みます。
	if app.current_route != "match_view":
		await _click((app.page as GodotLeagueProgressView).matchday_button)
	_expect(app.current_route == "match_view", "the match view opens for " + id)
	return id


# {
#   責務: [_check_close_recovery: 設定もセーブも保存できない時の閉じる操作と、理由の扱いを確かめます]
#   処理: [1: 設定を閉じられない時は観戦に留まり、案内を出し、設定を直してから「戻る」で進行画面に理由を見せることを確かめる; 2: 案内を見せた後の次の閉じる操作は保存せずに終了することを確かめる; 3: 途中で閉じた時は1回で終了し、古い理由を出さないことを確かめる; 4: 別の画面へ移ると理由が消えることを確かめる]
#   引数: [app: 起動した画面; folder: セーブの置き場]
#   戻り値: [void]
# }
func _check_close_recovery(app: KadocalcioBootstrap, folder: String) -> void:
	_set_mode("ok")
	app.league_play = _fake_play
	var quits: Array = []
	app.quit_action = func() -> void: quits.append(true)
	var prefs: String = MigrationPaths.preferences_path()

	# 1. 設定を保存できない時は、設定の案内欄に理由を出して観戦に留まります。
	var view: GodotLeagueProgressView = await _new_league_save(app, "回復1")
	var store: LeagueSaveStore = app._league_session.store
	var first: String = await _reserve_league_fixture(app)
	await _finish_match(app.page as GodotMatchView, 2, 1)
	store.failed_save_path = store.save_path
	_block_preferences(prefs)
	app.open_settings()
	app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await _settle()
	_expect(quits.size() == 0 and app.current_route == "match_view" and app.settings.visible, "a settings failure keeps the watch screen")
	_expect(app.settings.status.text.contains("もう一度閉じると"), "the settings note gives the reason: " + app.settings.status.text)
	app._return_from_league_match()
	_expect(app.current_route == "match_view" and app.settings.visible, "back does nothing while settings are open")
	_unblock_preferences(prefs)
	app.close_settings()
	_expect(not app.settings.visible, "settings close after the file is writable")
	app._return_from_league_match()
	await _settle()
	view = app.page as GodotLeagueProgressView
	_expect(app.current_route == "league_progress" and view != null, "back shows the progress screen with the reason")
	if view == null:
		_finish()
		return
	_expect(view.message_label.text.contains("もう一度閉じると") and view.message_label.text.contains("保存に失敗しました"), "the reason is shown after back: " + view.message_label.text)
	_expect(_fixture_played(app, first) and _result_count(app, first) == 1, "the result stays in memory")

	# 4. 別の画面へ移ると、古い理由は残りません。
	app.show_route("league_start")
	await _settle()
	_expect(app._unsaved_watch_error.is_empty() and not app._unsaved_watch_shown, "leaving the league clears the reason")
	app.show_route("league_progress")
	await _settle()
	view = app.page as GodotLeagueProgressView
	_expect(view != null and not view.message_label.text.contains("もう一度閉じると"), "no stale reason on the next progress screen")

	# 2. 案内を見せた後の次の閉じる操作は、保存せずに終了します。
	view = await _new_league_save(app, "回復2")
	store = app._league_session.store
	var second: String = await _reserve_league_fixture(app)
	await _finish_match(app.page as GodotMatchView, 1, 0)
	store.failed_save_path = store.save_path
	_block_preferences(prefs)
	app.open_settings()
	app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await _settle()
	_expect(quits.size() == 0 and app.settings.visible and app.current_route == "match_view", "the first close shows the reason in settings")
	app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_expect(quits.size() == 1, "the close after the reason quits without saving")
	_expect(_fixture_played(app, second) and not _played_in_file(folder.path_join("回復2.json"), second), "the quit does not save the result")
	_unblock_preferences(prefs)
	app.close_settings()

	# 3. 途中で閉じた時は1回で終了し、古い保存の失敗を理由にしません。
	view = await _new_league_save(app, "回復3")
	store = app._league_session.store
	await _reserve_league_fixture(app)
	store.failed_save_path = store.save_path
	app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_expect(quits.size() == 2 and app._unsaved_watch_error.is_empty(), "a close in the middle of a match quits once without a reason")
	store.failed_save_path = ""
	app.league_play = Callable()


# {
#   責務: [_block_preferences: 設定の保存先の親を書けないファイルに置き換え、設定の保存を失敗させます]
#   処理: [1: 既存の設定フォルダがあれば退避する; 2: 同じ名前にファイルを作って、フォルダを作れないようにする]
#   引数: [prefs: 設定の保存先のパス]
#   戻り値: [void: 試験用のフォルダの中だけを変えます]
# }
func _block_preferences(prefs: String) -> void:
	var dir: String = prefs.get_base_dir()
	if DirAccess.dir_exists_absolute(dir):
		DirAccess.rename_absolute(dir, dir + "_blocked")
	var file: FileAccess = FileAccess.open(dir, FileAccess.WRITE)
	if file != null:
		file.store_string("blocked")
		file.close()


# {
#   責務: [_unblock_preferences: _block_preferences で作った障害を取り除き、退避した設定フォルダを戻します]
#   処理: [1: 障害のファイルを消す; 2: 退避したフォルダがあれば元の名前へ戻す]
#   引数: [prefs: 設定の保存先のパス]
#   戻り値: [void: 試験用のフォルダの中だけを変えます]
# }
func _unblock_preferences(prefs: String) -> void:
	var dir: String = prefs.get_base_dir()
	DirAccess.remove_absolute(dir)
	if DirAccess.dir_exists_absolute(dir + "_blocked"):
		DirAccess.rename_absolute(dir + "_blocked", dir)


# {
#   責務: [_new_league_save: 新規のセーブを作り、進行画面でBリーグを選びます]
#   処理: [1: リーグ開始の画面へ戻り、名前を入れて作成して進行画面を開く; 2: Bリーグを選ぶ; 3: 進行画面を返す]
#   引数: [app: 起動した画面; name: セーブ名]
#   戻り値: [GodotLeagueProgressView: 進行画面]
# }
func _new_league_save(app: KadocalcioBootstrap, name: String) -> GodotLeagueProgressView:
	app.show_route("league_start")
	await _settle()
	var start: GodotLeagueStartView = app.page as GodotLeagueStartView
	start.name_field.text = name
	await _click(start.create_button)
	await _click(start.progress_button)
	await _click((app.page as GodotLeagueProgressView).competition_checks["league|Bリーグ"] as CheckBox)
	return app.page as GodotLeagueProgressView


# {
#   責務: [_played_in_file: 保存ファイルで試合が消化済みかを読み返します]
#   処理: [1: 保存の試合一覧から試合IDを探します; 2: 消化済みなら真を返します]
#   引数: [path: セーブのパス; id: 試合ID]
#   戻り値: [bool: 保存された消化済みならtrue]
# }
func _played_in_file(path: String, id: String) -> bool:
	for fixture_value: Variant in _saved(path).get("fixtures", []) as Array:
		var fixture: Dictionary = fixture_value as Dictionary
		if str(fixture.get("id", "")) == id:
			return fixture.get("played") == true
	return false


# {
#   責務: [_fixture_played: 画面の状態で試合が消化済みかを確かめます]
#   処理: [1: 現在の状態から試合IDで探します]
#   引数: [app: 起動した画面; id: 試合ID]
#   戻り値: [bool: 消化済みならtrue]
# }
func _fixture_played(app: KadocalcioBootstrap, id: String) -> bool:
	return app._league_session.current_state.fixture_by_id(id).get("played") == true


# {
#   責務: [_result_count: 直近の結果に同じ試合が何件あるかを数えます]
#   処理: [1: 現在の状態の直近の結果から試合IDが一致する件数を数えます]
#   引数: [app: 起動した画面; id: 試合ID]
#   戻り値: [int: 件数]
# }
func _result_count(app: KadocalcioBootstrap, id: String) -> int:
	var count: int = 0
	for result_value: Variant in app._league_session.current_state.last_results:
		if str((result_value as Dictionary).get("fixture_id", "")) == id:
			count += 1
	return count


# {
#   責務: [_check_watch_children: 実際の子プロセスで観戦中の他会場が進むこと、O キーの速報、途中でやめた時と閉じた時に子が残らないことを確かめます]
#   処理: [1: 実際の計算（偽の計算なし）で観戦を始め、他会場の演算秒が進むことを待つ; 2: Oキーで速報を開き、行があることを確かめてから閉じる; 3: 途中でやめて子が残らないことを確かめる; 4: 観戦を始め直して閉じる要求で子が残らないことを確かめる]
#   引数: [app: 起動した画面（リーグ開始の画面にある）]
#   戻り値: [void]
# }
func _check_watch_children(app: KadocalcioBootstrap) -> void:
	app.league_play = Callable()
	var start: GodotLeagueStartView = app.page as GodotLeagueStartView
	start.name_field.text = "子"
	await _click(start.create_button)
	await _click(start.progress_button)
	var view: GodotLeagueProgressView = app.page as GodotLeagueProgressView
	await _click(view.competition_checks["league|Bリーグ"] as CheckBox)
	await _reserve_and_advance(app)
	var watching: GodotMatchView = app.page as GodotMatchView
	var batch: LeagueMatchBatch = app._league_session.batch
	await _wait_until(func() -> bool: return batch.is_busy() and batch.live_statuses().size() >= 1, 30000)
	_expect(batch.is_synced() and batch.live_statuses().size() >= 1, "the other matches of the day start with the watch")
	var before: float = _game_time_sum(batch)
	await _wait_until(func() -> bool: return _game_time_sum(batch) > before + 1.0, 30000)
	_expect(_game_time_sum(batch) > before + 1.0, "the other matches advance while the watched match plays")
	var pids: Array = _child_pids(batch)
	_expect(pids.size() >= 1 and _all_alive(pids), "the child processes run during the watch")
	await _key(KEY_O)
	_expect(watching.other_matches != null and watching.other_matches.visible and watching.other_matches._rows.size() >= 1, "O shows the other matches")
	await _key(KEY_O)
	_expect(watching.other_matches == null or not watching.other_matches.visible, "O hides the other matches")
	await _leave_match(watching)
	_expect(not batch.is_busy() and not _any_alive(pids), "leaving the watch leaves no child process")
	await _click((app.page as GodotLeagueProgressView).watch_button)
	watching = app.page as GodotMatchView
	pids = []
	await _wait_until(func() -> bool: return batch.is_busy() and batch.live_statuses().size() >= 1, 30000)
	pids = _child_pids(batch)
	_expect(pids.size() >= 1 and _all_alive(pids), "the children run again on a second watch")
	var quits: Array = []
	app.quit_action = func() -> void: quits.append(true)
	app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_expect(quits.size() == 1 and not batch.is_busy() and not _any_alive(pids), "closing the app leaves no child process")
	app.show_route("league_start")
	await _settle()


# {
#   責務: [_game_time_sum: 他会場の演算秒の合計を返します（進み具合の確認用）]
#   処理: [1: 速報の各行のgame_timeを足す]
#   引数: [batch: 裏の試合計算]
#   戻り値: [float: 演算秒の合計]
# }
func _game_time_sum(batch: LeagueMatchBatch) -> float:
	var total: float = 0.0
	for status_value: Variant in batch.live_statuses():
		var game_time: float = (status_value as Dictionary).get("game_time", 0.0) as float
		total += game_time
	return total


# {
#   責務: [_child_pids: 計算の組が起動した子プロセスの番号を返します]
#   処理: [1: 計算の組が無ければ空; 2: 起動の記録から番号を集める]
#   引数: [batch: 裏の試合計算]
#   戻り値: [Array: 子プロセスの番号]
# }
func _child_pids(batch: LeagueMatchBatch) -> Array:
	var pids: Array = []
	if batch._pool == null:
		return pids
	for stat_value: Variant in batch._pool.spawn_stats():
		pids.append((stat_value as Dictionary)["pid"])
	return pids


# {
#   責務: [_all_alive: 全ての子プロセスが生きているかを返します]
#   処理: [1: 番号ごとに生存を調べる]
#   引数: [pids: 子プロセスの番号]
#   戻り値: [bool: 全て生きていればtrue]
# }
func _all_alive(pids: Array) -> bool:
	for pid_value: Variant in pids:
		if not WorkerProcess.pid_is_alive(pid_value as int):
			return false
	return true


# {
#   責務: [_any_alive: 生きている子プロセスが1つでもあるかを返します]
#   処理: [1: 番号ごとに生存を調べる]
#   引数: [pids: 子プロセスの番号]
#   戻り値: [bool: 1つでも生きていればtrue]
# }
func _any_alive(pids: Array) -> bool:
	for pid_value: Variant in pids:
		if WorkerProcess.pid_is_alive(pid_value as int):
			return true
	return false


# {
#   責務: [_check_reservation: 予約の操作と規則、保存と再開後の表示を確かめます]
#   処理: [1: 一覧で選んで予約・解除・付け替えます; 2: 対象外の試合を拒みます; 3: 一度メニューへ戻り、再開して予約が残ることを確かめます]
#   引数: [app: 起動した画面; view: 進行画面; saved: セーブのパス]
#   戻り値: [GodotLeagueProgressView: 再開後の進行画面]
# }
func _check_reservation(app: KadocalcioBootstrap, view: GodotLeagueProgressView, saved: String) -> GodotLeagueProgressView:
	view.tabs.current_tab = 1
	await _settle()
	var panel: GodotLeagueSchedulePanel = view.schedule
	var first: String = str((view.session.next_fixtures()[0] as Dictionary)["id"])
	var second: String = str((view.session.next_fixtures()[1] as Dictionary)["id"])
	_expect(panel.reserve_button.disabled and view.watch_button.disabled, "nothing is selected or reserved")
	panel.fixture_list.grab_focus()
	await _key(KEY_DOWN)
	if panel.fixture_list.get_selected_items().is_empty():
		await _key(KEY_DOWN)
	_expect(not panel.reserve_button.disabled, "a fixture can be chosen with the keyboard")
	_select_fixture(panel, 0)
	panel.reserve_button.grab_focus()
	await _key(KEY_ENTER)
	_expect(view.session.state.watch_fixture_id == first and str(_saved(saved)["watch_fixture_id"]) == first, "reserved and saved")
	_expect(panel.fixture_list.get_item_text(0).begins_with("【観戦予約】") and panel.fixture_list.get_selected_items() == PackedInt32Array([0]), "the mark is shown and the selection is kept")
	_expect(panel.reserve_button.text == "観戦予約を解除" and not panel.reserve_button.accessibility_name.is_empty(), "release is offered")
	_expect(view.watch_button.disabled and view.watch_button.text.contains("予約"), "a future match cannot be watched yet: " + view.watch_button.text)
	await _click(panel.reserve_button)
	_expect(view.session.state.watch_fixture_id.is_empty() and not panel.fixture_list.get_item_text(0).begins_with("【"), "released")
	await _click(panel.reserve_button)
	_select_fixture(panel, 1)
	await _click(panel.reserve_button)
	_expect(view.session.state.watch_fixture_id == second and not panel.fixture_list.get_item_text(0).begins_with("【"), "only one reservation")
	view.session.toggle_watch("no such fixture")
	_expect(view.session.state.watch_fixture_id == second, "an unknown fixture is ignored")
	var b_is_first: bool = str(view.session.state.fixture_by_id(first).get("league")) == "Bリーグ"
	var a_id: String = second if b_is_first else first
	var b_id: String = first if b_is_first else second
	if view.session.state.watch_fixture_id != b_id:
		view.session.toggle_watch(b_id)
	await _click(view.competition_checks["league|Bリーグ"] as CheckBox)
	_expect(view.session.state.watch_fixture_id.is_empty(), "turning a league off releases its reservation")
	view.session.toggle_watch(b_id)
	_expect(view.session.state.watch_fixture_id.is_empty(), "an unselected fixture is refused")
	view.session.toggle_watch(a_id)
	await _click(view.competition_checks["league|Bリーグ"] as CheckBox)
	_expect(view.session.state.watch_fixture_id == a_id, "another league's reservation is kept")
	var played: Dictionary = view.session.state.fixture_by_id(b_id)
	played["played"] = true
	view.session.toggle_watch(b_id)
	_expect(view.session.state.watch_fixture_id == a_id, "a played fixture is refused")
	played["played"] = false
	view.session.toggle_watch(a_id)
	view.session.toggle_watch(first)
	app.show_route("menu")
	await _settle()
	await _click((app.page as GodotMainMenuView).route_buttons[0])
	var start: GodotLeagueStartView = app.page as GodotLeagueStartView
	for index: int in start.save_list.item_count:
		if start.save_list.get_item_text(index).contains("観戦"):
			start.save_list.select(index)
			start.save_list.item_selected.emit(index)
	await _click(start.resume_button)
	await _click(start.progress_button)
	var reopened: GodotLeagueProgressView = app.page as GodotLeagueProgressView
	_expect(reopened.session.state.watch_fixture_id == first and reopened.schedule.fixture_list.get_item_text(0).begins_with("【観戦予約】"), "the reservation survives a reload")
	return reopened


# {
#   責務: [_check_watched_match: 予約の日に観戦へ移り、戻る・最後まで見る・二重記録を確かめます]
#   処理: [1: 進めると裏計算の前に観戦画面になることを確かめます; 2: 入力が裏計算と同じことを確かめます; 3: 途中で戻ると記録しないこと、最後まで見ると記録して残りを計算することを確かめます]
#   引数: [app: 進行画面にある起動した画面; saved: セーブのパス]
#   戻り値: [void]
# }
func _check_watched_match(app: KadocalcioBootstrap, saved: String) -> void:
	var view: GodotLeagueProgressView = app.page as GodotLeagueProgressView
	var id: String = view.session.state.watch_fixture_id
	_computed = 0
	await _click(view.matchday_button)
	var watching: GodotMatchView = app.page as GodotMatchView
	_expect(watching != null and app.current_route == "match_view", "the reserved day opens the match view")
	if watching == null:
		return
	_expect(_computed == 0 and _played(app._league_session.current_state.fixtures) == 0, "nothing is calculated before watching")
	_expect(watching.hud.back_button.accessibility_name.contains("リーグ"), "the back button returns to the league")
	_check_same_input(app, id, watching)
	var abandoned: MatchKernel = watching.session.kernel
	await _leave_match(watching)
	view = app.page as GodotLeagueProgressView
	_expect(view != null and view.session.state.fixture_by_id(id).get("played") != true and view.session.state.watch_fixture_id == id, "leaving early records nothing")
	_expect(view.message_label.text.contains("記録していません") and not view.watch_button.disabled and view.watch_button.has_focus(), "it can be watched again: " + view.message_label.text)
	_expect(_computed == 0 and not view.session.is_busy() and view.session.pending_fixtures().size() == 2, "the day stays unplayed")
	await _click(view.watch_button)
	watching = app.page as GodotMatchView
	_expect(watching != null and watching.session.kernel != abandoned and watching.session.kernel._state.clock.game_time < 60.0, "it restarts from the kickoff")
	var kernel: MatchKernel = watching.session.kernel
	await _finish_match(watching, 3, 1)
	_expect(watching.hud.result_back_button.text.contains("リーグ"), "result button text")
	await _click(watching.hud.result_back_button)
	view = app.page as GodotLeagueProgressView
	await _wait_until(func() -> bool: return not view.session.is_busy())
	var fixture: Dictionary = view.session.state.fixture_by_id(id)
	_expect(fixture.get("played") == true and fixture.get("watched") == true and fixture.get("home_score") == 3 and fixture.get("away_score") == 1, "the watched score is recorded: " + str(fixture))
	_expect(view.session.state.watch_fixture_id.is_empty() and str(_saved(saved)["watch_fixture_id"]).is_empty(), "the reservation is released and saved")
	_expect(_computed == 1 and view.session.pending_fixtures().is_empty() and view.session.state.last_results.size() == 2, "the rest of the day is calculated: %d" % _computed)
	_expect(view.schedule.result_list.item_count == 2 and view.watch_button.disabled, "both results are listed")
	app._return_from_league_match()
	_expect(not view.session.finish_watch(id, kernel) and _computed == 1 and view.session.state.fixture_by_id(id).get("home_score") == 3, "no double record")


# {
#   責務: [_check_same_input: 観戦の入力が、裏の計算と同じことを確かめます]
#   処理: [1: 裏の計算の入力と、観戦画面へ渡った選択データを比べます（通し1試合は約200秒かかるため、得点の比較は行いません）]
#   引数: [app: 起動した画面; id: 試合ID; watching: 観戦画面]
#   戻り値: [void]
# }
func _check_same_input(app: KadocalcioBootstrap, id: String, watching: GodotMatchView) -> void:
	var state: LeagueSeasonState = app._league_session.current_state
	var fixture: Dictionary = state.fixture_by_id(id)
	var home: Dictionary = state.choices_by_id[str(fixture["home_id"])] as Dictionary
	var away: Dictionary = state.choices_by_id[str(fixture["away_id"])] as Dictionary
	var seed_text: String = LeagueMatchSimulator.fixture_seed_text(id, home["name"], away["name"])
	# 裏の計算と同じAI判断の倍率（計算モード）で比べます。
	var multiplier: float = LeagueSimulationMode.ai_rethink_multiplier(app._league_session.batch.simulation_mode)
	var headless: Dictionary = LeagueMatchSimulator._payload(home, away, seed_text, LeagueMatchSimulator.DEFAULT_STEP_LIMIT, multiplier)
	var progress: LeagueProgressSession = app._league_session.open_progress()
	var watched: Dictionary = progress.watch_payload(id)
	_expect(progress.watch_payload("no such fixture").is_empty(), "only the reserved match has an input")
	_expect(watched == headless and watching.session.home_choice == home and watching.session.away_choice == away, "the same input as the headless calculation")


# {
#   責務: [_check_watched_tournament: 同点のトーナメントを観戦するとPKが付き、残りが計算されることを確かめます]
#   処理: [1: 次の試合日のトーナメントを予約して1-1で終えます; 2: PKと残りの試合を確かめます]
#   引数: [app: 進行画面にある起動した画面]
#   戻り値: [void]
# }
func _check_watched_tournament(app: KadocalcioBootstrap) -> void:
	var view: GodotLeagueProgressView = app.page as GodotLeagueProgressView
	var next: Dictionary = view.session.next_fixtures()[0] as Dictionary
	_expect(next.get("fixture_type") == "TOURNAMENT", "the cup comes next: " + str(next.get("id")))
	var id: String = str(next["id"])
	view.session.toggle_watch(id)
	view.refresh()
	_computed = 0
	await _click(view.matchday_button)
	await _finish_match(app.page as GodotMatchView, 1, 1)
	await _click((app.page as GodotMatchView).hud.result_back_button)
	view = app.page as GodotLeagueProgressView
	await _wait_until(func() -> bool: return not view.session.is_busy())
	var fixture: Dictionary = view.session.state.fixture_by_id(id)
	_expect(fixture.get("home_penalties") != null and fixture.get("home_penalties") != fixture.get("away_penalties"), "penalties decide a draw: " + str(fixture))
	_expect(_computed >= 1 and view.session.pending_fixtures().is_empty(), "the other cup match is calculated")
	var lines: Array = view.session.state.last_results.filter(func(result: Dictionary) -> bool: return str(result["fixture_id"]) == id)
	_expect(lines.size() == 1 and GodotLeagueSchedulePanel.result_text(lines[0] as Dictionary).contains("PK") and GodotLeagueSchedulePanel.result_text(lines[0] as Dictionary).begins_with("● "), "the watched PK result is listed")


# {
#   責務: [_check_watch_fallbacks: チーム欠けの予約と、戻った後の裏計算への切替を確かめます]
#   処理: [1: チームが欠けた予約は観戦せず0-0にします; 2: 戻った後に未消化の計算で消化し、計算中は観戦できないことを確かめます]
#   引数: [app: 進行画面にある起動した画面]
#   戻り値: [void]
# }
func _check_watch_fallbacks(app: KadocalcioBootstrap) -> void:
	var view: GodotLeagueProgressView = app.page as GodotLeagueProgressView
	var state: LeagueSeasonState = view.session.state
	var next: Dictionary = view.session.next_fixtures()[0] as Dictionary
	var id: String = str(next["id"])
	view.session.toggle_watch(id)
	var home_id: String = str(next["home_id"])
	var original: Dictionary = state.choices_by_id[home_id] as Dictionary
	state.choices_by_id.erase(home_id)
	view.refresh()
	await _click(view.matchday_button)
	await _wait_until(func() -> bool: return not view.session.is_busy())
	_expect(app.current_route == "league_progress" and state.fixture_by_id(id).get("home_score") == 0 and state.watch_fixture_id.is_empty(), "a match without a team is not watched")
	state.choices_by_id[home_id] = original
	id = await _reserve_and_advance(app)
	await _leave_match(app.page as GodotMatchView)
	view = app.page as GodotLeagueProgressView
	_set_mode("gate")
	await _click(view.pending_button)
	_expect(view.session.is_busy() and view.watch_button.disabled, "no watching while calculating")
	app.watch_league_fixture(id)
	_expect(app.current_route == "league_progress", "a busy screen does not open the match")
	_set_mode("ok")
	await _wait_until(func() -> bool: return not view.session.is_busy())
	_expect(state.fixture_by_id(id).get("played") == true and state.fixture_by_id(id).get("watched") != true and state.watch_fixture_id.is_empty(), "calculating releases the reservation")


# {
#   責務: [_check_watched_playoff: 入替戦の予約で、開始失敗と終了の操作、同点の記録を確かめます]
#   処理: [1: 開始できない試合と途中の終了は記録しません; 2: 最後まで進んだ後の終了は、計算を始めずに引き分けを記録します; 3: 残りを計算します]
#   引数: [app: 進行画面にある起動した画面; saved: セーブのパス]
#   戻り値: [void]
# }
func _check_watched_playoff(app: KadocalcioBootstrap, saved: String) -> void:
	var state: LeagueSeasonState = app._league_session.current_state
	var view: GodotLeagueProgressView = app.page as GodotLeagueProgressView
	var id: String = await _reserve_and_advance(app)
	_expect(state.fixture_by_id(id).get("fixture_type") == "PLAYOFF", "a playoff is watched: " + id)
	await _leave_match(app.page as GodotMatchView)
	view = app.page as GodotLeagueProgressView
	var home_id: String = str(state.fixture_by_id(id)["home_id"])
	var original: Dictionary = state.choices_by_id[home_id] as Dictionary
	var broken: Dictionary = original.duplicate(true)
	broken["starters"] = []
	state.choices_by_id[home_id] = broken
	await _click(view.watch_button)
	var watching: GodotMatchView = app.page as GodotMatchView
	_expect(watching.session.kernel == null, "the broken match does not start")
	await _leave_match(watching)
	view = app.page as GodotLeagueProgressView
	_expect(view.message_label.text.contains("開始できません") and state.fixture_by_id(id).get("played") != true and state.watch_fixture_id == id, "start failure records nothing: " + view.message_label.text)
	state.choices_by_id[home_id] = original
	await _click(view.watch_button)
	watching = app.page as GodotMatchView
	watching.session.kernel._state.max_steps = watching.session.kernel._state.step
	watching._process(0.5)
	await _settle()
	_expect(watching.hud.result_panel.visible, "a stopped match shows the reason")
	await _click(watching.hud.result_back_button)
	view = app.page as GodotLeagueProgressView
	_expect(state.fixture_by_id(id).get("played") != true and state.watch_fixture_id == id and not view.watch_button.disabled, "a stopped match records nothing")
	var quits: Array = []
	app.quit_action = func() -> void: quits.append(true)
	await _click(view.watch_button)
	app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_expect(quits.size() == 1 and state.fixture_by_id(id).get("played") != true, "closing mid match records nothing")
	app.show_route("league_progress")
	await _settle()
	view = app.page as GodotLeagueProgressView
	await _click(view.watch_button)
	await _finish_match(app.page as GodotMatchView, 0, 0)
	_computed = 0
	app.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_expect(quits.size() == 2 and state.fixture_by_id(id).get("watched") == true and _computed == 0, "closing after full time records without calculating")
	var events: Array = state.promotion_events.filter(func(event: Dictionary) -> bool: return str(event.get("fixture_id")) == id)
	_expect(state.fixture_by_id(id).get("home_penalties") != null and events.size() == 1, "the playoff is resolved once")
	# 保存には、この試合の入替戦の結果が1件だけ残り、状態の件数と一致することを確かめます（別の入替戦の結果も残るため、件数は全体で比べます）。
	var saved_events: Array = (_saved(saved)["promotion_events"] as Array).filter(func(event: Dictionary) -> bool: return str(event.get("fixture_id")) == id)
	_expect(str(_saved(saved)["watch_fixture_id"]).is_empty() and saved_events.size() == 1 and (_saved(saved)["promotion_events"] as Array).size() == state.promotion_events.size(), "and saves")
	app.show_route("league_progress")
	await _settle()
	view = app.page as GodotLeagueProgressView
	# 表の試合が最後まで進んだ時点で残りは最高速に切り替わるため、他の試合は観戦中に計算済みです（Python版と同じ）。
	_expect(view.session.pending_fixtures().is_empty() and not view.session.is_busy(), "the other playoff was calculated during the watch")


# {
#   責務: [_check_match_test_return: リーグの観戦の後も、試合テストからの観戦は文言と戻り先が変わらないことを確かめます]
#   処理: [1: 試合テストから観戦を始めます; 2: 戻るの文言と戻り先を確かめます]
#   引数: [app: 起動した画面]
#   戻り値: [void]
# }
func _check_match_test_return(app: KadocalcioBootstrap) -> void:
	app.show_route("match_test")
	await _settle()
	app.start_match(MatchViewSession.create(app.catalog.teams[0], app.catalog.teams[1], "HOME", "1"))
	await _settle()
	var watching: GodotMatchView = app.page as GodotMatchView
	_expect(watching.hud.back_button.accessibility_name == "チーム選択へ戻る" and watching.hud.result_back_button.text == "チーム選択へ戻る"
		and watching.hud.result_back_button.accessibility_name == "結果画面からチーム選択へ戻る", "the match test texts are unchanged")
	await _leave_match(watching)
	_expect(app.current_route == "match_test", "the match test returns to team selection")


# {
#   責務: [_reserve_and_advance: 次の試合日の最初の試合を予約して進め、観戦画面を開きます]
#   処理: [1: 予約して次の試合日へ進めます; 2: 観戦画面になったことを確かめます]
#   引数: [app: 進行画面にある起動した画面]
#   戻り値: [String: 予約した試合ID]
# }
func _reserve_and_advance(app: KadocalcioBootstrap) -> String:
	var view: GodotLeagueProgressView = app.page as GodotLeagueProgressView
	var id: String = str((view.session.next_fixtures()[0] as Dictionary)["id"])
	view.session.toggle_watch(id)
	view.refresh()
	await _click(view.matchday_button)
	_expect(app.current_route == "match_view", "the match view opens for " + id)
	return id


# {
#   責務: [_finish_match: 得点を設定し、終了直前から観戦画面を最後まで進めます]
#   処理: [1: 得点と後半の終了直前の時計を設定します; 2: 結果欄が出るまで実時間を渡します]
#   引数: [watching: 観戦画面; home: ホームの得点; away: アウェイの得点]
#   戻り値: [void]
# }
func _finish_match(watching: GodotMatchView, home: int, away: int) -> void:
	var state: MatchState = watching.session.kernel._state
	state.home.score = home
	state.away.score = away
	state.clock.halftime_done = true
	state.clock.game_time = 5399.9
	state.clock.banner_timer = 0.0
	watching.playback.time_budget_usec = 0
	for index: int in 40:
		watching._process(0.5)
		if watching.hud.result_panel.visible:
			break
	await _settle()
	_expect(state.clock.state == "FULLTIME", "full time is reached")


# {
#   責務: [_select_fixture: 日程の一覧の行を選びます]
#   処理: [1: 選択して通知します]
#   引数: [panel: 日程欄; index: 行番号]
#   戻り値: [void]
# }
func _select_fixture(panel: GodotLeagueSchedulePanel, index: int) -> void:
	panel.fixture_list.select(index)
	panel.fixture_list.item_selected.emit(index)


# {
#   責務: [_key: キーの押下と解放を送ります]
#   処理: [1: 2つのイベントを送り、反映を待ちます]
#   引数: [code: キー]
#   戻り値: [void]
# }
func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventKey = InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		root.push_input(event, true)
		await _settle()


# {
#   責務: [_fake_play: 短い偽の試合計算です（計算スレッドで呼ばれます）]
#   処理: [1: gateでは許可か中止まで待ちます; 2: failは拒否の結果、それ以外は2-1の完了にします]
#   引数: [fixture: 試合辞書; _home: ホーム; _away: アウェイ; should_stop: 中止の確認]
#   戻り値: [Dictionary: 結果]
# }
func _fake_play(fixture: Dictionary, _home: Dictionary, _away: Dictionary, should_stop: Callable) -> Dictionary:
	while _mode == "gate":
		if should_stop.call():
			return {"fixture_id": fixture["id"], "fulltime": false}
		_mutex.lock()
		var allowed: bool = _permits > 0
		if allowed:
			_permits -= 1
		_mutex.unlock()
		if allowed:
			break
		OS.delay_msec(2)
	_mutex.lock()
	_computed += 1
	_mutex.unlock()
	if _mode == "fail":
		return {"fixture_id": fixture["id"], "fulltime": false, "failure": "偽の失敗"}
	return {"fixture_id": fixture["id"], "home_score": 2, "away_score": 1, "fulltime": true}


# {
#   責務: [_set_mode: 偽の計算の振る舞いを切り替えます（計算していない時に呼びます）]
#   処理: [1: 振る舞いと許可数を設定します]
#   引数: [mode: ok・gate・fail]
#   戻り値: [void]
# }
func _set_mode(mode: String) -> void:
	_mode = mode
	_permits = 0


# {
#   責務: [_permit: gateで1試合の完了を許します]
#   処理: [1: 排他して許可を増やします]
#   引数: []
#   戻り値: [void]
# }
func _permit() -> void:
	_mutex.lock()
	_permits += 1
	_mutex.unlock()


# {
#   責務: [_wait_until: 条件が成り立つまでフレームを進めます]
#   処理: [1: 期限までフレームを進め、期限切れは失敗にします; 2: 反映を待ちます]
#   引数: [condition: 判定; limit_msec: 期限]
#   戻り値: [void]
# }
func _wait_until(condition: Callable, limit_msec: int = 5000) -> void:
	var deadline: int = Time.get_ticks_msec() + limit_msec
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	_expect(condition.call(), "waited condition is met")
	await _settle()


# {
#   責務: [_saved: セーブのJSONを読みます]
#   処理: [1: 読んで辞書にします]
#   引数: [path: セーブのパス]
#   戻り値: [Dictionary: セーブの内容]
# }
func _saved(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary


# {
#   責務: [_played: 消化した試合の数を返します]
#   処理: [1: playedがtrueの試合を数えます]
#   引数: [fixtures: 試合の配列]
#   戻り値: [int: 件数]
# }
func _played(fixtures: Array) -> int:
	return fixtures.filter(func(fixture: Dictionary) -> bool: return fixture.get("played") == true).size()


# {
#   責務: [_copy_teams: 既定チームから4件を一時フォルダへ写します]
#   処理: [1: 名前順の先頭4件のJSONを写します]
#   引数: [data_root: 一時のデータ基準]
#   戻り値: [void]
# }
func _copy_teams(data_root: String) -> void:
	var source: String = ProjectSettings.globalize_path("res://").path_join("..").simplify_path().path_join(TEAM_SOURCE_FOLDER)
	var target: String = data_root.path_join("teams")
	DirAccess.make_dir_recursive_absolute(target)
	var names: Array = Array(DirAccess.get_files_at(source)).filter(func(name: String) -> bool: return name.ends_with(".json"))
	names.sort()
	for name: String in names.slice(0, 4):
		var file: FileAccess = FileAccess.open(target.path_join(name), FileAccess.WRITE)
		file.store_buffer(FileAccess.get_file_as_bytes(source.path_join(name)))
		file.close()


# {
#   責務: [_write_template: 2チームずつの2リーグと1トーナメントの定義を一時フォルダへ書きます]
#   処理: [1: チームIDを2件ずつに分けます; 2: leagues.jsonを書きます]
#   引数: [data_root: 一時のデータ基準; catalog: 読込済みのチーム]
#   戻り値: [void]
# }
func _write_template(data_root: String, catalog: TeamCatalog) -> void:
	var ids: Array = []
	for team: TeamDefinition in catalog.teams:
		ids.append(team.team_id)
	var leagues: Array = [
		{"リーグ名": "Aリーグ", "開幕日": 14, "最終節日": 330, "上位リーグ": "", "所属チーム": ids.slice(0, 2)},
		{"リーグ名": "Bリーグ", "開幕日": 14, "最終節日": 330, "上位リーグ": "Aリーグ", "所属チーム": ids.slice(2, 4)},
	]
	var file: FileAccess = FileAccess.open(data_root.path_join("leagues.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"リーグ一覧": leagues, "トーナメント一覧": [
		{"トーナメント名": "杯", "対象リーグ一覧": ["Aリーグ", "Bリーグ"], "開始希望日": 40}]}))
	file.close()


# {
#   責務: [_settle: 画面の配置と入力の反映を待ちます]
#   処理: [1: 数フレーム進めます]
#   引数: []
#   戻り値: [void]
# }
func _settle() -> void:
	for frame: int in 4:
		await process_frame


# {
#   責務: [_click: 部品の中央をマウスで押します]
#   処理: [1: 無効な部品は失敗にします; 2: 押下と解放を送り、反映を待ちます]
#   引数: [control: 押す部品]
#   戻り値: [void]
# }
# {
#   責務: [_leave_match: 観戦画面の「戻る」を押し、途中の試合なら確認欄で中断して戻ります]
#   処理: [1: 戻るを押す; 2: 確認欄が出ていれば中断を押す（終わった試合は確認なしで戻ります）]
#   引数: [watching: 観戦画面]
#   戻り値: [void]
# }
func _leave_match(watching: GodotMatchView) -> void:
	await _click(watching.hud.back_button)
	# 終わった試合は確認なしで戻り、画面が解放されるため、生きている時だけ確認欄を見ます。
	if is_instance_valid(watching) and watching.is_leave_open():
		await _click(watching._abort_dialog.abort_button)


func _click(control: Control) -> void:
	_expect(control.is_visible_in_tree() and not (control is BaseButton and (control as BaseButton).disabled), "clickable: " + str(control.get("text")))
	var point: Vector2 = control.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.pressed = pressed
		root.push_input(event, true)
		await _settle()


# {
#   責務: [_expect: 条件を数え、失敗を報告します]
#   処理: [1: 件数を増やします; 2: trueでなければ失敗にします]
#   引数: [condition: 判定値; description: 失敗時の説明]
#   戻り値: [void]
# }
func _expect(condition: Variant, description: String) -> void:
	_assertions += 1
	if not (condition is bool and condition as bool):
		_failures += 1
		push_error("Assertion failed: " + description)


# {
#   責務: [_finish: 結果を出して終了します]
#   処理: [1: マーカー行を出し、失敗があれば終了コード1にします]
#   引数: []
#   戻り値: [void]
# }
func _finish() -> void:
	if _failures == 0:
		print("KADOCALCIO_LEAGUE_PROGRESS_SCREEN_TESTS: ok %d" % _assertions)
	else:
		print("KADOCALCIO_LEAGUE_PROGRESS_SCREEN_TESTS: %d failures / %d" % [_failures, _assertions])
	quit(0 if _failures == 0 else 1)
