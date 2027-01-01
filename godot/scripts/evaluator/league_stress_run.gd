# {
#   責務: [LeagueStressRun: 90試合同時実行の負荷測定を、実際の画面で行います。1試合目を観戦し、残りは本物の裏の計算（子プロセス）に計算させ、フレーム時間を測って要約を返します。Python版 league_stress_test.py の NinetyMatchStressGame に当たります]
#   フィールド: [settings: 実行の設定（matches: 試合数; speed: 表の試合の速度; seconds: 計測の上限秒; progress_to_stderr: 進捗を標準エラーへ出すか）; signal finished: 要約の辞書を一度だけ渡す; _host: 読み込んだ画面（bootstrap）; _league: 一時フォルダを保存先にしたリーグの開始の部品; _progress: 進行の部品（裏の計算を持つ）; _temp_root: 一時の利用者データの親フォルダ; _watch_id: 観戦する1試合目のID; _started_usec・_last_usec・_last_report_usec: 開始・前フレーム・前回の進捗の時刻（マイクロ秒）; _playing_intervals・_postmatch_intervals・_process_times: 試合中・試合後のフレーム間隔と処理時間（秒）; _visible_game_seconds: 表の試合の経過秒; _workers: 並列数; _returned: 観戦の結果を記録して進行画面へ戻ったか; _done: 終了を出したか; _start_error: 始められなかった理由（無ければ空）]
#   補足: [保存は一時フォルダへ向けます。利用者のリーグ保存は読みも書きもしません。設定は読込だけ行い、変えません。終わりには子プロセスを止めて待ち合わせ、一時フォルダを消します]
# }
class_name LeagueStressRun
extends Node

signal finished(summary: Dictionary)

const BOOTSTRAP_SCENE: PackedScene = preload("res://scenes/app/bootstrap.tscn")
const PYTHON_LEAGUE_NAME: String = "Aリーグ"
const TEMP_PREFIX: String = "kadocalcio_stress90_"
const MATCH_MINUTES: int = 90
const PROGRESS_INTERVAL_USEC: int = 5000000
const STARTUP_TAG: String = "STRESS90_START"
const PROGRESS_TAG: String = "STRESS90_PROGRESS"
const UNMEASURED_MATCH_UPDATE: String = "表示する試合の更新時間は、本番コードに計測を埋め込まないと外から測れないため未計測です"
const UNMEASURED_DRAW: String = "描画時間は本番の描画の中で区切って測れないため未計測です"
const UNMEASURED_LEAGUE_POLL: String = "裏の計算の受け取り（poll）は画面の毎フレームの中で行われ、外から区切って測れないため未計測です"

var settings: Dictionary = {"matches": 90, "speed": 1, "seconds": 600.0, "progress_to_stderr": false}

var _host: KadocalcioBootstrap = null
var _league: LeagueStartSession = null
var _progress: LeagueProgressSession = null
var _temp_root: String = ""
var _watch_id: String = ""
var _matches: int = 90
var _speed: int = 1
var _limit_seconds: float = 600.0
var _to_stderr: bool = false
var _started_usec: int = 0
var _last_usec: int = 0
var _last_report_usec: int = 0
var _playing_intervals: PackedFloat64Array = PackedFloat64Array()
var _postmatch_intervals: PackedFloat64Array = PackedFloat64Array()
var _process_times: PackedFloat64Array = PackedFloat64Array()
var _visible_game_seconds: float = 0.0
var _workers: int = 0
var _returned: bool = false
var _done: bool = false
var _start_error: String = ""


# {
#   責務: [_ready: 開始の時刻を控え、画面の組み立てを次のフレームへ回します（木に入った直後に画面を増やさないため）]
#   処理: [1: 開始時刻を控える; 2: _beginを遅らせて呼ぶ]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	_started_usec = Time.get_ticks_usec()
	call_deferred("_begin")


