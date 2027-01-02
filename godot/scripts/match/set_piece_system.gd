# {
#   責務: [SetPieceSystem: セットプレーの開始（キッカー選び・配置・ボール初期化）と、準備中の選手の移動を担当します]
#   補足: [Pythonのconfigure_set_piece_positions・move_set_piece_players・start_set_piece・start_goal_line_restartと同じ式・同じ順序です。再開の状態はstate.restart（type・team・spot・taker・elapsed・approach・stoppage_timer）へ置きます。update_set_piece（各キックの開始）は移行済みです。スローインの開始と実行はThrowInSystemへ移行済みです（境界イベントからの呼び出しは未配線）。監督の判断は未移行です（#131）。スローの投げ手はstate.throw_in["thrower"]を参照します]
# }
class_name SetPieceSystem
extends RefCounted

const APPROACH_DISTANCE: Dictionary = {"FREE_KICK": 28.0, "PENALTY_KICK": 38.0, "GOAL_KICK": 20.0, "CORNER_KICK": 18.0}
const KICK_ACTIONS: Dictionary = {"FREE_KICK": "FREE_KICK", "PENALTY_KICK": "PENALTY_KICK", "GOAL_KICK": "GOAL_KICK", "CORNER_KICK": "CORNER_KICK"}
const STOPPAGE_SECONDS: Dictionary = {"FREE_KICK": 1.35, "PENALTY_KICK": 1.45, "CORNER_KICK": 1.55, "GOAL_KICK": 1.00}


# {
#   責務: [_field: 競技場の左・上・右・下・中央yを返します]
#   処理: [1: 契約のfieldから端を求める; 2: 中央yは上端に高さの半分（切り捨て）を足す]
#   引数: []
#   戻り値: [Dictionary: left・top・right・bottom・center_y]
# }
static func _field() -> Dictionary:
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var left: float = field[0] as float
	var top: float = field[1] as float
	return {"left": left, "top": top, "right": left + (field[2] as float), "bottom": top + (field[3] as float),
		"center_y": top + floorf((field[3] as float) / 2.0)}


# {
#   責務: [_point: 座標オブジェクトを作ります]
#   処理: [1: 値を設定して返す]
#   引数: [x: x座標; y: y座標]
#   戻り値: [SimulationCoordinate: 新しい座標]
# }
static func _point(x: float, y: float) -> SimulationCoordinate:
	var result: SimulationCoordinate = SimulationCoordinate.new()
	result.set_values(x, y)
	return result


# {
#   責務: [_keeper_of: チームの最初のGKを返します]
#   処理: [1: 名簿順に探す（退場済みも含む。Pythonのkeeperと同じ）]
#   引数: [team: チーム]
#   戻り値: [Variant: GKまたはnull]
# }
static func _keeper_of(team: TeamState) -> Variant:
	for player: PlayerState in team.players:
		if PassDecisionSystem.is_keeper(player):
			return player
	return null


