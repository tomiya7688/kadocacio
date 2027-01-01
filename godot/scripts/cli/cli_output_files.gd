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
#   処理: [1: 既にあれば失敗にする; 2: 同じフォルダの一時ファイルへ書く; 3: 一時ファイルを正式な名前へ移す（失敗なら一時ファイルを消す）]
#   引数: [path: 書込み先の絶対パス; text: 書く文字列]
#   戻り値: [Error: 成功はOK、既存は ERR_ALREADY_EXISTS、その他は書込みの失敗]
#   副作用: [一時ファイルを作り、成功時は書込み先を作ります]
# }
static func write_new(path: String, text: String) -> Error:
	if FileAccess.file_exists(path):
		return ERR_ALREADY_EXISTS
	var temporary: String = path.get_base_dir().path_join(".%s.%d.tmp" % [path.get_file(), randi()])
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(text)
	file.close()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(temporary)
		return ERR_ALREADY_EXISTS
	var moved: Error = DirAccess.rename_absolute(temporary, path)
	if moved != OK:
		DirAccess.remove_absolute(temporary)
	return moved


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
