# {
#   責務: [PlayerBodySystem: 選手のスタミナ消費・疲労倍率・ジャンプ・弾き飛ばし・タイマー更新を行います]
#   フィールド: [インスタンス状態なし。距離・時間の定数とタイマー名を共有し、選手の状態はPlayerStateに保持する]
#   補足: [Pythonのplayer.pyの該当部分と同じ式と順序です。インテリジェンスは疲労で下げません。通常接触では弾き飛ばしを起動せず、呼出側がタックル時だけstart_knockbackを呼びます。スキル系タイマーとキック動作は未移行です]
# }
class_name PlayerBodySystem
extends RefCounted
## Stamina, fatigue, jump and knockback rules ported from scripts/match/player.py (#126).

const KNOCKBACK_SECONDS: float = 0.42
const FALL_SECONDS: float = 0.68
const EMERGENCY_DASH_ACTIONS: Array = ["RECEIVE_PASS", "BLOCK_SHOT", "SAVE", "SKILL_EARLY_READ_SAVE", "SKILL_RELENTLESS_PRESS"]
const DYNAMO_ACTIONS: Array = ["DRIBBLE", "KEEP_BALL", "SKILL_SPRINT_CARRY", "SKILL_TIGHT_TOUCH"]
# スライディングを開始できる距離の帯（Pythonのsettings.pyと同じ値。立ちタックルの届く距離より外から始められます）。
const SLIDE_VISUAL_SCALE: float = 0.72
const STANDING_TACKLE_REACH: float = 17.0 * SLIDE_VISUAL_SCALE
const SLIDE_TACKLE_REACH: float = 23.0 * SLIDE_VISUAL_SCALE
const SLIDE_START_MIN_DISTANCE: float = 28.0 * SLIDE_VISUAL_SCALE
const SLIDE_START_MAX_DISTANCE: float = 72.0 * SLIDE_VISUAL_SCALE


# スキル効果の残り秒を持つ身体状態の項目名（刻みごとに減らします）。
const SKILL_TIMERS: Array[String] = ["roulette_timer", "cruyff_timer", "razor_dribble_timer", "high_speed_dribble_timer", "post_play_timer",
		"shadow_striker_timer", "chasing_timer", "one_side_cut_timer", "tricky_feint_timer", "demon_press_timer", "simulation_timer",
		"one_trap_shot_timer", "super_save_timer", "keeper_attack_timer", "combination_timer"]


# {
#   責務: [stat: 正規化能力を名前で取り出します]
#   処理: [1: 定義の正規化能力を返す]
#   引数: [player: 選手状態; key: 能力キー]
#   戻り値: [float: 0..1の能力]
# }
static func stat(player: PlayerState, key: String) -> float:
	return player.definition.normalized_stats[key] as float


# {
#   責務: [behavior: 行動傾向（サポート・ラン等）の合成値を返します]
#   処理: [1: 選手の定義が前回と違えば傾向のキャッシュを捨てる; 2: キャッシュにあればその値を返す; 3: 明示能力を0..1へ丸め、選手タイプの傾向を加重して混ぜ（能力0.62・タイプ0.38）、キャッシュへ保存する]
#   引数: [player: 選手状態; behavior_name: 傾向名（support・run_into_spaceなど契約のstyle_fields）]
#   戻り値: [float: 0..1の傾向。Pythonのcombined_preferenceと同じ]
#   副作用: [選手のbehavior_cacheを更新します]
#   補足: [能力と選手タイプは試合中に変わらないため、定義が同じ間は同じ値です]
# }
static func behavior(player: PlayerState, behavior_name: String) -> float:
	if player._behavior_cache_definition != player.definition:
		player._behavior_cache.clear()
		player._behavior_cache_definition = player.definition
	if player._behavior_cache.has(behavior_name):
		return player._behavior_cache[behavior_name] as float
	var contract: Dictionary = TeamContract.values()
	var key: String = (contract["style_fields"] as Dictionary)[behavior_name] as String
	var preference: float = (((contract["type_preferences"] as Dictionary)[player.definition.player_type] as Dictionary)[behavior_name]) as float
	var value: float = clampf(clampf((player.definition.normalized_stats[key] as float), 0.0, 1.0) * 0.62 + preference * 0.38, 0.0, 1.0)  # 展開: stat
	player._behavior_cache[behavior_name] = value
	return value


