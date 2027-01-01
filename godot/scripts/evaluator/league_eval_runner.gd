# {
#   責務: [LeagueEvalRunner: リーグを放置で進め、試合を計算用の子プロセスへ並列に割り振り、日ごとに記録してチェックポイントを残します。Python版 league_evaluation_runner.py に当たります]
#   フィールド: [config: 評価の設定; output_dir: 保存先の絶対パス; checkpoint: 再開元の内容（新規は空）; json_mode: JSON表示か; state: リーグ進行の状態; matches_completed・matchdays_completed・seasons_completed: 記録済みの件数; previous_elapsed_seconds: 前回までの経過秒; worker_count・worker_duty_cycle: 並列数と稼働割合; step_limit: 刻み上限（再試行は2倍）; play_override: 試験用の計算関数（空なら子プロセス）; interrupted: 中断の要求]
#   処理: [1: prepare で状態と並列数を作る（新規か再開）; 2: run で日ごとに試合を並列に計算し、全部が完走した日だけ記録する; 3: 記録・年度の締め・チェックポイントを残す; 4: 終わりに集計とCSVを書く]
#   補足: [失敗の試合は errors.jsonl に理由を残します。未完走のまま再試行しても残る日は記録せず、状態を error にして止めます（Python版と同じ）。記録の前に止まった日は、再開で同じ日をもう一度計算するため二重に数えません]
# }
class_name LeagueEvalRunner
extends RefCounted

const MATCHES_NAME: String = "matches.jsonl"
const SEASONS_NAME: String = "seasons.jsonl"
const EVENTS_NAME: String = "events.jsonl"
const ERRORS_NAME: String = "errors.jsonl"
const CHECKPOINT_NAME: String = "checkpoint.json"
const SUMMARY_NAME: String = "summary.json"
const CONFIG_NAME: String = "config.json"
const CRASHED_REASON: String = "計算用プロセスが異常終了しました"
const MISSING_REASON: String = "計算結果が返りませんでした"
const WAIT_STEP_MSEC: int = 5

var config: Dictionary = {}
var output_dir: String = ""
var checkpoint: Dictionary = {}
var json_mode: bool = false
var play_override: Callable = Callable()
var matches_path: String = ""
var seasons_path: String = ""
var events_path: String = ""
var errors_path: String = ""
var checkpoint_path: String = ""
var summary_path: String = ""
var state: LeagueSeasonState = null
var matches_completed: int = 0
var matchdays_completed: int = 0
var seasons_completed: int = 0
var previous_elapsed_seconds: float = 0.0
var worker_count: int = 1
var worker_duty_cycle: float = 1.0
var step_limit: int = LeagueMatchSimulator.DEFAULT_STEP_LIMIT
var multiplier: float = 1.0
var last_error: String = ""

var _started_msec: int = 0
var _interrupted: bool = false
var _attempts: Dictionary = {}


# {
#   責務: [_init: 保存先と設定を受け取り、保存先のファイル名を決めます（フォルダは作りません）]
#   処理: [1: 設定と保存先を写す; 2: 各ファイルの絶対パスを決める; 3: 再開元があれば前回までの件数と経過秒を写す]
#   引数: [settings: 評価の設定; folder: 保存先の絶対パス; resume: 再開元の内容（新規は空）; as_json: JSON表示か]
#   戻り値: [void（コンストラクタ）]
# }
func _init(settings: Dictionary, folder: String, resume: Dictionary, as_json: bool) -> void:
	config = settings.duplicate(true)
	output_dir = folder
	checkpoint = resume.duplicate(true)
	json_mode = as_json
	matches_path = folder.path_join(MATCHES_NAME)
	seasons_path = folder.path_join(SEASONS_NAME)
	events_path = folder.path_join(EVENTS_NAME)
	errors_path = folder.path_join(ERRORS_NAME)
	checkpoint_path = folder.path_join(CHECKPOINT_NAME)
	summary_path = folder.path_join(SUMMARY_NAME)
	previous_elapsed_seconds = float(JsonValue.number(checkpoint.get("elapsed_seconds", 0.0), 0.0))
	matches_completed = int(JsonValue.number(checkpoint.get("matches_completed", 0), 0.0))
	if matches_completed <= 0 and FileAccess.file_exists(matches_path):
		matches_completed = LeagueEvalStore.read_rows(matches_path).size()
	matchdays_completed = int(JsonValue.number(checkpoint.get("matchdays_completed", 0), 0.0))
	seasons_completed = int(JsonValue.number(checkpoint.get("seasons_completed", 0), 0.0))
	step_limit = int(JsonValue.number(config.get("step_limit", LeagueMatchSimulator.DEFAULT_STEP_LIMIT), 0.0))
	multiplier = LeagueSimulationMode.ai_rethink_multiplier(config.get("quality", LeagueEvalOptions.DEFAULT_QUALITY))


