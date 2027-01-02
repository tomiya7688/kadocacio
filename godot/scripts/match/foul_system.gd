# {
#   責務: [FoulSystem: 反則の判定・再開の準備・レフェリーの進行を担当します]
#   補足: [Pythonのfoul_is_penalty・call_foul・update_refereeと同じ式・同じ順序です。反則の起こりやすさ（接触からfoul_chanceで抽選し危険度を求める処理）は#128の残りで、call_foulへ危険度を渡す側が担当します。update_set_piece（キックの実行）・スローイン・監督判断は未移行です]
# }
class_name FoulSystem
extends RefCounted

const PENALTY_AREA_DEPTH: float = 400.0
const PENALTY_AREA_WIDTH: float = 760.0
const PENALTY_SPOT_DISTANCE: float = 240.0


# {
#   責務: [foul_is_penalty: 反則位置が守備側のペナルティエリア内かを返します]
#   処理: [1: yが中央から幅の半分以内か調べる; 2: 守備側の向きが+1なら左端から深さ以内、-1なら右端から深さ以内のxを真とする（境界を含む）]
#   引数: [defending: 反則をした側のチーム; spot: 反則位置]
#   戻り値: [bool: ペナルティエリア内ならtrue]
# }
static func foul_is_penalty(defending: TeamState, spot: SimulationCoordinate) -> bool:
	var field: Dictionary = SetPieceSystem._field()
	var in_height: bool = absf(spot.y - (field["center_y"] as float)) <= PENALTY_AREA_WIDTH / 2.0
	if defending.direction == 1:
		return in_height and spot.x <= (field["left"] as float) + PENALTY_AREA_DEPTH
	return in_height and spot.x >= (field["right"] as float) - PENALTY_AREA_DEPTH


