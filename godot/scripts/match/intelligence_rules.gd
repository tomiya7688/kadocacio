# {
#   責務: [IntelligenceRules: 知性に応じた判断のぶれ・効用の選択・危険回避の式を提供します]
#   補足: [Pythonのintelligence_system.pyと同じ式と乱数消費順です。乱数は試合専用乱数だけを使い、純粋な式は状態を持ちません]
# }
class_name IntelligenceRules
extends RefCounted
## Utility-AI helpers ported from scripts/match/intelligence_system.py (#127/#130).


# {
#   責務: [clamp01: 値を0..1へ丸めます]
#   処理: [1: 下限0・上限1で丸める]
#   引数: [value: 値]
#   戻り値: [float: 0..1]
# }
static func clamp01(value: float) -> float:
	return clampf(value, 0.0, 1.0)


# {
#   責務: [blended_judgment: 実行の巧さと状況判断力を重み付けで混ぜます]
#   処理: [1: 重みを0..1へ丸め; 2: 混合して0..1へ丸める]
#   引数: [specialist_skill: 実行の能力; intelligence: 知性; specialist_weight: 実行能力の重み]
#   戻り値: [float: 0..1の判断値]
# }
static func blended_judgment(specialist_skill: float, intelligence: float, specialist_weight: float = 0.68) -> float:
	var weight: float = (clampf(float(specialist_weight), 0.0, 1.0))
	return (clampf(float(specialist_skill * weight + intelligence * (1.0 - weight)), 0.0, 1.0))  # 展開: clamp01


# {
#   責務: [perceived_utility: 知性が低いほど大きい評価ぶれを加えた効用を返します]
#   処理: [1: ぶれ幅を計算; 2: 乱数を1回消費して加える]
#   引数: [utility: 効用; intelligence: 知性; rng: 試合専用乱数; noise_span: ぶれの最大幅]
#   戻り値: [float: ぶれを加えた効用]
#   副作用: [乱数を1回(uniform)消費します]
# }
static func perceived_utility(utility: float, intelligence: float, rng: Object, noise_span: float = 0.24) -> float:
	var noise: float = noise_span * (1.0 - (clampf(float(intelligence), 0.0, 1.0))) + 0.012  # 展開: clamp01
	return utility + (rng.call("uniform", -noise, noise) as float)


# {
#   責務: [choose_utility_action: 行動候補の効用にぶれを加えて最大の行動名を選びます]
#   処理: [1: 挿入順に各効用へぶれを加え; 2: 最大を選ぶ。同値なら先の候補]
#   引数: [utilities: 行動名から効用（挿入順が候補順）; intelligence: 知性; rng: 試合専用乱数]
#   戻り値: [String: 選ばれた行動名]
#   副作用: [候補の数だけ乱数を消費します]
# }
static func choose_utility_action(utilities: Dictionary, intelligence: float, rng: Object) -> String:
	var best_key: String = ""
	var best_value: float = -INF
	for key: String in utilities:
		var value: float = perceived_utility(utilities[key] as float, intelligence, rng)
		if best_key.is_empty() or value > best_value:
			best_key = key
			best_value = value
	return best_key


# {
#   責務: [strategic_possession_risk: 自陣の危険度に応じたパスとドリブルの危険罰則を返します]
#   処理: [1: 自陣ゴール危険度を求め; 2: パス罰則とドリブル罰則を計算]
#   引数: [intelligence: 知性; field_progress: 攻撃進行度; pressure: 圧力; dribble_quality: ドリブルの質; interception_risk: インターセプト危険度]
#   戻り値: [Array: [パス罰則, ドリブル罰則]]
# }
static func strategic_possession_risk(intelligence: float, field_progress: float, pressure: float, dribble_quality: float, interception_risk: float) -> Array:
	var smart: float = (clampf(float(intelligence), 0.0, 1.0))
	var own_goal_danger: float = (clampf(float((0.46 - (clampf(float(field_progress), 0.0, 1.0))) / 0.46), 0.0, 1.0))
	var press: float = (clampf(float(pressure), 0.0, 1.0))
	var pass_penalty: float = (clampf(float(interception_risk), 0.0, 1.0)) * smart * (0.16 + own_goal_danger * 0.48)
	var dribble_penalty: float = press * (1.0 - (clampf(float(dribble_quality), 0.0, 1.0))) * smart * (0.14 + own_goal_danger * 0.52)  # 展開: clamp01
	return [pass_penalty, dribble_penalty]


