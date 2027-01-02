extends SceneTree
# 1試合を実時間（1倍速）に合わせて最後まで進め、壁時計の長さと刻みの数を報告する実測用スクリプト（描画なし）

const SEED_TEXT: String = "20260101"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var teams: Array = AiEvaluatorTeams.team_choices()
	var payload: Dictionary = AiEvaluatorJob._payload(teams[1] as Dictionary, teams[2] as Dictionary, SEED_TEXT)
	var run: CampaignMatchRun = CampaignMatchRun.create(payload, "pace", SEED_TEXT)
	if not run.error.is_empty():
		print("PACE_FAIL " + run.error)
		quit(1)
		return
	# 窓（ハーフタイム・中断）で人が続けるのを待つ時間は計測に含めないため、自動で続けます。
	if not run.start():
		print("PACE_FAIL " + run.error)
		quit(1)
		return
	run.set_continue_windows_automatically(true)
	var start: int = Time.get_ticks_usec()
	var last: int = start
	var frames: int = 0
	var steps: int = 0
	var idle_loops: int = 0
	while not run.is_finished() and run.error.is_empty():
		var now: int = Time.get_ticks_usec()
		var real_dt: float = float(now - last) / 1000000.0
		last = now
		var taken: int = run.advance_real(real_dt, 256)
		steps += maxi(taken, 0)
		if taken <= 0:
			idle_loops += 1
		frames += 1
		# 描画が無いので、次の刻みまで譲って時間を進めます（CPUを使い切らない）。
		OS.delay_msec(1)
	var wall: float = float(Time.get_ticks_usec() - start) / 1000000.0
	var record: MatchReplayRecord = run.finish_record()
	print("PACE_DONE wall=%.2f s frames=%d steps=%d idle_loops=%d game_time=%.1f events=%d dropped=%d" % [wall, frames, steps, idle_loops, run.result()["game_time"] as float, record.timeline.size(), record.dropped])
	quit(0)
