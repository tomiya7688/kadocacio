# {
#   責務: [test_practice_match: 練習試合の候補・選択・試合の依頼・結果の反映を、実際のチームの1試合と保存の流れで検査します（係数の検証、候補の決定論、公式戦の週での拒否、二重反映の拒否、順位・支持率・公式記録・警告の不変、季をまたぐ逓減、強さの比の単調性、弱い相手と強敵の比較）]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; CAMPAIGN_ID・CAMPAIGN_SEED: 試験のキャンペーン; LATER_FIXTURE: 第2週の公式戦（第1週は公式戦が無い）; WEEKS: 比較に使う週数; START_WEEK: 比較の開始週（季の終わり近くで季をまたぐ）]
#   補足: [1試合（45分）を二回計算するため、実行には数分かかります。比較は同じ実試合の出来事を使い、相手の強さの比（報酬と疲労の倍率）と逓減の差を比べます]
# }
extends SceneTree

const CAMPAIGN_ID: String = "camp_practice"
const CAMPAIGN_SEED: int = 990033
const LATER_FIXTURE: String = "fx_later"
const LEAGUE_NAME: String = "league_main"
const WEEKS: int = 4
const START_WEEK: int = 50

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
#   責務: [_run: 係数の検証と、実際のチームを使う練習試合の流れを検査して完了の印と終了コードを出します]
#   処理: [1: 配布版のチームを4つ以上用意する（足りなければ失敗）; 2: 係数と課題・体力・連携の係数を読む（失敗なら終わる）; 3: 係数の検証（正常と不正）を確かめる; 4: 実際のチームの流れを確かめる]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	var teams: Array = AiEvaluatorTeams.team_choices()
	_expect(teams.size() >= 4, "4チーム以上が必要です: %d" % teams.size())
	var env: Dictionary = _load_env()
	_expect(not env.is_empty(), "係数と課題カタログを読める")
	if teams.size() >= 4 and not env.is_empty():
		_check_rules(env["practice"] as PracticeMatchRules)
		_check_flow(teams, env)
		_check_after_official(teams, env)
	print("KADOCALCIO_PRACTICE_MATCH_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_load_env: 練習試合と反映に使う配布版の係数を読みます]
#   処理: [1: 練習試合・輸送・クラブ・疲労・連携・成長・課題・特訓のレシピを読む; 2: どれか失敗なら空を返す; 3: 必要な係数の辞書を作る]
#   引数: []
#   戻り値: [Dictionary: 係数の辞書（失敗時は空）]
# }
func _load_env() -> Dictionary:
	var practice: Dictionary = PracticeMatchRules.load_from_path(PracticeMatchRules.DEFAULT_PATH)
	var transfer: Dictionary = TransferRules.load_from_path(TransferRules.DEFAULT_PATH)
	var club: Dictionary = ClubEconomyRules.load_from_path(ClubEconomyRules.DEFAULT_PATH)
	var fatigue: Dictionary = FatigueRules.load_from_path(FatigueRules.DEFAULT_PATH)
	var cohesion: Dictionary = CohesionRules.load_from_path(CohesionRules.DEFAULT_PATH)
	var growth: Dictionary = GrowthCurveCatalog.load_from_path(GrowthCurveCatalog.DEFAULT_PATH)
	var tasks: Dictionary = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)
	var recipes: Dictionary = {}
	if tasks.get("ok", false) as bool:
		recipes = TrainingRecipeCatalog.load_from_path(TrainingRecipeCatalog.DEFAULT_PATH, tasks["catalog"] as TrainingTaskCatalog)
	for loaded: Dictionary in [practice, transfer, club, fatigue, cohesion, growth, tasks, recipes]:
		if not (loaded.get("ok", false) as bool):
			print("  係数の読込に失敗: " + str(loaded.get("error", "")))
			return {}
	return {
		"practice": practice["rules"], "transfer_rules": transfer["rules"], "club_rules": club["rules"],
		"fatigue": fatigue["rules"], "cohesion": cohesion["rules"], "growth": growth["catalog"],
		"tasks": tasks["catalog"], "recipes": recipes["catalog"],
	}


# {
#   責務: [_check_rules: 係数の検証が正常な係数を通し、不正な係数を理由つきで拒否し、倍率の単調性を確かめます]
#   処理: [1: 配布版の係数の内容（既定の時間・内訳・逓減の窓）を確かめる; 2: 不正な版・時間・折れ線・逓減の倍率・内訳の欠けを拒否することを確かめる; 3: 強い相手ほど報酬と疲労が大きく、0以下の比でも両端の値を返すことを確かめる]
#   引数: [rules: 読込済みの練習試合の係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_rules(rules: PracticeMatchRules) -> void:
	_expect(rules.default_duration() == 45 and rules.allowed_durations().has(90), "既定は45分で90分も選べる")
	_expect(rules.offer_count("same_tier") == 2 and rules.offer_count("adjacent_tier") == 2 and rules.offer_count("strong") == 1, "候補は同格2・隣の階層2・強敵1")
	_expect(rules.window_weeks() == 4, "同じ相手の逓減は4週以内")
	_expect(is_equal_approx(rules.repeat_multiplier(0), 1.0) and is_equal_approx(rules.repeat_multiplier(1), 0.8) and is_equal_approx(rules.repeat_multiplier(2), 0.6) and is_equal_approx(rules.repeat_multiplier(3), 0.5) and is_equal_approx(rules.repeat_multiplier(9), 0.5), "逓減は1.0・0.8・0.6・0.5（以後は0.5）")
	_expect(is_equal_approx(rules.reward_multiplier_for(0.8), 0.75) and is_equal_approx(rules.reward_multiplier_for(1.0), 1.0) and is_equal_approx(rules.reward_multiplier_for(1.5), 1.5), "報酬の倍率は0.8で0.75・1.0で1.0・1.5で1.5")
	_expect(rules.reward_multiplier_for(0.0) > 0.0 and rules.reward_multiplier_for(1.25) > rules.reward_multiplier_for(1.0) and rules.reward_multiplier_for(1.25) < rules.reward_multiplier_for(1.5), "報酬の倍率は強さの比の間で線形に増える")
	_expect(is_equal_approx(rules.fatigue_multiplier_for(3.0), 1.15) and is_equal_approx(rules.fatigue_multiplier_for(0.5), 1.0), "疲労の倍率は格上で最大1.15、格下では1.0")
	var payload: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PracticeMatchRules.DEFAULT_PATH)) as Dictionary
	_expect((PracticeMatchRules.from_payload(payload) as Dictionary)["ok"] as bool, "配布版の係数は検証を通る")
	_expect_rejected(payload, "format_version", 2, "未知の版は拒否する")
	_expect_rejected(payload, "default_duration_minutes", 50, "既定の時間が選べる時間に無ければ拒否する")
	_expect_rejected(payload, "strength_reward_curve", [[1.0, 1.0], [0.8, 0.75]], "折れ線のxが昇順でなければ拒否する")
	_expect_rejected(payload, "repeat", {"window_weeks": 4, "multipliers": [1.0, 1.2]}, "逓減の倍率が増えれば拒否する")
	_expect_rejected(payload, "offer_counts", {"same_tier": 2, "adjacent_tier": 2}, "候補の内訳が欠ければ拒否する")
	_expect_rejected(payload, "repeat", {"window_weeks": 0, "multipliers": [1.0]}, "逓減の週数が0なら拒否する")


