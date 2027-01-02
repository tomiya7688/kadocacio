# {
#   責務: [PlayerAvailabilityState: 選手の稼働の状態（疲労・怪我・カードと出場停止・直近の出場）を保持し、キャンペーンの選手の辞書（availability の項目）と相互に変換します]
#   フィールド: [fatigue: 疲労（0〜100、小数第3位まで）; injury_id: 怪我の種類（無しは空）; injury_weeks_remaining: 怪我の残り週; injury_week: 怪我が起きた週（その週の終わりには減らさない）; yellow_cards_by_competition: 大会IDから黄色カードの数; suspended_matches_by_competition: 大会IDから出場停止の残り試合数; suspension_weeks_by_competition: 大会IDから出場停止が付いた週（その週の終わりには減らさない）; last_match_week: 直近に出場した週（無しは-1）; last_match_distance: 直近の出場の走行距離（出場量の代用）]
#   補足: [疲労の正本はこの状態です。#160 の互換のため、選手の辞書の fatigue にも同じ値を写します。項目の無い古い保存は既定値で読みます。読み直しで整数が実数になっても同じ値として扱います]
# }
class_name PlayerAvailabilityState
extends RefCounted

const DICTIONARY_KEY: String = "availability"
const MIRROR_KEY: String = "fatigue"
const FATIGUE_MAX: float = 100.0
const QUANTUM: float = 1000.0
const NO_WEEK: int = -1
# 季の締めで戻した記録週の下限（読み直しで受け付ける最小の値）。
const MIN_RECORDED_WEEK: int = -1000000
const KEYS: Array[String] = ["fatigue", "injury_id", "injury_weeks_remaining", "injury_week", "yellow_cards_by_competition", "suspended_matches_by_competition", "suspension_weeks_by_competition", "last_match_week", "last_match_distance", "last_match_minutes"]

var fatigue: float = 0.0
var injury_id: String = ""
var injury_weeks_remaining: int = 0
var injury_week: int = NO_WEEK
var yellow_cards_by_competition: Dictionary = {}
var suspended_matches_by_competition: Dictionary = {}
var suspension_weeks_by_competition: Dictionary = {}
var last_match_week: int = NO_WEEK
var last_match_distance: float = 0.0
# 直近の出場の分数（試合の記録の出場の区間から。分数が無い古い保存は0）。
var last_match_minutes: float = 0.0


# {
#   責務: [read: 選手の辞書（キャンペーンの選手の状態の全体）から稼働の状態を読みます。availability が無い古い保存は既定値で読みます]
#   処理: [1: 選手の辞書であることを確かめる; 2: availability があれば中身を検証して読む、無ければ空の辞書として扱う; 3: 疲労が無ければ選手の辞書の fatigue（#160の値）を使う]
#   引数: [player: キャンペーンの選手の状態の辞書]
#   戻り値: [Dictionary: ok（成功の真偽）・state（成功時の状態、失敗時はnull）・error（失敗の理由。成功時は空文字）]
#   補足: [読むだけで、辞書は書き換えません]
# }
static func read(player: Variant) -> Dictionary:
	if not player is Dictionary:
		return _failure("選手の状態がオブジェクトではありません")
	var data: Dictionary = player as Dictionary
	var fallback: float = 0.0
	var mirror: Variant = data.get(MIRROR_KEY)
	if mirror is int or mirror is float:
		fallback = clamp_fatigue(JsonValue.number(mirror, 0.0))
	var value: Variant = data.get(DICTIONARY_KEY, {})
	if not value is Dictionary:
		return _failure("availabilityがオブジェクトではありません")
	return from_dictionary(value as Dictionary, fallback)


