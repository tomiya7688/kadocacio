# {
#   責務: [StaminaRules: コマンド別のスタミナ消費・回復・疲労倍率の純粋な計算を提供します]
#   フィールド: [MOVEMENT_DRAIN_PER_SECONDとACTION_DRAIN_PER_SECOND: 毎秒消費; ACTION_STAMINA_COSTS: 一回消費; RECOVERY_ACTIONS: 回復する行動; FATIGUE_POINTS: 残量比と性能倍率の折れ線]
#   補足: [Pythonのstamina_system.pyと同じ値です。インテリジェンスは疲労で下げません。表は参照fixtureとの照合で検査します]
# }
class_name StaminaRules
extends RefCounted
## Pure stamina formulas ported from scripts/match/stamina_system.py (#126).

const FATIGUE_POINTS: Array = [[0.0, 0.32], [1.0 / 6.0, 0.68], [0.25, 0.82], [1.0 / 3.0, 0.92], [0.5, 1.0], [1.0, 1.0]]
const MOVEMENT_DRAIN_PER_SECOND: Dictionary = {
	"DASH": 0.62,
}
const ACTION_DRAIN_PER_SECOND: Dictionary = {
	"DRIBBLE": 0.32,
	"KEEP_BALL": 0.16,
	"FOLLOW_BALL": 0.18,
	"RECOVER_LOOSE_BALL": 0.14,
	"RECEIVE_PASS": 0.14,
	"PRESS": 0.3,
	"INTERCEPT_PASS": 0.16,
	"CREATE_PASS_LANE": 0.07,
	"OVERLAP": 0.22,
	"TRIANGLE_SUPPORT": 0.08,
	"LOSE_MARK": 0.18,
	"DIAGONAL_RUN": 0.24,
	"RUN_INTO_SPACE": 0.22,
	"SKILL_SPRINT_CARRY": 0.62,
	"SKILL_TIGHT_TOUCH": 0.36,
	"SKILL_RECOVERY_CHASE": 0.46,
	"SKILL_ENERGY_KEEP": 0.32,
	"SKILL_ILLUSION_STEP": 0.34,
	"SKILL_RELENTLESS_PRESS": 0.58,
	"SKILL_SWEEPER_KEEPER": 0.24,
}
const ACTION_STAMINA_COSTS: Dictionary = {
	"PASS": 1.2,
	"THROUGH_PASS": 1.5,
	"CROSS": 1.6,
	"SHOOT": 2.2,
	"CLEAR": 1.8,
	"SLIDE_TACKLE": 5.5,
	"TACKLE": 1.4,
	"HEADER": 3.4,
	"TRAP": 0.5,
	"BLOCK_SHOT": 1.2,
	"SAVE": 2.0,
	"CATCH": 1.8,
	"PUNCH": 2.4,
	"KEEPER_THROW": 0.8,
	"KEEPER_PUNT": 1.6,
	"SKILL_FORTRESS_BLOCK": 0.4,
	"SKILL_SPIN_TURN": 1.4,
	"SKILL_CLOSE_LOCK": 0.8,
	"SKILL_VACANT_COVER": 1.1,
	"SKILL_BACKLINE_HUNTER": 2.4,
	"SKILL_PIVOT_KEEP": 1.2,
	"SKILL_ONE_TOUCH_RELAY": 1.5,
	"SKILL_CARRY_SHOT": 3.2,
	"SKILL_UNBREAKABLE_HEART": 1.6,
	"SKILL_OVERLOAD": 1.4,
	"SKILL_RECOVERY_CHASE": 2.6,
	"SKILL_TURNOVER_COUNTER": 3.8,
	"SKILL_HEEL_REVERSE_TURN": 1.8,
	"SKILL_STABLE_CORE": 2.8,
	"SKILL_OVERHEAD_VOLLEY": 5.2,
	"SKILL_HALFWAY_CANNON": 4.8,
	"SKILL_TIGHT_TOUCH": 1.9,
	"SKILL_SPRINT_CARRY": 3.1,
	"SKILL_ENERGY_KEEP": 1.5,
	"SKILL_COOLDOWN_REST": 0.2,
	"SKILL_POWER_SLIDE": 5.8,
	"SKILL_ONE_WAY_BLOCK": 1.5,
	"SKILL_BLIND_FEED": 1.4,
	"SKILL_SIGNAL_LINK": 0.8,
	"SKILL_LAST_CHANCE_CANNON": 5.2,
	"SKILL_SAVING_AURA": 3.2,
	"SKILL_EARLY_READ_SAVE": 4.2,
	"SKILL_CANNON_MIDDLE": 4.0,
	"SKILL_DIRECT_VOLLEY": 3.6,
	"SKILL_SET_AND_SHOOT": 3.2,
	"SKILL_ILLUSION_STEP": 2.0,
	"SKILL_RELENTLESS_PRESS": 3.2,
	"SKILL_FUTURE_READ": 2.8,
	"SKILL_SWEEPER_KEEPER": 2.4,
}
const RECOVERY_ACTIONS: Array = ["COVER", "GUARD_GOAL", "HOLD_POSITION", "IDLE", "MARK", "RETURN_POSITION", "SKILL_COOLDOWN_REST", "SUPPORT", "TRIANGLE_SUPPORT", "WAIT_IN_FRONT_OF_GOAL"]


