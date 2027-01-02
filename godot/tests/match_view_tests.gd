# {
#   責務: [match_view_tests: 3D観戦の進行・座標・HUD・画面遷移を、公開チームと実エンジンで検査します]
#   フィールド: [_assertionsと_failures: 検査の件数; _data_root: 検査用の隔離フォルダ; _full_match: 全試合の検査だけを行うか; _shot: 撮影先（空なら撮らない）; _app: 起動画面]
#   補足: [実行は -- --data-root <空の一時フォルダ> [--shot <出力先>] [--full-match]。--full-matchは固定の種の1試合を状態を書き換えず最後まで早送りする検査だけを行います（数分かかるため通常の検査には含めません）。teams/は読むだけで変更しません]
# }
extends SceneTree

const TEAM_FILES: Array[String] = ["kadoka_original_A/AOBA UNITED.json", "kadoka_original_A/京都パープルズ.json"]
const STEP_TARGET: int = 240

var _assertions: int = 0
var _failures: int = 0
var _data_root: String = ""
var _shot: String = ""
var _full_match: bool = false
var _app: KadocalcioBootstrap


# {
#   責務: [_initialize: 引数を読み、各検査を順に実行して終了します]
#   処理: [1: 隔離フォルダへ公開チームを写します; 2: 検査を実行します; 3: 完了の印を出します]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	_full_match = args.has("--full-match")
	for index: int in args.size() - 1:
		if args[index] == "--data-root":
			_data_root = args[index + 1]
		elif args[index] == "--shot":
			_shot = args[index + 1]
	if _data_root.is_empty() or not _prepare_teams():
		_expect(false, "data root with public teams is required")
		_finish()
		return
	OS.set_environment("KADOCALCIO_DATA_ROOT", _data_root)
	_run.call_deferred()


# {
#   責務: [_run: 検査を順に実行します]
#   処理: [1: 全試合モードならその検査だけを行います; 2: それ以外は画面なしの検査の後、起動画面で画面遷移を確かめます]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	if not _full_match:
		_test_determinism()
		_test_view_determinism()
		_test_pause()
		_test_space()
		_test_camera()
		_test_presentation()
		_test_owner_label()
		_test_pose()
		_test_spectator_seats()
		_test_spectator_crowd()
		_test_picture_occlusion()
	_app = (load("res://scenes/app/bootstrap.tscn") as PackedScene).instantiate() as KadocalcioBootstrap
	root.add_child(_app)
	await _settle()
	if _full_match:
		await _test_full_match()
	else:
		await _test_flow()
		await _test_render_quality()
	_app.queue_free()
	await _settle()
	_finish()


# {
#   責務: [_test_spectator_seats: Python版の座席範囲、順序、重複なしを確かめます]
#   処理: [1: 参照幅954での全11列と座席数を照合します; 2: 狭い幅で右端の境界を確かめます]
#   引数: []
#   戻り値: [void]
# }
func _test_spectator_seats() -> void:
	var seats: Array[Vector2i] = MatchSpectatorSeats.slots(954)
	_expect(seats.size() == 649, "reference stand has 649 seats")
	if seats.size() == 649:
		for row: int in 11:
			var start_x: int = 8 if row % 2 == 0 else 16
			for column: int in 59:
				var expected: Vector2i = Vector2i(start_x + column * 16, 91 + row * 12)
				_expect(seats[row * 59 + column] == expected, "reference stand seat %s" % expected)
	_expect(MatchSpectatorSeats.slots(15).is_empty(), "right boundary excludes x=8")
	_expect(MatchSpectatorSeats.slots(16).size() == 6, "only even rows fit at width 16")
	_expect(MatchSpectatorSeats.slots(23).size() == 6, "right boundary excludes x=16")
	_expect(MatchSpectatorSeats.slots(24).size() == 11, "odd rows fit at width 24")