# {
#   責務: [from_dictionary: availability の辞書を検証して稼働の状態を作ります（項目が無ければ既定値）]
#   処理: [1: 未知の項目が無いか確かめる; 2: 各項目を型と範囲で検証して読む（整数値の実数も整数として読む）; 3: 疲労が無ければ fallback を使う; 4: 状態を作って返す]
#   引数: [data: availability の辞書; fallback: 疲労が無い時の値]
#   戻り値: [Dictionary: ok・state・error]
#   エラー: [未知の項目・型が違う・範囲外は理由つきで失敗]
# }
static func from_dictionary(data: Dictionary, fallback: float) -> Dictionary:
	for key: Variant in data.keys():
		if not KEYS.has(str(key)):
			return _failure("availabilityに未知の項目があります: " + str(key))
	var state: PlayerAvailabilityState = PlayerAvailabilityState.new()
	state.fatigue = clamp_fatigue(fallback)
	if data.has("fatigue"):
		var fatigue_value: Variant = _finite_or_null(data["fatigue"])
		if fatigue_value == null or (fatigue_value as float) < 0.0 or (fatigue_value as float) > FATIGUE_MAX:
			return _failure("availability.fatigueが範囲外または不正です")
		state.fatigue = clamp_fatigue(fatigue_value as float)
	if data.has("injury_id"):
		if not data["injury_id"] is String:
			return _failure("availability.injury_idが文字列ではありません")
		state.injury_id = data["injury_id"] as String
	var weeks: Variant = _whole_or_null(data.get("injury_weeks_remaining", 0))
	if weeks == null or (weeks as int) < 0:
		return _failure("availability.injury_weeks_remainingが不正です")
	state.injury_weeks_remaining = weeks as int
	var injured: Variant = _whole_or_null(data.get("injury_week", NO_WEEK))
	if injured == null or (injured as int) < MIN_RECORDED_WEEK:
		return _failure("availability.injury_weekが不正です")
	state.injury_week = injured as int
	var yellow: Variant = _count_map(data.get("yellow_cards_by_competition", {}))
	if yellow == null:
		return _failure("availability.yellow_cards_by_competitionが不正です")
	state.yellow_cards_by_competition = yellow as Dictionary
	var suspended: Variant = _count_map(data.get("suspended_matches_by_competition", {}))
	if suspended == null:
		return _failure("availability.suspended_matches_by_competitionが不正です")
	state.suspended_matches_by_competition = suspended as Dictionary
	var suspension_weeks: Variant = _week_map(data.get("suspension_weeks_by_competition", {}))
	if suspension_weeks == null:
		return _failure("availability.suspension_weeks_by_competitionが不正です")
	state.suspension_weeks_by_competition = suspension_weeks as Dictionary
	var last_week: Variant = _whole_or_null(data.get("last_match_week", NO_WEEK))
	if last_week == null or (last_week as int) < MIN_RECORDED_WEEK:
		return _failure("availability.last_match_weekが不正です")
	state.last_match_week = last_week as int
	var distance: Variant = _finite_or_null(data.get("last_match_distance", 0.0))
	if distance == null or (distance as float) < 0.0:
		return _failure("availability.last_match_distanceが不正です")
	state.last_match_distance = distance as float
	# 分数は後から足した項目なので、欠けていれば0として読みます（古い保存）。
	var minutes: Variant = _finite_or_null(data.get("last_match_minutes", 0.0))
	if minutes == null or (minutes as float) < 0.0:
		return _failure("availability.last_match_minutesが不正です")
	state.last_match_minutes = minutes as float
	return {"ok": true, "state": state, "error": ""}


# {
#   責務: [write: 稼働の状態を選手の辞書へ書き込みます（availability と、#160 互換の fatigue の両方）]
#   処理: [1: to_dictionary の値を availability へ入れる; 2: 疲労を fatigue へ写す]
#   引数: [player: 書き込む選手の辞書（作業用の複製を渡すこと）]
#   戻り値: [void: 選手の辞書を書き換えます]
#   副作用: [player の availability と fatigue を置き換えます]
# }
func write(player: Dictionary) -> void:
	player[DICTIONARY_KEY] = to_dictionary()
	player[MIRROR_KEY] = fatigue


