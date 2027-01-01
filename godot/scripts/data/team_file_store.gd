# {
#   責務: [TeamFileStore: 呼び出し元が指定したチームフォルダの中で、チームJSONの保存・改名・フォルダ移動・削除・一覧を行います。画面には依存しません]
#   フィールド: [_root: 操作を許可するチームフォルダのOS絶対パス（末尾の/なし）; _reference_files: 旧ID置換の対象として呼び出し元が渡したJSONの絶対パス一覧; reserved_roots: 読込側でこのフォルダより優先されるチームフォルダ。同じ相対パスは保存先に選びません; resume_relatives: 前回の部分保存で作ったファイルの相対パス一覧。同じIDのものだけ、再保存で上書き・回収します; remove_file: 保存で消す時に使う削除の実装（空ならDirAccess.remove_absolute。試験で失敗を起こすために差し替えます）]
# }
class_name TeamFileStore
extends RefCounted

const OUTSIDE_SAVE: String = "teamsフォルダ外へは保存できません"
const OUTSIDE_OPERATION: String = "teamsフォルダ外は操作できません"
const OUTSIDE_LIST: String = "teamsフォルダ外は表示できません"
const NOT_JSON: String = "JSONファイルだけを操作できます"
const DEFAULT_TEMPORARY_SUFFIX: String = ".tmp"
const DEFAULT_BACKUP_SUFFIX: String = ".bak"
const NOT_FOUND: String = "ファイルがありません（フォルダは削除できません）"
const SOURCE_MISSING: String = "元のファイルがありません（フォルダや存在しないパスは指定できません）"

var _root: String = ""
var _reference_files: PackedStringArray = PackedStringArray()
var reserved_roots: PackedStringArray = PackedStringArray()
var resume_relatives: PackedStringArray = PackedStringArray()
var remove_file: Callable = Callable()


# {
#   責務: [_init: 操作対象のチームフォルダと、旧ID置換の対象ファイルを受け取ります]
#   処理: [1: ルートのOS絶対パスを区切り統一して保持します; 2: 置換対象の一覧を複製して保持します]
#   引数: [root_dir: チームフォルダのOS絶対パスまたはuser://等の仮想パス; reference_files: 旧IDを置換してよいJSONの絶対パス一覧。呼び出し元が決めます]
#   戻り値: [void: 生成時点ではファイルを作成・変更しません]
# }
func _init(root_dir: String = "", reference_files: PackedStringArray = PackedStringArray()) -> void:
	# 仮想パスは実パスへ変換し、以後の比較を実パスだけで行えるようにします。
	_root = ProjectSettings.globalize_path(root_dir.replace("\\", "/")).simplify_path().trim_suffix("/")
	_reference_files = reference_files.duplicate()


# {
#   責務: [root_path: このストアが操作するチームフォルダの実パスを返します]
#   処理: [1: 保持しているルートを返します]
#   引数: []
#   戻り値: [String: 末尾の/を含まないOS絶対パス]
# }
func root_path() -> String:
	# 呼び出し元が試験で期待パスと比べられるよう、内部の表現をそのまま返します。
	return _root


# {
#   責務: [save: チームpayloadを保存し、必要なら改名・フォルダ移動を行います。旧IDを新IDへ置き換えます]
#   処理: [1: 元ファイルがあるか何も書く前に確かめます; 2: 所属リーグ欄を消し永続IDを用意します; 3: 元ファイルの位置とフォルダを決めます; 4: 同名か、reserved_rootsに同じ相対パスがあれば番号を付けて候補を決めます（元ファイル自身の名前は変えません。前回の部分保存で同じIDのファイルは上書きできます）; 5: 一時ファイルへ書いてから置き換えます; 6: 成功後に旧ファイルを消し、同じIDの部分保存ファイルを回収してから、旧IDを置換します]
#   引数: [payload: 保存するチーム辞書。この関数の中で「所属リーグ」を削除し、チームIDと別名を書き込みます（Pythonと同じ）; source_relative: 元ファイルのteamsからの相対パス。空なら新規保存; folder_name: 保存先フォルダ名。nullなら元ファイルのフォルダ、なければ直下]
#   戻り値: [Dictionary: ok・path（保存先の相対パス）・id（永続ID）・error（失敗時の説明）・references（旧ID置換の結果）・leftover（置き換えの後に消せず残した退避先などのOS絶対パス。通常は空）。失敗時は元ファイルを残します]
#   補足: [元ファイルが無い、またはフォルダの時は何も書かずに失敗します。Pythonは新しいファイルを書いてから削除で失敗するため、ここは既知の差です]
# }
func save(payload: Dictionary, source_relative: String = "", folder_name: Variant = null) -> Dictionary:
	# Python参照と同じ順で処理し、途中で失敗しても元ファイルを消さない順序にします。
	var old_rel: String = ""
	if not source_relative.is_empty():
		var checked_source: Dictionary = _check_file(source_relative)
		if not checked_source["ok"]:
			return _save_failure(checked_source["error"] as String)
		old_rel = checked_source["path"]
		# 元がフォルダや存在しないパスなら、新しいファイルを書く前に止めます。
		if not FileAccess.file_exists(_absolute(old_rel)):
			return _save_failure(SOURCE_MISSING)
	var info_value: Variant = payload.get("チーム情報", null)
	if info_value is Dictionary:
		(info_value as Dictionary).erase("所属リーグ")
	var old_legacy: String = TeamIdentity.legacy_team_id(old_rel) if not old_rel.is_empty() else ""
	var identity: Dictionary = TeamIdentity.ensure_team_identity(payload, old_legacy)
	if not identity["ok"]:
		return _save_failure(identity["error"] as String)
	var folder_rel: String = old_rel.get_base_dir() if not old_rel.is_empty() else ""
	if folder_name != null:
		var folder: Dictionary = TeamEditorFilename.safe_team_folder(folder_name)
		if not folder["ok"]:
			return _save_failure(folder["error"] as String)
		folder_rel = folder["path"]
	if _has_link(folder_rel.split("/", false)):
		return _save_failure(OUTSIDE_SAVE)
	var folder_abs: String = _absolute(folder_rel)
	# 保存先（ルートを含む）を作り、作れなければ失敗として元ファイルに触れません。
	DirAccess.make_dir_recursive_absolute(folder_abs)
	if not DirAccess.dir_exists_absolute(folder_abs):
		return _save_failure("保存先フォルダを作成できません")
	var name_value: Variant = null
	if info_value is Dictionary:
		name_value = (info_value as Dictionary).get("チーム名", null)
	var base_name: String = TeamEditorFilename.safe_team_filename(name_value)
	var candidate: String = _join(folder_rel, base_name)
	# 元ファイルのフォルダの一覧を、同じ実体かどうかの判定に使います。元がなければ空です。
	var old_parent: String = old_rel.get_base_dir()
	var old_listing: PackedStringArray = _listed_names(old_parent) if not old_rel.is_empty() else PackedStringArray()
	var counter: int = 2
	# フォルダや壊れたリンクの名前も使用中として数え、リンク先へ書き込まないようにします。
	# 優先される場所と同じ相対パスは読込側で隠れるため、使用中として扱います。
	while _is_blocked(candidate, old_rel, old_listing, identity["id"] as String):
		candidate = _join(folder_rel, "%s (%d).json" % [base_name.left(base_name.length() - 5), counter])
		counter += 1
	var written: Dictionary = write_json_atomic(_absolute(candidate), payload)
	if not written["ok"]:
		return _save_result(false, "", "", written["error"] as String, {}, written["kept"] as Array)
	var leftover: Array = written["kept"] as Array
	# 旧名が今も別のファイルとして残っている時だけ消します。Windowsで大文字小文字だけ違う同じファイルは消しません。
	if not old_rel.is_empty() and old_rel != candidate:
		var fresh: PackedStringArray = _listed_names(old_parent)
		if FileAccess.file_exists(_absolute(old_rel)) and fresh.has(old_rel.get_file()) and not is_same_entry(candidate, old_rel, fresh):
			if _remove_path(_absolute(old_rel)) != OK:
				return _save_result(false, candidate, identity["id"] as String, "旧ファイルを削除できません", {}, leftover)
	# 旧ファイルの削除まで済んだので、前回の部分保存のうち同じIDのファイルを回収します。消せないものは退避先として残します。
	leftover.append_array(_remove_resumes(candidate, identity["id"] as String))
	var references: Dictionary = {"updated": PackedStringArray(), "skipped": []}
	if not old_legacy.is_empty():
		references = TeamReferenceUpdater.replace_in_files(_reference_files, old_legacy, identity["id"] as String)
	return _save_result(true, candidate, identity["id"] as String, "", references, leftover)


