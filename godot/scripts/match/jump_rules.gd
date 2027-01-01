# {
#   責務: [JumpRules: ジャンプ高・所要時間・予測誤差・ヘディング速度の純粋な計算を提供します]
#   補足: [Pythonのjump_system.pyと同じ式と乱数消費順です。乱数は呼出側が渡す試合専用ストリームだけを使います]
# }
class_name JumpRules
extends RefCounted
## Pure jump/heading formulas ported from scripts/match/jump_system.py (#126).


# {
#   責務: [maximum_height: JumpHeight能力から最大の体の持ち上げ量を返します]
#   処理: [1: 能力を0..1へ丸め; 2: 線形に求める]
#   引数: [ability: 正規化したJumpHeight]
#   戻り値: [float: ワールド単位の最大高]
# }
static func maximum_height(ability: float) -> float:
	return 18.0 + clampf(ability, 0.0, 1.0) * 74.0


# {
#   責務: [apex_time: JumpSpeed能力から頂点までの秒数を返します]
#   処理: [1: 能力を0..1へ丸め; 2: 線形に求める]
#   引数: [ability: 正規化したJumpSpeed]
#   戻り値: [float: 頂点到達秒]
# }
static func apex_time(ability: float) -> float:
	return 0.64 - clampf(ability, 0.0, 1.0) * 0.40


# {
#   責務: [prediction_quality: 判断力と読みの技術から予測の質を返します]
#   処理: [1: 両方を0..1へ丸め; 2: 0.64と0.36で合成]
#   引数: [judgment: 判断力; reading_technique: 読み]
#   戻り値: [float: 予測品質]
# }
static func prediction_quality(judgment: float, reading_technique: float) -> float:
	return clampf(judgment, 0.0, 1.0) * 0.64 + clampf(reading_technique, 0.0, 1.0) * 0.36


# {
#   責務: [prediction_error_scales: 予測品質から位置とタイミングの誤差幅を返します]
#   処理: [1: 質を0..1へ丸め; 2: 残りに誤差係数を掛けて二つの幅を求める]
#   引数: [quality: 予測品質; mistake_error: ミス係数]
#   戻り値: [Array: [位置誤差幅, 小さい側の誤差幅]]
# }
static func prediction_error_scales(quality: float, mistake_error: float) -> Array:
	var remaining: float = 1.0 - clampf(quality, 0.0, 1.0)
	return [8.0 + remaining * 58.0 * mistake_error, 4.0 + remaining * 31.0 * mistake_error]


# {
#   責務: [execute_plan: 狙った高さに実行誤差を加えた頂点と上昇時間を返します]
#   処理: [1: 狙いを7から最大高へ丸め; 2: 高さ誤差を正規乱数で加え; 3: 時間誤差を加えて範囲へ丸める]
#   引数: [desired_height: 狙い高; height_ability: JumpHeight; accuracy_ability: JumpAccuracy; speed_ability: JumpSpeed; mistake_error: ミス係数; rng: 試合専用乱数]
#   戻り値: [Array: [実際の頂点, 上昇時間]]
#   副作用: [乱数を2回(gauss)消費します]
# }
static func execute_plan(desired_height: float, height_ability: float, accuracy_ability: float, speed_ability: float, mistake_error: float, rng: Object) -> Array:
	var maximum: float = (18.0 + clampf(float(height_ability), 0.0, 1.0) * 74.0)  # 展開: maximum_height
	var desired: float = maxf(7.0, minf(maximum, desired_height))
	var accuracy: float = clampf(accuracy_ability, 0.0, 1.0)
	var height_sigma: float = (1.0 - accuracy) * (5.0 + desired * 0.24) * mistake_error
	var actual_height: float = maxf(5.0, minf(maximum, desired + (rng.call("gauss", 0.0, height_sigma) as float)))
	var timing_sigma: float = (1.0 - accuracy) * 0.12 * mistake_error
	var actual_time: float = (0.64 - clampf(float(speed_ability), 0.0, 1.0) * 0.40) * maxf(0.76, minf(1.28, 1.0 + (rng.call("gauss", 0.0, timing_sigma) as float)))  # 展開: apex_time
	return [actual_height, actual_time]


# {
#   責務: [heading_ball_speed: ヘディングで出るボール速度を返します]
#   処理: [1: 狙い距離から理想の強さを求め; 2: 判断力で理想と乱数の強さを混ぜる; 3: 能力で速度へ換算]
#   引数: [power_ability: ヘディング強さ; judgment_ability: 判断力; desired_distance: 狙い距離; rng: 試合専用乱数]
#   戻り値: [float: ボール速度]
#   副作用: [乱数を1回(uniform)消費します]
# }
static func heading_ball_speed(power_ability: float, judgment_ability: float, desired_distance: float, rng: Object) -> float:
	var power: float = clampf(power_ability, 0.0, 1.0)
	var judgment: float = clampf(judgment_ability, 0.0, 1.0)
	var ideal_force: float = maxf(0.36, minf(1.0, desired_distance / 330.0))
	var chosen_force: float = ideal_force * judgment + (rng.call("uniform", 0.34, 1.0) as float) * (1.0 - judgment)
	return 132.0 + power * (92.0 + chosen_force * 122.0)


# {
#   責務: [heading_error_sigma: ヘディングの方向誤差の標準偏差を返します]
#   処理: [1: 精度を0..1へ丸め; 2: 距離と精度とミス係数で求める]
#   引数: [accuracy_ability: 精度; distance: 距離; mistake_error: ミス係数]
#   戻り値: [float: 標準偏差]
# }
static func heading_error_sigma(accuracy_ability: float, distance: float, mistake_error: float) -> float:
	return (7.0 + distance * 0.065) * (1.18 - clampf(accuracy_ability, 0.0, 1.0) * 0.96) * mistake_error
