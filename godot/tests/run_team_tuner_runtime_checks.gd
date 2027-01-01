# {
#   責務: [run_team_tuner_runtime_checks: 実試合の評価・裏の実行・中止の確かめを、実エンジンの試合で行います]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _team: 候補のチームデータ; _opponent: 相手の選択データ]
#   補足: [--team と --opponent（チームのJSONファイル）を引数で受けます。試合は刻みを絞って短くします]
# }
extends SceneTree

const SHORT_GAME_SECONDS: float = 120.0
const SHORT_STEP_LIMIT: int = 4000
const SEEDS: Array[int] = [12345, 987654321]

var _assertions: int = 0
var _failures: int = 0
var _team: Dictionary = {}
var _opponent: Dictionary = {}


# {
#   責務: [_initialize: 引数のチームを読み、各検査を順に行います]
#   処理: [1: --teamと--opponentを読んで検証する; 2: 同じ種の同時実行数1と3の一致を確かめる; 3: 中止でスレッドが残らないことを確かめる; 4: 完了マーカーを出す]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	var args: Dictionary = _arguments()
	if not _load_teams(str(args.get("team", "")), str(args.get("opponent", ""))):
		_expect(false, "チームの読込み")
		_finish()
		return
	TeamTunerWorkerPool.prewarm()
	if OS.get_cmdline_user_args().has("--full-match"):
		_measure_full_match()
		_finish()
		return
	_test_same_seed_across_concurrency()
	_test_cancel_leaves_no_threads()
	_test_stop_before_match()
	_finish()


# {
#   責務: [_measure_full_match: 5400秒の1試合の評価時間を1回測って表示します（--full-match を付けた時だけ動きます）]
#   処理: [1: 刻み上限18000・評価区間5400秒の仕事を1件評価する; 2: 所要時間・完走・刻み数・得点を表示する]
#   引数: []
#   戻り値: [void]
# }
func _measure_full_match() -> void:
	var started: int = Time.get_ticks_msec()
	var result: Dictionary = TeamTunerMatchRunner.evaluate_job(_job(true, 12345, 18000, 5400.0))
	var elapsed_ms: int = Time.get_ticks_msec() - started
	print("KADOCALCIO_TEAM_TUNER_RUNTIME: 5400秒の1試合 %dms（完走=%d 刻み=%s 試合時間=%s 得点=%s）" % [elapsed_ms, TeamEditorNumber.as_int(result.get("completed_matches", -1)), str(result.get("steps", "")), str(result.get("game_time", "")), str(result.get("score", ""))])
	_expect(TeamEditorNumber.as_int(result.get("completed_matches", 0)) == 1, "full match must complete")


# {
#   責務: [_arguments: --名前 値 の組を辞書にします]
#   処理: [1: ユーザー引数を先頭から二つずつ読む]
#   引数: []
#   戻り値: [Dictionary: 名前から値]
# }
func _arguments() -> Dictionary:
	var parsed: Dictionary = {}
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var index: int = 0
	while index + 1 < args.size():
		parsed[args[index].trim_prefix("--")] = args[index + 1]
		index += 2
	return parsed


# {
#   責務: [_load_teams: 候補と相手のチームを読み、相手の選択データを作ります]
#   処理: [1: 両方のJSONを厳密に読む; 2: 候補はそのまま、相手は選択データへ変換する]
#   引数: [team_path: 候補のJSON; opponent_path: 相手のJSON]
#   戻り値: [bool: 両方読めたらtrue]
# }
func _load_teams(team_path: String, opponent_path: String) -> bool:
	var team_result: Dictionary = StrictJsonReader.read_file(team_path)
	var opponent_result: Dictionary = StrictJsonReader.read_file(opponent_path)
	if not team_result.get("data") is Dictionary or not opponent_result.get("data") is Dictionary:
		return false
	_team = team_result["data"] as Dictionary
	_opponent = TeamTunerMatchRunner.choice_from_payload(opponent_result["data"] as Dictionary, opponent_path)
	return true


# {
#   責務: [_job: 短い試合の仕事1件を作ります]
#   処理: [1: 候補・相手・会場・種を入れる; 2: 評価区間と刻み上限を短く絞る]
#   引数: [is_home: 会場; seed: 種; step_limit: 刻み上限; game_seconds: 評価区間の秒]
#   戻り値: [Dictionary: 評価の仕事]
# }
func _job(is_home: bool, seed: int, step_limit: int, game_seconds: float) -> Dictionary:
	return {"candidate": _team.duplicate(true), "opponent": _opponent.duplicate(true), "opponent_key": "opponent",
		"is_home": is_home, "fixture_seed": seed, "target_game_time": game_seconds, "match_seconds": game_seconds,
		"step_limit": step_limit}


