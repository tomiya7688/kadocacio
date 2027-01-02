# {
#   責務: [match_visual_tests: 審判の3D部品・胸の模様・レア観客の画像・スタンドの描画呼出しと、描画が試合の状態を変えないことを実Godotで検査します]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [試合の演算は変えません。試合は固定の種で作り、描画は読み取り値だけを渡します。画像は MigrationPaths.data_root() の assets/ を読みます]
# }
extends SceneTree

const HOME_RED_COLOR: Color = Color8(222, 68, 66)
const AWAY_BLUE_COLOR: Color = Color8(66, 132, 213)
const PATTERN_TOKENS: Array = ["P", "S", "#112233", "#ABCDEF", "P", "S"]

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 検査本体を遅延呼出しへ登録します]
#   処理: [1: SceneTreeの初期化後に_runを実行する]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_expect: 条件を1件の検査として記録します]
#   処理: [1: 検査数を増やす; 2: 偽なら失敗数を増やし、診断名を出す]
#   引数: [ok: 条件が成り立つか; label: 診断名]
#   戻り値: [void]
# }
func _expect(ok: bool, label: String) -> void:
	_assertions += 1
	if not ok:
		_failures += 1
		push_error(label)


# {
#   責務: [_run: 各検査を順に実行し、件数と終了コードを出します]
#   処理: [1: 審判を検査する; 2: 審判の歩きを検査する; 3: 胸の模様の画素を検査する; 4: 模様の共有と単色を検査する; 5: レア観客の画像を検査する; 6: スタンドの部品数を検査する; 7: 描画が試合の状態を変えないことを検査する; 8: 頭の部品を1つにまとめたことを検査する; 9: 件数を出して終了する]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	_test_referee_position_and_card()
	_test_referee_walk()
	_test_pattern_pixels()
	_test_pattern_sharing()
	_test_horizontal_pattern()
	_test_limb_patterns()
	_test_limb_uv_and_winding()
	_test_referee_matches_player_body()
	_test_head_batch()
	_test_rare_pictures()
	_test_front_seats_of_pictures()
	_test_stand_batch()
	_test_drawing_keeps_state()
	print("KADOCALCIO_MATCH_VISUAL_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_frame: 審判の検査に使う読み取り値を作ります]
#   処理: [1: 審判の欄だけを設定した MatchFrame を作る]
#   引数: [referee: 審判の試合座標; active: 提示中か; card: カードの種類; walking: 歩いているか; elapsed: 試合の経過秒]
#   戻り値: [MatchFrame: 読み取り値]
# }
func _frame(referee: Vector2, active: bool, card: String, walking: bool, elapsed: float) -> MatchFrame:
	var frame: MatchFrame = MatchFrame.new()
	frame.referee = referee
	frame.referee_active = active
	frame.referee_card = card
	frame.referee_walking = walking
	frame.simulation_elapsed = elapsed
	return frame


# {
#   責務: [_test_referee_position_and_card: 審判の位置・色・カードの表示条件と色を確かめます]
#   処理: [1: 位置を試合座標から3Dへ写す; 2: 提示中でない時と種類が空の時は隠す; 3: 黄と赤で色を変える; 4: 胴の色が両チームの色と違うことを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_referee_position_and_card() -> void:
	var node: MatchRefereeNode = MatchRefereeNode.new()
	get_root().add_child(node)
	node.setup()
	node.show_state(_frame(Vector2(300.0, 200.0), false, "", false, 0.0))
	_expect(node.position.is_equal_approx(MatchPitchSpace.to_world(300.0, 200.0, 0.0)), "referee stands at the match position")
	_expect(not node.card.visible, "no card is shown when the referee is not showing one")
	node.show_state(_frame(Vector2(300.0, 200.0), true, "RED", false, 0.0))
	_expect(node.card.visible and node.card_color() == MatchRefereeNode.CARD_RED, "a red card is shown in red")
	_expect(node.card.position.is_equal_approx(Vector3(0.0, MatchRefereeNode.CARD_HEIGHT * MatchPitchSpace.UNIT, 0.0)), "the card is held above the head")
	node.show_state(_frame(Vector2(300.0, 200.0), true, "YELLOW", false, 0.0))
	_expect(node.card.visible and node.card_color() == MatchRefereeNode.CARD_YELLOW, "a yellow card is shown in yellow")
	node.show_state(_frame(Vector2(300.0, 200.0), false, "RED", false, 0.0))
	_expect(not node.card.visible, "a card is hidden after the showing time ends")
	node.show_state(_frame(Vector2(300.0, 200.0), true, "", false, 0.0))
	_expect(not node.card.visible, "an active referee without a card shows no card")
	_expect(MatchRefereeNode.SHIRT != HOME_RED_COLOR and MatchRefereeNode.SHIRT != AWAY_BLUE_COLOR, "the referee shirt differs from both default team colours")
	_expect(MatchRefereeNode.CARD_RED != MatchRefereeNode.CARD_YELLOW, "the red and yellow cards differ")
	node.free()


# {
#   責務: [_test_referee_walk: 歩いている時だけ脚が位相で動き、止まっている時は動かないことを確かめます]
#   処理: [1: 止まっている時は位相を変えても脚の位置が同じ; 2: 歩いている時は位相で脚の位置が変わる]
#   引数: []
#   戻り値: [void]
# }
func _test_referee_walk() -> void:
	var node: MatchRefereeNode = MatchRefereeNode.new()
	get_root().add_child(node)
	node.setup()
	node.show_state(_frame(Vector2.ZERO, false, "", false, 0.0))
	var still: Vector3 = node.legs[0].transform.origin
	node.show_state(_frame(Vector2.ZERO, false, "", false, 0.4))
	_expect(node.legs[0].transform.origin.is_equal_approx(still), "a standing referee does not move the legs")
	node.show_state(_frame(Vector2.ZERO, true, "", true, 0.0))
	var walk_a: Vector3 = node.legs[0].transform.origin
	node.show_state(_frame(Vector2.ZERO, true, "", true, 0.4))
	_expect(not node.legs[0].transform.origin.is_equal_approx(walk_a), "a walking referee swings the legs with the match time")
	_expect(not node.legs[0].transform.origin.is_equal_approx(node.legs[1].transform.origin), "the two legs are apart while walking")
	node.free()


# {
#   責務: [_uniform: 胸の画素を指定の行一覧にしたユニフォームを作ります]
#   処理: [1: 胸の6×6の行一覧を作る]
#   引数: [cells: 画素の文字の配列（6×6を行ごとに並べた1次元配列）]
#   戻り値: [Dictionary: ユニフォームの辞書]
# }
func _uniform(cells: Array) -> Dictionary:
	var rows: Array = []
	for y: int in 6:
		var row: Array = []
		for x: int in 6:
			row.append(cells[(y * 6 + x) % cells.size()])
		rows.append(row)
	return {"バージョン": 1, "パーツ": {"胸": rows}}


# {
#   責務: [_test_pattern_pixels: 胸の模様の画素が、データの文字を試合の色へ解いた値と一致することを確かめます]
#   処理: [1: 画像の大きさが6×6か確かめる; 2: 全画素を文字から解いた色と比べる; 3: 全部Pの模様は材質を作らない（単色と同じ）; 4: 空のデータも材質を作らない]
#   引数: []
#   戻り値: [void]
# }
func _test_pattern_pixels() -> void:
	var primary: Color = Color8(200, 20, 30)
	var secondary: Color = Color8(10, 20, 200)
	var uniform: Dictionary = _uniform(PATTERN_TOKENS)
	var image: Image = MatchUniformPattern.chest_image(uniform, primary, secondary)
	_expect(image != null and image.get_width() == 6 and image.get_height() == 6, "the chest pattern is a 6 by 6 image")
	var matches: bool = image != null
	for y: int in 6:
		for x: int in 6:
			var token: String = str(PATTERN_TOKENS[(y * 6 + x) % PATTERN_TOKENS.size()])
			var expected: Color = MatchUniformPattern.resolve_color(token, primary, secondary)
			matches = matches and image != null and image.get_pixel(x, y).is_equal_approx(expected)
	_expect(matches, "every pixel matches its cell colour")
	_expect(MatchUniformPattern.resolve_color("S", primary, secondary) == secondary, "S is the secondary colour")
	_expect(MatchUniformPattern.resolve_color("#112233", primary, secondary).is_equal_approx(Color.html("#112233")), "a hex cell is a fixed colour")
	var material: StandardMaterial3D = MatchUniformPattern.chest_material(uniform, primary, secondary)
	_expect(material != null and material.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST, "the pattern uses the nearest filter")
	_expect(material != null and material.albedo_texture != null and material.albedo_texture.get_width() == 6, "the pattern material holds the 6 by 6 texture")
	var all_primary: Dictionary = _uniform(["P"])
	_expect(MatchUniformPattern.chest_material(all_primary, primary, secondary) == null, "an all-P pattern is the plain colour and makes no material")
	_expect(MatchUniformPattern.chest_material({}, primary, secondary) == null, "a team without uniform data makes no material")


# {
#   責務: [_test_pattern_sharing: 同じチームの選手が1枚の材質を共有し、模様が無いチームは単色のままになることを確かめます]
#   処理: [1: 模様のあるHOMEと無いAWAYの選手で試合の場面を作る; 2: HOMEの選手の材質が同じ物か確かめる; 3: AWAYの選手に模様の板が無いことを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_pattern_sharing() -> void:
	var home: Dictionary = {"primary": [222, 68, 66], "secondary": [101, 25, 39], "uniform_data": _uniform(PATTERN_TOKENS)}
	var away: Dictionary = {"primary": [66, 132, 213], "secondary": [27, 61, 115], "uniform_data": {}}
	var colors: MatchTeamColors = MatchTeamColors.from_choices(home, away)
	var stage: MatchStage = MatchStage.new()
	get_root().add_child(stage)
	stage.setup(colors)
	var frame: MatchFrame = MatchFrame.new()
	for index: int in 3:
		var player: MatchFramePlayer = MatchFramePlayer.new()
		player.side = "HOME" if index < 2 else "AWAY"
		player.number = index + 1
		player.position = Vector3(float(index) * 50.0, 0.0, 0.0)
		frame.players.append(player)
	stage.show_frame(frame, 0.016)
	var first: MatchPlayerNode = stage.players[0]
	var second: MatchPlayerNode = stage.players[1]
	_expect(first.pattern_front != null and first.pattern_back != null, "a patterned team gets a front and a back pattern plate")
	_expect(first.pattern_front.material_override == second.pattern_front.material_override, "players of one team share one pattern material")
	_expect(first.pattern_front.material_override == first.pattern_back.material_override, "the front and back plates share the material")
	_expect(stage.players[2].pattern_front == null, "a team without a pattern keeps the plain colour")
	_expect(first.arms[0].material_override == second.arms[0].material_override and first.legs[1].material_override == second.legs[1].material_override, "players of one team share the limb materials too")
	_expect(first.arms[0].mesh == second.arms[0].mesh, "players share the limb mesh")
	stage.free()


# {
#   責務: [_test_horizontal_pattern: 水平姿勢の胴にも胸の模様が直立と同じ材質で貼られ、肩の側が上の行になることを確かめます]
#   処理: [1: 滑る選手と直立の選手を表示する; 2: 水平の胴の前後の板が見え、直立と同じ材質か確かめる; 3: 板の上向きが肩の向きと一致するか確かめる; 4: 上の面が空を向き、右の向きが見る人の左右の規則に合うか確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_horizontal_pattern() -> void:
	var home: Dictionary = {"primary": [222, 68, 66], "secondary": [101, 25, 39], "uniform_data": _uniform(PATTERN_TOKENS)}
	var away: Dictionary = {"primary": [66, 132, 213], "secondary": [27, 61, 115], "uniform_data": {}}
	var stage: MatchStage = MatchStage.new()
	get_root().add_child(stage)
	stage.setup(MatchTeamColors.from_choices(home, away))
	var frame: MatchFrame = MatchFrame.new()
	var sliding: MatchFramePlayer = MatchFramePlayer.new()
	sliding.side = "HOME"
	sliding.number = 7
	sliding.slide_timer = 1.0
	sliding.slide_direction = Vector2(1.0, 0.0)
	frame.players.append(sliding)
	var standing: MatchFramePlayer = MatchFramePlayer.new()
	standing.side = "HOME"
	standing.number = 8
	standing.position = Vector3(50.0, 0.0, 0.0)
	frame.players.append(standing)
	stage.show_frame(frame, 0.016)
	var node: MatchPlayerNode = stage.players[0]
	var upright: MatchPlayerNode = stage.players[1]
	var front: MeshInstance3D = node.pattern_front
	var back: MeshInstance3D = node.pattern_back
	_expect(front.visible and back.visible, "a sliding torso shows both chest plates")
	_expect(front.material_override == upright.pattern_front.material_override and back.material_override == upright.pattern_back.material_override, "the horizontal torso shares the upright chest material")
	var points: Dictionary = MatchPlayerPose.compute(sliding, 0.016)["points"]
	var shoulder: Vector3 = ((points["shoulder_l"] as Vector3) + (points["shoulder_r"] as Vector3)) * 0.5
	var hip: Vector3 = ((points["hip_l"] as Vector3) + (points["hip_r"] as Vector3)) * 0.5
	var toward_shoulder: Vector3 = Vector3(shoulder.x - hip.x, shoulder.z - hip.z, shoulder.y - hip.y).normalized()
	var up: Vector3 = front.transform.basis.y.normalized()
	_expect(up.dot(toward_shoulder) > 0.99, "the top row of the horizontal chest points to the shoulders")
	var normal: Vector3 = front.transform.basis.z.normalized()
	_expect(normal.y > 0.9 and back.transform.basis.z.normalized().y < -0.9, "the front plate faces the sky and the back plate faces the ground (the slant from the raised shoulders is allowed)")
	_expect(front.transform.basis.x.normalized().is_equal_approx(up.cross(normal)), "the horizontal chest keeps the viewer-left rule")
	_expect(absf(upright.pattern_front.transform.basis.z.normalized().y) < 0.01, "a standing torso keeps its plates on the body front and back")
	stage.free()


# {
#   責務: [_test_rare_pictures: レア観客の画像を読み、無い時は箱の人形になり、縦横比が保たれることを確かめます]
#   処理: [1: 画像の読込と切り出し（縦横比を元の透過の範囲と比べる）; 2: 画像が無いパスは null; 3: 画像ありは板、無しは箱の人形で作る]
#   引数: []
#   戻り値: [void]
# }
func _test_rare_pictures() -> void:
	var textures: Dictionary = MatchRareSprites.load_all(MigrationPaths.data_root())
	_expect(textures.has("kadoka") and textures.has("maru"), "both rare spectator pictures load from assets")
	var maru: Texture2D = textures.get("maru") as Texture2D
	if maru != null:
		var source: Image = Image.load_from_file(MigrationPaths.data_root().path_join("assets/maru_supporter_hachimaki.png"))
		var used: Rect2i = source.get_used_rect()
		var source_ratio: float = float(used.size.x) / float(used.size.y)
		var texture_ratio: float = float(maru.get_width()) / float(maru.get_height())
		_expect(absf(source_ratio - texture_ratio) < 0.0001, "the picture keeps its aspect ratio")
		_expect(maru.get_image().detect_alpha() != Image.ALPHA_NONE, "the picture keeps its transparency")
	_expect(MatchRareSprites.load_texture("no-such-folder/none.png") == null, "a missing picture gives no texture")
	var crowd: Array[Dictionary] = MatchSpectatorCrowd.build(PythonRandomStream.new("824"), MatchStandLayout.SEAT_BASE_WIDTH, 360)
	var rare: Array[Dictionary] = MatchSpectatorCrowd.roll_special(PythonRandomStream.new("0"), 1.0)
	var with_pictures: MatchCrowdView = MatchCrowdView.new()
	var root_with: Node3D = with_pictures.build(crowd, rare, MatchSpectatorCrowd.SPECTATOR_COLORS, textures)
	_expect(_count_sprites(root_with) == rare.size(), "each rare spectator is a picture when the pictures load")
	var without: MatchCrowdView = MatchCrowdView.new()
	var root_without: Node3D = without.build(crowd, rare, MatchSpectatorCrowd.SPECTATOR_COLORS, {})
	_expect(_count_sprites(root_without) == 0, "no picture is used when the pictures are missing")
	var figure: Node = root_without.get_node("RareSpectators").get_child(0)
	_expect(figure.get_node_or_null("Body") != null, "a missing picture falls back to the box figure")
	root_with.free()
	root_without.free()


# {
#   責務: [_count_sprites: 部品の中の板（Sprite3D）の数を数えます]
#   処理: [1: 子を再帰的に調べ、Sprite3Dの数を足す]
#   引数: [node: 数える親]
#   戻り値: [int: 板の数]
# }
func _count_sprites(node: Node) -> int:
	var count: int = 1 if node is Sprite3D else 0
	for child: Node in node.get_children():
		count += _count_sprites(child)
	return count


# {
#   責務: [_test_stand_batch: スタンドが1つの描画部品にまとめられ、面の向きが法線と揃うことを確かめます]
#   処理: [1: 箱を1つ作り、12の三角形になるか確かめる; 2: 三角形の表裏（面の向き）を法線と比べる; 3: スタンド全体の描画部品が1つか確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_stand_batch() -> void:
	var batch: MatchBoxBatch = MatchBoxBatch.new()
	batch.add_box(Vector3.ONE, Vector3.ZERO, Color.WHITE)
	_expect(batch.triangle_count() == 12, "a box is twelve triangles")
	var mesh: MeshInstance3D = batch.build("Check")
	var arrays: Array = (mesh.mesh as ArrayMesh).surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var facing: bool = true
	for index: int in range(0, vertices.size(), 3):
		var turn: Vector3 = (vertices[index + 1] - vertices[index]).cross(vertices[index + 2] - vertices[index])
		facing = facing and turn.dot(normals[index]) < 0.0
	_expect(facing, "each triangle faces the same way as its normal")
	mesh.free()
	var stands: Node3D = MatchStandBuilder.build()
	var parts: int = 0
	for child: Node in stands.get_children():
		if child is MeshInstance3D:
			parts += 1
	_expect(stands.get_child_count() == 1 and parts == 1, "the stands are one draw part")
	stands.free()


# {
#   責務: [_test_drawing_keeps_state: 試合を進めた後に描画を何度呼んでも、試合の観測値と読み取り値が変わらないことを確かめます]
#   処理: [1: 固定の種で試合を作り、少し進める; 2: 描画の前の観測値を取る; 3: 描画を複数回呼ぶ; 4: 観測値が同じか比べる]
#   引数: []
#   戻り値: [void]
# }
func _test_drawing_keeps_state() -> void:
	var teams: Array[TeamDefinition] = TeamJsonRepository.new().discover(PackedStringArray([ProjectSettings.globalize_path("res://../teams").simplify_path()])).teams
	if teams.size() < 2:
		_expect(false, "at least two teams load for the drawing check")
		return
	var session: MatchViewSession = MatchViewSession.create(teams[0], teams[1], "NEUTRAL", "424242")
	_expect(session.error.is_empty(), "the fixed-seed match starts")
	var playback: MatchPlayback = MatchPlayback.new(session.kernel)
	playback.time_budget_usec = 0
	for index: int in 40:
		playback.advance(0.05)
	var before: String = JSON.stringify(session.kernel.observe())
	var stage: MatchStage = MatchStage.new()
	get_root().add_child(stage)
	stage.setup(MatchTeamColors.from_choices(session.home_choice, session.away_choice))
	for index: int in 10:
		var frame: MatchFrame = MatchFrameReader.read(session.kernel)
		stage.show_frame(frame, 0.05)
		MatchFrameReader.read_player_rows(session.kernel)
	_expect(JSON.stringify(session.kernel.observe()) == before, "drawing leaves the match observation unchanged")
	stage.free()


# {
#   責務: [_part_uniform: 指定の部位だけを持つユニフォームの辞書を作ります]
#   処理: [1: 部位の幅と高さの行を作り、文字を順に並べる; 2: パーツの辞書に入れる]
#   引数: [part: 部位の名前; width: 幅; height: 高さ; cells: 画素の文字の配列（行ごとに並べた1次元配列）]
#   戻り値: [Dictionary: ユニフォームの辞書]
# }
func _part_uniform(part: String, width: int, height: int, cells: Array) -> Dictionary:
	var rows: Array = []
	for y: int in height:
		var row: Array = []
		for x: int in width:
			row.append(cells[(y * width + x) % cells.size()])
		rows.append(row)
	return {"バージョン": 1, "パーツ": {part: rows}}


# {
#   責務: [_test_limb_patterns: 腕と脚の模様が、データの文字を試合の色へ解いた画素と一致し、データが無い部位は材質を作らないことを確かめます]
#   処理: [1: 左腕の3×5の画素を、文字から解いた色と比べる; 2: 全部同じ文字の脚は単色の材質にする; 3: データの無い部位は材質を作らない]
#   引数: []
#   戻り値: [void]
# }
func _test_limb_patterns() -> void:
	var primary: Color = Color8(200, 20, 30)
	var secondary: Color = Color8(10, 20, 200)
	var arm_cells: Array = ["P", "S", "#112233", "#ABCDEF", "P", "S", "S", "P", "#112233", "P", "#ABCDEF", "S", "P", "S", "P"]
	var uniform: Dictionary = _part_uniform("左腕", 3, 5, arm_cells)
	var material: StandardMaterial3D = MatchUniformPattern.part_material(uniform, "左腕", primary, secondary)
	_expect(material != null and material.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST, "the arm pattern uses the nearest filter")
	var image: Image = material.albedo_texture.get_image() if material != null and material.albedo_texture != null else null
	_expect(image != null and image.get_width() == 3 and image.get_height() == 5, "the arm pattern is a 3 by 5 image")
	var matches: bool = image != null
	for y: int in 5:
		for x: int in 3:
			var token: String = str(arm_cells[y * 3 + x])
			matches = matches and image != null and image.get_pixel(x, y).is_equal_approx(MatchUniformPattern.resolve_color(token, primary, secondary))
	_expect(matches, "every arm pixel matches its cell colour")
	var solid_uniform: Dictionary = _part_uniform("右脚", 3, 5, ["S"])
	var solid: StandardMaterial3D = MatchUniformPattern.part_material(solid_uniform, "右脚", primary, secondary)
	_expect(solid != null and solid.texture_filter != BaseMaterial3D.TEXTURE_FILTER_NEAREST and solid.albedo_texture == null, "a leg of one colour is a plain material")
	_expect(solid != null and solid.albedo_color.is_equal_approx(secondary), "a plain leg takes the secondary colour for S")
	_expect(MatchUniformPattern.part_material(uniform, "右腕", primary, secondary) == null, "a part without data makes no material")
	_expect(MatchUniformPattern.part_materials({}, primary, secondary).is_empty(), "a team without uniform data makes no part materials")
	var parts: Dictionary = MatchUniformPattern.part_materials(uniform, primary, secondary)
	_expect(parts.has("左腕") and not parts.has("右腕") and not parts.has("胸"), "part_materials lists only the parts with data")


# {
#   責務: [_test_limb_uv_and_winding: 腕・脚の箱の模様の向きと、面の巻きが正しいことを確かめます]
#   処理: [1: 長さ方向の端（付け根と先）が縦の0と1に当たることを確かめる; 2: 各側面で、見る人から左が横の0側になることを確かめる; 3: 全三角形が外から見て表になる巻きか確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_limb_uv_and_winding() -> void:
	var root_uv: Vector2 = MatchLimbMesh.uv_for(Vector3(0.0, 0.5, -0.5), Vector3.UP)
	var tip_uv: Vector2 = MatchLimbMesh.uv_for(Vector3(0.0, 0.5, 0.5), Vector3.UP)
	_expect(absf(root_uv.y) < 0.0001 and absf(tip_uv.y - 1.0) < 0.0001, "the root of a limb is the top row and the tip the bottom")
	var sides: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN]
	for normal: Vector3 in sides:
		var corners: Array[Vector3] = []
		var tangent: Vector3 = Vector3.UP if absf(normal.y) < 0.5 else Vector3.RIGHT
		for across: float in [-0.5, 0.5]:
			for along: float in [-0.5, 0.5]:
				corners.append(normal * 0.5 + tangent * across + Vector3.BACK * along)
		var low: Vector3 = corners[0]
		var high: Vector3 = corners[0]
		for corner: Vector3 in corners:
			if MatchLimbMesh.uv_for(corner, normal).x < MatchLimbMesh.uv_for(low, normal).x:
				low = corner
			if MatchLimbMesh.uv_for(corner, normal).x > MatchLimbMesh.uv_for(high, normal).x:
				high = corner
		# 見る人の左は、外向きの面から見て（Z×面の向き）の方向です。その側が横の0になります。
		var left: Vector3 = Vector3.BACK.cross(normal)
		_expect((low - high).dot(left) > 0.0, "the side of a limb reads from the viewer's left at column 0")
	var mesh: ArrayMesh = MatchLimbMesh.unit()
	var arrays: Array = mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	_expect(vertices.size() == 36, "the limb box is six faces of two triangles")
	var facing: bool = true
	for index: int in range(0, vertices.size(), 3):
		var cross: Vector3 = (vertices[index + 1] - vertices[index]).cross(vertices[index + 2] - vertices[index])
		facing = facing and cross.dot(normals[index]) < 0.0
	_expect(facing, "every triangle of the limb faces outward (front side)")
	_expect(MatchLimbMesh.unit() == mesh, "the limb mesh is made once and shared")


