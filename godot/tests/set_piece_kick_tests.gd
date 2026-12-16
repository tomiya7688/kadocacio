# {
#   責務: [set_piece_kick_tests: セットプレーのキック実行（update_set_piece）がPython実装と一致するかを実Godotで検査する]
#   補足: [配置・能力の設定などはset_piece_tests.gdの関数を引き継いで使います。スローインの実行（start_throw_in・update_throw_in）は対象外です（#129の後段）]
# }
extends "res://tests/set_piece_tests.gd"


# {
#   責務: [_run: キック実行の全ケースを照合して終了する]
#   処理: [1: 引数とfixtureを読込; 2: 各ケースを再生; 3: 結果を出力]
#   引数: []
#   戻り値: [void: 失敗があれば終了コード1]
# }
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != "--fixture":
		quit(2)
		return
	var parsed: Dictionary = StrictJsonReader.read_file(args[1])
	_assertions += 1
	if not (parsed["error"] as String).is_empty():
		_failures += 1
	else:
		var data: Dictionary = parsed["data"] as Dictionary
		var index: int = 0
		for item: Dictionary in (data["set_piece_kick"] as Dictionary)["cases"] as Array:
			_replay_kick(data["input"] as Dictionary, item, index)
			index += 1
	print("KADOCALCIO_SET_PIECE_KICK_TESTS: %d assertions, %d failures; throw-in execution NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_observe_kick: キック実行後の試合状態を参照と同じ形で写します]
#   処理: [1: 再開状態・ボール・予約キック・判断待ち・コーナー局面・レフェリー・スキル集計を集める; 2: 全選手の位置・行動・スキル・疲労・自信を集める]
#   引数: [state: 試合状態]
#   戻り値: [Dictionary: 比較用の値]
# }
func _observe_kick(state: MatchState) -> Dictionary:
	var restart: Dictionary = state.restart
	var pending: Variant = null
	if not state.pending_kick.is_empty():
		var pending_source: Dictionary = state.pending_kick
		pending = [pending_source["player"], pending_source["command"], pending_source["target_player"], pending_source["set_piece_skill"], pending_source["target_point"]]
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = {"pos": _xy(player.position), "action": player.body.action_command, "action_timer": player.body.action_timer,
				"command_target": _xy(player.body.command_target), "skill": player.body.skill_command, "skill_timer": player.body.skill_timer,
				"stamina": player.stamina, "confidence": player.confidence}
	return {
		"restart": {"type": restart["type"], "team": _side_name(state, restart["team"] as TeamState), "taker": _identity(restart["taker"] as PlayerState),
			"elapsed": restart["elapsed"], "stoppage_timer": restart["stoppage_timer"], "targets": state.set_piece_targets.size()},
		"ball": {"pos": _xy(state.ball.position), "z": state.ball.position.z, "vel": _xy(state.ball.velocity), "owner": _identity(state.ball.owner)},
		"pending": pending, "decision_timer": state.decision_timer, "corner_timer": state.corner["phase_timer"],
		"referee": [state.referee_position.x, state.referee_position.y, state.referee_timer, state.referee_active],
		"skills": [state.skill_attempt_counts, state.skill_failure_counts, state.skill_activation_counts],
		"players": players}


# {
#   責務: [_replay_kick: 一つのケースを新しい核で再生し、刻みごとのキック実行の観測を参照と比べます]
#   処理: [1: 既存の_setupで配置し、キック能力・知性・所持スキルを上書き; 2: 開始しキッカーを接近位置のそばへ置く; 3: 味方不在・レフェリー動作を設定; 4: 刻みごとにupdate_set_pieceを呼び観測を比べる; 5: イベント・乱数の次値を比べる]
#   引数: [input: 正式試合入力; item: ケース; index: ケース番号]
#   戻り値: [void]
# }
func _replay_kick(input: Dictionary, item: Dictionary, index: int) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	var label: String = "set_piece_kick/%d" % index
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	_setup(state, players, item)
	var held: PackedStringArray = PackedStringArray(item["held"] as Array)
	for name: String in players:
		var player: PlayerState = players[name] as PlayerState
		var stats: Dictionary = player.definition.normalized_stats
		var spec: Dictionary = (item["kick_stats"] as Dictionary)[name] as Dictionary
		stats["GoalKickSkill"] = spec["goal_kick"]
		stats["CornerKickSkill"] = spec["corner_kick"]
		stats["ShotAccuracy"] = spec["shot_accuracy"]
		stats["ShootingTechnique"] = spec["shooting_technique"]
		stats["Intelligence"] = spec["intelligence"]
		player.definition.skills = held
		player.body.skill_cooldowns.clear()
		player.body.skill_consider_cooldowns.clear()
		for skill: String in held:
			player.body.skill_cooldowns[skill] = 0.0
			player.body.skill_consider_cooldowns[skill] = 0.0
	state.skill_attempt_counts.clear()
	state.skill_failure_counts.clear()
	state.skill_activation_counts.clear()
	var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
	var event_base: int = state.events.after(0).size()
	var attacking: TeamState = state.home if item["attacking"] == "HOME" else state.away
	var spot: Array = item["spot"] as Array
	var point: SimulationCoordinate = SimulationCoordinate.new()
	point.set_values(spot[0] as float, spot[1] as float)
	SetPieceSystem.start_set_piece(state, item["kind"] as String, attacking, point, rng)
	var taker: PlayerState = state.restart["taker"] as PlayerState
	var approach: SimulationCoordinate = state.restart["approach"] as SimulationCoordinate
	taker.position.set_values(approach.x + (item["offset"] as float), approach.y)
	for player: PlayerState in attacking.players:
		player.sent_off = player.sent_off or ((item["isolated"] as bool) and player != taker)
	var expected: Dictionary = item["expected"] as Dictionary
	_same(taker.identity, expected["taker"], label + "/taker")
	var referee: Variant = item["referee"]
	state.referee_active = referee != null
	var referee_values: Array = [0.0, 0.0, 0.0] if referee == null else referee as Array
	state.referee_target.set_values(referee_values[0] as float, referee_values[1] as float)
	state.referee_timer = referee_values[2] as float
	var dts: Array = item["dts"] as Array
	var steps: Array = expected["steps"] as Array
	for step_index: int in dts.size():
		SetPieceSystem.update_set_piece(state, dts[step_index] as float, rng)
		_same(_observe_kick(state), steps[step_index], label + "/step[%d]" % step_index)
	var texts: Array = []
	for event: Dictionary in state.events.after(event_base):
		texts.append(event["text"])
	_same(texts, expected["events"], label + "/events")
	_same(rng.random(), expected["rng_next"], label + "/rng_next")
