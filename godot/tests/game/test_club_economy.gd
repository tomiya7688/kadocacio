# {
#   責務: [test_club_economy: クラブの経営（支持率の変化・規模と予算の式・契約とオファーの確保・二重の反映と締めの拒否・保存と読み直し・古い保存・公式戦からの反映・数シーズンの推移）を検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; CLUB_ID・RIVAL_ID: 試験のクラブ; CAMPAIGN_ID・CAMPAIGN_SEED: 試験のキャンペーン; SIM_MATCHES: 1季の公式戦の数（数シーズンの例）]
#   補足: [リーグの試合は計算せず、得点を直接置きます（試合の計算は別の検査が行います）。数シーズンの推移は SIM 印の行として出します]
# }
extends SceneTree

const CLUB_ID: String = "club_a"
const RIVAL_ID: String = "club_b"
const CAMPAIGN_ID: String = "club_economy_flow"
const CAMPAIGN_SEED: int = 165001
const SIM_MATCHES: int = 30
const SIM_SEASONS: int = 5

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
#   責務: [_run: 係数を読み、各検査を行って完了の印と終了コードを出します]
#   処理: [1: 配布版の係数を読む（失敗なら終了）; 2: 係数の拒否を確かめる; 3: 支持率の変化と範囲を確かめる; 4: 予算と収入の式を確かめる; 5: 規模の上下を確かめる; 6: 契約とオファーの確保を確かめる; 7: 二重の反映と締めの拒否を確かめる; 8: キャンペーンの保存・古い保存・公式戦からの反映を確かめる; 9: 数シーズンの推移を確かめて表示する]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	var loaded: Dictionary = ClubEconomyRules.load_from_path(ClubEconomyRules.DEFAULT_PATH)
	_expect(loaded["ok"] as bool, "配布版の係数が読める: " + str(loaded["error"]))
	if not (loaded["ok"] as bool):
		print("KADOCALCIO_CLUB_ECONOMY_TESTS: %d assertions, %d failures" % [_assertions, _failures + 1])
		quit(1)
		return
	var rules: ClubEconomyRules = loaded["rules"] as ClubEconomyRules
	_check_rules_rejects(rules)
	_check_supporter_changes(rules)
	_check_budget_and_income(rules)
	_check_scale_steps(rules)
	_check_salary_and_offers(rules)
	_check_double_application(rules)
	_check_campaign_flow(rules)
	_check_old_saves(rules)
	_check_long_run(rules)
	print("KADOCALCIO_CLUB_ECONOMY_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_rules_rejects: 係数の読込で不正な値を拒否することを確かめます]
#   処理: [1: 配布版のJSONを辞書として読む; 2: 版・予算の規模の欠落・倍率0・normalの欠落を一つずつ壊して拒否されるか確かめる]
#   引数: [rules: 読めた係数（比較用。使わなくても可）]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_rules_rejects(rules: ClubEconomyRules) -> void:
	_expect(rules.scale_min == 1 and rules.scale_max == 5, "規模の範囲は1〜5")
	_expect(rules.budget_base_by_scale.size() == 5, "規模ごとの基本予算が5つある")
	var version_broken: Dictionary = _payload()
	version_broken["format_version"] = 2
	_expect(not (ClubEconomyRules.from_payload(version_broken)["ok"] as bool), "未対応の版を拒否する")
	var missing_scale: Dictionary = _payload()
	(missing_scale["budget"] as Dictionary)["base_by_scale"] = {"1": 1000, "2": 1600, "3": 2400, "4": 3500}
	_expect(not (ClubEconomyRules.from_payload(missing_scale)["ok"] as bool), "規模5の予算が無ければ拒否する")
	var zero_multiplier: Dictionary = _payload()
	(zero_multiplier["budget"] as Dictionary)["multiplier_min"] = 0
	_expect(not (ClubEconomyRules.from_payload(zero_multiplier)["ok"] as bool), "予算の倍率が0なら拒否する")
	var no_normal: Dictionary = _payload()
	((no_normal["supporter"] as Dictionary)["event_multipliers"] as Dictionary).erase("normal")
	_expect(not (ClubEconomyRules.from_payload(no_normal)["ok"] as bool), "normalの重要度が無ければ拒否する")
	var bad_order: Dictionary = _payload()
	(bad_order["scale"] as Dictionary)["down_rating"] = 90.0
	_expect(not (ClubEconomyRules.from_payload(bad_order)["ok"] as bool), "規模の下の境目が上以上なら拒否する")


# {
#   責務: [_check_supporter_changes: 勝ち分け負けの変化、強さの比による加減、練習試合の0、範囲の収め、重要度の倍率を確かめます]
#   処理: [1: 同格の勝ち分け負けの値を見る; 2: 格上に勝つ変化が同格より大きいことを見る; 3: 格下に負ける変化が同格より小さいことを見る; 4: 練習試合は変化0で反映されないことを見る; 5: 範囲の上と下で収まることを見る; 6: 重要度の倍率を見る]
#   引数: [rules: 係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_supporter_changes(rules: ClubEconomyRules) -> void:
	var win_equal: float = SupporterService.delta(rules, "win", 100.0, 100.0, "normal")
	var draw_equal: float = SupporterService.delta(rules, "draw", 100.0, 100.0, "normal")
	var loss_equal: float = SupporterService.delta(rules, "loss", 100.0, 100.0, "normal")
	_expect(_near(win_equal, 1.0), "同格の勝ちは+1.0: %f" % win_equal)
	_expect(_near(draw_equal, 0.1), "同格の分けは+0.1: %f" % draw_equal)
	_expect(_near(loss_equal, -0.8), "同格の負けは-0.8: %f" % loss_equal)
	var win_stronger: float = SupporterService.delta(rules, "win", 100.0, 150.0, "normal")
	_expect(win_stronger > win_equal, "格上に勝つ変化は同格の勝ちより大きい: %f > %f" % [win_stronger, win_equal])
	_expect(_near(win_stronger, 1.8), "格上に勝つ変化は最大+1.8（基本+0.8の加算）: %f" % win_stronger)
	var win_weaker: float = SupporterService.delta(rules, "win", 100.0, 50.0, "normal")
	_expect(_near(win_weaker, 1.0), "格下に勝つ変化は加算しない: %f" % win_weaker)
	var loss_weaker: float = SupporterService.delta(rules, "loss", 100.0, 50.0, "normal")
	_expect(loss_weaker < loss_equal, "格下に負ける変化は同格の負けより小さい: %f < %f" % [loss_weaker, loss_equal])
	_expect(_near(loss_weaker, -1.6), "格下に負ける変化は最大-1.6: %f" % loss_weaker)
	var loss_stronger: float = SupporterService.delta(rules, "loss", 100.0, 150.0, "normal")
	_expect(_near(loss_stronger, -0.8), "格上に負けた時は同格と同じ-0.8: %f" % loss_stronger)
	_expect(_near(SupporterService.delta(rules, "win", 100.0, 100.0, "important"), 1.5), "重要な試合の勝ちは倍率1.5")
	_expect(SupporterService.apply(rules, 99.5, 1.8) == 100.0, "支持率は上限の100で止まる")
	_expect(SupporterService.apply(rules, 0.5, -1.6) == 0.0, "支持率は下限の0で止まる")
	var service: ClubEconomyService = ClubEconomyService.new(rules)
	var club: ClubState = _club(rules, 50.0, 3, 8)
	var practice: Dictionary = service.apply_official_result(club, _fixture("fx_p", CLUB_ID, RIVAL_ID, 3, 0), _context(100.0, 100.0, false), "normal")
	_expect(practice["ok"] as bool and not (practice["official"] as bool), "練習試合は拒否されず、公式の扱いにもしない")
	_expect(club.supporter_rating == 50.0 and club.season_income == 0 and club.applied_match_ids.is_empty(), "練習試合では支持率・収入・記録を変えない")
	var official: Dictionary = service.apply_official_result(club, _fixture("fx_1", CLUB_ID, RIVAL_ID, 2, 1), _context(100.0, 100.0, true), "normal")
	_expect(official["ok"] as bool and _near(official["delta"] as float, 1.0), "公式戦の勝ちは支持率+1.0: %s" % str(official["delta"]))
	_expect(_near(club.supporter_rating, 51.0), "反映後の支持率は51.0")
	_expect(club.season_income == 80, "同格・支持率50の収入は規模3の80: %d" % club.season_income)


# {
#   責務: [_check_budget_and_income: 予算と収入の式を整数の正解どおりに確かめます]
#   処理: [1: 規模と支持率の組ごとに予算の正解を比べる; 2: 収入の正解を比べる]
#   引数: [rules: 係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_budget_and_income(rules: ClubEconomyRules) -> void:
	_expect(ClubEconomyService.budget_for(rules, 3, 50.0) == 2400, "予算: 規模3・支持率50は2400")
	_expect(ClubEconomyService.budget_for(rules, 3, 75.0) == 2580, "予算: 規模3・支持率75は2580")
	_expect(ClubEconomyService.budget_for(rules, 1, 0.0) == 850, "予算: 規模1・支持率0は850")
	_expect(ClubEconomyService.budget_for(rules, 5, 100.0) == 5750, "予算: 規模5・支持率100は5750")
	_expect(ClubEconomyService.budget_for(rules, 2, 20.0) == 1456, "予算: 規模2・支持率20は1456")
	_expect(ClubEconomyService.budget_for(rules, 4, 50.0) == 3500, "予算: 規模4・支持率50は3500")
	_expect(ClubEconomyService.income_for(rules, 3, 50.0) == 80, "収入: 規模3・支持率50は80")
	_expect(ClubEconomyService.income_for(rules, 5, 100.0) == 192, "収入: 規模5・支持率100は192")


# {
#   責務: [_check_scale_steps: 季の締めで規模が上下に最大1だけ動き、範囲と条件を守ることを確かめます]
#   処理: [1: 支持率の上の境目と目標達成で+1されることを見る; 2: 上限で止まることを見る; 3: 下の境目と未達で-1されることを見る; 4: 条件が揃わない時は変えないことを見る; 5: 下限で止まることを見る; 6: 予算が新しい規模と支持率で求め直されることを見る]
#   引数: [rules: 係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_scale_steps(rules: ClubEconomyRules) -> void:
	var service: ClubEconomyService = ClubEconomyService.new(rules)
	var up: ClubState = _club(rules, 80.0, 2, 8)
	var up_result: Dictionary = service.close_season(up, {"season": 1, "final_rank": 3})
	_expect((up_result["scale_after"] as int) == 3 and up.club_scale == 3, "支持率80・目標達成で規模は2から3へ1だけ上がる")
	_expect((up_result["budget_after"] as int) == 2616, "規模3・支持率80の予算は2616: %s" % str(up_result["budget_after"]))
	var capped: ClubState = _club(rules, 100.0, 5, 8)
	_expect(((service.close_season(capped, {"season": 1, "final_rank": 1}))["scale_after"] as int) == 5, "規模5は上限で止まる")
	var unmet_high: ClubState = _club(rules, 80.0, 3, 8)
	_expect(((service.close_season(unmet_high, {"season": 1, "final_rank": 9}))["scale_after"] as int) == 3, "支持率が高くても目標未達なら規模は変えない")
	var down: ClubState = _club(rules, 20.0, 3, 8)
	var down_result: Dictionary = service.close_season(down, {"season": 1, "final_rank": 9})
	_expect((down_result["scale_after"] as int) == 2 and down.club_scale == 2, "支持率20・目標未達で規模は3から2へ1だけ下がる")
	_expect((down_result["budget_after"] as int) == 1456, "規模2・支持率20の予算は1456: %s" % str(down_result["budget_after"]))
	var floor_club: ClubState = _club(rules, 0.0, 1, 8)
	_expect(((service.close_season(floor_club, {"season": 1, "final_rank": 10}))["scale_after"] as int) == 1, "規模1は下限で止まる")
	var middle: ClubState = _club(rules, 50.0, 3, 8)
	_expect(((service.close_season(middle, {"season": 1, "final_rank": 1}))["scale_after"] as int) == 3, "支持率50・目標達成では規模は変わらない")


# {
#   責務: [_check_salary_and_offers: 年俸の契約の超過の拒否と、オファーの確保から取り消しまでの予算の増減を確かめます]
#   処理: [1: 使える予算を超える契約を拒否し、状態が変わらないことを見る; 2: 予算ちょうどの契約を受け付ける; 3: オファーの確保で使える予算が減ることを見る; 4: 同じIDと超過の確保を拒否する; 5: 取り消しで予算が元に戻り、二度目の取り消しを拒否する]
#   引数: [rules: 係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_salary_and_offers(rules: ClubEconomyRules) -> void:
	var service: ClubEconomyService = ClubEconomyService.new(rules)
	var club: ClubState = _club(rules, 50.0, 3, 8)
	var before: Dictionary = club.to_section()
	_expect(not service.can_commit_salary(club, 2401), "予算を超える年俸は契約できないと判定する")
	_expect(service.commit_salary(club, 2401) == ERR_UNAVAILABLE, "予算を超える年俸の契約は拒否する")
	_expect(club.to_section() == before, "拒否された契約では状態が変わらない")
	_expect(service.commit_salary(club, 2400) == OK and club.available_budget() == 0, "予算ちょうどの契約は受け付け、使える予算は0")
	_expect(service.commit_salary(club, 1) == ERR_UNAVAILABLE, "使える予算が0なら1の契約も拒否する")
	var offers: ClubState = _club(rules, 50.0, 3, 8)
	_expect(service.reserve_offer(offers, "offer_a", 1000) == OK, "オファーの確保を受け付ける")
	_expect(offers.available_budget() == 1400 and offers.cash_reserved_for_offers == 1000, "確保すると使える予算が1400へ減る")
	_expect(service.reserve_offer(offers, "offer_b", 1500) == ERR_UNAVAILABLE, "使える予算を超える確保は拒否する")
	_expect(service.reserve_offer(offers, "offer_a", 100) == ERR_ALREADY_EXISTS, "同じオファーIDの二重の確保は拒否する")
	_expect(service.release_offer_reserve(offers, "offer_a") == OK and offers.available_budget() == 2400, "取り消しで使える予算が2400へ戻る")
	_expect(service.release_offer_reserve(offers, "offer_a") == ERR_DOES_NOT_EXIST, "同じオファーの二度目の取り消しは拒否する")
	_expect(offers.cash_reserved_for_offers == 0 and offers.offer_reserves.is_empty(), "取り消し後は確保の合計と辞書が空に戻る")


# {
#   責務: [_check_double_application: 同じ公式戦の二重の反映と、同じ季の二重の締めが拒否され、一度だけ効くことを確かめます]
#   処理: [1: 同じ試合の二度目の反映が拒否され、支持率・収入が変わらないことを見る; 2: 季の締めを二度行い、二度目が拒否されることを見る; 3: 締めの年俸の支払いが一度だけ数えられることを見る; 4: 過去の季の締めを拒否する]
#   引数: [rules: 係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_double_application(rules: ClubEconomyRules) -> void:
	var service: ClubEconomyService = ClubEconomyService.new(rules)
	var club: ClubState = _club(rules, 50.0, 3, 8)
	var fixture: Dictionary = _fixture("fx_dup", CLUB_ID, RIVAL_ID, 1, 0)
	_expect((service.apply_official_result(club, fixture, _context(100.0, 100.0, true), "normal")["ok"] as bool), "初回の反映は受け付ける")
	var after_first: Dictionary = club.to_section()
	var second: Dictionary = service.apply_official_result(club, fixture, _context(100.0, 100.0, true), "normal")
	_expect(not (second["ok"] as bool), "同じ試合の二度目の反映は拒否する")
	_expect(club.to_section() == after_first, "拒否された二度目の反映では状態が変わらない")
	club.committed_salary = 1000
	var closed: Dictionary = service.close_season(club, {"season": 1, "final_rank": 1})
	_expect(closed["ok"] as bool and (closed["season_expense"] as int) == 1000, "季の締めで年俸が1000として数えられる")
	var closed_again: Dictionary = service.close_season(club, {"season": 1, "final_rank": 1})
	_expect(not (closed_again["ok"] as bool), "同じ季の二度目の締めは拒否する")
	_expect(club.last_closed_season == 1 and club.season_income == 0, "二度目の締めで締め済みの季と収入が変わらない")
	_expect(not (service.close_season(club, {"season": 0, "final_rank": 1})["ok"] as bool), "季0の締めは拒否する")


# {
#   責務: [_check_campaign_flow: キャンペーンの状態で、公式戦の反映が一度だけ効くこと、保存の前後で同じ結果になること、読み直した後も二重が拒否されることを確かめます]
#   処理: [1: リーグと第1週のキャンペーンを作る; 2: CampaignMatchServiceに経営サービスを渡して公式戦を記録し、支持率と収入が1回だけ変わることを見る; 3: 二度目の記録が拒否され状態が変わらないことを見る; 4: 保存して読み直し、経営の項目が同じことを見る; 5: 読み直した状態へ次の試合を反映した結果が元と同じことを見る]
#   引数: [rules: 係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_campaign_flow(rules: ClubEconomyRules) -> void:
	var league: LeagueSeasonState = LeagueSeasonState.new()
	league.year = 1
	league.day = 1
	league.fixtures = [_unplayed_fixture("fx_first", 3, CLUB_ID, RIVAL_ID), _unplayed_fixture("fx_second", 10, RIVAL_ID, CLUB_ID)]
	var calendar: CampaignCalendar = CampaignCalendar.new(league)
	var campaign: CampaignService = CampaignService.new(calendar)
	var created: Dictionary = campaign.create_campaign(CAMPAIGN_ID, CAMPAIGN_SEED, 1, CLUB_ID, "league_main")
	_expect(created["ok"] as bool, "キャンペーンを作れる: " + str(created["error"]))
	if not (created["ok"] as bool):
		return
	var state: CampaignState = created["state"] as CampaignState
	var catalog_loaded: Dictionary = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)
	_expect(catalog_loaded["ok"] as bool, "課題カタログが読める")
	if not (catalog_loaded["ok"] as bool):
		return
	var rewards: MatchTaskRewardService = MatchTaskRewardService.new(catalog_loaded["catalog"] as TrainingTaskCatalog)
	var economy: ClubEconomyService = ClubEconomyService.new(rules)
	var matches: CampaignMatchService = CampaignMatchService.new(campaign, rewards, null, economy)
	# 消化した公式戦（2対1で勝ち）を作り、リーグ側の結果として置きます。
	_play(league, "fx_first", 2, 1)
	var accepted: Dictionary = matches.record_official_match(state, league, "fx_first", {"match_actions": []}, 100.0, 100.0)
	_expect(accepted["ok"] as bool, "消化した公式戦はクラブの反映を含めて記録できる: " + str(accepted["error"]))
	var first_read: Dictionary = economy.read_club(state)
	var club_after_first: ClubState = first_read["club"] as ClubState
	_expect(_near(club_after_first.supporter_rating, 51.0), "公式戦の勝ちで支持率が51.0になる: %f" % club_after_first.supporter_rating)
	_expect(club_after_first.season_income == 80, "公式戦の収入が今季に80入る: %d" % club_after_first.season_income)
	var before_second: String = JSON.stringify(CampaignSaveCodec.encode(state))
	var refused: Dictionary = matches.record_official_match(state, league, "fx_first", {"match_actions": []}, 100.0, 100.0)
	_expect(not (refused["ok"] as bool), "同じ公式戦の二度目の記録は拒否する")
	_expect(JSON.stringify(CampaignSaveCodec.encode(state)) == before_second, "拒否された二度目の記録では状態が変わらない")
	# 保存して読み直し、経営の項目と次の反映の結果が元と同じことを確かめます。
	var encoded: Dictionary = CampaignSaveCodec.encode(state)
	var decoded: Dictionary = CampaignSaveCodec.decode(JSON.parse_string(JSON.stringify(encoded)))
	_expect(decoded["ok"] as bool, "保存の読み直しができる: " + str(decoded["error"]))
	if not (decoded["ok"] as bool):
		return
	var restored: CampaignState = decoded["state"] as CampaignState
	var restored_club: ClubState = economy.read_club(restored)["club"] as ClubState
	_expect(restored_club.to_section() == club_after_first.to_section(), "保存の前後で経営の項目が同じ")
	_play(league, "fx_second", 0, 1)
	var next_original: Dictionary = economy.apply_official_result_to_campaign(state.copy(), league.fixture_by_id("fx_second"), _context(100.0, 100.0, true), "normal")
	var next_restored: Dictionary = economy.apply_official_result_to_campaign(restored.copy(), league.fixture_by_id("fx_second"), _context(100.0, 100.0, true), "normal")
	_expect(next_original["ok"] as bool and next_restored["ok"] as bool, "次の公式戦は元と読み直しの両方で反映できる")
	_expect(is_equal_approx(next_original["supporter_after"] as float, next_restored["supporter_after"] as float) and (next_original["income"] as int) == (next_restored["income"] as int), "保存の前後で次の反映の結果が同じ")
	_expect(economy.apply_official_result_to_campaign(restored, league.fixture_by_id("fx_first"), _context(100.0, 100.0, true), "normal")["ok"] as bool == false, "読み直した状態でも同じ試合の反映は拒否する")


