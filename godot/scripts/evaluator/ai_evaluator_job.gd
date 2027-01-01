# {
#   責務: [AiEvaluatorJob: 評価の仕事1件（1試合）を描画なしで動かし、結果の行を作ります]
#   処理: [1: 会場NEUTRALの試合入力を作りカーネルを起動する; 2: 終了条件（全試合・目標時間・刻み上限・実時間上限）まで毎刻みSTEPし、刻みごとにCPU上限の抑え役で稼働割合に合わせて眠る; 3: 観測を集め、得点・シュート・支配・スタミナと行動の集計を1行にまとめる]
#   補足: [Python版 _run_evaluation_job と同じ評価の形です。刻み上限は全試合でも18000とし、上限に達した試合は途中打ち切り（max_steps）として記録します。稼働割合（cpu_duty_cycle）は時間だけを変え、刻みの結果は変えません（実時間の打ち切りだけは例外です）]
# }
class_name AiEvaluatorJob
extends RefCounted

const VENUE_MODE: String = "NEUTRAL"
const SAMPLE_EVERY_STEPS: int = 18
const MAX_STEPS: int = 18000


# {
#   責務: [run: 仕事1件を動かして結果の行（辞書）を返します]
#   処理: [1: 対象と相手を会場に合わせてホーム・アウェイに置く; 2: 起動・刻み表の登録を行う（失敗はerrorに入れて返す）; 3: 終了条件まで毎刻み進め、一定刻みごとに集計する; 4: 行の辞書（status・simulation・metrics）を作る]
#   引数: [job: 仕事の辞書（target・opponent・value・seed・target_is_home・wall_time_limit・target_game_time・cpu_duty_cycle（無ければ1.0））]
#   戻り値: [Dictionary: value・seed・target_is_home・status（measured／truncated）・simulation・metrics。起動に失敗した時は error を持つ]
#   副作用: [試合の計算のみ。ファイルは書きません]
# }
static func run(job: Dictionary) -> Dictionary:
	var is_home: bool = TeamEditorNumber.truthy(job["target_is_home"])
	var target_choice: Dictionary = job["target"] as Dictionary
	var opponent_choice: Dictionary = job["opponent"] as Dictionary
	var home_choice: Dictionary = target_choice if is_home else opponent_choice
	var away_choice: Dictionary = opponent_choice if is_home else target_choice
	var seed_text: String = str(TeamEditorNumber.as_int(job["seed"]))
	var kernel: MatchKernel = MatchKernel.from_input(_payload(home_choice, away_choice, seed_text))
	if not kernel.error.is_empty():
		return _failed(job, "kernel create: " + kernel.error)
	if not kernel.apply({"kind": "START"}):
		return _failed(job, "START: " + kernel.error)
	if not MatchTickSchedule.register(kernel):
		return _failed(job, "register: " + kernel.error)
	var state: MatchState = kernel._state
	var target: TeamState = state.home if is_home else state.away
	var opponent: TeamState = state.away if is_home else state.home
	var telemetry: AiEvaluatorTelemetry = AiEvaluatorTelemetry.new(state.home, state.away)
	var dt: float = MatchProtocol.values()["max_dt"] as float
	var wall_seconds: float = TeamEditorNumber.as_float(job["wall_time_limit"])
	var target_time: float = TeamEditorNumber.as_float(job["target_game_time"])
	var limiter: LeagueCpuLimiter = LeagueCpuLimiter.new(TeamEditorNumber.as_float(job.get("cpu_duty_cycle", 1.0)))
	var started: int = Time.get_ticks_usec()
	var deadline: int = started + TeamEditorNumber.as_int(wall_seconds * 1000000.0) if wall_seconds > 0.0 else -1
	var steps: int = 0
	var reason: String = "fulltime"
	while state.clock.state != "FULLTIME":
		if deadline >= 0 and Time.get_ticks_usec() >= deadline:
			reason = "wall_time_limit"
			break
		if steps >= MAX_STEPS:
			reason = "max_steps"
			break
		if target_time > 0.0 and state.clock.game_time >= target_time:
			reason = "target_game_time"
			break
		if not kernel.apply({"kind": "STEP", "dt": dt}):
			return _failed(job, "刻み %d で拒否: %s" % [steps + 1, kernel.error])
		steps += 1
		# CPU上限の稼働割合に合わせて短く眠ります（刻みの結果は変わりません）。
		limiter.throttle()
		telemetry.observe_control(state)
		if steps % SAMPLE_EVERY_STEPS == 0:
			telemetry.sample(state)
	var fulltime: bool = state.clock.state == "FULLTIME"
	var metrics: Dictionary = telemetry.metrics_for(target)
	var possession_total: float = target.possession + opponent.possession
	metrics.merge({
		"goals_for": TeamEditorNumber.as_float(target.score),
		"goals_against": TeamEditorNumber.as_float(opponent.score),
		"shots_for": TeamEditorNumber.as_float(target.shots),
		"shots_against": TeamEditorNumber.as_float(opponent.shots),
		"possession_share": target.possession / possession_total if possession_total > 0.0 else 0.5,
		"remaining_stamina": _stamina_ratio(target),
	}, true)
	return {
		"value": job["value"],
		"seed": job["seed"],
		"target_is_home": is_home,
		"status": "measured" if fulltime or reason == "target_game_time" else "truncated",
		"simulation": {
			"reason": reason,
			"steps": steps,
			"elapsed_seconds": TeamEditorNumber.as_float(Time.get_ticks_usec() - started) / 1000000.0,
			"game_time": state.clock.game_time,
			"fulltime": fulltime,
		},
		"metrics": metrics,
	}