# {
#   責務: [_expect_rejected: 係数の一つの項目だけを変えた時に、検証が失敗することを確かめます]
#   処理: [1: 配布版の辞書を複製して項目を置き換える; 2: 検証を通して失敗を確かめる]
#   引数: [payload: 配布版の係数の辞書; key: 置き換える項目の名前; value: 置き換える値; detail: 失敗時に示す内容]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _expect_rejected(payload: Dictionary, key: String, value: Variant, detail: String) -> void:
	var changed: Dictionary = payload.duplicate(true)
	changed[key] = value
	_expect(not (PracticeMatchRules.from_payload(changed) as Dictionary)["ok"] as bool, detail)


# {
#   責務: [_check_flow: 実際のチームで練習試合を一つ選び、計算して反映し、順位・支持率・公式記録・警告が変わらず、課題・疲労・連携が変わることを確かめます]
#   処理: [1: 配布版のチームを自クラブと相手候補にし、第2週に公式戦のあるリーグとキャンペーンを作る; 2: チームを登録する; 3: 第1週の候補を作り、決定論と公式戦の週の拒否を確かめる; 4: 候補を一つ選び、依頼を作って実際の1試合を計算する; 5: 反映の前後で変わってよい項目と変わってはいけない項目を比べる; 6: 二度目の反映・別の試合の結果・1週二試合を拒否することを確かめる; 7: 保存して読み直し、履歴と候補が残ることを確かめる; 8: 季をまたぐ比較（弱い相手と強敵）を行う]
#   引数: [teams: 配布版のチームの選択データの配列（4つ以上）; env: _load_env の係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_flow(teams: Array, env: Dictionary) -> void:
	var club_raw: Dictionary = teams[0] as Dictionary
	var club_id: String = str(club_raw.get("id", ""))
	var club: Dictionary = TransferPlayerIds.scope_choice(club_id, club_raw)
	var league: LeagueSeasonState = LeagueSeasonState.new()
	league.year = 1
	league.day = 1
	var choices: Dictionary = {club_id: club}
	var rival_raw_by_id: Dictionary = {}
	for index: int in range(1, teams.size()):
		var raw: Dictionary = teams[index] as Dictionary
		rival_raw_by_id[str(raw.get("id", ""))] = raw
	var later_rival: String = str((teams[1] as Dictionary).get("id", ""))
	league.fixtures = [{"id": LATER_FIXTURE, "year": 1, "day": 10, "home_id": later_rival, "away_id": club_id, "played": false}]
	league.choices_by_id = choices
	var economy: ClubEconomyService = ClubEconomyService.new(env["club_rules"] as ClubEconomyRules)
	var training: TrainingService = TrainingService.new(CampaignService.new(null), env["recipes"] as TrainingRecipeCatalog)
	var growth: PlayerGrowthService = PlayerGrowthService.new(env["growth"] as GrowthCurveCatalog)
	var transfer: TransferService = TransferService.new(env["transfer_rules"] as TransferRules, economy, training, growth)
	var campaign: CampaignService = CampaignService.new(CampaignCalendar.new(league), {&"negotiation": TransferWeekPhase.new(transfer)})
	var created: Dictionary = campaign.create_campaign(CAMPAIGN_ID, CAMPAIGN_SEED, 1, club_id, "league_main")
	_expect(created["ok"] as bool, "キャンペーンを作れる: " + str(created["error"]))
	if not (created["ok"] as bool):
		return
	var state: CampaignState = created["state"] as CampaignState
	_expect(state.week.official_fixture_id.is_empty(), "第1週は公式戦が無い（練習試合を選べる週）")
	_expect((transfer.register_team_contracts(state, club) as Dictionary)["ok"] as bool, "実際のチームを登録できる")

	var rules: PracticeMatchRules = env["practice"] as PracticeMatchRules
	var roster: Array = _roster(teams)
	var service: PracticeMatchService = PracticeMatchService.new(rules, MatchTaskRewardService.new(env["tasks"] as TrainingTaskCatalog), AvailabilityMatchService.new(env["fatigue"] as FatigueRules), CohesionMatchService.new(env["cohesion"] as CohesionRules), CampaignService.new(null))
	var offers: Array[PracticeMatchOffer] = service.build_offers(state, roster)
	_expect(not offers.is_empty() and offers.size() <= 5, "第1週に練習試合の候補が出る（%d件）" % offers.size())
	if offers.size() < 2:
		return
	_expect(JSON.stringify(_offer_list(offers)) == JSON.stringify(_offer_list(service.build_offers(state, roster))), "同じ週に作り直しても候補が同じ")
	var reversed: Array = roster.duplicate()
	reversed.reverse()
	_expect(JSON.stringify(_offer_list(offers)) == JSON.stringify(_offer_list(service.build_offers(state, reversed))), "チームの並び順を変えても候補が同じ")
	_expect(service.select_offer(state, offers, "no_such_offer") == ERR_INVALID_PARAMETER, "候補に無いIDは選べない")

	# 公式戦がある週は候補も選択も作らない（第2週を同じ形で作り、拒否を確かめる）。
	var official_state: CampaignState = state.copy()
	official_state.week.official_fixture_id = LATER_FIXTURE
	_expect(service.build_offers(official_state, roster).is_empty(), "公式戦がある週は練習試合の候補が出ない")
	_expect(service.select_offer(official_state, offers, offers[0].offer_id) == ERR_UNAVAILABLE, "公式戦がある週は練習試合を選べない")

	# 候補の一つを選び、依頼を作って実際のチームで1試合（45分）を計算します。
	var chosen: PracticeMatchOffer = offers[0]
	var opponent_raw: Dictionary = rival_raw_by_id[chosen.opponent_team_id] as Dictionary
	var opponent: Dictionary = TransferPlayerIds.scope_choice(chosen.opponent_team_id, opponent_raw)
	_expect(service.select_offer(state, offers, chosen.offer_id) == OK, "候補を一つ選べる")
	_expect(service.select_offer(state, offers, offers[1].offer_id) == ERR_ALREADY_IN_USE, "同じ週に二つ目の練習試合は選べない")
	var request: Dictionary = service.build_match_request(state, chosen, {"starters": club["starters"]})
	_expect(request["ok"] as bool and (request["step_limit"] as int) == 9000, "45分の依頼は刻み上限が公式戦の半分（9000）")
	var before: Dictionary = _snapshot(state, league)
	var result: Dictionary = LeagueMatchSimulator.play_match(request["fixture"] as Dictionary, club, opponent, (request["step_limit"] as int), 1.0, Callable(), true)
	_expect(str(result.get("failure", "")).is_empty() and str(result.get("finish_reason", "")) != "rejected", "実際のチームの練習試合を計算できる: " + str(result.get("finish_reason", "")))
	var events: Array[Dictionary] = _events(result)
	var applied: Dictionary = service.apply_result(state, result, events)
	_expect(applied["ok"] as bool, "練習試合の結果を反映できる: " + str(applied["error"]))
	if not (applied["ok"] as bool):
		return
	var after: Dictionary = _snapshot(state, league)
	_expect(str(after["league"]) == str(before["league"]), "練習試合の後も公式の試合の消化と順位は変わらない")
	_expect(str(after["club"]) == str(before["club"]), "練習試合の後も支持率と経営は変わらない")
	_expect(str(after["records"]) == str(before["records"]), "練習試合の後も今季の出場時間と得点（公式の記録）は変わらない")
	_expect(str(after["warnings"]) == str(before["warnings"]), "練習試合の後も警告と出場停止は変わらない")
	_expect(str(after["player_states"]) != str(before["player_states"]), "練習試合の後に選手の疲労・出場の記録が変わる")
	_expect(state.week.match_completed and state.week.official_fixture_id.is_empty(), "今週の練習試合は完了し、公式戦の週にはならない")
	_expect(state.rewarded_match_ids.has(chosen.offer_id), "受け取り済みの試合IDに練習試合が入る")
	_expect((applied["token_count"] as int) == state.training_tokens.size(), "取得した課題の数が由来の数と一致する: %d" % state.training_tokens.size())
	var cohesion_read: Dictionary = TeamCohesionState.read(state.club_state, club_id, env["cohesion"] as CohesionRules)
	_expect((cohesion_read["ok"] as bool) and not (cohesion_read["state"] as TeamCohesionState).pair_values.is_empty(), "練習試合の後にクラブの連携の組の値が入る")
	_expect(state.practice_history.size() == 1 and str(state.practice_history[0]["opponent_id"]) == chosen.opponent_team_id, "練習試合の履歴に相手が一件入る")
	_expect(state.training_tokens.size() >= 1, "実際の1試合から課題が一つ以上取れる（%d件）" % state.training_tokens.size())
	# 次の週に同じ相手の候補が出る時、報酬の倍率は強さの比の倍率に1回目の逓減（0.8）を掛けたものになります。
	var next_week: CampaignState = state.copy()
	next_week.week = WeekState.new()
	next_week.week_index += 1
	# 候補の抽選に左右されないよう、自クラブと同じ相手だけの一覧で作ります（同じ内訳に必ず入る）。
	var pair: Array = [roster[0]]
	for entry_value: Variant in roster:
		if str((entry_value as Dictionary)["team_id"]) == chosen.opponent_team_id:
			pair.append(entry_value)
	var repeated_found: int = 0
	for next_offer: PracticeMatchOffer in service.build_offers(next_week, pair):
		if next_offer.opponent_team_id != chosen.opponent_team_id:
			continue
		repeated_found += 1
		var expected: float = rules.reward_multiplier_for(next_offer.opponent_strength / next_offer.own_strength) * rules.repeat_multiplier(1)
		_expect(is_equal_approx(next_offer.reward_multiplier, expected), "同じ相手の次の候補は報酬の倍率が逓減する（%.3f）" % next_offer.reward_multiplier)
	_expect(repeated_found == 1, "同じ相手の次の週の候補が一件出る（%d件）" % repeated_found)
	_check_small_pool(state, service, roster)

	# 二度目の反映、別の試合の結果、同じ週の二試合目は拒否され、状態は変わりません。
	var once: String = JSON.stringify(CampaignSaveCodec.encode(state))
	_expect(not (service.apply_result(state, result, events)["ok"] as bool), "同じ練習試合の二度目の反映は拒否する")
	var other: Dictionary = result.duplicate(true)
	other["fixture_id"] = "practice-other"
	_expect(not (service.apply_result(state, other, events)["ok"] as bool), "選んだものと違う試合の結果は反映しない")
	_expect(JSON.stringify(CampaignSaveCodec.encode(state)) == once, "拒否された反映で状態が変わらない")

	# 保存して読み直しても、履歴と反映済みの印が残り、同じ試合は拒否されます。
	var decoded: Dictionary = CampaignSaveCodec.decode(JSON.parse_string(once))
	_expect(decoded["ok"] as bool, "練習試合の後の状態を保存から読める: " + str(decoded["error"]))
	if decoded["ok"] as bool:
		var reloaded: CampaignState = decoded["state"] as CampaignState
		var again_text: String = JSON.stringify(CampaignSaveCodec.encode(reloaded))
		# 数の型（整数と実数）の違いだけを除いて比べます（JSONの往復で整数が実数になるため）。
		_expect(JSON.stringify(JSON.parse_string(again_text)) == JSON.stringify(JSON.parse_string(once)), "読み直した状態は保存と同じ（数の型を除く）")
		if again_text != once:
			var at: int = 0
			while at < mini(again_text.length(), once.length()) and again_text[at] == once[at]:
				at += 1
			print("  差の位置 %d: 元=%s / 読直し=%s" % [at, once.substr(maxi(0, at - 80), 160), again_text.substr(maxi(0, at - 80), 160)])
		_expect(not (service.apply_result(reloaded, result, events)["ok"] as bool), "読み直した後も同じ練習試合は拒否する")
		_expect(JSON.stringify(reloaded.practice_history) == JSON.stringify(state.practice_history), "練習試合の履歴は読み直しでも残る")

	# 季をまたぐ比較: 弱い相手を毎週選んだ場合と、強敵に挑み続けた場合を同じ実試合の出来事で比べます。
	_compare_paths(state, service, roster, result, events, rules, env)


