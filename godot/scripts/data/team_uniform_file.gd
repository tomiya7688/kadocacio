# {
#   責務: [TeamUniformFile: ユニフォームを単体のJSONファイルとして書き出し、読み込み、検証します（Python参照のuniform_dataと同じ形式）]
#   フィールド: []
# }
class_name TeamUniformFile
extends RefCounted

const FORMAT: String = "カドカルチョユニフォーム"
const VERSION: int = 1
const DEFAULT_NAME: String = "ユニフォーム"
const SUFFIX: String = ".uniform.json"
const READ_LIMIT_BYTES: int = 1048576


# {
#   責務: [safe_filename: 表示名を、Windowsで使えるユニフォームのファイル名にします]
#   処理: [1: 空なら既定名にします; 2: 禁止文字と制御文字を「_」にします; 3: 前後の空白とドットを除きます; 4: 空なら既定名にし、接尾辞を付けます]
#   引数: [value: 表示名（null可）]
#   戻り値: [String: 「名前.uniform.json」形式のファイル名]
# }
static func safe_filename(value: Variant) -> String:
	# Pythonの「value or 既定名」と同じく、null と空文字は既定名にします。
	var text: String = "" if value == null else TeamEditorNumber.py_text(value)
	if text == "":
		text = DEFAULT_NAME
	var replaced: String = ""
	for index: int in text.length():
		var code: int = text.unicode_at(index)
		var banned: bool = code < 0x20 or "<>:\"/\\|?*".contains(text.substr(index, 1))
		replaced += "_" if banned else text.substr(index, 1)
	var stem: String = TeamEditorNumber.strip_chars(replaced, " .")
	return (stem if stem != "" else DEFAULT_NAME) + SUFFIX


# {
#   責務: [validate: ユニフォームの形（パーツ・サイズ・色）を検証し、指摘を返します]
#   処理: [1: 辞書でなければ指摘を返します; 2: パーツ辞書と各部位の行数・列数を確かめます; 3: 各画素の色を確かめます]
#   引数: [value: 検証する値]
#   戻り値: [PackedStringArray: 指摘の文。空なら有効]
# }
static func validate(value: Variant) -> PackedStringArray:
	var issues: PackedStringArray = []
	if not value is Dictionary:
		issues.append("オブジェクトが必要です")
		return issues
	var parts: Variant = (value as Dictionary).get("パーツ")
	if not parts is Dictionary:
		issues.append("パーツが必要です")
		return issues
	var sizes: Dictionary = TeamUniformEdit.part_sizes()
	for part: String in sizes:
		var size: Array = sizes[part] as Array
		var label: String = "%sは%d×%dで指定してください" % [part, size[0], size[1]]
		var rows: Variant = (parts as Dictionary).get(part)
		if not rows is Array or (rows as Array).size() != size[1]:
			issues.append(label)
			continue
		var shape_ok: bool = true
		for row: Variant in rows as Array:
			if not row is Array or (row as Array).size() != size[0]:
				shape_ok = false
		if not shape_ok:
			issues.append(label)
			continue
		var colors_ok: bool = true
		for row: Variant in rows as Array:
			for cell: Variant in row as Array:
				if not cell is String or not TeamUniformEdit.is_color(cell as String):
					colors_ok = false
		if not colors_ok:
			issues.append("%sに無効な色があります" % part)
	return issues


# {
#   責務: [encode: ユニフォームを共有用のJSON本文にします]
#   処理: [1: 正規化したユニフォームを形式とバージョンと一緒に包みます; 2: TeamFileStoreの書式で文字列にします]
#   引数: [uniform: 書き出すユニフォーム]
#   戻り値: [String: ファイルに書く本文（末尾に改行）]
# }
static func encode(uniform: Variant) -> String:
	var payload: Dictionary = {
		"形式": FORMAT,
		"バージョン": VERSION,
		"ユニフォーム": UniformDecoder.normalize(uniform),
	}
	return TeamFileStore.to_json_text(payload) + "\n"


