# {
#   責務: [LeagueSaveStore: 指定されたセーブ置き場の一覧・読込・保存・新規作成・削除と、使用中の枠の管理を行います。画面には依存しません]
#   フィールド: [save_dir: 置き場のOS絶対パス; save_path: 保存先の枠（空なら保存しません）; failed_save_path: 読込に失敗した枠; save_name: 現在の枠名;
#          last_load_error: 直近の読込の失敗; last_save_error: 直近の保存の失敗; _default_template: 既定のテンプレート; _base_choices: 外部の選択肢;
#          _rename: 改名の実装; _copy: 複製の実装]
# }
class_name LeagueSaveStore
extends RefCounted

var save_dir: String = ""
var save_path: String = ""
var failed_save_path: String = ""
var save_name: String = LeagueSaveFiles.DEFAULT_NAME
var last_load_error: String = ""
var last_save_error: String = ""
var _default_template: Dictionary = {}
var _base_choices: Array = []
var _rename: Callable = Callable()
var _copy: Callable = Callable()


# {
#   責務: [_init: 置き場と、補う値を受け取ります。置き場の既定値はありません]
#   処理: [1: 置き場を実パスにします; 2: テンプレートと選択肢を複製します]
#   引数: [directory: 置き場のパス; default_template: セーブに定義が無い時のテンプレート; base_choices: 外部の選択肢; rename: 改名の実装; copy: 複製の実装]
#   戻り値: [void: ファイルは作りません]
# }
func _init(directory: String, default_template: Dictionary, base_choices: Array, rename: Callable = Callable(), copy: Callable = Callable()) -> void:
	save_dir = ProjectSettings.globalize_path(directory.replace("\\", "/")).simplify_path().trim_suffix("/")
	_default_template = default_template.duplicate(true)
	_base_choices = base_choices.duplicate(true)
	_rename = rename
	_copy = copy


# {
#   責務: [adopt_legacy_state: 旧単独セーブを、自動セーブの枠が無い時だけ複製します]
#   処理: [1: 元が無ければ何もしません; 2: 置き場を作り上書きせず複製します]
#   引数: [legacy_path: 旧league_state.jsonのパス]
#   戻り値: [String: 失敗の説明（成功や対象なしは空）]
# }
func adopt_legacy_state(legacy_path: String) -> String:
	var source: String = ProjectSettings.globalize_path(legacy_path)
	if not FileAccess.file_exists(source):
		return ""
	DirAccess.make_dir_recursive_absolute(save_dir)
	return LeagueSaveFiles.copy_new(source, _default_path(), _copy)


# {
#   責務: [list_saves: 置き場の全枠を診断付きで返します]
#   処理: [1: 新しい順に各ファイルを調べます]
#   引数: []
#   戻り値: [Array: LeagueSaveDiagnostics.inspectの結果]
# }
func list_saves() -> Array:
	var result: Array = []
	var known: Dictionary = _known_ids()
	for name: String in LeagueSaveFiles.slot_names(save_dir):
		result.append(LeagueSaveDiagnostics.inspect(save_dir.path_join(name), known, _default_template))
	return result


# {
#   責務: [load_default: 起動時に自動セーブを読みます。無ければ新しい状態を作って保存します]
#   処理: [1: 無ければ自動セーブを保存先にします; 2: あれば読み込みます; 3: 選択肢を結び付けて保存します（失敗した枠には書きません）]
#   引数: []
#   戻り値: [Dictionary: ok・state（失敗時も保存しない新しい状態）・errors]
# }
func load_default() -> Dictionary:
	var target: String = _default_path()
	var state: LeagueSeasonState = _new_state()
	var errors: Array = []
	if LeagueSaveFiles.is_taken(target):
		var applied: Dictionary = _read_and_apply(target)
		if applied["ok"]:
			state = applied["state"]
		else:
			errors = [applied["error"]]
	else:
		save_path = target
		failed_save_path = ""
		last_load_error = ""
	LeagueTeamRefresh.refresh(state, _base_choices)
	if errors.is_empty():
		save(state)
	return {"ok": errors.is_empty(), "state": state, "errors": errors}


