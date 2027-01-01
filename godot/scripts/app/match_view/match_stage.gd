# {
#   責務: [MatchStage: 3Dの試合場（空・光・ピッチ・選手・ボール・カメラ）を持ち、読み取り値とカメラ追従を反映します]
#   フィールド: [camera: 観戦カメラ; crowd: 観客の表示（歓声の時間を毎フレーム合わせます）; follow: 追従の計算; players: HOME・AWAY順の選手ノード; referee: 審判; ball: ボール; ball_shadow: ボールの影; _colors: チーム色; _patterns: 側ごとの胸の模様の材質（同じチームの選手で共有し、模様が無い側はnull）]
# }
class_name MatchStage
extends Node3D

const BALL_COLOR: Color = Color(1.0, 0.98, 0.91)

var camera: Camera3D
var follow: MatchCameraFollow = MatchCameraFollow.new()
var players: Array[MatchPlayerNode] = []
var ball: Node3D
var ball_shadow: MeshInstance3D
var crowd: MatchCrowdView
var referee: MatchRefereeNode
var _colors: MatchTeamColors
var _patterns: Dictionary = {}


# {
#   責務: [setup: 試合場を組み立てます]
#   処理: [1: 照明とピッチとスタンドを作ります; 2: 観客を作ります（画像は assets/ から読み、無ければ箱）; 3: 審判・ボールと影を作ります; 4: 側ごとの模様の材質を作ります; 5: カメラを初期位置へ置きます]
#   引数: [colors: チーム色]
#   戻り値: [void: ツリーに入った後に呼びます]
# }
func setup(colors: MatchTeamColors) -> void:
	_colors = colors
	var world: WorldEnvironment = WorldEnvironment.new()
	world.environment = MatchLighting.environment()
	add_child(world)
	add_child(MatchLighting.sun())
	add_child(MatchLighting.floodlights())
	add_child(MatchPitchBuilder.build())
	add_child(MatchStandBuilder.build())
	crowd = MatchCrowdView.new()
	var special_rng: PythonRandomStream = PythonRandomStream.new(str(randi()))
	var rare: Array[Dictionary] = MatchSpectatorCrowd.roll_special(special_rng)
	var ordinary: Array[Dictionary] = MatchSpectatorCrowd.build(PythonRandomStream.new(MatchSpectatorCrowd.CROWD_SEED), MatchStandLayout.SEAT_BASE_WIDTH)
	var sprites: Dictionary = MatchRareSprites.load_all(MigrationPaths.data_root())
	add_child(crowd.build(ordinary, rare, MatchSpectatorCrowd.SPECTATOR_COLORS, sprites))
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
	referee = MatchRefereeNode.new()
	add_child(referee)
	referee.setup()
	for side: String in ["HOME", "AWAY"]:
		_patterns[side] = MatchUniformPattern.chest_material(_colors.uniform[side] as Dictionary, _colors.primary[side] as Color, _colors.secondary[side] as Color)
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
			node.setup(_colors.primary[item.side] as Color, _colors.secondary[item.side] as Color, _colors.number[item.side] as Color, _patterns.get(item.side) as Material)
			players.append(node)
		players[index].show_state(item, frame.simulation_elapsed)
	ball.position = MatchPitchSpace.to_world(frame.ball.x, frame.ball.y, maxf(frame.ball.z, MatchPitchSpace.BALL_RADIUS))
	ball_shadow.position = MatchPitchSpace.to_world(frame.ball.x, frame.ball.y, 1.4)
	if frame.paused or frame.phase != "PLAYING":
		follow.blend_focal(minf(dt, 0.1), frame.speed)
	else:
		follow.update(minf(dt, 0.1), Vector2(frame.ball.x, frame.ball.y), frame.speed)
	referee.show_state(frame)
	crowd.update_time(frame.simulation_elapsed)
	follow.apply(camera)
