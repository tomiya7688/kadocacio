# {
#   責務: [test_manager_handover_match: 監督の窓（試合前・ハーフタイム・中断）で予約を試合核へ適用し、その試合を操作の記録から再生して最後の観測が一致することを、1試合の途中まで検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数]
#   補足: [監督の側だけ AI の交代を切り、交代は監督の予約だけにします（回数が決まるため）。後半の最初の中断で、窓が許す戦術と交代を試します]
# }
extends SceneTree

const SEED_TEXT: String = "20260101"
const MAX_STEPS: int = 30000
const TAIL_STEPS: int = 400

var _assertions: int = 0
var _failures: int = 0
var _completed: bool = false


# {
#   責務: [_initialize: 試験を次のフレームで実行します]
#   処理: [1: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void: 試験の実行を予約します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 一試合を途中まで走らせて窓の検査と再生の検査を行い、完了の印と終了コードを出します]
#   処理: [1: 監督の試合を作り試合前の戦術を受理する; 2: 開始して前半終了の窓で戦術と二人の交代を予約する; 3: 後半の最初の中断で交代と（窓が許す時の）戦術を試す; 4: 少し進めて止め、記録から再生して観測が一致するかを確かめる; 5: 完了の印と終了コードを出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	var payload: Dictionary = AiEvaluatorJob._payload(_team(1, true), _team(2, false), SEED_TEXT)
	var run: CampaignMatchRun = CampaignMatchRun.create(payload, "handover_match", SEED_TEXT, "home", false)
	_expect(run.error.is_empty(), "監督の試合を作れる: " + run.error)
	if not run.error.is_empty():
		_finish()
		return
	var pre: Dictionary = run.submit({"kind": "TACTIC", "team": "HOME", "payload": {"command": "SET_TACTICS", "fields": {"attack_mentality": 1}}})
	_expect(pre["ok"] as bool, "試合前の戦術の予約を受け付ける: " + str(pre.get("error", "")))
	_expect(run.start(), "試合を開始できる: " + run.error)
	var first: Array[Dictionary] = run.handover_results()
	_expect(first.size() == 1 and (first[0]["accepted"] as bool), "試合前の戦術が開始の前に試合核へ適用される")
	_check_halftime(run)
	_check_second_half(run)
	_check_replay(run)
	_completed = true
	_finish()


# {
#   責務: [_check_halftime: ハーフタイムの窓で、戦術と二人の交代を予約して試合核へ適用し、メンバーの変更は窓が許さないことを確かめます]
#   処理: [1: ハーフタイムで止まるまで進める; 2: 戦術を予約し、すぐ適用されて受理されることを確かめる; 3: 二人の交代を予約し、受理されることを確かめる; 4: 窓が許さない命令（メンバー）の拒否を確かめる; 5: 続けるを送る]
#   引数: [run: 監督の試合]
#   戻り値: [void]
#   副作用: [試合を進め、窓の予約を試合核へ適用します]
# }
func _check_halftime(run: CampaignMatchRun) -> void:
	var steps: int = 0
	while not run.is_held() and run.error.is_empty() and not run.is_finished() and steps < MAX_STEPS:
		steps += run.advance_steps(100)
	_expect(run.is_held() and run.phase() == MatchViewPolicy.HALF_TIME, "ハーフタイムで止まる（%d刻み後）" % steps)
	# 画面なしの道では、止まったまま刻みが進まない時に理由を読めること（進んだ刻みは0）を確かめます。
	_expect(run.advance_steps(10) == 0 and run.stall_reason().contains("ハーフタイム"), "止まった時は刻みが進まず、理由が読める")
	var home: TeamState = run.kernel()._state.home
	var tactic: Dictionary = run.submit({"kind": "TACTIC", "team": "HOME", "payload": {"command": "SET_TACTICS", "fields": {"defensive_line": 1}}})
	_expect(tactic["ok"] as bool and _applied_ok(tactic), "ハーフタイムの戦術を予約し、その場で試合核へ適用する")
	var first_sub: Dictionary = run.submit({"kind": "SUBSTITUTION", "team": "HOME", "payload": {"out_player_id": _on_pitch_id(home, 1), "in_player_id": _bench_id(home, 0)}})
	_expect(first_sub["ok"] as bool and _applied_ok(first_sub), "ハーフタイムの一人目の交代を適用する")
	var second_sub: Dictionary = run.submit({"kind": "SUBSTITUTION", "team": "HOME", "payload": {"out_player_id": _on_pitch_id(home, 2), "in_player_id": _bench_id(home, 1)}})
	_expect(second_sub["ok"] as bool and _applied_ok(second_sub), "ハーフタイムの二人目の交代を適用する")
	_expect((second_sub["id"] as int) > (first_sub["id"] as int) and (first_sub["id"] as int) > (tactic["id"] as int), "予約の番号は受付の順に増える")
	_expect(home.substitutions_used == 2, "ハーフタイムの二人の交代で回数が2になる（AIは交代しない）")
	_expect(not (run.submit({"kind": "LINEUP", "team": "HOME", "payload": {"formation_id": "4-4-2"}})["ok"] as bool), "ハーフタイムのメンバーの変更は窓が許さず拒否する")
	run.set_wait_at_next_stoppage(true)
	_expect(run.continue_window(), "ハーフタイムを続けられる")


