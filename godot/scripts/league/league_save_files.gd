# {
#   責務: [LeagueSaveFiles: セーブ置き場の中の名前の整形・範囲の検査・読込・上書きしない複製を行います]
#   フィールド: [DEFAULT_NAME: 名前が空の時の枠名; OUTSIDE: 範囲外を拒否する文; PYTHON_SPACES: Pythonのstripが除く空白の符号位置]
# }
class_name LeagueSaveFiles
extends RefCounted

const DEFAULT_NAME: String = "自動セーブ"
const OUTSIDE: String = "league_saveフォルダ外のファイルは操作できません"
const PYTHON_SPACES: Array[int] = [9, 10, 11, 12, 13, 28, 29, 30, 31, 32, 133, 160, 5760, 8192, 8193, 8194, 8195,
	8196, 8197, 8198, 8199, 8200, 8201, 8202, 8232, 8233, 8239, 8287, 12288]


# {
#   責務: [safe_stem: 枠名をPython参照と同じ規則でファイル名の本体にします]
#   処理: [1: 前後の空白を除きます; 2: 使えない文字を_にします; 3: 48文字で切り、前後の空白と点を除きます]
#   引数: [name: 入力された名前]
#   戻り値: [String: ファイル名の本体（空なら自動セーブ）]
# }
static func safe_stem(name: String) -> String:
	var start: int = 0
	var end: int = name.length()
	while start < end and PYTHON_SPACES.has(name.unicode_at(start)):
		start += 1
	while end > start and PYTHON_SPACES.has(name.unicode_at(end - 1)):
		end -= 1
	var cleaned: String = ""
	for index: int in range(start, mini(end, start + 48)):
		var character: String = name[index]
		cleaned += "_" if name.unicode_at(index) < 32 or "<>:\"/\\|?*".contains(character) else character
	while cleaned.begins_with(" ") or cleaned.begins_with("."):
		cleaned = cleaned.substr(1)
	while cleaned.ends_with(" ") or cleaned.ends_with("."):
		cleaned = cleaned.left(cleaned.length() - 1)
	return DEFAULT_NAME if cleaned.is_empty() else cleaned


# {
#   責務: [is_slot_name: 置き場の直下を指すJSONのファイル名かを判定します]
#   処理: [1: 区切り・ドライブ指定を含むものを拒否します; 2: 拡張子がjsonか確かめます]
#   引数: [name: ファイル名]
#   戻り値: [bool: 枠の名前ならtrue]
# }
static func is_slot_name(name: String) -> bool:
	if name.contains("/") or name.contains("\\") or name.contains(":"):
		return false
	return name.get_extension().to_lower() == "json"


# {
#   責務: [is_link: 項目がリンクやジャンクションそのものかを返します]
#   処理: [1: 親フォルダから末尾の名前を調べます]
#   引数: [absolute: OS絶対パス]
#   戻り値: [bool: リンクならtrue]
# }
static func is_link(absolute: String) -> bool:
	var dir: DirAccess = DirAccess.open(absolute.get_base_dir())
	return dir != null and dir.is_link(absolute.get_file())


# {
#   責務: [is_taken: 名前がファイル・フォルダ・リンクで使われているかを返します]
#   処理: [1: 3種類を順に確かめます]
#   引数: [absolute: OS絶対パス]
#   戻り値: [bool: 使用中ならtrue]
# }
static func is_taken(absolute: String) -> bool:
	return FileAccess.file_exists(absolute) or DirAccess.dir_exists_absolute(absolute) or is_link(absolute)


# {
#   責務: [unused_slot: 既存を上書きしない枠のパスを返します]
#   処理: [1: 名前そのままを試します; 2: 使用中なら_2から番号を付けます]
#   引数: [directory: 置き場; stem: ファイル名の本体]
#   戻り値: [String: 未使用のOS絶対パス]
# }
static func unused_slot(directory: String, stem: String) -> String:
	var target: String = directory.path_join(stem + ".json")
	var suffix: int = 2
	while is_taken(target):
		target = directory.path_join("%s_%d.json" % [stem, suffix])
		suffix += 1
	return target