# {
#   責務: [to_dictionary: 稼働の状態を保存用の辞書にします]
#   処理: [1: 各項目を保存の形で詰める; 2: 大会ごとの辞書は複製して入れる]
#   引数: []
#   戻り値: [Dictionary: KEYS の全項目を持つ辞書]
# }
func to_dictionary() -> Dictionary:
	return {
		"fatigue": quantize(fatigue),
		"injury_id": injury_id,
		"injury_weeks_remaining": injury_weeks_remaining,
		"injury_week": injury_week,
		"yellow_cards_by_competition": yellow_cards_by_competition.duplicate(true),
		"suspended_matches_by_competition": suspended_matches_by_competition.duplicate(true),
		"suspension_weeks_by_competition": suspension_weeks_by_competition.duplicate(true),
		"last_match_week": last_match_week,
		"last_match_distance": last_match_distance,
		"last_match_minutes": last_match_minutes,
	}


# {
#   責務: [copy: 元と共有しない同じ内容の稼働の状態を作ります]
#   処理: [1: 保存の辞書へ変換してから読み直す]
#   引数: []
#   戻り値: [PlayerAvailabilityState: 複製]
# }
func copy() -> PlayerAvailabilityState:
	return from_dictionary(to_dictionary(), 0.0)["state"] as PlayerAvailabilityState


# {
#   責務: [is_injured: 怪我で出場も特訓もできない状態かを返します]
#   処理: [1: 怪我の種類があり、残り週が1以上か調べる]
#   引数: []
#   戻り値: [bool: 怪我中なら真]
# }
func is_injured() -> bool:
	return not injury_id.is_empty() and injury_weeks_remaining > 0


# {
#   責務: [suspended_in: 大会の出場停止の残り試合数を返します]
#   処理: [1: 大会の鍵が無ければ0を返す; 2: あれば値を返す]
#   引数: [competition_id: 大会ID]
#   戻り値: [int: 残り試合数]
# }
func suspended_in(competition_id: String) -> int:
	return suspended_matches_by_competition.get(competition_id, 0) as int


# {
#   責務: [yellow_in: 大会の黄色カードの数を返します]
#   処理: [1: 大会の鍵が無ければ0を返す; 2: あれば値を返す]
#   引数: [competition_id: 大会ID]
#   戻り値: [int: 黄色カードの数]
# }
# {
#   責務: [shift_weeks: 記録した週（怪我の週・直近の出場・出場停止の週）を、季の締めに合わせて一律に戻します]
#   処理: [1: 怪我の週が無し（NO_WEEK）でなければ戻す; 2: 直近の出場の週が無しでなければ戻す; 3: 出場停止の週を全て戻す]
#   引数: [delta: 戻す週数（正の値で過去へ戻す）]
#   戻り値: [void: 稼働の状態の記録週を書き換えます]
#   補足: [無しの印 NO_WEEK（-1）と値が重ならないよう、呼び出し側は季の週数より大きい値（53）を渡します]
# }
func shift_weeks(delta: int) -> void:
	if injury_week != NO_WEEK:
		injury_week -= delta
	if last_match_week != NO_WEEK:
		last_match_week -= delta
	for key: Variant in suspension_weeks_by_competition.keys():
		suspension_weeks_by_competition[key] = (suspension_weeks_by_competition[key] as int) - delta


# {
#   責務: [suspension_week_in: 大会の出場停止が付いた週を返します（付いていなければ NO_WEEK）]
#   処理: [1: 大会IDの週を辞書から読む; 2: 無ければ NO_WEEK を返す]
#   引数: [competition_id: 大会ID]
#   戻り値: [int: 出場停止が付いた週（無しは -1）]
# }
func suspension_week_in(competition_id: String) -> int:
	return suspension_weeks_by_competition.get(competition_id, NO_WEEK) as int


func yellow_in(competition_id: String) -> int:
	return yellow_cards_by_competition.get(competition_id, 0) as int


