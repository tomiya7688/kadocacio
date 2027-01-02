# {
#   責務: [PositioningSystem: 選手の陣形上の基準位置（shape_position）を戦術・ゾーン・ボール位置から求めます]
#   補足: [Pythonのscripts/match/match_engine.pyのshape_positionとprogress_to_world_xと同じ式です。Pythonの結果キャッシュは持たず毎回計算します。configure_set_piece_positions・move_set_piece_players・start_set_piece・反則・交代・update_set_pieceは未移行です（#129）。攻撃進行度はPassDecisionSystem.team_progressを使います]
# }
class_name PositioningSystem
extends RefCounted
## Formation base position ported from Match.shape_position (#129, first stage).


# {
#   責務: [_clamp: Pythonのclamp（max(下限, min(上限, 値))）と同じ丸めを行います]
#   処理: [1: 上限と値の小さい方を取り; 2: 下限との大きい方を返す。下限が上限より大きくてもPythonと同じ結果]
#   引数: [value: 値; low: 下限; high: 上限]
#   戻り値: [float: 丸めた値]
# }
static func _clamp(value: float, low: float, high: float) -> float:
	return maxf(low, minf(high, value))


# {
#   責務: [progress_to_world_x: チームの攻撃進行度を世界のx座標へ変えます]
#   処理: [1: 攻撃方向が右なら左端から; 2: 左向きなら右端から進行度ぶん進める]
#   引数: [direction: 攻撃方向（1か-1）; progress: 攻撃進行度]
#   戻り値: [float: 世界のx座標]
# }
static func progress_to_world_x(direction: int, progress: float) -> float:
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var left: float = field[0] as float
	var width: float = field[2] as float
	if direction == 1:
		return left + progress * width
	return (left + width) - progress * width


