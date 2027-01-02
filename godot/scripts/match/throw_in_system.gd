# {
#   責務: [ThrowInSystem: スローインの開始（投げ手選び・配置・ボール初期化）と、準備が整った後のスローの実行を担当します]
#   補足: [Pythonのstart_throw_in・update_throw_inと同じ式・同じ順序です。状態はstate.throw_in（team・thrower・spot・approach・elapsed・stoppage_timer）へ置き、state.restartは変更しません。境界イベント（ball_boundary）からstart_throw_inを呼ぶ配線と、毎刻みでupdate_throw_inを呼ぶ配線はBoundaryRestartSystemとMatchKernel._stepが行います]
# }
class_name ThrowInSystem
extends RefCounted

const READY_DISTANCE: float = 11.0
const STOPPAGE_SECONDS: float = 1.20
const BALL_HEIGHT: float = 52.0


# {
#   責務: [_distance_squared: 選手と地点の距離の二乗を返します]
#   処理: [1: 差の二乗和]
#   引数: [player: 選手; spot: 地点]
#   戻り値: [float: 距離の二乗]
# }
static func _distance_squared(player: PlayerState, spot: SimulationCoordinate) -> float:
	var dx: float = player.position.x - spot.x
	var dy: float = player.position.y - spot.y
	return dx * dx + dy * dy


