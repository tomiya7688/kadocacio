# {
#   責務: [CampaignSaveCodec: キャンペーン状態と保存用の辞書を相互に変換し、形式版・必須キー・値の型を検証します。ファイルには触れません]
#   フィールド: [CURRENT_VERSION: 現行の保存形式の版; REQUIRED_KEYS: 保存辞書の必須キー; WEEK_KEYS: 週の辞書の必須キー; RESERVED_NAMES: Windowsで予約された名前（小文字）; OPTIONAL_KEYS: 欠けていても空として読むキー（課題tokenの一覧）]
# }
class_name CampaignSaveCodec
extends RefCounted

const CURRENT_VERSION: int = 1
const REQUIRED_KEYS: Array[String] = ["format_version", "campaign_id", "seed", "season", "week_index", "club_id", "competition_state_id", "week", "training_inventory", "player_campaign_states", "club_state"]
const OPTIONAL_KEYS: Array[String] = ["training_tokens", "rewarded_match_ids", "transfer_market", "campaign_progress", "practice_history"]
const WEEK_KEYS: Array[String] = ["official_fixture_id", "practice_fixture_id", "match_completed", "trained_player_ids", "rested_player_ids", "pending_notifications"]
const RESERVED_NAMES: Array[String] = ["con", "prn", "aux", "nul", "com1", "com2", "com3", "com4", "com5", "com6", "com7", "com8", "com9", "lpt1", "lpt2", "lpt3", "lpt4", "lpt5", "lpt6", "lpt7", "lpt8", "lpt9"]
const MAX_CAMPAIGN_ID_LENGTH: int = 64


# {
#   責務: [encode: キャンペーン状態を保存形式の辞書へ変えます。seedは欠けを防ぐため文字列にします]
#   処理: [1: 週の状態を辞書にする; 2: 在庫のキーを文字列へ変える; 3: 必須キーを揃えて返す]
#   引数: [state: 変換する状態]
#   戻り値: [Dictionary: JSONへ書ける辞書]
# }
static func encode(state: CampaignState) -> Dictionary:
	# 在庫の名前はJSONのキーなので文字列にします。
	var inventory: Dictionary = {}
	for item_name: StringName in state.training_inventory:
		inventory[String(item_name)] = state.training_inventory[item_name]
	var saved: Dictionary = {
		"format_version": state.format_version,
		"campaign_id": state.campaign_id,
		# 64ビットの値はJSONの数値だと丸められるため、文字列で書きます。
		"seed": str(state.seed),
		"season": state.season,
		"week_index": state.week_index,
		"club_id": state.club_id,
		"competition_state_id": state.competition_state_id,
		"week": _encode_week(state.week),
		"training_inventory": inventory,
		"training_tokens": _encode_tokens(state.training_tokens),
		# 報酬を受け取った試合IDは文字列の一覧で書きます（古い保存には無いので、読む時は空として扱います）。
		"rewarded_match_ids": _encode_match_ids(state.rewarded_match_ids),
		"player_campaign_states": state.player_campaign_states.duplicate(true),
		# club_stateも辞書と配列を深く複製し、返した辞書の書き換えが元の状態へ漏れないようにします。
		"club_state": _copy_value(state.club_state),
	}
	# 移籍市場は無い時（空の時）は項目を書かず、古い保存と同じ形のままにします。
	if not state.transfer_market.is_empty():
		saved["transfer_market"] = state.transfer_market.duplicate(true)
	# 長期の記録も、空の時は項目を書かず、古い保存と同じ形のままにします。
	if not state.progress.is_default():
		saved["campaign_progress"] = state.progress.to_dict()
	# 練習試合の履歴は空の時は項目を書かず、古い保存と同じ形のままにします。
	if not state.practice_history.is_empty():
		saved["practice_history"] = PracticeMatchHistory.encode(state.practice_history)
	return saved


