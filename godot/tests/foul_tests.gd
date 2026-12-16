# {
#   責務: [foul_tests: 反則の宣告とレフェリーの進行がPython実装と一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [接触から反則の危険度を求める処理（#128の残り）とupdate_set_piece（キックの実行）は対象外です]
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
#   責務: [_run: 反則の全ケースを照合して終了する]
#   処理: [1: 引数とfixtureを読込; 2: 各反則ケースとレフェリー単独ケースを再生; 3: 結果を出力]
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
		var foul: Dictionary = data["foul"] as Dictionary
		var index: int = 0
		for item: Dictionary in foul["cases"] as Array:
			_replay(data["input"] as Dictionary, item, index)
			index += 1
		index = 0
		for item: Dictionary in foul["referee"] as Array:
			_replay_referee(data["input"] as Dictionary, item, index)
			index += 1
	print("KADOCALCIO_FOUL_TESTS: %d assertions, %d failures; foul dangerousness from contact NOT migrated, set-piece execution NOT migrated" % [_assertions, _failures])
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
#   責務: [_identity: 選手の識別名を返します]
#   処理: [1: nullならnull]
#   引数: [player: 選手またはnull]
#   戻り値: [Variant: 識別名またはnull]
# }
func _identity(player: PlayerState) -> Variant:
	return null if player == null else player.identity


# {
#   責務: [_setup: 戦術・選手・ボールをケースどおりに設定します]
#   処理: [1: 戦術と時刻を設定; 2: 選手のキック能力・安全意識・走力・技量・疲労・退場・イエロー枚数・位置・徘徊・個人傾向を設定; 3: ボールの位置・最後の接触・狙い先を設定]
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
		stats["SafePlay"] = spec["safe_play"]
		player.skill = spec["skill"] as float
		player.stamina = (spec["stamina_ratio"] as float) * player.stamina_max
		player.sent_off = spec["sent_off"] as bool
		player.yellow_cards = int(spec["yellow"] as float)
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
		player.alertness = {}
		player.ai_rethink_timer = 0.0
	var ball: Array = item["ball"] as Array
	state.ball.position.set_values(ball[0] as float, ball[1] as float)
	state.ball.last_touch = null if item["last_touch"] == null else players[item["last_touch"] as String] as PlayerState
	state.ball.owner = null
	state.ball.intended = null if item["ball_intended"] == null else players[item["ball_intended"] as String] as PlayerState


# {
#   責務: [_referee_step: レフェリーを一刻み進めた観測を返します]
#   処理: [1: update_refereeを呼び; 2: 戻り値・位置・待ち・活動を集める]
#   引数: [state: 試合状態; dt: 刻み幅]
#   戻り値: [Dictionary: 参照と同じ形の観測]
# }
func _referee_step(state: MatchState, dt: float) -> Dictionary:
	var moving: bool = FoulSystem.update_referee(state, dt)
	return {"dt": dt, "result": moving, "pos": _xy(state.referee_position), "timer": state.referee_timer, "active": state.referee_active}