# {
#   責務: [load_save: 指定の枠を読み込み、選択肢を結び付けて保存します]
#   処理: [1: 名前の範囲を検査します; 2: 診断で理由があれば読みません; 3: 移行と適用を行います; 4: 選択肢を整えて保存します]
#   引数: [file_name: 置き場直下のファイル名]
#   戻り値: [Dictionary: ok・state（失敗時null）・errors]
# }
func load_save(file_name: String) -> Dictionary:
	if not LeagueSaveFiles.is_slot_name(file_name):
		last_load_error = LeagueSaveFiles.OUTSIDE
		failed_save_path = ""
		return _load_failure([last_load_error])
	var target: String = save_dir.path_join(file_name)
	var errors: Array = ["セーブデータが見つかりません"]
	if FileAccess.file_exists(target) or LeagueSaveFiles.is_link(target):
		errors = LeagueSaveDiagnostics.inspect(target, _known_ids(), _default_template)["errors"]
	if not errors.is_empty():
		last_load_error = " / ".join(PackedStringArray(errors.slice(0, 2)))
		failed_save_path = target
		return _load_failure(errors)
	var applied: Dictionary = _read_and_apply(target)
	if not applied["ok"]:
		return _load_failure([applied["error"]])
	var state: LeagueSeasonState = applied["state"]
	LeagueTeamRefresh.refresh(state, _base_choices)
	save(state)
	return {"ok": true, "state": state, "errors": []}


# {
#   責務: [create_new_save: 既存を上書きしない新しい枠を作って保存します]
#   処理: [1: 未使用の名前を決めます; 2: テンプレートと選択肢から初期状態を作ります; 3: 保存します]
#   引数: [name: 枠名; template: 使うテンプレート。空なら既定]
#   戻り値: [Dictionary: ok・state・path・error]
# }
func create_new_save(name: String, template: Dictionary = {}) -> Dictionary:
	var target: String = LeagueSaveFiles.unused_slot(save_dir, LeagueSaveFiles.safe_stem(name))
	var state: LeagueSeasonState = _new_state()
	if not template.is_empty():
		LeagueSaveCodec.apply_template(state, template)
	state.save_name = target.get_file().get_basename()
	save_name = state.save_name
	save_path = target
	last_load_error = ""
	failed_save_path = ""
	LeagueTeamRefresh.new_season(state, _base_choices)
	var saved: bool = save(state)
	return {"ok": saved, "state": state, "path": target, "error": last_save_error}


# {
#   責務: [save: 状態を使用中の枠へ書きます]
#   処理: [1: 保存先が無ければ何もしません; 2: 読込に失敗した枠と、リンクやフォルダには書きません; 3: 不足分のスナップショットを加えて安全に置き換えます]
#   引数: [state: 保存する状態; saved_at: 保存日時。空なら現在時刻]
#   戻り値: [bool: 書けたらtrue]
# }
func save(state: LeagueSeasonState, saved_at: String = "") -> bool:
	if save_path.is_empty():
		return false
	if _same_path(save_path, failed_save_path):
		last_save_error = "読込に失敗したセーブには書き込みません"
		return false
	if LeagueSaveFiles.is_link(save_path) or DirAccess.dir_exists_absolute(save_path):
		last_save_error = LeagueSaveFiles.OUTSIDE
		return false
	DirAccess.make_dir_recursive_absolute(save_dir)
	LeagueTeamRefresh.update_snapshots(state)
	var stamp: String = saved_at if not saved_at.is_empty() else Time.get_datetime_string_from_system()
	var written: Dictionary = TeamFileStore.write_json_atomic(save_path, LeagueSaveCodec.encode(state, stamp), _rename)
	last_save_error = written["error"]
	return written["ok"]


# {
#   責務: [delete_save: 指定の枠を削除します。使用中なら保存先を外して復活を防ぎます]
#   処理: [1: 範囲とリンクを検査します; 2: ファイルだけを消します; 3: 使用中の枠なら保存先を空にします]
#   引数: [file_name: 置き場直下のファイル名]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func delete_save(file_name: String) -> String:
	var target: String = save_dir.path_join(file_name)
	if not LeagueSaveFiles.is_slot_name(file_name) or LeagueSaveFiles.is_link(target):
		return LeagueSaveFiles.OUTSIDE
	if not FileAccess.file_exists(target):
		return "セーブデータが見つかりません"
	var result: Error = DirAccess.remove_absolute(target)
	if result != OK:
		return error_string(result)
	if _same_path(save_path, target):
		save_path = ""
	return ""


