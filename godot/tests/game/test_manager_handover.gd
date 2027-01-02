# {
#   責務: [test_manager_handover: 監督の交代（SUBSTITUTE）の決まり・予約の番号と回数・予約の引き渡しの結果・AIの交代の切り替え・得点後の窓・再開の投げ手の引き継ぎ・出場と疲労の記録を、短い試合の核で検査します]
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
	_check_restart_taker_follows_substitution()
	_check_goal_window_priority()
	_check_keeper_opponent_and_injury()
	_check_minutes_and_fatigue()
	_check_reservation_numbers_and_limits()
	_check_tactic_version_in_reservation()
	_check_unapplied_reservations_close_at_end()
	# 検査が一つも走らなかった時は成功にしません（空の試験が通らないため）。
	if _assertions == 0:
		_failures += 1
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
	var pre_match: Dictionary = kernel.apply_substitution(_sub(first_out, first_in))
	_expect(not (pre_match["accepted"] as bool) and str(pre_match["reason"]).contains("メンバーの変更"), "試合前の交代は拒否し、メンバーの変更で選び直すよう促す")
	# 以下は中断の窓を開いて検査します（試合前の交代は受け付けないため）。
	kernel._state.clock.game_time = 600.0
	_open_stoppage(kernel._state)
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
	_expect(accepted["accepted"] as bool and str(accepted["window"]) == "STOPPAGE", "中断の窓で交代を受理する: %s" % str(accepted["reason"]))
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
	_check_limit_rule()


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
	kernel._state.clock.game_time = 600.0
	_open_stoppage(kernel._state)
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
	_expect(str(results[0]["kind"]) == "SUBSTITUTION" and not (results[0]["accepted"] as bool) and str(results[0]["reason"]).contains("メンバーの変更"), "交代は戦術より先に並び、試合前なので理由付きで拒否する")
	_expect(str(results[1]["kind"]) == "TACTIC" and not (results[1]["accepted"] as bool) and str(results[1]["reason"]).contains("窓が閉じています"), "キックオフの後の戦術は窓の外として理由付きで拒否する")
	kernel._state.clock.game_time = 600.0
	_open_stoppage(kernel._state)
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
	on_kernel._state.clock.game_time = 600.0
	_open_stoppage(on_kernel._state)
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


# {
#   責務: [_sub_command: 監督の交代の命令（ホームの予約の形）を作ります]
#   引数: [out_id: 退く選手のID; in_id: 入る選手のID]
#   戻り値: [Dictionary: ManagerCommandGate に渡す交代の命令]
# }
func _sub_command(out_id: String, in_id: String) -> Dictionary:
	return {"kind": "SUBSTITUTION", "team": "HOME", "payload": {"out_player_id": out_id, "in_player_id": in_id}}


# {
#   責務: [_open_stoppage: 得点後の案内を出して、中断の窓を開きます（検査の時刻で交代を受け付けさせるため）]
#   処理: [1: 案内の文字を得点後の形にする; 2: 案内の残り時間を正にする]
#   引数: [state: 試合状態]
#   戻り値: [void]
#   副作用: [試合状態の案内を変えます]
# }
func _open_stoppage(state: MatchState) -> void:
	state.clock.banner = "GOAL  HOME"
	state.clock.banner_timer = 2.0


# {
#   責務: [_keeper_seat: チームのゴールキーパーの席の番号を返します（無ければ -1）]
#   引数: [team: チーム]
#   戻り値: [int: GKの席の番号]
# }
func _keeper_seat(team: TeamState) -> int:
	for seat: int in team.players.size():
		if PassDecisionSystem.is_keeper(team.players[seat]):
			return seat
	return -1