# {
#   責務: [_compare_paths: 同じ実試合の出来事を使い、弱い相手を毎週選ぶ場合と強敵に挑み続ける場合の課題・疲労・報酬の倍率を比べます]
#   処理: [1: 季の終わり近くの週から開始する複製を作る（季をまたぐ）; 2: 弱い相手と強い相手の二つの進み方を、週ごとに候補を作り、選び、反映して進める; 3: 課題の数・報酬の倍率の合計・疲労の合計・選手の疲労の合計を集める; 4: 強敵の方が育成材料と疲労が多いことと、履歴が窓の長さ+1件を超えないことを確かめ、数値を出力する]
#   引数: [base: 実試合の後の状態; service: 練習試合の窓口; roster: 候補の一覧; result: 実試合の結果; events: 実試合の出来事; rules: 係数; env: 係数の辞書]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _compare_paths(base: CampaignState, service: PracticeMatchService, roster: Array, result: Dictionary, events: Array[Dictionary], rules: PracticeMatchRules, env: Dictionary) -> void:
	var weak: Dictionary = _run_path(base, service, roster, result, events, true, WEEKS)
	var strong: Dictionary = _run_path(base, service, roster, result, events, false, WEEKS)
	print("  比較（%d週・季またぎ）: 弱い相手 課題%d 報酬倍率合計%.2f 疲労の入力%.1f 疲労合計（上限100）%.1f / 強敵 課題%d 報酬倍率合計%.2f 疲労の入力%.1f 疲労合計（上限100）%.1f" % [WEEKS, weak["tokens"], weak["reward_sum"], weak["load"], weak["fatigue_total"], strong["tokens"], strong["reward_sum"], strong["load"], strong["fatigue_total"]])
	_expect(weak["ok"] as bool and strong["ok"] as bool, "両方の進み方で毎週の候補を選んで反映できる")
	_expect((strong["reward_sum"] as float) > (weak["reward_sum"] as float), "強敵に挑むと報酬の倍率の合計が大きい")
	_expect((strong["tokens"] as int) >= (weak["tokens"] as int), "強敵に挑むと育成材料（課題）が同じか多い")
	_expect((strong["load"] as float) > (weak["load"] as float), "強敵に挑むと出場の入力量（距離×疲労の倍率）が大きい")
	_expect((strong["fatigue_total"] as float) >= (weak["fatigue_total"] as float), "強敵に挑むと選手の疲労の合計が同じか大きい（上限で飽和しうる）")
	_expect((weak["history_size"] as int) <= rules.window_weeks() + 1 and (strong["history_size"] as int) <= rules.window_weeks() + 1, "履歴は窓の長さ+1件を超えない")
	var crossed: CampaignState = weak["state"] as CampaignState
	_expect(crossed.season == 2 and crossed.week_index < WEEKS, "比較は季をまたいで週の番号が0へ戻る（季%d・週%d）" % [crossed.season, crossed.week_index])
	# 季をまたいでも同じ相手は通し番号で数える（季の締め前の週と締め後の週）。
	var season_one: int = PracticeMatchHistory.absolute_week(1, START_WEEK)
	_expect(PracticeMatchHistory.repeat_count([{"season": 1, "week_index": START_WEEK, "opponent_id": "x", "fixture_id": "f"}], 2, 0, "x", rules.window_weeks()) == 1, "季をまたいだ直後の同じ相手は一回と数える")
	_expect(PracticeMatchHistory.absolute_week(2, 0) - season_one == CampaignCalendar.weeks_per_season() - START_WEEK, "通し番号は季の週数で繋がる")
	var entries: Array = [{"season": 1, "week_index": START_WEEK, "opponent_id": "x", "fixture_id": "f"}]
	var window: int = rules.window_weeks()
	_expect(PracticeMatchHistory.repeat_count(entries, 2, 2, "x", window) == 1 and PracticeMatchHistory.repeat_count(entries, 2, 3, "x", window) == 0, "窓の外（4週を超える）の同じ相手は数えない")
	var ordered: Array = _ordered_case(base, service, roster, events, rules, env)
	_expect(ordered.size() == 3, "強さの比の順の検査が行われる")


