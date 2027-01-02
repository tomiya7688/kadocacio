# {
#   責務: [RewardContext: 課題の報酬を決める時の条件（公式戦か練習試合か、両チームの強さ、乱数の基になる値、季と週）を保持します]
#   フィールド: [is_official: 公式戦ならtrue（練習試合はfalse）; own_team_strength: 自クラブの強さ（正の数）; opponent_strength: 相手の強さ; campaign_seed: キャンペーンの乱数の基になる値; season: 季（1開始）; week_index: 季の中の週（0開始）]
#   補足: [強さの比で報酬の数とレア度の出やすさを変えます。強さが0以下の時は同格として扱います]
# }
class_name RewardContext
extends RefCounted

var is_official: bool = true
var own_team_strength: float = 1.0
var opponent_strength: float = 1.0
var campaign_seed: int = 0
var season: int = 1
var week_index: int = 0
# 課題の取得数に掛ける倍率（既定1.0。練習試合の報酬の倍率を入れます）
var reward_multiplier: float = 1.0


# {
#   責務: [_init: 報酬の条件を一度に受け取って保持します]
#   処理: [1: 各引数を同名のフィールドへ写す]
#   引数: [official: 公式戦ならtrue; own_strength: 自クラブの強さ; opponent_strength_value: 相手の強さ; seed_value: 乱数の基になる値; season_value: 季（1開始）; week: 季の中の週（0開始）]
#   戻り値: [void: 条件を保持します]
# }
func _init(official: bool, own_strength: float, opponent_strength_value: float, seed_value: int, season_value: int, week: int) -> void:
	is_official = official
	own_team_strength = own_strength
	opponent_strength = opponent_strength_value
	campaign_seed = seed_value
	season = season_value
	week_index = week
