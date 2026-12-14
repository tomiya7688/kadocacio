# {
#   責務: [TeamJsonRepository: 呼び出し元が指定したルートからチームを読み、有効チームと診断を一覧へまとめます]
#   フィールド: []
# }
class_name TeamJsonRepository
extends RefCounted


# {
#   責務: [load_file: 指定ルート内の一ファイルを、相対source付きのチーム読込経路へ渡します]
#   処理: [1: パスとルートの区切り・親参照を正規化します; 2: 字句上ルート外なら拒否します; 3: 相対sourceでファイル読込を呼びます]
#   引数: [path: 対象ファイルのOS絶対パスまたはGodot仮想パス; root: 呼び出し元が許可したチームフォルダのOS絶対パスまたはGodot仮想パス]
#   戻り値: [TeamLoadResult: 成功時は定義、失敗時は診断です。リンク先まで保証するセキュリティsandboxではありません]
# }
func load_file(path: String, root: String) -> TeamLoadResult:
	# 区切り直後まで比較し、同じ接頭辞を持つ兄弟フォルダを許可しません。
	var absolute: String = _absolute_path(path)
	var base: String = _absolute_path(root).trim_suffix("/")
	if not absolute.begins_with(base + "/"):
		return TeamLoadResult.failure("outside_root", path, "$", "指定したチームフォルダの外です")
	# 元ファイルを生成・上書きせず、相対パスを旧ID互換のsourceとして渡します。
	return _read_team_file(absolute, absolute.trim_prefix(base + "/"))


# {
#   責務: [_read_team_file: 厳密JSON読込の結果を、チーム検証または読込診断へ振り分けます]
#   処理: [1: 読み取り専用でJSONを解析します; 2: エラーの出所・行を診断へ移します; 3: 正常な値だけを検証・変換へ渡します]
#   引数: [absolute: ルート内であることを確認済みのパス; source: 診断と旧ID互換に使う相対パス]
#   戻り値: [TeamLoadResult: 読込・解析失敗時は部分定義を持たず、json_read診断を一件返します]
# }
func _read_team_file(absolute: String, source: String) -> TeamLoadResult:
	# ファイル・構文エラーはチーム固有の検査へ流さず、元の位置情報を保持します。
	var document: Dictionary = StrictJsonReader.read_file(absolute)
	if not (document["error"] as String).is_empty():
		return TeamLoadResult.failure("json_read", source, "$", document["error"] as String, document["line"] as int)
	return load_payload(document["data"], source)


# {
#   責務: [load_payload: メモリ上のチームJSONを検証し、正常な入力だけを定義へ変換します]
#   処理: [1: 入力検証の診断を結果へ設定します; 2: 診断がない場合だけ定義を組み立てます]
#   引数: [payload: 未検証のJSON値; source: 入力の出所。省略時は<memory>です]
#   戻り値: [TeamLoadResult: 全検証成功時だけteamを持ちます。入力を書き換えず、部分定義を返しません]
# }
func load_payload(payload: Variant, source: String = "<memory>") -> TeamLoadResult:
	# JSONの受理と能力の換算は各専用クラスへ任せ、ここでは成功時だけ接続します。
	var result: TeamLoadResult = TeamLoadResult.new()
	result.diagnostics = TeamPayloadValidator.validate(payload, source)
	if result.diagnostics.is_empty():
		result.team = TeamPayloadDecoder.decode(payload as Dictionary, source)
	return result


# {
#   責務: [discover: 指定順のルートから探索し、優先ルートと重複を解決したカタログを返します]
#   処理: [1: 呼出単位のカタログと受理済み索引を用意します; 2: 各ルートのパス順に読込みます; 3: 読込結果をカタログへ追加します]
#   引数: [roots: 優先度の高い順のチームフォルダ一覧。空なら空カタログです]
#   戻り値: [TeamCatalog: 正常チームと診断が併存します。ルートの失敗で別ルートの正常チームを捨てません]
# }
func discover(roots: PackedStringArray) -> TeamCatalog:
	# 索引は呼出ごとに作り直し、ファイル変更後にも古い探索結果を使いません。
	var catalog: TeamCatalog = TeamCatalog.new()
	var seen_ids: Dictionary = {}
	var seen_sources: Dictionary = {}
	for root: String in roots:
		# 先行ルートを後続で上書きせず、各ルート内だけパスを並べ替えます。
		var base: String = _absolute_path(root).trim_suffix("/")
		for path: String in _discover_json_paths(base, catalog.diagnostics):
			_append_loaded_team(load_file(path, base), base, catalog, seen_ids, seen_sources)
	return catalog