# {
#   責務: [played_this_week: 選手の辞書から、指定の週に出場したかを返します]
#   処理: [1: 稼働の状態を読む（失敗なら偽）; 2: 直近の出場の週が指定の週と同じか調べる]
#   引数: [player: キャンペーンの選手の状態の辞書; week_index: 調べる週]
#   戻り値: [bool: 出場した週なら真]
# }
static func played_this_week(player: Variant, week_index: int) -> bool:
	var parsed: Dictionary = read(player)
	if not (parsed["ok"] as bool):
		return false
	return (parsed["state"] as PlayerAvailabilityState).last_match_week == week_index


# {
#   責務: [clamp_fatigue: 疲労を0〜100に収め、保存の刻みに揃えます]
#   処理: [1: 0〜100に収める; 2: 小数第3位へ丸める]
#   引数: [value: 疲労の値]
#   戻り値: [float: 収めた後の値]
# }
static func clamp_fatigue(value: float) -> float:
	return quantize(clampf(value, 0.0, FATIGUE_MAX))


# {
#   責務: [quantize: 実数を保存の刻み（0.001）に丸めます（保存して読み直しても同じ値になるようにするため）]
#   処理: [1: 1000倍して四捨五入し、1000で割る]
#   引数: [value: 丸める実数]
#   戻り値: [float: 丸めた実数]
# }
static func quantize(value: float) -> float:
	return roundf(value * QUANTUM) / QUANTUM


# {
#   責務: [_count_map: 大会IDから0以上の整数への辞書を検証して複製します]
#   処理: [1: 辞書であることを確かめる; 2: 鍵が文字列、値が0以上の整数（整数値の実数も可）か調べて写す; 3: 値が0の項目は外す]
#   引数: [value: 読む値]
#   戻り値: [Variant: 検証済みの辞書、または null（不正）]
# }
static func _count_map(value: Variant) -> Variant:
	if not value is Dictionary:
		return null
	var result: Dictionary = {}
	for key: Variant in value as Dictionary:
		if not key is String:
			return null
		var count: Variant = _whole_or_null((value as Dictionary)[key])
		if count == null or (count as int) < 0:
			return null
		if (count as int) > 0:
			result[key as String] = count as int
	return result


# {
#   責務: [_failure: 読込の失敗を統一の形で返します]
#   処理: [1: ok を偽にして理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: ok（偽）・state（null）・error（理由）]
# }
# {
#   責務: [_week_map: 大会IDから週の番号の辞書を検証して複製します（番号は -1 以上の整数）]
#   処理: [1: 辞書であることを確かめる; 2: 鍵が文字列で、値が -1 以上の整数か確かめる; 3: 検証した辞書を返す]
#   引数: [value: 保存の値]
#   戻り値: [Variant: 検証した辞書（不正なら null）]
# }
static func _week_map(value: Variant) -> Variant:
	if not value is Dictionary:
		return null
	var result: Dictionary = {}
	for key: Variant in value as Dictionary:
		if not key is String:
			return null
		var week: Variant = _whole_or_null((value as Dictionary)[key])
		if week == null or (week as int) < MIN_RECORDED_WEEK:
			return null
		result[key as String] = week as int
	return result


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "state": null, "error": message}


# {
#   責務: [_finite_or_null: 有限の数なら実数を返し、それ以外は null を返します]
#   処理: [1: 真偽・文字列・欠落を除く; 2: 有限の数ならその実数を返す]
#   引数: [value: 読む値]
#   戻り値: [Variant: 有限の実数、または null]
# }
static func _finite_or_null(value: Variant) -> Variant:
	if not (value is int or value is float):
		return null
	var number: float = JsonValue.number(value, NAN)
	return number if is_finite(number) else null


# {
#   責務: [_whole_or_null: 整数値（小数表記の整数値も含む）なら int を返し、それ以外は null を返します]
#   処理: [1: 有限の数か確かめる; 2: 整数値ならintにして返す]
#   引数: [value: 読む値]
#   戻り値: [Variant: int、または null]
# }
static func _whole_or_null(value: Variant) -> Variant:
	var number: Variant = _finite_or_null(value)
	if number == null or floorf(number as float) != (number as float):
		return null
	return int(number as float)
