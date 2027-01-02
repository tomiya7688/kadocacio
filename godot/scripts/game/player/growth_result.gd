# {
#   責務: [GrowthResult: 週の自主練と衰えの結果（成否・理由・点数・能力の変化量・端数・ピークの印）を保持します]
#   フィールド: [ok: 計算できたか; error: 失敗の種類（成功はOK）; reason: 利用者へ示す理由（成功は空文字）; points: 今週動いた点数（増えは正、減りは負）; stat_deltas: 能力キーから今週の変化量（整数）; development_points: 週の終わりに貯めた端数; peak_reached: ピークに達したか]
#   補足: [失敗した時は選手の状態を一切変えません]
# }
class_name GrowthResult
extends RefCounted

var ok: bool = false
var error: Error = OK
var reason: String = ""
var points: int = 0
var stat_deltas: Dictionary = {}
var development_points: float = 0.0
var peak_reached: bool = false


# {
#   責務: [succeeded: 成功の結果を作ります]
#   処理: [1: 成功の結果を作る; 2: 変化と端数と印を入れる]
#   引数: [points_moved: 今週動いた点数（符号つき）; deltas: 能力キーから変化量の辞書; points_left: 週の終わりの端数; peaked: ピークに達したか]
#   戻り値: [GrowthResult: 成功の結果]
# }
static func succeeded(points_moved: int, deltas: Dictionary, points_left: float, peaked: bool) -> GrowthResult:
	var result: GrowthResult = GrowthResult.new()
	result.ok = true
	result.points = points_moved
	result.stat_deltas = deltas.duplicate()
	result.development_points = points_left
	result.peak_reached = peaked
	return result


# {
#   責務: [failed: 失敗の結果を作ります]
#   処理: [1: ok を偽にして種類と理由を入れる]
#   引数: [error_code: 失敗の種類; message: 利用者へ示す理由]
#   戻り値: [GrowthResult: 失敗の結果]
# }
static func failed(error_code: Error, message: String) -> GrowthResult:
	var result: GrowthResult = GrowthResult.new()
	result.ok = false
	result.error = error_code
	result.reason = message
	return result
