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
#   引数: [state: キャンペーンの状態（成功時に書き換える）; team_choice: チームの選択データ（TeamDefinition.to_choice と同じ形。書き換えない）]
#   戻り値: [Dictionary: {ok: bool, error: String}]
#   副作用: [成功した時だけ状態・クラブの経営・移籍市場を書き換えます]
# }
func register_team_contracts(state: CampaignState, team_choice: Dictionary) -> Dictionary:
	return _transact(state, _register_team_work.bind(team_choice))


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
#   責務: [register_free_agent: 自由契約の選手を、移籍市場へ登録します]
#   処理: [1: 選手IDの重複を見る; 2: 記録を作り、自由契約の契約と一覧へ入れる]
#   引数: [state: キャンペーンの状態（成功時に書き換える）; record: チームデータの1人分]
#   戻り値: [Dictionary: {ok: bool, error: String}]
#   副作用: [成功した時だけ移籍市場を書き換えます]
# }
func register_free_agent(state: CampaignState, record: Dictionary) -> Dictionary:
	return _transact(state, _register_free_work.bind(record))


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
#   責務: [settle_season_contracts: 今季末の契約の締めを一度だけ行います（未処理の契約が無い時だけ成功し、保留のオファーは全て期限切れにします）]
#   処理: [1: この季が締め済みでないことを確かめる; 2: 今季末に切れる契約が残っていないか確かめる; 3: 保留のオファーの予約を解放して期限切れにし、移籍期間を閉じる; 4: 締めた季を記録する]
#   引数: [state: キャンペーンの状態（成功時に書き換える）]
#   戻り値: [Dictionary: {ok: bool, error: String, expired: int（期限切れにしたオファーの数）}]
#   副作用: [成功した時だけ予約・移籍市場を書き換えます。二度目は ERR_ALREADY_IN_USE 相当のエラーで何も変えません]
# }
func settle_season_contracts(state: CampaignState) -> Dictionary:
	return _transact(state, _settle_work)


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
#   責務: [build_club_team_choice: 元のチームデータに、移籍で変わった自クラブの選手を反映した試合用の複製を作ります（元は書き換えません）]
#   処理: [1: 元の先発と控えから、今も自クラブの契約の選手だけを残す; 2: 移籍で獲得した自クラブの選手を控えへ加える; 3: 先発の人数・GKの数・25人枠を確かめる]
#   引数: [state: キャンペーンの状態; base_choice: 元のチームデータ（TeamDefinition.to_choice と同じ形。書き換えない）]
#   戻り値: [Dictionary: {ok: bool, team: Dictionary（成功時のチームデータの複製）, error: String}]
# }
func build_club_team_choice(state: CampaignState, base_choice: Dictionary) -> Dictionary:
	var loaded: Dictionary = read_market(state)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	var team: Dictionary = base_choice.duplicate(true)
	var starters: Array = []
	var bench: Array = []
	var listed: Dictionary = {}
	for list_key: String in ["starters", "bench"]:
		var records: Variant = base_choice.get(list_key, [])
		if not records is Array:
			return _fail("チームデータの" + list_key + "が一覧ではありません")
		for record: Variant in records as Array:
			if not record is Dictionary:
				return _fail("チームデータの選手が辞書ではありません")
			var player_id: String = _player_id(record as Dictionary)
			if player_id.is_empty() or listed.has(player_id):
				return _fail("チームデータの選手IDが空か重複しています")
			listed[player_id] = true
			if not _is_own(market, state.club_id, player_id):
				continue
			if list_key == "starters":
				starters.append((record as Dictionary).duplicate(true))
			else:
				bench.append((record as Dictionary).duplicate(true))
	for player_id: String in _own_ids(market, state.club_id):
		if not listed.has(player_id):
			bench.append((market.records[player_id] as Dictionary)["record"] as Dictionary)
	team["starters"] = starters
	team["bench"] = bench
	var keepers: int = _keeper_count_records(starters) + _keeper_count_records(bench)
	var checked: String = _shape_error(starters.size() + bench.size(), starters.size(), keepers)
	if not checked.is_empty():
		return _fail(checked)
	return {"ok": true, "team": team, "error": ""}


