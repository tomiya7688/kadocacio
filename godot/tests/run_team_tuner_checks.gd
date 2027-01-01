# {
#   責務: [run_team_tuner_checks: チューナーの純粋計算・採点・調整サービス・探索の流れを、Python参照fixtureと実エンジンで照合します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _oracle: 読込済みのPython参照fixture]
# }
extends SceneTree

const NUMBER_TOLERANCE: float = 1e-9

var _assertions: int = 0
var _failures: int = 0
var _oracle: Dictionary = {}
var _clock_now: float = 0.0


# {
#   責務: [_initialize: fixtureを読み、各領域の照合を順に実行します]
#   処理: [1: --oracleの指定を読む; 2: 件数を確かめる; 3: 各領域を照合する; 4: 完了マーカーを出す]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	if not _load_oracle():
		_expect(false, "tuner oracle must load")
		_finish()
		return
	_test_counts()
	_test_auto_adjust()
	_test_summary_and_enforce()
	_test_mutate()
	_test_priority_and_score()
	_test_adjust_service()
	_test_session()
	_finish()


# {
#   責務: [_load_oracle: コマンド引数で指定されたfixtureを厳密なJSONとして読み込みます]
#   処理: [1: 引数が--oracleと1件か確かめる; 2: StrictJsonReaderで読み、辞書か確かめる]
#   引数: []
#   戻り値: [bool: 読込に成功すればtrue]
# }
func _load_oracle() -> bool:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != "--oracle":
		push_error("--oracleにPython参照fixtureを指定してください")
		return false
	var result: Dictionary = StrictJsonReader.read_file(args[1])
	if result["error"] != "" or not result["data"] is Dictionary:
		push_error("fixtureを読めません: " + str(result["error"]))
		return false
	_oracle = result["data"] as Dictionary
	return true


# {
#   責務: [_test_counts: 各領域の件数が空でなく、配列長と一致することを確かめます]
#   処理: [1: 件数欄と各配列の長さを比べる]
#   引数: []
#   戻り値: [void: 失敗は記録します]
# }
func _test_counts() -> void:
	var counts: Dictionary = _oracle["counts"] as Dictionary
	for key: String in ["auto_adjust", "mutate", "priority", "score", "adjust", "session", "enforce"]:
		var items: Array = _oracle[key] as Array
		_expect(not items.is_empty() and TeamEditorNumber.as_int(counts[key]) == items.size(), "count must match " + key)
	_expect((_oracle["enforce"] as Array).size() >= 20, "enforce cases must be at least 20")
	_expect((_oracle["session"] as Array).size() >= 12, "session cases must be at least 12")


# {
#   責務: [_test_auto_adjust: 分野の自動調整を、乱数の後続値と変更数まで照合します]
#   処理: [1: 各ケースの選手と目標を作る; 2: 自動調整を呼ぶ; 3: 変更数・選手一覧・後続の乱数を比べる]
#   引数: []
#   戻り値: [void: 失敗は記録します]
# }
func _test_auto_adjust() -> void:
	var categories: Array = _categories()
	for row_value: Variant in _oracle["auto_adjust"] as Array:
		var row: Dictionary = row_value as Dictionary
		var payload: Dictionary = {"選手一覧": (row["input"] as Dictionary)["選手一覧"]}
		var indices: Variant = row["indices"]
		var targets: Dictionary = _targets(row["targets"] as Dictionary)
		var rng: PythonRandomStream = PythonRandomStream.new(str(TeamEditorNumber.as_int(row["seed"])))
		var changes: int = TeamTunerAdjust.auto_adjust_payload(payload, targets, categories, indices, TeamEditorNumber.truthy(row["include_hidden"]), rng, TeamTunerField.number(row["mutation"]))
		_expect(changes == TeamEditorNumber.as_int(row["changes"]), "auto adjust change count must match: " + str(row["name"]))
		_expect(payload["選手一覧"] == row["players"], "auto adjust players must match: " + str(row["name"]))
		_expect_probe(rng, row["probe"] as Dictionary, "auto adjust probe: " + str(row["name"]))


