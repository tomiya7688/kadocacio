# {
#   責務: [FatigueRules: 疲労・怪我・カードの係数を godot/data/game/fatigue_rules.json から読んで検証し、読み取り口を一か所に置きます]
#   フィールド: [FORMAT_VERSION: 対応する版; DEFAULT_PATH: 配布版の係数の場所; _values: 検証済みの実数の係数（キーは JSON の項目名）; _durations: 怪我の種類の一覧; _card_default: カードの既定の規則; _card_by_competition: 大会ごとの規則の差分]
#   補足: [係数は全てデータに置きます。値が不正な時は読込を失敗にし、試合や特訓を始めません]
# }
class_name FatigueRules
extends RefCounted

const FORMAT_VERSION: int = 1
const DEFAULT_PATH: String = "res://data/game/fatigue_rules.json"
const CARD_KEYS: Array[String] = ["yellow_threshold", "yellow_threshold_suspension_matches", "red_suspension_matches", "reset_yellow_at_season_end"]

var _values: Dictionary = {}
var _durations: Array[Dictionary] = []
var _card_default: Dictionary = {}
var _card_by_competition: Dictionary = {}


# {
#   責務: [load_from_path: 指定の場所のJSONを読み、検証して係数を作ります]
#   処理: [1: ファイルの存在を確かめる; 2: 文字列として読み、JSONとして解析する; 3: from_payload で検証して作る]
#   引数: [path: 係数の場所（通常は DEFAULT_PATH）]
#   戻り値: [Dictionary: ok（成功の真偽）・rules（成功時の係数、失敗時はnull）・error（失敗の理由。成功時は空文字）]
#   副作用: [ファイルを読むだけで、書き込みません]
# }
static func load_from_path(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("係数のデータが見つかりません: " + path)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed == null:
		return _failure("係数のJSONが解析できません: " + path)
	return from_payload(parsed)


# {
#   責務: [from_payload: 解析済みの係数のデータを検証し、係数を作ります]
#   処理: [1: 版を確かめる; 2: 疲労・怪我の実数を範囲つきで読む; 3: 怪我の種類を確かめる（週は1以上、重みは正、合計は正）; 4: カードの既定の規則と大会ごとの差分を確かめる]
#   引数: [payload: JSONを解析した値（辞書であること）]
#   戻り値: [Dictionary: ok・rules・error（失敗の理由）]
#   エラー: [版が違う・項目が無い・範囲外・怪我の種類が空・カードの閾値が0以下の時は理由つきで失敗を返す]
# }
static func from_payload(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return _failure("係数の一番外側がオブジェクトではありません")
	var data: Dictionary = payload as Dictionary
	if _whole(data.get("format_version")) != FORMAT_VERSION:
		return _failure("係数の版が対応していません")
	var fatigue_value: Variant = data.get("fatigue")
	var injury_value: Variant = data.get("injury")
	var cards_value: Variant = data.get("cards")
	if not (fatigue_value is Dictionary) or not (injury_value is Dictionary) or not (cards_value is Dictionary):
		return _failure("fatigue・injury・cardsのいずれかがオブジェクトではありません")
	var fatigue: Dictionary = fatigue_value as Dictionary
	var injury: Dictionary = injury_value as Dictionary
	var cards: Dictionary = cards_value as Dictionary
	var penalty_value: Variant = fatigue.get("match_penalty")
	if not (penalty_value is Dictionary):
		return _failure("fatigue.match_penaltyがオブジェクトではありません")
	var penalty: Dictionary = penalty_value as Dictionary
	var rules: FatigueRules = FatigueRules.new()
	var reads: Array = [
		[fatigue, "match_base_gain", 0.0, 100.0],
		[fatigue, "full_match_distance", 1.0, 1.0e9],
		[fatigue, "full_match_minutes", 1.0, 1000.0],
		[fatigue, "max_distance_ratio", 0.0, 10.0],
		[fatigue, "intensity_weight", 0.0, 10.0],
		[fatigue, "weekly_recovery", 0.0, 100.0],
		[fatigue, "rest_bonus", 0.0, 100.0],
		[penalty, "start_fatigue", 0.0, 100.0],
		[penalty, "max_penalty", 0.0, 1.0],
		[injury, "match_base_probability", 0.0, 1.0],
		[injury, "training_base_probability", 0.0, 1.0],
		[injury, "fatigue_weight", 0.0, 10.0],
		[injury, "load_weight", 0.0, 10.0],
		[injury, "resistance_weight", 0.0, 1.0],
		[injury, "max_probability", 0.0, 1.0],
	]
	for item: Array in reads:
		var value: Variant = _number_in(item[0] as Dictionary, item[1] as String, item[2] as float, item[3] as float)
		if value == null:
			return _failure("係数が不正です: " + (item[1] as String))
		rules._values[item[1] as String] = value as float
	# 比例の回復は任意の項目です。無い古い係数は 0（一定の回復だけ）として読みます。
	var ratio_value: Variant = 0.0
	if fatigue.has("weekly_recovery_ratio"):
		ratio_value = _number_in(fatigue, "weekly_recovery_ratio", 0.0, 1.0)
		if ratio_value == null:
			return _failure("係数が不正です: weekly_recovery_ratio")
	rules._values["weekly_recovery_ratio"] = ratio_value as float
	var durations: Variant = _durations_from(injury.get("durations"))
	if durations == null:
		return _failure("injury.durationsが不正です（id・1以上の週・正の重みが必要です）")
	rules._durations = durations as Array[Dictionary]
	var default_rule: Variant = _card_rule_from(cards.get("default"), {})
	if default_rule == null:
		return _failure("cards.defaultが不正です")
	rules._card_default = default_rule as Dictionary
	var overrides: Variant = cards.get("competitions", {})
	if not overrides is Dictionary:
		return _failure("cards.competitionsがオブジェクトではありません")
	for competition_id: Variant in overrides as Dictionary:
		var merged: Variant = _card_rule_from((overrides as Dictionary)[competition_id], rules._card_default)
		if merged == null:
			return _failure("cards.competitionsの規則が不正です: " + str(competition_id))
		rules._card_by_competition[str(competition_id)] = merged
	return {"ok": true, "rules": rules, "error": ""}


# {
#   責務: [number: 疲労・怪我の実数の係数を返します]
#   処理: [1: 保存の値を引く; 2: 無ければ0を返す]
#   引数: [key: 係数の項目名]
#   戻り値: [float: 係数の値]
# }
func number(key: String) -> float:
	return _values.get(key, 0.0) as float


# {
#   責務: [durations: 怪我の種類の一覧（id・週・重み）を複製して返します]
#   処理: [1: 一覧の各辞書を複製して詰める]
#   引数: []
#   戻り値: [Array[Dictionary]: 怪我の種類の一覧]
# }
func durations() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item: Dictionary in _durations:
		result.append(item.duplicate(true))
	return result


# {
#   責務: [card_rule: 大会のカードの規則（閾値・出場停止の試合数・季の終わりの扱い）を返します]
#   処理: [1: 大会ごとの規則があればそれを返す; 2: 無ければ既定の規則を複製して返す]
#   引数: [competition_id: 大会ID]
#   戻り値: [Dictionary: CARD_KEYS の項目を持つ辞書]
# }
func card_rule(competition_id: String) -> Dictionary:
	if _card_by_competition.has(competition_id):
		return (_card_by_competition[competition_id] as Dictionary).duplicate(true)
	return _card_default.duplicate(true)


# {
#   責務: [_number_in: 辞書から範囲内の有限の実数を読みます]
#   処理: [1: 項目の有無と型を確かめる; 2: 有限で範囲内なら実数を返す]
#   引数: [data: 読む辞書; key: 項目名; low: 最小; high: 最大]
#   戻り値: [Variant: 実数、または null（不正）]
# }
static func _number_in(data: Dictionary, key: String, low: float, high: float) -> Variant:
	if not data.has(key):
		return null
	var value: Variant = data[key]
	if not (value is int or value is float):
		return null
	var number: float = JsonValue.number(value, NAN)
	if not is_finite(number) or number < low or number > high:
		return null
	return number


# {
#   責務: [_durations_from: 怪我の種類の配列を検証して作ります]
#   処理: [1: 空でない配列か確かめる; 2: 各項目の id・週（1以上の整数）・重み（正の数）を確かめる; 3: 重みの合計が正か確かめる]
#   引数: [value: JSONの値]
#   戻り値: [Variant: Array[Dictionary]、または null（不正）]
# }
static func _durations_from(value: Variant) -> Variant:
	if not value is Array or (value as Array).is_empty():
		return null
	var result: Array[Dictionary] = []
	var total: float = 0.0
	for item: Variant in value as Array:
		if not item is Dictionary:
			return null
		var data: Dictionary = item as Dictionary
		var weeks: Variant = _whole_or_null(data.get("weeks"))
		var weight: Variant = _number_in(data, "weight", 0.0, 1.0e9)
		if not (data.get("id") is String) or (data["id"] as String).is_empty() or weeks == null or (weeks as int) < 1 or weight == null or (weight as float) <= 0.0:
			return null
		total += weight as float
		result.append({"id": data["id"] as String, "weeks": weeks as int, "weight": weight as float})
	return result if total > 0.0 else null


# {
#   責務: [_card_rule_from: カードの規則を既定の規則に重ねて検証します]
#   処理: [1: 既定の規則を複製する; 2: 指定の項目があれば上書きする; 3: 閾値が1以上・出場停止が0以上・季の扱いが真偽であるか確かめる]
#   引数: [value: 重ねる規則の辞書（無ければ既定のまま）; base: 既定の規則]
#   戻り値: [Variant: 検証済みの規則、または null（不正）]
# }
static func _card_rule_from(value: Variant, base: Dictionary) -> Variant:
	if not value is Dictionary:
		return null
	var rule: Dictionary = base.duplicate(true)
	for key: String in CARD_KEYS:
		if (value as Dictionary).has(key):
			rule[key] = (value as Dictionary)[key]
	if base.is_empty() and not _has_all_card_keys(rule):
		return null
	var threshold: Variant = _whole_or_null(rule.get("yellow_threshold"))
	var yellow_suspension: Variant = _whole_or_null(rule.get("yellow_threshold_suspension_matches"))
	var red_suspension: Variant = _whole_or_null(rule.get("red_suspension_matches"))
	if threshold == null or (threshold as int) < 1 or yellow_suspension == null or (yellow_suspension as int) < 0 or red_suspension == null or (red_suspension as int) < 0:
		return null
	if not rule.get("reset_yellow_at_season_end") is bool:
		return null
	rule["yellow_threshold"] = threshold as int
	rule["yellow_threshold_suspension_matches"] = yellow_suspension as int
	rule["red_suspension_matches"] = red_suspension as int
	return rule


# {
#   責務: [_has_all_card_keys: 既定の規則に必要な項目が全て揃っているかを返します]
#   処理: [1: CARD_KEYS の各項目の有無を調べる]
#   引数: [rule: 調べる規則]
#   戻り値: [bool: 全て揃っていれば真]
# }
static func _has_all_card_keys(rule: Dictionary) -> bool:
	for key: String in CARD_KEYS:
		if not rule.has(key):
			return false
	return true


# {
#   責務: [_whole: 版の番号などを整数として読みます]
#   処理: [1: 整数ならそのまま返す; 2: 整数値の実数なら整数にする; 3: それ以外は -1 を返す]
#   引数: [value: 読む値]
#   戻り値: [int: 整数（読めない時は -1）]
# }
static func _whole(value: Variant) -> int:
	var number: Variant = _whole_or_null(value)
	return number as int if number != null else -1


# {
#   責務: [_whole_or_null: 整数値（小数表記の整数値も含む）なら int を返し、それ以外は null を返します]
#   処理: [1: 有限の数か確かめる; 2: 整数値ならintにして返す]
#   引数: [value: 読む値]
#   戻り値: [Variant: int、または null]
# }
static func _whole_or_null(value: Variant) -> Variant:
	if not (value is int or value is float):
		return null
	var number: float = JsonValue.number(value, NAN)
	if not is_finite(number) or floorf(number) != number:
		return null
	return int(number)


# {
#   責務: [_failure: 読込の失敗を統一の形で返します]
#   処理: [1: ok を偽にして理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: ok（偽）・rules（null）・error（理由）]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "rules": null, "error": message}
