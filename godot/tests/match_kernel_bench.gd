extends SceneTree
## 試合核の計測スクリプト: 全状態のハッシュ・最終状態・乱数・1刻みのCPU時間を測ります。

# {
#   責務: [MatchKernelBench: 実チームの試合を描画なしで3000刻み進め、定期ハッシュ（hash）かCPU時間（time）を計測します]
#   フィールド: [STEPS: 進める刻み数; CHECK_EVERY: ハッシュを取る刻み間隔; _timing_steps: CPU時間を測る刻み数（既定1500）; TIMING_REPEATS: CPU時間の繰り返し数; SEEDS: 乱数の種3種]
#   補足: [試合の組立てはAiEvaluatorJob._payloadとMatchTickSchedule.registerを使い、本番の評価と同じ経路です。hashモードは乱数の監査を有効にし、timeモードは本番と同じく無効にします]
# }

const STEPS: int = 3000
const CHECK_EVERY: int = 50
var _timing_steps: int = 1500
var _dt: float = 0.05
var _pair_home: int = -1
var _pair_away: int = -1
var _hash_steps: int = 3000
# 出来事の記録（action log と ReplayRecorder）を付けて計る時は true（--record）。結果は記録なしと一致しなければなりません。
var _record: bool = false
# 既存の行動の記録（action log）だけを付けて計る時は true（--record-actions）。ReplayRecorder は付けません。
var _record_actions: bool = false
var _owner_names: Dictionary = {}
var _timing_matches: int = 0
const TIMING_REPEATS: int = 3
const SEEDS: Array[String] = ["20260101", "7", "424242"]


func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: コマンドライン引数に従って計測を実行し、結果を出力と任意のJSONへ書きます]
#   処理: [1: --mode（hash／time）と--outputを読む; 2: 全チームの順序対（ホーム・アウェイ）×種で試合を作る; 3: 選んだモードを実行する; 4: 結果を書いて終了する]
#   引数: []
#   戻り値: [void: 終了コードで成否を返します]
# }
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var mode: String = ""
	var output: String = ""
	var judgement_mode: bool = false
	# --standard-tactics: 全チームに標準の戦術（全部0）を渡し、渡さない試合と同じ結果かを確かめます。
	var standard_tactics_mode: bool = false
	# --active-tactics: 全チームに標準でない戦術を渡し、戦術ありの試合の速さを測ります（時間の計測用）。
	var active_tactics_mode: bool = false
	var index: int = 0
	while index < args.size():
		if args[index] == "--mode" and index + 1 < args.size():
			mode = args[index + 1]
			index += 2
		elif args[index] == "--judgement":
			judgement_mode = true
			index += 1
		elif args[index] == "--standard-tactics":
			standard_tactics_mode = true
			index += 1
		elif args[index] == "--active-tactics":
			active_tactics_mode = true
			index += 1
		elif args[index] == "--output" and index + 1 < args.size():
			output = args[index + 1]
			index += 2
		elif args[index] == "--steps" and index + 1 < args.size():
			_timing_steps = args[index + 1].to_int()
			index += 2
		elif args[index] == "--matches" and index + 1 < args.size():
			_timing_matches = args[index + 1].to_int()
			index += 2
		elif args[index] == "--pair" and index + 2 < args.size():
			_pair_home = args[index + 1].to_int()
			_pair_away = args[index + 2].to_int()
			index += 3
		elif args[index] == "--record":
			_record = true
			index += 1
		elif args[index] == "--record-actions":
			_record_actions = true
			index += 1
		elif args[index] == "--hash-steps" and index + 1 < args.size():
			_hash_steps = args[index + 1].to_int()
			index += 2
		else:
			push_error("unknown argument: " + args[index])
			quit(2)
			return
	var teams: Array = AiEvaluatorTeams.team_choices()
	if active_tactics_mode:
		for team_index: int in teams.size():
			var active_team: Dictionary = (teams[team_index] as Dictionary).duplicate(true)
			active_team["tactics"] = {"attack_mentality": 2, "defensive_line": 1, "width": -1, "pressing": 2, "tempo": -1}
			teams[team_index] = active_team
	if standard_tactics_mode:
		for team_index: int in teams.size():
			var standard_team: Dictionary = (teams[team_index] as Dictionary).duplicate(true)
			standard_team["tactics"] = {"formation_id": "", "attack_mentality": 0, "defensive_line": 0, "width": 0, "pressing": 0, "tempo": 0}
			teams[team_index] = standard_team
	# --judgement: 全チームに判断の係数（パス0.95・サポートとカバー1.05）を入れて、入力ありの速さを測ります。
	if judgement_mode:
		for team_index: int in teams.size():
			teams[team_index] = _with_judgement(teams[team_index] as Dictionary)
	if teams.size() < 3:
		push_error("3 teams required, found %d" % teams.size())
		quit(2)
		return
	var result: Dictionary = {}
	_dt = MatchProtocol.values()["max_dt"] as float
	if mode == "hash":
		result = _hash_mode(teams)
	elif mode == "time":
		result = _time_mode(teams)
	else:
		push_error("--mode hash or time required")
		quit(2)
		return
	var text: String = JSON.stringify(result, "  ")
	if not output.is_empty():
		var file: FileAccess = FileAccess.open(output, FileAccess.WRITE)
		if file == null:
			push_error("cannot open output: " + output)
			quit(1)
			return
		file.store_string(text)
		file.close()
	print("KADOCALCIO_MATCH_KERNEL_BENCH %s: %s" % [mode, str(result.get("summary", ""))])
	quit(0 if (result.get("ok", false) as bool) else 1)