# {
#   責務: [start_throw_in: 境界を出たボールからスローインを始めます]
#   処理: [1: 交代・戦術の待ちを適用しコーナー局面を消す; 2: 最後に触れた側の反対（触れた者が無ければHOME）が投げる側; 3: 投げ位置を線上の場内16内側へ丸め上辺か下辺に決める; 4: 予約キックを取り消す; 5: 退場でないGK以外で位置に最も近い者を投げ手にする（同距離は名簿順の先）; 6: 線の内側13の接近位置を決め、全選手へ陣形位置を割当て投げ手は接近位置; 7: 投げ手以外の近い順3人を投げ位置の内側へ並べる; 8: ボールを静止させ位置・高さ52へ置く; 9: 準備秒1.20・再開回数・イベントを更新]
#   引数: [state: 試合状態; rng: 試合乱数]
#   戻り値: [void: 投げ手の候補が居なければ待ち適用以外は何もしません（Pythonは例外）]
#   副作用: [名簿・待ち・コーナー局面・予約キック・throw_in（approach・elapsed・stoppage_timer含む）・目標位置・ボール・restart_counts・イベントを更新し、戦術RANDOMなどの交代適用で乱数を消費します]
# }
static func start_throw_in(state: MatchState, rng: ObservedMatchRandom) -> void:
	# 構造化の記録: スローインでプレーが切れるため、再開で最終接触者を書き換える前に届くのを待つパスを決着させ、保持を閉じます。
	MatchActionRecorder.end_play(state)
	SubstitutionSystem.apply_pending_manager_changes(state, "スローイン", rng)
	CornerPhaseSystem.clear_corner_context(state)
	var field: Dictionary = SetPieceSystem._field()
	var left: float = field["left"] as float
	var top: float = field["top"] as float
	var right: float = field["right"] as float
	var bottom: float = field["bottom"] as float
	var receiving_team: TeamState = state.home
	if state.ball.last_touch != null:
		receiving_team = state.away if PassDecisionSystem.team_of(state, state.ball.last_touch) == state.home else state.home
	var spot_x: float = clampf(state.ball.position.x, left + 16.0, right - 16.0)
	var spot_y: float = top if state.ball.position.y < top else bottom
	var players: Dictionary = {}
	for side: TeamState in [state.home, state.away]:
		for player: PlayerState in side.players:
			players[player.identity] = player
	PendingKickSystem.cancel(state, players)
	var spot: SimulationCoordinate = SetPieceSystem._point(spot_x, spot_y)
	var thrower: PlayerState = null
	var nearest: float = INF
	for player: PlayerState in receiving_team.players:
		if not PassDecisionSystem.is_keeper(player) and not player.sent_off and _distance_squared(player, spot) < nearest:
			nearest = _distance_squared(player, spot)
			thrower = player
	if thrower == null:
		return
	# 再開の共有状態（approach・elapsed・stoppage_timer）はstate.restartを汚さず、throw_inの中へ置く。
	state.throw_in = {"team": receiving_team, "thrower": thrower, "spot": spot, "approach": null, "elapsed": 0.0, "stoppage_timer": 0.0}
	var inside: SimulationCoordinate = SetPieceSystem._point(spot_x, spot_y)
	if spot_y == top:
		inside.y += 13.0
	elif spot_y == bottom:
		inside.y -= 13.0
	elif spot_x == left:
		inside.x += 13.0
	else:
		inside.x -= 13.0
	state.throw_in["approach"] = SetPieceSystem._point(inside.x, inside.y)
	state.set_piece_targets.clear()
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			if not player.sent_off:
				# Pythonと同じく、移動の共有キャッシュがあれば陣形位置はそれを使います（#130）。
				state.set_piece_targets[player.identity] = MovementSystem.shape_coordinate(state, player, team == receiving_team)
	state.set_piece_targets[thrower.identity] = SetPieceSystem._point(inside.x, inside.y)
	var receivers: Array[PlayerState] = []
	for player: PlayerState in receiving_team.players:
		if player != thrower and not player.sent_off:
			# 同じ距離の並びを保つため、厳密に近い間だけ前へ進める安定な挿入整列にする。
			var position: int = receivers.size()
			while position > 0 and _distance_squared(player, spot) < _distance_squared(receivers[position - 1], spot):
				position -= 1
			receivers.insert(position, player)
	var inward_y: float = 1.0 if spot_y == top else -1.0
	for index: int in mini(3, receivers.size()):
		state.set_piece_targets[receivers[index].identity] = SetPieceSystem._point(
			clampf(spot_x + float(receiving_team.direction) * float(72 + index * 52), left + 24.0, right - 24.0),
			clampf(spot_y + inward_y * float(70 + (index % 2) * 66), top + 28.0, bottom - 28.0))
	var ball: BallState = state.ball
	ball.owner = null
	ball.intended = null
	ball.catch_forbidden = false
	ball.last_keeper_response = ""
	ball.velocity.set_values(0.0, 0.0, 0.0)
	ball.position.set_values(spot.x, spot.y, BALL_HEIGHT)
	ball.curve_acceleration = 0.0
	ball.curve_vector.set_values(0.0, 0.0)
	ball.knuckle_amplitude = 0.0
	ball.flight_type = "スローイン準備"
	state.throw_in["stoppage_timer"] = STOPPAGE_SECONDS
	state.restart_counts["THROW_IN"] = (state.restart_counts.get("THROW_IN", 0) as int) + 1
	state.events.append("%sのスローイン" % receiving_team.choice["short"], state.clock)


