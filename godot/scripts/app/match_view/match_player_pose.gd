# {
#   責務: [MatchPlayerPose: 選手1人の手足・胴・頭の位置を、Pythonのdraw_playerとdraw_horizontal_playerと同じ式で求める純粋な計算です]
#   フィールド: [SCALE: 体の縮尺（PLAYER_VISUAL_SCALE）; MOVING_SPEED・MOVING_HEIGHT: 移動中とみなす速さと高さ; TRAIL_SPEED・TRAIL_HEIGHT: 速い走りの後ろの線を出す速さと高さ; AIRBORNE_HEIGHT: 空中とみなす高さ; HEADING_TIME・KNOCK_TIME: ヘディングとよろけの秒数; PART_EPS: 向きの長さの下限]
#   補足: [ノードを触らず、試合状態も変えません。点は試合座標（x, y, 高さ）で、縮尺はPythonのproject_player_pointと同じく足元からの差だけに掛けます。時間は試合の演算経過秒を使い、実時間は使いません。非有限の入力は0として扱います]
# }
class_name MatchPlayerPose
extends RefCounted

const SCALE: float = MatchPitchSpace.PLAYER_VISUAL_SCALE
const MOVING_SPEED: float = 4.0
const MOVING_HEIGHT: float = 2.0
const TRAIL_SPEED: float = 150.0
const TRAIL_HEIGHT: float = 1.0
const TRAIL_Z: float = 9.0
const AIRBORNE_HEIGHT: float = 0.5
const HEADING_TIME: float = 0.48
const KNOCK_TIME: float = 0.42
const PART_EPS: float = 0.0001


# {
#   責務: [compute: 読み取った選手1人の姿勢の点を、試合座標（縮尺済み）で求めます]
#   処理: [1: 入力の非有限値を0にそろえる; 2: 水平姿勢（転倒・ダイビング・スライド・脱力）かで式を選ぶ; 3: 点を名前付きで辞書へ入れる]
#   引数: [player: 選手の読み取り値; elapsed: 試合の演算経過秒]
#   戻り値: [Dictionary: horizontal（水平か）、forward（体の向きの単位ベクトル）、chest（背番号の位置）、点の名前ごとのVector3（試合座標・高さの順）。trailは速い走りの線があるか]
# }
static func compute(player: MatchFramePlayer, elapsed: float) -> Dictionary:
	var pos: Vector2 = Vector2(_finite(player.position.x), _finite(player.position.y))
	var height: float = _finite(player.position.z)
	if _is_horizontal(player, height):
		return _horizontal(player, pos, height)
	return _upright(player, pos, height, _finite(elapsed))


# {
#   責務: [_is_horizontal: 水平姿勢（ダイビング・転倒・脱力・スライド）かを判定します]
#   処理: [1: 空中のダイビングヘッドを判定; 2: 転倒・脱力・スライドの残り秒を判定]
#   引数: [player: 選手の読み取り値; height: 選手の高さ]
#   戻り値: [bool: 水平姿勢なら true]
# }
static func _is_horizontal(player: MatchFramePlayer, height: float) -> bool:
	var diving: bool = _is_diving(player, height)
	var ground: bool = player.slide_timer > 0.0 or player.fallen_timer > 0.0 or player.heading_motion == "FALLEN" or player.relax_timer > 0.0
	return diving or ground


