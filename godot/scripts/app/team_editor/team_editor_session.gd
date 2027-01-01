# {
#   責務: [TeamEditorSession: チームの一覧・新規作成・読込・保存・改名・削除と、確認が必要な操作の状態を、画面に依存せず管理します]
#   フィールド: [locations: 開ける場所; root_index: 表示中の場所（0が書込先）; folder: 表示中の相対フォルダ; folders: 直下フォルダ名; entries: 直下のチーム; draft: 編集中の内容（一覧表示中はnull）; message: 利用者への案内; is_error: 案内が失敗や注意ならtrue; pending_delete: 削除確認中の相対パス; confirm_back: 破棄の確認中ならtrue; files_changed: ファイルを書き換えたらtrue; partial_paths: 部分保存で残したファイルの相対パス（次の保存で回収・上書きの対象にします）; store_factory: 保存庫の生成（検査で差し替えます）; rng: 新規作成の乱数源]
# }
class_name TeamEditorSession
extends RefCounted

signal changed

const DELETE_LAST: String = "最後の試合可能チームは削除できません。先に別チームを完成・保存してください"
const UNSAVED: String = "未保存です。保存するか、もう一度「破棄して戻る」を押してください"
const UNSAVED_CLOSE: String = "未保存です。閉じる前に保存するか、もう一度閉じるを押してください"

var locations: TeamEditorLocations
var root_index: int = 0
var folder: String = ""
var folders: Array = []
var entries: Array = []
var draft: TeamEditorDraft = null
var message: String = "既存チームを開くか、テンプレートから新規作成してください"
var is_error: bool = false
var pending_delete: String = ""
var confirm_back: bool = false
var _pending_overwrite: String = ""
var files_changed: bool = false
var partial_paths: PackedStringArray = PackedStringArray()
var store_factory: Callable
var rng: PythonRandomStream = PythonRandomStream.new(str(randi()))


# {
#   責務: [_init: 開ける場所を受け取り、書込先の一覧を読みます]
#   処理: [1: 場所と既定の保存庫を保持します; 2: 一覧を読み込みます]
#   引数: [where: 開ける場所]
#   戻り値: [void: ファイルは作りません]
# }
func _init(where: TeamEditorLocations) -> void:
	locations = where
	store_factory = func(root: String, references: PackedStringArray) -> TeamFileStore: return TeamFileStore.new(root, references)
	refresh()


# {
#   責務: [writable: 表示中の場所へ書き込めるかを返します]
#   処理: [1: 先頭の場所だけを書込先とします]
#   引数: []
#   戻り値: [bool: 書込先ならtrue]
# }
func writable() -> bool:
	return root_index == 0


# {
#   責務: [refresh: 表示中のフォルダの一覧を読み直します]
#   処理: [1: 保存庫で直下を読みます; 2: 失敗は理由を案内にします]
#   引数: []
#   戻り値: [void: folders と entries を置き換えます]
# }
func refresh() -> void:
	var scanned: Dictionary = _store().scan_folder(folder)
	folders = scanned["folders"] as Array
	entries = scanned["entries"] as Array
	if not scanned["ok"]:
		_tell(scanned["error"] as String, true)


# {
#   責務: [select_root: 表示する場所を切り替えます]
#   処理: [1: 場所を替えて直下へ戻します; 2: 削除確認を解除して読み直します]
#   引数: [index: 場所の番号]
#   戻り値: [void: 編集中は何もしません]
# }
func select_root(index: int) -> void:
	if draft != null or index < 0 or index >= locations.roots().size():
		return
	root_index = index
	folder = ""
	pending_delete = ""
	refresh()
	changed.emit()


# {
#   責務: [open_folder: 直下のフォルダへ移動します]
#   処理: [1: 表示中のフォルダへ名前を足して読み直します]
#   引数: [name: 直下のフォルダ名]
#   戻り値: [void: 一覧を更新します]
# }
func open_folder(name: String) -> void:
	folder = name if folder.is_empty() else folder + "/" + name
	pending_delete = ""
	refresh()
	changed.emit()