# {
#   責務: [_check_second_half: 後半の最初の中断で、交代と（窓が許す時の）戦術を予約して適用し、窓の外の戦術が拒否されることを確かめます]
#   処理: [1: 中断で止まるまで進める（続ける間は進める）; 2: 交代を適用し、戦術は窓が許す時だけ受理されることを確かめる; 3: 少し進めて終える]
#   引数: [run: 監督の試合]
#   戻り値: [void]
#   副作用: [試合を進め、窓の予約を試合核へ適用します]
# }
func _check_second_half(run: CampaignMatchRun) -> void:
	var home: TeamState = run.kernel()._state.home
	var steps: int = 0
	var stoppage_done: bool = false
	var stopped_at: int = 0
	while run.error.is_empty() and not run.is_finished() and steps < MAX_STEPS:
		if run.is_held():
			if run.phase() == MatchViewPolicy.STOPPAGE and not stoppage_done:
				stoppage_done = true
				stopped_at = steps
				_check_stoppage(run, home)
			run.continue_window()
			continue
		# 中断の後は少しだけ進めて止めます（全体を計算しない）。
		if stoppage_done and steps - stopped_at > TAIL_STEPS:
			break
		var moved: int = run.advance_steps(100)
		steps += moved
		if moved == 0:
			break
	_expect(stoppage_done, "後半の最初の中断で止まって予約を受け付ける")
	_expect(run.error.is_empty(), "後半の刻みが拒否されずに進む: " + run.error)


# {
#   責務: [_check_stoppage: 中断の窓で三人目の交代を適用し、戦術は窓が許す時だけ受理されることを確かめます]
#   処理: [1: 中断の種類（場外かどうか）を試合核の状態から読む; 2: 三人目の交代を適用する; 3: 戦術を試し、場外の再開の時だけ受理され、それ以外は窓が閉じている理由で拒否されることを確かめる]
#   引数: [run: 監督の試合; home: ホームのチーム]
#   戻り値: [void]
#   副作用: [窓の予約を試合核へ適用します]
# }
func _check_stoppage(run: CampaignMatchRun, home: TeamState) -> void:
	var state: MatchState = run.kernel()._state
	var ball_out: bool = not state.throw_in.is_empty() or str(state.restart.get("type", "")) in ["GOAL_KICK", "CORNER_KICK"]
	var sub: Dictionary = run.submit({"kind": "SUBSTITUTION", "team": "HOME", "payload": {"out_player_id": _on_pitch_id(home, 3), "in_player_id": _bench_id(home, 0)}})
	_expect(sub["ok"] as bool and _applied_ok(sub), "中断の窓で三人目の交代を適用する")
	var tactic: Dictionary = run.submit({"kind": "TACTIC", "team": "HOME", "payload": {"command": "SET_TACTICS", "fields": {"pressing": 1}}})
	if ball_out:
		_expect(tactic["ok"] as bool and _applied_ok(tactic), "場外の再開の中断では、交代の後の戦術を受理する")
	else:
		_expect(tactic["ok"] as bool and not _applied_ok(tactic) and str(_applied_reason(tactic)).contains("窓が"), "場外でない中断では、交代の後でも窓が許さない戦術を理由付きで拒否する")
	_expect(home.substitutions_used == 3, "後半の中断で交代の回数が3になる")