# {
#   責務: [_test_spectator_crowd: Python版の観客生成とレア観客の抽選を、参照値の照合で確かめます]
#   処理: [1: 観客数と先頭末尾、チェックサムを照合します; 2: 個数の丸めと座席の重複なしを確かめます; 3: 乱数単体の消費順と続きの乱数を確かめます; 4: レア観客の抽選結果を照合します]
#   引数: []
#   戻り値: [void]
# }
func _test_spectator_crowd() -> void:
	var crowd: Array[Dictionary] = MatchSpectatorCrowd.build(PythonRandomStream.new("824"), 954, 360)
	_expect(crowd.size() == 360, "crowd seed 824 has 360 spectators")
	if crowd.size() == 360:
		_expect(_seat_text(crowd[0]) == "536,115,2", "crowd first spectator matches Python")
		_expect(_seat_text(crowd[1]) == "448,199,1", "crowd second spectator matches Python")
		_expect(_seat_text(crowd[2]) == "72,163,0", "crowd third spectator matches Python")
		_expect(_seat_text(crowd[359]) == "160,151,2", "crowd last spectator matches Python")
	_expect(_crowd_checksum(crowd) == 714482888, "crowd seed 824 checksum matches Python")
	var seats: Dictionary = {}
	for spectator: Dictionary in crowd:
		seats[spectator["position"]] = true
	_expect(seats.size() == crowd.size(), "crowd seats are unique")

	var dense: Array[Dictionary] = MatchSpectatorCrowd.build(PythonRandomStream.new("7"), 954, 700)
	_expect(dense.size() == 649, "crowd count is capped by seat count")
	if dense.size() == 649:
		_expect(_seat_text(dense[0]) == "592,151,1", "dense crowd first spectator matches Python")
		_expect(_seat_text(dense[648]) == "56,91,3", "dense crowd last spectator matches Python")
	_expect(_crowd_checksum(dense) == 982151527, "dense crowd checksum matches Python")

	var narrow: Array[Dictionary] = MatchSpectatorCrowd.build(PythonRandomStream.new("824"), 100, 360)
	_expect(narrow.size() == 61, "narrow stand has 61 seats")
	if narrow.size() == 61:
		_expect(_seat_text(narrow[0]) == "48,175,3", "narrow crowd first spectator matches Python")
	_expect(_crowd_checksum(narrow) == 415708790, "narrow crowd checksum matches Python")
	_expect(MatchSpectatorCrowd.build(PythonRandomStream.new("824"), 954, 0).is_empty(), "zero count makes no crowd")
	_expect(MatchSpectatorCrowd.build(PythonRandomStream.new("1"), 954, -5).is_empty(), "negative count makes no crowd")

	var rare_zero: Array[Dictionary] = MatchSpectatorCrowd.roll_special(PythonRandomStream.new("0"), 1.0)
	_expect(_rare_text(rare_zero) == "kadoka 752,151,23|maru 864,199,29", "rare seed 0 matches Python with chance 1")
	var rare_one: Array[Dictionary] = MatchSpectatorCrowd.roll_special(PythonRandomStream.new("1"), 1.0)
	_expect(_rare_text(rare_one) == "kadoka 312,139,22|maru 144,175,25", "rare seed 1 matches Python with chance 1")
	var rare_five: Array[Dictionary] = MatchSpectatorCrowd.roll_special(PythonRandomStream.new("5"), 1.0)
	_expect(_rare_text(rare_five) == "kadoka 864,199,29|maru 520,187,28", "rare seed 5 matches Python with chance 1")
	_expect(MatchSpectatorCrowd.roll_special(PythonRandomStream.new("0")).is_empty(), "rare seed 0 default chance is empty")
	_expect(_rare_text(MatchSpectatorCrowd.roll_special(PythonRandomStream.new("6"))) == "kadoka 864,199,29", "rare seed 6 default chance matches Python")
	_expect(_rare_text(MatchSpectatorCrowd.roll_special(PythonRandomStream.new("12"))) == "maru 752,151,23", "rare seed 12 default chance matches Python")
	_expect(_rare_text(MatchSpectatorCrowd.roll_special(PythonRandomStream.new("36"))) == "maru 520,187,28", "rare seed 36 default chance matches Python")

	var shuffled_rng: PythonRandomStream = PythonRandomStream.new("5")
	var values: Array = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]
	shuffled_rng.shuffle(values)
	_expect(values == [2, 3, 1, 0, 8, 7, 6, 5, 4, 9], "shuffle order matches Python")
	_expect(absf(shuffled_rng.random() - 0.6489745531369242) < 1e-15, "random after shuffle matches Python")

	var sample_rng: PythonRandomStream = PythonRandomStream.new("5")
	var small: Array = []
	for value: int in 100:
		small.append(value)
	_expect(sample_rng.sample(small, 3) == [79, 32, 94], "small sample matches Python")
	var large: Array = []
	for value: int in 10000:
		large.append(value)
	_expect(sample_rng.sample(large, 5) == [5874, 8684, 475, 7628, 4080], "set-based sample matches Python")
	_expect(absf(sample_rng.random() - 0.6489745531369242) < 1e-15, "random after sample matches Python")


# {
#   責務: [_test_picture_occlusion: 画像のレア観客と一般観客の重なりを検査します]
#   処理: [1: 同じ席・同じ列・手前・奥・遠い席を用意します; 2: 画像ありと箱表示の描画人数を比較します]
#   引数: []
#   戻り値: [void]
# }
func _test_picture_occlusion() -> void:
	# 手前は1席、奥は2席にして、前後を逆に除外した場合も人数で検出します。
	var ordinary: Array[Dictionary] = [
		{"position": Vector2i(144, 115), "color_index": 0},
		{"position": Vector2i(152, 115), "color_index": 1},
		{"position": Vector2i(144, 103), "color_index": 2},
		{"position": Vector2i(144, 127), "color_index": 3},
		{"position": Vector2i(152, 127), "color_index": 3},
		{"position": Vector2i(900, 115), "color_index": 4},
	]
	var rare: Array[Dictionary] = [{"kind": "kadoka", "position": Vector2i(144, 115), "size": 25}]
	var pictured: MatchCrowdView = MatchCrowdView.new()
	var picture_root: Node3D = pictured.build(
		ordinary, rare, MatchSpectatorCrowd.SPECTATOR_COLORS, {"kadoka": GradientTexture2D.new()}
	)
	# 画像では同じ席と同列・手前の近接席を除き、奥2席と遠い1席が残ります。
	_expect(pictured.instance_count() == 3, "picture clears same and front rows within its width")
	_expect(pictured.rare_count() == 1, "pictured rare spectator is retained")
	picture_root.free()
	var fallback: MatchCrowdView = MatchCrowdView.new()
	var fallback_root: Node3D = fallback.build(ordinary, rare, MatchSpectatorCrowd.SPECTATOR_COLORS)
	# 箱表示では同じ席だけを除き、残る5席を描画します。
	_expect(fallback.instance_count() == 5, "box fallback only clears the occupied seat")
	fallback_root.free()


# {
#   責務: [_seat_text: 観客の座標と色の添字を照合用の文字列にします]
#   処理: [1: 席の座標を x,y の順に並べます; 2: 色の添字を末尾へ付けます]
#   引数: [spectator: MatchSpectatorCrowd.build が返す観客の辞書]
#   戻り値: [String: "x,y,色の添字" 形式の文字列]
# }
func _seat_text(spectator: Dictionary) -> String:
	var position: Vector2i = spectator["position"]
	return "%d,%d,%d" % [position.x, position.y, spectator["color_index"]]


# {
#   責務: [_rare_text: レア観客の並びを照合用の文字列にします]
#   処理: [1: 種類・席・大きさを1件ずつ連結します; 2: 件数が0件なら空文字を返します]
#   引数: [rare: MatchSpectatorCrowd.roll_special が返すレア観客の配列]
#   戻り値: [String: "種類 x,y,size" を|で連結した文字列]
# }
func _rare_text(rare: Array[Dictionary]) -> String:
	var parts: PackedStringArray = []
	for guest: Dictionary in rare:
		var position: Vector2i = guest["position"]
		parts.append("%s %d,%d,%d" % [guest["kind"], position.x, position.y, guest["size"]])
	return "|".join(parts)