# {
#   責務: [_test_summary_and_enforce: 分野の平均・順位と、許容差の強制を照合します]
#   処理: [1: 平均と順位を比べる; 2: 平均を基準に戻す処理の結果を比べる]
#   引数: []
#   戻り値: [void: 失敗は記録します]
# }
func _test_summary_and_enforce() -> void:
	var categories: Array = _categories()
	var summary_row: Dictionary = _oracle["summary"] as Dictionary
	var payload: Dictionary = {"選手一覧": summary_row["players"]}
	var summary: Dictionary = TeamTunerAdjust.payload_category_summary(payload, categories)
	for key: Variant in (summary_row["summary"] as Dictionary).keys():
		var expected: Array = (summary_row["summary"] as Dictionary)[key] as Array
		var actual: Array = summary[key] as Array
		_expect(absf(TeamTunerField.number(actual[0]) - TeamTunerField.number(expected[0])) < NUMBER_TOLERANCE and str(actual[1]) == str(expected[1]), "summary must match " + str(key))
	for enforce_value: Variant in _oracle["enforce"] as Array:
		var enforce_row: Dictionary = enforce_value as Dictionary
		var enforced: Dictionary = {"選手一覧": enforce_row["shifted"]}
		TeamTunerDistribution.enforce_category_mean_limits(enforced, enforce_row["baseline"] as Dictionary, categories, TeamEditorNumber.truthy(enforce_row["include_hidden"]), TeamTunerField.number(enforce_row["tolerance"]))
		_expect(enforced["選手一覧"] == enforce_row["enforced"], "enforce must match the oracle: " + str(enforce_row["name"]))


# {
#   責務: [_test_mutate: 能力配分の変異を、変更数と後続の乱数まで照合します]
#   処理: [1: 各ケースの選手を作る; 2: 変異を呼ぶ; 3: 変更数・選手・後続の乱数を比べる]
#   引数: []
#   戻り値: [void: 失敗は記録します]
# }
func _test_mutate() -> void:
	var categories: Array = _categories()
	for row_value: Variant in _oracle["mutate"] as Array:
		var row: Dictionary = row_value as Dictionary
		var payload: Dictionary = {"選手一覧": (row["input"] as Dictionary)["選手一覧"]}
		var rng: PythonRandomStream = PythonRandomStream.new(str(TeamEditorNumber.as_int(row["seed"])))
		var changes: int = TeamTunerDistribution.mutate_payload_distribution(payload, categories, TeamEditorNumber.truthy(row["include_hidden"]), rng, TeamTunerField.number(row["strength"]))
		_expect(changes == TeamEditorNumber.as_int(row["changes"]), "mutate change count must match: " + str(row["name"]))
		# Python は整数に見える値を "0.0" のように浮動小数の文字列で書くことがあるため、数値として照合します。
		_expect(_same_numeric_players(payload["選手一覧"] as Array, row["players"] as Array), "mutate players must match: " + str(row["name"]))
		_expect_probe(rng, row["probe"] as Dictionary, "mutate probe: " + str(row["name"]))


# {
#   責務: [_test_priority_and_score: 相手の重み・分類と試合の採点を照合します]
#   処理: [1: 指標ごとに重み・分類・信号を比べる; 2: 採点の入力ごとに採点と指標を比べる]
#   引数: []
#   戻り値: [void: 失敗は記録します]
# }
func _test_priority_and_score() -> void:
	for row_value: Variant in _oracle["priority"] as Array:
		var row: Dictionary = row_value as Dictionary
		var result: Array = TeamTunerScoring.opponent_priority(row["metrics"] as Dictionary)
		_expect(absf(TeamTunerField.number(result[0]) - TeamTunerField.number(row["weight"])) < NUMBER_TOLERANCE and str(result[1]) == str(row["label"]) and absf(TeamTunerField.number(result[2]) - TeamTunerField.number(row["signal"])) < NUMBER_TOLERANCE, "priority must match oracle")
	for row_value: Variant in _oracle["score"] as Array:
		var row: Dictionary = row_value as Dictionary
		var result: Dictionary = TeamTunerScoring.sample_score(row["sample"] as Dictionary, 5400.0)
		_expect(absf(TeamTunerField.number(result["score"]) - TeamTunerField.number(row["score"])) < NUMBER_TOLERANCE, "score must match: " + str(row["name"]))
		_expect(_close_dict(result["metrics"] as Dictionary, row["metrics"] as Dictionary), "score metrics must match: " + str(row["name"]))


