# {
#   責務: [ReplayPitch: 記録の一場面（球と両チームの選手の位置）を、競技場の線の上に描く部品です（試合を計算しません）]
#   フィールド: [_frame: 描く場面の数値（MatchReplayRecord.FRAME_VALUES 個。空なら文だけの案内を出す）]
#   補足: [競技場の矩形は MatchPitchSpace.field() に合わせます。選手の位置が-1（足りない枠）は描きません]
# }
class_name ReplayPitch
extends Control

const MARGIN: float = 16.0
const HOME_COLOR: Color = Color(0.86, 0.22, 0.2)
const AWAY_COLOR: Color = Color(0.22, 0.45, 0.9)
const LINE_COLOR: Color = Color(0.92, 0.95, 0.9, 0.9)
const GRASS_COLOR: Color = Color(0.13, 0.42, 0.18)

var _frame: PackedFloat32Array = PackedFloat32Array()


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
#   責務: [_draw: 芝・線・両チームの選手・球を描きます]
#   処理: [1: 芝と外枠と中央線を描く; 2: 場面が無ければ案内を描いて終わる; 3: 両チームの選手と球を描く]
#   引数: []
#   戻り値: [void: 描画します]
# }
func _draw() -> void:
	var area: Rect2 = Rect2(Vector2.ZERO, size)
	draw_rect(area, GRASS_COLOR)
	var field: Rect2 = MatchPitchSpace.field()
	var top_left: Vector2 = Vector2(MARGIN, MARGIN)
	var scale_x: float = (size.x - MARGIN * 2.0) / field.size.x
	var scale_y: float = (size.y - MARGIN * 2.0) / field.size.y
	var scale: float = minf(scale_x, scale_y)
	var origin: Vector2 = top_left + (size - Vector2(MARGIN, MARGIN) * 2.0 - field.size * scale) * 0.5
	draw_rect(Rect2(origin, field.size * scale), LINE_COLOR, false, 2.0)
	draw_line(origin + Vector2(field.size.x * 0.5 * scale, 0), origin + Vector2(field.size.x * 0.5 * scale, field.size.y * scale), LINE_COLOR, 2.0)
	if _frame.size() != MatchReplayRecord.FRAME_VALUES:
		var font: Font = get_theme_default_font()
		draw_string(font, Vector2(MARGIN, size.y * 0.5), "場面はありません（文だけ表示します）", HORIZONTAL_ALIGNMENT_CENTER, size.x - MARGIN * 2.0, 20, LINE_COLOR)
		return
	_draw_players(origin, scale, field, 5, HOME_COLOR)
	_draw_players(origin, scale, field, 27, AWAY_COLOR)
	var ball: Vector2 = origin + (Vector2(_frame[1], _frame[2]) - field.position) * scale
	draw_circle(ball, 5.0, Color.WHITE)


# {
#   責務: [_draw_players: 一チームの選手の位置を円で描きます]
#   処理: [1: 11人の位置を順に読む; 2: 負の値（足りない枠）は飛ばす; 3: 競技場の座標から描く座標へ写して円を描く]
#   引数: [origin: 描画の左上; scale: 競技場から描画への倍率; field: 競技場の矩形; offset: 場面でのこのチームの先頭の添字; color: 円の色]
#   戻り値: [void: 描画します]
# }
func _draw_players(origin: Vector2, scale: float, field: Rect2, offset: int, color: Color) -> void:
	for slot: int in 11:
		var x: float = _frame[offset + slot * 2]
		var y: float = _frame[offset + slot * 2 + 1]
		if x < 0.0 or y < 0.0:
			continue
		draw_circle(origin + (Vector2(x, y) - field.position) * scale, 8.0, color)
