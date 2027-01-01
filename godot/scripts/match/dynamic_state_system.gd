# {
#   責務: [DynamicStateSystem: 保持の停滞・選手の動的状態（個人戦術・自信・忠実さ・積極性・ゾーン認識・位置認識・警戒度）・縦方向の運動を一刻みぶん進めます]
#   補足: [Pythonのscripts/match/match_engine.pyのupdate_possession_stagnation（1347行）・update_dynamic_player_states（950行）・update_vertical_motion（2854行）と同じ式・順序・乱数消費順です。乱数は試合専用の一本だけを使います（Pythonのteam.rngは試合のrngと同じ物です）]
# }
class_name DynamicStateSystem
extends RefCounted
## Possession stagnation, dynamic player states and vertical motion (#130).


# {
#   責務: [_clamp: Pythonのclamp（max(下限, min(上限, 値))）と同じ丸めを行います]
#   処理: [1: 上限と値の小さい方を取り; 2: 下限との大きい方を返す]
#   引数: [value: 値; low: 下限; high: 上限]
#   戻り値: [float: 丸めた値]
# }
static func _clamp(value: float, low: float, high: float) -> float:
	return maxf(low, minf(high, value))


# {
#   責務: [update_possession_stagnation: 保持が同じ付近に留まっている秒数を数えます]
#   処理: [1: 保持者がいなければ毎秒3.0で減らして基準保持者を消す; 2: 保持者が変わったら基準位置をその位置へ移して0へ戻す; 3: 基準位置から92以内なら加算（上限12）; 4: 離れたら基準位置を移して毎秒2.2で減らす]
#   引数: [state: 試合状態; dt: 経過秒; _rng: 未使用]
#   戻り値: [void]
#   副作用: [possession_stagnation・possession_anchor・possession_anchor_ownerを更新します。乱数は使いません]
# }
static func update_possession_stagnation(state: MatchState, dt: float, _rng: Object = null) -> void:
	var owner: PlayerState = state.ball.owner
	if owner == null:
		state.possession_stagnation = maxf(0.0, state.possession_stagnation - dt * 3.0)
		state.possession_anchor_owner = null
		return
	if owner != state.possession_anchor_owner:
		state.possession_anchor_owner = owner
		state.possession_anchor.set_values(owner.position.x, owner.position.y)
		state.possession_stagnation = 0.0
		return
	var anchor_distance: float = sqrt((owner.position.x - state.possession_anchor.x) * (owner.position.x - state.possession_anchor.x) + (owner.position.y - state.possession_anchor.y) * (owner.position.y - state.possession_anchor.y))  # PlaneMath.distance の展開
	if anchor_distance <= 92.0:
		state.possession_stagnation = minf(12.0, state.possession_stagnation + dt)
	else:
		state.possession_anchor.set_values(owner.position.x, owner.position.y)
		state.possession_stagnation = maxf(0.0, state.possession_stagnation - dt * 2.2)


# {
#   責務: [update_vertical_motion: 退場していない全選手の縦方向の運動（ジャンプ・着地）を進めます]
#   処理: [1: HOME→AWAYの名簿順に、退場者を除いてPlayerBodySystem.update_verticalを呼ぶ]
#   引数: [state: 試合状態; dt: 経過秒; _rng: 未使用]
#   戻り値: [void]
#   副作用: [各選手の高さ・縦速度・ジャンプ待ち・転倒を更新します]
# }
static func update_vertical_motion(state: MatchState, dt: float, _rng: Object = null) -> void:
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			if player.sent_off:
				continue
			PlayerBodySystem.update_vertical(player, dt)


# {
#   責務: [update_dynamic_player_states: 0.40秒（判断周期倍率を掛ける）ごとに、全選手の個人戦術・自信・忠実さ・積極性・認識・相手への警戒度を更新します]
#   処理: [1: 残り秒をdtで減らし、正なら何もしない; 2: 周期を残り秒へ足し、終盤度を求める; 3: チームごとに得点差と保持を求め、各選手（退場者も含む）で、RANDOMなら個人戦術を抽選・NO_INSTRUCTIONなら効用で選び・基本戦術ならチーム戦術を写す; 4: 自信・忠実さ・積極性・ゾーン認識・位置認識を目標へ寄せる; 5: 相手全員（退場者も含む）の脅威に知性の低さに応じたぶれを足して警戒度を寄せる]
#   引数: [state: 試合状態; dt: 経過秒; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [dynamic_state_timerと各選手のpersonal_tactic・personal_tactic_timer・confidence・tactical_loyalty・aggressiveness・zone_awareness・position_awareness・alertness・戦術係数キャッシュを更新し、乱数を消費します]
# }
static func update_dynamic_player_states(state: MatchState, dt: float, rng: Object) -> void:
	state.dynamic_state_timer -= dt
	if state.dynamic_state_timer > 0.0:
		return
	var interval: float = 0.40 * state.ai_rethink_multiplier
	state.dynamic_state_timer += interval
	var match_seconds: float = (MatchProtocol.values()["kernel"] as Dictionary)["match_seconds"] as float
	var late_match: float = (maxf(0.0, minf(1.0, float((state.clock.game_time - match_seconds * 0.64) / (match_seconds * 0.36)))))  # 展開: _clamp
	for team: TeamState in [state.home, state.away]:
		var opponent_team: TeamState = state.away if team == state.home else state.home
		var score_delta: int = team.score - opponent_team.score
		var has_ball: bool = state.ball.owner != null and PassDecisionSystem.team_of(state, state.ball.owner) == team
		for player: PlayerState in team.players:
			_update_tactic(team, player, score_delta, late_match, interval, rng)
			_update_mood(state, team, player, score_delta, late_match, has_ball)
			_update_alertness(state, player, opponent_team, rng)