# {
#   責務: [_check_restart_taker_follows_substitution: 中断の途中で投げ手・キッカーが退く時、入る選手へ引き継がれることを検査します]
#   処理: [1: 開始して中断の状態（再開のキッカー）を作る; 2: キッカーを交代し、キッカーが入る選手へ替わることを確かめる; 3: 投げ手（スロー）の場合も同様に確かめる]
#   引数: []
#   戻り値: [void]
#   副作用: [試合核の状態（時刻・再開・スロー）を検査用に変えます]
# }
func _check_restart_taker_follows_substitution() -> void:
	var kernel: MatchKernel = _kernel(true)
	_expect(_start(kernel), "再開の引き継ぎの検査の試合を開始できる")
	var state: MatchState = kernel._state
	var home: TeamState = state.home
	state.clock.game_time = 600.0
	var kicker: PlayerState = home.players[1]
	state.restart = {"type": "GOAL_KICK", "team": home, "spot": null, "taker": kicker, "elapsed": 0.0, "approach": null, "stoppage_timer": 0.0}
	var result: Dictionary = kernel.apply_substitution(_sub(_on_pitch_id(home, 1), _bench_id(home, 0)))
	_expect(result["accepted"] as bool, "キッカーの交代を受理する: %s" % str(result["reason"]))
	_expect(state.restart["taker"] == home.players[1] and state.restart["taker"] != kicker, "再開のキッカーが入る選手へ引き継がれる")
	state.restart.clear()
	var thrower: PlayerState = home.players[2]
	state.throw_in = {"team": home, "thrower": thrower, "spot": null, "approach": null, "elapsed": 0.0, "stoppage_timer": 0.0}
	var throw_result: Dictionary = kernel.apply_substitution(_sub(_on_pitch_id(home, 2), _bench_id(home, 0)))
	_expect(throw_result["accepted"] as bool, "投げ手の交代を受理する: %s" % str(throw_result["reason"]))
	_expect(state.throw_in["thrower"] == home.players[2] and state.throw_in["thrower"] != thrower, "スローの投げ手が入る選手へ引き継がれる")


# {
#   責務: [_check_goal_window_priority: 得点の時に監督の予約がある側ではAIの交代の待ちを残し、得点後の案内の間に監督の交代を入れて待ちを外すことを検査します]
#   処理: [1: 予約の印を付けてAIの待ちを書く; 2: 得点の時の待ちの適用を呼び、AIの待ちが残ることを確かめる; 3: 印を外すと待ちが実行されることを確かめる; 4: 得点後の案内の間に監督の交代が受理され、待ちが外れることを確かめる]
#   引数: []
#   戻り値: [void]
#   副作用: [試合核の状態（時刻・案内・待ち・交代）を検査用に変えます]
# }
func _check_goal_window_priority() -> void:
	var kernel: MatchKernel = _kernel(true)
	_expect(_start(kernel), "得点後の検査の試合を開始できる")
	var state: MatchState = kernel._state
	var home: TeamState = state.home
	state.clock.game_time = 600.0
	home.pending_substitution = [home.players[3], home.bench[0]]
	home.set_meta(SubstitutionGate.RESERVED_KEY, true)
	SubstitutionSystem.apply_pending_manager_changes(state, "得点", kernel.rng)
	_expect(home.pending_substitution != null and home.substitutions_used == 0, "監督の予約があるチームでは得点の時にAIの交代を実行しない")
	home.remove_meta(SubstitutionGate.RESERVED_KEY)
	SubstitutionSystem.apply_pending_manager_changes(state, "得点", kernel.rng)
	_expect(home.pending_substitution == null and home.substitutions_used == 1, "予約が無ければ得点の時のAIの交代は従来どおり実行する")
	home.pending_substitution = [home.players[3], home.bench[0]]
	home.set_meta(SubstitutionGate.RESERVED_KEY, true)
	state.clock.banner = "GOAL  HOME"
	state.clock.banner_timer = 2.0
	_expect(SubstitutionGate.window_of(state, true) == "STOPPAGE", "得点後の案内の間は交代の中断の窓になる")
	var manager: Dictionary = kernel.apply_substitution(_sub(_on_pitch_id(home, 3), _bench_id(home, 0)))
	_expect(manager["accepted"] as bool, "得点後の案内の間に監督の交代を受理する: %s" % str(manager["reason"]))
	_expect(home.pending_substitution == null, "監督の交代が入ったら、AIの待ちは外れる（二重に替えない）")


