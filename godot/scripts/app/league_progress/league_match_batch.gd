# {
#   責務: [LeagueMatchBatch: 渡された試合を裏の複数スレッドで計算し、完了した順に記録・中止・失敗の集計を主スレッドで受け持ちます]
#   フィールド: [play: 計算関数（空なら実際の試合計算）; step_limit: 実際の試合計算の刻み上限; total: 今回の試合数; completed: 処理し終えた試合数; cancelling: 中止の待ち中か; summary: 直近の計算の結果の文; cpu_limit_percent: CPU上限の割合; simulation_mode: 裏試合のモード; worker_count: 直近に起動した並列数; duty_cycle: 1スレッドの稼働割合; watching: 観戦に合わせて進めているか; _state: 進行中の状態（主スレッドだけが読み書きします）; _on_result: 完了した結果と今回の試合IDの集合を受けて記録する関数; _ids: 今回の試合IDの集合; _pool: 計算スレッドの組（計算中だけ持ちます）; _clock: 観戦の目標の時計; _board: 速報の箱; _failures: 失敗の説明; _recorded: 今回記録した試合数; _cancelled: 直近の計算が中止されたか; _last_statuses: 計算が終わった時の速報の複製（計算中は持ちません）; _last_spawn_stats: 計算が終わった時の子ごとの起動記録の複製（計算中は持ちません）; _wanted_cpu: 計算中に受けたCPU上限の希望（次の計算の最初に適用）; _wanted_mode: 計算中に受けたモードの希望; _has_wanted: 希望が残っているか]
#   補足: [状態の書換えと保存は_on_resultの呼出し先が行います。計算スレッドは状態へ触れません]
# }
class_name LeagueMatchBatch
extends RefCounted

const CANCELLED: String = "中止しました。計算し終えた%d試合は反映し、残りは未消化です"
const NOT_STARTED: String = "計算を始められません"
const UNFINISHED: String = "試合が最後まで進みませんでした"
const CRASHED: String = "計算が異常終了しました"

var play: Callable = Callable()
var step_limit: int = LeagueMatchSimulator.DEFAULT_STEP_LIMIT
var total: int = 0
var completed: int = 0
var cancelling: bool = false
var summary: String = ""
var cpu_limit_percent: int = 100
var simulation_mode: String = LeagueSimulationMode.DEFAULT_MODE
var worker_count: int = 0
var duty_cycle: float = 1.0
var watching: bool = false
var _state: LeagueSeasonState
var _on_result: Callable
var _ids: Dictionary = {}
var _pool: LeagueMatchPool = null
var _clock: LeagueSyncClock = null
var _failures: PackedStringArray = []
var _recorded: int = 0
var _notice: String = ""
var _kept_notice: String = ""
var _cancelled: bool = false
var _last_statuses: Array = []
var _last_spawn_stats: Array = []
var _wanted_cpu: int = 100
var _wanted_mode: String = LeagueSimulationMode.DEFAULT_MODE
var _has_wanted: bool = false


# {
#   責務: [_init: 読む状態と、記録する関数を受け取ります]
#   処理: [1: rebindへ委ねる]
#   引数: [season: 進行中の状態; on_result: (result, keep_ids)を受けて記録する関数]
#   戻り値: [void]
# }
func _init(season: LeagueSeasonState, on_result: Callable) -> void:
	rebind(season, on_result)


# {
#   責務: [rebind: 読む状態と記録先を差し替えます（計算中の記録先も次の記録から新しい方へ渡します）]
#   処理: [1: 参照を保持します]
#   引数: [season: 進行中の状態; on_result: 記録する関数]
#   戻り値: [void]
# }
func rebind(season: LeagueSeasonState, on_result: Callable) -> void:
	_state = season
	_on_result = on_result


