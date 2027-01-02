# {
#   責務: [test_manager_handover: 監督の交代（SUBSTITUTE）の決まり・予約の引き渡しの結果・AIの交代の切り替え・出場の記録を、短い試合の核で検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数]
#   補足: [試合は刻みを進めず、開始の直後（キックオフの前の窓）だけを使います。窓の中の交代・ハーフタイムの一連の流れは test_manager_handover_match.gd が検査します]
# }
extends SceneTree

const SEED_TEXT: String = "20260101"

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 試験を次のフレームで実行します]
#   処理: [1: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void: 試験の実行を予約します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 各検査を順に実行し、完了の印と終了コードを出します]
#   処理: [1: 交代の決まりを検査する; 2: 予約の引き渡しの対応を検査する; 3: AIの交代の切り替えと監督の予約の優先を検査する; 4: 完了の印と終了コードを出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	_check_substitution_rules()
	_check_handover_mapping()
	_check_ai_toggle_and_priority()
	print("KADOCALCIO_MANAGER_HANDOVER_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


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
		push_error("MANAGER_HANDOVER FAIL: " + message)


# {
#   責務: [_team: 検査用のチームの入力を作ります（控えは相手の先発の三人）]
#   処理: [1: 入力の選手IDを作る; 2: 控えを相手の先発三人にする]
#   引数: [index: AiEvaluatorTeams の番号; tactics: 戦術（空なら無し）; with_bench: 控えを付けるか]
#   戻り値: [Dictionary: チームの入力]
# }
func _team(index: int, tactics: Dictionary, with_bench: bool) -> Dictionary:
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
	if not tactics.is_empty():
		team["tactics"] = tactics
	return team


# {
#   責務: [_record_id: 選手の記録から選手IDを返します（試合の入力の規則と同じ）]
#   処理: [1: 原票の ID か 選手ID を文字列で返す; 2: 無ければ背番号]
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
#   責務: [_payload: 控えのあるホームの試合の入力を作ります]
#   処理: [1: ホームに控えを付けた入力を作る; 2: 設定を足す]
#   引数: [ai_substitution_off: AIの交代を止めるか（止める時はホームの側を入れる）]
#   戻り値: [Dictionary: 試合の入力]
# }
func _payload(ai_substitution_off: bool) -> Dictionary:
	var payload: Dictionary = AiEvaluatorJob._payload(_team(1, {}, true), _team(2, {}, false), SEED_TEXT)
	if ai_substitution_off:
		(payload["repro_input"] as Dictionary)["settings"]["ai_substitution_off"] = ["home"]
	return payload


# {
#   責務: [_kernel: 控えのあるホームの試合の核を作ります（開始はしません）]
#   処理: [1: 入力を作る; 2: 操作の記録を付けてから核を作る]
#   引数: [ai_substitution_off: AIの交代を止めるか]
#   戻り値: [MatchKernel: 核（失敗時は error に理由）]
# }
func _kernel(ai_substitution_off: bool) -> MatchKernel:
	var kernel: MatchKernel = MatchKernel.from_input(_payload(ai_substitution_off))
	kernel.enable_action_log()
	kernel.enable_operation_record()
	return kernel


# {
#   責務: [_start: 核を開始し、刻みの登録をします]
#   引数: [kernel: 試合の核]
#   戻り値: [bool: 開始できたか]
# }
func _start(kernel: MatchKernel) -> bool:
	if not kernel.apply({"kind": "START"}):
		return false
	return MatchTickSchedule.register(kernel)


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
#   責務: [_sub: 交代の要求の辞書を作ります]
#   引数: [out_id: 退く選手のID; in_id: 入る選手のID]
#   戻り値: [Dictionary: ホームの交代の要求]
# }
func _sub(out_id: String, in_id: String) -> Dictionary:
	return {"team_side": "home", "out_player_id": out_id, "in_player_id": in_id}


# {
#   責務: [_check_substitution_rules: 交代の決まり（窓・上限・一度退いた選手・退場・控え）と、拒否では何も変えないこと、記録と再生の一致、出場の区間を検査します]
#   処理: [1: 開始前の拒否を確かめる; 2: 開始の直後の窓で、拒否の各理由と状態の不変を確かめる; 3: 受理された交代の入れ替わりと並び・出場の区間を確かめる; 4: 一度退いた選手の拒否を確かめる; 5: 記録から再生して最後の観測が一致することを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_substitution_rules() -> void:
	var kernel: MatchKernel = _kernel(true)
	var home: TeamState = kernel._state.home
	var first_out: String = _on_pitch_id(home, 1)
	var first_in: String = _bench_id(home, 0)
	var before_start: Dictionary = kernel.apply_substitution(_sub(first_out, first_in))
	_expect(not (before_start["accepted"] as bool) and str(before_start["reason"]).contains("始まって"), "開始の前の交代は拒否し、理由を返す")
	_expect(_start(kernel), "交代の検査の試合を開始できる")
	var snapshot: int = kernel.observe().hash()
	var rejects: Array = [
		[_sub("", first_in), "退く選手と入る選手を指定してください"],
		[_sub("nobody", first_in), "退く選手が場に居ません"],
		[_sub(first_out, "nobody"), "入る選手が控えに居ません"],
		[_sub(first_out, _on_pitch_id(home, 2)), "入る選手が控えに居ません"],
		[_sub(first_in, first_in), "退く選手が場に居ません"],
		[{"team_side": "x", "out_player_id": first_out, "in_player_id": first_in}, "team_sideが不正です"],
	]
	var all_rejected: bool = true
	var reasons_ok: bool = true
	for item: Array in rejects:
		var result: Dictionary = kernel.apply_substitution(item[0] as Dictionary)
		all_rejected = all_rejected and not (result["accepted"] as bool)
		reasons_ok = reasons_ok and str(result["reason"]).contains(str(item[1]))
	_expect(all_rejected and reasons_ok, "不正な交代は全部拒否し、理由が一致する")
	_expect(kernel.observe().hash() == snapshot, "拒否された交代は試合の状態を変えない")
	var accepted: Dictionary = kernel.apply_substitution(_sub(first_out, first_in))
	_expect(accepted["accepted"] as bool and str(accepted["window"]) == "PRE_MATCH", "開始の直後の窓（試合前）で交代を受理する: %s" % str(accepted["reason"]))
	_expect(_on_pitch_id(home, 1) == first_in and home.substituted_out.size() == 1, "退いた選手の席へ入る選手が入り、退いた選手は一覧へ移る")
	_expect(home.bench.size() == 2 and home.substitutions_used == 1, "控えが一人減り、交代の回数が1になる")
	var old_out: PlayerState = home.substituted_out[0] as PlayerState
	var log: MatchActionLog = MatchActionRecorder.log_of(kernel._state)
	var incoming: PlayerState = home.players[1] as PlayerState
	var out_span: Dictionary = MatchActionRecorder.appearance_of(kernel._state, log, old_out)
	var in_span: Dictionary = MatchActionRecorder.appearance_of(kernel._state, log, incoming)
	_expect(is_equal_approx(out_span["exit"] as float, kernel._state.clock.game_time) and is_equal_approx(in_span["entry"] as float, kernel._state.clock.game_time), "退いた選手の出場の終わりと入った選手の出場の始まりが交代の時刻と一致する")
	_expect((incoming.definition.slot as Array)[0] == (old_out.definition.slot as Array)[0] and is_equal_approx(incoming.position.x, old_out.position.x) and is_equal_approx(incoming.position.y, old_out.position.y), "入った選手は退いた選手の席の役割と位置を引き継ぐ")
	var again: Dictionary = kernel.apply_substitution(_sub(first_out, _bench_id(home, 0)))
	_expect(not (again["accepted"] as bool) and str(again["reason"]).contains("一度退いた選手は戻れません"), "一度退いた選手は退く側に戻れない")
	var back: Dictionary = kernel.apply_substitution(_sub(_on_pitch_id(home, 2), first_out))
	_expect(not (back["accepted"] as bool) and str(back["reason"]).contains("一度退いた選手は戻れません"), "一度退いた選手は入る側にも戻れない")
	home.players[2].sent_off = true
	var dismissed: Dictionary = kernel.apply_substitution(_sub(_on_pitch_id(home, 2), _bench_id(home, 0)))
	_expect(not (dismissed["accepted"] as bool) and str(dismissed["reason"]).contains("退場"), "退場した選手は替えられない")
	home.players[2].sent_off = false
	_check_replay_matches(kernel)
	_check_limit_rule()


# {
#   責務: [_check_replay_matches: 操作の記録から作った試合を再生し、最後の観測が元の試合と一致することを確かめます]
#   処理: [1: 記録の入力から核を作る; 2: 記録の操作を順に適用する（START の後に刻みを登録する）; 3: 観測の指紋を比べる]
#   引数: [kernel: 元の試合の核]
#   戻り値: [void]
# }
func _check_replay_matches(kernel: MatchKernel) -> void:
	var recorded: Dictionary = kernel.recorded_input()
	var replay: MatchKernel = MatchKernel.from_input(recorded)
	var replayed: bool = replay.error.is_empty()
	for operation: Variant in recorded["operations"] as Array:
		if not replayed:
			break
		replayed = replay.apply(operation as Dictionary)
		if replayed and (operation as Dictionary)["kind"] == "START":
			replayed = MatchTickSchedule.register(replay)
	_expect(replayed, "記録の交代は再生で全部受理される")
	_expect(replay.observe().hash() == kernel.observe().hash(), "記録からの再生の観測は元の試合と一致する")


# {
#   責務: [_check_limit_rule: 交代の回数の上限（3回）を、回数だけ使った試合で確かめます]
#   処理: [1: 新しい核を開始する; 2: 回数を上限まで使った状態にする; 3: 次の交代が拒否され理由が回数の上限であることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_limit_rule() -> void:
	var kernel: MatchKernel = _kernel(true)
	_expect(_start(kernel), "回数の検査の試合を開始できる")
	var home: TeamState = kernel._state.home
	home.substitutions_used = SubstitutionGate.MAX_SUBSTITUTIONS
	var result: Dictionary = kernel.apply_substitution(_sub(_on_pitch_id(home, 1), _bench_id(home, 0)))
	_expect(not (result["accepted"] as bool) and str(result["reason"]).contains("3回まで"), "交代の回数が上限に達したら拒否する")


# {
#   責務: [_check_handover_mapping: 予約の命令を試合核の操作へ変換する対応（交代が先・拒否の理由・版の既定・陣形の指定）を検査します]
#   処理: [1: 開始の前の戦術の予約が受理され版が進むことを確かめる; 2: 開始の後の戦術が窓の外で拒否されることを確かめる; 3: 交代が戦術より先に適用されることを確かめる; 4: 空の指定と不明なチームの理由を確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_handover_mapping() -> void:
	var kernel: MatchKernel = _kernel(true)
	var first: Array[Dictionary] = [{"kind": "TACTIC", "team": "HOME", "payload": {"command": "SET_TACTICS", "fields": {"attack_mentality": 1}}}]
	var before: Array[Dictionary] = ManagerHandover.apply(kernel, first)
	_expect(before.size() == 1 and (before[0]["accepted"] as bool), "開始の前の戦術の予約を受理する")
	_expect(kernel.tactics_revision("home") == 1, "受理された戦術で版が1に進む（既定の版は今の版）")
	_expect(_start(kernel), "引き渡しの検査の試合を開始できる")
	var home: TeamState = kernel._state.home
	var mixed: Array[Dictionary] = [
		{"kind": "TACTIC", "team": "HOME", "payload": {"command": "SET_TACTICS", "fields": {"width": 1}}},
		{"kind": "SUBSTITUTION", "team": "HOME", "payload": {"out_player_id": _on_pitch_id(home, 1), "in_player_id": _bench_id(home, 0)}},
	]
	var results: Array[Dictionary] = ManagerHandover.apply(kernel, mixed)
	_expect(str(results[0]["kind"]) == "SUBSTITUTION" and (results[0]["accepted"] as bool), "交代は戦術より先に適用され、受理される")
	_expect(str(results[1]["kind"]) == "TACTIC" and not (results[1]["accepted"] as bool) and str(results[1]["reason"]).contains("窓が閉じています"), "試合中の戦術は窓の外として理由付きで拒否する")
	var bad: Array[Dictionary] = [
		{"kind": "SUBSTITUTION", "team": "HOME", "payload": {}},
		{"kind": "LINEUP", "team": "HOME", "payload": {}},
		{"kind": "TACTIC", "team": "", "payload": {"command": "SET_TACTICS", "fields": {"width": 1}}},
		{"kind": "SUBSTITUTION", "team": "AWAY", "payload": {"out_player_id": "x", "in_player_id": "y"}},
	]
	var empty: Array[Dictionary] = ManagerHandover.apply(kernel, bad)
	_expect(not (empty[0]["accepted"] as bool) and str(empty[0]["reason"]).contains("退く選手と入る選手"), "交代の指定が空なら理由付きで拒否する")
	# 交代は戦術と陣形より先に並ぶので、結果の並びは 交代（受付順）→ 戦術と陣形（受付順）です。
	_expect(str(empty[1]["reason"]).contains("退く選手が場に居ません"), "away の交代も同じ決まりで拒否する")
	_expect(str(empty[2]["reason"]).contains("変える項目がありません"), "陣形の指定が無ければ拒否する")
	_expect(str(empty[3]["reason"]).contains("チームを特定できません"), "チームが不明なら拒否する")


# {
#   責務: [_check_ai_toggle_and_priority: AIの交代を切り替えた時の交代の待ちと、監督の交代がAIの交代の待ちより優先することを検査します]
#   処理: [1: AIを切った試合では、疲れた選手がいてもAIが交代の待ちを書かないことを確かめる; 2: AIを入れた試合では書くことを確かめる; 3: AIの待ちがある時に監督の交代を受理すると、AIの待ちが外れることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_ai_toggle_and_priority() -> void:
	var off_kernel: MatchKernel = _kernel(true)
	_expect(_start(off_kernel), "AIの交代を切った試合を開始できる")
	var on_kernel: MatchKernel = _kernel(false)
	_expect(_start(on_kernel), "AIの交代を入れた試合を開始できる")
	var written_off: bool = _review_with_tired_player(off_kernel)
	var written_on: bool = _review_with_tired_player(on_kernel)
	_expect(not written_off, "AIの交代を切ったチームは交代の待ちを書かない")
	_expect(written_on, "AIの交代を入れたチームは交代の待ちを書く")
	var home: TeamState = on_kernel._state.home
	home.pending_substitution = [home.players[3], home.bench[0]]
	var manager: Dictionary = on_kernel.apply_substitution(_sub(_on_pitch_id(home, 1), _bench_id(home, 1)))
	_expect(manager["accepted"] as bool, "監督の交代は受理される")
	_expect(home.pending_substitution == null, "監督の交代が入ったら、AIの交代の待ちは外れる（二重に替えない）")


# {
#   責務: [_review_with_tired_player: 疲れた選手を作って監督の見直しを一回行い、交代の待ちが書かれたかを返します]
#   処理: [1: 監督を有効にし、試合の時刻を後半にする; 2: 席の一人の体力を0にする; 3: 見直しを行い、待ちの有無を返す]
#   引数: [kernel: 開始済みの試合の核]
#   戻り値: [bool: 交代の待ちが書かれたか]
#   副作用: [試合の状態（時刻・体力・監督の表示情報・待ち）を変えます。時刻は見直しの後に開始の時刻へ戻します]
# }
func _review_with_tired_player(kernel: MatchKernel) -> bool:
	var state: MatchState = kernel._state
	var team: TeamState = state.home
	team.choice["manager"] = "監督"
	team.choice["manager_substitution_aggression"] = 1.0
	state.clock.game_time = 4800.0
	team.players[1].stamina = 0.0
	ManagerAiSystem.review_team(state, team, kernel.rng)
	var written: bool = team.pending_substitution != null
	# 見直しの時刻は試合の前の窓へ戻します（交代の窓は試合の時刻で決まるため）。
	state.clock.game_time = 0.0
	return written