# {
#   責務: [_replay: 一つの反則ケースを新しい核で再生し、観測を参照と比べます]
#   処理: [1: 試合を設定し乱数を固定; 2: 予約キックを作る; 3: call_foulを実行; 4: 再開・目標位置・ボール・レフェリー・カード・イベント・刻みごとのレフェリーを比べる]
#   引数: [input: 正式試合入力; item: ケース; index: ケース番号]
#   戻り値: [void]
# }
func _replay(input: Dictionary, item: Dictionary, index: int) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	var label: String = "foul/%d" % index
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	_setup(state, players, item)
	var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
	var event_base: int = state.events.after(0).size()
	var owner: PlayerState = players[item["pending_owner"] as String] as PlayerState
	var offender: PlayerState = players[item["offender"] as String] as PlayerState
	var victim: PlayerState = players[item["victim"] as String] as PlayerState
	if item["pending"] as bool:
		state.ball.owner = owner
		PendingKickSystem.begin(state, owner, "PASS", offender)
	FoulSystem.call_foul(state, offender, victim, item["dangerousness"] as float, rng)
	var expected: Dictionary = item["expected"] as Dictionary
	_same({"foul": state.foul_count, "card": state.card_count, "restart": state.restart_counts}, expected["counts"], label + "/counts")
	var cards: Dictionary = {}
	for name: String in players:
		var player: PlayerState = players[name] as PlayerState
		cards[name] = [player.yellow_cards, player.sent_off]
	_same(cards, expected["cards"], label + "/cards")
	var restart: Dictionary = state.restart
	_same({"type": restart["type"], "team": "HOME" if restart["team"] == state.home else "AWAY", "spot": _xy(restart["spot"] as SimulationCoordinate),
		"taker": (restart["taker"] as PlayerState).identity, "elapsed": restart["elapsed"], "approach": _xy(restart["approach"] as SimulationCoordinate),
		"stoppage_timer": restart["stoppage_timer"], "banner": [state.clock.banner, state.clock.banner_timer]},
		expected["restart"], label + "/restart")
	var targets: Dictionary = {}
	for key: String in state.set_piece_targets:
		targets[key] = _xy(state.set_piece_targets[key] as SimulationCoordinate)
	_same(targets, expected["targets"], label + "/targets")
	_same({"pos": _xy(state.ball.position), "z": state.ball.position.z, "vel": _xy(state.ball.velocity), "owner": _identity(state.ball.owner),
		"intended": _identity(state.ball.intended), "last_touch": _identity(state.ball.last_touch), "flight_type": state.ball.flight_type,
		"catch_forbidden": state.ball.catch_forbidden, "keeper_response": state.ball.last_keeper_response}, expected["ball"], label + "/ball")
	_same({"present": not state.pending_kick.is_empty(), "stamina": owner.stamina, "action": owner.body.action_command},
		expected["pending"], label + "/pending")
	_same({"pos": _xy(state.referee_position), "target": _xy(state.referee_target), "active": state.referee_active, "timer": state.referee_timer,
		"card": state.referee_card, "player": _identity(state.referee_player)}, expected["referee"], label + "/referee")
	var steps: Array = []
	for dt: float in item["dts"] as Array:
		steps.append(_referee_step(state, dt))
	_same(steps, expected["steps"], label + "/steps")
	var texts: Array = []
	for event: Dictionary in state.events.after(event_base):
		texts.append(event["text"])
	_same(texts, expected["events"], label + "/events")
	_same(rng.random(), expected["rng_next"], label + "/rng_next")


# {
#   責務: [_replay_referee: レフェリーの単独条件を再生し、刻みごとの観測を参照と比べます]
#   処理: [1: 新しい核の状態へ位置・目標・活動・待ち・カードを設定; 2: 刻みごとにupdate_refereeを動かして比べる]
#   引数: [input: 正式試合入力; item: 条件; index: 番号]
#   戻り値: [void]
# }
func _replay_referee(input: Dictionary, item: Dictionary, index: int) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	var pos: Array = item["pos"] as Array
	var target: Array = item["target"] as Array
	state.referee_position.set_values(pos[0] as float, pos[1] as float)
	state.referee_target.set_values(target[0] as float, target[1] as float)
	state.referee_active = item["active"] as bool
	state.referee_timer = item["timer"] as float
	state.referee_card = item["card"] as String
	var steps: Array = []
	for dt: float in item["dts"] as Array:
		steps.append(_referee_step(state, dt))
	_same(steps, item["expected"], "referee/%d" % index)