# {
#   責務: [_transact: 作業用の複製で処理を行い、成功した時だけ元の状態へ写します]
#   処理: [1: 状態を複製する; 2: 処理を複製へ適用する; 3: 成功した時だけ元へ写す]
#   引数: [state: 元の状態; action: 複製を受け取り結果の辞書（ok と error を持つ）を返す処理]
#   戻り値: [Dictionary: 処理の結果]
#   副作用: [成功した時だけ state を書き換えます]
# }
func _transact(state: CampaignState, action: Callable) -> Dictionary:
	if state == null:
		return _fail("状態がありません")
	var work: CampaignState = state.copy()
	var result: Dictionary = action.call(work) as Dictionary
	if result.get("ok", false) == true:
		state.assign_from(work)
	return result


# {
#   責務: [_register_team_work: 自クラブのチームを作業用の複製へ登録します]
#   処理: [1: 既存の契約が無いことを確かめる; 2: チームの形を確かめる; 3: 選手の状態・キャリアを登録する; 4: 記録と契約を作り、年俸の確定を加える]
#   引数: [work: 作業用の状態; team_choice: チームの選択データ]
#   戻り値: [Dictionary: {ok, error}]
# }
func _register_team_work(work: CampaignState, team_choice: Dictionary) -> Dictionary:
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
			var player_id: String = _player_id(record as Dictionary)
			if player_id.is_empty() or seen.has(player_id):
				return _fail("チームデータの選手IDが空か重複しています")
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
	var salary_total: int = 0
	for item: Dictionary in entries:
		var entry: Dictionary = _make_entry(work, item["record"] as Dictionary, item["starter"] as bool, _rules.default_performance_ratio)
		var salary: int = _suggested(entry)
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
#   責務: [_register_market_work: 他クラブの選手を作業用の複製の移籍市場へ登録します]
#   処理: [1: クラブIDと選手IDを確かめる; 2: 記録と提示の基準の契約を作る; 3: 市場へ入れる]
#   引数: [work: 作業用の状態; record: チームデータの1人分; club_id: 所属クラブ; starter: 先発の配置か]
#   戻り値: [Dictionary: {ok, error}]
# }
func _register_market_work(work: CampaignState, record: Dictionary, club_id: String, starter: bool) -> Dictionary:
	if club_id.is_empty() or club_id == work.club_id:
		return _fail("登録する選手のクラブIDが不正です")
	var player_id: String = _player_id(record)
	if player_id.is_empty():
		return _fail("選手のIDがありません")
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	if market.contracts.has(player_id):
		return _fail("選手は既に登録されています: " + player_id)
	var entry: Dictionary = _make_entry(work, record, starter, _rules.default_performance_ratio)
	market.records[player_id] = entry
	market.contracts[player_id] = _contract(player_id, club_id, _suggested(entry), work.season, work.season, PlayerContract.STATUS_ACTIVE)
	_write_market(work, market)
	return _ok()


