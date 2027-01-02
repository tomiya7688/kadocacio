# {
#   責務: [CampaignMatchRun: キャンペーンの観戦で1試合を、作成（開始前）・開始・進行・終了の順に、出来事の記録つきの試合核として扱います。監督の窓（ハーフタイム・中断）では続けるまで止めます]
#   フィールド: [error: 開始・進行の失敗の理由（正常なら空）; gate: 監督の命令の受付口（局面は試合の状態から読む）; _kernel: 試合核; _recorder: 出来事の記録器; _driver: 記録つきの刻み駆動; _record: 作り終えた記録; _started: 開始済みか; _auto_continue: 窓で止めずに続けるか（既定は止める）; _resumed: 今の窓で「続ける」が押されたか; _window: 今の窓の局面（変わると新しい窓）; _handed: 窓の入口で #164 へ引き渡した予約の命令]
#   補足: [開始は作成と分けます（作成の後、開始の前は局面が試合前になり、試合前の命令を受け付けます）。記録は試合の結果を変えず、読むだけです。窓で止まっても試合の計算は変えず、刻みを送らないだけです]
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
var _seed_text: String = ""
var _started: bool = false
var _auto_continue: bool = false
var _resumed: bool = false
var _window: String = ""
# 今の窓を止めるかを、窓に入った時に決めた結果です（中断は選択された時だけ止まります）。
var _window_hold: bool = false
# 監督が「次に止まったら待つ」を選んだかです（次の中断で1回だけ止めて解除します）。
var _wait_next_stoppage: bool = false
var _handed: Array[Dictionary] = []


# {
#   責務: [create: 入力から試合核を作ります（まだ開始しません。出来事の記録は付けます）]
#   処理: [1: 試合核を入力から作る; 2: 出来事の記録を付ける（START の前に必要）; 3: 命令の受付口を今の局面（この実行の phase）へ結ぶ]
#   引数: [payload: 試合核の入力の辞書（LeagueMatchSimulator と同じ形）; match_id: 試合のID; seed_text: 試合の種の文字列]
#   戻り値: [CampaignMatchRun: 作れた時は開始前の実行（局面は試合前）。失敗時は error に理由が入る]
#   副作用: [試合核を作ります（まだ START しません）]
# }
static func create(payload: Dictionary, match_id: String, seed_text: String) -> CampaignMatchRun:
	var run: CampaignMatchRun = CampaignMatchRun.new()
	run._match_id = match_id
	run._seed_text = seed_text
	run._kernel = MatchKernel.from_input(payload)
	if not run._kernel.error.is_empty():
		run.error = "試合の作成に失敗: " + run._kernel.error
		return run
	if not run._kernel.enable_action_log():
		run.error = "出来事の記録を付けられません: " + run._kernel.error
		return run
	run.gate.bind_phase(Callable(run, "phase"))
	return run


# {
#   責務: [start: 作った試合を開始し、刻みの登録と記録器を付けます（開始の時に試合前の命令を引き渡します）]
#   処理: [1: 二重開始と失敗済みを拒否する; 2: START を送る; 3: 刻みの登録をする; 4: 記録器と駆動を付ける; 5: 試合前の予約を #164 へ引き渡す]
#   引数: []
#   戻り値: [bool: 開始できたら真。失敗時は error に理由が入る]
#   副作用: [試合核を開始します。以後、局面は試合の状態から決まります]
# }
func start() -> bool:
	if _started or not error.is_empty() or _kernel == null:
		return false
	if not _kernel.apply({"kind": "START"}):
		error = "開始に失敗: " + _kernel.error
		return false
	if not MatchTickSchedule.register(_kernel):
		error = "刻みの登録に失敗: " + _kernel.error
		return false
	_recorder = ReplayRecorder.new()
	if not _recorder.attach(_kernel, _match_id, _seed_text):
		error = _recorder.error
		return false
	_driver = RecordingStepDriver.new(_kernel, _recorder)
	_driver.hold_check = Callable(self, "_hold_now")
	_started = true
	_handed.append_array(gate.take_handover())
	return true


# {
#   責務: [set_auto_continue: 監督の窓（ハーフタイム・中断）で止めずに続けるかを決めます（既定は止める。計測など自動の実行で使います）]
#   処理: [1: 真偽を保持する]
#   引数: [on: 真なら窓で止めず続ける; 偽なら「続ける」が押されるまで止める]
#   戻り値: [void: 今後の窓の扱いを変えます]
# }
func set_auto_continue(on: bool) -> void:
	_auto_continue = on