# {
#   責務: [_test_adjust_service: 調整サービスの結果（変更数・基準値・要約・選手・設定）を照合します]
#   処理: [1: 依頼を作って調整を呼ぶ; 2: 結果の数値・辞書を比べる; 3: 後続の乱数を比べる]
#   引数: []
#   戻り値: [void: 失敗は記録します]
# }
func _test_adjust_service() -> void:
	var options: Dictionary = TeamEditorContract.values()["tuner"] as Dictionary
	for row_value: Variant in _oracle["adjust"] as Array:
		var row: Dictionary = row_value as Dictionary
		var payload: Dictionary = {"選手一覧": (row["input"] as Array).duplicate(true)}
		var request: TeamAdjustRequest = _request(row["request"] as Dictionary)
		var rng: PythonRandomStream = PythonRandomStream.new(str(TeamEditorNumber.as_int(row["seed"])))
		var result: Dictionary = TeamAdjustService.adjust_team_payload(payload, request, options, rng)
		_expect(str(result["error"]) == "", "adjust must succeed: " + str(row["name"]))
		if str(result["error"]) != "":
			continue
		var outcome: TeamAdjustOutcome = result["outcome"] as TeamAdjustOutcome
		_expect(outcome.changes == TeamEditorNumber.as_int(row["changes"]), "adjust change count must match: " + str(row["name"]))
		_expect(outcome.changed_players == TeamEditorNumber.as_int(row["changed_players"]), "adjust changed players must match: " + str(row["name"]))
		_expect(payload["選手一覧"] == row["players"], "adjust players must match: " + str(row["name"]))
		_expect(payload["チームチューナー"] == row["settings"], "adjust settings must match: " + str(row["name"]))
		_expect_probe(rng, row["probe"] as Dictionary, "adjust probe: " + str(row["name"]))


# {
#   責務: [_test_session: 探索の流れを、候補・仕事・状態の推移まで照合します]
#   処理: [1: ケースごとに相手と設定で探索を作る; 2: 候補ごとに仕事の内容と候補を比べ、決まった結果を渡す; 3: 各歩の状態を比べる]
#   引数: []
#   戻り値: [void: 失敗は記録します]
# }
func _test_session() -> void:
	var categories: Array = _categories()
	for row_value: Variant in _oracle["session"] as Array:
		var row: Dictionary = row_value as Dictionary
		var name: String = str(row["name"])
		var payload: Dictionary = row["payload"] as Dictionary
		var targets: Dictionary = TeamTunerAdjust.category_mean_values(payload, categories)
		if row.has("raises"):
			var empty: TeamTunerSession = TeamTunerSession.new(payload, [], targets, categories, {}, PythonRandomStream.new("1"))
			_expect(empty.finished and empty.finish_reason == str(row["raises"]), "empty opponents must finish with the message: " + name)
			continue
		var options: Dictionary = {"time_limit": row["time_limit"], "include_hidden": true, "stagnant_limit": TeamEditorNumber.as_int(row["stagnant"]),
			"evaluation_mode": str(row["mode"]), "speed_evaluation_minutes": TeamTunerField.number(row["speed_minutes"]),
			"adaptive_opponent_limit": TeamEditorNumber.as_int(row["limit"]), "speed_max_trials": TeamEditorNumber.as_int(row["speed_max"]),
			"match_seconds": 5400.0, "worker_count": 2,
			"worker_match_time_limit": 8.0}  # Python参照の値（既定は実測に合わせて変えたため、照合では明示する）
		_clock_now = 0.0
		var rng: PythonRandomStream = PythonRandomStream.new(str(TeamEditorNumber.as_int(row["seed"])))
		var session: TeamTunerSession = TeamTunerSession.new(payload, row["opponents"] as Array, targets, categories, options, rng, Callable(self, "_clock"))
		var trials: Array = row["trials"] as Array
		var trace: Array = row["trace"] as Array
		var expire: Variant = row["expire_after"]
		var cancel_after: Variant = row["cancel_after"]
		_expect_snapshot(session, trace[0] as Dictionary, name + " initial")
		for index: int in trials.size():
			var trial: Dictionary = trials[index] as Dictionary
			var jobs: Array = session.begin_candidate()
			_expect(jobs.size() == (trial["jobs"] as Array).size(), "job count must match: %s trial %d" % [name, index])
			if jobs.is_empty():
				break
			for job_index: int in jobs.size():
				var job: Dictionary = jobs[job_index] as Dictionary
				var expected: Dictionary = (trial["jobs"] as Array)[job_index] as Dictionary
				_expect(str(job["opponent_key"]) == str(expected["opponent_key"]) and job["is_home"] == expected["is_home"] and TeamEditorNumber.as_int(job["fixture_seed"]) == TeamEditorNumber.as_int(expected["seed"]) and absf(TeamTunerField.number(job["target_game_time"]) - TeamTunerField.number(expected["target_game_time"])) < NUMBER_TOLERANCE, "job must match: %s trial %d job %d" % [name, index, job_index])
			_expect((jobs[0] as Dictionary)["candidate"] == trial["candidate"], "candidate must match: %s trial %d" % [name, index])
			_apply_clock(session, expire, 1)
			session.accept_results(trial["results"] as Array)
			_expect_snapshot(session, trace[index + 1] as Dictionary, "%s trial %d" % [name, index])
			if cancel_after != null and session.trials >= TeamEditorNumber.as_int(cancel_after):
				session.cancel()
				break
		if not session.finished and cancel_after == null:
			_apply_clock(session, expire, 0)
			session.begin_candidate()
		_expect_snapshot(session, trace[trace.size() - 1] as Dictionary, name + " final")
		_expect(session.finished and session.finish_reason == str((row["final"] as Dictionary)["finish_reason"]), "finish reason must match: " + name)


