# {
#   責務: [movement_tests: 移動系（保持の停滞・動的状態・縦移動・選手の移動・攻撃のラン・守備行動・パスカットの狙い・サポート順位と一連の段階）がPython実装と多数の条件で一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数; _cases: 実行したケース数; _roster: 観測時点の識別名から選手]
#   補足: [攻撃・守備・保持者・GK・ルーズボール・パスカット・回収・ゴール付近の走者・プレス・マーク・休息・弾き飛ばし・転倒・スライド・空中・予約キック・交代後・連携・共有キャッシュの使い回しを含みます。全選手・試合状態・キャッシュ・集計・通知・乱数の次の値を1e-9の許容差で比べます。試合全体の照合ではありません]
# }
extends SceneTree

const TOLERANCE: float = 1e-9
const PLAYER_FIELDS: Array[String] = ["skill", "confidence", "sent_off", "aggressiveness", "tactical_loyalty", "zone_awareness", "position_awareness",
	"personal_tactic", "personal_tactic_timer", "roam_timer", "ai_rethink_timer"]
const BODY_RESET: Array[String] = ["fallen_timer", "slide_timer", "slide_cooldown", "z", "roulette_timer", "roulette_success", "cruyff_timer", "post_play_timer",
	"razor_dribble_timer", "tricky_feint_timer", "high_speed_dribble_timer", "one_side_cut_timer", "demon_press_timer"]
const BODY_TIMERS: Array[String] = ["relax_timer", "steel_heart_timer", "keeper_attack_timer", "super_save_timer", "chasing_timer", "demon_press_timer",
	"one_side_cut_timer", "high_speed_dribble_timer", "fallen_timer", "slide_timer", "slide_cooldown", "knockback_timer", "roulette_timer",
	"shadow_striker_timer", "collision_cooldown", "kick_recovery_timer"]

