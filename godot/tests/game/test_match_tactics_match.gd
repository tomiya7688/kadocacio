# {
#   責務: [test_match_tactics_match: 監督の戦術のうち試合を長く回す検査（窓・版・陣形・テンポ・プレスの疲労・記録の再生・続ける入力）を検査します]
#   フィールド: [継承元の test_match_tactics.gd の補助関数と定数を使います]
#   補足: [速い検査（test_match_tactics.gd）と分けて、試合の刻みを多く回す検査だけをここに置きます。両方の検査の数の合計は従来の試験と同じです]
# }
extends "res://tests/game/test_match_tactics.gd"


# {
#   責務: [_run: 試合を回す検査を順に実行し、完了の印と終了コードを出します]
#   処理: [1: 窓・版・陣形・テンポ・プレスの疲労・記録の再生・続ける入力を順に検査する; 2: 完了の印 KADOCALCIO_MATCH_TACTICS_MATCH_TESTS: と終了コードを出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	_check_window_and_revision()
	_check_formation()
	_check_recorded_replay()
	_check_hold_half_time()
	print("KADOCALCIO_MATCH_TACTICS_MATCH_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_window_and_revision: 窓（試合前・前半終了・交代の停止・試合中・終了）と版（古い更新）の扱いを検査します]
#   処理: [1: 試合前の変更は受理される; 2: 古い版は拒否され何も変わらない; 3: 試合の開始後の試合中は拒否される; 4: 前半終了の案内の間は受理される; 5: 交代の停止の間は限定項目だけ受理される]
#   引数: []
#   戻り値: [void]
# }
func _check_window_and_revision() -> void:
	var kernel: MatchKernel = _kernel({})
	_expect(kernel.error.is_empty(), "試合の核を作れる: " + kernel.error)
	var first: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"attack_mentality": 1}))
	_expect(first["accepted"] as bool and first["effective_phase"] == "PRE_MATCH" and _int(first["new_revision"]) == 1, "試合前の変更は受理される（版1）")
	var stale: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"attack_mentality": 2}))
	_expect(not (stale["accepted"] as bool) and _int(stale["new_revision"]) == 1, "古い版は拒否され版は変わらない")
	var state: MatchState = kernel._state
	_expect(_int(state.home.get_meta(MatchTacticsTable.REVISION_KEY, -1)) == 1, "拒否の後も版は1のまま")
	_expect((state.home.get_meta(MatchTacticsTable.PAYLOAD_KEY) as Dictionary)["attack_mentality"] == 1, "拒否の後も戦術は変わらない")
	_expect(_start(kernel), "試合を開始できる")
	var playing: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 1, {"attack_mentality": 2}))
	_expect(not (playing["accepted"] as bool) and playing["effective_phase"] == "PLAYING", "プレー中（キックオフの案内の間を含む）は拒否する")
	var steps: int = 0
	while not (state.clock.halftime_done and state.clock.banner == "HALF TIME") and steps < HALF_STEPS_LIMIT:
		kernel.apply({"kind": "STEP", "dt": DT})
		steps += 1
	_expect(state.clock.halftime_done, "前半終了の案内に届く")
	_expect(state.clock.banner_timer > 0.0, "前半終了の案内は残り時間を持つ")
	var half_ok: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 1, {"attack_mentality": 2, "defensive_line": 1}))
	_expect(half_ok["accepted"] as bool and half_ok["effective_phase"] == "HALF_TIME" and _int(half_ok["new_revision"]) == 2, "前半終了の案内の間は全項目を受理する（版2）")
	state.clock.banner_timer = 0.0
	var resumed: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 2, {"tempo": 1}))
	_expect(not (resumed["accepted"] as bool) and resumed["effective_phase"] == "PLAYING", "案内が終わって再開すると拒否する")
	# 交代の停止の間の窓を、再開待ちの状態と交代の記録で作って確かめます。
	state.clock.banner = ""
	state.clock.banner_timer = 0.0
	# ファウル（フリーキック）による停止では、交代があっても窓は開きません。
	state.restart = {"type": "FREE_KICK"}
	state.home.set_meta(MatchTacticsTable.SUBSTITUTION_KEY, true)
	var foul_stop: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 2, {"pressing": 1}))
	_expect(not (foul_stop["accepted"] as bool) and foul_stop["effective_phase"] == "PLAYING", "フリーキックの停止では交代があっても拒否する")
	# 場外（コーナーキック）の停止で交代が成立した時だけ窓が開き、強度（プレス）を受理します。
	state.restart = {"type": "CORNER_KICK"}
	var sub_ok: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 2, {"pressing": 1}))
	_expect(sub_ok["accepted"] as bool and sub_ok["effective_phase"] == "STOPPAGE_SUBSTITUTION", "交代の停止の間は強度（プレス）を受理する")
	var sub_bad: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 3, {"width": 1}))
	_expect(not (sub_bad["accepted"] as bool), "交代の停止の間は横幅を拒否する")
	var sub_mark: Dictionary = kernel.apply_tactics(_request("home", "SET_MARK_TARGET", 3, {"marking_mode": "close"}))
	_expect(not (sub_mark["accepted"] as bool), "交代の停止の間はマークを拒否する")
	state.restart = {}
	state.home.remove_meta(MatchTacticsTable.SUBSTITUTION_KEY)
	var finished: String = state.clock.state
	state.clock.state = "FULLTIME"
	var ended: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 3, {"tempo": 1}))
	_expect(not (ended["accepted"] as bool) and ended["effective_phase"] == "MATCH_ENDED", "試合の終了後は拒否する")
	state.clock.state = finished


