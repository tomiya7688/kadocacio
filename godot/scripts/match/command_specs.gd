# {
#   責務: [CommandSpecs: コマンド別の優先度と最低拘束秒の表を提供します]
#   フィールド: [SPECS: コマンド名から[優先度, 拘束秒]への表]
#   補足: [Pythonのplayer_commands.pyのCOMMAND_SPECSと同じ値です。表は参照fixtureとの照合で検査します]
# }
class_name CommandSpecs
extends RefCounted
## Command scheduling metadata ported from scripts/match/player_commands.py (#127).

const SPECS: Dictionary = {
	"IDLE": [0, 0.0],
	"HOLD_POSITION": [5, 0.12],
	"WALK": [5, 0.0],
	"DASH": [10, 0.0],
	"RETURN_POSITION": [15, 0.18],
	"SUPPORT": [20, 0.18],
	"TRIANGLE_SUPPORT": [21, 0.22],
	"LOSE_MARK": [23, 0.24],
	"CREATE_PASS_LANE": [22, 0.18],
	"OVERLAP": [24, 0.22],
	"DIAGONAL_RUN": [25, 0.26],
	"RUN_INTO_SPACE": [26, 0.24],
	"WAIT_IN_FRONT_OF_GOAL": [27, 0.28],
	"GUARD_GOAL": [25, 0.2],
	"MARK": [30, 0.2],
	"COVER": [32, 0.2],
	"DRIBBLE": [35, 0.2],
	"KEEP_BALL": [38, 0.24],
	"FOLLOW_BALL": [40, 0.16],
	"RECOVER_LOOSE_BALL": [42, 0.16],
	"RECEIVE_PASS": [45, 0.28],
	"PRESS": [48, 0.22],
	"INTERCEPT_PASS": [52, 0.3],
	"BLOCK_SHOT": [58, 0.32],
	"TACKLE": [60, 0.34],
	"SLIDE_TACKLE": [65, 0.44],
	"TRAP": [68, 0.34],
	"HEADER": [70, 0.42],
	"PASS": [72, 0.34],
	"THROUGH_PASS": [74, 0.36],
	"CROSS": [74, 0.38],
	"KICK": [75, 0.3],
	"CLEAR": [78, 0.38],
	"SHOOT": [82, 0.42],
	"PUNCH": [86, 0.42],
	"CATCH": [91, 0.46],
	"SAVE": [90, 0.46],
	"KEEPER_THROW": [88, 0.42],
	"KEEPER_PUNT": [89, 0.52],
	"THROW_IN": [92, 0.62],
	"GOAL_KICK": [93, 0.72],
	"CORNER_KICK": [94, 0.76],
	"FREE_KICK": [95, 0.72],
	"PENALTY_KICK": [96, 0.82],
	"STAGGER": [98, 0.42],
	"SKILL_AERIAL_HEADER": [83, 0.52],
	"SKILL_SLIDE_FINISH": [84, 0.48],
	"SKILL_ARC_CURVE": [85, 0.52],
	"SKILL_WOBBLE_BALL": [85, 0.52],
	"SKILL_CHANCE_SENSOR": [84, 0.46],
	"SKILL_MAGIC_PLACE_KICK": [97, 0.82],
	"SKILL_FORTRESS_BLOCK": [40, 0.8],
	"SKILL_SPIN_TURN": [76, 0.68],
	"SKILL_CLOSE_LOCK": [64, 0.7],
	"SKILL_VACANT_COVER": [44, 0.62],
	"SKILL_BACKLINE_HUNTER": [62, 0.82],
	"SKILL_PIVOT_KEEP": [63, 0.72],
	"SKILL_ONE_TOUCH_RELAY": [88, 0.38],
	"SKILL_CARRY_SHOT": [88, 0.48],
	"SKILL_UNBREAKABLE_HEART": [42, 0.55],
	"SKILL_OVERLOAD": [46, 0.72],
	"SKILL_RECOVERY_CHASE": [68, 0.6],
	"SKILL_TURNOVER_COUNTER": [75, 0.72],
	"SKILL_HEEL_REVERSE_TURN": [77, 0.68],
	"SKILL_STABLE_CORE": [99, 0.46],
	"SKILL_OVERHEAD_VOLLEY": [89, 0.78],
	"SKILL_HALFWAY_CANNON": [90, 0.68],
	"SKILL_TIGHT_TOUCH": [67, 0.72],
	"SKILL_SPRINT_CARRY": [67, 0.72],
	"SKILL_ENERGY_KEEP": [55, 0.7],
	"SKILL_COOLDOWN_REST": [43, 2.4],
	"SKILL_POWER_SLIDE": [91, 0.72],
	"SKILL_ONE_WAY_BLOCK": [69, 0.68],
	"SKILL_BLIND_FEED": [86, 0.46],
	"SKILL_SIGNAL_LINK": [79, 0.44],
	"SKILL_LAST_CHANCE_CANNON": [96, 0.76],
	"SKILL_SAVING_AURA": [99, 0.58],
	"SKILL_EARLY_READ_SAVE": [99, 0.82],
	"SKILL_CANNON_MIDDLE": [92, 0.68],
	"SKILL_DIRECT_VOLLEY": [93, 0.58],
	"SKILL_SET_AND_SHOOT": [91, 0.72],
	"SKILL_ILLUSION_STEP": [78, 0.68],
	"SKILL_RELENTLESS_PRESS": [82, 0.72],
	"SKILL_FUTURE_READ": [97, 0.82],
	"SKILL_SWEEPER_KEEPER": [72, 1.2],
}


# {
#   責務: [priority: コマンドの優先度を返します]
#   処理: [1: 表を引く]
#   引数: [command: コマンド名]
#   戻り値: [int: 優先度。未登録は0]
# }
static func priority(command: String) -> int:
	return ((SPECS.get(command, [0, 0.0]) as Array)[0]) as int


# {
#   責務: [commitment: コマンドの最低拘束秒を返します]
#   処理: [1: 表を引く]
#   引数: [command: コマンド名]
#   戻り値: [float: 拘束秒。未登録は0]
# }
static func commitment(command: String) -> float:
	return ((SPECS.get(command, [0, 0.0]) as Array)[1]) as float
