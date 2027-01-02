# {
#   責務: [test_transfer_market: 移籍市場（25人枠・予算の予約・自由契約と既契約の交渉・期限・取り消し・解雇と更改・シーズン末の締め・保存と読み直し・同じ種での再現）を検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _rules: 移籍の係数; _economy: クラブの経営の窓口; _service: 移籍市場の窓口; _gks: 配布版のGKの記録; _field: 配布版のGK以外の記録; CLUB_ID・RIVAL_ID: 自クラブと他クラブ; CAMPAIGN_ID・CAMPAIGN_SEED: 試験のキャンペーン; RICH_BUDGET: 予算を十分にした年間予算]
#   補足: [配布版のチームデータを読み、試験の選手を作ります。時間のかかる試合は計算しません（週の進行の段階だけを使います）]
# }
extends SceneTree

const CAMPAIGN_ID: String = "transfer_market_flow"
const CAMPAIGN_SEED: int = 166001
const CLUB_ID: String = "club_a"
const RIVAL_ID: String = "club_b"
const RICH_BUDGET: int = 1000000
const OWN_TOTAL: int = 24
const RIVAL_COUNT: int = 5

var _assertions: int = 0
var _failures: int = 0
var _rules: TransferRules = null
var _economy: ClubEconomyService = null
var _training: TrainingService = null
var _growth: PlayerGrowthService = null
var _service: TransferService = null
var _gks: Array[Dictionary] = []
var _field: Array[Dictionary] = []