# {
#   責務: [prepare: 新規なら選んだリーグで状態を作り、再開なら保存された状態を読み直して、並列数を決めます]
#   処理: [1: 再開なら保存状態を読んで選択肢と照合する; 2: 新規ならテンプレートから状態を作り、2チーム以上のリーグを選ぶ; 3: 並列数と稼働割合を作る]
#   引数: [base_choices: チームの選択肢の配列; competition: テンプレートの内容（LeagueTemplateFiles.load_competitionの結果）]
#   戻り値: [Dictionary: ok（真偽）・rule（分類名）・message（理由）]
# }
func prepare(base_choices: Array, competition: Dictionary) -> Dictionary:
	if not checkpoint.is_empty():
		var saved: Variant = checkpoint.get("manager_state", null)
		if not saved is Dictionary:
			return _prepare_failure("invalid-data", "有効な評価チェックポイントではありません")
		var decoded: Dictionary = LeagueSaveCodec.decode(saved as Dictionary, competition, "評価")
		if not decoded.get("ok", false):
			return _prepare_failure("invalid-data", "評価チェックポイントのリーグ状態を読めません: " + str(decoded.get("error", "")))
		state = decoded["state"] as LeagueSeasonState
		LeagueTeamRefresh.refresh(state, base_choices)
	else:
		state = LeagueSeasonState.new()
		LeagueSaveCodec.apply_template(state, competition)
		LeagueTeamRefresh.new_season(state, base_choices)
		var selected: Dictionary = _select_competitions(state)
		if not selected["ok"]:
			return _prepare_failure("invalid-data", str(selected["message"]))
	_configure_workers()
	return {"ok": true, "rule": "", "message": ""}


# {
#   責務: [_select_competitions: 新規の評価で対象のリーグを決めます（2チーム以上のリーグだけ、指定か全部）]
#   処理: [1: 指定がallか空なら2チーム以上の全リーグを選ぶ; 2: 指定に未知の名前があれば誤りにする; 3: 選んだ中で2チーム以上のものだけを残す; 4: 何も残らなければ誤りにする]
#   引数: [target: 新規の状態]
#   戻り値: [Dictionary: ok（真偽）・message（理由）]
# }
func _select_competitions(target: LeagueSeasonState) -> Dictionary:
	var requested: Array = config.get("leagues", []) as Array
	var playable: Array = []
	for name: Variant in target.league_names():
		if target.teams_in_league(str(name)).size() >= 2:
			playable.append(str(name))
	var selected: Array = playable
	if not requested.is_empty() and requested != ["all"]:
		var unknown: Array = []
		for name: Variant in requested:
			if not target.league_names().has(str(name)):
				unknown.append(str(name))
		if not unknown.is_empty():
			return {"ok": false, "message": "リーグが見つかりません: " + ", ".join(PackedStringArray(unknown))}
		selected = []
		for name: Variant in requested:
			if playable.has(str(name)):
				selected.append(str(name))
	if selected.is_empty():
		return {"ok": false, "message": "2チーム以上所属する評価対象リーグがありません"}
	target.selected_leagues = {}
	for name: Variant in selected:
		target.selected_leagues[str(name)] = true
	target.selected_tournaments = {}
	return {"ok": true, "message": ""}


