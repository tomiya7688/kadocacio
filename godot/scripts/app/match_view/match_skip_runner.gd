# {
#   責務: [MatchSkipRunner: 残りの試合を通常再生と同じ固定刻みのSTEPだけで、1フレームの上限つきに進めて試合終了まで運びます（描画はしません）]
#   フィールド: [finished: 試合終了または拒否で止まったか; error: 拒否された理由（正常なら空）; steps: 実行したSTEP数; budget: 1フレームに行うSTEPの上限; step_ceiling: このSTEP数で止める上限（0なら無制限。検査用）; _kernel: 操作先の試合核]
#   補足: [STEPの内容は通常再生（MatchPlayback・FixedStepDriver）と同じ固定刻みだけを使い、結果は通常再生と一致します。上限の式はPythonのupdate_match_skipのstep_budget（600 × CPU上限 / 100、下限20）に合わせます]
# }
class_name MatchSkipRunner
extends RefCounted

const BASE_STEPS_PER_FRAME: int = 600
const MIN_STEPS_PER_FRAME: int = 20

var finished: bool = false
var error: String = ""
var steps: int = 0
var budget: int = MIN_STEPS_PER_FRAME
var step_ceiling: int = 0
var _kernel: MatchKernel


# {
#   責務: [_init: 操作先の試合核と1フレームの上限を受け取ります]
#   処理: [1: 試合核を保持します; 2: 1フレームの上限を設定します]
#   引数: [kernel: 開始済みの試合核; frame_budget: 1フレームに行うSTEPの上限]
#   戻り値: [void: 試合は進めません]
# }
func _init(kernel: MatchKernel, frame_budget: int) -> void:
	_kernel = kernel
	budget = maxi(MIN_STEPS_PER_FRAME, frame_budget)


# {
#   責務: [budget_for: CPU上限の値から1フレームのSTEP上限を求めます（Pythonのstep_budgetと同じ式です）]
#   処理: [1: 600 × CPU上限 / 100 を四捨五入します; 2: 下限20を下回らないようにします]
#   引数: [cpu_limit: CPU演算枠の上限（%）]
#   戻り値: [int: 1フレームに行うSTEPの上限]
# }
static func budget_for(cpu_limit: int) -> int:
	return maxi(MIN_STEPS_PER_FRAME, roundi(BASE_STEPS_PER_FRAME * float(cpu_limit) / 100.0))


# {
#   責務: [start: スキップを始める準備をします（停止中なら再開し、試合が進められない時は理由を残します）]
#   処理: [1: 試合核が準備済みか確かめます; 2: 停止中なら再開を送ります; 3: 進行中でなければ終了扱いにします]
#   引数: []
#   戻り値: [bool: 進められる状態ならtrue]
# }
func start() -> bool:
	if not _kernel.is_ready():
		_fail("試合が準備できていません")
		return false
	if _kernel.is_paused() and not _kernel.apply({"kind": "RESUME"}):
		_fail(_kernel.error)
		return false
	if not _kernel.is_playing():
		finished = true
	return not finished


# {
#   責務: [advance_frame: 1フレーム分の上限まで固定刻みのSTEPを送ります]
#   処理: [1: 終了・拒否済みなら何もしません; 2: 試合が進行中の間、上限まで固定刻みのSTEPを送ります; 3: 拒否されたら理由を残して止めます; 4: 試合終了で止めます]
#   引数: []
#   戻り値: [int: このフレームで実行したSTEP数]
# }
func advance_frame() -> int:
	if finished:
		return 0
	var count: int = 0
	var fixed_dt: float = MatchProtocol.values()["max_dt"] as float
	while count < budget and _kernel.is_playing():
		if step_ceiling > 0 and steps >= step_ceiling:
			break
		if not _kernel.apply({"kind": "STEP", "dt": fixed_dt}):
			_fail(_kernel.error)
			return count
		count += 1
		steps += 1
	if not _kernel.is_playing() or (step_ceiling > 0 and steps >= step_ceiling):
		finished = true
	return count


# {
#   責務: [progress_ratio: 試合時計の進み具合を0〜1で返します]
#   処理: [1: 試合の長さを契約から読みます; 2: 現在の試合時間を長さで割り、1以下に収めます]
#   引数: []
#   戻り値: [float: 0〜1の進み具合]
# }
func progress_ratio() -> float:
	var match_seconds: float = (MatchProtocol.values()["kernel"] as Dictionary)["match_seconds"] as float
	var game_time: float = MatchFrameReader.read(_kernel).game_time
	return clampf(game_time / match_seconds, 0.0, 1.0)


# {
#   責務: [_fail: 拒否された理由を残して止めます]
#   処理: [1: 理由を保存します; 2: 終了扱いにします]
#   引数: [reason: 拒否された理由]
#   戻り値: [void]
# }
func _fail(reason: String) -> void:
	error = reason
	finished = true
