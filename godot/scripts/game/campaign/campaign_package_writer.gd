# {
#   責務: [CampaignPackageWriter: 新しいキャンペーンのフォルダ一式（campaign.json・club.json・players.json・competition.json・replay/）を、作成ごとに別の名前の一時フォルダへ書いてから、名前を変えて一度に置きます]
#   フィールド: [STAGING_DIR_NAME: 一時フォルダの親の名前（保存先の直下）; STAGING_PREFIX: 一時フォルダの名前の接頭辞（残骸の掃除はこれで自分のものだけを選ぶ）; MARKER_NAME: 一時フォルダの作成時刻を書く印のファイル; STALE_SECONDS: 残骸とみなす経過秒（24時間）; REPLAY_DIR_NAME: 空の記録のフォルダ名; MAX_CLAIM_TRIES: 名前の取得の試行の上限]
#   補足: [途中で失敗したら一時フォルダを消し、保存先へは何も残しません。同じIDのフォルダが既にあれば触らずに拒否します。campaign.json は既存の CampaignSaveStore で書きます]
# }
class_name CampaignPackageWriter
extends RefCounted

const STAGING_DIR_NAME: String = ".creating"
const STAGING_PREFIX: String = "creating-"
const MARKER_NAME: String = "claim.json"
const STALE_SECONDS: int = 86400
const REPLAY_DIR_NAME: String = "replay"
const MAX_CLAIM_TRIES: int = 100


# {
#   責務: [write: キャンペーンの状態と付随の文書を一時フォルダへ書き、検査の後に正式な名前へ変えます]
#   処理: [1: IDの形と保存先の既存を確かめる（既存なら拒否）; 2: 古い残骸のうち自分の接頭辞で24時間以上前のものを消す; 3: 作成ごとに別の名前の一時フォルダを取る; 4: campaign.json を既存の保存で書く; 5: 付随の文書を書き、replay を作り、検査を呼ぶ; 6: フォルダ名を変える; 7: 失敗した時は一時フォルダを消す]
#   引数: [saves_dir: キャンペーンの保存先（絶対パス）; state: キャンペーンの状態（IDを含む）; documents: ファイル名から保存する辞書（club.json・players.json・competition.json）; verify: 一時フォルダの中のキャンペーンのフォルダの絶対パスを受けて、問題があれば理由の文字列を返す関数（無ければ検査を省く）]
#   戻り値: [Dictionary: ok（成功の真偽）・directory（成功時の最終フォルダ）・error（失敗の理由）]
#   副作用: [成功した時だけ saves_dir の直下に新しいフォルダを作ります。古い自分の残骸を消すことがあります]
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
	var made_root: Error = DirAccess.make_dir_recursive_absolute(staging_root)
	if made_root != OK:
		return _failure("一時フォルダの親を作れません: " + error_string(made_root))
	remove_stale(staging_root, Time.get_unix_time_from_system())
	var claimed: Dictionary = _claim(staging_root)
	if not (claimed["ok"] as bool):
		return _failure(str(claimed["error"]))
	var staging: String = str(claimed["path"])
	var problem: String = _write_all(staging, state, documents, verify)
	if not problem.is_empty():
		_remove_tree(staging)
		return _failure(problem)
	var renamed: Error = DirAccess.rename_absolute(staging.path_join(campaign_id), final_dir)
	if renamed != OK:
		_remove_tree(staging)
		return _failure("保存先へ置けません: " + error_string(renamed))
	_remove_tree(staging)
	return {"ok": true, "directory": final_dir, "error": ""}


# {
#   責務: [remove_stale: 一時フォルダの親の中から、自分の接頭辞で作成から24時間以上たつ残骸だけを消します]
#   処理: [1: 親の直下の名前を一つずつ見る; 2: 接頭辞が違うもの・印が無いもの・新しいものは残す; 3: 印の作成時刻から経過を求め、古ければ中身ごと消す]
#   引数: [staging_root: 一時フォルダの親の絶対パス; now_unix: 現在の時刻（秒。掃除の判定にだけ使う）]
#   戻り値: [int: 消したフォルダの数]
#   副作用: [古い残骸のフォルダを消します]
# }
static func remove_stale(staging_root: String, now_unix: int) -> int:
	var directory: DirAccess = DirAccess.open(staging_root)
	if directory == null:
		return 0
	var removed: int = 0
	for child: String in directory.get_directories():
		if not child.begins_with(STAGING_PREFIX):
			continue
		# リンクは中へ入らず、目印も読まない（リンクの先は他人のフォルダかもしれないため）。
		if directory.is_link(child):
			continue
		var marker: Dictionary = _read_marker(staging_root.path_join(child))
		# 作成時刻が無い目印は古さを判定できないため、消さずに残します。
		if marker.is_empty() or not marker.has("created_unix"):
			continue
		var created: int = int(JsonValue.number(marker["created_unix"], 0.0))
		if now_unix - created >= STALE_SECONDS:
			_remove_tree(staging_root.path_join(child))
			removed += 1
	return removed