# {
#   責務: [_test_referee_matches_player_body: 審判の胴・腰・頭・脚の寸法が選手と同じで、選手より大きく見えないことを確かめます]
#   処理: [1: 審判と立っている選手を同じ場面で作る; 2: 胴の幅・高さ・奥行き、頭の高さ、脚の太さを比べる]
#   引数: []
#   戻り値: [void]
# }
func _test_referee_matches_player_body() -> void:
	var referee: MatchRefereeNode = MatchRefereeNode.new()
	get_root().add_child(referee)
	referee.setup()
	referee.show_state(_frame(Vector2.ZERO, false, "", false, 0.0))
	var player: MatchPlayerNode = MatchPlayerNode.new()
	get_root().add_child(player)
	player.setup(Color8(200, 20, 30), Color8(10, 20, 200), Color.WHITE)
	var item: MatchFramePlayer = MatchFramePlayer.new()
	item.side = "HOME"
	item.number = 9
	player.show_state(item, 0.0)
	var referee_torso: Vector3 = referee.torso.transform.basis.get_scale()
	var player_torso: Vector3 = player.torso.transform.basis.get_scale()
	_expect(referee_torso.is_equal_approx(player_torso), "the referee torso has the player's width, height and depth")
	_expect(absf(referee.head.position.y - player.head.position.y) < 0.0001, "the referee head sits at the player's head height")
	_expect(absf(referee.legs[0].transform.basis.x.length() - player.legs[0].transform.basis.x.length()) < 0.0001, "the referee legs are as thick as the player's")
	_expect(absf(referee.arms[0].transform.basis.x.length() - player.arms[0].transform.basis.x.length()) < 0.0001, "the referee arms are as thick as the player's")
	referee.free()
	player.free()