# {
#   責務: [_check_replay: 操作の記録の入力から試合を作り直して再生し、元の試合と最後の観測が一致することを確かめます]
#   処理: [1: 記録の入力を作る（操作に交代と戦術と停止の続ける入力が残る）; 2: 記録の入力から試合の核を作る; 3: 操作を順に適用する（START の後に刻みを登録する）; 4: 観測の指紋を比べる]
#   引数: [run: 監督の試合]
#   戻り値: [void]
# }
func _check_replay(run: CampaignMatchRun) -> void:
	# 指紋は参照の番号だけを消し、選手や出来事の番号（#12 の形）は残すことを先に確かめます。
	var reference: RefCounted = RefCounted.new()
	_expect(_fingerprint({"reference": reference, "player": "#12"}).contains("<#>") and _fingerprint({"player": "#12"}).contains("#12"), "指紋は参照の番号だけを消し、選手の番号は残す")
	var recorded: Dictionary = run.kernel().recorded_input()
	var kinds: Dictionary = {}
	for operation: Variant in recorded["operations"] as Array:
		var kind: String = str((operation as Dictionary)["kind"])
		kinds[kind] = (kinds.get(kind, 0) as int) + 1
	_expect((kinds.get("SUBSTITUTE", 0) as int) == 3, "記録に交代が3件残る（%s）" % str(kinds.get("SUBSTITUTE", 0)))
	_expect((kinds.get("TACTICS", 0) as int) >= 3 and (kinds.get("RESUME", 0) as int) == 1, "記録に戦術の変更と続ける入力が残る")
	var replay: MatchKernel = MatchKernel.from_input(recorded)
	_expect(replay.error.is_empty(), "記録は試合の入力として読める: " + replay.error)
	var replayed: bool = replay.error.is_empty()
	for operation: Variant in recorded["operations"] as Array:
		if not replayed:
			break
		replayed = replay.apply(operation as Dictionary)
		if replayed and (operation as Dictionary)["kind"] == "START":
			replayed = MatchTickSchedule.register(replay)
	_expect(replayed, "記録の操作は全部、再生で受理される（%s）" % replay.error)
	_expect(_fingerprint(replay.observe()) == _fingerprint(run.kernel().observe()), "記録からの再生の最後の観測は元の試合と一致する")


# {
#   責務: [_fingerprint: 観測の辞書を比べる指紋の文字列を返します（参照の番号だけを除き、中身の表記は変えません）]
#   処理: [1: 観測の辞書を文字列にする; 2: 参照オブジェクトの番号（<クラス名#数字>）だけを <#> の印に置き換える]
#   引数: [observed: MatchKernel.observe の戻り値]
#   戻り値: [String: 比べる指紋]
#   補足: [throw_in などの参照オブジェクトは実行ごとに番号が変わるため、番号は状態として比べません。<クラス名#番号> の形だけを消し、選手や出来事の番号（#12 などの文字）は残します]
# }
func _fingerprint(observed: Dictionary) -> String:
	var regex: RegEx = RegEx.new()
	regex.compile("<[A-Za-z_][A-Za-z0-9_]*#-?[0-9]+>")
	return regex.sub(str(observed), "<#>", true)


