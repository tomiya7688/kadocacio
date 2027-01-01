# {
#   責務: [manager_ai_tests: 監督AI（見直し間隔・戦術の目標と選択・交代のしきい値・見直しと待ちの書込み）がPython実装と一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [照合では待ちを書くところまでと乱数の消費順（rng_next）を比べます。加えてPython参照なしで、知性による判断のぶれ、監督の決定が次の再開で適用されSnapshotとイベントへ反映されること、交代の上限と名簿の制約を検査します。適用そのものの網羅照合はset_piece_tests.gdなどが担当します]
# }
extends SceneTree

const TOLERANCE: float = 1e-9
# Pythonの属性名からGodotの正規化能力キーへの対応（fixtureと同じ）。
const ATTRS: Dictionary = {
	"shot_power": "ShotPower", "shot_accuracy": "ShotAccuracy", "shooting_technique": "ShootingTechnique", "dribble_technique": "DribbleTechnique",
	"dash_speed": "DashSpeed", "pass_accuracy": "PassAccuracy", "pass_power": "PassPower", "passing_technique": "PassingTechnique",
	"stamina_management": "StaminaManagement", "steal_technique": "StealTechnique", "pass_interception": "PassInterception",
	"collision_physical": "CollisionPhysical", "goal_stopping": "GoalStopping", "jump_judgment": "JumpJudgment", "jump_height": "JumpHeight",
	"fatigue_resistance": "FatigueResistance", "mental": "Mental",
}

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
#   責務: [_run: 判断式の単体と監督AIの全ケースを照合して終了する]
#   処理: [1: 引数とfixtureを読込; 2: 単体のケースを再生; 3: 全ケースを再生; 4: 知性・適用タイミング・交代制約を検査; 5: 結果を出力]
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
		var manager: Dictionary = data["manager"] as Dictionary
		_replay_pure(manager["pure"] as Dictionary)
		var index: int = 0
		for item: Dictionary in manager["cases"] as Array:
			_replay(data["input"] as Dictionary, item, index)
			index += 1
		_check_intelligence()
		_check_decision_to_snapshot(data["input"] as Dictionary)
		_check_substitution_limits(data["input"] as Dictionary)
	print("KADOCALCIO_MANAGER_AI_TESTS: %d assertions, %d failures; manager review parity, decision-to-snapshot timing and substitution limits" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_profile: 参照の辞書から監督プロファイルを作ります]
#   処理: [1: 名前は固定の監督名]
#   引数: [spec: tactic・substitution・intelligenceを持つ辞書]
#   戻り値: [ManagerProfile]
# }
func _profile(spec: Dictionary) -> ManagerProfile:
	return ManagerProfile.make("監督", spec["tactic"] as float, spec["substitution"] as float, spec["intelligence"] as float)


# {
#   責務: [_replay_pure: 判断式の単体ケースを同じ種の乱数で再生し、値と次の乱数値を比べます]
#   処理: [1: 見直し間隔; 2: 戦術の目標; 3: 戦術の選択; 4: 交代のしきい値]
#   引数: [pure: 種類ごとのケース]
#   戻り値: [void]
# }
func _replay_pure(pure: Dictionary) -> void:
	var index: int = 0
	for item: Dictionary in pure["interval"] as Array:
		var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
		var expected: Dictionary = item["expected"] as Dictionary
		_same(ManagerDecisionRules.review_interval(_profile(item["profile"] as Dictionary), rng), expected["value"], "interval/%d" % index)
		_same(rng.random(), expected["rng_next"], "interval/%d/rng_next" % index)
		index += 1
	index = 0
	for item: Dictionary in pure["target"] as Array:
		var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
		var expected: Dictionary = item["expected"] as Dictionary
		_same(ManagerDecisionRules.tactic_target(_profile(item["profile"] as Dictionary), int(item["score_delta"] as float), int(item["shot_delta"] as float),
			item["share"] as float, item["field"] as float, item["progress"] as float, rng), expected["value"], "target/%d" % index)
		_same(rng.random(), expected["rng_next"], "target/%d/rng_next" % index)
		index += 1
	index = 0
	for item: Dictionary in pure["choose"] as Array:
		var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
		var expected: Dictionary = item["expected"] as Dictionary
		_same(ManagerDecisionRules.choose_tactic(_profile(item["profile"] as Dictionary), item["current"] as String, item["target"] as float,
			item["progress"] as float, rng), expected["value"], "choose/%d" % index)
		_same(rng.random(), expected["rng_next"], "choose/%d/rng_next" % index)
		index += 1
	index = 0
	for item: Dictionary in pure["threshold"] as Array:
		_same(ManagerDecisionRules.substitution_fatigue_threshold(_profile(item["profile"] as Dictionary), item["progress"] as float),
			(item["expected"] as Dictionary)["value"], "threshold/%d" % index)
		index += 1