# {
#   責務: [_test_head_batch: 選手と審判の頭が1つのメッシュの部品になり、面の数と共有を確かめます]
#   処理: [1: 審判と2人の選手を作って setup する; 2: 頭の子が MeshInstance3D 1つだけか見る; 3: 選手の頭は4箱（頂点48×3）、審判は2箱（頂点24×3）か見る; 4: 2人の選手の頭が同じ mesh リソースを共有するか見る; 5: 作った部品を解放する]
#   引数: []
#   戻り値: [void]
# }
func _test_head_batch() -> void:
	var referee: MatchRefereeNode = MatchRefereeNode.new()
	get_root().add_child(referee)
	referee.setup()
	var first: MatchPlayerNode = MatchPlayerNode.new()
	var second: MatchPlayerNode = MatchPlayerNode.new()
	get_root().add_child(first)
	get_root().add_child(second)
	first.setup(Color8(200, 20, 30), Color8(10, 20, 200), Color.WHITE)
	second.setup(Color8(20, 200, 30), Color8(10, 20, 200), Color.WHITE)
	_expect(first.head.get_child_count() == 1 and first.head.get_child(0) is MeshInstance3D, "the player head is one mesh part")
	_expect(referee.head.get_child_count() == 1 and referee.head.get_child(0) is MeshInstance3D, "the referee head is one mesh part")
	var player_mesh: MeshInstance3D = first.head.get_child(0) as MeshInstance3D
	var referee_mesh: MeshInstance3D = referee.head.get_child(0) as MeshInstance3D
	var second_mesh: MeshInstance3D = second.head.get_child(0) as MeshInstance3D
	# 三角形数は頂点数を3で割ったもの。箱1つは12三角形（36頂点）です。
	var player_vertices: int = (player_mesh.mesh as ArrayMesh).surface_get_array_len(0)
	var referee_vertices: int = (referee_mesh.mesh as ArrayMesh).surface_get_array_len(0)
	_expect(player_vertices == 4 * 12 * 3, "the player head is four boxes, 48 triangles")
	_expect(referee_vertices == 2 * 12 * 3, "the referee head is two boxes, 24 triangles")
	_expect(player_mesh.mesh == second_mesh.mesh, "two players with the same colours share one head mesh")
	referee.free()
	first.free()
	second.free()