# {
#   責務: [configure_set_piece_positions: セットプレーの全選手の目標位置を割り当てます]
#   処理: [1: 目標を空にし、退場していない全選手へ陣形の基準位置（攻撃側は保持あり）を割当; 2: 再開の種類ごとの距離でキッカーの接近位置を求め場内へ丸める（コーナーはyを上下で振る）; 3: キッカーの目標を接近位置にする; 4: FREE_KICKは守備側の近い順最大4人の壁を並べる; 5: PENALTY_KICKは守備側GKをゴール前、他の全員を待機列へ並べる]
#   引数: [state: 試合状態; restart_type: 再開の種類; attacking: 攻撃側; spot: 再開位置; taker: キッカー]
#   戻り値: [void]
#   副作用: [state.set_piece_targetsを作り直し、state.restart["approach"]を更新します。乱数は消費しません]
# }
static func configure_set_piece_positions(state: MatchState, restart_type: String, attacking: TeamState, spot: SimulationCoordinate, taker: PlayerState) -> void:
	var defending: TeamState = state.away if attacking == state.home else state.home
	var field: Dictionary = _field()
	var left: float = field["left"] as float
	var top: float = field["top"] as float
	var right: float = field["right"] as float
	var bottom: float = field["bottom"] as float
	var center_y: float = field["center_y"] as float
	state.set_piece_targets.clear()
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			if player.sent_off:
				continue
			# Pythonと同じく、移動の共有キャッシュがあれば陣形位置はそれを使います（#130）。
			state.set_piece_targets[player.identity] = MovementSystem.shape_coordinate(state, player, team == attacking)

	var approach_x: float = -float(attacking.direction) * (APPROACH_DISTANCE.get(restart_type, 24.0) as float)
	var approach_y: float = 0.0
	if restart_type == "CORNER_KICK":
		approach_y = 12.0 if spot.y <= top else -12.0
	state.restart["approach"] = _point(clampf(spot.x + approach_x, left + 6.0, right - 6.0), clampf(spot.y + approach_y, top + 6.0, bottom - 6.0))
	var approach: SimulationCoordinate = state.restart["approach"] as SimulationCoordinate
	state.set_piece_targets[taker.identity] = _point(approach.x, approach.y)

	if restart_type == "FREE_KICK":
		var candidates: Array[PlayerState] = []
		for player: PlayerState in defending.players:
			if not PassDecisionSystem.is_keeper(player) and not player.sent_off:
				candidates.append(player)
		# 同じ距離の並びを保つため、厳密に近い間だけ前へ進める安定な挿入整列にする。
		var ordered: Array[PlayerState] = []
		for player: PlayerState in candidates:
			var position: int = ordered.size()
			while position > 0 and _distance_squared(player, spot) < _distance_squared(ordered[position - 1], spot):
				position -= 1
			ordered.insert(position, player)
		var wall_size: int = mini(4, ordered.size())
		var offsets: Array[float] = CornerPhaseSystem.centered_offsets(wall_size, 27.0)
		var wall_x: float = spot.x + float(attacking.direction) * 92.0
		for index: int in wall_size:
			state.set_piece_targets[ordered[index].identity] = _point(
				clampf(wall_x, left + 18.0, right - 18.0), clampf(spot.y + offsets[index], top + 20.0, bottom - 20.0))
	elif restart_type == "PENALTY_KICK":
		var goal_x: float = right if attacking.direction == 1 else left
		var keeper: Variant = _keeper_of(defending)
		if keeper != null:
			state.set_piece_targets[(keeper as PlayerState).identity] = _point(goal_x - float(attacking.direction) * 18.0, center_y)
		var waiting: Array[PlayerState] = []
		for team: TeamState in [state.home, state.away]:
			for player: PlayerState in team.players:
				if player != taker and player != keeper and not player.sent_off:
					waiting.append(player)
		var wait_offsets: Array[float] = CornerPhaseSystem.centered_offsets(waiting.size(), 38.0)
		var wait_x: float = spot.x - float(attacking.direction) * 184.0
		for index: int in waiting.size():
			state.set_piece_targets[waiting[index].identity] = _point(
				clampf(wait_x - float(attacking.direction) * float(index % 2) * 28.0, left + 24.0, right - 24.0),
				clampf(center_y + wait_offsets[index], top + 30.0, bottom - 30.0))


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
#   責務: [_movement_speed: 移動コマンドと能力から毎秒の速さを返します]
#   処理: [1: 能力を0..1へ丸める; 2: DASHは全力走、WALKは歩きの式]
#   引数: [command: DASHまたはWALK; ability: 実効能力]
#   戻り値: [float: 速さ]
# }
static func _movement_speed(command: String, ability: float) -> float:
	var clamped: float = clampf(ability, 0.0, 1.0)
	if command == "DASH":
		return 36.0 + 164.0 * pow(clamped, 1.30)
	if command == "WALK":
		return 24.0 + 86.0 * pow(clamped, 1.20)
	return 0.0


