# {
#   責務: [MatchLighting: 試合場の照明（太陽の影・環境光・スタンドの投光器）を作ります]
#   フィールド: [SKY: 背景の空の色; LAMP_COLOR: 投光器の光の色; TOWER_COLOR: 投光器の柱の色; TOWER_HEIGHT: 投光器の柱の高さ（メートル）]
#   補足: [影は太陽の平行光だけに付けます。GPUが弱い環境（Compatibility）でも動く数の光だけを置きます]
# }
class_name MatchLighting
extends RefCounted

const SKY: Color = Color(0.165, 0.318, 0.455)
const LAMP_COLOR: Color = Color(1.0, 0.97, 0.86)
const TOWER_COLOR: Color = Color(0.2, 0.235, 0.278)
const TOWER_HEIGHT: float = 7.5
const TOWER_WIDTH: float = 0.35
const LAMP_SIZE: Vector3 = Vector3(1.6, 0.6, 0.25)


# {
#   責務: [environment: 空と環境光を設定した環境を作ります]
#   処理: [1: 背景を空の色にします; 2: 環境光を白の色で与えます]
#   引数: []
#   戻り値: [Environment: 新しい環境]
# }
static func environment() -> Environment:
	var result: Environment = Environment.new()
	result.background_mode = Environment.BG_COLOR
	result.background_color = SKY
	result.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	result.ambient_light_color = Color.WHITE
	result.ambient_light_energy = 0.65
	return result


# {
#   責務: [sun: 太陽の平行光を作ります（影の有無は描画品質で決めます）]
#   処理: [1: 向きと強さを決めます; 2: 影の有無と近い範囲の影を設定します]
#   引数: [shadows_enabled: 影を落とすか（既定は影あり）]
#   戻り値: [DirectionalLight3D: 新しい平行光]
# }
static func sun(shadows_enabled: bool = true) -> DirectionalLight3D:
	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, 25, 0)
	light.light_energy = 0.55
	light.shadow_enabled = shadows_enabled
	light.directional_shadow_max_distance = 60.0
	light.shadow_bias = 0.05
	light.name = "Sun"
	return light


# {
#   責務: [floodlights: スタンドの四隅に投光器（柱と発光する灯具）を並べた親ノードを作ります]
#   処理: [1: 四隅の位置を求めます; 2: 各隅に柱と灯具を置きます]
#   引数: []
#   戻り値: [Node3D: 投光器の親ノード]
# }
static func floodlights() -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Floodlights"
	var span: Vector2 = MatchStandLayout.stand_span()
	var back: float = MatchStandLayout.stand_back_z()
	var front: float = MatchStandLayout.stand_front_z()
	var lamp_surface: StandardMaterial3D = MatchMeshes.material(LAMP_COLOR, true)
	var tower_surface: StandardMaterial3D = MatchMeshes.material(TOWER_COLOR)
	for index: int in 2:
		var x: float = span.x + 0.5 if index == 0 else span.y - 0.5
		var tower: MeshInstance3D = MatchStandBuilder.block(root, Vector3(TOWER_WIDTH, TOWER_HEIGHT, TOWER_WIDTH),
			Vector3(x, TOWER_HEIGHT * 0.5, back), tower_surface)
		tower.name = "Tower%d" % index
		var lamp: MeshInstance3D = MatchStandBuilder.block(root, LAMP_SIZE, Vector3(x, TOWER_HEIGHT, (back + front) * 0.5),
			lamp_surface)
		lamp.name = "Lamp%d" % index
	return root