# {
#   責務: [_run_pool: 仕事を同時実行数でプールへ渡し、pollで全部の結果を受け取ります]
#   処理: [1: プールを作って仕事を渡す; 2: pollを待ち、待ちの間は短く眠る; 3: 結果を仕事の順に返す; 4: プールを破棄する]
#   引数: [jobs: 仕事の配列; concurrency: 同時実行数]
#   戻り値: [Array: 仕事の順の結果]
# }
func _run_pool(jobs: Array, concurrency: int) -> Array:
	var pool: TeamTunerWorkerPool = TeamTunerWorkerPool.new(concurrency)
	pool.begin(jobs)
	while not pool.poll():
		OS.delay_msec(1)
	var results: Array = pool.results()
	pool.dispose()
	return results


# {
#   責務: [_test_same_seed_across_concurrency: 同じ種・同じ候補の評価が、同時実行数1と3で完全に一致することを確かめます]
#   処理: [1: 会場と種を組み合わせた仕事を作る; 2: 同時実行数1と3で評価する; 3: 結果が完全に一致し、失敗がないことを確かめる; 4: 1試合の時間を表示する]
#   引数: []
#   戻り値: [void]
# }
func _test_same_seed_across_concurrency() -> void:
	var jobs: Array = []
	for seed: int in SEEDS:
		for venue: bool in [true, false]:
			jobs.append(_job(venue, seed, SHORT_STEP_LIMIT, SHORT_GAME_SECONDS))
	var started: int = Time.get_ticks_msec()
	var serial: Array = _run_pool(jobs, 1)
	var serial_ms: int = Time.get_ticks_msec() - started
	started = Time.get_ticks_msec()
	var parallel: Array = _run_pool(jobs, 3)
	var parallel_ms: int = Time.get_ticks_msec() - started
	_expect(serial == parallel, "同時実行数1と3の結果が完全に一致する")
	for result_value: Variant in serial:
		_expect(result_value is Dictionary and not (result_value as Dictionary).has("error"), "短い試合が拒否されずに計算される: %s" % str(result_value))
	print("KADOCALCIO_TEAM_TUNER_RUNTIME: 同時実行1=%dms 同時実行3=%dms（%d件）" % [serial_ms, parallel_ms, jobs.size()])


# {
#   責務: [_test_cancel_leaves_no_threads: 中止の後、動いているスレッドが残らず、未完了の結果が捨てられることを確かめます]
#   処理: [1: 長い試合を3件起動する; 2: 少し待ってから中止する; 3: 動いているスレッドが0になったことを確かめる; 4: 中止の後に成功の結果が残らないことを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_cancel_leaves_no_threads() -> void:
	var jobs: Array = [_job(true, 1, 18000, 5400.0), _job(false, 2, 18000, 5400.0), _job(true, 3, 18000, 5400.0)]
	var pool: TeamTunerWorkerPool = TeamTunerWorkerPool.new(3)
	pool.begin(jobs)
	OS.delay_msec(50)
	pool.cancel()
	_expect(pool.running_count() == 0, "中止の後に動いているスレッドが残らない")
	for result_value: Variant in pool.results():
		_expect(not (result_value is Dictionary and not (result_value as Dictionary).has("error")), "中止された試合は成功の結果にならない")
	pool.dispose()


# {
#   責務: [_test_stop_before_match: 中止の確認が真なら試合を計算せず中止の理由を返すことを確かめます]
#   処理: [1: 常に中止と答える確認を渡す; 2: 中止の理由が返ることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_stop_before_match() -> void:
	var result: Dictionary = TeamTunerMatchRunner.evaluate_job(_job(true, 5, SHORT_STEP_LIMIT, SHORT_GAME_SECONDS), Callable(self, "_always_stop"))
	_expect(str(result.get("error", "")) == "中止", "中止の確認が真なら中止として返す")


# {
#   責務: [_always_stop: 常に中止を答えます（中止の確認の検査用）]
#   処理: [1: 真を返す]
#   引数: []
#   戻り値: [bool: 常にtrue]
# }
func _always_stop() -> bool:
	return true


# {
#   責務: [_expect: 検査条件を記録し、満たさなければ失敗として数えます]
#   処理: [1: 検査数を増やす; 2: 満たさなければ失敗を増やして理由を出す]
#   引数: [condition: 検査条件; detail: 検査の名前]
#   戻り値: [void]
# }
func _expect(condition: bool, detail: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("KADOCALCIO_TEAM_TUNER_RUNTIME_FAILURE: %s" % detail)


# {
#   責務: [_finish: 完了マーカーを出力し、失敗の有無を終了コードに反映します]
#   処理: [1: 検査数と失敗数を出す; 2: 失敗が0なら終了コード0で終える]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _finish() -> void:
	print("KADOCALCIO_TEAM_TUNER_RUNTIME: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
