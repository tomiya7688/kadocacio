class_name MigrationPaths
extends RefCounted
## 同梱データ（data_root）と利用者データ（user_root の下の user_data/）の場所を決めます。編集用は今のままで、配布版はEXEの隣を使います。

# 自己検査の指定と、EXEの隣に書けない扱いにする検査専用の指定の名前です（DistributionSmokeと循環しないようにここに置きます）。
const SMOKE_FLAG: String = "--kadocalcio-smoke"
const DENY_WRITE_FLAG: String = "--kadocalcio-smoke-unwritable"
# 試し書きの結果の控え（フォルダのパスから真偽へ）。複数スレッドから読むため、lockで守ります。
static var _probe_lock: Mutex = Mutex.new()
static var _probe_cache: Dictionary = {}


# {
#   責務: [exe_write_denied: 自己検査の中で、EXEの隣に書けない扱いにする検査専用の指定があるかを返します（通常の起動では常に偽です）]
#   処理: [1: 自己検査の指定があるか調べる; 2: 書けない扱いの指定があるか調べる]
#   引数: [arguments: ユーザー引数の一覧（OS.get_cmdline_user_args()）]
#   戻り値: [bool: 両方あればtrue]
# }
static func exe_write_denied(arguments: PackedStringArray) -> bool:
	return arguments.has(SMOKE_FLAG) and arguments.has(DENY_WRITE_FLAG)


# {
#   責務: [_roots: 実行環境の値を集めて、基準フォルダの組を返します]
#   処理: [1: 環境変数・配布版かどうか・EXEの隣の書込み可否を集める; 2: DistributionRootsで決める]
#   引数: []
#   戻り値: [Dictionary: data_root・user_root・fallback]
# }
static func _roots() -> Dictionary:
	var exported: bool = OS.has_feature("template")
	var override: String = OS.get_environment("KADOCALCIO_DATA_ROOT").replace("\\", "/").simplify_path()
	var exe_dir: String = OS.get_executable_path().get_base_dir().replace("\\", "/").simplify_path()
	var project_dir: String = ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	var user_dir: String = OS.get_user_data_dir().replace("\\", "/").simplify_path()
	var denied: bool = exe_write_denied(OS.get_cmdline_user_args())
	var writable: bool = exported and override.is_empty() and not denied and exe_writable(exe_dir)
	return DistributionRoots.resolve(exported, exe_dir, project_dir, override, writable, user_dir)


# {
#   責務: [exe_writable: EXEの隣に書けるかを、フォルダごとに一度だけ試し書きして控えます]
#   処理: [1: 同じフォルダの結果が控えにあればそれを返す; 2: 無ければ試し書きして控えに入れる]
#   引数: [exe_dir: EXEのフォルダ（/区切り）]
#   戻り値: [bool: 書けたらtrue]
#   副作用: [初回だけ試し書きのファイルを一時的に作ります（プロセス番号を含む名前）]
# }
static func exe_writable(exe_dir: String) -> bool:
	_probe_lock.lock()
	if not _probe_cache.has(exe_dir):
		_probe_cache[exe_dir] = DistributionRoots.is_writable_dir(exe_dir)
	var writable: bool = _probe_cache[exe_dir] as bool
	_probe_lock.unlock()
	return writable


# {
#   責務: [probe_cache_size: 試し書きの控えの件数を返します（試験用）]
#   処理: [1: lockの中で件数を数える]
#   引数: []
#   戻り値: [int: 控えの件数]
# }
static func probe_cache_size() -> int:
	_probe_lock.lock()
	var size: int = _probe_cache.size()
	_probe_lock.unlock()
	return size


# {
#   責務: [clear_probe_cache: 試し書きの控えを空にします（試験用）]
#   処理: [1: lockの中で控えを空にする]
#   引数: []
#   戻り値: [void]
# }
static func clear_probe_cache() -> void:
	_probe_lock.lock()
	_probe_cache.clear()
	_probe_lock.unlock()


# {
#   責務: [data_root: 同梱データ（teams・leagues.json・assets）の基準フォルダを返します]
#   処理: [1: _rootsから同梱データの基準を取り出す]
#   引数: []
#   戻り値: [String: OS絶対パス（/区切り）]
# }
static func data_root() -> String:
	return _roots()["data_root"]


# {
#   責務: [user_root: 利用者データ（user_data/）を置く親フォルダを返します]
#   処理: [1: _rootsから利用者データの親を取り出す]
#   引数: []
#   戻り値: [String: OS絶対パス（/区切り）。編集用と環境変数の指定では data_root と同じ]
# }
static func user_root() -> String:
	return _roots()["user_root"]


# {
#   責務: [fallback_notice: 利用者データを既定の場所以外（ユーザーフォルダ）へ退避したなら、利用者へ示す文を返します]
#   処理: [1: 退避していなければ空を返す; 2: 退避先のフォルダを文に入れて返す]
#   引数: []
#   戻り値: [String: 利用者へ示す文。退避していなければ空]
# }
static func fallback_notice() -> String:
	var roots: Dictionary = _roots()
	if not roots["fallback"]:
		return ""
	return "配布版のフォルダに書き込めないため、利用者データを次へ保存します: %s" % (roots["user_root"] as String).path_join("user_data")


# {
#   責務: [preferences_path: 表示設定ファイルのOS絶対パスを返します]
#   処理: [1: 利用者データの親の下の設定ファイルを返す]
#   引数: []
#   戻り値: [String: user_data/config/godot_ui_settings.json のパス]
# }
static func preferences_path() -> String:
	return user_root().path_join("user_data/config/godot_ui_settings.json")


# {
#   責務: [team_roots: 読み込むチームフォルダの一覧を、利用者のフォルダを先にして返します]
#   処理: [1: 利用者のチームフォルダが有れば先頭に入れる; 2: 同梱のチームフォルダが有れば続けて入れる]
#   引数: []
#   戻り値: [PackedStringArray: 存在するチームフォルダの絶対パス]
# }
static func team_roots() -> PackedStringArray:
	var roots: PackedStringArray = []
	for path: String in [user_root().path_join("user_data/teams"), data_root().path_join("teams")]:
		if DirAccess.dir_exists_absolute(path):
			roots.append(path)
	return roots


# {
#   責務: [team_write_root: チームエディタが書き込んでよいチームフォルダを、Python版のTEAMS_DIRと同じ考え方で返します]
#   処理: [1: ソースからの実行（開発版）はteams、書き出した配布版はuser_data/teamsを選びます]
#   引数: [root: 利用者データの親フォルダ; exported: 書き出した配布版ならtrue]
#   戻り値: [String: 書込先の絶対パス。まだ存在しないこともあります]
# }
static func team_write_root(root: String, exported: bool) -> String:
	return root.path_join("user_data/teams" if exported else "teams")
