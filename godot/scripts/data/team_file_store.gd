# {
#   責務: [TeamFileStore: 呼び出し元が指定したチームフォルダの中で、チームJSONの保存・改名・フォルダ移動・削除・一覧を行います。画面には依存しません]
#   フィールド: [_root: 操作を許可するチームフォルダのOS絶対パス（末尾の/なし）; _reference_files: 旧ID置換の対象として呼び出し元が渡したJSONの絶対パス一覧]
# }
class_name TeamFileStore
extends RefCounted

const OUTSIDE_SAVE: String = "teamsフォルダ外へは保存できません"
const OUTSIDE_OPERATION: String = "teamsフォルダ外は操作できません"
const OUTSIDE_LIST: String = "teamsフォルダ外は表示できません"
const NOT_JSON: String = "JSONファイルだけを操作できます"
const DEFAULT_TEMPORARY_SUFFIX: String = ".tmp"

var _root: String = ""
var _reference_files: PackedStringArray = PackedStringArray()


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
#   処理: [1: 所属リーグ欄を消し永続IDを用意します; 2: 元ファイルの位置とフォルダを決めます; 3: 同名なら番号を付けて候補を決めます; 4: 一時ファイルへ書いてから置き換えます; 5: 成功後に旧ファイルを消し、旧IDを置換します]
#   引数: [payload: 保存するチーム辞書。この関数の中で「所属リーグ」を削除し、チームIDと別名を書き込みます; source_relative: 元ファイルのteamsからの相対パス。空なら新規保存; folder_name: 保存先フォルダ名。nullなら元ファイルのフォルダ、なければ直下]
#   戻り値: [Dictionary: ok・path（保存先の相対パス）・id（永続ID）・error（失敗時の説明）・references（旧ID置換の結果）。失敗時は元ファイルを残します]
# }
func save(payload: Dictionary, source_relative: String = "", folder_name: Variant = null) -> Dictionary:
	# Python参照と同じ順で処理し、途中で失敗しても元ファイルを消さない順序にします。
	var info_value: Variant = payload.get("チーム情報", null)
	if info_value is Dictionary:
		(info_value as Dictionary).erase("所属リーグ")
	var old_rel: String = ""
	if not source_relative.is_empty():
		var checked_source: Dictionary = _check_file(source_relative)
		if not checked_source["ok"]:
			return _save_failure(checked_source["error"] as String)
		old_rel = checked_source["path"]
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
	var counter: int = 2
	while FileAccess.file_exists(_absolute(candidate)) and not _is_same_file(candidate, old_rel):
		candidate = _join(folder_rel, "%s (%d).json" % [base_name.left(base_name.length() - 5), counter])
		counter += 1
	var written: Dictionary = write_json_atomic(_absolute(candidate), payload)
	if not written["ok"]:
		return _save_failure(written["error"] as String)
	if not old_rel.is_empty() and not _is_same_file(candidate, old_rel):
		if DirAccess.remove_absolute(_absolute(old_rel)) != OK:
			return _save_result(false, candidate, identity["id"] as String, "旧ファイルを削除できません", {})
	var references: Dictionary = {"updated": PackedStringArray(), "skipped": []}
	if not old_legacy.is_empty():
		references = TeamReferenceUpdater.replace_in_files(_reference_files, old_legacy, identity["id"] as String)
	return _save_result(true, candidate, identity["id"] as String, "", references)


# {
#   責務: [delete: teamsフォルダ内のチームJSONを一件削除します]
#   処理: [1: 相対パスを検証し、JSONとフォルダの途中のリンクを拒否します; 2: ファイルを削除します]
#   引数: [relative: teamsフォルダからの相対パス]
#   戻り値: [Dictionary: ok・error。失敗時は説明文と、削除を行わなかったことを示します]
# }
func delete(relative: String) -> Dictionary:
	# 削除対象の検証を先に済ませ、ルート外のファイルを消さないようにします。
	var checked: Dictionary = _check_file(relative)
	if not checked["ok"]:
		return {"ok": false, "error": checked["error"]}
	var err: Error = DirAccess.remove_absolute(_absolute(checked["path"] as String))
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
#   責務: [write_json_atomic: 値をJSON文字列として一時ファイルへ書き、成功後に目的のファイルへ置き換えます]
#   処理: [1: 一時ファイルを開けるか確かめます; 2: Python参照と同じ書式で書き、書込みを確認します; 3: 一時ファイルを目的のパスへ改名します; 4: 失敗時は一時ファイルを消して元のファイルを残します]
#   引数: [path: 置き換える先のOS絶対パス; value: 書き出すJSON互換の値]
#   戻り値: [Dictionary: ok・error。失敗時も目的のファイルは変更しません]
# }
static func write_json_atomic(path: String, value: Variant) -> Dictionary:
	# 一時ファイルを経由し、書込みが途中で止まっても元のJSONが壊れないようにします。
	var temporary: String = path + DEFAULT_TEMPORARY_SUFFIX
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "error": error_string(FileAccess.get_open_error())}
	file.store_string(to_json_text(value) + "\n")
	var write_error: Error = file.get_error()
	file.close()
	if write_error != OK:
		DirAccess.remove_absolute(temporary)
		return {"ok": false, "error": error_string(write_error)}
	var rename_error: Error = DirAccess.rename_absolute(temporary, path)
	if rename_error != OK:
		DirAccess.remove_absolute(temporary)
		return {"ok": false, "error": error_string(rename_error)}
	return {"ok": true, "error": ""}