# {
#   責務: [_test_front_seats_of_pictures: 画像のレア観客の手前の列で、画像の幅に入る一般観客だけを外し、それ以外と入力の観客の数は変えないことを確かめます]
#   処理: [1: 手前の同じ席・幅の中の席を外す; 2: 幅の外・奥の列・同じ列の席は残す; 3: 画像が無い時は何も外さない; 4: 入力の配列の件数は変わらない]
#   引数: []
#   戻り値: [void]
# }
func _test_front_seats_of_pictures() -> void:
	var span: int = MatchStandLayout._seats_for_metres(0.2)
	var crowd: Array[Dictionary] = [
		{"position": Vector2i(400, 188)},
		{"position": Vector2i(400 + span, 188)},
		{"position": Vector2i(400 + span + 1, 188)},
		{"position": Vector2i(400, 212)},
		{"position": Vector2i(400, 200)},
		{"position": Vector2i(400 + span + 1, 200)},
	]
	var pictured: Array[Dictionary] = [{"position": Vector2i(400, 200), "half_width": 0.2}]
	var kept: Array[Dictionary] = MatchStandLayout.without_front_of_pictures(crowd, pictured)
	var kept_seats: Array = []
	for spectator: Dictionary in kept:
		kept_seats.append(spectator["position"])
	_expect(not kept_seats.has(Vector2i(400, 188)), "the seat in front of a picture is left empty")
	_expect(not kept_seats.has(Vector2i(400 + span, 188)), "a seat at the edge of the picture in front is left empty")
	_expect(kept_seats.has(Vector2i(400 + span + 1, 188)), "a seat just outside the picture is kept")
	_expect(not kept_seats.has(Vector2i(400, 200)), "a seat in the picture's own row is left empty, since it stands in the same place")
	_expect(kept_seats.has(Vector2i(400, 212)), "a seat behind the picture is kept")
	_expect(kept_seats.has(Vector2i(400 + span + 1, 200)), "a seat in the same row just outside the picture is kept")
	_expect(MatchStandLayout.without_front_of_pictures(crowd, []).size() == crowd.size(), "no picture removes no seat")
	_expect(crowd.size() == 6, "the input list keeps its length")