# {
#   責務: [_configure_workers: 並列数と稼働割合を、Python版と同じ規則（推奨数・上限・CPU割合）で決めます]
#   処理: [1: 利用できる論理コアと空きメモリから推奨数を出す; 2: processes（autoか数）と最大数で絞る; 3: CPU上限で並列数と稼働割合を決める]
#   引数: []
#   戻り値: [void: worker_count と worker_duty_cycle を更新します]
# }
func _configure_workers() -> void:
	var cpu_limit: int = LeagueWorkerBudget.normalize_cpu_limit(config.get("cpu_limit", 100))
	var safe_workers: int = LeagueWorkerBudget.recommended_worker_count(
		999, LeagueWorkerBudget.detect_logical_cores(), LeagueWorkerBudget.detect_available_memory(), 100, false)
	var requested: String = str(config.get("processes", "auto"))
	var cap: int = int(JsonValue.number(config.get("max_processes", 8), 8.0))
	var full_budget: int = mini(safe_workers, cap)
	if requested.to_lower() != "auto":
		full_budget = mini(full_budget, maxi(1, requested.to_int()))
	worker_count = LeagueWorkerBudget.limited_worker_count(full_budget, cpu_limit)
	worker_duty_cycle = LeagueWorkerBudget.worker_duty_cycle(full_budget, cpu_limit, worker_count)


# {
#   責務: [request_interrupt: 中断を要求します（次の日の前に止まり、その日の途中の結果は記録しません）]
#   処理: [1: 中断の印を立てる]
#   引数: []
#   戻り値: [void]
# }
func request_interrupt() -> void:
	_interrupted = true


# {
#   責務: [run: 停止条件まで日を進めて試合を記録し、最後に集計とCSVを書いて、集計の辞書を返します]
#   処理: [1: 保存先に設定と開始の行を書く; 2: 停止条件になるまで日ごとに試合を計算・記録する; 3: 年度末は年度の行を書いて次の年へ進める; 4: 終わりにチェックポイントを残し、集計とCSVを書く]
#   引数: []
#   戻り値: [Dictionary: 集計（status・件数・summary_path などを含む）]
#   副作用: [保存先フォルダに各ファイルを書きます（既存の行の後ろへ追記し、集計は置き換えます）]
# }
func run() -> Dictionary:
	_started_msec = Time.get_ticks_msec()
	LeagueEvalStore.write_json(output_dir.path_join(CONFIG_NAME), config)
	LeagueEvalStore.append_line(events_path, {"event": "started", "created_at": _now(), "year": state.year, "day": state.day, "worker_count": worker_count})
	var status: String = ""
	while status.is_empty():
		status = _stop_reason()
		if not status.is_empty():
			break
		if _interrupted:
			status = "interrupted"
			break
		var due: Array = LeagueSeasonProgress.fixtures_on_day(state, state.day, true, true)
		if due.is_empty():
			var next_day: Variant = LeagueSeasonProgress.next_matchday(state)
			if next_day == null:
				_complete_season()
				_checkpoint("running")
				continue
			state.day = JsonValue.integer(next_day)
			due = LeagueSeasonProgress.fixtures_on_day(state, state.day, true, true)
		LeagueEvalStore.append_line(events_path, {"event": "matchday_started", "created_at": _now(), "year": state.year, "day": state.day, "matches": due.size()})
		var batch: Dictionary = _run_batch(due)
		if batch["interrupted"]:
			status = "interrupted"
			break
		if not batch["ok"]:
			status = _fail(str(batch["message"]))
			break
		var recorded: Dictionary = _record_batch(due, batch["results"] as Array)
		if not recorded["ok"]:
			status = _fail(str(recorded["message"]))
			break
		_checkpoint("running")
	_checkpoint(status)
	return _write_summary(status)