# {
#   責務: [_matches: チームの順序対と種の全組合せを、試合の入力の配列にします]
#   処理: [1: 全チームのホーム・アウェイ順序対を作る; 2: 種ごとに入力を作る]
#   引数: [teams: 選択データの配列]
#   戻り値: [Array: {label, payload, audit}の辞書の配列]
# }
func _matches(teams: Array) -> Array:
	var items: Array = []
	for home_index: int in teams.size():
		for away_index: int in teams.size():
			if home_index == away_index:
				continue
			if _pair_home >= 0 and (home_index != _pair_home or away_index != _pair_away):
				continue
			for seed_text: String in SEEDS:
				var home: Dictionary = teams[home_index] as Dictionary
				var away: Dictionary = teams[away_index] as Dictionary
				items.append({"label": "%s-%s-%s" % [home_index, away_index, seed_text],
					"payload": AiEvaluatorJob._payload(home, away, seed_text)})
	return items


# {
#   責務: [_create: 試合核を作り、STARTと刻みの登録まで済ませます]
#   処理: [1: from_inputで核を作る; 2: STARTを適用する; 3: 刻み表を登録する]
#   引数: [payload: 試合入力; audit: 乱数の監査を有効にするか]
#   戻り値: [MatchKernel: 開始できなかった時はerrorに理由が入った核]
# }
func _create(payload: Dictionary, audit: bool) -> MatchKernel:
	var kernel: MatchKernel = MatchKernel.from_input(payload, audit)
	if not kernel.error.is_empty():
		return kernel
	if (_record or _record_actions) and not kernel.enable_action_log():
		return kernel
	if not kernel.apply({"kind": "START"}):
		return kernel
	if not MatchTickSchedule.register(kernel):
		return kernel
	return kernel


# {
#   責務: [_recorder_for: --record の時だけ、開始済みの試合核に出来事の記録器を付けます]
#   処理: [1: --record でなければ null; 2: 記録器を作って試合核に付ける]
#   引数: [kernel: 開始済みの試合核]
#   戻り値: [ReplayRecorder: 付けた記録器（記録なしの時は null）]
# }
func _recorder_for(kernel: MatchKernel) -> ReplayRecorder:
	if not _record:
		return null
	var recorder: ReplayRecorder = ReplayRecorder.new()
	if not recorder.attach(kernel, "bench", "bench"):
		return null
	return recorder


