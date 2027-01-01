# {
#   責務: [LeagueProgressSession: リーグを進める画面の状態です。日付進行・大会の切替・観戦予約と観戦結果の記録・裏の試合計算の順番・保存を、画面に依存せず扱います]
#   フィールド: [store: セーブ置き場（保存先は設定済み）; state: 進行中の状態; batch: 裏の試合計算（画面をまたいで共有します）; message: 直近の操作の結果; save_error: 直近の保存の失敗（成功なら空）; _confirm: 未消化を残して進む確認待ちの操作名; _watch_request: 日付を進めた日に観戦へ移る試合ID（画面が受け取ると空にします）; auto_running: オート進行中か（手動の進行操作を受け付けず、チームが欠けた試合は計算せず未消化で残します）; stop_notice: 計算中にオートを止めた時の文（失敗が無ければ計算の後も残します）]
#   補足: [状態の書換えは主スレッドだけで行います。計算中は状態を変える操作を受け付けません]
# }
class_name LeagueProgressSession
extends RefCounted

const SKIP_CONFIRM: String = "未消化の試合が%d件あります。残したまま進める場合は、もう一度押してください"
const WATCH_UNRECORDED: String = "観戦が最後まで進んでいないため、記録していません。「観戦する」で最初から見直せます"
const WATCH_RECORDED: String = "観戦した試合の結果を記録しました"
const UNSAVED_WATCH_NOTICE: String = "観戦の結果を保存できませんでした。途中保存で再試行できます。もう一度閉じると保存せずに終了します"
const WATCH_VENUE: String = "HOME"

var store: LeagueSaveStore
var state: LeagueSeasonState
var batch: LeagueMatchBatch
var message: String = ""
var save_error: String = ""
var auto_running: bool = false
var stop_notice: String = ""
var _confirm: String = ""
var _watch_request: String = ""


# {
#   責務: [_init: 保存先を持つセーブ置き場と、読込済みの状態を受け取ります]
#   処理: [1: 参照を保持します; 2: 共有の計算があればそれを使い、無ければ作る; 3: 記録先を今の画面へ向け直す]
#   引数: [save_store: セーブ置き場; season: 進行中の状態; shared_batch: 画面をまたいで持つ裏の計算（無ければnull）]
#   戻り値: [void: ファイルは書きません]
# }
func _init(save_store: LeagueSaveStore, season: LeagueSeasonState, shared_batch: LeagueMatchBatch = null) -> void:
	store = save_store
	state = season
	batch = shared_batch if shared_batch != null else LeagueMatchBatch.new(season, _record)
	batch.rebind(season, _record)


# {
#   責務: [is_busy: 試合の計算中かを返します]
#   処理: [1: batchへ委ねます]
#   引数: []
#   戻り値: [bool: 計算中ならtrue]
# }
func is_busy() -> bool:
	return batch.is_busy()


# {
#   責務: [pending_fixtures: 選択中の大会の、現在日までの未消化の試合を返します]
#   処理: [1: 今年の試合のうち、選択中・未消化・現在日以下の日のものを集めます]
#   引数: []
#   戻り値: [Array: 試合辞書の配列]
#   補足: [次の試合日の検索は現在日より後だけを見るため、中止や失敗で残った試合はここから計算し直します]
# }
func pending_fixtures() -> Array:
	var result: Array = []
	for fixture_value: Variant in state.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if fixture.get("year") != state.year or fixture.get("played", false) == true:
			continue
		if int(JsonValue.number(fixture.get("day", 0), 0.0)) <= state.day and LeagueSeasonProgress.fixture_selected(state, fixture):
			result.append(fixture)
	return result


# {
#   責務: [next_day: 次の試合日を返します。入替戦が作られた時は保存します]
#   処理: [1: next_matchdayを呼びます; 2: 状態が変わっていれば保存します]
#   引数: []
#   戻り値: [Variant: 日の整数、無ければnull]
# }
func next_day() -> Variant:
	var before: int = state.save_requests
	var day: Variant = LeagueSeasonProgress.next_matchday(state)
	if state.save_requests != before:
		_persist()
	return day


# {
#   責務: [next_fixtures: 次の試合日の選択中の未消化試合を返します]
#   処理: [1: 次の試合日を求め、その日の試合を返します]
#   引数: []
#   戻り値: [Array: 試合辞書の配列]
# }
func next_fixtures() -> Array:
	var day: Variant = next_day()
	if day == null:
		return []
	return LeagueSeasonProgress.fixtures_on_day(state, day as int, true, true)