# {
#   責務: [_initialize: 試験を次のフレームで実行します]
#   処理: [1: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void: 試験の実行を予約します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 係数と試験の選手を用意し、各検査を行って完了の印と終了コードを出します]
#   処理: [1: 配布版の係数と成長データを読む（失敗なら終了）; 2: 窓口を作る; 3: 配布版のチームの選手を集める; 4: 各検査を順に行う; 5: 完了の印を出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	var loaded: Dictionary = TransferRules.load_from_path(TransferRules.DEFAULT_PATH)
	_expect(loaded["ok"] as bool, "配布版の移籍の係数が読める: " + str(loaded["error"]))
	var club_loaded: Dictionary = ClubEconomyRules.load_from_path(ClubEconomyRules.DEFAULT_PATH)
	var catalog_loaded: Dictionary = GrowthCurveCatalog.load_from_path(GrowthCurveCatalog.DEFAULT_PATH)
	if not (loaded["ok"] as bool) or not (club_loaded["ok"] as bool) or not (catalog_loaded["ok"] as bool):
		print("KADOCALCIO_TRANSFER_MARKET_TESTS: %d assertions, %d failures" % [_assertions, _failures + 1])
		quit(1)
		return
	_rules = loaded["rules"] as TransferRules
	_economy = ClubEconomyService.new(club_loaded["rules"] as ClubEconomyRules)
	_training = TrainingService.new(CampaignService.new(null), null)
	_growth = PlayerGrowthService.new(catalog_loaded["catalog"] as GrowthCurveCatalog)
	_service = TransferService.new(_rules, _economy, _training, _growth)
	_collect_players()
	_check_rules_rejects()
	_check_pricing()
	_check_roster_and_budget()
	_check_free_agent_path()
	_check_contracted_flow()
	_check_deadline_and_cancel()
	_check_reserve_invariant_after_every_path()
	_check_renew_release_and_season_end()
	_check_season_close_matches_contracts()
	_check_settle_reserve_is_atomic()
	_check_pool_and_saves()
	_check_same_seed_same_result()
	_check_build_match_team()
	print("KADOCALCIO_TRANSFER_MARKET_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_rules_rejects: 係数の読込で不正な値を拒否することを確かめます]
#   処理: [1: 配布版のJSONを辞書として読む; 2: 版・先発の範囲・受諾率の範囲・1年契約以外を一つずつ壊して拒否されるか確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_rules_rejects() -> void:
	var payload: Dictionary = _read_json(TransferRules.DEFAULT_PATH)
	_expect(not payload.is_empty(), "配布版の移籍の係数のJSONを読める")
	if payload.is_empty():
		return
	_expect(TransferRules.from_payload(payload)["ok"] as bool, "配布版の係数は正しい")
	var version: Dictionary = payload.duplicate(true)
	version["format_version"] = 2
	_expect(not (TransferRules.from_payload(version)["ok"] as bool), "不正な係数を拒否する: 版が違う")
	var starters: Dictionary = payload.duplicate(true)
	(starters["roster"] as Dictionary)["min_starters"] = 12
	_expect(not (TransferRules.from_payload(starters)["ok"] as bool), "不正な係数を拒否する: 先発の最小が最大を超える")
	var chance: Dictionary = payload.duplicate(true)
	((chance["negotiation"] as Dictionary)["acceptance"] as Dictionary)["min"] = 0.99
	_expect(not (TransferRules.from_payload(chance)["ok"] as bool), "不正な係数を拒否する: 受諾率の下限が上限を超える")
	var contract: Dictionary = payload.duplicate(true)
	(contract["contract"] as Dictionary)["length_seasons"] = 2
	_expect(not (TransferRules.from_payload(contract)["ok"] as bool), "不正な係数を拒否する: 1年契約以外")
	var fraction: Dictionary = payload.duplicate(true)
	(fraction["salary"] as Dictionary)["base"] = 50.5
	_expect(not (TransferRules.from_payload(fraction)["ok"] as bool), "不正な係数を拒否する: 整数の欄に小数")


# {
#   責務: [_check_pricing: 提示年俸・受諾率・GKの判定の式を確かめます]
#   処理: [1: 式の値（基本・実績の倍率）を確かめる; 2: 潜在能力が高いほど高く、最小値以上であることを確かめる; 3: 受諾率が下限と上限に収まることを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_pricing() -> void:
	# 基本 = round(50 + 50×0.18 + 0.5×120) = 119、実績0.5の倍率は1.025なので 122。
	_expect(TransferPricing.suggested_salary(_rules, 50.0, 0.5, 0.5) == 122, "提示年俸の式が係数どおり（122）")
	_expect(TransferPricing.suggested_salary(_rules, 50.0, 1.0, 0.5) > TransferPricing.suggested_salary(_rules, 50.0, 0.0, 0.5), "潜在能力が高いほど提示年俸が高い")
	_expect(TransferPricing.suggested_salary(_rules, 0.0, 0.0, 0.0) >= _rules.salary_minimum, "提示年俸は最小値以上")
	_expect(TransferPricing.suggested_salary(_rules, 50.0, 0.5, 0.5) == TransferPricing.suggested_salary(_rules, 50.0, 0.5, 0.5), "同じ入力は同じ提示年俸")
	_expect(_near(TransferPricing.acceptance_chance(_rules, 0.0, 0.0, 0.0), _rules.acceptance_min), "受諾率は下限で止まる")
	_expect(_near(TransferPricing.acceptance_chance(_rules, 1.0, 0.0, 0.0), _rules.acceptance_base), "提示の比が1の時は基本の受諾率")
	_expect(_near(TransferPricing.acceptance_chance(_rules, 9.0, 1.0, 1.0), _rules.acceptance_max), "受諾率は上限で止まる")
	_expect(TransferPricing.is_goalkeeper(_gks[0], _rules.goalkeeper_position_y), "GKの判定: GKの記録はGK")
	_expect(not TransferPricing.is_goalkeeper(_field[0], _rules.goalkeeper_position_y), "GKの判定: GK以外の記録はGKでない")


# {
#   責務: [_check_roster_and_budget: 25人枠と予算の拒否を確かめます]
#   処理: [1: 24人の所属で、25人目の獲得が通ることを確かめる; 2: 26人目は拒否され、状態が変わらないことを確かめる; 3: 予算が足りない時の拒否と状態の不変を確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_roster_and_budget() -> void:
	var state: CampaignState = _fresh_state(CAMPAIGN_SEED + 1)
	_expect(_roster_size(state, CLUB_ID) == OWN_TOTAL, "初期の所属は24人: %d" % _roster_size(state, CLUB_ID))
	var before_full: String = _encoded(state)
	var first: Dictionary = _service.submit_offer(state, _fa_id(0), _suggested(state, _fa_id(0)))
	_expect(first["ok"] as bool and first["accepted"] as bool, "24人の時は自由契約の獲得が通る（25人目）")
	_expect(_roster_size(state, CLUB_ID) == 25, "獲得後の所属は25人")
	var second: Dictionary = _service.submit_offer(state, _fa_id(1), _suggested(state, _fa_id(1)))
	_expect(not (second["ok"] as bool), "25人の時は獲得を拒否する（26人目）")
	_expect(_roster_size(state, CLUB_ID) == 25, "拒否の後も所属は25人のまま")
	var twenty_six: Array[Dictionary] = _own_records(OWN_TOTAL + 2)
	var extra_state: CampaignState = _blank_state(CAMPAIGN_SEED + 2)
	_expect(not (_service.register_team_contracts(extra_state, _choice_of(twenty_six))["ok"] as bool), "26人の登録は拒否する")
	_expect(_encoded(_fresh_state(CAMPAIGN_SEED + 1)) == before_full, "同じ種の初期状態は同じ保存になる")
	var poor: CampaignState = _fresh_state(CAMPAIGN_SEED + 3)
	_set_annual_budget(poor, _committed(poor) + 10)
	var before_poor: String = _encoded(poor)
	var expensive: Dictionary = _service.submit_offer(poor, _rival_id(0), _suggested(poor, _rival_id(0)))
	_expect(not (expensive["ok"] as bool), "予算が足りない時は既契約の選手へのオファーを拒否する")
	_expect(_encoded(poor) == before_poor, "予算不足の拒否では状態が変わらない")
	var poor_free: Dictionary = _service.submit_offer(poor, _fa_id(0), _suggested(poor, _fa_id(0)))
	_expect(not (poor_free["ok"] as bool), "予算が足りない時は自由契約の獲得も拒否する")


# {
#   責務: [_check_free_agent_path: 自由契約の獲得（即時の決定・提示不足の拒否・契約と選手の状態）を確かめます]
#   処理: [1: 基準以上の提示で獲得し、契約と予算の確定と選手の状態（能力・キャリア・疲労）を確かめる; 2: 基準未満の提示は拒否として残り、所属と予算が変わらないことを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_free_agent_path() -> void:
	var state: CampaignState = _fresh_state(CAMPAIGN_SEED + 4)
	var committed_before: int = _committed(state)
	var low: Dictionary = _service.submit_offer(state, _fa_id(0), _suggested(state, _fa_id(0)) - 1)
	_expect(low["ok"] as bool and str(low["status"]) == "rejected", "自由契約は基準未満の提示を即時に拒否する")
	_expect(_committed(state) == committed_before and _roster_size(state, CLUB_ID) == OWN_TOTAL, "拒否では予算と所属が変わらない")
	var salary: int = _suggested(state, _fa_id(1))
	var signed: Dictionary = _service.submit_offer(state, _fa_id(1), salary)
	_expect(signed["ok"] as bool and signed["accepted"] as bool, "自由契約は基準以上の提示で即時に獲得できる")
	var market: TransferMarketState = _market(state)
	var contract: PlayerContract = market.contracts[_fa_id(1)] as PlayerContract
	_expect(contract.club_id == CLUB_ID and contract.status == PlayerContract.STATUS_ACTIVE, "獲得した選手の契約は自クラブの契約中")
	_expect(contract.start_season == 1 and contract.end_season == 1 and contract.salary == salary, "獲得した契約は1年契約で年俸が提示どおり")
	_expect(not market.free_agent_ids.has(_fa_id(1)), "獲得した選手は自由契約の一覧から外れる")
	_expect(_committed(state) == committed_before + salary, "獲得の年俸は予算に確定される")
	var player: Dictionary = state.player_campaign_states[_fa_id(1)] as Dictionary
	_expect(player.has("stats") and player.has("career") and player.has("fatigue"), "獲得した選手はキャンペーンの能力・キャリア・疲労を持つ")
	_expect(_invariant_error(state).is_empty(), "獲得の後も予算の予約と確定が一致する: " + _invariant_error(state))


# {
#   責務: [_check_contracted_flow: 既契約の選手への交渉（返答の週が1〜3週後・予約・週の進行での決定・結果の固定）を確かめます]
#   処理: [1: オファーを出し、予約と返答の週を確かめる; 2: 週の進行を繰り返し、返答が出るまで予約の一致を確かめる; 3: 返答後は保留が無く、決まった状態が残ることを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_contracted_flow() -> void:
	var state: CampaignState = _fresh_state(CAMPAIGN_SEED + 5)
	var player_id: String = _rival_id(1)
	var salary: int = _suggested(state, player_id)
	var submitted: Dictionary = _service.submit_offer(state, player_id, salary)
	_expect(submitted["ok"] as bool and str(submitted["status"]) == "pending", "既契約の選手へのオファーは保留になる")
	var resolve_week: int = submitted["resolve_week"] as int
	_expect(resolve_week >= 1 and resolve_week <= 3, "返答は1〜3週後: %d" % resolve_week)
	var club: ClubState = _club(state)
	_expect(club.cash_reserved_for_offers == salary and club.offer_reserves.has(submitted["offer_id"]), "保留の間は年俸を予約する")
	var guard: int = 0
	while not _market(state).pending_offers.is_empty() and guard < 5:
		var advanced: CampaignAdvanceResult = _advance(state)
		_expect(advanced.ok, "週の進行が通る")
		_expect(_invariant_error(state).is_empty(), "週の進行の後も予約が保留と一致: " + _invariant_error(state))
		guard += 1
	_expect(_market(state).pending_offers.is_empty(), "返答の週の後は保留が残らない")
	var settled: String = _market(state).settled_offers[submitted["offer_id"] as String] as String
	_expect(settled == "accepted" or settled == "rejected", "返答は受諾か拒否で決まる: " + settled)
	_expect(_club(state).cash_reserved_for_offers == 0, "返答の後は予約が残らない")
	if settled == "accepted":
		var contract: PlayerContract = _market(state).contracts[player_id] as PlayerContract
		_expect(contract.club_id == CLUB_ID and contract.salary == salary, "受諾の時は契約が移り年俸が確定する")
		_expect(_committed(state) == _committed_expected(state), "受諾の後の確定が契約の合計と一致")
	else:
		var kept: PlayerContract = _market(state).contracts[player_id] as PlayerContract
		_expect(kept.club_id == RIVAL_ID, "拒否の時は元のクラブに残る")


# {
#   責務: [_check_deadline_and_cancel: 期限の後の拒否・期限での期限切れ・取り消しと予約の解放・同じ週の再提出の拒否を確かめます]
#   処理: [1: 期限を今週にして保留を出し、期限の進行で期限切れと予約の解放を確かめる; 2: 期限の後の提出を拒否することを確かめる; 3: 取り消しで予約が解放され、同じ週の再提出が拒否されることを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_deadline_and_cancel() -> void:
	var state: CampaignState = _fresh_state(CAMPAIGN_SEED + 6)
	var market: TransferMarketState = _market(state)
	market.deadline_week = 0
	_write_market(state, market)
	var pending: Dictionary = _service.submit_offer(state, _rival_id(2), _suggested(state, _rival_id(2)))
	_expect(pending["ok"] as bool, "期限の週にはオファーを出せる")
	_advance(state)
	_expect(str(_market(state).settled_offers.get(pending["offer_id"] as String, "")) == "expired", "期限の後に残るオファーは期限切れになる")
	_expect(_club(state).cash_reserved_for_offers == 0, "期限切れで予約が解放される")
	_expect(not _market(state).window_open, "期限の後は移籍期間が閉じる")
	var late: Dictionary = _service.submit_offer(state, _rival_id(3), _suggested(state, _rival_id(3)))
	_expect(not (late["ok"] as bool), "期限の後のオファーは拒否する")
	var cancel_state: CampaignState = _fresh_state(CAMPAIGN_SEED + 7)
	var offered: Dictionary = _service.submit_offer(cancel_state, _rival_id(4), _suggested(cancel_state, _rival_id(4)))
	_expect(offered["ok"] as bool, "取り消し用のオファーを出せる")
	var cancelled: Dictionary = _service.cancel_offer(cancel_state, offered["offer_id"] as String)
	_expect(cancelled["ok"] as bool, "保留のオファーを取り消せる")
	_expect(_club(cancel_state).cash_reserved_for_offers == 0 and _club(cancel_state).offer_reserves.is_empty(), "取り消しで予約が解放される")
	_expect(not (_service.cancel_offer(cancel_state, offered["offer_id"] as String)["ok"] as bool), "取り消し済みのオファーは二度取り消せない")
	var again: Dictionary = _service.submit_offer(cancel_state, _rival_id(4), _suggested(cancel_state, _rival_id(4)))
	_expect(not (again["ok"] as bool), "同じ週の同じ選手への再提出は拒否する（乱数の引き直し防止）")


# {
#   責務: [_check_reserve_invariant_after_every_path: 全経路（獲得・拒否・取り消し・期限切れ・受諾・更改・解雇・締め）の後に予約の合計と保留の合計が一致することを確かめます]
#   処理: [1: 複数の操作を続けて行い、各操作の後に予約と確定の一致を確かめる; 2: 最後に締めた後の一致を確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_reserve_invariant_after_every_path() -> void:
	var state: CampaignState = _fresh_state(CAMPAIGN_SEED + 8)
	var steps: Array[String] = []
	_service.submit_offer(state, _fa_id(3), _suggested(state, _fa_id(3)) - 1)
	steps.append("free-agent rejected")
	var first_result: Dictionary = _service.submit_offer(state, _rival_id(0), _suggested(state, _rival_id(0)))
	_expect(first_result["ok"] as bool, "相手の選手へのオファーを出せる: " + str(first_result.get("error", "")))
	steps.append("rival offer")
	if first_result["ok"] as bool:
		_service.cancel_offer(state, first_result["offer_id"] as String)
	steps.append("cancel")
	var second_result: Dictionary = _service.submit_offer(state, _rival_id(1), _suggested(state, _rival_id(1)))
	_expect(second_result["ok"] as bool, "取り消し後に別のオファーを出せる: " + str(second_result.get("error", "")))
	steps.append("second rival offer")
	_expect(_invariant_error(state).is_empty(), "獲得・オファー・取り消しの後に予約が一致: " + _invariant_error(state))
	for _week: int in 4:
		_advance(state)
		_expect(_invariant_error(state).is_empty(), "週の進行の後に予約が一致: " + _invariant_error(state))
	_service.begin_season_end(state)
	_expect(_invariant_error(state).is_empty(), "季の終わりの印の後に予約が一致")
	for player_id: String in _service.list_season_end_contracts(state):
		if _roster_contains(state, player_id):
			_service.renew_contract(state, player_id, _suggested(state, player_id))
	_expect(_invariant_error(state).is_empty(), "更改の後に予約と確定が一致: " + _invariant_error(state))
	var settled: Dictionary = _service.settle_season_contracts(state)
	_expect(settled["ok"] as bool, "未処理の契約が無くなったら締めができる: " + str(settled["error"]))
	_expect(_invariant_error(state).is_empty(), "締めの後に予約と確定が一致: " + _invariant_error(state))
	_expect(steps.size() == 4, "試験の操作の数")


# {
#   責務: [_check_renew_release_and_season_end: 今季末の契約の処理（更改・解雇・25人枠・先発とGKの最低人数・締めの一回・次へ進む条件）を確かめます]
#   処理: [1: 季末の印で今季末の契約が処理待ちになり、次へ進めないことを確かめる; 2: GKの解雇・先発の最低人数を下回る解雇を拒否することを確かめる; 3: 残りを更改と解雇で処理し、締めが一度だけ働き次へ進めることを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_renew_release_and_season_end() -> void:
	var state: CampaignState = _fresh_state(CAMPAIGN_SEED + 9)
	_service.begin_season_end(state)
	var waiting: Array[String] = _service.list_season_end_contracts(state)
	_expect(waiting.size() == OWN_TOTAL, "今季末に切れる契約は自クラブの全員: %d" % waiting.size())
	_expect(not _service.can_start_next_season(state), "未処理の契約があると次の季へ進めない")
	_expect(not (_service.settle_season_contracts(state)["ok"] as bool), "未処理の契約があると締めを拒否する")
	var keeper_id: String = _gk_id_on(state)
	_expect(not (_service.release_player(state, keeper_id)["ok"] as bool), "GKを0人にする解雇は拒否する")
	var starters: Array[String] = _starter_ids_on(state)
	for index: int in 4:
		_expect(_service.release_player(state, starters[index])["ok"] as bool, "先発を解雇できる（先発7人まで）: %d" % index)
	_expect(not (_service.release_player(state, starters[4])["ok"] as bool), "先発を7人未満にする解雇は拒否する")
	for player_id: String in _bench_ids_on(state):
		_service.release_player(state, player_id)
	_expect(_roster_size(state, CLUB_ID) == 7, "解雇の後の所属は先発の最低人数（7人）")
	var market: TransferMarketState = _market(state)
	for player_id: String in starters.slice(0, 4):
		_expect(market.free_agent_ids.has(player_id), "解雇した選手は自由契約の一覧へ入る")
	for player_id: String in _service.list_season_end_contracts(state):
		var renewed: Dictionary = _service.renew_contract(state, player_id, _suggested(state, player_id))
		_expect(renewed["ok"] as bool, "残りの選手は更改できる: " + player_id)
	var renewed_contract: PlayerContract = _market(state).contracts[keeper_id] as PlayerContract
	_expect(renewed_contract.start_season == 2 and renewed_contract.end_season == 2 and renewed_contract.status == PlayerContract.STATUS_ACTIVE, "更改は次の季の1年契約")
	_expect(_service.list_season_end_contracts(state).is_empty(), "全員を処理すると今季末の一覧は空")
	var settled: Dictionary = _service.settle_season_contracts(state)
	_expect(settled["ok"] as bool, "全員処理した後は締めができる")
	_expect(_service.can_start_next_season(state), "締めた後は次の季へ進める")
	_expect(not (_service.settle_season_contracts(state)["ok"] as bool), "締めは一度だけ働く（二度目は拒否）")
	_expect(_invariant_error(state).is_empty(), "締めの後も予約と確定が一致: " + _invariant_error(state))
	var renewed_again: Dictionary = _service.renew_contract(state, keeper_id, _suggested(state, keeper_id))
	_expect(not (renewed_again["ok"] as bool), "締めた後は契約を変えられない")


# {
#   責務: [_check_season_close_matches_contracts: 締めで切れる契約の年俸が確定から外れ、次の季の確定が契約の一覧の年俸の合計と一致することを確かめます]
#   処理: [1: 全員を処理して締めると、締めの後も確定が契約の合計と一致することを確かめる; 2: 処理しないまま締めると、切れる年俸が外れて更改の対象だけが残ることを確かめる; 3: 切れる年俸が確定を超える締めは拒否することを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_season_close_matches_contracts() -> void:
	var state: CampaignState = _fresh_state(CAMPAIGN_SEED + 13)
	_service.begin_season_end(state)
	var expiring: int = 0
	for player_id: String in _service.list_season_end_contracts(state):
		expiring += (_market(state).contracts[player_id] as PlayerContract).salary
	var too_much: Dictionary = _economy.close_season_in_campaign(state, {"season": 1, "final_rank": 1, "expiring_salary": _committed(state) + 1})
	_expect(not (too_much["ok"] as bool), "確定を超える切れる年俸の締めは拒否する")
	var before: int = _committed(state)
	var closed: Dictionary = _economy.close_season_in_campaign(state, {"season": 1, "final_rank": 1, "expiring_salary": expiring})
	_expect(closed["ok"] as bool, "切れる契約を外して締められる: " + str(closed["error"]))
	_expect(_committed(state) == before - expiring and (closed["next_committed_salary"] as int) == before - expiring, "締めで切れる年俸だけ確定から外れる")
	_expect(_club(state).season_expense == before and (closed["season_expense"] as int) == before, "締めの支出は結果と保存値が同じ")
	_expect(_committed(state) == 0, "全員が切れて更改されない時は次の季の確定は0")
	var full: CampaignState = _fresh_state(CAMPAIGN_SEED + 14)
	_service.begin_season_end(full)
	for player_id: String in _service.list_season_end_contracts(full):
		_service.renew_contract(full, player_id, _suggested(full, player_id))
	_expect(_service.settle_season_contracts(full)["ok"] as bool, "全員を更改して締める")
	var settled: Dictionary = _economy.close_season_in_campaign(full, {"season": 1, "final_rank": 1, "expiring_salary": 0})
	_expect(settled["ok"] as bool, "締めの後の次の季の確定が更改の年俸の合計と一致する")
	_expect(_invariant_error(full).is_empty(), "締めの後も確定と契約の合計が一致: " + _invariant_error(full))


# {
#   責務: [_check_settle_reserve_is_atomic: 予約から確定への一操作が、金額が違う時は何も変えないことを確かめます]
#   処理: [1: 予約の金額と違う金額で確定を試み、状態が変わらないことを確かめる; 2: 正しい金額で確定し、予約が確定へ移ったことを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_settle_reserve_is_atomic() -> void:
	var state: CampaignState = _fresh_state(CAMPAIGN_SEED + 15)
	var salary: int = _suggested(state, _rival_id(0))
	_service.submit_offer(state, _rival_id(0), salary)
	var offer_id: String = _market(state).pending_offers.keys()[0] as String
	var club: ClubState = _club(state)
	var committed: int = club.committed_salary
	_expect(_economy.settle_offer_reserve(club, offer_id, salary + 1) != OK, "金額が違う確定は拒否する")
	_expect(club.offer_reserves.has(offer_id) and club.committed_salary == committed, "拒否では予約も確定も変わらない")
	_expect(_economy.settle_offer_reserve(club, offer_id, salary) == OK, "正しい金額で予約を確定へ移せる")
	_expect(not club.offer_reserves.has(offer_id) and club.committed_salary == committed + salary and club.cash_reserved_for_offers == 0, "確定へ移すと予約の合計は0で確定が増える")


# {
#   責務: [_check_pool_and_saves: 候補の決定論・保存の前後の同じ結果・古い保存の読込・壊れた移籍市場の拒否を確かめます]
#   処理: [1: 同じ週の候補を二度決めて同じことを確かめる; 2: 保存して読み直し、保存の形と候補が同じことを確かめる; 3: 移籍市場の項目が無い古い保存を読めることを確かめる; 4: 版の違う移籍市場を拒否することを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_pool_and_saves() -> void:
	var state: CampaignState = _fresh_state(CAMPAIGN_SEED + 10)
	var first: Array[String] = _market(state).visible_player_ids.duplicate()
	_service.refresh_pool(state, 3)
	var once: Array[String] = _market(state).visible_player_ids.duplicate()
	_service.refresh_pool(state, 3)
	_expect(once == _market(state).visible_player_ids, "同じ週の候補は同じ")
	_expect(first.size() <= _rules.free_agent_max + _rules.contracted_max, "候補は上限以下")
	var text: String = _encoded(state)
	var decoded: Dictionary = CampaignSaveCodec.decode(JSON.parse_string(text))
	_expect(decoded["ok"] as bool, "移籍市場を含む保存が読める: " + str(decoded["error"]))
	if decoded["ok"] as bool:
		var copy: CampaignState = decoded["state"] as CampaignState
		var again: String = _encoded(copy)
		var at: int = 0
		while at < mini(again.length(), text.length()) and again[at] == text[at]:
			at += 1
		_expect((JSON.parse_string(again) == JSON.parse_string(text)) as bool, "保存の前後で保存の内容が同じ（数値の表記 1 と 1.0 は同じ値）: 差の位置 %d" % at)
		_service.refresh_pool(copy, 3)
		_expect(_market(copy).visible_player_ids == once, "読み直した後も同じ週の候補は同じ")
	var legacy: Dictionary = JSON.parse_string(text) as Dictionary
	legacy.erase("transfer_market")
	var old: Dictionary = CampaignSaveCodec.decode(legacy)
	_expect(old["ok"] as bool, "移籍市場の項目が無い古い保存を読める")
	if old["ok"] as bool:
		var read: Dictionary = _service.read_market((old["state"] as CampaignState))
		_expect(read["ok"] as bool and (read["market"] as TransferMarketState).window_open, "古い保存は既定の空の市場として読める")
	var broken: Dictionary = JSON.parse_string(text) as Dictionary
	(broken["transfer_market"] as Dictionary)["format_version"] = 2
	_expect(not (CampaignSaveCodec.decode(broken)["ok"] as bool), "版の違う移籍市場の保存を拒否する")


# {
#   責務: [_check_same_seed_same_result: 同じ種と同じ操作なら、移籍市場の保存が同じになり、選手の並びを変えても結果が変わらないことを確かめます]
#   処理: [1: 同じ種で同じ操作を二度行い、移籍市場の保存を比べる; 2: 他クラブの選手の登録順を逆にしても結果が同じことを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_same_seed_same_result() -> void:
	var first: CampaignState = _run_scenario(CAMPAIGN_SEED + 11, false)
	var second: CampaignState = _run_scenario(CAMPAIGN_SEED + 11, false)
	_expect(JSON.stringify(first.transfer_market) == JSON.stringify(second.transfer_market), "同じ種と同じ操作なら移籍市場の保存が同じ")
	var reversed: CampaignState = _run_scenario(CAMPAIGN_SEED + 11, true)
	_expect(JSON.stringify(first.transfer_market) == JSON.stringify(reversed.transfer_market), "登録の順を変えても移籍市場の結果が同じ")


# {
#   責務: [_check_build_match_team: 移籍で変わった所属を試合用のチームデータへ反映でき、元のチームデータを書き換えないことを確かめます]
#   処理: [1: 獲得と解雇の後に試合用の複製を作る; 2: 人数と先発・GKの条件を確かめる; 3: 元のチームデータが変わっていないことを確かめ、TrainingService で試合用の値へ反映できることを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_build_match_team() -> void:
	var state: CampaignState = _fresh_state(CAMPAIGN_SEED + 12)
	var base: Dictionary = _choice_of(_own_records(OWN_TOTAL))
	var before: String = JSON.stringify(base)
	var signed_id: String = _fa_id(4)
	_expect(_service.submit_offer(state, signed_id, _suggested(state, signed_id))["accepted"] as bool, "試合用の確認のために自由契約を獲得する")
	for player_id: String in _bench_ids_on(state):
		if player_id != signed_id:
			_service.release_player(state, player_id)
			break
	var built: Dictionary = _service.build_club_team_choice(state, base)
	_expect(built["ok"] as bool, "移籍の後も試合用のチームを作れる: " + str(built["error"]))
	if not (built["ok"] as bool):
		return
	var team: Dictionary = built["team"] as Dictionary
	var starters: Array = team["starters"] as Array
	var bench: Array = team["bench"] as Array
	_expect(starters.size() == 11, "先発は11人のまま")
	_expect(starters.size() + bench.size() == OWN_TOTAL, "試合用の所属は獲得と解雇の後の人数: %d" % (starters.size() + bench.size()))
	var has_signed: bool = false
	for record: Variant in bench:
		if TransferService._player_id(record as Dictionary) == signed_id:
			has_signed = true
	_expect(has_signed, "獲得した選手が試合用のチームデータに入る")
	_expect(JSON.stringify(base) == before, "元のチームデータは書き換えない")
	var match_team: Dictionary = TrainingService.new(CampaignService.new(null), null).build_match_team(state, team)
	_expect(match_team.has("starters") and match_team.has("bench"), "試合用の値へ反映できる")


# {
#   責務: [_run_scenario: 同じ種で獲得・オファー・週の進行を行った後の状態を返します（登録の順を変えられる）]
#   処理: [1: 初期の状態を作る（他クラブの登録順は引数で変える）; 2: 既契約と自由契約へオファーを出す; 3: 三週進める]
#   引数: [seed_value: 種; reverse: 他クラブの登録を逆順にするか]
#   戻り値: [CampaignState: 操作の後の状態]
# }
func _run_scenario(seed_value: int, reverse: bool) -> CampaignState:
	var state: CampaignState = _blank_state(seed_value)
	_service.register_team_contracts(state, _choice_of(_own_records(OWN_TOTAL)))
	_set_annual_budget(state, RICH_BUDGET)
	var rivals: Array[Dictionary] = []
	for index: int in RIVAL_COUNT:
		rivals.append(_rival_record(index))
	if reverse:
		rivals.reverse()
	for record: Dictionary in rivals:
		_service.register_market_player(state, record, RIVAL_ID, true)
	_service.register_free_agent(state, _fa_record(4))
	_service.refresh_pool(state, 0)
	_service.submit_offer(state, _rival_id(0), _suggested(state, _rival_id(0)))
	_service.submit_offer(state, _fa_id(4), _suggested(state, _fa_id(4)))
	for _week: int in 3:
		_advance(state)
	return state


# {
#   責務: [_fresh_state: 自クラブの24人・他クラブの選手・自由契約の候補を登録した、予算の十分な状態を作ります]
#   処理: [1: 空の状態を作る; 2: 自クラブの24人を登録する; 3: 予算を十分にする; 4: 他クラブの選手と自由契約を登録し、候補を一週目の分で決める]
#   引数: [seed_value: 種]
#   戻り値: [CampaignState: 試験用の状態]
# }
func _fresh_state(seed_value: int) -> CampaignState:
	var state: CampaignState = _blank_state(seed_value)
	var registered: Dictionary = _service.register_team_contracts(state, _choice_of(_own_records(OWN_TOTAL)))
	_expect(registered["ok"] as bool, "自クラブの24人を登録できる: " + str(registered["error"]))
	_set_annual_budget(state, RICH_BUDGET)
	for index: int in RIVAL_COUNT:
		_service.register_market_player(state, _rival_record(index), RIVAL_ID, true)
	for index: int in 5:
		_service.register_free_agent(state, _fa_record(index))
	_service.refresh_pool(state, 0)
	return state


# {
#   責務: [_blank_state: 空のキャンペーンの状態を作ります]
#   処理: [1: キャンペーンを作る; 2: 作った状態を返す]
#   引数: [seed_value: 種]
#   戻り値: [CampaignState: 空の状態]
# }
func _blank_state(seed_value: int) -> CampaignState:
	var created: Dictionary = CampaignService.new(null).create_campaign(CAMPAIGN_ID, seed_value, 1, CLUB_ID, "league_main")
	return created["state"] as CampaignState


# {
#   責務: [_campaign: 移籍市場の段階だけを差し込んだ週の進行サービスを作ります]
#   処理: [1: 移籍の段階を作る; 2: カレンダーなしの進行サービスへ差し込む]
#   引数: [service: 移籍市場の窓口]
#   戻り値: [CampaignService: 進行サービス]
# }
func _campaign(service: TransferService) -> CampaignService:
	return CampaignService.new(null, {&"negotiation": TransferWeekPhase.new(service)})


# {
#   責務: [_advance: 週を一つ進めます]
#   処理: [1: 移籍の段階を差し込んだ進行サービスで advance_week を呼ぶ]
#   引数: [state: キャンペーンの状態（成功時に書き換わる）]
#   戻り値: [CampaignAdvanceResult: 進行の結果]
# }
func _advance(state: CampaignState) -> CampaignAdvanceResult:
	return _campaign(_service).advance_week(state)


# {
#   責務: [_collect_players: 配布版のチームから試験の選手を集めます（IDの重複は除き、GKと他を分けます）]
#   処理: [1: 配布版のチームを読む; 2: 先発と控えの記録を順に集め、IDで重複を除く; 3: GKとそれ以外に分ける]
#   引数: []
#   戻り値: [void: 試験の選手を書き込みます]
# }
func _collect_players() -> void:
	var seen: Dictionary = {}
	for team: Variant in AiEvaluatorTeams.team_choices():
		var choice: Dictionary = team as Dictionary
		for list_key: String in ["starters", "bench"]:
			for record: Variant in choice.get(list_key, []) as Array:
				var entry: Dictionary = record as Dictionary
				var player_id: String = TransferService._player_id(entry)
				if player_id.is_empty() or seen.has(player_id):
					continue
				seen[player_id] = true
				if TransferPricing.is_goalkeeper(entry, 11):
					_gks.append(entry)
				else:
					_field.append(entry)
	_expect(_gks.size() >= 3 and _field.size() >= 35, "配布版から試験の選手が足りる（GK %d・他 %d）" % [_gks.size(), _field.size()])


# {
#   責務: [_own_records: 自クラブの試験の選手の記録を指定の人数分返します（GK1人・先発10人・控えは残り）]
#   処理: [1: GKを1人先頭に、GK以外を順に並べる; 2: 指定の人数まで取る]
#   引数: [total: 人数]
#   戻り値: [Array[Dictionary]: 記録の一覧（先頭は先発のGK・次の10人は先発）]
# }
func _own_records(total: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = [_gks[0]]
	for index: int in total - 1:
		result.append(_field[index])
	return result


# {
#   責務: [_choice_of: 記録の一覧をチームデータの形にします（先頭の11人を先発、残りを控え）]
#   処理: [1: 先頭11人を先発の一覧へ、残りを控えの一覧へ入れる; 2: 辞書にする]
#   引数: [records: 記録の一覧]
#   戻り値: [Dictionary: チームデータの形の辞書]
# }
func _choice_of(records: Array[Dictionary]) -> Dictionary:
	var starters: Array = []
	var bench: Array = []
	for index: int in records.size():
		if index < 11:
			starters.append(records[index].duplicate(true))
		else:
			bench.append(records[index].duplicate(true))
	return {"tactical_discipline": 0.5, "starters": starters, "bench": bench}


# {
#   責務: [_rival_record: 他クラブの選手の記録を一人返します（自クラブの選手と重ならない位置から取る）]
#   処理: [1: GKの二人目以降と、GK以外の後ろの位置から選ぶ]
#   引数: [index: 何人目か（0開始）]
#   戻り値: [Dictionary: 記録]
# }
func _rival_record(index: int) -> Dictionary:
	if index == 0:
		return _gks[1]
	return _field[30 + index]


# {
#   責務: [_fa_record: 自由契約の選手の記録を一人返します]
#   処理: [1: GK以外の後ろの位置から、他クラブと重ならない位置を選ぶ]
#   引数: [index: 何人目か（0開始）]
#   戻り値: [Dictionary: 記録]
# }
func _fa_record(index: int) -> Dictionary:
	return _field[26 + index]


# {
#   責務: [_rival_id・_fa_id: 他クラブ・自由契約の選手IDを返します]
#   処理: [1: 記録からIDを取り出す]
#   引数: [index: 何人目か]
#   戻り値: [String: 選手ID]
# }
func _rival_id(index: int) -> String:
	return TransferService._player_id(_rival_record(index))


func _fa_id(index: int) -> String:
	return TransferService._player_id(_fa_record(index))


# {
#   責務: [_suggested: 市場の記録から提示の基準の年俸を求めます]
#   処理: [1: 記録の総合値・潜在能力・実績を取り出す; 2: TransferPricing.suggested_salary で計算する]
#   引数: [state: 状態; player_id: 選手ID]
#   戻り値: [int: 提示の基準の年俸]
# }
func _suggested(state: CampaignState, player_id: String) -> int:
	var entry: Dictionary = _market(state).records[player_id] as Dictionary
	return TransferPricing.suggested_salary(_rules, TransferRules._to_float(entry["overall"]), TransferRules._to_float(entry["potential"]), TransferRules._to_float(entry["performance"]))


# {
#   責務: [_market・_club: 状態から移籍市場と経営の状態を読みます（試験用）]
#   処理: [1: 窓口で読み、成功した値を返す]
#   引数: [state: キャンペーンの状態]
#   戻り値: [TransferMarketState・ClubState: 読んだ値]
# }
func _market(state: CampaignState) -> TransferMarketState:
	return _service.read_market(state)["market"] as TransferMarketState


func _club(state: CampaignState) -> ClubState:
	return _economy.read_club(state)["club"] as ClubState


# {
#   責務: [_write_market: 移籍市場を状態へ書き戻します（試験用の期限の変更に使う）]
#   処理: [1: 保存の形にして状態へ入れる]
#   引数: [state: 状態; market: 移籍市場]
#   戻り値: [void]
# }
func _write_market(state: CampaignState, market: TransferMarketState) -> void:
	state.transfer_market = market.to_section()


# {
#   責務: [_set_annual_budget: クラブの年間予算を指定の値にします（試験用）]
#   処理: [1: 経営の状態を読み、年間予算を変えて保存する]
#   引数: [state: 状態; budget: 年間予算]
#   戻り値: [void]
# }
func _set_annual_budget(state: CampaignState, budget: int) -> void:
	var club: ClubState = _club(state)
	club.annual_budget = budget
	_economy.save_club(state, club)


# {
#   責務: [_committed: 自クラブの確定済みの年俸を返します]
#   処理: [1: 経営の状態を読む]
#   引数: [state: 状態]
#   戻り値: [int: 確定済みの年俸]
# }
func _committed(state: CampaignState) -> int:
	return _club(state).committed_salary


# {
#   責務: [_committed_expected: 自クラブの契約中の年俸の合計を返します]
#   処理: [1: 移籍市場の自クラブの契約（自由契約以外）の年俸を合計する]
#   引数: [state: 状態]
#   戻り値: [int: 契約の年俸の合計]
# }
func _committed_expected(state: CampaignState) -> int:
	var total: int = 0
	for player_id: String in _market(state).contracts:
		var contract: PlayerContract = _market(state).contracts[player_id] as PlayerContract
		if contract.club_id == CLUB_ID and contract.status != PlayerContract.STATUS_FREE_AGENT:
			total += contract.salary
	return total


# {
#   責務: [_invariant_error: 予約と確定が保留のオファーと契約に一致するかを確かめ、ずれの理由を返します]
#   処理: [1: 保留の合計と予約の合計を比べる; 2: 予約の項目と保留のIDが一致するかを比べる; 3: 確定の年俸と自クラブの契約の合計を比べる]
#   引数: [state: 状態]
#   戻り値: [String: 空なら一致、ずれの時は理由]
# }
func _invariant_error(state: CampaignState) -> String:
	var market: TransferMarketState = _market(state)
	var club: ClubState = _club(state)
	var pending_total: int = 0
	var pending_ids: Array[String] = []
	for offer_id: String in market.pending_offers:
		var offer: TransferOffer = market.pending_offers[offer_id] as TransferOffer
		pending_total += offer.salary
		pending_ids.append(offer_id)
		if club.offer_reserves.get(offer_id, -1) != offer.salary:
			return "保留の予約の金額が一致しない: " + offer_id
	pending_ids.sort()
	var reserved_ids: Array[String] = []
	for key: Variant in club.offer_reserves.keys():
		reserved_ids.append(str(key))
	reserved_ids.sort()
	if pending_ids != reserved_ids:
		return "予約の項目と保留のオファーが一致しない"
	if club.cash_reserved_for_offers != pending_total:
		return "予約の合計が保留の合計と一致しない: %d != %d" % [club.cash_reserved_for_offers, pending_total]
	if club.committed_salary != _committed_expected(state):
		return "確定の年俸が契約の合計と一致しない: %d != %d" % [club.committed_salary, _committed_expected(state)]
	return ""


# {
#   責務: [_roster_size: 指定のクラブの所属人数（契約中・今季末に切れる）を返します]
#   処理: [1: 移籍市場の契約を数える]
#   引数: [state: 状態; club_id: クラブID]
#   戻り値: [int: 所属人数]
# }
func _roster_size(state: CampaignState, club_id: String) -> int:
	var count: int = 0
	for player_id: String in _market(state).contracts:
		var contract: PlayerContract = _market(state).contracts[player_id] as PlayerContract
		if contract.club_id == club_id and contract.status != PlayerContract.STATUS_FREE_AGENT:
			count += 1
	return count


# {
#   責務: [_roster_contains: 選手が自クラブの所属かを返します]
#   処理: [1: 移籍市場の契約の所属を見る]
#   引数: [state: 状態; player_id: 選手ID]
#   戻り値: [bool: 所属ならtrue]
# }
func _roster_contains(state: CampaignState, player_id: String) -> bool:
	var contract: PlayerContract = _market(state).contracts.get(player_id) as PlayerContract
	return contract != null and contract.club_id == CLUB_ID and contract.status != PlayerContract.STATUS_FREE_AGENT


# {
#   責務: [_gk_id_on・_starter_ids_on・_bench_ids_on: 自クラブの所属の中のGK・先発・控えのIDを返します（試験用）]
#   処理: [1: 所属の選手を昇順に見る; 2: 記録の区分（GK・先発・控え）で選ぶ]
#   引数: [state: 状態]
#   戻り値: [String・Array[String]: 選手ID（GKは一人目）・IDの一覧]
# }
func _gk_id_on(state: CampaignState) -> String:
	for player_id: String in TransferService._own_ids(_market(state), CLUB_ID):
		if TransferPricing.is_goalkeeper((_market(state).records[player_id] as Dictionary)["record"] as Dictionary, 11):
			return player_id
	return ""


func _starter_ids_on(state: CampaignState) -> Array[String]:
	var result: Array[String] = []
	for player_id: String in TransferService._own_ids(_market(state), CLUB_ID):
		var entry: Dictionary = _market(state).records[player_id] as Dictionary
		if entry["starter"] == true and not TransferPricing.is_goalkeeper(entry["record"] as Dictionary, 11):
			result.append(player_id)
	return result


func _bench_ids_on(state: CampaignState) -> Array[String]:
	var result: Array[String] = []
	for player_id: String in TransferService._own_ids(_market(state), CLUB_ID):
		var entry: Dictionary = _market(state).records[player_id] as Dictionary
		if entry["starter"] == false:
			result.append(player_id)
	return result


# {
#   責務: [_encoded: 状態の移籍市場を含む保存の文字列を返します]
#   処理: [1: 保存の辞書を作る; 2: JSONの文字列にする]
#   引数: [state: 状態]
#   戻り値: [String: 保存の文字列]
# }
func _encoded(state: CampaignState) -> String:
	return JSON.stringify(CampaignSaveCodec.encode(state))


# {
#   責務: [_read_json: 配布版の係数のJSONを辞書として読みます]
#   処理: [1: ファイルを読んで解析する; 2: 辞書でなければ空を返す]
#   引数: [path: ファイルのパス]
#   戻り値: [Dictionary: 読めた辞書（失敗時は空）]
# }
func _read_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return (parsed as Dictionary).duplicate(true)
	return {}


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