# {
#   責務: [_setup: 監督・チーム・選手・ボールをケースどおりに設定します]
#   処理: [1: 時刻とボール位置; 2: 選手の能力・疲労・退場・会場; 3: チームごとに監督・戦術・得点・シュート・保持・見直し時刻・最終変更・使用済み回数・待ち・控えのraw]
#   引数: [state: 試合状態; players: 識別名から選手; item: ケース]
#   戻り値: [void]
# }
func _setup(state: MatchState, players: Dictionary, item: Dictionary) -> void:
	state.clock.game_time = item["game_time"] as float
	state.ball.position.set_values(item["ball_x"] as float, state.ball.position.y)
	var specs: Dictionary = item["players"] as Dictionary
	for name: String in players:
		var player: PlayerState = players[name] as PlayerState
		var spec: Dictionary = specs[name] as Dictionary
		var stats: Dictionary = player.definition.normalized_stats
		for key: String in ATTRS:
			stats[ATTRS[key]] = spec[key]
		stats["ShotBlocking"] = spec["blocking"]
		player.stamina = (spec["stamina_ratio"] as float) * player.stamina_max
		player.sent_off = spec["sent_off"] as bool
		player.body.venue_role = spec["venue"] as String
		player.body.steel_heart_timer = 0.0
	for side: String in ["HOME", "AWAY"]:
		var team: TeamState = state.home if side == "HOME" else state.away
		var spec: Dictionary = (item["teams"] as Dictionary)[side] as Dictionary
		var profile: Dictionary = spec["profile"] as Dictionary
		team.choice["manager"] = profile["name"]
		team.choice["manager_tactic_aggression"] = profile["tactic"]
		team.choice["manager_substitution_aggression"] = profile["substitution"]
		team.choice["manager_intelligence"] = profile["intelligence"]
		team.tactic = spec["tactic"] as String
		team.score = int(spec["score"] as float)
		team.shots = int(spec["shots"] as float)
		team.possession = spec["possession"] as float
		team.manager_next_review = spec["next_review"] as float
		team.manager_last_change = spec["last_change"] as float
		team.substitutions_used = int(spec["used"] as float)
		team.pending_tactic = spec["pending_tactic"]
		var pending: Variant = spec["pending_substitution"]
		team.pending_substitution = null if pending == null else [players[(pending as Dictionary)["out"] as String], team.bench[int((pending as Dictionary)["bench"] as float)]]
		var overrides: Array = spec["bench_raw"] as Array
		for bench_index: int in mini(team.bench.size(), overrides.size()):
			var raw: Dictionary = (team.bench[bench_index] as Dictionary)["raw"] as Dictionary
			var changes: Dictionary = overrides[bench_index] as Dictionary
			for key: String in changes["set"] as Dictionary:
				raw[key] = (changes["set"] as Dictionary)[key]
			for key: String in changes["remove"] as Array:
				raw.erase(key)
		if spec["bench_empty"] as bool:
			team.bench = []
			team.pending_substitution = null


