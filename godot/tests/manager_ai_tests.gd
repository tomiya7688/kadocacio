# {
#   責務: [manager_ai_tests: 監督AI（見直し間隔・戦術の目標と選択・交代のしきい値・見直しと待ちの書込み）がPython実装と一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [待ちの適用（戦術の切替・交代の実行）はset_piece_tests.gdが検査します。ここでは待ちを書くところまでと、乱数の消費順（rng_next）を比べます]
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
#   処理: [1: 引数とfixtureを読込; 2: 単体のケースを再生; 3: 全ケースを再生; 4: 結果を出力]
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
	print("KADOCALCIO_MANAGER_AI_TESTS: %d assertions, %d failures; manager review and pending writes only, application is covered by set_piece_tests" % [_assertions, _failures])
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