# {
#   責務: [_is_reserved: 相対パスが、優先されるチームフォルダで使われているかを返します]
#   処理: [1: reserved_rootsの各フォルダで、同じ相対パスの項目を調べます]
#   引数: [relative: teamsフォルダからの相対パス]
#   戻り値: [bool: どれかにあればtrue。ファイルは変更しません]
# }
func _is_reserved(relative: String) -> bool:
	for root: String in reserved_roots:
		if _is_taken(ProjectSettings.globalize_path(root).path_join(relative)):
			return true
	return false


# {
#   責務: [_is_blocked: 保存の候補名が使えないかを返します。元ファイルと同じ実体と、前回の部分保存で同じIDのファイルは使えるものとします]
#   処理: [1: 元ファイルと同じ実体なら使えるとします; 2: 優先されるフォルダで使われていれば使えないとします; 3: 使用中でも前回の部分保存で同じIDのファイルなら使えるとします]
#   引数: [candidate: 候補の相対パス; old_rel: 元ファイルの相対パス（空なら元なし）; old_listing: 元のフォルダ直下の名前; team_id: 今回のチームID]
#   戻り値: [bool: 使えない（別の使用中）ならtrue。ファイルは変更しません]
# }
func _is_blocked(candidate: String, old_rel: String, old_listing: PackedStringArray, team_id: String) -> bool:
	if is_same_entry(candidate, old_rel, old_listing):
		return false
	if _is_reserved(candidate):
		return true
	return _is_taken(_absolute(candidate)) and not _is_resume_target(candidate, team_id)


# {
#   責務: [_is_resume_target: 候補が前回の部分保存のファイルと同じ実体で、今回と同じIDなのかを返します]
#   処理: [1: 部分保存の一覧から候補と同じ実体のものを探します（大文字小文字だけの違いも同じ実体とみなします）; 2: 見つかったファイルが同じIDかを確かめます]
#   引数: [candidate: 候補の相対パス; team_id: 今回のチームID]
#   戻り値: [bool: 上書きや回収の対象ならtrue]
# }
func _is_resume_target(candidate: String, team_id: String) -> bool:
	var match: String = _matching_resume(candidate)
	return not match.is_empty() and _is_resumable(match, team_id)


# {
#   責務: [_matching_resume: 候補と同じ実体の部分保存のファイルの相対パスを返します]
#   処理: [1: 候補のフォルダの直下の名前を一度だけ列挙します; 2: 部分保存の一覧を順に、is_same_entryで候補と同じ実体かを比べます]
#   引数: [candidate: 候補の相対パス]
#   戻り値: [String: 見つかった部分保存の相対パス。無ければ空]
# }
func _matching_resume(candidate: String) -> String:
	if resume_relatives.is_empty():
		return ""
	var listed: PackedStringArray = _listed_names(candidate.get_base_dir())
	for relative: String in resume_relatives:
		if is_same_entry(candidate, relative, listed):
			return relative
	return ""


