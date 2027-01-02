# {
#   責務: [RecordingPlayback: 既存の MatchPlayback と同じ操作（停止・速度・実時間からの刻み）で、刻みごとに出来事の記録を読ませる再生の入口です]
#   フィールド: [駆動は RecordingStepDriver を使う（親の _driver を差し替える）]
#   補足: [観戦画面はこの型を MatchPlayback の代わりに使えます。試合核への操作は親と同じ入口だけです]
# }
class_name RecordingPlayback
extends MatchPlayback


# {
#   責務: [_init: 試合核と出来事の記録器を受け取り、記録つきの駆動で再生を作ります]
#   処理: [1: 親クラスで試合核の再生を作る; 2: 駆動を記録つきの RecordingStepDriver に差し替える]
#   引数: [kernel: 再生する試合核; recorder: 刻みの後に読ませる出来事の記録器]
#   戻り値: [void: 再生を作ります]
# }
func _init(kernel: MatchKernel, recorder: ReplayRecorder) -> void:
	super._init(kernel)
	_driver = RecordingStepDriver.new(kernel, recorder)