# {
#   責務: [set_wait_at_next_stoppage: 次の中断で試合を1回止めて監督の「続ける」を待つかを決めます（既定は止めない）]
#   処理: [1: 真偽を保持する]
#   引数: [on: 真なら次の中断で1回止める（止めた後は自動で解除）; 偽なら待たない]
#   戻り値: [void: 次の中断の扱いを変えます]
#   副作用: [次の中断の判定に使われます（試合核は変えません）]
# }
func set_wait_at_next_stoppage(on: bool) -> void:
	_wait_next_stoppage = on


# {
#   責務: [waits_at_next_stoppage: 次の中断で待つ選択が有効かを返します（帯のボタンの表示に使います）]
#   処理: [1: 選択の有無を返す]
#   引数: []
#   戻り値: [bool: 次の中断で待つ選択が有効なら真]
# }
func waits_at_next_stoppage() -> bool:
	return _wait_next_stoppage


# {
#   責務: [continue_window: 今の窓（ハーフタイム・中断）を続けます（「続ける」ボタンの入口）]
#   処理: [1: 窓の局面でなければ偽; 2: 今の窓を続ける印を付ける]
#   引数: []
#   戻り値: [bool: 窓を続けたら真]
#   副作用: [次の刻みから試合を進めます]
# }
func continue_window() -> bool:
	var current: String = phase()
	if current != MatchViewPolicy.HALF_TIME and current != MatchViewPolicy.STOPPAGE:
		return false
	_resumed = true
	return true


# {
#   責務: [is_held: 今、監督の窓で試合が止まっているかを返します（表示で「続ける」を出す判断に使います）]
#   処理: [1: 開始前・終了後は偽; 2: 窓の判定を読む]
#   引数: []
#   戻り値: [bool: 止まっていれば真]
# }
func is_held() -> bool:
	return _started and _hold_now()


# {
#   責務: [_hold_now: 次の刻みの前に、窓で止まるかを判定します（窓の入口で予約を #164 へ引き渡します）]
#   処理: [1: 局面を読む; 2: 局面が変わった時は新しい窓として印を付け、ハーフタイムと中断の入口で予約を引き渡す。止めるかは窓の入口で決める（ハーフタイムは常に止める。中断は次の中断で待つ選択の時だけ1回止め、選択を解除する）; 3: 止める窓は自動の続けるか「続ける」が押されるまで真、それ以外は偽; 4: それ以外は偽]
#   引数: []
#   戻り値: [bool: 窓で止まるなら真]
#   副作用: [窓の印と引き渡しの一覧を変えます（試合核は変えません）]
# }
func _hold_now() -> bool:
	var current: String = phase()
	if current != _window:
		_window = current
		_resumed = false
		if current == MatchViewPolicy.HALF_TIME or current == MatchViewPolicy.STOPPAGE:
			_handed.append_array(gate.take_handover())
		# ハーフタイムは常に止め、中断は「次に止まったら待つ」の時だけ1回止めて選択を解除します。
		_window_hold = current == MatchViewPolicy.HALF_TIME
		if current == MatchViewPolicy.STOPPAGE:
			_window_hold = _wait_next_stoppage
			_wait_next_stoppage = false
	if current == MatchViewPolicy.HALF_TIME or current == MatchViewPolicy.STOPPAGE:
		return _window_hold and not (_auto_continue or _resumed)
	return false


# {
#   責務: [handed_over: #164 へ引き渡した予約の命令の一覧を返します（試合核への適用は #164 の担当）]
#   処理: [1: 引き渡し一覧の複製を返す]
#   引数: []
#   戻り値: [Array[Dictionary]: 引き渡した命令（引き渡し順）]
# }
func handed_over() -> Array[Dictionary]:
	return _handed.duplicate(true)


# {
#   責務: [advance_steps: 試合を指定の刻み数だけ進め、刻みごとに出来事の記録を読みます（窓で止まる時はそこで止めます）]
#   処理: [1: 開始前・失敗済み・終わった試合・窓で止まる時は進めない; 2: 指定数まで STEP を送り、各刻みの後に記録器へ知らせる; 3: 試合核が拒否したら理由を残して止まる]
#   引数: [count: 進める刻みの上限数]
#   戻り値: [int: 実際に進めた刻み数（拒否・窓・終了で止まった時は少ない）]
#   副作用: [試合核の刻みを進めます（通常の STEP と同じ）。記録の内部の状態を更新します]
# }
func advance_steps(count: int) -> int:
	var taken: int = 0
	while taken < count and error.is_empty() and not is_finished() and not _hold_now():
		if not _kernel.apply({"kind": "STEP", "dt": MatchProtocol.values()["max_dt"] as float}):
			error = "刻み %d で拒否: %s" % [_steps + 1, _kernel.error]
			break
		_recorder.observe_step()
		_steps += 1
		taken += 1
	return taken


