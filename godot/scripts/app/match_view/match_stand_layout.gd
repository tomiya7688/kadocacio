# {
#   責務: [MatchStandLayout: 観客席の座標（Python版の座席格子）を、ピッチを囲むスタンドの3D位置へ写す計算をまとめます]
#   フィールド: [SEAT_BASE_WIDTH: Python版の座席格子の基準幅; STAND_EDGE: ピッチ端からスタンドの両端までの余白（試合座標）; GAP: 白線の外側からスタンドまでの隙間; ROW_DEPTH: 列ごとの奥行き; ROW_RISE: 列ごとの高さ; ROW_COUNT: 列の数]
#   補足: [Node・乱数を持ちません。奥のスタンド（Python版の背景の観客席）だけに観客を置き、手前側には置きません（カメラは手前から見るため）]
# }
class_name MatchStandLayout
extends RefCounted

const SEAT_BASE_WIDTH: int = 954
const STAND_EDGE: float = 100.0
const GAP: float = 40.0
const ROW_DEPTH: float = 60.0
const ROW_RISE: float = 40.0
const ROW_COUNT: int = 11
const ROW_BASE_Y: int = 91
const ROW_PITCH_Y: int = 12
const BASE_HEIGHT: float = 20.0


# {
#   責務: [row_of: 座席の縦位置から列の番号（0が最前列）を求めます]
#   処理: [1: 縦位置から基準の91を引き12で割ります; 2: 0からROW_COUNT-1へ丸めます]
#   引数: [seat_y: Python版の座席の縦位置]
#   戻り値: [int: 列の番号]
# }
static func row_of(seat_y: int) -> int:
	return clampi((seat_y - ROW_BASE_Y) / ROW_PITCH_Y, 0, ROW_COUNT - 1)


# {
#   責務: [seat_world: 座席を3D座標（床の上の位置。観客の足元）へ写します]
#   処理: [1: 横位置を基準幅の割合でスタンドの長さへ写します; 2: 列の番号から奥行きと高さを求めます; 3: 試合座標を3Dへ変換します]
#   引数: [seat: Python版の座席座標（x, y）]
#   戻り値: [Vector3: 観客の足元の3D座標]
# }
static func seat_world(seat: Vector2i) -> Vector3:
	var area: Rect2 = MatchPitchSpace.field()
	var length: float = area.size.x + STAND_EDGE * 2.0
	var row: int = row_of(seat.y)
	var match_x: float = area.position.x - STAND_EDGE + float(seat.x) / float(SEAT_BASE_WIDTH) * length
	var match_y: float = area.position.y - GAP - float(row) * ROW_DEPTH
	var height: float = BASE_HEIGHT + float(row) * ROW_RISE
	return MatchPitchSpace.to_world(match_x, match_y, height)


# {
#   責務: [row_top: 列の段の天端の高さ（3D）を求めます。観客の足元を段の天端に合わせるためです]
#   処理: [1: 座席の列と同じ式で高さを求め、3Dの縮尺にします]
#   引数: [row: 列の番号]
#   戻り値: [float: 3Dの高さ]
# }
static func row_top(row: int) -> float:
	return (BASE_HEIGHT + float(row) * ROW_RISE) * MatchPitchSpace.UNIT


# {
#   責務: [stand_back_z: 奥のスタンドの最も奥の3D座標（Z）を返します。屋根や支柱の位置を決めます]
#   処理: [1: 最後の列の奥行きを試合座標で求めます; 2: 3Dへ変換します]
#   引数: []
#   戻り値: [float: 3DのZ座標]
# }
static func stand_back_z() -> float:
	var area: Rect2 = MatchPitchSpace.field()
	return MatchPitchSpace.to_world(0.0, area.position.y - GAP - float(ROW_COUNT - 1) * ROW_DEPTH - ROW_DEPTH, 0.0).z


# {
#   責務: [stand_front_z: 奥のスタンドの最前列の3D座標（Z）を返します。白線の外側の隙間を含みます]
#   処理: [1: 競技場の上端から隙間だけ外へ下げます; 2: 3Dへ変換します]
#   引数: []
#   戻り値: [float: 3DのZ座標]
# }
static func stand_front_z() -> float:
	var area: Rect2 = MatchPitchSpace.field()
	return MatchPitchSpace.to_world(0.0, area.position.y - GAP, 0.0).z


