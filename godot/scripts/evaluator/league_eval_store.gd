# {
#   責務: [LeagueEvalStore: 評価の保存先への追記（jsonl）・読込み・途中状態を残さない置換を行います。Python版 scripts/tools/league_evaluation_report.py の append_jsonl・read_jsonl・write_json_atomic に当たります]
#   補足: [置換は同じフォルダの一時ファイルを書いてから名前を変えます。追記は既存の行の後ろへ足すだけです]
# }
class_name LeagueEvalStore
extends RefCounted


# {
#   責務: [append_line: 一行のJSONを既存のファイルの末尾へ足します（無ければ作ります）]
#   処理: [1: 親フォルダを作る; 2: 既存なら末尾へ移動して開く、無ければ新規に開く; 3: JSONを一行と改行で書く]
#   引数: [path: 追記先の絶対パス; payload: 書く辞書]
#   戻り値: [Error: 成功はOK、失敗はその理由]
#   副作用: [ファイルに一行足します]
# }
static func append_line(path: String, payload: Dictionary) -> Error:
	var folder: Error = DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if folder != OK and folder != ERR_ALREADY_EXISTS:
		return folder
	var file: FileAccess = null
	if FileAccess.file_exists(path):
		file = FileAccess.open(path, FileAccess.READ_WRITE)
		if file != null:
			file.seek_end()
	else:
		file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(payload) + "\n")
	file.close()
	return OK


# {
#   責務: [read_rows: jsonl の行を辞書の配列として読みます（壊れた行と辞書でない行は飛ばします）]
#   処理: [1: 無ければ空を返す; 2: 行ごとにJSONとして読み、辞書だけを集める]
#   引数: [path: 読む絶対パス]
#   戻り値: [Array: 辞書の配列]
# }
static func read_rows(path: String) -> Array:
	var rows: Array = []
	if not FileAccess.file_exists(path):
		return rows
	var text: String = FileAccess.get_file_as_string(path)
	for line: String in text.split("\n"):
		var trimmed: String = line.strip_edges()
		if trimmed.is_empty():
			continue
		var parsed: Variant = JSON.parse_string(trimmed)
		if parsed is Dictionary:
			rows.append(parsed)
	return rows


# {
#   責務: [write_atomic: 文字列を同じフォルダの一時ファイル経由で置き換えます（途中で失敗しても元の内容を残します）]
#   処理: [1: 親フォルダを作る; 2: 一意な一時ファイルへ書く; 3: 一時ファイルを正式な名前へ移す（失敗なら一時ファイルを消す）]
#   引数: [path: 書込み先の絶対パス; text: 書く文字列]
#   戻り値: [Error: 成功はOK、失敗はその理由]
#   副作用: [書込み先を置き換えます]
# }
static func write_atomic(path: String, text: String) -> Error:
	var folder: Error = DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if folder != OK and folder != ERR_ALREADY_EXISTS:
		return folder
	var temporary: String = path.get_base_dir().path_join(".%s.%d.tmp" % [path.get_file(), randi()])
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(text)
	file.close()
	var moved: Error = DirAccess.rename_absolute(temporary, path)
	if moved != OK:
		DirAccess.remove_absolute(temporary)
	return moved


# {
#   責務: [write_json: 辞書を整った JSON の文字列にして原子的に置き換えます]
#   処理: [1: JSON の文字列にする（二段の字下げ）; 2: write_atomic で置き換える]
#   引数: [path: 書込み先の絶対パス; payload: 書く辞書]
#   戻り値: [Error: 成功はOK、失敗はその理由]
#   副作用: [書込み先を置き換えます]
# }
static func write_json(path: String, payload: Dictionary) -> Error:
	return write_atomic(path, JSON.stringify(payload, "  ") + "\n")
