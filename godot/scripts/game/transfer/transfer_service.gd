# {
#   責務: [TransferService: 移籍市場の窓口（初期の契約の登録・候補の決定・オファー・取り消し・週の返答・解雇と更改・シーズン末の契約の締め）を行い、予算の予約と選手の状態を一つの作業用の複製で同時に更新します]
#   フィールド: [_rules: 移籍の係数; _economy: クラブの経営の窓口（予算の予約・確定・解放）; _training: 特訓の窓口（選手の能力の登録）; _growth: 選手の成長の窓口（キャリアの登録と潜在能力）]
#   補足: [全ての操作は状態の複製の上で行い、成功した時だけ元の状態へ写します。乱数は CampaignRandomStream の週と名前ごとの流れだけを使い、同じ状態なら同じ結果になります。最終の季の次へ進む処理は #167 の範囲で、ここでは締めの関数だけを置きます]
# }
class_name TransferService
extends RefCounted

const SUBSYSTEM_POOL: String = "transfer/pool/"
const SUBSYSTEM_OFFER: String = "transfer/offer/"
const OFFER_PREFIX: String = "offer-"
const DEFAULT_TACTICAL_DISCIPLINE: float = 0.5
const FREE_AGENT_KEY: String = "free"
const CONTRACTED_KEY: String = "contracted"

var _rules: TransferRules = null
var _economy: ClubEconomyService = null
var _training: TrainingService = null
var _growth: PlayerGrowthService = null


# {
#   責務: [_init: 係数と三つの窓口を受け取って保持します]
#   処理: [1: 係数と経営・特訓・成長の窓口を保持する]
#   引数: [rules: 移籍の係数（検証済み）; economy: クラブの経営の窓口; training: 特訓の窓口（選手の能力の登録に使う）; growth: 成長の窓口（キャリアの登録に使う）]
#   戻り値: [void: 窓口を作ります]
# }
func _init(rules: TransferRules, economy: ClubEconomyService, training: TrainingService, growth: PlayerGrowthService) -> void:
	_rules = rules
	_economy = economy
	_training = training
	_growth = growth


# {
#   責務: [rules: 移籍の係数を返します]
#   処理: [1: 保持している係数を返す]
#   引数: []
#   戻り値: [TransferRules: 係数]
# }
func rules() -> TransferRules:
	return _rules


# {
#   責務: [read_market: キャンペーンの状態から移籍市場を読みます（未作成なら既定の空の市場を返します）]
#   処理: [1: transfer_market が空なら既定の市場を作る; 2: 空でなければ保存の形から検証して作る]
#   引数: [state: キャンペーンの状態]
#   戻り値: [Dictionary: {ok: bool, market: TransferMarketState（失敗時は null）, error: String}]
# }
func read_market(state: CampaignState) -> Dictionary:
	if state == null:
		return _fail("状態がありません")
	if state.transfer_market.is_empty():
		var fresh: TransferMarketState = TransferMarketState.new()
		fresh.deadline_week = _rules.deadline_week
		return {"ok": true, "market": fresh, "error": ""}
	var parsed: Dictionary = TransferMarketState.from_section(state.transfer_market)
	if not (parsed["ok"] as bool):
		return _fail(str(parsed["error"]))
	return {"ok": true, "market": parsed["market"] as TransferMarketState, "error": ""}


# {
#   責務: [register_team_contracts: 自クラブのチームを、1年契約の選手として初めて登録します（チームの選手の状態・キャリアも作ります）]
#   処理: [1: 契約が無いことと人数・先発・GKの条件を確かめる; 2: 選手の状態とキャリアを登録する; 3: 各選手の記録と1年契約を作り、年俸の確定を加える（予算の確認はしない）]
#   引数: [state: キャンペーンの状態（成功時に書き換える）; team_choice: チームの選択データ（TeamDefinition.to_choice と同じ形。書き換えない）; salary_ratio: 開始時の年俸に掛ける倍率（1.0なら従来どおり）; potentials: 選手のID（チームID/選手ID）から生成した潜在能力の辞書（空なら従来の値）]
#   戻り値: [Dictionary: {ok: bool, error: String}]
#   副作用: [成功した時だけ状態・クラブの経営・移籍市場を書き換えます]
# }
func register_team_contracts(state: CampaignState, team_choice: Dictionary, salary_ratio: float = 1.0, potentials: Dictionary = {}) -> Dictionary:
	if not (salary_ratio > 0.0 and salary_ratio <= 1.0):
		return _fail("開始時の年俸の倍率は0より大きく1以下で指定します")
	return _transact(state, _register_team_work.bind(team_choice, salary_ratio, potentials))


# {
#   責務: [register_market_player: 他クラブの契約中の選手を、移籍市場の候補として登録します]
#   処理: [1: クラブIDと選手IDを確かめ、重複が無いことを見る; 2: 記録と1年契約（提示の基準の年俸）を作る; 3: 候補の元として記録する]
#   引数: [state: キャンペーンの状態（成功時に書き換える）; record: チームデータの1人分; club_id: 所属クラブのID（自クラブ以外）; starter: 先発の配置か]
#   戻り値: [Dictionary: {ok: bool, error: String}]
#   副作用: [成功した時だけ移籍市場を書き換えます。選手の状態は作りません（獲得した時に作ります）]
# }
func register_market_player(state: CampaignState, record: Dictionary, club_id: String, starter: bool) -> Dictionary:
	return _transact(state, _register_market_work.bind(record, club_id, starter))


# {
#   責務: [register_free_agent: 他クラブから離れた選手を自由契約として市場へ登録します（IDは元のクラブのIDを付けて一意にします）]
#   処理: [1: 元のクラブIDを付けて作業用の複製で登録する; 2: 成功した時だけ反映する]
#   引数: [state: キャンペーンの状態; record: 選手の記録（raw を持つ辞書）; origin_club_id: 選手が以前所属していたクラブのID（空は不可）]
#   戻り値: [Dictionary: {ok, error}]
#   副作用: [成功した時だけ市場の状態を書き換えます]
# }
func register_free_agent(state: CampaignState, record: Dictionary, origin_club_id: String) -> Dictionary:
	return _transact(state, _register_free_work.bind(record, origin_club_id))


# {
#   責務: [refresh_pool: 指定の週の表示する候補を決定論的に選び直します]
#   処理: [1: 自由契約と他クラブの契約中の選手を、IDの昇順で並べる; 2: 週・季・キャンペーンの種と名前から作った乱数の流れで上限まで選ぶ; 3: 選んだIDを昇順で保存する]
#   引数: [state: キャンペーンの状態（成功時に書き換える）; week: 候補を決める週（次の週の頭で呼ぶ）]
#   戻り値: [Dictionary: {ok: bool, error: String}]
#   副作用: [成功した時だけ移籍市場の候補と候補の週を書き換えます]
# }
func refresh_pool(state: CampaignState, week: int) -> Dictionary:
	return _transact(state, _refresh_pool_work.bind(week))


# {
#   責務: [submit_offer: 選手へオファーを出します（自由契約は即時に決め、既契約の選手は返答の週を決めて予約します）]
#   処理: [1: 期間・年俸・候補・同じ週の重複・25人枠を確かめる; 2: 自由契約は提示の基準と予算で即時に決める; 3: 既契約は返答の週を乱数で決め、予算を予約する]
#   引数: [state: キャンペーンの状態（成功時に書き換える）; player_id: 対象の選手ID; salary: 提示年俸（整数）]
#   戻り値: [Dictionary: {ok: bool, error: String, offer_id: String, status: String, resolve_week: int, accepted: bool}]
#   副作用: [成功した時だけ予約・選手の契約・移籍市場を書き換えます。失敗なら何も変えません]
# }
func submit_offer(state: CampaignState, player_id: String, salary: int) -> Dictionary:
	return _transact(state, _submit_work.bind(player_id, salary))


# {
#   責務: [cancel_offer: 保留中のオファーを取り消し、予約を解放します]
#   処理: [1: 保留中で自クラブのオファーか確かめる; 2: 予約を解放する; 3: 保留から外して取り消しの状態にする]
#   引数: [state: キャンペーンの状態（成功時に書き換える）; offer_id: 取り消すオファーのID]
#   戻り値: [Dictionary: {ok: bool, error: String}]
#   副作用: [成功した時だけ予約と移籍市場を書き換えます]
# }
func cancel_offer(state: CampaignState, offer_id: String) -> Dictionary:
	return _transact(state, _cancel_work.bind(offer_id))


# {
#   責務: [resolve_week: 週の終わりに保留のオファーの返答を決めます（受諾は選手の移籍、拒否と期限切れは予約の解放）]
#   処理: [1: 保留のオファーをIDの昇順に見る; 2: 返答の週に来たものは乱数と受諾率で決める（受諾は予約を確定して移籍する）; 3: 期限の後に残るものは期限切れにする; 4: 移籍期間を次の週で閉じるか決める]
#   引数: [state: キャンペーンの状態（成功時に書き換える。週は現在の週を使う）]
#   戻り値: [Dictionary: {ok: bool, error: String, decisions: Array（offer_id・status・accepted の辞書の一覧）}]
#   副作用: [成功した時だけ予約・選手の契約・移籍市場を書き換えます]
# }
func resolve_week(state: CampaignState) -> Dictionary:
	return _transact(state, _resolve_work)


# {
#   責務: [renew_contract: 今季末に切れる契約を次の季の1年契約へ更改します（年俸は予算の確認と予約の確定を行います）]
#   処理: [1: 自クラブで今季末に切れる契約か確かめる; 2: 今の年俸を外し、新しい年俸を確保できるか確かめる; 3: 次の季の1年契約へ書き換える]
#   引数: [state: キャンペーンの状態（成功時に書き換える）; player_id: 更改する選手ID; salary: 新しい年俸（整数）]
#   戻り値: [Dictionary: {ok: bool, error: String}]
#   副作用: [成功した時だけ年俸の確定・契約・移籍市場を書き換えます]
# }
func renew_contract(state: CampaignState, player_id: String, salary: int) -> Dictionary:
	return _transact(state, _renew_work.bind(player_id, salary))


