# {
#   責務: [CampaignSaveStore: キャンペーンの保存フォルダの中の campaign.json を、既存のリーグのファイル処理（厳密なJSON読込・原子的な書込み）で読み書きします]
#   フィールド: [FILE_NAME: キャンペーンのファイル名; _saves_dir: キャンペーンを置くフォルダ（保存先の親）]
#   補足: [保存先は {利用者データの親}/user_data/saves/campaigns/<campaign_id>/campaign.json です（配布版はEXEの隣のuser_data、編集用は従来の場所）]
# }
class_name CampaignSaveStore
extends RefCounted

const FILE_NAME: String = "campaign.json"

var _saves_dir: String = ""


# {
#   責務: [_init: キャンペーンを置くフォルダを受け取ります]
#   処理: [1: 区切りを/にして簡潔なパスにする]
#   引数: [saves_dir: キャンペーンの親フォルダのOS絶対パス]
#   戻り値: [void: ファイルは作りません]
# }
func _init(saves_dir: String) -> void:
	_saves_dir = saves_dir.replace("\\", "/").simplify_path()


# {
#   責務: [list_campaign_ids: 保存先にあるキャンペーンのIDを昇順で返します（一時フォルダと印の無いフォルダは数えません）]
#   処理: [1: 保存先の直下のフォルダを見る; 2: 名前が「.」で始まるもの（一時フォルダ）を除く; 3: campaign.json があり、IDの形が正しいものだけを集める]
#   引数: []
#   戻り値: [Array[String]: キャンペーンのID（昇順。保存先が無い時は空）]
# }
func list_campaign_ids() -> Array[String]:
	var result: Array[String] = []
	var directory: DirAccess = DirAccess.open(_saves_dir)
	if directory == null:
		return result
	for child: String in directory.get_directories():
		if child.begins_with("."):
			continue
		if CampaignSaveCodec.is_valid_campaign_id(child) and FileAccess.file_exists(_saves_dir.path_join(child).path_join("campaign.json")):
			result.append(child)
	result.sort()
	return result


# {
#   責務: [default_saves_dir: 利用者データの既定のキャンペーン置き場を返します]
#   処理: [1: MigrationPaths.user_rootの下の user_data/saves/campaigns を返す]
#   引数: []
#   戻り値: [String: OS絶対パス（/区切り）]
# }
static func default_saves_dir() -> String:
	return MigrationPaths.user_root().path_join("user_data/saves/campaigns")


# {
#   責務: [campaign_path: キャンペーンのファイルのOS絶対パスを返します]
#   処理: [1: IDが安全か確かめる; 2: 置き場・IDのフォルダ・campaign.jsonを結合する]
#   引数: [campaign_id: キャンペーンのID]
#   戻り値: [String: 保存先のパス。IDが不正なら空]
# }
func campaign_path(campaign_id: String) -> String:
	if not CampaignSaveCodec.is_valid_campaign_id(campaign_id):
		return ""
	return _saves_dir.path_join(campaign_id).path_join(FILE_NAME)


# {
#   責務: [save: キャンペーン状態を保存します。読み返せない状態は書きません]
#   処理: [1: IDと保存先を確かめる; 2: JSONで値が変わらないか確かめる（NaN・無限大・文字列以外の辞書キー・StringName等）; 3: 保存形式へ変えて、読み返して検証できるか確かめる; 4: リンクとフォルダを拒否し、フォルダを作る; 5: 原子的な書込みで置き換える]
#   引数: [state: 保存するキャンペーン状態]
#   戻り値: [Dictionary: ok（書けたらtrue）・error（失敗の説明。成功は空）]
#   副作用: [成功時にcampaign.jsonを置き換えます。失敗時は元のファイルに触れません]
#   エラー: [IDが不正; 読み返せない状態; リンクやフォルダが同じ場所にある; 書込みの失敗]
# }
func save(state: CampaignState) -> Dictionary:
	var path: String = campaign_path(state.campaign_id)
	if path.is_empty():
		return {"ok": false, "error": "campaign_idが不正です"}
	# JSONへ書くと値が変わる状態は、書く前に理由つきで拒否します（元のファイルは残します）。
	var unsafe: String = CampaignSaveCodec.unsafe_reason(state)
	if not unsafe.is_empty():
		return {"ok": false, "error": "保存できない状態です: " + unsafe}
	var payload: Dictionary = CampaignSaveCodec.encode(state)
	# 書く前に読み返して検証し、検証できない状態で元のファイルを壊さないようにします。
	var check: Dictionary = CampaignSaveCodec.decode(payload)
	if not check["ok"]:
		return {"ok": false, "error": "保存できない状態です: " + str(check["error"])}
	var folder: String = path.get_base_dir()
	if LeagueSaveFiles.is_link(folder) or LeagueSaveFiles.is_link(path) or DirAccess.dir_exists_absolute(path):
		return {"ok": false, "error": LeagueSaveFiles.OUTSIDE}
	var made: Error = DirAccess.make_dir_recursive_absolute(folder)
	if made != OK:
		return {"ok": false, "error": error_string(made)}
	# リーグのセーブと同じ原子的な書込みで、途中失敗でも元の内容を残します。
	var written: Dictionary = TeamFileStore.write_json_atomic(path, payload)
	return {"ok": written["ok"], "error": written["error"]}


# {
#   責務: [load: キャンペーン状態を読み込みます。読込では一切書き込みません]
#   処理: [1: IDと保存先を確かめる; 2: 厳密なJSONとして読む; 3: 保存形式として検証し、IDがフォルダ名と一致するか確かめる]
#   引数: [campaign_id: 読み込むキャンペーンのID]
#   戻り値: [Dictionary: ok・state（失敗時null）・error]
#   エラー: [IDが不正; 見つからない; 読込の失敗; 未来・旧の版; 検証の失敗; IDの不一致]
# }
func load(campaign_id: String) -> Dictionary:
	var path: String = campaign_path(campaign_id)
	if path.is_empty():
		return {"ok": false, "state": null, "error": "campaign_idが不正です"}
	if not FileAccess.file_exists(path):
		return {"ok": false, "state": null, "error": "セーブデータが見つかりません"}
	var read: Dictionary = LeagueSaveFiles.read_payload(path)
	if not read["ok"]:
		return {"ok": false, "state": null, "error": "セーブデータを読み込めません: " + str(read["error"])}
	var decoded: Dictionary = CampaignSaveCodec.decode(read["data"])
	if not decoded["ok"]:
		return {"ok": false, "state": null, "error": str(decoded["error"])}
	var state: CampaignState = decoded["state"] as CampaignState
	# フォルダ名と中身のIDが違うセーブは、別のキャンペーンとして扱わず拒否します。
	if state.campaign_id != campaign_id:
		return {"ok": false, "state": null, "error": "campaign_idがフォルダ名と一致しません"}
	return {"ok": true, "state": state, "error": ""}
