# {
#   責務: [league_parallel_tests: 裏試合の並列数・CPU割合・計算モード・他会場速報の規則をPython参照値と照合し、子プロセスの計算が逐次と全項目で完全に一致することと、再試行・本数の上限・中止・主スレッドの停止時間を実Godotで検査する]
#   フィールド: [STEP_LIMIT: 検査に使う刻み上限（全体の時間を抑えるため短くします）; FULL_STEP_LIMIT: 中止の検査に使う全長の刻み上限; STALL_LIMIT_USEC: 主スレッドが1回に止まってよい上限（1フレーム分）; WAIT_MSEC: 待ちの上限; MATCH_FILES: 公開チームの選択データのファイル名; _assertions: 検査数; _failures: 失敗数; _oracle: Python参照値; _teams: 読み込んだ公開チーム; _measure: 実測を出すか; _timing: 実測の値; _stall_usec: 主スレッドが止まった最大時間（マイクロ秒）]
#   補足: [試合全体のPython照合ではありません。並列と逐次の一致はGodot内で検査します。子プロセスは実行中のエンジン自身です。実測は--measureを付けた時だけ出します]
# }
extends SceneTree

const STEP_LIMIT: int = 2400
const FULL_STEP_LIMIT: int = 18000
const MATCH_FILES: Array[String] = [
	"kadoka_original_A/AOBA UNITED.json", "kadoka_original_A/LOAD SPIn.json",
	"kadoka_original_A/トルテポルテ.json", "kadoka_original_A/京都パープルズ.json",
	"kadoka_original_A/仙台フォレスト.json", "kadoka_original_A/信州アルプス.json",
	"kadoka_original_A/北海スノーフォックス.json", "kadoka_original_A/千葉マリナーズ.json",
]
const WAIT_MSEC: int = 120000
const STALL_LIMIT_USEC: int = 50000
const PAIRS: Array[Array] = [[0, 1], [2, 3], [4, 5], [6, 7], [1, 2], [3, 4], [5, 6], [7, 0]]

var _assertions: int = 0
var _failures: int = 0
var _oracle: Dictionary = {}
var _teams: Array[Dictionary] = []
var _measure: bool = false
var _timing: Dictionary = {}
var _stall_usec: int = 0
var _sequential_cache: Dictionary = {}


# {
#   責務: [_initialize: 検査本体を遅延呼出しへ登録します]
#   処理: [1: SceneTree初期化後に_runを実行する]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_expect: 条件を数え、偽なら失敗として記録します]
#   処理: [1: 検査数を増やす; 2: 偽なら失敗数を増やしてエラーを出す]
#   引数: [condition: 成否; label: 診断名]
#   戻り値: [void]
# }
func _expect(condition: Variant, label: String) -> void:
	_assertions += 1
	if not (condition as bool):
		_failures += 1
		push_error(label)


# {
#   責務: [_run: 全検査を順に実行し、結果の行を出して終了します]
#   処理: [1: 引数を読む; 2: Python参照値を読む; 3: 公開チームを読む; 4: 各検査を実行する; 5: 件数を表示して終了コードを返す]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	_measure = OS.get_cmdline_user_args().has("--measure")
	if not _load_oracle():
		_expect(false, "oracle fixture is readable")
	else:
		_teams = _load_teams()
		_expect(_teams.size() == MATCH_FILES.size(), "public teams load")
		_step("check_budget", Callable(self, "_check_budget"))
		_step("check_memory_info", Callable(self, "_check_memory_info"))
		_step("check_modes_and_cpu", Callable(self, "_check_modes_and_cpu"))
		_step("check_live_rows", Callable(self, "_check_live_rows"))
		_step("check_sync_clock_and_limiter", Callable(self, "_check_sync_clock_and_limiter"))
		_step("check_board", Callable(self, "_check_board"))
		_step("check_parallel_matches_equal_sequential", Callable(self, "_check_parallel_matches_equal_sequential"))
		_step("check_watch_pacing_matches_sequential", Callable(self, "_check_watch_pacing_matches_sequential"))
		_step("check_crash_isolation", Callable(self, "_check_crash_isolation"))
		_step("check_spawn_limit_falls_back", Callable(self, "_check_spawn_limit_falls_back"))
		_step("check_cancel_and_join", Callable(self, "_check_cancel_and_join"))
		_step("check_killed_child_after_fast_gets_target", Callable(self, "_check_killed_child_after_fast_gets_target"))
		_step("check_missing_engine_falls_back", Callable(self, "_check_missing_engine_falls_back"))
		if _measure:
			_step("report_timing", Callable(self, "_report_timing"))
	print("KADOCALCIO_LEAGUE_PARALLEL_TESTS: passed=%d failed=%d" % [_assertions - _failures, _failures])
	quit(0 if _failures == 0 else 1)