# {
#   責務: [advance_day: 1日進めて、その日の試合の計算を始めます]
#   処理: [1: _advanceへ委ねます]
#   引数: []
#   戻り値: [void]
# }
func advance_day() -> void:
	_advance("day")


# {
#   責務: [advance_matchday: 次の試合日まで進めて、その日の試合の計算を始めます]
#   処理: [1: _advanceへ委ねます]
#   引数: []
#   戻り値: [void]
# }
func advance_matchday() -> void:
	_advance("matchday")


# {
#   責務: [compute_pending: 未消化で残っている試合を計算します]
#   処理: [1: 計算中とオート中は何もしません; 2: 未消化の試合の計算を始めます]
#   引数: []
#   戻り値: [void]
# }
func compute_pending() -> void:
	if is_busy() or auto_running:
		return
	_confirm = ""
	message = ""
	_start_batch(pending_fixtures())


# {
#   責務: [toggle: 大会の選択を切り替え、返った過去の試合を計算します]
#   処理: [1: 計算中とオート中は何もしません; 2: 切り替えて保存します; 3: 過去の未消化の試合の計算を始めます]
#   引数: [kind: leagueかtournament; name: 大会名]
#   戻り値: [void]
# }
func toggle(kind: String, name: String) -> void:
	if is_busy() or auto_running:
		return
	_confirm = ""
	message = ""
	var overdue: Array = LeagueSelectionRules.toggle_league(state, name) if kind == "league" else LeagueSelectionRules.toggle_tournament(state, name)
	_persist()
	_start_batch(overdue)


# {
#   責務: [toggle_watch: 観戦予約を切り替えて保存します]
#   処理: [1: 計算中とオート中は何もしません; 2: 規則に沿って予約を切り替え、変わった時だけ保存して結果を文にします]
#   引数: [fixture_id: 試合ID]
#   戻り値: [void]
# }
func toggle_watch(fixture_id: String) -> void:
	if is_busy() or auto_running or not LeagueSelectionRules.toggle_watch(state, fixture_id):
		return
	_confirm = ""
	message = "観戦予約を解除しました" if state.watch_fixture_id.is_empty() else "観戦予約しました"
	_persist()


# {
#   責務: [watchable_fixture_id: 今すぐ観戦できる予約の試合IDを返します]
#   処理: [1: 通常の計算中は空にします（観戦に合わせる計算は除きます）; 2: 予約の試合が現在日までの未消化にあり、両チームがそろっていればそのIDを返します]
#   引数: []
#   戻り値: [String: 試合ID（観戦できなければ空）]
# }
func watchable_fixture_id() -> String:
	# 観戦に合わせて他会場を進めている間も、観戦中の予約の試合は観戦の入力として有効です。
	if (is_busy() and not batch.is_synced()) or state.watch_fixture_id.is_empty():
		return ""
	for fixture: Dictionary in pending_fixtures():
		if str(fixture.get("id", "")) == state.watch_fixture_id and has_teams(fixture):
			return state.watch_fixture_id
	return ""


# {
#   責務: [take_watch_request: 日付を進めて観戦へ移る要求を、一度だけ受け取ります]
#   処理: [1: 要求の試合IDを返して空にします]
#   引数: []
#   戻り値: [String: 試合ID（要求が無ければ空）]
# }
func take_watch_request() -> String:
	var fixture_id: String = _watch_request
	_watch_request = ""
	return fixture_id


# {
#   責務: [watch_payload: 観戦する試合の入力を、裏の計算と同じ条件で組み立てます]
#   処理: [1: 観戦できない試合なら空にします; 2: 選択データの複製と裏の計算と同じ種から、会場HOMEの入力を作ります]
#   引数: [fixture_id: 試合ID]
#   戻り値: [Dictionary: MatchKernel.from_inputに渡す試合入力（観戦できなければ空）]
# }
func watch_payload(fixture_id: String) -> Dictionary:
	if fixture_id.is_empty() or fixture_id != watchable_fixture_id():
		return {}
	var fixture: Dictionary = state.fixture_by_id(fixture_id)
	var home: Dictionary = (state.choices_by_id[str(fixture.get("home_id", ""))] as Dictionary).duplicate(true)
	var away: Dictionary = (state.choices_by_id[str(fixture.get("away_id", ""))] as Dictionary).duplicate(true)
	var seed_text: String = LeagueMatchSimulator.fixture_seed_text(fixture.get("id", ""), home.get("name", ""), away.get("name", ""))
	return MatchViewSession.payload_for(home, away, WATCH_VENUE, seed_text, LeagueSimulationMode.ai_rethink_multiplier(batch.simulation_mode))


