# {
#   責務: [player_contact_tests: 選手同士の接触（重なり解消・タックル弾き飛ばし・ボール解放・再接触禁止）がPython実装と刻みごとに一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [不動の体幹の耐える判定と奪取カウンターの所有変更を、Python参照と刻み・乱数・技能状態ごとに照合します。耐える条件（resist）も試合刻みの配線（MatchTickSchedule._resolve_collisions）を通して照合します。移動AI・反則判定は対象外です]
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
		for item: Dictionary in (data["contact"] as Dictionary)["turnover"] as Array:
			_replay_turnover(data["input"] as Dictionary, item)
	print("KADOCALCIO_PLAYER_CONTACT_TESTS: %d assertions, %d failures; stable core and turnover counter compared with Python" % [_assertions, _failures])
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
			"action": player.body.action_command, "action_timer": player.body.action_timer, "skill": _skill_view(player)}
	var ball: BallState = state.ball
	var recovery: Variant = null
	if ball.recovery_team != null:
		recovery = "HOME" if ball.recovery_team == state.home else "AWAY"
	var contacts: Array = state.knockback_contacts.keys()
	contacts.sort()
	return {"players": out_players, "ball": {"owner": null if ball.owner == null else ball.owner.identity,
			"position": [ball.position.x, ball.position.y, ball.position.z], "velocity": [ball.velocity.x, ball.velocity.y, ball.velocity.z],
			"pickup_lock": ball.pickup_lock, "flight_type": ball.flight_type, "recovery_timer": ball.recovery_timer, "recovery_team": recovery},
		"count": state.physical_collision_count, "contacts": contacts, "cooldowns": state.knockback_pair_cooldowns.duplicate(),
		"skill_counts": _skill_counts(state)}


# {
#   責務: [_skill_view: 一人の技能状態（コマンド・持続・スタミナ・再使用待ち）を参照と同じ形で作ります]
#   処理: [1: コマンドと持続・スタミナを写す; 2: 再使用待ちと検討待ちを複製する]
#   引数: [player: 選手]
#   戻り値: [Dictionary: 比較用の技能状態]
# }
func _skill_view(player: PlayerState) -> Dictionary:
	return {"command": player.body.skill_command, "timer": player.body.skill_timer, "stamina": player.stamina,
		"cooldowns": player.body.skill_cooldowns.duplicate(), "consider": player.body.skill_consider_cooldowns.duplicate()}


# {
#   責務: [_skill_counts: 試合全体の技能の試み・失敗・発動の集計を参照と同じ形で作ります]
#   処理: [1: 三つの集計を複製する]
#   引数: [state: 試合状態]
#   戻り値: [Dictionary: 比較用の集計]
# }
func _skill_counts(state: MatchState) -> Dictionary:
	return {"attempt": state.skill_attempt_counts.duplicate(), "failure": state.skill_failure_counts.duplicate(),
		"activation": state.skill_activation_counts.duplicate()}


# {
#   責務: [_reset_skills: 全選手の技能を未保有・待機の初期状態へ戻します]
#   処理: [1: 保有技能を空にする; 2: 再使用待ち・検討待ち・コマンド・持続を初期化する]
#   引数: [players: IDから選手]
#   戻り値: [void]
#   副作用: [選手の技能状態を更新します]
# }
func _reset_skills(players: Dictionary) -> void:
	for key: String in players:
		var player: PlayerState = players[key] as PlayerState
		player.definition.skills = PackedStringArray()
		player.body.skill_cooldowns = {}
		player.body.skill_consider_cooldowns = {}
		player.body.skill_command = "IDLE"
		player.body.skill_timer = 0.0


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
		var skill: String = spec["skill"] as String
		player.body.skill_command = skill
		player.body.skill_timer = 0.0 if skill == "IDLE" else 0.5