# {
#   責務: [_observe: 両チームの見直し時刻と待ちを参照と同じ形で写します]
#   処理: [1: チームごとに次の見直し時刻・戦術の待ち・交代の待ち（外す選手の識別名と控えの番号）を集める]
#   引数: [state: 試合状態]
#   戻り値: [Dictionary: 比較用の値]
# }
func _observe(state: MatchState) -> Dictionary:
	var result: Dictionary = {}
	for side: String in ["HOME", "AWAY"]:
		var team: TeamState = state.home if side == "HOME" else state.away
		var pending: Variant = null
		if team.pending_substitution != null:
			var pair: Array = team.pending_substitution as Array
			pending = [(pair[0] as PlayerState).identity, (pair[1] as Dictionary)["number"]]
		result[side] = {"next_review": team.manager_next_review, "pending_tactic": team.pending_tactic, "pending_substitution": pending}
	return result


# {
#   責務: [_replay: 一つのケースを新しい核で再生し、更新ごとの観測・イベント・乱数の次値を参照と比べます]
#   処理: [1: 試合を開始し設定; 2: 時刻を進めてManagerAiSystem.updateを呼び観測を比較; 3: イベントと乱数の次値を比較]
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
	var label: String = "manager/%d" % index
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	_setup(state, players, item)
	var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
	var event_base: int = state.events.after(0).size()
	var expected: Dictionary = item["expected"] as Dictionary
	var steps: Array = expected["steps"] as Array
	var updates: Array = item["updates"] as Array
	for step_index: int in updates.size():
		state.clock.game_time += updates[step_index] as float
		ManagerAiSystem.update(state, 0.05, rng)
		_same(_observe(state), steps[step_index], label + "/step[%d]" % step_index)
	var texts: Array = []
	for event: Dictionary in state.events.after(event_base):
		texts.append(event["text"])
	_same(texts, expected["events"], label + "/events")
	_same(rng.random(), expected["rng_next"], label + "/rng_next")


# {
#   責務: [_started: 控え入りの入力から開始済みの核を作ります]
#   処理: [1: 核を作りSTART; 2: 失敗は記録してnullを返す]
#   引数: [input: 正式試合入力（控え入り）]
#   戻り値: [MatchKernel: 開始済みの核、失敗ならnull]
# }
func _started(input: Dictionary) -> MatchKernel:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		push_error("manager/start: " + kernel.error)
		return null
	return kernel


# {
#   責務: [_check_intelligence: 知性が高い監督は乱数の種に依らず同じ判断をし、低い監督は判断がぶれることを確認します]
#   処理: [1: 同じ試合状況を20通りの種で評価; 2: 知性1は目標点と選ぶ戦術が一通り、知性0は目標点と選ぶ戦術が複数通りであることを確認]
#   引数: []
#   戻り値: [void]
# }
func _check_intelligence() -> void:
	for intelligence: float in [1.0, 0.0]:
		var profile: ManagerProfile = ManagerProfile.make("監督", 0.5, 0.5, intelligence)
		var targets: Dictionary = {}
		var choices: Dictionary = {}
		for seed_value: int in 20:
			var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(seed_value))
			# 互角の状況では正確な目標点は2（BALANCE）で、ぶれは雑音だけから生じます。
			var target: float = ManagerDecisionRules.tactic_target(profile, 0, 0, 0.5, 0.5, 0.5, rng)
			targets[target] = true
			choices[ManagerDecisionRules.choose_tactic(profile, "BALANCE", target, 0.5, rng)] = true
		if intelligence == 1.0:
			_same(targets.keys(), [2.0], "intelligence/high/target")
			_same(choices.keys(), [null], "intelligence/high/choice")
		else:
			_same(targets.size() > 1, true, "intelligence/low/target_varies")
			_same(choices.size() > 1, true, "intelligence/low/choice_varies")


