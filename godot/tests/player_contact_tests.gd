# {
#   責務: [player_contact_tests: 選手同士の接触（重なり解消・タックル弾き飛ばし・ボール解放・再接触禁止）がPython実装と刻みごとに一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [耐える判定の条件を持たない既存の参照は差し込み口を未接続（耐えない）のまま照合します。耐える条件（resist）の参照は試合刻みの配線（MatchTickSchedule._resolve_collisions）で照合します。移動AI・反則判定は対象外です]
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
#   責務: [_same: 二つの値の一致を再帰的に記録します（数値は相対許容差）]
#   処理: [1: 配列と辞書は要素ごと; 2: 数値は許容差; 3: それ以外は等価]
#   引数: [actual: Godotの値; expected: Python参照値; label: 診断名]
#   戻り値: [void]
# }
func _same(actual: Variant, expected: Variant, label: String) -> void:
	if expected is Array:
		var actual_array: Array = actual as Array
		_assertions += 1
		if actual_array.size() != (expected as Array).size():
			_failures += 1
			push_error(label + ": size " + str(actual_array.size()) + " != " + str((expected as Array).size()))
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
#   責務: [_run: 全ケースを実行して結果を出力し終了する]
#   処理: [1: 引数とfixtureを読込; 2: ケースごとに再生; 3: 結果を出力]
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
		for item: Dictionary in (data["contact"] as Dictionary)["cases"] as Array:
			_replay(data["input"] as Dictionary, (data["contact"] as Dictionary), item)
	print("KADOCALCIO_PLAYER_CONTACT_TESTS: %d assertions, %d failures; skill resistance is checked only in resist cases" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_snapshot: 関係する選手・ボール・接触記録の観測値を参照と同じ形で作ります]
#   処理: [1: 選手の位置と弾き飛ばし; 2: ボールの所有・位置・飛行; 3: 衝突数と接触記録]
#   引数: [state: 試合状態; names: 関係する選手ID; players: IDから選手]
#   戻り値: [Dictionary: 比較用の値]
# }
func _snapshot(state: MatchState, names: Array, players: Dictionary) -> Dictionary:
	var out_players: Dictionary = {}
	for name: String in names:
		var player: PlayerState = players[name] as PlayerState
		out_players[name] = {"pos": [player.position.x, player.position.y], "knockback_timer": player.body.knockback_timer,
			"knockback_velocity": [player.body.knockback_velocity.x, player.body.knockback_velocity.y],
			"action": player.body.action_command, "action_timer": player.body.action_timer}
	var ball: BallState = state.ball
	var recovery: Variant = null
	if ball.recovery_team != null:
		recovery = "HOME" if ball.recovery_team == state.home else "AWAY"
	var contacts: Array = state.knockback_contacts.keys()
	contacts.sort()
	return {"players": out_players, "ball": {"owner": null if ball.owner == null else ball.owner.identity,
			"position": [ball.position.x, ball.position.y, ball.position.z], "velocity": [ball.velocity.x, ball.velocity.y, ball.velocity.z],
			"pickup_lock": ball.pickup_lock, "flight_type": ball.flight_type, "recovery_timer": ball.recovery_timer, "recovery_team": recovery},
		"count": state.physical_collision_count, "contacts": contacts, "cooldowns": state.knockback_pair_cooldowns.duplicate()}


# {
#   責務: [_apply_phase: 段階の配置指定を選手へ適用します]
#   処理: [1: 位置・速度・行動・技・退場を設定]
#   引数: [phase: 段階定義; players: IDから選手]
#   戻り値: [void]
# }
func _apply_phase(phase: Dictionary, players: Dictionary) -> void:
	for spec: Dictionary in phase["players"] as Array:
		var player: PlayerState = players[spec["id"]] as PlayerState
		player.position.set_values((spec["pos"] as Array)[0] as float, (spec["pos"] as Array)[1] as float)
		player.velocity.set_values((spec["vel"] as Array)[0] as float, (spec["vel"] as Array)[1] as float)
		player.body.action_command = spec["action"] as String
		player.body.technique_command = spec["technique"] as String
		player.sent_off = spec["sent_off"] as bool


