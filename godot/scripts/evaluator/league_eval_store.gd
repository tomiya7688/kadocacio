# {
#   責務: [LeagueEvalStore: 評価の保存先への追記（jsonl）・読込み・途中状態を残さない置換・再開時の切り詰めを行います。Python版 scripts/tools/league_evaluation_report.py の append_jsonl・read_jsonl・write_json_atomic に当たります]
#   補足: [置換は同じフォルダの一時ファイルを書いてから名前を変えます。追記は既存の行の後ろへ足すだけです。書けなかった時は Error を返し、呼び出し側が止めます]
# }
class_name LeagueEvalStore
extends RefCounted


# {
#   責務: [append_line: 一行のJSONを既存のファイルの末尾へ足します（無ければ作ります）。書けなかった時は理由を返します]
#   処理: [1: 親フォルダを作る; 2: 既存なら末尾へ移動して開く、無ければ新規に開く; 3: JSONを一行と改行で書き、flush 後の失敗を確かめて閉じる]
#   引数: [path: 追記先の絶対パス; payload: 書く辞書]
#   戻り値: [Error: 成功はOK、失敗はその理由]
#   副作用: [ファイルに一行足します]
#   エラー: [フォルダ・ファイルを開けない時は開けなかった理由、書込みの失敗は get_error の理由を返します]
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
	var stored: bool = file.store_string(JSON.stringify(payload) + "\n")
	file.flush()
	var failure: Error = file.get_error()
	file.close()
	return _write_result(stored, failure)


# {
#   責務: [count_lines: ファイルの空でない行の数を返します（無ければ0）]
#   処理: [1: 空でない行を集めて数える]
#   引数: [path: 数える絶対パス]
#   戻り値: [int: 行の数]
# }
static func count_lines(path: String) -> int:
	return _lines_of(path).size()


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
#   責務: [trim_rows: jsonl の先頭 count 行だけを残します（再開時に、チェックポイントより先へ進んだ行を落とすため）]
#   処理: [1: 無ければ何もしない; 2: 空でない行を集め、最後の行が辞書として読めなければ壊れた末尾として数えずに落とす; 3: 残す行が今の行数と同じなら書かない; 4: 先頭の残す行だけを write_atomic で置き換える]
#   引数: [path: 切り詰める絶対パス; count: 残す行の数（0以下は0）]
#   戻り値: [Error: 成功はOK（書かなかった時もOK）、失敗はその理由]
#   副作用: [行数が変わる時だけ、ファイルを置き換えます]
#   補足: [count が実際の行数より多い時は、あるだけの行を残します（足りない行は作りません）]
# }
static func trim_rows(path: String, count: int) -> Error:
	if not FileAccess.file_exists(path):
		return OK
	var lines: Array = _lines_of(path)
	var usable: Array = lines.duplicate()
	if not usable.is_empty():
		# 末尾の判定は JSON.new().parse を使います（parse_string は失敗時に error を表示するため）。
		var parser: JSON = JSON.new()
		var tail_ok: bool = parser.parse(str(usable[usable.size() - 1])) == OK and parser.data is Dictionary
		if not tail_ok:
			usable.pop_back()
	var keep: int = mini(maxi(0, count), usable.size())
	if keep == lines.size():
		return OK
	var text: String = ""
	for index: int in range(keep):
		text += str(usable[index]) + "\n"
	return write_atomic(path, text)


# {
#   責務: [write_atomic: 文字列を同じフォルダの一時ファイル経由で置き換えます（途中で失敗しても元の内容を残します）]
#   処理: [1: 親フォルダを作る; 2: 一意な一時ファイルへ書き、flush 後の失敗を確かめる; 3: 一時ファイルを正式な名前へ移す（書込み・移動の失敗なら一時ファイルを消す）]
#   引数: [path: 書込み先の絶対パス; text: 書く文字列]
#   戻り値: [Error: 成功はOK、失敗はその理由]
#   副作用: [書込み先を置き換えます。失敗時は一時ファイルを消します]
#   エラー: [一時ファイルを開けない・書けない・移せない時は、その理由を返します]
# }
static func write_atomic(path: String, text: String) -> Error:
	var folder: Error = DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if folder != OK and folder != ERR_ALREADY_EXISTS:
		return folder
	var temporary: String = path.get_base_dir().path_join(".%s.%d.tmp" % [path.get_file(), randi()])
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var stored: bool = file.store_string(text)
	file.flush()
	var failure: Error = file.get_error()
	file.close()
	var written: Error = _write_result(stored, failure)
	if written != OK:
		DirAccess.remove_absolute(temporary)
		return written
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


# {
#   責務: [_lines_of: ファイルの空でない行（前後の空白を除いたもの）を順に集めます（無ければ空）]
#   処理: [1: 無ければ空を返す; 2: 改行で分けて空でない行だけ残す]
#   引数: [path: 読む絶対パス]
#   戻り値: [Array: 行の文字列の配列]
# }
static func _lines_of(path: String) -> Array:
	var lines: Array = []
	if not FileAccess.file_exists(path):
		return lines
	for line: String in FileAccess.get_file_as_string(path).split("\n"):
		var trimmed: String = line.strip_edges()
		if not trimmed.is_empty():
			lines.append(trimmed)
	return lines


# {
#   責務: [_write_result: 書込みの結果（store_string の真偽と flush 後の失敗）から Error を決めます]
#   処理: [1: 失敗の理由があればそれを返す; 2: 書けていなければ既定の書込み失敗を返す; 3: 両方よければ OK]
#   引数: [stored: store_string の戻り値; failure: flush 後に get_error で得た理由]
#   戻り値: [Error: OK か失敗の理由]
# }
static func _write_result(stored: bool, failure: Error) -> Error:
	if failure != OK:
		return failure
	if not stored:
		return ERR_FILE_CANT_WRITE
	return OK