# {
#   責務: [decode: JSON本文からユニフォームを読み、形式と内容を検証します]
#   処理: [1: JSONとして読めるか確かめます; 2: 形式名が一致するか確かめます; 3: ユニフォームを検証し、通ればその複製を返します]
#   引数: [text: ファイルの本文]
#   戻り値: [Dictionary: ok（成功）、uniform（成功時の内容）、error（失敗時の理由）]
# }
static func decode(text: String) -> Dictionary:
	# JSONの構文エラーと、JSONとして読めたが形式が違う場合を、Python参照と同じく別々に扱います。
	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		return {"ok": false, "uniform": {}, "error": "JSONとして読めません"}
	var payload: Dictionary = json.data as Dictionary if json.data is Dictionary else {}
	if payload.get("形式") != FORMAT:
		return {"ok": false, "uniform": {}, "error": "カドカルチョのユニフォームファイルではありません"}
	var uniform: Variant = payload.get("ユニフォーム")
	var issues: PackedStringArray = validate(uniform)
	if not issues.is_empty():
		return {"ok": false, "uniform": {}, "error": " / ".join(issues)}
	return {"ok": true, "uniform": (uniform as Dictionary).duplicate(true), "error": ""}


# {
#   責務: [write: ユニフォームを指定フォルダへ原子的に書き出します]
#   処理: [1: 保存先のファイル名を安全な形にします; 2: 既存のファイルは上書きを許すかを確かめます; 3: TeamFileStoreの原子的な書込みで保存します]
#   引数: [root: 書き出すフォルダ（絶対パス）; name: 表示名; uniform: 書き出すユニフォーム; overwrite: 既存ファイルを置き換えてよいか]
#   戻り値: [Dictionary: ok、path（保存先）、exists（既存で拒否した場合true）、error]
# }
static func write(root: String, name: Variant, uniform: Variant, overwrite: bool) -> Dictionary:
	var path: String = root.path_join(safe_filename(name))
	if is_linked_folder(root):
		return {"ok": false, "path": path, "exists": false, "error": "リンクのフォルダへは書き出せません"}
	# Pythonの export_uniform と同じく、フォルダが無ければ作ります。作れなければ失敗にします。
	DirAccess.make_dir_recursive_absolute(root)
	if not DirAccess.dir_exists_absolute(root):
		return {"ok": false, "path": path, "exists": false, "error": "フォルダを作れません"}
	var folder: DirAccess = DirAccess.open(root)
	if folder == null:
		return {"ok": false, "path": path, "exists": false, "error": "フォルダを開けません"}
	if folder.is_link(path.get_file()):
		return {"ok": false, "path": path, "exists": false, "error": "リンクのファイルへは書き出せません"}
	if FileAccess.file_exists(path) and not overwrite:
		return {"ok": false, "path": path, "exists": true, "error": "同じ名前のファイルがあります"}
	var result: Dictionary = TeamFileStore.write_text_atomic(path, encode(uniform))
	return {"ok": result["ok"], "path": path, "exists": false, "error": result["error"]}


# {
#   責務: [is_linked_folder: 指定のフォルダ自体がリンク（ジャンクション・シンボリックリンク）かを返します]
#   処理: [1: 親のフォルダを開きます; 2: 親の中で、このフォルダの名前がリンクかを確かめます]
#   引数: [root: 確かめるフォルダの絶対パス]
#   戻り値: [bool: リンクならtrue。親が開けなければfalse]
# }
static func is_linked_folder(root: String) -> bool:
	var parent: DirAccess = DirAccess.open(root.get_base_dir())
	return parent != null and parent.is_link(root.get_file())


# {
#   責務: [read: 指定フォルダ内のユニフォームファイルを読みます。フォルダの外・リンク・大きすぎるファイルは拒否します]
#   処理: [1: 絶対パスがフォルダの中かを確かめます; 2: リンクでないか確かめます; 3: サイズを確かめて本文を読み、decodeで検証します]
#   引数: [root: 読込を許すフォルダ（絶対パス）; path: 読むファイルの絶対パス]
#   戻り値: [Dictionary: decodeと同じ形]
# }
static func read(root: String, path: String) -> Dictionary:
	var base: String = root.replace("\\", "/").simplify_path()
	var target: String = path.replace("\\", "/").simplify_path()
	if not target.begins_with(base + "/"):
		return {"ok": false, "uniform": {}, "error": "uniformsフォルダ外は読み込めません"}
	if is_linked_folder(root):
		return {"ok": false, "uniform": {}, "error": "リンクのフォルダからは読み込めません"}
	var folder: DirAccess = DirAccess.open(target.get_base_dir())
	if not FileAccess.file_exists(target) or folder == null or folder.is_link(target.get_file()):
		return {"ok": false, "uniform": {}, "error": "読み込めるファイルではありません"}
	var file: FileAccess = FileAccess.open(target, FileAccess.READ)
	if file == null or file.get_length() > READ_LIMIT_BYTES:
		return {"ok": false, "uniform": {}, "error": "ファイルを開けないか大きすぎます"}
	var text: String = file.get_as_text()
	file.close()
	return decode(text)