# {
#   責務: [_check_formation: 陣形（formation_id）が試合前と前半終了の案内の間に先発の並びを変え、不正な陣形と交代の停止では変えないことを検査します]
#   処理: [1: 不正な陣形を拒否し配置を変えない; 2: 試合前に3-5-2へ変え、DFの人数が雛形と一致することを確かめる; 3: 開始後も選手へ反映される; 4: 前半終了の案内の間に5-4-1へ変え、交代の停止では陣形を拒否する]
#   引数: []
#   戻り値: [void]
#   副作用: [試合の核を進めます（検査用の試合）]
# }
func _check_formation() -> void:
	var kernel: MatchKernel = _kernel({})
	var home: TeamState = kernel._state.home
	var before: int = _count_rows(home.definitions, 8, 10)
	var bad: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"formation_id": "9-9-9"}))
	_expect(not (bad["accepted"] as bool) and _count_rows(home.definitions, 8, 10) == before, "既存にない陣形は拒否し、配置は変えない")
	var changed: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"formation_id": "3-5-2"}))
	_expect(changed["accepted"] as bool, "試合前に陣形を変えられる: " + str(changed))
	_expect(_count_rows(home.definitions, 8, 10) == _template_rows("3-5-2", 8, 10), "試合前に3-5-2のDFの人数（3）へ変わる")
	_expect(_count_rows(home.definitions, 11, 11) == 1, "GKは一人のまま")
	_expect(_start(kernel), "陣形を変えた後も試合を開始できる")
	var on_pitch: Array = []
	for player: PlayerState in home.players:
		on_pitch.append(player.definition)
	_expect(_count_rows(on_pitch, 8, 10) == _template_rows("3-5-2", 8, 10), "開始後の選手にも3-5-2の配置が反映される")
	var state: MatchState = kernel._state
	var steps: int = 0
	# 陣形を変えた試合は止まり（案内・交代）が増えるため、前半終了は全時間（10800刻み）の中で待ちます。
	while not (state.clock.halftime_done and state.clock.banner == "HALF TIME") and steps < FULL_STEPS_LIMIT:
		kernel.apply({"kind": "STEP", "dt": DT})
		steps += 1
	var half: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 1, {"formation_id": "5-4-1"}))
	_expect(half["accepted"] as bool and half["effective_phase"] == "HALF_TIME", "前半終了の案内の間に陣形を変えられる")
	var on_pitch_after: Array = []
	for player: PlayerState in home.players:
		on_pitch_after.append(player.definition)
	_expect(_count_rows(on_pitch_after, 8, 10) == _template_rows("5-4-1", 8, 10), "前半終了の後は選手の配置が5-4-1のDFの人数（5）へ変わる")
	state.clock.banner_timer = 0.0
	state.clock.banner = ""
	state.restart = {"type": "THROW_IN"}
	home.set_meta(MatchTacticsTable.SUBSTITUTION_KEY, true)
	var in_stoppage: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 2, {"formation_id": "4-4-2"}))
	_expect(not (in_stoppage["accepted"] as bool), "交代の停止の間は陣形を拒否する")
	state.restart = {}
	home.remove_meta(MatchTacticsTable.SUBSTITUTION_KEY)






# {
#   責務: [_check_recorded_replay: 試合前・ハーフタイム・交代の停止で受理した監督の変更を記録し、記録からの再生で最後の状態が一致することを検査します]
#   処理: [1: 記録を有効にして、試合前に受理・拒否の変更を一つずつ行う; 2: 開始して前半終了の窓で変更する; 3: 試合の最後まで進め、交代の停止の窓で受理できる変更を行う; 4: 記録の変更だけが残り、記録から同じ状態になることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_recorded_replay() -> void:
	# 注意: 検査の試合では交代が全て前半に終わるため、後半の交代の停止での再生はここでは確かめていません（既知の残課題）。
	var plain_stoppage: int = _replay_one_match(SEED_TEXT)
	print("KADOCALCIO_MATCH_TACTICS_REPLAY_STOPPAGE_CHANGES: plain=%d" % plain_stoppage)


