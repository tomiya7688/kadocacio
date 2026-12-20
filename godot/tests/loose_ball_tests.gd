# {
#   責務: [loose_ball_tests: ルーズボールの更新（LooseBallSystem.update）がPython実装のupdate_loose_ball全体と一致するかを実Godotで検査する]
#   補足: [観測と設定の補助はball_contact_tests.gdから引き継ぎます。飛行（曲がり・ナックル・バウンド・転がり・空中抵抗）、再取得待ち・回収側の減算、GKのセーブ、場外・得点・ポスト・枠外の通知と再開の開始、接触を刻みごとに比べます。Python側はkeeper_saveを外さず実物のまま動かします]
# }
extends "res://tests/ball_contact_tests.gd"


# {
#   責務: [_run: ルーズボール更新の全ケースを照合して終了する]
#   処理: [1: 引数とfixtureを読込; 2: 各ケースを刻みごとに再生; 3: 試合の配線を検査; 4: 結果を出力]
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
		for item: Dictionary in (data["loose_ball"] as Dictionary)["cases"] as Array:
			_replay_loose(data["input"] as Dictionary, item, index)
			index += 1
		_check_schedule(data["input"] as Dictionary)
	print("KADOCALCIO_LOOSE_BALL_TESTS: %d assertions, %d failures; try_tackles, slide kicks, dribble and carry NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_observe_loose: 接触の観測へ、ナックルの位相・得点・案内・得点者・再開の状態を加えて写します]
#   処理: [1: 接触の観測を取得; 2: 参照と同じ追加項目を加える]
#   引数: [state: 試合状態]
#   戻り値: [Dictionary: 比較用の値]
# }
func _observe_loose(state: MatchState) -> Dictionary:
	var observed: Dictionary = _observe_contact(state)
	observed["knuckle_phase"] = state.ball.knuckle_phase
	observed["score"] = [state.home.score, state.away.score]
	observed["banner"] = [state.clock.banner, state.clock.banner_timer]
	observed["goal_scorers"] = state.goal_scorers
	observed["throw_in"] = {"team": _side_name(state, state.throw_in.get("team") as TeamState), "thrower": _identity(state.throw_in.get("thrower") as PlayerState)}
	observed["restart"] = {"type": state.restart.get("type", ""), "team": _side_name(state, state.restart.get("team") as TeamState),
		"taker": _identity(state.restart.get("taker") as PlayerState)}
	observed["restart_counts"] = state.restart_counts
	return observed


# {
#   責務: [_replay_loose: 一つのケースを新しい核から取り出した状態で刻みごとに再生し、観測を参照と比べます]
#   処理: [1: 試合を開始して接触の設定とボールの曲がり・ナックル・減速・シュート結果を設定; 2: 参照の刻み数だけLooseBallSystem.updateを呼ぶ; 3: 刻みごとの観測・最後のイベントと乱数の次値を比べる]
#   引数: [input: 正式試合入力; item: ケース; index: ケース番号]
#   戻り値: [void]
# }
func _replay_loose(input: Dictionary, item: Dictionary, index: int) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	var label: String = "loose_ball/%d(%s)" % [index, item["mode"]]
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	_setup_contact(state, players, item)
	var ball: BallState = state.ball
	ball.curve_acceleration = item["curve_acceleration"] as float
	var curve: Array = item["curve_vector"] as Array
	ball.curve_vector.set_values(curve[0] as float, curve[1] as float)
	ball.knuckle_amplitude = item["knuckle"] as float
	ball.knuckle_phase = item["knuckle_phase"] as float
	ball.pass_brake = item["pass_brake"] as float
	ball.shot_outcome = item["shot_outcome"] as String
	ball.shot_miss_announced = item["shot_miss"] as bool
	state.clock.banner_timer = 0.0
	var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
	var event_base: int = state.events.after(0).size()
	var loose: LooseBallSystem = LooseBallSystem.new()
	var expected: Dictionary = item["expected"] as Dictionary
	var steps: Array = expected["steps"] as Array
	for step_index: int in steps.size():
		loose.update(state, item["dt"] as float, rng)
		_same(_observe_loose(state), steps[step_index], label + "/step[%d]" % step_index)
	var texts: Array = []
	for event: Dictionary in state.events.after(event_base):
		texts.append(event["text"])
	_same(texts, expected["events"], label + "/events")
	_same(rng.random(), expected["rng_next"], label + "/rng_next")


# {
#   責務: [_check_schedule: 毎刻みの一覧でupdate_loose_ballが配線済みで、保持中は何も変えないことを確認します]
#   処理: [1: 既定の一覧のupdate_loose_ballの呼出しが有効; 2: 保持者がいるボールは呼んでも動かない]
#   引数: [input: 正式試合入力]
#   戻り値: [void]
# }
func _check_schedule(input: Dictionary) -> void:
	var wired: bool = false
	for item: Variant in MatchTickSchedule.default_steps():
		var step: Dictionary = item as Dictionary
		if step["name"] == "update_loose_ball":
			wired = (step["call"] as Callable).is_valid()
	_same(wired, true, "schedule/wired")
	var loose: LooseBallSystem = LooseBallSystem.new()
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	state.ball.owner = state.home.players[1]
	state.ball.position.set_values(10.0, 20.0, 0.0)
	state.ball.velocity.set_values(100.0, 0.0, 0.0)
	loose.update(state, 0.05, ObservedMatchRandom.new("1"))
	_same([state.ball.position.x, state.ball.position.y], [10.0, 20.0], "schedule/held_ball_unchanged")
