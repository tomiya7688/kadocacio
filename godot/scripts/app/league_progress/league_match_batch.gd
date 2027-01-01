# {
#   責務: [LeagueMatchBatch: 渡された試合を裏の1スレッドで1試合ずつ計算する順番と、進み具合・中止・失敗の集計を受け持ちます]
#   フィールド: [play: 計算関数（空なら実際の試合計算）; step_limit: 実際の試合計算の刻み上限; total: 今回計算する試合数; completed: 処理し終えた試合数; cancelling: 中止の待ち中か; summary: 直近の計算の結果の文; _state: 進行中の状態（読むだけです）; _on_result: 完了した結果と今回の試合IDの集合を受けて記録する関数; _queue: 未着手の試合ID; _ids: 今回の試合IDの集合; _task: 計算中の試合; _label: 計算中の試合の表示名; _failures: 失敗の説明; _recorded: 今回記録した試合数; _cancelled: 直近の計算が中止されたか]
#   補足: [状態の書換えと保存は_on_resultの呼出し先が行います]
# }
class_name LeagueMatchBatch
extends RefCounted

const CANCELLED: String = "中止しました。計算し終えた%d試合は反映し、残りは未消化です"

var play: Callable = Callable()
var step_limit: int = LeagueMatchSimulator.DEFAULT_STEP_LIMIT
var total: int = 0
var completed: int = 0
var cancelling: bool = false
var summary: String = ""
var _state: LeagueSeasonState
var _on_result: Callable
var _queue: Array[String] = []
var _ids: Dictionary = {}
var _task: LeagueMatchTask = null
var _label: String = ""
var _failures: PackedStringArray = []
var _recorded: int = 0
var _cancelled: bool = false


# {
#   責務: [_init: 読む状態と、記録する関数を受け取ります]
#   処理: [1: 参照を保持します]
#   引数: [season: 進行中の状態; on_result: (result, keep_ids)を受けて記録する関数]
#   戻り値: [void]
# }
func _init(season: LeagueSeasonState, on_result: Callable) -> void:
	_state = season
	_on_result = on_result


# {
#   責務: [is_busy: 試合の計算中かを返します]
#   処理: [1: 計算中の試合があるかを調べます]
#   引数: []
#   戻り値: [bool: 計算中ならtrue]
# }
func is_busy() -> bool:
	return _task != null


# {
#   責務: [start: 渡された試合を順に計算し始めます（計算中は呼びません）]
#   処理: [1: 未着手の一覧と進み具合を初期化します; 2: 最初の試合を始めます]
#   引数: [fixtures: 試合辞書の配列; keep_id: 計算はせず、直近の結果に残す試合ID（観戦で記録した試合。無ければ空）]
#   戻り値: [void]
# }
func start(fixtures: Array, keep_id: String = "") -> void:
	_queue.clear()
	_ids = {}
	if not keep_id.is_empty():
		_ids[keep_id] = true
	for fixture: Dictionary in fixtures:
		var fixture_id: String = str(fixture.get("id", ""))
		_queue.append(fixture_id)
		_ids[fixture_id] = true
	total = _queue.size()
	completed = 0
	_recorded = 0
	_failures = PackedStringArray()
	cancelling = false
	_cancelled = false
	_start_next()


# {
#   責務: [cancel: 計算の中止を要求します（待ち合わせはpollで行います）]
#   処理: [1: 未着手の試合を捨てます; 2: 計算中の試合へ中止を要求します]
#   引数: []
#   戻り値: [void]
# }
func cancel() -> void:
	if _task == null:
		return
	cancelling = true
	_queue.clear()
	_task.request_stop()


# {
#   責務: [poll: 計算の終わった試合を記録し、次の試合を始めます（主スレッドから呼びます）]
#   処理: [1: 計算中・計算なしなら何もしません; 2: 結果を受け取り、完了していれば記録します; 3: 失敗は理由を控え、中止でなければ次へ進みます]
#   引数: []
#   戻り値: [bool: 状態や進み具合が変わればtrue]
# }
func poll() -> bool:
	if _task == null or _task.is_running():
		return false
	var result: Dictionary = _task.join()
	_task = null
	if _is_complete(result):
		_keep(result)
		completed += 1
	elif not cancelling:
		var reason: String = str(result.get("failure", ""))
		if reason.is_empty():
			reason = "試合が最後まで進みませんでした" if not result.is_empty() else "計算が異常終了しました"
		_failures.append("%s: %s" % [_label, reason])
		completed += 1
	_start_next()
	return true


# {
#   責務: [shutdown: 計算を中止してスレッドを必ず待ち合わせます]
#   処理: [1: 未着手を捨てて中止を要求します; 2: 待ち合わせて、先に完了していた結果は記録します]
#   引数: []
#   戻り値: [void]
# }
func shutdown() -> void:
	if _task == null:
		return
	cancel()
	var result: Dictionary = _task.join()
	_task = null
	if _is_complete(result):
		_keep(result)
		completed += 1
	_finish()