# {
#   責務: [_clock: 探索の時計を返します（試験では期限の切れを固定の値で表します）]
#   処理: [1: 現在の固定の時刻を返す]
#   引数: []
#   戻り値: [float: 秒]
# }
func _clock() -> float:
	return _clock_now


# {
#   責務: [_apply_clock: 期限の指定に合わせて時計を進めます（取り込み後の試行数が期限以上なら期限切れの値にする）]
#   処理: [1: 期限が無ければ何もしない; 2: 取り込み後の試行数（現在の数と処理中の数の和）が期限以上なら期限切れの値、未満なら0にする]
#   引数: [session: 探索の状態; expire: 期限（試行数）。nullなら期限なし; pending_trial: 取り込みで増える試行数（0か1）]
#   戻り値: [void]
#   補足: [Python正本は試行の取り込みと同じ段で時間上限を判定するため、取り込みの前に時計を合わせます]
# }
func _apply_clock(session: TeamTunerSession, expire: Variant, pending_trial: int) -> void:
	if expire == null:
		return
	_clock_now = 1e6 if session.trials + pending_trial >= TeamEditorNumber.as_int(expire) else 0.0


# {
#   責務: [_same_numeric_players: 選手一覧を、数値として読める欄は数値で比べます]
#   処理: [1: 人数を比べる; 2: 各欄の文字列を、両方が数値なら数値、そうでなければ文字列として比べる]
#   引数: [actual: 調整後の選手一覧; expected: 参照の選手一覧]
#   戻り値: [bool: 一致すればtrue]
# }
func _same_numeric_players(actual: Array, expected: Array) -> bool:
	if actual.size() != expected.size():
		return false
	for index: int in actual.size():
		var left: Dictionary = actual[index] as Dictionary
		var right: Dictionary = expected[index] as Dictionary
		if left.keys().size() != right.keys().size():
			return false
		for key: Variant in right.keys():
			if not left.has(key):
				return false
			var left_text: String = str(left[key])
			var right_text: String = str(right[key])
			if left_text == right_text:
				continue
			if not (left_text.is_valid_float() and right_text.is_valid_float()):
				return false
			if absf(left_text.to_float() - right_text.to_float()) > NUMBER_TOLERANCE:
				return false
	return true


# {
#   責務: [_expect_snapshot: 探索の状態を参照の状態と比べます]
#   処理: [1: 計数と終了を比べる; 2: 重み・分類・信号・対象・最良点を比べる]
#   引数: [session: 探索; expected: 参照の状態; detail: 失敗時の説明]
#   戻り値: [void: 失敗は記録します]
# }
func _expect_snapshot(session: TeamTunerSession, expected: Dictionary, detail: String) -> void:
	_expect(session.trials == TeamEditorNumber.as_int(expected["trials"]) and session.accepted_trials == TeamEditorNumber.as_int(expected["accepted"]) and session.stagnant_trials == TeamEditorNumber.as_int(expected["stagnant"]) and session.completed_matches == TeamEditorNumber.as_int(expected["completed"]), "counters must match: " + detail)
	_expect(session.finished == TeamEditorNumber.truthy(expected["finished"]) and session.finish_reason == str(expected["finish_reason"]), "finish state must match: " + detail)
	_expect(session.status_text() == str(expected["status"]), "status text must match: %s（期待 %s / 実際 %s）" % [detail, str(expected["status"]), session.status_text()])
	_expect(session.opponent_weights_ready == TeamEditorNumber.truthy(expected["ready"]), "weights ready must match: " + detail)
	_expect(_close_dict(session.opponent_weights, expected["weights"] as Dictionary), "weights must match: " + detail)
	_expect(_close_dict(session.opponent_signals, expected["signals"] as Dictionary), "signals must match: " + detail)
	_expect(session.opponent_classes == expected["classes"], "classes must match: " + detail)
	var active: Array = session.active_opponent_keys.keys()
	active.sort()
	_expect(str(active) == str(expected["active"]), "active keys must match: " + detail)
	if expected["best_score"] == null:
		_expect(session.best_score == -INF, "best score must be unset: " + detail)
	else:
		_expect(absf(session.best_score - TeamTunerField.number(expected["best_score"])) < NUMBER_TOLERANCE, "best score must match: " + detail)