# {
#   責務: [_run_path: 一つの進み方（弱い相手か強敵を毎週選ぶ）を、季の終わり近くから複製の状態で進め、集計を返します]
#   処理: [1: 複製の状態を作る; 2: 各週に候補を作り、弱い（強い）相手を選び、出来事を反映する; 3: 週を進め、季の週数に達したら季を一つ進める; 4: 課題・倍率・疲労の合計と履歴の件数を返す]
#   引数: [base: 開始の状態; service: 練習試合の窓口; roster: 候補の一覧; result: 実試合の結果（相手の違いは候補の強さで表す）; events: 実試合の出来事; weakest: 弱い相手を選ぶならtrue; weeks: 進める週数]
#   戻り値: [Dictionary: ok・tokens・reward_sum・fatigue_sum・fatigue_total・history_size・state]
# }
func _run_path(base: CampaignState, service: PracticeMatchService, roster: Array, result: Dictionary, events: Array[Dictionary], weakest: bool, weeks: int) -> Dictionary:
	var state: CampaignState = base.copy()
	state.week_index = START_WEEK
	state.week = WeekState.new()
	var summary: Dictionary = {"ok": true, "tokens": 0, "reward_sum": 0.0, "fatigue_sum": 0.0, "load": 0.0, "fatigue_total": 0.0, "history_size": 0, "state": state}
	var per_season: int = CampaignCalendar.weeks_per_season()
	for _week: int in range(weeks):
		state.week = WeekState.new()
		var offers: Array[PracticeMatchOffer] = service.build_offers(state, roster)
		if offers.is_empty():
			summary["ok"] = false
			break
		var chosen: PracticeMatchOffer = offers[0]
		for offer: PracticeMatchOffer in offers:
			if (weakest and offer.opponent_strength < chosen.opponent_strength) or (not weakest and offer.opponent_strength > chosen.opponent_strength):
				chosen = offer
		var copy_result: Dictionary = result.duplicate(true)
		copy_result["fixture_id"] = chosen.offer_id
		var selected: Error = service.select_offer(state, offers, chosen.offer_id)
		var applied: Dictionary = service.apply_result(state, copy_result, events) if selected == OK else {"ok": false, "token_count": 0}
		summary["ok"] = (summary["ok"] as bool) and (applied["ok"] as bool) and selected == OK
		summary["tokens"] = (summary["tokens"] as int) + (applied["token_count"] as int)
		summary["reward_sum"] = (summary["reward_sum"] as float) + chosen.reward_multiplier
		summary["fatigue_sum"] = (summary["fatigue_sum"] as float) + chosen.fatigue_multiplier
		summary["load"] = (summary["load"] as float) + _load_of(events, base.club_id) * chosen.fatigue_multiplier
		state.week_index += 1
		if state.week_index >= per_season:
			state.season += 1
			state.week_index = 0
	summary["fatigue_total"] = _fatigue_total(state)
	summary["history_size"] = state.practice_history.size()
	summary["state"] = state
	return summary


