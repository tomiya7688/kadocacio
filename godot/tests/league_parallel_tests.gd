# {
#   責務: [league_parallel_tests: 裏試合の並列数・CPU割合・計算モード・他会場速報の規則をPython参照値と照合し、並列と逐次で試合結果が完全に一致することと、中止・失敗の隔離・観戦に合わせる進め方を実Godotで検査する]
#   フィールド: [STEP_LIMIT: 検査に使う刻み上限（全体の時間を抑えるため短くします）; MATCH_FILES: 公開チームの選択データのファイル名; _assertions: 検査数; _failures: 失敗数; _oracle: Python参照値; _teams: 読み込んだ公開チーム; _measure: 実測を出すか]
#   補足: [試合全体のPython照合ではありません。並列と逐次の一致はGodot内で検査します。実測は--measureを付けた時だけ出します]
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
const COMPARED_KEYS: Array[String] = ["home_score", "away_score", "home_shots", "away_shots", "home_possession",
	"away_possession", "goal_scorers", "game_time", "engine_steps", "fulltime", "finish_reason"]
const PAIRS: Array[Array] = [[0, 1], [2, 3], [4, 5], [6, 7], [1, 2], [3, 4], [5, 6], [7, 0]]

var _assertions: int = 0
var _failures: int = 0
var _oracle: Dictionary = {}
var _teams: Array[Dictionary] = []
var _measure: bool = false
var _timing: Dictionary = {}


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
		_check_budget()
		_check_modes_and_cpu()
		_check_live_rows()
		_check_sync_clock_and_limiter()
		_check_board()
		_check_parallel_matches_equal_sequential()
		_check_watch_pacing_matches_sequential()
		_check_failure_isolation()
		_check_cancel_and_join()
		if _measure:
			_report_timing()
	print("KADOCALCIO_LEAGUE_PARALLEL_TESTS: passed=%d failed=%d" % [_assertions - _failures, _failures])
	quit(0 if _failures == 0 else 1)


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
#   責務: [_full_results: 1本の主スレッドの逐次と同じ入力を、複数スレッドの共有の待ち行列で最後まで計算して結果を集めます]
#   処理: [1: 箱と同期時計と組を作る; 2: 全試合を並べて起動する; 3: 終わった封筒を随時集める; 4: 全員終わったら待ち合わせる]
#   引数: [jobs: 試合の仕事の配列; workers: 並列数; limit: 刻み上限]
#   戻り値: [Dictionary: 試合IDから結果の辞書（封筒の中身）]
# }
func _full_results(jobs: Array, workers: int, limit: int) -> Dictionary:
	var pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), LeagueSyncClock.new())
	pool.start_full(jobs, workers, 1.0, Callable(), limit, 1.0)
	var collected: Dictionary = {}
	while true:
		var running: bool = pool.is_running()
		for envelope_value: Variant in pool.drain():
			var envelope: Dictionary = envelope_value as Dictionary
			collected[str(envelope["fixture_id"])] = envelope["result"]
		if not running:
			break
		OS.delay_msec(2)
	pool.join_all()
	return collected


# {
#   責務: [_synced_results: 観戦の演算秒の進みに合わせて、同じ入力を複数スレッドで進め、最後に最高速で完走させて結果を集めます]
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
#   責務: [_same_result: 2つの結果が検査項目で完全に一致するかを返します]
#   処理: [1: 比べる項目を順に見る; 2: 1つでも違えばfalse]
#   引数: [left: 結果; right: 結果]
#   戻り値: [bool: 一致すればtrue]
# }
func _same_result(left: Dictionary, right: Dictionary) -> bool:
	for key: String in COMPARED_KEYS:
		if left.get(key) != right.get(key):
			return false
	return true


# {
#   責務: [_check_parallel_matches_equal_sequential: 同じ試合の組を1本で順番に計算した結果と、複数スレッドで同時に計算した結果が完全に一致することを確かめます]
#   処理: [1: 逐次で全試合を計算する; 2: 複数スレッドで同じ入力を計算する; 3: 試合ごとに検査項目を比べる]
#   引数: []
#   戻り値: [void]
# }
func _check_parallel_matches_equal_sequential() -> void:
	var jobs: Array[Dictionary] = _fixtures()
	var sequential_started: int = Time.get_ticks_usec()
	var sequential: Dictionary = {}
	for job: Dictionary in jobs:
		sequential[job["fixture_id"]] = LeagueMatchSimulator.play_match(job["fixture"] as Dictionary, job["home"] as Dictionary, job["away"] as Dictionary, STEP_LIMIT, 1.0)
	var sequential_seconds: float = (Time.get_ticks_usec() - sequential_started) / 1000000.0
	var parallel_started: int = Time.get_ticks_usec()
	var parallel: Dictionary = _full_results(jobs, 2, STEP_LIMIT)
	var parallel_seconds: float = (Time.get_ticks_usec() - parallel_started) / 1000000.0
	_expect(parallel.size() == jobs.size(), "parallel returns every match")
	for job: Dictionary in jobs:
		var key: String = str(job["fixture_id"])
		_expect(parallel.has(key) and _same_result(sequential[key] as Dictionary, parallel[key] as Dictionary), "parallel equals sequential: " + key)
	_expect((sequential.values()[0] as Dictionary).get("engine_steps", 0) > 0, "matches actually advanced")
	_timing = {"sequential": sequential_seconds, "parallel": parallel_seconds}