# {
#   責務: [configure: CPU上限とモードを設定します（計算中は変えず、次の計算の最初に適用する希望として控えます）]
#   処理: [1: 割合とモードを正規化する; 2: 計算中なら希望として控えて戻る; 3: 計算していなければ今の値へ入れ、希望は消す]
#   引数: [cpu_limit: CPU上限の割合; mode: 裏試合のモード名]
#   戻り値: [void]
#   補足: [計算中の値は変えません。希望は次の_beginの最初に適用します]
# }
func configure(cpu_limit: Variant, mode: Variant) -> void:
	var limit: int = LeagueWorkerBudget.normalize_cpu_limit(cpu_limit)
	var normalized_mode: String = LeagueSimulationMode.normalize(mode)
	if is_busy():
		_wanted_cpu = limit
		_wanted_mode = normalized_mode
		_has_wanted = true
		return
	cpu_limit_percent = limit
	simulation_mode = normalized_mode
	_has_wanted = false


# {
#   責務: [is_busy: 試合の計算中（スレッドが残っている）かを返します]
#   処理: [1: 計算スレッドの組があるかを調べます]
#   引数: []
#   戻り値: [bool: 計算中ならtrue]
# }
func is_busy() -> bool:
	return _pool != null


# {
#   責務: [is_synced: 観戦に合わせて進めている計算かを返します]
#   処理: [1: 計算中で観戦の印があるかを調べます]
#   引数: []
#   戻り値: [bool: 観戦に合わせて進めていればtrue]
# }
func is_synced() -> bool:
	return is_busy() and watching


# {
#   責務: [start: 渡された試合を並列に最後まで計算し始めます（計算中は呼びません）]
#   処理: [1: 通常の計算として_beginへ委ねる]
#   引数: [fixtures: 試合辞書の配列; keep_id: 計算はせず、直近の結果に残す試合ID（観戦で記録した試合。無ければ空）]
#   戻り値: [void]
# }
func start(fixtures: Array, keep_id: String = "") -> void:
	_begin(fixtures, keep_id, false)


# {
#   責務: [start_watch: 観戦中の試合の他会場を、観戦の演算秒に合わせて並列に進め始めます]
#   処理: [1: 観戦に合わせる計算として_beginへ委ねる]
#   引数: [fixtures: 観戦中の試合以外の同日の試合; keep_id: 観戦中の試合ID]
#   戻り値: [void]
# }
func start_watch(fixtures: Array, keep_id: String) -> void:
	_begin(fixtures, keep_id, true)


# {
#   責務: [_begin: 試合を整理して、記録すべき即時の結果を記録し、残りを計算スレッドへ渡します]
#   処理: [1: 計算中なら何もしない; 2: 直近の速報を空にし、控えた希望のCPU上限とモードを適用する; 3: 消化済みは数えて飛ばし、チームが欠けた試合は0-0を記録する; 4: 残りの入力を複製して速報を登録する; 5: 並列数をLeagueWorkerBudget.planで決めて計算スレッドを起動する; 6: 残りが無ければ締める]
#   引数: [fixtures: 試合辞書の配列; keep_id: 直近の結果に残す試合ID（無ければ空）; synced: 観戦に合わせて進めるか]
#   戻り値: [void]
# }
func _begin(fixtures: Array, keep_id: String, synced: bool) -> void:
	if is_busy():
		return
	_last_statuses = []
	_last_spawn_stats = []
	if _has_wanted:
		cpu_limit_percent = _wanted_cpu
		simulation_mode = _wanted_mode
		_has_wanted = false
	_ids = {}
	if not keep_id.is_empty():
		_ids[keep_id] = true
	total = fixtures.size()
	completed = 0
	_recorded = 0
	_failures = PackedStringArray()
	cancelling = false
	_cancelled = false
	watching = synced
	var board: LeagueLiveBoard = LeagueLiveBoard.new()
	var jobs: Array = []
	for fixture_value: Variant in fixtures:
		var fixture_id: String = str((fixture_value as Dictionary).get("id", ""))
		_ids[fixture_id] = true
		var fixture: Dictionary = _state.fixture_by_id(fixture_id)
		if fixture.is_empty() or fixture.get("played", false) == true:
			completed += 1
			continue
		var home: Variant = _state.choices_by_id.get(str(fixture.get("home_id", "")), null)
		var away: Variant = _state.choices_by_id.get(str(fixture.get("away_id", "")), null)
		var walkover: Dictionary = LeagueMatchSimulator.missing_team_result(fixture_id, home, away)
		if not walkover.is_empty():
			_keep(walkover)
			completed += 1
			continue
		var label: String = "%s vs %s" % [str(fixture.get("home_name", "")), str(fixture.get("away_name", ""))]
		jobs.append({"fixture_id": fixture_id, "label": label, "fixture": fixture.duplicate(true),
			"home": (home as Dictionary).duplicate(true), "away": (away as Dictionary).duplicate(true)})
		board.seed({"fixture_id": fixture_id, "league": str(fixture.get("league", "")), "home_name": str(fixture.get("home_name", "")),
			"away_name": str(fixture.get("away_name", "")), "game_time": 0.0, "minute": 0, "home_score": 0, "away_score": 0, "state": "PLAYING"})
	if jobs.is_empty():
		_finish()
		return
	var plan: Dictionary = LeagueWorkerBudget.plan(jobs.size(), synced, cpu_limit_percent, LeagueWorkerBudget.detect_logical_cores(), LeagueWorkerBudget.detect_available_memory())
	worker_count = plan["workers"] as int
	duty_cycle = plan["duty_cycle"] as float
	var multiplier: float = LeagueSimulationMode.ai_rethink_multiplier(simulation_mode)
	_clock = LeagueSyncClock.new()
	_pool = LeagueMatchPool.new(board, _clock)
	if synced:
		_pool.start_synced(jobs, worker_count, duty_cycle, step_limit, multiplier, play)
	else:
		_pool.start_full(jobs, worker_count, duty_cycle, play, step_limit, multiplier)