# {
#   責務: [folder_up: 一つ上のフォルダへ移動します]
#   処理: [1: 末尾の階層を除いて読み直します]
#   引数: []
#   戻り値: [void: 直下では何も変わりません]
# }
func folder_up() -> void:
	folder = folder.get_base_dir()
	pending_delete = ""
	refresh()
	changed.emit()


# {
#   責務: [create: ひな形から新しいチームを作り、編集を始めます]
#   処理: [1: ひな形サービスで作ります; 2: 書込先への新規保存になる未保存の下書きにします]
#   引数: [mode: initial・random・target; target: 目標値の文字列; spread: ばらつき; profile_id: 生成プロファイル]
#   戻り値: [void: 編集状態へ移ります]
# }
func create(mode: String, target: String, spread: String, profile_id: String) -> void:
	var number: float = TeamEditorNumber.to_number(target)
	var goal: Variant = number if is_finite(number) else null
	var team: Dictionary = TeamEditorTemplate.create(mode, goal, spread, rng, {}, profile_id)
	_start(TeamEditorDraft.new(team, [], "", "", rng))
	draft.dirty = true
	_tell("新規チームを作成しました。名前を変更して途中保存できます")
	changed.emit()


# {
#   責務: [open: 一覧のチームを開いて編集を始めます]
#   処理: [1: 一覧の読込結果を複製します; 2: 試合側で書込先より優先される場所のコピーはIDを外し、別チームにします; 3: 保存先フォルダ欄を元の位置にします; 4: 読み取り専用から開いた時は元ファイルを持たせず、保存を新規にします]
#   引数: [relative: 表示中の場所からの相対パス]
#   戻り値: [bool: 開ければtrue]
# }
func open(relative: String) -> bool:
	var entry: Dictionary = _entry(relative)
	if entry.is_empty():
		return false
	var team: Dictionary = (entry["payload"] as Dictionary).duplicate(true)
	# 同じIDのままだと、保存したコピーが元ファイルに隠れて試合側に出ないためです。
	if locations.shadows_write_root(root_index):
		team.erase(TeamIdentity.ID_KEY)
		team.erase(TeamIdentity.ALIASES_KEY)
	var issues: Array = []
	# 検証の指摘は編集中に再計算するため、ファイル自体を読めなかった診断だけを引き継ぎます。
	for issue: TeamEditorIssue in entry["issues"] as Array:
		if issue.path == "JSON":
			issues.append(issue)
	_start(TeamEditorDraft.new(team, issues, relative if writable() else "", relative.get_base_dir(), rng))
	if writable():
		_tell(relative.get_file() + " を開きました")
	else:
		_tell(relative.get_file() + " を開きました。読み取り専用のため、保存すると書込先へ新しいファイルを作ります")
	changed.emit()
	return true


# {
#   責務: [delete: 二度の操作で書込先のチームを削除します]
#   処理: [1: 読み取り専用と最後の試合可能チームを拒否します; 2: 1回目は確認にします; 3: 2回目に削除します]
#   引数: [relative: 削除するチームの相対パス]
#   戻り値: [bool: 削除したらtrue]
# }
func delete(relative: String) -> bool:
	var entry: Dictionary = _entry(relative)
	if draft != null or entry.is_empty():
		return false
	if not writable():
		_tell("読み取り専用の場所のチームは削除できません", true)
		changed.emit()
		return false
	var store: TeamFileStore = _store()
	if _is_playable(entry) and _playable_count(store) <= 1:
		_tell(DELETE_LAST, true)
		changed.emit()
		return false
	if pending_delete != relative:
		pending_delete = relative
		_tell("削除確認：%s の削除ボタンをもう一度押してください" % relative.get_file(), true)
		changed.emit()
		return false
	var result: Dictionary = store.delete(relative)
	pending_delete = ""
	if result["ok"]:
		files_changed = true
		refresh()
		_tell(relative.get_file() + " を削除しました", true)
	else:
		_tell("削除できません: " + (result["error"] as String), true)
	changed.emit()
	return result["ok"] as bool