# {
#   責務: [_ordered_case: 強さの比が違う三つの候補（同格・格上・格下）に同じ出来事を反映し、報酬の倍率と課題の数の単調性を確かめます]
#   処理: [1: 強さの比が0.8・1.0・1.5の候補を、同じ週の複製の状態に作って選び、反映する; 2: 報酬の倍率が格下・同格・格上の順に増えることを確かめる; 3: 課題の数は格下より格上が多いか同じであることを確かめる]
#   引数: [base: 開始の状態; service: 練習試合の窓口; roster: 候補の一覧（未使用）; events: 実試合の出来事; rules: 係数; env: 係数の辞書（未使用）]
#   戻り値: [Array: 三件の集計（各件は ratio・multiplier・tokens）]
# }
func _ordered_case(base: CampaignState, service: PracticeMatchService, roster: Array, events: Array[Dictionary], rules: PracticeMatchRules, env: Dictionary) -> Array:
	var rows: Array = []
	for ratio: float in [0.8, 1.0, 1.5]:
		var state: CampaignState = base.copy()
		state.week = WeekState.new()
		state.week_index = 0
		state.season = 1
		state.practice_history = []
		var offer: PracticeMatchOffer = PracticeMatchOffer.new()
		offer.offer_id = "practice-ordered-%s" % str(ratio)
		offer.season = 1
		offer.available_week = 0
		offer.category = "same_tier"
		offer.opponent_team_id = "opp_ratio_%s" % str(ratio)
		offer.own_strength = 50.0
		offer.opponent_strength = 50.0 * ratio
		offer.duration_minutes = 45
		offer.reward_multiplier = rules.reward_multiplier_for(ratio)
		offer.fatigue_multiplier = rules.fatigue_multiplier_for(ratio)
		var offers: Array[PracticeMatchOffer] = [offer]
		_expect(service.select_offer(state, offers, offer.offer_id) == OK, "比%.1fの候補を選べる" % ratio)
		var copy_result: Dictionary = {"fixture_id": offer.offer_id, "finish_reason": "fulltime", "failure": "", "match_actions": []}
		var applied: Dictionary = service.apply_result(state, copy_result, events)
		rows.append({"ratio": ratio, "multiplier": offer.reward_multiplier, "tokens": applied["token_count"] as int})
	var multipliers_up: bool = (rows[0]["multiplier"] as float) < (rows[1]["multiplier"] as float) and (rows[1]["multiplier"] as float) < (rows[2]["multiplier"] as float)
	_expect(multipliers_up, "報酬の倍率は格下・同格・格上の順に増える")
	_expect((rows[2]["tokens"] as int) >= (rows[0]["tokens"] as int), "課題の数は格上の方が格下より多いか同じ")
	return rows


# {
#   責務: [_roster: 配布版のチーム（先頭が自クラブ）に、階層と強さを決定論的に付けた候補の一覧を作ります]
#   処理: [1: 先頭を自クラブとして階層2・強さ50にする; 2: 他のチームは番号から階層（2〜4）と強さ（40〜79）を決める]
#   引数: [teams: 配布版のチームの選択データの配列]
#   戻り値: [Array: team_id・tier・strength を持つ辞書の一覧]
# }
func _roster(teams: Array) -> Array:
	var roster: Array = []
	for index: int in teams.size():
		var raw: Dictionary = teams[index] as Dictionary
		roster.append({"team_id": str(raw.get("id", "")), "tier": 2 + index % 3, "strength": 40.0 + float((index * 7) % 40)})
	var club_entry: Dictionary = roster[0] as Dictionary
	club_entry["tier"] = 2
	club_entry["strength"] = 50.0
	return roster


# {
#   責務: [_offer_list: 候補の一覧を比べられる辞書の一覧にします]
#   処理: [1: 各候補を保存の辞書へ変える]
#   引数: [offers: 候補の一覧]
#   戻り値: [Array: 候補の保存の辞書の一覧]
# }
func _offer_list(offers: Array[PracticeMatchOffer]) -> Array:
	var rows: Array = []
	for offer: PracticeMatchOffer in offers:
		rows.append(offer.to_dictionary())
	return rows


# {
#   責務: [_events: 試合の結果の出来事を、型付きの辞書の配列として複製します]
#   処理: [1: match_actions の辞書だけを複製して入れる]
#   引数: [result: 試合の結果の辞書]
#   戻り値: [Array[Dictionary]: 出来事の一覧]
# }
func _events(result: Dictionary) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for item: Variant in result.get("match_actions", []) as Array:
		if item is Dictionary:
			events.append((item as Dictionary).duplicate(true))
	return events