# {
#   責務: [_check_old_saves: 項目の無い古い保存を既定値で読み、型が実数でも結果が変わらず、不正な値は拒否することを確かめます]
#   処理: [1: club_stateがnullなら既定値で読む; 2: 他の項目がある保存では他の項目を残して経営の項目を書く; 3: 一部の項目だけの保存で無い項目が既定値になる; 4: 整数の値が実数で来ても整数として読む; 5: 範囲外や不一致の値を拒否する]
#   引数: [rules: 係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_old_saves(rules: ClubEconomyRules) -> void:
	var economy: ClubEconomyService = ClubEconomyService.new(rules)
	var state: CampaignState = CampaignState.new()
	state.club_id = CLUB_ID
	var defaults: ClubState = economy.read_club(state)["club"] as ClubState
	_expect(defaults.annual_budget == 2400 and defaults.club_scale == 3 and _near(defaults.supporter_rating, 50.0), "項目の無い保存は既定値（予算2400・規模3・支持率50）で読む")
	state.club_state = {"other_item": {"x": 1}}
	_expect(economy.save_club(state, defaults) == OK, "他の項目がある保存へ経営の項目を書ける")
	var other: Variant = (state.club_state as Dictionary).get("other_item")
	_expect(other is Dictionary and ((other as Dictionary)["x"] as int) == 1, "経営の項目を書いても他の項目は残る")
	state.club_state = {"club_economy": {"supporter_rating": 60}}
	var partial: ClubState = economy.read_club(state)["club"] as ClubState
	_expect(_near(partial.supporter_rating, 60.0) and partial.annual_budget == 2472, "一部の項目だけの保存は無い項目を既定値にし、予算は読んだ支持率から求める: %d" % partial.annual_budget)
	state.club_state = {"club_economy": {"annual_budget": 2400.0, "club_scale": 3.0, "season_income": 120.0}}
	var real: ClubState = economy.read_club(state)["club"] as ClubState
	_expect(typeof(real.annual_budget) == TYPE_INT and real.annual_budget == 2400 and real.club_scale == 3 and real.season_income == 120, "整数の値が実数で来ても整数として読む")
	_expect(real.to_section() == (ClubState.from_section(real.to_section(), CLUB_ID, rules)["club"] as ClubState).to_section(), "読み直した項目は同じ保存の形になる")
	state.club_state = {"club_economy": {"supporter_rating": 150.0}}
	_expect(not (economy.read_club(state)["ok"] as bool), "支持率が範囲外の保存は拒否する")
	state.club_state = {"club_economy": {"annual_budget": -1}}
	_expect(not (economy.read_club(state)["ok"] as bool), "予算が負の保存は拒否する")
	state.club_state = {"club_economy": {"offer_reserves": {"a": 5}, "cash_reserved_for_offers": 4}}
	_expect(not (economy.read_club(state)["ok"] as bool), "オファーの確保の合計と保存の値が違う保存は拒否する")
	state.club_state = {"club_economy": {"applied_match_ids": ["x", "x"]}}
	_expect(not (economy.read_club(state)["ok"] as bool), "同じ試合IDが二つある保存は拒否する")
	state.club_state = {"club_economy": {"club_id": "other_club"}}
	_expect(not (economy.read_club(state)["ok"] as bool), "クラブIDが違う保存は拒否する")


