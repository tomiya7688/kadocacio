# {
#   責務: [PhysicalRules: 会場補正・接触の強さ・反則確率・カード・弾き飛ばし量の純粋な計算を提供します]
#   補足: [Pythonのphysical_system.pyと同じ式と乱数消費順です。タックルでない接触の連続ノックバック抑止は呼出側の接触システムが担当します]
# }
class_name PhysicalRules
extends RefCounted
## Pure contact formulas ported from scripts/match/physical_system.py (#126).


# {
#   責務: [venue_ability_factor: 会場役割に応じた能力倍率を返します]
#   処理: [1: HOMEは固定の加点; 2: AWAYはメンタルで緩和; 3: それ以外は等倍]
#   引数: [venue_role: HOME/AWAY/NEUTRAL; mental: 正規化したメンタル]
#   戻り値: [float: 能力倍率]
# }
static func venue_ability_factor(venue_role: String, mental: float) -> float:
	if venue_role == "HOME":
		return 1.03
	if venue_role == "AWAY":
		return 0.86 + clampf(mental, 0.0, 1.0) * 0.14
	return 1.0


# {
#   責務: [collision_strength: 肩での競り合いの強さを点数化します]
#   処理: [1: 身体能力を重み付け合成; 2: 速度を勢いへ換算; 3: 基準点に足す]
#   引数: [collision_physical: 接触の強さ; physical_play_quality: 身体プレーの質; movement_speed: 移動速度; dribble_physical: ドリブル時の強さ]
#   戻り値: [float: 競り合い点]
# }
static func collision_strength(collision_physical: float, physical_play_quality: float, movement_speed: float, dribble_physical: float = 0.0) -> float:
	var physical: float = collision_physical * 0.62 + physical_play_quality * 0.28 + dribble_physical * 0.10
	var momentum: float = minf(1.0, maxf(0.0, movement_speed) / 210.0)
	return 0.18 + physical * 1.32 + momentum * (0.18 + physical_play_quality * 0.22)


# {
#   責務: [dribble_protection: ドリブルのボール保護度を返します]
#   処理: [1: 両方を0..1へ丸め; 2: 0.70と0.30で合成]
#   引数: [dribble_physical: ドリブルの身体能力; physical_play_quality: 身体プレーの質]
#   戻り値: [float: 保護度]
# }
static func dribble_protection(dribble_physical: float, physical_play_quality: float) -> float:
	return clampf(dribble_physical, 0.0, 1.0) * 0.70 + clampf(physical_play_quality, 0.0, 1.0) * 0.30


# {
#   責務: [foul_chance: 一回の接触が反則と判定される確率を返します]
#   処理: [1: 危険度から基礎確率を求め; 2: 安全意識と身体質で補正; 3: 0.015..0.64へ丸める]
#   引数: [safe_play: 安全なプレー; dangerousness: 危険度; physical_play_quality: 身体プレーの質]
#   戻り値: [float: 反則確率]
# }
static func foul_chance(safe_play: float, dangerousness: float, physical_play_quality: float) -> float:
	var safe: float = clampf(safe_play, 0.0, 1.0)
	var chance: float = 0.05 + clampf(dangerousness, 0.0, 1.5) * 0.34
	chance *= 1.24 - safe * 0.84
	chance *= 1.12 - clampf(physical_play_quality, 0.0, 1.0) * 0.32
	return maxf(0.015, minf(0.64, chance))


# {
#   責務: [choose_card: 反則後のカード種別を抽選します]
#   処理: [1: 赤と黄の確率を求め; 2: 一つの乱数で判定]
#   引数: [safe_play: 安全なプレー; dangerousness: 危険度; rng: 試合専用乱数]
#   戻り値: [String: 空文字・YELLOW・RED]
#   副作用: [乱数を1回(random)消費します]
# }
static func choose_card(safe_play: float, dangerousness: float, rng: Object) -> String:
	var safe: float = clampf(safe_play, 0.0, 1.0)
	var danger: float = clampf(dangerousness, 0.0, 1.5)
	var red_chance: float = maxf(0.0, danger - 0.82) * (0.13 - safe * 0.08)
	var yellow_chance: float = (0.13 + danger * 0.36) * (1.0 - safe * 0.58)
	var roll: float = rng.call("random") as float
	if roll < red_chance:
		return "RED"
	if roll < red_chance + yellow_chance:
		return "YELLOW"
	return ""


# {
#   責務: [collision_knockback: 競り負けた側の弾き飛ばし距離を返します]
#   処理: [1: 勝敗の点数比と相対速度から求め; 2: 4..30へ丸める]
#   引数: [winner_score: 勝者点; loser_score: 敗者点; relative_speed: 相対速度]
#   戻り値: [float: 弾き飛ばし量]
# }
static func collision_knockback(winner_score: float, loser_score: float, relative_speed: float) -> float:
	var ratio: float = winner_score / maxf(0.15, loser_score)
	var speed_factor: float = minf(1.0, maxf(0.0, relative_speed) / 230.0)
	return maxf(4.0, minf(30.0, 5.0 + sqrt(ratio) * 8.0 + speed_factor * 12.0))