# {
#   責務: [stamina_ratio: 現在のスタミナ残量比を返します]
#   処理: [1: 容量が正なら割る]
#   引数: [player: 選手状態]
#   戻り値: [float: 残量/容量。容量0なら0]
# }
static func stamina_ratio(player: PlayerState) -> float:
	return player.stamina / player.stamina_max if player.stamina_max > 0.0 else 0.0


# {
#   責務: [fatigue_factor: 疲労耐性を加味した性能倍率を返します]
#   処理: [1: 残量比と耐性から倍率を求める]
#   引数: [player: 選手状態]
#   戻り値: [float: 性能倍率]
# }
static func fatigue_factor(player: PlayerState) -> float:
	# 入力（スタミナ・最大値・耐性）が前回と同じなら前の結果を返す。式は StaminaRules.fatigue_multiplier の展開と同じ。
	var ratio_in: float = player.stamina
	var max_in: float = player.stamina_max
	var res: float = player.definition.normalized_stats["FatigueResistance"] as float
	if player._fatigue_key_valid and ratio_in == player._fatigue_key_stamina and max_in == player._fatigue_key_max and res == player._fatigue_key_res:
		return player._fatigue_value
	var value: float = StaminaRules.fatigue_multiplier((ratio_in / max_in if max_in > 0.0 else 0.0), res)
	player._fatigue_key_valid = true
	player._fatigue_key_stamina = ratio_in
	player._fatigue_key_max = max_in
	player._fatigue_key_res = res
	player._fatigue_value = value
	return value


# {
#   責務: [fatigue_error_factor: 疲労による誤差拡大倍率を返します]
#   処理: [1: 残量比と耐性から求める]
#   引数: [player: 選手状態]
#   戻り値: [float: 1.0以上の誤差倍率]
# }
static func fatigue_error_factor(player: PlayerState) -> float:
	return StaminaRules.fatigue_error_multiplier((player.stamina / player.stamina_max if player.stamina_max > 0.0 else 0.0), (player.definition.normalized_stats["FatigueResistance"] as float))  # 展開: stamina_ratio


# {
#   責務: [venue_factor: 会場役割とメンタルと鉄心状態から能力倍率を返します]
#   処理: [1: 鉄心中のAWAYは等倍; 2: それ以外は会場補正]
#   引数: [player: 選手状態]
#   戻り値: [float: 会場倍率]
# }
static func venue_factor(player: PlayerState) -> float:
	# 入力（会場の役割・精神値・不屈の状態）が前回と同じなら前の結果を返す。判定と式は元の関数と同じ。
	var body: PlayerBodyState = player.body
	var role: String = body.venue_role
	var mental: float = player.definition.normalized_stats["Mental"] as float
	var steel: bool = body.steel_heart_timer > 0.0
	if player._venue_key_valid and role == player._venue_key_role and mental == player._venue_key_mental and steel == player._venue_key_steel:
		return player._venue_value
	var value: float = 1.0 if (steel and role == "AWAY") else PhysicalRules.venue_ability_factor(role, mental)
	player._venue_key_valid = true
	player._venue_key_role = role
	player._venue_key_mental = mental
	player._venue_key_steel = steel
	player._venue_value = value
	return value


# {
#   責務: [effective_stat: 疲労と会場補正を掛けた実効能力を返します]
#   処理: [1: 二つの倍率を掛け; 2: 0..1へ丸める]
#   引数: [player: 選手状態; ability: 基準能力]
#   戻り値: [float: 実効能力]
# }
static func effective_stat(player: PlayerState, ability: float) -> float:
	return clampf(ability * fatigue_factor(player) * venue_factor(player), 0.0, 1.0)


# {
#   責務: [effective_intelligence: 会場補正だけを掛けたインテリジェンスを返します]
#   処理: [1: 疲労倍率を使わずに会場倍率だけ掛け; 2: 0..1へ丸める]
#   引数: [player: 選手状態]
#   戻り値: [float: 実効インテリジェンス。スタミナ切れでも下がらない]
# }
static func effective_intelligence(player: PlayerState) -> float:
	return clampf((player.definition.normalized_stats["Intelligence"] as float) * venue_factor(player), 0.0, 1.0)


# {
#   責務: [mistake_error_factor: ミス誤差の倍率を返します]
#   処理: [1: 実効ミス回避から基本倍率を求め; 2: 疲労誤差倍率を掛ける]
#   引数: [player: 選手状態]
#   戻り値: [float: 誤差倍率]
# }
static func mistake_error_factor(player: PlayerState) -> float:
	return (1.30 - effective_stat(player, (player.definition.normalized_stats["MistakeAvoidance"] as float)) * 0.55) * fatigue_error_factor(player)