# {
#   責務: [_check_long_run: 勝ち続ける・負け続ける・五分のクラブで数シーズン進め、お金と支持率が範囲内に収まり、目に見える推移を出します]
#   処理: [1: 三つの場合を順に行う; 2: 季ごとに予算の8割を契約して30試合を反映し、季を締める; 3: 季ごとの行を SIM 印で出す; 4: 支持率・規模・予算・収支が範囲に収まるか確かめる]
#   引数: [rules: 係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_long_run(rules: ClubEconomyRules) -> void:
	_simulate(rules, "勝ち続ける", "W", 1)
	_simulate(rules, "負け続ける", "L", 10)
	_simulate(rules, "五分", "WL", 5)


# {
#   責務: [_simulate: 1つの場合を数季進め、季ごとの値を出し、範囲を確かめます]
#   処理: [1: 季ごとに年俸を予算の8割まで契約する; 2: 30試合を同格で反映する（勝敗の並びを繰り返す）; 3: 最終順位で季を締める; 4: 季の値を表示し、支持率・規模・予算・収支の範囲を確かめる]
#   引数: [rules: 係数; label: 場合の名前; pattern: 勝敗の並び（W・L・D。繰り返す）; final_rank: 季の最終順位]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _simulate(rules: ClubEconomyRules, label: String, pattern: String, final_rank: int) -> void:
	var service: ClubEconomyService = ClubEconomyService.new(rules)
	var club: ClubState = _club(rules, rules.supporter_initial, rules.scale_initial, rules.default_target_finish_rank)
	var in_range: bool = true
	for season: int in range(1, SIM_SEASONS + 1):
		club.committed_salary = 0
		var salary: int = floori(0.8 * float(club.annual_budget))
		_expect(service.commit_salary(club, salary) == OK, "%s: 季%d の年俸を予算の8割で契約できる" % [label, season])
		for index: int in SIM_MATCHES:
			var kind: String = pattern[index % pattern.length()]
			# 勝ちは1対0、分けは0対0、負けは0対1にします。
			var home_score: int = 1 if kind == "W" else 0
			var away_score: int = 1 if kind == "L" else 0
			var fixture: Dictionary = _fixture("s%d_m%d" % [season, index], CLUB_ID, RIVAL_ID, home_score, away_score)
			var applied: Dictionary = service.apply_official_result(club, fixture, _context(100.0, 100.0, true), "normal")
			in_range = in_range and (applied["ok"] as bool)
		var income: int = club.season_income
		var closed: Dictionary = service.close_season(club, {"season": season, "final_rank": final_rank})
		in_range = in_range and (closed["ok"] as bool)
		print("KADOCALCIO_CLUB_ECONOMY_SIM: %s 季%d 支持率=%.1f 規模=%d→%d 予算=%d 収入=%d 年俸=%d 収支=%d" % [label, season, club.supporter_rating, closed["scale_before"] as int, closed["scale_after"] as int, club.annual_budget, income, closed["season_expense"] as int, closed["season_balance"] as int])
		_expect(club.supporter_rating >= rules.supporter_min and club.supporter_rating <= rules.supporter_max, "%s: 季%d の支持率が範囲内" % [label, season])
		_expect(club.club_scale >= rules.scale_min and club.club_scale <= rules.scale_max, "%s: 季%d の規模が範囲内" % [label, season])
		_expect(club.annual_budget >= 850 and club.annual_budget <= 5750, "%s: 季%d の予算が表の範囲内" % [label, season])
		_expect(absi(closed["season_balance"] as int) <= 5760, "%s: 季%d の収支が上限の範囲内" % [label, season])
	_expect(in_range, "%s: 全ての反映と締めが成功する" % label)


