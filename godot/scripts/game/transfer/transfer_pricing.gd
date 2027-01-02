# {
#   責務: [TransferPricing: 移籍市場の値段と受諾の式（総合値・提示年俸・実績の倍率・受諾率・GKの判定）を純粋な関数として提供します]
#   補足: [副作用を持ちません。全ての係数は TransferRules と契約の係数から受け取ります。年俸は整数で返します]
# }
class_name TransferPricing
extends RefCounted

const LEGACY_MINUTES_PER_APPEARANCE: int = 90


# {
#   責務: [overall_of: チームデータの1人分の能力から総合値（0〜overall_max）を計算します]
#   処理: [1: 正準のキーへ直す; 2: 能力キーの値を範囲に収めて平均する（欠けた能力は契約の既定値）; 3: 能力の上限に対する割合を総合値の範囲へ写す]
#   引数: [record: チームデータの1人分（raw を持つ辞書）; overall_max: 総合値の上限]
#   戻り値: [float: 0〜overall_max の総合値]
# }
static func overall_of(record: Dictionary, overall_max: float) -> float:
	var raw: Dictionary = {}
	var source: Variant = record.get("raw")
	if source is Dictionary:
		raw = TeamPayloadDecoder.canonical_keys(source as Dictionary, true)
	var contract: Dictionary = TeamContract.values()
	var default_value: float = (contract["scale"] as Dictionary)["player_default"] as float
	var bounds: Array[float] = StatScale.current_bounds()
	var keys: Array = contract["stat_keys"] as Array
	if keys.is_empty() or bounds[1] <= 0.0:
		return 0.0
	var total: float = 0.0
	for key: Variant in keys:
		var value: float = JsonValue.number(raw.get(str(key), default_value), default_value)
		total += clampf(value, bounds[0], bounds[1])
	var average: float = total / float(keys.size())
	return clampf(average / bounds[1] * overall_max, 0.0, overall_max)


# {
#   責務: [suggested_salary: 総合値と潜在能力と年俸の倍率から提示年俸（整数・1以上）を計算します]
#   処理: [1: 基本値 = round(基本 + 総合値×係数 + 潜在能力×係数) を作る; 2: 倍率を実績の範囲（performance_min〜max）に収める; 3: 基本値に倍率を掛けて整数にし、最小値以上にする]
#   引数: [rules: 係数; overall: 総合値; potential: 潜在能力（0〜1）; multiplier: 年俸の倍率（記録が無い選手は1.0）]
#   戻り値: [int: 提示年俸（1以上の整数）]
# }
static func suggested_salary(rules: TransferRules, overall: float, potential: float, multiplier: float) -> int:
	var base: int = roundi(float(rules.salary_base) + overall * rules.salary_overall_weight + clampf(potential, 0.0, 1.0) * rules.salary_potential_weight)
	var modifier: float = clampf(multiplier, rules.performance_min, rules.performance_max)
	return maxi(rules.salary_minimum, roundi(float(base) * modifier))


# {
#   責務: [performance_multiplier: 選手の季の記録（出場時間の分数と得点）から年俸の倍率を求めます]
#   処理: [1: 記録が無い（空）なら中立の1.0を返す; 2: 分数（分数の無い古い記録は出場数×90分で代用）と得点を満点に対する割合にし、重みで合わせて0〜1の値にする; 3: 実績の範囲（performance_min〜max）へ写す]
#   引数: [rules: 係数; season_record: {appearances: int, goals: int, minutes: int, has_minutes: bool}（空なら記録が無い）]
#   戻り値: [float: 年俸の倍率（performance_min〜performance_max）]
# }
static func performance_multiplier(rules: TransferRules, season_record: Dictionary) -> float:
	if season_record.is_empty():
		return 1.0
	var has_minutes: bool = season_record.get("has_minutes", false) as bool
	var minutes_count: int = PlayerSeasonRecord.count_of(season_record.get("minutes", 0))
	var appearances: int = PlayerSeasonRecord.count_of(season_record.get("appearances", 0))
	# 分数の無い古い記録は、出場1回を90分として代用します（TransferPricing の仕様）。
	var minutes: float = float(minutes_count) if has_minutes else float(appearances * LEGACY_MINUTES_PER_APPEARANCE)
	var goals: float = float(PlayerSeasonRecord.count_of(season_record.get("goals", 0)))
	var score: float = rules.performance_minutes_weight * clampf(minutes / float(rules.performance_full_minutes), 0.0, 1.0) \
		+ rules.performance_goal_weight * clampf(goals / float(rules.performance_full_goals), 0.0, 1.0)
	return lerpf(rules.performance_min, rules.performance_max, clampf(score, 0.0, 1.0))


# {
#   責務: [acceptance_chance: 既契約の選手が移籍を受け入れる確率（0〜1）を、提示の比・クラブ規模・出場機会から計算します]
#   処理: [1: 基本の受諾率に、提示の比（1からの差）・規模（0〜1）・出場機会（0〜1）の係数を足す; 2: 下限と上限の範囲へ収める]
#   引数: [rules: 係数; salary_ratio: 提示年俸÷提示の基準の年俸; scale_norm: クラブ規模の位置（0〜1）; opportunity: 出場機会（0〜1。高いほど移りたい）]
#   戻り値: [float: 受諾の確率（acceptance_min〜acceptance_max）]
# }
static func acceptance_chance(rules: TransferRules, salary_ratio: float, scale_norm: float, opportunity: float) -> float:
	var value: float = rules.acceptance_base
	value += rules.acceptance_salary_ratio_weight * (clampf(salary_ratio, 0.0, 2.0) - 1.0)
	value += rules.acceptance_club_scale_weight * clampf(scale_norm, 0.0, 1.0)
	value += rules.acceptance_opportunity_weight * clampf(opportunity, 0.0, 1.0)
	return clampf(value, rules.acceptance_min, rules.acceptance_max)


# {
#   責務: [scale_position: クラブ規模を最小と最大の間の位置（0〜1）にします]
#   処理: [1: 最大と最小が同じなら0を返す; 2: 規模から最小を引いて範囲で割り0〜1に収める]
#   引数: [scale: クラブ規模; scale_min: 規模の最小; scale_max: 規模の最大]
#   戻り値: [float: 0〜1の位置]
# }
static func scale_position(scale: int, scale_min: int, scale_max: int) -> float:
	if scale_max <= scale_min:
		return 0.0
	return clampf(float(scale - scale_min) / float(scale_max - scale_min), 0.0, 1.0)


# {
#   責務: [is_goalkeeper: チームデータの1人分がGKかを判定します]
#   処理: [1: 正準のキーへ直して配置Yを読む; 2: GKの配置Yと一致するかを返す]
#   引数: [record: チームデータの1人分; goalkeeper_position_y: GKの配置Y]
#   戻り値: [bool: GKならtrue]
# }
static func is_goalkeeper(record: Dictionary, goalkeeper_position_y: int) -> bool:
	var source: Variant = record.get("raw")
	if not source is Dictionary:
		return false
	var raw: Dictionary = TeamPayloadDecoder.canonical_keys(source as Dictionary, true)
	return JsonValue.integer(raw.get("PositionY", 0)) == goalkeeper_position_y