# {
#   責務: [_check_decision_to_snapshot: 通常の更新で監督が決めた戦術と交代は、その場では適用されず、次の再開で適用されてSnapshotとイベントへ出ることを確認します]
#   処理: [1: 本番の処理順を配線し、ホームだけに監督と追う展開を与える; 2: 一刻み進めて待ちと準備イベントだけができ戦術と名簿は不変なことを確認; 3: スローインの境界を置いて一刻み進め、適用後の戦術・席の選手・イベント順を確認; 4: 再開準備中は試合時計が止まり監督AIが走らないことを確認]
#   引数: [input: 正式試合入力（控え入り）]
#   戻り値: [void]
# }
func _check_decision_to_snapshot(input: Dictionary) -> void:
	var kernel: MatchKernel = _started(input)
	if kernel == null:
		return
	_same(MatchTickSchedule.register(kernel), true, "timing/register")
	var state: MatchState = kernel._state
	state.max_steps = 100000
	state.clock.banner_timer = 0.0
	state.clock.game_time = 4800.0
	# 後半の時刻なので前半終了済みにします（未設定だと最初の刻みがハーフタイム処理で終わります）。
	state.clock.halftime_done = true
	var team: TeamState = state.home
	team.choice["manager"] = "監督"
	team.choice["manager_tactic_aggression"] = 1.0
	team.choice["manager_substitution_aggression"] = 1.0
	team.choice["manager_intelligence"] = 1.0
	state.away.choice["manager"] = ""
	team.tactic = "ULTRA_DEFEND"
	team.score = 0
	state.away.score = 3
	team.shots = 1
	state.away.shots = 8
	team.manager_last_change = -9999.0
	team.manager_next_review = 0.0
	var outgoing: PlayerState = team.players[team.players.size() - 1]
	outgoing.stamina = 0.0
	var before: Dictionary = kernel.observe()
	var before_players: Array = ((before["snapshot"] as Dictionary)["home"] as Dictionary)["players"] as Array
	var cursor: int = 0
	for event: Dictionary in before["events"] as Array:
		cursor = event["sequence"] as int

	_same(kernel.apply({"kind": "STEP", "dt": 0.05}), true, "timing/decide_step")
	_same(team.pending_tactic in ["ATTACK", "ULTRA_ATTACK"], true, "timing/pending_tactic")
	_same(team.pending_substitution != null, true, "timing/pending_substitution")
	if team.pending_tactic == null or team.pending_substitution == null:
		return
	var tactic: String = team.pending_tactic as String
	var pair: Array = team.pending_substitution as Array
	var seat: int = team.players.find(pair[0] as PlayerState)
	var reserve: Dictionary = pair[1] as Dictionary
	var decided: Dictionary = (kernel.observe()["snapshot"] as Dictionary)["home"] as Dictionary
	_same(decided["tactic"], "ULTRA_DEFEND", "timing/tactic_not_yet")
	_same(((decided["players"] as Array)[seat] as Dictionary)["name"], (before_players[seat] as Dictionary)["name"], "timing/player_not_yet")
	_same(team.substitutions_used, 0, "timing/used_not_yet")

	var field: Dictionary = SetPieceSystem._field()
	state.ball.owner = null
	state.ball.position.set_values((field["left"] as float) + 300.0, (field["top"] as float) - 2.0)
	state.ball_boundary = BallBoundaryEvent.new("THROW_IN", "HOME", (field["left"] as float) + 300.0, field["top"] as float)
	var game_time: float = state.clock.game_time
	_same(kernel.apply({"kind": "STEP", "dt": 0.05}), true, "timing/restart_step")
	var observed: Dictionary = kernel.observe(cursor)
	var home: Dictionary = (observed["snapshot"] as Dictionary)["home"] as Dictionary
	var incoming: Dictionary = (home["players"] as Array)[seat] as Dictionary
	_same(home["tactic"], tactic, "timing/snapshot_tactic")
	_same([incoming["name"], incoming["number"]], [reserve["name"], reserve["number"]], "timing/snapshot_substitute")
	_same((home["players"] as Array).size(), before_players.size(), "timing/snapshot_count")
	_same((observed["snapshot"] as Dictionary)["throw_in"] != null, true, "timing/snapshot_throw_in")
	_same([team.pending_tactic, team.pending_substitution, team.substitutions_used], [null, null, 1], "timing/pending_consumed")
	# 準備・適用のイベントが決定順に並ぶことを確かめます。
	var markers: Array[String] = ["監督が戦術変更を準備", "監督が交代を準備", "（スローイン）", "%s交代 " % team.choice["short"]]
	var found: int = 0
	for event: Dictionary in observed["events"] as Array:
		if found < markers.size() and (event["text"] as String).contains(markers[found]):
			found += 1
	_same(found, markers.size(), "timing/event_order")

	# 再開準備中に見直し時刻が来ていても、監督AIは走らず待ちは書かれません。
	team.manager_next_review = 0.0
	team.manager_last_change = -9999.0
	team.tactic = "ULTRA_DEFEND"
	for step_index: int in 3:
		_same(kernel.apply({"kind": "STEP", "dt": 0.05}), true, "timing/waiting_step[%d]" % step_index)
	_same(BoundaryRestartSystem.is_waiting(state), true, "timing/still_waiting")
	_same(state.clock.game_time, game_time, "timing/clock_stopped")
	_same([team.manager_next_review, team.pending_tactic, team.pending_substitution], [0.0, null, null], "timing/no_review_while_waiting")