# {
#   責務: [_payload: 配布版の係数のJSONを、書き換えて試せるように辞書として読みます]
#   処理: [1: 配布版のファイルを文字列として読む; 2: JSONとして解析して辞書を返す]
#   引数: []
#   戻り値: [Dictionary: 係数のJSONの辞書（呼び出しごとに新しい複製）]
# }
func _payload() -> Dictionary:
	return (JSON.parse_string(FileAccess.get_file_as_string(ClubEconomyRules.DEFAULT_PATH)) as Dictionary).duplicate(true)


# {
#   責務: [_club: 指定の支持率・規模・目標順位で経営の状態を作ります]
#   処理: [1: 既定の状態を作る; 2: 支持率・規模・目標順位を入れる; 3: 規模と支持率から予算を求める]
#   引数: [rules: 係数; rating: 支持率; scale: 規模; target: 目標順位]
#   戻り値: [ClubState: 試験用の経営の状態]
# }
func _club(rules: ClubEconomyRules, rating: float, scale: int, target: int) -> ClubState:
	var club: ClubState = ClubState.from_section(null, CLUB_ID, rules)["club"] as ClubState
	club.supporter_rating = rating
	club.club_scale = scale
	club.target_finish_rank = target
	club.annual_budget = ClubEconomyService.budget_for(rules, scale, rating)
	return club


