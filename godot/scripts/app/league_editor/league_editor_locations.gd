# {
#   責務: [LeagueEditorLocations: リーグ編集画面が読み書きする標準テンプレートと個別テンプレートの場所を決めます。検査では一時フォルダを渡します]
#   フィールド: [data_root: データの基準フォルダ; default_path: 標準テンプレートの保存先; template_dir: 個別テンプレートのフォルダ]
#   補足: [リーグ戦を開始する画面（LeagueStartSession）と同じ決め方です。場所を決めるだけで、保存するまでファイルは書きません]
# }
class_name LeagueEditorLocations
extends RefCounted

var data_root: String = ""
var default_path: String = ""
var template_dir: String = ""


# {
#   責務: [_init: データの基準フォルダから標準と個別の保存先を決めます]
#   処理: [1: 区切りを/にそろえます; 2: user_data/config/leagues.json があればそれを、無ければ直下のleagues.jsonを標準の保存先にします; 3: 個別のフォルダをuser_data/config/league_templatesにします]
#   引数: [root: データの基準フォルダ（検査では一時フォルダ）]
#   戻り値: [void: フォルダやファイルは作りません]
# }
func _init(root: String = "") -> void:
	data_root = root.replace("\\", "/").simplify_path()
	var config: String = data_root.path_join("user_data/config")
	default_path = config.path_join("leagues.json")
	if not FileAccess.file_exists(default_path):
		default_path = data_root.path_join("leagues.json")
	template_dir = config.path_join("league_templates")