# {
#   責務: [_expect_probe: 処理の後の乱数の続きが参照と一致するかを確かめます]
#   処理: [1: 一様乱数と正規乱数を引く; 2: 参照の値と比べる]
#   引数: [rng: 処理に使った乱数; expected: 参照の値; detail: 失敗時の説明]
#   戻り値: [void: 失敗は記録します]
# }
func _expect_probe(rng: PythonRandomStream, expected: Dictionary, detail: String) -> void:
	var uniform: float = rng.random()
	var normal: float = rng.gauss(0.0, 1.0)
	_expect(absf(uniform - TeamTunerField.number(expected["random"])) < NUMBER_TOLERANCE and absf(normal - TeamTunerField.number(expected["gauss"])) < NUMBER_TOLERANCE, detail)


# {
#   責務: [_close_dict: 数値の辞書が許容差内で一致するかを確かめます]
#   処理: [1: 鍵の集合を比べる; 2: 各数値の差を許容差と比べる]
#   引数: [left: 比べる辞書; right: 参照の辞書]
#   戻り値: [bool: 一致すればtrue]
# }
func _close_dict(left: Dictionary, right: Dictionary) -> bool:
	if left.size() != right.size():
		return false
	for key: Variant in right.keys():
		if not left.has(key) or absf(TeamTunerField.number(left[key]) - TeamTunerField.number(right[key])) > NUMBER_TOLERANCE:
			return false
	return true


# {
#   責務: [_categories: 契約の分野の定義を読みます]
#   処理: [1: 契約のtunerの分野を返す]
#   引数: []
#   戻り値: [Array: 分野の辞書の配列]
# }
func _categories() -> Array:
	return (TeamEditorContract.values()["tuner"] as Dictionary)["categories"] as Array


# {
#   責務: [_targets: fixtureの基準値を整数の辞書へ直します]
#   処理: [1: 鍵ごとに整数へ変換する]
#   引数: [raw: 基準値の辞書]
#   戻り値: [Dictionary: 分野IDから整数]
# }
func _targets(raw: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for key: Variant in raw.keys():
		result[str(key)] = TeamEditorNumber.as_int(raw[key])
	return result


# {
#   責務: [_request: fixtureの依頼を調整の依頼の型へ写します]
#   処理: [1: 範囲・選手位置・基準値・裏能力を順に入れる]
#   引数: [raw: 依頼の辞書]
#   戻り値: [TeamAdjustRequest: 依頼]
# }
func _request(raw: Dictionary) -> TeamAdjustRequest:
	var request: TeamAdjustRequest = TeamAdjustRequest.new()
	request.scope = str(raw["scope"])
	request.player_index = raw.get("player_index")
	request.targets = _targets(raw["targets"] as Dictionary) if raw.has("targets") else null
	request.include_hidden = raw.get("include_hidden")
	return request


# {
#   責務: [_expect: 検査条件を記録し、満たさなければ失敗として数えます]
#   処理: [1: 検査数を増やす; 2: 偽なら失敗数を増やし、理由を出す]
#   引数: [condition: 満たすべき条件; detail: 説明]
#   戻り値: [void]
# }
func _expect(condition: Variant, detail: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("Team tuner assertion: " + detail)


# {
#   責務: [_finish: 完了マーカーを出力し、失敗の有無を終了コードに反映します]
#   処理: [1: 検査数と失敗数を出す; 2: 失敗が0なら終了コード0で終える]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _finish() -> void:
	print("KADOCALCIO_TEAM_TUNER_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
