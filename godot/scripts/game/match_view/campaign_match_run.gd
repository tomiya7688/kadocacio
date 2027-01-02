# {
#   責務: [CampaignMatchRun: キャンペーンの観戦で1試合を、出来事の記録つきの試合核として開始・進行・終了させます（試合の計算は既存の試合核のまま）]
#   フィールド: [error: 開始・進行の失敗の理由（正常なら空）; gate: 監督の命令の受付口; _kernel: 試合核; _recorder: 出来事の記録器; _record: 作り終えた試合の記録（作るのは一度だけ）; _steps: 進めた刻みの数; _match_id: 試合のID]
#   補足: [開始は既存の LeagueMatchRunner と同じ順序（入力→出来事の記録→START→刻みの登録）です。記録は試合の結果を変えず、読むだけです]
# }
class_name CampaignMatchRun
extends RefCounted

var error: String = ""
var gate: ManagerCommandGate = ManagerCommandGate.new()
var _kernel: MatchKernel = null
var _recorder: ReplayRecorder = null
var _driver: RecordingStepDriver = null
var _record: MatchReplayRecord = null
var _steps: int = 0
var _match_id: String = ""


# {
#   責務: [create: 入力から観戦する1試合を開始し、出来事の記録を付けます]
#   処理: [1: 試合核を入力から作る; 2: 出来事の記録を付ける; 3: START を送る; 4: 刻みの登録をする; 5: 記録器を付ける]
#   引数: [payload: 試合核の入力の辞書（LeagueMatchSimulator と同じ形）; match_id: 試合のID; seed_text: 試合の種の文字列]
#   戻り値: [CampaignMatchRun: 開始できた時は中身のある実行。失敗時は error に理由が入る]
#   副作用: [試合核を開始します]
# }
static func create(payload: Dictionary, match_id: String, seed_text: String) -> CampaignMatchRun:
	var run: CampaignMatchRun = CampaignMatchRun.new()
	run._match_id = match_id
	run._kernel = MatchKernel.from_input(payload)
	if not run._kernel.error.is_empty():
		run.error = "試合の作成に失敗: " + run._kernel.error
		return run
	if not run._kernel.enable_action_log():
		run.error = "出来事の記録を付けられません: " + run._kernel.error
		return run
	if not run._kernel.apply({"kind": "START"}):
		run.error = "開始に失敗: " + run._kernel.error
		return run
	if not MatchTickSchedule.register(run._kernel):
		run.error = "刻みの登録に失敗: " + run._kernel.error
		return run
	run._recorder = ReplayRecorder.new()
	if not run._recorder.attach(run._kernel, match_id, seed_text):
		run.error = run._recorder.error
		return run
	run._driver = RecordingStepDriver.new(run._kernel, run._recorder)
	return run


# {
#   責務: [advance_steps: 試合を指定の刻み数だけ進め、刻みごとに出来事の記録を読みます]
#   処理: [1: 失敗済みか終わった試合なら進めない; 2: 指定数まで STEP を送り、各刻みの後に記録器へ知らせる; 3: 試合核が拒否したら理由を残して止まる]
#   引数: [count: 進める刻みの上限数]
#   戻り値: [int: 実際に進めた刻み数（拒否や終了で止まった時は少ない）]
#   副作用: [試合核の刻みを進めます（通常の STEP と同じ）。記録の内部の状態を更新します]
# }
func advance_steps(count: int) -> int:
	var taken: int = 0
	while taken < count and error.is_empty() and not is_finished():
		if not _kernel.apply({"kind": "STEP", "dt": MatchProtocol.values()["max_dt"] as float}):
			error = "刻み %d で拒否: %s" % [_steps + 1, _kernel.error]
			break
		_recorder.observe_step()
		_steps += 1
		taken += 1
	return taken


# {
#   責務: [advance_real: 実時間（1倍速の秒）に合わせて試合を進め、観戦と同じ待ち時間の扱いで刻みを送ります]
#   処理: [1: 失敗済みか終わった試合なら進めない; 2: 記録つきの駆動部で実時間ぶんの STEP を送る; 3: 駆動部の拒否は理由を残して止まる]
#   引数: [real_dt: 前回からの実時間の秒; max_steps: 一回で送る刻みの上限]
#   戻り値: [int: 送った刻み数（拒否時は -1）]
#   副作用: [試合核の刻みを進めます。記録の内部の状態を更新します]
# }
func advance_real(real_dt: float, max_steps: int) -> int:
	if not error.is_empty() or is_finished() or _driver == null:
		return 0
	var taken: int = _driver.advance(real_dt, max_steps)
	if taken < 0:
		error = "実時間の刻みで拒否: %s" % _kernel.error
	return taken


