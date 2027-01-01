# {
#   責務: [LeagueEvalJob: リーグ評価の1試合を描画なしで最後まで計算し、Python版 _run_headless_league_match と同じ欄の結果を返します]
#   フィールド: [DEFAULT_SAMPLE_EVERY_STEPS: 観測の既定の刻み間隔（Python版の既定と同じ18）]
#   処理: [1: LeagueMatchRunner で試合を始める（入力・種・会場・刻み上限は逐次の計算と同じ）; 2: 完了まで1刻みずつ進め、刻みごとにCPU上限の抑え役と観測（行動・間隔の集計）を行う; 3: 試合の結果に時間・再開・統計の欄を足して返す]
#   補足: [試合の計算は LeagueMatchRunner に任せるため、LeagueMatchSimulator と同じ試合は同じ結果になります。観測は読み取りだけで、試合の判断や物理は変えません。稼働割合は時間だけを変えます]
# }
class_name LeagueEvalJob
extends RefCounted

const DEFAULT_SAMPLE_EVERY_STEPS: int = 18


# {
#   責務: [run: 仕事1件（1試合）を動かして結果の辞書を返します]
#   処理: [1: 仕事の入力（試合・2チーム・刻み上限・AI倍率・観測の間隔・稼働割合）を読む; 2: 試合を始める（失敗は拒否の結果として返す）; 3: 完了まで1刻みずつ進め、刻みごとに稼働割合の抑え役と観測を行う; 4: 結果に時間・再開・統計の欄を足す]
#   引数: [job: 仕事の辞書（fixture・home・away・step_limit（既定は LeagueMatchSimulator.DEFAULT_STEP_LIMIT）・ai_rethink_multiplier（既定1.0）・sample_every_steps（既定18、最小1）・cpu_duty_cycle（既定1.0））]
#   戻り値: [Dictionary: LeagueMatchRunner.result と同じ欄（fixture_id・得点・シュート・支配・goal_scorers・game_time・engine_steps・fulltime・finish_reason・failure）に、wall_seconds・simulation_elapsed・restart_type・restart_elapsed・restart_counts・home_telemetry・away_telemetry・home_remaining_stamina・away_remaining_stamina を足したもの]
#   副作用: [試合の計算のみ。ファイルは書きません。稼働割合に応じて短く眠ることがあります]
# }
static func run(job: Dictionary) -> Dictionary:
	var fixture: Dictionary = job["fixture"] as Dictionary
	var home: Dictionary = job["home"] as Dictionary
	var away: Dictionary = job["away"] as Dictionary
	var step_limit: int = maxi(1, TeamEditorNumber.as_int(job.get("step_limit", LeagueMatchSimulator.DEFAULT_STEP_LIMIT)))
	var multiplier: float = TeamEditorNumber.as_float(job.get("ai_rethink_multiplier", 1.0))
	var sample_every: int = maxi(1, TeamEditorNumber.as_int(job.get("sample_every_steps", DEFAULT_SAMPLE_EVERY_STEPS)))
	var limiter: LeagueCpuLimiter = LeagueCpuLimiter.new(TeamEditorNumber.as_float(job.get("cpu_duty_cycle", 1.0)))
	var runner: LeagueMatchRunner = LeagueMatchRunner.new(fixture, home, away, step_limit, multiplier)
	if not runner.start():
		return runner.result()
	var state: MatchState = runner.match_state()
	var telemetry: AiEvaluatorTelemetry = AiEvaluatorTelemetry.new(state.home, state.away)
	var started: int = Time.get_ticks_usec()
	var steps: int = 0
	while not runner.is_done():
		# 1回の進行は1刻み（または終了の確定）です。刻みが進んだ時だけ観測します。
		if runner.advance(1, INF, Callable()) <= 0:
			continue
		steps += 1
		limiter.throttle()
		telemetry.observe_control(state)
		if steps % sample_every == 0:
			telemetry.sample(state)
	var result: Dictionary = runner.result()
	result.merge({
		"wall_seconds": TeamEditorNumber.as_float(Time.get_ticks_usec() - started) / 1000000.0,
		"simulation_elapsed": state.clock.simulation_elapsed,
		"restart_type": str(state.restart.get("type", "")),
		"restart_elapsed": TeamEditorNumber.as_float(state.restart.get("elapsed", 0.0)),
		"restart_counts": state.restart_counts.duplicate(),
		"home_telemetry": _metrics(telemetry, state.home),
		"away_telemetry": _metrics(telemetry, state.away),
		"home_remaining_stamina": AiEvaluatorJob._stamina_ratio(state.home),
		"away_remaining_stamina": AiEvaluatorJob._stamina_ratio(state.away),
	}, true)
	return result


# {
#   責務: [_metrics: チームの観測の集計を、Python版 TeamTelemetry.as_dict と同じ項目・同じ行動の並びの辞書にします]
#   処理: [1: AiEvaluatorTelemetry の集計を読む; 2: 行動の回数を、件数の多い順・同数は最初に現れた順にし直す; 3: 行動の回数の項目だけ差し替える]
#   引数: [telemetry: 観測の集計; team: 対象のチーム状態]
#   戻り値: [Dictionary: 観測の項目の辞書（チームが無ければ空）]
#   副作用: [なし]
# }
static func _metrics(telemetry: AiEvaluatorTelemetry, team: TeamState) -> Dictionary:
	var metrics: Dictionary = telemetry.metrics_for(team)
	if metrics.is_empty():
		return metrics
	metrics["command_counts"] = _python_order(telemetry.insertion_counts(team))
	return metrics


# {
#   責務: [_python_order: 行動の回数の辞書を、Python版 Counter.most_common と同じ順（件数の多い順、同数は現れた順）に並べ直します]
#   処理: [1: 現れた順の添字の一覧を作る; 2: 件数の多い順、同数なら添字の小さい順に並べる; 3: 並んだ順に辞書へ入れる]
#   引数: [counts: 行動名から回数の辞書（現れた順）]
#   戻り値: [Dictionary: 並べ直した回数の辞書]
#   副作用: [なし]
# }
static func _python_order(counts: Dictionary) -> Dictionary:
	var names: Array = counts.keys()
	var order: Array = []
	for index: int in range(names.size()):
		order.append(index)
	order.sort_custom(func(left: int, right: int) -> bool:
		var left_count: int = TeamEditorNumber.as_int(counts[names[left]])
		var right_count: int = TeamEditorNumber.as_int(counts[names[right]])
		if left_count != right_count:
			return left_count > right_count
		return left < right)
	var sorted: Dictionary = {}
	for index: int in order:
		var name: Variant = names[index]
		sorted[name] = TeamEditorNumber.as_int(counts[name])
	return sorted