# {
#   責務: [release_player: 自クラブの選手を自由契約にします（年俸の確定を外し、25人枠と先発・GKの最低人数を守れるかを確かめます）]
#   処理: [1: 自クラブの契約か確かめる; 2: 外した後の先発の人数とGKの数が最低を満たすか確かめる; 3: 年俸の確定を外し、自由契約の契約にする]
#   引数: [state: キャンペーンの状態（成功時に書き換える）; player_id: 解雇する選手ID]
#   戻り値: [Dictionary: {ok: bool, error: String}]
#   副作用: [成功した時だけ年俸の確定・契約・移籍市場を書き換えます。選手の状態は残します]
# }
func release_player(state: CampaignState, player_id: String) -> Dictionary:
	return _transact(state, _release_work.bind(player_id))


# {
#   責務: [begin_season_end: 今季末に切れる契約（end_season が今季）の状態を expiring にします]
#   処理: [1: 締め済みでないことを確かめる; 2: 今季末の契約を expiring にする（何度呼んでも同じ結果）]
#   引数: [state: キャンペーンの状態（成功時に書き換える）]
#   戻り値: [Dictionary: {ok: bool, error: String, count: int（変えた契約の数）}]
#   副作用: [成功した時だけ移籍市場の契約の状態を書き換えます]
# }
func begin_season_end(state: CampaignState) -> Dictionary:
	return _transact(state, _begin_season_end_work)


# {
#   責務: [list_season_end_contracts: 自クラブの今季末に切れる契約の選手IDを昇順で返します（読むだけ）]
#   処理: [1: 移籍市場を読む; 2: 自クラブで end_season が今季の契約の選手IDを昇順に集める]
#   引数: [state: キャンペーンの状態]
#   戻り値: [Array[String]: 処理が必要な選手IDの一覧（読めない時は空）]
# }
func list_season_end_contracts(state: CampaignState) -> Array[String]:
	var result: Array[String] = []
	var loaded: Dictionary = read_market(state)
	if not (loaded["ok"] as bool):
		return result
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.club_id == state.club_id and contract.status != PlayerContract.STATUS_FREE_AGENT and contract.end_season == state.season:
			result.append(player_id)
	return result


# {
#   責務: [can_start_next_season: 次の季へ進めるか（今季の契約の締めが済み、今季末に切れる契約が残っていないか）を返します（読むだけ）]
#   処理: [1: 移籍市場を読む; 2: 締めた季が今季か確かめる; 3: 今季末に切れる契約が無いか確かめる]
#   引数: [state: キャンペーンの状態]
#   戻り値: [bool: 進めるならtrue]
# }
func can_start_next_season(state: CampaignState) -> bool:
	var loaded: Dictionary = read_market(state)
	if not (loaded["ok"] as bool):
		return false
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	if market.contract_settled_season != state.season:
		return false
	return list_season_end_contracts(state).is_empty()


# {
#   責務: [build_club_team_choice: 契約の一覧から自クラブの試合用のチームデータを作ります（元のチームデータは書き換えません）]
#   処理: [1: 元のチームデータへクラブIDを付けた複製を作り、選手の並び順（元の先発・控えの順）を決める; 2: 先発の人数が足りなければ _fill_starters で控えから補う; 3: 自クラブの選手を先発と控えに分けて市場の記録から並べる; 4: 25人枠・先発の人数・GKの数を確かめる]
#   引数: [state: キャンペーンの状態; base_choice: 元のチームデータ（starters と bench の一覧を持つ）]
#   戻り値: [Dictionary: {ok, team（試合用のチームデータ）, error}]
#   補足: [試合用の選手の能力は TrainingService.build_match_team が選手の状態から読むため、獲得した選手も最新の値が反映されます]
# }
func build_club_team_choice(state: CampaignState, base_choice: Dictionary) -> Dictionary:
	var loaded: Dictionary = read_market(state)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	var scoped: Dictionary = TransferPlayerIds.scope_choice(state.club_id, base_choice)
	var order: Dictionary = {}
	for list_key: String in ["starters", "bench"]:
		var records: Variant = scoped.get(list_key, [])
		if not records is Array:
			return _fail("チームデータの" + list_key + "が一覧ではありません")
		for record: Variant in records as Array:
			if not record is Dictionary:
				return _fail("チームデータの選手が辞書ではありません")
			var player_id: String = TransferPlayerIds.player_id_of(record as Dictionary)
			if player_id.is_empty() or order.has(player_id):
				return _fail("チームデータの選手IDが空か重複しています")
			order[player_id] = order.size()
	var promoted: Array[String] = _fill_starters(market, state.club_id)
	var own: Array[String] = _own_ids(market, state.club_id)
	var starter_ids: Array[String] = []
	var bench_ids: Array[String] = []
	for player_id: String in own:
		var is_starter: bool = (market.records[player_id] as Dictionary)["starter"] == true or promoted.has(player_id)
		if is_starter:
			starter_ids.append(player_id)
		else:
			bench_ids.append(player_id)
	_sort_by_order(starter_ids, order)
	_sort_by_order(bench_ids, order)
	var checked: String = _shape_error(own.size(), starter_ids.size(), _keeper_count_ids(market, own))
	if not checked.is_empty():
		return _fail(checked)
	var team: Dictionary = scoped.duplicate(true)
	team["starters"] = _records_of(market, starter_ids)
	team["bench"] = _records_of(market, bench_ids)
	return {"ok": true, "team": team, "error": ""}


# {
#   責務: [_transact: 作業用の複製で処理を行い、成功し移籍市場が整合している時だけ状態へ反映します]
#   処理: [1: 複製を作る; 2: 処理を行う; 3: 成功なら移籍市場の保存の形を検査し、不整合なら反映せず失敗を返す; 4: 問題が無ければ反映する]
#   引数: [state: キャンペーンの状態（成功時だけ書き換える）; action: 作業用の状態を受けて結果の辞書を返す関数]
#   戻り値: [Dictionary: 処理の結果（ok・error を持つ）]
#   副作用: [成功した時だけ state を書き換えます]
# }
func _transact(state: CampaignState, action: Callable) -> Dictionary:
	if state == null:
		return _fail("状態がありません")
	var work: CampaignState = state.copy()
	var result: Dictionary = action.call(work) as Dictionary
	if result.get("ok", false) != true:
		return result
	var section: Variant = work.transfer_market
	if section is Dictionary and not (section as Dictionary).is_empty():
		var checked: Dictionary = TransferMarketState.from_section(section)
		if not (checked["ok"] as bool):
			return _fail("移籍市場の状態が不整合のため反映しません: " + str(checked["error"]))
	state.assign_from(work)
	return result


# {
#   責務: [_register_team_work: 自クラブのチームの選手を契約として登録します（IDはクラブIDを付けて一意にします）]
#   処理: [1: クラブIDを付けたチームデータを作る; 2: 自クラブの契約が無いことと選手IDの重複（市場内も含む）を確かめる; 3: 先発・GK・25人枠を確かめる; 4: 試合用の能力とキャリアを登録する; 5: 契約と年俸の合計を作り、市場へ書く]
#   引数: [work: 作業用の状態; source_choice: 元のチームデータ（複製して使う）; salary_ratio: 開始時の年俸に掛ける倍率（1.0なら従来どおり）; potentials: 潜在能力の辞書（登録の前に入れる）]
#   戻り値: [Dictionary: {ok, error}]
#   補足: [開始時は予算を超えても登録します（超えたクラブは新しい契約だけ拒否されます）。salary_ratio が1.0未満の時は、開始時の年俸へ倍率を掛けて最小値以上に丸めます（新規クラブ用）]
# }
func _register_team_work(work: CampaignState, source_choice: Dictionary, salary_ratio: float, potentials: Dictionary) -> Dictionary:
	var team_choice: Dictionary = TransferPlayerIds.scope_choice(work.club_id, source_choice)
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	if not _own_ids(market, work.club_id).is_empty():
		return _fail("自クラブの契約は既に登録されています")
	var club_result: Dictionary = _economy.read_club(work)
	if not (club_result["ok"] as bool):
		return _fail(str(club_result["error"]))
	var club: ClubState = club_result["club"] as ClubState
	var entries: Array[Dictionary] = []
	var starter_count: int = 0
	var seen: Dictionary = {}
	for list_key: String in ["starters", "bench"]:
		var records: Variant = team_choice.get(list_key, [])
		if not records is Array:
			return _fail("チームデータの" + list_key + "が一覧ではありません")
		for record: Variant in records as Array:
			if not record is Dictionary:
				return _fail("チームデータの選手が辞書ではありません")
			var player_id: String = TransferPlayerIds.player_id_of(record as Dictionary)
			if player_id.is_empty() or seen.has(player_id) or market.contracts.has(player_id) or market.records.has(player_id):
				return _fail("チームデータの選手IDが空か重複しているか、既に登録されています: " + player_id)
			seen[player_id] = true
			var is_starter: bool = list_key == "starters"
			if is_starter:
				starter_count += 1
			entries.append({"id": player_id, "record": record as Dictionary, "starter": is_starter})
	var keepers: int = 0
	for item: Dictionary in entries:
		if TransferPricing.is_goalkeeper(item["record"] as Dictionary, _rules.goalkeeper_position_y):
			keepers += 1
	var shape_error: String = _shape_error(entries.size(), starter_count, keepers)
	if not shape_error.is_empty():
		return _fail(shape_error)
	var training_result: Error = _training.register_team(work, team_choice)
	if training_result != OK:
		return _fail("選手の状態を登録できません: " + error_string(training_result))
	var growth_result: Error = _growth.register_team(work, team_choice)
	if growth_result != OK:
		return _fail("選手のキャリアを登録できません: " + error_string(growth_result))
	# 生成した潜在能力を、年俸・市場の記録・成長が同じ値を読むように先に入れます。
	var potential_problem: String = _apply_potentials(work, potentials)
	if not potential_problem.is_empty():
		return _fail(potential_problem)
	# 開始時点に在籍する選手は既存として、連携の慣れを登録します（登録済みの慣れは変えません）。
	for item: Dictionary in entries:
		var state_entry: Variant = work.player_campaign_states.get(item["id"] as String)
		if state_entry is Dictionary:
			PlayerTacticalFamiliarity.register(state_entry as Dictionary, item["id"] as String, false)
	var salary_total: int = 0
	for item: Dictionary in entries:
		var entry: Dictionary = _make_entry(work, item["record"] as Dictionary, item["starter"] as bool)
		var salary: int = maxi(_rules.salary_minimum, roundi(float(_suggested(entry)) * salary_ratio))
		var contract: PlayerContract = _contract(item["id"] as String, work.club_id, salary, work.season, work.season, PlayerContract.STATUS_ACTIVE)
		market.contracts[item["id"] as String] = contract
		market.records[item["id"] as String] = entry
		salary_total += salary
	club.committed_salary += salary_total
	var saved: Error = _economy.save_club(work, club)
	if saved != OK:
		return _fail("クラブの経営の状態へ保存できません")
	_write_market(work, market)
	return _ok()