# {
#   責務: [_crowd_checksum: 観客の並びを順に混ぜた参照用のチェックサムを計算します]
#   処理: [1: 各観客の座標と色の添字を31倍して加算します; 2: 10億7の剰余で畳み込みます]
#   引数: [crowd: MatchSpectatorCrowd.build が返す観客の配列]
#   戻り値: [int: Python参照値と同じ式で得た0以上の検査値]
# }
func _crowd_checksum(crowd: Array[Dictionary]) -> int:
	var checksum: int = 0
	for spectator: Dictionary in crowd:
		var position: Vector2i = spectator["position"]
		var color_index: int = spectator["color_index"]
		checksum = (checksum * 31 + position.x * 100000 + position.y * 10 + color_index) % 1000000007
	return checksum


# {
#   責務: [_test_full_match: 状態を書き換えず、固定の種の1試合を最後まで早送りすると終了画面が出ることを確かめます]
#   処理: [1: 速度100と演算時間の上限なしで画面を進めます; 2: 拒否なし・前後半の経過・終了画面の得点を確かめます]
#   引数: []
#   戻り値: [void]
# }
func _test_full_match() -> void:
	_app.start_match(_session())
	await _settle()
	var view: GodotMatchView = _app.page as GodotMatchView
	view.playback.time_budget_usec = 0
	view.set_speed(100)
	for index: int in 1000:
		view._process(0.5)
		if view.hud.result_panel.visible or not view.playback.error.is_empty():
			break
	await _settle()
	var state: MatchState = view.session.kernel._state
	_expect(view.playback.error.is_empty(), "full match has no rejection: " + view.playback.error)
	_expect(view.frame.phase == "FULLTIME" and state.clock.halftime_done and state.clock.game_time >= 5399.999, "full match reaches full time")
	_expect(view.playback.steps > 10000, "full match is simulated step by step: %d" % view.playback.steps)
	_expect(view.hud.result_panel.visible and view.hud.result_label.text.contains("%d - %d" % [view.frame.home_score, view.frame.away_score]), "result shows the score")
	_check_layout(view, "full time")
	await _capture("fulltime.png")
	print("full match: steps=%d score=%d-%d" % [view.playback.steps, view.frame.home_score, view.frame.away_score])


# {
#   責務: [_test_render_quality: 描画品質の3段階を観戦中の表示へ反映し、設定を変えて観戦へ戻った時も反映することを確かめます]
#   処理: [1: 未知の値を高として3段階の表示面と太陽光を確かめます; 2: 観戦を始めて設定から軽量へ変えて閉じ、影とアンチエイリアスが変わることを見ます; 3: 高へ戻して同じ変化を確かめ、足元の丸い影が変わらないことを見ます]
#   引数: []
#   戻り値: [void]
# }
func _test_render_quality() -> void:
	_app.start_match(_session())
	await _settle()
	var view: GodotMatchView = _app.page as GodotMatchView
	_expect(view != null and view.stage != null and view.stage.sun != null, "watching view has a sun")
	if view == null or view.stage == null or view.stage.sun == null:
		return
	var viewport: SubViewport = view.find_children("*", "SubViewport", true, false)[0] as SubViewport
	var blob: MeshInstance3D = view.stage.players[0].shadow
	var blob_visible: bool = blob.visible
	for case: Array in [["high", true, Viewport.MSAA_2X], ["standard", true, Viewport.MSAA_DISABLED], ["light", false, Viewport.MSAA_DISABLED], ["unknown", true, Viewport.MSAA_2X]]:
		var quality: String = case[0] as String
		var shadows: bool = case[1] as bool
		var antialias: Viewport.MSAA = case[2] as Viewport.MSAA
		view.apply_render_quality(quality)
		_expect(view.stage.sun.shadow_enabled == shadows and viewport.msaa_3d == antialias, "render quality %s applies to the sun and MSAA" % quality)
		_expect(blob.visible == blob_visible, "render quality %s keeps the round foot shadow" % quality)
	_app.open_settings()
	_app.settings.render_quality.select(2)
	_app.settings.render_quality.item_selected.emit(2)
	_app.close_settings()
	_expect(not view.stage.sun.shadow_enabled and viewport.msaa_3d == Viewport.MSAA_DISABLED, "light applies after returning from settings")
	var saved: UiPreferences = UiPreferencesRepository.new().load_preferences(MigrationPaths.preferences_path())
	_expect(saved.render_quality == "light", "light is saved")
	_app.open_settings()
	_app.settings.render_quality.select(0)
	_app.settings.render_quality.item_selected.emit(0)
	_app.close_settings()
	_expect(view.stage.sun.shadow_enabled and viewport.msaa_3d == Viewport.MSAA_2X, "high applies after returning from settings")


