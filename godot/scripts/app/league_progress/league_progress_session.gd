# {
#   責務: [LeagueProgressSession: リーグを進める画面の状態です。日付進行・大会の切替・裏の試合計算の順番・保存を、画面に依存せず扱います]
#   フィールド: [store: セーブ置き場（保存先は設定済み）; state: 進行中の状態; batch: 裏の試合計算の順番; message: 直近の操作の結果; save_error: 直近の保存の失敗（成功なら空）; _confirm: 未消化を残して進む確認待ちの操作名]
#   補足: [状態の書換えは主スレッドだけで行います。計算中は状態を変える操作を受け付けません]
# }
class_name LeagueProgressSession
extends RefCounted

const SKIP_CONFIRM: String = "未消化の試合が%d件あります。残したまま進める場合は、もう一度押してください"

var store: LeagueSaveStore
var state: LeagueSeasonState
var batch: LeagueMatchBatch
var message: String = ""
var save_error: String = ""
var _confirm: String = ""


# {
#   責務: [_init: 保存先を持つセーブ置き場と、読込済みの状態を受け取ります]
#   処理: [1: 参照を保持します; 2: 記録先を渡して計算の順番を作ります]
#   引数: [save_store: セーブ置き場; season: 進行中の状態]
#   戻り値: [void: ファイルは書きません]
# }
func _init(save_store: LeagueSaveStore, season: LeagueSeasonState) -> void:
	store = save_store
	state = season
	batch = LeagueMatchBatch.new(season, _record)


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
#   処理: [1: 計算中は何もしません; 2: 未消化の試合の計算を始めます]
#   引数: []
#   戻り値: [void]
# }
func compute_pending() -> void:
	if is_busy():
		return
	_confirm = ""
	message = ""
	_start_batch(pending_fixtures())


# {
#   責務: [toggle: 大会の選択を切り替え、返った過去の試合を計算します]
#   処理: [1: 計算中は何もしません; 2: 切り替えて保存します; 3: 過去の未消化の試合の計算を始めます]
#   引数: [kind: leagueかtournament; name: 大会名]
#   戻り値: [void]
# }
func toggle(kind: String, name: String) -> void:
	if is_busy():
		return
	_confirm = ""
	message = ""
	var overdue: Array = LeagueSelectionRules.toggle_league(state, name) if kind == "league" else LeagueSelectionRules.toggle_tournament(state, name)
	_persist()
	_start_batch(overdue)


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
		message = batch.summary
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
#   処理: [1: 未消化が残る場合は、同じ操作の2回目まで進めません; 2: 日付を進めて保存します; 3: その日の未消化の選択試合を計算します（観戦予約の試合も含めます）]
#   引数: [kind: dayかmatchday]
#   戻り値: [void]
#   補足: [観戦画面との接続は次の段です。予約された試合も裏で計算し、記録した時に予約を解除します]
# }
func _advance(kind: String) -> void:
	if is_busy():
		return
	var pending: int = pending_fixtures().size()
	if pending > 0 and _confirm != kind:
		_confirm = kind
		message = SKIP_CONFIRM % pending
		return
	_confirm = ""
	message = ""
	if kind == "day":
		LeagueSeasonProgress.advance_day(state)
	else:
		LeagueSeasonProgress.advance_to_next_matchday(state)
	_persist()
	_start_batch(LeagueSeasonProgress.fixtures_on_day(state, state.day, true, true))


# {
#   責務: [_start_batch: 渡された試合の計算を始め、その場で終わった時は結果の文を控えます]
#   処理: [1: 空なら何もしません; 2: batch.startを呼び、全てすぐ終わった場合は結果の文を控えます]
#   引数: [fixtures: 試合辞書の配列]
#   戻り値: [void]
# }
func _start_batch(fixtures: Array) -> void:
	if fixtures.is_empty():
		return
	batch.start(fixtures)
	if not batch.is_busy():
		message = batch.summary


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