# {
#   責務: [capacity: 最大スタミナ能力から容量を返します]
#   処理: [1: 能力を0..1へ丸める; 2: 基準と幅から線形に求める]
#   引数: [ability: 正規化したMaxStamina]
#   戻り値: [float: スタミナ容量]
# }
static func capacity(ability: float) -> float:
	return 70.0 + clampf(ability, 0.0, 1.0) * 130.0


# {
#   責務: [recovery_rate: 回復力から毎秒の回復量を返します]
#   処理: [1: 能力を0..1へ丸める; 2: 線形に求める]
#   引数: [ability: 正規化した回復能力]
#   戻り値: [float: 毎秒回復量]
# }
static func recovery_rate(ability: float) -> float:
	return 0.06 + clampf(ability, 0.0, 1.0) * 0.18


# {
#   責務: [command_drain: 行動と移動コマンドの毎秒消費を合算します]
#   処理: [1: 移動側と行動側の表を引き; 2: 未登録は0として足す]
#   引数: [action: 行動コマンド名; movement: 移動コマンド名]
#   戻り値: [float: 毎秒消費量]
# }
static func command_drain(action: String, movement: String) -> float:
	return (MOVEMENT_DRAIN_PER_SECOND.get(movement, 0.0) as float) + (ACTION_DRAIN_PER_SECOND.get(action, 0.0) as float)


# {
#   責務: [command_cost: 実行一回あたりの消費量を返します]
#   処理: [1: 表を引く]
#   引数: [command: コマンド名]
#   戻り値: [float: 一回消費。未登録は0]
# }
static func command_cost(command: String) -> float:
	return ACTION_STAMINA_COSTS.get(command, 0.0) as float


# {
#   責務: [base_fatigue_multiplier: 残量比から疲労前の性能倍率を折れ線補間します]
#   処理: [1: 比を0..1へ丸める; 2: 該当区間を線形補間する]
#   引数: [stamina_ratio: 残量/容量]
#   戻り値: [float: 0.32..1.0の倍率]
# }
static func base_fatigue_multiplier(stamina_ratio: float) -> float:
	var ratio: float = clampf(stamina_ratio, 0.0, 1.0)
	for index: int in range(1, FATIGUE_POINTS.size()):
		var low: Array = FATIGUE_POINTS[index - 1] as Array
		var high: Array = FATIGUE_POINTS[index] as Array
		if ratio <= (high[0] as float):
			var span: float = maxf(0.0001, (high[0] as float) - (low[0] as float))
			return (low[1] as float) + ((high[1] as float) - (low[1] as float)) * ((ratio - (low[0] as float)) / span)
	return 1.0


# {
#   責務: [fatigue_multiplier: 疲労耐性を加味した性能倍率を返します]
#   処理: [1: 基本倍率を求め; 2: 耐性で低下幅を縮める]
#   引数: [stamina_ratio: 残量比; resistance: 疲労耐性]
#   戻り値: [float: 性能倍率]
# }
static func fatigue_multiplier(stamina_ratio: float, resistance: float) -> float:
	var base: float = base_fatigue_multiplier(stamina_ratio)
	return 1.0 - (1.0 - base) * (1.0 - clampf(resistance, 0.0, 1.0) * 0.65)


# {
#   責務: [fatigue_error_multiplier: 疲労による誤差の拡大倍率を返します]
#   処理: [1: 性能倍率から低下分を求め; 2: 1.8倍して加える]
#   引数: [stamina_ratio: 残量比; resistance: 疲労耐性]
#   戻り値: [float: 1.0以上の誤差倍率]
# }
static func fatigue_error_multiplier(stamina_ratio: float, resistance: float) -> float:
	return 1.0 + (1.0 - fatigue_multiplier(stamina_ratio, resistance)) * 1.8
