extends SceneTree

# {
#   責務: [test_practice_balance: 練習試合の育成材料と疲労・怪我の釣り合いを、CampaignService.advance_week を実際に呼んで12週分測り、完了の印と終了コードを出します（#168）]
#   フィールド: [WEEKS: 測る週の数; SEEDS: 種の数（怪我の平均に使う）; OFFICIAL_WEEKS: 公式戦のある週; SCENARIOS: 比べる進み方; CAMPAIGN_ID・CAMPAIGN_SEED・LEAGUE_NAME: 試験用のキャンペーンの識別]
#   副作用: [ファイルを書きません。標準出力に比較の表を出し、完了の印と終了コードを出します]
#   補足: [公式戦の日程は試験の中で作ります（週の区切りは日の7日ごと）。配布版の階層は無いため、全チームを同じ階層（2）として扱います。疲労の下げ幅は既存の係数を使い、係数は変えません]
# }
const CAMPAIGN_ID: String = "camp_practice_balance"
const CAMPAIGN_SEED: int = 770011
const LEAGUE_NAME: String = "league_main"
const WEEKS: int = 12
const SEEDS_DEFAULT: int = 10
const TIER: int = 2
const OFFICIAL_WEEKS: Array[int] = [0, 1, 3, 4, 6, 7, 9, 10]
const SCENARIOS_DEFAULT: Array[String] = ["none", "weak_diverse", "weak_same", "same_tier", "strong"]
const RECENT_WINDOW: int = 4

var _assertions: int = 0
var _seeds: int = SEEDS_DEFAULT
var _scenarios: Array[String] = []
var _failures: int = 0