# {
#   責務: [_is_resumable: 相対パスのファイルが通常のチームJSONで、今回と同じチームIDかを返します。ファイルは変更しません]
#   処理: [1: 相対パスを検証し、リンクやフォルダを除きます; 2: JSONを厳密に読み、保存されたチームIDを TeamIdentity.normalize_team_id で検証・正規化します; 3: 正規化後のIDが今回のIDと同じかを比べます。読めない・不正・空・別IDは偽とします]
#   引数: [relative: teamsからの相対パス; team_id: 今回のチームID（保存時に正規化済み）]
#   戻り値: [bool: 同じIDの通常ファイルならtrue]
# }
func _is_resumable(relative: String, team_id: String) -> bool:
	if team_id.is_empty():
		return false
	var checked: Dictionary = _check_file(relative)
	if not checked["ok"]:
		return false
	var absolute: String = _absolute(checked["path"] as String)
	if not FileAccess.file_exists(absolute):
		return false
	var document: Dictionary = StrictJsonReader.read_file(absolute)
	if not (document["error"] as String).is_empty():
		return false
	var data: Variant = document["data"]
	if not (data is Dictionary):
		return false
	# 前後の空白は同じIDとして扱うため、比べる前に正規化します。不正なIDは拒否されます。
	var stored: Dictionary = TeamIdentity.normalize_team_id((data as Dictionary).get(TeamIdentity.ID_KEY, ""))
	return (stored["ok"] as bool) and ((stored["id"] as String) == team_id)


# {
#   責務: [_remove_resumes: 前回の部分保存のうち、今回のIDと同じファイルを消します。保存先と同じ実体のファイルは消しません]
#   処理: [1: 部分保存の一覧を順に見ます; 2: 保存先と同じ実体（大文字小文字だけの違いを含む）は飛ばします; 3: 同じIDのファイルだけを削除します; 4: 消せなかったものを集めます]
#   引数: [keep: 今回の保存先の相対パス; team_id: 今回のチームID]
#   戻り値: [Array: 消せずに残したOS絶対パスの一覧。全部消せれば空]
# }
func _remove_resumes(keep: String, team_id: String) -> Array:
	var leftover: Array = []
	var listed: PackedStringArray = _listed_names(keep.get_base_dir())
	for relative: String in resume_relatives:
		# Windowsで大文字小文字だけ違う名前は同じファイルなので、保存先を消さないようにします。
		if is_same_entry(keep, relative, listed) or not _is_resumable(relative, team_id):
			continue
		var absolute: String = _absolute(relative)
		if _remove_path(absolute) != OK:
			leftover.append(absolute)
	return leftover


# {
#   責務: [_remove_path: OS絶対パスのファイルを消します。差し替えの実装があればそれを使います]
#   処理: [1: remove_fileが有効ならそれを呼びます; 2: 無ければDirAccess.remove_absoluteを使います]
#   引数: [absolute: 消すOS絶対パス]
#   戻り値: [int: 成功はOK（0）、失敗はエラー番号]
# }
func _remove_path(absolute: String) -> int:
	if remove_file.is_valid():
		return remove_file.call(absolute) as int
	return DirAccess.remove_absolute(absolute)


# {
#   責務: [delete: teamsフォルダ内のチームJSONを一件削除します]
#   処理: [1: 相対パスを検証し、JSONとフォルダの途中のリンクを拒否します; 2: ファイルとして存在するか確かめます（フォルダは消しません）; 3: ファイルを削除します]
#   引数: [relative: teamsフォルダからの相対パス]
#   戻り値: [Dictionary: ok・error。失敗時は説明文と、削除を行わなかったことを示します]
# }
func delete(relative: String) -> Dictionary:
	# 削除対象の検証を先に済ませ、ルート外のファイルを消さないようにします。
	var checked: Dictionary = _check_file(relative)
	if not checked["ok"]:
		return {"ok": false, "error": checked["error"]}
	var absolute: String = _absolute(checked["path"] as String)
	# DirAccess.remove_absolute は空のフォルダも消すため、ファイルとして存在する時だけ進めます。
	if not FileAccess.file_exists(absolute):
		return {"ok": false, "error": NOT_FOUND}
	var err: Error = DirAccess.remove_absolute(absolute)
	if err != OK:
		return {"ok": false, "error": error_string(err)}
	return {"ok": true, "error": ""}


# {
#   責務: [scan_folder: 指定フォルダの直下にあるサブフォルダと、チームJSONの一覧を返します]
#   処理: [1: 相対フォルダを検証し、リンクを拒否します; 2: 存在しなければ空を返します; 3: サブフォルダとJSONを大文字小文字を無視した名前順にし、各JSONを読み込みます]
#   引数: [relative_folder: teamsからの相対フォルダ。空はルート]
#   戻り値: [Dictionary: ok・folders（直下フォルダ名の配列）・entries（path・payload・issuesを持つ辞書の配列）・error]
# }
func scan_folder(relative_folder: String = "") -> Dictionary:
	# 一覧は直下だけを対象にし、ルート外の表示を拒否します。
	var parts: Dictionary = _split_parts(relative_folder)
	if not parts["ok"]:
		return _scan_failure(OUTSIDE_LIST)
	var folder_rel: String = "/".join(parts["parts"] as PackedStringArray)
	if _has_link(parts["parts"] as PackedStringArray):
		return _scan_failure(OUTSIDE_LIST)
	var folder_abs: String = _absolute(folder_rel)
	if not DirAccess.dir_exists_absolute(folder_abs):
		return {"ok": true, "folders": [], "entries": [], "error": ""}
	var folders: Array[String] = []
	for name: String in _list_names(folder_abs, true):
		folders.append(name)
	folders.sort_custom(_by_lower)
	var entries: Array = []
	var files: Array[String] = []
	for name: String in _list_names(folder_abs, false):
		if name.get_extension().to_lower() == "json":
			files.append(name)
	files.sort_custom(_by_lower)
	for name: String in files:
		var rel: String = _join(folder_rel, name)
		entries.append(_entry(rel))
	return {"ok": true, "folders": folders, "entries": entries, "error": ""}


# {
#   責務: [scan_all: teams以下のすべてのチームJSONを相対パス順に読み込みます]
#   処理: [1: リンクでないフォルダを再帰的にたどります; 2: 相対パスを大文字小文字を無視した順に並べます; 3: 各JSONを読み込みます]
#   引数: []
#   戻り値: [Dictionary: ok・entries（path・payload・issuesを持つ辞書の配列）・error]
# }
func scan_all() -> Dictionary:
	# 保存されている全チームを、フォルダ構造に依らない順で返します。
	var rels: Array[String] = []
	_collect_json(_root, "", rels)
	rels.sort_custom(_by_lower)
	var entries: Array = []
	for rel: String in rels:
		entries.append(_entry(rel))
	return {"ok": true, "entries": entries, "error": ""}