# {
#   責務: [_register_free_work: 自由契約の選手を作業用の複製の移籍市場へ登録します]
#   処理: [1: 選手IDを確かめる; 2: 記録と自由契約の契約を作る; 3: 一覧へ昇順で入れる]
#   引数: [work: 作業用の状態; record: チームデータの1人分]
#   戻り値: [Dictionary: {ok, error}]
# }
func _register_free_work(work: CampaignState, record: Dictionary) -> Dictionary:
	var player_id: String = _player_id(record)
	if player_id.is_empty():
		return _fail("選手のIDがありません")
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	if market.contracts.has(player_id):
		return _fail("選手は既に登録されています: " + player_id)
	market.records[player_id] = _make_entry(work, record, false, _rules.default_performance_ratio)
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
#   責務: [_resolve_work: 作業用の複製で保留のオファーの返答を決めます（返答の週・期限切れ・移籍期間の閉じ方を含む）]
#   処理: [1: 保留のオファーをIDの昇順に見る; 2: 返答の週に来たものは乱数と受諾率で決め、受諾なら予約を確定して移籍する、拒否なら予約を解放する; 3: 期限の後に残るものは期限切れにする; 4: 次の週が期限の内かで移籍期間の開閉を決める]
#   引数: [work: 作業用の状態]
#   戻り値: [Dictionary: {ok, error, decisions}]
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
			decisions.append({"offer_id": offer_id, "status": String(TransferOffer.STATUS_EXPIRED), "accepted": false})
			continue
		var accepted: bool = _decide(work, market, club, offer)
		market.pending_offers.erase(offer_id)
		if not accepted:
			var released: Error = _economy.release_offer_reserve(club, offer_id)
			if released != OK:
				return _fail("予約を解放できません: " + offer_id)
		if accepted:
			var signed: Error = _sign(work, market, offer)
			if signed != OK:
				return _fail("選手を登録できません: " + error_string(signed))
			var settled: Error = _economy.settle_offer_reserve(club, offer_id, offer.salary)
			if settled != OK:
				return _fail("予約を確定できません: " + offer_id)
			offer.status = TransferOffer.STATUS_ACCEPTED
		else:
			offer.status = TransferOffer.STATUS_REJECTED
		market.settled_offers[offer_id] = String(offer.status)
		decisions.append({"offer_id": offer_id, "status": String(offer.status), "accepted": accepted})
	market.window_open = week + 1 <= market.deadline_week
	_save_club_and_market(work, club, market)
	return {"ok": true, "error": "", "decisions": decisions}


# {
#   責務: [_decide: 保留のオファーの受諾を乱数と現在の状態で決めます（同じ提出の週と名前なら同じ乱数）]
#   処理: [1: 契約が今も元のクラブにあり25人枠に空きがあるかを見る; 2: 提示の比・規模・出場機会から受諾率を計算する; 3: 返答の乱数の流れで、受諾率より小さい時だけ受諾とする]
#   引数: [work: 作業用の状態; market: 移籍市場; club: 自クラブの経営; offer: 保留のオファー]
#   戻り値: [bool: 受諾ならtrue]
# }
func _decide(work: CampaignState, market: TransferMarketState, club: ClubState, offer: TransferOffer) -> bool:
	var contract: PlayerContract = market.contracts.get(offer.player_id) as PlayerContract
	if contract == null or contract.club_id != offer.from_club_id or contract.status == PlayerContract.STATUS_FREE_AGENT:
		return false
	if _roster_count(market, work.club_id) >= _rules.max_players:
		return false
	var entry: Dictionary = market.records[offer.player_id] as Dictionary
	var suggested_base: int = _suggested(entry)
	var ratio: float = float(offer.salary) / float(suggested_base)
	var scale_rules: ClubEconomyRules = _economy.rules()
	var scale_norm: float = TransferPricing.scale_position(club.club_scale, scale_rules.scale_min, scale_rules.scale_max)
	var chance: float = TransferPricing.acceptance_chance(_rules, ratio, scale_norm, _opportunity(market, offer.player_id))
	var rng: RandomNumberGenerator = CampaignRandomStream.create(work.seed, work.season, offer.submitted_week, StringName(offer.rng_key))
	_delay(rng)
	return rng.randf() < chance