# {
#   責務: [_initialize: 本体を一度遅らせて実行します]
#   処理: [1: _run を呼び出し側の後で実行する]
#   引数: []
#   戻り値: [void: 何も返しません]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 配布版のチームと係数を読み、全ての進み方を種の数だけ実行して表と完了の印を出します]
#   処理: [1: チームを読む（4つ未満なら失敗）; 2: 係数を読む; 3: 進み方ごとに種を回して集計する; 4: 表を出し、完了の印と終了コードを出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	_read_options()
	var teams: Array = AiEvaluatorTeams.team_choices()
	_expect(teams.size() >= 4, "4チーム以上が必要です: %d" % teams.size())
	var env: Dictionary = _load_env()
	_expect(not env.is_empty(), "係数と課題カタログを読める")
	if teams.size() >= 4 and not env.is_empty():
		var loaded: Dictionary = PracticeMatchRules.load_from_path(PracticeMatchRules.DEFAULT_PATH)
		_expect(loaded.get("ok", false) as bool, "練習試合の係数を読める")
		if loaded.get("ok", false) as bool:
			_compare(teams, env, loaded["rules"] as PracticeMatchRules)
	print("KADOCALCIO_PRACTICE_BALANCE_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_read_options: 利用者の指定（--seeds=種の数、--scenarios=進み方のカンマ区切り）を読み、既定の値と差し替えます]
#   処理: [1: 既定の種の数と進み方を入れる; 2: 利用者の引数の値を読む（不正な種の数は既定のまま）; 3: 指定された進み方が既定の名前に無ければ無視する]
#   引数: []
#   戻り値: [void: 読んだ値を変数へ入れます]
#   補足: [引数は「--」の後に渡します（例: -- --seeds=1 --scenarios=none,strong）。表は指定した範囲だけを出します]
# }
func _read_options() -> void:
	_seeds = SEEDS_DEFAULT
	_scenarios = SCENARIOS_DEFAULT.duplicate()
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--seeds="):
			var value: int = argument.substr(8).to_int()
			if value >= 1:
				_seeds = value
		elif argument.begins_with("--scenarios="):
			var chosen: Array[String] = []
			for name: String in argument.substr(12).split(","):
				if SCENARIOS_DEFAULT.has(name) and not chosen.has(name):
					chosen.append(name)
			if not chosen.is_empty():
				_scenarios = chosen


# {
#   責務: [_compare: 進み方ごとに種を回し、課題の数・疲労の推移・怪我の件数の平均を表に出します]
#   処理: [1: 進み方ごとに、種の数だけ _run_one を呼ぶ; 2: 結果を進み方ごとに足し合わせる; 3: 種の平均を出して表にする; 4: 公式戦の週に練習試合が出ないこと・全ての週が進むことを確かめる]
#   引数: [teams: 配布版のチームの選択データ; env: 係数; rules: 練習試合の係数]
#   戻り値: [void: 表を出し、_expectで記録します]
# }
func _compare(teams: Array, env: Dictionary, rules: PracticeMatchRules) -> void:
	for scenario: String in _scenarios:
		var total: Dictionary = {"official": 0.0, "practice": 0.0, "practice_matches": 0.0, "injuries": 0.0, "kinds": {}, "mean": [], "max": [], "all_ok": true, "offer_violations": 0}
		for week: int in WEEKS:
			(total["mean"] as Array).append(0.0)
			(total["max"] as Array).append(0.0)
		for seed_index: int in _seeds:
			var one: Dictionary = _run_one(teams, env, rules, CAMPAIGN_SEED + seed_index * 7919, scenario)
			_expect(one.get("ok", false) as bool, "%s・種%d: 12週を進められる" % [scenario, seed_index])
			if not (one.get("ok", false) as bool):
				total["all_ok"] = false
				continue
			total["official"] = (total["official"] as float) + (one["official"] as float)
			total["practice"] = (total["practice"] as float) + (one["practice"] as float)
			total["practice_matches"] = (total["practice_matches"] as float) + (one["practice_matches"] as float)
			total["injuries"] = (total["injuries"] as float) + (one["injuries"] as float)
			total["offer_violations"] = (total["offer_violations"] as int) + (one["offer_violations"] as int)
			var kinds: Dictionary = total["kinds"] as Dictionary
			for key: Variant in one["kinds"]:
				kinds[key] = (kinds.get(key, 0.0) as float) + (one["kinds"][key] as float)
			for week: int in WEEKS:
				(total["mean"] as Array)[week] = ((total["mean"] as Array)[week] as float) + ((one["mean"] as Array)[week] as float)
				(total["max"] as Array)[week] = ((total["max"] as Array)[week] as float) + ((one["max"] as Array)[week] as float)
		_expect((total["offer_violations"] as int) == 0, "%s: 公式戦のある週に練習試合の候補が出ない" % scenario)
		_print_row(scenario, total)
	print("  注: 怪我は種ごとの平均。疲労は全種の平均（各週の終わり＝回復の後）。")


# {
#   責務: [_print_row: 進み方一つ分の集計を、種の平均にして一行ずつ表示します]
#   処理: [1: 種の数で割って平均を作る; 2: 課題の種類ごとの数を並べる; 3: 疲労の平均と最大の推移を週ごとに並べる]
#   引数: [scenario: 進み方の名前; total: 種の合計の集計]
#   戻り値: [void: 標準出力に表示します]
# }
func _print_row(scenario: String, total: Dictionary) -> void:
	var count: float = float(_seeds)
	var kinds: Dictionary = total["kinds"] as Dictionary
	var keys: Array = kinds.keys()
	keys.sort()
	var parts: Array[String] = []
	for key: Variant in keys:
		parts.append("%s=%.2f" % [str(key), (kinds[key] as float) / count])
	print("[%s] 公式の課題 %.2f / 練習の課題 %.2f（練習%.2f試合）/ 怪我 %.2f件 / 課題の種類: %s" % [scenario, (total["official"] as float) / count, (total["practice"] as float) / count, (total["practice_matches"] as float) / count, (total["injuries"] as float) / count, ", ".join(parts)])
	var means: Array[String] = []
	var maxes: Array[String] = []
	for week: int in WEEKS:
		means.append("%.1f" % (((total["mean"] as Array)[week] as float) / count))
		maxes.append("%.1f" % (((total["max"] as Array)[week] as float) / count))
	print("  疲労の平均（週0〜11）: " + ", ".join(means))
	print("  疲労の最大（週0〜11）: " + ", ".join(maxes))


# {
#   責務: [_run_one: 一つの種で一つの進み方を12週分、実際の advance_week を呼んで進め、集計を返します]
#   処理: [1: 全チームを範囲つきの選択データにし、公式戦の日程（週の日の区切り）を作る; 2: キャンペーンを作る; 3: 各週に、公式戦があれば記録ありで消化して反映し、進み方の練習試合を選んで反映する; 4: advance_week で次の週へ進め、疲労と怪我を数える]
#   引数: [teams: 配布版のチーム; env: 係数; rules: 練習試合の係数; campaign_seed: 種; scenario: 進み方の名前]
#   戻り値: [Dictionary: ok・official・practice・practice_matches・injuries・kinds・mean・max・offer_violations]
# }
func _run_one(teams: Array, env: Dictionary, rules: PracticeMatchRules, campaign_seed: int, scenario: String) -> Dictionary:
	var choices: Dictionary = {}
	for item: Variant in teams:
		var raw: Dictionary = item as Dictionary
		var team_id: String = str(raw.get("id", ""))
		choices[team_id] = TransferPlayerIds.scope_choice(team_id, raw)
	var club_id: String = str((teams[0] as Dictionary).get("id", ""))
	var overall_max: float = (env["transfer_rules"] as TransferRules).overall_max
	var fatigue_service: FatigueService = FatigueService.new(env["fatigue"] as FatigueRules)
	var opponent_ids: Array[String] = []
	var strength_of: Dictionary = {}
	for team_id: Variant in choices.keys():
		if str(team_id) == club_id:
			continue
		opponent_ids.append(str(team_id))
		strength_of[str(team_id)] = PracticeTeamStrength.of_starters((choices[str(team_id)] as Dictionary)["starters"] as Array, {}, fatigue_service, overall_max)
	opponent_ids.sort()
	var out: Dictionary = {"ok": false, "official": 0.0, "practice": 0.0, "practice_matches": 0.0, "injuries": 0.0, "kinds": {}, "mean": [], "max": [], "offer_violations": 0}
	if opponent_ids.is_empty():
		return _halt(out, "中断1")
	var weakest_id: String = opponent_ids[0]
	for team_id: String in opponent_ids:
		if (strength_of[team_id] as float) < (strength_of[weakest_id] as float):
			weakest_id = team_id

	var league: LeagueSeasonState = LeagueSeasonState.new()
	league.year = 1
	league.day = 1
	league.choices_by_id = choices
	var fixtures: Array = []
	for week: int in OFFICIAL_WEEKS:
		var rival_id: String = opponent_ids[week % opponent_ids.size()]
		var club_home: bool = week % 2 == 0
		fixtures.append({"id": "fx_%02d" % week, "year": 1, "day": 7 * week + 3, "home_id": club_id if club_home else rival_id, "away_id": rival_id if club_home else club_id, "played": false})
	league.fixtures = fixtures

	var economy: ClubEconomyService = ClubEconomyService.new(env["club_rules"] as ClubEconomyRules)
	var training: TrainingService = TrainingService.new(CampaignService.new(null), env["recipes"] as TrainingRecipeCatalog)
	var growth: PlayerGrowthService = PlayerGrowthService.new(env["growth"] as GrowthCurveCatalog)
	# 週の進行には実際の段階（稼働の進み・疲労の回復）を入れます。入れないと疲労が回復しません。
	var phases: Dictionary = {&"availability": AvailabilityWeekPhase.new(env["fatigue"] as FatigueRules), &"fatigue_recovery": FatigueWeekPhase.new(env["fatigue"] as FatigueRules)}
	var campaign: CampaignService = CampaignService.new(CampaignCalendar.new(league), phases)
	var transfer: TransferService = TransferService.new(env["transfer_rules"] as TransferRules, economy, training, growth)
	var created: Dictionary = campaign.create_campaign(CAMPAIGN_ID, campaign_seed, 1, club_id, LEAGUE_NAME)
	if not (created["ok"] as bool):
		return _halt(out, "中断2")
	var state: CampaignState = created["state"] as CampaignState
	# 実際のチームを登録して選手の状態を作ります（登録が無いと疲労と怪我を記録できません）。
	var registered: Dictionary = transfer.register_team_contracts(state, choices[club_id] as Dictionary)
	if not (registered.get("ok", false) as bool):
		return _halt(out, "中断3")
	var rewards: MatchTaskRewardService = MatchTaskRewardService.new(env["tasks"] as TrainingTaskCatalog)
	var availability: AvailabilityMatchService = AvailabilityMatchService.new(env["fatigue"] as FatigueRules)
	var cohesion: CohesionMatchService = CohesionMatchService.new(env["cohesion"] as CohesionRules)
	var matches: CampaignMatchService = CampaignMatchService.new(campaign, rewards, availability, economy, cohesion)
	var practice: PracticeMatchService = PracticeMatchService.new(rules, rewards, availability, cohesion, campaign)
	var club_starters: Array = (choices[club_id] as Dictionary)["starters"] as Array
	var club_ids: Array[String] = []
	for record: Variant in club_starters:
		club_ids.append(TransferPlayerIds.player_id_of(record as Dictionary))
	var injury_keys: Dictionary = {}
	var recent: Array[String] = []
	var kinds: Dictionary = {}
	out["mean"] = []
	out["max"] = []

	for week: int in WEEKS:
		var own_strength: float = PracticeTeamStrength.of_starters(club_starters, PracticeTeamStrength.fatigue_by_player(state, club_ids), fatigue_service, overall_max)
		var roster: Array = _roster(choices, club_id, opponent_ids, strength_of, own_strength, scenario, weakest_id)
		if state.week.official_fixture_id != "":
			if not practice.build_offers(state, roster).is_empty():
				out["offer_violations"] = (out["offer_violations"] as int) + 1
			var fixture: Dictionary = _fixture_of(league, state.week.official_fixture_id)
			if fixture.is_empty():
				return _halt(out, "中断4")
			var rival_id: String = str(fixture["away_id"]) if str(fixture["home_id"]) == club_id else str(fixture["home_id"])
			var played: Dictionary = LeagueMatchSimulator.play_match(fixture, choices[club_id] as Dictionary, choices[rival_id] as Dictionary, LeagueMatchSimulator.DEFAULT_STEP_LIMIT, 1.0, Callable(), true)
			LeagueSeasonProgress.apply_headless_results(league, [played])
			var before_official: int = state.training_tokens.size()
			var accepted: Dictionary = matches.record_official_match(state, league, str(fixture["id"]), played, own_strength, strength_of.get(rival_id, 0.0) as float)
			if not (accepted.get("ok", false) as bool):
				return _halt(out, "中断5")
			out["official"] = (out["official"] as float) + float(state.training_tokens.size() - before_official)
			_tally(kinds, state, before_official)
		if scenario != "none":
			var offers: Array[PracticeMatchOffer] = practice.build_offers(state, roster)
			var pick: PracticeMatchOffer = _pick(scenario, offers, strength_of, own_strength, recent)
			if pick != null:
				if practice.select_offer(state, offers, pick.offer_id) != OK:
					return _halt(out, "中断6")
				# 怪我の選手は練習試合に出せないため、出られる先発だけを渡します（画面と同じ手順）。
				var fit: Array = []
				var eligible: Array[String] = practice.eligible_player_ids(state, club_starters)
				for record: Variant in club_starters:
					if eligible.has(TransferPlayerIds.player_id_of(record as Dictionary)):
						fit.append(record)
				var request: Dictionary = practice.build_match_request(state, pick, {"starters": fit})
				if not (request.get("ok", false) as bool):
					return _halt(out, "中断7")
				var rival: Dictionary = choices[pick.opponent_team_id] as Dictionary
				var result: Dictionary = LeagueMatchSimulator.play_match(request["fixture"] as Dictionary, choices[club_id] as Dictionary, rival, request["step_limit"] as int, 1.0, Callable(), true)
				var before_practice: int = state.training_tokens.size()
				var applied: Dictionary = practice.apply_result(state, result, _events(result))
				if not (applied.get("ok", false) as bool):
					return _halt(out, "中断8")
				out["practice"] = (out["practice"] as float) + float(state.training_tokens.size() - before_practice)
				out["practice_matches"] = (out["practice_matches"] as float) + 1.0
				_tally(kinds, state, before_practice)
				recent.append(pick.opponent_team_id)
				if recent.size() > RECENT_WINDOW:
					recent.remove_at(0)
		var advanced: CampaignAdvanceResult = campaign.advance_week(state)
		if not advanced.ok:
			return _halt(out, "中断9")
		var level_sum: float = 0.0
		var level_max: float = 0.0
		for player_id: String in club_ids:
			var entry: Variant = state.player_campaign_states.get(player_id)
			if entry == null:
				continue
			var parsed: Dictionary = PlayerAvailabilityState.read(entry)
			if not (parsed.get("ok", false) as bool):
				continue
			var availability_state: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
			level_sum += availability_state.fatigue
			level_max = maxf(level_max, availability_state.fatigue)
			if not availability_state.injury_id.is_empty():
				injury_keys["%s@%d" % [player_id, availability_state.injury_week]] = true
		(out["mean"] as Array).append(level_sum / float(maxi(1, club_ids.size())))
		(out["max"] as Array).append(level_max)
	out["injuries"] = float(injury_keys.size())
	out["kinds"] = kinds
	out["ok"] = true
	return out


# {
#   責務: [_halt: 一つの種の試行を中断した理由を表示し、集計をそのまま返します（原因の確認用）]
#   処理: [1: 中断の理由を表示する; 2: 集計を返す]
#   引数: [out: 途中までの集計; reason: 中断の場所の名前]
#   戻り値: [Dictionary: 途中までの集計（ok は偽のまま）]
# }
func _halt(out: Dictionary, reason: String) -> Dictionary:
	print("  中断: " + reason)
	return out


# {
#   責務: [_roster: 進み方に応じた候補の一覧（team_id・tier・strength の辞書）を作ります]
#   処理: [1: 自クラブの強さを入れる; 2: 弱い相手だけの進み方は自クラブと最も弱い相手の二つにする; 3: それ以外は全チームを team_id の昇順に並べる]
#   引数: [choices: チームIDから選択データへの辞書; club_id: 自クラブのID; opponent_ids: 相手のIDの昇順の一覧; strength_of: 相手の強さの辞書; own_strength: 自クラブの強さ; scenario: 進み方の名前; weakest_id: 最も弱い相手のID]
#   戻り値: [Array: 候補の辞書の配列]
# }
func _roster(choices: Dictionary, club_id: String, opponent_ids: Array[String], strength_of: Dictionary, own_strength: float, scenario: String, weakest_id: String) -> Array:
	var roster: Array = [{"team_id": club_id, "tier": TIER, "strength": own_strength}]
	var ids: Array[String] = [weakest_id] if scenario == "weak_same" else opponent_ids
	for team_id: String in ids:
		roster.append({"team_id": team_id, "tier": TIER, "strength": strength_of[team_id] as float})
	return roster


# {
#   責務: [_pick: 進み方に応じて、候補から今週の一件を選びます]
#   処理: [1: 候補が無ければ null; 2: weak_diverse は直近の相手以外で最も弱い相手（無ければ最も弱い相手）; 3: weak_same は候補の先頭; 4: same_tier は強さの比が1.0に最も近い相手; 5: strong は最も強い相手]
#   引数: [scenario: 進み方の名前; offers: 候補の一覧; strength_of: 相手の強さ; own_strength: 自クラブの強さ; recent: 直近の相手のIDの一覧]
#   戻り値: [PracticeMatchOffer: 選んだ候補（無ければ null）]
# }
func _pick(scenario: String, offers: Array[PracticeMatchOffer], strength_of: Dictionary, own_strength: float, recent: Array[String]) -> PracticeMatchOffer:
	if offers.is_empty() or scenario == "none":
		return null
	if scenario == "weak_same":
		return offers[0]
	var best: PracticeMatchOffer = null
	var best_score: float = INF
	for offer: PracticeMatchOffer in offers:
		var opponent: float = strength_of.get(offer.opponent_team_id, 0.0) as float
		var score: float = 0.0
		if scenario == "weak_diverse":
			score = opponent + (1.0e6 if recent.has(offer.opponent_team_id) else 0.0)
		elif scenario == "same_tier":
			score = absf(opponent - own_strength)
		else:
			score = -opponent
		if best == null or score < best_score or (is_equal_approx(score, best_score) and offer.opponent_team_id < best.opponent_team_id):
			best = offer
			best_score = score
	return best


# {
#   責務: [_fixture_of: 公式戦の日程から、IDの試合の辞書を返します]
#   処理: [1: リーグの日程を先頭から見る; 2: IDが一致した試合の辞書を返す; 3: 無ければ空を返す]
#   引数: [league: リーグ状態（読むだけ）; fixture_id: 公式戦のID]
#   戻り値: [Dictionary: 試合の辞書（無ければ空）]
# }
func _fixture_of(league: LeagueSeasonState, fixture_id: String) -> Dictionary:
	for item: Variant in league.fixtures:
		if item is Dictionary and str((item as Dictionary).get("id", "")) == fixture_id:
			return item as Dictionary
	return {}


# {
#   責務: [_tally: 反映の前後で増えた課題の種類ごとの数を集計します]
#   処理: [1: 反映の前の件数より後の課題を順に読む; 2: 課題の種類ごとに1を足す]
#   引数: [kinds: 種類ごとの集計（書き換える）; state: キャンペーンの状態; before: 反映の前の課題の件数]
#   戻り値: [void: 集計を書き換えます]
# }
func _tally(kinds: Dictionary, state: CampaignState, before: int) -> void:
	for index: int in range(before, state.training_tokens.size()):
		var key: String = str(state.training_tokens[index].task_id)
		kinds[key] = (kinds.get(key, 0.0) as float) + 1.0


# {
#   責務: [_events: 試合の結果から出来事の辞書の配列を作ります]
#   処理: [1: match_actions を順に読む; 2: 辞書だけを複製して入れる]
#   引数: [result: 試合の結果の辞書]
#   戻り値: [Array[Dictionary]: 出来事の辞書の配列]
# }
func _events(result: Dictionary) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for item: Variant in result.get("match_actions", []) as Array:
		if item is Dictionary:
			events.append((item as Dictionary).duplicate(true))
	return events


# {
#   責務: [_load_env: 試合と反映に使う配布版の係数を読みます]
#   処理: [1: 移籍・経営・疲労・連携・成長・課題・特訓のレシピを読む; 2: どれか失敗なら空を返す; 3: 必要な係数の辞書を作る]
#   引数: []
#   戻り値: [Dictionary: 係数の辞書（失敗時は空）]
# }
func _load_env() -> Dictionary:
	var transfer: Dictionary = TransferRules.load_from_path(TransferRules.DEFAULT_PATH)
	var club: Dictionary = ClubEconomyRules.load_from_path(ClubEconomyRules.DEFAULT_PATH)
	var fatigue: Dictionary = FatigueRules.load_from_path(FatigueRules.DEFAULT_PATH)
	var cohesion: Dictionary = CohesionRules.load_from_path(CohesionRules.DEFAULT_PATH)
	var growth: Dictionary = GrowthCurveCatalog.load_from_path(GrowthCurveCatalog.DEFAULT_PATH)
	var tasks: Dictionary = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)
	var recipes: Dictionary = {}
	if tasks.get("ok", false) as bool:
		recipes = TrainingRecipeCatalog.load_from_path(TrainingRecipeCatalog.DEFAULT_PATH, tasks["catalog"] as TrainingTaskCatalog)
	for loaded: Dictionary in [transfer, club, fatigue, cohesion, growth, tasks, recipes]:
		if not (loaded.get("ok", false) as bool):
			print("  係数の読込に失敗: " + str(loaded.get("error", "")))
			return {}
	return {
		"transfer_rules": transfer["rules"],
		"club_rules": club["rules"],
		"fatigue": fatigue["rules"],
		"cohesion": cohesion["rules"],
		"growth": growth["catalog"],
		"tasks": tasks["catalog"],
		"recipes": recipes["catalog"],
	}


# {
#   責務: [_expect: 条件を一つ数え、失敗なら理由を表示します]
#   処理: [1: 試行の数を増やす; 2: 条件が偽なら失敗の数を増やし、理由を表示する]
#   引数: [condition: 満たすべき条件; detail: 理由の文章]
#   戻り値: [void: 集計を書き換えます]
# }
func _expect(condition: bool, detail: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("  失敗: " + detail)