# {
#   責務: [move_set_piece_players: 準備中の選手を目標へ歩かせ・走らせ、到着した割合を返します]
#   処理: [1: 目標が無ければ1.0; 2: 退場者を除く各選手で到着判定（キッカー・投げ手10、他24）; 3: 到着はIDLEとHOLD_POSITION、未到着は70超かつダッシュ可ならDASH他はWALKでRETURN_POSITION、戦術速度と選手の技量を掛けて目標へ進む; 4: キッカーは再開の種類の行動へ置換; 5: 目標・行動を発行し位置を場内へ丸め、速度とスタミナを更新]
#   引数: [state: 試合状態; dt: 経過秒]
#   戻り値: [float: 到着した選手の割合（目標が無ければ1.0）]
#   副作用: [選手の位置・速度・目標・行動・移動コマンド・スタミナを更新します。乱数は消費しません]
# }
static func move_set_piece_players(state: MatchState, dt: float) -> float:
	if state.set_piece_targets.is_empty():
		return 1.0
	var field: Dictionary = _field()
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	var restart_taker: Variant = state.restart.get("taker")
	var thrower: Variant = state.throw_in.get("thrower")
	var restart_type: String = state.restart.get("type", "") as String
	var ready: int = 0
	var active: int = 0
	for identity: String in state.set_piece_targets:
		var player: PlayerState = players[identity] as PlayerState
		if player.sent_off:
			continue
		var target: SimulationCoordinate = state.set_piece_targets[identity] as SimulationCoordinate
		active += 1
		var previous_x: float = player.position.x
		var previous_y: float = player.position.y
		var move_x: float = target.x - player.position.x
		var move_y: float = target.y - player.position.y
		var distance: float = sqrt(move_x * move_x + move_y * move_y)
		var is_taker: bool = player == restart_taker or player == thrower
		var action: String
		if distance <= (10.0 if is_taker else 24.0):
			ready += 1
			PlayerBodySystem.set_movement(player, "IDLE")
			action = "HOLD_POSITION"
		else:
			action = "RETURN_POSITION"
			var locomotion: String = "DASH" if distance > 70.0 and PlayerBodySystem.can_dash(player, action) else "WALK"
			PlayerBodySystem.set_movement(player, locomotion)
			var ability_name: String = "DashSpeed" if locomotion == "DASH" else "WalkSpeed"
			var speed: float = _movement_speed(locomotion, PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats[ability_name] as float)))  # 展開: stat
			speed *= (PassDecisionSystem.team_of(state, player).tactical_settings(player)["speed"] as float) * player.skill
			# 極小の移動は向きを持たない（Pythonのsafe_normalizeと同じ）。
			if move_x * move_x + move_y * move_y >= 0.0001:
				var step: float = minf(distance, speed * dt)
				player.position.x += move_x / distance * step
				player.position.y += move_y / distance * step
		if is_taker:
			action = KICK_ACTIONS.get(restart_type, "THROW_IN") as String
		player.target.set_values(target.x, target.y)
		PlayerBodySystem.issue_action(player, action, [target.x, target.y], 0.18, true)
		player.position.x = clampf(player.position.x, (field["left"] as float) + 6.0, (field["right"] as float) - 6.0)
		player.position.y = clampf(player.position.y, (field["top"] as float) + 6.0, (field["bottom"] as float) - 6.0)
		var span: float = maxf(0.001, dt)
		player.velocity.set_values((player.position.x - previous_x) / span, (player.position.y - previous_y) / span)
		PlayerBodySystem.update_stamina(player, dt)
	return float(ready) / float(maxi(1, active))


