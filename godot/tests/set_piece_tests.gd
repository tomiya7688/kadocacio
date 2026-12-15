# {
#   責務: [set_piece_tests: セットプレーの配置・移動・開始と交代待ちの適用がPython実装と一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [update_set_piece・各キックの実行・反則・審判・監督の判断は対象外です（#129の後段・#131）]
# }
extends SceneTree

const TOLERANCE: float = 1e-9

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 検査本体を遅延呼出しへ登録します]
#   処理: [1: SceneTree初期化後に_runを実行]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_same: 二つの値が一致するかを数値は許容差付きで記録します]
#   処理: [1: 配列は要素ごと; 2: 辞書はキーごと; 3: 数値は相対許容差; 4: それ以外は等価比較]
#   引数: [actual: Godotの値; expected: Python参照値; label: 診断名]
#   戻り値: [void]
# }
func _same(actual: Variant, expected: Variant, label: String) -> void:
	if expected is Array:
		var actual_array: Array = actual as Array
		_assertions += 1
		if actual_array.size() != (expected as Array).size():
			_failures += 1
			push_error(label + ": size")
			return
		for index: int in actual_array.size():
			_same(actual_array[index], (expected as Array)[index], label + "[%d]" % index)
		return
	if expected is Dictionary:
		var actual_dictionary: Dictionary = actual as Dictionary
		_assertions += 1
		if actual_dictionary.size() != (expected as Dictionary).size():
			_failures += 1
			push_error(label + ": keys")
			return
		for key: String in expected:
			_same(actual_dictionary.get(key), (expected as Dictionary)[key], label + "." + key)
		return
	_assertions += 1
	var ok: bool = false
	if expected is float or expected is int:
		ok = actual != null and absf((actual as float) - (expected as float)) <= TOLERANCE * maxf(1.0, absf(expected as float))
	else:
		ok = actual == expected
	if not ok:
		_failures += 1
		push_error("%s: %s != %s" % [label, actual, expected])


