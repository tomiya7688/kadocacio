# {
#   責務: [PlayerSeasonRecord: キャンペーンの選手の季の集計（出場時間の分数・出場した試合数・得点）を選手の状態へ積みます（#166の年俸の実績に使う）]
#   フィールド: [KEY: 選手の状態の中で季の集計を置く項目名; MINUTES_KEY: 分数の項目名（古い記録には無い）]
#   補足: [記録は選手の状態の中の {season, appearances, goals, minutes} として保存します。minutes は体力の出来事に分数があった時だけ作り、実数で積みます（丸めません）。分数が0の体力の出来事は出場に数えません。分数の無い古い記録は出場数で代用します。自クラブの出来事だけを数えます。季が変わった時は0から数え直します。同じ試合は一度だけ数えます]
# }
class_name PlayerSeasonRecord
extends RefCounted

const KEY: String = "season_record"
const MINUTES_KEY: String = "minutes"
const STAMINA_EVENT: String = "stamina"
const GOAL_EVENT: String = "goal"


# {
#   責務: [apply_match: 消化した公式戦の出来事から、キャンペーンの選手の今季の出場時間・出場数・得点を1試合分だけ増やします]
#   処理: [1: 出来事を選手IDごとに集め、同じ試合の出場（体力の記録）は1回と数える。分数は体力の出来事の分数を足す; 2: 得点の出来事を数える; 3: 状態の中の選手だけ、季が違う記録は0から作り直して加える]
#   引数: [work: 作業用のキャンペーンの状態（成功した時だけ選手の状態を書き換える）; events: 試合の出来事の辞書の一覧（発生順）]
#   戻り値: [Error: 成功はOK。状態の形が不正な選手の記録がある時は ERR_INVALID_DATA]
#   副作用: [選手の状態の KEY の項目を書き換えます]
# }
static func apply_match(work: CampaignState, events: Array[Dictionary]) -> Error:
	var appeared: Dictionary = {}
	var goals: Dictionary = {}
	var minutes: Dictionary = {}
	for event: Dictionary in events:
		var player_id: String = str(event.get("player_id", ""))
		if player_id.is_empty() or not work.player_campaign_states.has(player_id):
			continue
		# 自クラブの出来事だけを数えます（相手チームが同じ選手IDを持っていても数えない）。
		if str(event.get("team_id", "")) != work.club_id:
			continue
		var kind: String = str(event.get("event_type", ""))
		if kind == STAMINA_EVENT:
			var metadata: Variant = event.get("metadata", {})
			var number: Variant = (metadata as Dictionary).get("minutes") if metadata is Dictionary else null
			if number is float or number is int:
				# 分数がある記録は、0分なら出場に数えず、分数は丸めずに実数で足します。
				var amount: float = real_of(number)
				if amount <= 0.0:
					continue
				minutes[player_id] = (minutes.get(player_id, 0.0) as float) + amount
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
		if minutes.has(player_id):
			record[MINUTES_KEY] = real_of(record.get(MINUTES_KEY, 0.0)) + (minutes[player_id] as float)
		record["goals"] = count_of(record["goals"]) + count_of(goals.get(player_id, 0))
		(entry as Dictionary)[KEY] = record
	return OK


# {
#   責務: [of: 選手の状態から指定の季の集計を読みます（無ければ空を返します）]
#   処理: [1: 項目が無ければ空を返す; 2: 季が一致しなければ空を返す; 3: 出場時間・出場数・得点を写し、分数の有無の印を付けて返す]
#   引数: [entry: 選手の状態の辞書; season: 読む季]
#   戻り値: [Dictionary: {appearances: int, goals: int, minutes: float, has_minutes: bool}。記録が無い時は空の辞書]
# }
static func of(entry: Dictionary, season: int) -> Dictionary:
	var value: Variant = entry.get(KEY)
	if not value is Dictionary:
		return {}
	var record: Dictionary = value as Dictionary
	if count_of(record.get("season", -1)) != season:
		return {}
	return {
		"appearances": count_of(record.get("appearances", 0)),
		"goals": count_of(record.get("goals", 0)),
		"minutes": real_of(record.get(MINUTES_KEY, 0.0)),
		"has_minutes": record.has(MINUTES_KEY),
	}


# {
#   責務: [_current: 今季の集計を、無い時や季が違う時は0から作って返します]
#   処理: [1: 項目の季が今季と同じならその値を複製する; 2: 違えば季だけ今季で0の集計を作る]
#   引数: [entry: 選手の状態の辞書; season: 今季]
#   戻り値: [Dictionary: {season: int, appearances: int, goals: int} と分数が既にあれば minutes]
# }
static func _current(entry: Dictionary, season: int) -> Dictionary:
	var value: Variant = entry.get(KEY)
	if value is Dictionary and count_of((value as Dictionary).get("season", -1)) == season:
		return (value as Dictionary).duplicate(true)
	return {"season": season, "appearances": 0, "goals": 0}


# {
#   責務: [real_of: 数の値（整数・実数）を実数にします（分数は丸めずに積むため。数でなければ0.0）]
#   処理: [1: 実数ならそのまま返す; 2: 整数なら実数にして返す; 3: それ以外は0.0]
#   引数: [value: 数の値]
#   戻り値: [float: 実数の値（数でなければ0.0）]
# }
static func real_of(value: Variant) -> float:
	if value is float:
		return value as float
	if value is int:
		return float(value as int)
	return 0.0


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
