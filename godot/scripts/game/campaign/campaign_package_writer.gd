# {
#   責務: [CampaignPackageWriter: 新しいキャンペーンのフォルダ一式（campaign.json・club.json・players.json・competition.json・replay/）を一時フォルダへ書いてから、名前を変えて一度に置きます]
#   フィールド: [STAGING_DIR_NAME: 一時フォルダの名前（保存先の直下）; REPLAY_DIR_NAME: 空の記録のフォルダ名]
#   補足: [途中で失敗したら一時フォルダを消し、保存先へは何も残しません。同じIDのフォルダが既にあれば触らずに拒否します。campaign.json は既存の CampaignSaveStore で書きます]
# }
class_name CampaignPackageWriter
extends RefCounted

const STAGING_DIR_NAME: String = ".creating"
const REPLAY_DIR_NAME: String = "replay"


# {
#   責務: [write: キャンペーンの状態と付随の文書を一時フォルダへ書き、検査の後に正式な名前へ変えます]
#   処理: [1: IDの形と保存先の既存を確かめる（既存なら拒否）; 2: 一時フォルダを作り直す; 3: campaign.json を既存の保存で書く; 4: 付随の文書を原子的に書く; 5: replay のフォルダを作る; 6: 検査の関数を一時フォルダに対して呼ぶ; 7: フォルダ名を変える; 8: 失敗した時は一時フォルダを消す]
#   引数: [saves_dir: キャンペーンの保存先（絶対パス）; state: キャンペーンの状態（IDを含む）; documents: ファイル名から保存する辞書（club.json・players.json・competition.json）; verify: 一時フォルダの絶対パスを受けて、問題があれば理由の文字列を返す関数（無ければ検査を省く）]
#   戻り値: [Dictionary: ok（成功の真偽）・directory（成功時の最終フォルダ）・error（失敗の理由）]
#   副作用: [成功した時だけ saves_dir の直下に新しいフォルダを作ります。失敗時は一時フォルダを消します]
# }
static func write(saves_dir: String, state: CampaignState, documents: Dictionary, verify: Callable = Callable()) -> Dictionary:
	var campaign_id: String = state.campaign_id
	if not CampaignSaveCodec.is_valid_campaign_id(campaign_id):
		return _failure("campaign_idが不正です")
	var base: String = saves_dir.replace("\\", "/").simplify_path()
	var final_dir: String = base.path_join(campaign_id)
	if DirAccess.dir_exists_absolute(final_dir) or FileAccess.file_exists(final_dir):
		return _failure("同じIDのキャンペーンが既にあります（既存のデータには触れません）: " + campaign_id)
	var staging_root: String = base.path_join(STAGING_DIR_NAME)
	var staging: String = staging_root.path_join(campaign_id)
	if DirAccess.dir_exists_absolute(staging):
		_remove_tree(staging)
	var problem: String = _write_all(staging_root, state, staging, documents, verify)
	if not problem.is_empty():
		_remove_tree(staging)
		_remove_empty(staging_root)
		return _failure(problem)
	var renamed: Error = DirAccess.rename_absolute(staging, final_dir)
	if renamed != OK:
		_remove_tree(staging)
		_remove_empty(staging_root)
		return _failure("保存先へ置けません: " + error_string(renamed))
	_remove_empty(staging_root)
	return {"ok": true, "directory": final_dir, "error": ""}


# {
#   責務: [_write_all: 一時フォルダへ全てのファイルを書き、検査を通します]
#   処理: [1: campaign.json を既存の保存で書く; 2: 付随の文書を一つずつ原子的に書く; 3: 検査の関数があれば一時フォルダへ呼ぶ]
#   引数: [staging_root: 一時フォルダの親（保存先の下）; state: 状態; staging: 一時フォルダの絶対パス; documents: 付随の文書; verify: 検査の関数]
#   戻り値: [String: 問題の理由（成功なら空）]
# }
static func _write_all(staging_root: String, state: CampaignState, staging: String, documents: Dictionary, verify: Callable) -> String:
	var saved: Dictionary = CampaignSaveStore.new(staging_root).save(state)
	if not (saved["ok"] as bool):
		return "campaign.json を書けません: " + str(saved["error"])
	var made: Error = DirAccess.make_dir_recursive_absolute(staging.path_join(REPLAY_DIR_NAME))
	if made != OK:
		return "replay のフォルダを作れません: " + error_string(made)
	var names: Array = documents.keys()
	names.sort()
	for name: Variant in names:
		var written: Dictionary = TeamFileStore.write_json_atomic(staging.path_join(str(name)), documents[name])
		if not (written["ok"] as bool):
			return str(name) + " を書けません: " + str(written["error"])
	if verify.is_valid():
		var problem: Variant = verify.call(staging)
		if problem is String and not (problem as String).is_empty():
			return "保存の検査に失敗しました: " + (problem as String)
	return ""


# {
#   責務: [_remove_tree: フォルダを中身ごと消します（一時フォルダ専用）]
#   処理: [1: 中のフォルダを再帰的に消す; 2: 中のファイルを消す; 3: 空になったフォルダを消す]
#   引数: [path: 消すフォルダの絶対パス]
#   戻り値: [void: 消せたものだけ消します]
#   副作用: [フォルダとファイルを削除します]
# }
static func _remove_tree(path: String) -> void:
	var directory: DirAccess = DirAccess.open(path)
	if directory == null:
		return
	for child: String in directory.get_directories():
		_remove_tree(path.path_join(child))
	for file_name: String in directory.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	DirAccess.remove_absolute(path)


# {
#   責務: [_remove_empty: 空のフォルダだけを消します（一時フォルダの親を片付ける用）]
#   処理: [1: 中身が無いかを見る; 2: 無ければ消す]
#   引数: [path: 消すフォルダの絶対パス]
#   戻り値: [void: 空なら消します]
# }
static func _remove_empty(path: String) -> void:
	var directory: DirAccess = DirAccess.open(path)
	if directory == null:
		return
	if directory.get_directories().is_empty() and directory.get_files().is_empty():
		DirAccess.remove_absolute(path)


# {
#   責務: [_failure: 失敗の結果を作ります]
#   処理: [1: ok を偽にし、理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: ok・directory（空）・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "directory": "", "error": message}