# {
#   責務: [_step: 1件の検査を実行し、開始から終わりまでの時間を出します（どこで時間がかかるかを見るため）]
#   処理: [1: 開始の時刻を取る; 2: 検査を呼ぶ; 3: 名前と経過ミリ秒を出す]
#   引数: [name: 検査の名前; check: 実行する関数]
#   戻り値: [void]
# }
func _step(name: String, check: Callable) -> void:
	var started: int = Time.get_ticks_msec()
	check.call()
	print("KADOCALCIO_LEAGUE_PARALLEL_STEP: %s msec=%d" % [name, Time.get_ticks_msec() - started])


# {
#   責務: [_load_oracle: --oracleで渡されたPython参照値のJSONを読みます]
#   処理: [1: 引数から--oracleの次のパスを探す; 2: JSONの辞書として読む]
#   引数: []
#   戻り値: [bool: 読めたらtrue]
# }
func _load_oracle() -> bool:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var index: int = args.find("--oracle")
	if index < 0 or index + 1 >= args.size():
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[index + 1]))
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	_oracle = parsed as Dictionary
	return true


# {
#   責務: [_load_teams: 検査に使う公開チームの選択データを読みます]
#   処理: [1: teamsフォルダを基準にファイルごとに読む; 2: 読めたものの選択データを配列にする]
#   引数: []
#   戻り値: [Array[Dictionary]: 選択データの配列]
# }
func _load_teams() -> Array[Dictionary]:
	var root: String = ProjectSettings.globalize_path("res://../teams").simplify_path()
	var teams: Array[Dictionary] = []
	for file: String in MATCH_FILES:
		var result: TeamLoadResult = TeamJsonRepository.new().load_file(root.path_join(file), root)
		if result.team != null:
			teams.append(result.team.to_choice())
	return teams


# {
#   責務: [_fixtures: 公開チームの組から検査用の試合辞書を作ります]
#   処理: [1: 組ごとに試合ID・名前・選択データを作る]
#   引数: []
#   戻り値: [Array[Dictionary]: 試合辞書（fixture・home・away・id）の配列]
# }
func _fixtures() -> Array[Dictionary]:
	var jobs: Array[Dictionary] = []
	for index: int in range(PAIRS.size()):
		var home: Dictionary = _teams[PAIRS[index][0]].duplicate(true)
		var away: Dictionary = _teams[PAIRS[index][1]].duplicate(true)
		var fixture_id: String = "P%d" % index
		jobs.append({"fixture_id": fixture_id, "label": "%s vs %s" % [home["name"], away["name"]],
			"fixture": {"id": fixture_id, "home_name": home["name"], "away_name": away["name"], "league": "検査"}, "home": home, "away": away})
	return jobs


# {
#   責務: [_check_budget: 並列数・稼働割合の規則をPython参照値と照合します]
#   処理: [1: 各場合でLeagueWorkerBudget.planを呼ぶ; 2: 並列数・基準・稼働割合をPythonの値と比べる]
#   引数: []
#   戻り値: [void]
# }
func _check_budget() -> void:
	for case_value: Variant in _oracle["budget"] as Array:
		var case: Dictionary = case_value as Dictionary
		var plan: Dictionary = LeagueWorkerBudget.plan((case["tasks"] as int), case["reserve_for_ui"] as bool, case["cpu_limit"],
			(case["logical_cores"] as int), (case["available_memory"] as int))
		var label: String = "budget %s" % JSON.stringify(case)
		_expect((plan["full_budget"] as int) == (case["full_budget"] as int), label + " full budget")
		_expect((plan["workers"] as int) == (case["workers"] as int), label + " workers")
		_expect(absf((plan["duty_cycle"] as float) - (case["duty_cycle"] as float)) < 0.000001, label + " duty cycle")


