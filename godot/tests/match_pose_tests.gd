# {
#   責務: [match_pose_tests: 選手の姿勢の計算が、Pythonのdraw_playerとdraw_horizontal_playerが投影に渡した点と一致するかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [一致の許容差は試合座標で0.02（3D換算で0.0002）です。ノードの配置、退場・一時停止・非有限の入力などの検査は match_view_tests.gd にあります。速さの計測は行いません]
# }
extends SceneTree

const TOLERANCE: float = 0.02

var _assertions: int = 0
var _failures: int = 0
# 地面の高さを確かめる選手ノード（ツリーへ入れず、姿勢の反映だけを使う）。
var _node: MatchPlayerNode


# {
#   責務: [_initialize: 検査本体を遅延呼出しへ登録します]
#   処理: [1: SceneTree初期化後に_runを実行する]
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
#   責務: [_run: fixtureを読み、全入力の姿勢をPython参照値と照合して結果を出力します]
#   処理: [1: 引数とfixtureを読む; 2: 入力ごとに姿勢を再生して照合する; 3: 件数を出して終了コードを決める]
#   引数: []
#   戻り値: [void: 失敗があれば終了コード1、引数が不正なら2]
# }
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != "--fixture":
		quit(2)
		return
	var parsed: Dictionary = StrictJsonReader.read_file(args[1])
	_expect((parsed["error"] as String).is_empty(), "fixture reads: " + str(parsed["error"]))
	if _failures == 0:
		var cases: Array = ((parsed["data"] as Dictionary)["pose"] as Dictionary)["cases"] as Array
		_expect(cases.size() >= 70, "the fixture has the full set of cases")
		_node = MatchPlayerNode.new()
		_node.setup(Color.WHITE, Color.BLACK, Color.WHITE)
		for index: int in cases.size():
			_replay(cases[index] as Dictionary, index)
		_node.free()
	print("KADOCALCIO_MATCH_POSE_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_replay: 1入力の選手を作り、姿勢の点をPython参照値と照合します]
#   処理: [1: 入力から選手の読み取り値を作る; 2: 水平か直立かを照合する; 3: 点の数と、点ごとの位置を照合する]
#   引数: [item: Python参照の1入力; index: 入力の番号（診断名に使う）]
#   戻り値: [void]
# }
func _replay(item: Dictionary, index: int) -> void:
	var player: MatchFramePlayer = _player(item)
	var pose: Dictionary = MatchPlayerPose.compute(player, (item["elapsed"] as float))
	var label: String = "case %d (%s)" % [index, str(item["identity"])]
	_expect((pose["horizontal"] as bool) == (item["horizontal"] as bool), label + " horizontal flag")
	var expected: Dictionary = item["points"] as Dictionary
	var points: Dictionary = pose["points"] as Dictionary
	_expect(points.size() == expected.size(), label + " point count %d != %d" % [points.size(), expected.size()])
	_check_ground(player, (item["elapsed"] as float), label)
	for key: String in expected:
		if not points.has(key):
			_expect(false, label + " missing " + key)
			continue
		_near(points[key] as Vector3, expected[key] as Array, label + " " + key)


# {
#   責務: [_check_ground: 選手ノードの手足・胴の箱が、どれも地面より下に出ていないかを確かめます]
#   処理: [1: ノードへ姿勢を反映する; 2: 見えている箱ごとに、3辺の全長から最も低い角の高さを求める; 3: 0より下なら失敗にする]
#   引数: [player: 選手の読み取り値; elapsed: 試合の演算経過秒; label: 診断名]
#   戻り値: [void]
# }
func _check_ground(player: MatchFramePlayer, elapsed: float, label: String) -> void:
	_node.show_state(player, elapsed)
	var parts: Array[MeshInstance3D] = [_node.torso, _node.legs[0], _node.legs[1], _node.arms[0], _node.arms[1]]
	if _node.trail.visible:
		parts.append(_node.trail)
	for part: MeshInstance3D in parts:
		var basis: Basis = part.transform.basis
		var lowest: float = part.transform.origin.y - (absf(basis.x.y) + absf(basis.y.y) + absf(basis.z.y)) * 0.5
		_expect(lowest >= -0.00001, "%s: a part dips below the ground by %f" % [label, -lowest])


# {
#   責務: [_player: 参照の入力から、試合の読み取り値の選手を作ります]
#   処理: [1: 位置（x, y, 高さ）と攻撃方向・背番号を置く; 2: 速度・キック・ヘディング・転倒・脱力・スライド・弾き飛ばしの値を置く]
#   引数: [item: Python参照の1入力]
#   戻り値: [MatchFramePlayer: 読み取り値の選手]
# }
func _player(item: Dictionary) -> MatchFramePlayer:
	var player: MatchFramePlayer = MatchFramePlayer.new()
	var pos: Array = item["pos"] as Array
	player.position = Vector3((pos[0] as float), (pos[1] as float), (item["z"] as float))
	player.number = int(item["number"] as float)
	player.direction = int(item["direction"] as float)
	player.velocity = _vector2(item["velocity"] as Array)
	player.kick_progress = (item["kick"] as float)
	player.heading_motion = item["heading"] as String
	player.heading_timer = (item["heading_timer"] as float)
	player.heading_direction = _vector2(item["heading_direction"] as Array)
	player.fallen_timer = (item["fallen_timer"] as float)
	player.relax_timer = (item["relax_timer"] as float)
	player.slide_timer = (item["slide_timer"] as float)
	player.slide_direction = _vector2(item["slide_direction"] as Array)
	player.knockback_timer = (item["knockback_timer"] as float)
	player.knockback_velocity = _vector2(item["knockback_velocity"] as Array)
	return player


# {
#   責務: [_vector2: 2つの数の配列を平面のベクトルにします]
#   処理: [1: 先頭2要素を実数にする]
#   引数: [values: 2要素の配列]
#   戻り値: [Vector2: ベクトル]
# }
func _vector2(values: Array) -> Vector2:
	return Vector2((values[0] as float), (values[1] as float))


# {
#   責務: [_near: 点が参照値と許容差内で一致するかを記録します]
#   処理: [1: 3成分それぞれの差を許容差と比べる]
#   引数: [actual: Godotの点; expected: 参照の[x, y, 高さ]; label: 診断名]
#   戻り値: [void]
# }
func _near(actual: Vector3, expected: Array, label: String) -> void:
	var want: Vector3 = Vector3((expected[0] as float), (expected[1] as float), (expected[2] as float))
	var ok: bool = absf(actual.x - want.x) <= TOLERANCE and absf(actual.y - want.y) <= TOLERANCE and absf(actual.z - want.z) <= TOLERANCE
	_expect(ok, "%s: %s != %s" % [label, actual, want])