# {
#   責務: [_run: セットプレーの全ケースを照合して終了する]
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
		for item: Dictionary in (data["set_piece"] as Dictionary)["cases"] as Array:
			_replay(data["input"] as Dictionary, item, index)
			index += 1
	print("KADOCALCIO_SET_PIECE_TESTS: %d assertions, %d failures; set-piece execution, foul, referee, manager review NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_xy: 座標を二要素の配列にします]
#   処理: [1: xとyを並べる]
#   引数: [point: 座標]
#   戻り値: [Array: x・yの配列]
# }
func _xy(point: SimulationCoordinate) -> Array:
	return [point.x, point.y]


# {
#   責務: [_side_name: チームを参照用の名前にします]
#   処理: [1: nullならnull; 2: HOMEかAWAYを返す]
#   引数: [state: 試合状態; team: チームまたはnull]
#   戻り値: [Variant: 名前またはnull]
# }
func _side_name(state: MatchState, team: TeamState) -> Variant:
	if team == null:
		return null
	return "HOME" if team == state.home else "AWAY"


# {
#   責務: [_names: 選手の並びを識別名の並びにします]
#   処理: [1: 順序を保って識別名を集める]
#   引数: [group: 選手の配列]
#   戻り値: [Array: 識別名の配列]
# }
func _names(group: Array) -> Array:
	var result: Array = []
	for player: PlayerState in group:
		result.append(player.identity)
	return result


# {
#   責務: [_identity: 選手の識別名を返します]
#   処理: [1: nullならnull]
#   引数: [player: 選手またはnull]
#   戻り値: [Variant: 識別名またはnull]
# }
func _identity(player: PlayerState) -> Variant:
	return null if player == null else player.identity


# {
#   責務: [_roster: 両チームの名簿と選手の主な値を参照と同じ形で写します]
#   処理: [1: 席ごとの名前・番号・配置・zone_rank・技量・個人戦術・乱数で決まる値・位置を集める; 2: チームごとの回数・戦術・待ち・履歴を集める]
#   引数: [state: 試合状態]
#   戻り値: [Dictionary: 比較用の値]
# }
func _roster(state: MatchState) -> Dictionary:
	var result: Dictionary = {}
	for side: String in ["HOME", "AWAY"]:
		var team: TeamState = state.home if side == "HOME" else state.away
		var list: Array = []
		for player: PlayerState in team.players:
			var slot: Array = player.definition.slot as Array
			list.append({"name": player.definition.name, "number": player.definition.number,
				"grid": [player.definition.position_x, player.definition.position_y], "slot": [slot[0], slot[1], slot[2]],
				"zone_rank": player.zone_rank, "skill": player.skill, "personal_tactic": player.personal_tactic,
				"stamina_max": player.stamina_max, "tactic_timer": player.personal_tactic_timer, "roam_timer": player.roam_timer,
				"pos": _xy(player.position), "target": _xy(player.target), "command_target": _xy(player.body.command_target)})
		var bench: Array = []
		for record: Dictionary in team.bench:
			bench.append(record["number"])
		var out: Array = []
		for player: PlayerState in team.substituted_out:
			out.append(player.definition.number)
		result[side] = {"players": list, "bench": bench, "substituted_out": out, "used": team.substitutions_used, "tactic": team.tactic,
			"pending_tactic": team.pending_tactic, "pending_substitution": team.pending_substitution != null,
			"last_change": team.manager_last_change, "tactic_changes": team.manager_tactic_changes}
	return result


# {
#   責務: [_reserve_of: 交代要求から控えの記録を求めます]
#   処理: [1: 控えの範囲外なら先頭; 2: alienなら番号を99へ変えた控えに無い複製]
#   引数: [team: チーム; request: 交代要求]
#   戻り値: [Dictionary: 控えの記録]
# }
func _reserve_of(team: TeamState, request: Dictionary) -> Dictionary:
	var index: int = int(request["bench"] as float)
	var record: Dictionary = (team.bench[index] if index < team.bench.size() else team.bench[0]) as Dictionary
	if request["alien"] as bool:
		record = record.duplicate(true)
		record["number"] = 99
	return record


# {
#   責務: [_setup: 戦術・選手・ボールをケースどおりに設定します]
#   処理: [1: 戦術と時刻を設定; 2: 選手のキック能力・走力・技量・疲労・退場・位置・徘徊・個人傾向を設定; 3: ボールの位置・保持・接触・狙い先を設定; 4: 使用済み交代回数を設定]
#   引数: [state: 試合状態; players: 識別名から選手; item: ケース]
#   戻り値: [void]
# }
func _setup(state: MatchState, players: Dictionary, item: Dictionary) -> void:
	state.home.tactic = item["home_tactic"] as String
	state.away.tactic = item["away_tactic"] as String
	state.clock.game_time = item["game_time"] as float
	var specs: Dictionary = item["players"] as Dictionary
	for name: String in players:
		var player: PlayerState = players[name] as PlayerState
		var spec: Dictionary = specs[name] as Dictionary
		var stats: Dictionary = player.definition.normalized_stats
		stats["FreeKickSkill"] = spec["free_kick"]
		stats["PenaltyKickSkill"] = spec["penalty"]
		stats["DashSpeed"] = spec["dash"]
		stats["WalkSpeed"] = spec["walk"]
		stats["HeadingJudgment"] = spec["heading"]
		stats["JumpHeight"] = spec["jump"]
		stats["GoalPoaching"] = spec["poaching"]
		stats["ShotBlocking"] = spec["blocking"]
		stats["Interception"] = spec["interception"]
		player.skill = spec["skill"] as float
		player.stamina = (spec["stamina_ratio"] as float) * player.stamina_max
		player.sent_off = spec["sent_off"] as bool
		var point: Array = spec["pos"] as Array
		player.position.set_values(point[0] as float, point[1] as float)
		# 開始時の抽選で決まる値は固定値へ揃える（参照側と同じ）。
		player.personal_tactic_timer = 1.5
		player.roam_timer = 1.5
		player.body.action_command = "HOLD_POSITION"
		player.body.action_timer = 0.0
		player.body.movement_command = "IDLE"
		player.body.command_target.set_values(point[0] as float + 3.0, point[1] as float - 4.0)
		var roam: Array = spec["roam"] as Array
		player.roam.set_values(roam[0] as float, roam[1] as float)
		player.tactical_loyalty = spec["loyalty"] as float
		player.zone_awareness = spec["zone_awareness"] as float
		player.position_awareness = spec["position_awareness"] as float
		player.ai_rethink_timer = (item["rethink"] as Dictionary)[name] as float
	# 警戒度は相手選手のidentity文字列を鍵にした表として入れる。
	for name: String in players:
		var table: Dictionary = {}
		var source: Dictionary = (item["alertness"] as Dictionary)[name] as Dictionary
		for other: String in source:
			table[other] = source[other]
		(players[name] as PlayerState).alertness = table
	var ball: Array = item["ball"] as Array
	state.ball.position.set_values(ball[0] as float, ball[1] as float)
	state.ball.last_touch = null if item["last_touch"] == null else players[item["last_touch"] as String] as PlayerState
	state.ball.owner = null if item["ball_owner"] == null else players[item["ball_owner"] as String] as PlayerState
	state.ball.intended = null if item["ball_intended"] == null else players[item["ball_intended"] as String] as PlayerState
	var used: Dictionary = item["used"] as Dictionary
	state.home.substitutions_used = int(used["HOME"] as float)
	state.away.substitutions_used = int(used["AWAY"] as float)


# {
#   責務: [_replay: 一つのケースを新しい核で再生し、開始・移動・交代の観測を参照と比べます]
#   処理: [1: 控え入りの試合を設定し乱数を固定; 2: 直接の交代要求を実行; 3: 交代待ち・戦術待ちを書く; 4: 種類に応じて開始か待ちの適用だけを行う; 5: 再開状態・目標位置・ボール・コーナー局面・刻みごとの全選手を記録; 6: ボールの結び付き・イベント・乱数の次値を記録して比べる]
#   引数: [input: 正式試合入力（控え入り）; item: ケース; index: ケース番号]
#   戻り値: [void]
# }
func _replay(input: Dictionary, item: Dictionary, index: int) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	var label: String = "set_piece/%d" % index
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	_setup(state, players, item)
	var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
	var event_base: int = state.events.after(0).size()
	var attacking: TeamState = state.home if item["attacking"] == "HOME" else state.away
	var executed: Array = []
	for request: Dictionary in item["executes"] as Array:
		var team: TeamState = state.home if request["side"] == "HOME" else state.away
		executed.append(SubstitutionSystem.execute_substitution(state, team, players[request["out"] as String] as PlayerState, _reserve_of(team, request), rng))
	if item["apply_pending"] as bool:
		for side: String in ["HOME", "AWAY"]:
			var team: TeamState = state.home if side == "HOME" else state.away
			var spec: Dictionary = (item["pending"] as Dictionary)[side] as Dictionary
			team.pending_tactic = spec["tactic"]
			var request: Variant = spec["substitution"]
			if request != null:
				team.pending_substitution = [players[(request as Dictionary)["out"] as String], _reserve_of(team, request as Dictionary)]
	var kind: String = item["kind"] as String
	var spot: Array = item["spot"] as Array
	if kind == "SUBSTITUTION":
		SubstitutionSystem.apply_pending_manager_changes(state, "テスト", rng)
	elif kind == "GOAL_LINE":
		SetPieceSystem.start_goal_line_restart(state, rng)
	else:
		var point: SimulationCoordinate = SimulationCoordinate.new()
		point.set_values(spot[0] as float, spot[1] as float)
		SetPieceSystem.start_set_piece(state, kind, attacking, point, rng)
	var expected: Dictionary = item["expected"] as Dictionary
	_same(executed, expected["executed"], label + "/executed")
	_same(_roster(state), expected["roster"], label + "/roster")
	var alertness: Dictionary = {}
	var rethink: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			alertness[player.identity] = player.alertness
			rethink[player.identity] = player.ai_rethink_timer
	_same(alertness, expected["alertness"], label + "/alertness")
	_same(rethink, expected["rethink"], label + "/rethink")
	if kind != "SUBSTITUTION":
		var restart: Dictionary = state.restart
		_same({"type": restart["type"], "team": _side_name(state, restart["team"] as TeamState), "spot": _xy(restart["spot"] as SimulationCoordinate),
			"taker": (restart["taker"] as PlayerState).identity, "elapsed": restart["elapsed"], "approach": _xy(restart["approach"] as SimulationCoordinate),
			"stoppage_timer": restart["stoppage_timer"], "counts": state.restart_counts, "banner": [state.clock.banner, state.clock.banner_timer]},
			(expected["restart"] as Dictionary), label + "/restart")
		var targets: Dictionary = {}
		for key: String in state.set_piece_targets:
			targets[key] = _xy(state.set_piece_targets[key] as SimulationCoordinate)
		_same(targets, expected["targets"], label + "/targets")
		var corner: Dictionary = state.corner
		_same({"attackers": _names(corner["attackers"] as Array), "defenders": _names(corner["defenders"] as Array),
			"counter_players": _names(corner["counter_players"] as Array), "phase_timer": corner["phase_timer"],
			"attacking": _side_name(state, corner["attacking"] as TeamState), "defending": _side_name(state, corner["defending"] as TeamState)},
			expected["corner"], label + "/corner")
		_same({"pos": _xy(state.ball.position), "z": state.ball.position.z, "vel": _xy(state.ball.velocity), "owner": _identity(state.ball.owner),
			"flight_type": state.ball.flight_type}, expected["ball"], label + "/ball")
		var steps: Array = expected["steps"] as Array
		var dts: Array = item["dts"] as Array
		for step_index: int in dts.size():
			var ready: float = SetPieceSystem.move_set_piece_players(state, dts[step_index] as float)
			var observed: Dictionary = {}
			for team: TeamState in [state.home, state.away]:
				for player: PlayerState in team.players:
					observed[player.identity] = {"pos": _xy(player.position), "target": _xy(player.target), "action": player.body.action_command,
						"movement": player.body.movement_command, "stamina": player.stamina, "velocity": _xy(player.velocity),
						"command_target": _xy(player.body.command_target), "action_timer": player.body.action_timer}
			var expected_step: Dictionary = steps[step_index] as Dictionary
			_same(ready, expected_step["ready"], label + "/step[%d]/ready" % step_index)
			_same(observed, expected_step["players"], label + "/step[%d]/players" % step_index)
	_same({"owner": _identity(state.ball.owner), "last_touch": _identity(state.ball.last_touch), "intended": _identity(state.ball.intended)},
		expected["ball_links"], label + "/ball_links")
	var texts: Array = []
	for event: Dictionary in state.events.after(event_base):
		texts.append(event["text"])
	_same(texts, expected["events"], label + "/events")
	_same(rng.random(), expected["rng_next"], label + "/rng_next")
