# {
#   責務: [TransferMarketState: 移籍市場の状態（契約・選手の記録・表示する候補・保留のオファー・移籍期限・締めた季）を保持し、キャンペーンの transfer_market の項目へ読み書きします]
#   フィールド: [window_open: 移籍期間が開いているか（transfer_window_open）; deadline_week: 移籍期限の週（deadline_week）; pool_week: 候補を決めた週（-1は未決定）; free_agent_ids: 自由契約の選手IDの一覧（昇順）; visible_player_ids: 表示する候補の選手IDの一覧（昇順）; contracts: 選手IDから契約への辞書; records: 選手IDから市場の記録（チームデータの1人分・総合値・潜在能力・実績・先発か）への辞書; pending_offers: オファーIDから保留のオファーへの辞書; settled_offers: オファーIDから決まった状態への辞書（再利用を防ぐ）; contract_settled_season: 契約を締めた季（0は未締め）]
#   補足: [保存は辞書の並びを昇順に揃えて書くため、同じ内容なら保存の結果も同じになります。読込時に全ての項目を検証し、不正なら失敗にします]
# }
class_name TransferMarketState
extends RefCounted

const FORMAT_VERSION: int = 1
const RECORD_KEYS: Array[String] = ["record", "overall", "potential", "performance", "starter"]

var window_open: bool = true
var deadline_week: int = 30
var pool_week: int = -1
var free_agent_ids: Array[String] = []
var visible_player_ids: Array[String] = []
var contracts: Dictionary = {}
var records: Dictionary = {}
var pending_offers: Dictionary = {}
var settled_offers: Dictionary = {}
var contract_settled_season: int = 0


# {
#   責務: [copy: 市場の状態の複製を作ります（保存の形を経由し、元と共有しません）]
#   処理: [1: to_section で保存の形にする; 2: from_section で作り直す（検証も通る）]
#   引数: []
#   戻り値: [TransferMarketState: 項目が同じ別の状態]
# }
func copy() -> TransferMarketState:
	var result: Dictionary = from_section(to_section())
	if not (result["ok"] as bool):
		return TransferMarketState.new()
	return result["market"] as TransferMarketState


# {
#   責務: [to_section: 市場の状態を保存用の辞書へ変換します]
#   処理: [1: 契約・記録・オファーを選手IDやオファーIDの昇順に並べて辞書にする; 2: 一覧は昇順のまま書く; 3: 項目を決まったキーで並べた辞書を返す]
#   引数: []
#   戻り値: [Dictionary: 保存用の辞書（JSONへ変換できる値だけ）]
# }
func to_section() -> Dictionary:
	var contract_section: Dictionary = {}
	for player_id: String in _sorted_keys(contracts):
		contract_section[player_id] = (contracts[player_id] as PlayerContract).to_section()
	var record_section: Dictionary = {}
	for player_id: String in _sorted_keys(records):
		record_section[player_id] = (records[player_id] as Dictionary).duplicate(true)
	var offer_section: Dictionary = {}
	for offer_id: String in _sorted_keys(pending_offers):
		offer_section[offer_id] = (pending_offers[offer_id] as TransferOffer).to_section()
	var settled_section: Dictionary = {}
	for offer_id: String in _sorted_keys(settled_offers):
		settled_section[offer_id] = settled_offers[offer_id] as String
	return {
		"format_version": FORMAT_VERSION,
		"window_open": window_open,
		"deadline_week": deadline_week,
		"pool_week": pool_week,
		"free_agent_ids": free_agent_ids.duplicate(),
		"visible_player_ids": visible_player_ids.duplicate(),
		"contracts": contract_section,
		"records": record_section,
		"pending_offers": offer_section,
		"settled_offers": settled_section,
		"contract_settled_season": contract_settled_season,
	}


