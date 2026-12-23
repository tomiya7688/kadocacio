# {
#   責務: [intelligence_tests: 知性の高低による判断差と攻撃の密集抑制を、Python参照値との一致と方向性の指標で検査します]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [Nodeを使わず、試合状態のデータだけで判断を呼びます。試合全体の分布比較は対象外です]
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
#   責務: [_check: 条件の成否を数えます]
#   処理: [1: 検査数を足し、偽なら失敗を記録]
#   引数: [ok: 条件; label: 診断名]
#   戻り値: [void]
# }
func _check(ok: bool, label: String) -> void:
	_assertions += 1
	if not ok:
		_failures += 1
		push_error(label)


# {
#   責務: [_near: 数値が参照値と許容差内で一致するかを検査します]
#   処理: [1: 相対許容差で比べる]
#   引数: [actual: Godotの値; expected: Python参照値; label: 診断名]
#   戻り値: [void]
# }
func _near(actual: float, expected: float, label: String) -> void:
	_check(absf(actual - expected) <= TOLERANCE * maxf(1.0, absf(expected)), "%s: %s != %s" % [label, actual, expected])


# {
#   責務: [_run: 判断差・危険罰則・密集抑制を照合して終了します]
#   処理: [1: fixtureを読込; 2: 各指標を照合; 3: 方向性を検査; 4: 結果を出力]
#   引数: []
#   戻り値: [void: 失敗があれば終了コード1]
# }
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != "--fixture":
		quit(2)
		return
	var parsed: Dictionary = StrictJsonReader.read_file(args[1])
	_check((parsed["error"] as String).is_empty(), "fixture")
	if _failures == 0:
		var data: Dictionary = parsed["data"] as Dictionary
		var section: Dictionary = data["intelligence"] as Dictionary
		_choices(section["choices"] as Array, int(section["trials"] as float))
		_risks(section["risks"] as Array)
		_crowding(data["input"] as Dictionary, section["cases"] as Array)
	print("KADOCALCIO_INTELLIGENCE_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_choices: 二択の正解数がPythonと一致し、知性が高いほど正しく選ぶことを検査します]
#   処理: [1: 同じseedで指定回数選び正解数を照合; 2: 僅差は低<中<高かつ差0.25超、明白な差は低でも0.78超・高は0.98超を検査]
#   引数: [rows: 参照値; trials: 回数]
#   戻り値: [void]
# }
func _choices(rows: Array, trials: int) -> void:
	var rates: Dictionary = {}
	for row: Dictionary in rows:
		var gap: float = row["gap"] as float
		var intelligence: float = row["intelligence"] as float
		var rng: PythonRandomStream = PythonRandomStream.new("123")
		var choices: Dictionary = {"正解": 0.5 + gap, "不正解": 0.5}
		var correct: int = 0
		for trial: int in trials:
			if IntelligenceRules.choose_utility_action(choices, intelligence, rng) == "正解":
				correct += 1
		_check(correct == int(row["correct"] as float), "choice %s/%s: %d != %s" % [gap, intelligence, correct, row["correct"]])
		if not rates.has(gap):
			rates[gap] = []
		(rates[gap] as Array).append(float(correct) / float(trials))
	var close: Array[float] = []
	close.assign(rates[0.08] as Array)
	var clear: Array[float] = []
	clear.assign(rates[0.2] as Array)
	_check(close[0] < close[1] and close[1] < close[2], "close choice order: %s" % [close])
	_check(close[2] - close[0] > 0.25, "close choice gap: %s" % [close])
	_check(clear[0] > 0.78 and clear[2] > 0.98, "clear choice: %s" % [clear])
	print("intelligence choice rates close=%s clear=%s" % [close, clear])


# {
#   責務: [_risks: 自陣の危険罰則がPythonと一致し、知性が高いほど大きいことを検査します]
#   処理: [1: 各知性の罰則を照合; 2: パスとドリブルの罰則が知性とともに増えることを検査]
#   引数: [rows: 参照値]
#   戻り値: [void]
# }
func _risks(rows: Array) -> void:
	var previous: Array = [-1.0, -1.0]
	for row: Dictionary in rows:
		var a: Array = row["args"] as Array
		var penalty: Array = IntelligenceRules.strategic_possession_risk(row["intelligence"] as float, a[0] as float, a[1] as float, a[2] as float, a[3] as float)
		for index: int in 2:
			_near(penalty[index] as float, (row["penalty"] as Array)[index] as float, "risk/%s/%d" % [row["intelligence"], index])
			_check((penalty[index] as float) > (previous[index] as float), "risk order/%d" % index)
		previous = penalty


# {
#   責務: [_crowding: 密集の指標がPythonと一致し、寄る価値の低下と押し離しが働くことを検査します]
#   処理: [1: 各配置を新しい試合状態へ適用; 2: 混雑・限界効用・押し離しを照合; 3: 人数と知性に対する方向を検査]
#   引数: [input: 正式試合入力; cases: ケース]
#   戻り値: [void]
# }
func _crowding(input: Dictionary, cases: Array) -> void:
	var observed: Dictionary = {}
	for item: Dictionary in cases:
		var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
		var started: bool = kernel.error.is_empty() and kernel.apply({"kind": "START"})
		_check(started, "start")
		if not started:
			return
		var state: MatchState = kernel._state
		var label: String = "%s/%s/%d" % [item["kind"], item["intelligence"], int(item["count"] as float)]
		var players: Dictionary = {}
		for team: TeamState in [state.home, state.away]:
			for player: PlayerState in team.players:
				players[player.identity] = player
		for name: String in players:
			var player: PlayerState = players[name] as PlayerState
			var point: Array = (item["positions"] as Dictionary)[name] as Array
			player.position.set_values(point[0] as float, point[1] as float)
			player.target.set_values(point[0] as float, point[1] as float)
			player.body.action_command = "HOLD_POSITION"
			player.sent_off = false
			player.definition.normalized_stats["Intelligence"] = item["intelligence"]
			player.stamina = player.stamina_max
		var actor: PlayerState = players[item["actor"]] as PlayerState
		var owner: PlayerState = players[item["owner"]] as PlayerState
		state.ball.owner = owner
		state.possession_stagnation = 0.0
		state.support_context_cache = null
		var target: Array = item["target"] as Array
		var support: Array = OffBallSystem.attacking_support_context(state, actor, owner)
		var location: Array = OffBallSystem.support_location_value(state, actor, owner, target)
		var lane: Array = OffBallSystem.spread_attacking_target(state, actor, owner, target, 2, support[1] as float)
		var widening: float = PlaneMath.distance(lane, target)
		(players[item["pusher"]] as PlayerState).position.set_values((target[0] as float) + 40.0, target[1] as float)
		var pushed: Array = OffBallSystem.spread_attacking_target(state, actor, owner, target, 1, support[1] as float)
		var push: float = PlaneMath.distance(pushed, target)
		var expected: Dictionary = item["expected"] as Dictionary
		_check((support[0] as int) == int(expected["rank"] as float), label + "/rank")
		_near(support[1] as float, expected["congestion"] as float, label + "/congestion")
		_near(location[0] as float, expected["value"] as float, label + "/value")
		_near(location[1] as float, expected["occupancy"] as float, label + "/occupancy")
		for axis: int in 2:
			_near(lane[axis] as float, (expected["lane"] as Array)[axis] as float, label + "/lane/%d" % axis)
			_near(pushed[axis] as float, (expected["pushed"] as Array)[axis] as float, label + "/pushed/%d" % axis)
		_near(widening, expected["widening"] as float, label + "/widening")
		_near(push, expected["push"] as float, label + "/push")
		observed[label] = {"congestion": support[1], "value": location[0], "occupancy": location[1], "widening": widening, "push": push}
	_directions(observed)


# {
#   責務: [_directions: 人数が増えるほど混雑と広がりが大きくなり価値が下がること、知性が高いほど抑制が強いことを検査します]
#   処理: [1: 混雑は人数に単調で2人まで0・7人で1、3人以上は広がりも増える; 2: 占有が増えるほど価値が下がる; 3: 下げ幅と押し離しは知性1.0が0.0より大きい]
#   引数: [observed: 配置名からGodotの指標]
#   戻り値: [void]
# }
func _directions(observed: Dictionary) -> void:
	for intelligence: float in [0.0, 0.5, 1.0]:
		for count: int in range(1, 8):
			_check(_metric(observed, "crowd", intelligence, count, "congestion") >= _metric(observed, "crowd", intelligence, count - 1, "congestion"),
				"congestion order %s/%d" % [intelligence, count])
		for count: int in range(3, 8):
			_check(_metric(observed, "crowd", intelligence, count, "widening") > _metric(observed, "crowd", intelligence, count - 1, "widening"),
				"widening order %s/%d" % [intelligence, count])
		_check(_metric(observed, "crowd", intelligence, 2, "congestion") == 0.0, "no congestion up to 2")
		_check(_metric(observed, "crowd", intelligence, 7, "congestion") == 1.0, "full congestion at 7")
		for count: int in range(1, 3):
			_check(_metric(observed, "occupancy", intelligence, count, "value") < _metric(observed, "occupancy", intelligence, count - 1, "value"),
				"value order %s/%d" % [intelligence, count])
	for count: int in range(1, 3):
		var low_drop: float = _metric(observed, "occupancy", 0.0, 0, "value") - _metric(observed, "occupancy", 0.0, count, "value")
		var high_drop: float = _metric(observed, "occupancy", 1.0, 0, "value") - _metric(observed, "occupancy", 1.0, count, "value")
		_check(high_drop > low_drop, "occupancy drop %d: %s <= %s" % [count, high_drop, low_drop])
		print("occupancy %d value drop low=%s high=%s" % [count, low_drop, high_drop])
	for count: int in range(8):
		_check(_metric(observed, "crowd", 1.0, count, "push") > _metric(observed, "crowd", 0.0, count, "push"), "push order %d" % count)


# {
#   責務: [_metric: 配置の指標を一つ取り出します]
#   処理: [1: 型・知性・人数から配置名を作って引く]
#   引数: [observed: 指標; kind: 型; intelligence: 知性; count: 人数; key: 指標名]
#   戻り値: [float: 指標]
# }
func _metric(observed: Dictionary, kind: String, intelligence: float, count: int, key: String) -> float:
	return (observed["%s/%s/%d" % [kind, intelligence, count]] as Dictionary)[key] as float
