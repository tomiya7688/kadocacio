class_name DistributionRoots
extends RefCounted
## 同梱データの基準フォルダと利用者データの保存先を、引数だけで決めます。OSや実行環境には触れません（値の取得はMigrationPathsが行います）。


# {
#   責務: [resolve: 同梱データの基準フォルダと利用者データの親フォルダを決めます]
#   処理: [1: 環境変数の指定があれば両方に使います; 2: 編集用ならプロジェクトの親を両方に使います; 3: 配布版でEXEの隣に書けるならEXEの隣を両方に使います; 4: 書けなければ同梱データはEXEの隣、利用者データはユーザーフォルダにし、退避を記録します]
#   引数: [exported: 配布版ならtrue; exe_dir: EXEのフォルダ（/区切り）; project_dir: 編集用の基準フォルダ; env_root: 環境変数KADOCALCIO_DATA_ROOTの値（空なら未指定）; exe_writable: EXEの隣に書けるか; user_dir: ユーザーフォルダ]
#   戻り値: [Dictionary: data_root（同梱データ）・user_root（利用者データの親。user_data/はこの下に作る）・fallback（ユーザーフォルダへ退避したらtrue）]
# }
static func resolve(exported: bool, exe_dir: String, project_dir: String, env_root: String, exe_writable: bool, user_dir: String) -> Dictionary:
	if not env_root.is_empty():
		return _result(env_root, env_root, false)
	if not exported:
		return _result(project_dir, project_dir, false)
	if exe_writable:
		return _result(exe_dir, exe_dir, false)
	return _result(exe_dir, user_dir, true)


# {
#   責務: [is_writable_dir: フォルダを作り、その中へ試し書きして消せるかを確かめます]
#   処理: [1: 同名のファイルがあれば偽; 2: フォルダを作る（既にあれば何もしない）; 3: プロセス番号を含む試し書きのファイルを開く; 4: 試し書きのファイルを消す]
#   引数: [path: 確かめるフォルダのOS絶対パス]
#   戻り値: [bool: 書けて消せたらtrue。途中で失敗したらfalse]
#   副作用: [一時的に試し書きのファイルを作って消します。成功時は残しません]
# }
static func is_writable_dir(path: String) -> bool:
	# 既存のファイルをフォルダとして作ろうとするとエンジンの誤り表示が出るため、先に弾きます。
	if FileAccess.file_exists(path):
		return false
	if DirAccess.make_dir_recursive_absolute(path) != OK:
		return false
	# 同時に起動した別のプロセスと試し書きの名前が衝突しないよう、プロセス番号を含めます。
	var probe: String = path.path_join(".kadocalcio_write_probe_%d" % OS.get_process_id())
	var file: FileAccess = FileAccess.open(probe, FileAccess.WRITE)
	if file == null:
		return false
	file.close()
	return DirAccess.remove_absolute(probe) == OK


# {
#   責務: [_result: 基準フォルダの組の戻り値を作ります]
#   処理: [1: 三つの値を辞書にまとめます]
#   引数: [data_root: 同梱データの基準フォルダ; user_root: 利用者データの親; fallback: 退避したか]
#   戻り値: [Dictionary: data_root・user_root・fallback]
# }
static func _result(data_root: String, user_root: String, fallback: bool) -> Dictionary:
	return {"data_root": data_root, "user_root": user_root, "fallback": fallback}