# {
#   責務: [_check_memory_info: 空きメモリの辞書からの選び方（available・free・両方なし）を、OSに触れずに確かめます]
#   処理: [1: availableが正ならそれを選ぶ; 2: availableが無い・0ならfreeを選ぶ; 3: 両方無ければ既定の4GBを選ぶ]
#   引数: []
#   戻り値: [void]
# }
func _check_memory_info() -> void:
	_expect(LeagueWorkerBudget.available_memory_from_info({"available": 3000, "free": 2000}) == 3000, "memory prefers available")
	_expect(LeagueWorkerBudget.available_memory_from_info({"available": 0, "free": 2000}) == 2000, "memory uses free when available is 0")
	_expect(LeagueWorkerBudget.available_memory_from_info({"free": 2000}) == 2000, "memory uses free when available is missing")
	_expect(LeagueWorkerBudget.available_memory_from_info({"physical": 9000}) == LeagueWorkerBudget.FALLBACK_MEMORY_BYTES, "memory falls back to 4GB")
	_expect(LeagueWorkerBudget.FALLBACK_MEMORY_BYTES == 4 * 1024 * 1024 * 1024, "fallback memory is 4GB")


# {
#   責務: [_check_modes_and_cpu: 計算モードの倍率と、CPU上限の正規化をPython参照値と照合します]
#   処理: [1: 各モードの倍率を比べる; 2: 未知の保存値は既定へ戻ることを確かめる; 3: CPU上限の正規化を比べる]
#   引数: []
#   戻り値: [void]
# }
func _check_modes_and_cpu() -> void:
	var mode: Dictionary = _oracle["mode"] as Dictionary
	for name: String in (mode["modes"] as Dictionary).keys():
		_expect(absf(LeagueSimulationMode.ai_rethink_multiplier(name) - ((mode["modes"] as Dictionary)[name] as float)) < 0.000001, "multiplier " + name)
	_expect(LeagueSimulationMode.normalize(" precise ") == "PRECISE", "mode normalize trims and uppercases")
	_expect(LeagueSimulationMode.normalize("unknown") == LeagueSimulationMode.DEFAULT_MODE, "unknown mode falls back to default")
	for case_value: Variant in mode["normalize_cpu"] as Array:
		var case: Dictionary = case_value as Dictionary
		_expect(LeagueWorkerBudget.normalize_cpu_limit(case["input"]) == (case["expected"] as int), "cpu normalize %s" % JSON.stringify(case["input"]))


# {
#   責務: [_check_live_rows: 他会場速報の確定結果の重ね合わせ・スクロール範囲・表示範囲をPython参照値と照合します]
#   処理: [1: 重ね合わせの結果を比べる; 2: 最大・収めた位置を比べる; 3: 表示範囲を比べる]
#   引数: []
#   戻り値: [void]
# }
func _check_live_rows() -> void:
	var live: Dictionary = _oracle["live"] as Dictionary
	_expect(_same_rows(LeagueLiveRows.merged(live["statuses"] as Array, live["results"] as Array), live["merged"] as Array), "live rows merge matches Python")
	for case_value: Variant in live["max_scroll"] as Array:
		var case: Dictionary = case_value as Dictionary
		_expect(LeagueLiveRows.max_scroll((case["count"] as int)) == (case["expected"] as int), "max scroll %d" % (case["count"] as int))
	for case_value: Variant in live["clamp_scroll"] as Array:
		var case: Dictionary = case_value as Dictionary
		_expect(LeagueLiveRows.clamp_scroll((case["row"] as int), (case["count"] as int)) == (case["expected"] as int), "clamp scroll %d" % (case["row"] as int))
	for case_value: Variant in live["visible"] as Array:
		var case: Dictionary = case_value as Dictionary
		var view: Dictionary = LeagueLiveRows.visible(live["statuses"] as Array, (case["row"] as int))
		_expect((view["first"] as int) == (case["expected_first"] as int) and (view["last"] as int) == (case["expected_last"] as int), "visible range %d" % (case["row"] as int))
	_expect(LeagueLiveRows.clock_text({"state": "FULLTIME", "game_time": 10.0}) == "終了", "fulltime clock text")
	_expect(LeagueLiveRows.clock_text({"state": "PLAYING", "game_time": 754.9}) == "12:34", "clock text mm:ss")


