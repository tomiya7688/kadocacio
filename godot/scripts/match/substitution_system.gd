# {
#   責務: [SubstitutionSystem: 監督が書いた交代・戦術の待ちを、セットプレーの開始時に試合へ反映します]
#   補足: [Pythonのexecute_substitutionとapply_pending_manager_changesと同じ順序・同じ乱数消費です。待ちを書くreview_manager_teamはManagerAiSystemが担当します。alertness（選手ごとの警戒度）の引き継ぎとai_rethink_timerの初期化もPythonと同じに行います]
# }
class_name SubstitutionSystem
extends RefCounted

const EXTRA_TACTIC_LABELS: Dictionary = {"NO_INSTRUCTION": "指示なし", "RANDOM": "ランダム"}


# {
#   責務: [_tactic_label: 戦術名の表示名を返します]
#   処理: [1: 基本五戦術はBASE_TACTICSのlabel; 2: 指示なしとランダムは別表; 3: 未知はBALANCEのlabel]
#   引数: [tactic: 戦術名]
#   戻り値: [String: 表示名]
# }
static func _tactic_label(tactic: String) -> String:
	if TeamState.BASE_TACTICS.has(tactic):
		return (TeamState.BASE_TACTICS[tactic] as Dictionary)["label"] as String
	if EXTRA_TACTIC_LABELS.has(tactic):
		return EXTRA_TACTIC_LABELS[tactic] as String
	return (TeamState.BASE_TACTICS["BALANCE"] as Dictionary)["label"] as String


# {
#   責務: [execute_substitution: 控えの一人を、場の選手と入れ替えます]
#   処理: [1: 交代3回以上・場に居ない・退場済み・控えに居ないなら拒否; 2: 控えの記録を複製して退場する選手の配置と盤面位置を引き継ぎ; 3: 新しい選手を乱数付きで作り同じ番号の席へ入れる; 4: 位置・目標・指示目標を写す; 5: 控えから外し退場済み一覧・回数を更新; 6: ゾーン順位を再割当; 7: 全選手のalertnessから退く選手の項目を取り出し、相手側の選手だけ入る選手へ移す; 8: ボールの保持・最終接触・狙い先を付け替え; 8b: 再開の投げ手・キッカー（state.restart["taker"]・state.throw_in["thrower"]）が退く選手なら入る選手へ引き継ぐ; 9: 移動の共有キャッシュ（陣形・サポート・プレス順）を空にする; 10: 記録を追加]
#   引数: [state: 試合状態; team: 交代するチーム; outgoing: 下がる選手; reserve: 控えの記録; rng: 試合乱数]
#   戻り値: [bool: 交代したらtrue]
#   副作用: [team.players・bench・substituted_out・substitutions_usedと全選手のalertness、ボール・移動の共有キャッシュ・イベント記録を更新し、新しい選手の初期化で乱数を消費します。選手の識別名は席ごとの名前なので同じです]
# }
static func execute_substitution(state: MatchState, team: TeamState, outgoing: PlayerState, reserve: Dictionary, rng: ObservedMatchRandom) -> bool:
	var seat: int = team.players.find(outgoing)
	var bench_index: int = -1
	for index: int in team.bench.size():
		if team.bench[index] == reserve:
			bench_index = index
			break
	if team.substitutions_used >= 3 or seat < 0 or outgoing.sent_off or bench_index < 0:
		return false
	var record: Dictionary = reserve.duplicate()
	record["raw"] = (reserve.get("raw", {}) as Dictionary).duplicate()
	var outgoing_slot: Array = outgoing.definition.slot as Array
	record["position_x"] = outgoing.definition.position_x
	record["position_y"] = outgoing.definition.position_y
	record["slot"] = outgoing_slot.duplicate()
	(record["raw"] as Dictionary)["PositionX"] = outgoing.definition.position_x
	(record["raw"] as Dictionary)["PositionY"] = outgoing.definition.position_y
	var definition: PlayerDefinition = TeamPayloadDecoder.decode_record(record, team.tactical_discipline)
	var incoming: PlayerState = PlayerState.new(definition, team.side, seat, team.direction, rng, team.tactic)
	TeamState.bind_judgement_id(incoming, reserve)
	# 交代で入る選手も、チームの監督の戦術の係数（プレス・判断の間隔）を受けます（標準の時は何もしません）。
	# 退く選手の役割の加算は、席の役割として入る選手へ引き継ぎ、そのあとに係数を付けます。
	MatchTacticsTable.inherit_role(team, outgoing, incoming)
	MatchTacticsTable.attach_player(incoming, MatchTacticsTable.of(team))
	# 入る選手の会場役割は退場者ではなくチームの値を写します（Pythonのincoming.venue_role = team.venue_roleと同じ）。
	incoming.body.venue_role = team.venue_role
	incoming.position.set_values(outgoing.position.x, outgoing.position.y)
	incoming.target.set_values(outgoing.target.x, outgoing.target.y)
	incoming.body.command_target.set_values(outgoing.body.command_target.x, outgoing.body.command_target.y)
	team.players[seat] = incoming
	# 交代で出る・入る選手に合わせて、外側の守備の押し上げの印を付け直します（表が無い時は何もしません）。
	MatchTacticsTable.refresh_outside_backs(team)
	# 陣形を変えた試合では、入る選手も退く選手の席の配置と役割を受け継ぎます（陣形を変えない試合は何もしません）。
	var seat_cells: Array = team.seat_cell_list()
	if not seat_cells.is_empty():
		TacticsFormation.apply_plan([incoming.definition], [seat_cells[seat]])
	team.bench.remove_at(bench_index)
	team.substituted_out.append(outgoing)
	team.substitutions_used += 1
	# 出場の区間を記録します（記録が無効な時は何もせず、試合の結果は変えません）。
	MatchActionRecorder.record_substitution(state, team, outgoing, incoming)
	team.assign_zone_ranks()
	# 退く選手への警戒度を取り出し、相手側の選手だけが入る選手へ引き継ぐ（識別名は席ごとで同じ）。
	for player_team: TeamState in [state.home, state.away]:
		for player: PlayerState in player_team.players:
			var had_alertness: bool = player.alertness.has(outgoing.identity)
			var previous_alertness: Variant = player.alertness.get(outgoing.identity)
			player.alertness.erase(outgoing.identity)
			if player_team != team and had_alertness:
				player.alertness[incoming.identity] = previous_alertness
	if state.ball.owner == outgoing:
		state.ball.owner = incoming
	if state.ball.last_touch == outgoing:
		state.ball.last_touch = incoming
	if state.ball.intended == outgoing:
		state.ball.intended = incoming
	# 再開の途中の交代では、投げ手・キッカーが退く選手のまま残らないよう入る選手へ引き継ぎます（再開が無い時は何もしません）。
	if state.restart.get("taker") == outgoing:
		state.restart["taker"] = incoming
	if state.throw_in.get("thrower") == outgoing:
		state.throw_in["thrower"] = incoming
	# Pythonと同じく、陣形・サポート・プレス順の共有キャッシュを空にします（#130）。
	MovementSystem.clear_shared_caches(state)
	# 交代が成立した再開待ちの間だけ、監督は交代と同時に変えてよい戦術の項目を変えられます。
	team.set_meta(MatchTacticsTable.SUBSTITUTION_KEY, true)
	state.events.append("%s交代 %s→%s" % [team.choice["short"], outgoing.definition.name, definition.name], state.clock)
	return true