# {
#   責務: [_check_watch_pacing_matches_sequential: 観戦の進みに合わせた計算の結果も、逐次の結果と完全に一致することを確かめます]
#   処理: [1: 逐次の結果を使う; 2: 観戦に合わせて複数スレッドで進める; 3: 試合ごとに検査項目を比べる]
#   引数: []
#   戻り値: [void]
# }
func _check_watch_pacing_matches_sequential() -> void:
	var jobs: Array[Dictionary] = _fixtures()
	var sequential: Dictionary = {}
	for job: Dictionary in jobs:
		sequential[job["fixture_id"]] = LeagueMatchSimulator.play_match(job["fixture"] as Dictionary, job["home"] as Dictionary, job["away"] as Dictionary, STEP_LIMIT, 1.0)
	var synced: Dictionary = _synced_results(jobs, 3, STEP_LIMIT)
	_expect(synced.size() == jobs.size(), "synced returns every match")
	for job: Dictionary in jobs:
		var key: String = str(job["fixture_id"])
		_expect(synced.has(key) and _same_result(sequential[key] as Dictionary, synced[key] as Dictionary), "synced equals sequential: " + key)


# {
#   責務: [_check_failure_isolation: 1試合の失敗や異常な結果が他の試合を止めないことを確かめます]
#   処理: [1: 一部が辞書でない結果・拒否を返す仕事を混ぜる; 2: 全件の封筒が届くことを確かめる; 3: 失敗の試合だけ完了扱いにならないことを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_failure_isolation() -> void:
	var jobs: Array = []
	for index: int in range(4):
		jobs.append({"fixture_id": "F%d" % index, "label": "f%d" % index, "fixture": {"id": "F%d" % index}, "home": {}, "away": {}})
	var pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), LeagueSyncClock.new())
	pool.start_full(jobs, 2, 1.0, Callable(self, "_fake_play"), STEP_LIMIT, 1.0)
	var collected: Dictionary = {}
	var guard: int = 0
	while collected.size() < jobs.size() and guard < 5000:
		for envelope_value: Variant in pool.drain():
			var envelope: Dictionary = envelope_value as Dictionary
			collected[str(envelope["fixture_id"])] = envelope["result"]
		guard += 1
		OS.delay_msec(2)
	pool.join_all()
	_expect(collected.size() == jobs.size(), "every job reports even when others fail")
	_expect((collected["F0"] as Dictionary).get("fulltime") == true, "healthy match completes")
	_expect((collected["F1"] as Dictionary).is_empty(), "non-dictionary result is an abnormal empty result")
	_expect((collected["F2"] as Dictionary).get("fulltime") == false, "incomplete result is not complete")
	_expect((collected["F3"] as Dictionary).get("fulltime") == true, "healthy match after failures completes")


# {
#   責務: [_fake_play: 検査用の計算関数です。試合IDで正常・異常を切り替えます（計算スレッドで呼ばれます）]
#   処理: [1: F1は辞書でない値を返す; 2: F2は未完了を返す; 3: それ以外は完了の辞書を返す]
#   引数: [fixture: 試合辞書; home: ホーム; away: アウェイ; should_stop: 中止の確認]
#   戻り値: [Variant: 結果の辞書、または異常な値]
# }
func _fake_play(fixture: Dictionary, home: Dictionary, away: Dictionary, should_stop: Callable) -> Variant:
	var fixture_id: String = str(fixture["id"])
	if fixture_id == "F1":
		return 5
	if fixture_id == "F2":
		return {"fixture_id": fixture_id, "fulltime": false, "finish_reason": "step_limit", "failure": "検査の未完了"}
	return {"fixture_id": fixture_id, "home_score": 1, "away_score": 0, "fulltime": true, "finish_reason": "fulltime"}


# {
#   責務: [_check_cancel_and_join: 中止を要求した時に、計算スレッドが必ず待ち合わせられることを確かめます]
#   処理: [1: 全長の試合を並べて起動する; 2: 少し待って中止する; 3: 全員の待ち合わせが返ることを確かめる; 4: 観戦に合わせる組も、目標が止まったまま中止できることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_cancel_and_join() -> void:
	var jobs: Array[Dictionary] = _fixtures()
	var pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), LeagueSyncClock.new())
	pool.start_full(jobs, 2, 1.0, Callable(), FULL_STEP_LIMIT, 1.0)
	OS.delay_msec(100)
	pool.cancel()
	var started: int = Time.get_ticks_usec()
	pool.join_all()
	_expect(Time.get_ticks_usec() - started < 20000000, "cancelled full batch joins promptly")
	var watch_pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), LeagueSyncClock.new())
	watch_pool.start_synced(jobs, 3, 1.0, FULL_STEP_LIMIT, 1.0)
	OS.delay_msec(50)
	watch_pool.cancel()
	watch_pool.join_all()
	_expect(not watch_pool.is_running(), "cancelled synced batch has no running thread")


# {
#   責務: [_report_timing: 全長の試合を1本と複数スレッドで計算した時間を、実測として出します（--measureの時だけ）]
#   処理: [1: 全長の試合を逐次で計算して時間を測る; 2: 同じ入力を複数スレッドで計算して時間を測る; 3: 行として出す]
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