# {
#   責務: [_renew_work: 作業用の複製で今季末に切れる自クラブの契約を次の季の1年契約へ更改します]
#   処理: [1: 自クラブで今季末に切れる契約か確かめる; 2: 今の年俸を外し、新しい年俸を確保して確定する; 3: 次の季の1年契約にする]
#   引数: [work: 作業用の状態; player_id: 更改する選手ID; salary: 新しい年俸]
#   戻り値: [Dictionary: {ok, error}]
# }
func _renew_work(work: CampaignState, player_id: String, salary: int) -> Dictionary:
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	var contract: PlayerContract = market.contracts.get(player_id) as PlayerContract
	if contract == null or contract.club_id != work.club_id or contract.status == PlayerContract.STATUS_FREE_AGENT or contract.end_season != work.season:
		return _fail("今季末に切れる自クラブの契約ではありません: " + player_id)
	if salary < _rules.salary_minimum:
		return _fail("更改の年俸が最小値より小さいです")
	var club_result: Dictionary = _economy.read_club(work)
	if not (club_result["ok"] as bool):
		return _fail(str(club_result["error"]))
	var club: ClubState = club_result["club"] as ClubState
	var released: Error = _economy.release_salary(club, contract.salary)
	if released != OK:
		return _fail("現在の年俸を外せません")
	if not _economy.can_commit_salary(club, salary):
		return _fail("予算が足りないため、更改できません")
	var committed: Error = _economy.commit_salary(club, salary)
	if committed != OK:
		return _fail("年俸を確定できません")
	contract.salary = salary
	contract.start_season = work.season + 1
	contract.end_season = work.season + _rules.length_seasons
	contract.status = PlayerContract.STATUS_ACTIVE
	_save_club_and_market(work, club, market)
	return _ok()


# {
#   責務: [_release_work: 作業用の複製で自クラブの選手を自由契約にします（25人枠・先発・GKの最低人数の確認を含む）]
#   処理: [1: 自クラブの契約か確かめる; 2: 外した後の先発の人数とGKの数が最低を満たすか確かめる; 3: 年俸の確定を外し、自由契約の契約と一覧にする]
#   引数: [work: 作業用の状態; player_id: 解雇する選手ID]
#   戻り値: [Dictionary: {ok, error}]
# }
func _release_work(work: CampaignState, player_id: String) -> Dictionary:
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	var contract: PlayerContract = market.contracts.get(player_id) as PlayerContract
	if contract == null or contract.club_id != work.club_id or contract.status == PlayerContract.STATUS_FREE_AGENT:
		return _fail("自クラブの選手ではありません: " + player_id)
	var remaining: Array[String] = _own_ids(market, work.club_id)
	remaining.erase(player_id)
	var starters_after: int = 0
	for other_id: String in remaining:
		if (market.records[other_id] as Dictionary)["starter"] == true:
			starters_after += 1
	var shape_error: String = _shape_error(remaining.size(), starters_after, _keeper_count_ids(market, remaining))
	if not shape_error.is_empty():
		return _fail(shape_error)
	var club_result: Dictionary = _economy.read_club(work)
	if not (club_result["ok"] as bool):
		return _fail(str(club_result["error"]))
	var club: ClubState = club_result["club"] as ClubState
	var released: Error = _economy.release_salary(club, contract.salary)
	if released != OK:
		return _fail("年俸の確定を外せません")
	contract.club_id = ""
	contract.salary = 0
	contract.start_season = work.season
	contract.end_season = work.season
	contract.status = PlayerContract.STATUS_FREE_AGENT
	_insert_sorted(market.free_agent_ids, player_id)
	_save_club_and_market(work, club, market)
	return _ok()


# {
#   責務: [_begin_season_end_work: 作業用の複製で今季末に切れる契約を expiring にします]
#   処理: [1: 締め済みでないことを確かめる; 2: end_season が今季の契約の状態を expiring にし、件数を数える]
#   引数: [work: 作業用の状態]
#   戻り値: [Dictionary: {ok, error, count}]
# }
func _begin_season_end_work(work: CampaignState) -> Dictionary:
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	if market.contract_settled_season == work.season:
		return _fail("この季の契約は既に締め済みです")
	var count: int = 0
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.status == PlayerContract.STATUS_ACTIVE and contract.end_season == work.season:
			contract.status = PlayerContract.STATUS_EXPIRING
			count += 1
	_write_market(work, market)
	return {"ok": true, "error": "", "count": count}


