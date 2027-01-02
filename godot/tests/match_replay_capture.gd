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
	run.start()
	run.set_continue_windows_automatically(true)
	while not run.is_finished() and run.error.is_empty():
		run.advance_steps(500)
	var record: MatchReplayRecord = run.finish_record()
	var tag: String = "%dx%d" % [root.size.x, root.size.y]
	_dump(record)
	var result: MatchResultView = (load("res://scenes/game/match/match_result.tscn") as PackedScene).instantiate() as MatchResultView
	root.add_child(result)
	var tasks: Array[String] = ["シュートの精度の課題"]
	result.show_result(record, tasks)
	await _shot("replay_result_" + tag)
	result.queue_free()
	await process_frame
	var digest: ReplayView = (load("res://scenes/game/match/replay_view.tscn") as PackedScene).instantiate() as ReplayView
	root.add_child(digest)
	digest.show_record(record, _goal_index(record))
	# 自動再生で次の出来事へ進まないように、まず一時停止してから得点の場面の末尾へ移します。
	digest._toggle()
	for frame: int in 3:
		await process_frame
	digest.jump_to_scene_end()
	await _shot("replay_digest_" + tag)
	digest.queue_free()
	await process_frame
	# 既存の観戦の画面（MatchHud）に、帯を上段の得点帯の下へ付けた状態で撮ります（得点と時計は既存の帯だけに出す）。
	var pitch: ColorRect = ColorRect.new()
	pitch.color = Color(0.13, 0.42, 0.18)
	pitch.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(pitch)
	var existing: MatchHud = MatchHud.new()
	existing.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(existing)
	existing.set_names("LOAD", "トルテ")
	var frame: MatchFrame = MatchFrame.new()
	frame.home_short = "LOAD"
	frame.away_short = "トルテ"
	frame.home_score = 0
	frame.away_score = 1
	frame.game_time = 660.0
	frame.phase = MatchViewPolicy.PLAYING
	existing.show_frame(frame, 1.0)
	var hud: MatchHudBar = (load("res://scenes/game/match/match_hud.tscn") as PackedScene).instantiate() as MatchHudBar
	existing.add_child(hud)
	hud.offset_top = 80.0
	hud.offset_bottom = 132.0
	hud.set_phase(MatchViewPolicy.PLAYING)
	hud.set_score(0, 1, 11)
	hud.set_score_shown(false)
	await _shot("replay_hud_" + tag)
	print("CAPTURE_DONE " + tag + " events=%d" % record.timeline.size())
	quit(0)


func _goal_index(record: MatchReplayRecord) -> int:
	for index: int in record.timeline.size():
		if record.timeline[index].event_type == "goal":
			return index
	return 0


func _dump(record: MatchReplayRecord) -> void:
	var lines: PackedStringArray = PackedStringArray()
	for event: MatchTimelineEvent in record.timeline:
		lines.append("%s t=%.1f team=%s players=%s meta=%s snap=%s" % [event.event_type, event.match_time, event.team_id, str(event.player_ids), str(event.metadata), str(event.snapshot_ref)])
	lines.append("names=%s" % str(record.player_names))
	for event: MatchTimelineEvent in record.timeline:
		if event.event_type != "goal":
			continue
		var frames: Array = record.key_snapshots[event.snapshot_ref] as Array
		for frame: Variant in frames:
			var values: PackedFloat32Array = frame as PackedFloat32Array
			lines.append("goal t=%.1f ball=(%.0f,%.0f) score=%d-%d" % [values[0], values[1], values[2], int(values[3]), int(values[4])])
	var file: FileAccess = FileAccess.open(OUT_DIR + "/timeline_dump.txt", FileAccess.WRITE)
	file.store_string("\n".join(lines))
	file.close()
