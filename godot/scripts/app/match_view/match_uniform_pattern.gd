# {
#   責務: [MatchUniformPattern: チームの部位（胸・左腕・右腕・左脚・右脚）の画素模様を、試合の色で解いた材質にします（チームごとに部位ごとに1つ作り、選手で共有します）]
#   フィールド: []
#   補足: [Pythonのuniform_renderingと同じく、GKも同じチームのユニフォームを使います（Python版に種類別の模様はありません）。P=主色、S=副色、#RRGGBB=固定色。Pythonのruntime_uniformと同じく、どの部位でもPは主色です。模様が全部同じ文字なら単色と同じなので、模様の画像は作りません]
# }
class_name MatchUniformPattern
extends RefCounted

const CHEST_PART: String = "胸"
const LIMB_PARTS: Array[String] = ["左腕", "右腕", "左脚", "右脚"]
const PALETTE_MAIN: String = "P"
const PALETTE_SUB: String = "S"
const PATTERN_ROUGHNESS: float = 0.9


# {
#   責務: [part_materials: 胸と四肢の部位ごとの材質を、試合の主色・副色で作ります]
#   処理: [1: 胸は胴の板に使う材質を作る; 2: 四肢は部位ごとに材質を作る（データが無い部位は辞書に入れない）]
#   引数: [uniform: ユニフォームの辞書; primary: 主色; secondary: 副色]
#   戻り値: [Dictionary: 部位名から材質への辞書（材質が無い部位は含まない）]
# }
static func part_materials(uniform: Dictionary, primary: Color, secondary: Color) -> Dictionary:
	var result: Dictionary = {}
	var chest: StandardMaterial3D = chest_material(uniform, primary, secondary)
	if chest != null:
		result[CHEST_PART] = chest
	for part: String in LIMB_PARTS:
		var material: StandardMaterial3D = part_material(uniform, part, primary, secondary)
		if material != null:
			result[part] = material
	return result


# {
#   責務: [chest_material: 胸パーツの模様を、試合の主色・副色で解いた材質を作ります。模様が無い時はnullです]
#   処理: [1: 胸の行一覧を読む; 2: 空、または全部Pなら模様なしにする; 3: 画素を色へ解いて画像にし、材質にする]
#   引数: [uniform: ユニフォームの辞書（パーツを持つ形）; primary: 主色; secondary: 副色]
#   戻り値: [StandardMaterial3D: 模様の材質。模様が無い時はnull]
# }
static func chest_material(uniform: Dictionary, primary: Color, secondary: Color) -> StandardMaterial3D:
	var rows: Array = _rows_of(uniform, CHEST_PART)
	if rows.is_empty() or (rows[0] as Array).is_empty() or _all_primary(rows):
		return null
	return _textured(_image(rows, primary, secondary))


# {
#   責務: [part_material: 腕や脚の部位の画素を試合の色で解いた材質を作ります。データが無い時はnullです]
#   処理: [1: 部位の行一覧を読む; 2: 空ならnullを返す; 3: 全部同じ文字なら、その色の単色の材質にする; 4: 模様があれば画像にして最近傍の材質にする]
#   引数: [uniform: ユニフォームの辞書; part: 部位の名前（左腕など）; primary: 主色; secondary: 副色]
#   戻り値: [StandardMaterial3D: 材質。データが無い時はnull]
# }
static func part_material(uniform: Dictionary, part: String, primary: Color, secondary: Color) -> StandardMaterial3D:
	var rows: Array = _rows_of(uniform, part)
	if rows.is_empty() or (rows[0] as Array).is_empty():
		return null
	if _all_same(rows):
		return _solid(resolve_color(str((rows[0] as Array)[0]), primary, secondary))
	return _textured(_image(rows, primary, secondary))


# {
#   責務: [chest_image: 胸パーツの画素を色へ解いた画像を作ります。模様が無い時はnullです]
#   処理: [1: 胸の行一覧を読む; 2: 空、または全部Pなら null を返す; 3: 1画素ずつ色へ解く]
#   引数: [uniform: ユニフォームの辞書; primary: 主色; secondary: 副色]
#   戻り値: [Image: 1画素が1セルのRGBA画像。模様が無い時はnull]
# }
static func chest_image(uniform: Dictionary, primary: Color, secondary: Color) -> Image:
	var rows: Array = _rows_of(uniform, CHEST_PART)
	if rows.is_empty() or (rows[0] as Array).is_empty() or _all_primary(rows):
		return null
	return _image(rows, primary, secondary)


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
#   責務: [_image: 部位の行一覧を色へ解いた画像を作ります]
#   処理: [1: 幅と高さを行一覧から決める; 2: 1画素ずつ文字を色へ解いて置く（行が短い時は主色）]
#   引数: [rows: 部位の行一覧; primary: 主色; secondary: 副色]
#   戻り値: [Image: 1画素が1セルのRGBA画像]
# }
static func _image(rows: Array, primary: Color, secondary: Color) -> Image:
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
#   責務: [_textured: 画像を最近傍で表示する材質にします]
#   処理: [1: 画像から テクスチャを作る; 2: 最近傍の表示と、陰影の少ない面にする]
#   引数: [image: 模様の画像]
#   戻り値: [StandardMaterial3D: 模様の材質]
# }
static func _textured(image: Image) -> StandardMaterial3D:
	var surface: StandardMaterial3D = StandardMaterial3D.new()
	surface.albedo_texture = ImageTexture.create_from_image(image)
	surface.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	surface.roughness = PATTERN_ROUGHNESS
	return surface


# {
#   責務: [_solid: 単色の材質を作ります（全部同じ文字の部位に使います）]
#   処理: [1: 色を付けた材質を作る; 2: 陰影の少ない面にする]
#   引数: [color: 色]
#   戻り値: [StandardMaterial3D: 単色の材質]
# }
static func _solid(color: Color) -> StandardMaterial3D:
	var surface: StandardMaterial3D = StandardMaterial3D.new()
	surface.albedo_color = color
	surface.roughness = PATTERN_ROUGHNESS
	return surface


# {
#   責務: [_rows_of: ユニフォームから部位の行一覧を取り出します]
#   処理: [1: パーツの辞書を読む; 2: 部位の配列を返す（無ければ空）]
#   引数: [uniform: ユニフォームの辞書; part: 部位の名前]
#   戻り値: [Array: 行一覧（各行は画素の文字の配列）]
# }
static func _rows_of(uniform: Dictionary, part: String) -> Array:
	var parts: Variant = uniform.get("パーツ")
	if not parts is Dictionary:
		return []
	var rows: Variant = (parts as Dictionary).get(part)
	return rows as Array if rows is Array else []


# {
#   責務: [_all_same: 部位の画素が全部同じ文字かを返します。その時は単色と同じ見た目です]
#   処理: [1: 先頭の文字を基準にし、全画素が一致するかを調べる; 2: 行の形が崩れていれば偽を返す]
#   引数: [rows: 部位の行一覧]
#   戻り値: [bool: 全部同じならtrue]
# }
static func _all_same(rows: Array) -> bool:
	var first: String = str((rows[0] as Array)[0]).to_upper()
	for row: Variant in rows:
		if not row is Array:
			return false
		for cell: Variant in row as Array:
			if str(cell).to_upper() != first:
				return false
	return true


# {
#   責務: [_all_primary: 胸の画素が全部主色（P）かを返します。その時は単色と同じ見た目です]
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