# {
#   責務: [auto_begin: オート進行の1試合日を始めます。未消化の試合が無い時だけ日付を進めるため、手動の再確認を飛ばしません]
#   処理: [1: 計算中は何もしません; 2: 観戦予約を選んだ試合へ置き換えます（観戦なしは空）; 3: 日付を進めるか、直近の結果を空にして保存します; 4: 保存に失敗したら何も始めません; 5: 観戦する試合があれば観戦を要求し、無ければ未消化の計算を始めます]
#   引数: [watch_id: 観戦する試合ID（無ければ空）; advance: 次の試合日へ進めるか（未消化が無い時だけtrue）]
#   戻り値: [void]
# }
func auto_begin(watch_id: String, advance: bool) -> void:
	if is_busy() or (advance and not pending_fixtures().is_empty()):
		return
	_confirm = ""
	message = ""
	state.watch_fixture_id = watch_id
	if advance:
		LeagueSeasonProgress.advance_to_next_matchday(state)
	else:
		state.last_results = []
	_persist()
	if not save_error.is_empty():
		return
	if not watch_id.is_empty() and watchable_fixture_id() == watch_id:
		_watch_request = watch_id
		return
	_start_batch(pending_fixtures())


# {
#   責務: [start_next_season: 次の試合日が無い時に、年末の日へ飛んで翌年へ進みます]
#   処理: [1: 日を年末にして1日進め、保存します]
#   引数: []
#   戻り値: [bool: 年が変わればtrue]
# }
func start_next_season() -> bool:
	var previous: int = state.year
	state.day = LeagueSeasonProgress.YEAR_DAYS
	LeagueSeasonProgress.advance_day(state)
	_persist()
	return state.year != previous


# {
#   責務: [begin_watch: 観戦を始めた時に、同じ日の他会場を観戦の演算秒に合わせて裏で並列に進め始めます]
#   処理: [1: 観戦できる予約の試合でなければ何もしない; 2: 同じ日の選択中の未消化の試合から観戦中の試合を外す; 3: オート中はチームが揃う試合だけ、手動では欠けたチームの試合も含めて観戦に合わせる計算として始める（欠けた試合は0-0を記録する）]
#   引数: [fixture_id: 観戦する試合ID]
#   戻り値: [bool: 観戦に合わせる計算を始めたらtrue（他会場が無い時は計算を始めずfalse）]
#   副作用: [裏の計算の組を作ります（終わりはfinish_watchかshutdownで待ち合わせます）]
# }
func begin_watch(fixture_id: String) -> bool:
	if fixture_id.is_empty() or fixture_id != watchable_fixture_id():
		return false
	var fixture: Dictionary = state.fixture_by_id(fixture_id)
	var others: Array = []
	for other: Dictionary in LeagueSeasonProgress.fixtures_on_day(state, int(JsonValue.number(fixture.get("day", 0), 0.0)), true, true):
		# 手動では欠けたチームの試合も渡し、batchが不戦の0-0を記録します（オート中は記録せず未消化で残します）。
		if str(other.get("id", "")) != fixture_id and (not auto_running or has_teams(other)):
			others.append(other)
	if others.is_empty():
		return false
	batch.start_watch(others, fixture_id)
	return batch.is_busy()


# {
#   責務: [watch_tick: 観戦中の表の試合の演算秒を他会場の目標にし、終わった計算を記録します（観戦の画面から毎フレーム呼びます）]
#   処理: [1: 観戦に合わせる計算でなければ何もしない; 2: 表の試合が終わっていれば最高速にし、そうでなければ目標を渡す; 3: 終わった結果を記録する]
#   引数: [elapsed: 表の試合の演算秒; fulltime: 表の試合が終わったか]
#   戻り値: [bool: 状態や進み具合が変わればtrue]
# }
func watch_tick(elapsed: float, fulltime: bool) -> bool:
	if not batch.is_synced():
		return false
	if fulltime:
		batch.finish_fast()
	else:
		batch.set_target(elapsed)
	return poll()


# {
#   責務: [configure_simulation: 設定のCPU上限とモードを裏の計算へ渡します（計算中は変えません）]
#   処理: [1: batch.configureへ委ねる]
#   引数: [cpu_limit: CPU上限の割合; mode: 裏試合のモード名]
#   戻り値: [void]
# }
func configure_simulation(cpu_limit: Variant, mode: Variant) -> void:
	batch.configure(cpu_limit, mode)