# {
#   責務: [_begin: 一時フォルダを作り、画面を読み込み、リーグを作って1試合目を観戦へ移します。始められなければ理由を残して終わります]
#   処理: [1: 設定を読む; 2: 一時フォルダを作る; 3: bootstrapの画面を子に置く; 4: 一時の保存先でリーグを作り試合を入れる; 5: 進行画面を開き1試合目を観戦へ移す; 6: 速度を合わせて開始の一行を出す]
#   引数: []
#   戻り値: [void: 失敗時は_start_errorを残して_finishします]
# }
func _begin() -> void:
	_matches = settings.get("matches", 90) as int
	_speed = settings.get("speed", 1) as int
	_limit_seconds = settings.get("seconds", 600.0) as float
	_to_stderr = settings.get("progress_to_stderr", false) as bool
	_started_usec = Time.get_ticks_usec()
	_temp_root = _make_temp_root()
	if _temp_root.is_empty():
		_start_error = "一時フォルダを作れません"
		_finish(false)
		return
	_host = BOOTSTRAP_SCENE.instantiate() as KadocalcioBootstrap
	if _host == null:
		_start_error = "画面を読み込めません"
		_finish(false)
		return
	add_child(_host)
	var catalog: TeamCatalog = _host.catalog
	if catalog == null or catalog.teams.size() < 2:
		_start_error = "試合に必要な公開チームが2つ以上ありません"
		_finish(false)
		return
	_league = LeagueStartSession.new(MigrationPaths.data_root(), catalog, "", _temp_root)
	var created: Dictionary = _league.create("負荷試験90")
	if not created["ok"]:
		_start_error = "リーグを作れません: %s" % str(created["message"])
		_finish(false)
		return
	var state: LeagueSeasonState = _league.current_state
	var choices: Array = LeagueStartSession.base_choices(catalog)
	var league_name: String = _pick_league(state)
	_set_choices(state, choices)
	state.selected_leagues = {league_name: true}
	state.selected_tournaments = {}
	state.fixtures = LeagueStressFixtures.build(choices, _matches, state.year, state.day, league_name)
	if state.fixtures.is_empty():
		_start_error = "試合の対戦表を作れません"
		_finish(false)
		return
	_watch_id = str((state.fixtures[0] as Dictionary).get("id", ""))
	state.watch_fixture_id = _watch_id
	state.last_results = []
	_host.set("_league_session", _league)
	_host.show_route("league_progress")
	if not (_host.page is GodotLeagueProgressView):
		_start_error = "進行画面を開けません"
		_finish(false)
		return
	_progress = (_host.page as GodotLeagueProgressView).session
	_host.watch_league_fixture(_watch_id)
	var view: GodotMatchView = _current_match_view()
	if view == null:
		_start_error = "1試合目の観戦を始められません（観戦の予約と対戦チームを確かめてください）"
		_finish(false)
		return
	view.set_speed(_speed)
	_workers = _progress.batch.worker_count
	_started_usec = Time.get_ticks_usec()
	_last_usec = 0
	_last_report_usec = _started_usec
	_report(STARTUP_TAG, {
		"total_matches": _matches,
		"rendered_matches": 1,
		"headless_matches": maxi(_matches - 1, 0),
		"visible_speed": _speed,
		"workers": _workers,
		"available_memory_gb": snappedf(float(LeagueWorkerBudget.detect_available_memory()) / 1073741824.0, 0.01),
		"display": DisplayServer.get_name(),
	})