# {
#   責務: [cancel: 計算の中止を要求します（待ち合わせはpollとshutdownで行います）]
#   処理: [1: 計算中でなければ何もしない; 2: 中止の印を立てて計算スレッドへ伝える]
#   引数: []
#   戻り値: [void]
# }
func cancel() -> void:
	if _pool == null:
		return
	cancelling = true
	_pool.cancel()


# {
#   責務: [set_target: 観戦中の表の試合の演算秒を、他会場の目標として渡します]
#   処理: [1: 観戦に合わせて計算中なら時計へ書く]
#   引数: [elapsed: 表の試合の演算秒]
#   戻り値: [void]
# }
func set_target(elapsed: float) -> void:
	if is_synced():
		_clock.set_target(elapsed)


# {
#   責務: [finish_fast: 観戦が終わったので、残りの会場を最高速で完走させます]
#   処理: [1: 観戦に合わせて計算中なら最高速の印を立てる]
#   引数: []
#   戻り値: [void]
# }
func finish_fast() -> void:
	if is_synced():
		_clock.finish_fast()


# {
#   責務: [poll: 計算の終わった試合を記録し、全て終わったら締めます（主スレッドから呼びます）]
#   処理: [1: 計算中・計算なしなら何もしません; 2: 終わった結果を取り出して1件ずつ記録する（失敗は理由を控える）; 3: 全スレッドが終わっていれば待ち合わせ、速報の複製を残して締める]
#   引数: []
#   戻り値: [bool: 状態や進み具合が変わればtrue]
# }
func poll() -> bool:
	if _pool == null:
		return false
	_pool.pump()
	var running: bool = _pool.is_running()
	var changed: bool = false
	for envelope_value: Variant in _pool.drain():
		_apply(envelope_value as Dictionary)
		changed = true
	if not running:
		_pool.join_all()
		_notice = _pool.notice()
		_last_statuses = _pool.board().statuses()
		_last_spawn_stats = _pool.spawn_stats()
		_pool = null
		_clock = null
		_finish()
		changed = true
	return changed


# {
#   責務: [shutdown: 計算を中止してスレッドを必ず待ち合わせます（画面を閉じる・終える時に呼びます）]
#   処理: [1: 計算中でなければ何もしない; 2: 中止を要求する; 3: 全スレッドを待ち、その時までに終わった結果を記録する; 4: 速報の複製を残して締める]
#   引数: []
#   戻り値: [void]
# }
func shutdown() -> void:
	if _pool == null:
		return
	cancel()
	_pool.join_all()
	for envelope_value: Variant in _pool.drain():
		_apply(envelope_value as Dictionary)
	_notice = _pool.notice()
	_last_statuses = _pool.board().statuses()
	_last_spawn_stats = _pool.spawn_stats()
	_pool = null
	_clock = null
	_finish()