# {
#   責務: [_entry: 一つのチームJSONを読み込み、正規化と検証の結果を一件の辞書にまとめます]
#   処理: [1: 読込と正規化を load_payload_file に任せます; 2: 相対パスを付けて返します]
#   引数: [rel: teamsからの相対パス]
#   戻り値: [Dictionary: path・payload・issuesを持つ辞書]
# }
func _entry(rel: String) -> Dictionary:
	# 読込結果の形は scan_folder と scan_all で同じにします。
	var loaded: Dictionary = load_payload_file(_absolute(rel))
	return {"path": rel, "payload": loaded["payload"], "issues": loaded["issues"]}


# {
#   責務: [_collect_json: 一フォルダ以下のJSONの相対パスを、リンクを除いて集めます]
#   処理: [1: 直下のファイルのうちJSONを追加します; 2: リンクでない子フォルダを再帰的に探索します]
#   引数: [abs_dir: 探索するフォルダのOS絶対パス; rel_dir: teamsからの相対フォルダ; out: 結果の追加先]
#   戻り値: [void: outへ相対パスを追加します]
# }
func _collect_json(abs_dir: String, rel_dir: String, out: Array[String]) -> void:
	# 再帰はリンクを追わず、ルート外へ出ないようにします。
	if not DirAccess.dir_exists_absolute(abs_dir):
		return
	for name: String in _list_names(abs_dir, false):
		if name.get_extension().to_lower() == "json":
			out.append(_join(rel_dir, name))
	for name: String in _list_names(abs_dir, true):
		_collect_json(abs_dir + "/" + name, _join(rel_dir, name), out)


# {
#   責務: [_list_names: フォルダ直下の名前を、フォルダかファイルかで選んで返します。リンクは除きます]
#   処理: [1: ディレクトリを開き直下を列挙します; 2: . と .. とリンクを除きます; 3: 種類が一致する名前だけを返します]
#   引数: [abs_dir: 列挙するフォルダのOS絶対パス; want_dirs: trueならフォルダ、falseならファイル]
#   戻り値: [Array[String]: 列挙順のままの名前一覧]
# }
func _list_names(abs_dir: String, want_dirs: bool) -> Array[String]:
	# 列挙の途中で別の要素を消さないよう、名前を先に全部集めます。
	var result: Array[String] = []
	var dir: DirAccess = DirAccess.open(abs_dir)
	if dir == null:
		return result
	# 既定では隠し項目が一覧に出ないため、Pythonの列挙と同じく隠し項目も含めます（Windowsの隠し属性・先頭のドットの両方）。
	dir.include_hidden = true
	dir.list_dir_begin()
	var name: String = dir.get_next()
	while not name.is_empty():
		if name != "." and name != "..":
			var is_dir: bool = dir.current_is_dir()
			if is_dir == want_dirs and not dir.is_link(name):
				result.append(name)
		name = dir.get_next()
	dir.list_dir_end()
	return result


# {
#   責務: [load_payload_file: 一つのチームJSONを読み、正規化と検証を行います]
#   処理: [1: 厳密なJSON読込を行い、失敗なら読込診断を一件作ります; 2: 成功なら正規化して検証します]
#   引数: [absolute: 読み込むJSONのOS絶対パス]
#   戻り値: [Dictionary: payload（正規化後の辞書）・issues（TeamEditorIssueの配列）。読込失敗時は既定の空チームと読込の診断を返します]
# }
static func load_payload_file(absolute: String) -> Dictionary:
	# 読めないファイルも一覧から消さず、診断として画面へ渡せるようにします。
	var document: Dictionary = StrictJsonReader.read_file(absolute)
	var error: String = document["error"]
	if not error.is_empty():
		var empty: Dictionary = TeamEditorNormalizer.normalize_payload({})
		var issue: TeamEditorIssue = TeamEditorIssue.new("JSON", "読み込み失敗: " + error)
		return {"payload": empty, "issues": [issue]}
	var payload: Dictionary = TeamEditorNormalizer.normalize_payload(document["data"])
	return {"payload": payload, "issues": TeamEditorValidator.validate_payload(payload)}


# {
#   責務: [write_json_atomic: 値をJSON文字列として未使用の一時ファイルへ書き、既存の目的ファイルは保存先に置いたまま複製してから置き換えます]
#   処理: [1: 未使用の一時名へ書き、書込みを確認します; 2: 既存の目的ファイルを未使用の複製名へ複製します（保存先には触れません）; 3: 一時ファイルを目的のパスへ改名します; 4: 改名に失敗したら保存先の有無で戻し方を決めます。保存先が残っていれば一時ファイルと複製を消し、無ければ複製を保存先へ戻します; 5: 成功後に複製を消します。消せなくても保存は成功のままにし、残した複製を報告します]
#   引数: [path: 置き換える先のOS絶対パス; value: 書き出すJSON互換の値; rename: 改名の実装（引数は元のパスと先のパス、戻り値はError）。空ならDirAccess.rename_absoluteを使います。試験で失敗を起こすために差し替えます; copy: 複製の実装（引数は元のパスと先のパス、戻り値はError）。空ならDirAccess.copy_absoluteを使います。試験で失敗を起こすために差し替えます]
#   戻り値: [Dictionary: ok・error・kept（残した複製や一時ファイルのOS絶対パスの配列。残らなければ空）。失敗時も元の内容はどこかに残ります]
#   補足: [保存先は改名の直前まで元の内容のまま残します。Windowsの DirAccess.rename は先のファイルを先に消すため、改名が失敗して保存先が無い時だけ複製を戻します。複製名と一時名は既存のファイルと重ならず、.jsonで終わりません]
# }
static func write_json_atomic(path: String, value: Variant, rename: Callable = Callable(), copy: Callable = Callable()) -> Dictionary:
	# JSON文字列の末尾に改行を1つ足して、文字列版へ渡します。
	return write_text_atomic(path, to_json_text(value) + "\n", rename, copy)