# {
#   責務: [_same_value: 整数と小数の違いを除いて、2つの値が同じかを返します]
#   処理: [1: 両方が数なら数値として比べる; 2: それ以外は表記を比べる]
#   引数: [left: 値; right: 値]
#   戻り値: [bool: 同じならtrue]
# }
func _same_value(left: Variant, right: Variant) -> bool:
	if (left is int or left is float) and (right is int or right is float):
		var a: float = (left as float) if left is float else float(left as int)
		var b: float = (right as float) if right is float else float(right as int)
		return absf(a - b) < 0.0000001
	return str(left) == str(right)


# {
#   責務: [_same_rows: 速報の行が項目ごとに一致するかを返します（JSONの整数と小数の違いを表記で揃えて比べます）]
#   処理: [1: 件数を比べる; 2: 行ごとに項目数と各項目の表記を比べる]
#   引数: [left: 行の配列; right: 行の配列]
#   戻り値: [bool: 一致すればtrue]
# }
func _same_rows(left: Array, right: Array) -> bool:
	if left.size() != right.size():
		return false
	for index: int in range(left.size()):
		var a: Dictionary = left[index] as Dictionary
		var b: Dictionary = right[index] as Dictionary
		if a.size() != b.size():
			return false
		for key: Variant in a.keys():
			if not b.has(key) or not _same_value(a[key], b[key]):
				return false
	return true


# {
#   責務: [_check_sync_clock_and_limiter: 同期時計の目標・最高速・稼働割合の制限の基本を確かめます]
#   処理: [1: 目標は0以上に収まる; 2: 最高速の後は無限大になり変わらない; 3: 稼働割合1は眠らない]
#   引数: []
#   戻り値: [void]
# }
func _check_sync_clock_and_limiter() -> void:
	var clock: LeagueSyncClock = LeagueSyncClock.new()
	_expect(clock.target() == 0.0, "sync clock starts at zero")
	clock.set_target(-3.0)
	_expect(clock.target() == 0.0, "sync target is not negative")
	clock.set_target(12.5)
	_expect(clock.target() == 12.5, "sync target follows the watched clock")
	clock.finish_fast()
	clock.set_target(1.0)
	_expect(clock.is_fast() and clock.target() == INF, "fast finish ignores later targets")
	var limiter: LeagueCpuLimiter = LeagueCpuLimiter.new(1.0)
	var started: int = Time.get_ticks_usec()
	for index: int in range(2000):
		limiter.throttle()
	_expect(Time.get_ticks_usec() - started < 200000, "full duty never sleeps")


# {
#   責務: [_check_board: 速報の箱が表示の順番を保ち、結果を一度だけ渡すことを確かめます]
#   処理: [1: 会場を追加順に登録する; 2: 速報を上書きしても順番は変わらない; 3: 取り出した結果は空になる]
#   引数: []
#   戻り値: [void]
# }
func _check_board() -> void:
	var board: LeagueLiveBoard = LeagueLiveBoard.new()
	board.seed({"fixture_id": "B1", "league": "A"})
	board.seed({"fixture_id": "B2", "league": "A"})
	board.publish({"fixture_id": "B2", "home_score": 2})
	var rows: Array = board.statuses()
	_expect(rows.size() == 2 and str(rows[0]["fixture_id"]) == "B1" and (rows[1]["home_score"] as int) == 2 and str(rows[1]["league"]) == "A", "board keeps order and merges")
	board.push_result({"fixture_id": "B1", "label": "x", "result": {"fulltime": true}})
	_expect(board.drain_results().size() == 1 and board.drain_results().is_empty(), "results are drained once")


# {
#   責務: [_full_results: 1本の逐次と同じ入力を、子プロセスへ並列数ぶん割り振って最後まで計算し、結果を集めます]
#   処理: [1: 箱と同期時計と組を作る; 2: 全試合を並べて子を起動する; 3: 終わった封筒を随時集める; 4: 全員終わったら待ち合わせる]
#   引数: [jobs: 試合の仕事の配列; workers: 並列数; limit: 刻み上限]
#   戻り値: [Dictionary: 試合IDから結果の辞書（封筒の中身）]
# }
func _full_results(jobs: Array, workers: int, limit: int) -> Dictionary:
	var pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), LeagueSyncClock.new())
	pool.start_full(jobs, workers, 1.0, Callable(), limit, 1.0)
	var collected: Dictionary = _collect(pool)
	pool.join_all()
	return collected

