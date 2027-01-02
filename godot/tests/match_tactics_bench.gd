extends SceneTree
## 監督の戦術の効きと極端な設定の計測: 項目ごとに -2 と +2 の試合を複数の種で全時間進め、得点・シュート・パス・保持・守備位置・横の間隔・プレス・疲労を集めます。

# {
#   責務: [MatchTacticsBench: 監督の戦術の項目を -2/+2 にした全時間の試合を、複数の種で進めて集計を JSON に書きます]
#   フィールド: [SEEDS: 計測する種; SAMPLE_EVERY: 位置を読む刻み間隔; _output: 出力先; _items: 計測する項目の一覧]
#   補足: [試合の組立ては match_kernel_bench と同じ AiEvaluatorJob・AiEvaluatorTeams を使います。計測は試合の結果を変えません（読むだけ）]
# }

const SEEDS: Array[String] = ["20260101", "7", "424242", "1001", "2002", "3003", "4004", "5005"]
const SAMPLE_EVERY: int = 50
const DT: float = 0.05
const ITEMS: Array[String] = ["attack_mentality", "defensive_line", "width", "pressing", "tempo", "marking", "role", "formation"]
const FORMATION_VARIANTS: Array[String] = ["5-4-1", "4-3-3"]

var _output: String = ""
var _only_item: String = ""
# 一つの種ごとに流す試合の数（1なら従来どおり。2以上は種を別の整数にした試合を足します）。
var _repeat: int = 1


# {
#   責務: [_initialize: 引数を読んで計測を次のフレームで始めます]
#   処理: [1: --output と --item（省略で全項目）を読む; 2: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for index: int in args.size():
		if args[index] == "--output" and index + 1 < args.size():
			_output = args[index + 1]
		if args[index] == "--item" and index + 1 < args.size():
			_only_item = args[index + 1]
		if args[index] == "--repeat" and index + 1 < args.size():
			_repeat = maxi(1, int(args[index + 1]))
	_run.call_deferred()


# {
#   責務: [_seed_list: 計測に使う種の並びを返します（種ごとに _repeat 回の試合。2回目以降は種を別の整数にします）]
#   処理: [1: 各種の最初の試合はそのままの種; 2: 2回目以降は種に 1000003 の倍数を足して別の試合にする（種は10進の整数のまま）]
#   引数: []
#   戻り値: [Array: 種の文字列の並び]
# }
func _seed_list() -> Array:
	var seeds: Array = []
	for seed_text: String in SEEDS:
		for repeat_index: int in _repeat:
			seeds.append(seed_text if repeat_index == 0 else str(int(seed_text) + repeat_index * 1000003))
	return seeds


# {
#   責務: [_run: 項目ごとの -2/+2 の試合と、全項目 ±2 の試合を計測し、結果を書いて終了します]
#   処理: [1: 標準（戦術なし）の試合を基準に計測する; 2: 項目ごとにホームだけ -2 と +2 にした試合を計測する; 3: 全項目をホームとアウェイの両方で -2 と +2 にした試合を計測する; 4: 結果を JSON に書いて終了する]
#   引数: []
#   戻り値: [void: 終了コードで成否を返します]
# }
func _run() -> void:
	var rows: Array = []
	# 基準（戦術なし）は baseline の項目と全体の実行のときだけ計測し、項目ごとの実行では重ねません。
	if _only_item.is_empty() or _only_item == "baseline":
		for seed_text: String in _seed_list():
			rows.append(_measure("baseline", seed_text, {}, {}))
	for item: String in ITEMS:
		if _only_item == "baseline" or (not _only_item.is_empty() and _only_item != item):
			continue
		if item == "formation":
			for formation: String in FORMATION_VARIANTS:
				for seed_text: String in _seed_list():
					rows.append(_measure("formation=%s" % formation, seed_text, {"formation_id": formation}, {}))
			continue
		for level: int in [-2, 2]:
			for seed_text: String in _seed_list():
				rows.append(_measure("%s=%d" % [item, level], seed_text, _home_tactics(item, level), {}))

	if _only_item.is_empty():
		for level: int in [-2, 2]:
			for seed_text: String in _seed_list():
				rows.append(_measure("all=%d/both" % level, seed_text, _all_tactics(level), _all_tactics(level)))
	var text: String = JSON.stringify({"rows": rows}, "  ")
	if not _output.is_empty():
		var file: FileAccess = FileAccess.open(_output, FileAccess.WRITE)
		if file == null:
			push_error("cannot open output: " + _output)
			quit(1)
			return
		file.store_string(text)
		file.close()
	print("KADOCALCIO_MATCH_TACTICS_BENCH: %d matches" % rows.size())
	quit(0)