# {
#   責務: [_context: 反映の文脈（報酬と同じ形）を作ります]
#   処理: [1: RewardContextへ公式戦の区別と強さを入れる]
#   引数: [own: 自クラブの強さ; opponent: 相手の強さ; official: 公式戦なら真]
#   戻り値: [RewardContext: 反映の文脈]
# }
func _context(own: float, opponent: float, official: bool) -> RewardContext:
	return RewardContext.new(official, own, opponent, CAMPAIGN_SEED, 1, 0)


# {
#   責務: [_fixture: 消化済みの公式戦の辞書を作ります]
#   処理: [1: ID・対戦・得点・消化済みの印を入れる]
#   引数: [id: 試合ID; home: ホームのクラブID; away: アウェイのクラブID; home_score: ホームの得点; away_score: アウェイの得点]
#   戻り値: [Dictionary: 消化済みの公式戦]
# }
func _fixture(id: String, home: String, away: String, home_score: int, away_score: int) -> Dictionary:
	return {"id": id, "home_id": home, "away_id": away, "home_score": home_score, "away_score": away_score, "played": true}


# {
#   責務: [_unplayed_fixture: 未消化の公式戦の辞書を作ります]
#   処理: [1: 日と対戦を入れ、消化の印を偽にする]
#   引数: [id: 試合ID; day: 日; home: ホーム; away: アウェイ]
#   戻り値: [Dictionary: 未消化の公式戦]
# }
func _unplayed_fixture(id: String, day: int, home: String, away: String) -> Dictionary:
	return {"id": id, "year": 1, "day": day, "home_id": home, "away_id": away, "played": false, "home_score": null, "away_score": null}