# {
#   責務: [_collect: 計算プールの封筒を全員終わるまで集めます（主スレッドから待ちながら呼びます）]
#   処理: [1: 実行中なら drain で封筒を取る; 2: 終わるか上限時間を超えたら抜ける; 3: 少し待って繰り返す]
#   引数: [pool: 起動済みの計算プール]
#   戻り値: [Dictionary: 試合IDから結果の辞書]
# }
func _collect(pool: LeagueMatchPool) -> Dictionary:
	var collected: Dictionary = {}
	var started: int = Time.get_ticks_msec()
	while true:
		var running: bool = pool.is_running()
		for envelope_value: Variant in pool.drain():
			var envelope: Dictionary = envelope_value as Dictionary
			collected[str(envelope["fixture_id"])] = envelope["result"]
		if not running or Time.get_ticks_msec() - started > WAIT_MSEC:
			break
		OS.delay_msec(2)
	return collected

# {
#   責務: [_synced_results: 観戦の演算秒の進みに合わせて、同じ入力を子プロセスで進め、最後に最高速で完走させて結果を集めます]
#   処理: [1: 目標を少しずつ上げて渡す; 2: 途中で最高速へ切り替える; 3: 全員終わったら待ち合わせる]
#   引数: [jobs: 試合の仕事の配列; workers: 並列数; limit: 刻み上限]
#   戻り値: [Dictionary: 試合IDから結果の辞書]
# }
func _synced_results(jobs: Array, workers: int, limit: int) -> Dictionary:
	var clock: LeagueSyncClock = LeagueSyncClock.new()
	var pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), clock)
	pool.start_synced(jobs, workers, 1.0, limit, 1.0)
	var collected: Dictionary = {}
	var tick: int = 0
	while true:
		var running: bool = pool.is_running()
		for envelope_value: Variant in pool.drain():
			var envelope: Dictionary = envelope_value as Dictionary
			collected[str(envelope["fixture_id"])] = envelope["result"]
		if not running:
			break
		tick += 1
		if tick < 40:
			clock.set_target(float(tick) * 4.0)
		else:
			clock.finish_fast()
		OS.delay_msec(1)
	pool.join_all()
	return collected

# {
#   責務: [_same_result: 2つの結果が辞書の全項目で完全に一致するかを返します]
#   処理: [1: 辞書どうしを == で比べる（小数も含めて全項目）]
#   引数: [left: 結果; right: 結果]
#   戻り値: [bool: 一致すればtrue]
# }
func _same_result(left: Dictionary, right: Dictionary) -> bool:
	return left == right

# {
#   責務: [_sequential: 同じ仕事を親の中で1本ずつ逐次に計算し、識別子ごとの結果を返します（基準の値）]
#   処理: [1: 識別子の結果が無ければ LeagueMatchSimulator.play_match を刻み上限つきで呼んで保存する（同じ試合は1回だけ計算する）; 2: 識別子をキーに辞書へ入れる]
#   引数: [jobs: 試合の仕事の配列]
#   戻り値: [Dictionary: 試合IDから結果の辞書]
# }
func _sequential(jobs: Array) -> Dictionary:
	var results: Dictionary = {}
	for job_value: Variant in jobs:
		var job: Dictionary = job_value as Dictionary
		var key: String = str(job["fixture_id"])
		if not _sequential_cache.has(key):
			_sequential_cache[key] = LeagueMatchSimulator.play_match(job["fixture"] as Dictionary, job["home"] as Dictionary, job["away"] as Dictionary, STEP_LIMIT, 1.0)
		results[key] = _sequential_cache[key]
	return results

# {
#   責務: [_check_parallel_matches_equal_sequential: 同じ試合の組を逐次で1本ずつ計算した結果と、子プロセスへ割り振って計算した結果が全項目で完全に一致することを確かめます]
#   処理: [1: 逐次で全試合を計算する; 2: 子プロセス2本で同じ入力を計算する; 3: 試合ごとに辞書の全項目を比べる]
#   引数: []
#   戻り値: [void]
# }
func _check_parallel_matches_equal_sequential() -> void:
	var jobs: Array[Dictionary] = _fixtures()
	var sequential_started: int = Time.get_ticks_usec()
	var sequential: Dictionary = _sequential(jobs)
	var sequential_seconds: float = (Time.get_ticks_usec() - sequential_started) / 1000000.0
	var parallel_started: int = Time.get_ticks_usec()
	var parallel: Dictionary = _full_results(jobs, 2, STEP_LIMIT)
	var parallel_seconds: float = (Time.get_ticks_usec() - parallel_started) / 1000000.0
	_expect(parallel.size() == jobs.size(), "parallel returns every match")
	for job: Dictionary in jobs:
		var key: String = str(job["fixture_id"])
		_expect(parallel.has(key) and _same_result(sequential[key] as Dictionary, parallel[key] as Dictionary), "parallel equals sequential in every field: " + key)
	_expect((sequential.values()[0] as Dictionary).get("engine_steps", 0) > 0, "matches actually advanced")
	_timing = {"sequential": sequential_seconds, "parallel": parallel_seconds}

