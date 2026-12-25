# {
#   責務: [MatchFrameReader: 試合核の状態を、表示用の軽い値へ読み取るだけの入口です]
#   フィールド: []
#   補足: [毎フレームのobserveは全状態を複製して重いため、LeagueMatchSimulatorと同じくkernel._stateを直接読みます。書き換えはしません。試合状態を参照するのはこのクラスだけです]
# }
class_name MatchFrameReader
extends RefCounted


# {
#   責務: [read: 現在の試合状態を新しいMatchFrameへ写します]
#   処理: [1: 得点・時計・案内・停止と速度を写します; 2: ボールと両チームの選手の座標を写します]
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
	frame.ball = Vector3(state.ball.position.x, state.ball.position.y, state.ball.position.z)
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			var item: MatchFramePlayer = MatchFramePlayer.new()
			item.side = team.side
			item.number = player.definition.number
			item.position = Vector3(player.position.x, player.position.y, player.body.z)
			item.velocity = Vector2(player.velocity.x, player.velocity.y)
			item.direction = player.direction
			item.sent_off = player.sent_off
			frame.players.append(item)
	return frame
