# {
#   責務: [match_action_tests: 実際の1試合を最後まで計算し、構造化された出来事の記録（種類・件数・得点との一致・同じ種での一致・試合の結果への無影響・課題への接続）をheadlessで検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _catalog: 配布版の課題カタログ]
#   補足: [1試合の計算を3回（記録あり2回・記録なし1回）行うため、実行には数分かかります。乱数の種は試合IDと名前から決まるため、同じ入力は同じ結果になります]
# }
extends SceneTree

const MULTIPLIER: float = 1.0
const CAMPAIGN_SEED: int = 20260101

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 記録の試験を一度だけ実行する関数を、次のフレームで呼びます]
#   処理: [1: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void: 試験の実行を予約します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 2チームを選び、1試合を記録ありで計算して検査を行い、完了の印と終了コードを出します]
#   処理: [1: チームを2つ選ぶ（足りなければ失敗）; 2: 記録ありで1試合を計算する; 3: 記録の件数・得点・時刻・チームIDを確かめる; 4: 同じ種で再計算して記録が一致することと、記録なしの結果と一致することを確かめる; 5: 記録から課題の報酬が出て同じ入力で一致することを確かめる; 6: 完了の印と終了コードを出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	var teams: Array = AiEvaluatorTeams.team_choices()
	_expect(teams.size() >= 2, "2チーム以上が必要です: %d" % teams.size())
	if teams.size() >= 2:
		_check_match(teams[0] as Dictionary, teams[1] as Dictionary)
		_check_pass_rules(teams[0] as Dictionary, teams[1] as Dictionary)
		_check_play_cuts(teams[0] as Dictionary, teams[1] as Dictionary)
		_check_player_id_keys(teams[0] as Dictionary, teams[1] as Dictionary)
	print("KADOCALCIO_MATCH_ACTION_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_match: 2チームの1試合を記録ありで計算し、記録の内容と試合の結果への無影響を検査します]
#   処理: [1: 試合の入力（ID・チーム）を作る; 2: 記録ありで試合を計算する; 3: 出来事の種類の件数を数える; 4: 得点の記録数・時刻・チームID・選手IDを確かめる; 5: 同じ種で記録なし・記録ありを計算して結果が一致するか確かめる; 6: 記録が同じ種で完全に一致するか確かめる; 7: 課題の報酬を作る]
#   引数: [home: ホームの選択データ; away: アウェイの選択データ]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_match(home: Dictionary, away: Dictionary) -> void:
	var home_id: String = str(home.get("id", "HOME"))
	var away_id: String = str(away.get("id", "AWAY"))
	var fixture: Dictionary = {"id": "fx_action_test", "year": 1, "day": 1, "home_id": home_id, "away_id": away_id, "played": false}
	var step_limit: int = LeagueMatchSimulator.DEFAULT_STEP_LIMIT
	var recorded: Dictionary = LeagueMatchSimulator.play_match(fixture, home, away, step_limit, MULTIPLIER, Callable(), true)
	_expect(str(recorded.get("finish_reason", "")) == "fulltime", "1試合を最後まで計算する: " + str(recorded.get("finish_reason", "")))
	_expect(recorded.get("match_actions") is Array, "記録ありの結果に match_actions が入る")
	var actions: Array = recorded.get("match_actions", []) as Array
	var counts: Dictionary = {}
	var bad_team: int = 0
	var bad_time: int = 0
	var game_time: float = recorded.get("game_time", 0.0) as float
	var distance_sum: float = 0.0
	var stamina_count: int = 0
	var stamina_moved: int = 0
	var shots_without_player: int = 0
	for item: Variant in actions:
		var event: Dictionary = item as Dictionary
		var kind: String = str(event.get("event_type", ""))
		counts[kind] = (counts.get(kind, 0) as int) + 1
		if not [home_id, away_id].has(str(event.get("team_id", ""))):
			bad_team += 1
		var moment: float = event.get("match_time", 0.0) as float
		if moment < 0.0 or moment > game_time + 1.0:
			bad_time += 1
		if kind == "shot" and str(event.get("player_id", "")).is_empty():
			shots_without_player += 1
		if kind == "stamina":
			stamina_count += 1
			var distance: float = (event.get("metadata", {}) as Dictionary).get("distance", 0.0) as float
			distance_sum += distance
			if distance > 0.0:
				stamina_moved += 1
	print("  counts: %s pass_sent_total: %d" % [str(counts), recorded.get("pass_sent_total", -1) as int])
	print("  stamina: %d players, mean distance %.1f" % [stamina_count, distance_sum / float(maxi(stamina_count, 1))])
	var goals: int = counts.get("goal", 0) as int
	var score: int = (recorded.get("home_score", 0) as int) + (recorded.get("away_score", 0) as int)
	_expect(goals == score, "得点の記録の数がスコアと一致する: 記録%d・スコア%d" % [goals, score])
	_expect(bad_team == 0, "全ての出来事のチームは両チームのどちらかのID: %d件の違い" % bad_team)
	_expect(bad_time == 0, "出来事の時刻は試合時間の中にある: %d件の違い" % bad_time)
	_expect(shots_without_player == 0, "シュートの記録は必ず選手IDを持つ")
	for kind: String in ["shot", "pass_completed", "possession", "stamina"]:
		_expect((counts.get(kind, 0) as int) > 0, "一試合に %s の記録が出る" % kind)
	_expect(stamina_count >= 20 and stamina_moved == stamina_count, "出場した選手ごとに体力の記録が1件ずつ入り、走行距離は全員0より大きい")
	_expect(actions.size() < MatchActionLog.MAX_EVENTS, "記録の件数は上限より少ない: %d" % actions.size())
	var pass_total: int = recorded.get("pass_sent_total", -1) as int
	var passes_recorded: int = counts.get("pass_completed", 0) as int
	_expect(pass_total > 0 and passes_recorded <= pass_total, "成功のパスの記録は蹴ったパスの総数以下: 記録%d・蹴った%d" % [passes_recorded, pass_total])
	var plain: Dictionary = LeagueMatchSimulator.play_match(fixture, home, away, step_limit, MULTIPLIER, Callable(), false)
	_expect(not plain.has("match_actions"), "記録を頼まなければ match_actions は入らない")
	var stripped: Dictionary = recorded.duplicate(true)
	stripped.erase("match_actions")
	stripped.erase("pass_sent_total")
	_expect(JSON.stringify(stripped) == JSON.stringify(plain), "記録の有無で試合の結果（得点・統計・刻み数）が変わらない")
	var again: Dictionary = LeagueMatchSimulator.play_match(fixture, home, away, step_limit, MULTIPLIER, Callable(), true)
	_expect(JSON.stringify(again.get("match_actions", [])) == JSON.stringify(actions), "同じ種なら記録が完全に一致する")
	_check_rewards(fixture, home_id, actions)


# {
#   責務: [_check_pass_rules: 届くのを待つパスの決着（届く・相手に取られる・本人が持ち直す・ワンタッチの中継・プレーが切れる）を、手で作った球の状態で検査します]
#   処理: [1: 2チームの実際の選手で試合状態を組む; 2: 記録を付けた場合の5通りと、記録が無い場合の無害さを順に検査する]
#   引数: [home: ホームの選択データ; away: アウェイの選択データ]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_pass_rules(home: Dictionary, away: Dictionary) -> void:
	var rng: ObservedMatchRandom = ObservedMatchRandom.new()
	var state: MatchState = MatchState.new()
	state.home = TeamState.new(home, "HOME", 1, rng)
	state.away = TeamState.new(away, "AWAY", -1, rng)
	var passer: PlayerState = state.home.players[0]
	var mate: PlayerState = state.home.players[1]
	var third: PlayerState = state.home.players[2]
	var rival: PlayerState = state.away.players[0]
	var home_team: TeamState = state.home
	var log: MatchActionLog = _fresh_log(state)
	# 1. 味方に届く
	_reset_ball(state)
	MatchActionRecorder.begin_pass(state, home_team, passer, "CLEAN")
	state.ball.owner = mate
	MatchActionRecorder.observe_step(state)
	var passes: Array = _passes(log)
	_expect(passes.size() == 1 and str(passes[0]["secondary_player_id"]) == MatchActionRecorder._player_id(mate), "味方に届いたら pass_completed を1件、受けた選手を副次にして記録する")
	# 2. 相手に取られる（記録しない）
	log = _fresh_log(state)
	_reset_ball(state)
	MatchActionRecorder.begin_pass(state, home_team, passer, "CLEAN")
	state.ball.owner = rival
	MatchActionRecorder.observe_step(state)
	_expect(_passes(log).is_empty(), "相手に取られたパスは記録しない")
	# 3. 本人が持ち直す（記録しない）
	log = _fresh_log(state)
	_reset_ball(state)
	MatchActionRecorder.begin_pass(state, home_team, passer, "CLEAN")
	state.ball.owner = passer
	MatchActionRecorder.observe_step(state)
	_expect(_passes(log).is_empty(), "蹴った本人が持ち直したパスは記録しない")
	# 4. ワンタッチの中継（同じ刻みで受けてすぐ次を出す）
	log = _fresh_log(state)
	_reset_ball(state)
	MatchActionRecorder.begin_pass(state, home_team, passer, "CLEAN")
	state.ball.owner = mate
	MatchActionRecorder.begin_pass(state, home_team, mate, "CLEAN")
	state.ball.owner = third
	MatchActionRecorder.observe_step(state)
	passes = _passes(log)
	_expect(passes.size() == 2 and str(passes[0]["player_id"]) == MatchActionRecorder._player_id(passer) and str(passes[0]["secondary_player_id"]) == MatchActionRecorder._player_id(mate) and str(passes[1]["player_id"]) == MatchActionRecorder._player_id(mate) and str(passes[1]["secondary_player_id"]) == MatchActionRecorder._player_id(third), "ワンタッチの中継は前の受け手を決着させ、両方のパスを記録する")
	# 5. プレーが切れる（届く前に切れたら記録しない。届いた後に切れたら記録する）
	log = _fresh_log(state)
	_reset_ball(state)
	MatchActionRecorder.begin_pass(state, home_team, passer, "CLEAN")
	MatchActionRecorder.end_play(state)
	state.ball.owner = mate
	MatchActionRecorder.observe_step(state)
	_expect(_passes(log).is_empty(), "届く前にプレーが切れたパスは記録せず、後から受けた選手も決着させない")
	log = _fresh_log(state)
	_reset_ball(state)
	MatchActionRecorder.begin_pass(state, home_team, passer, "CLEAN")
	state.ball.owner = mate
	MatchActionRecorder.end_play(state)
	_expect(_passes(log).size() == 1, "届いた後にプレーが切れた時は、先に決着させてから記録する")
	# 記録が無い時は何もしない
	state.ball.owner = null
	MatchActionRecorder.attach(state, null)
	MatchActionRecorder.begin_pass(state, home_team, passer, "CLEAN")
	state.ball.owner = mate
	MatchActionRecorder.observe_step(state)
	_expect(MatchActionRecorder.log_of(state) == null, "記録が無い時は待ちも記録も作らない")
	_reset_ball(state)


# {
#   責務: [_check_play_cuts: プレーが切れた時の扱い（スローインの再開で待ちのパスが成功に数えられないこと、切れ目をまたいで保持が続かないこと）を検査します]
#   処理: [1: 2チームの実際の選手で試合状態を組む; 2: 届くのを待つパスを置いてからスローインを始め、再開で味方が触れても pass_completed が付かないことを確かめる; 3: 保持の区間を切れ目で区切り、保持の秒数が切れ目をまたがないことを確かめる]
#   引数: [home: ホームの選択データ; away: アウェイの選択データ]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_play_cuts(home: Dictionary, away: Dictionary) -> void:
	var rng: ObservedMatchRandom = ObservedMatchRandom.new()
	var state: MatchState = MatchState.new()
	state.home = TeamState.new(home, "HOME", 1, rng)
	state.away = TeamState.new(away, "AWAY", -1, rng)
	var passer: PlayerState = state.home.players[0]
	var mate: PlayerState = state.home.players[1]
	var rival: PlayerState = state.away.players[0]
	var log: MatchActionLog = _fresh_log(state)
	# 1. スローインの再開: 外へ出る前に蹴ったパスは、再開した味方が触れても届いたことにしない
	_reset_ball(state)
	MatchActionRecorder.begin_pass(state, state.home, passer, "CLEAN")
	state.ball.position.set_values(-1000.0, 0.0, 0.0)
	ThrowInSystem.start_throw_in(state, rng)
	state.ball.owner = null
	state.ball.last_touch = mate
	state.ball.owner = mate
	MatchActionRecorder.observe_step(state)
	_expect(_passes(log).is_empty(), "スローインの再開で味方が触れても、切れる前のパスは pass_completed にならない")
	# 2. 切れ目をまたいで保持が続かない: 0秒から5秒まで保持し、切れ目で閉じ、6秒から14秒まで保持する
	log = _fresh_log(state)
	_reset_ball(state)
	state.ball.position.set_values(0.0, 0.0, 0.0)
	state.clock.game_time = 0.0
	state.ball.owner = passer
	MatchActionRecorder.observe_step(state)
	state.clock.game_time = 5.0
	MatchActionRecorder.end_play(state)
	state.clock.game_time = 6.0
	state.ball.owner = mate
	MatchActionRecorder.observe_step(state)
	state.clock.game_time = 14.0
	state.ball.owner = rival
	MatchActionRecorder.observe_step(state)
	var holds: Array = []
	for event: Dictionary in log.to_array():
		if event["event_type"] == "possession" and str(event["metadata"]["kind"]) == "hold":
			holds.append(event)
	_expect(holds.size() == 1 and absf((holds[0]["metadata"]["duration"] as float) - 8.0) < 0.001, "切れ目で保持の区間を閉じ、次の保持は切れ目の後から数える（保持の秒数は8秒）: 件数%d" % holds.size())
	MatchActionRecorder.attach(state, null)
	_reset_ball(state)


# {
#   責務: [_check_player_id_keys: 記録の選手IDが「ID」だけ・「選手ID」だけのデータの両方で選手のIDになり、どちらも無い時だけ背番号になることを検査します]
#   処理: [1: 2チームの実際の選手で試合状態を組む; 2: 三通りの定義（「ID」だけ・「選手ID」だけ・無い）の選手で、パスの記録の選手IDと副次の選手IDを確かめる]
#   引数: [home: ホームの選択データ; away: アウェイの選択データ]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_player_id_keys(home: Dictionary, away: Dictionary) -> void:
	var rng: ObservedMatchRandom = ObservedMatchRandom.new()
	var state: MatchState = MatchState.new()
	state.home = TeamState.new(home, "HOME", 1, rng)
	state.away = TeamState.new(away, "AWAY", -1, rng)
	var passer: PlayerState = state.home.players[0]
	var mate: PlayerState = state.home.players[1]
	var cases: Array = [
		{"name": "ID", "passer": {"ID": "id-only-a"}, "mate": {"ID": "id-only-b"}, "expect": ["id-only-a", "id-only-b"]},
		{"name": "選手ID", "passer": {"選手ID": "jp-only-a"}, "mate": {"選手ID": "jp-only-b"}, "expect": ["jp-only-a", "jp-only-b"]},
		{"name": "無し", "passer": {}, "mate": {}, "expect": [str(passer.definition.number), str(mate.definition.number)]},
	]
	for case: Dictionary in cases:
		passer.definition.raw = (case["passer"] as Dictionary).duplicate()
		mate.definition.raw = (case["mate"] as Dictionary).duplicate()
		var log: MatchActionLog = _fresh_log(state)
		_reset_ball(state)
		MatchActionRecorder.begin_pass(state, state.home, passer, "CLEAN")
		state.ball.owner = mate
		MatchActionRecorder.observe_step(state)
		var passes: Array = _passes(log)
		var expect: Array = case["expect"] as Array
		_expect(passes.size() == 1 and str(passes[0]["player_id"]) == str(expect[0]) and str(passes[0]["secondary_player_id"]) == str(expect[1]), "定義が「%s」の時、記録の選手IDは選手のID（無ければ背番号）になる" % str(case["name"]))
	MatchActionRecorder.attach(state, null)
	_reset_ball(state)


# {
#   責務: [_fresh_log: 試合状態に空の記録を付けて返します]
#   処理: [1: 空の記録を作る; 2: 試合状態へ付ける]
#   引数: [state: 試合状態]
#   戻り値: [MatchActionLog: 付けた記録]
# }
func _fresh_log(state: MatchState) -> MatchActionLog:
	var log: MatchActionLog = MatchActionLog.new()
	MatchActionRecorder.attach(state, log)
	return log


# {
#   責務: [_reset_ball: 球の保持者と最終接触者を空にします]
#   処理: [1: 保持者と最終接触者をnullにする]
#   引数: [state: 試合状態]
#   戻り値: [void: 球の状態を変えます]
# }
func _reset_ball(state: MatchState) -> void:
	state.ball.owner = null
	state.ball.last_touch = null


# {
#   責務: [_passes: 記録の中の pass_completed だけを発生順に返します]
#   処理: [1: 出来事の辞書を順に見て、種類が pass_completed のものを集める]
#   引数: [log: 記録]
#   戻り値: [Array: pass_completed の辞書の配列]
# }
func _passes(log: MatchActionLog) -> Array:
	var result: Array = []
	for event: Dictionary in log.to_array():
		if event["event_type"] == "pass_completed":
			result.append(event)
	return result


# {
#   責務: [_check_rewards: 実際の試合の記録から課題の報酬を作り、同じ入力で同じ結果になり、自クラブの出来事だけから作られることを確かめます]
#   処理: [1: 配布版の課題カタログを読む; 2: 記録を自クラブの出来事の一覧にする; 3: 報酬を2回作って一致を確かめる; 4: 課題が1件以上出ることを確かめる]
#   引数: [fixture: 試合の辞書（IDを使う）; own_id: 自クラブのチームID; actions: 記録の辞書の配列]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_rewards(fixture: Dictionary, own_id: String, actions: Array) -> void:
	var loaded: Dictionary = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)
	_expect(loaded["ok"] as bool, "配布版の課題カタログが読める: " + str(loaded["error"]))
	if not (loaded["ok"] as bool):
		return
	var service: MatchTaskRewardService = MatchTaskRewardService.new(loaded["catalog"] as TrainingTaskCatalog)
	var events: Array[Dictionary] = []
	for item: Variant in actions:
		events.append(item as Dictionary)
	var context: RewardContext = RewardContext.new(true, 50.0, 50.0, CAMPAIGN_SEED, 1, 0)
	var match_info: Dictionary = {"match_id": str(fixture.get("id", "")), "own_team_id": own_id}
	var first: Array[TrainingTaskToken] = service.build_rewards(match_info, events, context)
	var second: Array[TrainingTaskToken] = service.build_rewards(match_info, events, context)
	_expect(first.size() > 0, "実際の試合の記録から課題が1件以上出る: %d" % first.size())
	_expect(_payloads(first) == _payloads(second), "同じ記録と種から課題の列が完全に一致する")


# {
#   責務: [_payloads: 課題の一覧を比べるための値の配列にします]
#   処理: [1: 各課題の主要項目を辞書にして並べる]
#   引数: [tokens: 課題の一覧]
#   戻り値: [Array: 辞書の配列]
# }
func _payloads(tokens: Array[TrainingTaskToken]) -> Array:
	var result: Array = []
	for token: TrainingTaskToken in tokens:
		result.append({"task": String(token.task_id), "player": token.source_player_id, "event": String(token.source_event_type), "week": token.earned_week})
	return result


# {
#   責務: [_expect: 一つの条件を数え、満たされなければ失敗として記録します]
#   処理: [1: 検査数を1増やす; 2: 条件が偽なら失敗数を増やし、内容を出力する]
#   引数: [condition: 満たすべき条件; detail: 失敗時に示す内容]
#   戻り値: [void: 失敗の記録だけを行います]
# }
func _expect(condition: bool, detail: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("  assertion failed: " + detail)
