# {
#   責務: [LeagueEditorLocations: リーグ編集画面が読み書きする標準テンプレートと個別テンプレートの場所を決めます。検査では一時フォルダを渡します]
#   フィールド: [data_root: 同梱データの基準フォルダ; save_path: 標準テンプレートの保存先（常に利用者の設定）; bundled_path: 同梱の標準テンプレート; template_dir: 個別テンプレートのフォルダ]
#   補足: [読込と保存を分けます。同梱のleagues.jsonは読むだけで、書き換えません。リーグ戦を開始する画面（LeagueStartSession）は読込の決め方を同じにします。場所を決めるだけで、保存するまでファイルは書きません]
# }
class_name LeagueEditorLocations
extends RefCounted

var data_root: String = ""
var save_path: String = ""
var bundled_path: String = ""
var template_dir: String = ""


# {
#   責務: [_init: データの基準フォルダから標準と個別の保存先を決めます]
#   処理: [1: 区切りを/にそろえます; 2: 保存先は常にuser_data/config/leagues.jsonにします; 3: 同梱の場所を直下のleagues.jsonにします（読込みはread_pathで決めます）; 4: 個別のフォルダをuser_data/config/league_templatesにします]
#   引数: [root: 同梱データの基準フォルダ（検査では一時フォルダ）; user_root: 利用者データの親（空なら root と同じ）]
#   戻り値: [void: フォルダやファイルは作りません]
# }
func _init(root: String = "", user_root: String = "") -> void:
	data_root = root.replace("\\", "/").simplify_path()
	var config: String = (user_root if not user_root.is_empty() else root).replace("\\", "/").simplify_path().path_join("user_data/config")
	save_path = config.path_join("leagues.json")
	bundled_path = data_root.path_join("leagues.json")
	template_dir = config.path_join("league_templates")


# {
#   責務: [read_path: 標準テンプレートを読むファイルを、読む時点で決めます]
#   処理: [1: 利用者の設定が今あればそれを返します; 2: 無ければ同梱のleagues.jsonを返します]
#   引数: []
#   戻り値: [String: 読むファイルのパス（同梱も無い時は同梱のパス）]
# }
func read_path() -> String:
	if FileAccess.file_exists(save_path):
		return save_path
	return bundled_path