# {
#   責務: [_upright: 立った姿勢（歩行・走り・キック・ヘディング・よろけ）の点を求めます]
#   処理: [1: 速さと向きから歩幅と高さの揺れを求める; 2: キックの振りとヘディング・よろけのずれを足す; 3: 足・腰・胴・腕・肩・頭・胸の点を縮尺して入れる; 4: 速い走りの線の2点を入れる]
#   引数: [player: 選手の読み取り値; pos: 足元の平面位置; height: 選手の高さ; elapsed: 試合の演算経過秒]
#   戻り値: [Dictionary: 点の名前ごとのVector3・forward・chest・horizontal（false）・trail（線があるか）]
# }
static func _upright(player: MatchFramePlayer, pos: Vector2, height: float, elapsed: float) -> Dictionary:
	var velocity: Vector2 = Vector2(_finite(player.velocity.x), _finite(player.velocity.y))
	var speed: float = velocity.length()
	var moving: bool = speed > MOVING_SPEED and height < MOVING_HEIGHT
	var forward: Vector2 = velocity.normalized() if moving else Vector2(float(player.direction), 0.0)
	var side: Vector2 = Vector2(-forward.y, forward.x)
	var gait: float = sin(elapsed * (7.0 + minf(7.0, speed / 85.0)) + float(player.number) * 0.83)
	var stride: float = gait * minf(10.0, 2.5 + speed / 42.0) if moving else 0.0
	var base: float = height + (absf(gait) * 1.8 if moving else 0.0)
	var kick: float = _finite(player.kick_progress)
	var kick_shift: float = 0.0
	var kick_lift: float = 0.0
	var body_lean: float = 0.0
	if kick > 0.0:
		if kick < 0.35:
			kick_shift = -12.0 * (kick / 0.35)
		else:
			kick_shift = -12.0 + 38.0 * ((kick - 0.35) / 0.65)
		kick_lift = sin(kick * PI) * 11.0
		body_lean = sin(kick * PI) * 4.0
	var header_shift: Vector2 = Vector2.ZERO
	if player.heading_motion == "STANDING" and player.heading_timer > 0.0:
		var header_phase: float = 1.0 - _finite(player.heading_timer) / HEADING_TIME
		header_shift = _safe_vector(player.heading_direction) * (sin(clampf(header_phase, 0.0, 1.0) * PI) * 10.0)
	var knock: Vector2 = _safe_vector(player.knockback_velocity)
	if player.knockback_timer > 0.0 and knock.length_squared() > 0.01:
		var stumble: float = clampf(_finite(player.knockback_timer) / KNOCK_TIME, 0.0, 1.0)
		header_shift -= knock.normalized() * (8.0 + stumble * 6.0)
	var left_foot: Vector2 = pos - side * 5.0 + forward * stride
	var right_foot: Vector2 = pos + side * 5.0 - forward * stride
	var left_foot_z: float = base + 1.0
	var right_foot_z: float = base + 1.0
	if player.number % 2 == 0:
		left_foot += forward * kick_shift
		left_foot_z += kick_lift
	else:
		right_foot += forward * kick_shift
		right_foot_z += kick_lift
	var body_center: Vector2 = pos + forward * body_lean + header_shift
	var upper_left: Vector2 = body_center - side * 11.0
	var upper_right: Vector2 = body_center + side * 11.0
	var arm_swing: Vector2 = forward * (-stride * 0.7)
	var points: Dictionary = {}
	points["foot_l"] = _at(pos, height, left_foot, left_foot_z)
	points["foot_r"] = _at(pos, height, right_foot, right_foot_z)
	points["hip_l"] = _at(pos, height, pos - side * 5.0, base + 17.0)
	points["hip_r"] = _at(pos, height, pos + side * 5.0, base + 17.0)
	points["torso_ll"] = _at(pos, height, pos - side * 9.0, base + 16.0)
	points["torso_lr"] = _at(pos, height, pos + side * 9.0, base + 16.0)
	points["torso_ur"] = _at(pos, height, upper_right, base + 36.0)
	points["torso_ul"] = _at(pos, height, upper_left, base + 36.0)
	points["hand_l"] = _at(pos, height, body_center - side * 17.0 + arm_swing, base + 23.0)
	points["hand_r"] = _at(pos, height, body_center + side * 17.0 - arm_swing, base + 23.0)
	points["shoulder_l"] = _at(pos, height, upper_left, base + 32.0)
	points["shoulder_r"] = _at(pos, height, upper_right, base + 32.0)
	points["head"] = _at(pos, height, pos + forward * body_lean * 1.2 + header_shift * 1.35, base + 45.0)
	points["chest"] = _at(pos, height, body_center, base + 27.0)
	var trail: bool = moving and speed > TRAIL_SPEED and height < TRAIL_HEIGHT
	if trail:
		points["trail_a"] = _at(pos, height, pos - forward * 18.0 - side * 7.0, TRAIL_Z)
		points["trail_b"] = _at(pos, height, pos - forward * 36.0 - side * 7.0, TRAIL_Z)
	return {"horizontal": false, "forward": forward, "trail": trail, "points": points, "chest": points["chest"]}


