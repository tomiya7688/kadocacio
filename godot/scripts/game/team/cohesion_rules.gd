# {
#   責務: [CohesionRules: 連携・戦術理解の係数を godot/data/game/cohesion_rules.json から読んで検証し、読み取り口を一か所に置きます]
#   フィールド: [FORMAT_VERSION: 対応する版; DEFAULT_PATH: 配布版の係数の場所; JUDGEMENT_KEYS: 判断の評価の三つの名前（試合側の係数の名前と同じ）; _values: 検証済みの実数の係数（節の名前と項目の名前で引く）; _weights: 判断ごとの重み（成分名から実数）]
#   補足: [係数は全てデータに置きます。値が不正な時は読込を失敗にし、試合やキャンペーンを進めません]
# }
class_name CohesionRules
extends RefCounted

const FORMAT_VERSION: int = 1
const DEFAULT_PATH: String = "res://data/game/cohesion_rules.json"
const JUDGEMENT_KEYS: Array[String] = ["pass_receive", "support_move", "defensive_cover"]
const WEIGHT_KEYS: Array[String] = ["pair", "role", "tactic", "zone"]

var _values: Dictionary = {}
var _weights: Dictionary = {}
var _strengths: Dictionary = {}


# {
#   責務: [load_from_path: 指定の場所のJSONを読み、検証して係数を作ります]
#   処理: [1: ファイルの存在を確かめる; 2: 文字列として読み、JSONとして解析する; 3: from_payloadで検証して作る]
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
#   処理: [1: 版を確かめる; 2: 初期値・上下限・試合・週の低下の実数を範囲つきで読む; 3: 判断の評価の強さと重み（成分は既知の四つ、正の合計）を読む]
#   引数: [payload: JSONを解析した値（辞書であること）]
#   戻り値: [Dictionary: ok・rules・error（失敗の理由）]
#   エラー: [版が違う・項目が無い・範囲外・重みの合計が0以下・未知の成分の時は理由つきで失敗を返す]
# }
static func from_payload(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return _failure("係数の一番外側がオブジェクトではありません")
	var data: Dictionary = payload as Dictionary
	if _whole(data.get("format_version")) != FORMAT_VERSION:
		return _failure("係数の版が対応していません")
	var sections: Array[String] = ["initial", "limits", "match", "decay", "judgement"]
	for section: String in sections:
		if not (data.get(section) is Dictionary):
			return _failure("係数の節がオブジェクトではありません: " + section)
	var rules: CohesionRules = CohesionRules.new()
	var initial: Dictionary = data["initial"] as Dictionary
	var limits: Dictionary = data["limits"] as Dictionary
	var match_rules: Dictionary = data["match"] as Dictionary
	var decay: Dictionary = data["decay"] as Dictionary
	var reads: Array = [
		[initial, "team_value", 0.0, 100.0], [initial, "pair_value", 0.0, 100.0], [initial, "role_value", 0.0, 100.0],
		[initial, "zone_value", 0.0, 100.0], [initial, "tactic_value", 0.0, 100.0], [initial, "new_member_pair_value", 0.0, 100.0],
		[initial, "new_member_role_value", 0.0, 100.0], [initial, "new_member_zone_value", 0.0, 100.0],
		[limits, "min", 0.0, 0.0], [limits, "max", 100.0, 100.0],
		[match_rules, "full_match_minutes", 1.0, 1000.0], [match_rules, "pair_gain_per_match", 0.0, 100.0],
		[match_rules, "team_gain_per_match", 0.0, 100.0], [match_rules, "continuity_bonus", 0.0, 100.0],
		[match_rules, "familiarity_gain_per_match", 0.0, 100.0],
		[decay, "idle_weeks", 1.0, 1000.0], [decay, "weekly_rate", 0.0, 1.0],
	]
	for item: Array in reads:
		var value: Variant = _number_in(item[0] as Dictionary, item[1] as String, item[2] as float, item[3] as float)
		if value == null:
			return _failure("係数が不正です: " + (item[1] as String))
		rules._values[item[1] as String] = value
	var judgement: Dictionary = data["judgement"] as Dictionary
	for key: String in JUDGEMENT_KEYS:
		var entry_value: Variant = judgement.get(key)
		if not (entry_value is Dictionary):
			return _failure("判断の係数がオブジェクトではありません: " + key)
		var entry: Dictionary = entry_value as Dictionary
		var strength: Variant = _number_in(entry, "strength", 0.0, 0.5)
		if strength == null:
			return _failure("判断の強さが不正です: " + key)
		# 許容幅は試合側の JudgementMultipliers.LIMITS だけが持ちます。データの強さがそれを超えれば読込で拒否します。
		if (strength as float) > (JudgementMultipliers.LIMITS[key] as float) + JudgementMultipliers.LIMIT_TOLERANCE:
			return _failure("判断の強さが許容幅を超えています: " + key)
		var weights_value: Variant = entry.get("weights")
		if not (weights_value is Dictionary):
			return _failure("判断の重みがオブジェクトではありません: " + key)
		var weights: Dictionary = {}
		var total: float = 0.0
		for component: Variant in (weights_value as Dictionary).keys():
			if not WEIGHT_KEYS.has(str(component)):
				return _failure("判断の重みに未知の成分があります: " + key + "." + str(component))
			var weight: Variant = _number_in(weights_value as Dictionary, str(component), 0.0, 100.0)
			if weight == null:
				return _failure("判断の重みが不正です: " + key + "." + str(component))
			weights[str(component)] = weight
			total += weight as float
		if total <= 0.0:
			return _failure("判断の重みの合計が0以下です: " + key)
		rules._strengths[key] = strength
		rules._weights[key] = weights
	return {"ok": true, "rules": rules, "error": ""}


# {
#   責務: [number: 節の実数の係数を返します]
#   処理: [1: 保持している値を返す]
#   引数: [key: 項目の名前（initial・match・decayの項目名。例: "pair_gain_per_match"）]
#   戻り値: [float: 検証済みの実数（無い名前は0.0）]
# }
func number(key: String) -> float:
	return _values.get(key, 0.0) as float


# {
#   責務: [strength: 判断の評価の強さ（±の幅の割合）を返します]
#   処理: [1: 判断の名前で引く]
#   引数: [judgement: 判断の名前（JUDGEMENT_KEYSのいずれか）]
#   戻り値: [float: 強さ（無い名前は0.0）]
# }
func strength(judgement: String) -> float:
	return _strengths.get(judgement, 0.0) as float


# {
#   責務: [weights_of: 判断の評価の成分の重みを返します]
#   処理: [1: 判断の名前で引き、複製を返す]
#   引数: [judgement: 判断の名前]
#   戻り値: [Dictionary: 成分の名前から重み（無い名前は空）]
# }
func weights_of(judgement: String) -> Dictionary:
	return (_weights.get(judgement, {}) as Dictionary).duplicate(true)


# {
#   責務: [_number_in: 辞書の項目を実数として範囲つきで読みます]
#   処理: [1: 有限な数か確かめる; 2: 範囲の中か確かめる; 3: 実数として返す]
#   引数: [source: 項目を持つ辞書; key: 項目名; low: 下限; high: 上限]
#   戻り値: [Variant: 実数（不正ならnull）]
# }
static func _number_in(source: Dictionary, key: String, low: float, high: float) -> Variant:
	var value: Variant = source.get(key)
	if not (value is int or value is float) or not is_finite(value as float):
		return null
	var number_value: float = value as float
	if number_value < low or number_value > high:
		return null
	return number_value


# {
#   責務: [_whole: 整数として読めれば整数を返します（1.0 のような小数表記も整数として扱います）]
#   処理: [1: 数でなければnull; 2: 整数なら整数を返す]
#   引数: [value: 読む値]
#   戻り値: [Variant: 整数（不正ならnull）]
# }
static func _whole(value: Variant) -> Variant:
	if value is int:
		return value
	if value is float and is_finite(value as float) and (value as float) == floorf(value as float):
		return int(value as float)
	return null


# {
#   責務: [_failure: 失敗の結果を作ります]
#   処理: [1: ok=false・rules=null・理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: 失敗の結果]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "rules": null, "error": message}