# {
#   責務: [_check_watch_pacing_matches_sequential: 観戦の進みに合わせた子プロセスの計算の結果も、逐次の結果と全項目で完全に一致することを確かめます]
#   処理: [1: 逐次の結果を使う; 2: 観戦に合わせて子プロセス3本で進める; 3: 試合ごとに辞書の全項目を比べる]
#   引数: []
#   戻り値: [void]
# }
func _check_watch_pacing_matches_sequential() -> void:
	var jobs: Array[Dictionary] = _fixtures()
	var sequential: Dictionary = _sequential(jobs)
	var synced: Dictionary = _synced_results(jobs, 3, STEP_LIMIT)
	_expect(synced.size() == jobs.size(), "synced returns every match")
	for job: Dictionary in jobs:
		var key: String = str(job["fixture_id"])
		_expect(synced.has(key) and _same_result(sequential[key] as Dictionary, synced[key] as Dictionary), "synced equals sequential in every field: " + key)

# {
#   責務: [_check_crash_isolation: 1試合が何度も異常終了しても、他の試合は完了し、その試合だけが失敗として返ることを確かめます]
#   処理: [1: 子に「P1」で異常終了させる印を渡す; 2: 4試合を計算して全件の封筒が届くか見る; 3: P1 は2回で失敗になり、他は逐次と全項目で一致することを見る; 4: 起動回数が上限内に収まるかを見る]
#   引数: []
#   戻り値: [void]
# }
func _check_crash_isolation() -> void:
	var jobs: Array = _fixtures().slice(0, 4)
	var sequential: Dictionary = _sequential(jobs)
	var pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), LeagueSyncClock.new())
	pool.child_extra_args = PackedStringArray(["--crash-fixture=P1"])
	pool.start_full(jobs, 2, 1.0, Callable(), STEP_LIMIT, 1.0)
	var collected: Dictionary = _collect(pool)
	pool.join_all()
	_expect(collected.size() == jobs.size(), "every job reports even when one keeps crashing")
	var failed: Dictionary = collected.get("P1", {}) as Dictionary
	_expect(str(failed.get("finish_reason", "")) == "crashed" and failed.get("fulltime") == false, "a match that crashes twice is reported as crashed")
	for key: String in ["P0", "P2", "P3"]:
		_expect(collected.has(key) and _same_result(sequential[key] as Dictionary, collected[key] as Dictionary), "other matches equal sequential after a crash: " + key)
	_expect(pool.spawn_count() <= pool.spawn_limit(), "spawns stay within the limit after crashes")

# {
#   責務: [_check_cancel_and_join: 中止と終了の時に子プロセスが残らず、主スレッドが50ms以上止まらないことを確かめます]
#   処理: [1: 全長の試合を子2本で始め、準備を待つ; 2: 中止し、止まるまで pump を呼ぶ; 3: 待ち合わせて子が残らないことを見る; 4: 観戦の組も同じく確かめる; 5: 主スレッドが1回に止まった最大時間を見る]
#   引数: []
#   戻り値: [void]
# }
func _check_cancel_and_join() -> void:
	var jobs: Array[Dictionary] = _fixtures()
	var pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), LeagueSyncClock.new())
	pool.start_full(jobs, 2, 1.0, Callable(), FULL_STEP_LIMIT, 1.0)
	var pids: Array = _wait_for_ready(pool, 2)
	_expect(pids.size() == 2, "both children report ready before cancel")
	OS.delay_msec(100)
	var started: int = Time.get_ticks_usec()
	pool.cancel()
	_note_stall(started)
	var limit_started: int = Time.get_ticks_msec()
	while pool.is_running() and Time.get_ticks_msec() - limit_started < WAIT_MSEC:
		var tick: int = Time.get_ticks_usec()
		pool.drain()
		_note_stall(tick)
		OS.delay_msec(10)
	_expect(not pool.is_running(), "cancel stops the pool")
	started = Time.get_ticks_usec()
	pool.join_all()
	_note_stall(started)
	for pid_value: Variant in pids:
		_expect(not WorkerProcess.pid_is_alive(pid_value as int), "no child survives cancel and join")

	var watch_pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), LeagueSyncClock.new())
	watch_pool.start_synced(jobs, 3, 1.0, FULL_STEP_LIMIT, 1.0)
	var watch_pids: Array = _wait_for_ready(watch_pool, 3)
	_expect(watch_pids.size() == 3, "all watched children report ready before cancel")
	started = Time.get_ticks_usec()
	watch_pool.cancel()
	_note_stall(started)
	started = Time.get_ticks_usec()
	watch_pool.join_all()
	_note_stall(started)
	_expect(not watch_pool.is_running(), "cancelled synced batch stops")
	for pid_value: Variant in watch_pids:
		_expect(not WorkerProcess.pid_is_alive(pid_value as int), "no watched child survives cancel and join")
	print("KADOCALCIO_LEAGUE_PARALLEL_STALL: max_msec=%.1f limit_msec=%.1f" % [_stall_usec / 1000.0, STALL_LIMIT_USEC / 1000.0])
	_expect(_stall_usec <= STALL_LIMIT_USEC, "the main thread stops at most 50 ms on cancel, drain and join")