# {
#   責務: [spend_stamina: 一回消費のスタミナを引きます]
#   処理: [1: コマンドの消費に倍率を掛け; 2: 0未満にしない]
#   引数: [player: 選手状態; command: コマンド名; scale: 倍率]
#   戻り値: [void]
#   副作用: [staminaを更新します]
# }
static func spend_stamina(player: PlayerState, command: String, scale: float = 1.0) -> void:
	player.stamina = maxf(0.0, player.stamina - StaminaRules.command_cost(command) * maxf(0.0, scale))


# {
#   責務: [adjust_confidence: 自信を増減して0..1へ丸めます]
#   処理: [1: 現在値に加え; 2: 0..1へ丸める]
#   引数: [player: 選手状態; amount: 増減量]
#   戻り値: [void]
#   副作用: [confidenceを更新します]
# }
static func adjust_confidence(player: PlayerState, amount: float) -> void:
	player.confidence = maxf(0.0, minf(1.0, player.confidence + amount))


# {
#   責務: [update_stamina: 一刻みぶんのスタミナ消費と回復を適用します]
#   処理: [1: 毎秒消費を求め; 2: 闘志中の特定行動は軽減; 3: 休息行動中は回復; 4: 弛緩中は消費なしで高回復; 5: 0..容量へ丸める]
#   引数: [player: 選手状態; dt: 経過秒]
#   戻り値: [void]
#   副作用: [staminaを更新します]
# }
static func update_stamina(player: PlayerState, dt: float) -> void:
	var body: PlayerBodyState = player.body
	var drain: float = StaminaRules.command_drain(body.action_command, body.movement_command)
	if body.toughness_dynamo_timer > 0.0 and body.action_command in DYNAMO_ACTIONS:
		drain = maxf(0.0, drain - 0.32)
	# 監督のプレスの係数は、プレスの行動の疲労へ掛けます（係数が無い選手は1.0で変わりません）。
	if body.action_command == "PRESS" or body.action_command == "SKILL_RELENTLESS_PRESS":
		drain *= player.get_meta(MatchTacticsTable.PLAYER_DRAIN_KEY, 1.0) as float
	var recovery: float = 0.0
	if (body.movement_command == "IDLE" or body.movement_command == "WALK") and body.action_command in StaminaRules.RECOVERY_ACTIONS:
		recovery = (0.06 + clampf(float((player.definition.normalized_stats["StaminaRecovery"] as float)), 0.0, 1.0) * 0.18) * (1.0 if body.movement_command == "IDLE" else 0.45)  # 展開: recovery_rate
	if body.relax_timer > 0.0:
		drain = 0.0
		recovery = (0.06 + clampf(float((player.definition.normalized_stats["StaminaRecovery"] as float)), 0.0, 1.0) * 0.18) * 6.0  # 展開: recovery_rate
	player.stamina = maxf(0.0, minf(player.stamina_max, player.stamina + (recovery - drain) * dt))


# {
#   責務: [reserve_ratio: 温存を始める残量比を返します]
#   処理: [1: 管理能力から線形に求める]
#   引数: [player: 選手状態]
#   戻り値: [float: 温存開始の残量比]
# }
static func reserve_ratio(player: PlayerState) -> float:
	return 0.08 + (player.definition.normalized_stats["StaminaManagement"] as float) * 0.32


# {
#   責務: [should_conserve: 温存すべき残量かを返します]
#   処理: [1: 残量比と温存比を比較]
#   引数: [player: 選手状態]
#   戻り値: [bool: 温存比以下ならtrue]
# }
static func should_conserve(player: PlayerState) -> bool:
	return (player.stamina / player.stamina_max if player.stamina_max > 0.0 else 0.0) <= (0.08 + (player.definition.normalized_stats["StaminaManagement"] as float) * 0.32)  # 展開: reserve_ratio・stamina_ratio


# {
#   責務: [conservation: 温存の強さを0..1で返します]
#   処理: [1: 温存比以上なら0; 2: 不足割合と管理能力から求める]
#   引数: [player: 選手状態]
#   戻り値: [float: 温存度]
# }
static func conservation(player: PlayerState) -> float:
	var reserve: float = (0.08 + (player.definition.normalized_stats["StaminaManagement"] as float) * 0.32)
	var ratio: float = (player.stamina / player.stamina_max if player.stamina_max > 0.0 else 0.0)  # 展開: reserve_ratio・stamina_ratio
	if ratio >= reserve:
		return 0.0
	var shortage: float = (reserve - ratio) / maxf(0.01, reserve)
	return clampf(shortage * (0.45 + (player.definition.normalized_stats["StaminaManagement"] as float) * 0.55), 0.0, 1.0)