# {
#   責務: [_play: リーグの公式戦を消化済みにして得点を入れます]
#   処理: [1: 試合の辞書を取り出す; 2: 消化の印と得点を入れる]
#   引数: [league: リーグ状態; fixture_id: 試合ID; home_score: ホームの得点; away_score: アウェイの得点]
#   戻り値: [void: リーグの試合を書き換えます]
# }
func _play(league: LeagueSeasonState, fixture_id: String, home_score: int, away_score: int) -> void:
	var fixture: Dictionary = league.fixture_by_id(fixture_id)
	fixture["played"] = true
	fixture["home_score"] = home_score
	fixture["away_score"] = away_score


# {
#   責務: [_near: 二つの実数が小数の誤差の範囲で同じかを返します]
#   処理: [1: 差の絶対値を1e-6と比べる]
#   引数: [left: 左の値; right: 右の値]
#   戻り値: [bool: 同じならtrue]
# }
func _near(left: float, right: float) -> bool:
	return absf(left - right) < 0.000001


# {
#   責務: [_expect: 検査条件を記録します（満たさない時は失敗として数え、理由を出します）]
#   処理: [1: 検査の数を増やす; 2: 条件が偽なら失敗を増やして理由を出す]
#   引数: [condition: 満たすべき条件; message: 理由]
#   戻り値: [void: 記録のみ]
# }
func _expect(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("FAILED: " + message)
