# {
#   責務: [test_campaign_flow: 新しいキャンペーンから、チームの登録・公式戦の記録・特訓・オファー・週の進行・保存と読み直し・次の試合のチームデータまでを一つの流れとして検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; CAMPAIGN_ID・CAMPAIGN_SEED: 試験のキャンペーン; FIRST_FIXTURE・SECOND_FIXTURE: 試験の公式戦; STEP_LIMIT: 1試合の刻み上限; BUDGET: 試験の年間予算]
#   補足: [同じ種で流れを2回行い、保存の内容（試合の次の段階のチームデータを含む）が同じになることも確かめます。選手IDはキャンペーンの一意のID（クラブID/元のID）に付け直したチームデータで通します。1試合を記録ありで計算するため、実行には数分かかることがあります]
# }
extends SceneTree

const CAMPAIGN_ID: String = "camp_flow"
const CAMPAIGN_SEED: int = 880011
const FIRST_FIXTURE: String = "fx_flow_first"
const SECOND_FIXTURE: String = "fx_flow_second"
const STEP_LIMIT: int = 18000
const BUDGET: int = 5000000
const TACTIC: String = "BALANCE"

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
#   責務: [_run: 配布版の係数を読み、同じ種で流れを2回行って結果が同じことを確かめ、完了の印と終了コードを出します]
#   処理: [1: 配布版の係数と課題・成長のデータを読む（失敗なら失敗として終わる）; 2: チームを3つ選ぶ; 3: 流れを2回行い、保存の内容を比べる; 4: 完了の印を出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	var env: Dictionary = _load_env()
	if env.is_empty():
		print("KADOCALCIO_CAMPAIGN_FLOW_TESTS: %d assertions, %d failures" % [_assertions, _failures + 1])
		quit(1)
		return
	var teams: Array = AiEvaluatorTeams.team_choices()
	_expect(teams.size() >= 3, "3チーム以上が必要です: %d" % teams.size())
	if teams.size() >= 3:
		var first_run: String = _flow(teams, env)
		var second_run: String = _flow(teams, env)
		_expect(first_run != "", "流れを最後まで行える")
		_check_cut_match_clock(teams)
		_expect(first_run == second_run, "同じ種なら保存と次の試合のチームデータが同じになる")
	print("KADOCALCIO_CAMPAIGN_FLOW_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_cut_match_clock: 刻み上限で終わった試合の出場時間が試合の時計と合い、時計を超えないことを確かめます]
#   処理: [1: 刻み上限の試合を一試合行い、終了していないことを見る; 2: 自チームの体力の出来事の分数が時計の分数を超えないことを見る; 3: 最も長く出た選手の分数が時計の分数と一致することを見る]
#   引数: [teams: 配布版のチームの一覧]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_cut_match_clock(teams: Array) -> void:
	var home: Dictionary = teams[0] as Dictionary
	var away: Dictionary = teams[1] as Dictionary
	var home_id: String = str(home.get("id", ""))
	var fixture: Dictionary = {"id": "fx_cut", "year": 1, "day": 1, "home_id": home_id, "away_id": str(away.get("id", "")), "played": false}
	var result: Dictionary = LeagueMatchSimulator.play_match(fixture, home, away, 3000, 1.0, Callable(), true)
	_expect(not (result["fulltime"] as bool), "刻み上限の試合は終了していない")
	var game_minutes: float = (result["game_time"] as float) / 60.0
	var longest: float = 0.0
	for event: Variant in result.get("match_actions", []) as Array:
		var item: Dictionary = event as Dictionary
		if str(item.get("event_type", "")) != "stamina" or str(item.get("team_id", "")) != home_id:
			continue
		var minutes: float = ((item.get("metadata") as Dictionary).get("minutes", 0.0)) as float
		_expect(minutes <= game_minutes + 0.000001, "出場時間は試合の時計を超えない: %f > %f" % [minutes, game_minutes])
		longest = maxf(longest, minutes)
	_expect(absf(longest - game_minutes) < 0.01, "時計で最後まで出た選手の出場時間は試合の時計と一致する: %f と %f" % [longest, game_minutes])


# {
#   責務: [_load_env: 流れの試験に必要な配布版の係数とカタログを読みます]
#   処理: [1: 移籍・経営・疲労・連携・成長・課題・特訓の係数を読む; 2: 読めない物が一つでもあれば空を返す]
#   引数: []
#   戻り値: [Dictionary: 読めた係数の辞書。一つでも読めなければ空の辞書]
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
#   責務: [_flow: 一つのキャンペーンを最初から最後まで進め、保存の内容と次の試合のチームデータの要約を返します]
#   処理: [1: 自クラブ・他クラブ2つを選手IDの付け直しつきで用意し、リーグと窓口を作る; 2: チームを登録し、他クラブの選手を市場へ入れる; 3: 公式戦を記録ありで計算して反映し、一度だけの反映を確かめる; 4: 特訓を行う; 5: 自由契約の獲得と他クラブへの保留のオファーを出す; 6: 週を進める; 7: 保存して読み直す; 8: 次の試合のチームデータを作り、能力・疲労・連携の係数・獲得した選手を確かめる]
#   引数: [teams: 配布版のチームの選択データの配列（3つ以上）; env: _load_env の係数]
#   戻り値: [String: 保存と次の試合のチームデータの要約（比べられる文字列）。途中で失敗した時は空]
# }
func _flow(teams: Array, env: Dictionary) -> String:
	var club_raw: Dictionary = teams[0] as Dictionary
	var rival_raw: Dictionary = teams[1] as Dictionary
	var rival_two_raw: Dictionary = teams[2] as Dictionary
	var club_id: String = str(club_raw.get("id", ""))
	var rival_id: String = str(rival_raw.get("id", ""))
	var rival_two_id: String = str(rival_two_raw.get("id", ""))
	var club: Dictionary = TransferPlayerIds.scope_choice(club_id, club_raw)
	var rival: Dictionary = TransferPlayerIds.scope_choice(rival_id, rival_raw)
	var rival_two: Dictionary = TransferPlayerIds.scope_choice(rival_two_id, rival_two_raw)

	var league: LeagueSeasonState = LeagueSeasonState.new()
	league.year = 1
	league.day = 1
	league.choices_by_id = {club_id: club, rival_id: rival, rival_two_id: rival_two}
	var first: Dictionary = {"id": FIRST_FIXTURE, "year": 1, "day": 3, "home_id": club_id, "away_id": rival_id, "played": false}
	var second: Dictionary = {"id": SECOND_FIXTURE, "year": 1, "day": 10, "home_id": rival_two_id, "away_id": club_id, "played": false}
	league.fixtures = [first, second]

	var economy: ClubEconomyService = ClubEconomyService.new(env["club_rules"] as ClubEconomyRules)
	var training: TrainingService = TrainingService.new(CampaignService.new(null), env["recipes"] as TrainingRecipeCatalog)
	var growth: PlayerGrowthService = PlayerGrowthService.new(env["growth"] as GrowthCurveCatalog)
	var transfer: TransferService = TransferService.new(env["transfer_rules"] as TransferRules, economy, training, growth)
	var campaign: CampaignService = CampaignService.new(CampaignCalendar.new(league), {&"negotiation": TransferWeekPhase.new(transfer)})
	var created: Dictionary = campaign.create_campaign(CAMPAIGN_ID, CAMPAIGN_SEED, 1, club_id, "league_main")
	_expect(created["ok"] as bool, "新しいキャンペーンを作れる: " + str(created["error"]))
	if not (created["ok"] as bool):
		return ""
	var state: CampaignState = created["state"] as CampaignState

	# 1. 自クラブを登録し、予算を置き、他クラブの選手を市場と自由契約へ入れます。
	var registered: Dictionary = transfer.register_team_contracts(state, club)
	_expect(registered["ok"] as bool, "実際のチームを登録できる: " + str(registered["error"]))
	if not (registered["ok"] as bool):
		return ""
	var club_state: ClubState = economy.read_club(state)["club"] as ClubState
	club_state.annual_budget = BUDGET
	_expect(economy.save_club(state, club_state) == OK, "試験の年間予算を置ける")
	for index: int in 3:
		var added: Dictionary = transfer.register_market_player(state, rival_raw["starters"][index] as Dictionary, rival_id, true)
		_expect(added["ok"] as bool, "他クラブの選手を市場へ入れられる: " + str(added["error"]))
	var free_record: Dictionary = rival_two_raw["starters"][0] as Dictionary
	var free_id: String = TransferPlayerIds.player_id_of(TransferPlayerIds.scope_record(rival_two_id, free_record))
	_expect((transfer.register_free_agent(state, free_record, rival_two_id) as Dictionary)["ok"] as bool, "自由契約の選手を登録できる")
	var pool: Dictionary = transfer.refresh_pool(state, state.week_index)
	_expect(pool["ok"] as bool, "今週の候補を作れる: " + str(pool["error"]))

	# 2. 公式戦を記録ありで計算し、リーグで消化してからキャンペーンへ一度だけ反映します。
	var rewards: MatchTaskRewardService = MatchTaskRewardService.new(env["tasks"] as TrainingTaskCatalog)
	var fatigue: AvailabilityMatchService = AvailabilityMatchService.new(env["fatigue"] as FatigueRules)
	var cohesion: CohesionMatchService = CohesionMatchService.new(env["cohesion"] as CohesionRules)
	var matches: CampaignMatchService = CampaignMatchService.new(campaign, rewards, fatigue, economy, cohesion)
	var watched: String = TransferPlayerIds.player_id_of(club["starters"][0] as Dictionary)
	var watched_before: String = JSON.stringify(state.player_campaign_states[watched])
	var result: Dictionary = LeagueMatchSimulator.play_match(first, club, rival, STEP_LIMIT, 1.0, Callable(), true)
	LeagueSeasonProgress.apply_headless_results(league, [result])
	var accepted: Dictionary = matches.record_official_match(state, league, FIRST_FIXTURE, result, 50.0, 50.0)
	_expect(accepted["ok"] as bool, "記録ありの公式戦を反映できる: " + str(accepted["error"]))
	if not (accepted["ok"] as bool):
		return ""
	_expect(JSON.stringify(state.player_campaign_states[watched]) != watched_before, "試合の後に自クラブの選手の状態（疲労・出場）が変わる")
	var season: Dictionary = PlayerSeasonRecord.of(state.player_campaign_states[watched] as Dictionary, 1)
	_expect(season.get("has_minutes", false) as bool and (season.get("minutes", 0) as int) > 0, "出場時間の分数が今季の記録に入る: %s" % str(season))
	_expect((economy.read_club(state)["club"] as ClubState).applied_match_ids.has(FIRST_FIXTURE), "クラブの支持率と収入は試合の一回だけ反映される")
	_expect(state.rewarded_match_ids.has(FIRST_FIXTURE), "受け取り済みの試合IDが入る")
	var cohesion_read: Dictionary = TeamCohesionState.read(state.club_state, club_id, env["cohesion"] as CohesionRules)
	_expect((cohesion_read["ok"] as bool) and not (cohesion_read["state"] as TeamCohesionState).pair_values.is_empty(), "連携の組の値が試合の後に入る")
	var once_text: String = JSON.stringify(CampaignSaveCodec.encode(state))
	var again: Dictionary = matches.record_official_match(state, league, FIRST_FIXTURE, result, 50.0, 50.0)
	_expect(not (again["ok"] as bool), "同じ試合は二度反映されない")
	_expect(JSON.stringify(CampaignSaveCodec.encode(state)) == once_text, "二度目の反映で状態が変わらない（一度だけの反映）")

	# 3. 試合の課題を一つ使って特訓します。
	if state.training_tokens.is_empty():
		_expect(false, "試合の記録から課題が取れる")
		return ""
	var token: TrainingTaskToken = state.training_tokens[0] as TrainingTaskToken
	var task_ids: Array[StringName] = [token.task_id]
	var preview: TrainingPreview = training.preview(state, watched, task_ids)
	_expect(preview.is_valid(), "課題の特訓は検証を通る: %s" % str(preview.validation_errors))
	var trained: TrainingCommitResult = training.commit(state, preview)
	_expect(trained.ok, "課題の特訓を確定できる: " + trained.error)
	_expect(JSON.stringify(state.player_campaign_states[watched]) != watched_before, "特訓で選手の能力が変わる")

	# 4. 自由契約を基準以上の提示で獲得し、他クラブの選手へは保留のオファーを出します。
	var rules: TransferRules = env["transfer_rules"] as TransferRules
	var overall: float = TransferPricing.overall_of(free_record, rules.overall_max)
	var offer_salary: int = TransferPricing.suggested_salary(rules, overall, 0.5, 1.0) * 2
	var signed: Dictionary = transfer.submit_offer(state, free_id, offer_salary)
	_expect(signed.get("accepted", false) as bool, "自由契約は基準以上の提示で即時に獲得できる: " + str(signed))
	var rival_id_player: String = TransferPlayerIds.player_id_of(TransferPlayerIds.scope_record(rival_id, rival_raw["starters"][0] as Dictionary))
	var market: TransferMarketState = transfer.read_market(state)["market"] as TransferMarketState
	var rival_contract: PlayerContract = market.contracts[rival_id_player] as PlayerContract
	var pending: Dictionary = transfer.submit_offer(state, rival_id_player, rival_contract.salary * 2)
	_expect(pending["ok"] as bool, "他クラブの選手へ保留のオファーを出せる: " + str(pending["error"]))

	# 5. 週を進めます（保留のオファーは返答の週に解決されます）。
	var advanced: CampaignAdvanceResult = campaign.advance_week(state)
	_expect(advanced.ok, "公式戦の記録の後は週を進められる: " + advanced.reason)
	if not advanced.ok:
		return ""
	_expect(state.week.official_fixture_id == SECOND_FIXTURE, "次の公式戦は二つ目の試合")

	# 6. 保存して読み直し、同じ内容になることを確かめます。
	var text: String = JSON.stringify(CampaignSaveCodec.encode(state))
	var decoded: Dictionary = CampaignSaveCodec.decode(JSON.parse_string(text))
	_expect(decoded["ok"] as bool, "保存から読み直せる: " + str(decoded["error"]))
	if not (decoded["ok"] as bool):
		return ""
	var reloaded: CampaignState = decoded["state"] as CampaignState
	var reloaded_value: Variant = JSON.parse_string(JSON.stringify(CampaignSaveCodec.encode(reloaded)))
	_expect((reloaded_value == JSON.parse_string(text)) as bool, "読み直した後の保存の内容が同じ")

	# 7. 次の試合へ渡すチームデータに、能力・疲労・連携の係数・獲得した選手が入ることを確かめます。
	var built: Dictionary = transfer.build_club_team_choice(reloaded, club)
	_expect(built["ok"] as bool, "獲得の後も試合用のチームを作れる: " + str(built["error"]))
	if not (built["ok"] as bool):
		return ""
	var team: Dictionary = built["team"] as Dictionary
	var match_team: Dictionary = training.build_match_team(reloaded, team)
	var availability: AvailabilityService = AvailabilityService.new(env["fatigue"] as FatigueRules)
	var availability_team: Dictionary = availability.build_match_team(reloaded, team, training)
	var acquired: Dictionary = _find_record(match_team, free_id)
	_expect(not acquired.is_empty(), "獲得した選手が試合用のチームデータに入る")
	_expect(not _find_record(availability_team, free_id).is_empty(), "疲労の反映の後のチームデータにも獲得した選手が入る")
	var roster: Array = []
	var starter_ids: Array = []
	for list_key: String in ["starters", "bench"]:
		for record: Variant in team.get(list_key, []) as Array:
			var id: String = TransferPlayerIds.player_id_of(record as Dictionary)
			roster.append({"player_id": id, "role": "MF", "zone": "zone_near"})
			if list_key == "starters":
				starter_ids.append(id)
	var fams: Dictionary = {}
	for row: Variant in roster:
		var id: String = str((row as Dictionary)["player_id"])
		var entry: Variant = reloaded.player_campaign_states.get(id)
		fams[id] = PlayerTacticalFamiliarity.read(entry, id)["record"]
	var club_cohesion: TeamCohesionState = TeamCohesionState.read(reloaded.club_state, club_id, env["cohesion"] as CohesionRules)["state"] as TeamCohesionState
	var judgement: Dictionary = CohesionService.new(env["cohesion"] as CohesionRules).judgement_input(club_cohesion, fams, roster, starter_ids, TACTIC)
	_expect((judgement.get("support_move", {}) as Dictionary).has(free_id), "連携の係数の表に獲得した選手が入る")
	_expect(not (fams[free_id] as PlayerTacticalFamiliarity).established, "獲得した選手は新加入として数える")

	return JSON.stringify(CampaignSaveCodec.encode(reloaded)) + "|" + JSON.stringify(judgement) + "|" + JSON.stringify(match_team)


# {
#   責務: [_find_record: 試合用のチームデータから選手IDの記録を探します]
#   処理: [1: 先発と控えを順に見て、選手IDが一致する記録を返す]
#   引数: [team: チームデータ; player_id: 選手ID]
#   戻り値: [Dictionary: 見つかった記録（無ければ空）]
# }
func _find_record(team: Dictionary, player_id: String) -> Dictionary:
	for list_key: String in ["starters", "bench"]:
		for record: Variant in team.get(list_key, []) as Array:
			if TransferPlayerIds.player_id_of(record as Dictionary) == player_id:
				return record as Dictionary
	return {}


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