# {
#   責務: [apply_pending_manager_changes: 両チームの戦術変更と交代の待ちを順に反映します]
#   処理: [1: 各チームで戦術待ちがあれば適用（最終変更時刻・回数・基本戦術なら個人戦術・戦術係数の保持値を更新し、全選手のai_rethink_timerを0.0へ戻して記録）; 2: 続けて交代待ちがあれば（監督の予約が無いチームだけ）待ちを空にして交代を実行]
#   引数: [state: 試合状態; trigger: 記録に添える契機の名前; rng: 試合乱数]
#   戻り値: [void]
#   副作用: [チームの戦術・待ち・履歴、選手の個人戦術と戦術係数の保持値、名簿、イベント記録を更新します]
# }
static func apply_pending_manager_changes(state: MatchState, trigger: String, rng: ObservedMatchRandom) -> void:
	for team: TeamState in [state.home, state.away]:
		# 交代の停止の窓は、この再開で交代が成立した時だけ開きます（戦術の変更の窓の記録）。
		if team.has_meta(MatchTacticsTable.SUBSTITUTION_KEY):
			team.remove_meta(MatchTacticsTable.SUBSTITUTION_KEY)
		if team.pending_tactic != null:
			var old_tactic: String = team.tactic
			team.tactic = team.pending_tactic as String
			team.pending_tactic = null
			team.manager_last_change = state.clock.game_time
			team.manager_tactic_changes += 1
			for player: PlayerState in team.players:
				if team.tactic in TeamState.BASE_TACTIC_KEYS:
					player.personal_tactic = team.tactic
				player.reset_tactical_cache()
				player.ai_rethink_timer = 0.0
			state.events.append("%s戦術 %s→%s（%s）" % [team.choice["short"], _tactic_label(old_tactic), _tactic_label(team.tactic), trigger], state.clock)
		# 監督の交代の予約があるチームは、AIの交代の待ちを残します（予約は次の窓で先に入り、入った時にAIの待ちは外れます）。
		if team.pending_substitution != null and not team.has_meta(SubstitutionGate.RESERVED_KEY):
			var pending: Array = team.pending_substitution as Array
			team.pending_substitution = null
			execute_substitution(state, team, pending[0] as PlayerState, pending[1] as Dictionary, rng)
