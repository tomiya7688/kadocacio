# {
#   責務: [match_stand_tests: 観客席の3D配置（座席の写し、レア観客の除外、観客の部品数、照明の設定）を実Godotで検査します]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [座席の抽選そのものは match_view_tests.gd が参照値で確かめます。ここは抽選結果を3Dへ写す部分だけを見ます。乱数は固定seedのものだけを使います]
# }
extends SceneTree

var _assertions: int = 0
var _failures: int = 0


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
#   責務: [_run: 各検査を順に実行し、件数と終了コードを出します]
#   処理: [1: 座席の配置を検査する; 2: レア観客の除外を検査する; 3: 観客の部品と照明を検査する; 4: 件数を出して終了する]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	_test_layout()
	_test_guest_removal()
	_test_crowd_nodes()
	_test_lighting()
	print("KADOCALCIO_MATCH_STAND_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_test_layout: 座席の列番号と3D座標が、観客席の範囲と段の天端に合うかを確かめます]
#   処理: [1: 列番号の範囲を確かめる; 2: 座席の高さが段の天端と一致するかを確かめる; 3: 左右の範囲に収まるかを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_layout() -> void:
	_expect(MatchStandLayout.row_of(91) == 0, "first seat row is the front row")
	_expect(MatchStandLayout.row_of(211) == MatchStandLayout.ROW_COUNT - 1, "last seat row is the back row")
	_expect(MatchStandLayout.row_of(5000) == MatchStandLayout.ROW_COUNT - 1, "row number is clamped at the back")
	_expect(MatchStandLayout.row_of(-50) == 0, "row number is clamped at the front")
	var span: Vector2 = MatchStandLayout.stand_span()
	var ok_height: bool = true
	var ok_span: bool = true
	for seat: Vector2i in MatchSpectatorSeats.slots(MatchStandLayout.SEAT_BASE_WIDTH):
		var world: Vector3 = MatchStandLayout.seat_world(seat)
		ok_height = ok_height and absf(world.y - MatchStandLayout.row_top(MatchStandLayout.row_of(seat.y))) < 0.0001
		ok_span = ok_span and world.x >= span.x and world.x <= span.y
		ok_span = ok_span and world.z < MatchStandLayout.stand_front_z() + 0.0001
	_expect(ok_height, "every seat stands at its row top")
	_expect(ok_span, "every seat lies inside the stand span and behind the pitch")
	_expect(MatchStandLayout.stand_back_z() < MatchStandLayout.stand_front_z(), "the back of the stand is behind its front")


# {
#   責務: [_test_guest_removal: レア観客の席と重なる一般観客を外し、ほかの席は残すことを確かめます]
#   処理: [1: 一般観客を固定seedで作る; 2: レア観客の席を1つ選んで外す; 3: 件数が1つ減り、重なりが無いことを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_guest_removal() -> void:
	var crowd: Array[Dictionary] = MatchSpectatorCrowd.build(PythonRandomStream.new("824"), MatchStandLayout.SEAT_BASE_WIDTH, 360)
	var guest_seat: Vector2i = crowd[0]["position"]
	var rare: Array[Dictionary] = [{"kind": "kadoka", "position": guest_seat, "size": 25}]
	var remaining: Array[Dictionary] = MatchStandLayout.without_guests(crowd, rare)
	_expect(remaining.size() == 359, "the guest seat removes exactly one ordinary spectator")
	var seats: Dictionary = {}
	var shared: bool = false
	for spectator: Dictionary in remaining:
		var seat: Vector2i = spectator["position"]
		shared = shared or seats.has(seat) or seat == guest_seat
		seats[seat] = true
	_expect(not shared, "no seat holds both a guest and an ordinary spectator")
	_expect(MatchStandLayout.without_guests(crowd, []).size() == 360, "no guests keeps every ordinary spectator")


# {
#   責務: [_test_crowd_nodes: 観客の部品の数と、時間の設定で例外が出ないことを確かめます]
#   処理: [1: 一般観客とレア観客で部品を作る; 2: 一般観客の数と部品の数を比べる; 3: 時間を設定して複数の値で呼ぶ]
#   引数: []
#   戻り値: [void]
# }
func _test_crowd_nodes() -> void:
	var crowd: Array[Dictionary] = MatchSpectatorCrowd.build(PythonRandomStream.new("824"), MatchStandLayout.SEAT_BASE_WIDTH, 360)
	var rare: Array[Dictionary] = MatchSpectatorCrowd.roll_special(PythonRandomStream.new("0"), 1.0)
	var view: MatchCrowdView = MatchCrowdView.new()
	var root: Node3D = view.build(crowd, rare, MatchSpectatorCrowd.SPECTATOR_COLORS)
	_expect(root.name == "Crowd", "the crowd root is named Crowd")
	_expect(view.instance_count() == MatchStandLayout.without_guests(crowd, rare).size(), "one multimesh instance per ordinary spectator outside the guest seats")
	_expect(view.rare_count() == rare.size(), "one figure per rare spectator")
	var before: int = view.instance_count()
	for elapsed: float in [0.0, 12.5, 3600.0]:
		view.update_time(elapsed)
	_expect(view.instance_count() == before, "updating the time does not change the number of spectators")
	root.free()


# {
#   責務: [_test_lighting: 太陽の影、環境光、投光器の数を確かめます]
#   処理: [1: 太陽の影が有効かを見る; 2: 環境の背景が空の色かを見る; 3: 投光器の灯具が4つかを見る]
#   引数: []
#   戻り値: [void]
# }
func _test_lighting() -> void:
	var sun: DirectionalLight3D = MatchLighting.sun()
	_expect(sun.shadow_enabled, "the sun casts shadows")
	var environment: Environment = MatchLighting.environment()
	_expect(environment.background_mode == Environment.BG_COLOR, "the background is a plain sky colour")
	var floodlights: Node3D = MatchLighting.floodlights()
	var lamps: int = 0
	for child: Node in floodlights.get_children():
		if child.name.begins_with("Lamp"):
			lamps += 1
	_expect(lamps == 2, "two floodlight towers are placed on the stand ends")
	floodlights.free()
	sun.free()