# {
#   責務: [_check_substitution_limits: 交代は3回までで、人数とGK枠が変わらず、退場した選手は下げられないことを確認します]
#   処理: [1: 控えを4人に増やす; 2: 退場者の交代が拒否されることを確認; 3: GKを含む3人を交代して人数とGK数の不変を確認; 4: 4回目が拒否され名簿が不変で、監督も交代を準備しないことを確認]
#   引数: [input: 正式試合入力（控え入り）]
#   戻り値: [void]
# }
func _check_substitution_limits(input: Dictionary) -> void:
	var kernel: MatchKernel = _started(input)
	if kernel == null:
		return
	var state: MatchState = kernel._state
	var team: TeamState = state.home
	var rng: ObservedMatchRandom = ObservedMatchRandom.new("131")
	var source: Dictionary = team.bench[0] as Dictionary
	while team.bench.size() < 4:
		var record: Dictionary = source.duplicate(true)
		record["name"] = "追加控え%d" % team.bench.size()
		record["number"] = 90 + team.bench.size()
		team.bench.append(record)
	var count: int = team.players.size()
	var keepers: int = _keeper_count(team)
	var keeper_seat: int = -1
	var others: Array[int] = []
	for seat: int in count:
		if (team.players[seat].definition.slot as Array)[0] == "GK":
			keeper_seat = seat
		else:
			others.append(seat)
	_same(keeper_seat >= 0, true, "limits/has_keeper")

	var dismissed: PlayerState = team.players[others[0]]
	dismissed.sent_off = true
	_same(SubstitutionSystem.execute_substitution(state, team, dismissed, team.bench[0] as Dictionary, rng), false, "limits/sent_off_rejected")
	dismissed.sent_off = false
	_same(team.substitutions_used, 0, "limits/sent_off_not_counted")

	for seat: int in [keeper_seat, others[0], others[1]]:
		_same(SubstitutionSystem.execute_substitution(state, team, team.players[seat], team.bench[0] as Dictionary, rng), true, "limits/substitute[%d]" % seat)
	_same([team.substitutions_used, team.players.size(), _keeper_count(team)], [3, count, keepers], "limits/count_and_keeper")
	_same((team.players[keeper_seat].definition.slot as Array)[0], "GK", "limits/keeper_slot_inherited")

	var fourth: PlayerState = team.players[others[2]]
	_same(SubstitutionSystem.execute_substitution(state, team, fourth, team.bench[0] as Dictionary, rng), false, "limits/fourth_rejected")
	_same([team.substitutions_used, team.players[others[2]] == fourth, team.bench.size()], [3, true, 1], "limits/fourth_unchanged")
	team.choice["manager"] = "監督"
	team.choice["manager_substitution_aggression"] = 1.0
	state.clock.game_time = 4800.0
	fourth.stamina = 0.0
	ManagerAiSystem.review_team(state, team, rng)
	_same(team.pending_substitution, null, "limits/no_review_after_three")


# {
#   責務: [_keeper_count: 場の選手のうちGK枠の人数を返します]
#   処理: [1: 配置の役割がGKの選手を数える]
#   引数: [team: チーム]
#   戻り値: [int: GKの人数]
# }
func _keeper_count(team: TeamState) -> int:
	var total: int = 0
	for player: PlayerState in team.players:
		total += 1 if (player.definition.slot as Array)[0] == "GK" else 0
	return total
