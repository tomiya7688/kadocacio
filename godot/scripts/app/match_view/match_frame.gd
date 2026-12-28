# {
#   責務: [MatchFrame: 1回の描画で読む試合の状態を、演算と共有しない値で保持します]
#   フィールド: [step: STEP数; home_shortとaway_short: チーム略称; home_scoreとaway_score: 得点; game_time: 試合内の経過秒; phase: PLAYINGかFULLTIME; banner: 案内; banner_timer: 案内の残り秒; second_half: 後半か; paused: 一時停止中か; speed: 速度倍率; ball: ボールの試合座標（x, y, 高さ）; players: 両チームの選手（HOME、AWAYの順）; home_shotsとaway_shots: シュート数; home_possessionとaway_possession: 支配時間; kickoff_preview: キックオフ前の予想を出す条件か; simulation_elapsed: 試合の演算経過秒（一時停止で止まる。選手の歩行の位相に使う）]
# }
class_name MatchFrame
extends RefCounted

var step: int = 0
var home_short: String = ""
var away_short: String = ""
var home_score: int = 0
var away_score: int = 0
var game_time: float = 0.0
var phase: String = ""
var banner: String = ""
var banner_timer: float = 0.0
var second_half: bool = false
var paused: bool = false
var speed: int = 1
var ball: Vector3 = Vector3.ZERO
var players: Array[MatchFramePlayer] = []
# 統計欄の値（シュート数と支配時間）と、キックオフ前の予想を出す条件。
var home_shots: int = 0
var away_shots: int = 0
var home_possession: float = 0.0
var away_possession: float = 0.0
var kickoff_preview: bool = false
# 試合の演算経過秒（Pythonのsimulation_elapsed）。選手の歩行と腕の振りの位相に使います。
var simulation_elapsed: float = 0.0
