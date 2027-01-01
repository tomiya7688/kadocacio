# {
#   責務: [MatchUniformPattern: チームの胸パーツの画素模様を、試合の色で解いた1枚の画像と材質にします（チームごとに1つ作り、選手で共有します）]
#   フィールド: []
#   補足: [Pythonのuniform_renderingと同じく、GKも同じチームのユニフォームを使います（Python版に種類別の模様はありません）。P=主色、S=副色、#RRGGBB=固定色。模様が全部Pなら単色と同じなので材質を作りません]
# }
class_name MatchUniformPattern
extends RefCounted

const CHEST_PART: String = "胸"
const PALETTE_MAIN: String = "P"
const PALETTE_SUB: String = "S"


# {
#   責務: [chest_material: 胸パーツの模様を、試合の主色・副色で解いた材質を作ります。模様が無い時はnullです]
#   処理: [1: 胸の行一覧を読む; 2: 空、または全部Pなら模様なしにする; 3: 画素を色へ解いて画像にする; 4: 最近傍で表示する材質にする]
#   引数: [uniform: ユニフォームの辞書（パーツを持つ形）; primary: 主色; secondary: 副色]
#   戻り値: [StandardMaterial3D: 模様の材質。模様が無い時はnull]
# }
static func chest_material(uniform: Dictionary, primary: Color, secondary: Color) -> StandardMaterial3D:
	var image: Image = chest_image(uniform, primary, secondary)
	if image == null:
		return null
	var surface: StandardMaterial3D = StandardMaterial3D.new()
	surface.albedo_texture = ImageTexture.create_from_image(image)
	surface.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	surface.roughness = 0.9
	return surface


# {
#   責務: [chest_image: 胸パーツの画素を色へ解いた画像を作ります。模様が無い時はnullです]
#   処理: [1: 胸の行一覧を読む; 2: 空、または全部Pなら null を返す; 3: 1画素ずつ色へ解く]
#   引数: [uniform: ユニフォームの辞書; primary: 主色; secondary: 副色]
#   戻り値: [Image: 1画素が1セルのRGBA画像。模様が無い時はnull]
# }
static func chest_image(uniform: Dictionary, primary: Color, secondary: Color) -> Image:
	var rows: Array = _chest_rows(uniform)
	if rows.is_empty() or (rows[0] as Array).is_empty():
		return null
	if _all_primary(rows):
		return null
	var width: int = (rows[0] as Array).size()
	var height: int = rows.size()
	var image: Image = Image.create(width, height, false, Image.FORMAT_RGBA8)
	for y: int in height:
		var row: Array = rows[y] as Array
		for x: int in width:
			var token: String = str(row[x]) if x < row.size() else PALETTE_MAIN
			image.set_pixel(x, y, resolve_color(token, primary, secondary))
	return image


# {
#   責務: [resolve_color: 画素の文字を試合の色へ解きます]
#   処理: [1: Sは副色; 2: #RRGGBBは固定色; 3: それ以外は主色（正規化と同じ既定）]
#   引数: [token: 画素の文字; primary: 主色; secondary: 副色]
#   戻り値: [Color: 描く色]
# }
static func resolve_color(token: String, primary: Color, secondary: Color) -> Color:
	var upper: String = token.to_upper()
	if upper == PALETTE_SUB:
		return secondary
	if upper.length() == 7 and upper.begins_with("#") and upper.substr(1).is_valid_hex_number():
		return Color.html(upper)
	return primary


# {
#   責務: [_chest_rows: ユニフォームから胸パーツの行一覧を取り出します]
#   処理: [1: パーツの辞書を読む; 2: 胸の配列を返す（無ければ空）]
#   引数: [uniform: ユニフォームの辞書]
#   戻り値: [Array: 行一覧（各行は画素の文字の配列）]
# }
static func _chest_rows(uniform: Dictionary) -> Array:
	var parts: Variant = uniform.get("パーツ")
	if not parts is Dictionary:
		return []
	var rows: Variant = (parts as Dictionary).get(CHEST_PART)
	return rows as Array if rows is Array else []


# {
#   責務: [_all_primary: 模様の画素が全部主色（P）かを返します。その時は単色と同じ見た目です]
#   処理: [1: 全行の全画素を調べ、P以外が1つでもあれば偽を返す]
#   引数: [rows: 胸の行一覧]
#   戻り値: [bool: 全部Pならtrue]
# }
static func _all_primary(rows: Array) -> bool:
	for row: Variant in rows:
		if not row is Array:
			return false
		for cell: Variant in row as Array:
			if str(cell).to_upper() != PALETTE_MAIN:
				return false
	return true
