class_name MatchPredictionRules
extends RefCounted
# {
#   責務: [MatchPredictionRules: 試合開始前の勝敗予想（期待得点・勝ち分け確率・百分率）と支配率の丸めを、Pythonのprediction_systemと同じ式で求めます]
#   補足: [Nodeを使わない純粋な計算です。試合の状態を書き換えず、乱数も使いません。予想の読み取りは呼出し側（MatchFrameReader）が行い、この関数は読み取った値だけを扱います]
# }

# 戦術ごとの（攻撃の倍率, 被攻撃の倍率）。未知の戦術は1.0と1.0。
const TACTIC_EFFECTS: Dictionary = {
	"ULTRA_ATTACK": [1.20, 1.22], "ATTACK": [1.10, 1.10], "BALANCE": [1.00, 1.00], "DEFEND": [0.90, 0.89],
	"ULTRA_DEFEND": [0.78, 0.80], "NO_INSTRUCTION": [1.00, 1.03], "RANDOM": [1.03, 1.13],
}
const MAXIMUM_GOALS: int = 12
const PRIOR: Array[float] = [0.36, 0.28, 0.36]
const RELIABILITY: float = 0.88


# {
#   責務: [forecast: 両チームの試合前の予想を一度に求めます]
#   処理: [1: 両チームを評価する; 2: GKが居ない時は無効とする; 3: 期待得点と勝ち分けを求め、百分率にそろえる]
#   引数: [state: 開始済みの試合状態（読むだけ）]
#   戻り値: [Dictionary: valid・home_xg・away_xg・probabilities（勝・分・負）・percentages（整数の百分率）・home_forecast・away_forecast]
# }
static func forecast(state: MatchState) -> Dictionary:
	var home_forecast: Dictionary = MatchTeamForecast.evaluate(state.home)
	var away_forecast: Dictionary = MatchTeamForecast.evaluate(state.away)
	if not (home_forecast["valid"] as bool) or not (away_forecast["valid"] as bool):
		return {"valid": false}
	var goals: Array[float] = expected_goals(state.home, state.away, home_forecast, away_forecast)
	var probabilities: Array[float] = outcome_probabilities(goals[0], goals[1])
	return {
		"valid": true, "home_xg": goals[0], "away_xg": goals[1], "probabilities": probabilities,
		"percentages": percentage_triplet(probabilities), "home_forecast": home_forecast, "away_forecast": away_forecast,
	}


# {
#   責務: [expected_goals: 両チームの期待得点を、Pythonのexpected_goalsと同じ式で求めます]
#   処理: [1: 攻撃・被攻撃の戦術倍率と会場の補正を決める; 2: 攻撃側の創出と守備側の抑止の差を指数にする; 3: 0.16から4.8へ制限する]
#   引数: [home: ホーム; away: アウェイ; home_forecast・away_forecast: 両チームの評価]
#   戻り値: [Array[float]: ホームとアウェイの期待得点]
# }
static func expected_goals(home: TeamState, away: TeamState, home_forecast: Dictionary, away_forecast: Dictionary) -> Array[float]:
	var home_effect: Array = _tactic_effect(home.tactic)
	var away_effect: Array = _tactic_effect(away.tactic)
	var home_xg: float = _one_side(home_forecast, away_forecast, home_effect[0] as float, away_effect[1] as float)
	var away_xg: float = _one_side(away_forecast, home_forecast, away_effect[0] as float, home_effect[1] as float)
	if home.venue_role == "HOME":
		home_xg *= 1.11
		away_xg *= 0.96
	elif away.venue_role == "HOME":
		away_xg *= 1.11
		home_xg *= 0.96
	return [clampf(home_xg, 0.16, 4.8), clampf(away_xg, 0.16, 4.8)]


# {
#   責務: [_one_side: 一方の攻撃の期待得点を求めます]
#   処理: [1: 創出の重みつき和を求める; 2: 守備の抑止を引く; 3: 差に2.30を掛けて指数にし、戦術倍率を掛ける]
#   引数: [attacker: 攻撃側の評価; defender: 守備側の評価; attack_tactic: 攻撃側の戦術倍率; exposure: 守備側の被攻撃倍率]
#   戻り値: [float: 期待得点（制限前）]
# }
static func _one_side(attacker: Dictionary, defender: Dictionary, attack_tactic: float, exposure: float) -> float:
	var creation: float = (attacker["attack"] as float) * 0.48 + (attacker["control"] as float) * 0.25 + (attacker["intelligence"] as float) * 0.12
	creation += (attacker["endurance"] as float) * 0.08 + (attacker["manager"] as float) + (attacker["bench"] as float) * 0.035
	var resistance: float = (defender["defense"] as float) * 0.45 + (defender["keeper"] as float) * 0.34
	resistance += (defender["control"] as float) * 0.08 + (defender["intelligence"] as float) * 0.08 + (defender["manager"] as float) * 0.55
	var log_advantage: float = (creation - resistance) * 2.30
	return 1.18 * exp(log_advantage) * attack_tactic * exposure