# {
#   責務: [start_set_piece: セットプレーを開始します]
#   処理: [1: 交代・戦術の待ちを適用し予約キックを取り消す; 2: コーナー以外はコーナー局面を消し投げ手を空にする; 3: 再開の種類・チーム・位置を記録; 4: キッカーを選ぶ（GOAL_KICKはGK、CORNERは最も近い非GK、PENALTYはpenalty_kick_skill最大、他はfree_kick_skill-距離/4000最大）; 5: 配置し、コーナーなら攻守を並べる; 6: ボールを再開位置で静止させる; 7: 準備秒と再開回数を更新]
#   引数: [state: 試合状態; restart_type: 再開の種類; team: 再開するチーム; spot: 再開位置; rng: 試合乱数]
#   戻り値: [void: 退場者以外にキッカーの候補が居なければ何もしません]
#   副作用: [名簿・待ち・予約キック・再開状態・目標位置・ボール・準備秒・restart_countsを更新し、交代と戦術RANDOMのコーナーで乱数を消費します]
# }
static func start_set_piece(state: MatchState, restart_type: String, team: TeamState, spot: SimulationCoordinate, rng: ObservedMatchRandom) -> void:
	# 構造化の記録: セットプレー（コーナー・ゴールキック・フリーキック・PK・オフサイドの再開を含む）の開始でプレーが切れるため、先に決着させて保持を閉じます。
	MatchActionRecorder.end_play(state)
	SubstitutionSystem.apply_pending_manager_changes(state, "セットプレー", rng)
	var players: Dictionary = {}
	for side: TeamState in [state.home, state.away]:
		for player: PlayerState in side.players:
			players[player.identity] = player
	PendingKickSystem.cancel(state, players)
	if restart_type != "CORNER_KICK":
		CornerPhaseSystem.clear_corner_context(state)
	state.throw_in.clear()
	var active: Array[PlayerState] = []
	for player: PlayerState in team.players:
		if not player.sent_off:
			active.append(player)
	var taker: Variant = null
	if restart_type == "GOAL_KICK":
		taker = _keeper_of(team)
	elif restart_type == "CORNER_KICK":
		var nearest: float = INF
		for player: PlayerState in active:
			if not PassDecisionSystem.is_keeper(player) and _distance_squared(player, spot) < nearest:
				nearest = _distance_squared(player, spot)
				taker = player
	elif restart_type == "PENALTY_KICK":
		var best_skill: float = -INF
		for player: PlayerState in active:
			if (player.definition.normalized_stats["PenaltyKickSkill"] as float) > best_skill:
				best_skill = (player.definition.normalized_stats["PenaltyKickSkill"] as float)
				taker = player
	else:
		var best_score: float = -INF
		for player: PlayerState in active:
			var score: float = (player.definition.normalized_stats["FreeKickSkill"] as float) - sqrt(_distance_squared(player, spot)) / 4000.0
			if score > best_score:
				best_score = score
				taker = player
	if taker == null:
		return
	var approach: Variant = state.restart.get("approach")
	state.restart = {"type": restart_type, "team": team, "spot": _point(spot.x, spot.y), "taker": taker, "elapsed": 0.0,
		"approach": approach if approach != null else _point(0.0, 0.0), "stoppage_timer": 0.0}
	configure_set_piece_positions(state, restart_type, team, spot, taker as PlayerState)
	if restart_type == "CORNER_KICK":
		CornerPhaseSystem.arrange_corner_players(state, team, rng)
	var ball: BallState = state.ball
	ball.owner = null
	ball.intended = null
	ball.catch_forbidden = false
	ball.last_keeper_response = ""
	ball.velocity.set_values(0.0, 0.0, 0.0)
	ball.position.set_values(spot.x, spot.y, 0.0)
	ball.curve_acceleration = 0.0
	ball.curve_vector.set_values(0.0, 0.0)
	ball.knuckle_amplitude = 0.0
	ball.flight_type = "%s準備" % restart_type
	state.restart["stoppage_timer"] = STOPPAGE_SECONDS.get(restart_type, 1.20) as float
	state.restart_counts[restart_type] = (state.restart_counts.get(restart_type, 0) as int) + 1