# {
#   責務: [update_throw_in: 準備の整ったスローインのボールを投げます]
#   処理: [1: 投げる側か投げ手が無ければ戻る; 2: 経過秒を進め選手を動かし待ち時間を減らす; 3: ボールを投げ位置・高さ52へ置く; 4: 待ち中・投げ手未到着（接近位置から11超）・準備不足（到着割合0.58未満かつ3.8秒未満）なら戻る; 5: スキルからロングスロー（0.70以上）と最大距離を決める; 6: 空いた受け手を選び、居なければ投げ手に最も近い味方; 7: 目標へ向けて速さ・鉛直速度・飛行種別を設定し受け手へ強制のRECEIVE_PASSを発行; 8: 投げ状態を空にする]
#   引数: [state: 試合状態; dt: 経過秒; rng: 試合乱数]
#   戻り値: [void: 味方が一人も居なければ投げずに戻ります（Pythonは例外）]
#   副作用: [ボール・選手・throw_in・目標位置・判断待ちを更新し、受け手の選択で候補ごとに乱数を1回消費します]
# }
static func update_throw_in(state: MatchState, dt: float, rng: ObservedMatchRandom) -> void:
	if state.throw_in.get("team") == null or state.throw_in.get("thrower") == null:
		return
	var throw_team: TeamState = state.throw_in["team"] as TeamState
	var thrower: PlayerState = state.throw_in["thrower"] as PlayerState
	var spot: SimulationCoordinate = state.throw_in["spot"] as SimulationCoordinate
	state.throw_in["elapsed"] = (state.throw_in["elapsed"] as float) + dt
	var readiness: float = SetPieceSystem.move_set_piece_players(state, dt)
	state.throw_in["stoppage_timer"] = maxf(0.0, (state.throw_in["stoppage_timer"] as float) - dt)
	state.ball.position.set_values(spot.x, spot.y, BALL_HEIGHT)
	var approach: SimulationCoordinate = state.throw_in["approach"] as SimulationCoordinate
	var thrower_ready: bool = sqrt(_distance_squared(thrower, approach)) <= READY_DISTANCE
	if (state.throw_in["stoppage_timer"] as float) > 0.0 or not thrower_ready:
		return
	if readiness < 0.58 and (state.throw_in["elapsed"] as float) < 3.8:
		return
	var throw_skill: float = PlayerBodySystem.effective_stat(thrower, (thrower.definition.normalized_stats["ThrowInSkill"] as float))
	var long_throw: bool = throw_skill >= 0.70
	var maximum_distance: float = 175.0 + throw_skill * (315.0 if long_throw else 185.0)
	var target: Variant = SetPieceSystem.choose_open_set_piece_target(state, thrower, throw_skill, maximum_distance, rng)
	if target == null:
		var nearest: float = INF
		for player: PlayerState in throw_team.players:
			if player != thrower and not player.sent_off and _distance_squared(player, thrower.position) < nearest:
				nearest = _distance_squared(player, thrower.position)
				target = player
	if target == null:
		return
	var receiver: PlayerState = target as PlayerState
	var thrower_team: TeamState = PassDecisionSystem.team_of(state, thrower)
	var destination: Array = [receiver.position.x + float(thrower_team.direction) * 12.0, receiver.position.y]
	var offset: Array = PlaneMath.sub(destination, [spot.x, spot.y])
	var direction: Array = PlaneMath.safe_normalize(offset)
	var distance: float = sqrt((offset[0] as float) * (offset[0] as float) + (offset[1] as float) * (offset[1] as float))  # PlaneMath.length の展開
	var pass_power: float = PlayerBodySystem.effective_stat(thrower, (thrower.definition.normalized_stats["PassPower"] as float))
	var speed: float = clampf(165.0 + distance * 0.31 + throw_skill * 108.0 + pass_power * 28.0, 180.0, 430.0 if long_throw else 345.0)
	var gravity: float = (MatchProtocol.values()["ball_rules"] as Dictionary)["gravity"] as float
	var ball: BallState = state.ball
	ball.position.set_values(spot.x + (direction[0] as float) * 8.0, spot.y + (direction[1] as float) * 8.0, ball.position.z)
	var flight_time: float = maxf(0.25, distance / speed)
	ball.velocity.set_values((direction[0] as float) * speed, (direction[1] as float) * speed,
		clampf((9.0 - ball.position.z + 0.5 * gravity * flight_time * flight_time) / flight_time, -35.0, 126.0))
	ball.flight_serial += 1
	ball.last_touch = thrower
	ball.intended = receiver
	ball.pickup_lock = 0.16
	ball.flight_type = "ロングスロー" if long_throw and distance > 235.0 else "スローイン"
	PlayerBodySystem.issue_action(receiver, "RECEIVE_PASS", destination, 0.62, true)
	state.throw_in.clear()
	state.set_piece_targets.clear()
	state.decision_timer = 0.45