# {
#   責務: [call_foul: 反則を宣告し、ボールを止めて再開（PKまたはFK）とレフェリーの動きを準備します]
#   処理: [1: 位置は被反則者の位置、PKなら守備側ゴール前のPK点; 2: カードを抽選しイエロー2枚目はREDへ; 3: REDなら退場、カードありならcard_count加算、foul_count加算; 4: 予約キックを取り消しボールを止めて「種別+準備」にする; 5: キッカーを選ぶ（PKはPK能力最大、他はFK能力-距離/4000最大。退場者は除く）; 6: 再開状態とセットプレー配置を設定; 7: レフェリーの目標・待ち（カードありは0.72、なしは0.34）・カード・対象を設定; 8: 停止時間・再開回数・イベント・案内を更新]
#   引数: [state: 試合状態; offender: 反則をした選手; victim: 反則を受けた選手; dangerousness: 危険度（呼び出し側が渡す）; rng: 試合乱数（カード抽選で1回消費）]
#   戻り値: [void]
#   副作用: [乱数を1回消費します。選手のカード・退場、試合の反則数・カード数・再開・レフェリー・ボール・案内・イベントを更新します]
#   エラー: [被反則者側に退場していない選手がいない場合、Pythonは例外ですがここでは再開状態の設定前に戻ります]
# }
static func call_foul(state: MatchState, offender: PlayerState, victim: PlayerState, dangerousness: float, rng: ObservedMatchRandom) -> void:
	# 構造化の記録: 反則でプレーが切れるため、届くのを待つパスを決着させて保持を閉じます（再開の配置より前）。
	MatchActionRecorder.end_play(state)
	var field: Dictionary = SetPieceSystem._field()
	var spot: SimulationCoordinate = SimulationCoordinate.new()
	spot.set_values(victim.position.x, victim.position.y)
	var offender_team: TeamState = state.home if offender in state.home.players else state.away
	var victim_team: TeamState = state.home if victim in state.home.players else state.away
	var restart_type: String = "PENALTY_KICK" if foul_is_penalty(offender_team, spot) else "FREE_KICK"
	var restart_spot: SimulationCoordinate = SimulationCoordinate.new()
	restart_spot.set_values(spot.x, spot.y)
	if restart_type == "PENALTY_KICK":
		restart_spot.set_values(
			(field["right"] as float) - PENALTY_SPOT_DISTANCE if victim_team.direction == 1 else (field["left"] as float) + PENALTY_SPOT_DISTANCE,
			field["center_y"] as float)
	var card: String = PhysicalRules.choose_card(PlayerBodySystem.effective_stat(offender, (offender.definition.normalized_stats["SafePlay"] as float)), dangerousness, rng)
	if card == "YELLOW":
		offender.yellow_cards += 1
		if offender.yellow_cards >= 2:
			card = "RED"
	if card == "RED":
		offender.sent_off = true
		# 退場した選手から押し上げの印を外し、残りの出場中の守備へ付け直します。
		MatchTacticsTable.refresh_outside_backs(offender_team)
	if not card.is_empty():
		state.card_count += 1
		# カードの出来事を記録します（判定は変えず、記録の有効時だけ加わります）。
		MatchActionRecorder.record(state, &"card", offender_team, offender, null, {"card": card})
	state.foul_count += 1
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	PendingKickSystem.cancel(state, players)
	var ball: BallState = state.ball
	ball.owner = null
	ball.intended = null
	ball.catch_forbidden = false
	ball.last_keeper_response = ""
	ball.velocity.set_values(0.0, 0.0, 0.0)
	ball.position.set_values(restart_spot.x, restart_spot.y, 0.0)
	ball.curve_acceleration = 0.0
	ball.curve_vector.set_values(0.0, 0.0)
	ball.knuckle_amplitude = 0.0
	ball.flight_type = "%s準備" % restart_type
	var taker: PlayerState = null
	var best: float = -INF
	for player: PlayerState in victim_team.players:
		if player.sent_off:
			continue
		var score: float
		if restart_type == "PENALTY_KICK":
			score = (player.definition.normalized_stats["PenaltyKickSkill"] as float)
		else:
			var dx: float = player.position.x - spot.x
			var dy: float = player.position.y - spot.y
			score = (player.definition.normalized_stats["FreeKickSkill"] as float) - sqrt(dx * dx + dy * dy) / 4000.0
		if score > best:
			best = score
			taker = player
	if taker == null:
		return
	var approach: Variant = state.restart.get("approach")
	var stored_spot: SimulationCoordinate = SimulationCoordinate.new()
	stored_spot.set_values(restart_spot.x, restart_spot.y)
	var empty_approach: SimulationCoordinate = SimulationCoordinate.new()
	state.restart = {"type": restart_type, "team": victim_team, "spot": stored_spot, "taker": taker, "elapsed": 0.0,
		"approach": approach if approach != null else empty_approach, "stoppage_timer": 0.0}
	SetPieceSystem.configure_set_piece_positions(state, restart_type, victim_team, restart_spot, taker)
	state.referee_target.set_values(
		offender.position.x * 0.5 + victim.position.x * 0.5, offender.position.y * 0.5 + victim.position.y * 0.5)
	state.referee_active = true
	state.referee_timer = 0.72 if not card.is_empty() else 0.34
	state.referee_card = card
	state.referee_player = offender
	state.restart["stoppage_timer"] = 1.45 if restart_type == "PENALTY_KICK" else 1.35
	state.restart_counts[restart_type] = (state.restart_counts.get(restart_type, 0) as int) + 1
	var card_label: String = " レッドカード" if card == "RED" else " イエローカード" if card == "YELLOW" else ""
	state.events.append("%sのファウル%s" % [offender.definition.name, card_label], state.clock)
	state.clock.banner = "PENALTY" if restart_type == "PENALTY_KICK" else "FREE KICK"
	state.clock.banner_timer = 0.85


# {
#   責務: [update_referee: レフェリーを目標へ動かし、動作中かを返します]
#   処理: [1: 非活動ならfalse; 2: 目標までの距離が13を超えるなら145*dtを上限に近づけてtrue; 3: 以内なら待ち時間を減らし、0で非活動にする; 4: 活動中かを返す]
#   引数: [state: 試合状態; dt: 経過秒]
#   戻り値: [bool: 移動中または待機中ならtrue]
#   副作用: [レフェリーの位置・待ち時間・活動状態を更新します]
# }
static func update_referee(state: MatchState, dt: float) -> bool:
	if not state.referee_active:
		return false
	var mx: float = state.referee_target.x - state.referee_position.x
	var my: float = state.referee_target.y - state.referee_position.y
	var distance: float = sqrt(mx * mx + my * my)
	if distance > 13.0:
		var step: float = minf(distance, 145.0 * dt)
		if mx * mx + my * my >= 0.0001:
			state.referee_position.set_values(state.referee_position.x + mx / distance * step, state.referee_position.y + my / distance * step)
		return true
	state.referee_timer = maxf(0.0, state.referee_timer - dt)
	if state.referee_timer <= 0.0:
		state.referee_active = false
	return state.referee_active
