# {
#   責務: [distribution_roots_tests: 配布版の同梱データと利用者データの場所を、引数とユーザーフォルダの一時領域だけで実Godotに検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数; _run_root: 検査用の一時フォルダ（user://の下）]
#   補足: [EXEや既定の保存先には触れません。MigrationPathsの値は編集用の実行で確かめます]
# }
extends SceneTree

var _assertions: int = 0
var _failures: int = 0
var _run_root: String = ""


# {
#   責務: [_initialize: 検査本体を遅延呼出しへ登録します]
#   処理: [1: SceneTree初期化後に_runを実行]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_expect: 条件を数え、失敗を記録します]
#   処理: [1: 検査数を増やす; 2: 偽ならエラーを出す]
#   引数: [condition: 成否; label: 診断名]
#   戻り値: [void]
# }
func _expect(condition: bool, label: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error(label)


# {
#   責務: [_make_dir: 検査用のフォルダを作ります]
#   処理: [1: 中間のフォルダも含めて作る]
#   引数: [path: user://の下のパス]
#   戻り値: [String: 作ったOS絶対パス（/区切り）]
# }
func _make_dir(path: String) -> String:
	DirAccess.make_dir_recursive_absolute(path)
	return ProjectSettings.globalize_path(path).replace("\\", "/").simplify_path()


# {
#   責務: [_remove_tree: 検査で作ったフォルダを中身ごと消します]
#   処理: [1: 直下のファイルを消す; 2: 下のフォルダを同じ手順で消す; 3: 空になったフォルダを消す]
#   引数: [path: user://の下のパス]
#   戻り値: [void]
# }
func _remove_tree(path: String) -> void:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return
	for name: String in dir.get_files():
		dir.remove(name)
	for name: String in dir.get_directories():
		_remove_tree(path.path_join(name))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# {
#   責務: [_run: 基準フォルダの決め方・書込み可否・チームとリーグの場所を検査して終了します]
#   処理: [1: 場所の決め方を各条件で照合する; 2: 一時フォルダで書込み可否を確かめる; 3: 利用者データの場所が同梱と分かれた時の書込先・読み取り先を照合する; 4: 後始末して終了する]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	_check_resolve()
	_check_writable()
	_check_locations()
	_check_editor_defaults()
	_check_smoke_flag()
	_check_probe_cache()
	_remove_tree(_run_root)
	print("KADOCALCIO_DISTRIBUTION_ROOT_TESTS: %d assertions, %d failures; roots for editor, exported writable, exported fallback and environment override; writable probe; team and league locations when user data differs from bundled data" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_resolve: 基準フォルダの決め方を、四つの条件で照合します]
#   処理: [1: 環境変数が最優先であることを確かめる; 2: 編集用はプロジェクトの親を両方に使うことを確かめる; 3: 配布版で書けるならEXEの隣を両方に使うことを確かめる; 4: 配布版で書けなければ利用者データだけユーザーフォルダへ退避することを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_resolve() -> void:
	var exe: String = "C:/Games/カド カルチョ"
	var project: String = "C:/dev/kadocacio"
	var user: String = "C:/Users/someone/AppData/Roaming/Godot/app_userdata/カドカルチョ"
	var env: Dictionary = DistributionRoots.resolve(true, exe, project, "D:/tmp/run", false, user)
	_expect((env["data_root"] as String) == "D:/tmp/run" and (env["user_root"] as String) == "D:/tmp/run" and not (env["fallback"] as bool), "environment override wins in exported builds")
	var dev: Dictionary = DistributionRoots.resolve(false, exe, project, "", true, user)
	_expect((dev["data_root"] as String) == project and (dev["user_root"] as String) == project and not (dev["fallback"] as bool), "editor uses the project parent for both roots")
	var writable: Dictionary = DistributionRoots.resolve(true, exe, project, "", true, user)
	_expect((writable["data_root"] as String) == exe and (writable["user_root"] as String) == exe and not (writable["fallback"] as bool), "exported writable uses the executable folder")
	var blocked: Dictionary = DistributionRoots.resolve(true, "C:/Program Files/カド", project, "", false, user)
	_expect((blocked["data_root"] as String) == "C:/Program Files/カド" and (blocked["user_root"] as String) == user and (blocked["fallback"] as bool), "exported read-only folder falls back to the user folder")


# {
#   責務: [_check_writable: 書ける一時フォルダは真、ファイルの下に作れない場所は偽を返すことを確かめます]
#   処理: [1: 一時フォルダで真になる; 2: 同名のファイルがある場所で偽になる; 3: 試し書きのファイルが残らないことを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_writable() -> void:
	_run_root = "user://distribution_roots_tests-%d" % Time.get_ticks_usec()
	var folder: String = _make_dir(_run_root + "/writable")
	_expect(DistributionRoots.is_writable_dir(folder), "writable folder is writable")
	_expect(not FileAccess.file_exists(folder.path_join(".kadocalcio_write_probe")), "probe file is removed")
	var blocker: String = ProjectSettings.globalize_path(_run_root + "/blocker.txt")
	var file: FileAccess = FileAccess.open(_run_root + "/blocker.txt", FileAccess.WRITE)
	file.store_string("x")
	file.close()
	_expect(not DistributionRoots.is_writable_dir(blocker), "a file where a folder should be is not writable")


# {
#   責務: [_check_locations: 利用者データが同梱データと別の場所にある時に、チームとリーグの場所が利用者側を指すことを確かめます]
#   処理: [1: 同梱のチームと利用者のチームを作る; 2: チームエディタの書込先と読み取り先を照合する; 3: 同梱の場所が読み取り専用になることを確かめる; 4: リーグ編集の保存先が利用者側になることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_locations() -> void:
	var bundle: String = _make_dir(_run_root + "/bundle")
	var user: String = _make_dir(_run_root + "/user")
	_make_dir(_run_root + "/bundle/teams")
	_make_dir(_run_root + "/user/user_data/teams")
	var team: TeamEditorLocations = TeamEditorLocations.new(bundle, true, user)
	_expect(team.write_root == user.path_join("user_data/teams"), "team write root is under the user folder")
	_expect(team.read_only_roots.size() == 1 and team.read_only_roots[0] == bundle.path_join("teams"), "bundled teams are read only")
	_expect(team.priority_roots().is_empty(), "user teams are the write root, so nothing outranks them")
	var league: LeagueEditorLocations = LeagueEditorLocations.new(bundle, user)
	_expect(league.save_path == user.path_join("user_data/config/leagues.json"), "league template save path is under the user folder")
	_expect(league.bundled_path == bundle.path_join("leagues.json"), "bundled league template stays with the bundle")
	var same: TeamEditorLocations = TeamEditorLocations.new(bundle, false)
	_expect(same.write_root == bundle.path_join("teams"), "editor write root is the project teams folder")


# {
#   責務: [_check_editor_defaults: 編集用の実行で、MigrationPathsの値が従来どおりプロジェクトの親を指すことを確かめます]
#   処理: [1: 同梱と利用者データが同じ場所か照合する; 2: 表示設定の場所が利用者データの下か照合する; 3: 退避の案内が空か照合する]
#   引数: []
#   戻り値: [void]
# }
func _check_editor_defaults() -> void:
	if not OS.get_environment("KADOCALCIO_DATA_ROOT").is_empty() or OS.has_feature("template"):
		return
	var root: String = ProjectSettings.globalize_path("res://").path_join("..").replace("\\", "/").simplify_path()
	_expect(MigrationPaths.data_root() == root and MigrationPaths.user_root() == root, "editor roots are the project parent")
	_expect(MigrationPaths.preferences_path() == root.path_join("user_data/config/godot_ui_settings.json"), "preferences stay under user_data")
	_expect(MigrationPaths.fallback_notice().is_empty(), "no fallback notice in the editor")


# {
#   責務: [_check_smoke_flag: 自己検査の起動引数だけを自己検査として認めることを確かめます]
#   処理: [1: 指定の引数があれば真になることを確かめる; 2: 似た引数や空では偽になることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_smoke_flag() -> void:
	_expect(DistributionSmoke.requested(PackedStringArray(["--headless", "--", "--kadocalcio-smoke"])), "smoke flag is read from the user arguments")
	_expect(not DistributionSmoke.requested(PackedStringArray(["--smoke-exit"])), "the existing smoke exit flag is not a distribution smoke")
	_expect(not DistributionSmoke.requested(PackedStringArray()), "no arguments is not a distribution smoke")


# {
#   責務: [_check_probe_cache: EXEの隣の試し書きを、フォルダごとに一度だけ行うことを、複数スレッドからも確かめます]
#   処理: [1: 控えを空にして書ける場所を試す; 2: 同じ場所の結果が控えから返ることを、ファイルの状態を変えても確かめる; 3: 複数スレッドから同時に呼んでも控えは1件で結果が同じことを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
#   副作用: [user://の一時フォルダを作り、控えを空にします]
# }
func _check_probe_cache() -> void:
	MigrationPaths.clear_probe_cache()
	var folder: String = _make_dir(_run_root + "/probe-cache")
	_expect(MigrationPaths.exe_writable(folder), "the probe writes a writable folder")
	_expect(MigrationPaths.probe_cache_size() == 1, "one folder is cached after the first probe")
	# 控えがあれば、あとで書けない状態にしても結果は変わりません（前の結果を返します）。
	var blocker: String = folder.path_join("blocker")
	var file: FileAccess = FileAccess.open(blocker, FileAccess.WRITE)
	file.store_string("x")
	file.close()
	_expect(not MigrationPaths.exe_writable(blocker), "a file where a folder should be is not writable")
	DirAccess.remove_absolute(blocker)
	DirAccess.make_dir_recursive_absolute(blocker)
	_expect(not MigrationPaths.exe_writable(blocker), "a cached result is returned without probing again")
	_expect(MigrationPaths.probe_cache_size() == 2, "each folder has its own cache entry")
	# 複数スレッドから同じ場所を同時に呼んでも、控えは1件のままで結果は同じになります。
	MigrationPaths.clear_probe_cache()
	var threads: Array[Thread] = []
	for index: int in 4:
		var thread: Thread = Thread.new()
		thread.start(MigrationPaths.exe_writable.bind(folder))
		threads.append(thread)
	var all_true: bool = true
	for thread: Thread in threads:
		all_true = all_true and (thread.wait_to_finish() as bool)
	_expect(all_true, "threads get the same writable result")
	_expect(MigrationPaths.probe_cache_size() == 1, "threads share one cache entry")
	MigrationPaths.clear_probe_cache()
