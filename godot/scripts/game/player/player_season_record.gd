# {
#   責務: [PlayerSeasonRecord: キャンペーンの選手の季の集計（出場した試合数と得点）を選手の状態へ積みます（#166の年俸の実績に使う）]
#   フィールド: [KEY: 選手の状態の中で季の集計を置く項目名]
#   補足: [記録は選手の状態の中の {season, appearances, goals} として保存します。季が変わった時は0から数え直します。同じ試合は一度だけ数えます]
# }
class_name PlayerSeasonRecord
extends RefCounted

const KEY: String = "season_record"
const STAMINA_EVENT: String = "stamina"
const GOAL_EVENT: String = "goal"


# {
#   責務: [apply_match: 消化した公式戦の出来事から、キャンペーンの選手の今季の出場数と得点を1試合分だけ増やします]
#   処理: [1: 出来事を選手IDごとに集め、同じ試合の出場（体力の記録）は1回と数える; 2: 得点の出来事を数える; 3: 状態の中の選手だけ、季が違う記録は0から作り直して加える]
#   引数: [work: 作業用のキャンペーンの状態（成功した時だけ選手の状態を書き換える）; events: 試合の出来事の辞書の一覧（発生順）]
#   戻り値: [Error: 成功はOK。状態の形が不正な選手の記録がある時は ERR_INVALID_DATA]
#   副作用: [選手の状態の KEY の項目を書き換えます]
# }
static func apply_match(work: CampaignState, events: Array[Dictionary]) -> Error:
	var appeared: Dictionary = {}
	var goals: Dictionary = {}
	for event: Dictionary in events:
		var player_id: String = str(event.get("player_id", ""))
		if player_id.is_empty() or not work.player_campaign_states.has(player_id):
			continue
		var kind: String = str(event.get("event_type", ""))
		if kind == STAMINA_EVENT:
			appeared[player_id] = true
		elif kind == GOAL_EVENT:
			goals[player_id] = count_of(goals.get(player_id, 0)) + 1
	var ids: Array[String] = []
	for key: Variant in appeared:
		ids.append(str(key))
	for key: Variant in goals:
		if not ids.has(str(key)):
			ids.append(str(key))
	ids.sort()
	for player_id: String in ids:
		var entry: Variant = work.player_campaign_states[player_id]
		if not entry is Dictionary:
			return ERR_INVALID_DATA
		var record: Dictionary = _current(entry as Dictionary, work.season)
		if appeared.has(player_id):
			record["appearances"] = count_of(record["appearances"]) + 1
		record["goals"] = count_of(record["goals"]) + count_of(goals.get(player_id, 0))
		(entry as Dictionary)[KEY] = record
	return OK


# {
#   責務: [of: 選手の状態から指定の季の集計を読みます（無ければ空を返します）]
#   処理: [1: 項目が無ければ空を返す; 2: 季が一致しなければ空を返す; 3: 出場数と得点だけを写して返す]
#   引数: [entry: 選手の状態の辞書; season: 読む季]
#   戻り値: [Dictionary: {appearances: int, goals: int}。記録が無い時は空の辞書]
# }
static func of(entry: Dictionary, season: int) -> Dictionary:
	var value: Variant = entry.get(KEY)
	if not value is Dictionary:
		return {}
	var record: Dictionary = value as Dictionary
	if count_of(record.get("season", -1)) != season:
		return {}
	return {"appearances": count_of(record.get("appearances", 0)), "goals": count_of(record.get("goals", 0))}


# {
#   責務: [_current: 今季の集計を、無い時や季が違う時は0から作って返します]
#   処理: [1: 項目の季が今季と同じならその値を複製する; 2: 違えば季だけ今季で0の集計を作る]
#   引数: [entry: 選手の状態の辞書; season: 今季]
#   戻り値: [Dictionary: {season: int, appearances: int, goals: int}]
# }
static func _current(entry: Dictionary, season: int) -> Dictionary:
	var value: Variant = entry.get(KEY)
	if value is Dictionary and count_of((value as Dictionary).get("season", -1)) == season:
		return (value as Dictionary).duplicate(true)
	return {"season": season, "appearances": 0, "goals": 0}


# {
#   責務: [count_of: 数の値（整数・実数・それ以外）を整数にします（JSONの読込で実数になる数を扱うため）]
#   処理: [1: 実数なら四捨五入して整数にする; 2: 整数ならそのまま返す; 3: それ以外は0]
#   引数: [value: 数の値]
#   戻り値: [int: 整数の値（数でなければ0）]
# }
static func count_of(value: Variant) -> int:
	if value is float:
		return roundi(value as float)
	if value is int:
		return value as int
	return 0