# {
#   責務: [_snapshot: 反映の前後で比べるための、変わってはいけない項目と変わってよい項目の要約を作ります]
#   処理: [1: リーグの試合の辞書・支持率と経営・今季の記録・警告と出場停止を JSON にする; 2: 選手の状態の全体を JSON にする]
#   引数: [state: キャンペーンの状態; league: リーグ状態]
#   戻り値: [Dictionary: league・club・records・warnings・player_states（比べる文字列）]
# }
func _snapshot(state: CampaignState, league: LeagueSeasonState) -> Dictionary:
	var records: Array = []
	var warnings: Array = []
	var keys: Array = state.player_campaign_states.keys()
	keys.sort()
	for key: Variant in keys:
		var entry: Dictionary = state.player_campaign_states[str(key)] as Dictionary
		records.append(PlayerSeasonRecord.of(entry, state.season))
		var parsed: Dictionary = PlayerAvailabilityState.read(entry)
		var availability: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
		warnings.append([availability.yellow_cards_by_competition, availability.suspended_matches_by_competition, availability.suspension_weeks_by_competition])
	return {
		"league": JSON.stringify(league.fixtures),
		"club": _economy_json(state),
		"records": JSON.stringify(records),
		"warnings": JSON.stringify(warnings),
		"player_states": JSON.stringify(state.player_campaign_states),
	}


# {
#   責務: [_fatigue_total: 全選手の疲労の合計を返します（比べるための値）]
#   処理: [1: 各選手の稼働の状態を読み、疲労を足す]
#   引数: [state: キャンペーンの状態]
#   戻り値: [float: 疲労の合計]
# }
func _fatigue_total(state: CampaignState) -> float:
	var total: float = 0.0
	for key: Variant in state.player_campaign_states:
		var parsed: Dictionary = PlayerAvailabilityState.read(state.player_campaign_states[str(key)])
		total += (parsed["state"] as PlayerAvailabilityState).fatigue
	return total


# {
#   責務: [_check_small_pool: 相手が少ない時（自クラブだけ・一つだけ・自クラブが無い・強さが0）でも候補が壊れず、0除算もしないことを確かめます]
#   処理: [1: 自クラブだけの候補は空; 2: 自クラブと一つの相手なら候補は最大一件; 3: 自クラブが無い・自クラブの強さが0以下なら空; 4: 相手の強さが0の候補は除く]
#   引数: [state: キャンペーンの状態（週は練習試合を選べる週）; service: 練習試合の窓口; roster: 配布版の候補の一覧]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_small_pool(base: CampaignState, service: PracticeMatchService, roster: Array) -> void:
	# 練習試合の後の週では候補が出ないため、選べる週の複製で確かめます。
	var state: CampaignState = base.copy()
	state.week = WeekState.new()
	var long_offers: Array[PracticeMatchOffer] = service.build_offers(state, roster, 90)
	_expect(not long_offers.is_empty() and long_offers[0].duration_minutes == 90, "係数で選べる90分の候補を作れる")
	_expect(service.build_offers(state, roster, 60).is_empty(), "係数で選べない時間（60分）の候補は作らない")
	var long_state: CampaignState = state.copy()
	if not long_offers.is_empty():
		_expect(service.select_offer(long_state, long_offers, long_offers[0].offer_id) == OK, "90分の候補を選べる")
		var long_request: Dictionary = service.build_match_request(long_state, long_offers[0], {})
		_expect(long_request["ok"] as bool and (long_request["step_limit"] as int) == 18000, "90分の依頼は刻み上限が公式戦と同じ（18000）")
	var own_only: Array = [roster[0]]
	_expect(service.build_offers(state, own_only).is_empty(), "自クラブだけの候補は空で壊れない")
	var one_rival: Array = [roster[0], roster[1]]
	_expect(service.build_offers(state, one_rival).size() <= 1, "相手が一つなら候補は一件まで")
	var without_club: Array = roster.slice(1)
	_expect(service.build_offers(state, without_club).is_empty(), "自クラブの無い候補は空")
	var zero_own: Array = roster.duplicate(true)
	(zero_own[0] as Dictionary)["strength"] = 0.0
	_expect(service.build_offers(state, zero_own).is_empty(), "自クラブの強さが0なら候補は空（0除算しない）")
	var zero_rival: Array = roster.duplicate(true)
	(zero_rival[1] as Dictionary)["strength"] = 0.0
	for offer: PracticeMatchOffer in service.build_offers(state, zero_rival):
		_expect(offer.opponent_team_id != str((zero_rival[1] as Dictionary)["team_id"]), "強さが0の相手は候補に出ない")


# {
#   責務: [_economy_json: クラブの経営の部分（連携の値を除く）を比べられる文字列にします]
#   処理: [1: クラブの状態が辞書なら複製し、連携の項目を外す; 2: JSONの文字列にする]
#   引数: [state: キャンペーンの状態]
#   戻り値: [String: 経営の部分のJSON]
# }
func _economy_json(state: CampaignState) -> String:
	if not state.club_state is Dictionary:
		return JSON.stringify(state.club_state)
	var section: Dictionary = (state.club_state as Dictionary).duplicate(true)
	section.erase(TeamCohesionState.KEY)
	return JSON.stringify(section)


# {
#   責務: [_load_of: 自クラブの体力の出来事の走行距離の合計（出場の入力量）を返します]
#   処理: [1: 自クラブの体力の出来事だけを選ぶ; 2: 走行距離を足す]
#   引数: [events: 試合の出来事の辞書の配列; club_id: 自クラブのID]
#   戻り値: [float: 走行距離の合計]
# }
func _load_of(events: Array[Dictionary], club_id: String) -> float:
	var total: float = 0.0
	for event: Dictionary in events:
		if str(event.get("team_id", "")) != club_id or str(event.get("event_type", "")) != AvailabilityMatchService.STAMINA_EVENT:
			continue
		var metadata: Variant = event.get("metadata")
		if metadata is Dictionary and (metadata as Dictionary).get("distance") is float:
			total += (metadata as Dictionary)["distance"] as float
	return total