# {
#   責務: [to_json_text: 値を Python の json.dump(indent=2, ensure_ascii=False) と同じ書式の文字列にします]
#   処理: [1: 辞書は挿入順のまま、配列は要素順のまま書きます; 2: 整数値の実数は整数の表記にします; 3: 文字列は非ASCIIを残し、制御文字だけ\uXXXXにします]
#   引数: [value: JSON互換の値]
#   戻り値: [String: 末尾の改行を含まない書式付きJSON文字列]
# }
static func to_json_text(value: Variant) -> String:
	# Godotの既定の書式は鍵を並べ替えるため、Pythonと同じ書き方を自前で行います。
	return _write_value(value, 0)


# {
#   責務: [_write_value: 一つの値を、指定の段下げで書式付きの文字列にします]
#   処理: [1: 辞書と配列は子要素を再帰的に書きます; 2: 数値・文字列・真偽・空を型に応じて書きます]
#   引数: [value: 書く値; depth: 現在の段下げの深さ]
#   戻り値: [String: 書式付きの文字列]
# }
static func _write_value(value: Variant, depth: int) -> String:
	# 空の辞書と配列は Python と同じく {} と [] にします。
	if value is Dictionary:
		var dict: Dictionary = value as Dictionary
		if dict.is_empty():
			return "{}"
		var lines: PackedStringArray = []
		for key: Variant in dict.keys():
			lines.append("  ".repeat(depth + 1) + _write_string(str(key)) + ": " + _write_value(dict[key], depth + 1))
		return "{\n" + ",\n".join(lines) + "\n" + "  ".repeat(depth) + "}"
	if value is Array:
		var items: Array = value as Array
		if items.is_empty():
			return "[]"
		var parts: PackedStringArray = []
		for item: Variant in items:
			parts.append("  ".repeat(depth + 1) + _write_value(item, depth + 1))
		return "[\n" + ",\n".join(parts) + "\n" + "  ".repeat(depth) + "]"
	if value == null:
		return "null"
	if value is bool:
		return "true" if value else "false"
	if value is int:
		return str(value)
	if value is float:
		return _write_float(value as float)
	return _write_string(str(value))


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
#   処理: [1: 引用符と反斜線を書き換えます; 2: 改行・タブ等の制御文字を、Pythonと同じ書式にします]
#   引数: [text: 変換する文字列]
#   戻り値: [String: 両端に引用符を付けた文字列]
# }
static func _write_string(text: String) -> String:
	# 一文字ずつ見て、Pythonの json が書き換える文字だけを書き換えます。
	var out: String = "\""
	for index: int in text.length():
		var code: int = text.unicode_at(index)
		if code == 0x22:
			out += "\\\""
		elif code == 0x5c:
			out += "\\\\"
		elif code == 0x0a:
			out += "\\n"
		elif code == 0x0d:
			out += "\\r"
		elif code == 0x09:
			out += "\\t"
		elif code == 0x08:
			out += "\\b"
		elif code == 0x0c:
			out += "\\f"
		elif code < 0x20:
			out += "\\u%04x" % code
		else:
			out += text.substr(index, 1)
	return out + "\""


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
	return {"ok": true, "path": "/".join(list), "error": ""}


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
#   責務: [_is_same_file: 二つの相対パスが同じファイルを指すか、大文字小文字を無視して判定します]
#   処理: [1: 比較対象が空なら違うと判定します; 2: 小文字化して比べます]
#   引数: [candidate: 新しい候補; old: 元ファイル。空なら元なし]
#   戻り値: [bool: 同じファイルならtrue]
# }
func _is_same_file(candidate: String, old: String) -> bool:
	# Windowsの大文字小文字の区別がない名前を同じファイルとして扱い、消去を防ぎます。
	return not old.is_empty() and candidate.to_lower() == old.to_lower()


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
#   引数: [is_ok: 成否; path: 保存先の相対パス; id: 永続ID; error: 失敗の説明; references: 旧ID置換の結果]
#   戻り値: [Dictionary: ok・path・id・error・references]
# }
func _save_result(is_ok: bool, path: String, id: String, error: String, references: Dictionary) -> Dictionary:
	# 成功と失敗で同じ鍵を持たせ、旧ID置換の結果も必ず返します。
	return {"ok": is_ok, "path": path, "id": id, "error": error, "references": references}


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