# {
#   責務: [write_text_atomic: 文字列をそのままUTF-8で未使用の一時ファイルへ書き、既存の目的ファイルは保存先に置いたまま複製してから置き換えます]
#   処理: [1: 未使用の一時名へ書き、書込みを確認します; 2: 既存の目的ファイルを未使用の複製名へ複製します（保存先には触れません）; 3: 一時ファイルを目的ファイルへ置き換えます]
#   引数: [path: 置き換える先のOS絶対パス; text: 書く文字列（改行や末尾の改行は呼出し元が決めます）; rename: 改名の実装; copy: 複製の実装]
#   戻り値: [Dictionary: ok・error・kept（write_json_atomicと同じ形）]
#   補足: [Pythonのテキスト書込みの改行（Windowsの\r\n）に合わせる必要がある呼出し元のため、文字列を変えずに書きます]
# }
static func write_text_atomic(path: String, text: String, rename: Callable = Callable(), copy: Callable = Callable()) -> Dictionary:
	# 改名と複製の実装を差し替えられるようにし、途中で失敗する場合も試験で再現できるようにします。
	var mover: Callable = rename if rename.is_valid() else Callable(DirAccess, "rename_absolute")
	var duplicator: Callable = copy if copy.is_valid() else Callable(DirAccess, "copy_absolute")
	var temporary: String = _unused_sibling(path, DEFAULT_TEMPORARY_SUFFIX)
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return _atomic_result(false, error_string(FileAccess.get_open_error()), [])
	# 書いたバイト列を後で照合するため、保存前に文字列からバイト列を作ります。
	var bytes: PackedByteArray = text.to_utf8_buffer()
	file.store_buffer(bytes)
	var write_error: Error = file.get_error()
	file.close()
	# close時のフラッシュ失敗（ディスク満杯など）は get_error で見えないので、読み直して内容を確かめます。
	if write_error != OK or not _holds_bytes(temporary, bytes):
		DirAccess.remove_absolute(temporary)
		var reason: Error = write_error if write_error != OK else ERR_FILE_CANT_WRITE
		return _atomic_result(false, error_string(reason), [])
	# 既存の目的ファイルは保存先に置いたまま複製します。複製に失敗したら、作りかけを消して元に触れず終えます。
	var backup: String = ""
	if FileAccess.file_exists(path):
		backup = _unused_sibling(path, DEFAULT_BACKUP_SUFFIX)
		var copied: int = duplicator.call(path, backup)
		if copied != OK:
			return _atomic_result(false, error_string(copied), _remove_files([temporary, backup]))
		# 複製が途中で切れていても保存先は元のままなので、複製を消して失敗を返します。
		if not _same_content(path, backup):
			return _atomic_result(false, error_string(ERR_FILE_CANT_WRITE), _remove_files([temporary, backup]))
	var placed: int = mover.call(temporary, path)
	if placed != OK:
		return _after_failed_place(path, temporary, backup, placed, mover)
	if backup.is_empty():
		return _atomic_result(true, "", [])
	# 新しい内容が置かれた後に複製を消します。消せない時も保存は成功のままで、残した場所を報告します。
	return _atomic_result(true, "", _remove_files([backup]))


# {
#   責務: [_holds_bytes: ファイルの内容が期待するバイト列と完全に一致するかを確かめます]
#   処理: [1: ファイルが無ければ偽; 2: 中身を読み、長さと各バイトが一致するかを比べます]
#   引数: [path: 確かめるOS絶対パス; expected: 期待するバイト列]
#   戻り値: [bool: 一致すればtrue]
# }
static func _holds_bytes(path: String, expected: PackedByteArray) -> bool:
	if not FileAccess.file_exists(path):
		return false
	return FileAccess.get_file_as_bytes(path) == expected


# {
#   責務: [_same_content: 二つのファイルの内容が同じかをSHA-256で比べます]
#   処理: [1: どちらかのダイジェストが空なら失敗として偽; 2: 二つのダイジェストが同じかを比べます]
#   引数: [path: 比べる元のOS絶対パス; other: 比べる先のOS絶対パス]
#   戻り値: [bool: 同じ内容ならtrue]
# }
static func _same_content(path: String, other: String) -> bool:
	var digest: String = FileAccess.get_sha256(path)
	return not digest.is_empty() and digest == FileAccess.get_sha256(other)


# {
#   責務: [_after_failed_place: 改名に失敗した後の保存先を、残っている内容に合わせて戻します]
#   処理: [1: 保存先が残っていれば、保存先は元の内容のままなので一時ファイルと複製を消して失敗を返す; 2: 保存先が無く複製も無ければ一時ファイルを消して失敗を返す; 3: 保存先が無く複製がある時は複製を保存先へ改名して戻し、戻せたら一時ファイルを消す; 4: 戻せなければ両方の場所を報告する]
#   引数: [path: 保存先のOS絶対パス; temporary: 一時ファイルのパス; backup: 複製のパス（無ければ空）; placed: 改名のエラー; mover: 改名の実装]
#   戻り値: [Dictionary: ok・error・kept。必ず失敗のok]
# }
static func _after_failed_place(path: String, temporary: String, backup: String, placed: int, mover: Callable) -> Dictionary:
	if FileAccess.file_exists(path):
		return _atomic_result(false, error_string(placed), _remove_files([temporary, backup]))
	if backup.is_empty():
		return _atomic_result(false, error_string(placed), _remove_files([temporary]))
	# 保存先が先に消されていた時は、複製を保存先へ戻して元の内容を守ります。
	var restored: int = mover.call(backup, path)
	if restored == OK:
		return _atomic_result(false, error_string(placed), _remove_files([temporary]))
	return _atomic_result(false, "%s。元の内容は %s に残しました（一時ファイル: %s）" % [error_string(restored), backup, temporary], [backup, temporary])


