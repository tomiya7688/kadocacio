# {
#   責務: [skill_tests: スキル表・発動判定・クールダウン・効果タイマーの更新がPython実装と多数の条件で一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [スキルの効果本体は各システムの移植で検査します。ここは発動の入口と状態の更新です]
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
#   処理: [1: 配列と辞書は要素ごと; 2: 数値は相対許容差; 3: それ以外は等価比較]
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
			push_error(label + ": keys " + str(actual_dictionary.keys()) + " != " + str((expected as Dictionary).keys()))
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
#   責務: [_check: 真偽の条件を一件の検査として記録します]
#   処理: [1: 検査数を増やす; 2: 偽なら失敗数を増やし診断名を出す]
#   引数: [ok: 満たすか; label: 診断名]
#   戻り値: [void]
# }
func _check(ok: bool, label: String) -> void:
	_assertions += 1
	if not ok:
		_failures += 1
		push_error(label + ": condition failed")


# {
#   責務: [_probability: 知性・状況・実行ごとの基礎確率と全スキルの重み付き確率をPython参照と照合します]
#   処理: [1: 各組の基礎確率を照合; 2: 全スキルについて基礎確率×重みを照合]
#   引数: [probes: 確率の参照ケース]
#   戻り値: [void]
# }
func _probability(probes: Array) -> void:
	for probe_value: Variant in probes:
		var probe: Dictionary = probe_value as Dictionary
		var label: String = "probability(%s,%s,%s)" % [probe["intelligence"], probe["situation"], probe["execution"]]
		var probability: float = SkillRules.activation_probability(probe["intelligence"] as float, probe["situation"] as float, probe["execution"] as float)
		_same(probability, probe["probability"], label)
		var weighted: Dictionary = probe["weighted"] as Dictionary
		for skill: String in weighted:
			_same(probability * (SkillRules.WEIGHT.get(skill, 0.65) as float), weighted[skill], label + "." + skill)


# {
#   責務: [_discrimination: 知性による判断差と強力なスキルの低確率を、Python参照によらず順序で検査します]
#   処理: [1: 同じ状況で知性が高い方が基礎確率が高いことを確認; 2: 強力なスキルの重み付き確率が1%未満で、通常スキルより低いことを確認]
#   引数: []
#   戻り値: [void]
# }
func _discrimination() -> void:
	var smart: float = SkillRules.activation_probability(1.0, 0.95, 1.0)
	var dull: float = SkillRules.activation_probability(0.0, 0.95, 1.0)
	_check(smart > dull, "intelligence.discriminates")
	var strong: float = smart * (SkillRules.WEIGHT["フューチャーリード"] as float)
	var common: float = smart * (SkillRules.WEIGHT["スプリントキャリー"] as float)
	_check(strong < 0.01 and strong < common, "strong.rare")


# {
#   責務: [_run: 全ケースを再生して結果を出力し終了する]
#   処理: [1: 引数とfixtureを読込; 2: 表を照合; 3: ケースごとに新しい核で再生; 4: 結果を出力]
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
		var section: Dictionary = data["skill"] as Dictionary
		var table: Dictionary = section["table"] as Dictionary
		_same(SkillRules.ALL.size(), table.size(), "table.size")
		for name: String in table:
			var row: Array = table[name] as Array
			_same(SkillRules.COMMAND.get(name), row[0], "table.%s.command" % name)
			_same(SkillRules.COOLDOWN.get(name), row[1], "table.%s.cooldown" % name)
			_same(SkillRules.WEIGHT.get(name), row[2], "table.%s.weight" % name)
		_same(TeamContract.values()["skill_aliases"], section["aliases"], "aliases")
		for old_name: String in section["aliases"]:
			var new_name: String = (section["aliases"] as Dictionary)[old_name] as String
			_check(SkillRules.COMMAND.has(new_name), "alias.%s.command" % old_name)
		_probability(section["probability"] as Array)
		_discrimination()
		var reason_counts: Dictionary = {}
		var index: int = 0
		for item: Dictionary in section["cases"] as Array:
			_replay(data["input"] as Dictionary, item, index)
			if item.has("reason"):
				var reason: String = item["reason"] as String
				reason_counts[reason] = (reason_counts.get(reason, 0) as int) + 1
			index += 1
		_same(reason_counts, section["refusal_counts"], "refusal_counts")
	print("KADOCALCIO_SKILL_TESTS: %d assertions, %d failures; skill effects are verified with their owning systems" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_replay: 一つのケースを再生して観測を参照と比較します]
