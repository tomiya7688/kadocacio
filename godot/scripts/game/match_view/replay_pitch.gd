# {
#   責務: [ReplayPitch: 記録の一場面（球と両チームの選手）を、競技場の線・ペナルティエリア・ゴールの上に描く部品です（試合を計算しません）]
#   フィールド: [_frame: 描く場面の数値（MatchReplayRecord.FRAME_VALUES 個。空なら文だけの案内を出す）]
#   補足: [競技場の矩形とゴール・ペナルティエリアの寸法は試合契約（MatchPitchSpace と match_contract の ball_rules）に合わせます。選手の背番号は記録に無いため、色（ホームは赤、アウェイは青）で見分けます]
# }
class_name ReplayPitch
extends Control

const MARGIN: float = 16.0
const HOME_COLOR: Color = Color(0.86, 0.22, 0.2)
const AWAY_COLOR: Color = Color(0.22, 0.45, 0.9)
const LINE_COLOR: Color = Color(0.92, 0.95, 0.9, 0.9)
const GRASS_COLOR: Color = Color(0.13, 0.42, 0.18)
const GRASS_STRIPE: Color = Color(0.11, 0.38, 0.16)
# 得点者の輪の色と太さです（既存の観戦の描画と同じ寸法の定数を MatchPitchSpace から使います）。
const FOCUS_COLOR: Color = Color(1.0, 0.85, 0.2)
# 選手の円の半径と背番号の文字の大きさです。
const PLAYER_RADIUS: float = 8.0
# 場面の中で背番号が並ぶ先頭の添字です（ホーム11人の後にアウェイ11人。MatchReplayRecord の枠の形）。
const HOME_NUMBER_OFFSET: int = 49
const AWAY_NUMBER_OFFSET: int = 60
const NUMBER_SIZE: int = 11

var _frame: PackedFloat32Array = PackedFloat32Array()
# 輪で示す選手のチーム（0がホーム、1がアウェイ、-1は無し）と背番号です。
var _focus_side: int = -1
var _focus_number: int = -1


# {
#   責務: [set_frame: 描く場面を変えて描き直します]
#   処理: [1: 場面を保持する; 2: 描き直しを要求する]
#   引数: [frame: 場面の数値（空なら文だけの案内）]
#   戻り値: [void: 表示を更新します]
#   副作用: [次の描画で表示が変わります]
# }
func set_frame(frame: PackedFloat32Array) -> void:
	_frame = frame
	queue_redraw()


# {
#   責務: [set_focus: 得点者など輪で示す選手を指定します]
#   処理: [1: チームと背番号を保持する; 2: 描き直しを要求する]
#   引数: [side: 0がホーム、1がアウェイ、-1で輪を消す; number: 背番号（-1で輪を消す）]
#   戻り値: [void: 次の描画で輪の位置が変わります]
#   副作用: [表示が変わります]
# }
func set_focus(side: int, number: int) -> void:
	_focus_side = side
	_focus_number = number
	queue_redraw()


# {
#   責務: [_draw: 芝・線・ペナルティエリア・ゴール・両チームの選手・球を描きます]
#   処理: [1: 芝と外枠を描く; 2: 競技場の矩形から描画への倍率と左上を決める; 3: 線・エリア・ゴールを描く; 4: 場面が無ければ案内を描いて終わる; 5: 両チームの選手と球を描く]
#   引数: []
#   戻り値: [void: 描画します]
# }
func _draw() -> void:
	var field: Rect2 = MatchPitchSpace.field()
	draw_rect(Rect2(Vector2.ZERO, size), GRASS_COLOR)
	var scale: float = minf((size.x - MARGIN * 2.0) / field.size.x, (size.y - MARGIN * 2.0) / field.size.y)
	var origin: Vector2 = Vector2(MARGIN, MARGIN) + (size - Vector2(MARGIN, MARGIN) * 2.0 - field.size * scale) * 0.5
	# 芝の縞（見た目の区切り）を縦に入れます。
	for stripe: int in 6:
		if stripe % 2 == 1:
			var x0: float = origin.x + field.size.x * scale * stripe / 6.0
			draw_rect(Rect2(Vector2(x0, origin.y), Vector2(field.size.x * scale / 6.0, field.size.y * scale)), GRASS_STRIPE)
	_draw_markings(origin, scale, field)
	if _frame.size() != MatchReplayRecord.FRAME_VALUES:
		var font: Font = get_theme_default_font()
		draw_string(font, Vector2(MARGIN, size.y * 0.5), "場面はありません（文だけ表示します）", HORIZONTAL_ALIGNMENT_CENTER, size.x - MARGIN * 2.0, 20, LINE_COLOR)
		return
	_draw_players(origin, scale, field, 5, HOME_COLOR, 0, HOME_NUMBER_OFFSET)
	_draw_players(origin, scale, field, 27, AWAY_COLOR, 1, AWAY_NUMBER_OFFSET)
	var ball: Vector2 = origin + (Vector2(_frame[1], _frame[2]) - field.position) * scale
	draw_circle(ball + Vector2(1.5, 1.5), 6.0, Color(0, 0, 0, 0.35))
	draw_circle(ball, 5.0, Color.WHITE)