var _assertions: int = 0
var _failures: int = 0
var _cases: int = 0
var _roster: Dictionary = {}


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
		_assertions += 1
		if not actual is Array or (actual as Array).size() != (expected as Array).size():
			_failures += 1
			push_error(label + ": size " + str(actual) + " != " + str(expected))
			return
		for index: int in (actual as Array).size():
			_same((actual as Array)[index], (expected as Array)[index], label + "[%d]" % index)
		return
	if expected is Dictionary:
		_assertions += 1
		if not actual is Dictionary or (actual as Dictionary).size() != (expected as Dictionary).size():
			_failures += 1
			push_error(label + ": keys " + str(actual) + " != " + str(expected))
			return
		for key: String in expected:
			_same((actual as Dictionary).get(key), (expected as Dictionary)[key], label + "." + key)
		return
	_assertions += 1
	var ok: bool = false
	if (expected is float or expected is int) and not actual is bool:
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
		var section: Dictionary = data["movement"] as Dictionary
		var index: int = 0
		for item: Dictionary in section["cases"] as Array:
			_replay(data["input"] as Dictionary, section, item, index)
			index += 1
	print("KADOCALCIO_MOVEMENT_TESTS: %d cases, %d assertions, %d failures; movement, dynamic states, stagnation, vertical, attacking run, defensive action, intercept target, support context and the players-stage sequence; not a whole-match oracle" % [_cases, _assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_identity: 選手の識別名を返します]
#   処理: [1: nullならnull; 2: 現在の名簿にいる物だけ識別名にする]
#   引数: [player: 選手またはnull]
#   戻り値: [Variant: 識別名またはnull]
# }
func _identity(player: Variant) -> Variant:
	if player == null:
		return null
	# 交代で退いた選手（同じ席の識別名を持つ別の物）はPythonの観測と同じく名簿に無いのでnullにします。
	var found: Variant = _roster.get((player as PlayerState).identity)
	return (player as PlayerState).identity if found == player else null


# {
#   責務: [_point: 配列の点を[x,y]の浮動小数へ直します]
#   処理: [1: 2要素を取り出す]
#   引数: [value: 配列]
#   戻り値: [Array: [x, y]]
# }
func _point(value: Variant) -> Array:
	var source: Array = value as Array
	return [source[0] as float, source[1] as float]


# {
#   責務: [_apply_attr: 属性一つを能力・選手・身体状態のいずれかへ差し込みます]
#   処理: [1: 能力キーなら正規化能力へ; 2: 選手の値か身体状態かを振り分け、整数の欄は整数へ直す]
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
	elif typeof(player.body.get(key)) == TYPE_INT:
		player.body.set(key, int(value as float))
	else:
		player.body.set(key, value)


# {
#   責務: [_setup_players: 全選手の基本の設定（位置・速度・疲労・行動・スキル・属性）と付加情報（目標・徘徊・警戒度・判断キャッシュ・連携・弾き飛ばし・ルーレット）を反映します]
#   処理: [1: タックルの照合と同じ基本の設定; 2: 付加情報を写す]
#   引数: [players: 識別名から選手; section: 参照の共通部; item: ケース]
#   戻り値: [void]
# }
func _setup_players(players: Dictionary, section: Dictionary, item: Dictionary) -> void:
	var defaults: Dictionary = section["defaults"] as Dictionary
	var stat_keys: Dictionary = section["stat_keys"] as Dictionary
	for name: String in players:
		var player: PlayerState = players[name] as PlayerState
		var spec: Dictionary = defaults.duplicate(true)
		spec.merge((item["specs"] as Dictionary)[name] as Dictionary, true)
		var body: PlayerBodyState = player.body
		var pos: Array = _point(spec["pos"])
		player.position.set_values(pos[0] as float, pos[1] as float)
		var vel: Array = _point(spec["vel"])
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
		_setup_extra(players, player, spec)


# {
#   責務: [_setup_extra: 一人の付加情報（目標・徘徊・警戒度・判断キャッシュ・連携・弾き飛ばし・ルーレットの向き）を写します]
#   処理: [1: 各値を選手と身体状態へ写す]
#   引数: [players: 識別名から選手; player: 選手; spec: 設定]
#   戻り値: [void]
# }
func _setup_extra(players: Dictionary, player: PlayerState, spec: Dictionary) -> void:
	var extra: Dictionary = spec["extra"] as Dictionary
	var aim: Array = _point(spec["target"])
	player.target.set_values(aim[0] as float, aim[1] as float)
	player.roam.set_values((extra["roam"] as Array)[0] as float, (extra["roam"] as Array)[1] as float)
	player.roam_target.set_values((extra["roam_target"] as Array)[0] as float, (extra["roam_target"] as Array)[1] as float)
	player.alertness = (extra["alertness"] as Dictionary).duplicate()
	var ai: Variant = extra["ai"]
	player.ai_decision_context = null
	player.ai_cached_action = "HOLD_POSITION"
	player.ai_cached_target.set_values(0, 0)
	player.ai_cached_locomotion = "WALK"
	if ai != null:
		var context: Array = (ai as Array)[0] as Array
		player.ai_decision_context = [context[0], (players[context[1] as String] as PlayerState).get_instance_id(), context[2]]
		player.ai_cached_action = (ai as Array)[1] as String
		var cached: Array = _point((ai as Array)[2])
		player.ai_cached_target.set_values(cached[0] as float, cached[1] as float)
		player.ai_cached_locomotion = (ai as Array)[3] as String
	var body: PlayerBodyState = player.body
	body.combination_timer = 0.0
	body.combination_partner = null
	body.combination_quality = 0.0
	var spot: Array = _point(spec["pos"])
	if extra["combination"] != null:
		var combination: Array = extra["combination"] as Array
		body.combination_timer = combination[0] as float
		body.combination_partner = players[combination[1] as String] as PlayerState
		body.combination_quality = combination[3] as float
		spot = _point(combination[2])
	body.combination_target.set_values(spot[0] as float, spot[1] as float)
	body.knockback_velocity.set_values((extra["knockback"] as Array)[0] as float, (extra["knockback"] as Array)[1] as float)
	body.roulette_direction.set_values((extra["roulette"] as Array)[0] as float, (extra["roulette"] as Array)[1] as float)


# {
#   責務: [_setup_match: ボール・試合状態・予約キック・交代をケースどおりに設定します]
#   処理: [1: 戦術とボール; 2: 試合状態（時間・倍率・停滞・基準・動的状態・演算経過・得点・カテナチオ・カウンター）; 3: 予約キック; 4: 交代]
#   引数: [state: 試合状態; players: 識別名から選手; item: ケース; rng: 試合専用乱数]
#   戻り値: [Array: [予約キックを作れたか, 交代の結果の一覧]]
# }
func _setup_match(state: MatchState, players: Dictionary, item: Dictionary, rng: ObservedMatchRandom) -> Array:
	state.home.tactic = item["home_tactic"] as String
	state.away.tactic = item["away_tactic"] as String
	var ball_case: Dictionary = item["ball"] as Dictionary
	var ball: BallState = state.ball
	ball.owner = null if item["owner"] == null else players[item["owner"] as String] as PlayerState
	ball.last_touch = null
	var spot: Array = _point(ball_case["pos"])
	ball.position.set_values(spot[0] as float, spot[1] as float, item["ball_z"] as float)
	var vel: Array = _point(ball_case["vel"])
	ball.velocity.set_values(vel[0] as float, vel[1] as float, 0.0)
	ball.intended = null if ball_case["intended"] == null else players[ball_case["intended"] as String] as PlayerState
	var destination: Array = _point(ball_case["destination"])
	ball.intended_destination.set_values(destination[0] as float, destination[1] as float)
	ball.flight_type = ball_case["flight"] as String
	ball.shot_serial = int(ball_case["shot_serial"] as float)
	ball.shot_deception = ball_case["deception"] as float
	ball.shot_outcome = ball_case["outcome"] as String
	ball.recovery_team = null
	ball.recovery_timer = 0.0
	if ball_case["recovery"] != null:
		ball.recovery_team = state.home if (ball_case["recovery"] as Array)[0] == "HOME" else state.away
		ball.recovery_timer = (ball_case["recovery"] as Array)[1] as float
	var game: Dictionary = item["match"] as Dictionary
	state.decision_timer = 0.0
	state.pending_kick.clear()
	state.slide_attempts = 0
	state.skill_attempt_counts = {}
	state.skill_failure_counts = {}
	state.skill_activation_counts = {}
	state.clock.game_time = game["game_time"] as float
	state.ai_rethink_multiplier = game["multiplier"] as float
	state.possession_stagnation = game["stagnation"] as float
	var anchor: Array = _point(game["anchor"])
	state.possession_anchor.set_values(anchor[0] as float, anchor[1] as float)
	state.possession_anchor_owner = null if game["anchor_owner"] == null else players[game["anchor_owner"] as String] as PlayerState
	state.dynamic_state_timer = game["dynamic_timer"] as float
	state.clock.simulation_elapsed = game["elapsed"] as float
	state.home.score = int((game["score"] as Array)[0] as float)
	state.away.score = int((game["score"] as Array)[1] as float)
	var catenaccio: Array = game["catenaccio"] as Array
	state.catenaccio_timer = {"HOME": catenaccio[0] as float, "AWAY": catenaccio[1] as float}
	state.catenaccio_cooldown = {"HOME": catenaccio[2] as float, "AWAY": catenaccio[3] as float}
	state.counterattack_timer = {"HOME": (game["counter"] as Array)[0] as float, "AWAY": (game["counter"] as Array)[1] as float}
	var begun: bool = false
	if item["pending"] as bool:
		begun = PendingKickSystem.begin(state, players[item["holder"] as String] as PlayerState, "PASS", players[item["mate"] as String] as PlayerState)
	var executed: Array = []
	for request: Array in item["sub"] as Array:
		var team: TeamState = state.home if request[0] == "HOME" else state.away
		var outgoing: PlayerState = team.players[int(request[1] as float)]
		executed.append(SubstitutionSystem.execute_substitution(state, team, outgoing, team.bench[int(request[2] as float)] as Dictionary, rng))
	return [begun, executed]


# {
#   責務: [_players_of: 現在の名簿から識別名と選手の対応を作ります]
#   処理: [1: HOME→AWAYの名簿を写す]
#   引数: [state: 試合状態]
#   戻り値: [Dictionary: 識別名から選手]
# }
func _players_of(state: MatchState) -> Dictionary:
	var players: Dictionary = {}
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			players[player.identity] = player
	return players


# {
#   責務: [_decision: 判断の戻り値を参照と同じ形にします]
#   処理: [1: 行動・x・y・移動を並べる]
#   引数: [result: [行動, [x,y], 移動]]
#   戻り値: [Array: [行動, x, y, 移動]]
# }
func _decision(result: Array) -> Array:
	return [result[0], (result[1] as Array)[0], (result[1] as Array)[1], result[2]]


# {
#   責務: [_act: 種別ごとに移動系の処理を実行し、戻り値を参照と同じ形で返します]
#   処理: [1: 刻みの種別は演算経過を進めて呼ぶ; 2: 停滞は保持者を変えて動かしながら数える; 3: 判断の種別は直接呼ぶ]
#   引数: [state: 試合状態; players: 識別名から選手; item: ケース; rng: 試合専用乱数]
#   戻り値: [Variant: 参照のoutcomeと同じ形]
# }
func _act(state: MatchState, players: Dictionary, item: Dictionary, rng: ObservedMatchRandom) -> Variant:
	var kind: String = item["kind"] as String
	var dt: float = item["dt"] as float
	if kind in ["movement", "dynamic", "vertical", "sequence"]:
		for _step: int in int(item["steps"] as float):
			state.clock.simulation_elapsed += dt
			if kind == "sequence":
				DynamicStateSystem.update_possession_stagnation(state, dt, rng)
			if kind in ["dynamic", "sequence"]:
				DynamicStateSystem.update_dynamic_player_states(state, dt, rng)
			if kind in ["vertical", "sequence"]:
				DynamicStateSystem.update_vertical_motion(state, dt, rng)
			if kind in ["movement", "sequence"]:
				MovementSystem.update_player_movement(state, dt, rng)
		return null
	if kind == "stagnation":
		var trace: Array = []
		for link: Array in item["chain"] as Array:
			var owner: PlayerState = null if link[0] == null else players[link[0] as String] as PlayerState
			state.ball.owner = owner
			if owner != null:
				owner.position.set_values(owner.position.x + (link[1] as float), owner.position.y + (link[2] as float))
			DynamicStateSystem.update_possession_stagnation(state, dt, rng)
			trace.append([state.possession_stagnation, state.possession_anchor.x, state.possession_anchor.y])
		return trace
	var actor: PlayerState = players[item["actor"] as String] as PlayerState
	var holder: PlayerState = players[item["holder"] as String] as PlayerState
	if kind == "attacking_run":
		return _decision(OffBallSystem.choose_attacking_run(state, actor, _point(item["shape"]), holder, rng))
	if kind == "defensive":
		var expected: Dictionary = item["outcome"] as Dictionary
		var rank: Variant = null
		if expected["rank"] != null:
			var table: Dictionary = {}
			for name: String in expected["rank"] as Dictionary:
				table[name] = int((expected["rank"] as Dictionary)[name] as float)
			rank = table
		var presser: Array = item["presser"] as Array
		var chosen: Array = DefensiveActionSystem.choose_defensive_action(state, actor, _point(item["shape"]), holder, presser[0] as bool, presser[1] as bool, rank, rng)
		return {"rank": expected["rank"], "result": _decision(chosen)}
	if kind == "intercept_target":
		return DefensiveActionSystem.defensive_intercept_target(state, actor, holder, rng)
	var use_cache: bool = item["cache"] as bool
	state.support_context_cache = {} if use_cache else null
	return [OffBallSystem.attacking_support_context(state, actor, holder), OffBallSystem.attacking_support_context(state, players[item["mate"] as String] as PlayerState, holder)]


# {
#   責務: [_player_view: 一人の選手の、移動系が変える値を参照と同じ形で写します]
#   処理: [1: 位置・速度・目標・スタミナ・行動・移動・徘徊・気分・警戒度・判断キャッシュ・タイマー・縦運動・ルーレット・GKの読み・連携・0以外のクールダウン]
#   引数: [p: 選手]
#   戻り値: [Dictionary: 比較用の値]
# }
func _player_view(p: PlayerState) -> Dictionary:
	var b: PlayerBodyState = p.body
	var context: Variant = null
	if p.ai_decision_context != null:
		var source: Array = p.ai_decision_context as Array
		context = [source[0], _identity(instance_from_id(source[1] as int)), source[2]]
	var timers: Array = []
	for key: String in BODY_TIMERS:
		timers.append(b.get(key))
	var cooldowns: Dictionary = {}
	for key: String in b.skill_cooldowns:
		if (b.skill_cooldowns[key] as float) != 0.0:
			cooldowns[key] = b.skill_cooldowns[key]
	var consider: Dictionary = {}
	for key: String in b.skill_consider_cooldowns:
		if (b.skill_consider_cooldowns[key] as float) != 0.0:
			consider[key] = b.skill_consider_cooldowns[key]
	return {"pos": [p.position.x, p.position.y], "vel": [p.velocity.x, p.velocity.y], "target": [p.target.x, p.target.y], "stamina": p.stamina,
		"confidence": p.confidence, "action": [b.action_command, b.action_timer, b.command_target.x, b.command_target.y],
		"technique": [b.technique_command, b.technique_timer], "skill": [b.skill_command, b.skill_timer], "movement": b.movement_command,
		"roam": [p.roam.x, p.roam.y, p.roam_target.x, p.roam_target.y, p.roam_timer],
		"mood": [p.aggressiveness, p.tactical_loyalty, p.zone_awareness, p.position_awareness, p.personal_tactic, p.personal_tactic_timer],
		"alertness": p.alertness.duplicate(), "ai": [p.ai_rethink_timer, context, p.ai_cached_action, p.ai_cached_target.x, p.ai_cached_target.y, p.ai_cached_locomotion],
		"timers": timers, "vertical": [b.z, b.vertical_speed, b.jump_cooldown, b.jump_ascending, b.fall_after_landing, b.heading_motion],
		"knockback": [b.knockback_velocity.x, b.knockback_velocity.y], "roulette": [b.roulette_direction.x, b.roulette_direction.y, b.roulette_success],
		"keeper": [b.keeper_read_y, b.keeper_read_shot_serial, b.keeper_wrong_read],
		"combination": [b.combination_timer, _identity(b.combination_partner), b.combination_quality], "cooldowns": cooldowns, "consider": consider}


# {
#   責務: [_caches: 陣形・サポート・プレス順の共有キャッシュと期限を参照と同じ形で写します]
#   処理: [1: nullはnull; 2: 選手を識別名へ直す]
#   引数: [state: 試合状態]
#   戻り値: [Dictionary: 比較用の値]
# }
func _caches(state: MatchState) -> Dictionary:
	var pressure: Variant = null
	if state.pressure_context_cache != null:
		var table: Dictionary = {}
		for side: String in state.pressure_context_cache as Dictionary:
			var entry: Array = (state.pressure_context_cache as Dictionary)[side] as Array
			var order: Array = []
			for player: PlayerState in entry[0] as Array:
				order.append(player.identity)
			table[side] = [order, entry[1]]
		pressure = table
	return {"shape": state.shape_position_cache, "support": state.support_context_cache, "pressure": pressure,
		"shared": [state.shared_movement_context_expiry, _identity(state.shared_movement_context_owner)]}


# {
#   責務: [_snapshot: 実行後の全選手・試合状態・キャッシュ・集計・通知・乱数位置を参照と同じ形で写します]
#   処理: [1: 全選手; 2: 停滞・基準・動的状態・カテナチオ; 3: キャッシュ・集計・通知・乱数の次の値]
#   引数: [state: 試合状態; players: 識別名から選手; baseline: 実行前までの通知の通し番号; rng: 乱数]
#   戻り値: [Dictionary: 比較用の値]
# }
func _snapshot(state: MatchState, players: Dictionary, baseline: int, rng: ObservedMatchRandom) -> Dictionary:
	var people: Dictionary = {}
	for name: String in players:
		people[name] = _player_view(players[name] as PlayerState)
	var texts: Array = []
	for event: Dictionary in state.events.after(baseline):
		texts.append(event["text"])
	return {"players": people,
		"match": [state.possession_stagnation, state.possession_anchor.x, state.possession_anchor.y, _identity(state.possession_anchor_owner), state.dynamic_state_timer,
			state.catenaccio_timer["HOME"], state.catenaccio_timer["AWAY"], state.catenaccio_cooldown["HOME"], state.catenaccio_cooldown["AWAY"]],
		"caches": _caches(state),
		"skills": {"attempt": state.skill_attempt_counts.duplicate(), "failure": state.skill_failure_counts.duplicate(), "activation": state.skill_activation_counts.duplicate()},
		"events": texts, "rng_next": rng.random()}


# {
#   責務: [_replay: 一つのケースを新しい核で再生し、実行後の観測を参照と比べます]
#   処理: [1: 核を作って開始; 2: 乱数を固定して選手と試合状態を設定; 3: 種別の処理を実行; 4: 戻り値と観測を比べる]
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
	var players: Dictionary = _players_of(state)
	var rng: ObservedMatchRandom = ObservedMatchRandom.new(str(int(item["seed"] as float)))
	var baseline: int = state.events.after(0).size()
	_setup_players(players, section, item)
	var setup: Array = _setup_match(state, players, item, rng)
	_same(setup, [item["begun"], item["executed"]], "movement#%d.setup" % case_index)
	players = _players_of(state)
	_roster = players
	var label: String = "%s#%d" % [item["kind"], case_index]
	_same(_act(state, players, item, rng), item["outcome"], label + ".outcome")
	_same(_snapshot(state, players, baseline, rng), item["expected"], label)
	_release(state)


# {
#   責務: [_release: 選手同士の連携相手の参照を外し、ケースごとの状態が循環参照で残らないようにします]
#   処理: [1: 名簿と退いた選手の連携相手をnullにする]
#   引数: [state: 試合状態]
#   戻り値: [void]
# }
func _release(state: MatchState) -> void:
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players + team.substituted_out:
			player.body.combination_partner = null
	_roster = {}
