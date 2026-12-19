# {
#   責務: [team_json_repository_tests: 隔離したファイルでチーム読込の範囲・優先ルート・診断・原本不変を検査します]
#   フィールド: [_failures: 不成立の検査数; _assertions: 実行した検査数; _fixture_root: このプロセス専用の試験フォルダ; _created_files: 作成した試験ファイル; _created_folders: 作成順の試験フォルダ; _fingerprints: 試験前の各ファイルのSHA-256]
# }
extends SceneTree

var _failures: int = 0
var _assertions: int = 0
var _fixture_root: String = ""
var _created_files: Array[String] = []
var _created_folders: Array[String] = []
var _fingerprints: Dictionary = {}


# {
#   責務: [_initialize: 独立した試験データの作成・検査・後片付けを順に実行します]
#   処理: [1: 試験データを準備します; 2: 準備成功時だけ読込と探索を検査します; 3: 原本照合と後片付けを行い終了します]
#   引数: []
#   戻り値: [void: 完了マーカーと終了コードへ検査結果を反映します]
# }
func _initialize() -> void:
	# チーム原本・ユーザーセーブではなく、ログ内のプロセス固有フォルダだけを使います。
	if _prepare_fixtures():
		var repository: TeamJsonRepository = TeamJsonRepository.new()
		_test_file_boundaries(repository)
		_test_file_diagnostics(repository)
		_test_root_precedence(repository)
		_test_invalid_catalogs(repository)
		_test_original_files()
	_cleanup_fixtures()
	print("KADOCALCIO_TEAM_REPOSITORY_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_prepare_fixtures: パス・重複・優先順の検査に必要な独立ファイルを用意します]
#   処理: [1: 固有フォルダと子フォルダを作成します; 2: 正常・不正・非JSONのファイルを保存します]
#   引数: []
#   戻り値: [bool: 全ファイルを準備できた場合だけtrueです。失敗時は検査へ進みません]
# }
func _prepare_fixtures() -> bool:
	# 固定のログ配下に、既存フォルダと重ならない試験領域を作ります。
	_fixture_root = ProjectSettings.globalize_path("res://../user_data/logs/godot").simplify_path().path_join("repository-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	for relative: String in ["", "user", "user/nested", "bundled", "invalid"]:
		if not _create_fixture_folder(relative):
			return false
	# 先行ルートのIDとsourceを別々に競合させ、隠れたチームのIDは予約させません。
	return (
		_write_fixture("user/nested/UPPER.JSON", _payload("team:shared", "夕張KADOKA"))
		and _write_fixture("user/same_source.json", _payload("team:user", "蜜柑山学園"))
		and _write_fixture("user/z_duplicate.json", _payload("team:shared", "重複チーム"))
		and _write_fixture("bundled/a_id_override.json", _payload("team:shared", "同梱チーム"))
		and _write_fixture("bundled/same_source.json", _payload("team:hidden", "同名source"))
		and _write_fixture("bundled/z_visible.json", _payload("team:hidden", "明示略称のチーム", "明示"))
		and _write_fixture("invalid/invalid_team.json", {"選手一覧": []})
		and _write_fixture_text("user/broken.json", "{\n\"選手一覧\": [}")
		and _write_fixture_text("user/nested/ignored.txt", "not a JSON document")
	)


# {
#   責務: [_create_fixture_folder: 固有試験領域のフォルダを一つ作成し、後片付け対象へ登録します]
#   処理: [1: 既存フォルダとの衝突を拒否します; 2: 作成に成功したパスだけを記録します]
#   引数: [relative: 固有試験領域内の固定相対パス。空なら領域のルートです]
#   戻り値: [bool: 新規作成に成功すればtrue。失敗は検査結果にも記録します]
# }
func _create_fixture_folder(relative: String) -> bool:
	# 存在するフォルダを引き継いで削除することを防ぎます。
	var path: String = _fixture_root if relative.is_empty() else _fixture_root.path_join(relative)
	var created: bool = not DirAccess.dir_exists_absolute(path) and DirAccess.make_dir_absolute(path) == OK
	_expect(created, "create isolated folder: " + relative)
	if created:
		_created_folders.append(path)
	return created


# {
#   責務: [_payload: ファイル境界の検査に使う最小の有効チームJSON値を組み立てます]
#   処理: [1: GK一人とフィールド六人を用意します; 2: 指定したID・名前・略称を設定します]
#   引数: [team_id: 重複検査用ID; team_name: 表示名; short_name: 明示略称。空なら探索時に補われます]
#   戻り値: [Dictionary: 他の試験と可変値を共有しない有効チームです]
# }
func _payload(team_id: String, team_name: String, short_name: String = "") -> Dictionary:
	# 能力は既定値に任せ、ファイル探索に無関係な大量データは作りません。
	var players: Array[Dictionary] = []
	for index: int in 7:
		players.append({"選手名": "選手%d" % index, "ポジションX": index + 1, "ポジションY": 11 if index == 0 else 8})
	return {"チームID": team_id, "チーム情報": {"チーム名": team_name, "チームの略称": short_name}, "選手一覧": players}


# {
#   責務: [_write_fixture: 試験用JSON値を独立ファイルへ保存します]
#   処理: [1: JSON本文へ変換し、試験用の書込入口へ渡します]
#   引数: [relative: 固有領域内の固定相対パス; payload: 試験用JSON値]
#   戻り値: [bool: 保存に成功した場合だけtrueです]
# }
func _write_fixture(relative: String, payload: Dictionary) -> bool:
	# データモデルの読込・保存とは接続せず、検査入力だけを生成します。
	return _write_fixture_text(relative, JSON.stringify(payload))


# {
#   責務: [_write_fixture_text: 試験入力の本文を保存し、ハッシュと後片付け対象を登録します]
#   処理: [1: 既存ファイルを上書きせず新規作成します; 2: 本文を保存して閉じます; 3: 原本照合用のハッシュを記録します]
#   引数: [relative: 固有領域内の固定相対パス; text: 正常または意図的に不正な試験本文]
#   戻り値: [bool: 書込みまで成功すればtrue。開けない場合はfalseです]
# }
func _write_fixture_text(relative: String, text: String) -> bool:
	# 後片付けはこの入口で作成したファイルだけに限定します。
	var path: String = _fixture_root.path_join(relative)
	if FileAccess.file_exists(path):
		_expect(false, "fixture already exists: " + relative)
		return false
	var output: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if output == null:
		_expect(false, "open fixture: " + relative)
		return false
	_created_files.append(path)
	output.store_string(text)
	var saved: bool = output.get_error() == OK
	output.close()
	_expect(saved, "write fixture: " + relative)
	if saved:
		_fingerprints[path] = FileAccess.get_sha256(path)
	return saved


# {
#   責務: [_test_file_boundaries: 混在区切り・相対source・ルート外拒否の契約を検査します]
#   処理: [1: ルート内パスの区切りと親参照を正規化して読みます; 2: 実在するルート外ファイルとルートそのものを拒否させます]
#   引数: [repository: 読み取り専用の検査対象]
#   戻り値: [void: 受理範囲またはsourceが異なる場合は失敗を記録します]
# }
func _test_file_boundaries(repository: TeamJsonRepository) -> void:
	# 二種類の区切りと末尾スラッシュでも、同じ相対sourceを返す必要があります。
	var root: String = _fixture_root.path_join("user")
	var loaded: TeamLoadResult = repository.load_file(root.path_join("nested/../nested/UPPER.JSON").replace("/", "\\"), root + "/")
	_expect(loaded.is_valid(), "normalized path accepted")
	if loaded.is_valid():
		_expect(loaded.team.source == "nested/UPPER.JSON", "normalized relative source")
	# 単なる接頭辞一致や親参照で、別ルートの実在ファイルへ到達できてはいけません。
	for outside: String in [root, root.path_join("../bundled/a_id_override.json"), _fixture_root.path_join("bundled/a_id_override.json")]:
		var rejected: TeamLoadResult = repository.load_file(outside, root)
		_expect(not rejected.is_valid() and rejected.team == null, "outside path has no definition")
		_expect(rejected.diagnostics.size() == 1 and rejected.diagnostics[0].code == "outside_root", "outside path rejected before reading")
	var prefix_only: TeamLoadResult = repository.load_file(root.path_join("nested/UPPER.JSON"), root.trim_suffix("r"))
	_expect(prefix_only.diagnostics[0].code == "outside_root", "directory boundary, not string prefix")


# {
#   責務: [_test_file_diagnostics: 読込・構文・チーム検証の失敗が診断と無効結果になることを検査します]
#   処理: [1: 存在しないファイルと壊れたJSONを読みます; 2: 有効JSONでも無効な編成を拒否させます]
#   引数: [repository: 読み取り専用の検査対象]
#   戻り値: [void: 診断のコード・出所・行または部分定義に相違があれば失敗を記録します]
# }
func _test_file_diagnostics(repository: TeamJsonRepository) -> void:
	# ファイルI/O失敗の位置不明0と、本文エラーの1始まり行を混同しません。
	var root: String = _fixture_root.path_join("user")
	var missing: TeamLoadResult = repository.load_file(root.path_join("missing.json"), root)
	_expect(not missing.is_valid() and missing.team == null, "missing file has no definition")
	_expect(missing.diagnostics[0].code == "json_read" and missing.diagnostics[0].source == "missing.json" and missing.diagnostics[0].line == 0, "missing file diagnostic")
	var broken: TeamLoadResult = repository.load_file(root.path_join("broken.json"), root)
	_expect(not broken.is_valid() and broken.team == null, "broken JSON has no definition")
	_expect(broken.diagnostics[0].code == "json_read" and broken.diagnostics[0].source == "broken.json" and broken.diagnostics[0].line == 2, "JSON diagnostic source and line")
	# 解析成功をチーム成功と取り違えず、編成診断を元の順に返します。
	var invalid_root: String = _fixture_root.path_join("invalid")
	var invalid: TeamLoadResult = repository.load_file(invalid_root.path_join("invalid_team.json"), invalid_root)
	_expect(not invalid.is_valid() and invalid.team == null, "invalid team has no partial definition")
	_expect(_diagnostic_codes(invalid.diagnostics) == ["starter_count", "goalkeeper_required"], "validation diagnostics propagated in order")


# {
#   責務: [_test_root_precedence: 先行ルートのID・source優先と同一ルート重複の意味を検査します]
#   処理: [1: ユーザー優先で探索します; 2: 明示・自動略称と診断順を確認します; 3: ルート順を反転して優先結果を確認します]
#   引数: [repository: 読み取り専用の検査対象]
#   戻り値: [void: 受理順・ID予約・略称・診断の相違があれば失敗を記録します]
# }
func _test_root_precedence(repository: TeamJsonRepository) -> void:
	# 隠れたsourceのIDを予約すると、後続の別sourceまで消えるため三チームを要求します。
	var user_root: String = _fixture_root.path_join("user")
	var bundled_root: String = _fixture_root.path_join("bundled")
	var catalog: TeamCatalog = repository.discover(PackedStringArray([user_root, bundled_root]))
	_expect(_team_sources(catalog) == ["nested/UPPER.JSON", "same_source.json", "z_visible.json"], "first root wins ID and source without reserving hidden ID")
	_expect(_diagnostic_codes(catalog.diagnostics) == ["json_read", "duplicate_team_id"], "same-root duplicate and read diagnostics in path order")
	if catalog.teams.size() == 3:
		_expect(catalog.teams[0].short_name == "KAD", "kadoka default short name matches Python")
		_expect(catalog.teams[1].short_name == "蜜柑山", "Japanese default short name")
		_expect(catalog.teams[2].short_name == "明示", "explicit short name retained")
	# ルート順が逆なら、同じID・sourceでも同梱側を優先します。
	var reversed: TeamCatalog = repository.discover(PackedStringArray([bundled_root, user_root]))
	_expect(_team_sources(reversed) == ["a_id_override.json", "same_source.json"], "reversed root priority")
	_expect(_diagnostic_codes(reversed.diagnostics) == ["duplicate_team_id", "json_read"], "same-root duplicates differ from cross-root overrides")


# {
#   責務: [_test_invalid_catalogs: 空のルート一覧と読めないルートでもカタログの成功値を捏造しないことを検査します]
#   処理: [1: 空の探索入力を確認します; 2: 実在ルートに欠落ルートを続けて診断と正常チームの併存を確認します]
#   引数: [repository: 読み取り専用の検査対象]
#   戻り値: [void: 空入力または部分成功の扱いに相違があれば失敗を記録します]
# }
func _test_invalid_catalogs(repository: TeamJsonRepository) -> void:
	# 空入力はエラーを作らず、ルートの読込失敗は別の正常ルートを捨てません。
	var empty: TeamCatalog = repository.discover(PackedStringArray())
	_expect(empty.teams.is_empty() and empty.diagnostics.is_empty(), "empty roots")
	var mixed: TeamCatalog = repository.discover(PackedStringArray([_fixture_root.path_join("user"), _fixture_root.path_join("missing")]))
	_expect(mixed.teams.size() == 2, "valid teams survive unreadable root")
	_expect(_diagnostic_codes(mixed.diagnostics) == ["json_read", "duplicate_team_id", "directory_read"], "directory failure follows earlier diagnostics")


# {
#   責務: [_team_sources: カタログの受理順を比較するため相対sourceだけを取り出します]
#   処理: [1: チームの順番を保ってsourceを集めます]
#   引数: [catalog: 探索結果]
#   戻り値: [Array[String]: 正常チームの相対source一覧です]
# }
func _team_sources(catalog: TeamCatalog) -> Array[String]:
	# チーム名ではなくファイルの受理順を比較します。
	var sources: Array[String] = []
	for team: TeamDefinition in catalog.teams:
		sources.append(team.source)
	return sources


# {
#   責務: [_diagnostic_codes: 診断の順番を保って識別コードを取り出します]
#   処理: [1: 各診断のコードを順に集めます]
#   引数: [diagnostics: 検査対象の診断一覧]
#   戻り値: [Array[String]: 診断コードの一覧です]
# }
func _diagnostic_codes(diagnostics: Array[TeamDataDiagnostic]) -> Array[String]:
	# 詳細文言に依存せず、失敗の分類と順番を確認します。
	var codes: Array[String] = []
	for diagnostic: TeamDataDiagnostic in diagnostics:
		codes.append(diagnostic.code)
	return codes


# {
#   責務: [_test_original_files: 読込と探索が正常・不正・無視対象のファイルを書き換えないことを検査します]
#   処理: [1: 作成時のハッシュと現在のハッシュを照合します]
#   引数: []
#   戻り値: [void: 変更・消失を試験失敗へ反映します]
# }
func _test_original_files() -> void:
	# 正常ファイルだけでなく、不正JSONや非JSONの原本も保護します。
	for path: String in _fingerprints:
		_expect(FileAccess.get_sha256(path) == (_fingerprints[path] as String), "read-only fixture: " + path.get_file())


# {
#   責務: [_cleanup_fixtures: このプロセスが作成した試験ファイルと空フォルダだけを片付けます]
#   処理: [1: 登録したファイルを削除します; 2: 作成順の逆に空フォルダを削除します]
#   引数: []
#   戻り値: [void: 削除失敗は検査結果へ反映し、未知ファイルの再帰削除は行いません]
# }
func _cleanup_fixtures() -> void:
	# 固有領域内かを最後に確認し、ログ親・ユーザーデータへ削除を広げません。
	for path: String in _created_files:
		_expect(path.begins_with(_fixture_root + "/") and DirAccess.remove_absolute(path) == OK, "remove own fixture: " + path.get_file())
	for index: int in range(_created_folders.size() - 1, -1, -1):
		var folder: String = _created_folders[index]
		_expect((folder == _fixture_root or folder.begins_with(_fixture_root + "/")) and DirAccess.remove_absolute(folder) == OK, "remove own empty folder")


# {
#   責務: [_expect: 一つの検査結果を集計し、不成立の条件を報告します]
#   処理: [1: 検査数を増やします; 2: 不成立なら失敗数と条件名を記録します]
#   引数: [condition: 成立が必要な条件; detail: 失敗時に確認する条件名]
#   戻り値: [void: 終了時の判定に使う集計値を更新します]
# }
func _expect(condition: bool, detail: String) -> void:
	# エラーがあっても後片付けへ進み、失敗を成功へ置き換えません。
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("Team repository assertion: " + detail)