# {
#   責務: [_feed: 値の全内容をハッシュへ流し込みます（オブジェクトは保存された全プロパティを再帰で含めます）]
#   処理: [1: 辞書・配列は要素数と中身を順に流す; 2: オブジェクトは script変数を名前順に流す; 3: その他はvar_to_bytesの正確なバイト列を流す]
#   引数: [ctx: 書込み中のHashingContext; value: 流す値; depth: 再帰の深さ]
#   戻り値: [void: ctxへ追記します]
# }
func _feed(ctx: HashingContext, value: Variant, depth: int) -> void:
	if depth > 16:
		ctx.update("<deep>".to_utf8_buffer())
		return
	match typeof(value):
		TYPE_ARRAY:
			var array: Array = value as Array
			ctx.update(var_to_bytes(array.size()))
			for item: Variant in array:
				_feed(ctx, item, depth + 1)
		TYPE_DICTIONARY:
			var dictionary: Dictionary = value as Dictionary
			ctx.update(var_to_bytes(dictionary.size()))
			for key: Variant in dictionary:
				ctx.update(var_to_bytes(key))
				_feed(ctx, dictionary[key], depth + 1)
		TYPE_OBJECT:
			var object: Object = value as Object
			if object == null:
				ctx.update("<null>".to_utf8_buffer())
				return
			if object is Node:
				ctx.update("<node>".to_utf8_buffer())
				return
			for property: Dictionary in object.get_property_list():
				if (property["usage"] as int & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
					continue
				var name: String = property["name"] as String
				ctx.update(name.to_utf8_buffer())
				var property_value: Variant = object.get(name)
				if name == "ai_decision_context":
					property_value = _normalized_decision_context(property_value)
				_feed(ctx, property_value, depth + 1)
		_:
			ctx.update(var_to_bytes(value))


# {
#   責務: [_normalized_decision_context: 選手の判断の文脈の中の保持者のオブジェクトIDを、選手の識別名に置き換えた複製を返します（IDは起動ごとの割り当てで変わるため、ハッシュに入れると実行の差になります）]
#   処理: [1: 配列で2番目がIDの時だけ、IDを _owner_names の識別名に置き換えた複製を作る; 2: それ以外はそのまま返す]
#   引数: [value: ai_decision_context の値]
#   戻り値: [Variant: ハッシュに流す値]
# }
func _normalized_decision_context(value: Variant) -> Variant:
	if typeof(value) != TYPE_ARRAY:
		return value
	var context: Array = (value as Array).duplicate()
	if context.size() > 1 and typeof(context[1]) == TYPE_INT:
		context[1] = _owner_names.get(context[1] as int, "<unknown>")
	return context


# {
#   責務: [_state_hash: 試合核の観測・内部状態・乱数状態を1つのSHA-256にまとめます]
#   処理: [1: 観測（全イベントを含む）を流す; 2: 試合状態をオブジェクトとして再帰で流す; 3: 乱数の状態と消費数を流す]
#   引数: [kernel: 試合核]
#   戻り値: [String: 64桁の16進数のハッシュ]
# }
func _state_hash(kernel: MatchKernel) -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	_owner_names = {}
	for team: TeamState in [kernel._state.home, kernel._state.away]:
		for player: PlayerState in team.players:
			_owner_names[player.get_instance_id()] = player.identity
	_feed(ctx, kernel.observe(0), 0)
	_feed(ctx, kernel._state, 0)
	_feed(ctx, kernel.rng.state_payload(), 0)
	ctx.update(var_to_bytes(kernel.rng.word_count))
	return ctx.finish().hex_encode()


# {
#   責務: [_hash_mode: 全試合を3000刻み進め、50刻みごとのハッシュと最終状態を記録します]
#   処理: [1: 試合ごとに核を作る; 2: 刻みを進めるたびに50刻みでハッシュを取る; 3: 最後の観測・乱数・イベントを残す]
#   引数: [teams: 選択データの配列]
#   戻り値: [Dictionary: ok・summary・matches（各試合の検査点と最終状態）]
# }
func _hash_mode(teams: Array) -> Dictionary:
	var matches: Array = []
	var failures: int = 0
	var items: Array = _matches(teams)
	if _timing_matches > 0:
		items = items.slice(0, _timing_matches)
	for item: Dictionary in items:
		var kernel: MatchKernel = _create(item["payload"] as Dictionary, true)
		var row: Dictionary = {"label": item["label"], "checks": [], "error": ""}
		if not kernel.error.is_empty():
			row["error"] = kernel.error
			failures += 1
			matches.append(row)
			continue
		var checks: Array = row["checks"] as Array
		checks.append([0, _state_hash(kernel)])
		var recorder: ReplayRecorder = _recorder_for(kernel)
		for step: int in range(1, _hash_steps + 1):
			if not kernel.apply({"kind": "STEP", "dt": _dt}):
				row["error"] = "step %d: %s" % [step, kernel.error]
				failures += 1
				break
			if recorder != null:
				recorder.observe_step()
			if step % CHECK_EVERY == 0:
				checks.append([step, _state_hash(kernel)])
		row["final"] = _state_hash(kernel)
		if recorder != null:
			# 記録の大きさ（件数と JSON のバイト数）も一緒に出します（結果の一致には含めません）。
			kernel.finish_actions()
			var record: MatchReplayRecord = recorder.finish()
			var frame_total: int = 0
			for scene: Variant in record.key_snapshots:
				frame_total += (scene as Array).size()
			row["record"] = {"events": record.timeline.size(), "dropped": record.dropped, "bytes": record.size_bytes(), "scenes": record.key_snapshots.size(), "frames": frame_total}
		row["observation"] = kernel.observe(0)
		row["rng_state"] = kernel.rng.state_payload()
		row["rng_draws"] = kernel.rng.word_count
		matches.append(row)
	return {"ok": failures == 0, "summary": "%d matches, %d failures" % [matches.size(), failures], "matches": matches}


# {
#   責務: [_cpu_ticks: このプロセスのユーザー・システムCPUの累計（クロック刻み）を読みます]
#   処理: [1: /proc/self/statを読む; 2: 括弧の後の11番目と12番目の値を足す]
#   引数: []
#   戻り値: [int: CPUの累計刻み。読めない時は-1]
# }
func _cpu_ticks() -> int:
	var file: FileAccess = FileAccess.open("/proc/self/stat", FileAccess.READ)
	if file == null:
		return -1
	var text: String = file.get_buffer(4096).get_string_from_utf8()
	file.close()
	var fields: PackedStringArray = text.get_slice(")", 1).strip_edges().split(" ")
	return int(fields[11]) + int(fields[12])


# {
#   責務: [_time_mode: 全試合の最初の1500刻みのCPU時間を3回測り、1刻みあたりの値を返します]
#   処理: [1: 繰り返しごとに全試合の核を作り、核の作成の外で刻みだけを測る; 2: CPU刻みと壁時計を合計する; 3: 1刻みあたりのCPU時間（us）を繰り返しごとに記録する]
#   引数: [teams: 選択データの配列]
#   戻り値: [Dictionary: ok・summary・repeats（各繰り返しの合計と1刻みのCPU時間）・min_cpu_us_per_tick]
# }
func _time_mode(teams: Array) -> Dictionary:
	var repeats: Array = []
	var best: float = INF
	var items: Array = _matches(teams)
	if _timing_matches > 0:
		items = items.slice(0, _timing_matches)
	for repeat: int in TIMING_REPEATS:
		var cpu_ticks: int = 0
		var wall_us: int = 0
		var ticks: int = 0
		for item: Dictionary in items:
			var kernel: MatchKernel = _create(item["payload"] as Dictionary, false)
			if not kernel.error.is_empty():
				return {"ok": false, "summary": "create failed: " + kernel.error}
			var recorder: ReplayRecorder = _recorder_for(kernel)
			var before_cpu: int = _cpu_ticks()
			var before_wall: int = Time.get_ticks_usec()
			for step: int in _timing_steps:
				if not kernel.apply({"kind": "STEP", "dt": _dt}):
					return {"ok": false, "summary": "step rejected: " + kernel.error}
				if recorder != null:
					recorder.observe_step()
			wall_us += Time.get_ticks_usec() - before_wall
			cpu_ticks += _cpu_ticks() - before_cpu
			ticks += _timing_steps
		var cpu_us_per_tick: float = float(cpu_ticks) * 10000.0 / float(ticks)
		var wall_us_per_tick: float = float(wall_us) / float(ticks)
		best = minf(best, cpu_us_per_tick)
		repeats.append({"ticks": ticks, "cpu_ticks_10ms": cpu_ticks, "cpu_us_per_tick": cpu_us_per_tick, "wall_us_per_tick": wall_us_per_tick})
	return {"ok": true, "summary": "min cpu us/tick %.2f" % best, "min_cpu_us_per_tick": best, "repeats": repeats}


# {
#   責務: [_with_judgement: 一チームに選手IDの並びと判断の係数（固定値）を付けた複製を作ります（入力ありの速さの計測用）]
#   処理: [1: 先発と控えの選手IDを記録の ID（無ければ背番号）から作る; 2: パスは全ての組に0.95、サポートとカバーは選手ごとに1.05を入れる]
#   引数: [team: 選択データの一チーム]
#   戻り値: [Dictionary: 係数つきのチームの複製]
# }
func _with_judgement(team: Dictionary) -> Dictionary:
	var copy: Dictionary = team.duplicate(true)
	var starter_ids: Array = []
	for record: Variant in copy["starters"] as Array:
		starter_ids.append(_bench_id(record as Dictionary))
	var bench_ids: Array = []
	for record: Variant in copy.get("bench", []) as Array:
		bench_ids.append(_bench_id(record as Dictionary))
	copy["player_ids"] = {"starters": starter_ids, "bench": bench_ids}
	var pass_table: Dictionary = {}
	var support: Dictionary = {}
	var cover: Dictionary = {}
	for passer: Variant in starter_ids:
		var row: Dictionary = {}
		for receiver: Variant in starter_ids:
			if receiver != passer:
				row[str(receiver)] = 0.95
		pass_table[str(passer)] = row
		support[str(passer)] = 1.05
		cover[str(passer)] = 1.05
	copy["judgement_multipliers"] = {"pass_receive": pass_table, "support_move": support, "defensive_cover": cover}
	return copy


# {
#   責務: [_bench_id: 選手の記録から試合の選手IDを取ります（試合の記録と同じ規則: ID・選手ID・背番号の順）]
#   処理: [1: raw の ID と 選手ID を順に見て、空でない最初の値を使う; 2: 無ければ背番号]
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