# {
#   責務: [_check_keeper_opponent_and_injury: ゴールキーパーの交代、相手チームの選手ID、怪我・出場停止の控えの拒否を検査します]
#   処理: [1: 怪我・出場停止の控えを入れると拒否され理由が出ることを確かめる; 2: 相手チームの選手を退かせると拒否されることを確かめる; 3: ゴールキーパーを控えと替えると、その席もゴールキーパーのままになることを確かめる]
#   引数: []
#   戻り値: [void]
#   副作用: [試合核の選手・控え・交代の回数を検査用に変えます]
# }
func _check_keeper_opponent_and_injury() -> void:
	var kernel: MatchKernel = _kernel(true)
	_expect(_start(kernel), "GK・相手・怪我の検査の試合を開始できる")
	var state: MatchState = kernel._state
	var home: TeamState = state.home
	state.clock.game_time = 600.0
	_open_stoppage(state)
	home.bench[0]["unavailable_reason"] = "怪我（3週間）"
	var injured: Dictionary = kernel.apply_substitution(_sub(_on_pitch_id(home, 2), _bench_id(home, 0)))
	_expect(not (injured["accepted"] as bool) and str(injured["reason"]).contains("怪我・出場停止"), "怪我の控えは入れず、理由を返す")
	var away_id: String = str(state.away.players[0].get_meta(JudgementTable.PLAYER_META_KEY, ""))
	var opponent: Dictionary = kernel.apply_substitution(_sub(away_id, _bench_id(home, 1)))
	_expect(not (opponent["accepted"] as bool) and str(opponent["reason"]).contains("退く選手が場に居ません"), "相手チームの選手は退かせず、理由を返す")
	var keeper: int = _keeper_seat(home)
	_expect(keeper >= 0, "ホームにゴールキーパーが居る")
	if keeper < 0:
		return
	var keeper_out: PlayerState = home.players[keeper]
	var keeper_result: Dictionary = kernel.apply_substitution(_sub(_on_pitch_id(home, keeper), _bench_id(home, 1)))
	_expect(keeper_result["accepted"] as bool, "ゴールキーパーの交代を受理する: %s" % str(keeper_result["reason"]))
	_expect(PassDecisionSystem.is_keeper(home.players[keeper]) and home.players[keeper] != keeper_out, "交代で入った選手はゴールキーパーの席を引き継ぐ")


# {
#   責務: [_check_minutes_and_fatigue: 交代の後の出場の区間と疲労が、退く選手と入る選手の記録どおりかを検査します]
#   処理: [1: 時刻を進めて疲れた選手を交代する; 2: 退く選手の出場の区間が交代の時刻で終わり、入る選手が同じ時刻に始まることを確かめる; 3: 入る選手が疲れていないことを確かめる]
#   引数: []
#   戻り値: [void]
#   副作用: [試合核の時刻と選手の体力を検査用に変えます]
# }
func _check_minutes_and_fatigue() -> void:
	var kernel: MatchKernel = _kernel(true)
	_expect(_start(kernel), "出場と疲労の検査の試合を開始できる")
	var state: MatchState = kernel._state
	var home: TeamState = state.home
	state.clock.game_time = 1200.0
	_open_stoppage(state)
	var tired: PlayerState = home.players[1]
	tired.stamina = 0.4
	var result: Dictionary = kernel.apply_substitution(_sub(_on_pitch_id(home, 1), _bench_id(home, 0)))
	_expect(result["accepted"] as bool, "疲れた選手の交代を受理する: %s" % str(result["reason"]))
	var log: MatchActionLog = MatchActionRecorder.log_of(state)
	var out_span: Dictionary = MatchActionRecorder.appearance_of(state, log, tired)
	var in_span: Dictionary = MatchActionRecorder.appearance_of(state, log, home.players[1])
	_expect(is_equal_approx(out_span["exit"] as float, 1200.0) and is_equal_approx(in_span["entry"] as float, 1200.0), "退く選手の出場の終わりと入る選手の出場の始まりが交代の時刻（1200秒）")
	_expect(is_equal_approx((out_span["exit"] as float) - (out_span["entry"] as float), 1200.0), "退く選手の出場は開始から交代までの分数になる")
	_expect(home.players[1].stamina > tired.stamina, "入る選手は疲れていない（退く選手より体力が多い）")