# {
#   責務: [_check_after_official: 公式戦を一度記録して週を進めた後で、練習試合の疲労の倍率・丸め・怪我・取り消しを確かめます（#168）]
#   処理: [1: 実際のチーム2つで公式戦を一試合計算して記録し、advance_week で次の週へ進める（公式戦の無い週）; 2: 格上の相手（強さ80・自クラブ50）の候補を作り選ぶ; 3: 怪我・取り消し・週の進行の確認を複製で行う; 4: 同じ試合の記録を負荷の倍率1.15と1.0で反映して比べる; 5: 課題の数の丸めを確かめる]
#   引数: [teams: 配布版のチームの選択データ（2つ以上）; env: 係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_after_official(teams: Array, env: Dictionary) -> void:
	var club_raw: Dictionary = teams[0] as Dictionary
	var rival_raw: Dictionary = teams[1] as Dictionary
	var club_id: String = str(club_raw.get("id", ""))
	var rival_id: String = str(rival_raw.get("id", ""))
	var club: Dictionary = TransferPlayerIds.scope_choice(club_id, club_raw)
	var rival: Dictionary = TransferPlayerIds.scope_choice(rival_id, rival_raw)
	var league: LeagueSeasonState = LeagueSeasonState.new()
	league.year = 1
	league.day = 1
	league.choices_by_id = {club_id: club, rival_id: rival}
	var fixture: Dictionary = {"id": "fx_after", "year": 1, "day": 3, "home_id": club_id, "away_id": rival_id, "played": false}
	league.fixtures = [fixture]
	var economy: ClubEconomyService = ClubEconomyService.new(env["club_rules"] as ClubEconomyRules)
	var training: TrainingService = TrainingService.new(CampaignService.new(null), env["recipes"] as TrainingRecipeCatalog)
	var growth: PlayerGrowthService = PlayerGrowthService.new(env["growth"] as GrowthCurveCatalog)
	var transfer: TransferService = TransferService.new(env["transfer_rules"] as TransferRules, economy, training, growth)
	var campaign: CampaignService = CampaignService.new(CampaignCalendar.new(league))
	var created: Dictionary = campaign.create_campaign(CAMPAIGN_ID, CAMPAIGN_SEED, 1, club_id, LEAGUE_NAME)
	_expect(created["ok"] as bool, "週の試験の新しいキャンペーンを作れる: " + str(created["error"]))
	if not (created["ok"] as bool):
		return
	var state: CampaignState = created["state"] as CampaignState
	var registered: Dictionary = transfer.register_team_contracts(state, club)
	_expect(registered["ok"] as bool, "週の試験で実際のチームを登録できる: " + str(registered["error"]))
	var rewards: MatchTaskRewardService = MatchTaskRewardService.new(env["tasks"] as TrainingTaskCatalog)
	var availability: AvailabilityMatchService = AvailabilityMatchService.new(env["fatigue"] as FatigueRules)
	var cohesion: CohesionMatchService = CohesionMatchService.new(env["cohesion"] as CohesionRules)
	var matches: CampaignMatchService = CampaignMatchService.new(campaign, rewards, availability, economy, cohesion)
	var played: Dictionary = LeagueMatchSimulator.play_match(fixture, club, rival, LeagueMatchSimulator.DEFAULT_STEP_LIMIT, 1.0, Callable(), true)
	LeagueSeasonProgress.apply_headless_results(league, [played])
	var accepted: Dictionary = matches.record_official_match(state, league, "fx_after", played, 50.0, 50.0)
	_expect(accepted["ok"] as bool, "週の試験の公式戦を記録できる: " + str(accepted["error"]))
	var advanced: CampaignAdvanceResult = campaign.advance_week(state)
	_expect(advanced.ok, "公式戦の後に次の週へ進める: " + advanced.reason)
	if not advanced.ok or not state.week.official_fixture_id.is_empty():
		_expect(false, "次の週は公式戦が無く練習試合を選べる")
		return
	var rules: PracticeMatchRules = (PracticeMatchRules.load_from_path(PracticeMatchRules.DEFAULT_PATH)["rules"]) as PracticeMatchRules
	var service: PracticeMatchService = PracticeMatchService.new(rules, rewards, availability, cohesion, campaign)
	var roster: Array = [{"team_id": club_id, "tier": 2, "strength": 50.0}, {"team_id": rival_id, "tier": 2, "strength": 80.0}]
	var offers: Array[PracticeMatchOffer] = service.build_offers(state, roster)
	_expect(offers.size() == 1 and offers[0].opponent_team_id == rival_id, "格上の相手（強さ80）の候補が一件出る")
	if offers.size() != 1:
		return
	var offer: PracticeMatchOffer = offers[0]
	_expect(is_equal_approx(offer.fatigue_multiplier, 1.15) and is_equal_approx(offer.reward_multiplier, 1.5), "格上（比1.6）の疲労の倍率は1.15、報酬の倍率は1.5（%.2f・%.2f）" % [offer.fatigue_multiplier, offer.reward_multiplier])
	_expect(service.select_offer(state, offers, offer.offer_id) == OK, "格上の相手の候補を選べる")
	_check_eligibility(state, service, club, campaign)

	# 同じ試合の記録を、負荷の倍率1.15（本体）と1.0（比較）で反映して比べます。
	# 公式戦の後に怪我をした選手は練習試合に出せないため、出られる選手だけで依頼を作ります。
	var fit: Array = []
	var eligible: Array[String] = service.eligible_player_ids(state, club["starters"] as Array)
	for record: Variant in club["starters"] as Array:
		if eligible.has(TransferPlayerIds.player_id_of(record as Dictionary)):
			fit.append(record)
	var request: Dictionary = service.build_match_request(state, offer, {"starters": fit})
	_expect(request["ok"] as bool, "出られる先発だけなら依頼を作れる: " + str(request["error"]))
	if not (request["ok"] as bool):
		return
	var match_result: Dictionary = LeagueMatchSimulator.play_match(request["fixture"] as Dictionary, club, rival, request["step_limit"] as int, 1.0, Callable(), true)
	var events: Array[Dictionary] = _events(match_result)
	var scaled: CampaignState = state.copy()
	var plain: CampaignState = state.copy()
	plain.week.practice_offer["fatigue_multiplier"] = 1.0
	var before: Dictionary = _levels(state, club["starters"] as Array)
	var applied_scaled: Dictionary = service.apply_result(scaled, match_result, events)
	var applied_plain: Dictionary = service.apply_result(plain, match_result, events)
	_expect(applied_scaled["ok"] as bool and applied_plain["ok"] as bool, "同じ試合を二通りの倍率で反映できる: %s / %s" % [applied_scaled["error"], applied_plain["error"]])
	if applied_scaled["ok"] as bool and applied_plain["ok"] as bool:
		var scaled_levels: Dictionary = _levels(scaled, club["starters"] as Array)
		var plain_levels: Dictionary = _levels(plain, club["starters"] as Array)
		var ratios: Array[float] = []
		for player_id: Variant in before:
			var gain_plain: float = (plain_levels[player_id] as float) - (before[player_id] as float)
			var gain_scaled: float = (scaled_levels[player_id] as float) - (before[player_id] as float)
			if gain_plain > 0.001 and (scaled_levels[player_id] as float) < 100.0:
				ratios.append(gain_scaled / gain_plain)
		_expect(not ratios.is_empty(), "疲労が上限に張り付かない選手がいて比を確かめられる")
		var all_close: bool = true
		for value: float in ratios:
			all_close = all_close and absf(value - 1.15) < 0.001
		_expect(all_close, "格上の相手では疲労と怪我の負荷が1.15倍（%d人で確認）" % ratios.size())
		_expect((applied_scaled["token_count"] as int) == (applied_plain["token_count"] as int), "疲労の倍率は課題の数に効かない")
		print("  疲労の倍率の確認: 比1.6の試合で疲労の増え方の比 = %s" % str(ratios.slice(0, 3)))
	_check_rounding(events, env, rewards, club_id)