# {
#   責務: [_apply_resist: 耐える判定の条件の体力の割合と発動の集計を参照と同じ形に設定します]
#   処理: [1: 両選手の体力を最大体力へ条件の割合で設定する; 2: 発動の集計を空にする]
#   引数: [state: 試合状態; players: IDから選手; resist: 耐える判定の条件]
#   戻り値: [void]
#   副作用: [選手の体力・試合の発動集計を変更します。持ち技と忙しさは段階の配置と保有指定で設定済みです]
# }
func _apply_resist(state: MatchState, players: Dictionary, resist: Dictionary) -> void:
	for name: String in ["HOME:1", "AWAY:2"]:
		var player: PlayerState = players[name] as PlayerState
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
	var rng: PythonRandomStream = PythonRandomStream.new(item["seed"] as String)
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
	# 技能は指定した選手だけに保有させ、それ以外は未保有のまま照合します。
	_reset_skills(players)
	for held_id: String in item["held"]:
		(players[held_id] as PlayerState).definition.skills = PackedStringArray(item["held"][held_id] as Array)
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


# {
#   責務: [_replay_turnover: 奪取カウンターのケースを実Godotの所有変更で再生し、変更前後と乱数をPython参照と比較します]
#   処理: [1: 核と選手の技能を配置する; 2: 前の保有者を通常の所有変更で置く; 3: 乱数と集計を固定して新しい保有者へ所有変更する; 4: 前後と乱数の次の値を比較する]
#   引数: [input: 正式試合入力; item: 奪取ケース]
#   戻り値: [void: 差分を失敗数へ記録します]
#   副作用: [試合核と選手の技能状態を更新します]
# }
func _replay_turnover(input: Dictionary, item: Dictionary) -> void:
	var label: String = "turnover/" + (item["name"] as String)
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
	_reset_skills(players)
	(players[item["new"]] as PlayerState).definition.skills = PackedStringArray(item["held"] as Array)
	var ball: BallState = state.ball
	ball.owner = null
	ball.last_touch = null
	ball.intended = null
	var offset: Array = [8.0, -3.0]
	if item["previous"] != null:
		BallPossessionSystem.change_owner(state, players[item["previous"]] as PlayerState,
			PythonRandomStream.new(item["seed"] as String), offset)
	# 前の保有者を置いた乱数と集計は除き、新しい保有者への変更だけを比べます。
	state.skill_attempt_counts = {}
	state.skill_failure_counts = {}
	state.skill_activation_counts = {}
	state.counterattack_timer = {"HOME": 0.0, "AWAY": 0.0}
	# 判断待ちも0へ戻し、変更で決まる値だけを比べます。
	state.decision_timer = 0.0
	var names: Array = ((item["before"] as Dictionary)["confidence"] as Dictionary).keys()
	names.sort()
	_same(_turnover_snapshot(state, players, names), item["before"], label + "/before")
	var rng: PythonRandomStream = PythonRandomStream.new(item["seed"] as String)
	BallPossessionSystem.change_owner(state, players[item["new"]] as PlayerState, rng, offset)
	_same(_turnover_snapshot(state, players, names), item["after"], label + "/after")
	_same(rng.random(), item["rng_next"], label + "/rng")


# {
#   責務: [_turnover_snapshot: 所有変更後の奪取カウンター関連の観測値を参照と同じ形で作ります]
#   処理: [1: 所有者と側ごとのカウンター残り秒; 2: 関係する選手の自信と技能状態; 3: 技能集計と判断待ち]
#   引数: [state: 試合状態; players: IDから選手; names: 関係する選手ID]
#   戻り値: [Dictionary: 比較用の値]
# }
func _turnover_snapshot(state: MatchState, players: Dictionary, names: Array) -> Dictionary:
	var confidence: Dictionary = {}
	var skill: Dictionary = {}
	for name: String in names:
		var player: PlayerState = players[name] as PlayerState
		confidence[name] = player.confidence
		skill[name] = _skill_view(player)
	return {"owner": null if state.ball.owner == null else state.ball.owner.identity,
		"counterattack": {"HOME": state.counterattack_timer["HOME"], "AWAY": state.counterattack_timer["AWAY"]},
		"confidence": confidence, "skill": skill, "skill_counts": _skill_counts(state), "decision_timer": state.decision_timer}