# {
#   責務: [save: 編集中の内容を書込先へ保存し、必要なら改名・移動します]
#   処理: [1: 内容の複製を、優先される場所を避ける保存庫へ渡します; 2: 失敗時は理由と残った退避ファイルを示し、新しいファイルが残れば書き換えありにします。その新しいファイルのパスとIDを次の保存のために覚えます（下書きの内容は変えません。IDが無い時だけ残したIDを採用します）; 3: 成功時は保存後の内容と場所を採用します。部分保存のうち回収できずに残ったものだけを次の保存のために残します。試合側の検証も通る時だけ読込可能と案内します]
#   引数: []
#   戻り値: [bool: 保存できればtrue]
# }
func save() -> bool:
	if draft == null:
		return false
	var old: String = draft.source_relative
	# 保存庫は引数を書き換えるため、失敗しても下書きが変わらないように複製を渡します。
	var team: Dictionary = draft.payload.duplicate(true)
	var store: TeamFileStore = store_factory.call(locations.write_root, locations.reference_files()) as TeamFileStore
	store.reserved_roots = locations.priority_roots()
	# 前回の部分保存で残したファイルを、今回の保存で上書きや回収の対象にします。
	store.resume_relatives = partial_paths
	var result: Dictionary = store.save(team, old, draft.folder)
	if not result["ok"]:
		var reason: String = "保存できません: " + (result["error"] as String)
		if not (result["path"] as String).is_empty():
			reason += "\n新しいファイルは残っています: " + (result["path"] as String)
			files_changed = true
			_remember_partial(result)
		_tell(reason + _leftover_text(result), true)
		changed.emit()
		return false
	draft.payload = team
	draft.source_relative = result["path"] as String
	draft.folder = draft.source_relative.get_base_dir()
	draft.load_issues = []
	draft.dirty = false
	confirm_back = false
	# 回収できずに残った部分保存だけを、次の保存で再試行できるよう覚えておきます。
	partial_paths = _kept_partials(store, partial_paths, result["leftover"] as Array)
	files_changed = true
	root_index = 0
	folder = draft.folder
	refresh()
	var count: int = TeamEditorValidator.validate_payload(team).size()
	var kind: String = "新規保存" if old.is_empty() else "上書き保存"
	if not old.is_empty() and old != draft.source_relative:
		kind = "ファイル名・保存フォルダを更新"
	# 編集用の検証は試合側より緩いため、読込可能の案内には試合側の検証も使います。
	var rejected: PackedStringArray = draft.match_errors()
	var suffix: String = "試合に読込可能" if count == 0 else "エラー%d件のまま途中保存" % count
	if count == 0 and not rejected.is_empty():
		suffix = "試合には読み込めません: " + rejected[0]
	var text: String = "%s を%sしました（%s）" % [draft.source_relative, kind, suffix]
	var skipped: Array = (result["references"] as Dictionary).get("skipped", []) as Array
	for item: Dictionary in skipped:
		text += "\n参照を更新できません: %s（%s）" % [item["path"], item["reason"]]
	text += _leftover_text(result)
	_tell(text, count > 0 or not rejected.is_empty() or not skipped.is_empty() or not (result["leftover"] as Array).is_empty())
	changed.emit()
	return true


# {
#   責務: [back: 一覧へ戻ります。未保存なら一度確認します]
#   処理: [1: 未保存で未確認なら確認状態にします; 2: 下書きを捨てて一覧を読み直します]
#   引数: []
#   戻り値: [bool: 一覧へ戻ればtrue]
# }
func back() -> bool:
	if draft == null:
		return true
	if draft.dirty and not confirm_back:
		confirm_back = true
		_tell(UNSAVED, true)
		changed.emit()
		return false
	draft = null
	confirm_back = false
	partial_paths = PackedStringArray()
	# 一覧へ戻ったら、前の下書きの上書き確認を持ち越しません。
	_pending_overwrite = ""
	refresh()
	_tell("チーム一覧へ戻りました")
	changed.emit()
	return true