# {
#   責務: [slot_names: 置き場直下のJSONの名前を、更新時刻の新しい順で返します]
#   処理: [1: 隠し項目とリンクも含めて列挙し、本物のフォルダは除きます; 2: 時刻の降順、同じなら名前順にします]
#   引数: [directory: 置き場]
#   戻り値: [Array: ファイル名の配列]
# }
static func slot_names(directory: String) -> Array:
	var entries: Array = []
	var dir: DirAccess = DirAccess.open(directory)
	if dir == null:
		return entries
	dir.include_hidden = true
	dir.list_dir_begin()
	var name: String = dir.get_next()
	while not name.is_empty():
		if name.get_extension().to_lower() == "json" and (dir.is_link(name) or not dir.current_is_dir()):
			entries.append([FileAccess.get_modified_time(directory.path_join(name)), name])
		name = dir.get_next()
	dir.list_dir_end()
	entries.sort_custom(func(left: Array, right: Array) -> bool:
		return left[1] < right[1] if left[0] == right[0] else left[0] > right[0])
	return entries.map(func(entry: Array) -> String: return entry[1])


# {
#   責務: [read_payload: セーブを厳密なUTF-8のJSONとして読みます]
#   処理: [1: リンクは拒否します; 2: バイト列がUTF-8でNULを含まないか確かめます; 3: 厳密なJSON解析を行います]
#   引数: [absolute: OS絶対パス]
#   戻り値: [Dictionary: ok・data・error]
# }
static func read_payload(absolute: String) -> Dictionary:
	if is_link(absolute):
		return {"ok": false, "data": null, "error": "リンクは読み込めません"}
	var file: FileAccess = FileAccess.open(absolute, FileAccess.READ)
	if file == null:
		return {"ok": false, "data": null, "error": error_string(FileAccess.get_open_error())}
	var bytes: PackedByteArray = file.get_buffer(file.get_length())
	file.close()
	# 不正なバイトは置換されて読めてしまい、保存で元の内容を失うため先に拒否します。
	if not _utf8_valid(bytes):
		return {"ok": false, "data": null, "error": "UTF-8として読めません"}
	var parsed: Dictionary = StrictJsonReader.parse(bytes.get_string_from_utf8())
	return {"ok": str(parsed["error"]).is_empty(), "data": parsed["data"], "error": parsed["error"]}


# {
#   責務: [copy_new: 既存の先を上書きせずに複製します]
#   処理: [1: 先が普通のファイルなら何もしません; 2: 先がフォルダやリンクなら失敗にします; 3: 一時名へ複製してから改名します]
#   引数: [source: 元; target: 先; copy: 複製の実装。空ならDirAccess.copy_absolute（試験で失敗を起こすために差し替えます）]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
static func copy_new(source: String, target: String, copy: Callable = Callable()) -> String:
	if is_link(target) or DirAccess.dir_exists_absolute(target):
		return "複製先がファイルではありません: " + target
	if FileAccess.file_exists(target):
		return ""
	var temporary: String = target + ".tmp"
	var counter: int = 2
	while is_taken(temporary):
		temporary = "%s.tmp%d" % [target, counter]
		counter += 1
	var mover: Callable = copy if copy.is_valid() else Callable(DirAccess, "copy_absolute")
	var result: int = mover.call(source, temporary)
	if result == OK:
		result = DirAccess.rename_absolute(temporary, target)
	if result == OK:
		return ""
	DirAccess.remove_absolute(temporary)
	return error_string(result)


# {
#   責務: [_utf8_valid: バイト列が正しいUTF-8で、NULを含まないかを調べます]
#   処理: [1: 先頭バイトから長さを決めます; 2: 後続バイトと最短表現・代用符号を確かめます]
#   引数: [bytes: ファイルの内容]
#   戻り値: [bool: 正しければtrue]
# }
static func _utf8_valid(bytes: PackedByteArray) -> bool:
	var size: int = bytes.size()
	var index: int = 0
	while index < size:
		var first: int = bytes[index]
		if first > 0 and first < 0x80:
			index += 1
			continue
		var length: int = 2 if first >= 0xC2 and first <= 0xDF else (3 if first >= 0xE0 and first <= 0xEF else (4 if first >= 0xF0 and first <= 0xF4 else 0))
		if length == 0 or index + length > size:
			return false
		for offset: int in range(1, length):
			if bytes[index + offset] & 0xC0 != 0x80:
				return false
		var second: int = bytes[index + 1]
		if (first == 0xE0 and second < 0xA0) or (first == 0xED and second > 0x9F) or (first == 0xF0 and second < 0x90) or (first == 0xF4 and second > 0x8F):
			return false
		index += length
	return true
