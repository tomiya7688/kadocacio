# {
#   責務: [TeamEditorFilename: チーム名とフォルダ名を、保存先として安全な名前へ変換します。保存・移動・削除は行いません]
#   フィールド: []
# }
class_name TeamEditorFilename
extends RefCounted

const DEFAULT_NAME: String = "新規チーム"
const MAX_FOLDER_PART_LENGTH: int = 48


# {
#   責務: [safe_team_filename: チーム名を、禁止文字を置き換えた.json付きのファイル名にします]
#   処理: [1: 偽値は既定名にします; 2: 禁止文字と制御文字を「_」へ置き換えます; 3: 前後の空白とドットを除き、空なら既定名にします]
#   引数: [team_name: チーム名の入力値]
#   戻り値: [String: 「名前.json」の形式のファイル名]
# }
static func safe_team_filename(team_name: Variant) -> String:
	# 偽値の既定は Python 参照の「値 or 既定」と同じ集合で判定します。
	var base: String = TeamEditorNumber.py_text(team_name) if TeamEditorNumber.truthy(team_name) else DEFAULT_NAME
	var name: String = _replace_forbidden(base)
	name = TeamEditorNumber.strip_chars(name, " .")
	return (name if not name.is_empty() else DEFAULT_NAME) + ".json"


# {
#   責務: [safe_team_folder: フォルダ名を、保存先の階層として安全な部分の列へ変換します]
#   処理: [1: 区切りを統一し前後の空白と区切りを除きます; 2: 各部分で「.」「..」「空」を拒否します; 3: 禁止文字を置き換え、48文字までに切り詰めます]
#   引数: [folder_name: フォルダ名の入力値]
#   戻り値: [Dictionary: 成功はok=true・path=「/」区切りの部分列・error=空、失敗はok=false・path=空・error=説明文]
# }
static func safe_team_folder(folder_name: Variant) -> Dictionary:
	# 例外の代わりに結果を返し、Python参照のValueErrorと同じ文言を error に入れます。
	var raw: String = TeamEditorNumber.py_text(folder_name) if TeamEditorNumber.truthy(folder_name) else ""
	raw = TeamEditorNumber.py_strip(raw.replace("\\", "/"))
	raw = TeamEditorNumber.strip_chars(raw, "/")
	if raw.is_empty():
		return _result(true, "", "")
	var parts: PackedStringArray = []
	for value: String in raw.split("/"):
		if value == "" or value == "." or value == "..":
			return _result(false, "", "フォルダ名に . や .. は使用できません")
		var cleaned: String = TeamEditorNumber.strip_chars(_replace_forbidden(value), " .")
		if cleaned.is_empty():
			return _result(false, "", "フォルダ名が空です")
		parts.append(cleaned.substr(0, MAX_FOLDER_PART_LENGTH))
	return _result(true, "/".join(parts), "")


# {
#   責務: [_replace_forbidden: Windowsの禁止文字と制御文字を「_」へ置き換えます]
#   処理: [1: 禁止文字の正規表現で一文字ずつ置き換えます]
#   引数: [text: 置き換える文字列]
#   戻り値: [String: 置き換え後の新しい文字列]
# }
static func _replace_forbidden(text: String) -> String:
	# Python参照の文字集合 <>:"/\|?* と制御文字 \x00-\x1f を同じ順で扱います。
	var pattern: RegEx = RegEx.create_from_string("[<>:\"/\\\\|?*\\x00-\\x1f]")
	return pattern.sub(text, "_", true)


# {
#   責務: [_result: フォルダ名の変換結果を、呼び出し側が判定しやすい辞書にまとめます]
#   処理: [1: ok・path・errorの三項目を新しい辞書に入れます]
#   引数: [is_ok: 成功ならtrue; path: 結果の相対パス; error: 失敗時の説明]
#   戻り値: [Dictionary: ok・path・errorを持つ新しい辞書]
# }
static func _result(is_ok: bool, path: String, error: String) -> Dictionary:
	# 成功と失敗で同じ鍵を持たせ、読み取り側が分岐しやすくします。
	return {"ok": is_ok, "path": path, "error": error}