# {
#   責務: [_process: 毎フレームの間隔と処理時間を試合の状態ごとに貯め、表の試合の結果を記録して戻し、進捗を出し、完了か上限で終わります]
#   処理: [1: 前フレームからの間隔を試合中か試合後かで貯める; 2: 処理時間を貯める; 3: 表の試合の結果欄が出ていれば観戦から戻して記録する; 4: 5秒ごとに進捗を出す; 5: 完了なら終わり、上限を過ぎたら打ち切る]
#   引数: [_delta: 前フレームからの秒（使いません）]
#   戻り値: [void]
# }
func _process(_delta: float) -> void:
	if _done or _host == null or _progress == null:
		return
	var now: int = Time.get_ticks_usec()
	var view: GodotMatchView = _current_match_view()
	var playing: bool = view != null and not _result_visible(view)
	if _last_usec > 0:
		var interval: float = float(now - _last_usec) / 1000000.0
		if playing:
			_playing_intervals.append(interval)
		else:
			_postmatch_intervals.append(interval)
	_last_usec = now
	_process_times.append(Performance.get_monitor(Performance.TIME_PROCESS))
	if view != null and view.frame != null:
		_visible_game_seconds = view.frame.game_time
	if not _returned and view != null and _result_visible(view):
		_return_watch()
	if now - _last_report_usec >= PROGRESS_INTERVAL_USEC:
		_last_report_usec = now
		_report(PROGRESS_TAG, _progress_payload(now))
	if _is_complete():
		_finish(false)
	elif float(now - _started_usec) / 1000000.0 >= _limit_seconds:
		_finish(true)


# {
#   責務: [_return_watch: 表の試合の結果を、手動の「戻る」と同じ処理で記録して進行画面へ戻ります]
#   処理: [1: 戻った印を付ける; 2: bootstrapの_return_from_league_matchを呼ぶ; 3: 進行の部品を戻った画面のものへ向け直す]
#   引数: []
#   戻り値: [void]
# }
func _return_watch() -> void:
	_returned = true
	_host.call("_return_from_league_match")
	if _host.page is GodotLeagueProgressView:
		_progress = (_host.page as GodotLeagueProgressView).session


# {
#   責務: [_is_complete: 表の試合の記録が済み、裏の計算が全て終わったかを返します]
#   処理: [1: 戻った印があるか調べる; 2: 計算中でないか調べる]
#   引数: []
#   戻り値: [bool: 完了ならtrue]
# }
func _is_complete() -> bool:
	return _returned and _progress != null and not _progress.is_busy()


# {
#   責務: [_finish: 計算を中止して待ち合わせ、要約を作り、画面と一時フォルダを片付けてから終了を一度だけ出します]
#   処理: [1: 計算中なら中止を要求する; 2: 進行の部品を閉じて子プロセスを待ち合わせる; 3: 要約を作る; 4: 画面を外して解放する; 5: 一時フォルダを消す; 6: finishedを出す]
#   引数: [timed_out: 計測の上限で打ち切ったか]
#   戻り値: [void]
# }
func _finish(timed_out: bool) -> void:
	if _done:
		return
	_done = true
	set_process(false)
	if _progress != null:
		if _progress.is_busy():
			_progress.cancel()
		_progress.shutdown()
	var summary: Dictionary = _summary(timed_out)
	if _host != null:
		remove_child(_host)
		_host.free()
		_host = null
	var removed: bool = _remove_tree(_temp_root)
	summary["temp_removed"] = removed
	finished.emit(summary)