# {
#   責務: [_check_reservation_numbers_and_limits: 未適用の予約を含めて、同じ退く選手・同じ入る選手・回数の上限を拒否し、予約に番号を付けることを検査します]
#   処理: [1: 予約の番号を確かめる; 2: 同じ退く選手・同じ入る選手を拒否する; 3: 相手チームの退く選手を拒否する; 4: 回数の残りを予約も含めて数え、上限で拒否する; 5: 試合の開始で予約が受理され、試合前の交代はメンバー変更として表示されることを確かめる]
#   引数: []
#   戻り値: [void]
#   副作用: [検査用の試合の入力と受付口を作ります（試合は開始の直後まで）]
# }
func _check_reservation_numbers_and_limits() -> void:
	var run: CampaignMatchRun = CampaignMatchRun.create(_payload(true), "reserve_rules", SEED_TEXT, "home", false)
	_expect(run.error.is_empty(), "予約の検査の試合を作れる: " + run.error)
	if not run.error.is_empty():
		return
	var home: TeamState = run.kernel()._state.home
	var before_kick: Dictionary = run.submit(_sub_command(_on_pitch_id(home, 1), _bench_id(home, 0)))
	_expect(not (before_kick["ok"] as bool) and str(before_kick["error"]).contains("メンバーの変更"), "試合前の交代の予約は拒否し、メンバーの変更で選び直すよう促す")
	_expect(run.start(), "予約の検査の試合を開始できる: " + run.error)
	_expect(_advance_to_playing(run), "プレー中の局面まで進める")
	var first: Dictionary = run.submit(_sub_command(_on_pitch_id(home, 1), _bench_id(home, 0)))
	_expect(first["ok"] as bool and (first["id"] as int) == 1, "予約は番号1を付けて受け付ける")
	var same_out: Dictionary = run.submit(_sub_command(_on_pitch_id(home, 1), _bench_id(home, 1)))
	_expect(not (same_out["ok"] as bool) and str(same_out["error"]).contains("二度交代"), "同じ退く選手の二重の予約は拒否する")
	var same_in: Dictionary = run.submit(_sub_command(_on_pitch_id(home, 2), _bench_id(home, 0)))
	_expect(not (same_in["ok"] as bool) and str(same_in["error"]).contains("二度入れません"), "同じ入る選手の二重の予約は拒否する")
	var opponent_id: String = str(run.kernel()._state.away.players[0].get_meta(JudgementTable.PLAYER_META_KEY, ""))
	var opponent: Dictionary = run.submit(_sub_command(opponent_id, _bench_id(home, 1)))
	_expect(not (opponent["ok"] as bool) and str(opponent["error"]).contains("場に居ません"), "相手チームの選手の予約は拒否する")
	var second: Dictionary = run.submit(_sub_command(_on_pitch_id(home, 2), _bench_id(home, 1)))
	_expect(second["ok"] as bool and (second["id"] as int) == 2, "二件目の予約は番号2を付けて受け付ける")
	home.substitutions_used = 1
	var over: Dictionary = run.submit(_sub_command(_on_pitch_id(home, 3), _bench_id(home, 2)))
	_expect(not (over["ok"] as bool) and str(over["error"]).contains("予約を含む"), "交代済みと予約を合わせて上限を超える予約は拒否する")
	var closed: Array[Dictionary] = run.close_unapplied_reservations()
	_expect(closed.size() == 2 and (closed[0]["id"] as int) == 1 and (closed[1]["id"] as int) == 2, "中断の無い試合の終わりに、予約を番号順に理由付きで閉じる")


# {
#   責務: [_advance_to_playing: 試合を進めてプレー中の局面にします（検査の予約を窓の外で受け付けさせるため）]
#   処理: [1: 局面がプレー中になるまで刻みを送る（上限付き）; 2: 局面がプレー中なら真を返す]
#   引数: [run: 開始済みの監督の試合]
#   戻り値: [bool: プレー中の局面になったか]
#   副作用: [試合の刻みを進めます]
# }
func _advance_to_playing(run: CampaignMatchRun) -> bool:
	var steps: int = 0
	while run.phase() != MatchViewPolicy.PLAYING and run.error.is_empty() and steps < 3000:
		steps += run.advance_steps(10)
	return run.phase() == MatchViewPolicy.PLAYING