# {
#   責務: [request_close: ウィンドウを閉じてよいかを返します。未保存なら一度確認します]
#   処理: [1: 一覧表示中・未変更・確認済みなら許可します; 2: それ以外は確認状態にして理由を案内します（backと確認を共有します）]
#   引数: []
#   戻り値: [bool: 閉じてよければtrue]
# }
func request_close() -> bool:
	if draft == null or not draft.dirty or confirm_back:
		return true
	confirm_back = true
	_tell(UNSAVED_CLOSE, true)
	changed.emit()
	return false


# {
#   責務: [edited: 下書きを変えた後の確認状態を解除し、画面へ知らせます]
#   処理: [1: 変更があれば破棄の確認を取り消します; 2: changedを送ります]
#   引数: [did_change: 内容が変わったらtrue]
#   戻り値: [void: 変更がなくても表示の整えのために通知します]
# }
func edited(did_change: bool = true) -> void:
	if did_change:
		confirm_back = false
		_pending_overwrite = ""
	changed.emit()


# {
#   責務: [repair: 下書きを修復し、結果を案内します]
#   処理: [1: 修復を呼びます; 2: 残る指摘の件数を示します]
#   引数: []
#   戻り値: [void: 下書きを書き換えます]
# }
func repair() -> void:
	if draft == null:
		return
	var remaining: int = draft.repair()
	_tell("必要なキーと不正値を自動修正しました" if remaining == 0 else "自動修正後も%d件を確認してください" % remaining, remaining > 0)
	edited()


# {
#   責務: [_start: 新しい下書きで編集状態を始めます]
#   処理: [1: 下書きを差し替え、確認状態を解除します]
#   引数: [next: 下書き]
#   戻り値: [void: 状態を更新します]
# }
func _start(next: TeamEditorDraft) -> void:
	draft = next
	pending_delete = ""
	confirm_back = false
	# 新しい下書きでは、前の下書きの上書き確認を持ち越しません。
	_pending_overwrite = ""
	# 前のチームの部分保存を次のチームへ持ち越さないよう、回収の対象を空にします。
	partial_paths = PackedStringArray()


# {
#   責務: [_store: 表示中の場所を対象にした保存庫を作ります]
#   処理: [1: 一覧と削除には参照ファイルを渡しません]
#   引数: []
#   戻り値: [TeamFileStore: 表示中の場所の保存庫]
# }
func _store() -> TeamFileStore:
	return store_factory.call(locations.roots()[root_index], PackedStringArray()) as TeamFileStore


# {
#   責務: [_entry: 一覧から相対パスの一致するチームを探します]
#   処理: [1: 順に照合します]
#   引数: [relative: 相対パス]
#   戻り値: [Dictionary: 一覧の項目。無ければ空]
# }
func _entry(relative: String) -> Dictionary:
	for entry: Dictionary in entries:
		if str(entry["path"]) == relative:
			return entry
	return {}


# {
#   責務: [_playable_count: 書込先全体で試合に読み込めるチーム数を数えます]
#   処理: [1: 全件を読み、_is_playableで判定して数えます]
#   引数: [store: 書込先の保存庫]
#   戻り値: [int: 件数]
# }
func _playable_count(store: TeamFileStore) -> int:
	var count: int = 0
	for entry: Dictionary in store.scan_all()["entries"] as Array:
		if _is_playable(entry):
			count += 1
	return count