# {
#   責務: [_register_market_work: 他クラブの選手を、そのクラブのIDを付けて市場の契約として登録します]
#   処理: [1: 登録元のクラブIDを確かめる; 2: 選手の記録へクラブIDを付ける; 3: 市場内の重複（契約・記録）を確かめる; 4: 記録と契約を作って市場へ書く]
#   引数: [work: 作業用の状態; record: 選手の記録; club_id: 所属クラブID（自クラブと違うこと）; starter: 所属クラブでの先発の印]
#   戻り値: [Dictionary: {ok, error}]
# }
func _register_market_work(work: CampaignState, record: Dictionary, club_id: String, starter: bool) -> Dictionary:
	if club_id.is_empty() or club_id == work.club_id:
		return _fail("登録する選手のクラブIDが不正です")
	var scoped: Dictionary = TransferPlayerIds.scope_record(club_id, record)
	var player_id: String = TransferPlayerIds.player_id_of(scoped)
	if player_id.is_empty():
		return _fail("選手のIDがありません")
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	if market.contracts.has(player_id) or market.records.has(player_id):
		return _fail("選手は既に登録されています: " + player_id)
	var entry: Dictionary = _make_entry(work, scoped, starter)
	market.records[player_id] = entry
	market.contracts[player_id] = _contract(player_id, club_id, _suggested(entry), work.season, work.season, PlayerContract.STATUS_ACTIVE)
	_write_market(work, market)
	return _ok()


# {
#   責務: [_register_free_work: 元のクラブのIDを付けた選手を自由契約として市場へ登録します]
#   処理: [1: 元のクラブIDを確かめる; 2: 記録へ元のクラブIDを付ける; 3: 市場内の重複を確かめる; 4: 記録と自由契約の契約を作り、一覧へ入れる]
#   引数: [work: 作業用の状態; record: 選手の記録; origin_club_id: 元のクラブID]
#   戻り値: [Dictionary: {ok, error}]
# }
func _register_free_work(work: CampaignState, record: Dictionary, origin_club_id: String) -> Dictionary:
	if origin_club_id.is_empty():
		return _fail("元のクラブIDが空です")
	var scoped: Dictionary = TransferPlayerIds.scope_record(origin_club_id, record)
	var player_id: String = TransferPlayerIds.player_id_of(scoped)
	if player_id.is_empty():
		return _fail("選手のIDがありません")
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	if market.contracts.has(player_id) or market.records.has(player_id):
		return _fail("選手は既に登録されています: " + player_id)
	market.records[player_id] = _make_entry(work, scoped, false)
	market.contracts[player_id] = _contract(player_id, "", 0, work.season, work.season, PlayerContract.STATUS_FREE_AGENT)
	_insert_sorted(market.free_agent_ids, player_id)
	_write_market(work, market)
	return _ok()


# {
#   責務: [_refresh_pool_work: 作業用の複製の候補を、指定の週の乱数で選び直します]
#   処理: [1: 自由契約と他クラブの契約中の選手をIDの昇順で集める; 2: それぞれを上限まで乱数で選ぶ（流れの名前は別々）; 3: 選んだIDを昇順の一覧にして保存する]
#   引数: [work: 作業用の状態; week: 候補を決める週]
#   戻り値: [Dictionary: {ok, error}]
# }
func _refresh_pool_work(work: CampaignState, week: int) -> Dictionary:
	if week < 0:
		return _fail("候補の週が負です")
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	var contracted: Array[String] = []
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.status != PlayerContract.STATUS_FREE_AGENT and contract.club_id != work.club_id and market.records.has(player_id):
			contracted.append(player_id)
	var free_rng: RandomNumberGenerator = CampaignRandomStream.create(work.seed, work.season, week, StringName(SUBSYSTEM_POOL + FREE_AGENT_KEY))
	var contract_rng: RandomNumberGenerator = CampaignRandomStream.create(work.seed, work.season, week, StringName(SUBSYSTEM_POOL + CONTRACTED_KEY))
	var visible: Array[String] = _pick(market.free_agent_ids, _rules.free_agent_max, free_rng)
	for player_id: String in _pick(contracted, _rules.contracted_max, contract_rng):
		visible.append(player_id)
	visible.sort()
	market.visible_player_ids = visible
	market.pool_week = week
	_write_market(work, market)
	return _ok()


# {
#   責務: [_submit_work: 作業用の複製へオファーを出します（期間・年俸・候補・重複・25人枠を確かめてから予約や即時の決定を行います）]
#   処理: [1: 期間と年俸と候補を確かめる; 2: 同じ週の重複と25人枠を確かめる; 3: 自由契約は提示の基準と予算で即時に決め、受諾なら移籍する; 4: 既契約は返答の週を乱数で決め、予算を予約する]
#   引数: [work: 作業用の状態; player_id: 対象の選手ID; salary: 提示年俸]
#   戻り値: [Dictionary: {ok, error, offer_id, status, resolve_week, accepted}]
# }
func _submit_work(work: CampaignState, player_id: String, salary: int) -> Dictionary:
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	if not market.window_open or work.week_index > market.deadline_week:
		return _fail("移籍期限を過ぎているため、オファーを出せません")
	if salary < _rules.salary_minimum:
		return _fail("提示年俸が最小値より小さいです")
	if not market.visible_player_ids.has(player_id) or not market.contracts.has(player_id) or not market.records.has(player_id):
		return _fail("選手は候補に表示されていません: " + player_id)
	var contract: PlayerContract = market.contracts[player_id] as PlayerContract
	if contract.club_id == work.club_id:
		return _fail("自クラブの選手にはオファーを出せません")
	var offer_id: String = OFFER_PREFIX + player_id + "-w" + str(work.week_index)
	if market.pending_offers.has(offer_id) or market.settled_offers.has(offer_id):
		return _fail("同じ週に同じ選手へのオファーは一度だけです: " + offer_id)
	for pending_id: String in market.pending_offers:
		var pending: TransferOffer = market.pending_offers[pending_id] as TransferOffer
		if pending.player_id == player_id and pending.to_club_id == work.club_id:
			return _fail("同じ選手へのオファーが残っています: " + player_id)
	if _roster_count(market, work.club_id) + _pending_to(market, work.club_id) + 1 > _rules.max_players:
		return _fail("25人枠を超えるため、オファーを出せません")
	var club_result: Dictionary = _economy.read_club(work)
	if not (club_result["ok"] as bool):
		return _fail(str(club_result["error"]))
	var club: ClubState = club_result["club"] as ClubState
	var entry: Dictionary = market.records[player_id] as Dictionary
	var offer: TransferOffer = TransferOffer.new()
	offer.offer_id = offer_id
	offer.player_id = player_id
	offer.from_club_id = contract.club_id
	offer.to_club_id = work.club_id
	offer.salary = salary
	offer.submitted_week = work.week_index
	offer.rng_key = SUBSYSTEM_OFFER + offer_id
	var rng: RandomNumberGenerator = CampaignRandomStream.create(work.seed, work.season, work.week_index, StringName(offer.rng_key))
	if contract.status == PlayerContract.STATUS_FREE_AGENT:
		offer.resolve_week = work.week_index
		var suggested_value: int = _suggested(entry)
		var accepted: bool = float(salary) >= float(suggested_value) * _rules.free_agent_min_ratio
		if accepted and salary > club.available_budget():
			return _fail("予算が足りないため、オファーを出せません")
		offer.status = TransferOffer.STATUS_ACCEPTED if accepted else TransferOffer.STATUS_REJECTED
		if accepted:
			var committed: Error = _economy.commit_salary(club, salary)
			if committed != OK:
				return _fail("予算を確定できません")
			var signed: Error = _sign(work, market, offer)
			if signed != OK:
				return _fail("選手を登録できません: " + error_string(signed))
		market.settled_offers[offer_id] = String(offer.status)
		_save_club_and_market(work, club, market)
		return {"ok": true, "error": "", "offer_id": offer_id, "status": String(offer.status), "resolve_week": offer.resolve_week, "accepted": accepted}
	offer.resolve_week = work.week_index + _delay(rng)
	var reserved: Error = _economy.reserve_offer(club, offer_id, salary)
	if reserved != OK:
		return _fail("予算が足りないため、オファーを出せません")
	offer.status = TransferOffer.STATUS_PENDING
	market.pending_offers[offer_id] = offer
	_save_club_and_market(work, club, market)
	return {"ok": true, "error": "", "offer_id": offer_id, "status": String(offer.status), "resolve_week": offer.resolve_week, "accepted": false}


