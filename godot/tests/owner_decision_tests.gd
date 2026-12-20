# {
#   責務: [owner_decision_tests: 保持者の判断（OwnerDecisionSystem）・キャリーのスキル選択・ゴールライン際の切り返しがPython実装と多数の条件で一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数; _cases: 実行したケース数]
#   補足: [シュート・パス（通常・ノールック・クロス・スルー）・クリア・キープ・キャリー（ドリブル）のスキル・ゴールライン際の切り返し・GKの配球・スキル発動の成功と不成功・知性による判断・ボールの追従（ドリブルの保護）を含みます。全選手・ボール・予約キック・集計・イベント・乱数の次の値を1e-9の許容差で比べます]
# }
extends SceneTree

const TOLERANCE: float = 1e-9
const PLAYER_FIELDS: Array[String] = ["skill", "confidence", "sent_off"]
const BODY_EXTRA: Array[String] = ["cruyff_timer", "razor_dribble_timer", "roulette_timer", "post_play_timer", "high_speed_dribble_timer", "toughness_dynamo_timer",
	"tricky_feint_timer", "shadow_striker_timer", "simulation_timer", "one_trap_shot_timer", "kick_motion_duration"]
const BODY_RESET: Array[String] = ["fallen_timer", "slide_timer", "slide_cooldown", "z", "roulette_timer", "roulette_success", "cruyff_timer", "post_play_timer",
	"razor_dribble_timer", "tricky_feint_timer", "high_speed_dribble_timer", "one_side_cut_timer", "demon_press_timer"]

