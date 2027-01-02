# {
#   責務: [GrowthContext: 週の自主練と衰えの計算に渡す、週の入力（乱数の基になる値・季・週・今週の特訓の有無）を保持します]
#   フィールド: [campaign_seed: キャンペーンの乱数の基になる値; season: 季（1開始）; week_index: 季の中の週（0開始）; trained_this_week: 今週この選手を特訓したか（活動として数える）]
#   補足: [同じ入力なら同じ結果になるため、保存の前後や読み直しの前後で結果が変わりません]
# }
class_name GrowthContext
extends RefCounted

var campaign_seed: int = 0
var season: int = 1
var week_index: int = 0
var trained_this_week: bool = false


# {
#   責務: [_init: 週の入力を受け取って保持します]
#   処理: [1: 乱数の基になる値・季・週・特訓の有無を保持する]
#   引数: [seed_value: キャンペーンの乱数の基になる値; season_value: 季（1開始）; week: 季の中の週（0開始）; trained: 今週この選手を特訓したか]
#   戻り値: [void: 入力を作ります]
# }
func _init(seed_value: int = 0, season_value: int = 1, week: int = 0, trained: bool = false) -> void:
	campaign_seed = seed_value
	season = season_value
	week_index = week
	trained_this_week = trained