# {
#   責務: [_apply_resist: 耐える判定の条件を参照と同じ持ち技・忙しさ・体力に設定します]
#   処理: [1: 両選手の持ち技とクールダウンを設定; 2: 忙しさと体力を設定; 3: 発動の集計を空にする]
#   引数: [state: 試合状態; players: IDから選手; resist: 耐える判定の条件]
#   戻り値: [void]
#   副作用: [選手の技能状態・体力・試合の発動集計を変更します]
# }
func _apply_resist(state: MatchState, players: Dictionary, resist: Dictionary) -> void:
	for name: String in ["HOME:1", "AWAY:2"]:
		var player: PlayerState = players[name] as PlayerState
		player.definition.skills = PackedStringArray(resist["held"] as Array)
		player.body.skill_cooldowns.clear()
		player.body.skill_consider_cooldowns.clear()
		for skill: String in player.definition.skills:
			player.body.skill_cooldowns[skill] = 0.0
			player.body.skill_consider_cooldowns[skill] = 0.0
		if resist["busy"] as bool:
			player.body.skill_command = "SKILL_SPIN_TURN"
			player.body.skill_timer = 0.5
		player.stamina = (resist["ratio"] as float) * player.stamina_max
	state.skill_attempt_counts.clear()
	state.skill_failure_counts.clear()
	state.skill_activation_counts.clear()


# {
#   責務: [_replay: 一つのシナリオを新しい核で実行し、各刻み後の観測を参照と比較します]
#   処理: [1: 核を作り全選手を遠くへ; 2: ボール所有を設定; 3: 段階ごとに減算と接触解決を実行して比較（耐える条件は試合刻みの配線を通す）; 4: 乱数の消費位置と発動の観測を比較]
#   引数: [input: 正式試合入力; contact: 接触参照全体; item: ケース]
#   戻り値: [void]
# }
func _replay(input: Dictionary, contact: Dictionary, item: Dictionary) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	var state: MatchState = kernel._state
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	var resist: Variant = item.get("resist_input")
	var seed_text: String = contact["seed"] as String
	if resist != null:
		seed_text = str(int((resist as Dictionary)["seed"] as float))
	var rng: PythonRandomStream = PythonRandomStream.new(seed_text)
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var index: int = 0
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			player.position.set_values((field[0] as float) + 100.0 + float(index % 12) * 150.0, (field[1] as float) + 1150.0 + float(index / 12) * 120.0)
			player.velocity.set_values(0, 0)
			player.sent_off = false
			player.body.action_command = "HOLD_POSITION"
			player.body.technique_command = "IDLE"
			player.body.skill_command = "IDLE"
			player.body.action_timer = 0.0
			index += 1
	if resist != null:
		_apply_resist(state, players, resist as Dictionary)
	var ball: BallState = state.ball
	ball.owner = null
	ball.last_touch = null
	ball.intended = null
	if item["owner"] != null:
		BallPossessionSystem.claim(ball, players[item["owner"]] as PlayerState, 8.0, -3.0)
	ball.position.set_values((item["ball"] as Array)[0] as float, (item["ball"] as Array)[1] as float, contact["ball_height"] as float)
	ball.velocity.set_values(0, 0, 0)
	var names: Array = ((item["initial"] as Dictionary)["players"] as Dictionary).keys()
	names.sort()
	var label: String = item["name"] as String
	var frame: int = 0
	var first_phase: bool = true
	for phase: Dictionary in item["phases"] as Array:
		_apply_phase(phase, players)
		if first_phase:
			_same(_snapshot(state, names, players), item["initial"], label + "/initial")
			first_phase = false
		for _step: int in phase["steps"] as int:
			PlayerContactSystem.tick_cooldowns(state, contact["step"] as float)
			if resist == null:
				PlayerContactSystem.resolve(state, rng)
			else:
				# 耐える判定の配線も含めて照合するため、試合刻みの接触解決を通します。
				MatchTickSchedule._resolve_collisions(state, contact["step"] as float, rng)
			_same(_snapshot(state, names, players), (item["frames"] as Array)[frame], "%s/%d" % [label, frame])
			frame += 1
	_same(rng.random(), item["rng_next"], label + "/rng")
	if resist != null:
		_same(_resist_observation(state, players), item["resist"], label + "/resist")


# {
#   責務: [_resist_observation: 耐える判定の条件で選手の技能状態・体力と発動集計を参照と同じ形で作ります]
#   処理: [1: 両選手の行動・クールダウン・体力; 2: 試合の発動・失敗・試行の集計]
#   引数: [state: 試合状態; players: IDから選手]
#   戻り値: [Dictionary: 比較用の値]
# }
func _resist_observation(state: MatchState, players: Dictionary) -> Dictionary:
	var skills: Dictionary = {}
	for name: String in ["HOME:1", "AWAY:2"]:
		var player: PlayerState = players[name] as PlayerState
		skills[name] = {"command": player.body.skill_command, "cooldowns": player.body.skill_cooldowns.duplicate(), "stamina": player.stamina}
	return {"skills": skills, "attempts": state.skill_attempt_counts.duplicate(), "failures": state.skill_failure_counts.duplicate(),
		"activations": state.skill_activation_counts.duplicate()}