# {
#   責務: [outcome_probabilities: 期待得点から勝ち分けの確率を、ポアソン分布と中立な事前分布の混合で求めます]
#   処理: [1: 0から12点までの確率を両チーム分求める; 2: 得点の組み合わせを足して勝・分・負を集計する; 3: 合計で割り、事前分布と88%:12%で混ぜる]
#   引数: [home_xg: ホームの期待得点; away_xg: アウェイの期待得点]
#   戻り値: [Array[float]: 勝・分・負の確率]
# }
static func outcome_probabilities(home_xg: float, away_xg: float) -> Array[float]:
	var home_scores: Array[float] = _poisson_row(home_xg)
	var away_scores: Array[float] = _poisson_row(away_xg)
	var home_win: float = 0.0
	var draw: float = 0.0
	var away_win: float = 0.0
	for home_goals: int in home_scores.size():
		for away_goals: int in away_scores.size():
			var probability: float = home_scores[home_goals] * away_scores[away_goals]
			if home_goals > away_goals:
				home_win += probability
			elif home_goals == away_goals:
				draw += probability
			else:
				away_win += probability
	var total: float = home_win + draw + away_win
	var raw: Array[float] = [home_win / total, draw / total, away_win / total]
	var result: Array[float] = []
	for index: int in 3:
		result.append(raw[index] * RELIABILITY + PRIOR[index] * (1.0 - RELIABILITY))
	return result


# {
#   責務: [percentage_triplet: 三つの確率を、合計100の整数の百分率にします]
#   処理: [1: 各値の整数部を取る; 2: 残りを小数部の大きい順に1ずつ配る（同点は番号の小さい順）]
#   引数: [probabilities: 三つの確率]
#   戻り値: [Array[int]: 三つの百分率]
# }
static func percentage_triplet(probabilities: Array[float]) -> Array[int]:
	var raw: Array[float] = []
	var result: Array[int] = []
	for probability: float in probabilities:
		raw.append(probability * 100.0)
		result.append(int(probability * 100.0))
	var remaining: int = 100 - (result[0] + result[1] + result[2])
	var order: Array[int] = [0, 1, 2]
	order.sort_custom(func(left: int, right: int) -> bool:
		var left_rest: float = raw[left] - float(result[left])
		var right_rest: float = raw[right] - float(result[right])
		return left_rest > right_rest or (left_rest == right_rest and left < right))
	for index: int in order.slice(0, clampi(remaining, 0, 3)):
		result[index] += 1
	return result


# {
#   責務: [possession_percent: ホームの支配率を、Pythonと同じ偶数丸めの百分率にします]
#   処理: [1: 合計が0なら0.5とする; 2: 比を求める; 3: 100倍して偶数丸めする]
#   引数: [home: ホームの支配時間; away: アウェイの支配時間]
#   戻り値: [int: ホームの百分率]
# }
static func possession_percent(home: float, away: float) -> int:
	var total: float = home + away
	var share: float = home / total if total != 0.0 else 0.5
	return JsonValue.round_even(100.0 * share)


# {
#   責務: [_tactic_effect: 戦術の倍率を返します]
#   処理: [1: 表にあればその値; 2: 無ければ1.0と1.0]
#   引数: [tactic: 戦術名]
#   戻り値: [Array: 攻撃倍率と被攻撃倍率]
# }
static func _tactic_effect(tactic: String) -> Array:
	return TACTIC_EFFECTS.get(tactic, [1.0, 1.0]) as Array


# {
#   責務: [_poisson_row: 0から12点までの確率を求めます]
#   処理: [1: e^-λ・λ^k/k! を各点で求める]
#   引数: [expected: 期待得点]
#   戻り値: [Array[float]: 13個の確率]
# }
static func _poisson_row(expected: float) -> Array[float]:
	var row: Array[float] = []
	var factorial: float = 1.0
	for goals: int in MAXIMUM_GOALS + 1:
		if goals > 0:
			factorial *= float(goals)
		row.append(exp(-expected) * pow(expected, float(goals)) / factorial)
	return row
