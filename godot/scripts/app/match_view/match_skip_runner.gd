# {
#   責務: [MatchSkipRunner: 残りの試合を通常再生と同じ固定刻みのSTEPだけで、1フレームの時間の上限つきに進めて試合終了まで運びます（描画はしません）]
#   フィールド: [finished: 試合終了または拒否で止まったか; error: 拒否された理由（正常なら空）; steps: 実行したSTEP数; frame_usec: 1フレームに計算へ使う時間の上限（マイクロ秒）; max_frame_usec: これまでで最も長かった1フレームの計算時間（マイクロ秒）; step_ceiling: このSTEP数で止める上限（0なら無制限。検査用）; _kernel: 操作先の試合核; _dt: 固定刻み（通常再生と同じ値）]
#   補足: [STEPの内容は通常再生（MatchPlayback・FixedStepDriver）と同じ固定刻みだけを使うため、時間で区切っても結果は変わりません。上限時間は既定12ms × CPU上限 / 100 で、1刻みごとに時刻を確かめます]
# }
class_name MatchSkipRunner
extends RefCounted

# 1フレームに計算へ使う時間の基準（CPU上限100%のとき）。
const BASE_FRAME_USEC: int = 12000
# 時間の上限が極端に小さくても、1フレームに最低この時間は使えるようにします。
const MIN_FRAME_USEC: int = 1000

var finished: bool = false
var error: String = ""
var steps: int = 0
var frame_usec: int = BASE_FRAME_USEC
var max_frame_usec: int = 0
var step_ceiling: int = 0
var _kernel: MatchKernel
var _dt: float = 0.0


# {
#   責務: [_init: 操作先の試合核と1フレームの時間の上限を受け取ります]
#   処理: [1: 試合核を保持します; 2: 1フレームの時間の上限を設定します; 3: 固定刻みを契約から読みます]
#   引数: [kernel: 開始済みの試合核; frame_time_usec: 1フレームに計算へ使う時間の上限（マイクロ秒）]
#   戻り値: [void: 試合は進めません]
# }
func _init(kernel: MatchKernel, frame_time_usec: int) -> void:
	_kernel = kernel
	frame_usec = maxi(MIN_FRAME_USEC, frame_time_usec)
	_dt = MatchProtocol.values()["max_dt"] as float


# {
#   責務: [frame_usec_for: CPU上限の値から1フレームに計算へ使う時間の上限（マイクロ秒）を求めます]
#   処理: [1: 12ms × CPU上限 / 100 を四捨五入します; 2: 下限1msを下回らないようにします]
#   引数: [cpu_limit: CPU演算枠の上限（%）]
#   戻り値: [int: 1フレームに計算へ使う時間の上限（マイクロ秒）]
# }
static func frame_usec_for(cpu_limit: int) -> int:
	return maxi(MIN_FRAME_USEC, roundi(BASE_FRAME_USEC * float(cpu_limit) / 100.0))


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
#   責務: [advance_frame: 1フレーム分の時間の上限まで固定刻みのSTEPを送ります（1刻みごとに時刻を確かめ、最低1刻みは進めます）]
#   処理: [1: 終了・拒否済みなら何もしません; 2: 開始の時刻を控える; 3: 1刻みずつ送り、時間の上限を超えたら止める; 4: 拒否されたら理由を残して止める; 5: 試合終了で止め、最長の1フレームの時間を更新する]
#   引数: []
#   戻り値: [int: このフレームで実行したSTEP数]
# }
func advance_frame() -> int:
	if finished:
		return 0
	var count: int = 0
	var started: int = Time.get_ticks_usec()
	while _kernel.is_playing():
		if step_ceiling > 0 and steps >= step_ceiling:
			break
		if not _kernel.apply({"kind": "STEP", "dt": _dt}):
			_fail(_kernel.error)
			return count
		count += 1
		steps += 1
		if Time.get_ticks_usec() - started >= frame_usec:
			break
	max_frame_usec = maxi(max_frame_usec, Time.get_ticks_usec() - started)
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
