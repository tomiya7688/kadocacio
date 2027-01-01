# {
#   責務: [TeamEditorLocations: チームエディタが開ける場所（書込先と読み取り専用）と、改名時に旧IDを置き換える参照ファイルを決めます]
#   フィールド: [data_root: 同梱データの基準フォルダ; user_base: 利用者データの親フォルダ; write_root: 保存と削除を許すチームフォルダ; read_only_roots: 開くだけのチームフォルダ一覧]
# }
class_name TeamEditorLocations
extends RefCounted

var data_root: String = ""
var user_base: String = ""
var write_root: String = ""
var read_only_roots: PackedStringArray = PackedStringArray()


# {
#   責務: [_init: 基準フォルダと配布形態から、書込先と読み取り専用の場所を決めます]
#   処理: [1: 利用者の親が空なら同梱の基準と同じにします; 2: 書込先をMigrationPathsで決めます; 3: もう一方のチームフォルダがあれば読み取り専用にします]
#   引数: [root: 同梱データの基準フォルダ（検査では一時フォルダ）; exported: 書き出した配布版ならtrue; user_root: 利用者データの親（空なら root と同じ）]
#   戻り値: [void: フォルダは作りません]
# }
func _init(root: String = "", exported: bool = false, user_root: String = "") -> void:
	data_root = root.replace("\\", "/").simplify_path()
	user_base = (user_root if not user_root.is_empty() else root).replace("\\", "/").simplify_path()
	write_root = MigrationPaths.team_write_root(user_base, exported)
	var other: String = data_root.path_join("teams" if exported else "user_data/teams")
	if DirAccess.dir_exists_absolute(other):
		read_only_roots.append(other)


# {
#   責務: [roots: 画面で選べる場所を、書込先を先頭にして返します]
#   処理: [1: 書込先の後ろへ読み取り専用を並べます]
#   引数: []
#   戻り値: [PackedStringArray: チームフォルダの絶対パス]
# }
func roots() -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray([write_root])
	result.append_array(read_only_roots)
	return result


# {
#   責務: [shadows_write_root: 読み取り専用の場所が、試合側の探索で書込先より優先されるかを返します]
#   処理: [1: MigrationPathsと同じくuser_data/teamsが最優先なので、それが読み取り専用かを調べます]
#   引数: [index: rootsの番号]
#   戻り値: [bool: 同じIDの保存ファイルが隠れる場所ならtrue]
# }
func shadows_write_root(index: int) -> bool:
	return index > 0 and roots()[index] == user_base.path_join("user_data/teams")


# {
#   責務: [priority_roots: 試合側の探索で書込先より優先される場所を返します]
#   処理: [1: user_data/teamsが書込先でなければ、それを返します。後から作られる場合もあるため、有無は調べません]
#   引数: []
#   戻り値: [PackedStringArray: チームフォルダの絶対パス。書込先が最優先なら空]
# }
func priority_roots() -> PackedStringArray:
	var first: String = user_base.path_join("user_data/teams")
	return PackedStringArray() if write_root == first else PackedStringArray([first])


# {
#   責務: [reference_files: 改名で旧IDを置き換える対象を、Python版のupdate_team_file_referencesと同じ範囲で集めます]
#   処理: [1: リーグ定義と進行の固定パスを並べます; 2: テンプレートとセーブのフォルダ直下のJSONを足します]
#   引数: []
#   戻り値: [PackedStringArray: 置換を試すJSONの絶対パス。存在しないものを含みます]
# }
func reference_files() -> PackedStringArray:
	var parent: String = write_root.get_base_dir()
	var files: PackedStringArray = PackedStringArray([
		user_base.path_join("user_data/config/leagues.json"),
		user_base.path_join("user_data/saves/league_state.json"),
		parent.path_join("leagues.json"),
		parent.path_join("league_state.json"),
	])
	for folder: String in [
		user_base.path_join("user_data/config/league_templates"),
		user_base.path_join("user_data/saves"),
		parent.path_join("league_templates"),
		parent.path_join("league_save"),
	]:
		if not DirAccess.dir_exists_absolute(folder):
			continue
		for name: String in DirAccess.get_files_at(folder):
			var path: String = folder.path_join(name)
			if name.get_extension().to_lower() == "json" and not files.has(path):
				files.append(path)
	return files
