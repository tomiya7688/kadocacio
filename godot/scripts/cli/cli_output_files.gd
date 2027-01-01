# {
#   責務: [CliOutputFiles: 出力ファイルを既存のファイルを上書きせず、途中状態を残さない形で書きます]
#   補足: [Python版の scripts/tools/cli_atomic_write.py と同じ考え方です。同じ名前の候補は連番で避け、書込みは一時ファイルからの置換で行います]
# }
class_name CliOutputFiles
extends RefCounted


# {
#   責務: [free_pair: JSONとCSVの組を、既存のどのファイルとも重ならない名前で決めます]
#   処理: [1: 秒の名前を基に候補を作る; 2: JSONかCSVのどちらかが既にあれば「_2」「_3」の連番を付けて次の候補にする; 3: 両方とも無い組を返す]
#   引数: [folder: 保存先フォルダ; stem: 基になる名前（拡張子なし）]
#   戻り値: [Dictionary: json と csv の絶対パス]
# }
static func free_pair(folder: String, stem: String) -> Dictionary:
	var suffix: int = 1
	while true:
		var name: String = stem if suffix == 1 else "%s_%d" % [stem, suffix]
		var json_path: String = folder.path_join(name + ".json")
		var csv_path: String = folder.path_join(name + ".csv")
		if not FileAccess.file_exists(json_path) and not FileAccess.file_exists(csv_path):
			return {"json": json_path, "csv": csv_path}
		suffix += 1
	return {}


# {
#   責務: [write_new: 既存のファイルを上書きせず、一時ファイルからの置換で文字列を書きます]
#   処理: [1: 既にあれば失敗にする; 2: 同じフォルダの一時ファイルへ書き、書込みの誤りを確かめる（誤りなら一時ファイルを消す）; 3: 一時ファイルを正式な名前へ移す（失敗なら一時ファイルを消す）]
#   引数: [path: 書込み先の絶対パス; text: 書く文字列]
#   戻り値: [Error: 成功はOK、既存は ERR_ALREADY_EXISTS、その他は書込みの失敗]
#   副作用: [一時ファイルを作り、成功時は書込み先を作ります]
# }
static func write_new(path: String, text: String) -> Error:
	if FileAccess.file_exists(path):
		return ERR_ALREADY_EXISTS
	var temporary: String = _temporary_path(path)
	var written: Error = _write_temporary(temporary, text)
	if written != OK:
		return written
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(temporary)
		return ERR_ALREADY_EXISTS
	var moved: Error = DirAccess.rename_absolute(temporary, path)
	if moved != OK:
		DirAccess.remove_absolute(temporary)
	return moved


# {
#   責務: [replace: 既存のファイルを含めて、一時ファイルへ書いてから置き換えます（書けなければ書込み先には触れません）]
#   処理: [1: 同じフォルダの一時ファイルへ書き、書込みの誤りを確かめる（誤りなら一時ファイルを消して返す）; 2: 既存の上へ置き換える（失敗なら一時ファイルを消す）]
#   引数: [path: 書込み先の絶対パス; text: 書く文字列]
#   戻り値: [Error: 成功はOK、その他は失敗の理由]
#   副作用: [一時ファイルを作り、成功時は書込み先の中身を置き換えます。失敗時は書込み先の元の中身を残します]
# }
static func replace(path: String, text: String) -> Error:
	var temporary: String = _temporary_path(path)
	var written: Error = _write_temporary(temporary, text)
	if written != OK:
		return written
	var moved: Error = DirAccess.rename_absolute(temporary, path)
	if moved != OK:
		DirAccess.remove_absolute(temporary)
	return moved


# {
#   責務: [_temporary_path: 書込み先と同じフォルダに置く一時ファイルの名前を作ります]
#   処理: [1: 書込み先のフォルダを取る; 2: 隠しファイル名に乱数を入れて作る]
#   引数: [path: 書込み先の絶対パス]
#   戻り値: [String: 一時ファイルの絶対パス]
# }
static func _temporary_path(path: String) -> String:
	return path.get_base_dir().path_join(".%s.%d.tmp" % [path.get_file(), randi()])


# {
#   責務: [_write_temporary: 一時ファイルへ文字列を書き、書込みの誤りを確かめます（誤りなら一時ファイルを消します）]
#   処理: [1: 開けなければ開く時の誤り; 2: 文字列を書く; 3: 書込みの誤りを確かめて閉じる; 4: 誤りなら一時ファイルを消して誤りを返す]
#   引数: [temporary: 一時ファイルの絶対パス; text: 書く文字列]
#   戻り値: [Error: 成功はOK、その他は失敗の理由]
#   副作用: [一時ファイルを作ります（失敗時は消します）]
# }
static func _write_temporary(temporary: String, text: String) -> Error:
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(text)
	var write_error: Error = file.get_error()
	file.close()
	if write_error != OK:
		DirAccess.remove_absolute(temporary)
	return write_error


# {
#   責務: [write_pair: JSONとCSVを順に書き、CSVが失敗したら今回書いたJSONを消します]
#   処理: [1: JSONを書く; 2: CSVを書く; 3: CSVが失敗したらJSONを消して失敗を返す]
#   引数: [json_path: JSONの出力先; json_text: JSONの中身; csv_path: CSVの出力先; csv_text: CSVの中身]
#   戻り値: [Error: 両方書けたらOK、失敗はその理由]
#   副作用: [失敗時は今回作ったJSONを消します（既存のファイルは触りません）]
# }
static func write_pair(json_path: String, json_text: String, csv_path: String, csv_text: String) -> Error:
	var json_error: Error = write_new(json_path, json_text)
	if json_error != OK:
		return json_error
	var csv_error: Error = write_new(csv_path, csv_text)
	if csv_error != OK:
		DirAccess.remove_absolute(json_path)
	return csv_error