# {
#   責務: [_summary: 試合の集計と計測の要約を作ります（代替の計算へ落ちた説明も含めます）]
#   処理: [1: 試合の記録を数える; 2: 裏の試合の進んだ分と結果の文を集める; 3: フレーム時間を要約する; 4: 代替への切り替えの説明を控えた通知から読む（進行が無ければ空）; 5: 実行の情報と測れなかった項目を入れる]
#   引数: [timed_out: 計測の上限で打ち切ったか]
#   戻り値: [Dictionary: Python版と同じキーに、workers・display・children・visible_game_seconds・headless_game_minutes_total・main_rss_kb・scores・notice・unmeasuredなどを加えたもの]
#   補足: [終わりの_finishは計算を締めた後にこれを呼ぶため、通知はbatch.notice（締めた時に控えた値）から読みます]
# }
func _summary(timed_out: bool) -> Dictionary:
	var fixtures: Array = _fixtures()
	var notice: String = _progress.batch.notice() if _progress != null else ""
	var played_count: int = 0
	var rendered: int = 0
	var scores: Dictionary = {}
	var rendered_score: String = "not completed"
	for fixture_value: Variant in fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if fixture.get("played", false) != true:
			continue
		played_count += 1
		var fixture_id: String = str(fixture.get("id", ""))
		scores[fixture_id] = "%d-%d" % [fixture.get("home_score", 0) as int, fixture.get("away_score", 0) as int]
		if fixture_id == _watch_id:
			rendered += 1
			rendered_score = "%s %s %s" % [str(fixture.get("home_name", "")), scores[fixture_id], str(fixture.get("away_name", ""))]
	var headless_played: int = played_count - rendered
	var minutes: Array = _headless_minutes(fixtures)
	var total_minutes: int = 0
	for minute_value: Variant in minutes:
		total_minutes += minute_value as int
	var summary: Dictionary = {
		"measurement_limit_reached": timed_out,
		"configured_matches": _matches,
		"configured_speed": _speed,
		"legacy_visible_update": false,
		"elapsed_seconds": snappedf(float(Time.get_ticks_usec() - _started_usec) / 1000000.0, 0.001),
		"played_matches": played_count,
		"rendered_matches": rendered,
		"headless_matches": headless_played,
		"unplayed_matches": maxi(_matches - played_count, 0),
		"worker_results": headless_played,
		"errors": _errors(),
		"rendered_score": rendered_score,
		"playing_frame_interval": LeagueStressTiming.summary(_playing_intervals),
		"postmatch_frame_interval": LeagueStressTiming.summary(_postmatch_intervals),
		"draw_time": null,
		"match_update_time": null,
		"league_poll_time": null,
		"process_time": LeagueStressTiming.summary(_process_times),
		"workers": _workers,
		"display": DisplayServer.get_name(),
		"children": _progress.batch.spawn_stats() if _progress != null else [],
		"visible_game_seconds": snappedf(_visible_game_seconds, 0.001),
		"headless_game_minutes_total": total_minutes,
		"main_rss_kb": _main_rss_kb(),
		"scores": scores,
		"notice": notice,
		"unmeasured": {"draw_time": UNMEASURED_DRAW, "match_update_time": UNMEASURED_MATCH_UPDATE, "league_poll_time": UNMEASURED_LEAGUE_POLL},
	}
	if not _start_error.is_empty():
		summary["start_error"] = _start_error
	return summary


# {
#   責務: [_progress_payload: 5秒ごとの進捗の辞書を作ります]
#   処理: [1: 表の試合の分を求める; 2: 裏の試合の分の最小と最大を求める; 3: 記録済みの裏の試合の数を数える]
#   引数: [now: 現在の時刻（マイクロ秒）]
#   戻り値: [Dictionary: elapsed_seconds・visible_minute・headless_minute_min・headless_minute_max・headless_matches_completed]
# }
func _progress_payload(now: int) -> Dictionary:
	var fixtures: Array = _fixtures()
	var minutes: Array = _headless_minutes(fixtures)
	var completed: int = 0
	for fixture_value: Variant in fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if fixture.get("played", false) == true and str(fixture.get("id", "")) != _watch_id:
			completed += 1
	var low: int = MATCH_MINUTES
	var high: int = MATCH_MINUTES
	if not minutes.is_empty():
		low = minutes.min() as int
		high = minutes.max() as int
	return {
		"elapsed_seconds": snappedf(float(now - _started_usec) / 1000000.0, 0.1),
		"visible_minute": mini(MATCH_MINUTES, int(_visible_game_seconds / 60.0)),
		"headless_minute_min": low,
		"headless_minute_max": high,
		"headless_matches_completed": completed,
	}


