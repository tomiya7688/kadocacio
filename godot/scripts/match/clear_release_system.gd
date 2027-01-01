# {
#   責務: [ClearReleaseSystem: クリアの着地点を決め、接触時点に達したクリアでボールを放ちます]
#   補足: [Pythonのclear_destinationと_release_clearと同じ式と乱数消費順です。カウンター目標の選択（choose_corner_counter_target）は未移行です]
# }
class_name ClearReleaseSystem
extends RefCounted
## Clear destination and release ported from Match (#127).


# {
#   責務: [destination: クリアの着地点を決めます]
#   処理: [1: 目標がいればその前方へ先回り; 2: いなければ前方の距離に縦方向を乱数で振る]
#   引数: [state: 試合状態; owner: 蹴る選手; target: 目標の選手（nullなら無目標）; rng: 試合専用乱数]
#   戻り値: [Array: 着地点[x, y]]
#   副作用: [無目標の時は乱数を1回(uniform)消費します]
# }
static func destination(state: MatchState, owner: PlayerState, target: PlayerState, rng: Object) -> Array:
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var left: float = field[0] as float
	var top: float = field[1] as float
	var right: float = left + (field[2] as float)
	var bottom: float = top + (field[3] as float)
	var center_y: float = top + floorf((field[3] as float) / 2.0)
	var direction: int = (state.home if owner.identity.begins_with("HOME:") else state.away).direction
	if target != null:
		var lead: float = 42.0 + PlayerBodySystem.effective_stat(target, (target.definition.normalized_stats["DashSpeed"] as float)) * 46.0
		return [clampf(target.position.x + direction * lead, left + 45.0, right - 45.0), clampf(target.position.y, top + 45.0, bottom - 45.0)]
	var reach: float = 245.0 + KickOutcomeRules.kick_power_output(PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["PassPower"] as float))) * 180.0  # 展開: kick_power_output
	return [owner.position.x + direction * reach, clampf(center_y + (rng.call("uniform", -250.0, 250.0) as float), top + 40.0, bottom - 40.0)]


# {
#   責務: [release: クリアを放ちます]
#   処理: [1: 退場者や相手選手の目標は無目標にする; 2: 着地点を決め; 3: ボールの所有・位置・速度・高さを設定; 4: 目標がいれば受ける行動・カウンター・通知を設定; 5: 判断待ちを設定]
#   引数: [state: 試合状態; owner: 蹴る選手; target: 目標の選手（nullなら無目標）; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [ボール・受け手の行動・カウンター残り秒・通知・判断待ち・乱数を更新します]
# }
static func release(state: MatchState, owner: PlayerState, target_player: PlayerState, rng: Object) -> void:
	var kick_output: float = KickOutcomeRules.kick_power_output(PlayerBodySystem.effective_stat(owner, (owner.definition.normalized_stats["PassPower"] as float)))  # 展開: kick_power_output
	var side: String = "HOME" if owner.identity.begins_with("HOME:") else "AWAY"
	var target: PlayerState = target_player
	if target != null and (target.sent_off or not target.identity.begins_with(side + ":")):
		target = null
	var point: Array = destination(state, owner, target, rng)
	var owner_point: Array = PlaneMath.point_of(owner.position)
	var direction: Array = PlaneMath.safe_normalize(PlaneMath.sub(point, owner_point))
	var distance: float = sqrt(((owner_point[0] as float) - (point[0] as float)) * ((owner_point[0] as float) - (point[0] as float)) + ((owner_point[1] as float) - (point[1] as float)) * ((owner_point[1] as float) - (point[1] as float)))  # PlaneMath.distance の展開
	var ball: BallState = state.ball
	ball.owner = null
	ball.flight_serial += 1
	ball.last_touch = owner
	ball.intended = target
	ball.catch_forbidden = false
	ball.last_keeper_response = ""
	ball.pickup_lock = 0.24
	var speed: float = clampf(315.0 + kick_output * 160.0 + distance * 0.055, 335.0, 555.0) if target != null else 270.0 + kick_output * 120.0
	ball.position.set_values(owner.position.x + (direction[0] as float) * 12.0, owner.position.y + (direction[1] as float) * 12.0, 7.0)
	var vertical: float = clampf(108.0 + kick_output * 55.0 + distance * 0.035, 118.0, 205.0) if target != null else 96.0 + kick_output * 40.0
	ball.velocity.set_values((direction[0] as float) * speed, (direction[1] as float) * speed, vertical)
	ball.curve_acceleration = 0.0
	ball.curve_vector.set_values(0, 0)
	ball.knuckle_amplitude = 0.0
	ball.flight_type = "カウンタークリア" if target != null else "クリア"
	ball.shot_deception = 0.0
	ball.eye_contact_bonus = 0.0
	if target != null:
		PlayerBodySystem.issue_action(target, "RECEIVE_PASS", point, 1.45, true)
		state.counterattack_timer[side] = maxf(state.counterattack_timer[side] as float, 3.8)
		state.events.append("%sが中央へカウンタークリア" % owner.definition.name, state.clock)
	state.decision_timer = 0.6