# {
#   責務: [_remove_files: 一時ファイルや複製を消し、消せなかった場所を返します]
#   処理: [1: 空の名前と存在しない名前は飛ばす; 2: 存在するファイルを消す; 3: 消せなかった名前を集める]
#   引数: [paths: 消すOS絶対パスの一覧]
#   戻り値: [Array: 消せなかったOS絶対パスの一覧。全部消せれば空]
# }
static func _remove_files(paths: Array) -> Array:
	var leftover: Array = []
	for item: String in paths:
		if item.is_empty() or not FileAccess.file_exists(item):
			continue
		if DirAccess.remove_absolute(item) != OK:
			leftover.append(item)
	return leftover


# {
#   責務: [_atomic_result: 書き換えの結果を、成否・説明・残した場所の鍵で作ります]
#   処理: [1: 与えられた値を決まった鍵へ入れます]
#   引数: [is_ok: 成否; error: 失敗の説明; kept: 残した複製や一時ファイルのOS絶対パス]
#   戻り値: [Dictionary: ok・error・kept]
# }
static func _atomic_result(is_ok: bool, error: String, kept: Array) -> Dictionary:
	# 成功と失敗で同じ鍵を持たせ、残した場所を必ず返します。
	return {"ok": is_ok, "error": error, "kept": kept}


# {
#   責務: [_unused_sibling: 指定のパスの後ろに付ける名前で、今どこにもない名前を返します]
#   処理: [1: 接尾辞だけの名前を試します; 2: 使われていれば2・3と番号を付けて空きを探します]
#   引数: [path: 基準のOS絶対パス; suffix: 付ける接尾辞（例: .tmp）]
#   戻り値: [String: ファイルもフォルダも存在しない名前]
# }
static func _unused_sibling(path: String, suffix: String) -> String:
	# 既存のファイルを一時名や退避名で上書きしないよう、空いている名前だけを使います。
	var candidate: String = path + suffix
	var counter: int = 2
	while _is_taken(candidate):
		candidate = "%s%s%d" % [path, suffix, counter]
		counter += 1
	return candidate


# {
#   責務: [_is_taken: 絶対パスの名前が、ファイル・フォルダ・リンクのいずれかで既に使われているかを返します]
#   処理: [1: ファイルかフォルダとして存在するか確かめます; 2: 壊れたリンクもあるかを親フォルダの列挙で確かめます]
#   引数: [absolute: 確かめるOS絶対パス]
#   戻り値: [bool: 何かが使っていればtrue]
# }
static func _is_taken(absolute: String) -> bool:
	# FileAccess.file_exists は壊れたリンクを見つけないため、リンクは別に確かめます。
	return FileAccess.file_exists(absolute) or DirAccess.dir_exists_absolute(absolute) or _is_link_entry(absolute)


# {
#   責務: [_is_link_entry: 絶対パスの項目が、リンクやジャンクションそのものかを返します]
#   処理: [1: 親フォルダを開きます; 2: 末尾の名前がリンクかを確かめます; 3: 親が無ければfalseを返します]
#   引数: [absolute: 確かめるOS絶対パス]
#   戻り値: [bool: 項目がリンクならtrue（リンク先の有無は問いません）]
# }
static func _is_link_entry(absolute: String) -> bool:
	# リンク先が無い壊れたリンクも、ファイルとして見えないだけで実体は存在するため true にします。
	var dir: DirAccess = DirAccess.open(absolute.get_base_dir())
	if dir == null:
		return false
	return dir.is_link(absolute.get_file())


# {
#   責務: [_escape_pattern: 文字列の中に引用符・反斜線・制御文字があるかを探す、共有の正規表現です]
#   処理: [1: 初回の参照で一度だけ作ります; 2: 以後は同じ正規表現を使い回します]
#   フィールド: [_escape_pattern: 引用符・反斜線・U+0000からU+001Fの文字を一つでも含むかを判定するRegEx（未作成ならnull）]
#   副作用: [初回の _write_string 呼び出しで静的な変数へ作成した正規表現を保持します]
# }
static var _escape_pattern: RegEx = null

# {
#   責務: [_indent_cache: 段下げの文字列を深さごとに保存し、毎回作り直さないようにします]
#   処理: [1: 添字が深さを表し、初期値は深さ0の空文字列です; 2: 足りない深さは _indent が追加します]
#   フィールド: [_indent_cache: 深さ n の段下げ（"  " を n 回並べた文字列）の配列]
#   副作用: [_indent が必要に応じて要素を追加します]
# }
static var _indent_cache: PackedStringArray = PackedStringArray([""])


# {
#   責務: [to_json_text: 値を Python の json.dump(indent=2, ensure_ascii=False) と同じ書式の文字列にします]
#   処理: [1: 出力の断片を一つの PackedStringArray へ順に足します; 2: 最後に一度だけ連結します]
#   引数: [value: JSON互換の値]
#   戻り値: [String: 末尾の改行を含まない書式付きJSON文字列]
# }
static func to_json_text(value: Variant) -> String:
	# 再帰ごとに文字列を作り直すと大きな文書で遅いため、断片を一つの配列へ足して最後に連結します。
	var out: PackedStringArray = []
	_write_value(value, 0, out)
	return "".join(out)


# {
#   責務: [_indent: 指定の深さの段下げ文字列を返します]
#   処理: [1: キャッシュに無い深さは、一つ浅い段下げに "  " を足して保存します; 2: キャッシュの値を返します]
#   引数: [depth: 段下げの深さ（0以上）]
#   戻り値: [String: "  " を depth 回並べた文字列]
# }
static func _indent(depth: int) -> String:
	# 深さが増えた分だけ、キャッシュの末尾へ段下げを足します。
	while _indent_cache.size() <= depth:
		_indent_cache.append("  ".repeat(_indent_cache.size()))
	return _indent_cache[depth]