# {
#   責務: [_settle_work: 作業用の複製で今季末の契約の締めを行います（未処理の契約が残れば失敗します）]
#   処理: [1: 締め済みでないことを確かめる; 2: 今季末に切れる自クラブの契約が残っていないか確かめる; 3: 保留のオファーを全て期限切れにして予約を解放する; 4: 移籍期間を閉じ、締めた季を記録する]
#   引数: [work: 作業用の状態]
#   戻り値: [Dictionary: {ok, error, expired}]
# }
func _settle_work(work: CampaignState) -> Dictionary:
	var loaded: Dictionary = read_market(work)
	if not (loaded["ok"] as bool):
		return _fail(str(loaded["error"]))
	var market: TransferMarketState = loaded["market"] as TransferMarketState
	if market.contract_settled_season == work.season:
		return _fail("この季の契約は既に締め済みです")
	if not list_season_end_contracts(work).is_empty():
		return _fail("今季末に切れる契約が未処理です")
	var club_result: Dictionary = _economy.read_club(work)
	if not (club_result["ok"] as bool):
		return _fail(str(club_result["error"]))
	var club: ClubState = club_result["club"] as ClubState
	var expired: int = 0
	for offer_id: String in TransferMarketState._sorted_keys(market.pending_offers):
		var released: Error = _economy.release_offer_reserve(club, offer_id)
		if released != OK:
			return _fail("予約を解放できません: " + offer_id)
		market.pending_offers.erase(offer_id)
		market.settled_offers[offer_id] = String(TransferOffer.STATUS_EXPIRED)
		expired += 1
	market.window_open = false
	market.contract_settled_season = work.season
	_save_club_and_market(work, club, market)
	return {"ok": true, "error": "", "expired": expired}


# {
#   責務: [_sign: 保留または自由契約のオファーを作業用の複製の選手の移籍として確定します（契約・選手の状態・キャリアを作る）]
#   処理: [1: 契約を自クラブの1年契約にする; 2: 選手の状態とキャリアを登録する（既にあれば変えない）; 3: 自由契約の一覧から外す]
#   引数: [work: 作業用の状態; market: 移籍市場（書き換える）; offer: 受諾されたオファー]
#   戻り値: [Error: 成功はOK]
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
	_on_contract_signed(work, offer.player_id)
	return OK


# {
#   責務: [_on_contract_signed: 契約が成立した選手を連携へ登録する差し込み口です（#163の新加入の登録をここから呼びます。今は何もしません）]
#   処理: [1: 差し込み口として何もしない]
#   引数: [work: 作業用の状態（成立と同じ複製で処理されるため、失敗すると契約ごと戻ります）; player_id: 成立した選手ID]
#   戻り値: [void]
#   補足: [この関数が契約成立の唯一の差し込み口です。自由契約の獲得と既契約の受諾の両方から呼ばれます]
# }
func _on_contract_signed(_work: CampaignState, _player_id: String) -> void:
	pass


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
#   責務: [_make_entry: チームデータの1人分から市場の記録（記録・総合値・潜在能力・実績・先発か）を作ります]
#   処理: [1: 記録を複製する; 2: 総合値を能力から計算する; 3: 潜在能力を選手のキャリアの式（キャンペーンの種と選手IDから）で求める; 4: 実績と先発の区分を入れる]
#   引数: [work: キャンペーンの状態（種を使う）; record: チームデータの1人分; starter: 先発の配置か; performance: 実績（0〜1）]
#   戻り値: [Dictionary: 市場の記録]
# }
func _make_entry(work: CampaignState, record: Dictionary, starter: bool, performance: float) -> Dictionary:
	var player_id: String = _player_id(record)
	var raw: Variant = record.get("raw")
	var age: float = _growth.age_years_from_record(raw as Dictionary) if raw is Dictionary else 0.0
	var career: PlayerCareerState = _growth.create_career(work.seed, player_id, age)
	return {
		"record": record.duplicate(true),
		"overall": TransferPricing.overall_of(record, _rules.overall_max),
		"potential": career.potential,
		"performance": performance,
		"starter": starter,
	}


# {
#   責務: [_suggested: 記録から提示の基準の年俸を計算します]
#   処理: [1: 記録の総合値・潜在能力・実績を取り出す; 2: TransferPricing.suggested_salary に渡す]
#   引数: [entry: 市場の記録]
#   戻り値: [int: 提示の基準の年俸（1以上）]
# }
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
