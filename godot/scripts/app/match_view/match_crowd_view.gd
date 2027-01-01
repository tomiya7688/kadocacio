# {
#   責務: [MatchCrowdView: 観客席の観客とレア観客を3Dの部品として作り、歓声の揺れを時間だけで動かします]
#   フィールド: [_body・_head: 一般観客の胴と頭のMultiMeshの親; _material: 揺れを持つ共有の材質; _rare: レア観客の親; _sprites: レア観客の画像（種類から Texture2D。空なら箱の人形）]
#   補足: [一般観客は MultiMeshInstance3D の2つだけで描き、毎フレーム全員の位置は更新しません。揺れは頂点シェーダーが試合の経過秒で計算します。表示専用で、試合の乱数と状態には触れません]
# }
class_name MatchCrowdView
extends RefCounted

const SKIN_COLOR: Color = Color8(226, 190, 151)
const RARE_COLOR: Color = Color(0.96, 0.96, 0.94)
const RARE_BAND_COLOR: Color = Color(1.0, 0.1, 0.1)
const RARE_EYE_COLOR: Color = Color(0.05, 0.05, 0.05)
const BODY_SIZE: Vector3 = Vector3(0.14, 0.2, 0.09)
const HEAD_SIZE: Vector3 = Vector3(0.12, 0.12, 0.1)
const REAR_SCALE: float = 0.8
const REAR_LIMIT_Y: int = 132
const CHEER_STEP: int = 53
const SHADER_CODE: String = """
shader_type spatial;
render_mode cull_back;
uniform float sim_time = 0.0;
void vertex() {
	float lift = INSTANCE_CUSTOM.r * max(sin(sim_time * 6.0 + float(INSTANCE_ID) * 0.7), 0.0);
	VERTEX.y += lift * 0.04;
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.9;
}
"""

var _material: ShaderMaterial
var _body: MultiMeshInstance3D
var _head: MultiMeshInstance3D
var _rare: Node3D
var _sprites: Dictionary = {}


# {
#   責務: [build: 一般観客とレア観客の部品を作り、親ノードを返します]
#   処理: [1: 一般観客を胴と頭の2つのMultiMeshへ入れます; 2: レア観客を席ごとに作ります（画像があれば板、無ければ箱の人形）]
#   引数: [crowd: 一般観客（position と color_index を持つ辞書）; rare: レア観客（kind・position・size を持つ辞書）; colors: 一般観客の色の候補; sprites: レア観客の画像（種類から Texture2D の辞書。空なら箱の人形）]
#   戻り値: [Node3D: 観客の親ノード]
# }
func build(crowd: Array[Dictionary], rare: Array[Dictionary], colors: Array[Color], sprites: Dictionary = {}) -> Node3D:
	_sprites = sprites
	var root: Node3D = Node3D.new()
	root.name = "Crowd"
	_material = ShaderMaterial.new()
	var shader: Shader = Shader.new()
	shader.code = SHADER_CODE
	_material.shader = shader
	var ordinary: Array[Dictionary] = MatchStandLayout.without_front_of_pictures(MatchStandLayout.without_guests(crowd, rare), _pictured(rare))
	_body = _multimesh(root, "Body", BODY_SIZE, ordinary, colors, 0.0)
	_head = _multimesh(root, "Head", HEAD_SIZE, ordinary, colors, BODY_SIZE.y)
	_rare = Node3D.new()
	_rare.name = "RareSpectators"
	root.add_child(_rare)
	for spectator: Dictionary in rare:
		_add_rare(spectator)
	return root


# {
#   責務: [update_time: 歓声の揺れの時間を、試合の経過秒へ合わせます]
#   処理: [1: 共有の材質の時間を設定します]
#   引数: [elapsed: 試合内の経過秒（一時停止中は進まない値）]
#   戻り値: [void]
# }
func update_time(elapsed: float) -> void:
	if _material != null:
		_material.set_shader_parameter("sim_time", elapsed)


# {
#   責務: [instance_count: 一般観客の描画数（席の数）を返します]
#   処理: [1: 胴のMultiMeshの数を返します]
#   引数: []
#   戻り値: [int: 一般観客の人数]
# }
func instance_count() -> int:
	return _body.multimesh.instance_count if _body != null else 0


# {
#   責務: [rare_count: レア観客の部品の数を返します]
#   処理: [1: レア観客の親の子の数を返します]
#   引数: []
#   戻り値: [int: レア観客の人数]
# }
func rare_count() -> int:
	return _rare.get_child_count() if _rare != null else 0