# {
#   責務: [_write_value: 一つの値を、指定の段下げで書式付きの断片として out へ足します]
#   処理: [1: 辞書と配列は子要素を再帰的に足します; 2: 数値・文字列・真偽・空を型に応じて足します]
#   引数: [value: 書く値; depth: 現在の段下げの深さ; out: 断片を足す出力配列]
#   戻り値: [void: out へ断片を追加します]
# }
static func _write_value(value: Variant, depth: int, out: PackedStringArray) -> void:
	# 空の辞書と配列は Python と同じく {} と [] にします。
	if value is Dictionary:
		var dict: Dictionary = value as Dictionary
		if dict.is_empty():
			out.append("{}")
			return
		out.append("{\n")
		var keys: Array = dict.keys()
		for index: int in keys.size():
			# 二つ目以降の要素の前に区切りの改行を入れます。
			if index > 0:
				out.append(",\n")
			var key: Variant = keys[index]
			out.append(_indent(depth + 1))
			out.append(_write_string(str(key)))
			out.append(": ")
			_write_value(dict[key], depth + 1, out)
		out.append("\n")
		out.append(_indent(depth))
		out.append("}")
		return
	if value is Array:
		var items: Array = value as Array
		if items.is_empty():
			out.append("[]")
			return
		out.append("[\n")
		for index: int in items.size():
			# 二つ目以降の要素の前に区切りの改行を入れます。
			if index > 0:
				out.append(",\n")
			out.append(_indent(depth + 1))
			_write_value(items[index], depth + 1, out)
		out.append("\n")
		out.append(_indent(depth))
		out.append("]")
		return
	if value == null:
		out.append("null")
		return
	if value is bool:
		out.append("true" if value else "false")
		return
	if value is int:
		out.append(str(value))
		return
	if value is float:
		out.append(_write_float(value as float))
		return
	out.append(_write_string(str(value)))


# {
#   責務: [_write_float: 実数を、整数値なら整数、それ以外は完全精度の表記にします]
#   処理: [1: NaNと無限大はnullにします; 2: 整数値は整数として書きます（第一段の方針）; 3: それ以外は完全精度で書きます]
#   引数: [number: 書く実数]
#   戻り値: [String: JSONの数値表記]
# }
static func _write_float(number: float) -> String:
	# Godotは整数と実数を区別して読めないため、整数値の実数は整数表記に揃えます。
	if is_nan(number) or is_inf(number):
		return "null"
	if number == floor(number) and absf(number) < 1.0e15:
		return str(int(number))
	return JSON.stringify(number, "", false, true)


# {
#   責務: [_write_string: 文字列をJSONの文字列へ変換します。非ASCIIと/は残します]
#   処理: [1: 引用符・反斜線・制御文字を含まなければ両端に引用符を付けて即返します; 2: 含む場合だけ、その文字を書き換えて残りの区間と連結します]
#   引数: [text: 変換する文字列]
#   戻り値: [String: 両端に引用符を付けた文字列]
# }
static func _write_string(text: String) -> String:
	# 大半の文字列は書き換えが要らないため、先に正規表現で有無を確かめます。
	if _escape_pattern == null:
		_escape_pattern = RegEx.create_from_string("[\"\\\\\\x00-\\x1f]")
	if _escape_pattern.search(text) == null:
		return "\"" + text + "\""
	# 書き換えが要る文字の間は、元の文字列の区間をそのまま断片として足します。
	var parts: PackedStringArray = ["\""]
	var run_start: int = 0
	for index: int in text.length():
		var code: int = text.unicode_at(index)
		if code >= 0x20 and code != 0x22 and code != 0x5c:
			continue
		# 書き換えが要る文字の前までの区間を先に足します。
		if index > run_start:
			parts.append(text.substr(run_start, index - run_start))
		run_start = index + 1
		if code == 0x22:
			parts.append("\\\"")
		elif code == 0x5c:
			parts.append("\\\\")
		elif code == 0x0a:
			parts.append("\\n")
		elif code == 0x0d:
			parts.append("\\r")
		elif code == 0x09:
			parts.append("\\t")
		elif code == 0x08:
			parts.append("\\b")
		elif code == 0x0c:
			parts.append("\\f")
		else:
			parts.append("\\u%04x" % code)
	if text.length() > run_start:
		parts.append(text.substr(run_start, text.length() - run_start))
	parts.append("\"")
	return "".join(parts)


# {
#   責務: [_check_file: teamsからの相対パスを、チームJSONとして安全な形へ変換します]
#   処理: [1: 区切りと部分を検証し、.. や絶対パスを拒否します; 2: 拡張子がjsonか確かめます; 3: 途中のフォルダがリンクでないか確かめます]
#   引数: [relative: teamsからの相対パス]
#   戻り値: [Dictionary: ok・path（/区切りの正規化済み相対パス）・error]
# }
func _check_file(relative: String) -> Dictionary:
	# 拡張子より先に範囲を確かめ、Python参照と同じ優先順にします。
	var parts: Dictionary = _split_parts(relative)
	if not parts["ok"]:
		return {"ok": false, "path": "", "error": OUTSIDE_OPERATION}
	var list: PackedStringArray = parts["parts"]
	if list.is_empty() or list[list.size() - 1].get_extension().to_lower() != "json":
		return {"ok": false, "path": "", "error": NOT_JSON}
	if _has_link(list.slice(0, list.size() - 1)):
		return {"ok": false, "path": "", "error": OUTSIDE_OPERATION}
	var path: String = "/".join(list)
	# 最後の項目がリンクなら、読み書きや削除がルート外の実体に及ぶため拒否します。
	if _is_link_entry(_absolute(path)):
		return {"ok": false, "path": "", "error": OUTSIDE_OPERATION}
	return {"ok": true, "path": path, "error": ""}


# {
#   責務: [_split_parts: 相対パスを区切りごとに分け、ルートの外へ出る指定を拒否します]
#   処理: [1: \ を / にし、先頭の/と:を拒否します; 2: 空と.を落とします; 3: ..を拒否します]
#   引数: [relative: teamsからの相対パス]
#   戻り値: [Dictionary: ok・parts（部分の配列）。拒否時は ok=false]
# }
static func _split_parts(relative: String) -> Dictionary:
	# 絶対パスとドライブ指定は、字句の段階でルート外として扱います。
	var text: String = relative.replace("\\", "/")
	if text.begins_with("/") or text.contains(":"):
		return {"ok": false, "parts": PackedStringArray()}
	var parts: PackedStringArray = []
	for part: String in text.split("/", false):
		if part == "..":
			return {"ok": false, "parts": PackedStringArray()}
		if part != ".":
			parts.append(part)
	return {"ok": true, "parts": parts}


