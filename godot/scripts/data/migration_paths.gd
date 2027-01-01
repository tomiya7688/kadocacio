class_name MigrationPaths
extends RefCounted
## Sole development path boundary; distribution roots are deferred to #143.


static func data_root() -> String:
	var override: String = OS.get_environment("KADOCALCIO_DATA_ROOT")
	return override.replace("\\", "/").simplify_path() if not override.is_empty() else ProjectSettings.globalize_path("res://").path_join("..").simplify_path()


static func preferences_path() -> String:
	return data_root().path_join("user_data/config/godot_ui_settings.json")


static func team_roots() -> PackedStringArray:
	var roots: PackedStringArray = []
	for path: String in [data_root().path_join("user_data/teams"), data_root().path_join("teams")]:
		if DirAccess.dir_exists_absolute(path):
			roots.append(path)
	return roots


# {
#   責務: [team_write_root: チームエディタが書き込んでよいチームフォルダを、Python版のTEAMS_DIRと同じ考え方で返します]
#   処理: [1: ソースからの実行（開発版）はteams、書き出した配布版はuser_data/teamsを選びます]
#   引数: [root: データの基準フォルダ; exported: 書き出した配布版ならtrue]
#   戻り値: [String: 書込先の絶対パス。まだ存在しないこともあります]
# }
static func team_write_root(root: String, exported: bool) -> String:
	return root.path_join("user_data/teams" if exported else "teams")
