# {
#   責務: [TrapRules: トラップの成功率・受ける面（型）の選択・型ごとの触れ方向を計算します]
#   補足: [Pythonのscripts/match/technique_system.pyのtrap_success_chance・choose_trap_style・trap_touch_offsetと同じ式・同じ乱数消費順です。型の名前はPythonのTrapStyleの値（日本語）です]
# }
class_name TrapRules
extends RefCounted
## Trap rules ported from scripts/match/technique_system.py (#128).

const RIGHT_FOOT: String = "右足トラップ"
const LEFT_FOOT: String = "左足トラップ"
const RIGHT_KNEE: String = "右膝トラップ"
const LEFT_KNEE: String = "左膝トラップ"
const CHEST: String = "胸トラップ"


# {
#   責務: [choose_trap_style: ボールの高さと横速度から受ける面（型）を選びます]
#   処理: [1: 横速度が0以上なら右側を好む; 2: 乱数を1回消費して0.18未満なら左右を反転; 3: 高さで足・膝・胸を決める]
#   引数: [height: ボールの高さ; lateral_velocity: ボールの縦方向（y）の速度; rng: 試合専用乱数]
#   戻り値: [String: 型の名前]
#   副作用: [乱数を1回（random）消費します]
# }
static func choose_trap_style(height: float, lateral_velocity: float, rng: Object) -> String:
	var prefer_right: bool = lateral_velocity >= 0.0
	if (rng.call("random") as float) < 0.18:
		prefer_right = not prefer_right
	if height <= 19.0:
		return RIGHT_FOOT if prefer_right else LEFT_FOOT
	if height <= 47.0:
		return RIGHT_KNEE if prefer_right else LEFT_KNEE
	return CHEST


# {
#   責務: [trap_touch_offset: 型ごとにボールが落ち着く位置のずれを返します]
#   処理: [1: 足・膝は攻撃方向へ10か16、縦へ±6か±4; 2: 胸は攻撃方向へ6、縦は横速度の向きで±2.5]
#   引数: [style: 型の名前; attack_direction: 攻撃方向（1か-1）; lateral_velocity: ボールの縦方向（y）の速度]
#   戻り値: [Array: [x, y]のずれ]
# }
static func trap_touch_offset(style: String, attack_direction: int, lateral_velocity: float) -> Array:
	var direction: float = float(attack_direction)
	match style:
		RIGHT_FOOT:
			return [direction * 10.0, 6.0]
		LEFT_FOOT:
			return [direction * 10.0, -6.0]
		RIGHT_KNEE:
			return [direction * 16.0, 4.0]
		LEFT_KNEE:
			return [direction * 16.0, -4.0]
	return [direction * 6.0, 2.5 if lateral_velocity >= 0.0 else -2.5]


# {
#   責務: [trap_success_chance: トラップ・インターセプト・ブロックの成功確率を返します]
#   処理: [1: 能力を0..1へ丸める; 2: 通常は0.47+トラップ能力*0.43、インターセプト能力があれば0.20+トラップ*0.35+インターセプト*0.36; 3: 球速と高さの罰則を引き; 4: ミス回避の倍率と疲労倍率を掛けて0.06〜0.97へ丸める]
#   引数: [trap_ability: トラップ実効能力; mistake_ability: ミス回避実効能力; fatigue_factor: 疲労倍率; incoming_speed: 球速; ball_height: ボールの高さ; interception_ability: インターセプト実効能力（負なら無し）]
#   戻り値: [float: 成功確率]
# }
static func trap_success_chance(trap_ability: float, mistake_ability: float, fatigue_factor: float, incoming_speed: float,
		ball_height: float, interception_ability: float = -1.0) -> float:
	var trap: float = clampf(trap_ability, 0.0, 1.0)
	var mistake: float = clampf(mistake_ability, 0.0, 1.0)
	var base: float
	if interception_ability < 0.0:
		base = 0.47 + trap * 0.43
	else:
		base = 0.20 + trap * 0.35 + clampf(interception_ability, 0.0, 1.0) * 0.36
	var speed_penalty: float = clampf((incoming_speed - 150.0) / 760.0, 0.0, 0.43)
	var height_penalty: float = clampf((ball_height - 58.0) / 500.0, 0.0, 0.10)
	var chance: float = (base - speed_penalty - height_penalty) * (0.80 + mistake * 0.32)
	return maxf(0.06, minf(0.97, chance * maxf(0.32, fatigue_factor)))