# {
#   責務: [is_finished: 試合が終わったか（試合時計が終了したか）を返します]
#   処理: [1: 試合核が無ければ真; 2: 試合核が再生中でなければ真]
#   引数: []
#   戻り値: [bool: 終わったらtrue]
# }
func is_finished() -> bool:
	return _kernel == null or not _kernel.is_playing()


# {
#   責務: [phase: 今の観戦の局面（試合前・試合中・中断・ハーフタイム・試合終了）を返します]
#   処理: [1: 試合状態から終了・再開の待ち・ハーフタイムの案内の有無を読む; 2: MatchViewPolicy.phase_for で局面にする]
#   引数: []
#   戻り値: [String: 局面の名前]
# }
func phase() -> String:
	if _kernel == null or not _kernel.is_ready():
		return MatchViewPolicy.PRE_MATCH
	var state: MatchState = _kernel._state
	var halftime: bool = state.clock.banner == "HALF TIME" and state.clock.banner_timer > 0.0
	return MatchViewPolicy.phase_for(true, state.clock.state == "FULLTIME", BoundaryRestartSystem.is_waiting(state), halftime)


# {
#   責務: [finish_record: 試合の終わりの記録を作り、出来事の記録を閉じて返します]
#   処理: [1: 作り終えていればその記録を返す; 2: 試合核の出来事の記録を閉じる（走行距離などの終わりの記録）; 3: 記録器から記録を作って保持する]
#   引数: []
#   戻り値: [MatchReplayRecord: 試合の記録（試合が始まっていなければ空の記録）]
#   副作用: [出来事の記録を閉じ、以後の刻みの読み取りを止めます]
# }
func finish_record() -> MatchReplayRecord:
	if _kernel == null or _recorder == null:
		return MatchReplayRecord.new()
	if _record != null:
		return _record
	_kernel.finish_actions()
	_record = _recorder.finish()
	return _record


# {
#   責務: [result: 試合の結果の辞書を返します（リーグの結果と同じ項目。記録の出来事を match_actions に含む）]
#   処理: [1: 終わっていなければ空; 2: 記録を閉じ、得点・シュート・支配率・出来事を入れる]
#   引数: []
#   戻り値: [Dictionary: 試合の結果（home_score・away_score・home_shots・away_shots・home_possession・away_possession・goal_scorers・game_time・engine_steps・fulltime・finish_reason・match_actions）]
# }
func result() -> Dictionary:
	if not is_finished() or _kernel == null:
		return {}
	finish_record()
	var state: MatchState = _kernel._state
	return {"home_score": state.home.score, "away_score": state.away.score,
		"home_shots": state.home.shots, "away_shots": state.away.shots,
		"home_possession": state.home.possession, "away_possession": state.away.possession,
		"goal_scorers": state.goal_scorers.duplicate(true), "game_time": state.clock.game_time,
		"engine_steps": _steps, "fulltime": state.clock.state == "FULLTIME",
		"finish_reason": "fulltime" if state.clock.state == "FULLTIME" else "step_limit",
		"match_actions": _kernel.action_log().to_array() if _kernel.action_log() != null else []}


# {
#   責務: [kernel: 試合核を返します（表示の駆動に渡すための入口。試合を変える操作は試合核の入口だけで行います）]
#   処理: [1: 試合核を返す]
#   引数: []
#   戻り値: [MatchKernel: 開始済みの試合核（無ければ null）]
# }
func kernel() -> MatchKernel:
	return _kernel


# {
#   責務: [recorder: 出来事の記録器を返します（表示の駆動が刻みの後に読ませるため）]
#   処理: [1: 記録器を返す]
#   引数: []
#   戻り値: [ReplayRecorder: 記録器（無ければ null）]
# }
func recorder() -> ReplayRecorder:
	return _recorder