var _assertions: int = 0
var _failures: int = 0
var _cases: int = 0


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
#   責務: [_run: 全ケースを再生して結果を出力し終了する]
#   処理: [1: 引数とfixtureを読込; 2: ケースごとに新しい核で再生; 3: 結果を出力]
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
		var section: Dictionary = data["owner_decision"] as Dictionary
		var index: int = 0
		for item: Dictionary in section["cases"] as Array:
			_replay(data["input"] as Dictionary, section, item, index)
			index += 1
	print("KADOCALCIO_OWNER_DECISION_TESTS: %d cases, %d assertions, %d failures; owner decision, carry skill and goal line cutback included" % [_cases, _assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_identity: 選手の識別名を返します]
#   処理: [1: nullならnull]
#   引数: [player: 選手またはnull]
#   戻り値: [Variant: 識別名またはnull]
# }
func _identity(player: PlayerState) -> Variant:
	return null if player == null else player.identity


# {
#   責務: [_team_name: チームを参照と同じ名前にします]
#   処理: [1: nullはNONE; 2: 試合のチームと照合]
#   引数: [state: 試合状態; team: チームまたはnull]
#   戻り値: [String: NONE・HOME・AWAY]
# }
func _team_name(state: MatchState, team: Variant) -> String:
	if team == null:
		return "NONE"
	return "HOME" if team == state.home else "AWAY"


# {
#   責務: [_apply_attr: 属性一つを能力・選手・身体状態のいずれかへ差し込みます]
#   処理: [1: 能力キーなら正規化能力へ; 2: イエロー枚数は整数で; 3: 選手の値と身体状態を振り分ける]
#   引数: [player: 選手; key: 属性名; value: 値; stat_keys: Python属性からGodot能力キー]
#   戻り値: [void]
# }
func _apply_attr(player: PlayerState, key: String, value: Variant, stat_keys: Dictionary) -> void:
	if stat_keys.has(key):
		player.definition.normalized_stats[stat_keys[key]] = value
	elif key == "yellow_cards":
		player.yellow_cards = int(value as float)
	elif key in PLAYER_FIELDS:
		player.set(key, value)
	else:
		player.body.set(key, value)


# {
#   責務: [_setup: 全選手・ボール・試合状態をケースどおりに設定します]
#   処理: [1: 各選手の位置・速度・疲労・行動・スキルを設定し身体状態を基準へ戻す; 2: 属性を差し込む; 3: 戦術・ボール・集計を設定]
#   引数: [state: 試合状態; players: 識別名から選手; section: 参照の共通部（既定値と能力キー）; item: ケース]
#   戻り値: [void]
# }
func _setup(state: MatchState, players: Dictionary, section: Dictionary, item: Dictionary) -> void:
	var defaults: Dictionary = section["defaults"] as Dictionary
	var stat_keys: Dictionary = section["stat_keys"] as Dictionary
	for name: String in players:
		var player: PlayerState = players[name] as PlayerState
		var spec: Dictionary = defaults.duplicate(true)
		spec.merge((item["specs"] as Dictionary)[name] as Dictionary, true)
		var body: PlayerBodyState = player.body
		var pos: Array = spec["pos"] as Array
		player.position.set_values(pos[0] as float, pos[1] as float)
		var vel: Array = spec["vel"] as Array
		player.velocity.set_values(vel[0] as float, vel[1] as float)
		player.stamina = (spec["ratio"] as float) * player.stamina_max
		body.action_command = spec["action"] as String
		body.technique_command = spec["technique"] as String
		body.skill_command = spec["skill_command"] as String
		body.action_timer = 0.0
		body.technique_timer = 0.0
		body.skill_timer = 0.0
		body.command_target.set_values(0, 0)
		player.definition.skills = PackedStringArray(spec["held"] as Array)
		body.skill_cooldowns.clear()
		body.skill_consider_cooldowns.clear()
		for skill: String in spec["held"] as Array:
			body.skill_cooldowns[skill] = (spec["cooldowns"] as Dictionary).get(skill, 0.0)
			body.skill_consider_cooldowns[skill] = (spec["consider"] as Dictionary).get(skill, 0.0)
		for key: String in BODY_RESET:
			body.set(key, 0.0)
		body.slide_kick_used = false
		body.slide_foul_checked = false
		var attrs: Dictionary = (defaults["attrs"] as Dictionary).duplicate(true)
		attrs.merge(spec["attrs"] as Dictionary, true)
		for key: String in attrs:
			_apply_attr(player, key, attrs[key], stat_keys)
	state.home.tactic = item["home_tactic"] as String
	state.away.tactic = item["away_tactic"] as String
	var holder: PlayerState = players[item["holder"] if item.has("holder") else item["owner"]] as PlayerState
	var ball: BallState = state.ball
	ball.owner = holder
	ball.last_touch = null
	ball.intended = null
	ball.position.set_values(holder.position.x, holder.position.y, item["ball_z"] as float)
	ball.velocity.set_values(0, 0, 0)
	state.decision_timer = 0.0
	state.pending_kick.clear()
	state.slide_attempts = 0
	state.skill_attempt_counts = {}
	state.skill_failure_counts = {}
	state.skill_activation_counts = {}
	_setup_extras(state, players, item)


# {
#   責務: [_setup_extras: 基本の設定に加えて、目標・向き・保持位置・試合状態・コーナー局面を整えます]
#   処理: [1: 全選手の目標を設定; 2: 保持者の向きを設定; 3: ボールの保持位置と応答; 4: 判断待ち・停滞・時間・倍率; 5: コーナー局面]
#   引数: [state: 試合状態; players: 識別名から選手; item: ケース]
#   戻り値: [void]
# }
func _setup_extras(state: MatchState, players: Dictionary, item: Dictionary) -> void:
	for name: String in players:
		var aim: Array = ((item["specs"] as Dictionary)[name] as Dictionary)["target"] as Array
		(players[name] as PlayerState).target.set_values(aim[0] as float, aim[1] as float)
	var owner: PlayerState = players[item["owner"] as String] as PlayerState
	var dirs: Dictionary = item["dirs"] as Dictionary
	owner.body.cruyff_direction.set_values((dirs["cruyff"] as Array)[0] as float, (dirs["cruyff"] as Array)[1] as float)
	owner.body.tricky_feint_direction.set_values((dirs["tricky"] as Array)[0] as float, (dirs["tricky"] as Array)[1] as float)
	owner.body.roulette_direction.set_values((dirs["roulette"] as Array)[0] as float, (dirs["roulette"] as Array)[1] as float)
	var offset: Array = item["offset"] as Array
	state.ball.control_offset = offset[0] as float
	state.ball.control_offset_y = offset[1] as float
	state.ball.last_keeper_response = item["response"] as String
	state.decision_timer = item["decision_timer"] as float
	state.possession_stagnation = item["stagnation"] as float
	state.clock.game_time = item["game_time"] as float
	state.ai_rethink_multiplier = item["multiplier"] as float
	var corner: Dictionary = item["corner"] as Dictionary
	var counters: Array[PlayerState] = []
	for name: String in corner["counters"] as Array:
		counters.append(players[name] as PlayerState)
	var defending: Variant = null
	if corner["defending"] == "HOME":
		defending = state.home
	elif corner["defending"] == "AWAY":
		defending = state.away
	state.corner = {"attacking": null, "defending": defending, "attackers": [] as Array[PlayerState], "defenders": [] as Array[PlayerState],
		"counter_players": counters, "phase_timer": corner["timer"] as float}


# {
#   責務: [_snapshot: 実行後の全選手・ボール・集計・再開・通知・乱数位置を参照と同じ形で写します]
#   処理: [1: 全選手の位置・行動・スキル・スライド状態; 2: ボールの全項目; 3: 集計・予約・再開・レフェリー・通知・乱数位置]
#   引数: [state: 試合状態; players: 識別名から選手; baseline: 実行前までの通知の通し番号; rng: 乱数]
#   戻り値: [Dictionary: 比較用の値]
# }
func _snapshot(state: MatchState, players: Dictionary, baseline: int, rng: ObservedMatchRandom) -> Dictionary:
	var ball: BallState = state.ball
	var people: Dictionary = {}
	for name: String in players:
		var p: PlayerState = players[name] as PlayerState
		var b: PlayerBodyState = p.body
		people[name] = {"pos": [p.position.x, p.position.y], "vel": [p.velocity.x, p.velocity.y], "stamina": p.stamina, "confidence": p.confidence,
			"action": [b.action_command, b.action_timer, b.command_target.x, b.command_target.y], "technique": [b.technique_command, b.technique_timer],
			"skill": [b.skill_command, b.skill_timer], "movement": b.movement_command, "fallen": b.fallen_timer, "yellow": p.yellow_cards, "sent_off": p.sent_off,
			"slide": [b.slide_timer, b.slide_cooldown, b.slide_direction_x, b.slide_direction_y, b.slide_kick_used, b.slide_foul_checked],
			"last_slide_kick": b.last_slide_kick, "kick": [b.kick_motion_active, b.kick_motion_elapsed],
			"cooldowns": b.skill_cooldowns.duplicate(), "consider": b.skill_consider_cooldowns.duplicate()}
	var texts: Array = []
	for event: Dictionary in state.events.after(baseline):
		texts.append(event["text"])
	var pending_command: String = "" if state.pending_kick.is_empty() else state.pending_kick["command"] as String
	var pending_player: Variant = null if state.pending_kick.is_empty() else state.pending_kick["player"]
	var restart_team: Variant = state.restart.get("team")
	var taker: Variant = state.restart.get("taker")
	return {"players": people,
		"ball": {"position": ball.position.to_array(), "velocity": ball.velocity.to_array(), "control_offset": [ball.control_offset, ball.control_offset_y],
			"curve_acceleration": ball.curve_acceleration, "knuckle_amplitude": ball.knuckle_amplitude, "flight_type": ball.flight_type,
			"recovery_timer": ball.recovery_timer, "pickup_lock": ball.pickup_lock, "eye_contact_bonus": ball.eye_contact_bonus,
			"catch_forbidden": ball.catch_forbidden, "last_keeper_response": ball.last_keeper_response, "shot_outcome": ball.shot_outcome,
			"pass_outcome": ball.pass_outcome, "flight_serial": ball.flight_serial, "recovery_team": _team_name(state, ball.recovery_team),
			"owner": _identity(ball.owner), "last_touch": _identity(ball.last_touch), "intended": _identity(ball.intended)},
		"decision_timer": state.decision_timer, "slide_attempts": state.slide_attempts,
		"skills": {"attempt": state.skill_attempt_counts.duplicate(), "failure": state.skill_failure_counts.duplicate(), "activation": state.skill_activation_counts.duplicate()},
		"counts": {"foul": state.foul_count, "card": state.card_count, "restart": state.restart_counts.duplicate(), "keeper": state.keeper_response_counts.duplicate()},
		"counter": state.counterattack_timer.duplicate(),
		"pending": [not state.pending_kick.is_empty(), pending_command, pending_player],
		"restart": [state.restart.get("type", ""), _team_name(state, restart_team), null if taker == null else (taker as PlayerState).identity,
			state.restart.get("stoppage_timer", 0.0), state.clock.banner, state.clock.banner_timer],
		"referee": [state.referee_active, state.referee_card, state.referee_timer, _identity(state.referee_player)],
		"events": texts, "rng_next": rng.random(), "extra": _extra(state, players)}


# {
#   責務: [_extra: 保持者の判断が変える項目（スキル・動きのタイマー・向き・予約キックの詳細）を参照と同じ形で写します]
#   処理: [1: 全選手のタイマーと向きを写す; 2: 予約キックの目標選手・セットプレー技術・目標点を写す]
#   引数: [state: 試合状態; players: 識別名から選手]
#   戻り値: [Dictionary: 比較用の値]
# }
func _extra(state: MatchState, players: Dictionary) -> Dictionary:
	var bodies: Dictionary = {}
	for name: String in players:
		var b: PlayerBodyState = (players[name] as PlayerState).body
		var timers: Array = []
		for key: String in BODY_EXTRA:
			timers.append(b.get(key))
		bodies[name] = {"timers": timers, "directions": [[b.cruyff_direction.x, b.cruyff_direction.y], [b.tricky_feint_direction.x, b.tricky_feint_direction.y],
			[b.roulette_direction.x, b.roulette_direction.y]]}
	var pending: Array = [null, null, null]
	if not state.pending_kick.is_empty():
		var point: Array = state.pending_kick["target_point"] as Array
		pending = [state.pending_kick["target_player"], state.pending_kick["set_piece_skill"], [point[0], point[1]]]
	return {"bodies": bodies, "pending": pending}


# {
#   責務: [_act: 種別ごとに保持者の判断・キャリーのスキル選択・切り返しを実行します]
#   処理: [1: 判断なら一刻み進める; 2: キャリーなら最寄りの相手と距離を使って選択し結果を配列にする; 3: 切り返しなら強制]
#   引数: [state: 試合状態; players: 識別名から選手; item: ケース; rng: 乱数]
#   戻り値: [Variant: キャリーなら[相手名, 距離, null か [行動, x, y, 移動]]。それ以外はnull]
# }
func _act(state: MatchState, players: Dictionary, item: Dictionary, rng: ObservedMatchRandom) -> Variant:
	var kind: String = item["kind"] as String
	if kind == "owner_decision":
		OwnerDecisionSystem.update(state, item["dt"] as float, rng)
		return null
	if kind == "cutback":
		CarrySkillRules.enforce_goal_line_cutback(state)
		return null
	var outcome: Array = item["outcome"] as Array
	var result: Dictionary = CarrySkillRules.choose_owner_carry_skill(state, players[item["owner"] as String] as PlayerState, players[outcome[0] as String] as PlayerState, outcome[1] as float, rng)
	var picked: Variant = null
	if not result.is_empty():
		var point: Array = result["target"] as Array
		picked = [result["command"], point[0], point[1], result["locomotion"]]
	return [outcome[0], outcome[1], picked]


# {
#   責務: [_replay: 一つのケースを新しい核で再生し、実行後の観測を参照と比べます]
#   処理: [1: 核を作って開始; 2: 設定を反映し乱数を固定; 3: 予約キックを作る; 4: 種別ごとにタックルかスライドのキックを実行; 5: 観測を比べる]
#   引数: [input: 正式試合入力; section: 参照の共通部; item: ケース; case_index: 通し番号]
#   戻り値: [void]
# }
func _replay(input: Dictionary, section: Dictionary, item: Dictionary, case_index: int) -> void:
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		return
	_cases += 1
	var state: MatchState = kernel._state
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	_setup(state, players, section, item)
	var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
	var baseline: int = state.events.after(0).size()
	var begun: bool = false
	if item["pending"] as bool:
		begun = PendingKickSystem.begin(state, players[item["owner"] as String] as PlayerState, "PASS", players[item["mate"] as String] as PlayerState)
	_same(begun, item["begun"], "owner#%d.begun" % case_index)
	var outcome: Variant = _act(state, players, item, rng)
	_same(outcome, item["outcome"], "owner#%d.outcome" % case_index)
	_same(_snapshot(state, players, baseline, rng), item["expected"], "%s#%d" % [item["kind"], case_index])