# {
#   責務: [_horizontal: 水平姿勢（ダイビングヘッド・転倒・スライド・脱力）の点を求めます]
#   処理: [1: ダイビングか転倒かで体の向きと頭・肩・腰・足の位置を選ぶ; 2: 左右の腰・肩・足・手と頭を縮尺して入れる]
#   引数: [player: 選手の読み取り値; pos: 足元の平面位置; height: 選手の高さ]
#   戻り値: [Dictionary: 点の名前ごとのVector3・forward（体の向き）・chest（肩と腰の中央）・horizontal（true）・trail（false）]
# }
static func _horizontal(player: MatchFramePlayer, pos: Vector2, height: float) -> Dictionary:
	var diving: bool = _is_diving(player, height) or player.heading_motion == "FALLEN"
	var raw: Vector2 = player.heading_direction if diving else player.slide_direction
	var direction: Vector2 = _unit_or_team(raw, player.direction)
	var side: Vector2 = Vector2(-direction.y, direction.x)
	var body_z: float = height + (5.0 if diving else 2.0)
	var head_world: Vector2
	var shoulder: Vector2
	var hip: Vector2
	var foot: Vector2
	if diving:
		head_world = pos + direction * 25.0
		shoulder = pos + direction * 11.0
		hip = pos - direction * 7.0
		foot = pos - direction * 27.0
	else:
		head_world = pos - direction * 25.0
		shoulder = pos - direction * 11.0
		hip = pos + direction * 6.0
		foot = pos + direction * 27.0
	var kick: float = _finite(player.kick_progress)
	var kick_lift: float = sin(kick * PI) * 12.0 if kick > 0.0 else 0.0
	var foot_right: Vector2 = foot - side * 7.0
	if kick > 0.0:
		foot_right += direction * (kick * 17.0)
	var hand_offset: Vector2 = direction * (5.0 if diving else 0.0)
	var points: Dictionary = {}
	points["hip_l"] = _at(pos, height, hip + side * 7.0, body_z + 5.0)
	points["hip_r"] = _at(pos, height, hip - side * 7.0, body_z + 5.0)
	points["shoulder_l"] = _at(pos, height, shoulder + side * 10.0, body_z + 9.0)
	points["shoulder_r"] = _at(pos, height, shoulder - side * 10.0, body_z + 9.0)
	points["foot_l"] = _at(pos, height, foot + side * 7.0, body_z + 1.0)
	points["foot_r"] = _at(pos, height, foot_right, body_z + 1.0 + kick_lift)
	points["hand_l"] = _at(pos, height, shoulder + side * 19.0 + hand_offset, body_z + 5.0)
	points["hand_r"] = _at(pos, height, shoulder - side * 19.0 + hand_offset, body_z + 5.0)
	points["head"] = _at(pos, height, head_world, body_z + 10.0)
	var chest: Vector3 = (points["hip_l"] + points["hip_r"] + points["shoulder_l"] + points["shoulder_r"]) / 4.0
	return {"horizontal": true, "forward": direction, "trail": false, "points": points, "chest": chest}


# {
#   責務: [_is_diving: 空中のダイビングヘッドかを判定します]
#   処理: [1: ヘディングの種別が DIVING で、高さが空中の値を超えるかを返す]
#   引数: [player: 選手の読み取り値; height: 選手の高さ]
#   戻り値: [bool: 空中のダイビングなら true]
# }
static func _is_diving(player: MatchFramePlayer, height: float) -> bool:
	return player.heading_motion == "DIVING" and height > AIRBORNE_HEIGHT


# {
#   責務: [_at: 足元からの差だけを縮尺した点を試合座標で返します]
#   処理: [1: 平面の点を足元からの差で縮尺する; 2: 高さを選手の高さからの差で縮尺する]
#   引数: [pos: 足元の平面位置; height: 選手の高さ; point: 元の平面の点; z: 元の高さ]
#   戻り値: [Vector3: 試合座標（x, y, 高さ）]
# }
static func _at(pos: Vector2, height: float, point: Vector2, z: float) -> Vector3:
	var x: float = pos.x + (point.x - pos.x) * SCALE
	var y: float = pos.y + (point.y - pos.y) * SCALE
	return Vector3(x, y, height + (z - height) * SCALE)


# {
#   責務: [_unit_or_team: 向きを単位ベクトルにし、長さが無い時は攻撃方向へ倒します]
#   処理: [1: 非有限の値を0にする; 2: 長さの2乗が下限未満なら攻撃方向を返す; 3: それ以外は単位ベクトルにする]
#   引数: [vector: 向き; team_direction: 攻撃方向（1か-1）]
#   戻り値: [Vector2: 単位ベクトル]
# }
static func _unit_or_team(vector: Vector2, team_direction: int) -> Vector2:
	var safe: Vector2 = _safe_vector(vector)
	if safe.length_squared() < PART_EPS:
		return Vector2(float(team_direction), 0.0)
	return safe.normalized()


# {
#   責務: [_safe_vector: 非有限の成分を0にそろえたベクトルを返します]
#   処理: [1: 成分ごとに有限かを確かめる; 2: 非有限なら0にする]
#   引数: [vector: 元のベクトル]
#   戻り値: [Vector2: 有限なベクトル]
# }
static func _safe_vector(vector: Vector2) -> Vector2:
	return Vector2(_finite(vector.x), _finite(vector.y))


# {
#   責務: [_finite: 有限でない値を0にします]
#   処理: [1: is_finiteで判定する; 2: 有限ならそのまま返す]
#   引数: [value: 元の値]
#   戻り値: [float: 有限な値]
# }
static func _finite(value: float) -> float:
	return value if is_finite(value) else 0.0
