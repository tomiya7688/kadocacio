# {
#   責務: [PlaneMath: 倍精度の平面ベクトル計算を配列[x, y]で提供します]
#   補足: [GodotのVector2は単精度のため使わず、Pythonの倍精度計算と一致させます。表示用の座標変換は担当しません]
# }
class_name PlaneMath
extends RefCounted
## Double precision 2D helpers shared by match rules (#127).


# {
#   責務: [sub: 二つの点の差を返します]
#   処理: [1: 成分ごとに引く]
#   引数: [a: 被減数; b: 減数]
#   戻り値: [Array: [a.x-b.x, a.y-b.y]]
# }
static func sub(a: Array, b: Array) -> Array:
	return [(a[0] as float) - (b[0] as float), (a[1] as float) - (b[1] as float)]


# {
#   責務: [add: 二つの点の和を返します]
#   処理: [1: 成分ごとに足す]
#   引数: [a: 一つ目; b: 二つ目]
#   戻り値: [Array: 和]
# }
static func add(a: Array, b: Array) -> Array:
	return [(a[0] as float) + (b[0] as float), (a[1] as float) + (b[1] as float)]


# {
#   責務: [scale: ベクトルを定数倍します]
#   処理: [1: 成分ごとに掛ける]
#   引数: [a: ベクトル; factor: 倍率]
#   戻り値: [Array: 倍したベクトル]
# }
static func scale(a: Array, factor: float) -> Array:
	return [(a[0] as float) * factor, (a[1] as float) * factor]


# {
#   責務: [dot: 内積を返します]
#   処理: [1: 成分の積の和]
#   引数: [a: 一つ目; b: 二つ目]
#   戻り値: [float: 内積]
# }
static func dot(a: Array, b: Array) -> float:
	return (a[0] as float) * (b[0] as float) + (a[1] as float) * (b[1] as float)


# {
#   責務: [length: ベクトルの長さを返します]
#   処理: [1: 二乗和の平方根]
#   引数: [a: ベクトル]
#   戻り値: [float: 長さ]
# }
static func length(a: Array) -> float:
	return sqrt(dot(a, a))


# {
#   責務: [distance: 二点間の距離を返します]
#   処理: [1: 差の長さ]
#   引数: [a: 点; b: 点]
#   戻り値: [float: 距離]
# }
static func distance(a: Array, b: Array) -> float:
	return length(sub(a, b))


# {
#   責務: [safe_normalize: 十分な長さがなければ零ベクトルを返す正規化を行います]
#   処理: [1: 二乗長が0.0001未満なら零; 2: それ以外は単位化]
#   引数: [a: ベクトル]
#   戻り値: [Array: 単位ベクトルか零ベクトル]
# }
static func safe_normalize(a: Array) -> Array:
	if dot(a, a) < 0.0001:
		return [0.0, 0.0]
	var size: float = length(a)
	return [(a[0] as float) / size, (a[1] as float) / size]


# {
#   責務: [rotate_degrees: ベクトルを度で回転します（pygameのVector2.rotateと同じ向き）]
#   処理: [1: 度をラジアンへ; 2: 回転行列を適用]
#   引数: [a: ベクトル; degrees: 角度]
#   戻り値: [Array: 回転後のベクトル]
# }
static func rotate_degrees(a: Array, degrees: float) -> Array:
	var angle: float = deg_to_rad(degrees)
	var c: float = cos(angle)
	var s: float = sin(angle)
	return [(a[0] as float) * c - (a[1] as float) * s, (a[0] as float) * s + (a[1] as float) * c]


# {
#   責務: [lerp_point: 二点を線形補間します]
#   処理: [1: a + (b-a)*t]
#   引数: [a: 始点; b: 終点; t: 割合]
#   戻り値: [Array: 補間した点]
# }
static func lerp_point(a: Array, b: Array, t: float) -> Array:
	return add(a, scale(sub(b, a), t))


# {
#   責務: [lane_distance: 点からパスコース（線分）までの距離を返します]
#   処理: [1: 線分が点なら始点との距離; 2: 射影の割合を0..1へ丸め; 3: 最近点との距離]
#   引数: [point: 点; start: 始点; end: 終点]
#   戻り値: [float: 距離]
# }
static func lane_distance(point: Array, start: Array, end: Array) -> float:
	var lane: Array = sub(end, start)
	var squared: float = dot(lane, lane)
	if squared < 0.0001:
		return distance(point, start)
	var progress: float = clampf(dot(sub(point, start), lane) / squared, 0.0, 1.0)
	return distance(point, add(start, scale(lane, progress)))


# {
#   責務: [point_of: 座標オブジェクトから平面の点を取り出します]
#   処理: [1: xとyを配列へ]
#   引数: [coordinate: SimulationCoordinate]
#   戻り値: [Array: [x, y]]
# }
static func point_of(coordinate: SimulationCoordinate) -> Array:
	return [coordinate.x, coordinate.y]