# {
#   責務: [_is_playable: 一件のチームが試合に読み込めるかを、編集用と試合側の両方の検証で判定します]
#   処理: [1: 編集用の指摘が残るものは読み込めないとします; 2: 試合側と同じ検証（playable_reason）で指摘が無いことを確かめます]
#   引数: [entry: 一覧の一件（path・payload・issuesを持つ辞書）]
#   戻り値: [bool: 試合に読み込めるならtrue]
# }
func _is_playable(entry: Dictionary) -> bool:
	if not (entry["issues"] as Array).is_empty():
		return false
	return playable_reason(entry).is_empty()


# {
#   責務: [playable_reason: 一件のチームを試合側の検証で調べ、最初の理由を返します]
#   処理: [1: 相対パス付きで試合側と同じ検証を行います; 2: 最初の指摘を「項目: 説明」の形にします（下書きの match_errors と同じ形）]
#   引数: [entry: 一覧の一件（path・payloadを持つ辞書）]
#   戻り値: [String: 試合に読み込めない理由。通れば空]
# }
func playable_reason(entry: Dictionary) -> String:
	var diagnostics: Array[TeamDataDiagnostic] = TeamPayloadValidator.validate(entry["payload"], str(entry["path"]))
	if diagnostics.is_empty():
		return ""
	var first: TeamDataDiagnostic = diagnostics[0]
	# 下書きの match_errors と同じ「項目: 説明」の形で返します。
	return "%s: %s" % [first.field, first.message]


# {
#   責務: [tuner_choices: チューナーの対戦相手の候補を、書込先の試合に読めるチームから作ります]
#   処理: [1: 書込先の全件を読む; 2: 編集中のチームと読めないチームを外す; 3: IDと名前と出所（相対パス）を持つ辞書にする]
#   引数: [exclude: 編集中のチームの相対パス（空なら外さない）]
#   戻り値: [Array: 候補の辞書の配列（id・name・source）]
#   補足: [保存庫を読むため、画面を開いた時に一度だけ呼びます]
# }
func tuner_choices(exclude: String) -> Array:
	var choices: Array = []
	for entry: Dictionary in _store().scan_all()["entries"] as Array:
		var relative: String = str(entry["path"])
		if relative == exclude or not _is_playable(entry):
			continue
		var info: Variant = (entry["payload"] as Dictionary).get("チーム情報", {})
		var team_name: String = str((info as Dictionary).get("チーム名", relative)) if info is Dictionary else relative
		choices.append({"id": relative, "name": team_name, "source": relative, "payload": entry["payload"]})
	return choices


# {
#   責務: [select_target: 選ばれている対象が、削除の確認中の対象と違う時に確認を取り消します]
#   処理: [1: 確認中が無いか、同じ対象なら何もしません; 2: 違えば確認を解除します。通知は呼び出し側が行います]
#   引数: [relative: 今選ばれているチームの相対パス（フォルダや選択なしは空）]
#   戻り値: [void: pending_deleteを更新します]
# }
func select_target(relative: String) -> void:
	# 同じ対象の選び直しでは確認を残し、2回押しの確認が効くようにします。
	if pending_delete.is_empty() or pending_delete == relative:
		return
	pending_delete = ""


# {
#   責務: [_kept_partials: 部分保存の一覧のうち、保存後も回収できずに残ったファイルだけを返します]
#   処理: [1: 保存庫のルートと相対パスを合わせた絶対パスが残ったものの一覧に入るものを残します; 2: 一覧の順を保ちます]
#   引数: [store: 保存に使った保存庫（ルートを使います）; before: 保存前の部分保存の相対パス; leftover: 保存結果の残ったOS絶対パス]
#   戻り値: [PackedStringArray: 次の保存で回収の対象にする相対パス]
# }
func _kept_partials(store: TeamFileStore, before: PackedStringArray, leftover: Array) -> PackedStringArray:
	var kept: PackedStringArray = PackedStringArray()
	for relative: String in before:
		# 保存庫が残したパスと同じ書き方で比べ、別のファイルを誤って残さないようにします。
		var absolute: String = store.root_path() + "/" + relative
		for path: Variant in leftover:
			if str(path) == absolute:
				kept.append(relative)
				break
	return kept


