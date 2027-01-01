# {
#   責務: [MatchRareSprites: レア観客の画像（assets/の鉢巻きの画像）を実行時に読み、透過の外側を切って板（ビルボード）の部品にします]
#   フィールド: [FILES: 種類ごとの画像のファイル名; METERS_PER_SIZE: Python版の大きさ（画素の高さ）1あたりの高さ（メートル）。箱の人形の高さ約0.4メートルが大きさ12.5に当たる値です]
#   補足: [画像は res:// の外にあるため、MigrationPaths.data_root() の下の assets/ から読みます。読めない時は空の辞書・nullを返し、呼び出し側は箱の人形で描きます]
# }
class_name MatchRareSprites
extends RefCounted

const FILES: Dictionary = {
	"kadoka": "kadoka_supporter_hachimaki.png",
	"maru": "maru_supporter_hachimaki.png",
}
const METERS_PER_SIZE: float = 0.032


# {
#   責務: [load_all: 種類ごとの画像を、データの基準フォルダの assets/ から読みます]
#   処理: [1: 種類ごとに画像のパスを作る; 2: 読めたものだけを辞書へ入れる]
#   引数: [root: データの基準フォルダ（絶対パス。MigrationPaths.data_root() の値）]
#   戻り値: [Dictionary: 種類（kadoka・maru）から Texture2D への辞書。読めない種類は入らない]
# }
static func load_all(root: String) -> Dictionary:
	var textures: Dictionary = {}
	for kind: String in FILES:
		var texture: Texture2D = load_texture(root.path_join("assets").path_join(FILES[kind] as String))
		if texture != null:
			textures[kind] = texture
	return textures


# {
#   責務: [load_texture: 1枚の画像を読み、透過の外側を切った Texture2D を作ります]
#   処理: [1: ファイルが無ければnull; 2: 読めなければnull; 3: 透明でない画素の範囲を求める; 4: その範囲を切り出してテクスチャにする]
#   引数: [path: 画像の絶対パス]
#   戻り値: [Texture2D: 切り出した画像。読めない時はnull]
# }
static func load_texture(path: String) -> Texture2D:
	if not FileAccess.file_exists(path):
		return null
	var image: Image = Image.new()
	if image.load(path) != OK:
		return null
	image.convert(Image.FORMAT_RGBA8)
	# 透過の外側は Image.get_used_rect（透明でない画素の範囲）で切ります。1254画素の画像を1画素ずつ調べないためです。
	var bounds: Rect2i = image.get_used_rect()
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return null
	return ImageTexture.create_from_image(image.get_region(bounds))


# {
#   責務: [figure: レア観客の板を作ります。画像の縦横比は保ち、高さは大きさから決めます]
#   処理: [1: 高さを大きさに METERS_PER_SIZE を掛けて求める; 2: 1画素の大きさを高さ÷画素数で決める; 3: 常にカメラ側を向く板（縦の軸だけ回る）にし、足元を原点に置く]
#   引数: [texture: 読んだ画像; size: Python版の席の大きさ（画素）]
#   戻り値: [Sprite3D: 板の部品]
# }
static func figure(texture: Texture2D, size: int) -> Sprite3D:
	var height: float = float(size) * METERS_PER_SIZE
	var sprite: Sprite3D = Sprite3D.new()
	sprite.name = "Picture"
	sprite.texture = texture
	sprite.pixel_size = height / float(texture.get_height())
	sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.position.y = height * 0.5
	return sprite