# {
#   責務: [_finish: 完了の印を出して終了します]
#   処理: [1: 件数を出力し終了コードを設定します]
#   引数: []
#   戻り値: [void]
# }
func _finish() -> void:
	print("KADOCALCIO_MATCH_VIEW_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_expect: 条件を1件数え、失敗なら名前を出力します]
#   処理: [1: 件数を増やします]
#   引数: [condition: 条件; label: 失敗時の名前]
#   戻り値: [void]
# }
func _expect(condition: bool, label: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("FAIL: " + label)


# {
#   責務: [_settle: 画面の配置と入力の反映を待ちます]
#   処理: [1: 数フレーム進めます]
#   引数: []
#   戻り値: [void]
# }
func _settle() -> void:
	for index: int in 4:
		await process_frame


# {
#   責務: [_prepare_teams: 公開チームを隔離フォルダへ写します]
#   処理: [1: フォルダを作って複製します]
#   引数: []
#   戻り値: [bool: 成功ならtrue]
# }
func _prepare_teams() -> bool:
	var source: String = ProjectSettings.globalize_path("res://../teams").simplify_path()
	for file: String in TEAM_FILES:
		var target: String = _data_root.path_join("teams").path_join(file)
		DirAccess.make_dir_recursive_absolute(target.get_base_dir())
		if DirAccess.copy_absolute(source.path_join(file), target) != OK:
			return false
	return true


# {
#   責務: [_teams: 隔離フォルダのチームを読みます]
#   処理: [1: リポジトリで探索します]
#   引数: []
#   戻り値: [Array[TeamDefinition]: チーム一覧]
# }
func _teams() -> Array[TeamDefinition]:
	return TeamJsonRepository.new().discover(PackedStringArray([_data_root.path_join("teams")])).teams


# {
#   責務: [_session: 固定の種で試合を作ります]
#   処理: [1: 中立地で開始します]
#   引数: []
#   戻り値: [MatchViewSession: 開始済みの試合]
# }
func _session() -> MatchViewSession:
	var teams: Array[TeamDefinition] = _teams()
	return MatchViewSession.create(teams[0], teams[1], "NEUTRAL", "424242")


# {
#   責務: [_signature: 得点・ボール・全選手の座標を比較用の文字列にします]
#   処理: [1: 読み取り値を丸めずに並べます]
#   引数: [kernel: 試合核]
#   戻り値: [String: 比較用の表現]
# }
func _signature(kernel: MatchKernel) -> String:
	var frame: MatchFrame = MatchFrameReader.read(kernel)
	var parts: Array = [frame.step, frame.home_score, frame.away_score, var_to_str(frame.ball)]
	for player: MatchFramePlayer in frame.players:
		parts.append(var_to_str(player.position))
	return str(parts)


# {
#   責務: [_test_determinism: 描画間隔と速度が違っても、同じSTEP数の結果が一致することを確かめます]
#   処理: [1: 直接STEPした結果を基準にします; 2: 3通りの間隔と速度で同じSTEP数まで進めて比べます; 3: 1フレームの上限を確かめます]
#   引数: []
#   戻り値: [void]
# }
func _test_determinism() -> void:
	var reference: MatchViewSession = _session()
	_expect(reference.error.is_empty() and reference.kernel != null, "public teams start: " + reference.error)
	if reference.kernel == null:
		return
	for index: int in STEP_TARGET:
		reference.kernel.apply({"kind": "STEP", "dt": MatchProtocol.values()["max_dt"]})
	var expected: String = _signature(reference.kernel)
	for plan: Array in [[1.0 / 60.0, 1], [1.0 / 23.0, 5], [0.5, 100]]:
		var session: MatchViewSession = _session()
		var playback: MatchPlayback = MatchPlayback.new(session.kernel)
		playback.time_budget_usec = 0
		playback.step_ceiling = STEP_TARGET
		_expect(playback.set_speed(plan[1] as int), "speed accepted")
		var largest: int = 0
		for index: int in 2000:
			largest = maxi(largest, playback.advance(plan[0] as float))
			if playback.steps >= STEP_TARGET:
				break
		_expect(playback.steps == STEP_TARGET and _signature(session.kernel) == expected, "same result at speed %d" % (plan[1] as int))
		_expect(largest <= MatchPlayback.MAX_STEPS_PER_FRAME, "per frame step limit")
	var limited: MatchPlayback = MatchPlayback.new(_session().kernel)
	limited.set_speed(100)
	limited.time_budget_usec = 1
	_expect(limited.advance(10.0) == 1, "time budget stops the frame")


# {
#   責務: [_test_view_determinism: 実際の表示更新を異なる頻度で行い、同じSTEPで試合状態が一致することを確かめます]
#   処理: [1: 固定の種で直接STEPした状態を基準にします; 2: 表示画面を異なる間隔と速度で進め、同じSTEP数の状態を比較します]
#   引数: []
#   戻り値: [void]
# }
func _test_view_determinism() -> void:
	var reference: MatchViewSession = _session()
	if reference.kernel == null:
		_expect(false, "reference session starts")
		return
	for index: int in STEP_TARGET:
		if not reference.kernel.apply({"kind": "STEP", "dt": MatchProtocol.values()["max_dt"]}):
			_expect(false, "reference step accepted")
			return
	var expected: String = _signature(reference.kernel)
	for plan: Array in [[1.0 / 60.0, 1], [1.0 / 23.0, 5], [0.5, 100]]:
		var view: GodotMatchView = GodotMatchView.new()
		view.session = _session()
		root.add_child(view)
		view.set_process(false)
		view.playback.time_budget_usec = 0
		view.playback.step_ceiling = STEP_TARGET
		_expect(view.playback.set_speed(plan[1] as int), "view speed accepted")
		for index: int in 2000:
			view._process(plan[0] as float)
			if view.playback.steps >= STEP_TARGET:
				break
		_expect(
			(
				view.playback.error.is_empty()
				and view.frame.step == reference.kernel._state.step
				and view.playback.steps == STEP_TARGET
				and _signature(view.session.kernel) == expected
			),
			"view matches direct steps at speed %d" % (plan[1] as int)
		)
		view.queue_free()


# {
#   責務: [_test_pause: 一時停止と再開を確かめます]
#   処理: [1: 停止中に進まないことと、停止時間を追わないことを確かめます]
#   引数: []
#   戻り値: [void]
# }
func _test_pause() -> void:
	var session: MatchViewSession = _session()
	var playback: MatchPlayback = MatchPlayback.new(session.kernel)
	playback.time_budget_usec = 0
	playback.advance(0.5)
	var before: String = _signature(session.kernel)
	var count: int = playback.steps
	_expect(count > 0 and playback.set_paused(true), "advances then pauses")
	for index: int in 30:
		playback.advance(0.5)
	_expect(playback.steps == count and _signature(session.kernel) == before, "paused match does not advance")
	_expect(not playback.set_speed(4), "speed outside contract rejected")
	playback.set_paused(false)
	_expect(playback.advance(0.1) == 2, "resume without catching up paused time")


# {
#   責務: [_test_space: 寸法と座標変換がPythonの基準と合うことを確かめます]
#   処理: [1: 中央・四隅・ゴール・高さの変換を確かめます; 2: ゴールの部品の範囲を確かめます]
#   引数: []
#   戻り値: [void]
# }
func _test_space() -> void:
	_expect(MatchPitchSpace.field() == Rect2(34, 72, 2200, 1420), "field")
	_expect(MatchPitchSpace.goal_height() == 82.0 and MatchPitchSpace.goal_half_width() == 76.0, "goal size")
	_expect(MatchPitchSpace.to_world(1134, 782).is_equal_approx(Vector3.ZERO), "centre is origin")
	_expect(MatchPitchSpace.to_world(34, 72).is_equal_approx(Vector3(-11, 0, -7.1)), "top left")
	_expect(MatchPitchSpace.to_world(2234, 1492, 82).is_equal_approx(Vector3(11, 0.82, 7.1)), "bottom right and height")
	var pitch: Node3D = MatchPitchBuilder.build()
	var goal: Node3D = pitch.get_node("GoalAway") as Node3D
	var bounds: AABB = AABB()
	var first: bool = true
	for child: Node in goal.get_children():
		var mesh: MeshInstance3D = child as MeshInstance3D
		var box: AABB = mesh.transform * mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	_expect(absf(bounds.end.y - 0.82) < 0.05, "goal height in 3D %s" % bounds)
	_expect(absf(bounds.position.z + 0.76) < 0.05 and absf(bounds.end.z - 0.76) < 0.05, "goal width in 3D %s" % bounds)
	_expect(absf(bounds.position.x - 11.0) < 0.05 and absf(bounds.end.x - 11.32) < 0.05, "goal depth in 3D %s" % bounds)
	pitch.free()


# {
#   責務: [_test_camera: 追従カメラの焦点距離・不感帯・速度上限・ピッチ内の制限を確かめます]
#   処理: [1: 初期値とズームを確かめます; 2: ボールを動かして注視点を確かめます]
#   引数: []
#   戻り値: [void]
# }
func _test_camera() -> void:
	var follow: MatchCameraFollow = MatchCameraFollow.new()
	follow.reset()
	var center: Vector2 = Vector2(1134, 782)
	_expect(follow.focus == center and follow.focal_length == 520.0, "initial camera")
	_expect(absf(follow.vertical_fov() - 69.4) < 0.1, "fov from focal length")
	follow.update(0.05, center + Vector2(80, 60), 1)
	_expect(follow.focus == center, "dead zone keeps the camera still")
	follow.update(0.05, Vector2(3000, 782), 1)
	_expect(follow.focus.x > center.x and follow.velocity.length() <= MatchCameraFollow.MAX_SPEED, "follows smoothly")
	_expect(follow.focus.x - center.x <= MatchCameraFollow.MAX_SPEED * 0.05, "no jump")
	for index: int in 600:
		follow.update(0.05, Vector2(3000, 3000), 1)
	_expect(follow.focus.x <= 1934.0 and follow.focus.y <= 1262.0, "stays inside the pitch margin")
	for index: int in 20:
		follow.change_zoom(1)
	_expect(follow.zoom() == 1.65, "zoom upper limit")
	for index: int in 20:
		follow.change_zoom(-1)
	_expect(follow.zoom() == 0.70 and follow.target_focal(100) == 305.0 * 0.70, "zoom lower limit and speed focal")
	var colors: MatchTeamColors = MatchTeamColors.from_choices({"primary": [66, 132, 213]}, {"primary": [66, 132, 213]})
	_expect((colors.primary["AWAY"] as Color) == Color8(222, 68, 66) and (colors.secondary["HOME"] as Color) == Color8(30, 59, 96), "clashing colours")


# {
#   責務: [_test_presentation: 結果欄中の案内、ボールの高さ、停止中のズーム、暗色の丸めを確かめます]
#   処理: [1: 結果欄が出ている時は案内を空にすることと通常時は出ることを確かめます; 2: 地上のボールが芝に埋まらないことを確かめます; 3: 停止中もズームで焦点距離が動き注視点は動かないことを確かめます; 4: 暗色が偶数丸めになることを確かめます]
#   引数: []
#   戻り値: [void]
# }
func _test_presentation() -> void:
	var goal: MatchFrame = MatchFrame.new()
	goal.phase = "PLAYING"
	goal.banner = "GOAL"
	goal.banner_timer = 1.0
	var shown: MatchHud = MatchHud.new()
	root.add_child(shown)
	shown.show_frame(goal, 1.0)
	_expect(shown.banner_label.text == "GOAL", "banner shows while no result")
	shown.show_result("試合終了")
	shown.show_frame(goal, 1.0)
	_expect(shown.banner_label.text == "", "result panel clears the banner")
	root.remove_child(shown)
	shown.free()
	var colors: MatchTeamColors = MatchTeamColors.from_choices({"primary": [50, 90, 130]}, {"primary": [10, 10, 10]})
	_expect((colors.secondary["HOME"] as Color) == Color8(22, 40, 58), "darkened colours round half to even: %s" % str(colors.secondary["HOME"]))
	var stage: MatchStage = MatchStage.new()
	root.add_child(stage)
	stage.setup(colors)
	var frame: MatchFrame = MatchFrame.new()
	frame.phase = "PLAYING"
	frame.speed = 1
	frame.ball = Vector3(1134, 782, 0)
	stage.show_frame(frame, 0.0)
	_expect(stage.ball.position.is_equal_approx(MatchPitchSpace.to_world(1134, 782, MatchPitchSpace.BALL_RADIUS)), "ball on the ground sits above the turf")
	frame.paused = true
	var focus: Vector2 = stage.follow.focus
	var before: float = stage.follow.focal_length
	stage.follow.change_zoom(1)
	var target: float = stage.follow.target_focal(1)
	stage.show_frame(frame, 0.5)
	_expect(stage.follow.focal_length != before and absf(stage.follow.focal_length - target) < absf(before - target), "zoom applies while paused")
	_expect(stage.follow.focus == focus, "paused zoom keeps the focus")
	root.remove_child(stage)
	stage.free()


# {
#   責務: [_test_owner_label: ボール保持者の頭上の文字と体力バーの色を確かめます]
#   処理: [1: 行動の優先順と表示名を確かめます; 2: 体力バーの色の境界を確かめます; 3: 保持者だけ名前と行動が出て、他の選手は隠れることを確かめます]
#   引数: []
#   戻り値: [void]
# }
func _test_owner_label() -> void:
	_expect(MatchOwnerLabel.action_label("PASS", "IDLE", "IDLE", "") == "パス", "action name is shown")
	_expect(MatchOwnerLabel.action_label("PASS", "DASH", "IDLE", "") == "ダッシュ", "skill name wins over action")
	_expect(MatchOwnerLabel.action_label("PASS", "IDLE", "TRAP", "胸トラップ") == "胸トラップ", "trap style wins")
	_expect(MatchOwnerLabel.action_label("PASS", "IDLE", "TRAP", "") == "パス", "empty trap style keeps action")
	_expect(MatchOwnerLabel.action_label("PASS", "DASH", "TRAP", "") == "ダッシュ", "empty trap style keeps skill")
	_expect(MatchOwnerLabel.action_label("UNKNOWN_X", "IDLE", "IDLE", "") == "UNKNOWN_X", "unknown name passes through")
	_expect(MatchOwnerLabel.stamina_color(0.51) == Color8(73, 190, 103), "stamina above half is green")
	_expect(MatchOwnerLabel.stamina_color(0.5) == Color8(246, 190, 49), "stamina at half is gold")
	_expect(MatchOwnerLabel.stamina_color(0.26) == Color8(246, 190, 49), "stamina above quarter is gold")
	_expect(MatchOwnerLabel.stamina_color(0.25) == Color8(222, 68, 66), "stamina at quarter is red")
	var colors: MatchTeamColors = MatchTeamColors.from_choices({"primary": [50, 90, 130]}, {"primary": [10, 10, 10]})
	var stage: MatchStage = MatchStage.new()
	root.add_child(stage)
	stage.setup(colors)
	var frame: MatchFrame = MatchFrame.new()
	frame.phase = "PLAYING"
	frame.speed = 1
	var holder: MatchFramePlayer = MatchFramePlayer.new()
	holder.owner = true
	holder.name = "山田"
	holder.action_label = "ドリブル"
	holder.stamina_ratio = 0.4
	var other: MatchFramePlayer = MatchFramePlayer.new()
	frame.players.append(holder)
	frame.players.append(other)
	stage.show_frame(frame, 0.0)
	var holder_node: MatchPlayerNode = stage.players[0]
	var other_node: MatchPlayerNode = stage.players[1]
	_expect(holder_node.owner_label.visible and holder_node.owner_label.text == "山田｜ドリブル", "owner label shows name and action")
	_expect(holder_node.stamina_fill.visible and holder_node.stamina_back.visible, "owner stamina bar is shown")
	_expect(not other_node.owner_label.visible and not other_node.stamina_fill.visible and not other_node.stamina_back.visible, "non owner hides label and bar")
	holder.stamina_ratio = 0.0
	stage.show_frame(frame, 0.0)
	_expect(holder_node.stamina_back.visible and not holder_node.stamina_fill.visible, "empty stamina hides the fill and keeps the background")
	root.remove_child(stage)
	stage.free()


# {
#   責務: [_test_pose: 選手ノードの姿勢の反映（部品数・脚の向き・水平と直立の切替・退場・速い線・非有限と長さ0の入力）を確かめます]
#   処理: [1: 部品数が姿勢で増えず、脚が腰から足へ向くことを確かめる; 2: 水平から直立へ戻り、一時停止の同じ値で動かないことを確かめる; 3: 退場で隠れ、速い線が速さで出ることを確かめる; 4: 非有限と長さ0の入力で壊れないことを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _test_pose() -> void:
	var colors: MatchTeamColors = MatchTeamColors.from_choices({"primary": [50, 90, 130]}, {"primary": [10, 10, 10]})
	var stage: MatchStage = MatchStage.new()
	root.add_child(stage)
	stage.setup(colors)
	var runner: MatchFramePlayer = MatchFramePlayer.new()
	runner.position = Vector3(100.0, -50.0, 0.0)
	runner.velocity = Vector2(300.0, 0.0)
	runner.number = 9
	runner.direction = 1
	var frame: MatchFrame = MatchFrame.new()
	frame.phase = "PLAYING"
	frame.simulation_elapsed = 1.3
	frame.players.append(runner)
	stage.show_frame(frame, 0.0)
	var node: MatchPlayerNode = stage.players[0]
	var parts: int = node.get_child_count()
	_expect(node.trail.visible, "a fast run shows the trail")
	var pose: Dictionary = MatchPlayerPose.compute(runner, 1.3)
	var points: Dictionary = pose["points"] as Dictionary
	var hip: Vector3 = _to_local(points["hip_l"] as Vector3, node)
	var foot: Vector3 = _to_local(points["foot_l"] as Vector3, node)
	var leg: Transform3D = node.legs[0].transform
	_expect(leg.origin.is_equal_approx((hip + foot) * 0.5), "the leg sits midway between hip and foot")
	_expect(leg.basis.z.is_equal_approx(foot - hip), "the leg points from hip to foot without a second rotation")
	_expect(node.rotation.is_equal_approx(Vector3.ZERO), "the player node keeps no rotation")
	var standing: Array[Transform3D] = []
	for part: MeshInstance3D in [node.torso, node.legs[0], node.legs[1], node.arms[0], node.arms[1]]:
		standing.append(part.transform)
	stage.show_frame(frame, 0.5)
	_expect(node.get_child_count() == parts, "the parts are not added for each frame")
	_expect(node.legs[0].transform.is_equal_approx(leg), "a paused match gives the same pose")
	runner.fallen_timer = 0.3
	stage.show_frame(frame, 0.0)
	_expect(not node.trail.visible, "lying down hides the trail")
	_expect(not node.legs[0].transform.is_equal_approx(leg), "lying down changes the legs")
	_expect(absf(node.shadow.transform.basis.x.length() - 48.0 / 21.0) < 0.001, "the shadow is long along the body when lying down")
	runner.fallen_timer = 0.0
	stage.show_frame(frame, 0.0)
	_expect(node.legs[0].transform.is_equal_approx(leg) and node.torso.transform.is_equal_approx(standing[0]), "standing up restores the pose")
	_expect(absf(node.shadow.transform.basis.x.length() - 1.0) < 0.001, "the shadow is round when standing")
	runner.sent_off = true
	stage.show_frame(frame, 0.0)
	_expect(not node.visible, "a sent off player is hidden")
	runner.sent_off = false
	runner.velocity = Vector2(100.0, 0.0)
	stage.show_frame(frame, 0.0)
	_expect(node.visible and not node.trail.visible, "a slower run hides the trail")
	var odd: MatchFramePlayer = MatchFramePlayer.new()
	odd.position = Vector3(0.0, 0.0, 5.0)
	odd.velocity = Vector2(NAN, 0.0)
	odd.heading_motion = "DIVING"
	odd.heading_direction = Vector2.ZERO
	odd.kick_progress = 0.5
	odd.knockback_timer = 0.2
	odd.knockback_velocity = Vector2(0.0, 0.0)
	var odd_frame: MatchFrame = MatchFrame.new()
	odd_frame.phase = "PLAYING"
	odd_frame.players.append(odd)
	stage.show_frame(odd_frame, 0.0)
	_expect(_transform_finite(node.legs[0].transform) and _transform_finite(node.arms[1].transform), "NaN and zero directions keep the parts finite")
	_expect(_transform_finite(node.torso.transform) and _transform_finite(node.head.transform), "the torso and head stay finite")
	var still: MeshInstance3D = node.arms[0]
	node._place_segment(still, Vector3.ZERO, Vector3.ZERO, 0.01, Vector3.FORWARD)
	_expect(_transform_finite(still.transform) and absf(still.transform.origin.x) < 0.00001 and absf(still.transform.origin.z) < 0.00001 and still.transform.origin.y >= 0.0, "a zero length limb stays at its point above the ground")
	root.remove_child(stage)
	stage.free()


# {
#   責務: [_to_local: 試合座標の点を、選手ノードの原点基準の3D座標へ変えます]
#   処理: [1: 試合座標を3D座標へ変える; 2: ノードの原点を引く]
#   引数: [point: 試合座標の点; node: 選手ノード]
#   戻り値: [Vector3: ノード基準の3D座標]
# }
func _to_local(point: Vector3, node: MatchPlayerNode) -> Vector3:
	return MatchPitchSpace.to_world(point.x, point.y, point.z) - node.position


# {
#   責務: [_transform_finite: 変換の基底と原点が全て有限かを返します]
#   処理: [1: 3軸と原点の全成分を調べる]
#   引数: [value: 調べる変換]
#   戻り値: [bool: 全て有限ならtrue]
# }
func _transform_finite(value: Transform3D) -> bool:
	for axis: Vector3 in [value.basis.x, value.basis.y, value.basis.z, value.origin]:
		if not (is_finite(axis.x) and is_finite(axis.y) and is_finite(axis.z)):
			return false
	return true


# {
#   責務: [_test_flow: 選択画面から観戦を開始し、操作・配置・終了・拒否・戻るを確かめます]
#   処理: [1: 拒否される入力の理由を確かめます; 2: 開始して操作と配置を確かめます; 3: 終了結果と戻る操作を確かめます]
#   引数: []
#   戻り値: [void]
# }
func _test_flow() -> void:
	var unnamed: Array[TeamDefinition] = _teams()
	unnamed[0].short_name = ""
	var filled: MatchViewSession = MatchViewSession.create(unnamed[0], unnamed[1], "NEUTRAL", "1")
	_expect((filled.home_choice["short"] as String) == unnamed[0].name.left(3), "empty short name is filled: " + str(filled.home_choice.get("short")))
	_app.show_route("match_test")
	await _settle()
	var setup: GodotMatchTestView = _app.page as GodotMatchTestView
	_expect(not setup.start_button.disabled and setup.start_button.accessibility_name == "試合を開始", "start enabled")
	_expect((setup.setup_request()["venue_mode"] as String) == "NEUTRAL", "venue mode in request")
	var starters: Array[PlayerDefinition] = setup.home.selected_team.starters.duplicate()
	setup.home.selected_team.starters.resize(6)
	setup.start_button.pressed.emit()
	await _settle()
	_expect(_app.current_route == "match_test" and setup.status_label.visible and setup.status_label.text.contains("invalid normalized starters"), "rejected input shows the reason: " + setup.status_label.text)
	_check_layout(setup, "setup")
	setup.home.selected_team.starters.assign(starters)
	setup.venue.select(2)
	setup.venue.item_selected.emit(2)
	_expect(not setup.status_label.visible, "reason cleared on change")
	setup.start_button.pressed.emit()
	await _settle()
	_expect(_app.current_route == "match_view", "start opens the match")
	var view: GodotMatchView = _app.page as GodotMatchView
	_expect(view.session.kernel.observe_ball().size() > 0 and view.session.kernel._state.venue_mode == "AWAY", "venue passed to the match")
	_expect(view.hud.pause_button.has_focus() and view.hud.pause_button.accessibility_name == "一時停止", "focus and spoken name")
	_expect(view.hud.score_label.accessibility_name == "スコア 0対0", "score spoken name")
	_expect(view.stage.players.size() == 22, "22 players")
	_expect(view.stage.ball.position.is_equal_approx(MatchPitchSpace.to_world(view.frame.ball.x, view.frame.ball.y, maxf(view.frame.ball.z, MatchPitchSpace.BALL_RADIUS))), "ball placed")
	view.playback.time_budget_usec = 0
	for index: int in 10:
		await process_frame
	_key(KEY_P)
	await _settle()
	_expect(view.frame.paused and view.hud.pause_button.text == "再開 (P)", "P pauses")
	var step: int = view.frame.step
	view._process(0.5)
	_expect(view.frame.step == step, "paused view does not advance")
	view.hud.pause_button.pressed.emit()
	_expect(not view.frame.paused, "button resumes")
	_key(KEY_4)
	await _settle()
	_expect(view.frame.speed == 5 and view.hud.speed_select.selected == 3, "number key sets speed")
	_key(KEY_EQUAL)
	await _settle()
	_expect(view.stage.follow.zoom() == 1.18 and view.hud.zoom_label.text == "ズーム 118%", "zoom key")
	view.hud.zoom_out_button.pressed.emit()
	_expect(view.stage.follow.zoom() == 1.0, "zoom button")
	_app.open_settings()
	step = view.session.kernel._state.step
	view._process(0.5)
	await _settle()
	_expect(view.session.kernel._state.step == step, "settings overlay stops the match")
	_app.close_settings()
	view.hud.set_names("とても長いチーム名".repeat(6), "アウェイの長い名前".repeat(6))
	for size: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1920, 1080)]:
		root.size = size
		await _settle()
		_check_layout(view, str(size))
	# 予想・右側の観戦欄・選手一覧は別の検査で、開閉と進行と配置を確かめます。
	var panel_failures: Array[String] = await MatchPanelChecks.new().run(view, root)
	for failure: String in panel_failures:
		_expect(false, "panel: " + failure)
	_expect(panel_failures.is_empty(), "panel checks")
	root.size = Vector2i(1280, 720)
	view.hud.set_names(view.session.home_choice["name"] as String, view.session.away_choice["name"] as String)
	if not _shot.is_empty():
		view.playback.time_budget_usec = MatchPlayback.DEFAULT_TIME_BUDGET_USEC
		view.set_speed(1)
		await _capture("kickoff.png")
		for index: int in 400:
			view.playback.advance(0.05)
		for index: int in 90:
			view.refresh(0.05)
		await _capture("playing.png")
		for index: int in 4:
			view.change_zoom(1)
		for index: int in 90:
			view.refresh(0.05)
		await _capture("zoom.png")
		# 選手一覧を開いて能力ランク表示にし、撮った後に元の閉じた状態へ戻します。
		_key(KEY_L)
		await _settle()
		_key(KEY_G)
		await _settle()
		await _capture("ranks.png")
		_key(KEY_G)
		await _settle()
		_key(KEY_L)
		await _settle()
	var state: MatchState = view.session.kernel._state
	# 終了画面の部品と戻り先だけを短時間で見るため、終了直前の状態を設定します。
	# 状態を設定せず最後まで進める確認は --full-match（_test_full_match）で行います。
	state.clock.halftime_done = true
	state.clock.game_time = 5399.9
	state.clock.banner_timer = 0.0
	# ヘッドレスの1フレームは固定刻みより短いため、時間は明示して渡します。
	# 種は毎回変わり、再開準備中は時計が止まるため、終了まで上限つきで進めます。
	for index: int in 40:
		view._process(0.5)
		if view.hud.result_panel.visible:
			break
	# 表示した直後の結果欄は配置が未確定なので、配置を待ってから位置を確かめます。
	await _settle()
	_expect(view.hud.result_panel.visible and view.hud.result_label.text.begins_with("試合終了"), "full time result")
	_expect(view.hud.pause_button.disabled and view.hud.result_back_button.has_focus(), "result focus")
	_check_layout(view, "result")
	view.hud.result_back_button.pressed.emit()
	await _settle()
	_expect(_app.current_route == "match_test" and not is_instance_valid(view), "back frees the match view")
	await _capture("setup.png")
	_app.start_match(_session())
	await _settle()
	view = _app.page as GodotMatchView
	view.session.kernel._state.max_steps = view.session.kernel._state.step
	view._process(0.5)
	await _settle()
	_expect(view.hud.result_panel.visible and view.hud.result_label.text.contains("budget exhausted"), "rejected step shows the reason")
	view.hud.back_button.pressed.emit()
	await _settle()
	_expect(_app.current_route == "match_test" and not is_instance_valid(view), "back button frees the match view")