# {
#   責務: [from_section: 保存用の辞書から市場の状態を作り、全ての項目を検証します]
#   処理: [1: 版と項目の型を確かめる; 2: 契約・記録・オファーを一件ずつ検証する; 3: 自由契約の一覧と契約の状態が一致するか、候補と保留のオファーの選手が契約にあるかを確かめる; 4: 全て正しい時だけ状態を作る]
#   引数: [value: 保存用の値（transfer_market の項目）]
#   戻り値: [Dictionary: {ok: bool, market: TransferMarketState（失敗時は null）, error: String}]
# }
static func from_section(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return _failure("transfer_marketがオブジェクトではありません")
	var data: Dictionary = value as Dictionary
	if _whole(data.get("format_version")) != FORMAT_VERSION:
		return _failure("transfer_marketの版が対応していません")
	var market: TransferMarketState = TransferMarketState.new()
	if not data.get("window_open") is bool:
		return _failure("window_openが真偽値ではありません")
	market.window_open = data["window_open"] as bool
	var deadline_value: Variant = _whole(data.get("deadline_week"))
	var pool_value: Variant = _whole(data.get("pool_week"))
	var settled_value: Variant = _whole(data.get("contract_settled_season"))
	if deadline_value == null or (deadline_value as int) < 0 or pool_value == null or (pool_value as int) < -1 or settled_value == null or (settled_value as int) < 0:
		return _failure("transfer_marketの週・季の整数が不正です")
	market.deadline_week = deadline_value as int
	market.pool_week = pool_value as int
	market.contract_settled_season = settled_value as int
	var free_ids: Variant = _string_list(data.get("free_agent_ids"))
	var visible_ids: Variant = _string_list(data.get("visible_player_ids"))
	if free_ids == null or visible_ids == null:
		return _failure("候補の一覧が文字列の配列ではありません")
	var error: String = market._read_contracts(data.get("contracts"))
	if error.is_empty():
		error = market._read_records(data.get("records"))
	if error.is_empty():
		error = market._read_offers(data.get("pending_offers"), data.get("settled_offers"))
	if not error.is_empty():
		return _failure(error)
	market.free_agent_ids = free_ids as Array[String]
	market.visible_player_ids = visible_ids as Array[String]
	error = market._check_links()
	if not error.is_empty():
		return _failure(error)
	return {"ok": true, "market": market, "error": ""}


# {
#   責務: [_read_contracts: 契約の辞書を読み、選手IDと契約の対応を検証します]
#   処理: [1: 辞書であることを確かめる; 2: 一件ずつ契約として検証し、キーと選手IDが一致するか確かめる; 3: 契約を写す]
#   引数: [value: 保存の契約の辞書]
#   戻り値: [String: 空なら成功、失敗なら理由]
# }
func _read_contracts(value: Variant) -> String:
	if not value is Dictionary:
		return "contractsがオブジェクトではありません"
	var source: Dictionary = value as Dictionary
	for key: Variant in source.keys():
		if not key is String:
			return "contractsのキーが文字列ではありません"
		var parsed: Dictionary = PlayerContract.from_section(source[key])
		if not (parsed["ok"] as bool):
			return str(parsed["error"])
		var contract: PlayerContract = parsed["contract"] as PlayerContract
		if contract.player_id != key:
			return "契約の選手IDがキーと一致しません: " + (key as String)
		contracts[key as String] = contract
	return ""


# {
#   責務: [_read_records: 選手の記録の辞書を読み、形を検証します]
#   処理: [1: 辞書であることを確かめる; 2: 一件ずつ記録の項目（チームデータの1人分・総合値・潜在能力・実績・先発か）を確かめる; 3: 記録を写す]
#   引数: [value: 保存の記録の辞書]
#   戻り値: [String: 空なら成功、失敗なら理由]
# }
func _read_records(value: Variant) -> String:
	if not value is Dictionary:
		return "recordsがオブジェクトではありません"
	var source: Dictionary = value as Dictionary
	for key: Variant in source.keys():
		if not key is String or not source[key] is Dictionary:
			return "recordsの項目が不正です"
		var entry: Dictionary = source[key] as Dictionary
		for item: String in RECORD_KEYS:
			if not entry.has(item):
				return "記録の必須の項目がありません: " + (key as String) + "." + item
		if not entry["record"] is Dictionary or not (entry["record"] as Dictionary).get("raw") is Dictionary:
			return "記録のチームデータが不正です: " + (key as String)
		if not (entry["overall"] is float or entry["overall"] is int) or not (entry["potential"] is float or entry["potential"] is int) or not (entry["performance"] is float or entry["performance"] is int):
			return "記録の数値が不正です: " + (key as String)
		if not entry["starter"] is bool:
			return "記録の先発の項目が真偽値ではありません: " + (key as String)
		records[key as String] = entry.duplicate(true)
	return ""


# {
#   責務: [_read_offers: 保留のオファーと決まったオファーの辞書を読み、検証します]
#   処理: [1: 保留のオファーを一件ずつ検証し、状態が pending か確かめる; 2: 決まったオファーの状態が既知かを確かめる; 3: 読めたものを写す]
#   引数: [pending_value: 保留のオファーの辞書; settled_value: 決まったオファーの辞書]
#   戻り値: [String: 空なら成功、失敗なら理由]
# }
func _read_offers(pending_value: Variant, settled_value: Variant) -> String:
	if not pending_value is Dictionary or not settled_value is Dictionary:
		return "オファーの項目がオブジェクトではありません"
	var pending_source: Dictionary = pending_value as Dictionary
	for key: Variant in pending_source.keys():
		var parsed: Dictionary = TransferOffer.from_section(pending_source[key])
		if not (parsed["ok"] as bool):
			return str(parsed["error"])
		var offer: TransferOffer = parsed["offer"] as TransferOffer
		if not key is String or offer.offer_id != key or offer.status != TransferOffer.STATUS_PENDING:
			return "保留のオファーのIDか状態が不正です: " + str(key)
		pending_offers[key as String] = offer
	var settled_source: Dictionary = settled_value as Dictionary
	for key: Variant in settled_source.keys():
		var status_text: Variant = settled_source[key]
		if not key is String or not status_text is String:
			return "決まったオファーの項目が不正です"
		var status: StringName = StringName(status_text as String)
		if status == TransferOffer.STATUS_PENDING or not TransferOffer.STATUSES.has(status):
			return "決まったオファーの状態が不正です: " + (key as String)
		settled_offers[key as String] = status_text as String
	return ""


# {
#   責務: [_check_links: 読んだ項目どうしの対応（契約と記録の組・候補・自由契約・保留のオファーが契約と一致するか）を確かめます]
#   処理: [1: 自由契約の一覧が契約の状態の free_agent と一致するか確かめる; 2: 候補の選手が契約にあるか確かめる; 3: 保留のオファーの選手が契約にあるか確かめる]
#   引数: []
#   戻り値: [String: 空なら成功、失敗なら理由]
# }
func _check_links() -> String:
	for player_id: String in _sorted_keys(contracts):
		if not records.has(player_id):
			return "契約の選手に記録がありません: " + player_id
	for player_id: String in _sorted_keys(records):
		if not contracts.has(player_id):
			return "記録の選手に契約がありません: " + player_id
	var expected_free: Array[String] = []
	for player_id: String in _sorted_keys(contracts):
		if (contracts[player_id] as PlayerContract).status == PlayerContract.STATUS_FREE_AGENT:
			expected_free.append(player_id)
	if expected_free != free_agent_ids:
		return "自由契約の一覧が契約と一致しません"
	for player_id: String in visible_player_ids:
		if not contracts.has(player_id):
			return "候補の選手に契約がありません: " + player_id
	for offer_id: String in _sorted_keys(pending_offers):
		var offer: TransferOffer = pending_offers[offer_id] as TransferOffer
		if not contracts.has(offer.player_id):
			return "保留のオファーの選手に契約がありません: " + offer_id
	return ""


# {
#   責務: [_sorted_keys: 辞書のキーを文字列として昇順に並べた一覧を返します]
#   処理: [1: キーを文字列にして配列へ入れる; 2: 昇順に並べる]
#   引数: [source: キーを並べる辞書]
#   戻り値: [Array[String]: 昇順のキーの一覧]
# }
static func _sorted_keys(source: Dictionary) -> Array[String]:
	var keys: Array[String] = []
	for key: Variant in source.keys():
		keys.append(str(key))
	keys.sort()
	return keys


# {
#   責務: [_string_list: 値が文字列の配列ならそのまま Array[String] にして返します]
#   処理: [1: 配列であることを確かめる; 2: 全ての要素が文字列かを確かめる; 3: 昇順で重複が無いことを確かめて返す]
#   引数: [value: 読む値]
#   戻り値: [Variant: Array[String]、または不正な時は null]
# }
static func _string_list(value: Variant) -> Variant:
	if not value is Array:
		return null
	var result: Array[String] = []
	for item: Variant in value as Array:
		if not item is String:
			return null
		result.append(item as String)
	for index: int in range(1, result.size()):
		if result[index] <= result[index - 1]:
			return null
	return result


# {
#   責務: [_whole: 整数として扱える値を整数にします]
#   処理: [1: int はそのまま返す; 2: 有限で整数値の float は int にする; 3: それ以外は null]
#   引数: [value: 読む値]
#   戻り値: [Variant: 整数（int）または null]
# }
static func _whole(value: Variant) -> Variant:
	if value is int:
		return value as int
	if value is float:
		var number: float = value as float
		if is_finite(number) and absf(number) < 9.0e18 and number == floorf(number):
			return int(number)
	return null


# {
#   責務: [_failure: 読込の失敗の結果を作ります]
#   処理: [1: ok を偽にして理由を入れた辞書を返す]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: {ok: false, market: null, error: 理由}]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "market": null, "error": message}