# {
#   責務: [_check_spawn_limit_falls_back: 子が準備を返さず落ち続ける時に、起動回数が上限で止まり、残りは代替で全件完了することを確かめます]
#   処理: [1: 起動できるが直ぐ終わる実行ファイル（/bin/false）を指定する; 2: 2試合を計算する; 3: 起動回数が上限以内で、準備完了の前の落ち続けから代替へ落ち、案内が出て、結果が逐次と一致することを見る]
#   引数: []
#   戻り値: [void]
# }
func _check_spawn_limit_falls_back() -> void:
	var jobs: Array = _fixtures().slice(0, 2)
	var sequential: Dictionary = _sequential(jobs)
	var pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), LeagueSyncClock.new())
	pool.engine_path = "/bin/false"
	pool.start_full(jobs, 2, 1.0, Callable(), STEP_LIMIT, 1.0)
	var collected: Dictionary = _collect(pool)
	pool.join_all()
	_expect(pool.spawn_count() <= pool.spawn_limit(), "restarts stay within the spawn limit (%d)" % pool.spawn_limit())
	_expect(not pool.notice().is_empty(), "running out of spawns falls back with a notice")
	_expect(collected.size() == jobs.size(), "the fallback returns every match")
	for key: String in sequential.keys():
		_expect(collected.has(key) and _same_result(sequential[key] as Dictionary, collected[key] as Dictionary), "fallback equals sequential in every field: " + key)

# {
#   責務: [_check_killed_child_after_fast_gets_target: 最高速にした後に子が落ちて起こし直されても、新しい子に最高速の目標が届き、全試合が逐次と一致して終わることを確かめます]
#   処理: [1: 4試合を観戦の組2本で始め、準備を待つ; 2: 時計を最高速にして目標を送らせる; 3: 最初の子を強制終了する; 4: 全試合の結果が届くまで待ち、逐次と全項目で比べる]
#   引数: []
#   戻り値: [void]
# }
func _check_killed_child_after_fast_gets_target() -> void:
	var jobs: Array = _fixtures().slice(0, 4)
	var sequential: Dictionary = _sequential(jobs)
	var clock: LeagueSyncClock = LeagueSyncClock.new()
	var pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), clock)
	pool.start_synced(jobs, 2, 1.0, STEP_LIMIT, 1.0)
	var pids: Array = _wait_for_ready(pool, 2)
	_expect(pids.size() == 2, "both watched children report ready before the kill")
	clock.finish_fast()
	pool.pump()
	OS.kill(pids[0] as int)
	var collected: Dictionary = _collect(pool)
	pool.join_all()
	_expect(collected.size() == jobs.size(), "every match ends after a fast child is killed (got %d)" % collected.size())
	for job: Dictionary in jobs:
		var key: String = str(job["fixture_id"])
		_expect(collected.has(key) and _same_result(sequential[key] as Dictionary, collected[key] as Dictionary), "matches equal sequential after a fast child is killed: " + key)

