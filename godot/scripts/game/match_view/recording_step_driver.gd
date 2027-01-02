# {
#   責務: [RecordingStepDriver: 既存の FixedStepDriver と同じ刻みの計算で進め、STEP ごとに出来事の記録器へ知らせる駆動です]
#   フィールド: [WAIT_PACE: 時計が止まっている刻み（再開待ち・キックオフの準備）を実時間で速く送る倍率; _recorder: 刻みの後に読ませる出来事の記録器; hold_check: 次の刻みの前に「窓で待つか」を返す関数（真なら刻みを送らず止まる）]
#   補足: [試合の計算（刻みの長さ・刻みの数）は親クラスと同じです。時計が止まった刻みだけ実時間の割り当てを縮めて、90分の観戦を約9分に合わせます（試合の結果は変わりません）。時計が動く刻みは1刻み0.05秒のままで、時計だけで約9分です]
# }
class_name RecordingStepDriver
extends FixedStepDriver

# 時計が止まっている刻みの実時間の倍率です（1なら通常どおり。表示の待ちだけを縮めます）。
const WAIT_PACE: float = 40.0

var _recorder: ReplayRecorder = null
# 次の刻みの前に呼ばれ、真ならその場で止まる関数です（空なら止めない）。
var hold_check: Callable = Callable()


# {
#   責務: [_init: 試合核と記録器を受け取って駆動を作ります]
#   処理: [1: 親クラスへ試合核を渡す; 2: 記録器を保持する]
#   引数: [kernel: 駆動する試合核; recorder: 刻みの後に読ませる記録器]
#   戻り値: [void: 駆動を作ります]
# }
func _init(kernel: MatchKernel, recorder: ReplayRecorder) -> void:
	super._init(kernel)
	_recorder = recorder


# {
#   責務: [advance: 実時間ぶんの STEP を送り、成功した刻みごとに記録器へ知らせます]
#   処理: [1: 不正な入力と未接続の試合核は親と同じく-1; 2: 停止中・再生中でない時は蓄積を消して0; 3: 蓄積時間を固定の刻みに割り、窓で待つ時は止まり、STEP を送るたびに記録器へ知らせる。時計が止まった刻みは次の刻みに要る実時間を WAIT_PACE の分の1にする; 4: 試合が終わったら残りの時間を捨てる]
#   引数: [real_dt: 実時間の秒; max_steps: 一回で送る刻みの上限]
#   戻り値: [int: 送った刻み数。拒否されたら-1]
# }
func advance(real_dt: float, max_steps: int = 256) -> int:
	if not is_finite(real_dt) or real_dt < 0 or max_steps < 1:
		return -1
	if not _kernel.is_ready():
		return -1
	if _kernel.is_paused() or not _kernel.is_playing():
		pending_time = 0.0
		return 0
	pending_time += real_dt * _kernel.speed()
	var fixed_dt: float = MatchProtocol.values()["max_dt"] as float
	var count: int = 0
	# 次の刻みに要る実時間です（時計が動いた刻みの後は通常、止まった刻みの後は縮めます）。
	var cost: float = fixed_dt
	while pending_time + 1e-12 >= cost and count < max_steps:
		# 監督の窓（ハーフタイム・中断）で待つ時は、刻みを送らず待ち時間も持ち越しません。
		if hold_check.is_valid() and (hold_check.call() as bool):
			pending_time = 0.0
			break
		var before: float = _recorder.game_time() if _recorder != null else 0.0
		if not _kernel.apply({"kind": "STEP", "dt": fixed_dt}):
			return -1
		if _recorder != null:
			_recorder.observe_step()
		var advanced: bool = _recorder == null or _recorder.game_time() > before + 1e-9
		# 引く実時間は、この刻みの結果（時計が動いたか）で決めます。次の刻みの待ちの目安も同じ結果から決めます。
		var charge: float = fixed_dt if advanced else fixed_dt / WAIT_PACE
		pending_time -= charge
		cost = charge
		count += 1
		if not _kernel.is_playing():
			pending_time = 0.0
			break
	return count