# {
#   責務: [stand_span: スタンドの左右の端（3DのX座標）を返します]
#   処理: [1: 競技場の左右にスタンドの余白を足します; 2: 3DのX座標へ変換します]
#   引数: []
#   戻り値: [Vector2: 左端と右端のX座標]
# }
static func stand_span() -> Vector2:
	var area: Rect2 = MatchPitchSpace.field()
	return Vector2(
		MatchPitchSpace.to_world(area.position.x - STAND_EDGE, 0.0, 0.0).x,
		MatchPitchSpace.to_world(area.end.x + STAND_EDGE, 0.0, 0.0).x)


# {
#   責務: [without_guests: レア観客の席と重なる一般観客を除きます（Python版の guest_seats と同じ扱い）]
#   処理: [1: レア観客の席を集めます; 2: 一般観客のうち同じ席を外します]
#   引数: [crowd: 一般観客（position を持つ辞書の配列）; rare: レア観客（position を持つ辞書の配列）]
#   戻り値: [Array[Dictionary]: 残った一般観客]
# }
static func without_guests(crowd: Array[Dictionary], rare: Array[Dictionary]) -> Array[Dictionary]:
	var guests: Dictionary = {}
	for guest: Dictionary in rare:
		guests[guest["position"]] = true
	var result: Array[Dictionary] = []
	for spectator: Dictionary in crowd:
		if not guests.has(spectator["position"]):
			result.append(spectator)
	return result


# {
#   責務: [without_front_of_pictures: 画像のレア観客の行と手前の行で、画像の幅に重なる一般観客を外します（描画だけの扱いで、抽選の乱数は使いません）]
#   処理: [1: 画像のレア観客ごとに、同じ行と手前の行を求める（行は席の高さから決まり、同じ行の席は同じ場所に立つ）; 2: 画像の半幅（メートル）を席の間隔で席数に直す; 3: その行で半幅の中に入る一般観客を外す]
#   引数: [crowd: 一般観客（position を持つ辞書の配列）; pictured: 画像のあるレア観客（position と half_width（メートル）を持つ辞書の配列）]
#   戻り値: [Array[Dictionary]: 残った一般観客]
#   補足: [同じ席の一般観客は without_guests で先に外しておきます。同じ行の席は3Dで同じ場所に重なるため、画像の人物を隠さないよう空けます]
# }
static func without_front_of_pictures(crowd: Array[Dictionary], pictured: Array[Dictionary]) -> Array[Dictionary]:
	if pictured.is_empty():
		return crowd
	var result: Array[Dictionary] = []
	for spectator: Dictionary in crowd:
		var seat: Vector2i = spectator["position"]
		if not _covered_by_picture(seat, pictured):
			result.append(spectator)
	return result


# {
#   責務: [_covered_by_picture: 席が、画像のレア観客と同じ行か手前の行で、画像の幅に入るかを返します]
#   処理: [1: 席の行が同じ行か手前の行かを調べる; 2: 席の横の位置が画像の半幅（席数）に入るかを調べる]
#   引数: [seat: 一般観客の席; pictured: 画像のあるレア観客の辞書の配列]
#   戻り値: [bool: 重なる席ならtrue]
# }
static func _covered_by_picture(seat: Vector2i, pictured: Array[Dictionary]) -> bool:
	for rare: Dictionary in pictured:
		var rare_seat: Vector2i = rare["position"]
		var seat_row: int = row_of(seat.y)
		var rare_row: int = row_of(rare_seat.y)
		if seat_row != rare_row and seat_row != rare_row - 1:
			continue
		var half_width: float = rare["half_width"]
		if absi(seat.x - rare_seat.x) <= _seats_for_metres(half_width):
			return true
	return false


# {
#   責務: [_seats_for_metres: メートルの距離を、座席の横の間隔の席数に直します（切り上げ）]
#   処理: [1: 1席の横の間隔（メートル）を求める（スタンドの長さを座席の格子の幅で割る）; 2: 距離をその間隔で割って切り上げる]
#   引数: [metres: 距離（メートル）]
#   戻り値: [int: 席数]
# }
static func _seats_for_metres(metres: float) -> int:
	var area: Rect2 = MatchPitchSpace.field()
	var length_metres: float = (area.size.x + STAND_EDGE * 2.0) * MatchPitchSpace.UNIT
	var metres_per_seat: float = length_metres / float(SEAT_BASE_WIDTH)
	return ceili(metres / metres_per_seat)