# {
#   責務: [start_goal_line_restart: ゴールラインを出たボールからコーナーキックまたはゴールキックを始めます]
#   処理: [1: 左右どちらの外かで守備側・攻撃側を決める; 2: 最後に触れたのが守備側ならCORNER_KICK（ライン角、上下はボールのy）; 3: それ以外はGOAL_KICK（ライン内52の中央）; 4: 記録を追加し案内を出す]
#   引数: [state: 試合状態; rng: 試合乱数]
#   戻り値: [void]
#   副作用: [start_set_pieceの副作用に加え、イベント記録と案内表示（banner・banner_timer）を更新します]
# }
static func start_goal_line_restart(state: MatchState, rng: ObservedMatchRandom) -> void:
	var field: Dictionary = _field()
	var left: float = field["left"] as float
	var right: float = field["right"] as float
	var left_exit: bool = state.ball.position.x < left
	var defending: TeamState = state.home if left_exit else state.away
	var attacking: TeamState = state.away if left_exit else state.home
	var last_team: Variant = null
	if state.ball.last_touch != null:
		last_team = PassDecisionSystem.team_of(state, state.ball.last_touch)
	if last_team == defending:
		var corner_spot: SimulationCoordinate = _point(
			left if left_exit else right,
			(field["top"] as float) if state.ball.position.y < (field["center_y"] as float) else (field["bottom"] as float))
		start_set_piece(state, "CORNER_KICK", attacking, corner_spot, rng)
		state.events.append("%sのコーナーキック" % attacking.choice["short"], state.clock)
		state.clock.banner = "CORNER KICK"
		state.clock.banner_timer = 0.72
	else:
		var kick_spot: SimulationCoordinate = _point(left + 52.0 if left_exit else right - 52.0, field["center_y"] as float)
		start_set_piece(state, "GOAL_KICK", defending, kick_spot, rng)
		state.events.append("%sのゴールキック" % defending.choice["short"], state.clock)
		state.clock.banner = "GOAL KICK"
		state.clock.banner_timer = 0.72


# {
#   責務: [choose_open_set_piece_target: セットプレーで、味方の中から最も空いている受け手を選びます]
#   処理: [1: 相手の退場していない選手を集める; 2: キック能力と知性から判断値を求める; 3: 距離内の味方を順に、最寄りの相手との距離・前進量・距離で採点し、知性のぶれを足す; 4: 最高点の受け手を返す（同点は先の候補）]
#   引数: [state: 試合状態; taker: キッカー; skill: セットプレー技術; maximum_distance: 受け手までの最大距離; rng: 試合乱数]
#   戻り値: [Variant: 受け手のPlayerStateまたはnull]
#   副作用: [候補ごとに乱数を1回消費します]
# }
static func choose_open_set_piece_target(state: MatchState, taker: PlayerState, skill: float, maximum_distance: float, rng: ObservedMatchRandom) -> Variant:
	var team: TeamState = PassDecisionSystem.team_of(state, taker)
	var opponents: Array[PlayerState] = []
	for side: TeamState in [state.home, state.away]:
		if side == team:
			continue
		for player: PlayerState in side.players:
			if not player.sent_off:
				opponents.append(player)
	var intelligence: float = PlayerBodySystem.effective_intelligence(taker)
	var decision: float = IntelligenceRules.blended_judgment(skill, intelligence, 0.76)
	var candidates: Array[PlayerState] = []
	for player: PlayerState in team.players:
		if player != taker and not player.sent_off and sqrt(_distance_squared(player, taker.position)) <= maximum_distance:
			candidates.append(player)
	var best: Variant = null
	var best_score: float = -9999.0
	for candidate: PlayerState in candidates:
		var distance: float = sqrt(_distance_squared(candidate, taker.position))
		var openness: float = 150.0
		if not opponents.is_empty():
			openness = INF
			for opponent: PlayerState in opponents:
				openness = minf(openness, sqrt(_distance_squared(opponent, candidate.position)))
		var progress: float = (candidate.position.x - taker.position.x) * float(team.direction)
		var score: float = openness * (0.46 + decision * 0.72) + progress * (0.20 + decision * 0.34) - distance * 0.10
		score = IntelligenceRules.perceived_utility(score, intelligence, rng, 52.0)
		if score > best_score:
			best_score = score
			best = candidate
	return best