# {
#   責務: [_home_tactics: 一つの項目だけを指定の水準にした戦術の辞書を作ります（役割は先頭のDFを前線へ変えます）]
#   引数: [item: 項目名; level: 水準（-2か2）]
#   戻り値: [Dictionary: 戦術の辞書]
# }
func _home_tactics(item: String, level: int) -> Dictionary:
	match item:
		"attack_mentality":
			return {"attack_mentality": level}
		"defensive_line":
			return {"defensive_line": level}
		"width":
			return {"width": level}
		"pressing":
			return {"pressing": level}
		"tempo":
			return {"tempo": level}
		"marking":
			return {"key_opponent_player_id": "KEY", "marking_mode": "close" if level == 2 else "deny_space"}
		"role":
			# +2: 先頭のDFをFWの役割へ。-2: 先頭のFWをDFの役割へ（どちらも先発の一人だけ）。
			return {"role_pick": "DF", "role_target": "FW"} if level == 2 else {"role_pick": "FW", "role_target": "DF"}
	return {}


# {
#   責務: [_all_tactics: 全項目を同じ水準にした戦術の辞書を作ります（重点のマークと役割は含みません）]
#   引数: [level: 水準]
#   戻り値: [Dictionary: 戦術の辞書]
# }
func _all_tactics(level: int) -> Dictionary:
	return {"attack_mentality": level, "defensive_line": level, "width": level, "pressing": level, "tempo": level}


# {
#   責務: [_team: チームの入力を作り、選手IDと戦術を付けます（重点の相手の選手IDは相手の先発の先頭、役割の対象は先発のDFの先頭）]
#   処理: [1: 同梱のチームを複製する; 2: 先発と控えの選手IDを付ける; 3: 戦術の辞書の仮の値を実際のIDへ置き換える]
#   引数: [index: チーム一覧の番号; tactics: 戦術の辞書（仮のIDを含む）; opponent_first: 相手の先発の先頭の選手ID]
#   戻り値: [Dictionary: チームの入力]
# }
func _team(index: int, tactics: Dictionary, opponent_first: String) -> Dictionary:
	var team: Dictionary = (AiEvaluatorTeams.team_choices()[index] as Dictionary).duplicate(true)
	var starter_ids: Array = []
	for record: Variant in team["starters"] as Array:
		starter_ids.append(_bench_id(record as Dictionary))
	var bench_ids: Array = []
	for record: Variant in team.get("bench", []) as Array:
		bench_ids.append(_bench_id(record as Dictionary))
	team["player_ids"] = {"starters": starter_ids, "bench": bench_ids}
	var copy: Dictionary = tactics.duplicate(true)
	if copy.has("key_opponent_player_id"):
		copy["key_opponent_player_id"] = opponent_first
	if copy.has("role_pick"):
		var picked_id: String = ""
		for record: Variant in team["starters"] as Array:
			if str((record as Dictionary).get("slot", ["", 0, 0])[0]) == str(copy["role_pick"]):
				picked_id = _bench_id(record as Dictionary)
				break
		copy["role_overrides"] = {picked_id: str(copy["role_target"])}
		copy.erase("role_pick")
		copy.erase("role_target")
	if not copy.is_empty():
		team["tactics"] = copy
	return team


# {
#   責務: [_bench_id: 選手の記録から選手IDを返します（ベンチの識別と同じ規則）]
#   引数: [record: 選手の記録]
#   戻り値: [String: 選手ID]
# }
func _bench_id(record: Dictionary) -> String:
	var raw: Dictionary = record.get("raw", {}) as Dictionary
	for key: String in ["ID", "選手ID"]:
		var value: Variant = raw.get(key, null)
		if value != null and str(value) != "":
			return str(value)
	return str(record.get("number", 0))