# {
#   責務: [can_use_intense_action: 激しい行動を始められるかを返します]
#   処理: [1: ゼロスタミナは不可; 2: 温存域外は可; 3: 温存域内は緊急かつ4%超のみ可]
#   引数: [player: 選手状態; emergency: 緊急時か]
#   戻り値: [bool: 可否]
# }
static func can_use_intense_action(player: PlayerState, emergency: bool = false) -> bool:
	if player.stamina <= 0.0:
		return false
	if not ((player.stamina / player.stamina_max if player.stamina_max > 0.0 else 0.0) <= (0.08 + (player.definition.normalized_stats["StaminaManagement"] as float) * 0.32)):  # 展開: should_conserve
		return true
	return emergency and (player.stamina / player.stamina_max if player.stamina_max > 0.0 else 0.0) > 0.04  # 展開: stamina_ratio


# {
#   責務: [can_dash: ダッシュできるかを返します]
#   処理: [1: ゼロスタミナは不可; 2: 温存域外は可; 3: 温存域内は緊急行動か緊急指定かつ4%超のみ可]
#   引数: [player: 選手状態; action: 現在の行動名（空文字は指定なし）; emergency: 緊急時か]
#   戻り値: [bool: 可否]
# }
static func can_dash(player: PlayerState, action: String = "", emergency: bool = false) -> bool:
	if player.stamina <= 0.0:
		return false
	if not ((player.stamina / player.stamina_max if player.stamina_max > 0.0 else 0.0) <= (0.08 + (player.definition.normalized_stats["StaminaManagement"] as float) * 0.32)):  # 展開: should_conserve
		return true
	return (emergency or action in EMERGENCY_DASH_ACTIONS) and (player.stamina / player.stamina_max if player.stamina_max > 0.0 else 0.0) > 0.04  # 展開: stamina_ratio


# {
#   責務: [set_movement: 移動コマンドを設定し、ダッシュ不可なら歩きへ落とします]
#   処理: [1: 移動以外は拒否; 2: ダッシュ不可はWALKへ; 3: 変化があれば反映]
#   引数: [player: 選手状態; command: IDLE/WALK/DASH; emergency: 緊急時か]
#   戻り値: [bool: 移動コマンドとして受理したらtrue]
# }
static func set_movement(player: PlayerState, command: String, emergency: bool = false) -> bool:
	if not (command == "IDLE" or command == "WALK" or command == "DASH"):
		return false
	var chosen: String = command
	if chosen == "DASH" and not can_dash(player, player.body.action_command, emergency):
		chosen = "WALK"
	player.body.movement_command = chosen
	return true


# {
#   責務: [airborne: 空中にいるかを返します]
#   処理: [1: 高さが0.5を超えるか判定]
#   引数: [player: 選手状態]
#   戻り値: [bool: 空中ならtrue]
# }
static func airborne(player: PlayerState) -> bool:
	return player.body.z > 0.5


# {
#   責務: [jump: 能力と疲労から実際のジャンプを開始します]
#   処理: [1: 空中・クールダウン中は拒否; 2: 実効能力で誤差付きの頂点と時間を決め; 3: 初速・重力・クールダウンを設定]
#   引数: [player: 選手状態; desired_height: 狙う高さ; rng: 試合専用乱数]
#   戻り値: [bool: 開始したらtrue]
#   副作用: [乱数を2回消費し、垂直状態を更新します]
# }
static func jump(player: PlayerState, desired_height: float, rng: Object) -> bool:
	var body: PlayerBodyState = player.body
	if (player.body.z > 0.5) or body.jump_cooldown > 0.0:  # 展開: airborne
		return false
	var plan: Array = JumpRules.execute_plan(desired_height, effective_stat(player, (player.definition.normalized_stats["JumpHeight"] as float)),
		effective_stat(player, (player.definition.normalized_stats["JumpAccuracy"] as float)), effective_stat(player, (player.definition.normalized_stats["JumpSpeed"] as float)), mistake_error_factor(player), rng)
	var height: float = plan[0] as float
	var ascent: float = plan[1] as float
	var gravity: float = (MatchProtocol.values()["ball_rules"] as Dictionary)["gravity"] as float
	body.jump_peak_height = height
	body.jump_ascent_time = ascent
	body.jump_ascent_gravity = 2.0 * height / maxf(0.01, ascent * ascent)
	body.vertical_speed = 2.0 * height / maxf(0.01, ascent)
	body.jump_ascending = true
	body.jump_cooldown = ascent + pow(2.0 * height / gravity, 0.5) + 0.16
	return true