# {
#   責務: [_fail: 失敗の理由を残し、状態の名前（error）を返します]
#   処理: [1: 理由を最後のエラーにする; 2: errors.jsonl に失敗の行を足す; 3: error を返す]
#   引数: [message: 理由]
#   戻り値: [String: "error"]
# }
func _fail(message: String) -> String:
	last_error = message
	LeagueEvalStore.append_line(errors_path, {"created_at": _now(), "error_type": "RuntimeError", "message": message})
	return "error"


# {
#   責務: [_stop_reason: 時間・年度数・試合日数の上限に達したかを見て、理由を返します（達していなければ空）]
#   処理: [1: 今回の実時間が上限を超えたか; 2: 年度数の上限; 3: 試合日数の上限]
#   引数: []
#   戻り値: [String: time_limit・season_limit・matchday_limit、または空]
# }
func _stop_reason() -> String:
	var max_hours: float = maxf(0.0, float(JsonValue.number(config.get("hours", 0.0), 0.0)))
	var max_seasons: int = maxi(0, int(JsonValue.number(config.get("seasons", 0), 0.0)))
	var max_matchdays: int = maxi(0, int(JsonValue.number(config.get("max_matchdays", 0), 0.0)))
	if max_hours > 0.0 and _run_seconds() >= max_hours * 3600.0:
		return "time_limit"
	if max_seasons > 0 and seasons_completed >= max_seasons:
		return "season_limit"
	if max_matchdays > 0 and matchdays_completed >= max_matchdays:
		return "matchday_limit"
	return ""


# {
#   責務: [_run_batch: 一日分の試合を並列に計算し、未完走の試合だけ刻み上限を2倍にして1回だけ再試行します]
#   処理: [1: 日の試合を計算へ渡して結果を待つ; 2: 失敗した試合は errors.jsonl に理由を残し、失敗の結果にする; 3: 未完走の試合を2倍の刻み上限で1回だけ計算し直す; 4: 日の順に結果を並べる]
#   引数: [fixtures: その日の試合の配列]
#   戻り値: [Dictionary: ok（真偽）・interrupted（中断か）・message・results（試合の結果の配列）]
#   副作用: [失敗の試合を errors.jsonl に書きます]
# }
func _run_batch(fixtures: Array) -> Dictionary:
	var first: Dictionary = _play_fixtures(fixtures, step_limit)
	if first["interrupted"]:
		return {"ok": false, "interrupted": true, "message": "", "results": []}
	if not first["ok"]:
		return {"ok": false, "interrupted": false, "message": first["message"], "results": []}
	var by_id: Dictionary = {}
	var retry: Array = []
	for fixture_value: Variant in fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		var fixture_id: String = str(fixture.get("id", ""))
		var raw: Dictionary = (first["results"] as Dictionary).get(fixture_id, _missing(fixture_id)) as Dictionary
		var result: Dictionary = _settle(fixture, raw)
		by_id[fixture_id] = result
		if _needs_retry(result):
			retry.append(fixture)
	if not retry.is_empty():
		var second: Dictionary = _play_fixtures(retry, step_limit * 2)
		if second["interrupted"]:
			return {"ok": false, "interrupted": true, "message": "", "results": []}
		if not second["ok"]:
			return {"ok": false, "interrupted": false, "message": second["message"], "results": []}
		for fixture_value: Variant in retry:
			var fixture: Dictionary = fixture_value as Dictionary
			var fixture_id: String = str(fixture.get("id", ""))
			var raw: Dictionary = (second["results"] as Dictionary).get(fixture_id, _missing(fixture_id)) as Dictionary
			by_id[fixture_id] = _settle(fixture, raw)
	var ordered: Array = []
	for fixture_value: Variant in fixtures:
		ordered.append(by_id[str((fixture_value as Dictionary).get("id", ""))])
	return {"ok": true, "interrupted": false, "message": "", "results": ordered}


