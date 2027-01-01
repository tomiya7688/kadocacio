# {
#   責務: [TeamTunerScoring: 試合の観測から相手の重み（偵察）と候補の採点を計算します]
#   フィールド: []
#   補足: [Python正本の automatic_opponent_priority と _score_match_sample・_score_current の式と同じです。試合の描画・乱数は扱いません]
# }
class_name TeamTunerScoring
extends RefCounted


# {
#   責務: [opponent_priority: 相手の平均的な内容から、重み・分類名・競争力の信号を求めます]
#   処理: [1: 得失点差・シュート差・支配率から信号を作る; 2: 接戦度と格上ボーナスから重みを作り0.45..2.25へ制限する; 3: 信号の区間で分類名を決める]
#   引数: [metrics: 得点・失点・シュート・被シュート・支配率を持つ辞書]
#   戻り値: [Array: [重み(float), 分類名(String), 信号(float)]]
# }
static func opponent_priority(metrics: Dictionary) -> Array:
	var goal_difference: float = TeamTunerField.number(metrics.get("得点", 0.0)) - TeamTunerField.number(metrics.get("失点", 0.0))
	var shot_difference: float = TeamTunerField.number(metrics.get("シュート", 0.0)) - TeamTunerField.number(metrics.get("被シュート", 0.0))
	var possession_edge: float = (TeamTunerField.number(metrics.get("支配率", 50.0)) - 50.0) / 18.0
	var competitive: float = goal_difference + shot_difference * 0.14 + possession_edge * 0.35
	var closeness: float = exp(-absf(competitive) / 1.8)
	var reachable_loss_bonus: float = 0.0
	if competitive < -0.10:
		var offset: float = (competitive + 0.75) / 1.05
		reachable_loss_bonus = 0.58 * exp(-offset * offset)
	var close_win_bonus: float = 0.0
	if competitive >= -0.10:
		var offset_win: float = (competitive - 0.65) / 1.05
		close_win_bonus = 0.24 * exp(-offset_win * offset_win)
	var weight: float = clampf(0.55 + closeness * 1.10 + reachable_loss_bonus + close_win_bonus, 0.45, 2.25)
	var label: String = "大幅優勢"
	if competitive < -2.50:
		label = "格上（差が大きい）"
	elif competitive < -0.10:
		label = "勝てそうな格上"
	elif competitive <= 0.15:
		label = "互角"
	elif competitive <= 1.60:
		label = "僅差で勝っている"
	elif competitive <= 3.00:
		label = "優勢"
	return [weight, label, competitive]


# {
#   責務: [sample_score: 試合の観測（対象チーム側）から採点と表示用の指標を求めます]
#   処理: [1: 進行率を0.08..1へ制限し、得失点・シュートを進行率で割る; 2: 支配率・スタミナ・行動の多様さ・活動率を合成する; 3: 結果ボーナスを必要な時だけ足す; 4: 表示用の指標を作る]
#   引数: [sample: target_score・opponent_score・target_shots・opponent_shots・target_possession・opponent_possession・game_time・stamina_ratio（0..1）・active_samples・total_samples・action_diversity・bonus（真なら勝敗ボーナスを足す）を持つ辞書; match_seconds: 試合の長さ（秒）]
#   戻り値: [Dictionary: score（採点）と metrics（表示用の指標）]
# }
static func sample_score(sample: Dictionary, match_seconds: float) -> Dictionary:
	var target_score: float = TeamTunerField.number(sample.get("target_score", 0))
	var opponent_score: float = TeamTunerField.number(sample.get("opponent_score", 0))
	var target_shots: float = TeamTunerField.number(sample.get("target_shots", 0))
	var opponent_shots: float = TeamTunerField.number(sample.get("opponent_shots", 0))
	var fraction: float = clampf(TeamTunerField.number(sample.get("game_time", 0.0)) / match_seconds, 0.08, 1.0)
	var goal_difference: float = (target_score - opponent_score) / fraction
	var shot_difference: float = (target_shots - opponent_shots) / fraction
	var target_possession: float = TeamTunerField.number(sample.get("target_possession", 0.0))
	var possession_total: float = target_possession + TeamTunerField.number(sample.get("opponent_possession", 0.0))
	var possession_share: float = target_possession / possession_total if possession_total != 0.0 else 0.5
	var stamina_ratio: float = TeamTunerField.number(sample.get("stamina_ratio", 0.0))
	var active_ratio: float = TeamTunerField.number(sample.get("active_samples", 0)) / maxf(1.0, TeamTunerField.number(sample.get("total_samples", 0)))
	var action_diversity: int = TeamEditorNumber.as_int(sample.get("action_diversity", 0))
	var score: float = (
		goal_difference * 4.8
		+ shot_difference * 0.16
		+ (possession_share - 0.5) * 4.0
		+ stamina_ratio * 0.35
		+ mini(action_diversity, 12) * 0.018
		- absf(active_ratio - 0.68) * 0.25
	)
	if TeamEditorNumber.truthy(sample.get("bonus", false)):
		if target_score > opponent_score:
			score += 1.1
		elif target_score < opponent_score:
			score -= 0.8
		else:
			score += 0.15
	return {
		"score": score,
		"metrics": {
			"得点": target_score, "失点": opponent_score,
			"シュート": target_shots, "被シュート": opponent_shots,
			"支配率": possession_share * 100.0, "残スタミナ": stamina_ratio * 100.0,
			"行動種類": float(action_diversity), "活動率": active_ratio * 100.0,
			"進行率": fraction * 100.0,
		},
	}
