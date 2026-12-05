# {
#   責務: [KickOutcomeRules: キック出力・パスの結果分類・シュートの結果分類を提供します]
#   フィールド: [PASS_*とSHOT_*: 結果名]
#   補足: [Pythonのmatch_engine.pyのkick_power_output・choose_pass_outcome・choose_shot_outcomeと同じ式と乱数消費順です。弾道の計算（解放側）は含みません]
# }
class_name KickOutcomeRules
extends RefCounted
## Kick result classification ported from scripts/match/match_engine.py (#127).

const PASS_CLEAN: String = "CLEAN"
const PASS_WRONG_DIRECTION: String = "WRONG_DIRECTION"
const PASS_DANGEROUS_LANE: String = "DANGEROUS_LANE"
const PASS_OVERHIT: String = "OVERHIT"
const PASS_UNDERHIT: String = "UNDERHIT"
const SHOT_ON_TARGET: String = "ON_TARGET"
const SHOT_WIDE: String = "WIDE"
const SHOT_POST: String = "POST"
const SHOT_KEEPER_FRIENDLY: String = "KEEPER_FRIENDLY"
const SHOT_OVER: String = "OVER"


# {
#   責務: [kick_power_output: 正規化したキック力から抑えた物理出力を返します]
#   処理: [1: 0..1へ丸め; 2: 1.35乗で曲げて線形に写す]
#   引数: [normalized_power: キック力]
#   戻り値: [float: 0.06..0.94の出力]
# }
static func kick_power_output(normalized_power: float) -> float:
	return 0.06 + pow(clampf(normalized_power, 0.0, 1.0), 1.35) * 0.88


# {
#   責務: [pass_mistake_chance: パスがミスになる確率を返します]
#   処理: [1: 精度と成功倍率から実行力を求め; 2: 下がるほど増える式で0.008..0.72へ丸める]
#   引数: [pass_accuracy: パス精度の実効値; success_factor: 技術成功倍率; error_factor: ミス誤差倍率]
#   戻り値: [float: ミス確率]
# }
static func pass_mistake_chance(pass_accuracy: float, success_factor: float, error_factor: float) -> float:
	var execution: float = clampf(pass_accuracy * success_factor, 0.0, 1.0)
	return clampf(0.012 + pow(1.0 - execution, 1.55) * 0.62 * error_factor, 0.008, 0.72)


# {
#   責務: [choose_pass_outcome: パスの結果を抽選します]
#   処理: [1: ミス確率で成否を判定; 2: ミスなら種類を0.27/0.51/0.76の境で選ぶ]
#   引数: [player: 蹴る選手; pass_accuracy: パス精度の実効値; rng: 試合専用乱数]
#   戻り値: [String: PASS_*のいずれか]
#   副作用: [乱数を1回、ミス時はさらに1回消費します]
# }
static func choose_pass_outcome(player: PlayerState, pass_accuracy: float, rng: Object) -> String:
	var chance: float = pass_mistake_chance(pass_accuracy, PlayerBodySystem.technique_success_factor(player), PlayerBodySystem.mistake_error_factor(player))
	if (rng.call("random") as float) >= chance:
		return PASS_CLEAN
	var roll: float = rng.call("random") as float
	if roll < 0.27:
		return PASS_WRONG_DIRECTION
	if roll < 0.51:
		return PASS_DANGEROUS_LANE
	if roll < 0.76:
		return PASS_OVERHIT
	return PASS_UNDERHIT


# {
#   責務: [choose_shot_outcome: シュートの結果を抽選します]
#   処理: [1: 精度・技術・判断力から実行力を求め; 2: 距離でミス確率を上げ; 3: ポスト→枠内→ミスの種類の順に判定]
#   引数: [player: 蹴る選手; shot_accuracy: シュート精度の実効値; shooting: シュート技術の実効値; distance_to_goal: ゴールまでの距離; rng: 試合専用乱数]
#   戻り値: [String: SHOT_*のいずれか]
#   副作用: [乱数を1回、枠外ならさらに1回消費します]
# }
static func choose_shot_outcome(player: PlayerState, shot_accuracy: float, shooting: float, distance_to_goal: float, rng: Object) -> String:
	var execution: float = clampf(shot_accuracy * 0.72 + shooting * 0.18 + PlayerBodySystem.effective_intelligence(player) * 0.10, 0.0, 1.0)
	var distance_pressure: float = clampf((distance_to_goal - 120.0) / 680.0, 0.0, 1.0)
	var post_chance: float = clampf(0.022 + (1.0 - execution) * 0.055 + shooting * 0.012, 0.025, 0.095)
	var miss_chance: float = clampf(0.028 + (1.0 - execution) * (0.34 + distance_pressure * 0.24) * PlayerBodySystem.mistake_error_factor(player), 0.025, 0.68)
	var roll: float = rng.call("random") as float
	if roll < post_chance:
		return SHOT_POST
	if roll >= post_chance + miss_chance:
		return SHOT_ON_TARGET
	var miss_roll: float = rng.call("random") as float
	if miss_roll < 0.33:
		return SHOT_WIDE
	if miss_roll < 0.70:
		return SHOT_KEEPER_FRIENDLY
	return SHOT_OVER