# {
#   責務: [start_heading_motion: ヘディング（立ち・飛び込み）の動作を始めます（Pythonのstart_heading_motion）]
#   処理: [1: 目標への向きを単位化し、ほぼ零なら攻撃方向の横へ; 2: 向きを保存; 3: 動作種別と残り秒（飛び込み0.82・立ち0.48）を設定; 4: 飛び込みなら着地後に転倒を予約]
#   引数: [player: 選手状態; diving: 飛び込みか; target_x: 目標の横座標; target_y: 目標の縦座標]
#   戻り値: [void]
#   副作用: [heading_directionとheading_motionとheading_motion_timerとfall_after_landingを更新します]
# }
static func start_heading_motion(player: PlayerState, diving: bool, target_x: float, target_y: float) -> void:
	var body: PlayerBodyState = player.body
	var dx: float = target_x - player.position.x
	var dy: float = target_y - player.position.y
	if dx * dx + dy * dy < 0.0001:
		body.heading_direction_x = float(player.direction)
		body.heading_direction_y = 0.0
	else:
		var size: float = sqrt(dx * dx + dy * dy)
		body.heading_direction_x = dx / size
		body.heading_direction_y = dy / size
	body.heading_motion = "DIVING" if diving else "STANDING"
	body.heading_motion_timer = 0.82 if diving else 0.48
	body.fall_after_landing = diving


# {
#   責務: [update_vertical: 垂直運動を一刻み進め、着地時に転倒を起動します]
#   処理: [1: クールダウン減算; 2: 上昇中は上昇重力・下降は通常重力で積分; 3: 頂点で固定し下降へ; 4: 着地で停止し、予約があれば転倒]
#   引数: [player: 選手状態; dt: 経過秒]
#   戻り値: [void]
#   副作用: [垂直状態と転倒状態を更新します]
# }
static func update_vertical(player: PlayerState, dt: float) -> void:
	var body: PlayerBodyState = player.body
	body.jump_cooldown = maxf(0.0, body.jump_cooldown - dt)
	if not ((player.body.z > 0.5) or body.vertical_speed > 0.0):  # 展開: airborne
		return
	var gravity: float = body.jump_ascent_gravity if body.jump_ascending else (MatchProtocol.values()["ball_rules"] as Dictionary)["gravity"] as float
	var next_speed: float = body.vertical_speed - gravity * dt
	body.z += (body.vertical_speed + next_speed) * 0.5 * dt
	body.vertical_speed = next_speed
	if body.jump_ascending and body.vertical_speed <= 0.0:
		body.z = body.jump_peak_height
		body.vertical_speed = 0.0
		body.jump_ascending = false
	if body.z <= 0.0:
		body.z = 0.0
		body.vertical_speed = 0.0
		body.jump_ascending = false
		if body.fall_after_landing:
			body.heading_motion = "FALLEN"
			body.fallen_timer = maxf(body.fallen_timer, FALL_SECONDS)
			body.fall_after_landing = false


# {
#   責務: [start_knockback: タックルなどで弾き飛ばされた状態を開始します]
#   処理: [1: 弾き飛ばし秒と速度（下限45）を設定; 2: 強制でよろめき行動を設定; 3: 移動をIDLEへ]
#   引数: [player: 選手状態; direction_x: 方向X; direction_y: 方向Y; speed: 速度]
#   戻り値: [void]
#   補足: [通常の接触では呼びません。連続ノックバックの抑止は接触システム側のクールダウンで行います]
# }
static func start_knockback(player: PlayerState, direction_x: float, direction_y: float, speed: float) -> void:
	var body: PlayerBodyState = player.body
	body.knockback_timer = KNOCKBACK_SECONDS
	var magnitude: float = maxf(45.0, speed)
	body.knockback_velocity.set_values(direction_x * magnitude, direction_y * magnitude)
	body.action_command = "STAGGER"
	body.action_timer = maxf(body.action_timer, KNOCKBACK_SECONDS)
	body.movement_command = "IDLE"


# {
#   責務: [_decay: タイマーを一刻み減らします]
#   処理: [1: 刻みより大きければ減算; 2: それ以外は0]
#   引数: [value: 現在値; dt: 経過秒]
#   戻り値: [float: 減算後の値]
# }
static func _decay(value: float, dt: float) -> float:
	return value - dt if value > dt else 0.0