# {
#   責務: [_check_tactic_version_in_reservation: 予約した時の戦術の版を予約が持ち、古い版の予約が後の変更を黙って消さないことを検査します]
#   処理: [1: 同じ版で二件の戦術の予約を受け付ける; 2: 開始の時に一件目が受理され、二件目が版の不一致で理由付きで拒否されることを確かめる]
#   引数: []
#   戻り値: [void]
#   副作用: [検査用の試合の入力と受付口を作ります]
# }
func _check_tactic_version_in_reservation() -> void:
	var run: CampaignMatchRun = CampaignMatchRun.create(_payload(true), "tactic_version", SEED_TEXT, "home", false)
	_expect(run.error.is_empty(), "戦術の版の検査の試合を作れる: " + run.error)
	if not run.error.is_empty():
		return
	var first: Dictionary = run.submit({"kind": "TACTIC", "team": "HOME", "payload": {"command": "SET_TACTICS", "fields": {"attack_mentality": 1}}})
	var second: Dictionary = run.submit({"kind": "TACTIC", "team": "HOME", "payload": {"command": "SET_TACTICS", "fields": {"defensive_line": 1}}})
	_expect(first["ok"] as bool and second["ok"] as bool, "同じ版の戦術の予約を二件受け付ける")
	_expect(run.start(), "戦術の版の検査の試合を開始できる: " + run.error)
	var results: Array[Dictionary] = run.handover_results()
	_expect(results.size() == 2 and (results[0]["accepted"] as bool), "一件目の戦術は受理される")
	_expect(results.size() == 2 and not (results[1]["accepted"] as bool) and str(results[1]["reason"]).contains("古い更新"), "二件目は版が古いので黙って消さず、理由付きで拒否される")
	_expect(results.size() == 2 and (results[1]["id"] as int) == 2, "拒否された予約も番号で読める")


# {
#   責務: [_check_unapplied_reservations_close_at_end: 中断が来ないまま終わる予約を、理由付きの拒否の結果で閉じることを検査します]
#   処理: [1: 試合を進めてプレー中の局面にする; 2: プレー中の交代を予約して、窓の外で未適用の一覧に残ることを確かめる; 3: 閉じると理由付きの拒否で返り、二度目は空であることを確かめる]
#   引数: []
#   戻り値: [void]
#   副作用: [検査用の試合の時刻と予約の一覧を変えます]
# }
func _check_unapplied_reservations_close_at_end() -> void:
	var run: CampaignMatchRun = CampaignMatchRun.create(_payload(true), "unapplied", SEED_TEXT, "home", false)
	_expect(run.error.is_empty() and run.start(), "未適用の検査の試合を開始できる: " + run.error)
	if not run.error.is_empty():
		return
	_expect(_advance_to_playing(run), "プレー中の局面まで進める")
	var home: TeamState = run.kernel()._state.home
	var queued: Dictionary = run.submit(_sub_command(_on_pitch_id(home, 1), _bench_id(home, 0)))
	_expect(queued["ok"] as bool and (queued["applied"] as Array).is_empty(), "プレー中の交代は予約として残り、すぐには入らない")
	_expect(home.has_meta(SubstitutionGate.RESERVED_KEY), "予約のある側には予約の印が付く")
	var closed: Array[Dictionary] = run.close_unapplied_reservations()
	_expect(closed.size() == 1 and not (closed[0]["accepted"] as bool) and str(closed[0]["reason"]).contains("中断"), "中断が来ないまま終わった予約は理由付きで閉じる")
	_expect(closed.size() == 1 and (closed[0]["id"] as int) == (queued["id"] as int), "閉じた予約は番号で読める")
	_expect(run.close_unapplied_reservations().is_empty(), "閉じた予約は二度返さない")
	_expect(not home.has_meta(SubstitutionGate.RESERVED_KEY) and home.substitutions_used == 0, "閉じた予約は試合を変えず、予約の印も外れる")