# {
#   責務: [failures: 直近の計算で失敗した試合の説明を返します]
#   処理: [1: 失敗の一覧の複製を返します]
#   引数: []
#   戻り値: [PackedStringArray: 「対戦名: 理由」の一覧]
# }
func failures() -> PackedStringArray:
	return _failures.duplicate()


# {
#   責務: [was_cancelled: 直近の計算が中止されたかを返します]
#   処理: [1: 締めた時の中止の状態を返します]
#   引数: []
#   戻り値: [bool: 中止されたらtrue]
# }
func was_cancelled() -> bool:
	return _cancelled


# {
#   責務: [progress_text: 計算の進み具合を返します]
#   処理: [1: 中止の待ちならその旨、そうでなければ件数と対戦名にします]
#   引数: []
#   戻り値: [String: 表示する文]
# }
func progress_text() -> String:
	if cancelling:
		return "中止しています…"
	return "試合を計算中 %d/%d試合　%s" % [completed, total, _label]


# {
#   責務: [_start_next: 次の試合を1件だけ裏で始めます。無ければ今回の計算を締めます]
#   処理: [1: 消化済みは数えて飛ばします; 2: チームが欠けた試合は0-0をすぐ記録します; 3: それ以外は入力を渡してスレッドを始めます]
#   引数: []
#   戻り値: [void]
# }
func _start_next() -> void:
	while not _queue.is_empty():
		var fixture_id: String = _queue.pop_front()
		var fixture: Dictionary = _state.fixture_by_id(fixture_id)
		if fixture.is_empty() or fixture.get("played", false) == true:
			completed += 1
			continue
		_label = "%s vs %s" % [str(fixture.get("home_name", "")), str(fixture.get("away_name", ""))]
		var home: Variant = _state.choices_by_id.get(str(fixture.get("home_id", "")), null)
		var away: Variant = _state.choices_by_id.get(str(fixture.get("away_id", "")), null)
		var walkover: Dictionary = LeagueMatchSimulator.missing_team_result(fixture_id, home, away)
		if not walkover.is_empty():
			_keep(walkover)
			completed += 1
			continue
		var compute: Callable = play if play.is_valid() else _play_match.bind(step_limit)
		var task: LeagueMatchTask = LeagueMatchTask.new()
		if task.start(compute, fixture, home as Dictionary, away as Dictionary):
			_task = task
			return
		_failures.append("%s: 計算を始められません" % _label)
		completed += 1
	_finish()


# {
#   責務: [_play_match: 実際の試合計算を呼びます（計算スレッドで動きます）]
#   処理: [1: LeagueMatchSimulator.play_matchへ中止の確認を渡します]
#   引数: [fixture: 試合辞書の複製; home: ホームの複製; away: アウェイの複製; should_stop: 中止の確認; limit: 刻み上限]
#   戻り値: [Dictionary: play_matchの結果]
#   補足: [状態を持たないstaticにして、スレッドがこの順番の管理へ触れないようにします]
# }
static func _play_match(fixture: Dictionary, home: Dictionary, away: Dictionary, should_stop: Callable, limit: int) -> Dictionary:
	return LeagueMatchSimulator.play_match(fixture, home, away, limit, 1.0, should_stop)


# {
#   責務: [_is_complete: 記録できる完了した結果かを判定します]
#   処理: [1: 空でなく、fulltimeが真偽値のtrueかを調べます（無い時はtrue）]
#   引数: [result: 結果]
#   戻り値: [bool: 記録できればtrue]
# }
func _is_complete(result: Dictionary) -> bool:
	if result.is_empty():
		return false
	var fulltime: Variant = result.get("fulltime", true)
	return typeof(fulltime) == TYPE_BOOL and fulltime == true


# {
#   責務: [_keep: 完了した結果を記録先へ渡して数えます]
#   処理: [1: 記録する関数を呼び、件数を増やします]
#   引数: [result: 完了した結果]
#   戻り値: [void]
# }
func _keep(result: Dictionary) -> void:
	_on_result.call(result, _ids)
	_recorded += 1


# {
#   責務: [_finish: 今回の計算の結果を文にします]
#   処理: [1: 中止・失敗・成功の順に文を決めます（失敗の理由は先頭2件と残り件数）]
#   引数: []
#   戻り値: [void]
# }
func _finish() -> void:
	_cancelled = cancelling
	if cancelling:
		summary = CANCELLED % _recorded
	elif not _failures.is_empty():
		var details: String = " / ".join(_failures.slice(0, 2))
		if _failures.size() > 2:
			details += " / 他%d件" % (_failures.size() - 2)
		summary = "裏試合の処理に失敗しました: %s。成功した試合は反映済み、失敗した試合は未消化です" % details
	else:
		summary = "%d試合の結果を反映しました" % _recorded
	cancelling = false