# {
#   責務: [tick_timers: 身体タイマーを一刻み進め、転倒の回復を処理します]
#   処理: [1: 衝突・スライド・弾き飛ばし・技能・行動・技・スキルのタイマーを減算し、尽きた技・スキルのコマンドをIDLEへ戻し、キック後の硬直を進める; 2: スライド終了で転倒を起動; 3: ヘディング動作を終了; 4: 空中・スライド中でなければ転倒を回復]
#   引数: [player: 選手状態; dt: 経過秒]
#   戻り値: [void]
#   副作用: [各タイマーと転倒状態を更新します]
# }
static func tick_timers(player: PlayerState, dt: float) -> void:
	var body: PlayerBodyState = player.body
	body.collision_cooldown = (body.collision_cooldown - dt if body.collision_cooldown > dt else 0.0)
	body.slide_cooldown = (body.slide_cooldown - dt if body.slide_cooldown > dt else 0.0)
	body.knockback_timer = (body.knockback_timer - dt if body.knockback_timer > dt else 0.0)
	body.toughness_dynamo_timer = (body.toughness_dynamo_timer - dt if body.toughness_dynamo_timer > dt else 0.0)
	body.steel_heart_timer = (body.steel_heart_timer - dt if body.steel_heart_timer > dt else 0.0)
	body.relax_timer = (body.relax_timer - dt if body.relax_timer > dt else 0.0)
	body.roulette_timer = body.roulette_timer - dt if body.roulette_timer > dt else 0.0
	body.cruyff_timer = body.cruyff_timer - dt if body.cruyff_timer > dt else 0.0
	body.razor_dribble_timer = body.razor_dribble_timer - dt if body.razor_dribble_timer > dt else 0.0
	body.high_speed_dribble_timer = body.high_speed_dribble_timer - dt if body.high_speed_dribble_timer > dt else 0.0
	body.post_play_timer = body.post_play_timer - dt if body.post_play_timer > dt else 0.0
	body.shadow_striker_timer = body.shadow_striker_timer - dt if body.shadow_striker_timer > dt else 0.0
	body.chasing_timer = body.chasing_timer - dt if body.chasing_timer > dt else 0.0
	body.one_side_cut_timer = body.one_side_cut_timer - dt if body.one_side_cut_timer > dt else 0.0
	body.tricky_feint_timer = body.tricky_feint_timer - dt if body.tricky_feint_timer > dt else 0.0
	body.demon_press_timer = body.demon_press_timer - dt if body.demon_press_timer > dt else 0.0
	body.simulation_timer = body.simulation_timer - dt if body.simulation_timer > dt else 0.0
	body.one_trap_shot_timer = body.one_trap_shot_timer - dt if body.one_trap_shot_timer > dt else 0.0
	body.super_save_timer = body.super_save_timer - dt if body.super_save_timer > dt else 0.0
	body.keeper_attack_timer = body.keeper_attack_timer - dt if body.keeper_attack_timer > dt else 0.0
	body.combination_timer = body.combination_timer - dt if body.combination_timer > dt else 0.0
	if body.combination_timer <= 0.0:
		body.combination_partner = null
		body.combination_quality = 0.0
	for table: Dictionary in [body.skill_cooldowns, body.skill_consider_cooldowns]:
		for skill: String in table:
			var left: float = table[skill] as float
			table[skill] = left - dt if left > dt else 0.0
	body.action_timer = (body.action_timer - dt if body.action_timer > dt else 0.0)
	body.technique_timer = (body.technique_timer - dt if body.technique_timer > dt else 0.0)
	body.skill_timer = (body.skill_timer - dt if body.skill_timer > dt else 0.0)
	# 技・スキルのコマンドは残り秒が尽きたらIDLEへ戻し、タックル判定などが残り続けないようにします。
	if body.technique_timer <= 0.0:
		body.technique_command = "IDLE"
	if body.skill_timer <= 0.0:
		body.skill_command = "IDLE"
	if not body.kick_motion_active and body.kick_recovery_timer > 0.0:
		body.kick_recovery_timer = (body.kick_recovery_timer - dt if body.kick_recovery_timer > dt else 0.0)
		body.kick_motion_progress = body.kick_recovery_timer / 0.16
	elif not body.kick_motion_active:
		body.kick_motion_progress = 0.0
	if body.slide_timer > 0.0:
		body.slide_timer = (body.slide_timer - dt if body.slide_timer > dt else 0.0)
		if body.slide_timer <= 0.0:
			body.fallen_timer = maxf(body.fallen_timer, 0.24)
	if body.heading_motion_timer > 0.0:
		body.heading_motion_timer = (body.heading_motion_timer - dt if body.heading_motion_timer > dt else 0.0)
		if body.heading_motion_timer <= 0.0 and body.heading_motion == "STANDING":
			body.heading_motion = ""
	if body.fallen_timer > 0.0 and not (player.body.z > 0.5) and body.slide_timer <= 0.0:  # 展開: airborne
		body.fallen_timer = (body.fallen_timer - dt if body.fallen_timer > dt else 0.0)
		if body.fallen_timer <= 0.0 and body.heading_motion == "FALLEN":
			body.heading_motion = ""