# {
#   責務: [_draw_markings: 競技場の線・中央線・中央の円・両端のペナルティエリアとゴールを描きます]
#   処理: [1: 外枠と中央線を描く; 2: 中央の円を描く; 3: 両端のペナルティエリアを描く; 4: 両端のゴール（線の外側の白い枠）を描く]
#   引数: [origin: 描画の左上; scale: 競技場から描画への倍率; field: 競技場の矩形]
#   戻り値: [void: 線を描きます]
# }
func _draw_markings(origin: Vector2, scale: float, field: Rect2) -> void:
	var board: Rect2 = Rect2(origin, field.size * scale)
	draw_rect(board, LINE_COLOR, false, 2.0)
	var center: Vector2 = origin + field.size * scale * 0.5
	draw_line(Vector2(center.x, origin.y), Vector2(center.x, origin.y + field.size.y * scale), LINE_COLOR, 2.0)
	# 中央の円は既存の描画と同じ半径（MatchPitchSpace の CENTER_CIRCLE_RADIUS）を、競技場の倍率で描画へ写します。
	draw_arc(center, MatchPitchSpace.CENTER_CIRCLE_RADIUS * scale, 0.0, TAU, 48, LINE_COLOR, 2.0)
	var goal_half: float = MatchPitchSpace.goal_half_width() * scale
	var mid_y: float = center.y
	var depth: float = MatchPitchSpace.PENALTY_AREA_DEPTH * scale
	var width_half: float = MatchPitchSpace.PENALTY_AREA_WIDTH * 0.5 * scale
	# 左右のペナルティエリアと、線の外側のゴール枠。
	draw_rect(Rect2(Vector2(origin.x, mid_y - width_half), Vector2(depth, width_half * 2.0)), LINE_COLOR, false, 2.0)
	draw_rect(Rect2(Vector2(origin.x + field.size.x * scale - depth, mid_y - width_half), Vector2(depth, width_half * 2.0)), LINE_COLOR, false, 2.0)
	draw_rect(Rect2(Vector2(origin.x - 12.0, mid_y - goal_half), Vector2(12.0, goal_half * 2.0)), LINE_COLOR)
	draw_rect(Rect2(Vector2(origin.x + field.size.x * scale, mid_y - goal_half), Vector2(12.0, goal_half * 2.0)), LINE_COLOR)


# {
#   責務: [_draw_players: 一チームの選手の位置を色の円で描きます]
#   処理: [1: 11人の位置を順に読む; 2: 負の値（足りない枠）は飛ばす; 3: 競技場の座標から描く座標へ写して円を描く]
#   引数: [origin: 描画の左上; scale: 競技場から描画への倍率; field: 競技場の矩形; offset: 場面でのこのチームの先頭の添字; color: 円の色; side: 0がホーム・1がアウェイ; number_offset: 背番号の先頭の添字]
#   戻り値: [void: 描画します]
# }
func _draw_players(origin: Vector2, scale: float, field: Rect2, offset: int, color: Color, side: int, number_offset: int) -> void:
	var font: Font = get_theme_default_font()
	for slot: int in 11:
		var x: float = _frame[offset + slot * 2]
		var y: float = _frame[offset + slot * 2 + 1]
		if x < 0.0 or y < 0.0:
			continue
		var point: Vector2 = origin + (Vector2(x, y) - field.position) * scale
		var number: int = int(_frame[number_offset + slot])
		draw_circle(point + Vector2(1.0, 1.5), PLAYER_RADIUS, Color(0, 0, 0, 0.3))
		draw_circle(point, PLAYER_RADIUS, color)
		draw_arc(point, PLAYER_RADIUS, 0.0, TAU, 16, Color.WHITE, 1.5)
		if side == _focus_side and number == _focus_number:
			draw_arc(point, PLAYER_RADIUS + 5.0, 0.0, TAU, 24, FOCUS_COLOR, 3.0)
		if number >= 0:
			var label: String = str(number)
			var width: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, NUMBER_SIZE).x
			draw_string(font, point + Vector2(-width * 0.5, -PLAYER_RADIUS - 3.0), label, HORIZONTAL_ALIGNMENT_CENTER, -1, NUMBER_SIZE, Color.WHITE)