# {
#   責務: [_apply: 終わった1試合の封筒を、完了なら記録、失敗なら理由を控えて数えます]
#   処理: [1: 結果が完了なら記録して数える; 2: 中止中の未完了は数えない; 3: それ以外は失敗の理由（空なら既定の文）を控えて数える]
#   引数: [envelope: fixture_id・label・resultを含む封筒]
#   戻り値: [void]
# }
func _apply(envelope: Dictionary) -> void:
	var result: Dictionary = envelope.get("result", {}) as Dictionary
	if _is_complete(result):
		_keep(result)
		completed += 1
	elif not cancelling:
		var reason: String = str(result.get("failure", ""))
		if reason.is_empty():
			reason = UNFINISHED if not result.is_empty() else CRASHED
		_failures.append("%s: %s" % [str(envelope.get("label", "")), reason])
		completed += 1


# {
#   責務: [failures: 直近の計算で失敗した試合の説明を返します]
#   処理: [1: 失敗の一覧の複製を返す]
#   引数: []
#   戻り値: [PackedStringArray: 「対戦名: 理由」の一覧]
# }
func failures() -> PackedStringArray:
	return _failures.duplicate()


# {
#   責務: [was_cancelled: 直近の計算が中止されたかを返します]
#   処理: [1: 締めた時の中止の状態を返す]
#   引数: []
#   戻り値: [bool: 中止されたらtrue]
# }
func was_cancelled() -> bool:
	return _cancelled


# {
#   責務: [notice: 代替へ落ちた時の説明を返します。shutdownや_finishの後も読めるように、締めた時に控えた値を返します]
#   処理: [1: 計算中なら計算の部品の通知を返す; 2: 締めた後は控えた通知を返す（無ければ空）]
#   引数: []
#   戻り値: [String: 代替へ落ちた時の説明（無ければ空文字）]
#   補足: [_finishが通知を要約へ移して_noticeを空にするため、締めた後の読み取りは_kept_noticeで行います]
# }
func notice() -> String:
	if _pool != null:
		return _pool.notice()
	return _kept_notice


# {
#   責務: [live_statuses: 観戦中・計算中の他会場の速報の複製を返します（計算が終わった後は終わった時の速報を返します）]
#   処理: [1: 計算中なら速報の箱から追加順に複製を返す; 2: 計算が終わっていれば残した速報の複製を返す; 3: 次の計算が始まるまで残す]
#   引数: []
#   戻り値: [Array: 速報の辞書の配列]
# }
func live_statuses() -> Array:
	if _pool != null:
		return _pool.board().statuses()
	return _last_statuses.duplicate(true)


# {
#   責務: [spawn_stats: 計算用の子プロセスごとの準備完了までの時間と常駐メモリを、読み取り専用の複製で返します（負荷測定の実測用）]
#   処理: [1: 計算中ならプールの記録の複製を返す; 2: 計算が終わっていれば終わった時の記録の複製を返す]
#   引数: []
#   戻り値: [Array: {"ready_msec", "rss_kb"} の辞書の配列]
#   補足: [計算の状態は変えません。次の計算が始まるまで終わった時の記録を残します]
# }
func spawn_stats() -> Array:
	if _pool != null:
		return _pool.spawn_stats()
	return _last_spawn_stats.duplicate(true)


# {
#   責務: [progress_text: 計算の進み具合を返します]
#   処理: [1: 中止の待ちならその旨、そうでなければ件数にします]
#   引数: []
#   戻り値: [String: 表示する文]
# }
func progress_text() -> String:
	if cancelling:
		return "中止しています…"
	return "試合を計算中 %d/%d試合" % [completed, total]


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
	watching = false
	_kept_notice = _notice
	if not _notice.is_empty():
		summary += "（%s）" % _notice
		_notice = ""