# {
#   責務: [technique_success_factor: 二値の技術判定に掛ける成功倍率を返します]
#   処理: [1: 実効ミス回避から0.80..1.12の倍率を求め; 2: 疲労倍率を掛ける]
#   引数: [player: 選手状態]
#   戻り値: [float: 成功倍率]
# }
static func technique_success_factor(player: PlayerState) -> float:
	return (0.80 + effective_stat(player, (player.definition.normalized_stats["MistakeAvoidance"] as float)) * 0.32) * fatigue_factor(player)


# {
#   責務: [issue_action: 行動コマンドを発行します。優先度の低い上書きは強制しない限り拒否します]
#   処理: [1: 強制でなく別コマンドで拘束中かつ優先度が低ければ拒否; 2: 別コマンドなら切替; 3: 目標点を更新; 4: 拘束秒を最低拘束秒または指定秒で延長]
#   引数: [player: 選手状態; command: コマンド名; target: 目標点（nullなら更新しない）; duration: 拘束秒（負なら最低拘束秒）; force: 強制か]
#   戻り値: [bool: 受理したらtrue]
#   副作用: [action_commandとaction_timerとcommand_targetを更新します]
# }
static func issue_action(player: PlayerState, command: String, target: Variant = null, duration: float = -1.0, force: bool = false) -> bool:
	var body: PlayerBodyState = player.body
	if not force and command != body.action_command and body.action_timer > 0.0 and CommandSpecs.priority(command) < CommandSpecs.priority(body.action_command):
		return false
	body.action_command = command
	if target != null:
		var point: Array = target as Array
		body.command_target.set_values(point[0] as float, point[1] as float)
	body.action_timer = maxf(body.action_timer, CommandSpecs.commitment(command) if duration < 0.0 else duration)
	return true


# {
#   責務: [use_technique: 技のコマンドを発行して拘束秒を延長します]
#   処理: [1: コマンドを設定; 2: 拘束秒を最低拘束秒または指定秒へ延長]
#   引数: [player: 選手状態; command: 技のコマンド名; duration: 拘束秒（負なら最低拘束秒）]
#   戻り値: [void]
# }
static func use_technique(player: PlayerState, command: String, duration: float = -1.0) -> void:
	var body: PlayerBodyState = player.body
	body.technique_command = command
	body.technique_timer = maxf(body.technique_timer, CommandSpecs.commitment(command) if duration < 0.0 else duration)


# {
#   責務: [slide_active: スライディング中かを返します]
#   処理: [1: スライド残り秒が正か判定]
#   引数: [player: 選手状態]
#   戻り値: [bool]
# }
static func slide_active(player: PlayerState) -> bool:
	return player.body.slide_timer > 0.0


# {
#   責務: [slide_distance_in_band: 保持者までの距離がスライディングを開始できる帯の内側かを返します]
#   処理: [1: 下限より大きく上限より小さい時だけtrue（Pythonのtry_tacklesの条件式と同じ。帯の下限は立ちタックルの届く距離より外です）]
#   引数: [distance: 守備側から保持者までの距離]
#   戻り値: [bool: 帯の内側ならtrue]
# }
static func slide_distance_in_band(distance: float) -> bool:
	return SLIDE_START_MIN_DISTANCE < distance and distance < SLIDE_START_MAX_DISTANCE