#   処理: [1: 選手の所持スキルと状態を設定; 2: 発動または時間経過を実行; 3: 状態と集計を比較]
#   引数: [input: 正式試合入力; item: ケース; case_index: 通し番号]
#   戻り値: [void]
# }
func _replay(input: Dictionary, item: Dictionary, case_index: int) -> void:
	var kind: String = item["kind"] as String
	var label: String = "%s#%d" % [kind, case_index]
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	var player: PlayerState = null
	for team: TeamState in [state.home, state.away]:
		for candidate: PlayerState in team.players:
			if candidate.identity == item["player"]:
				player = candidate
	player.definition.skills = PackedStringArray(item["held"] as Array)
	player.body.skill_cooldowns.clear()
	player.body.skill_consider_cooldowns.clear()
	for skill: String in player.definition.skills:
		player.body.skill_cooldowns[skill] = 0.0
		player.body.skill_consider_cooldowns[skill] = 0.0
	player.body.skill_command = "IDLE"
	player.body.skill_timer = 0.0
	player.body.technique_command = "IDLE"
	var expected: Dictionary = item["expected"] as Dictionary
	if kind == "tick":
		var held: Array = item["held"] as Array
		for index: int in held.size():
			player.body.skill_cooldowns[held[index]] = (item["cooldowns"] as Array)[index]
			player.body.skill_consider_cooldowns[held[index]] = (item["consider"] as Array)[index]
		for name: String in item["timers"] as Dictionary:
			player.body.set(name, (item["timers"] as Dictionary)[name])
		player.body.skill_timer = item["skill_timer"] as float
		if (item["skill_timer"] as float) > 0.0:
			player.body.skill_command = "SKILL_SPIN_TURN"
		for _step: int in int(item["steps"] as float):
			PlayerBodySystem.tick_timers(player, item["dt"] as float)
		var timers: Dictionary = {}
		for name: String in PlayerBodySystem.SKILL_TIMERS:
			timers[name] = player.body.get(name)
		_same(timers, expected["timers"], label + ".timers")
		_same(player.body.skill_timer, expected["skill_timer"], label + ".skill_timer")
		_same(player.body.skill_command, expected["skill_command"], label + ".skill_command")
		_same(player.body.skill_cooldowns, expected["cooldowns"], label + ".cooldowns")
		_same(player.body.skill_consider_cooldowns, expected["consider"], label + ".consider")
		return
	player.stamina = (item["ratio"] as float) * player.stamina_max
	var skill_name: String = item["skill"] as String
	if (item["cooldown"] as float) > 0.0 and player.body.skill_cooldowns.has(skill_name):
		player.body.skill_cooldowns[skill_name] = item["cooldown"]
	if (item["consider"] as float) > 0.0 and player.body.skill_consider_cooldowns.has(skill_name):
		player.body.skill_consider_cooldowns[skill_name] = item["consider"]
	if item["busy"] as bool:
		player.body.skill_command = "SKILL_SPIN_TURN"
		player.body.skill_timer = 0.5
	var rng: PythonRandomStream = PythonRandomStream.new(str(int(item["seed"] as float)))
	var duration: float = -1.0 if item["duration"] == null else item["duration"] as float
	var result: bool = SkillSystem.try_activate(state, player, skill_name, item["situation"] as float, item["execution"] as float, rng, duration, item["force"] as bool)
	_same(result, expected["result"], label + ".result")
	if item.has("control_for"):
		# 対照ケースは、却下理由の条件だけを外すと発動することを理由ごとに明示して検査します。
		_check(result, label + ".control_fires:" + (item["control_for"] as String))
	if item.has("reason"):
		# 却下理由のケースは、発動せず集計も増えないことを明示して検査します。
		_check(not result and not state.skill_activation_counts.has(skill_name), label + ".refused:" + (item["reason"] as String))
	_same(player.body.skill_command, expected["skill_command"], label + ".skill_command")
	_same(player.body.skill_timer, expected["skill_timer"], label + ".skill_timer")
	_same(player.stamina, expected["stamina"], label + ".stamina")
	_same(player.body.skill_cooldowns, expected["cooldowns"], label + ".cooldowns")
	_same(player.body.skill_consider_cooldowns, expected["consider"], label + ".consider")
	_same(state.skill_attempt_counts, expected["attempts"], label + ".attempts")
	_same(state.skill_failure_counts, expected["failures"], label + ".failures")
	_same(state.skill_activation_counts, expected["activations"], label + ".activations")
	_same(rng.random(), expected["rng_next"], label + ".rng")