# {
#   責務: [_measure: 一つの試合を全時間進め、両チームの集計を一行の辞書にします]
#   処理: [1: 入力を作って核を開始する（行動の記録を有効にする）; 2: 全時間（最大の刻み数）を進める; 3: 刻みごとに位置と判断・プレス・疲労を集める; 4: 集計を返す]
#   引数: [label: 条件の名前; seed_text: 種; home_tactics: ホームの戦術; away_tactics: アウェイの戦術]
#   戻り値: [Dictionary: 条件・種・両チームの得点・シュート・保持・パス・守備位置・横の間隔・プレス・疲労・判断]
# }
func _measure(label: String, seed_text: String, home_tactics: Dictionary, away_tactics: Dictionary) -> Dictionary:
	var home_team: Dictionary = _team(1, home_tactics, "")
	var away_team: Dictionary = _team(2, away_tactics, "")
	var away_first: String = str((away_team["player_ids"] as Dictionary)["starters"][0])
	if home_tactics.has("key_opponent_player_id"):
		home_team = _team(1, home_tactics, away_first)
	var payload: Dictionary = AiEvaluatorJob._payload(home_team, away_team, seed_text)
	var kernel: MatchKernel = MatchKernel.from_input(payload)
	if not kernel.error.is_empty():
		return {"label": label, "seed": seed_text, "error": kernel.error}
	kernel.enable_action_log()
	if not kernel.apply({"kind": "START"}) or not MatchTickSchedule.register(kernel):
		return {"label": label, "seed": seed_text, "error": "start failed: " + kernel.error}
	var state: MatchState = kernel._state
	var log: MatchActionLog = kernel.action_log()
	var rules: Dictionary = MatchProtocol.values()["kernel"] as Dictionary
	var full_steps: int = roundi((rules["match_seconds"] as float) / (rules["clock_rate"] as float) / DT)
	var samples: int = 0
	var press_steps: int = 0
	var mark_steps: int = 0
	var decisions: int = 0
	var attempts: int = 0
	var def_progress: float = 0.0
	var def_count: int = 0
	var spacing: float = 0.0
	var home_stamina: float = 0.0
	var last_timers: Dictionary = {}
	var passes_open: bool = false
	var role_player: PlayerState = null
	if home_tactics.has("role_pick"):
		for player: PlayerState in state.home.players:
			if player.definition.slot[0] == str(home_tactics["role_pick"]):
				role_player = player
				break
	var home_entries: int = 0
	var pass_total: int = 0
	var pass_forward: int = 0
	var pass_is_home: bool = false
	var pass_start_progress: float = 0.0
	var own_half_steps: int = 0
	var losses: int = 0
	var last_side: String = ""
	var back_sum: float = 0.0
	var back_samples: int = 0
	var opp_half_sum: float = 0.0
	var opp_half_samples: int = 0
	var behind_sum: float = 0.0
	var behind_samples: int = 0
	var role_progress: float = 0.0
	var stamina_sum: float = 0.0
	var stamina_samples: int = 0
	var away_entries: int = 0
	var attack_progress: float = 0.0
	var attack_count: int = 0
	var previous_home: float = 0.0
	var previous_away: float = 0.0
	for step: int in full_steps:
		if not kernel.apply({"kind": "STEP", "dt": DT}):
			return {"label": label, "seed": seed_text, "error": "step failed: " + kernel.error, "step": step}
		# 敵陣（進行の0.7以上）へ入った回数を、ボールの保持側ごとに数えます（保持が無い間は数えません）。
		var home_progress: float = PassDecisionSystem.team_progress(state.home.direction, state.ball.position.x)
		var away_progress: float = PassDecisionSystem.team_progress(state.away.direction, state.ball.position.x)
		if state.ball.owner != null and state.home.players.has(state.ball.owner) and previous_home < 0.7 and home_progress >= 0.7:
			home_entries += 1
		if state.ball.owner != null and state.away.players.has(state.ball.owner) and previous_away < 0.7 and away_progress >= 0.7:
			away_entries += 1
		previous_home = home_progress
		previous_away = away_progress
		var now_open: bool = not log.pending_pass.is_empty()
		if now_open and not passes_open:
			attempts += 1
			pass_is_home = (log.pending_pass["team"] as TeamState) == state.home
			pass_start_progress = PassDecisionSystem.team_progress(state.home.direction, state.ball.position.x)
		if not now_open and passes_open and pass_is_home:
			# 前へのパスは、ボールの進行が保持の開始より 0.02 以上増えたものとします（近似）。
			pass_total += 1
			if home_progress - pass_start_progress > 0.02:
				pass_forward += 1
		passes_open = now_open
		if state.ball.owner != null and state.home.players.has(state.ball.owner) and home_progress >= 0.5:
			own_half_steps += 1
		if state.ball.owner != null:
			var side: String = "home" if state.home.players.has(state.ball.owner) else "away"
			if last_side == "home" and side == "away":
				losses += 1
			last_side = side
		for player: PlayerState in state.home.players:
			if player.body.action_command == "PRESS" or player.body.action_command == "SKILL_RELENTLESS_PRESS":
				press_steps += 1
			if player.body.action_command == "MARK":
				mark_steps += 1
			var key: String = player.identity
			var timer: float = player.ai_rethink_timer
			if last_timers.has(key) and timer > (last_timers[key] as float) + 0.0001:
				decisions += 1
			last_timers[key] = timer
		if step % SAMPLE_EVERY == 0:
			samples += 1
			stamina_samples += 1
			var mean_stamina: float = 0.0
			for stamina_player: PlayerState in state.home.players:
				mean_stamina += stamina_player.stamina / maxf(0.001, stamina_player.stamina_max)
			stamina_sum += mean_stamina / maxf(1.0, float(state.home.players.size()))
			if role_player != null:
				role_progress += PassDecisionSystem.team_progress(state.home.direction, role_player.position.x)
			if state.ball.owner != null and state.home.players.has(state.ball.owner):
				back_samples += 1
				for back_player: PlayerState in state.home.players:
					if not PassDecisionSystem.is_keeper(back_player) and not back_player.sent_off and PassDecisionSystem.team_progress(state.home.direction, back_player.position.x) < 0.35:
						back_sum += 1.0
			# 保持中に敵陣（進行0.5以上）にいる自チームの選手数を、保持中の刻みごとに数えます。
			if state.ball.owner != null and state.home.players.has(state.ball.owner):
				opp_half_samples += 1
				for half_player: PlayerState in state.home.players:
					if not PassDecisionSystem.is_keeper(half_player) and not half_player.sent_off and PassDecisionSystem.team_progress(state.home.direction, half_player.position.x) >= 0.5:
						opp_half_sum += 1.0
			# 相手の保持中に、ボールより後ろにいる自チームの守備の選手数を数えます。
			if state.ball.owner != null and state.away.players.has(state.ball.owner):
				behind_samples += 1
				var ball_progress: float = PassDecisionSystem.team_progress(state.home.direction, state.ball.position.x)
				for behind_player: PlayerState in state.home.players:
					if behind_player.definition.slot[0] == "DF" and not behind_player.sent_off and PassDecisionSystem.team_progress(state.home.direction, behind_player.position.x) < ball_progress:
						behind_sum += 1.0
			var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
			var center: float = (field[1] as float) + (field[3] as float) / 2.0
			var defenders: int = 0
			var outfield: int = 0
			var spread: float = 0.0
			for player: PlayerState in state.home.players:
				if PassDecisionSystem.is_keeper(player) or player.sent_off:
					continue
				var point: SimulationCoordinate = PositioningSystem.shape_position(state, player, false)
				spread += absf(point.y - center)
				outfield += 1
				if player.definition.slot[0] == "DF":
					def_progress += PassDecisionSystem.team_progress(state.home.direction, point.x)
					defenders += 1
			spacing += spread / maxf(1.0, float(outfield))
			for outfield_player: PlayerState in state.home.players:
				if not PassDecisionSystem.is_keeper(outfield_player) and not outfield_player.sent_off:
					attack_progress += PassDecisionSystem.team_progress(state.home.direction, outfield_player.position.x)
					attack_count += 1
			def_count += defenders
	for player: PlayerState in state.home.players:
		home_stamina += player.stamina / maxf(0.001, player.stamina_max)
	var completed: int = int(log.count_by_type().get("pass_completed", 0) as float)
	return {"label": label, "seed": seed_text,
		"home_goals": state.home.score, "away_goals": state.away.score,
		"home_shots": state.home.shots, "away_shots": state.away.shots,
		"home_possession": state.home.possession, "away_possession": state.away.possession,
		"passes_started": attempts, "passes_completed": completed,
		"def_line_progress": def_progress / maxf(1.0, float(def_count)), "width_spacing": spacing / maxf(1.0, float(samples)),
		"press_steps": press_steps, "mark_steps": mark_steps, "decisions": decisions,
		"home_stamina_ratio": home_stamina / maxf(1.0, float(state.home.players.size())),
		"home_entries": home_entries, "away_entries": away_entries,
		"pass_total": pass_total, "pass_forward": pass_forward, "own_half_share": float(own_half_steps) / float(full_steps),
		"home_losses": losses, "home_back_players": back_sum / maxf(1.0, float(back_samples)),
		"role_progress": role_progress / maxf(1.0, float(stamina_samples)) if role_player != null else -1.0,
		"home_stamina_mean": stamina_sum / maxf(1.0, float(stamina_samples)), "home_subs": state.home.substitutions_used,
		"home_attack_progress": attack_progress / maxf(1.0, float(attack_count)),
		"own_half_players": opp_half_sum / maxf(1.0, float(opp_half_samples)),
		"defenders_behind_ball": behind_sum / maxf(1.0, float(behind_samples)),
		"steps": full_steps}