# {
#   責務: [_cancel_work: 作業用の複製で保留のオファーを取り消し、予約を解放します]
#   処理: [1: 保留で自クラブのオファーかを確かめる; 2: 予約を解放する; 3: 保留から外して取り消しの状態にする]
#   引数: [work: 作業用の状態; offer_id: 取り消すオファーのID]
#   戻り値: [Dictionary: {ok, error}]
# }
func _cancel_work(work: CampaignState, offer_id: String) -> Dictionary:
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	if not market.pending_offers.has(offer_id):
		return _fail("保留のオファーがありません: " + offer_id)
	var offer: TransferOffer = market.pending_offers[offer_id] as TransferOffer
	if offer.to_club_id != work.club_id:
		return _fail("自クラブのオファーではありません: " + offer_id)
	var club_result: Dictionary = _economy.read_club(work)
	if not (club_result["ok"] as bool):
		return _fail(str(club_result["error"]))
	var club: ClubState = club_result["club"] as ClubState
	var released: Error = _economy.release_offer_reserve(club, offer_id)
	if released != OK:
		return _fail("予約を解放できません: " + offer_id)
	market.pending_offers.erase(offer_id)
	market.settled_offers[offer_id] = String(TransferOffer.STATUS_CANCELLED)
	_save_club_and_market(work, club, market)
	return _ok()


# {
#   責務: [_resolve_work: 返答の週になったオファーを解決し、移籍の期限を過ぎた保留を期限切れにします]
#   処理: [1: 返答の週に来たオファーの受諾率と乱数による結果を、その週の最初の状態で全て求める; 2: 期限切れのものは予約を解放する; 3: 受諾の候補を受諾率の高い順（同点はオファーIDの順）に成立させる（25人枠を超えるものは拒否）; 4: 予約を確定へ移すか解放し、結果を記録する]
#   引数: [work: 作業用の状態]
#   戻り値: [Dictionary: {ok, error, decisions（処理の順の結果。各要素は offer_id・status・accepted・chance）}]
#   補足: [受諾の判定は、オファーIDの並び順に依存しません]
# }
func _resolve_work(work: CampaignState) -> Dictionary:
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	var club_result: Dictionary = _economy.read_club(work)
	if not (club_result["ok"] as bool):
		return _fail(str(club_result["error"]))
	var club: ClubState = club_result["club"] as ClubState
	var week: int = work.week_index
	var decisions: Array[Dictionary] = []
	var due: Array[Dictionary] = []
	for offer_id: String in TransferMarketState._sorted_keys(market.pending_offers):
		var offer: TransferOffer = market.pending_offers[offer_id] as TransferOffer
		if offer.resolve_week > week and week < market.deadline_week:
			continue
		if offer.resolve_week > week:
			var expired: Error = _economy.release_offer_reserve(club, offer_id)
			if expired != OK:
				return _fail("予約を解放できません: " + offer_id)
			market.pending_offers.erase(offer_id)
			market.settled_offers[offer_id] = String(TransferOffer.STATUS_EXPIRED)
			decisions.append({"offer_id": offer_id, "status": String(TransferOffer.STATUS_EXPIRED), "accepted": false, "chance": 0.0})
			continue
		var evaluation: Dictionary = _evaluate(work, market, club, offer)
		due.append({"offer_id": offer_id, "offer": offer, "chance": evaluation["chance"], "roll": evaluation["accepted"]})
	due.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		var left_chance: float = left["chance"] as float
		var right_chance: float = right["chance"] as float
		if left_chance != right_chance:
			return left_chance > right_chance
		return (left["offer_id"] as String) < (right["offer_id"] as String))
	for item: Dictionary in due:
		var offer_id: String = item["offer_id"] as String
		var offer: TransferOffer = item["offer"] as TransferOffer
		market.pending_offers.erase(offer_id)
		var accepted: bool = (item["roll"] as bool) and _roster_count(market, work.club_id) < _rules.max_players
		if accepted:
			var signed: Error = _sign(work, market, offer)
			if signed != OK:
				return _fail("選手を登録できません: " + error_string(signed))
			var settled: Error = _economy.settle_offer_reserve(club, offer_id, offer.salary)
			if settled != OK:
				return _fail("予約を確定できません: " + offer_id)
			offer.status = TransferOffer.STATUS_ACCEPTED
		else:
			var released: Error = _economy.release_offer_reserve(club, offer_id)
			if released != OK:
				return _fail("予約を解放できません: " + offer_id)
			offer.status = TransferOffer.STATUS_REJECTED
		market.settled_offers[offer_id] = String(offer.status)
		decisions.append({"offer_id": offer_id, "status": String(offer.status), "accepted": accepted, "chance": item["chance"]})
	market.window_open = week + 1 <= market.deadline_week
	_save_club_and_market(work, club, market)
	return {"ok": true, "error": "", "decisions": decisions}


# {
#   責務: [_evaluate: オファーの受諾率と、乱数による受諾の結果を求めます（市場を書き換えません）]
#   処理: [1: 契約が今も同じクラブの選手か確かめる（違えば受諾率0）; 2: 提示の比・規模・順位から受諾率を求める; 3: オファーの乱数の系列から結果を決める]
#   引数: [work: 作業用の状態; market: 移籍市場の状態; club: 自クラブの経営の状態; offer: 保留のオファー]
#   戻り値: [Dictionary: {chance（受諾率）, accepted（乱数による結果）}]
# }
func _evaluate(work: CampaignState, market: TransferMarketState, club: ClubState, offer: TransferOffer) -> Dictionary:
	var contract: PlayerContract = market.contracts.get(offer.player_id) as PlayerContract
	if contract == null or contract.club_id != offer.from_club_id or contract.status == PlayerContract.STATUS_FREE_AGENT:
		return {"chance": 0.0, "accepted": false}
	var entry: Dictionary = market.records[offer.player_id] as Dictionary
	var suggested_base: int = _suggested(entry)
	var ratio: float = float(offer.salary) / float(suggested_base)
	var scale_rules: ClubEconomyRules = _economy.rules()
	var scale_norm: float = TransferPricing.scale_position(club.club_scale, scale_rules.scale_min, scale_rules.scale_max)
	var chance: float = TransferPricing.acceptance_chance(_rules, ratio, scale_norm, _opportunity(market, offer.player_id))
	var rng: RandomNumberGenerator = CampaignRandomStream.create(work.seed, work.season, offer.submitted_week, StringName(offer.rng_key))
	_delay(rng)
	return {"chance": chance, "accepted": rng.randf() < chance}


# {
#   責務: [_renew_work: 今季末に切れる自クラブの選手と1年の契約を結び直します]
#   処理: [1: 締め済みでないことと、今季末に切れる自クラブの契約であることを確かめる; 2: 年俸の最小値を確かめる; 3: 増える時だけ予算に収まるか確かめ、確定の年俸を古い金額から新しい金額へ一度に変える; 4: 契約の季と状態を更新する]
#   引数: [work: 作業用の状態; player_id: 選手ID; salary: 新しい年俸]
#   戻り値: [Dictionary: {ok, error}]
#   補足: [予算を超えている時は、年俸を増やす更改だけ拒否されます]
# }
func _renew_work(work: CampaignState, player_id: String, salary: int) -> Dictionary:
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	if market.contract_settled_season == work.season:
		return _fail("この季の契約は既に締め済みです")
	var contract: PlayerContract = market.contracts.get(player_id) as PlayerContract
	if contract == null or contract.club_id != work.club_id or contract.status == PlayerContract.STATUS_FREE_AGENT or contract.end_season != work.season:
		return _fail("今季末に切れる自クラブの契約ではありません: " + player_id)
	if salary < _rules.salary_minimum:
		return _fail("更改の年俸が最小値より小さいです")
	var club_result: Dictionary = _economy.read_club(work)
	if not (club_result["ok"] as bool):
		return _fail(str(club_result["error"]))
	var club: ClubState = club_result["club"] as ClubState
	var changed: Error = _economy.change_committed_salary(club, contract.salary, salary)
	if changed != OK:
		return _fail("予算が足りないため、更改できません")
	contract.salary = salary
	contract.start_season = work.season + 1
	contract.end_season = work.season + _rules.length_seasons
	contract.status = PlayerContract.STATUS_ACTIVE
	_save_club_and_market(work, club, market)
	return _ok()


# {
#   責務: [_release_work: 自クラブの選手を解雇し、自由契約へ戻します]
#   処理: [1: 締め済みでないことと自クラブの選手であることを確かめる; 2: 契約を自由契約にし、先発の印を外す; 3: 先発が足りなければ _fill_starters で控えから補う; 4: 25人枠・先発・GKを確かめ、補った先発の印を書く; 5: 確定の年俸を外して保存する]
#   引数: [work: 作業用の状態; player_id: 選手ID]
#   戻り値: [Dictionary: {ok, error}]
# }
func _release_work(work: CampaignState, player_id: String) -> Dictionary:
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	if market.contract_settled_season == work.season:
		return _fail("この季の契約は既に締め済みです")
	var contract: PlayerContract = market.contracts.get(player_id) as PlayerContract
	if contract == null or contract.club_id != work.club_id or contract.status == PlayerContract.STATUS_FREE_AGENT:
		return _fail("自クラブの選手ではありません: " + player_id)
	var club_result: Dictionary = _economy.read_club(work)
	if not (club_result["ok"] as bool):
		return _fail(str(club_result["error"]))
	var club: ClubState = club_result["club"] as ClubState
	var old_salary: int = contract.salary
	contract.club_id = ""
	contract.salary = 0
	contract.start_season = work.season
	contract.end_season = work.season
	contract.status = PlayerContract.STATUS_FREE_AGENT
	(market.records[player_id] as Dictionary)["starter"] = false
	_insert_sorted(market.free_agent_ids, player_id)
	_forget_cohesion(work, player_id)
	var promoted: Array[String] = _fill_starters(market, work.club_id)
	var checked: String = _check_roster_shape(market, work.club_id, promoted)
	if not checked.is_empty():
		return _fail(checked)
	_apply_promotions(market, promoted)
	var released: Error = _economy.release_salary(club, old_salary)
	if released != OK:
		return _fail("年俸の確定を外せません")
	_save_club_and_market(work, club, market)
	return _ok()