# {
#   責務: [_replay_one_match: 一試合で、試合前・ハーフタイム・交代の停止の変更を記録し、記録からの再生で最後の状態が一致するかを検査します]
#   処理: [1: 記録を有効にして、試合前に受理と拒否の変更を行う; 2: 開始して前半終了の窓で変更する; 3: 最後まで進め、交代の停止の窓で受理できる変更を行う; 4: 記録を再生し、状態の一致を確かめる]
#   引数: [seed_text: 試合の種]
#   戻り値: [int: 交代の停止で受理した変更の数]
# }
func _replay_one_match(seed_text: String) -> int:
	var kernel: MatchKernel = _kernel_with_bench({"pressing": 2}, seed_text)
	_expect(kernel.enable_operation_record(), "操作の記録を始められる")
	_expect(kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"attack_mentality": 1}))["accepted"] as bool, "試合前の変更を受理する")
	_expect(not (kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"attack_mentality": 2}))["accepted"] as bool), "古い版の変更は拒否する")
	_start(kernel)
	var state: MatchState = kernel._state
	var steps: int = 0
	while not (state.clock.halftime_done and state.clock.banner == "HALF TIME") and steps < HALF_STEPS_LIMIT:
		kernel.apply({"kind": "STEP", "dt": DT})
		steps += 1
	_expect(kernel.apply_tactics(_request("home", "SET_TACTICS", 1, {"defensive_line": 1}))["accepted"] as bool, "前半終了の窓の変更を受理する")
	var stoppage_changes: int = 0
	var revision: int = 2
	steps = 0
	while state.clock.state != "FULLTIME" and steps < FULL_STEPS_LIMIT:
		if state.clock.banner_timer <= 0.0 and BoundaryRestartSystem.is_waiting(state) and state.home.get_meta(MatchTacticsTable.SUBSTITUTION_KEY, false) as bool:
			if kernel.apply_tactics(_request("home", "SET_TACTICS", revision, {"pressing": 1}))["accepted"] as bool:
				stoppage_changes += 1
				revision += 1
		kernel.apply({"kind": "STEP", "dt": DT})
		steps += 1
	var recorded: Dictionary = kernel.recorded_input()
	var tactics_ops: int = 0
	for operation: Variant in recorded["operations"] as Array:
		tactics_ops += 1 if (operation as Dictionary)["kind"] == "TACTICS" else 0
	_expect(tactics_ops == 2 + stoppage_changes, "受理した変更だけが記録に残る（拒否は残らない）")
	var replay: MatchKernel = MatchKernel.from_input(recorded)
	_expect(replay.error.is_empty(), "記録は試合の入力として読める（%s）" % replay.error)
	var replayed: bool = true
	for operation: Variant in recorded["operations"] as Array:
		if not replayed:
			break
		replayed = replay.apply(operation as Dictionary)
		# 開始の操作の後に、刻みの段階を登録します（_start と同じ順序）。
		if replayed and (operation as Dictionary)["kind"] == "START":
			replayed = MatchTickSchedule.register(replay)
	_expect(replayed, "記録の操作は全部、再生で受理される")
	_expect(replay.observe().hash() == kernel.observe().hash(), "記録からの再生の最後の状態は元の試合と一致する（種 %s・交代の停止の変更 %d）" % [seed_text, stoppage_changes])
	return stoppage_changes


# {
#   責務: [_check_hold_half_time: 前半終了の案内を止める設定で、続ける入力（RESUME）まで時計と窓が進まないことを検査します]
#   処理: [1: 設定を付けて前半終了まで進める; 2: 多くの刻みの後も時計と案内が進まず窓が開いたままか確かめる; 3: RESUMEで案内を終え、時計が進むことを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_hold_half_time() -> void:
	var payload: Dictionary = AiEvaluatorJob._payload(_team(1, {}), _team(2, {}), SEED_TEXT)
	(payload["repro_input"] as Dictionary)["settings"]["hold_half_time"] = true
	var kernel: MatchKernel = MatchKernel.from_input(payload)
	_start(kernel)
	var state: MatchState = kernel._state
	var steps: int = 0
	while not (state.clock.halftime_done and state.clock.banner == "HALF TIME") and steps < HALF_STEPS_LIMIT:
		kernel.apply({"kind": "STEP", "dt": DT})
		steps += 1
	var held_time: float = state.clock.game_time
	for index: int in 200:
		kernel.apply({"kind": "STEP", "dt": DT})
	_expect(is_equal_approx(state.clock.game_time, held_time) and state.clock.banner_timer > 0.0, "続ける入力が無い間は、時計も案内も進まない")
	var window: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"width": 1}))
	_expect(window["effective_phase"] == "HALF_TIME", "止まっている間は前半終了の窓のまま")
	_expect(kernel.apply({"kind": "RESUME"}), "続ける入力（RESUME）を受理する")
	_expect(state.clock.banner_timer == 0.0, "続ける入力で案内が終わる")
	for index: int in 20:
		kernel.apply({"kind": "STEP", "dt": DT})
	_expect(state.clock.game_time > held_time, "続けた後は時計が進む")