# {
#   責務: [_check_missing_engine_falls_back: 実行ファイルが無くて子が準備前に落ち続けても、全試合が代替で完了し、異常終了の結果が出ず、代替の案内が出ることを確かめます]
#   処理: [1: 存在しない実行ファイルを指定し、時計を最高速にして2試合を観戦の組2本で始める; 2: 上限時間まで結果を集める; 3: 全件が返り、crashed が無く、案内が空でないことを見る]
#   引数: []
#   戻り値: [void]
# }
func _check_missing_engine_falls_back() -> void:
	var jobs: Array = _fixtures().slice(0, 2)
	var clock: LeagueSyncClock = LeagueSyncClock.new()
	clock.finish_fast()
	var pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), clock)
	pool.engine_path = "/nonexistent/kadocalcio-engine-missing"
	pool.start_synced(jobs, 2, 1.0, STEP_LIMIT, 1.0)
	var collected: Dictionary = {}
	var started: int = Time.get_ticks_msec()
	while true:
		var running: bool = pool.is_running()
		for envelope_value: Variant in pool.drain():
			var envelope: Dictionary = envelope_value as Dictionary
			collected[str(envelope["fixture_id"])] = envelope["result"]
		if not running or Time.get_ticks_msec() - started > WAIT_MSEC:
			break
		OS.delay_msec(2)
	pool.join_all()
	_expect(collected.size() == jobs.size(), "missing engine: every match returns (got %d)" % collected.size())
	for key: String in collected.keys():
		_expect(str((collected[key] as Dictionary).get("finish_reason", "")) != "crashed", "missing engine: no match is reported as crashed: " + key)
	_expect(not pool.notice().is_empty(), "missing engine: falls back with a notice")

# {
#   責務: [_wait_for_ready: 子が準備完了を返すまで pump しながら待ち、起動した子のプロセス番号を返します]
#   処理: [1: 準備完了の数が足りない間は pump して待つ; 2: 準備完了の記録からプロセス番号を集める]
#   引数: [pool: 起動済みの計算プール; count: 待つ子の数]
#   戻り値: [Array: プロセス番号の配列]
# }
func _wait_for_ready(pool: LeagueMatchPool, count: int) -> Array:
	var started: int = Time.get_ticks_msec()
	# 準備の待ちは中止・終了の時間ではないため、停止時間には含めません（子の起動は主スレッドで行われます）。
	while pool.spawn_stats().size() < count and Time.get_ticks_msec() - started < WAIT_MSEC:
		pool.pump()
		OS.delay_msec(10)
	var pids: Array = []
	for stat_value: Variant in pool.spawn_stats():
		pids.append((stat_value as Dictionary)["pid"])
	return pids

# {
#   責務: [_note_stall: 主スレッドが1回の処理で止まった時間を記録し、最大を更新します]
#   処理: [1: 開始からの経過（マイクロ秒）を求める; 2: 最大より大きければ置き換える]
#   引数: [started: 処理の開始時刻（マイクロ秒）]
#   戻り値: [void]
# }
func _note_stall(started: int) -> void:
	_stall_usec = maxi(_stall_usec, Time.get_ticks_usec() - started)

# {
#   責務: [_report_timing: 全長の試合を1本と子プロセスで計算した時間を、実測として出します（--measureの時だけ）]
#   処理: [1: 全長の試合を逐次で計算して時間を測る; 2: 同じ入力を子プロセスで計算して時間を測る; 3: 行として出す]
#   引数: []
#   戻り値: [void]
# }
func _report_timing() -> void:
	var jobs: Array[Dictionary] = _fixtures()
	var started: int = Time.get_ticks_usec()
	for job: Dictionary in jobs:
		LeagueMatchSimulator.play_match(job["fixture"] as Dictionary, job["home"] as Dictionary, job["away"] as Dictionary, FULL_STEP_LIMIT, 1.0)
	var single: float = (Time.get_ticks_usec() - started) / 1000000.0
	started = Time.get_ticks_usec()
	_full_results(jobs, LeagueWorkerBudget.plan(jobs.size(), false, 100, LeagueWorkerBudget.detect_logical_cores(), LeagueWorkerBudget.detect_available_memory())["workers"] as int, FULL_STEP_LIMIT)
	var multi: float = (Time.get_ticks_usec() - started) / 1000000.0
	print("KADOCALCIO_LEAGUE_PARALLEL_TIMING: matches=%d single_thread=%.2fs parallel=%.2fs" % [jobs.size(), single, multi])
