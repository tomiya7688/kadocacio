extends SceneTree
# 試合の結果・ダイジェスト・観戦の帯を実際に描き、画像をPNGへ保存する確認用スクリプト（--resolution と xvfb で使う）

const SEED_TEXT: String = "20260101"
const OUT_DIR: String = "/tmp/claude-0/s/413066982502/scratchpad"


func _initialize() -> void:
	_run.call_deferred()


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var image: Image = root.get_texture().get_image()
	image.save_png(OUT_DIR + "/" + name + ".png")
	print("SAVED " + name + " " + str(image.get_size()))


func _run() -> void:
	var teams: Array = AiEvaluatorTeams.team_choices()
	var payload: Dictionary = AiEvaluatorJob._payload(teams[1] as Dictionary, teams[2] as Dictionary, SEED_TEXT)
	var run: CampaignMatchRun = CampaignMatchRun.create(payload, "capture", SEED_TEXT)
	while not run.is_finished() and run.error.is_empty():
		run.advance_steps(500)
	var record: MatchReplayRecord = run.finish_record()
	var tag: String = "%dx%d" % [root.size.x, root.size.y]
	var result: MatchResultView = (load("res://scenes/game/match/match_result.tscn") as PackedScene).instantiate() as MatchResultView
	root.add_child(result)
	var tasks: Array[String] = ["シュート力の課題（仮）"]
	result.show_result(record, tasks)
	await _shot("replay_result_" + tag)
	result.queue_free()
	await process_frame
	var digest: ReplayView = (load("res://scenes/game/match/replay_view.tscn") as PackedScene).instantiate() as ReplayView
	root.add_child(digest)
	digest.show_record(record, _goal_index(record))
	for frame: int in 30:
		await process_frame
	await _shot("replay_digest_" + tag)
	digest.queue_free()
	await process_frame
	var hud: MatchHudBar = (load("res://scenes/game/match/match_hud.tscn") as PackedScene).instantiate() as MatchHudBar
	root.add_child(hud)
	hud.set_phase(MatchViewPolicy.PLAYING)
	hud.set_score(1, 0, 23)
	await _shot("replay_hud_" + tag)
	print("CAPTURE_DONE " + tag + " events=%d" % record.timeline.size())
	quit(0)


func _goal_index(record: MatchReplayRecord) -> int:
	for index: int in record.timeline.size():
		if record.timeline[index].event_type == "goal":
			return index
	return 0