# {
#   責務: [_remember_partial: 部分保存で残したファイルと、そのファイルに入ったIDを覚えます]
#   処理: [1: 残ったパスを一覧に加えます（重複は入れません）; 2: 保存されたIDを下書きへ採用し、再試行で同じIDとして上書きできるようにします]
#   引数: [result: 失敗した保存の結果（pathとidを使います）]
#   戻り値: [void: 下書きのIDと一覧を更新します]
# }
func _remember_partial(result: Dictionary) -> void:
	var partial: String = result["path"] as String
	if not partial_paths.has(partial):
		partial_paths.append(partial)
	var team_id: String = str(result.get("id", ""))
	# 下書きのIDが空（空白だけを含む）の時だけ採用します。判定はTeamIdentity.normalize_team_idに揃え、不正なIDは採用しません。
	var draft_id: Dictionary = TeamIdentity.normalize_team_id(draft.payload.get(TeamIdentity.ID_KEY, ""))
	if not team_id.is_empty() and (draft_id["ok"] as bool) and (draft_id["id"] as String).is_empty():
		draft.payload[TeamIdentity.ID_KEY] = team_id


# {
#   責務: [_leftover_text: 保存庫が残した退避ファイルを案内文にします]
#   処理: [1: 一件ずつ行にします]
#   引数: [result: 保存結果]
#   戻り値: [String: 無ければ空]
# }
func _leftover_text(result: Dictionary) -> String:
	var text: String = ""
	for path: Variant in result["leftover"] as Array:
		text += "\n残った退避ファイル: " + str(path)
	return text


# {
#   責務: [place_player: 選択中の選手を陣形のマスへ配置し、案内を出します]
#   処理: [1: 配置の前後の選手一覧を比べて変わったかを決めます; 2: 下書きで配置します; 3: 案内文を出し、変わった時だけ編集として扱います]
#   引数: [x: 配置先のX; y: 配置先のY（11はGK枠）]
#   戻り値: [void: 下書きと案内を更新します]
# }
func place_player(x: int, y: int) -> void:
	if draft == null:
		return
	var before: Array = draft.players().duplicate(true)
	var text: String = draft.place_player(x, y)
	if text != "":
		_tell(text)
	edited(draft.players() != before)


# {
#   責務: [uniform_root: ユニフォームの書出し先（利用者データの親の下の uniforms）を返します]
#   処理: [1: 利用者データの親へ uniforms を付けます]
#   引数: []
#   戻り値: [String: 絶対パスのフォルダ（書出しの先。配布版でEXEの隣に書けなくても利用者側になります）]
#   補足: [同梱の uniforms（data_root）は読むだけで、書き出しは行いません]
# }
func uniform_root() -> String:
	return locations.user_base.path_join("uniforms")


# {
#   責務: [uniform_roots: 読み込むユニフォームのフォルダを、同梱と利用者の順に返します]
#   処理: [1: 同梱（data_root の uniforms）を先に入れる; 2: 利用者（uniform_root）を、同じ場所でなければ続けて入れる]
#   引数: []
#   戻り値: [PackedStringArray: 絶対パスのフォルダの一覧（同じ場所は一つだけ）]
# }
func uniform_roots() -> PackedStringArray:
	var roots: PackedStringArray = PackedStringArray([locations.data_root.path_join("uniforms")])
	if not roots.has(uniform_root()):
		roots.append(uniform_root())
	return roots


