# {
#   責務: [MatchFrameReader: 試合核の状態を、表示用の軽い値へ読み取るだけの入口です]
#   フィールド: []
#   補足: [毎フレームのobserveは全状態を複製して重いため、LeagueMatchSimulatorと同じくkernel._stateを直接読みます。書き換えはしません。試合状態を参照するのはこのクラスだけです]
# }
class_name MatchFrameReader
extends RefCounted


# {
#   責務: [read: 現在の試合状態を新しいMatchFrameへ写します]
#   処理: [1: 得点・時計・案内・停止と速度を写します; 2: ボールと両チームの選手の座標と身体の姿勢の値を写します; 3: ボール保持者だけ名前・行動・体力の残量比を写します]
#   引数: [kernel: 開始済みの試合核]
#   戻り値: [MatchFrame: 演算と共有しない値。時間と乱数は進めません]
# }
static func read(kernel: MatchKernel) -> MatchFrame:
	var state: MatchState = kernel._state
	var frame: MatchFrame = MatchFrame.new()
	frame.step = state.step
	frame.home_short = state.home.choice["short"] as String
	frame.away_short = state.away.choice["short"] as String
	frame.home_score = state.home.score
	frame.away_score = state.away.score
	frame.game_time = state.clock.game_time
	frame.phase = state.clock.state
	frame.banner = state.clock.banner
	frame.banner_timer = state.clock.banner_timer
	frame.second_half = state.clock.halftime_done
	frame.paused = state.paused
	frame.speed = state.speed_multiplier
	frame.home_shots = state.home.shots
	frame.away_shots = state.away.shots
	frame.home_possession = state.home.possession
	frame.away_possession = state.away.possession
	frame.simulation_elapsed = state.clock.simulation_elapsed
	frame.referee = Vector2(state.referee_position.x, state.referee_position.y)
	frame.referee_active = state.referee_active
	frame.referee_card = state.referee_card
	frame.referee_walking = _referee_walking(state)
	frame.kickoff_preview = state.clock.state == "PLAYING" and state.clock.banner == "KICK OFF" and state.clock.banner_timer > 0.0 and state.clock.game_time <= 0.0001
	frame.ball = Vector3(state.ball.position.x, state.ball.position.y, state.ball.position.z)
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			var item: MatchFramePlayer = MatchFramePlayer.new()
			item.side = team.side
			item.number = player.definition.number
			item.position = Vector3(player.position.x, player.position.y, player.body.z)
			item.velocity = Vector2(player.velocity.x, player.velocity.y)
			item.direction = player.direction
			var body: PlayerBodyState = player.body
			item.kick_progress = body.kick_motion_progress
			item.heading_motion = body.heading_motion
			item.heading_timer = body.heading_motion_timer
			item.heading_direction = Vector2(body.heading_direction_x, body.heading_direction_y)
			item.fallen_timer = body.fallen_timer
			item.relax_timer = body.relax_timer
			item.slide_timer = body.slide_timer
			item.slide_direction = Vector2(body.slide_direction_x, body.slide_direction_y)
			item.knockback_timer = body.knockback_timer
			item.knockback_velocity = Vector2(body.knockback_velocity.x, body.knockback_velocity.y)
			item.sent_off = player.sent_off
			item.owner = state.ball.owner == player
			if item.owner:
				item.name = player.definition.name
				item.action_label = MatchOwnerLabel.action_label(player.body.action_command, player.body.skill_command, player.body.technique_command, player.body.last_trap_style)
				item.stamina_ratio = clampf(PlayerBodySystem.stamina_ratio(player), 0.0, 1.0)
			frame.players.append(item)
	return frame


# {
#   責務: [_referee_walking: 審判が提示の最中に目標へ向かって歩いているかを返します]
#   処理: [1: 提示中でなければ歩かない; 2: 目標までの距離が1単位を超えるかを確かめる]
#   引数: [state: 試合の状態]
#   戻り値: [bool: 歩いている最中ならtrue]
# }
static func _referee_walking(state: MatchState) -> bool:
	if not state.referee_active:
		return false
	var dx: float = state.referee_target.x - state.referee_position.x
	var dy: float = state.referee_target.y - state.referee_position.y
	return dx * dx + dy * dy > 1.0


# {
#   責務: [read_prediction: 開始前の両チームの勝敗予想を読み、試合の状態は変えずに計算します]
#   処理: [1: 試合状態を予想の規則へ渡す; 2: 結果の辞書をそのまま返す]
#   引数: [kernel: 開始済みの試合核]
#   戻り値: [Dictionary: MatchPredictionRules.forecastの結果（validがfalseなら予想なし）]
# }
static func read_prediction(kernel: MatchKernel) -> Dictionary:
	return MatchPredictionRules.forecast(kernel._state)


# {
#   責務: [read_log_after: 指定した連番より後に増えたイベントだけを返します]
#   処理: [1: 連番が変わっていなければ空を返す; 2: 増えた分だけをイベント記録から取り出す]
#   引数: [kernel: 開始済みの試合核; sequence: 画面が既に表示した最後の連番]
#   戻り値: [Array[Dictionary]: sequence・game_time・textを持つ新しいイベント（古い順）]
# }
static func read_log_after(kernel: MatchKernel, sequence: int) -> Array[Dictionary]:
	if kernel._state.events.last_sequence() <= sequence:
		return []
	return kernel._state.events.after(sequence)


# {
#   責務: [read_player_rows: 両チームの選手の一覧に必要な値を読みます（一覧を開いている時だけ呼びます）]
#   処理: [1: HOME、AWAYの順に選手ごとの背番号・役割・名前・状態・スタミナを集める; 2: ボールの保持者の印を付ける; 3: 元の能力から能力ランクの文字を付ける（試合中の消耗では変わりません）]
#   引数: [kernel: 開始済みの試合核]
#   戻り値: [Array[Dictionary]: 選手ごとの表示用の値]
# }
static func read_player_rows(kernel: MatchKernel) -> Array[Dictionary]:
	var state: MatchState = kernel._state
	var rows: Array[Dictionary] = []
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			rows.append({
				"side": team.side, "number": player.definition.number, "role": MatchTeamForecast.role_of(player),
				"name": player.definition.name, "player_type": player.definition.player_type,
				"sent_off": player.sent_off, "yellow_cards": player.yellow_cards,
				"stamina": player.stamina, "stamina_max": player.stamina_max,
				"stamina_ratio": clampf(PlayerBodySystem.stamina_ratio(player), 0.0, 1.0),
				"owner": state.ball.owner == player,
				"grade_text": TeamRank.compact_text(player.definition.raw),
			})
	return rows