# {
#   責務: [_headless_minutes: 表の試合以外の各試合について、進んだ分を一覧で返します（記録済みは90分、計算中は途中の分、未着手は0分）]
#   処理: [1: 計算中の試合の分を試合IDで引けるように集める; 2: 表の試合を除いて、記録済み・計算中・未着手の順に分を入れる]
#   引数: [fixtures: 対戦表（試合辞書の配列）]
#   戻り値: [Array: 分の整数の配列]
# }
func _headless_minutes(fixtures: Array) -> Array:
	var live: Dictionary = {}
	if _progress != null:
		for status_value: Variant in _progress.batch.live_statuses():
			var status: Dictionary = status_value as Dictionary
			live[str(status.get("fixture_id", ""))] = status.get("minute", 0) as int
	var minutes: Array = []
	for fixture_value: Variant in fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		var fixture_id: String = str(fixture.get("id", ""))
		if fixture_id == _watch_id:
			continue
		if fixture.get("played", false) == true:
			minutes.append(MATCH_MINUTES)
		elif live.has(fixture_id):
			minutes.append(live[fixture_id] as int)
		else:
			minutes.append(0)
	return minutes


# {
#   責務: [_pick_league: 対戦表に使うリーグ名を決めます（Python版と同じAリーグがあればそれ、無ければ先頭のリーグ）]
#   処理: [1: リーグ名の一覧を取る; 2: Aリーグがあればそれを返す; 3: 無ければ先頭を返す; 4: 一覧が空なら空の文字列]
#   引数: [state: リーグ進行の状態]
#   戻り値: [String: リーグ名（無ければ空）]
# }
func _pick_league(state: LeagueSeasonState) -> String:
	var names: Array = state.league_names()
	if names.has(PYTHON_LEAGUE_NAME):
		return PYTHON_LEAGUE_NAME
	return str(names[0]) if not names.is_empty() else ""


# {
#   責務: [_set_choices: 公開チームの選択肢と、IDから選択肢への辞書を状態へ入れます]
#   処理: [1: 選択肢の配列を入れる; 2: IDごとの辞書を作り直す]
#   引数: [state: リーグ進行の状態; choices: 公開チームの選択肢の配列]
#   戻り値: [void]
# }
func _set_choices(state: LeagueSeasonState, choices: Array) -> void:
	state.team_choices = choices
	state.choices_by_id = {}
	for choice_value: Variant in choices:
		var choice: Dictionary = choice_value as Dictionary
		state.choices_by_id[str(choice.get("id", ""))] = choice


# {
#   責務: [_fixtures: 現在のリーグ状態の対戦表を返します（無ければ空）]
#   処理: [1: 進行の部品の状態を見る; 2: 無ければ空の配列を返す]
#   引数: []
#   戻り値: [Array: 試合辞書の配列]
# }
func _fixtures() -> Array:
	if _league == null or _league.current_state == null:
		return []
	return _league.current_state.fixtures


# {
#   責務: [_errors: 計算の失敗の文の一覧を返します]
#   処理: [1: 進行の計算から失敗の一覧を取り、配列にして返す]
#   引数: []
#   戻り値: [Array: 失敗の文の配列（無ければ空）]
# }
func _errors() -> Array:
	var errors: Array = []
	if _progress != null:
		for failure: String in _progress.batch.failures():
			errors.append(failure)
	return errors


# {
#   責務: [_current_match_view: 今の画面が観戦画面ならそれを返します]
#   処理: [1: 画面が無ければnull; 2: 観戦画面として取り出す]
#   引数: []
#   戻り値: [GodotMatchView: 観戦画面（無ければnull）]
# }
func _current_match_view() -> GodotMatchView:
	if _host == null:
		return null
	return _host.page as GodotMatchView


# {
#   責務: [_result_visible: 観戦画面の結果欄が出ているかを返します]
#   処理: [1: 画面と結果欄があるか調べる; 2: 結果欄の表示を返す]
#   引数: [view: 観戦画面]
#   戻り値: [bool: 結果欄が出ていればtrue]
# }
func _result_visible(view: GodotMatchView) -> bool:
	return view != null and view.hud != null and view.hud.result_panel.visible


