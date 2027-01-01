# {
#   責務: [MatchStage: 3Dの試合場（空・光・ピッチ・選手・ボール・カメラ）を持ち、読み取り値とカメラ追従を反映します]
#   フィールド: [camera: 観戦カメラ; follow: 追従の計算; players: HOME・AWAY順の選手ノード; ball: ボール; ball_shadow: ボールの影; _colors: チーム色]
# }
class_name MatchStage
extends Node3D

const SKY: Color = Color(0.165, 0.318, 0.455)
const BALL_COLOR: Color = Color(1.0, 0.98, 0.91)

var camera: Camera3D
var follow: MatchCameraFollow = MatchCameraFollow.new()
var players: Array[MatchPlayerNode] = []
var ball: Node3D
var ball_shadow: MeshInstance3D
var _colors: MatchTeamColors


# {
#   責務: [setup: 試合場を組み立てます]
#   処理: [1: 空と光とピッチを作ります; 2: ボールと影を作ります; 3: カメラを初期位置へ置きます]
#   引数: [colors: チーム色]
#   戻り値: [void: ツリーに入った後に呼びます]
# }
func setup(colors: MatchTeamColors) -> void:
	_colors = colors
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.65
	var world: WorldEnvironment = WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, 25, 0)
	light.light_energy = 0.55
	add_child(light)
	add_child(MatchPitchBuilder.build())
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = MatchPitchSpace.BALL_RADIUS * MatchPitchSpace.UNIT
	sphere.height = sphere.radius * 2.0
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.mesh = sphere
	mesh.material_override = MatchMeshes.material(BALL_COLOR)
	ball = Node3D.new()
	ball.add_child(mesh)
	MatchMeshes.box(ball, Vector3(3.5, 3.5, 1.0), Vector3(0, 0, MatchPitchSpace.BALL_RADIUS), MatchMeshes.material(Color(0.11, 0.129, 0.169), true))
	add_child(ball)
	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = 6.5 * MatchPitchSpace.UNIT
	disc.bottom_radius = disc.top_radius
	disc.height = 0.4 * MatchPitchSpace.UNIT
	ball_shadow = MeshInstance3D.new()
	ball_shadow.mesh = disc
	ball_shadow.material_override = MatchMeshes.material(Color(0.122, 0.267, 0.169), true)
	add_child(ball_shadow)
	camera = Camera3D.new()
	camera.far = 200.0
	add_child(camera)
	follow.reset()
	follow.apply(camera)
	camera.current = true


# {
#   責務: [show_frame: 読み取った状態を選手とボールへ反映し、カメラを追従させます]
#   補足: [選手は両チームの並び順で対応させます。交代は同じ席の入れ替え、退場はsent_offで隠すため、並びはずれません]
#   処理: [1: 人数に合わせて選手ノードを用意します; 2: 選手とボールを配置します; 3: 停止中と終了後を除きカメラを動かします]
#   引数: [frame: 読み取り値; dt: 経過秒]
#   戻り値: [void]
# }
func show_frame(frame: MatchFrame, dt: float) -> void:
	for index: int in frame.players.size():
		var item: MatchFramePlayer = frame.players[index]
		if index >= players.size():
			var node: MatchPlayerNode = MatchPlayerNode.new()
			add_child(node)
			node.setup(_colors.primary[item.side] as Color, _colors.secondary[item.side] as Color, _colors.number[item.side] as Color)
			players.append(node)
		players[index].show_state(item, frame.simulation_elapsed)
	ball.position = MatchPitchSpace.to_world(frame.ball.x, frame.ball.y, maxf(frame.ball.z, MatchPitchSpace.BALL_RADIUS))
	ball_shadow.position = MatchPitchSpace.to_world(frame.ball.x, frame.ball.y, 1.4)
	if frame.paused or frame.phase != "PLAYING":
		follow.blend_focal(minf(dt, 0.1), frame.speed)
	else:
		follow.update(minf(dt, 0.1), Vector2(frame.ball.x, frame.ball.y), frame.speed)
	follow.apply(camera)