# {
#   責務: [_replay_reset: 反則後の汚れた状態でreset_positionsを呼び、直後の状態をPython参照値と比べます]
#   処理: [1: 反則ケースと同じ設定で反則を宣告; 2: レフェリー待ち・コーナー局面・選手の身体タイマーを汚す; 3: MatchSetup.reset_positionsを呼ぶ; 4: レフェリー・再開・目標・コーナー・ボール・各選手・乱数を比べる]
#   引数: [input: 正式試合入力; item: ケース; index: ケース番号]
#   戻り値: [void: イエロー枚数と退場状態は再配置で変わらないことも比べます]
# }
func _replay_reset(input: Dictionary, item: Dictionary, index: int) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	var label: String = "reset/%d" % index
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	_setup(state, players, item)
	var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
	if item["pending"] as bool:
		var owner: PlayerState = players[item["pending_owner"] as String] as PlayerState
		state.ball.owner = owner
		PendingKickSystem.begin(state, owner, "PASS", players[item["offender"] as String] as PlayerState)
	FoulSystem.call_foul(state, players[item["offender"] as String] as PlayerState, players[item["victim"] as String] as PlayerState, item["dangerousness"] as float, rng)
	state.referee_timer = item["referee_timer"] as float
	var corner_side: String = item["corner"] as String
	if not corner_side.is_empty():
		var attacking: TeamState = state.home if corner_side == "HOME" else state.away
		var defending: TeamState = state.away if attacking == state.home else state.home
		state.corner = {"attacking": attacking, "defending": defending, "attackers": attacking.players.slice(6, 9),
			"defenders": defending.players.slice(1, 5), "counter_players": attacking.players.slice(9, 11), "phase_timer": item["corner_timer"] as float}
	var dirty: Dictionary = item["dirty"] as Dictionary
	for name: String in dirty:
		var values: Dictionary = dirty[name] as Dictionary
		for field: String in values:
			(players[name] as PlayerState).body.set(field, values[field])
	var kickoff: TeamState = state.home if item["kickoff"] == "HOME" else state.away
	MatchSetup.reset_positions(state, kickoff, rng)
	var expected: Dictionary = item["expected"] as Dictionary
	var side_of: Callable = func(team: TeamState) -> Variant:
		return null if team == null else ("HOME" if team == state.home else "AWAY")
	_same({"active": state.referee_active, "card": state.referee_card, "player": _identity(state.referee_player),
		"timer": state.referee_timer, "pos": _xy(state.referee_position)}, expected["referee"], label + "/referee")
	_same({"targets": state.set_piece_targets.size(), "restart_empty": state.restart.is_empty(), "throw_in_empty": state.throw_in.is_empty()},
		{"targets": expected["targets"], "restart_empty": true, "throw_in_empty": true}, label + "/restart")
	var corner: Dictionary = state.corner
	_same({"attacking": side_of.call(corner["attacking"]), "defending": side_of.call(corner["defending"]),
		"counts": [(corner["attackers"] as Array).size(), (corner["defenders"] as Array).size(), (corner["counter_players"] as Array).size()],
		"timer": corner["phase_timer"]}, expected["corner"], label + "/corner")
	_same({"pending": not state.pending_kick.is_empty(), "decision_timer": state.decision_timer},
		{"pending": expected["pending"], "decision_timer": expected["decision_timer"]}, label + "/pending")
	var ball: BallState = state.ball
	_same({"pos": _xy(ball.position), "z": ball.position.z, "vertical_speed": 0.0, "vel": _xy(ball.velocity), "owner": _identity(ball.owner),
		"last_touch": _identity(ball.last_touch), "intended": _identity(ball.intended), "pickup_lock": ball.pickup_lock,
		"offset": [ball.control_offset, ball.control_offset_y], "flight_type": ball.flight_type, "destination": _xy(ball.intended_destination),
		"recovery_timer": ball.recovery_timer, "recovery_team": side_of.call(ball.recovery_team), "catch_forbidden": ball.catch_forbidden},
		expected["ball"], label + "/ball")
	var observed_players: Dictionary = {}
	for name: String in players:
		var player: PlayerState = players[name] as PlayerState
		var body: PlayerBodyState = player.body
		observed_players[name] = {"pos": _xy(player.position), "target": _xy(player.target), "yellow": player.yellow_cards, "sent_off": player.sent_off,
			"action": body.action_command, "movement": body.movement_command, "technique": body.technique_command,
			"command_target": _xy(body.command_target), "roam": _xy(player.roam), "roam_timer": player.roam_timer, "stamina": player.stamina,
			"ai_rethink_timer": player.ai_rethink_timer, "z": body.z, "jump_cooldown": body.jump_cooldown, "slide_timer": body.slide_timer,
			"fallen_timer": body.fallen_timer, "knockback_timer": body.knockback_timer, "razor_dribble_timer": body.razor_dribble_timer,
			"combination_timer": body.combination_timer, "action_timer": body.action_timer, "technique_timer": body.technique_timer}
	_same(observed_players, expected["players"], label + "/players")
	_same(rng.random(), expected["rng_next"], label + "/rng_next")