# {
#   責務: [_play_fixtures: 試合の仕事を子プロセス（試験では代替の計算関数）の並列へ渡し、返った結果を試合IDごとに集めます]
#   処理: [1: チームの選択肢を引けるか確かめ、仕事の配列を作る; 2: 並列のプールを作って起動する; 3: 結果が全部そろうか、中断されるまで受け取る; 4: プールを片付けてから返す]
#   引数: [fixtures: 試合の配列; limit: 刻み上限]
#   戻り値: [Dictionary: ok・interrupted・message・results（試合IDから結果の辞書）]
#   副作用: [子プロセスを起動し、終わったら必ず片付けます]
# }
func _play_fixtures(fixtures: Array, limit: int) -> Dictionary:
	var jobs: Array = []
	for fixture_value: Variant in fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		var home_id: String = str(fixture.get("home_id", ""))
		var away_id: String = str(fixture.get("away_id", ""))
		if not state.choices_by_id.has(home_id) or not state.choices_by_id.has(away_id):
			return {"ok": false, "interrupted": false, "message": "試合のチームが見つかりません: %s" % str(fixture.get("id", "")), "results": {}}
		jobs.append({
			"fixture_id": str(fixture.get("id", "")), "label": "league", "fixture": fixture.duplicate(true),
			"home": (state.choices_by_id[home_id] as Dictionary).duplicate(true),
			"away": (state.choices_by_id[away_id] as Dictionary).duplicate(true),
		})
	var pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), LeagueSyncClock.new())
	pool.start_full(jobs, worker_count, worker_duty_cycle, play_override, limit, multiplier)
	var collected: Dictionary = {}
	while true:
		_collect(pool, collected)
		if collected.size() >= jobs.size() or _interrupted or not pool.is_running():
			break
		OS.delay_msec(WAIT_STEP_MSEC)
	if _interrupted:
		pool.cancel()
	_collect(pool, collected)
	pool.join_all()
	if _interrupted:
		return {"ok": false, "interrupted": true, "message": "", "results": {}}
	return {"ok": true, "interrupted": false, "message": "", "results": collected}


# {
#   責務: [_collect: プールの届いた結果を試合IDごとに集めます]
#   処理: [1: 届いた封筒を読む; 2: 封筒の試合IDで結果を入れる（無ければ結果の中の試合ID）]
#   引数: [pool: 並列のプール; collected: 集めた結果（書き込む辞書）]
#   戻り値: [void: collected を更新します]
# }
func _collect(pool: LeagueMatchPool, collected: Dictionary) -> void:
	for envelope_value: Variant in pool.drain():
		var envelope: Dictionary = envelope_value as Dictionary
		var result: Dictionary = envelope.get("result", {}) as Dictionary
		var fixture_id: String = str(envelope.get("fixture_id", result.get("fixture_id", "")))
		collected[fixture_id] = result


# {
#   責務: [_settle: 一試合の計算結果を、記録してよい形（完走・未完走・失敗）の結果にします]
#   処理: [1: 子が失敗を返した時は errors.jsonl に理由を残し、失敗の結果にする; 2: それ以外は試合の情報を足して返す]
#   引数: [fixture: 試合; raw: 計算の結果]
#   戻り値: [Dictionary: 記録用の結果]
#   副作用: [失敗の時は errors.jsonl に書きます]
# }
func _settle(fixture: Dictionary, raw_result: Dictionary) -> Dictionary:
	var raw: Dictionary = raw_result
	if not raw.has("fulltime"):
		# 完走の印が無い結果は、返らなかった試合として扱い、完走と誤認しないようにします。
		raw = _missing(str(fixture.get("id", "")))
	var reason: String = str(raw.get("finish_reason", ""))
	if raw.has("failure") and (reason == "crashed" or reason == "rejected" or reason == "missing"):
		var error_types: Dictionary = {"crashed": "ChildCrashed", "rejected": "MatchRejected", "missing": "NoResult"}
		var error_type: String = str(error_types[reason])
		LeagueEvalStore.append_line(errors_path, {
			"created_at": _now(), "fixture_id": str(fixture.get("id", "")), "error_type": error_type,
			"message": str(raw["failure"]), "traceback": "",
		})
		return _failed_result(fixture)
	return _enrich(fixture, raw)


