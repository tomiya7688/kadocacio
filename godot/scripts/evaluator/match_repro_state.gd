# {
#   責務: [MatchReproState: 試合状態から、結果に関わる項目だけを比べやすい辞書にします（読み取りのみ）]
#   処理: [1: 両チームの得点・シュート・支配・戦術・選手の位置と行動を集める; 2: ボールの位置・速度・持ち主を集める; 3: 出来事の履歴と得点者・反則数を集める]
#   補足: [Python版 match_state_payload の対応する項目です。乱数の内部状態は比べないため、出来事と位置の一致で判定します]
# }
class_name MatchReproState
extends RefCounted


# {
#   責務: [capture: 試合状態の比較用の辞書を作ります]
#   処理: [1: 状態と試合時間を入れる; 2: 両チームを team_payload で入れる; 3: ボールと出来事と得点者と反則数を入れる]
#   引数: [state: 試合状態（読み取りのみ）]
#   戻り値: [Dictionary: state・game_time・home・away・ball・events・goal_scorers・foul_count]
# }
static func capture(state: MatchState) -> Dictionary:
	return {
		"state": state.clock.state,
		"game_time": state.clock.game_time,
		"home": team_payload(state.home, state),
		"away": team_payload(state.away, state),
		"ball": ball_payload(state),
		"events": state.events.after(0),
		"goal_scorers": state.goal_scorers.duplicate(true),
		"foul_count": state.foul_count,
	}


# {
#   責務: [team_payload: 一方のチームの結果に関わる項目を辞書にします]
#   処理: [1: 得点・シュート・支配・戦術を入れる; 2: 選手ごとに位置・スタミナ・行動・退場を配列にして入れる]
#   引数: [team: チーム状態; state: 試合状態（持ち主の判定に使う）]
#   戻り値: [Dictionary: score・shots・possession・tactic・players]
# }
static func team_payload(team: TeamState, _state: MatchState) -> Dictionary:
	var players: Array = []
	for player: PlayerState in team.players:
		players.append([player.definition.number, player.position.x, player.position.y, player.position.z,
			player.stamina, str(player.body.action_command), player.sent_off])
	return {"score": team.score, "shots": team.shots, "possession": team.possession, "tactic": team.tactic, "players": players}


# {
#   責務: [ball_payload: ボールの位置・速度・持ち主を配列にします]
#   処理: [1: 位置と速度の成分を入れる; 2: 持ち主がいれば [側, 背番号] を入れ、いなければ null にする]
#   引数: [state: 試合状態]
#   戻り値: [Array: [x, y, 速度x, 速度y, z, 持ち主]]
# }
static func ball_payload(state: MatchState) -> Array:
	var owner: PlayerState = state.ball.owner
	var owner_id: Variant = null
	if owner != null:
		owner_id = ["home" if state.home.players.has(owner) else "away", owner.definition.number]
	return [state.ball.position.x, state.ball.position.y, state.ball.velocity.x, state.ball.velocity.y, state.ball.position.z, owner_id]


# {
#   責務: [digest: 出来事の履歴を固定の書式で文字列にし、そのSHA-256を返します]
#   処理: [1: 出来事の配列を鍵の順を揃えたJSONにする; 2: 文字列のSHA-256を返す]
#   引数: [events: 出来事の辞書の配列]
#   戻り値: [String: 64桁の16進数]
# }
static func digest(events: Array) -> String:
	return JSON.stringify(events, "", true).sha256_text()
