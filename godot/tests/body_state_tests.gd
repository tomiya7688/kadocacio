# {
#   責務: [body_state_tests: 選手の身体状態（スタミナ・ジャンプ・転倒・弾き飛ばし）の更新がPython実装と操作ごとに一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [個別の選手に対する状態遷移の照合です。接触の成否判定・行動AI・スキルは対象外です]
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
#   処理: [1: 配列は要素ごと; 2: 数値は相対許容差; 3: それ以外は等価比較]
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
	_assertions += 1
	var ok: bool = false
	if expected is float or expected is int:
		ok = absf((actual as float) - (expected as float)) <= TOLERANCE * maxf(1.0, absf(expected as float))
	else:
		ok = actual == expected
	if not ok:
		_failures += 1
		push_error("%s: %s != %s" % [label, actual, expected])


# {
#   責務: [_run: 参照操作列をGodotの身体システムへ適用し各操作後の値を比較して終了する]
#   処理: [1: 引数とfixtureを読込; 2: ケースごとに新しい核と同一シード乱数で全操作を実行; 3: 結果を出力して終了]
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
		for item: Dictionary in (data["body_state"] as Dictionary)["cases"] as Array:
			_replay(data["input"] as Dictionary, (data["body_state"] as Dictionary)["seed"] as String, item)
	print("KADOCALCIO_BODY_STATE_TESTS: %d assertions, %d failures; contact decisions and skills NOT migrated" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_replay: 一つのケースを新しい核で実行し、各操作後の観測を参照と比較します]
#   処理: [1: 試合核を作り開始; 2: 対象選手を探す; 3: 操作を順に適用して比較]
#   引数: [input: 正式試合入力; seed: 乱数シード文字列; item: ケース]
#   戻り値: [void]
# }
func _replay(input: Dictionary, seed_text: String, item: Dictionary) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var player: PlayerState = null
	for team: TeamState in [kernel._state.home, kernel._state.away]:
		for candidate: PlayerState in team.players:
			if candidate.identity == (item["player"] as String):
				player = candidate
	var rng: PythonRandomStream = PythonRandomStream.new(seed_text)
	# 試合開始直後の行動と拘束は参照の値を初期状態として共有します。
	var initial: Dictionary = item["initial"] as Dictionary
	player.body.action_command = initial["action"] as String
	player.body.movement_command = initial["movement"] as String
	player.body.action_timer = initial["action_timer"] as float
	_compare(player, initial, "%s/%s/initial" % [item["name"], item["player"]])
	var frames: Array = item["frames"] as Array
	for index: int in (item["ops"] as Array).size():
		_apply((item["ops"] as Array)[index] as Dictionary, player, rng)
		_compare(player, frames[index] as Dictionary, "%s/%s/%d" % [item["name"], item["player"], index])


# {
#   責務: [_apply: 一つの操作をGodotの選手状態へ適用します]
#   処理: [1: set/stamina/spend/movement/jump/vertical/knockback/tickを分岐]
#   引数: [op: 操作定義; player: 対象選手; rng: 試合専用乱数]
#   戻り値: [void]
# }
func _apply(op: Dictionary, player: PlayerState, rng: PythonRandomStream) -> void:
	var body: PlayerBodyState = player.body
	match op["op"]:
		"set":
			_apply_set(op, player)
		"stamina":
			PlayerBodySystem.update_stamina(player, op["dt"] as float)
		"spend":
			PlayerBodySystem.spend_stamina(player, op["command"] as String, op["scale"] as float)
		"movement":
			PlayerBodySystem.set_movement(player, op["command"] as String, op.get("emergency", false) as bool)
		"jump":
			PlayerBodySystem.jump(player, op["height"] as float, rng)
		"vertical":
			PlayerBodySystem.update_vertical(player, op["dt"] as float)
		"knockback":
			var direction: Array = op["dir"] as Array
			PlayerBodySystem.start_knockback(player, direction[0] as float, direction[1] as float, op["speed"] as float)
		"tick":
			PlayerBodySystem.tick_timers(player, op["dt"] as float)
			PlayerBodySystem.update_vertical(player, op["dt"] as float)
		_:
			_failures += 1
			push_error("unknown op " + str(op["op"]))


# {
#   責務: [_apply_set: 状態の直接設定を適用します]
#   処理: [1: 比率はスタミナへ換算; 2: それ以外は対応するフィールドへ代入]
#   引数: [op: 設定を含む操作; player: 対象選手]
#   戻り値: [void]
# }
func _apply_set(op: Dictionary, player: PlayerState) -> void:
	var body: PlayerBodyState = player.body
	for key: String in op:
		var value: Variant = op[key]
		match key:
			"op":
				pass
			"ratio":
				player.stamina = (value as float) * player.stamina_max
			"action":
				body.action_command = value as String
			"movement":
				body.movement_command = value as String
			"venue":
				body.venue_role = value as String
			"relax":
				body.relax_timer = value as float
			"dynamo":
				body.toughness_dynamo_timer = value as float
			"steel":
				body.steel_heart_timer = value as float
			"technique":
				body.technique_command = value as String
			"skill":
				body.skill_command = value as String
			_:
				body.set(key, value)


# {
#   責務: [_compare: 現在の選手状態を参照の観測値と比較します]
#   処理: [1: スタミナ・倍率・可否・垂直・転倒・弾き飛ばし・行動を順に照合]
#   引数: [player: 対象選手; expected: Python参照値; label: 診断名]
#   戻り値: [void]
# }
func _compare(player: PlayerState, expected: Dictionary, label: String) -> void:
	var body: PlayerBodyState = player.body
	var actual: Dictionary = {"stamina": player.stamina, "fatigue": PlayerBodySystem.fatigue_factor(player), "error": PlayerBodySystem.fatigue_error_factor(player),
		"effective": PlayerBodySystem.effective_stat(player, 0.7), "intelligence": PlayerBodySystem.effective_intelligence(player),
		"mistake": PlayerBodySystem.mistake_error_factor(player), "conserve": PlayerBodySystem.should_conserve(player),
		"conservation": PlayerBodySystem.conservation(player), "dash": PlayerBodySystem.can_dash(player), "dash_emergency": PlayerBodySystem.can_dash(player, "SAVE"),
		"intense": PlayerBodySystem.can_use_intense_action(player), "z": body.z, "vertical_speed": body.vertical_speed, "jump_cooldown": body.jump_cooldown,
		"ascending": body.jump_ascending, "fallen_timer": body.fallen_timer, "heading_motion": body.heading_motion, "knockback_timer": body.knockback_timer,
		"knockback_velocity": [body.knockback_velocity.x, body.knockback_velocity.y], "collision_cooldown": body.collision_cooldown,
		"action": body.action_command, "movement": body.movement_command, "action_timer": body.action_timer,
		"technique": body.technique_command, "skill": body.skill_command, "technique_timer": body.technique_timer, "skill_timer": body.skill_timer}
	for key: String in expected:
		_same(actual[key], expected[key], label + "." + key)
