# {
#   責務: [JudgementMultipliers: 試合の入力の任意項目（judgement_multipliers）から、パスの受け手・サポートの動き・守備のカバーの判断の評価へ掛ける係数を読み、掛け方を一か所に置きます]
#   フィールド: [INPUT_KEY: チームの入力の中の項目名; KEYS: 係数の名前（パスの受け手・サポートの動き・守備のカバー）; LIMITS: 係数の幅（±の割合）。連携の係数の強さ（cohesion_rules.json の judgement.strength）と同じ値]
#   補足: [項目が無い入力は全ての係数が1.0です。係数が1.0の時は掛け算を通さず、元の値をそのまま返すため、入力を渡さない試合は今と同じ結果になります。能力値は書き換えません]
# }
class_name JudgementMultipliers
extends RefCounted

const INPUT_KEY: String = "judgement_multipliers"
const KEYS: Array[String] = ["pass_receive", "support_move", "defensive_cover"]
const LIMITS: Dictionary = {"pass_receive": 0.08, "support_move": 0.1, "defensive_cover": 0.1}
const LIMIT_TOLERANCE: float = 0.0000001


# {
#   責務: [read: チームの入力から係数を読み、検証します（項目が無ければ全て1.0）]
#   処理: [1: 項目が無ければ全て1.0で成功; 2: 辞書でなければ失敗; 3: 未知の名前・有限でない値・幅の外の値は失敗; 4: 無い名前は1.0で埋める]
#   引数: [choice: チームの入力の辞書（judgement_multipliers を任意に持つ）]
#   戻り値: [Dictionary: ok（成功の真偽）・values（名前から係数の辞書）・error（失敗の理由。成功時は空文字）]
#   エラー: [辞書でない; 未知の名前; 数でない・NaN・無限大; 幅（1±LIMITS）の外の値]
# }
static func read(choice: Dictionary) -> Dictionary:
	var values: Dictionary = neutral()
	if not choice.has(INPUT_KEY):
		return {"ok": true, "values": values, "error": ""}
	var source: Variant = choice[INPUT_KEY]
	if not source is Dictionary:
		return {"ok": false, "values": values, "error": "judgement_multipliersが辞書ではありません"}
	for key: Variant in (source as Dictionary).keys():
		if not KEYS.has(str(key)):
			return {"ok": false, "values": values, "error": "judgement_multipliersに未知の名前があります: " + str(key)}
		var number: Variant = (source as Dictionary)[key]
		if not (number is int or number is float) or not is_finite(number as float):
			return {"ok": false, "values": values, "error": "judgement_multipliersの値が数ではありません: " + str(key)}
		var limit: float = LIMITS[str(key)] as float
		# 浮動小数の丸めで境界がずれないよう、極小の余裕を許します。
		if absf((number as float) - 1.0) > limit + LIMIT_TOLERANCE:
			return {"ok": false, "values": values, "error": "judgement_multipliersの値が幅の外です: " + str(key)}
		values[str(key)] = number as float
	return {"ok": true, "values": values, "error": ""}


# {
#   責務: [neutral: 全ての係数が1.0の辞書を作ります]
#   処理: [1: 名前ごとに1.0を入れる]
#   引数: []
#   戻り値: [Dictionary: 名前から1.0]
# }
static func neutral() -> Dictionary:
	var values: Dictionary = {}
	for key: String in KEYS:
		values[key] = 1.0
	return values


# {
#   責務: [factor_of: チームの入力から係数のうち名前の一つを返します（入力に項目が無ければ即座に1.0）]
#   処理: [1: 項目が無ければ1.0を返す（試合の状態の項目は増やさないため、毎回入力から読みます）; 2: 項目があれば読んで、名前の係数を返す（読めなければ1.0）]
#   引数: [choice: チームの入力の辞書（TeamState.choice）; key: 係数の名前]
#   戻り値: [float: 係数（既定1.0）]
#   補足: [試合の状態の保存項目（ハッシュの対象）を増やさないため、TeamState には係数を持たせません]
# }
static func factor_of(choice: Dictionary, key: String) -> float:
	if not choice.has(INPUT_KEY):
		return 1.0
	var result: Dictionary = read(choice)
	if not (result["ok"] as bool):
		return 1.0
	return (result["values"] as Dictionary).get(key, 1.0) as float


# {
#   責務: [apply: 判断の評価へ係数を掛けます（正の評価は掛け、負の評価は割って、係数が大きいほど良く評価されるようにします）]
#   処理: [1: 係数が1.0なら評価をそのまま返す; 2: 評価が0以上なら掛ける; 3: 負なら割る]
#   引数: [score: 判断の評価; multiplier: 係数]
#   戻り値: [float: 係数を掛けた評価]
#   補足: [係数が1.0の時は掛け算を通さず、ビット単位で同じ値を返します]
# }
static func apply(score: float, multiplier: float) -> float:
	if multiplier == 1.0:
		return score
	return score * multiplier if score >= 0.0 else score / multiplier