# {
#   責務: [uniform_files: 読込できるユニフォームのファイル一覧を名前順で返します]
#   処理: [1: 各フォルダを順に見る。フォルダが無い、またはリンクなら飛ばす; 2: 「.uniform.json」で終わるファイルを集める; 3: 全体を絶対パスで名前順に並べる]
#   引数: []
#   戻り値: [PackedStringArray: 絶対パスの一覧]
# }
func uniform_files() -> PackedStringArray:
	var names: PackedStringArray = PackedStringArray()
	for root: String in uniform_roots():
		# フォルダ自体がリンクなら、リンク先の中身は読まず一覧に入れません。
		if TeamUniformFile.is_linked_folder(root):
			continue
		var dir: DirAccess = DirAccess.open(root)
		if dir == null:
			continue
		for entry: String in dir.get_files():
			if entry.ends_with(".uniform.json"):
				names.append(root.path_join(entry))
	names.sort()
	return names


# {
#   責務: [export_uniform: 下書きのユニフォームを書き出します。同名の既存ファイルは、確認の二度押し（同じ保存先で2回目）の時だけ置き換えます]
#   処理: [1: 下書きが無ければ何もしません; 2: 既存の同名ファイルがあり未確認なら、保存先を覚えて確認を促します; 3: 確認済みの同じ保存先なら置き換えて書き出します]
#   引数: []
#   戻り値: [Dictionary: ok、exists（確認待ちの時true）、message（案内文）]
# }
func export_uniform() -> Dictionary:
	if draft == null:
		return {"ok": false, "exists": false, "message": ""}
	var name: String = str(draft.info().get("チーム名", ""))
	var target: String = uniform_root().path_join(TeamUniformFile.safe_filename(name))
	var overwrite: bool = _pending_overwrite == target
	var result: Dictionary = TeamUniformFile.write(uniform_root(), name, draft.uniform(), overwrite)
	if result["exists"] as bool:
		_pending_overwrite = target
		var text: String = "同じ名前のユニフォームがあります。もう一度書出しを押すと置き換えます"
		_tell(text, true)
		return {"ok": false, "exists": true, "message": text}
	_pending_overwrite = ""
	if not (result["ok"] as bool):
		var failed: String = "書き出せません: " + str(result["error"])
		_tell(failed, true)
		return {"ok": false, "exists": false, "message": failed}
	var saved: String = "%s へユニフォームを書き出しました" % str(result["path"]).get_file()
	_tell(saved)
	return {"ok": true, "exists": false, "message": saved}


# {
#   責務: [_uniform_folder_of: ファイルが入っているユニフォームのフォルダを返します（読込を許す範囲を決めるため）]
#   処理: [1: 各フォルダを順に見る; 2: ファイルの絶対パスがそのフォルダの下にあればそれを返す; 3: 無ければ利用者側を返し、読込側でフォルダの外として拒否させる]
#   引数: [path: 読むファイルの絶対パス]
#   戻り値: [String: フォルダの絶対パス]
# }
func _uniform_folder_of(path: String) -> String:
	var wanted: String = path.replace("\\", "/")
	for root: String in uniform_roots():
		if wanted.begins_with(root + "/"):
			return root
	return uniform_root()


# {
#   責務: [import_uniform: 指定のユニフォームファイルを読み、下書きへ入れます]
#   処理: [1: 下書きが無ければ何もしません; 2: 読込処理で検証します; 3: 成功なら内容を入れ、変わった時だけ未保存にします]
#   引数: [path: 読むファイルの絶対パス]
#   戻り値: [bool: 読み込めたらtrue]
# }
func import_uniform(path: String) -> bool:
	if draft == null:
		return false
	var result: Dictionary = TeamUniformFile.read(_uniform_folder_of(path), path)
	if not (result["ok"] as bool):
		_tell("読み込めません: " + str(result["error"]), true)
		return false
	var changed_now: bool = draft.set_uniform(result["uniform"] as Dictionary)
	_tell("%s を読み込みました" % path.get_file())
	edited(changed_now)
	return true


# {
#   責務: [_tell: 利用者への案内を置き換えます]
#   処理: [1: 文と強調の有無を保持します]
#   引数: [text: 案内; error: 失敗や注意ならtrue]
#   戻り値: [void: 通知は呼び出し側が行います]
# }
func _tell(text: String, error: bool = false) -> void:
	message = text
	is_error = error
