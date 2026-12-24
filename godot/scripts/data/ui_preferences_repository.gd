class_name UiPreferencesRepository
extends RefCounted
## Godot-only user config. Never seeds/writes Python preferences, teams or saves.

var diagnostic: String = ""


func load_preferences(path: String) -> UiPreferences:
	diagnostic = ""
	if not FileAccess.file_exists(path):
		return UiPreferences.from_payload({})
	var parsed: Dictionary = StrictJsonReader.read_file(path)
	if not (parsed["error"] as String).is_empty() or not parsed["data"] is Dictionary:
		diagnostic = "Godot設定を読み込めないため既定値で起動します（自動上書きしません）"
		return UiPreferences.from_payload({})
	return UiPreferences.from_payload(parsed["data"] as Dictionary)


# {
#   責務: [save_preferences: 画面設定を指定のパスへ、固定名の一時ファイルを使わずに書き出す]
#   処理: [1: 保存先のフォルダを作る; 2: TeamFileStore.write_json_atomicで未使用の一時名から置き換える; 3: 置き換えの成否をErrorに直す]
#   引数: [path: 保存先のOS絶対パス; preferences: 保存する画面設定]
#   戻り値: [Error: OKは成功。フォルダ作成の失敗はそのErrorで、置き換えの失敗はERR_FILE_CANT_WRITE]
#   補足: [write_json_atomicの詳しい失敗理由はErrorに含まれないため、呼び出し側は汎用の書込み失敗として扱います]
# }
func save_preferences(path: String, preferences: UiPreferences) -> Error:
	var status: Error = DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if status != OK:
		return status
	var result: Dictionary = TeamFileStore.write_json_atomic(path, preferences.to_payload())
	return OK if result["ok"] else ERR_FILE_CANT_WRITE