# {
#   責務: [_update_tactic: 個人戦術の残り秒を減らし、チーム戦術に応じて個人戦術を決めます]
#   処理: [1: 残り秒を周期ぶん減らす; 2: RANDOMで尽きたら基本戦術を抽選し残り秒を4〜11秒で抽選; 3: NO_INSTRUCTIONで尽きたら得点差・終盤・自信・役割から5戦術の効用を作って選び、残り秒を3.5〜7.5秒で抽選; 4: 基本戦術ならそれを写す]
#   引数: [team: チーム; player: 選手; score_delta: 得点差; late_match: 終盤度; interval: 周期; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [personal_tacticとpersonal_tactic_timerを更新し、乱数を消費します]
# }
static func _update_tactic(team: TeamState, player: PlayerState, score_delta: int, late_match: float, interval: float, rng: Object) -> void:
	player.personal_tactic_timer -= interval
	if team.tactic == "RANDOM" and player.personal_tactic_timer <= 0.0:
		player.personal_tactic = rng.call("choice", TeamState.BASE_TACTIC_KEYS) as String
		player.personal_tactic_timer = rng.call("uniform", 4.0, 11.0) as float
	elif team.tactic == "NO_INSTRUCTION" and player.personal_tactic_timer <= 0.0:
		var attack_need: float = _clamp(-score_delta * 0.26 + late_match * maxi(0, -score_delta) * 0.34, -0.25, 0.72)
		var protect_need: float = _clamp(score_delta * 0.22 + late_match * maxi(0, score_delta) * 0.34, -0.25, 0.70)
		var role: String = (player.definition.slot as Array)[0] as String
		var role_attack: float = 0.13 if role == "FW" else (-0.08 if role == "GK" else 0.0)
		var role_defend: float = 0.15 if role in ["DF", "GK"] else -0.06
		var utilities: Dictionary = {
			"ULTRA_ATTACK": 0.18 + attack_need * 0.72 + player.confidence * 0.18 + role_attack,
			"ATTACK": 0.38 + attack_need * 0.55 + player.confidence * 0.10 + role_attack,
			"BALANCE": 0.58 + (1.0 - late_match) * 0.10,
			"DEFEND": 0.38 + protect_need * 0.55 + role_defend,
			"ULTRA_DEFEND": 0.16 + protect_need * 0.72 + role_defend,
		}
		player.personal_tactic = IntelligenceRules.choose_utility_action(utilities, PlayerBodySystem.effective_intelligence(player), rng)
		player.personal_tactic_timer = rng.call("uniform", 3.5, 7.5) as float
	elif team.tactic in TeamState.BASE_TACTIC_KEYS:
		player.personal_tactic = team.tactic


