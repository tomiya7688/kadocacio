# {
#   責務: [MatchSpectatorSeats: 観戦表示で使う1席1人の座席座標を生成します]
#   フィールド: [FIRST_ROW_YとLAST_ROW_Y: 先頭と末尾の列の縦位置; ROW_STEPとSEAT_STEP: 列間と座席間の間隔; SIDE_MARGIN: 横方向の余白]
# }
class_name MatchSpectatorSeats
extends RefCounted

const FIRST_ROW_Y: int = 91
const LAST_ROW_Y: int = 211
const ROW_STEP: int = 12
const SEAT_STEP: int = 16
const SIDE_MARGIN: int = 7


# {
#   責務: [slots: Python版の stadium_seat_slots と同じスタンドの座席を返します]
#   処理: [1: 列の開始位置を8と16で交互に切り替えます; 2: 右端の余白より手前の座席を左から順に加えます]
#   引数: [width: Python版のスタンド座標系での幅]
#   戻り値: [Array[Vector2i]: 列ごとに左から右へ並べた座席座標]
# }
static func slots(width: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var first_x: int = 8
	for y: int in range(FIRST_ROW_Y, LAST_ROW_Y + 1, ROW_STEP):
		for x: int in range(first_x, width - SIDE_MARGIN, SEAT_STEP):
			result.append(Vector2i(x, y))
		first_x = 16 if first_x == 8 else 8
	return result