# {
#   責務: [_read_and_apply: 読込・移行・バックアップ・状態変換を行います]
#   処理: [1: 読込と移行に失敗したら失敗にします; 2: 旧形式はバックアップしてから変換します; 3: 成功した時だけ保存先を切り替えます]
#   引数: [target: 枠のOS絶対パス]
#   戻り値: [Dictionary: ok・state・error]
# }
func _read_and_apply(target: String) -> Dictionary:
	var read: Dictionary = LeagueSaveFiles.read_payload(target)
	if not read["ok"]:
		return _apply_failure(target, "セーブデータを読み込めません: %s" % read["error"])
	var migrated: Dictionary = LeagueSaveFormat.migrate(read["data"])
	if not migrated["ok"]:
		return _apply_failure(target, "セーブ形式に互換性がありません: %s" % migrated["error"])
	var source_version: int = migrated["source_version"]
	if source_version < LeagueSaveFormat.CURRENT_VERSION:
		var backup: String = "%s.v%d.bak" % [target, source_version]
		var failure: String = LeagueSaveFiles.copy_new(target, backup, _copy)
		if not failure.is_empty():
			return _apply_failure(target, "移行前のバックアップを作れません: %s" % failure)
	var payload: Dictionary = migrated["payload"]
	var decoded: Dictionary = LeagueSaveCodec.decode(payload, _default_template, save_name)
	if not decoded["ok"]:
		return _apply_failure(target, "セーブデータを適用できません: %s" % decoded["error"])
	save_name = (decoded["state"] as LeagueSeasonState).save_name
	save_path = target
	failed_save_path = ""
	last_load_error = ""
	return {"ok": true, "state": decoded["state"], "error": ""}


# {
#   責務: [_apply_failure: 失敗した枠だけを記録します。保存先は変えません]
#   処理: [1: 理由と失敗した枠を保持します]
#   引数: [target: 失敗した枠; error: 理由]
#   戻り値: [Dictionary: ok=false・state=null・error]
# }
func _apply_failure(target: String, error: String) -> Dictionary:
	last_load_error = error
	failed_save_path = target
	return {"ok": false, "state": null, "error": error}


# {
#   責務: [_load_failure: 読込失敗の戻り値を作ります]
#   処理: [1: 状態なしの結果を返します]
#   引数: [errors: 理由の一覧]
#   戻り値: [Dictionary: ok=false・state=null・errors]
# }
func _load_failure(errors: Array) -> Dictionary:
	return {"ok": false, "state": null, "errors": errors}


# {
#   責務: [_new_state: 既定テンプレートだけを持つ状態を作ります]
#   処理: [1: テンプレートと枠名を設定します]
#   引数: []
#   戻り値: [LeagueSeasonState: 新しい状態]
# }
func _new_state() -> LeagueSeasonState:
	var state: LeagueSeasonState = LeagueSeasonState.new()
	LeagueSaveCodec.apply_template(state, _default_template)
	state.save_name = save_name
	return state


# {
#   責務: [_default_path: 自動セーブの枠のパスを返します]
#   処理: [1: 置き場と既定名を結合します]
#   引数: []
#   戻り値: [String: OS絶対パス]
# }
func _default_path() -> String:
	return save_dir.path_join(LeagueSaveFiles.DEFAULT_NAME + ".json")


# {
#   責務: [_known_ids: 外部の選択肢のIDを集めます]
#   処理: [1: IDをキーにします]
#   引数: []
#   戻り値: [Dictionary: IDからtrue]
# }
func _known_ids() -> Dictionary:
	var result: Dictionary = {}
	for choice: Dictionary in _base_choices:
		result[str(choice.get("id", ""))] = true
	return result


# {
#   責務: [_same_path: 二つのパスが同じ枠かを判定します]
#   処理: [1: Windowsは大文字小文字を無視して比べます]
#   引数: [left: パス; right: パス]
#   戻り値: [bool: 同じならtrue]
# }
func _same_path(left: String, right: String) -> bool:
	if OS.get_name() == "Windows":
		return left.to_lower() == right.to_lower()
	return left == right