# {
#   責務: [_applied_ok: 予約の適用の結果が全部受理かを返します]
#   引数: [result: submit の結果（applied を含む）]
#   戻り値: [bool: 適用が一件以上あり、全部受理なら真]
# }
func _applied_ok(result: Dictionary) -> bool:
	var applied: Array = result.get("applied", []) as Array
	if applied.is_empty():
		return false
	for item: Variant in applied:
		if not ((item as Dictionary)["accepted"] as bool):
			return false
	return true


# {
#   責務: [_applied_reason: 予約の適用の結果の最初の理由を返します]
#   引数: [result: submit の結果]
#   戻り値: [String: 理由（無ければ空）]
# }
func _applied_reason(result: Dictionary) -> String:
	var applied: Array = result.get("applied", []) as Array
	return str((applied[0] as Dictionary).get("reason", "")) if not applied.is_empty() else ""


# {
#   責務: [_team: 検査用のチームの入力を作ります（控えを付けるかを選べます）]
#   処理: [1: 入力の選手IDを作る; 2: 控えを相手の先発の三人にする（付ける時）]
#   引数: [index: AiEvaluatorTeams の番号; with_bench: 控えを付けるか]
#   戻り値: [Dictionary: チームの入力]
# }
func _team(index: int, with_bench: bool) -> Dictionary:
	var team: Dictionary = (AiEvaluatorTeams.team_choices()[index] as Dictionary).duplicate(true)
	var starter_ids: Array = []
	for record: Variant in team["starters"] as Array:
		starter_ids.append(_record_id(record as Dictionary))
	var bench_records: Array = []
	if with_bench:
		bench_records = ((AiEvaluatorTeams.team_choices()[3 - index] as Dictionary)["starters"] as Array).slice(0, 3)
	var bench_ids: Array = []
	for record: Variant in bench_records:
		bench_ids.append(_record_id(record as Dictionary))
	team["bench"] = bench_records
	team["player_ids"] = {"starters": starter_ids, "bench": bench_ids}
	return team


# {
#   責務: [_record_id: 選手の記録から選手IDを返します（試合の入力の規則と同じ）]
#   引数: [record: 選手の記録]
#   戻り値: [String: 選手ID]
# }
func _record_id(record: Dictionary) -> String:
	var raw: Dictionary = record.get("raw", {}) as Dictionary
	for key: String in ["ID", "選手ID"]:
		var value: Variant = raw.get(key, null)
		if value != null and str(value) != "":
			return str(value)
	return str(record.get("number", 0))


# {
#   責務: [_on_pitch_id: ホームの場の席の選手IDを返します]
#   引数: [team: チーム; seat: 席の番号]
#   戻り値: [String: 選手ID]
# }
func _on_pitch_id(team: TeamState, seat: int) -> String:
	return str(team.players[seat].get_meta(JudgementTable.PLAYER_META_KEY, ""))


# {
#   責務: [_bench_id: 控えの番号の選手IDを返します]
#   引数: [team: チーム; index: 控えの番号]
#   戻り値: [String: 選手ID]
# }
func _bench_id(team: TeamState, index: int) -> String:
	return str((team.bench[index] as Dictionary).get(TeamState.BENCH_ID_KEY, ""))


# {
#   責務: [_expect: 一つの条件を記録します]
#   引数: [condition: 満たすべき条件; message: 失敗時の説明]
#   戻り値: [void]
#   副作用: [検査数と失敗数を書き換えます]
# }
func _expect(condition: Variant, message: String) -> void:
	_assertions += 1
	if not (condition as bool):
		_failures += 1
		push_error("MANAGER_HANDOVER_MATCH FAIL: " + message)


# {
#   責務: [_finish: 完了の印を出し、終了コードで結果を返します]
#   処理: [1: 検査数と失敗数を出す; 2: 失敗が無ければ0で終わる]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _finish() -> void:
	# 最後まで走らなかった時と、検査が一つも無い時は失敗にします（途中で抜けて 0 で終わらないため）。
	if not _completed or _assertions == 0:
		_failures += 1
	print("KADOCALCIO_MANAGER_HANDOVER_MATCH_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
