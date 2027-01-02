# {
#   責務: [GrowthCurve: 一つの成長曲線（年齢ごとの伸び率の区分線形な折れ線と、ピークの年齢）を保持します。検証は GrowthCurveCatalog が行います]
#   フィールド: [id: 曲線の名前（early・standard・late など）; peak_age_years: ピークの年齢（年）。この年齢以上で衰えが始まります; points: 年齢（年）と伸び率の組の配列（年齢の昇順）]
#   補足: [伸び率は1.0が基準です。最後の点より後は最後の伸び率、最初の点より前は最初の伸び率を使います]
# }
class_name GrowthCurve
extends RefCounted

var id: StringName = &""
var peak_age_years: float = 0.0
var points: Array[Vector2] = []


# {
#   責務: [_init: 曲線の名前・ピークの年齢・折れ線の点を受け取ります]
#   処理: [1: 名前を保持する; 2: ピークの年齢を保持する; 3: 点の配列を複製して保持する]
#   引数: [curve_id: 曲線の名前; peak_age: ピークの年齢（年）; curve_points: 年齢（x）と伸び率（y）の配列（昇順であること）]
#   戻り値: [void: 曲線を作ります]
# }
func _init(curve_id: StringName = &"", peak_age: float = 0.0, curve_points: Array[Vector2] = []) -> void:
	id = curve_id
	peak_age_years = peak_age
	points = curve_points.duplicate()


# {
#   責務: [multiplier_at: 指定の年齢（年、小数可）の伸び率を区分線形に求めます]
#   処理: [1: 最初の点より前なら最初の伸び率を返す; 2: 最後の点より後なら最後の伸び率を返す; 3: 前後の2点の間を直線で補間する]
#   引数: [age_years: 年齢（年。週の数を1シーズンの週数で割った値）]
#   戻り値: [float: 伸び率（0以上。点が無い時は0.0）]
# }
func multiplier_at(age_years: float) -> float:
	if points.is_empty():
		return 0.0
	if age_years <= points[0].x:
		return points[0].y
	var last: Vector2 = points[points.size() - 1]
	if age_years >= last.x:
		return last.y
	for index: int in range(1, points.size()):
		var high: Vector2 = points[index]
		if age_years <= high.x:
			var low: Vector2 = points[index - 1]
			var span: float = maxf(high.x - low.x, 0.000001)
			var unit: float = (age_years - low.x) / span
			return low.y + (high.y - low.y) * unit
	return last.y


# {
#   責務: [is_peaked: 指定の年齢がピーク以上かを返します]
#   処理: [1: 年齢がピークの年齢以上か比べる]
#   引数: [age_years: 年齢（年）]
#   戻り値: [bool: ピーク以上ならtrue]
# }
func is_peaked(age_years: float) -> bool:
	return age_years >= peak_age_years