# {
#   責務: [_needs_retry: 再試行の対象か（未完走で、評価の失敗ではない試合か）を返します]
#   処理: [1: 完走なら対象外; 2: 評価の失敗なら対象外; 3: それ以外は対象]
#   引数: [result: 記録用の結果]
#   戻り値: [bool: 再試行するならtrue]
# }
func _needs_retry(result: Dictionary) -> bool:
	return not _is_fulltime(result) and not (result.get("evaluation_failed", false) == true)


# {
#   責務: [_enrich: 試合の計算結果に、試合の年・日・リーグ・チームの情報と作成時刻を足します]
#   処理: [1: 計算結果を複製する; 2: 試合の項目を既定値つきで足す; 3: 作成時刻と品質を足す]
#   引数: [fixture: 試合; raw: 計算の結果]
#   戻り値: [Dictionary: 記録用の結果]
# }
func _enrich(fixture: Dictionary, raw: Dictionary) -> Dictionary:
	var result: Dictionary = raw.duplicate(true)
	result["fixture_id"] = str(fixture.get("id", ""))
	result["year"] = int(JsonValue.number(fixture.get("year", 0), 0.0))
	result["day"] = int(JsonValue.number(fixture.get("day", 0), 0.0))
	result["round"] = int(JsonValue.number(fixture.get("round", 0), 0.0))
	result["league"] = str(fixture.get("league", ""))
	result["tournament"] = str(fixture.get("tournament", ""))
	result["fixture_type"] = str(fixture.get("fixture_type", "REGULAR"))
	result["competition_label"] = str(fixture.get("competition_label", ""))
	result["home_id"] = str(fixture.get("home_id", ""))
	result["away_id"] = str(fixture.get("away_id", ""))
	result["home_name"] = str(fixture.get("home_name", ""))
	result["away_name"] = str(fixture.get("away_name", ""))
	result["wall_seconds"] = float(JsonValue.number(raw.get("wall_seconds", 0.0), 0.0))
	result["simulation_mode"] = str(config.get("quality", LeagueEvalOptions.DEFAULT_QUALITY))
	result["recorded_at"] = _now()
	return result


# {
#   責務: [_failed_result: 評価に失敗した試合の結果（得点0・評価の失敗の印）を作ります]
#   処理: [1: 試合の情報を入れる; 2: 得点と統計を0にし、evaluation_failed を真にする]
#   引数: [fixture: 試合]
#   戻り値: [Dictionary: 記録用の失敗の結果]
# }
func _failed_result(fixture: Dictionary) -> Dictionary:
	var raw: Dictionary = {
		"fixture_id": str(fixture.get("id", "")), "home_score": 0, "away_score": 0, "home_shots": 0, "away_shots": 0,
		"home_possession": 0.0, "away_possession": 0.0, "goal_scorers": [], "engine_steps": 0, "wall_seconds": 0.0,
		"fulltime": false, "evaluation_failed": true,
	}
	var result: Dictionary = _enrich(fixture, raw)
	result["evaluation_failed"] = true
	return result


# {
#   責務: [_missing: 子から結果が返らなかった試合の仮の結果（失敗の理由つき）を作ります]
#   処理: [1: 未完走で理由つきの辞書を作る]
#   引数: [fixture_id: 試合ID]
#   戻り値: [Dictionary: 仮の結果]
# }
func _missing(fixture_id: String) -> Dictionary:
	return {"fixture_id": fixture_id, "fulltime": false, "finish_reason": "missing", "failure": MISSING_REASON}


# {
#   責務: [_is_fulltime: 完走（fulltime が真のbool）かを返します]
#   処理: [1: 真偽型で真のときだけ真]
#   引数: [result: 結果]
#   戻り値: [bool]
# }
func _is_fulltime(result: Dictionary) -> bool:
	var value: Variant = result.get("fulltime", true)
	return typeof(value) == TYPE_BOOL and value == true