# {
#   責務: [shape_position: 選手の陣形上の基準位置を返します]
#   処理: [1: 戦術係数とゾーン手前・奥から基準進行度を求める; 2: ボール進行度がゾーンの外なら後退・前進、中なら中心への緩い追従でずらし、ゾーン認識で弱める; 3: 保持中は前進分を足し、カウンター中はさらに足す; 4: ボールへ寄せた柔軟な進行度へ位置認識の割合で戻し、徘徊のずれを足して0.045..0.955へ丸める; 5: 非保持でカテナチオ中は守備能力から下げる; 6: 横位置は配置の縦比率を幅係数で広げ、ボールの縦位置への寄りと徘徊を足す; 7: カテナチオ中は中央へ寄せる; 8: ピッチ端から余白を残して丸める]
#   引数: [state: 試合状態（ボールとカウンター・カテナチオの残り秒）; player: 対象の選手; has_possession: 自チームがボールを保持しているか]
#   戻り値: [SimulationCoordinate: 基準位置（新しい座標。選手や状態は変更しません）]
# }
static func shape_position(state: MatchState, player: PlayerState, has_possession: bool) -> SimulationCoordinate:
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var left: float = field[0] as float
	var top: float = field[1] as float
	var width: float = field[2] as float
	var height: float = field[3] as float
	var right: float = left + width
	var bottom: float = top + height
	var center_y: float = top + height / 2.0
	var team: TeamState = PassDecisionSystem.team_of(state, player)
	var slot: Array = player.definition.slot as Array
	var settings: Dictionary = team.tactical_settings(player)
	var zone_near: float = (team.zone_near - 0.5) / 10.0
	var zone_far: float = (team.zone_far - 0.5) / 10.0
	var base_progress: float = zone_near + (zone_far - zone_near) * player.zone_rank
	base_progress = (maxf(float(zone_near), minf(float(zone_far), float(base_progress + (settings["bias"] as float) * (0.30 + player.tactical_loyalty * 0.70)))))  # 展開: _clamp
	var ball_progress: float = _clamp(PassDecisionSystem.team_progress(team.direction, state.ball.position.x), 0.0, 1.0)
	var zone_shift: float
	if ball_progress < zone_near:
		zone_shift = (ball_progress - zone_near) * (settings["retreat"] as float)
	elif ball_progress > zone_far:
		zone_shift = (ball_progress - zone_far) * (settings["push"] as float)
	else:
		var zone_center: float = (zone_near + zone_far) / 2.0
		zone_shift = (ball_progress - zone_center) * 0.16
	zone_shift *= 0.34 + player.zone_awareness * 0.66
	# 監督の守備ラインと役割の係数は、ゾーンの前後のずれへ足します（表が無ければ変えません）。
	var tactics_table: MatchTacticsTable = MatchTacticsTable.of(team)
	if tactics_table != null:
		# 攻撃の姿勢: 保持中は中盤・前線を前へ、外側の守備は+2の時だけ押し上げ、相手の保持中は中盤・前線の戻りを前後へずらします。
		var posture_shift: float = 0.0
		if slot[0] == "MF" or slot[0] == "FW":
			posture_shift = tactics_table.attack_shift if has_possession else tactics_table.recover_shift
		elif has_possession and player.has_meta(MatchTacticsTable.PLAYER_OUTSIDE_KEY):
			posture_shift = tactics_table.outside_push
		# 守備ラインと攻撃の姿勢の合計は上限で抑えます（上限内なら値は変わりません）。
		var tactic_shift: float = clampf(tactics_table.line_shift + posture_shift, -tactics_table.total_shift_max, tactics_table.total_shift_max)
		zone_shift += tactic_shift + (player.get_meta(MatchTacticsTable.PLAYER_ROLE_KEY, 0.0) as float)
	if has_possession:
		zone_shift += 0.012 * (settings["push"] as float)
		if (state.counterattack_timer.get(team.side, 0.0) as float) > 0.0:
			zone_shift += 0.075
	var flexible_progress: float = (maxf(0.045, minf(0.955, float(base_progress * 0.45 + ball_progress * 0.55))))  # 展開: _clamp
	base_progress = flexible_progress + (base_progress - flexible_progress) * player.position_awareness
	var roam_scale: float = 1.18 - player.position_awareness * 0.52
	var target_progress: float = (maxf(0.045, minf(0.955, float(base_progress + zone_shift + player.roam.x * roam_scale / width))))  # 展開: _clamp
	var catenaccio_quality: float = 0.0
	if not has_possession and (state.catenaccio_timer.get(team.side, 0.0) as float) > 0.0:
		catenaccio_quality = IntelligenceRules.blended_judgment(
			(PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["StealTechnique"] as float))
				+ PlayerBodySystem.effective_stat(player, (player.definition.normalized_stats["PhysicalPlayQuality"] as float))) * 0.5,
			PlayerBodySystem.effective_intelligence(player), 0.64)
		target_progress = (maxf(0.035, minf(0.955, float(target_progress - 0.045 - catenaccio_quality * 0.075))))  # 展開: _clamp
	var base_x: float = progress_to_world_x(team.direction, target_progress)
	var base_y: float = top + (slot[2] as float) * height
	var width_scale: float = settings["width"] as float
	# 監督の横幅の係数は、陣形の横の広がりへ掛けます（表が無ければ変えません）。
	if tactics_table != null:
		width_scale *= tactics_table.width_factor
	# 役割の横幅係数は毎回辞書を作らず、条件分岐で同じ値を返します（未知の役割は0.8）。
	var role_lateral: float = 1.0 if slot[0] == "DF" else (0.85 if slot[0] == "MF" else (0.70 if slot[0] == "FW" else 0.8))
	var ball_lateral_shift: float = (state.ball.position.y - center_y) * (settings["lateral"] as float) * role_lateral * (0.35 + player.zone_awareness * 0.65)
	var y: float = center_y + (base_y - center_y) * width_scale + ball_lateral_shift + player.roam.y * roam_scale
	if catenaccio_quality > 0.0:
		y += (center_y - y) * (0.10 + catenaccio_quality * 0.20)
	var result: SimulationCoordinate = SimulationCoordinate.new()
	result.set_values((maxf(float(left + 20.0), minf(float(right - 20.0), float(base_x)))), (maxf(float(top + 18.0), minf(float(bottom - 18.0), float(y)))))  # 展開: _clamp
	return result
