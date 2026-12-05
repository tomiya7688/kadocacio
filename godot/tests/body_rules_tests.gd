# {
#   責務: [body_rules_tests: スタミナ・ジャンプ・フィジカル計算がPython参照値と一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [純粋な式の照合だけです。接触の成否・転倒・ボール解放などの状態遷移はこの検査の対象外です]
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
#   責務: [_close: 値が許容差内で一致することを記録します]
#   処理: [1: 差を比較; 2: 不一致なら失敗数とログを更新]
#   引数: [actual: Godotの値; expected: Python参照値; label: 診断名]
#   戻り値: [void]
# }
func _close(actual: float, expected: float, label: String) -> void:
	_assertions += 1
	if absf(actual - expected) > TOLERANCE * maxf(1.0, absf(expected)):
		_failures += 1
		push_error("%s: %s != %s" % [label, actual, expected])


# {
#   責務: [_expect: 条件の成否を記録します]
#   処理: [1: 検査数加算; 2: 偽なら失敗数とログを更新]
#   引数: [condition: 成功条件; label: 診断名]
#   戻り値: [void]
# }
func _expect(condition: bool, label: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error(label)


# {
#   責務: [_run: 参照値を読み全計算式を照合して終了コードを返します]
#   処理: [1: 引数とfixtureを読込; 2: コマンド表・能力格子・疲労・接触・乱数を照合; 3: 零/最大の能力差と零スタミナの性質を検査; 4: 結果を出力して終了]
#   引数: []
#   戻り値: [void: 失敗があれば終了コード1]
# }
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != "--fixture":
		quit(2)
		return
	var parsed: Dictionary = StrictJsonReader.read_file(args[1])
	_expect((parsed["error"] as String).is_empty(), "body fixture")
	var data: Dictionary = parsed["data"] as Dictionary
	_check_commands(data)
	for g: Dictionary in data["grid"] as Array:
		_check_grid(g)
	for f: Dictionary in data["fatigue"] as Array:
		var label: String = "fatigue %s %s" % [f["r"], f["a"]]
		_close(StaminaRules.base_fatigue_multiplier(f["r"] as float), f["base"] as float, label + " base")
		_close(StaminaRules.fatigue_multiplier(f["r"] as float, f["a"] as float), f["multiplier"] as float, label)
		_close(StaminaRules.fatigue_error_multiplier(f["r"] as float, f["a"] as float), f["error"] as float, label + " error")
	for c: Dictionary in data["contacts"] as Array:
		_close(PhysicalRules.collision_strength(c["c"] as float, c["p"] as float, c["s"] as float, c["d"] as float), c["strength"] as float, "strength")
	for c: Dictionary in data["fouls"] as Array:
		_close(PhysicalRules.foul_chance(c["safe"] as float, c["danger"] as float, c["p"] as float), c["chance"] as float, "foul")
	for c: Dictionary in data["knock"] as Array:
		_close(PhysicalRules.collision_knockback(c["w"] as float, c["l"] as float, c["v"] as float), c["value"] as float, "knockback")
	_check_random(data)
	_check_properties()
	print("KADOCALCIO_BODY_TESTS: %d assertions, %d failures; contact state transitions NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_check_commands: 全コマンドの消費表と回復行動を参照と照合します]
#   処理: [1: 毎秒消費と一回消費を比較; 2: 回復行動の集合を比較]
#   引数: [data: 参照fixture]
#   戻り値: [void]
# }
func _check_commands(data: Dictionary) -> void:
	var commands: Dictionary = data["commands"] as Dictionary
	_expect(commands.size() == 85, "all commands present")
	for name: String in commands:
		var row: Dictionary = commands[name] as Dictionary
		_close(StaminaRules.command_drain(name, name), row["drain"] as float, "drain " + name)
		_close(StaminaRules.command_cost(name), row["cost"] as float, "cost " + name)
	var expected: Array = data["recovery"] as Array
	var actual: Array = StaminaRules.RECOVERY_ACTIONS.duplicate()
	actual.sort()
	_expect(actual == expected, "recovery actions")


# {
#   責務: [_check_grid: 一つの能力値に対する容量・回復・ジャンプ・保護・会場倍率を照合します]
#   処理: [1: 各関数を呼び参照と比較]
#   引数: [g: 格子の一行]
#   戻り値: [void]
# }
func _check_grid(g: Dictionary) -> void:
	var a: float = g["a"] as float
	_close(StaminaRules.capacity(a), g["capacity"] as float, "capacity")
	_close(StaminaRules.recovery_rate(a), g["recovery"] as float, "recovery")
	_close(JumpRules.maximum_height(a), g["height"] as float, "height")
	_close(JumpRules.apex_time(a), g["apex"] as float, "apex")
	_close(JumpRules.prediction_quality(a, 1.0 - a), g["quality"] as float, "quality")
	var scales: Array = JumpRules.prediction_error_scales(a, 1.3)
	_close(scales[0] as float, (g["scales"] as Array)[0] as float, "scale0")
	_close(scales[1] as float, (g["scales"] as Array)[1] as float, "scale1")
	_close(PhysicalRules.dribble_protection(a, 1.0 - a), g["protection"] as float, "protection")
	_close(JumpRules.heading_error_sigma(a, 240.0, 1.1), g["heading_sigma"] as float, "heading sigma")
	for role: String in g["venue"] as Dictionary:
		_close(PhysicalRules.venue_ability_factor(role, a), (g["venue"] as Dictionary)[role] as float, "venue " + role)


# {
#   責務: [_check_random: 乱数を使う関数が同一シードで同じ値と消費順になることを照合します]
#   処理: [1: Python互換乱数を同じシードで作る; 2: ジャンプ・ヘディング・カードを同順で呼び比較]
#   引数: [data: 参照fixture]
#   戻り値: [void]
# }
func _check_random(data: Dictionary) -> void:
	var rng: PythonRandomStream = PythonRandomStream.new(data["random_seed"] as String)
	var cases: Array = data["random"] as Array
	var expected: Array = data["random_expected"] as Array
	for index: int in cases.size():
		var a: Array = (cases[index] as Dictionary)["jump_args"] as Array
		var want: Dictionary = expected[index] as Dictionary
		var jump: Array = JumpRules.execute_plan(a[0] as float, a[1] as float, a[2] as float, a[3] as float, a[4] as float, rng)
		_close(jump[0] as float, (want["jump"] as Array)[0] as float, "jump height %d" % index)
		_close(jump[1] as float, (want["jump"] as Array)[1] as float, "jump time %d" % index)
		_close(JumpRules.heading_ball_speed(a[1] as float, a[2] as float, 180.0, rng), want["heading"] as float, "heading %d" % index)
		_expect(PhysicalRules.choose_card(a[3] as float, a[4] as float, rng) == (want["card"] as String), "card %d" % index)


# {
#   責務: [_check_properties: 能力0と最大の差・疲労段階・ゼロスタミナの性質を検査します]
#   処理: [1: 能力差の単調性; 2: 疲労が単調に悪化し下限が0.32; 3: 耐性で悪化が緩む; 4: 弾き飛ばしが範囲内]
#   引数: []
#   戻り値: [void]
# }
func _check_properties() -> void:
	_expect(StaminaRules.capacity(1.0) > StaminaRules.capacity(0.0), "capacity ability difference")
	_expect(JumpRules.maximum_height(1.0) > JumpRules.maximum_height(0.0), "jump height ability difference")
	_expect(JumpRules.apex_time(1.0) < JumpRules.apex_time(0.0), "jump speed ability difference")
	_expect(PhysicalRules.collision_strength(1.0, 1.0, 0.0) > PhysicalRules.collision_strength(0.0, 0.0, 0.0), "physical ability difference")
	# ゼロスタミナでも倍率は下限0.32で、能力や知性を零にしません。
	_close(StaminaRules.fatigue_multiplier(0.0, 0.0), 0.32, "zero stamina floor")
	_expect(StaminaRules.fatigue_multiplier(0.0, 1.0) > StaminaRules.fatigue_multiplier(0.0, 0.0), "resistance softens fatigue")
	var previous: float = 0.0
	for step: int in 21:
		var value: float = StaminaRules.fatigue_multiplier(step / 20.0, 0.3)
		_expect(value >= previous, "fatigue monotonic")
		previous = value
	for ratio: float in [0.1, 1.0, 10.0]:
		var push: float = PhysicalRules.collision_knockback(ratio, 1.0, 500.0)
		_expect(push >= 4.0 and push <= 30.0, "knockback range")