# {
#   責務: [slide_tackle_utility: スライディングの危険を差し引いた価値を返します]
#   処理: [1: 間合い・能力差・接近速度・ファウル危険・ゴール危険から基礎値; 2: ぶれを加える]
#   引数: [distance: 距離; closing_speed: 接近速度; steal_skill: 奪取能力; ball_control: 相手の保持能力; safe_play: 安全なプレー; intelligence: 知性; goal_danger: ゴール危険度; rng: 試合専用乱数]
#   戻り値: [float: 効用]
#   副作用: [乱数を1回消費します]
# }
static func slide_tackle_utility(distance: float, closing_speed: float, steal_skill: float, ball_control: float, safe_play: float,
		intelligence: float, goal_danger: float, rng: Object) -> float:
	var timing: float = (clampf(float(1.0 - absf(distance - 48.0) / 34.0), 0.0, 1.0))
	var advantage: float = ((clampf(float(steal_skill), 0.0, 1.0)) - (clampf(float(ball_control), 0.0, 1.0))) * 0.42
	var closing_bonus: float = (clampf(float(closing_speed / 210.0), 0.0, 1.0)) * 0.10
	var foul_risk: float = (1.0 - (clampf(float(safe_play), 0.0, 1.0))) * (0.18 + (clampf(float(closing_speed / 250.0), 0.0, 1.0)) * 0.22)
	var base: float = 0.20 + timing * 0.34 + advantage + closing_bonus + (clampf(float(goal_danger), 0.0, 1.0)) * 0.25 - foul_risk  # 展開: clamp01
	return perceived_utility(base, intelligence, rng, 0.16)


# {
#   責務: [slide_start_probability: スライディングの効用を刻みごとの開始確率へ換算します]
#   処理: [1: 効用0.5未満は0; 2: 毎秒の発生率から指数で確率化]
#   引数: [utility: 効用; dt: 経過秒]
#   戻り値: [float: 確率]
# }
static func slide_start_probability(utility: float, dt: float) -> float:
	if utility < 0.50:
		return 0.0
	var rate: float = 0.05 + minf(0.30, (utility - 0.50) * 0.80)
	return 1.0 - exp(-rate * maxf(0.0, dt))


# {
#   責務: [header_attempt_utility: ヘディングに挑む価値を返します]
#   処理: [1: 間合い・高さ・読み・目的ごとの状況から基礎値; 2: ぶれを加える]
#   引数: [purpose: 目的（SHOOT/BLOCK/その他）; distance: 距離; predicted_height: 予測高さ; reading: 読み; intelligence: 知性; goal_distance: ゴールまでの距離; rng: 試合専用乱数]
#   戻り値: [float: 効用]
#   副作用: [乱数を1回消費します]
# }
static func header_attempt_utility(purpose: String, distance: float, predicted_height: float, reading: float, intelligence: float,
		goal_distance: float, rng: Object) -> float:
	var reach_timing: float = (clampf(float(1.0 - distance / 135.0), 0.0, 1.0))
	var useful_height: float = (clampf(float((predicted_height - 25.0) / 65.0), 0.0, 1.0))  # 展開: clamp01
	var situation: float = 0.26
	if purpose == "SHOOT":
		situation = (clampf(float(1.0 - goal_distance / 330.0), 0.0, 1.0)) * 0.42  # 展開: clamp01
	elif purpose == "BLOCK":
		situation = 0.42
	var base: float = 0.16 + reach_timing * 0.22 + useful_height * 0.16 + reading * 0.18 + situation
	return perceived_utility(base, intelligence, rng, 0.12)
