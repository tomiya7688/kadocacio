# {
#   責務: [test_match_task_rewards: 試合の課題報酬（イベントからの候補、決定論、強敵補正の統計、自クラブ限定、練習試合の係数、在庫と由来の保存、使えない重みの除外、レア度の検証）を、headlessで11件の試験として検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _catalog: 配布版のデータから読んだ課題カタログ; _case_failures: 試験ごとの失敗数]
#   補足: [GUIを使わずにSceneTreeのスクリプトとして実行します。乱数は試合IDごとのキャンペーンの流れを使うため、同じ入力なら同じ結果になります]
# }
extends SceneTree

const CAMPAIGN_SEED: int = 20240101
const OWN_TEAM: String = "own_club"
const OPPONENT_TEAM: String = "rival_club"
const STAT_SAMPLES: int = 1000

var _assertions: int = 0
var _failures: int = 0
var _catalog: TrainingTaskCatalog = null


# {
#   責務: [_initialize: カタログを読み、11件の試験を順に実行して結果を出力します]
#   処理: [1: 配布版の課題カタログを読む（失敗なら試験を止める）; 2: 試験を番号順に呼ぶ; 3: 完了の印と終了コードを出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _initialize() -> void:
	var loaded: Dictionary = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)
	_expect((loaded["ok"] as bool), "配布版のカタログが読めること: " + str(loaded["error"]))
	_catalog = loaded["catalog"] as TrainingTaskCatalog
	_run_case(1, "シュート中心の試合はfinishingの課題を作る", _test_01_shot_gives_finishing)
	_run_case(2, "奪取とタックル中心の試合はdefendingとtacklingを作る", _test_02_tackles_give_defending_and_tackling)
	_run_case(3, "セーブ中心の試合はgoalkeepingの課題を作る", _test_03_saves_give_goalkeeping)
	_run_case(4, "同じイベント列と乱数の種なら課題の列が完全に一致し、カタログの並び順に依存しない", _test_04_same_input_same_tokens)
	_run_case(5, "強い相手の試合は平均の個数とレアの割合が同格より高い（各1000回）", _test_05_strong_opponent_statistics)
	_run_case(6, "イベントが無い試合は課題を作らず、関係のない課題も作らない", _test_06_no_event_no_token)
	_run_case(7, "相手だけのイベントから自クラブの課題を作らない", _test_07_opponent_events_never_make_own_tokens)
	_run_case(8, "練習試合は係数で取得数が減り、公式順位や支持率は変わらない", _test_08_practice_factor_and_state_scope)
	_run_case(9, "在庫は個数の集計と一致し、由来を含めて保存と読込で戻る", _test_09_inventory_and_save_round_trip)
	_run_case(10, "重みが0以下か品質が有限でない候補は除き、残りが無ければ課題は0個", _test_10_unusable_weights_excluded)
	_run_case(11, "レア度は1〜3の整数だけ受け付け（2.0は可、2.5と真偽値は拒否）", _test_11_rarity_accepts_only_whole_numbers)
	print("KADOCALCIO_MATCH_TASK_REWARD_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_run_case: 一件の試験を実行し、その件の結果を出力します]
#   処理: [1: 失敗数を覚える; 2: 試験を呼ぶ; 3: 増えた失敗数で件ごとの結果を出力する]
#   引数: [number: 試験の番号; title: 試験の題; body: 試験の関数]
#   戻り値: [void: 結果を出力します]
# }
func _run_case(number: int, title: String, body: Callable) -> void:
	var before: int = _failures
	body.call()
	var case_result: String = "PASS" if _failures == before else "FAIL"
	print("MATCH_TASK_REWARD_CASE %02d %s: %s" % [number, case_result, title])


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


# {
#   責務: [_event: 試合のイベントの辞書を作ります（試合側の構造化イベントの形）]
#   処理: [1: 種類・チーム・選手を入れ、時刻と副次の選手は空、メタデータは空にする]
#   引数: [event_type: イベントの種類; team_id: チームID; player_id: 選手ID]
#   戻り値: [Dictionary: イベントの辞書]
# }
func _event(event_type: String, team_id: String, player_id: String) -> Dictionary:
	return {"event_type": event_type, "match_time": 0.0, "team_id": team_id, "player_id": player_id, "secondary_player_id": "", "metadata": {}}


# {
#   責務: [_events: 辞書の配列を型付きのイベント一覧にします]
#   処理: [1: 要素を一件ずつ型付きの配列へ写す]
#   引数: [items: 辞書の配列]
#   戻り値: [Array[Dictionary]: 型付きのイベント一覧]
# }
func _events(items: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item: Variant in items:
		result.append(item as Dictionary)
	return result


# {
#   責務: [_own_mixed_events: シュート・ゴール・奪取・タックル・セーブ・空中戦・セットプレーを含む自クラブの9件のイベントを作ります]
#   処理: [1: 自クラブの選手のイベントを種類ごとに並べる]
#   引数: []
#   戻り値: [Array[Dictionary]: 自クラブのイベント（9件）]
# }
func _own_mixed_events() -> Array[Dictionary]:
	return _events([
		_event("shot", OWN_TEAM, "p1"), _event("shot", OWN_TEAM, "p2"), _event("shot_on_target", OWN_TEAM, "p1"),
		_event("goal", OWN_TEAM, "p1"), _event("tackle", OWN_TEAM, "p3"), _event("interception", OWN_TEAM, "p4"),
		_event("save", OWN_TEAM, "p5"), _event("aerial_duel", OWN_TEAM, "p6"), _event("set_piece", OWN_TEAM, "p7"),
	])


# {
#   責務: [_match: 試合の辞書を作ります（試合IDと自クラブのID）]
#   処理: [1: 試合IDと自クラブのIDを入れる]
#   引数: [match_id: 試合ID]
#   戻り値: [Dictionary: 試合の辞書]
# }
func _match(match_id: String) -> Dictionary:
	return {"match_id": match_id, "own_team_id": OWN_TEAM}


# {
#   責務: [_context: 報酬の条件を作ります（乱数の基になる値は試験で共通）]
#   処理: [1: 公式戦か練習試合か、両チームの強さ、週を入れる]
#   引数: [official: 公式戦ならtrue; own_strength: 自クラブの強さ; opponent_strength: 相手の強さ; week: 週（0開始）]
#   戻り値: [RewardContext: 報酬の条件]
# }
func _context(official: bool, own_strength: float, opponent_strength: float, week: int = 0) -> RewardContext:
	return RewardContext.new(official, own_strength, opponent_strength, CAMPAIGN_SEED, 1, week)


# {
#   責務: [_payloads: 課題tokenの一覧を比べるための値の配列にします]
#   処理: [1: 一件ずつ全フィールドを辞書にする]
#   引数: [tokens: 課題tokenの一覧]
#   戻り値: [Array: 辞書の配列]
# }
func _payloads(tokens: Array[TrainingTaskToken]) -> Array:
	var result: Array = []
	for token: TrainingTaskToken in tokens:
		result.append({"task": String(token.task_id), "category": String(token.category), "player": token.source_player_id, "event": String(token.source_event_type), "match": token.source_match_id, "rarity": token.rarity, "week": token.earned_week})
	return result


# {
#   責務: [_sample: 同じ条件の試合を多数回作り、平均の個数とレアの割合を返します]
#   処理: [1: 試合IDを変えて指定の回数だけ報酬を作る; 2: 個数を合計し、レア度2以上の割合を数える; 3: 平均とレアの割合を返す]
#   引数: [own_strength: 自クラブの強さ; opponent_strength: 相手の強さ]
#   戻り値: [Dictionary: average（平均の個数）・rare（レア度2以上の割合）]
# }
func _sample(own_strength: float, opponent_strength: float) -> Dictionary:
	var service: MatchTaskRewardService = MatchTaskRewardService.new(_catalog)
	var events: Array[Dictionary] = _own_mixed_events()
	var context: RewardContext = _context(true, own_strength, opponent_strength)
	var total: int = 0
	var rare: int = 0
	for index: int in STAT_SAMPLES:
		var tokens: Array[TrainingTaskToken] = service.build_rewards(_match("m_stat_%d" % index), events, context)
		total += tokens.size()
		for token: TrainingTaskToken in tokens:
			if token.rarity >= 2:
				rare += 1
	var average: float = float(total) / float(STAT_SAMPLES)
	var rare_share: float = float(rare) / float(maxi(total, 1))
	return {"average": average, "rare": rare_share}


# {
#   責務: [_test_01_shot_gives_finishing: シュートだけの試合から、finishingの課題と正しい由来が出ることを確かめます]
#   処理: [1: シュート4件の自クラブの試合を作る; 2: 報酬を作る; 3: 個数が1以上で、全てfinishingか、由来（選手・イベント・試合・週）が入力どおりか確かめる; 4: 配布版のカタログが候補を出すことを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_01_shot_gives_finishing() -> void:
	var service: MatchTaskRewardService = MatchTaskRewardService.new(_catalog)
	var shots: Array[Dictionary] = _events([_event("shot", OWN_TEAM, "p9"), _event("shot", OWN_TEAM, "p9"), _event("shot", OWN_TEAM, "p9"), _event("shot", OWN_TEAM, "p9")])
	var tokens: Array[TrainingTaskToken] = service.build_rewards(_match("m_shot"), shots, _context(true, 50.0, 50.0, 2))
	_expect(tokens.size() == 3, "同格の公式戦はシュート4件から3件取得する: %d" % tokens.size())
	for token: TrainingTaskToken in tokens:
		_expect(token.category == &"finishing", "シュートの課題はfinishingだけ: " + String(token.category))
		_expect(token.source_player_id == "p9" and token.source_event_type == &"shot", "由来の選手とイベントが入力どおり")
		_expect(token.source_match_id == "m_shot" and token.earned_week == 2, "由来の試合と取得した週が入力どおり")
	_expect(_catalog.entries_for_event(&"shot").size() == 1, "シュートを候補にする課題はカタログに1件")


# {
#   責務: [_test_02_tackles_give_defending_and_tackling: 奪取とタックルの試合から、defendingとtacklingの課題だけが出ることを確かめます]
#   処理: [1: 奪取とタックルの試合を20件作る; 2: 作った課題のカテゴリを集める; 3: defendingとtackling以外が無いこと、両方出ることを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_02_tackles_give_defending_and_tackling() -> void:
	var service: MatchTaskRewardService = MatchTaskRewardService.new(_catalog)
	var events: Array[Dictionary] = _events([_event("tackle", OWN_TEAM, "p3"), _event("tackle", OWN_TEAM, "p3"), _event("tackle", OWN_TEAM, "p3"), _event("interception", OWN_TEAM, "p4"), _event("interception", OWN_TEAM, "p4")])
	var seen: Dictionary = {}
	for index: int in 20:
		for token: TrainingTaskToken in service.build_rewards(_match("m_tackle_%d" % index), events, _context(true, 50.0, 50.0)):
			seen[String(token.category)] = true
	_expect(seen.has("tackling") and seen.has("defending"), "奪取とタックルからdefendingとtackling: " + str(seen.keys()))
	_expect(seen.size() == 2, "それ以外のカテゴリは出ない: " + str(seen.keys()))


# {
#   責務: [_test_03_saves_give_goalkeeping: セーブ中心の試合から、goalkeepingの課題だけが出ることを確かめます]
#   処理: [1: セーブ4件の試合を20件作る; 2: 全ての課題のカテゴリがgoalkeepingか確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_03_saves_give_goalkeeping() -> void:
	var service: MatchTaskRewardService = MatchTaskRewardService.new(_catalog)
	var events: Array[Dictionary] = _events([_event("save", OWN_TEAM, "p5"), _event("save", OWN_TEAM, "p5"), _event("save", OWN_TEAM, "p5"), _event("save", OWN_TEAM, "p5")])
	var count: int = 0
	for index: int in 20:
		for token: TrainingTaskToken in service.build_rewards(_match("m_save_%d" % index), events, _context(true, 50.0, 50.0)):
			count += 1
			_expect(token.category == &"goalkeeping", "セーブの課題はgoalkeepingだけ: " + String(token.category))
	_expect(count > 0, "セーブから課題が出る")


# {
#   責務: [_test_04_same_input_same_tokens: 同じ入力で結果が完全に一致し、カタログの項目の並び順を変えても一致することを確かめます]
#   処理: [1: 同じ入力で2回作って比べる; 2: 項目の順を逆にしたカタログを作り、同じ結果になるか比べる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_04_same_input_same_tokens() -> void:
	var service: MatchTaskRewardService = MatchTaskRewardService.new(_catalog)
	var events: Array[Dictionary] = _own_mixed_events()
	var first: Array = _payloads(service.build_rewards(_match("m_same"), events, _context(true, 50.0, 75.0)))
	var second: Array = _payloads(service.build_rewards(_match("m_same"), events, _context(true, 50.0, 75.0)))
	_expect(not first.is_empty() and first == second, "同じ入力なら同じ課題の列")
	var text: String = FileAccess.get_file_as_string(TrainingTaskCatalog.DEFAULT_PATH)
	var data: Dictionary = JSON.parse_string(text) as Dictionary
	var tasks: Array = (data["tasks"] as Array).duplicate()
	tasks.reverse()
	data["tasks"] = tasks
	var reversed: Dictionary = TrainingTaskCatalog.parse(JSON.stringify(data))
	_expect((reversed["ok"] as bool), "並べ替えたカタログも読めること")
	var reversed_service: MatchTaskRewardService = MatchTaskRewardService.new(reversed["catalog"] as TrainingTaskCatalog)
	var third: Array = _payloads(reversed_service.build_rewards(_match("m_same"), events, _context(true, 50.0, 75.0)))
	_expect(first == third, "カタログの並び順に結果が依存しない")


# {
#   責務: [_test_05_strong_opponent_statistics: 同格と格上の各1000回で、平均の個数とレアの割合を比べます]
#   処理: [1: 同格（1.0）の試合を1000回作る; 2: 格上（相手1.5倍）の試合を1000回作る; 3: 格上の平均個数と、レアの割合が同格より高いことを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_05_strong_opponent_statistics() -> void:
	var even: Dictionary = _sample(50.0, 50.0)
	var strong: Dictionary = _sample(50.0, 75.0)
	print("  stats: 同格 average=%.3f rare=%.3f / 格上 average=%.3f rare=%.3f (各%d回)" % [(even["average"] as float), (even["rare"] as float), (strong["average"] as float), (strong["rare"] as float), STAT_SAMPLES])
	_expect((strong["average"] as float) > (even["average"] as float), "格上の平均個数が同格より多い")
	_expect((strong["rare"] as float) > (even["rare"] as float), "格上のレアの割合が同格より高い")


# {
#   責務: [_test_06_no_event_no_token: イベントが無い試合や関係のない試合は課題を作らないことを確かめます]
#   処理: [1: 空のイベント一覧で作る; 2: 候補にならない種類と選手の無いイベントで作る; 3: どちらも空であることを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_06_no_event_no_token() -> void:
	var service: MatchTaskRewardService = MatchTaskRewardService.new(_catalog)
	var empty: Array[Dictionary] = []
	_expect(service.build_rewards(_match("m_none"), empty, _context(true, 50.0, 50.0)).is_empty(), "イベントが無ければ0件")
	var unrelated: Array[Dictionary] = _events([_event("kickoff", OWN_TEAM, "p1"), _event("shot", OWN_TEAM, "")])
	_expect(service.build_rewards(_match("m_unrelated"), unrelated, _context(true, 50.0, 50.0)).is_empty(), "候補にならない種類と選手の無いイベントでは0件")
	_expect(service.build_rewards({"match_id": "", "own_team_id": OWN_TEAM}, _own_mixed_events(), _context(true, 50.0, 50.0)).is_empty(), "試合IDが空なら0件")


# {
#   責務: [_test_07_opponent_events_never_make_own_tokens: 相手のイベントだけからは課題が出ず、混ざっても相手の選手は由来にならないことを確かめます]
#   処理: [1: 相手だけのイベントで作り0件を確かめる; 2: 自クラブのイベントに相手の選手のイベントを混ぜて20件作る; 3: 由来の選手に相手の選手が一度も無いことを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_07_opponent_events_never_make_own_tokens() -> void:
	var service: MatchTaskRewardService = MatchTaskRewardService.new(_catalog)
	var only_rival: Array[Dictionary] = _events([_event("shot", OPPONENT_TEAM, "r1"), _event("goal", OPPONENT_TEAM, "r1"), _event("save", OPPONENT_TEAM, "r2")])
	_expect(service.build_rewards(_match("m_rival_only"), only_rival, _context(true, 50.0, 50.0)).is_empty(), "相手だけのイベントからは0件")
	var mixed: Array[Dictionary] = _own_mixed_events()
	for item: Dictionary in only_rival:
		mixed.append(item)
	var rival_source: int = 0
	for index: int in 20:
		for token: TrainingTaskToken in service.build_rewards(_match("m_mixed_%d" % index), mixed, _context(true, 50.0, 50.0)):
			if token.source_player_id.begins_with("r"):
				rival_source += 1
	_expect(rival_source == 0, "相手の選手が由来の課題は%d件" % rival_source)


# {
#   責務: [_test_08_practice_factor_and_state_scope: 練習試合の取得数が公式戦より少なく、報酬の適用が公式順位や支持率を変えないことを確かめます]
#   処理: [1: 同じ9件のイベントで公式戦と練習試合を20回ずつ作り、個数を比べる; 2: 状態の課題以外の項目が適用前後で同じか比べる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_08_practice_factor_and_state_scope() -> void:
	var service: MatchTaskRewardService = MatchTaskRewardService.new(_catalog)
	var events: Array[Dictionary] = _own_mixed_events()
	var official_ok: bool = true
	var practice_ok: bool = true
	for index: int in 20:
		if service.build_rewards(_match("m_off_%d" % index), events, _context(true, 50.0, 50.0)).size() != 3:
			official_ok = false
		# 練習試合は 3×0.8=2.4 を確率的に丸めるため、2件か3件になり、平均は2.4に近くなります。
		var practice_count: int = service.build_rewards(_match("m_prac_%d" % index), events, _context(false, 50.0, 50.0)).size()
		if practice_count != 2 and practice_count != 3:
			practice_ok = false
	_expect(official_ok, "同格の公式戦は毎回3件")
	_expect(practice_ok, "同格の練習試合は毎回2件か3件（3×0.8=2.4を確率的に丸めた数）")
	var state: CampaignState = _state()
	state.club_state = {"support_rate": 0.55, "official_rank": 3}
	var before: Dictionary = CampaignSaveCodec.encode(state)
	var rewards: Array[TrainingTaskToken] = service.build_rewards(_match("m_prac_state"), events, _context(false, 50.0, 50.0))
	service.apply_rewards(state, rewards)
	var after: Dictionary = CampaignSaveCodec.encode(state)
	for key: String in ["training_inventory", "training_tokens"]:
		before.erase(key)
		after.erase(key)
	_expect(JSON.stringify(before) == JSON.stringify(after), "課題の在庫と由来以外（順位・支持率・週）は変わらない")


# {
#   責務: [_test_09_inventory_and_save_round_trip: 在庫が由来つきの課題の個数と一致し、保存して読むと整数と由来が戻ることを確かめます]
#   処理: [1: 3試合の報酬を作って適用する; 2: 在庫の個数を課題ごとに数えて比べる; 3: 保存の辞書をJSONにして読み直し、課題の一覧と在庫が一致し、整数の型が戻ることを確かめる; 4: 課題の項目の無い古い保存を空として読めることを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_09_inventory_and_save_round_trip() -> void:
	var service: MatchTaskRewardService = MatchTaskRewardService.new(_catalog)
	var state: CampaignState = _state()
	for index: int in 3:
		var rewards: Array[TrainingTaskToken] = service.build_rewards(_match("m_inv_%d" % index), _own_mixed_events(), _context(true, 50.0, 75.0, index))
		service.apply_rewards(state, rewards)
	_expect(state.training_tokens.size() > 0, "適用後に由来つきの課題が入る")
	var counted: Dictionary = {}
	for token: TrainingTaskToken in state.training_tokens:
		counted[token.task_id] = (counted.get(token.task_id, 0) as int) + 1
	var inventory_matches: bool = state.training_inventory.size() == counted.size()
	for task_id: StringName in counted:
		inventory_matches = inventory_matches and (state.training_inventory.get(task_id, -1) as int) == (counted[task_id] as int)
	_expect(inventory_matches, "在庫の個数が由来つきの課題の数と一致する")
	var text: String = JSON.stringify(CampaignSaveCodec.encode(state))
	var decoded: Dictionary = CampaignSaveCodec.decode(JSON.parse_string(text))
	_expect((decoded["ok"] as bool), "保存した状態を読める: " + str(decoded["error"]))
	if (decoded["ok"] as bool):
		var loaded: CampaignState = decoded["state"] as CampaignState
		_expect(_payloads(loaded.training_tokens) == _payloads(state.training_tokens), "由来つきの課題の一覧が保存と読込で戻る")
		_expect(loaded.training_inventory == state.training_inventory, "在庫が保存と読込で戻る")
		_expect(typeof(loaded.training_tokens[0].rarity) == TYPE_INT and typeof(loaded.training_tokens[0].earned_week) == TYPE_INT, "レア度と週は整数で戻る")
	var legacy: Dictionary = CampaignSaveCodec.encode(_state())
	legacy.erase("training_tokens")
	var legacy_decoded: Dictionary = CampaignSaveCodec.decode(JSON.parse_string(JSON.stringify(legacy)))
	_expect((legacy_decoded["ok"] as bool) and (legacy_decoded["state"] as CampaignState).training_tokens.is_empty(), "課題の項目が無い保存は空として読む")


# {
#   責務: [_test_10_unusable_weights_excluded: 重みが0以下か品質が有限でない候補を抽選から除き、残りが無ければ課題は0個になることを確かめます]
#   処理: [1: 品質がNaNのシュートだけの試合は0個にする; 2: 品質0のシュートだけの試合は0個にする; 3: NaNのシュートと正常な奪取の試合は、奪取の課題だけが出ることを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_10_unusable_weights_excluded() -> void:
	var service: MatchTaskRewardService = MatchTaskRewardService.new(_catalog)
	var nan_event: Dictionary = _event("shot", OWN_TEAM, "p1")
	nan_event["metadata"] = {"quality": NAN}
	var zero_event: Dictionary = _event("shot", OWN_TEAM, "p2")
	zero_event["metadata"] = {"quality": 0.0}
	var nan_tokens: Array[TrainingTaskToken] = service.build_rewards(_match("m_nan"), _events([nan_event]), _context(true, 50.0, 50.0))
	_expect(nan_tokens.is_empty(), "品質が有限でない候補は除かれ、課題は0個")
	var zero_tokens: Array[TrainingTaskToken] = service.build_rewards(_match("m_zero"), _events([zero_event]), _context(true, 50.0, 50.0))
	_expect(zero_tokens.is_empty(), "重みが0以下の候補は除かれ、課題は0個")
	var mixed: Array[Dictionary] = _events([nan_event, _event("tackle", OWN_TEAM, "p3")])
	var mixed_tokens: Array[TrainingTaskToken] = service.build_rewards(_match("m_mixed"), mixed, _context(true, 50.0, 50.0))
	_expect(not mixed_tokens.is_empty(), "除かれた候補の他に使える候補があれば課題が出る")
	var only_tackling: bool = true
	for token: TrainingTaskToken in mixed_tokens:
		only_tackling = only_tackling and token.category == &"tackling"
	_expect(only_tackling, "除かれたシュートの候補からは課題を作らない")


# {
#   責務: [_test_11_rarity_accepts_only_whole_numbers: カタログのレア度は1〜3の整数だけ受け付け、2.0は可・2.5と真偽値と文字列は拒否することを確かめます]
#   処理: [1: 受け付ける値（1・3・2.0）で読めることを確かめる; 2: 拒否する値（2.5・true・0・4・文字列）で失敗することを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _test_11_rarity_accepts_only_whole_numbers() -> void:
	var template: String = '{"tasks": [{"id": "t_rarity", "category": "passing", "event_types": ["pass"], "weight": 1.0, "rarity": %s}]}'
	for accepted: String in ["1", "3", "2.0"]:
		var result: Dictionary = TrainingTaskCatalog.parse(template % accepted)
		_expect((result["ok"] as bool), "the rarity " + accepted + " is accepted: " + str(result["error"]))
		if (result["ok"] as bool):
			var entries: Array[TrainingTaskEntry] = (result["catalog"] as TrainingTaskCatalog).entries()
			_expect(entries[0].rarity == int(accepted.to_float()), "the rarity " + accepted + " is read as an integer")
	for refused: String in ["2.5", "true", "0", "4", "\"2\""]:
		_expect(not (TrainingTaskCatalog.parse(template % refused)["ok"] as bool), "the rarity " + refused + " is refused")


# {
#   責務: [_state: 試験用のキャンペーンの状態を作ります]
#   処理: [1: 保存できる最小の値を入れる]
#   引数: []
#   戻り値: [CampaignState: 第1季第0週の状態]
# }
func _state() -> CampaignState:
	var state: CampaignState = CampaignState.new()
	state.campaign_id = "camp_reward_test"
	state.seed = CAMPAIGN_SEED
	state.season = 1
	state.week_index = 0
	state.club_id = OWN_TEAM
	state.competition_state_id = "league_main"
	return state