# {
#   責務: [_begin_season_end_work: 今季末に切れる自クラブの契約に印を付けます（更改と解雇の対象になる）]
#   処理: [1: 締め済みでないことを確かめる; 2: 実績の倍率を今季の記録で更新する; 3: 今季末に切れる有効な契約を切れる状態にする; 4: 件数を返す]
#   引数: [work: 作業用の状態]
#   戻り値: [Dictionary: {ok, error, count（印を付けた件数）}]
#   副作用: [市場の契約の状態と実績の倍率を書き換えます]
# }
func _begin_season_end_work(work: CampaignState) -> Dictionary:
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	if market.contract_settled_season == work.season:
		return _fail("この季の契約は既に締め済みです")
	_refresh_performance(work, market)
	var count: int = 0
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.status == PlayerContract.STATUS_ACTIVE and contract.end_season == work.season:
			contract.status = PlayerContract.STATUS_EXPIRING
			count += 1
	_write_market(work, market)
	return {"ok": true, "error": "", "count": count}


# {
#   責務: [close_season: 季の終わりの契約の処理と経営の締めを一つの窓口で行います（#167はこの窓口だけを呼びます）]
#   処理: [1: 締める季が今の季と一致するか確かめる; 2: 作業用の複製で _close_season_work を行う; 3: 成功した時だけ反映する]
#   引数: [state: キャンペーンの状態（成功した時だけ書き換える）; summary: {season: 締める季, final_rank: 最終順位}]
#   戻り値: [Dictionary: {ok, error, released（自由契約へ戻した選手ID）, expired（期限切れのオファー数）, expiring_salary（切れた年俸の合計）, close（経営の締めの結果）}]
#   副作用: [成功した時だけ、契約・オファー・経営の状態を一度に書き換えます]
#   補足: [同じ季は一度だけ締められます。締め後の更改・解雇は拒否されるため、年俸を二重に外しません]
# }
func close_season(state: CampaignState, summary: Dictionary) -> Dictionary:
	return _transact(state, _close_season_work.bind(summary))


# {
#   責務: [_close_season_work: 季の終わりの契約の処理（切れる契約の解除・保留の期限切れ・経営の締め）を作業用の複製で行います]
#   処理: [1: 締める季を確かめ、締め済みでないことを確かめる; 2: 切れる契約に印を付け、更改されなかった分を自由契約へ戻す; 3: 保留のオファーを期限切れにして予約を解放する; 4: 先発の人数を補って確かめる; 5: 切れた年俸の合計を求めて経営を締める; 6: 締めた季を記録する]
#   引数: [work: 作業用の状態; summary: {season, final_rank}]
#   戻り値: [Dictionary: 締めの結果（ok・error を含む）]
#   補足: [切れた年俸の合計は契約の一覧から求めるため、呼び出し側が数値を渡すことはありません]
# }
func _close_season_work(work: CampaignState, summary: Dictionary) -> Dictionary:
	var season_value: Variant = summary.get("season")
	if not season_value is int or (season_value as int) != work.season:
		return _fail("締める季が今の季と一致しません")
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	if market.contract_settled_season == work.season:
		return _fail("この季は既に締め済みです")
	var club_result: Dictionary = _economy.read_club(work)
	if not (club_result["ok"] as bool):
		return _fail(str(club_result["error"]))
	var club: ClubState = club_result["club"] as ClubState
	_refresh_performance(work, market)
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.club_id == work.club_id and contract.status == PlayerContract.STATUS_ACTIVE and contract.end_season == work.season:
			contract.status = PlayerContract.STATUS_EXPIRING
	# 先発かGKが足りない時は、切れる選手の中から足りない分だけ1年の緊急更改で残します（予算を超えても残します）。
	var emergency: Dictionary = _emergency_renewals(work, market)
	if not (emergency["ok"] as bool):
		return _fail(str(emergency["error"]))
	var renewed: Array[String] = []
	for player_id: Variant in emergency["renewed"] as Array:
		renewed.append(str(player_id))
	var promoted_bench: Array[String] = []
	for player_id: Variant in emergency["promoted"] as Array:
		promoted_bench.append(str(player_id))
	var expiring_salary: int = 0
	var released: Array[String] = []
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.club_id == work.club_id and contract.status == PlayerContract.STATUS_EXPIRING:
			expiring_salary += contract.salary
			released.append(player_id)
	for player_id: String in released:
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		contract.club_id = ""
		contract.salary = 0
		contract.start_season = work.season
		contract.end_season = work.season
		contract.status = PlayerContract.STATUS_FREE_AGENT
		_forget_cohesion(work, player_id)
		(market.records[player_id] as Dictionary)["starter"] = false
		_insert_sorted(market.free_agent_ids, player_id)
	var expired: int = 0
	for offer_id: String in TransferMarketState._sorted_keys(market.pending_offers):
		var released_reserve: Error = _economy.release_offer_reserve(club, offer_id)
		if released_reserve != OK:
			return _fail("予約を解放できません: " + offer_id)
		market.pending_offers.erase(offer_id)
		market.settled_offers[offer_id] = String(TransferOffer.STATUS_EXPIRED)
		expired += 1
	var promoted: Array[String] = _fill_starters(market, work.club_id)
	var checked: String = _check_roster_shape(market, work.club_id, promoted)
	if not checked.is_empty():
		return _fail("季の締めの後の選手が条件を満たしません: " + checked)
	_apply_promotions(market, promoted)
	market.window_open = false
	var saved: Error = _economy.save_club(work, club)
	if saved != OK:
		return _fail("クラブの経営の状態へ保存できません")
	var closing: Dictionary = summary.duplicate(true)
	closing["expiring_salary"] = expiring_salary
	var closed: Dictionary = _economy.close_season_in_campaign(work, closing)
	if not (closed["ok"] as bool):
		return _fail(str(closed["error"]))
	market.contract_settled_season = work.season
	_write_market(work, market)
	return {"ok": true, "error": "", "released": released, "expired": expired, "expiring_salary": expiring_salary, "emergency_renewals": renewed, "emergency_promoted": promoted_bench, "emergency_shortfall": emergency["shortfall"] as int, "overrun": closed["next_budget_overrun"], "close": closed}


# {
#   責務: [_emergency_renewals: 季の締めで先発を11人（GK1人以上）に揃えるため、控えを先に補い、足りなければ切れる自クラブの選手を今の年俸のまま残します]
#   処理: [1: 残る選手（切れない自クラブの選手）を先発と控えに分ける; 2: GKを先に、残りを控えのIDの順に先発へ補う（費用はかからない）; 3: まだ足りなければ切れる選手を年俸の安い順（GKを先に、同じならID順）に今の年俸のまま残す; 4: 先発の下限（7人）とGKの下限を確かめ、11人に届かない数を求める; 5: 補った選手と残した選手の先発の印と契約を書く]
#   引数: [work: 作業用の状態; market: 移籍市場の状態（書き換える）]
#   戻り値: [Dictionary: {ok: bool, error: String, renewed: Array（残した選手ID）, promoted: Array（控えから補った選手ID）, shortfall: int（11人に届かなかった先発の数）}]
#   副作用: [残す選手の契約と先発の印を書き換えます（呼び出し側が作業用の複製を渡します）。年俸は変えないので確定の年俸も変わりません]
#   補足: [下限の7人は、切れる選手でも埋まらない時だけ許します。残した選手の年俸の超過は締めの結果の overrun に記録され、超えている間は新しい契約と増える更改を断ります]
# }
func _emergency_renewals(work: CampaignState, market: TransferMarketState) -> Dictionary:
	var target: int = _rules.max_starters
	var lineup: Array[String] = []
	var bench: Array[String] = []
	var expiring: Array[String] = []
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.club_id != work.club_id:
			continue
		if contract.status == PlayerContract.STATUS_EXPIRING:
			expiring.append(player_id)
		elif contract.status != PlayerContract.STATUS_FREE_AGENT:
			if (market.records[player_id] as Dictionary)["starter"] == true:
				lineup.append(player_id)
			else:
				bench.append(player_id)
	var promoted: Array[String] = []
	var renewed: Array[String] = []
	var demoted: Array[String] = []
	var original: Array[String] = lineup.duplicate()
	# 費用のかからない残りの控えから先に先発へ補います（GKが居なければ控えのGKを先に）。
	for player_id: String in _lineup_order(market, bench, _keeper_count_ids(market, lineup) < _rules.min_goalkeepers):
		if lineup.size() >= target:
			break
		promoted.append(player_id)
		lineup.append(player_id)
	# まだ足りなければ切れる選手を、年俸の安い順（ID順）に今の年俸のまま残します。年俸は変えないので確定の年俸も変わりません。
	var ordered: Array[Dictionary] = []
	for player_id: String in expiring:
		ordered.append({"id": player_id, "salary": (market.contracts[player_id] as PlayerContract).salary})
	ordered.sort_custom(_cheaper_first)
	var expiring_order: Array[String] = []
	for item: Dictionary in ordered:
		expiring_order.append(str(item["id"]))
	for player_id: String in _lineup_order(market, expiring_order, _keeper_count_ids(market, lineup) < _rules.min_goalkeepers):
		if lineup.size() >= target:
			break
		renewed.append(player_id)
		lineup.append(player_id)
	# 先発が11人で埋まっていてGKが足りない時は、控えか切れる選手のGKを先発へ入れ、元の先発のフィールド選手のうち総合力が最も低い1人を控えへ回します。
	var keeper_id: String = ""
	if _keeper_count_ids(market, lineup) < _rules.min_goalkeepers:
		for player_id: String in bench:
			if not promoted.has(player_id) and _is_keeper_id(market, player_id):
				keeper_id = player_id
				break
	if keeper_id.is_empty() and _keeper_count_ids(market, lineup) < _rules.min_goalkeepers:
		for player_id: String in expiring_order:
			if not renewed.has(player_id) and _is_keeper_id(market, player_id):
				keeper_id = player_id
				break
	if not keeper_id.is_empty():
		if lineup.size() >= target:
			var field_out: String = _weakest_field_starter(market, original, lineup)
			if not field_out.is_empty():
				lineup.erase(field_out)
				demoted.append(field_out)
		lineup.append(keeper_id)
		if bench.has(keeper_id):
			promoted.append(keeper_id)
		else:
			renewed.append(keeper_id)
	var shortfall: int = maxi(0, target - lineup.size())
	var keepers: int = _keeper_count_ids(market, lineup)
	if lineup.size() < _rules.min_starters or keepers < _rules.min_goalkeepers:
		return {"ok": false, "error": "切れる選手を残しても先発またはGKが足りません（先発 %d人・GK %d人）" % [lineup.size(), keepers], "renewed": [], "promoted": [], "shortfall": shortfall}
	for player_id: String in demoted:
		(market.records[player_id] as Dictionary)["starter"] = false
	for player_id: String in promoted:
		(market.records[player_id] as Dictionary)["starter"] = true
	for player_id: String in renewed:
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		contract.start_season = work.season + 1
		contract.end_season = work.season + _rules.length_seasons
		contract.status = PlayerContract.STATUS_ACTIVE
		(market.records[player_id] as Dictionary)["starter"] = true
	return {"ok": true, "error": "", "renewed": renewed, "promoted": promoted, "shortfall": shortfall}