# {
#   責務: [advance_real: 実時間（1倍速の秒）に合わせて試合を進め、観戦と同じ待ち時間の扱いで刻みを送ります（窓で止まる時は送りません）]
#   処理: [1: 開始前・失敗済み・終わった試合なら進めない; 2: 記録つきの駆動部で実時間ぶんの STEP を送る（窓では駆動部が止まる）; 3: 駆動部の拒否は理由を残して止まる]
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
#   責務: [is_finished: 試合が終わったか（試合時計が終了したか、まだ開始していないか）を返します]
#   処理: [1: 試合核が無ければ真; 2: 試合核が再生中でなければ真]
#   引数: []
#   戻り値: [bool: 進められない（終わった・開始前）ならtrue]
# }
func is_finished() -> bool:
	return _kernel == null or not _kernel.is_playing()


# {
#   責務: [phase: 今の観戦の局面（試合前・試合中・中断・ハーフタイム・試合終了）を試合の状態から返します]
#   処理: [1: 開始前は試合前; 2: 試合状態から終了・再開の待ち・ハーフタイムの案内の有無を読む; 3: MatchViewPolicy.phase_for で局面にする]
#   引数: []
#   戻り値: [String: 局面の名前]
# }
func phase() -> String:
	if _kernel == null or not _started:
		return MatchViewPolicy.PRE_MATCH
	var state: MatchState = _kernel._state
	var halftime: bool = state.clock.banner == "HALF TIME" and state.clock.banner_timer > 0.0
	return MatchViewPolicy.phase_for(true, state.clock.state == "FULLTIME", BoundaryRestartSystem.is_waiting(state), halftime)


# {
#   責務: [finish_record: 試合の終わりの記録を作り、出来事の記録を閉じて返します]
#   処理: [1: 作り終えていればその記録を返す; 2: 試合核の出来事の記録を閉じる（走行距離などの終わりの記録）; 3: 記録器から記録を作って返す]
#   引数: []
#   戻り値: [MatchReplayRecord: 試合の記録（開始していなければ空の記録）]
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
#   責務: [result: 試合の結果の辞書を返します（支配率は記録の最終結果と同じ1つの計算を使う）]
#   処理: [1: 終わっていなければ空; 2: 記録を閉じ、得点・シュートを試合状態から、支配率を記録の最終結果から入れる; 3: 出来事を match_actions に入れる]
#   引数: []
#   戻り値: [Dictionary: 試合の結果（home_score・away_score・home_shots・away_shots・home_possession・away_possession・goal_scorers・game_time・engine_steps・fulltime・finish_reason・match_actions）]
# }
func result() -> Dictionary:
	if not is_finished() or _kernel == null:
		return {}
	var record: MatchReplayRecord = finish_record()
	var state: MatchState = _kernel._state
	return {"home_score": state.home.score, "away_score": state.away.score,
		"home_shots": state.home.shots, "away_shots": state.away.shots,
		"home_possession": record.final_result.get("home_possession", 0.0),
		"away_possession": record.final_result.get("away_possession", 0.0),
		"goal_scorers": state.goal_scorers.duplicate(true), "game_time": state.clock.game_time,
		"engine_steps": _steps, "fulltime": state.clock.state == "FULLTIME",
		"finish_reason": "fulltime" if state.clock.state == "FULLTIME" else "step_limit",
		"match_actions": _kernel.action_log().to_array() if _kernel.action_log() != null else []}


# {
#   責務: [kernel: 試合核を返します（表示の駆動に渡すための入口。試合を変える操作は試合核の入口だけで行います）]
#   処理: [1: 試合核を返す]
#   引数: []
#   戻り値: [MatchKernel: 作成済みの試合核（無ければ null）]
# }
func kernel() -> MatchKernel:
	return _kernel


# {
#   責務: [recorder: 出来事の記録器を返します（表示の駆動が刻みの後に読ませるため）]
#   処理: [1: 記録器を返す]
#   引数: []
#   戻り値: [ReplayRecorder: 記録器（開始前は null）]
# }
func recorder() -> ReplayRecorder:
	return _recorder