# {
#   責務: [start_slide: 目標へのスライディングを開始できるかを判定し、開始時は向き・残り秒・クールダウンを設定します]
#   処理: [1: スライド中・クールダウン中・空中・転倒中なら拒否; 2: 目標への向きを単位化し、ほぼ零なら攻撃方向の横へ; 3: 残り秒とクールダウン3.0秒を設定し、予約キックと反則確認を未済へ戻す]
#   引数: [player: 滑る選手; target_x: 目標の横座標; target_y: 目標の縦座標]
#   戻り値: [bool: 開始したらtrue。拒否したら状態を変えずfalse]
#   副作用: [身体状態の残り秒・向き・クールダウン・未済フラグを書き換えます]
# }
static func start_slide(player: PlayerState, target_x: float, target_y: float) -> bool:
	var body: PlayerBodyState = player.body
	if body.slide_timer > 0.0 or body.slide_cooldown > 0.0 or (player.body.z > 0.5) or body.fallen_timer > 0.0:  # 展開: airborne
		return false
	var delta_x: float = target_x - player.position.x
	var delta_y: float = target_y - player.position.y
	var length_squared: float = delta_x * delta_x + delta_y * delta_y
	# 目標が選手の真上に近いときは、攻撃方向へ真横に滑らせます（Pythonと同じ判定）。
	if length_squared < 0.0001:
		delta_x = float(player.direction)
		delta_y = 0.0
	else:
		var length: float = sqrt(length_squared)
		delta_x = delta_x / length
		delta_y = delta_y / length
	body.slide_direction_x = delta_x
	body.slide_direction_y = delta_y
	body.slide_timer = body.slide_duration
	body.slide_cooldown = 3.0
	body.slide_kick_used = false
	body.slide_foul_checked = false
	return true


# {
#   責務: [kick_contact_time: キックのモーション開始から接触までの秒数を返します]
#   処理: [1: キック動作速度と会場補正から基本時間を求め; 2: 疲労で伸ばして1.50秒以内; 3: スライディング中は0.30秒以内]
#   引数: [player: 選手状態]
#   戻り値: [float: 接触までの秒数]
# }
static func kick_contact_time(player: PlayerState) -> float:
	var venue_speed: float = clampf((player.definition.normalized_stats["KickMotionSpeed"] as float) * venue_factor(player), 0.0, 1.0)
	var contact: float = minf(1.50, (0.74 - venue_speed * 0.60) / maxf(0.45, fatigue_factor(player)))
	return minf(contact, 0.30) if (player.body.slide_timer > 0.0) else contact  # 展開: slide_active


# {
#   責務: [start_kick_motion: キックのモーションを開始します]
#   処理: [1: 進行を初期化し所要時間を決め; 2: 技コマンドKICKを所要時間+0.16秒で設定]
#   引数: [player: 選手状態]
#   戻り値: [void]
# }
static func start_kick_motion(player: PlayerState) -> void:
	var body: PlayerBodyState = player.body
	body.kick_motion_active = true
	body.kick_motion_elapsed = 0.0
	body.kick_motion_duration = kick_contact_time(player)
	body.kick_motion_progress = 0.0
	body.kick_recovery_timer = 0.0
	use_technique(player, "KICK", body.kick_motion_duration + 0.16)


# {
#   責務: [advance_kick_motion: キックのモーションを一刻み進めます]
#   処理: [1: 非実行なら偽; 2: 経過を加え進行率を更新; 3: 接触時点に達したか返す]
#   引数: [player: 選手状態; dt: 経過秒]
#   戻り値: [bool: 接触時点に達したらtrue]
# }
static func advance_kick_motion(player: PlayerState, dt: float) -> bool:
	var body: PlayerBodyState = player.body
	if not body.kick_motion_active:
		return false
	body.kick_motion_elapsed += dt
	body.kick_motion_progress = minf(1.0, body.kick_motion_elapsed / maxf(0.001, body.kick_motion_duration))
	return body.kick_motion_progress >= 1.0


# {
#   責務: [finish_kick_motion: 接触を終えたキックのモーションを事後硬直へ移します]
#   処理: [1: 実行を終え進行率を1に; 2: 硬直0.16秒を設定]
#   引数: [player: 選手状態]
#   戻り値: [void]
# }
static func finish_kick_motion(player: PlayerState) -> void:
	player.body.kick_motion_active = false
	player.body.kick_motion_progress = 1.0
	player.body.kick_recovery_timer = 0.16


# {
#   責務: [cancel_kick_motion: キックのモーションを中断して全て初期化します]
#   処理: [1: 実行・経過・所要・進行・硬直を0へ]
#   引数: [player: 選手状態]
#   戻り値: [void]
# }
static func cancel_kick_motion(player: PlayerState) -> void:
	var body: PlayerBodyState = player.body
	body.kick_motion_active = false
	body.kick_motion_elapsed = 0.0
	body.kick_motion_duration = 0.0
	body.kick_motion_progress = 0.0
	body.kick_recovery_timer = 0.0