# {
#   責務: [_has_link: フォルダの途中にシンボリックリンクやジャンクションがないか確かめます]
#   処理: [1: ルートから順に一階層ずつリンクを確認します; 2: 存在しない階層では止まります]
#   引数: [parts: teamsからのフォルダの部分]
#   戻り値: [bool: リンクがあればtrue。ルート外へ抜ける経路を拒否するために使います]
# }
func _has_link(parts: PackedStringArray) -> bool:
	# Python の resolve() と同じく、リンク先がルート外へ出る経路を拒否します。
	var current: String = _root
	for part: String in parts:
		var dir: DirAccess = DirAccess.open(current)
		if dir == null:
			return false
		if dir.is_link(part):
			return true
		current = current + "/" + part
	return false


# {
#   責務: [_join: フォルダと名前を /区切りで結合します]
#   処理: [1: フォルダが空なら名前だけを返します; 2: それ以外は区切りを入れます]
#   引数: [folder: 相対フォルダ; name: 末尾の名前]
#   戻り値: [String: 相対パス]
# }
static func _join(folder: String, name: String) -> String:
	# 直下のファイルは区切りなしの名前だけにし、Python の Path と同じ表示にします。
	return name if folder.is_empty() else folder + "/" + name


# {
#   責務: [_absolute: teamsからの相対パスを、ルートを付けたOS絶対パスにします]
#   処理: [1: 空ならルートを返します; 2: それ以外はルートと区切りを付けます]
#   引数: [relative: teamsからの相対パス]
#   戻り値: [String: OS絶対パス]
# }
func _absolute(relative: String) -> String:
	# 検証済みの相対パスだけを渡すことを前提にします。
	return _root if relative.is_empty() else _root + "/" + relative


# {
#   責務: [is_same_entry: 新しい候補の名前が元のファイルと同じ実体を指すかを、フォルダの一覧だけで判定します。ファイルシステムには触れません]
#   処理: [1: 元が空なら違うとします; 2: 完全に一致すれば同じとします; 3: 大文字小文字の違いだけでなければ違うとします; 4: フォルダが違えば違うとします; 5: 一覧に候補と元の名前が両方あれば別のファイルとします; 6: それ以外は大文字小文字だけ違う同じ実体とします]
#   引数: [candidate: 新しい候補の相対パス; old: 元ファイルの相対パス（空なら元なし）; listed_names: 元ファイルのフォルダ直下にある名前の一覧（実際の表記）]
#   戻り値: [bool: 同じ実体ならtrue。大文字小文字が違うだけで一覧に両方ある時は別のファイルとしてfalse]
#   補足: [大文字小文字を区別するファイルシステムでは両方が別の実体です。Windowsでは一覧に残るのは一方の表記だけなので同じ実体になります]
# }
static func is_same_entry(candidate: String, old: String, listed_names: PackedStringArray) -> bool:
	# 別のチームを上書きしないよう、判定が迷う場合は別のファイルとして扱います。
	if old.is_empty():
		return false
	if candidate == old:
		return true
	if candidate.to_lower() != old.to_lower():
		return false
	if candidate.get_base_dir() != old.get_base_dir():
		return false
	if listed_names.has(candidate.get_file()) and listed_names.has(old.get_file()):
		return false
	return true


# {
#   責務: [_listed_names: 相対パスのフォルダ直下にあるファイル名を、リンクを除いて一覧にします]
#   処理: [1: OS絶対パスへ直します; 2: ファイルの名前だけを集めます]
#   引数: [relative_folder: teamsからのフォルダの相対パス。空ならteamsの直下]
#   戻り値: [PackedStringArray: 実際の表記のファイル名]
# }
func _listed_names(relative_folder: String) -> PackedStringArray:
	# 同じ実体の判定に、実際のディレクトリに残っている表記を使います。
	return PackedStringArray(_list_names(_absolute(relative_folder), false))


# {
#   責務: [_save_failure: 保存の失敗結果を、保存の成功結果と同じ鍵で作ります]
#   処理: [1: 失敗の既定値を入れます]
#   引数: [error: 失敗の説明]
#   戻り値: [Dictionary: ok=false・path空・id空・error・references空]
# }
func _save_failure(error: String) -> Dictionary:
	# 呼び出し側が鍵の有無を気にせず判定できるよう、形を揃えます。
	return _save_result(false, "", "", error, {})


# {
#   責務: [_save_result: 保存結果の辞書を組み立てます]
#   処理: [1: 与えられた値を決まった鍵へ入れます]
#   引数: [is_ok: 成否; path: 保存先の相対パス; id: 永続ID; error: 失敗の説明; references: 旧ID置換の結果; leftover: 消せずに残した退避先などのOS絶対パス]
#   戻り値: [Dictionary: ok・path・id・error・references・leftover]
# }
func _save_result(is_ok: bool, path: String, id: String, error: String, references: Dictionary, leftover: Array = []) -> Dictionary:
	# 成功と失敗で同じ鍵を持たせ、旧ID置換の結果と残した場所も必ず返します。
	return {"ok": is_ok, "path": path, "id": id, "error": error, "references": references, "leftover": leftover}


# {
#   責務: [_scan_failure: 一覧の失敗結果を、成功結果と同じ鍵で作ります]
#   処理: [1: 空の一覧と説明文を入れます]
#   引数: [error: 失敗の説明]
#   戻り値: [Dictionary: ok=false・folders・entries・error]
# }
func _scan_failure(error: String) -> Dictionary:
	# 一覧の失敗時も空の配列を返し、呼び出し側の分岐を減らします。
	return {"ok": false, "folders": [], "entries": [], "error": error}


# {
#   責務: [_by_lower: 文字列を大文字小文字を無視して比べます]
#   処理: [1: 両方を小文字にして辞書順で比べます]
#   引数: [left: 左の文字列; right: 右の文字列]
#   戻り値: [bool: 左が先ならtrue]
# }
static func _by_lower(left: String, right: String) -> bool:
	# Python参照の casefold 順に近い並びとして、大文字小文字の違いで順序を変えないようにします。
	return left.to_lower() < right.to_lower()