# {
#   責務: [_update_mood: 自信・忠実さ・積極性・ゾーン認識・位置認識を目標値へ少しずつ寄せます]
#   処理: [1: 自信は基準値と得点差と保持から; 2: 忠実さは選手の戦術規律と終盤の得点差（RANDOMは下げる）から; 3: 積極性は行動傾向・自信・戦術の押上げ・終盤の焦りから; 4: ゾーン認識と位置認識は忠実さ・知性・積極性・RANDOMの乱れから]
#   引数: [state: 試合状態; team: チーム; player: 選手; score_delta: 得点差; late_match: 終盤度; has_ball: 自チームが保持しているか]
#   戻り値: [void]
#   副作用: [confidence・tactical_loyalty・aggressiveness・zone_awareness・position_awarenessと戦術係数キャッシュを更新します]
# }
static func _update_mood(_state: MatchState, team: TeamState, player: PlayerState, score_delta: int, late_match: float, has_ball: bool) -> void:
	var confidence_target: float = (maxf(0.05, minf(0.98, float((player.definition.normalized_stats["Confidence"] as float) + score_delta * 0.035 + (0.018 if has_ball else -0.006)))))  # 展開: _clamp
	player.confidence += (confidence_target - player.confidence) * 0.012
	var loyalty_target: float = player.definition.tactical_discipline
	loyalty_target += (maxf(-0.18, minf(0.14, float(score_delta * late_match * 0.06))))  # 展開: _clamp
	if team.tactic == "RANDOM":
		loyalty_target -= 0.22
	player.tactical_loyalty += ((maxf(0.0, minf(1.0, float(loyalty_target)))) - player.tactical_loyalty) * 0.08  # 展開: _clamp
	var style_drive: float = (PlayerBodySystem.behavior(player, "pressing") + PlayerBodySystem.behavior(player, "overlap")
		+ PlayerBodySystem.behavior(player, "diagonal_run") + PlayerBodySystem.behavior(player, "run_into_space")
		+ PlayerBodySystem.behavior(player, "goal_poaching")) / 5.0
	var tactic: Dictionary = team.tactical_settings(player)
	var tactic_drive: float = (maxf(0.0, minf(1.0, float(((tactic["push"] as float) - 0.52) / 0.48))))
	var urgency: float = (maxf(-0.16, minf(0.30, float(-score_delta * late_match * 0.14))))
	var aggression_target: float = (maxf(0.08, minf(0.98, float(0.24 + style_drive * 0.28 + player.confidence * 0.24 + tactic_drive * 0.16 + urgency))))  # 展開: _clamp
	player.aggressiveness += (aggression_target - player.aggressiveness) * 0.10
	var random_disorder: float = 0.17 if team.tactic == "RANDOM" else 0.0
	var intelligence: float = PlayerBodySystem.effective_intelligence(player)
	var zone_target: float = (maxf(0.05, minf(0.98, float(0.18 + player.tactical_loyalty * 0.53 + intelligence * 0.25 - player.aggressiveness * 0.10 - random_disorder))))
	var position_target: float = (maxf(0.05, minf(0.98, float(0.20 + player.tactical_loyalty * 0.49 + intelligence * 0.23 - player.aggressiveness * 0.12 - random_disorder))))  # 展開: _clamp
	player.zone_awareness += (zone_target - player.zone_awareness) * 0.12
	player.position_awareness += (position_target - player.position_awareness) * 0.12


# {
#   責務: [_update_alertness: 相手全員への警戒度を、脅威と知覚のぶれから寄せます]
#   処理: [1: 相手の能力・自信・攻撃進行度から脅威を求め; 2: 保持者なら加算し、距離が近いほど加算; 3: 知性が低いほど大きいぶれを1回抽選して足し0.02..1へ丸め; 4: 現在値（無ければ0.50）から0.18の割合で寄せる]
#   引数: [state: 試合状態; player: 選手; opponent_team: 相手チーム; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [alertness（相手の識別名から値）を更新し、相手一人につき乱数を1回消費します]
# }
static func _update_alertness(state: MatchState, player: PlayerState, opponent_team: TeamState, rng: Object) -> void:
	var intelligence: float = PlayerBodySystem.effective_intelligence(player)
	# 相手チームの向きと表の左右端から、team_progress と同じ式（右端は左+幅、幅は右端-左）で進行度を求める
	var rect: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var field_left: float = rect[0] as float
	var field_right: float = field_left + (rect[2] as float)
	var field_width: float = field_right - field_left
	var forward: bool = opponent_team.direction == 1
	var ball_owner: PlayerState = state.ball.owner
	var player_x: float = player.position.x
	var player_y: float = player.position.y
	for opponent: PlayerState in opponent_team.players:
		var stats: Dictionary = opponent.definition.normalized_stats
		var opponent_x: float = opponent.position.x
		var progress: float = (opponent_x - field_left) / field_width if forward else (field_right - opponent_x) / field_width
		var threat: float = (stats["ShootingTechnique"] as float) * 0.24 + (stats["ShotPower"] as float) * 0.16 \
			+ (stats["PassingTechnique"] as float) * 0.17 + (stats["DribbleTechnique"] as float) * 0.18 \
			+ opponent.confidence * 0.12 \
			+ progress * 0.13
		if ball_owner == opponent:
			threat += 0.24
		var dx: float = player_x - opponent_x
		var dy: float = player_y - opponent.position.y
		# 展開: _clamp
		threat += (maxf(0.0, minf(1.0, float(1.0 - sqrt(dx * dx + dy * dy) / 620.0)))) * 0.12  # PlaneMath.distance の展開
		var perception_noise: float = (rng.call("uniform", -0.20, 0.20) as float) * (1.0 - intelligence)
		var target_alertness: float = (maxf(0.02, minf(1.0, float(threat + perception_noise))))  # 展開: _clamp
		var current: float = player.alertness.get(opponent.identity, 0.50) as float
		player.alertness[opponent.identity] = current + (target_alertness - current) * 0.18
