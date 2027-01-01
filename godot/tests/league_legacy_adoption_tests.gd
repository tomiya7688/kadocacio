# {
#   責務: [league_legacy_adoption_tests: 旧版（Python版）の単独セーブを、リーグ開始の画面を開いた時に自動セーブへ引き継ぐ条件と結果を、一時領域だけで実Godotに検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数; _run_root: 検査用の一時フォルダ（user://の下）]
#   補足: [元のファイルは変えないことと、既存の自動セーブを上書きしないことを確かめます。保存先は一時フォルダだけです]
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
#   責務: [_write: 検査用のファイルを書きます]
#   処理: [1: 文字列をそのまま書く]
#   引数: [path: OS絶対パス; text: 書く中身]
#   戻り値: [void]
# }
func _write(path: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


# {
#   責務: [_session: 指定のユーザーデータの親でリーグ開始の部品を開きます]
#   処理: [1: プロジェクトの親のleagues.jsonを既定のテンプレートとして使う; 2: 利用者データの親だけを差し替える]
#   引数: [user_root: 利用者データの親のOS絶対パス]
#   戻り値: [LeagueStartSession: 開いた部品]
# }
func _session(user_root: String) -> LeagueStartSession:
	var data_root: String = ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	return LeagueStartSession.new(data_root, null, "", user_root)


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
		DirAccess.remove_absolute(path.path_join(name))
	for name: String in dir.get_directories():
		_remove_tree(path.path_join(name))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# {
#   責務: [_run: 引き継ぎの条件（無し・有り・自動セーブ既存・壊れた旧セーブ）を検査して終了します]
#   処理: [1: 旧セーブが無ければ何もしない; 2: 有効な旧セーブを複製し、元を変えないことを確かめる; 3: 自動セーブがあれば上書きしない; 4: 壊れた旧セーブでも開けて文を出す]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	_run_root = "user://league_legacy_adoption_tests-%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(_run_root)
	var root: String = ProjectSettings.globalize_path(_run_root).replace("\\", "/").simplify_path()
	_check_nothing_to_adopt(root)
	_check_valid_legacy(root)
	_check_existing_autosave(root)
	_check_no_revival(root)
	_check_broken_legacy(root)
	_remove_tree(_run_root)
	print("KADOCALCIO_LEGACY_ADOPTION_TESTS: %d assertions, %d failures; nothing to adopt, valid copy keeps the original, an existing autosave is never overwritten, and a broken legacy save still opens with a notice" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_nothing_to_adopt: 旧セーブが無い時は何もせず、文も出さないことを確かめます]
#   処理: [1: 利用者データの親を作る; 2: 開いても文が空で、自動セーブも作られないことを確かめる]
#   引数: [root: 一時フォルダのOS絶対パス]
#   戻り値: [void]
# }
func _check_nothing_to_adopt(root: String) -> void:
	var base: String = root.path_join("none")
	DirAccess.make_dir_recursive_absolute(base)
	var session: LeagueStartSession = _session(base)
	_expect(session.adoption_notice.is_empty(), "no legacy save means no notice")
	_expect(not FileAccess.file_exists(base.path_join("user_data/saves/自動セーブ.json")), "opening without a legacy save writes nothing")


# {
#   責務: [_check_valid_legacy: 有効な旧セーブを自動セーブへ複製し、旧ファイルの中身を変えないことを確かめます]
#   処理: [1: 部品で一つ作り、その枠を旧名へ移す; 2: 開き直して複製されたことと文を確かめる; 3: 旧ファイルの中身が変わらないことを確かめる]
#   引数: [root: 一時フォルダのOS絶対パス]
#   戻り値: [void]
# }
func _check_valid_legacy(root: String) -> void:
	var base: String = root.path_join("valid")
	var saves: String = base.path_join("user_data/saves")
	DirAccess.make_dir_recursive_absolute(base)
	var first: LeagueStartSession = _session(base)
	var created_result: Dictionary = first.create("旧")
	_expect(created_result["ok"] as bool, "a save is created for the legacy check")
	var created: String = saves.path_join(first.current_file)
	var legacy: String = saves.path_join("league_state.json")
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(created)
	DirAccess.rename_absolute(created, legacy)
	var second: LeagueStartSession = _session(base)
	_expect(second.adoption_notice.contains("引き継ぎました"), "a valid legacy save is adopted with a notice")
	_expect(FileAccess.file_exists(saves.path_join("自動セーブ.json")), "the autosave slot is created")
	_expect(FileAccess.get_file_as_bytes(saves.path_join("自動セーブ.json")) == bytes, "the adopted autosave has the legacy content")
	_expect(FileAccess.get_file_as_bytes(legacy) == bytes, "the legacy file is unchanged")


# {
#   責務: [_check_existing_autosave: 自動セーブが既にある時は、旧セーブがあっても何もせず、両方の中身を変えないことを確かめます]
#   処理: [1: 有効な自動セーブの中身を覚える; 2: 旧セーブを別の中身にして開く; 3: 文が空で、両方の中身が変わらないことを確かめる]
#   引数: [root: 一時フォルダのOS絶対パス]
#   戻り値: [void]
# }
func _check_existing_autosave(root: String) -> void:
	var base: String = root.path_join("valid")
	var saves: String = base.path_join("user_data/saves")
	var autosave: PackedByteArray = FileAccess.get_file_as_bytes(saves.path_join("自動セーブ.json"))
	_write(saves.path_join("league_state.json"), "{\"other\": true}")
	var session: LeagueStartSession = _session(base)
	_expect(session.adoption_notice.is_empty(), "an existing autosave means nothing is adopted")
	_expect(FileAccess.get_file_as_bytes(saves.path_join("自動セーブ.json")) == autosave, "the existing autosave is never overwritten")
	_expect(FileAccess.get_file_as_string(saves.path_join("league_state.json")) == "{\"other\": true}", "the legacy file is still unchanged")


# {
#   責務: [_check_broken_legacy: 壊れた旧セーブでも部品が開き、壊れている旨の文を出し、元を変えないことを確かめます]
#   処理: [1: 壊れた内容の旧セーブだけを置く; 2: 開いて文に壊れている旨が入ることを確かめる; 3: 一覧が開けて、元の中身が変わらないことを確かめる]
#   引数: [root: 一時フォルダのOS絶対パス]
#   戻り値: [void]
# }
func _check_broken_legacy(root: String) -> void:
	var base: String = root.path_join("broken")
	var saves: String = base.path_join("user_data/saves")
	DirAccess.make_dir_recursive_absolute(saves)
	_write(saves.path_join("league_state.json"), "{ broken")
	var session: LeagueStartSession = _session(base)
	_expect(session.adoption_notice.contains("壊れていて読めません"), "a broken legacy save is reported to the user")
	var listed: bool = false
	for info: Dictionary in session.list_saves():
		if str(info["file_name"]) == "自動セーブ.json":
			listed = not (info["errors"] as Array).is_empty()
	_expect(listed, "the list opens and shows the adopted copy as broken")
	_expect(FileAccess.get_file_as_string(saves.path_join("league_state.json")) == "{ broken", "the broken legacy file is unchanged")


# {
#   責務: [_check_no_revival: 引き継ぎ済みの旧セーブは、利用者が自動セーブを消しても画面を開くたびに複製されないことを確かめます。旧ファイルの中身が変わった時だけ、もう一度引き継ぐことも確かめます]
#   処理: [1: 旧セーブを作って引き継ぐ; 2: 自動セーブを消して開き直し、複製されず一覧にも増えないことを確かめる; 3: 旧ファイルの中身を変えて開き、自動セーブが無いので引き継がれることを確かめる; 4: 開き直しても二度目は引き継がないことを確かめる]
#   引数: [root: 一時フォルダのOS絶対パス]
#   戻り値: [void: 検査結果を数えます]
# }
func _check_no_revival(root: String) -> void:
	var base: String = root.path_join("revive")
	var saves: String = base.path_join("user_data/saves")
	var autosave: String = saves.path_join("自動セーブ.json")
	var legacy: String = saves.path_join("league_state.json")
	DirAccess.make_dir_recursive_absolute(base)
	var first: LeagueStartSession = _session(base)
	_expect(first.create("旧").get("ok", false) as bool, "a save is created for the revival check")
	var created: String = saves.path_join(first.current_file)
	DirAccess.rename_absolute(created, legacy)
	var adopted: LeagueStartSession = _session(base)
	_expect(adopted.adoption_notice.contains("引き継ぎました"), "the legacy save is adopted once")
	_expect(adopted.list_saves().size() == 2, "the adoption marker is not listed (only the legacy file and the autosave are)")
	DirAccess.remove_absolute(autosave)
	var reopened: LeagueStartSession = _session(base)
	_expect(reopened.adoption_notice.is_empty(), "a deleted autosave is not revived from the unchanged legacy file")
	_expect(not FileAccess.file_exists(autosave), "reopening does not recreate the deleted autosave")
	_expect(FileAccess.file_exists(legacy), "the legacy file is kept after reopening")
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(legacy)
	var changed: FileAccess = FileAccess.open(legacy, FileAccess.WRITE)
	changed.store_buffer(bytes + PackedByteArray([10]))
	changed.close()
	var newer: LeagueStartSession = _session(base)
	_expect(not newer.adoption_notice.is_empty() and FileAccess.file_exists(autosave), "a changed legacy file is adopted again when no autosave exists")
	_expect(FileAccess.get_file_as_bytes(legacy) == bytes + PackedByteArray([10]), "the changed legacy file is unchanged by adoption")
	var again: LeagueStartSession = _session(base)
	_expect(again.adoption_notice.is_empty(), "the second open does not adopt again")