# {
#   責務: [_report: 進捗などの一行を、設定に応じて標準出力か標準エラーへ出します]
#   処理: [1: 見出しと辞書のJSONをつなぐ; 2: 設定に応じて標準エラーか標準出力へ出す]
#   引数: [tag: 見出し（STRESS90_START など）; payload: 出す辞書]
#   戻り値: [void]
# }
func _report(tag: String, payload: Dictionary) -> void:
	var line: String = "%s %s" % [tag, JSON.stringify(payload)]
	if _to_stderr:
		printerr(line)
	else:
		print(line)


# {
#   責務: [_make_temp_root: 利用者データとは別の一時フォルダを作り、その中に保存先の枠を作ります]
#   処理: [1: 一時フォルダの名前を時刻と乱数で作る; 2: user_data/saves まで作る; 3: 失敗なら空を返す]
#   引数: []
#   戻り値: [String: 作ったフォルダのパス（失敗なら空）]
#   副作用: [一時フォルダを作ります（終わりに_remove_treeで消します）]
# }
func _make_temp_root() -> String:
	var base: String = OS.get_temp_dir().replace("\\", "/").simplify_path()
	var path: String = base.path_join("%s%d_%d" % [TEMP_PREFIX, int(Time.get_unix_time_from_system()), randi()])
	if DirAccess.make_dir_recursive_absolute(path.path_join("user_data/saves")) != OK:
		return ""
	return path


# {
#   責務: [_remove_tree: 一時フォルダを中身ごと消します（この検査が作ったフォルダだけを対象にします）]
#   処理: [1: 名前が一時フォルダの印で始まるか確かめる（印が無ければ何もしない）; 2: 中身を _remove_children で消す; 3: 中身が消せたら自分自身を消す]
#   引数: [path: 消すフォルダのパス]
#   戻り値: [bool: 消せたか（空の指定や印の無いフォルダは消さず偽）]
#   副作用: [指定のフォルダの中身と、フォルダ自身を消します]
# }
func _remove_tree(path: String) -> bool:
	if path.is_empty() or not path.get_file().begins_with(TEMP_PREFIX):
		return false
	if not DirAccess.dir_exists_absolute(path):
		return true
	if not _remove_children(path):
		return false
	return DirAccess.remove_absolute(path) == OK


# {
#   責務: [_remove_children: フォルダの中の項目を隠しファイルも含めて消します。リンクはたどらず、リンク自体だけを消します（印の確認は_remove_treeで済ませます）]
#   処理: [1: 隠しの項目も含めて開く; 2: ファイルとリンクは消す; 3: 実体の下位フォルダは中身ごと再帰で消す; 4: 一件でも消せなければ偽を返す]
#   引数: [path: 中身を消すフォルダのパス]
#   戻り値: [bool: 全て消せたらtrue]
#   副作用: [フォルダの中の項目を消します]
# }
func _remove_children(path: String) -> bool:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return false
	dir.set_include_hidden(true)
	var all_removed: bool = true
	for name: String in dir.get_files():
		if DirAccess.remove_absolute(path.path_join(name)) != OK:
			all_removed = false
	for name: String in dir.get_directories():
		var child: String = path.path_join(name)
		if dir.is_link(name):
			if DirAccess.remove_absolute(child) != OK:
				all_removed = false
		elif not _remove_children(child) or DirAccess.remove_absolute(child) != OK:
			all_removed = false
	return all_removed


# {
#   責務: [_main_rss_kb: このプロセスの常駐メモリをKB単位で返します（ProcessMemoryで読み、Linux以外や測れない時はnull）]
#   処理: [1: ProcessMemory.rss_kb で読む; 2: 0なら測れなかったためnullを返す; 3: 正の値ならその値を返す]
#   引数: []
#   戻り値: [Variant: 常駐メモリのKB（int）。測れなければnull]
# }
func _main_rss_kb() -> Variant:
	var kb: int = ProcessMemory.rss_kb()
	return null if kb <= 0 else kb