# {
#   責務: [_multimesh: 観客の箱を1つのMultiMeshとして並べます]
#   処理: [1: 箱の大きさのメッシュを作ります; 2: 席ごとに位置・大きさ・色・歓声の印を入れます; 3: 共有の材質で親へ追加します]
#   引数: [parent: 追加先; part: 部品の名前; size: 箱の大きさ（メートル）; spectators: 席と色の辞書の配列; colors: 一般観客の色の候補; lift: 胴の上端からの高さ（メートル）]
#   戻り値: [MultiMeshInstance3D: 追加した部品]
# }
func _multimesh(parent: Node3D, part: String, size: Vector3, spectators: Array[Dictionary], colors: Array[Color], lift: float) -> MultiMeshInstance3D:
	var box: BoxMesh = BoxMesh.new()
	box.size = size
	var multimesh: MultiMesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = box
	multimesh.instance_count = spectators.size()
	for index: int in spectators.size():
		var spectator: Dictionary = spectators[index]
		var seat: Vector2i = spectator["position"]
		var scale_value: float = 1.0 if seat.y >= REAR_LIMIT_Y else REAR_SCALE
		var base: Vector3 = _seat_floor(seat)
		var origin: Vector3 = base + Vector3(0.0, lift * scale_value + size.y * 0.5 * scale_value, 0.0)
		multimesh.set_instance_transform(index, Transform3D(Basis.from_scale(Vector3.ONE * scale_value), origin))
		var color: Color = SKIN_COLOR if part == "Head" else colors[spectator["color_index"]]
		multimesh.set_instance_color(index, color)
		multimesh.set_instance_custom_data(index, Color(1.0 if _cheers(seat) else 0.0, 0.0, 0.0, 0.0))
	var instance: MultiMeshInstance3D = MultiMeshInstance3D.new()
	instance.name = part
	instance.multimesh = multimesh
	instance.material_override = _material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


# {
#   責務: [_seat_floor: 席の足元（段の天端の中央）の3D座標を返します]
#   処理: [1: 席の3D座標を求めます; 2: 段の奥行きの半分だけ手前へ寄せます]
#   引数: [seat: Python版の座席座標]
#   戻り値: [Vector3: 足元の3D座標]
# }
# {
#   責務: [_pictured: 画像のあるレア観客を、画像の半幅（メートル）つきの辞書の配列にします]
#   処理: [1: 種類ごとの画像があるレア観客だけを選ぶ; 2: 画像の縦横比と大きさから半幅（メートル）を求める]
#   引数: [rare: レア観客（position・kind・size を持つ辞書の配列）]
#   戻り値: [Array[Dictionary]: 席（position）と半幅（half_width、メートル）の辞書の配列]
# }
func _pictured(rare: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for spectator: Dictionary in rare:
		var texture: Texture2D = _sprites.get(spectator["kind"]) as Texture2D
		if texture == null or texture.get_height() <= 0:
			continue
		var aspect: float = float(texture.get_width()) / float(texture.get_height())
		var size_value: int = spectator["size"]
		var half_width: float = float(size_value) * MatchRareSprites.METERS_PER_SIZE * aspect * 0.5
		result.append({"position": spectator["position"], "half_width": half_width})
	return result


func _seat_floor(seat: Vector2i) -> Vector3:
	var world: Vector3 = MatchStandLayout.seat_world(seat)
	return world + Vector3(0.0, 0.0, MatchStandLayout.ROW_DEPTH * MatchPitchSpace.UNIT * -0.5)


# {
#   責務: [_cheers: Python版の歓声の印（後列より前の列で、席の式が53の倍数の観客）かを返します]
#   処理: [1: 列の縦位置が前列側か確かめます; 2: 席の式を53で割った余りが0かを求めます]
#   引数: [seat: Python版の座席座標]
#   戻り値: [bool: 歓声の揺れを付けるならtrue]
# }
func _cheers(seat: Vector2i) -> bool:
	return seat.y >= REAR_LIMIT_Y and (seat.x * 3 + seat.y) % CHEER_STEP == 0


# {
#   責務: [_add_rare: レア観客を1人、席へ置きます。画像があれば板、無ければ白い体・赤い鉢巻き・黒い目の箱で作ります]
#   処理: [1: 席の足元に親を置く; 2: 画像があれば板を入れる; 3: 無ければ大きさを席の表示の大きさから求め、体・鉢巻き・目を入れる]
#   引数: [spectator: kind・position・size を持つ辞書]
#   戻り値: [void]
# }
func _add_rare(spectator: Dictionary) -> void:
	var seat: Vector2i = spectator["position"]
	var size_value: int = spectator["size"]
	var figure: Node3D = Node3D.new()
	figure.name = "Rare_%s" % spectator["kind"]
	figure.position = _seat_floor(seat)
	var texture: Texture2D = _sprites.get(spectator["kind"]) as Texture2D
	if texture != null:
		figure.add_child(MatchRareSprites.figure(texture, size_value))
		_rare.add_child(figure)
		return
	var scale_value: float = float(size_value) / 12.5
	figure.scale = Vector3.ONE * scale_value
	_rare.add_child(figure)
	var body: MeshInstance3D = MatchStandBuilder.block(figure, BODY_SIZE + Vector3(0.0, 0.08, 0.0), Vector3(0.0, 0.1 + 0.04, 0.0),
		MatchMeshes.material(RARE_COLOR))
	body.name = "Body"
	var band: MeshInstance3D = MatchStandBuilder.block(figure, Vector3(HEAD_SIZE.x + 0.02, 0.03, HEAD_SIZE.z + 0.02),
		Vector3(0.0, 0.2 + 0.11, 0.0), MatchMeshes.material(RARE_BAND_COLOR))
	band.name = "Band"
	for eye_x: float in [-0.03, 0.03]:
		var eye: MeshInstance3D = MatchStandBuilder.block(figure, Vector3(0.02, 0.03, 0.01),
			Vector3(eye_x, 0.24, HEAD_SIZE.z * 0.5 + 0.005), MatchMeshes.material(RARE_EYE_COLOR))
		eye.name = "Eye"
