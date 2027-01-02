extends SceneTree
## 攻撃の姿勢の段階別の測定: 保持中のホームの選手について、ずらした量・ずらした後の目標・実際に使われた移動先・実際の位置を集めます（読むだけで試合は変えません）。

# {
#   責務: [MatchPostureProbe: 攻撃の姿勢の水準ごとに、基準位置のずれが移動先と実際の位置まで残るかを段階ごとの平均で出します]
#   フィールド: [SEED_TEXT: 計測の種; LEVEL: ホームの攻撃の姿勢の水準; SAMPLE_EVERY: 読む刻み間隔; DT: 1刻みの秒; _output: 出力先]
#   補足: [試合の組立ては match_tactics_bench と同じ AiEvaluatorJob・AiEvaluatorTeams を使います。段階は、基準位置（ずらさない時と、ずらした時）・移動先（PlayerState.target）・実際の位置の進行度です]
# }

const DT: float = 0.05
const SAMPLE_EVERY: int = 10

var _output: String = ""
var _seed_text: String = "20260101"
var _level: int = 0
var _steps: int = 0


# {
#   責務: [_initialize: 引数（--seed・--level・--steps・--output）を読み、計測を次のフレームで始めます]
#   処理: [1: 引数を読む; 2: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for index: int in args.size():
		if index + 1 >= args.size():
			break
		if args[index] == "--seed":
			_seed_text = args[index + 1]
		elif args[index] == "--level":
			_level = int(args[index + 1])
		elif args[index] == "--steps":
			_steps = int(args[index + 1])
		elif args[index] == "--output":
			_output = args[index + 1]
	_run.call_deferred()


# {
#   責務: [_run: 一つの試合を進め、保持中のホームのMF・FWの段階ごとの平均を書いて終了します]
#   処理: [1: 入力を作って核を開始する; 2: 指定の刻み数（既定は全時間）を進める; 3: 刻みごとに保持中の選手の段階を集める; 4: 平均と割合をJSONに書く]
#   引数: []
#   戻り値: [void: 終了コードで成否を返します]
# }
func _run() -> void:
	var home_tactics: Dictionary = {} if _level == 0 else {"attack_mentality": _level}
	var home_team: Dictionary = _team(1, home_tactics)
	var away_team: Dictionary = _team(2, {})
	var payload: Dictionary = AiEvaluatorJob._payload(home_team, away_team, _seed_text)
	var kernel: MatchKernel = MatchKernel.from_input(payload)
	if not kernel.error.is_empty():
		push_error(kernel.error)
		quit(1)
		return
	if not kernel.apply({"kind": "START"}) or not MatchTickSchedule.register(kernel):
		push_error("start failed: " + kernel.error)
		quit(1)
		return
	var state: MatchState = kernel._state
	var rules: Dictionary = MatchProtocol.values()["kernel"] as Dictionary
	var full_steps: int = _steps if _steps > 0 else roundi((rules["match_seconds"] as float) / (rules["clock_rate"] as float) / DT)
	var groups: Dictionary = {}
	for group: String in ["FW", "MF", "DF"]:
		groups[group] = {"n": 0, "applied": 0, "ideal_shift": 0.0, "shape_without": 0.0, "shape_with": 0.0, "target": 0.0, "position": 0.0, "target_on_shape": 0}
	var outside: Dictionary = {"n": 0, "applied": 0, "shape_without": 0.0, "shape_with": 0.0, "target": 0.0, "position": 0.0}
	var actions: Dictionary = {}
	var table: MatchTacticsTable = MatchTacticsTable.of(state.home)
	for step: int in full_steps:
		if not kernel.apply({"kind": "STEP", "dt": DT}):
			push_error("step failed: " + kernel.error)
			quit(1)
			return
		if step % SAMPLE_EVERY != 0 or state.ball.owner == null or not state.home.players.has(state.ball.owner):
			continue
		for player: PlayerState in state.home.players:
			if PassDecisionSystem.is_keeper(player) or player.sent_off or player == state.ball.owner:
				continue
			var slot: String = player.definition.slot[0] as String
			var without: float = _progress_without_posture(state, player, table)
			var with_shift: float = PassDecisionSystem.team_progress(state.home.direction, PositioningSystem.shape_position(state, player, true).x)
			var target_progress: float = PassDecisionSystem.team_progress(state.home.direction, player.target.x)
			var position_progress: float = PassDecisionSystem.team_progress(state.home.direction, player.position.x)
			var is_outside: bool = player.has_meta(MatchTacticsTable.PLAYER_OUTSIDE_KEY)
			var bucket: Dictionary = outside if is_outside else groups[slot] as Dictionary
			if not is_outside and slot != "MF" and slot != "FW":
				continue
			bucket["n"] = (bucket["n"] as int) + 1
			if absf(with_shift - without) > 0.0005:
				bucket["applied"] = (bucket["applied"] as int) + 1
			bucket["ideal_shift"] = (bucket.get("ideal_shift", 0.0) as float) + (with_shift - without)
			bucket["shape_without"] = (bucket["shape_without"] as float) + without
			bucket["shape_with"] = (bucket["shape_with"] as float) + with_shift
			bucket["target"] = (bucket["target"] as float) + target_progress
			bucket["position"] = (bucket["position"] as float) + position_progress
			if absf(player.target.x - PositioningSystem.shape_position(state, player, true).x) < 0.5:
				bucket["target_on_shape"] = (bucket.get("target_on_shape", 0) as int) + 1
			var action: String = player.body.action_command
			actions[action] = (actions.get(action, 0) as int) + 1
	var summary: Dictionary = {}
	for key: String in groups.keys():
		summary[key] = _mean(groups[key] as Dictionary)
	summary["OUTSIDE_BACK"] = _mean(outside)
	var text: String = JSON.stringify({"seed": _seed_text, "level": _level, "steps": full_steps, "groups": summary, "actions": actions}, "  ")
	if not _output.is_empty():
		var file: FileAccess = FileAccess.open(_output, FileAccess.WRITE)
		if file == null:
			push_error("cannot open output: " + _output)
			quit(1)
			return
		file.store_string(text)
		file.close()
	print(text)
	quit(0)


