# {
#   責務: [SupporterService: 公式戦の結果から支持率の変化を求め、0〜100の範囲へ収めます。式は全て係数（ClubEconomyRules）から読みます]
#   補足: [全て静的な関数です。状態は持たず、保存も行いません。練習試合は変化0として扱うのは呼び出し元（ClubEconomyService）です]
# }
class_name SupporterService
extends RefCounted

const RATIO_SCALE_FLOOR: float = 0.0001
const ROUND_DIGITS: float = 1000000.0


# {
#   責務: [outcome: 自クラブの得点と相手の得点から勝ち・分け・負けを返します]
#   処理: [1: 自クラブが多ければwin; 2: 同点ならdraw; 3: それ以外はloss]
#   引数: [own_score: 自クラブの得点; opponent_score: 相手の得点]
#   戻り値: [String: "win"・"draw"・"loss" のいずれか]
# }
static func outcome(own_score: int, opponent_score: int) -> String:
	if own_score > opponent_score:
		return "win"
	if own_score == opponent_score:
		return "draw"
	return "loss"


# {
#   責務: [strength_ratio: 相手と自クラブの強さの差を、係数の範囲の比として求めます]
#   処理: [1: 自クラブの強さが0以下なら比は0（同格）; 2: (相手-自分)/自分を求める; 3: 係数の上限（±opponent_ratio_limit）に収める]
#   引数: [rules: 係数; own_strength: 自クラブの強さ; opponent_strength: 相手の強さ]
#   戻り値: [float: -limit〜+limit の比。正は相手が格上]
# }
static func strength_ratio(rules: ClubEconomyRules, own_strength: float, opponent_strength: float) -> float:
	if own_strength <= RATIO_SCALE_FLOOR:
		return 0.0
	var ratio: float = (opponent_strength - own_strength) / own_strength
	return clampf(ratio, -rules.opponent_ratio_limit, rules.opponent_ratio_limit)


# {
#   責務: [delta: 1試合の支持率の変化を、結果・強さの比・試合の重要度から求めます]
#   処理: [1: 基本の変化を結果ごとに取る; 2: 勝ちは格上ほど最大 win_bonus_max を加える; 3: 負けは格下ほど最大 loss_penalty_max を減らす（より大きく下がる）; 4: 引き分けは基本のみ; 5: 重要度の倍率を掛ける]
#   引数: [rules: 係数; result_kind: "win"・"draw"・"loss"; own_strength: 自クラブの強さ; opponent_strength: 相手の強さ; event_kind: 試合の重要度（係数の event_multipliers の鍵）; supporter_multiplier: 大会ごとの支持率の倍率（省略時の1.0は変えない）]
#   戻り値: [float: 支持率の変化量（倍率前の値に倍率を掛けた後）]
#   補足: [比が0なら同格、正なら相手が格上、負なら格下。練習試合はここへ来ない前提です]
# }
static func delta(rules: ClubEconomyRules, result_kind: String, own_strength: float, opponent_strength: float, event_kind: String, supporter_multiplier: float = 1.0) -> float:
	var ratio: float = strength_ratio(rules, own_strength, opponent_strength)
	var value: float = 0.0
	# 比の範囲に対する割合（-1〜+1）で加算を決めます。
	var limit: float = rules.opponent_ratio_limit
	if result_kind == "win":
		value = rules.delta_win + rules.win_bonus_max * maxf(ratio, 0.0) / limit
	elif result_kind == "loss":
		value = rules.delta_loss - rules.loss_penalty_max * maxf(-ratio, 0.0) / limit
	else:
		value = rules.delta_draw
	var multiplier: float = rules.event_multipliers.get(event_kind, 1.0) as float
	return value * multiplier * supporter_multiplier


# {
#   責務: [apply: 現在の支持率に変化を足し、範囲の中へ収めて丸めます]
#   処理: [1: 現在値と変化の和を取る; 2: 最小と最大の範囲へ収める; 3: 小数6桁へ丸め、保存と読み直しで値がずれないようにする]
#   引数: [rules: 係数; rating: 現在の支持率; change: 変化量]
#   戻り値: [float: 新しい支持率（範囲は係数の min_rating〜max_rating）]
# }
static func apply(rules: ClubEconomyRules, rating: float, change: float) -> float:
	var value: float = clampf(rating + change, rules.supporter_min, rules.supporter_max)
	return roundf(value * ROUND_DIGITS) / ROUND_DIGITS
