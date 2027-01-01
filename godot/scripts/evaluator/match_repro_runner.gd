# {
#   責務: [MatchReproRunner: 同じ入力の試合を、画面なしの経路と描画部品を動かす経路で動かし、結果の辞書を返します]
#   処理: [1: 入力から試合入力を作り起動する; 2: 画面なしは刻みを直接進める; 3: 画面ありは MatchPlayback で進め、一定刻みごとに MatchFrameReader で描画用の読み取りを行う; 4: 最後の状態を MatchReproState で辞書にする]
#   補足: [描画部品は実際の画面ノードは作らず、描画に使う読み取り（MatchFrame と選手の行）だけを動かします。ノードの描画は検査対象に入っていません]
# }
class_name MatchReproRunner
extends RefCounted

const VENUE_FALLBACK: String = "HOME"


# {
#   責務: [headless: 画面なしで試合を最大刻み数まで進め、最後の状態を返します]
#   処理: [1: 起動する（失敗は error）; 2: 完了か上限まで毎刻みSTEPする; 3: 状態と刻み数を返す]
#   引数: [restored: MatchReproInput.restoreの結果; max_steps: 刻み上限]
#   戻り値: [Dictionary: state（状態の辞書）・steps・frames（0）・error（失敗の理由、無ければ空）]
# }
static func headless(restored: Dictionary, max_steps: int) -> Dictionary:
	var started: Dictionary = _start(restored)
	if not str(started["error"]).is_empty():
		return {"error": str(started["error"]), "state": {}, "steps": 0, "frames": 0}
	var kernel: MatchKernel = started["kernel"] as MatchKernel
	var state: MatchState = kernel._state
	var dt: float = MatchProtocol.values()["max_dt"] as float
	var steps: int = 0
	while state.clock.state != "FULLTIME" and steps < max_steps:
		if not kernel.apply({"kind": "STEP", "dt": dt}):
			return {"error": "刻み %d で拒否: %s" % [steps + 1, kernel.error], "state": {}, "steps": steps, "frames": 0}
		steps += 1
	return {"error": "", "state": MatchReproState.capture(state), "steps": steps, "frames": 0}


# {
#   責務: [rendered: 描画部品（MatchPlayback と MatchFrameReader）を動かしながら試合を進め、最後の状態を返します]
#   処理: [1: 起動して再生の部品を作り、実時間の待ちを使わない設定にする; 2: 一刻みずつ再生し、render_everyごとと終了時に描画用の読み取りを行う; 3: 状態と刻み数・読み取り回数を返す]
#   引数: [restored: MatchReproInput.restoreの結果; max_steps: 刻み上限; render_every: 描画用の読み取りの間隔（刻み）]
#   戻り値: [Dictionary: state・steps・frames（描画用の読み取り回数）・error]
# }
static func rendered(restored: Dictionary, max_steps: int, render_every: int) -> Dictionary:
	var started: Dictionary = _start(restored)
	if not str(started["error"]).is_empty():
		return {"error": str(started["error"]), "state": {}, "steps": 0, "frames": 0}
	var kernel: MatchKernel = started["kernel"] as MatchKernel
	var state: MatchState = kernel._state
	var playback: MatchPlayback = MatchPlayback.new(kernel)
	playback.time_budget_usec = 0
	playback.step_ceiling = max_steps
	var dt: float = MatchProtocol.values()["max_dt"] as float
	var frames: int = 0
	while state.clock.state != "FULLTIME" and playback.steps < max_steps:
		var before: int = playback.steps
		for _attempt: int in 3:
			playback.advance(dt)
			if not playback.error.is_empty() or playback.steps > before:
				break
		if not playback.error.is_empty():
			return {"error": playback.error, "state": {}, "steps": playback.steps, "frames": frames}
		if playback.steps == before:
			return {"error": "再生が1刻みも進みませんでした", "state": {}, "steps": playback.steps, "frames": frames}
		if playback.steps % render_every == 0 or state.clock.state == "FULLTIME":
			MatchFrameReader.read(kernel)
			MatchFrameReader.read_player_rows(kernel)
			frames += 1
	if playback.steps % render_every != 0 and state.clock.state != "FULLTIME":
		MatchFrameReader.read(kernel)
		frames += 1
	return {"error": "", "state": MatchReproState.capture(state), "steps": playback.steps, "frames": frames}


# {
#   責務: [_start: 入力から試合を作り、開始と刻み表の登録まで行います]
#   処理: [1: 設定と2チームから試合入力を作る; 2: カーネルを作り、START・刻み表の登録をする; 3: 成功は kernel と空の error、失敗は null と理由を返す]
#   引数: [restored: MatchReproInput.restoreの結果]
#   戻り値: [Dictionary: kernel（MatchKernelまたはnull）・error（失敗の理由、無ければ空）]
# }
static func _start(restored: Dictionary) -> Dictionary:
	var values: Dictionary = MatchProtocol.values()
	var payload: Dictionary = {"format": values["input_format"], "version": values["version"],
		"repro_input": {"format": "kadocalcio.match-repro-input", "version": 1,
			"settings": {"fixed_physics_dt": values["max_dt"], "seed": str(TeamEditorNumber.as_int(restored["seed"])),
				"max_steps": TeamEditorNumber.as_int(restored["max_steps"]), "venue_mode": str(restored["venue_mode"]),
				"ai_rethink_multiplier": TeamEditorNumber.as_float(restored["ai_rethink_multiplier"])},
			"teams": {"home": restored["home"], "away": restored["away"]}, "commands": []},
		"operations": [{"kind": "START"}]}
	var kernel: MatchKernel = MatchKernel.from_input(payload)
	if not kernel.error.is_empty():
		return {"kernel": null, "error": "kernel create: " + kernel.error}
	if not kernel.apply({"kind": "START"}):
		return {"kernel": null, "error": "START: " + kernel.error}
	if not MatchTickSchedule.register(kernel):
		return {"kernel": null, "error": "register: " + kernel.error}
	return {"kernel": kernel, "error": ""}