# {
#   責務: [_record_batch: 一日分の結果を、全部が完走している時だけ記録して順位表へ反映します]
#   処理: [1: 未完走があれば、理由を errors.jsonl に残して失敗を返す（何も記録しない）; 2: 試合の行を matches.jsonl へ書く; 3: 順位表へ反映し、日の行を events.jsonl へ書く; 4: 件数を増やす]
#   引数: [fixtures: その日の試合; results: 結果の配列]
#   戻り値: [Dictionary: ok（真偽）と message]
#   副作用: [ファイルへ追記し、状態を更新します]
# }
func _record_batch(fixtures: Array, results: Array) -> Dictionary:
	var incomplete: Array = []
	for result_value: Variant in results:
		if not _is_fulltime(result_value as Dictionary):
			incomplete.append(result_value)
	if not incomplete.is_empty():
		for result_value: Variant in incomplete:
			var result: Dictionary = result_value as Dictionary
			LeagueEvalStore.append_line(errors_path, {
				"created_at": _now(), "event": "match_incomplete_after_retry", "fixture_id": str(result.get("fixture_id", "")),
				"finish_reason": str(result.get("finish_reason", "unknown")),
				"engine_steps": int(JsonValue.number(result.get("engine_steps", 0), 0.0)),
				"game_time": float(JsonValue.number(result.get("game_time", 0.0), 0.0)),
				"restart_type": "", "restart_elapsed": 0.0,
			})
		return {"ok": false, "message": "再試行後も未完走の試合が%d件あります。順位表には反映しません" % incomplete.size()}
	for result_value: Variant in results:
		LeagueEvalStore.append_line(matches_path, result_value as Dictionary)
	LeagueSeasonProgress.apply_headless_results(state, results)
	var total: int = matches_completed + results.size()
	LeagueEvalStore.append_line(events_path, {
		"event": "matchday_completed", "created_at": _now(), "year": state.year, "day": state.day,
		"matches": fixtures.size(), "total_matches": total,
	})
	matches_completed = total
	matchdays_completed += 1
	_say("year%d %d日目: %d試合完了 (累計%d試合)" % [state.year, state.day, fixtures.size(), total])
	return {"ok": true, "message": ""}


# {
#   責務: [_complete_season: 年度末の順位表と入替戦の結果を年度の行に書き、次の年へ進めます]
#   処理: [1: 選択中のリーグを名前順に並べて順位表を集める; 2: 入替戦の結果を足して seasons.jsonl へ書く; 3: 次の年の日程を作る; 4: 年度の件数を増やす]
#   引数: []
#   戻り値: [void]
#   副作用: [seasons.jsonl へ追記し、状態を次の年へ進めます]
# }
func _complete_season() -> void:
	var year: int = state.year
	var names: Array = state.selected_leagues.keys()
	names.sort()
	var leagues: Dictionary = {}
	for name: Variant in names:
		leagues[str(name)] = state.standings(str(name))
	LeagueEvalStore.append_line(seasons_path, {
		"year": year, "completed_at": _now(), "leagues": leagues,
		"promotion_events": state.promotion_events.duplicate(true),
	})
	LeagueSeasonProgress.start_next_year(state)
	seasons_completed += 1
	_say("year%d 完了" % year)


# {
#   責務: [_checkpoint: 現在の進行（リーグ状態・件数・経過秒・設定）をチェックポイントへ原子的に書きます]
#   処理: [1: 選択肢の保存用スナップショットを更新する; 2: リーグ状態をセーブ形式にまとめる; 3: 経過秒と件数を足して置き換える]
#   引数: [status: 状態の名前（running・completed・error・interrupted・上限の名前）]
#   戻り値: [void]
#   副作用: [checkpoint.json を置き換えます]
# }
func _checkpoint(status: String) -> void:
	LeagueTeamRefresh.update_snapshots(state)
	var payload: Dictionary = {
		"format_version": 1,
		"status": status,
		"updated_at": _now(),
		"config": config,
		"matchdays_completed": matchdays_completed,
		"seasons_completed": seasons_completed,
		"matches_completed": matches_completed,
		"elapsed_seconds": previous_elapsed_seconds + _run_seconds(),
		"manager_state": LeagueSaveCodec.encode(state, _now()),
	}
	LeagueEvalStore.write_json(checkpoint_path, payload)