# {
#   責務: [_weakest_field_starter: 先発の候補のうち、まだ先発に残っているフィールド選手で総合力が最も低い選手のIDを返します（GKは除く）]
#   処理: [1: 候補を順に見て、先発に残っていてGKでない選手を選ぶ; 2: 総合力が低い方を残す（同じならIDが先の方）]
#   引数: [market: 移籍市場の状態; starters: 候補のID（元の先発）; lineup: 今の先発の並び]
#   戻り値: [String: 見つかったID（無ければ空）]
#   補足: [市場は書き換えません。呼び出し側が先発から外して控えへ回します]
# }
func _weakest_field_starter(market: TransferMarketState, starters: Array[String], lineup: Array[String]) -> String:
	var weakest: String = ""
	var weakest_overall: float = 0.0
	for player_id: String in starters:
		if not lineup.has(player_id) or _is_keeper_id(market, player_id):
			continue
		var overall: float = JsonValue.number((market.records[player_id] as Dictionary)["overall"], 0.0)
		if weakest.is_empty() or overall < weakest_overall:
			weakest = player_id
			weakest_overall = overall
	return weakest


# {
#   責務: [_lineup_order: 候補のIDを先発へ入れる順に並べます（GKが足りない時は、先頭の GK を一人だけ先頭へ移します）]
#   処理: [1: 候補の並びを複製する; 2: GKが必要なら最初のGKを先頭へ移す; 3: 並びを返す]
#   引数: [market: 移籍市場の状態; ids: 候補のIDの並び（入れる順の元）; need_keeper: GKを先に入れる必要があるか]
#   戻り値: [Array[String]: 並べ直したID（候補と同じ要素）]
#   補足: [複製して並べるだけで市場は書き換えません。GKは一人目だけ先頭へ移し、残りは元の順のままにします]
# }
func _lineup_order(market: TransferMarketState, ids: Array[String], need_keeper: bool) -> Array[String]:
	var result: Array[String] = ids.duplicate()
	if not need_keeper:
		return result
	for index: int in result.size():
		if _is_keeper_id(market, result[index]):
			var keeper: String = result[index]
			result.remove_at(index)
			result.insert(0, keeper)
			break
	return result


# {
#   責務: [_cheaper_first: 二つの選手の候補のうち、年俸が安い方（同じならIDが小さい方）を先にします]
#   処理: [1: 年俸を比べ、違えば安い方を先にする; 2: 同じならIDの昇順で先にする]
#   引数: [left: 候補（id と salary）; right: 候補（id と salary）]
#   戻り値: [bool: left を先にするなら真]
# }
static func _cheaper_first(left: Dictionary, right: Dictionary) -> bool:
	if left["salary"] != right["salary"]:
		return (left["salary"] as int) < (right["salary"] as int)
	return str(left["id"]) < str(right["id"])


# {
#   責務: [_sign: 受諾したオファーの選手を自クラブの契約として登録します（試合用の能力とキャリアを作り、先発の印を外します）]
#   処理: [1: 試合用の能力を登録する; 2: キャリアを登録する; 3: 自由契約の一覧から外し、契約を自クラブの1年契約にする; 4: 先発の印を外す; 5: 契約成立の差し込み口を呼ぶ]
#   引数: [work: 作業用の状態; market: 移籍市場の状態; offer: 受諾したオファー]
#   戻り値: [Error: 成功はOK、失敗は登録の理由]
#   副作用: [市場の契約・記録と、選手の状態を書き換えます]
# }
func _sign(work: CampaignState, market: TransferMarketState, offer: TransferOffer) -> Error:
	var contract: PlayerContract = market.contracts[offer.player_id] as PlayerContract
	var entry: Dictionary = market.records[offer.player_id] as Dictionary
	var choice: Dictionary = {"tactical_discipline": DEFAULT_TACTICAL_DISCIPLINE, "starters": [], "bench": [(entry["record"] as Dictionary).duplicate(true)]}
	var training_result: Error = _training.register_team(work, choice)
	if training_result != OK:
		return training_result
	var growth_result: Error = _growth.register_team(work, choice)
	if growth_result != OK:
		return growth_result
	if contract.status == PlayerContract.STATUS_FREE_AGENT:
		market.free_agent_ids.erase(offer.player_id)
	contract.club_id = work.club_id
	contract.salary = offer.salary
	contract.start_season = work.season
	contract.end_season = work.season
	contract.status = PlayerContract.STATUS_ACTIVE
	entry["starter"] = false
	_on_contract_signed(work, offer.player_id)
	return OK


# {
#   責務: [_on_contract_signed: 契約が成立した選手を連携へ登録する差し込み口です（#163の新加入の登録をここから呼びます。今は何もしません）]
#   処理: [1: 差し込み口として何もしない]
#   引数: [work: 作業用の状態（成立と同じ複製で処理されるため、失敗すると契約ごと戻ります）; player_id: 成立した選手ID]
#   戻り値: [void]
#   補足: [この関数が契約成立の唯一の差し込み口です。自由契約の獲得と既契約の受諾の両方から呼ばれます]
# }
func _on_contract_signed(work: CampaignState, player_id: String) -> void:
	var state_entry: Variant = work.player_campaign_states.get(player_id)
	if state_entry is Dictionary:
		PlayerTacticalFamiliarity.register(state_entry as Dictionary, player_id, true)


# {
#   責務: [_forget_cohesion: 退団した選手の連携の慣れと、その選手を含む組の連携の値を外します（戻ってきた時は新加入として数え直すため）]
#   処理: [1: 選手の状態から慣れの項目を外す; 2: クラブの連携の組の値のうち、その選手を含む組を外す]
#   引数: [work: 作業用の状態（書き換える）; player_id: 退団する選手ID]
#   戻り値: [void: 値は返しません]
#   副作用: [work の選手の状態とクラブの連携（club_state）を書き換えます。連携の項目が無い時は何もしません]
# }
func _forget_cohesion(work: CampaignState, player_id: String) -> void:
	var state_entry: Variant = work.player_campaign_states.get(player_id)
	if state_entry is Dictionary:
		(state_entry as Dictionary).erase(PlayerTacticalFamiliarity.KEY)
	var club_dict: Dictionary = work.club_state as Dictionary
	var cohesion: Variant = club_dict.get(TeamCohesionState.KEY)
	if not cohesion is Dictionary or not (cohesion as Dictionary).get("pair_values") is Dictionary:
		return
	var pairs: Dictionary = (cohesion as Dictionary)["pair_values"] as Dictionary
	for key: Variant in pairs.keys():
		if TeamCohesionState.pair_ids(str(key)).has(player_id):
			pairs.erase(key)


# {
#   責務: [_save_club_and_market: 作業用の複製の経営と移籍市場を書き戻します]
#   処理: [1: 経営の状態を保存する; 2: 移籍市場を保存の形にする]
#   引数: [work: 作業用の状態; club: 経営の状態; market: 移籍市場]
#   戻り値: [void: 作業用の状態を書き換えます]
# }
func _save_club_and_market(work: CampaignState, club: ClubState, market: TransferMarketState) -> void:
	_economy.save_club(work, club)
	_write_market(work, market)


# {
#   責務: [_write_market: 移籍市場を作業用の状態の保存の形へ書きます]
#   処理: [1: 移籍市場を保存の形にして状態へ入れる]
#   引数: [work: 作業用の状態; market: 移籍市場]
#   戻り値: [void: 作業用の状態を書き換えます]
# }
func _write_market(work: CampaignState, market: TransferMarketState) -> void:
	work.transfer_market = market.to_section()


# {
#   責務: [_make_entry: 選手の記録から市場の記録（能力・伸びしろ・実績の倍率・先発の印）を作ります]
#   処理: [1: 選手IDと年齢を読む; 2: 伸びしろを作る; 3: 選手の状態があれば今季の記録から実績の倍率を求める（無ければ1.0）; 4: 記録を複製して項目を詰める]
#   引数: [work: 作業用の状態; record: 選手の記録; starter: 所属クラブでの先発の印]
#   戻り値: [Dictionary: {record, overall, potential, performance（年俸の倍率）, starter}]
# }
func _make_entry(work: CampaignState, record: Dictionary, starter: bool) -> Dictionary:
	var player_id: String = TransferPlayerIds.player_id_of(record)
	var raw: Variant = record.get("raw")
	var age: float = _growth.age_years_from_record(raw as Dictionary) if raw is Dictionary else 0.0
	var career: PlayerCareerState = _career_of(work, player_id, age)
	var season_record: Dictionary = {}
	var state_entry: Variant = work.player_campaign_states.get(player_id)
	if state_entry is Dictionary:
		season_record = PlayerSeasonRecord.of(state_entry as Dictionary, work.season)
	return {
		"record": record.duplicate(true),
		"overall": TransferPricing.overall_of(record, _rules.overall_max),
		"potential": career.potential,
		"performance": TransferPricing.performance_multiplier(_rules, season_record),
		"starter": starter,
	}