# {
#   責務: [finish_watch: 観戦した試合が最後まで進んでいれば、結果を記録して同じ日の残りを計算します。途中で抜けた時は他会場の計算を中止します]
#   処理: [1: 計算中（観戦に合わせる以外）・試合核なし・対象が無いか消化済みなら何もしない; 2: 観戦の状態がFULLTIMEでなければ他会場を中止して偽を返す; 3: 得点を記録して保存し、compute_restなら観戦に合わせる計算は最高速にし、それ以外は残りを_resume_restで計算する、偽なら中止する]
#   引数: [fixture_id: 観戦した試合ID; kernel: 観戦に使った試合核（開始できなければnull）; compute_rest: 残りの計算を最後まで行うか（終了処理ではfalse）]
#   戻り値: [bool: 記録したらtrue]
#   補足: [他会場の結果は観戦中に計算済みのものを記録します。中止時は完了分だけ反映し、残りは未消化です]
# }
func finish_watch(fixture_id: String, kernel: MatchKernel, compute_rest: bool = true) -> bool:
	if kernel == null:
		_stop_watch()
		return false
	if batch.is_busy() and not batch.is_synced():
		return false
	var fixture: Dictionary = state.fixture_by_id(fixture_id)
	if fixture.is_empty() or fixture.get("played", false) == true:
		_stop_watch()
		return false
	var status: Dictionary = (kernel.observe()["snapshot"] as Dictionary)["status"] as Dictionary
	if status["state"] != "FULLTIME":
		_stop_watch()
		return false
	LeagueSeasonProgress.complete_watched_fixture(state, fixture_id, status["home_score"] as int, status["away_score"] as int)
	_persist()
	_confirm = ""
	message = WATCH_RECORDED
	if compute_rest:
		if batch.is_synced():
			batch.finish_fast()
		else:
			_resume_rest(fixture_id)
	else:
		_stop_watch()
	return true


# {
#   責務: [_resume_rest: 観戦の後に、同じ日の未消化の試合を計算し直します（観戦に合わせた計算が無いため、失敗した他会場もここでもう一度計算します）]
#   処理: [1: 同じ日の試合を消化済みも含めて集める; 2: 未消化が無ければ（オート中はチームが揃うものだけで判断する）何もしない; 3: 観戦した試合IDを直近の結果に残して計算を始める]
#   引数: [fixture_id: 観戦した試合ID（直近の結果に残すID）]
#   戻り値: [void]
#   補足: [消化済みの試合も渡すのは、同じ日の他会場の直近の結果を消さないためです。batch._beginは消化済みを数えて飛ばします]
# }
func _resume_rest(fixture_id: String) -> void:
	var day_fixtures: Array = LeagueSeasonProgress.fixtures_on_day(state, state.day, true, false)
	var unplayed: Array = day_fixtures.filter(func(fixture: Dictionary) -> bool: return fixture.get("played", false) != true and (not auto_running or has_teams(fixture)))
	if unplayed.is_empty():
		return
	_start_batch(day_fixtures, fixture_id)


# {
#   責務: [_stop_watch: 観戦に合わせて計算中の他会場を中止し、完了分を記録します]
#   処理: [1: 観戦に合わせる計算でなければ何もしない; 2: batch.shutdownで待ち合わせる; 3: 結果の文を控える]
#   引数: []
#   戻り値: [void]
# }
func _stop_watch() -> void:
	if batch.is_synced():
		batch.shutdown()
		message = batch.summary


# {
#   責務: [save_now: 現在の状態を保存します（途中保存）]
#   処理: [1: 計算中は何もしません; 2: 保存して結果を文にします]
#   引数: []
#   戻り値: [bool: 保存できればtrue]
# }
func save_now() -> bool:
	if is_busy():
		return false
	_confirm = ""
	_persist()
	message = "途中保存しました" if save_error.is_empty() else ""
	return save_error.is_empty()


# {
#   責務: [cancel: 計算の中止を要求します（待ち合わせはpollで行います）]
#   処理: [1: batchへ委ねます]
#   引数: []
#   戻り値: [void]
# }
func cancel() -> void:
	batch.cancel()


# {
#   責務: [poll: 終わった計算を受け取ります（主スレッドから呼びます）]
#   処理: [1: batch.pollが進んだかを調べます; 2: 今回の計算が終わったら結果の文を控えます]
#   引数: []
#   戻り値: [bool: 状態や進み具合が変わればtrue]
# }
func poll() -> bool:
	if not batch.poll():
		return false
	if not batch.is_busy():
		# 計算中にオートを止めた時は、失敗が無ければ停止の文を残します。
		message = stop_notice if not stop_notice.is_empty() and batch.failures().is_empty() and not batch.was_cancelled() else batch.summary
		stop_notice = ""
	return true