# {
#   責務: [_failed: 起動や刻みで失敗した仕事の行を作ります]
#   処理: [1: 値・種・会場を入れる; 2: 理由をerrorに入れ、統計は空にする]
#   引数: [job: 仕事の辞書; reason: 失敗の理由]
#   戻り値: [Dictionary: error を持つ行]
# }
static func _failed(job: Dictionary, reason: String) -> Dictionary:
	return {"value": job["value"], "seed": job["seed"], "target_is_home": job["target_is_home"], "error": reason}


# {
#   責務: [_stamina_ratio: チームの選手の残りスタミナの平均（0～1）を返します]
#   処理: [1: 最大値が正の選手だけ割合を足す; 2: 人数で割る（人数0なら0）]
#   引数: [team: 対象のチーム状態]
#   戻り値: [float: 平均の割合]
# }
static func _stamina_ratio(team: TeamState) -> float:
	var total: float = 0.0
	for player: PlayerState in team.players:
		total += player.stamina / player.stamina_max if player.stamina_max > 0.0 else 0.0
	return total / TeamEditorNumber.as_float(maxi(1, team.players.size()))


# {
#   責務: [_payload: 2チームと種から、STARTだけを含む試合入力を作ります]
#   処理: [1: MatchProtocolの形式と版を使う; 2: 会場NEUTRAL・刻み上限18000・AI倍率1.0と文字列の種を設定する; 3: STARTの操作を付ける]
#   引数: [home: ホームの選択データ; away: アウェイの選択データ; seed_text: 10進文字列の種]
#   戻り値: [Dictionary: MatchKernel.from_inputに渡す試合入力]
# }
static func _payload(home: Dictionary, away: Dictionary, seed_text: String) -> Dictionary:
	var values: Dictionary = MatchProtocol.values()
	return {"format": values["input_format"], "version": values["version"],
		"repro_input": {"format": "kadocalcio.match-repro-input", "version": 1,
			"settings": {"fixed_physics_dt": values["max_dt"], "seed": seed_text, "max_steps": MAX_STEPS,
				"venue_mode": VENUE_MODE, "ai_rethink_multiplier": 1.0},
			"teams": {"home": home, "away": away}, "commands": []},
		"operations": [{"kind": "START"}]}