# {
#   責務: [_suggested: 記録から提示の基準の年俸を計算します]
#   処理: [1: 記録の総合値・潜在能力・実績を取り出す; 2: TransferPricing.suggested_salary に渡す]
#   引数: [entry: 市場の記録]
#   戻り値: [int: 提示の基準の年俸（1以上）]
# }
func renewal_ask(state: CampaignState, player_id: String) -> Dictionary:
	var loaded: Dictionary = read_market(state)
	if not (loaded["ok"] as bool):
		return {"ok": false, "salary": 0, "calculated": 0, "cap": 0, "error": str(loaded["error"])}
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	var contract: PlayerContract = market.contracts.get(player_id) as PlayerContract
	if contract == null or contract.club_id != state.club_id or contract.status == PlayerContract.STATUS_FREE_AGENT or contract.end_season != state.season:
		return {"ok": false, "salary": 0, "calculated": 0, "cap": 0, "error": "今季末に切れる自クラブの契約ではありません: " + player_id}
	var entry: Variant = market.records.get(player_id)
	if not entry is Dictionary:
		return {"ok": false, "salary": 0, "calculated": 0, "cap": 0, "error": "選手の記録がありません: " + player_id}
	var calculated: int = _suggested(entry as Dictionary)
	var cap: int = roundi(float(contract.salary) * (1.0 + _rules.renewal_raise_limit))
	var salary: int = maxi(_rules.salary_minimum, mini(calculated, cap))
	return {"ok": true, "salary": salary, "calculated": calculated, "cap": cap, "error": ""}


# {
#   責務: [_career_of: 選手のキャリアを、保存済みのものがあればそれを、無ければ生成して返します]
#   処理: [1: 選手の状態にキャリアがあれば読む; 2: 読めればそれを返す; 3: 無ければ成長の窓口で作る]
#   引数: [work: 作業中の状態; player_id: 選手のID; age: 年齢（年）]
#   戻り値: [PlayerCareerState: キャリア]
# }
func _career_of(work: CampaignState, player_id: String, age: float) -> PlayerCareerState:
	var state_entry: Variant = work.player_campaign_states.get(player_id)
	if state_entry is Dictionary and (state_entry as Dictionary).has(PlayerCareerState.DICTIONARY_KEY):
		var read: Dictionary = PlayerCareerState.from_dictionary(player_id, (state_entry as Dictionary)[PlayerCareerState.DICTIONARY_KEY])
		if read["ok"] as bool:
			return read["career"] as PlayerCareerState
	return _growth.create_career(work.seed, player_id, age)


# {
#   責務: [_apply_potentials: 生成した潜在能力を、各選手のキャリアへ入れます]
#   処理: [1: 選手IDを昇順に並べる; 2: キャリアを読み、潜在能力だけを生成値にして書き戻す; 3: 読めない時は理由を返す]
#   引数: [work: 作業中の状態（書き換える）; potentials: 選手のIDから潜在能力の辞書]
#   戻り値: [String: 失敗の理由（成功は空）]
#   副作用: [work の選手のキャリアの潜在能力を書き換えます]
# }
func _apply_potentials(work: CampaignState, potentials: Dictionary) -> String:
	var ids: Array = potentials.keys()
	ids.sort()
	for player_id: Variant in ids:
		var entry: Variant = work.player_campaign_states.get(str(player_id))
		if not entry is Dictionary or not (entry as Dictionary).has(PlayerCareerState.DICTIONARY_KEY):
			return "選手の状態が見つかりません: " + str(player_id)
		var read: Dictionary = PlayerCareerState.from_dictionary(str(player_id), (entry as Dictionary)[PlayerCareerState.DICTIONARY_KEY])
		if not (read["ok"] as bool):
			return "選手のキャリアを読めません: " + str(read["error"])
		var career: PlayerCareerState = read["career"] as PlayerCareerState
		career.potential = JsonValue.number(potentials[player_id], 0.0)
		(entry as Dictionary)[PlayerCareerState.DICTIONARY_KEY] = career.to_dictionary()
	return ""


func _suggested(entry: Dictionary) -> int:
	var overall: float = TransferRules._to_float(entry["overall"])
	var potential: float = TransferRules._to_float(entry["potential"])
	var performance: float = TransferRules._to_float(entry["performance"])
	return TransferPricing.suggested_salary(_rules, overall, potential, performance)


# {
#   責務: [_opportunity: 選手の出場機会（0〜1。所属の中で下の順位ほど高い）を計算します]
#   処理: [1: 所属クラブの契約中の選手を総合値の高い順（同じならIDの昇順）に並べる; 2: 選手の順位を0〜1の位置にする; 3: 一人だけや所属なしは0.5にする]
#   引数: [market: 移籍市場; player_id: 選手ID]
#   戻り値: [float: 出場機会（0〜1）]
# }
func _opportunity(market: TransferMarketState, player_id: String) -> float:
	var contract: PlayerContract = market.contracts[player_id] as PlayerContract
	if contract.club_id.is_empty():
		return 0.5
	var members: Array[Dictionary] = []
	for other_id: String in TransferMarketState._sorted_keys(market.contracts):
		var other: PlayerContract = market.contracts[other_id] as PlayerContract
		if other.club_id == contract.club_id and other.status != PlayerContract.STATUS_FREE_AGENT and market.records.has(other_id):
			var other_overall: float = TransferRules._to_float((market.records[other_id] as Dictionary)["overall"])
			members.append({"id": other_id, "overall": other_overall})
	if members.size() <= 1:
		return 0.5
	members.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		if left["overall"] != right["overall"]:
			return (left["overall"] as float) > (right["overall"] as float)
		return (left["id"] as String) < (right["id"] as String))
	for index: int in members.size():
		if members[index]["id"] == player_id:
			return float(index) / float(members.size() - 1)
	return 0.5


# {
#   責務: [_delay: 返答までの週数を乱数で決めます（指定の範囲の整数）]
#   処理: [1: 乱数の流れから範囲の整数を一つ引く]
#   引数: [rng: 返答の乱数の流れ]
#   戻り値: [int: 返答までの週数]
# }
func _delay(rng: RandomNumberGenerator) -> int:
	return rng.randi_range(_rules.resolve_min_weeks, _rules.resolve_max_weeks)


# {
#   責務: [_pick: 候補の一覧から乱数で上限まで選びます（昇順の一覧を並べ替えてから選ぶ）]
#   処理: [1: 候補を昇順に複製する; 2: 部分的なフィッシャー・イェーツで上限の数まで入れ替える; 3: 選んだものを昇順にして返す]
#   引数: [candidates: 候補のID一覧; limit: 上限の数; rng: 乱数の流れ]
#   戻り値: [Array[String]: 選んだIDの昇順の一覧]
# }
func _pick(candidates: Array[String], limit: int, rng: RandomNumberGenerator) -> Array[String]:
	var pool: Array[String] = candidates.duplicate()
	pool.sort()
	var count: int = mini(limit, pool.size())
	for index: int in count:
		var other: int = rng.randi_range(index, pool.size() - 1)
		var held: String = pool[index]
		pool[index] = pool[other]
		pool[other] = held
	var chosen: Array[String] = []
	for index: int in count:
		chosen.append(pool[index])
	chosen.sort()
	return chosen


# {
#   責務: [_shape_error: 25人枠・先発の人数・GKの数が決まりを満たすかを確かめ、満たさない時は理由を返します]
#   処理: [1: 人数が25人以下か確かめる; 2: 先発の人数が範囲（既定は7〜11）にあるか確かめる; 3: GKの数が最低人数以上か確かめる]
#   引数: [total: 所属の人数; starters: 先発の人数; keepers: GKの人数]
#   戻り値: [String: 空なら満たす、違反の時は理由]
# }
func _shape_error(total: int, starters: int, keepers: int) -> String:
	if total > _rules.max_players:
		return "25人枠を超えます: %d人" % total
	if starters < _rules.min_starters or starters > _rules.max_starters:
		return "先発は%d〜%d人必要です（現在%d人）" % [_rules.min_starters, _rules.max_starters, starters]
	if keepers < _rules.min_goalkeepers:
		return "GKは%d人以上必要です（現在%d人）" % [_rules.min_goalkeepers, keepers]
	return ""


# {
#   責務: [_keeper_count_records: チームデータの選手の一覧のうちGKの人数を数えます]
#   処理: [1: 各要素を辞書として配置Yを見る; 2: GKの配置Yと一致する数を返す]
#   引数: [records: チームデータの選手の一覧]
#   戻り値: [int: GKの人数]
# }
func _keeper_count_records(records: Array) -> int:
	var count: int = 0
	for record: Variant in records:
		if record is Dictionary and TransferPricing.is_goalkeeper(record as Dictionary, _rules.goalkeeper_position_y):
			count += 1
	return count


# {
#   責務: [_keeper_count_ids: 市場の選手IDの一覧のうちGKの人数を数えます]
#   処理: [1: 各IDの記録のチームデータを見る; 2: GKの配置Yと一致する数を返す]
#   引数: [market: 移籍市場; ids: 選手IDの一覧]
#   戻り値: [int: GKの人数]
# }
func _keeper_count_ids(market: TransferMarketState, ids: Array[String]) -> int:
	var count: int = 0
	for player_id: String in ids:
		if TransferPricing.is_goalkeeper((market.records[player_id] as Dictionary)["record"] as Dictionary, _rules.goalkeeper_position_y):
			count += 1
	return count


# {
#   責務: [_player_id: チームデータの1人分の選手IDを正準のキーで取り出します]
#   処理: [1: raw を正準のキーへ直す; 2: ID を文字列で返す（無ければ空）]
#   引数: [record: チームデータの1人分]
#   戻り値: [String: 選手ID（無い時は空）]
# }
static func _player_id(record: Dictionary) -> String:
	var source: Variant = record.get("raw")
	if not source is Dictionary:
		return ""
	var raw: Dictionary = TeamPayloadDecoder.canonical_keys(source as Dictionary, true)
	return str(raw.get("ID", ""))