# {
#   責務: [_append_loaded_team: 読込結果を一件受理し、カタログと重複検査の索引を一緒に更新します]
#   処理: [1: 読込診断を残し無効結果は除外します; 2: 受理済みID・sourceとの競合を判定します; 3: 受理したチームだけ略称と索引を補います]
#   引数: [loaded: 一ファイルの検証・変換結果; root: 正規化済みの探索ルート; catalog: 組立中の一覧; seen_ids: 受理済みIDからルートへの索引; seen_sources: 受理済み相対sourceの集合]
#   戻り値: [void: 正常チームを追加し、同一ルートのID重複だけを診断します。隠れたsourceのIDは予約しません]
# }
func _append_loaded_team(loaded: TeamLoadResult, root: String, catalog: TeamCatalog, seen_ids: Dictionary, seen_sources: Dictionary) -> void:
	# 不正ファイルも診断に残しますが、部分チームやそのIDを予約しません。
	catalog.diagnostics.append_array(loaded.diagnostics)
	if not loaded.is_valid():
		return
	var team: TeamDefinition = loaded.team
	# 同一ルートの重複はエラー、別ルートでの同IDは意図した上書きとして隠します。
	if seen_ids.has(team.team_id):
		if seen_ids[team.team_id] == root:
			catalog.diagnostics.append(TeamDataDiagnostic.new("duplicate_team_id", team.source, "チームID", "同一フォルダでチームIDが重複: " + team.team_id))
		return
	# IDを新規発行した同名sourceでも、先行ルートのファイルが優先されます。
	if seen_sources.has(team.source):
		return
	seen_ids[team.team_id] = root
	seen_sources[team.source] = true
	if team.short_name.is_empty():
		team.short_name = _default_short_name(team.name)
	catalog.teams.append(team)


# {
#   責務: [_default_short_name: 略称未指定時の表示名をPythonの探索規則に合わせて補います]
#   処理: [1: kadokaを含む名前はKADにします; 2: それ以外は先頭三文字を使用します]
#   引数: [team_name: 読込済みのチーム名]
#   戻り値: [String: 元JSONへ書き込まない表示用の既定略称です]
# }
static func _default_short_name(team_name: String) -> String:
	# 明示略称を上書きしないよう、空の場合だけ呼び出します。
	return "KAD" if "kadoka" in team_name.to_lower() else team_name.substr(0, 3)


# {
#   責務: [_absolute_path: OS絶対パスまたはGodot仮想パスの区切り・親参照を揃えます]
#   処理: [1: Windows区切りを統一します; 2: 仮想パスを実パスへ展開して親参照を整理します]
#   引数: [path: 呼び出し元が渡すOS絶対パス、res://またはuser://のパス。通常の相対パスを解決する入口ではありません]
#   戻り値: [String: リンクの実体を解決しない正規化パスです。I/Oは行いません]
# }
static func _absolute_path(path: String) -> String:
	# 同じ計算をファイル読込と探索で共有し、字句境界の判定を揃えます。
	return ProjectSettings.globalize_path(path.replace("\\", "/")).simplify_path()


# {
#   責務: [_discover_json_paths: 一ルートのリンクでないJSONパスを探索し、大文字小文字を無視した順番へ揃えます]
#   処理: [1: 再帰探索でパスと読込診断を集めます; 2: 収集したパスを一度だけ並べ替えます]
#   引数: [root: 正規化済みの探索ルート; diagnostics: フォルダ読込失敗の追加先]
#   戻り値: [Array[String]: 受理順を決めるJSONパス一覧です。正常ファイルは後段で一度ずつ読みます]
# }
func _discover_json_paths(root: String, diagnostics: Array[TeamDataDiagnostic]) -> Array[String]:
	# フォルダ単位の失敗診断を残してから、全パスの順序を決めます。
	var paths: Array[String] = []
	_collect_json_paths(root, paths, diagnostics)
	paths.sort_custom(_json_path_before)
	return paths


# {
#   責務: [_json_path_before: チームJSONパスの大文字小文字を無視した順序を比較します]
#   処理: [1: 小文字化したパスを辞書順で比較します]
#   引数: [left: 左のパス; right: 右のパス]
#   戻り値: [bool: 左が先の場合はtrueです。同じ小文字表記の並び順は新たに定義しません]
# }
static func _json_path_before(left: String, right: String) -> bool:
	# 一ルート内で共通の絶対接頭辞を含むため、相対パス順と同じ結果になります。
	return left.to_lower() < right.to_lower()


# {
#   責務: [_collect_json_paths: 一フォルダとそのリンクでない子フォルダからJSONパスを読み集めます]
#   処理: [1: 開けないフォルダの診断を追加します; 2: リンクでないJSONファイルを収集します; 3: リンクでない子フォルダを再帰探索します]
#   引数: [folder: 探索するフォルダ; paths: JSONパスの追加先; diagnostics: 読込失敗診断の追加先]
#   戻り値: [void: パスと診断だけを追加し、チームの解析・生成・保存は行いません]
# }
func _collect_json_paths(folder: String, paths: Array[String], diagnostics: Array[TeamDataDiagnostic]) -> void:
	# 不明なフォルダを作成せず、読めない事実をカタログへ返します。
	var directory: DirAccess = DirAccess.open(folder)
	if directory == null:
		diagnostics.append(TeamDataDiagnostic.new("directory_read", folder, "$", "チームフォルダを読み込めません"))
		return
	# 拡張子は大小文字を許容し、リンクを辿る循環や別領域の探索を避けます。
	for file: String in directory.get_files():
		var path: String = folder.path_join(file)
		if file.get_extension().to_lower() == "json" and not directory.is_link(file):
			paths.append(path)
	for child: String in directory.get_directories():
		if not directory.is_link(child):
			_collect_json_paths(folder.path_join(child), paths, diagnostics)