# {
#   責務: [update_set_piece: 準備の整ったセットプレーのキックを実行します]
#   処理: [1: 再開の種類・チーム・キッカーのいずれかが空なら何もしない; 2: ボールを再開位置へ置き経過秒を進める; 3: 選手を動かしレフェリーと待ち時間を進める; 4: レフェリー動作中・待ち中・キッカー未到着（接近位置から11超）・準備不足（到着割合0.62未満かつ4.2秒未満）なら戻る; 5: 種類ごとにスキル・コマンド・受け手を決める（FREE_KICKは魔術師のプレースキック、CORNER_KICKはアークカーブを試す）; 6: 受け手が無ければパス候補、味方の最寄りの順に探す; 7: 保持者をキッカーにしてキックを予約し、受け手へ強制のRECEIVE_PASSを発行; 8: 始まれば記録を足し再開状態を空にする]
#   引数: [state: 試合状態; dt: 経過秒; rng: 試合乱数]
#   戻り値: [void]
#   副作用: [ボール・選手・レフェリー・再開状態・目標位置・予約キック・イベント・コーナー局面秒・乱数を更新します]
# }
static func update_set_piece(state: MatchState, dt: float, rng: ObservedMatchRandom) -> void:
	var kind: String = state.restart.get("type", "") as String
	var team: Variant = state.restart.get("team")
	var taker_value: Variant = state.restart.get("taker")
	if kind.is_empty() or team == null or taker_value == null:
		return
	var attacking: TeamState = team as TeamState
	var taker: PlayerState = taker_value as PlayerState
	var spot: SimulationCoordinate = state.restart["spot"] as SimulationCoordinate
	state.ball.position.set_values(spot.x, spot.y, 0.0)
	state.restart["elapsed"] = (state.restart["elapsed"] as float) + dt
	var readiness: float = move_set_piece_players(state, dt)
	var referee_busy: bool = FoulSystem.update_referee(state, dt)
	state.restart["stoppage_timer"] = maxf(0.0, (state.restart["stoppage_timer"] as float) - dt)
	var approach: SimulationCoordinate = state.restart["approach"] as SimulationCoordinate
	var taker_ready: bool = sqrt(_distance_squared(taker, approach)) <= 11.0
	if referee_busy or (state.restart["stoppage_timer"] as float) > 0.0 or not taker_ready:
		return
	if readiness < 0.62 and (state.restart["elapsed"] as float) < 4.2:
		return
	var field: Dictionary = _field()
	var skill: float = 0.0
	var target: Variant = null
	var kick_command: String = "PASS"
	var display_command: String = "FREE_KICK"
	var contact_duration: float = PlayerBodySystem.kick_contact_time(taker) + 0.68
	if kind == "PENALTY_KICK":
		skill = PlayerBodySystem.effective_stat(taker, (taker.definition.normalized_stats["PenaltyKickSkill"] as float))
		kick_command = "SHOOT"
		display_command = "PENALTY_KICK"
	elif kind == "FREE_KICK":
		skill = PlayerBodySystem.effective_stat(taker, (taker.definition.normalized_stats["FreeKickSkill"] as float))
		var goal_line: float = (field["right"] as float) if attacking.direction == 1 else (field["left"] as float)
		var distance_to_goal: float = absf(goal_line - taker.position.x)
		var direct_quality: float = clampf(1.0 - distance_to_goal / (300.0 + skill * 155.0), 0.0, 1.0)
		var shot_execution: float = (PlayerBodySystem.effective_stat(taker, (taker.definition.normalized_stats["ShotAccuracy"] as float))
			+ PlayerBodySystem.effective_stat(taker, (taker.definition.normalized_stats["ShootingTechnique"] as float)) + skill) / 3.0
		if distance_to_goal <= 300.0 + skill * 155.0 and SkillSystem.try_activate(state, taker, "魔術師のプレースキック",
				0.32 + direct_quality * 0.66, shot_execution, rng, contact_duration, true):
			kick_command = "SHOOT"
		else:
			target = choose_open_set_piece_target(state, taker, skill, 260.0 + skill * 180.0, rng)
		display_command = "FREE_KICK"
	elif kind == "GOAL_KICK":
		skill = PlayerBodySystem.effective_stat(taker, (taker.definition.normalized_stats["GoalKickSkill"] as float))
		target = choose_open_set_piece_target(state, taker, skill, 280.0 + skill * 180.0, rng)
		display_command = "GOAL_KICK"
	elif kind == "CORNER_KICK":
		skill = PlayerBodySystem.effective_stat(taker, (taker.definition.normalized_stats["CornerKickSkill"] as float))
		var corner_shooting: float = (PlayerBodySystem.effective_stat(taker, (taker.definition.normalized_stats["ShotAccuracy"] as float))
			+ PlayerBodySystem.effective_stat(taker, (taker.definition.normalized_stats["ShootingTechnique"] as float)) + skill) / 3.0
		if SkillSystem.try_activate(state, taker, "アークカーブ", 0.22 + corner_shooting * 0.48, corner_shooting, rng, contact_duration, true):
			kick_command = "SHOOT"
		else:
			target = choose_open_set_piece_target(state, taker, skill, 690.0 + skill * 150.0, rng)
		display_command = "CORNER_KICK"
	if target == null and kick_command != "SHOOT":
		var chosen: Dictionary = PassDecisionSystem.choose_pass_target(
			state, taker, attacking.tactical_settings(taker)["pass_forward"] as float, rng)
		target = chosen["target"]
	if target == null and kick_command != "SHOOT":
		var nearest: float = INF
		for player: PlayerState in attacking.players:
			if player != taker and not player.sent_off and _distance_squared(player, taker.position) < nearest:
				nearest = _distance_squared(player, taker.position)
				target = player
	BallPossessionSystem.change_owner(state, taker, rng)
	var started: bool = false
	if kick_command == "SHOOT":
		var goal_x: float = (field["right"] as float) + 8.0 if attacking.direction == 1 else (field["left"] as float) - 8.0
		started = PendingKickSystem.begin(state, taker, "SHOOT", null, [goal_x, field["center_y"] as float], skill, display_command)
	elif target != null:
		var receiver: PlayerState = target as PlayerState
		var pass_command: String = "CROSS" if kind == "CORNER_KICK" else "PASS"
		started = PendingKickSystem.begin(state, taker, pass_command, receiver, [receiver.position.x, receiver.position.y], skill, display_command)
		PlayerBodySystem.issue_action(receiver, "RECEIVE_PASS", [receiver.position.x, receiver.position.y], PlayerBodySystem.kick_contact_time(taker) + 0.55, true)
	if started:
		var labels: Dictionary = {"FREE_KICK": "フリーキック", "PENALTY_KICK": "ペナルティキック", "GOAL_KICK": "ゴールキック", "CORNER_KICK": "コーナーキック"}
		state.events.append("%sの%s" % [taker.definition.name, labels[kind] as String], state.clock)
		# 構造化の記録（セットプレーを始めた選手が主体。狙った受け手がいれば副次の選手）。
		var set_piece_receiver: PlayerState = null
		if target is PlayerState:
			set_piece_receiver = target as PlayerState
		MatchActionRecorder.end_play(state)
		MatchActionRecorder.record(state, &"set_piece", PassDecisionSystem.team_of(state, taker), taker, set_piece_receiver, {"kind": kind})
		if kind == "CORNER_KICK":
			# コーナーの配置を短く保ち、守備側の接触後に反撃の出口を探せるようにする（Pythonと同じ）。
			state.corner["phase_timer"] = 9.0
		state.restart["type"] = ""
		state.restart["team"] = null
		state.restart["taker"] = null
		state.set_piece_targets.clear()
		state.restart["elapsed"] = 0.0