# {
#   責務: [_progress_without_posture: 攻撃の姿勢のずれ（保持・戻り・押し上げ）を外した基準位置の進行度を返します（表の値を一時的に0にして戻します）]
#   処理: [1: 表が無ければ通常の基準位置の進行度を返す; 2: 三つのずれを0にして基準位置を求める; 3: 元の値へ戻す]
#   引数: [state: 試合状態; player: 選手; table: ホームの戦術の表（無い時はnull）]
#   戻り値: [float: ずれを外した基準位置の進行度]
#   副作用: [表の三つの値を一時的に変えますが、返す前に必ず元へ戻します]
# }
func _progress_without_posture(state: MatchState, player: PlayerState, table: MatchTacticsTable) -> float:
	if table == null:
		return PassDecisionSystem.team_progress(state.home.direction, PositioningSystem.shape_position(state, player, true).x)
	var saved: Array = [table.attack_shift, table.recover_shift, table.outside_push]
	table.attack_shift = 0.0
	table.recover_shift = 0.0
	table.outside_push = 0.0
	var result: float = PassDecisionSystem.team_progress(state.home.direction, PositioningSystem.shape_position(state, player, true).x)
	table.attack_shift = saved[0] as float
	table.recover_shift = saved[1] as float
	table.outside_push = saved[2] as float
	return result


# {
#   責務: [_mean: 集計の和を平均と割合に直します]
#   引数: [bucket: 集計の辞書]
#   戻り値: [Dictionary: 人数・ずれを効かせた割合・各段階の平均進行]
# }
func _mean(bucket: Dictionary) -> Dictionary:
	var n: float = maxf(1.0, float(bucket.get("n", 0) as int))
	return {"n": bucket.get("n", 0), "applied_share": float(bucket.get("applied", 0) as int) / n,
		"ideal_shift": (bucket.get("ideal_shift", 0.0) as float) / n,
		"shape_without": (bucket.get("shape_without", 0.0) as float) / n, "shape_with": (bucket.get("shape_with", 0.0) as float) / n,
		"target": (bucket.get("target", 0.0) as float) / n, "position": (bucket.get("position", 0.0) as float) / n,
		"target_on_shape_share": float(bucket.get("target_on_shape", 0) as int) / n}


# {
#   責務: [_team: 同梱のチームの入力を作ります（選手IDを付け、戦術を付けます）]
#   引数: [index: チーム一覧の番号; tactics: 戦術の辞書]
#   戻り値: [Dictionary: チームの入力]
# }
func _team(index: int, tactics: Dictionary) -> Dictionary:
	var team: Dictionary = (AiEvaluatorTeams.team_choices()[index] as Dictionary).duplicate(true)
	var starter_ids: Array = []
	for record: Variant in team["starters"] as Array:
		starter_ids.append(_bench_id(record as Dictionary))
	var bench_ids: Array = []
	for record: Variant in team.get("bench", []) as Array:
		bench_ids.append(_bench_id(record as Dictionary))
	team["player_ids"] = {"starters": starter_ids, "bench": bench_ids}
	if not tactics.is_empty():
		team["tactics"] = tactics.duplicate(true)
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