# {
#   責務: [decode: 読み込んだ値を検証して、キャンペーン状態へ戻します]
#   処理: [1: 一番外側の辞書と形式版を確かめ、未来と旧の版は拒否する; 2: 必須キーと未知のキーを確かめる; 3: 整数・文字列・週・在庫の型と範囲を確かめ、状態を作る]
#   引数: [payload: JSONから読んだ値]
#   戻り値: [Dictionary: ok・state（失敗時null）・error（利用者へ示す理由）]
#   エラー: [未来の版: format_versionが現行より大きい; 旧の版: 現行より小さい（移行手段がまだ無い）; 不正な値: 型・範囲・キーの不一致]
# }
static func decode(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return _failure("JSONの一番外側がオブジェクトではありません")
	var data: Dictionary = payload as Dictionary
	# 整数の値が小数表記（1.0など）で来ても、整数として扱います。
	var version: Variant = _whole(data.get("format_version"))
	if version == null:
		return _failure("format_versionが不正です")
	if (version as int) > CURRENT_VERSION:
		return _failure("未対応の未来format_versionです: %d > %d" % [(version as int), CURRENT_VERSION])
	if (version as int) < CURRENT_VERSION:
		return _failure("未対応の旧format_versionです: %d < %d" % [(version as int), CURRENT_VERSION])
	for key: String in REQUIRED_KEYS:
		if not data.has(key):
			return _failure("必須キーがありません: " + key)
	for key: Variant in data.keys():
		if not REQUIRED_KEYS.has(str(key)) and not OPTIONAL_KEYS.has(str(key)):
			return _failure("未知のキーがあります: " + str(key))
	var state: CampaignState = CampaignState.new()
	state.format_version = CURRENT_VERSION
	if not data["campaign_id"] is String or not is_valid_campaign_id(data["campaign_id"] as String):
		return _failure("campaign_idが不正です")
	state.campaign_id = data["campaign_id"] as String
	var seed_value: Variant = _parse_seed(data["seed"])
	if seed_value == null:
		return _failure("seedが不正です")
	state.seed = (seed_value as int)
	var season_value: Variant = _whole(data["season"])
	if season_value == null or (season_value as int) < 1:
		return _failure("seasonが不正です")
	state.season = (season_value as int)
	var index_value: Variant = _whole(data["week_index"])
	if index_value == null or (index_value as int) < 0:
		return _failure("week_indexが不正です")
	state.week_index = (index_value as int)
	if not data["club_id"] is String or (data["club_id"] as String).is_empty():
		return _failure("club_idが不正です")
	state.club_id = data["club_id"] as String
	if not data["competition_state_id"] is String:
		return _failure("competition_state_idが不正です")
	state.competition_state_id = data["competition_state_id"] as String
	var week_result: Dictionary = _decode_week(data["week"])
	if not week_result["ok"]:
		return _failure(str(week_result["error"]))
	state.week = week_result["week"] as WeekState
	var inventory_result: Dictionary = _decode_inventory(data["training_inventory"])
	if not inventory_result["ok"]:
		return _failure(str(inventory_result["error"]))
	state.training_inventory = inventory_result["inventory"] as Dictionary[StringName, int]
	# 課題tokenは後から足した項目なので、欠けていれば空の一覧として読みます。
	var no_tokens: Array[TrainingTaskToken] = []
	var tokens_result: Dictionary = {"ok": true, "tokens": no_tokens, "error": ""}
	if data.has("training_tokens"):
		tokens_result = _decode_tokens(data["training_tokens"])
	if not tokens_result["ok"]:
		return _failure(str(tokens_result["error"]))
	state.training_tokens = tokens_result["tokens"] as Array[TrainingTaskToken]
	# 報酬を受け取った試合IDも後から足した項目なので、欠けていれば空として読みます（同じIDの重複は拒否します）。
	if data.has("rewarded_match_ids"):
		var ids_value: Variant = _string_list(data["rewarded_match_ids"])
		if ids_value == null:
			return _failure("rewarded_match_idsが文字列の一覧ではありません")
		var seen_ids: Dictionary = {}
		for match_id: String in (ids_value as Array[String]):
			if seen_ids.has(match_id):
				return _failure("rewarded_match_idsに同じ試合IDがあります: " + match_id)
			seen_ids[match_id] = true
		state.rewarded_match_ids = ids_value as Array[String]
	if not data["player_campaign_states"] is Dictionary:
		return _failure("player_campaign_statesがオブジェクトではありません")
	# 選手の状態の中身は後続Issueの型で検証するため、ここではキーの型だけ確かめます。
	for key: Variant in (data["player_campaign_states"] as Dictionary).keys():
		if not key is String:
			return _failure("player_campaign_statesのキーが文字列ではありません")
	# 型付きの辞書へは一件ずつ入れ、読み込んだ値と参照を共有しないようにします。
	var states_copy: Dictionary = (data["player_campaign_states"] as Dictionary).duplicate(true)
	for player_key: Variant in states_copy:
		state.player_campaign_states[player_key as String] = states_copy[player_key]
	# 読み込んだ辞書を参照したままにせず、深く複製して状態へ入れます。
	state.club_state = _copy_value(data["club_state"])
	# 移籍市場は古い保存には無いので、無い時と空の時は既定の市場（空の辞書）として読みます。
	if data.has("transfer_market") and not (data["transfer_market"] is Dictionary and (data["transfer_market"] as Dictionary).is_empty()):
		var market_result: Dictionary = TransferMarketState.from_section(data["transfer_market"])
		if not (market_result["ok"] as bool):
			return _failure("transfer_marketが不正です: " + str(market_result["error"]))
		# 読んだ値の型をそろえた保存の形を入れ、読み直しで結果が変わらないようにします。
		state.transfer_market = (market_result["market"] as TransferMarketState).to_section()
	# 長期の記録は後から足した項目なので、欠けていれば既定の空の記録として読みます。
	if data.has("campaign_progress"):
		var progress_result: Dictionary = CampaignProgress.from_dict(data["campaign_progress"])
		if not (progress_result["ok"] as bool):
			return _failure("campaign_progressが不正です: " + str(progress_result["error"]))
		state.progress = progress_result["progress"] as CampaignProgress
	if data.has("practice_history"):
		var history_result: Dictionary = PracticeMatchHistory.decode(data["practice_history"])
		if not (history_result["ok"] as bool):
			return _failure(str(history_result["error"]))
		state.practice_history = history_result["entries"] as Array[Dictionary]
	return {"ok": true, "state": state, "error": ""}


# {
#   責務: [unsafe_reason: 保存しようとする状態のうち、JSONへ書くと値が変わるものを探し、最初に見つけた理由を返します]
#   処理: [1: club_stateを値の型として調べる; 2: player_campaign_statesの各項目を、キーと値の順に調べる]
#   引数: [state: 保存しようとするキャンペーン状態]
#   戻り値: [String: 拒否する理由（問題が無ければ空文字）]
#   補足: [NaN・無限大・文字列以外の辞書キー・StringName・JSONにない型（Vector2など）を拒否します]
# }
static func unsafe_reason(state: CampaignState) -> String:
	var club_reason: String = _json_safe_reason(state.club_state, "club_state")
	if not club_reason.is_empty():
		return club_reason
	var market_reason: String = _json_safe_reason(state.transfer_market, "transfer_market")
	if not market_reason.is_empty():
		return market_reason
	for player_key: String in state.player_campaign_states.keys():
		var player_reason: String = _json_safe_reason(state.player_campaign_states[player_key], "player_campaign_states[" + player_key + "]")
		if not player_reason.is_empty():
			return player_reason
	return ""


# {
#   責務: [is_valid_campaign_id: キャンペーンIDがフォルダ名として安全かを判定します]
#   処理: [1: 空と長さを確かめる; 2: 英数字・_・-だけを許す（.や/は拒否）; 3: Windowsの予約名を拒否する]
#   引数: [campaign_id: 判定するID]
#   戻り値: [bool: 使えるならtrue]
# }
static func is_valid_campaign_id(campaign_id: String) -> bool:
	if campaign_id.is_empty() or campaign_id.length() > MAX_CAMPAIGN_ID_LENGTH:
		return false
	for index: int in campaign_id.length():
		var code: int = campaign_id.unicode_at(index)
		var allowed: bool = (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or code == 95 or code == 45
		if not allowed:
			return false
	# Windowsは予約名をフォルダ名に使えないため、大文字小文字を問わず拒否します。
	return not RESERVED_NAMES.has(campaign_id.to_lower())


# {
#   責務: [_json_safe_reason: 任意の値がJSONへ書いて読み直しても同じ値になるかを、再帰的に調べます]
#   処理: [1: null・真偽値・整数・文字列を通す; 2: 有限の実数を通し、NaNと無限大は拒否する; 3: StringNameとJSONにない型を拒否する; 4: 配列は要素ごと、辞書は文字列のキーと値ごとに調べる]
#   引数: [value: 調べる値; path: 理由に示す場所の名前]
#   戻り値: [String: 拒否する理由（問題が無ければ空文字）]
# }
static func _json_safe_reason(value: Variant, path: String) -> String:
	if value == null or value is bool or value is int or value is String:
		return ""
	if value is float:
		return "" if is_finite(value as float) else path + "がNaNまたは無限大のため保存できません"
	# StringNameはJSONでは文字列になり、読み直すと値の型が変わるため拒否します。
	if value is StringName:
		return path + "はStringNameのため保存できません（文字列へ変わります）"
	if value is Array:
		var items: Array = value as Array
		for index: int in items.size():
			var item_reason: String = _json_safe_reason(items[index], "%s[%d]" % [path, index])
			if not item_reason.is_empty():
				return item_reason
		return ""
	if value is Dictionary:
		var data: Dictionary = value as Dictionary
		for key: Variant in data.keys():
			if not key is String:
				return path + "の辞書キーが文字列ではないため保存できません"
			var entry_reason: String = _json_safe_reason(data[key], path + "." + (key as String))
			if not entry_reason.is_empty():
				return entry_reason
		return ""
	return path + "の型（" + type_string(typeof(value)) + "）はJSONに保存できません"


# {
#   責務: [_copy_value: 任意の値のうち辞書と配列を深く複製し、それ以外はそのまま返します]
#   処理: [1: 辞書なら深い複製; 2: 配列なら深い複製; 3: それ以外は値のまま返す]
#   引数: [value: 複製する値]
#   戻り値: [Variant: 複製した値（スカラーはそのまま）]
# }
static func _copy_value(value: Variant) -> Variant:
	if value is Dictionary:
		return (value as Dictionary).duplicate(true)
	if value is Array:
		return (value as Array).duplicate(true)
	return value


# {
#   責務: [_encode_week: 週の状態を保存用の辞書へ変えます]
#   処理: [1: 単純な値を写す; 2: 選手の一覧と通知を複製する]
#   引数: [week: 変換する週の状態]
#   戻り値: [Dictionary: 週の保存用辞書]
# }
static func _encode_week(week: WeekState) -> Dictionary:
	var trained: Array = []
	for player_id: String in week.trained_player_ids:
		trained.append(player_id)
	var rested: Array = []
	for player_id: String in week.rested_player_ids:
		rested.append(player_id)
	var played: Array = []
	for competition_id: String in week.played_competition_ids:
		played.append(competition_id)
	var encoded: Dictionary = {
		"official_fixture_id": week.official_fixture_id,
		"practice_fixture_id": week.practice_fixture_id,
		"match_completed": week.match_completed,
		"trained_player_ids": trained,
		"rested_player_ids": rested,
		"played_competition_ids": played,
		"pending_notifications": week.pending_notifications.duplicate(true),
	}
	# 選んだ練習試合の候補は空の時は項目を書かず、古い保存と同じ形のままにします。
	if not week.practice_offer.is_empty():
		encoded["practice_offer"] = week.practice_offer.duplicate(true)
	return encoded


# {
#   責務: [_decode_week: 週の辞書を検証して週の状態へ戻します]
#   処理: [1: 辞書と必須キーを確かめる; 2: 文字列・真偽値・文字列の一覧・辞書の一覧の型を確かめる; 3: 週の状態を作る]
#   引数: [value: 週の辞書]
#   戻り値: [Dictionary: ok・week（成功時）・error]
# }
static func _decode_week(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {"ok": false, "week": null, "error": "weekがオブジェクトではありません"}
	var data: Dictionary = value as Dictionary
	for key: String in WEEK_KEYS:
		if not data.has(key):
			return {"ok": false, "week": null, "error": "week の必須キーがありません: " + key}
	var week: WeekState = WeekState.new()
	if not data["official_fixture_id"] is String or not data["practice_fixture_id"] is String:
		return {"ok": false, "week": null, "error": "weekの試合IDが文字列ではありません"}
	if not data["match_completed"] is bool:
		return {"ok": false, "week": null, "error": "match_completedが真偽値ではありません"}
	week.official_fixture_id = data["official_fixture_id"] as String
	week.practice_fixture_id = data["practice_fixture_id"] as String
	week.match_completed = data["match_completed"] as bool
	# 練習試合の候補は項目が無い古い保存では空として扱います。あるなら練習試合のIDと一致することを確かめます。
	if data.has("practice_offer") and not (data["practice_offer"] is Dictionary and (data["practice_offer"] as Dictionary).is_empty()):
		var offer_result: Dictionary = PracticeMatchOffer.from_dictionary(data["practice_offer"])
		if not (offer_result["ok"] as bool):
			return {"ok": false, "week": null, "error": "practice_offerが不正です: " + str(offer_result["error"])}
		var offer: PracticeMatchOffer = offer_result["offer"] as PracticeMatchOffer
		if offer.offer_id != week.practice_fixture_id:
			return {"ok": false, "week": null, "error": "practice_offerと練習試合のIDが一致しません"}
		week.practice_offer = offer.to_dictionary()
	var trained: Variant = _string_list(data["trained_player_ids"])
	if trained == null:
		return {"ok": false, "week": null, "error": "trained_player_idsが文字列の配列ではありません"}
	var rested: Variant = _string_list(data["rested_player_ids"])
	if rested == null:
		return {"ok": false, "week": null, "error": "rested_player_idsが文字列の配列ではありません"}
	# 今週消化した大会は新しい項目です。無い古い保存は空の一覧として読みます。
	var played: Variant = _string_list(data.get("played_competition_ids", []))
	if played == null:
		return {"ok": false, "week": null, "error": "played_competition_idsが文字列の配列ではありません"}
	for competition_id: String in played as Array[String]:
		week.played_competition_ids.append(competition_id)
	# 検証済みの文字列の一覧を、週の型付き配列へ一件ずつ移します。
	var trained_ids: Array[String] = trained
	var rested_ids: Array[String] = rested
	for player_id: String in trained_ids:
		week.trained_player_ids.append(player_id)
	for player_id: String in rested_ids:
		week.rested_player_ids.append(player_id)
	if not data["pending_notifications"] is Array:
		return {"ok": false, "week": null, "error": "pending_notificationsが配列ではありません"}
	var notifications: Array = data["pending_notifications"] as Array
	for notification: Variant in notifications:
		if not notification is Dictionary:
			return {"ok": false, "week": null, "error": "pending_notificationsの要素がオブジェクトではありません"}
		week.pending_notifications.append((notification as Dictionary).duplicate(true))
	return {"ok": true, "week": week, "error": ""}


# {
#   責務: [_decode_inventory: 在庫の辞書を検証して、名前から個数の辞書へ戻します]
#   処理: [1: 辞書であることを確かめる; 2: 各個数を整数にし、負の値を拒否する; 3: 名前をStringNameにして詰める]
#   引数: [value: 在庫の辞書]
#   戻り値: [Dictionary: ok・inventory（成功時）・error]
# }
static func _decode_inventory(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {"ok": false, "inventory": null, "error": "training_inventoryがオブジェクトではありません"}
	var inventory: Dictionary[StringName, int] = {}
	for key: Variant in (value as Dictionary).keys():
		if not key is String:
			return {"ok": false, "inventory": null, "error": "training_inventoryのキーが文字列ではありません"}
		var count: Variant = _whole((value as Dictionary)[key])
		if count == null or (count as int) < 0:
			return {"ok": false, "inventory": null, "error": "training_inventoryの個数が不正です: " + str(key)}
		inventory[StringName(key as String)] = (count as int)
	return {"ok": true, "inventory": inventory, "error": ""}


# {
#   責務: [_string_list: 文字列だけの配列を、型を確かめて新しい配列として返します]
#   処理: [1: 配列であることを確かめる; 2: 各要素が文字列か確かめる]
#   引数: [value: 読み込んだ値]
#   戻り値: [Variant: 文字列の配列（Array[String]）。不正ならnull]
# }
static func _string_list(value: Variant) -> Variant:
	if not value is Array:
		return null
	var result: Array[String] = []
	for item: Variant in value as Array:
		if not item is String:
			return null
		result.append(item as String)
	return result


# {
#   責務: [_parse_seed: 文字列のseedを64ビット整数へ戻します。書式と範囲を厳しく確かめます]
#   処理: [1: 文字列であることを確かめる; 2: 整数へ変換し、再び文字列にした時に元と同じか確かめる（範囲外と余分な0を拒否）]
#   引数: [value: 読み込んだseedの値]
#   戻り値: [Variant: 整数。不正ならnull]
# }
static func _parse_seed(value: Variant) -> Variant:
	if not value is String:
		return null
	var text: String = value as String
	var number: int = text.to_int()
	# 変換後に書き直して元と一致しなければ、範囲外や書式の誤りなので拒否します。
	if str(number) != text:
		return null
	return number


# {
#   責務: [_whole: JSONの数値を整数へ戻します。小数部のある値と範囲外は拒否します]
#   処理: [1: 整数ならそのまま返す; 2: 有限で範囲内の実数のうち整数値のものだけ整数にする; 3: それ以外はnullを返す]
#   引数: [value: 読み込んだ値]
#   戻り値: [Variant: 整数。整数でなければnull]
# }
static func _whole(value: Variant) -> Variant:
	if value is int:
		return value
	if value is float:
		var number: float = value as float
		if is_finite(number) and absf(number) < 9.0e18 and number == floorf(number):
			return int(number)
	return null


# {
#   責務: [_encode_tokens: 課題tokenの一覧を、由来を含む保存用の辞書の配列にします]
#   処理: [1: tokenごとに課題・カテゴリ・由来・レア度・取得した週を辞書へ写す; 2: 整数は整数のまま入れる]
#   引数: [tokens: 課題tokenの一覧]
#   戻り値: [Array: 保存用の辞書の配列（順序はtokenの一覧と同じ）]
# }
static func _encode_tokens(tokens: Array[TrainingTaskToken]) -> Array:
	var result: Array = []
	for token: TrainingTaskToken in tokens:
		result.append({
			"task_id": String(token.task_id),
			"category": String(token.category),
			"source_player_id": token.source_player_id,
			"source_event_type": String(token.source_event_type),
			"source_match_id": token.source_match_id,
			"rarity": token.rarity,
			"earned_week": token.earned_week,
		})
	return result
# {
#   責務: [_encode_match_ids: 報酬を受け取った試合IDの一覧をJSONへ書ける配列にします]
#   処理: [1: 順番どおりに一件ずつ配列へ写す]
#   引数: [ids: 試合IDの一覧]
#   戻り値: [Array: 文字列の配列（元と共有しない）]
# }
static func _encode_match_ids(ids: Array[String]) -> Array:
	var result: Array = []
	for match_id: String in ids:
		result.append(match_id)
	return result


# {
#   責務: [_decode_tokens: 保存用の辞書の配列を検証して、課題tokenの一覧へ戻します]
#   処理: [1: 配列であることを確かめる; 2: 各要素の文字列・整数の型と範囲を確かめる（レア度は1〜3、取得した週は0以上）; 3: tokenを作って一覧へ入れる]
#   引数: [value: 読み込んだ値]
#   戻り値: [Dictionary: ok・tokens（成功時の課題tokenの一覧）・error（失敗時の理由）]
# }
static func _decode_tokens(value: Variant) -> Dictionary:
	if not value is Array:
		return {"ok": false, "tokens": null, "error": "training_tokensが配列ではありません"}
	var tokens: Array[TrainingTaskToken] = []
	for item: Variant in value as Array:
		if not item is Dictionary:
			return {"ok": false, "tokens": null, "error": "training_tokensの要素がオブジェクトではありません"}
		var data: Dictionary = item as Dictionary
		for key: String in ["task_id", "category", "source_player_id", "source_event_type", "source_match_id"]:
			if not data.get(key) is String:
				return {"ok": false, "tokens": null, "error": "training_tokensの文字列が不正です: " + key}
		if (data["task_id"] as String).is_empty() or (data["category"] as String).is_empty():
			return {"ok": false, "tokens": null, "error": "training_tokensの課題かカテゴリが空です"}
		var rarity: Variant = _whole(data.get("rarity"))
		if rarity == null or (rarity as int) < 1 or (rarity as int) > 3:
			return {"ok": false, "tokens": null, "error": "training_tokensのレア度が不正です"}
		var week: Variant = _whole(data.get("earned_week"))
		if week == null or (week as int) < 0:
			return {"ok": false, "tokens": null, "error": "training_tokensの取得した週が不正です"}
		var token: TrainingTaskToken = TrainingTaskToken.new()
		token.task_id = StringName(data["task_id"] as String)
		token.category = StringName(data["category"] as String)
		token.source_player_id = data["source_player_id"] as String
		token.source_event_type = StringName(data["source_event_type"] as String)
		token.source_match_id = data["source_match_id"] as String
		token.rarity = rarity as int
		token.earned_week = week as int
		tokens.append(token)
	return {"ok": true, "tokens": tokens, "error": ""}
# {
#   責務: [_failure: 検証の失敗結果を作ります]
#   処理: [1: 状態なしの失敗を返す]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [Dictionary: ok=false・state=null・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "state": null, "error": message}