# {
#   責務: [_check_eligibility: 怪我の選手の拒否・選手の一覧・取り消し・週の進行による選択の消去を、複製の状態で確かめます（#168）]
#   処理: [1: 先発の一人に怪我を入れ、依頼が理由つきで拒否されることを見る; 2: 出られる選手の一覧から怪我の選手が外れることを見る; 3: 選択を取り消し、二度目は拒否され、選び直せることを見る; 4: 選んだまま advance_week で進めると選択が消え、報酬と履歴が増えないことを見る]
#   引数: [state: 選んだ後のキャンペーンの状態（書き換えない）; service: 練習試合の窓口; club: 自クラブの選択データ; campaign: 週を進める窓口]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_eligibility(state: CampaignState, service: PracticeMatchService, club: Dictionary, campaign: CampaignService) -> void:
	var copy: CampaignState = state.copy()
	var starters: Array = club["starters"] as Array
	var player_id: String = TransferPlayerIds.player_id_of(starters[0] as Dictionary)
	var entry: Dictionary = copy.player_campaign_states[player_id] as Dictionary
	var parsed: Dictionary = PlayerAvailabilityState.read(entry)
	var injured: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
	injured.injury_id = "strain"
	injured.injury_weeks_remaining = 1
	injured.write(entry)
	var offer: PracticeMatchOffer = PracticeMatchOffer.from_dictionary(copy.week.practice_offer)["offer"] as PracticeMatchOffer
	var blocked: Dictionary = service.build_match_request(copy, offer, {"starters": starters})
	_expect(not (blocked["ok"] as bool) and str(blocked["error"]).find(player_id) >= 0, "怪我の選手を先発に入れた依頼は理由つきで拒否される: " + str(blocked["error"]))
	_expect(not service.eligible_player_ids(copy, starters).has(player_id), "出られる選手の一覧から怪我の選手が外れる")
	_expect(service.cancel_offer(copy) == OK and copy.week.practice_fixture_id.is_empty(), "試合の前に選んだ練習試合を取り消せる")
	_expect(service.cancel_offer(copy) == ERR_DOES_NOT_EXIST, "取り消した後の二度目の取り消しは拒否される")
	var again: Array[PracticeMatchOffer] = [offer]
	_expect(service.select_offer(copy, again, offer.offer_id) == OK, "取り消した後に選び直せる")
	var tokens_before: int = copy.training_tokens.size()
	var history_before: int = copy.practice_history.size()
	var advanced: CampaignAdvanceResult = campaign.advance_week(copy)
	_expect(advanced.ok and copy.week.practice_fixture_id.is_empty(), "選んだまま週を進めると選択は消える")
	_expect(copy.training_tokens.size() == tokens_before and copy.practice_history.size() == history_before, "選んだまま進めた週は報酬も履歴も増えない")


# {
#   責務: [_check_rounding: 練習試合の課題の数の平均が、倍率どおりになることを確かめます（端数の抽選の確認）]
#   処理: [1: 倍率ごとに試合IDを変えて400回の反映を作り、課題の数の平均を出す; 2: 基準の数と練習試合の係数と倍率の積との差を見る]
#   引数: [events: 実際の試合の出来事; env: 係数; rewards: 課題の報酬の窓口; club_id: 自クラブのID]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_rounding(events: Array[Dictionary], env: Dictionary, rewards: MatchTaskRewardService, club_id: String) -> void:
	for multiplier: float in [1.0, 0.8, 0.6, 0.5]:
		var total: int = 0
		for index: int in 400:
			var context: RewardContext = RewardContext.new(false, 50.0, 50.0, CAMPAIGN_SEED, 1, 1)
			context.reward_multiplier = multiplier
			var tokens: Array[TrainingTaskToken] = rewards.build_rewards({"match_id": "round-%d" % index, "own_team_id": club_id}, events, context)
			total += tokens.size()
		var average: float = float(total) / 400.0
		var expected: float = float(MatchTaskRewardService.BASE_COUNT) * MatchTaskRewardService.PRACTICE_FACTOR * multiplier
		_expect(absf(average - expected) < 0.12, "倍率%.1fの練習試合の課題の数の平均が倍率どおり（平均%.3f・期待%.3f）" % [multiplier, average, expected])
		print("  丸めの確認: 倍率%.1f 平均%.3f 期待%.3f" % [multiplier, average, expected])


# {
#   責務: [_levels: 先発の選手の疲労を、選手IDから疲労の辞書にします]
#   処理: [1: 先発を順に読む; 2: 選手の状態を読み、疲労を辞書へ入れる]
#   引数: [state: キャンペーンの状態（読むだけ）; starters: 先発の選手の記録の配列]
#   戻り値: [Dictionary: 選手IDから疲労への辞書]
# }
func _levels(state: CampaignState, starters: Array) -> Dictionary:
	var result: Dictionary = {}
	for record: Variant in starters:
		var player_id: String = TransferPlayerIds.player_id_of(record as Dictionary)
		var parsed: Dictionary = PlayerAvailabilityState.read(state.player_campaign_states[player_id])
		result[player_id] = (parsed["state"] as PlayerAvailabilityState).fatigue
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
		print("  失敗: " + detail)