# {
#   責務: [_claim: 作成ごとに別の名前の一時フォルダを一つ取り、作成時刻の印を書きます]
#   処理: [1: 時刻と試行の番号から名前を作る; 2: 同じ名前のフォルダを作れたら取得とする（既にあれば次の番号）; 3: 印を書く]
#   引数: [staging_root: 一時フォルダの親の絶対パス]
#   戻り値: [Dictionary: ok・path（取得したフォルダの絶対パス）・error]
#   副作用: [一時フォルダを一つ作ります]
# }
static func _claim(staging_root: String) -> Dictionary:
	var stamp: int = Time.get_ticks_usec()
	for attempt: int in MAX_CLAIM_TRIES:
		var path: String = staging_root.path_join(STAGING_PREFIX + str(stamp) + "-" + str(attempt))
		if DirAccess.dir_exists_absolute(path):
			continue
		var made: Error = DirAccess.make_dir_absolute(path)
		if made != OK:
			return {"ok": false, "path": "", "error": "一時フォルダを作れません: " + error_string(made)}
		var marker: FileAccess = FileAccess.open(path.path_join(MARKER_NAME), FileAccess.WRITE)
		if marker == null:
			_remove_tree(path)
			return {"ok": false, "path": "", "error": "一時フォルダの印を書けません"}
		marker.store_string(JSON.stringify({"created_unix": int(Time.get_unix_time_from_system())}))
		marker.close()
		return {"ok": true, "path": path, "error": ""}
	return {"ok": false, "path": "", "error": "一時フォルダの名前を取れません"}


# {
#   責務: [_write_all: 一時フォルダの中へキャンペーンのフォルダ一式を書き、検査を通します]
#   処理: [1: campaign.json を既存の保存で書く（一時フォルダの中に campaign_id のフォルダを作る）; 2: 付随の文書を一つずつ原子的に書く; 3: replay を作る; 4: 検査の関数があればキャンペーンのフォルダに対して呼ぶ]
#   引数: [staging: 一時フォルダの絶対パス; state: 状態; documents: 付随の文書; verify: 検査の関数]
#   戻り値: [String: 問題の理由（成功なら空）]
# }
static func _write_all(staging: String, state: CampaignState, documents: Dictionary, verify: Callable) -> String:
	var saved: Dictionary = CampaignSaveStore.new(staging).save(state)
	if not (saved["ok"] as bool):
		return "campaign.json を書けません: " + str(saved["error"])
	var folder: String = staging.path_join(state.campaign_id)
	var names: Array = documents.keys()
	names.sort()
	for name: Variant in names:
		var written: Dictionary = TeamFileStore.write_json_atomic(folder.path_join(str(name)), documents[name])
		if not (written["ok"] as bool):
			return str(name) + " を書けません: " + str(written["error"])
	var made: Error = DirAccess.make_dir_recursive_absolute(folder.path_join(REPLAY_DIR_NAME))
	if made != OK:
		return "replay のフォルダを作れません: " + error_string(made)
	if verify.is_valid():
		var problem: Variant = verify.call(folder)
		if problem is String and not (problem as String).is_empty():
			return "保存の検査に失敗しました: " + (problem as String)
	return ""


# {
#   責務: [_read_marker: 一時フォルダの印を読みます（無い・壊れている時は空）]
#   処理: [1: 印のファイルを読む; 2: 辞書なら返す; 3: それ以外は空]
#   引数: [folder: 一時フォルダの絶対パス]
#   戻り値: [Dictionary: 印の内容（無ければ空）]
# }
static func _read_marker(folder: String) -> Dictionary:
	var path: String = folder.path_join(MARKER_NAME)
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return (parsed as Dictionary) if parsed is Dictionary else {}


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
	# 名前が「.」で始まる隠しフォルダ（一時フォルダの置き場）も消すため、隠しの項目も含めます。
	directory.include_hidden = true
	for child: String in directory.get_directories():
		var child_path: String = path.path_join(child)
		# リンクは中へ入らず、リンクだけを外します（向き先の中身は消しません）。
		if directory.is_link(child):
			_unlink(child_path)
		else:
			_remove_tree(child_path)
	for file_name: String in directory.get_files():
		var file_path: String = path.path_join(file_name)
		if directory.is_link(file_name):
			_unlink(file_path)
		else:
			DirAccess.remove_absolute(file_path)
	DirAccess.remove_absolute(path)


# {
#   責務: [_unlink: シンボリックリンクだけを外します（向き先のフォルダや中身は消しません）]
#   処理: [1: Godot の削除を試す（リンクを消す）; 2: 失敗し、Linux か macOS ならunlinkで外す（引数を分けて渡し、シェルは使わない）]
#   引数: [path: 外すリンクの絶対パス]
#   戻り値: [void: 外せたものだけ外します]
#   副作用: [リンクを一つ削除します（向き先は変えません）]
#   補足: [向き先のフォルダを再帰的に消さないため、中へ入る削除は使いません]
# }
static func _unlink(path: String) -> void:
	if DirAccess.remove_absolute(path) == OK:
		return
	if OS.get_name() == "Linux" or OS.get_name() == "macOS":
		OS.execute("unlink", [path])


# {
#   責務: [_failure: 失敗の結果を作ります]
#   処理: [1: ok を偽にし、理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: ok・directory（空）・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "directory": "", "error": message}