# {
#   責務: [_own_ids: 市場で自クラブに所属する選手（契約中・今季末に切れる）のIDを昇順で返します]
#   処理: [1: 契約を昇順に見る; 2: 所属が一致し自由契約でないものを集める]
#   引数: [market: 移籍市場; club_id: クラブID]
#   戻り値: [Array[String]: 所属選手IDの昇順の一覧]
# }
static func _own_ids(market: TransferMarketState, club_id: String) -> Array[String]:
	var result: Array[String] = []
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		if _is_own(market, club_id, player_id):
			result.append(player_id)
	return result


# {
#   責務: [_is_own: 選手が指定のクラブに所属する契約中の選手かを判定します]
#   処理: [1: 契約があるか確かめる; 2: 所属が一致し自由契約でないかを返す]
#   引数: [market: 移籍市場; club_id: クラブID; player_id: 選手ID]
#   戻り値: [bool: 所属していればtrue]
# }
static func _is_own(market: TransferMarketState, club_id: String, player_id: String) -> bool:
	if not market.contracts.has(player_id):
		return false
	var contract: PlayerContract = market.contracts[player_id] as PlayerContract
	return contract.club_id == club_id and contract.status != PlayerContract.STATUS_FREE_AGENT


# {
#   責務: [_roster_count: 指定のクラブの所属人数（契約中・今季末に切れる）を数えます]
#   処理: [1: 所属の選手IDを集める; 2: 人数を返す]
#   引数: [market: 移籍市場; club_id: クラブID]
#   戻り値: [int: 所属人数]
# }
static func _roster_count(market: TransferMarketState, club_id: String) -> int:
	return _own_ids(market, club_id).size()


# {
#   責務: [_pending_to: 指定のクラブへの保留のオファーの数を数えます（25人枠の予約の数）]
#   処理: [1: 保留のオファーの獲得先を見る; 2: 一致する数を返す]
#   引数: [market: 移籍市場; club_id: クラブID]
#   戻り値: [int: 保留のオファーの数]
# }
static func _pending_to(market: TransferMarketState, club_id: String) -> int:
	var count: int = 0
	for offer_id: String in market.pending_offers:
		if (market.pending_offers[offer_id] as TransferOffer).to_club_id == club_id:
			count += 1
	return count


# {
#   責務: [_contract: 契約を一つ作ります]
#   処理: [1: 項目を入れた PlayerContract を作る]
#   引数: [player_id: 選手ID; club_id: 所属クラブ（自由契約は空）; salary: 年俸; start: 開始の季; end: 最後の季; status: 状態]
#   戻り値: [PlayerContract: 作った契約]
# }
static func _contract(player_id: String, club_id: String, salary: int, start: int, end: int, status: StringName) -> PlayerContract:
	var contract: PlayerContract = PlayerContract.new()
	contract.player_id = player_id
	contract.club_id = club_id
	contract.salary = salary
	contract.start_season = start
	contract.end_season = end
	contract.status = status
	return contract


# {
#   責務: [_insert_sorted: 一覧へ選手IDを重複なく昇順に入れます]
#   処理: [1: 既にあれば何もしない; 2: 入れて昇順に並べ直す]
#   引数: [ids: 選手IDの一覧（書き換える）; player_id: 入れる選手ID]
#   戻り値: [void: 一覧を書き換えます]
# }
static func _insert_sorted(ids: Array[String], player_id: String) -> void:
	if ids.has(player_id):
		return
	ids.append(player_id)
	ids.sort()


# {
#   責務: [_fill_starters: 先発が最小の人数に足りない時に、控えから補う選手のIDを決まった順で求めます]
#   処理: [1: 自クラブの選手を先発と控えに分ける; 2: 足りない人数を求める; 3: 先発にGKが居なければ控えのGKを先に並べる; 4: 残りを控えのIDの順に並べ、足りる人数だけ取る]
#   引数: [market: 移籍市場の状態; club_id: 自クラブID]
#   戻り値: [Array[String]: 先発へ補う選手のID（足りなければ空）]
#   補足: [求めるだけで市場は書き換えません。補った先発は呼び出し側が _apply_promotions で書きます]
# }
func _fill_starters(market: TransferMarketState, club_id: String) -> Array[String]:
	var own: Array[String] = _own_ids(market, club_id)
	var starters: Array[String] = []
	var bench: Array[String] = []
	for player_id: String in own:
		if (market.records[player_id] as Dictionary)["starter"] == true:
			starters.append(player_id)
		else:
			bench.append(player_id)
	var promoted: Array[String] = []
	var need: int = _rules.min_starters - starters.size()
	if need <= 0:
		return promoted
	var ordered: Array[String] = []
	if _keeper_count_ids(market, starters) == 0:
		for player_id: String in bench:
			if _is_keeper_id(market, player_id):
				ordered.append(player_id)
	for player_id: String in bench:
		if not ordered.has(player_id):
			ordered.append(player_id)
	for player_id: String in ordered:
		if promoted.size() >= need:
			break
		promoted.append(player_id)
	return promoted


# {
#   責務: [_apply_promotions: _fill_starters で求めた選手の先発の印を立てます]
#   処理: [1: 各IDの記録の先発の印を真にする]
#   引数: [market: 移籍市場の状態（書き換える）; promoted: 補う選手のID]
#   戻り値: [void]
#   副作用: [市場の記録の先発の印を書き換えます]
# }
func _apply_promotions(market: TransferMarketState, promoted: Array[String]) -> void:
	for player_id: String in promoted:
		(market.records[player_id] as Dictionary)["starter"] = true



# {
#   責務: [_check_roster_shape: 自クラブの選手に補った先発を足した時の人数・先発・GKの条件を確かめます]
#   処理: [1: 自クラブの選手の人数を数える; 2: 先発の印の人数と補う人数を足す; 3: GKの数を数える; 4: _shape_error で判定する]
#   引数: [market: 移籍市場の状態; club_id: 自クラブID; promoted: 補う選手のID]
#   戻り値: [String: 空なら条件を満たす。違えば理由]
# }
func _check_roster_shape(market: TransferMarketState, club_id: String, promoted: Array[String]) -> String:
	var own: Array[String] = _own_ids(market, club_id)
	var starters: int = 0
	for player_id: String in own:
		if (market.records[player_id] as Dictionary)["starter"] == true or promoted.has(player_id):
			starters += 1
	return _shape_error(own.size(), starters, _keeper_count_ids(market, own))


# {
#   責務: [_refresh_performance: 全ての選手の実績の倍率を、今季の記録から更新します]
#   処理: [1: 市場の記録を順に見る; 2: 選手の状態の今季の記録を読む（無ければ空）; 3: 倍率を求めて記録へ書く]
#   引数: [work: 作業用の状態; market: 移籍市場の状態（書き換える）]
#   戻り値: [void]
#   副作用: [市場の記録の倍率を書き換えます]
# }
func _refresh_performance(work: CampaignState, market: TransferMarketState) -> void:
	for player_id: String in TransferMarketState._sorted_keys(market.records):
		var season_record: Dictionary = {}
		var state_entry: Variant = work.player_campaign_states.get(player_id)
		if state_entry is Dictionary:
			season_record = PlayerSeasonRecord.of(state_entry as Dictionary, work.season)
		(market.records[player_id] as Dictionary)["performance"] = TransferPricing.performance_multiplier(_rules, season_record)


# {
#   責務: [_is_keeper_id: 市場の選手がGKかを返します]
#   処理: [1: 記録の選手を読む; 2: TransferPricing.is_goalkeeper で判定する]
#   引数: [market: 移籍市場の状態; player_id: 選手ID]
#   戻り値: [bool: GKなら真]
# }
func _is_keeper_id(market: TransferMarketState, player_id: String) -> bool:
	return TransferPricing.is_goalkeeper((market.records[player_id] as Dictionary)["record"] as Dictionary, _rules.goalkeeper_position_y)


# {
#   責務: [_records_of: 選手IDの一覧を、市場の記録の選手データの複製にします]
#   処理: [1: 各IDの記録を読む; 2: 選手データを複製して順に詰める]
#   引数: [market: 移籍市場の状態; ids: 選手IDの一覧]
#   戻り値: [Array: 選手データの複製の一覧]
# }
func _records_of(market: TransferMarketState, ids: Array[String]) -> Array:
	var result: Array = []
	for player_id: String in ids:
		result.append(((market.records[player_id] as Dictionary)["record"] as Dictionary).duplicate(true))
	return result


# {
#   責務: [_sort_by_order: 選手IDの一覧を元のチームデータの順に並べます（元に無い選手は後ろへ、同じ順なら IDの順）]
#   処理: [1: 元の順の番号を引く（無ければ大きな番号）; 2: 番号、同じなら IDの順で比べる]
#   引数: [ids: 並べる選手IDの一覧（書き換える）; order: 選手ID から元の順の番号への辞書]
#   戻り値: [void]
# }
static func _sort_by_order(ids: Array[String], order: Dictionary) -> void:
	ids.sort_custom(func(left: String, right: String) -> bool:
		var left_rank: int = PlayerSeasonRecord.count_of(order.get(left, 1000000000))
		var right_rank: int = PlayerSeasonRecord.count_of(order.get(right, 1000000000))
		if left_rank != right_rank:
			return left_rank < right_rank
		return left < right)


# {
#   責務: [_ok: 成功の結果を作ります]
#   処理: [1: ok を真にした辞書を返す]
#   引数: []
#   戻り値: [Dictionary: {ok: true, error: ""}]
# }
static func _ok() -> Dictionary:
	return {"ok": true, "error": ""}


# {
#   責務: [_fail: 失敗の結果を作ります]
#   処理: [1: ok を偽にして理由を入れた辞書を返す]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: {ok: false, error: 理由}]
# }
static func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}