# {
#   責務: [shutdown: 画面を閉じる時・アプリを終える時に、計算を中止してスレッドを必ず待ち合わせます]
#   処理: [1: 計算中ならbatch.shutdownを呼び、結果の文を控えます]
#   引数: []
#   戻り値: [void]
# }
func shutdown() -> void:
	if not batch.is_busy():
		return
	batch.shutdown()
	message = batch.summary


# {
#   責務: [status_text: 操作の結果と保存の失敗をまとめて返します]
#   処理: [1: 結果の文を並べ、保存に失敗していれば理由を添えます]
#   引数: []
#   戻り値: [String: 表示する文]
# }
func status_text() -> String:
	var lines: PackedStringArray = []
	if not message.is_empty():
		lines.append(message)
	if not save_error.is_empty():
		lines.append("保存に失敗しました: %s" % save_error)
	return "\n".join(lines)


# {
#   責務: [_advance: 確認を挟んで日付を進め、その日の試合の計算を始めます]
#   処理: [1: 計算中とオート中は何もせず、未消化が残る場合は同じ操作の2回目まで進めません; 2: 日付を進めて保存します; 3: その日に観戦予約の試合があれば計算を始めず観戦を要求します; 4: それ以外はその日の未消化の選択試合を計算します]
#   引数: [kind: dayかmatchday]
#   戻り値: [void]
#   補足: [順番は観戦、記録、同じ日の残りの計算です。チームが欠けた予約の試合は観戦せず、他の試合と一緒に計算します]
# }
func _advance(kind: String) -> void:
	if is_busy() or auto_running:
		return
	var pending: int = pending_fixtures().size()
	if pending > 0 and _confirm != kind:
		_confirm = kind
		message = SKIP_CONFIRM % pending
		return
	_confirm = ""
	message = ""
	var watched: Variant = LeagueSeasonProgress.advance_day(state) if kind == "day" else LeagueSeasonProgress.advance_to_next_matchday(state)
	_persist()
	if watched is Dictionary and has_teams(watched as Dictionary):
		_watch_request = state.watch_fixture_id
		return
	_start_batch(LeagueSeasonProgress.fixtures_on_day(state, state.day, true, true))


# {
#   責務: [_start_batch: 渡された試合の計算を始め、その場で終わった時は結果の文を控えます]
#   処理: [1: オート中はチームが欠けた未消化の試合を除き、空なら何もしません（消化済みは残します）; 2: batch.startを呼び、全てすぐ終わった場合は結果の文を控えます]
#   引数: [fixtures: 試合辞書の配列; keep_id: 直近の結果に残す観戦済みの試合ID（無ければ空）]
#   戻り値: [void]
# }
func _start_batch(fixtures: Array, keep_id: String = "") -> void:
	if auto_running:
		# オート中はPython版の一括計算と同じく、チームが欠けた試合を記録せず未消化で残します。消化済みは直近の結果を保つため残します。
		fixtures = fixtures.filter(func(fixture: Dictionary) -> bool: return fixture.get("played", false) == true or has_teams(fixture))
	if fixtures.is_empty():
		return
	batch.start(fixtures, keep_id)
	if not batch.is_busy():
		message = batch.summary


# {
#   責務: [has_teams: 試合の両チームの選択データがあるかを返します]
#   処理: [1: ホームとアウェイのIDを調べます]
#   引数: [fixture: 試合辞書]
#   戻り値: [bool: 両方あればtrue]
# }
func has_teams(fixture: Dictionary) -> bool:
	return state.choices_by_id.get(str(fixture.get("home_id", "")), null) != null and state.choices_by_id.get(str(fixture.get("away_id", "")), null) != null


# {
#   責務: [_record: 1試合の結果を記録して保存します]
#   処理: [1: 今回の試合の直近の結果を残して適用します; 2: 観戦予約の試合なら予約を解除します; 3: 保存します]
#   引数: [result: 完了した結果; keep_ids: 今回の試合IDの集合]
#   戻り値: [void]
# }
func _record(result: Dictionary, keep_ids: Dictionary) -> void:
	LeagueSeasonProgress.apply_headless_results(state, [result], keep_ids)
	if not state.watch_fixture_id.is_empty() and state.watch_fixture_id == str(result.get("fixture_id", "")):
		state.watch_fixture_id = ""
	_persist()


# {
#   責務: [_persist: 状態を保存し、失敗の理由を控えます]
#   処理: [1: store.saveを呼びます; 2: 失敗なら理由を控え、成功なら消します]
#   引数: []
#   戻り値: [void]
# }
func _persist() -> void:
	if store.save(state):
		save_error = ""
	else:
		save_error = store.last_save_error if not store.last_save_error.is_empty() else "保存先がありません"
