# {
#   責務: [ManagerDecisionRules: 監督の見直し間隔・戦術の目標値・戦術の選択・交代を考える疲労しきい値を計算します]
#   補足: [Pythonのscripts/match/manager_system.pyの関数と同じ式・同じ乱数の消費順です。知性は情報の読み違いの大きさ、積極性は見直しの頻度と動くしきい値を決めます]
# }
class_name ManagerDecisionRules
extends RefCounted

const TACTIC_SCALE: Array[String] = ["ULTRA_DEFEND", "DEFEND", "BALANCE", "ATTACK", "ULTRA_ATTACK"]


# {
#   責務: [review_interval: 次の見直しまでの試合時計の秒数を返します]
#   処理: [1: 基準を310-戦術積極性*165とする; 2: 基準の0.82倍から1.18倍の一様乱数]
#   引数: [profile: 監督; rng: 試合乱数]
#   戻り値: [float: 次の見直しまでの秒]
#   副作用: [乱数を一回消費します]
# }
static func review_interval(profile: ManagerProfile, rng: ObservedMatchRandom) -> float:
	var base: float = 310.0 - profile.tactic_aggression * 165.0
	return rng.uniform(base * 0.82, base * 1.18)


# {
#   責務: [tactic_target: 0（守備）から4（攻撃）の目盛りで、今ふさわしい点を見積もります]
#   処理: [1: 終盤度を求める; 2: 点差・シュート差・支配率・陣地から正確な値を作る; 3: 知性が低いほど大きい雑音を加える（積極性が高いほど雑音に反応しやすい）; 4: 0..4へ制限]
#   引数: [profile: 監督; score_delta: 得点差; shot_delta: シュート差; possession_share: 保持割合; field_progress: ボールの陣地; match_progress: 試合の進行度; rng: 試合乱数]
#   戻り値: [float: 0..4の目標点]
#   副作用: [乱数を一回消費します]
# }
static func tactic_target(profile: ManagerProfile, score_delta: int, shot_delta: int, possession_share: float, field_progress: float, match_progress: float, rng: ObservedMatchRandom) -> float:
	var late: float = clampf((match_progress - 0.48) / 0.52, 0.0, 1.0)
	var urgency: float = -float(score_delta) * (0.62 + late * 1.02)
	var evidence: float = -float(shot_delta) * 0.10 + (0.50 - possession_share) * 0.62
	var territory: float = (0.50 - field_progress) * 0.30
	var accurate: float = 2.0 + urgency + evidence + territory
	# 弱い監督も大まかな向きは合うが、短期の揺れを正しく読めない。積極的な監督はその揺れに動きやすい。
	var noise: float = rng.uniform(-1.15, 1.15) * (1.0 - profile.intelligence) * (0.72 + profile.tactic_aggression * 0.58)
	return clampf(accurate + noise, 0.0, 4.0)


# {
#   責務: [choose_tactic: 目標点に近い戦術を選び、変える価値があれば返します]
#   処理: [1: 現在の戦術の目盛りを求める（未知は2）; 2: 目盛りごとに適合度・現状維持の加点・知性に応じた雑音で効用を作る（乱数は目盛り順に5回）; 3: 最大の効用（同値は先の目盛り）を選ぶ; 4: 現在の適合度との差がしきい値未満、または同じ戦術ならなし]
#   引数: [profile: 監督; current_tactic: 現在の戦術; target: 目標点; match_progress: 試合の進行度; rng: 試合乱数]
#   戻り値: [Variant: 変更先の戦術名、変えないならnull]
#   副作用: [乱数を5回消費します]
# }
static func choose_tactic(profile: ManagerProfile, current_tactic: String, target: float, match_progress: float, rng: ObservedMatchRandom) -> Variant:
	var current_index: int = TACTIC_SCALE.find(current_tactic) if current_tactic in TACTIC_SCALE else 2
	var best_utility: float = 0.0
	var best: String = ""
	for index: int in TACTIC_SCALE.size():
		var fit: float = 1.0 - absf(float(index) - target) / 4.0
		var stability: float = 0.08 if index == current_index else 0.0
		var noise: float = rng.uniform(-0.30, 0.30) * (1.0 - profile.intelligence)
		var utility: float = fit + stability + noise
		# Pythonのmaxと同じく、同値なら先に出た項目を残す。
		if index == 0 or utility > best_utility:
			best_utility = utility
			best = TACTIC_SCALE[index]
	var current_fit: float = 1.0 - absf(float(current_index) - target) / 4.0 + 0.08
	var improvement: float = best_utility - current_fit
	var threshold: float = 0.24 - profile.tactic_aggression * 0.17
	threshold -= clampf((match_progress - 0.78) / 0.22, 0.0, 1.0) * 0.07
	if best == current_tactic or improvement < threshold:
		return null
	return best


# {
#   責務: [substitution_fatigue_threshold: 交代が魅力的になるスタミナ比のしきい値を返します]
#   処理: [1: 0.30+交代積極性*0.39+進行度*0.12を0.30..0.81へ制限]
#   引数: [profile: 監督; match_progress: 試合の進行度]
#   戻り値: [float: このスタミナ比を下回ると交代を考える]
# }
static func substitution_fatigue_threshold(profile: ManagerProfile, match_progress: float) -> float:
	return clampf(0.30 + profile.substitution_aggression * 0.39 + match_progress * 0.12, 0.30, 0.81)