# {
#   責務: [_key: キーの押下を送ります]
#   処理: [1: 入力イベントを作って送ります]
#   引数: [code: キー]
#   戻り値: [void]
# }
func _key(code: Key) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event)


# {
#   責務: [_check_layout: 見えている部品が画面内にあり、互いに重ならないことを確かめます]
#   処理: [1: 表示中の文字と操作部品を集めます; 2: 画面の範囲と相互の重なりを調べます]
#   引数: [view: 画面; label: 失敗時の表示名]
#   戻り値: [void]
# }
func _check_layout(view: Control, label: String) -> void:
	var bounds: Rect2 = root.get_visible_rect().grow(1)
	var rects: Array[Rect2] = []
	var names: Array[String] = []
	var covered: bool = view is GodotMatchView and (view as GodotMatchView).hud.result_panel.visible
	for node: Node in view.find_children("*", "Control", true, false):
		var control: Control = node as Control
		if not control.is_visible_in_tree() or not (control is BaseButton or control is Label or control is LineEdit or control is ItemList or control is RichTextLabel):
			continue
		if control is Label and (control as Label).text.is_empty():
			continue
		var rect: Rect2 = control.get_global_rect()
		_expect(bounds.encloses(rect), "%s inside canvas: %s %s" % [label, control.accessibility_name, rect])
		for index: int in rects.size():
			_expect(not rects[index].grow(-1).intersects(rect), "%s overlap: %s / %s" % [label, names[index], control.accessibility_name])
		rects.append(rect)
		names.append(control.accessibility_name if not control.accessibility_name.is_empty() else control.get_class())
	_expect(rects.size() >= (3 if covered else 8), label + " has controls")


# {
#   責務: [_capture: 撮影先がある場合だけ画面を保存します]
#   処理: [1: 描画の完了を待ってPNGで保存します]
#   引数: [file: ファイル名]
#   戻り値: [void]
# }
func _capture(file: String) -> void:
	if _shot.is_empty() or DisplayServer.get_name() == "headless":
		return
	await _settle()
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(_shot)
	_expect(root.get_texture().get_image().save_png(_shot.path_join(file)) == OK, "screenshot " + file)