# {
#   責務: [_write_summary: 記録された行から集計・チーム表・CSVを作って保存先へ置き換えます]
#   処理: [1: 試合と年度の行を読む; 2: 集計を作り、保存先・並列数・環境の項目を足す; 3: summary.json と三つのCSVを置き換える]
#   引数: [status: 終了の状態]
#   戻り値: [Dictionary: 保存した集計]
#   副作用: [summary.json と team_summary.csv・commands.csv・performance.csv を置き換えます]
# }
func _write_summary(status: String) -> Dictionary:
	var match_rows: Array = LeagueEvalStore.read_rows(matches_path)
	var season_rows: Array = LeagueEvalStore.read_rows(seasons_path)
	var summary: Dictionary = LeagueEvalReport.build_summary(match_rows, season_rows, status, previous_elapsed_seconds + _run_seconds())
	summary.merge({
		"created_at": _now(), "output_directory": output_dir, "worker_count": worker_count,
		"worker_duty_cycle": worker_duty_cycle, "cpu_count": OS.get_processor_count(),
		"platform": OS.get_name(), "config": config,
	})
	LeagueEvalStore.write_json(summary_path, summary)
	LeagueEvalStore.write_atomic(output_dir.path_join("team_summary.csv"), LeagueEvalReport.csv_text(LeagueEvalReport.team_rows(match_rows), LeagueEvalReport.TEAM_CSV_KEYS))
	LeagueEvalStore.write_atomic(output_dir.path_join("commands.csv"), LeagueEvalReport.csv_text(LeagueEvalReport.command_rows(match_rows)))
	LeagueEvalStore.write_atomic(output_dir.path_join("performance.csv"), LeagueEvalReport.csv_text(LeagueEvalReport.performance_rows(match_rows), LeagueEvalReport.PERFORMANCE_CSV_KEYS))
	return summary


# {
#   責務: [_prepare_failure: 準備の失敗を、分類名と理由の辞書にします]
#   処理: [1: 分類名と理由を入れる]
#   引数: [rule: 分類名; message: 理由]
#   戻り値: [Dictionary: ok（偽）・rule・message]
# }
func _prepare_failure(rule: String, message: String) -> Dictionary:
	return {"ok": false, "rule": rule, "message": message}


# {
#   責務: [_run_seconds: この実行で経過した秒を返します]
#   処理: [1: 開始からの経過ミリ秒を秒にする]
#   引数: []
#   戻り値: [float: 秒]
# }
func _run_seconds() -> float:
	return float(Time.get_ticks_msec() - _started_msec) / 1000.0


# {
#   責務: [_now: 現在時刻を秒までのISO風の文字列にします]
#   処理: [1: 現在時刻の辞書を取る; 2: 年月日Tの時刻の形にする]
#   引数: []
#   戻り値: [String: 時刻]
# }
func _now() -> String:
	var now: Dictionary = Time.get_datetime_dict_from_system()
	return "%04d-%02d-%02dT%02d:%02d:%02d" % [now["year"], now["month"], now["day"], now["hour"], now["minute"], now["second"]]


# {
#   責務: [_say: 進行の一行を、JSON指定時は標準エラー、それ以外は標準出力へ書きます]
#   処理: [1: JSON指定なら標準エラー、無ければ標準出力へ一行書く]
#   引数: [text: 書く文字]
#   戻り値: [void]
# }
func _say(text: String) -> void:
	if json_mode:
		printerr(text)
	else:
		print(text)
