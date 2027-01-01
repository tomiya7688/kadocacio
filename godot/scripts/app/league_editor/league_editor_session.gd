# {
#   責務: [LeagueEditorSession: リーグ編集画面の状態です。テンプレートの一覧・読込・保存・複製・改名・削除と、未保存の変更の確認、表示の選択を画面に依存せず扱います]
#   フィールド: [locations: 保存先（読込はread_path、保存はsave_path）; unavailable: 開けないテンプレートの理由（開けている時は空）; base_choices: チーム選択肢; state: 編集中の状態（セーブの状態とは別）; editing: 定義の編集（LeagueEditing）; template_id: 開いているテンプレートID; entries: テンプレート一覧; message: 案内; message_is_error: 案内が失敗か; view_league: 表示中のリーグ名; view_tournament: 表示中のトーナメント名; kind: リーグかトーナメントの編集; mode: チーム配置か日程; team_folder: チームの絞込フォルダ; team_filter: チーム名の絞込; schedule_page: 日程の頁; detail_team_id: 詳細を開いているチーム（無ければ空）; _saved_key: 最後に保存した内容の照合用の文字列; _pending: 確認待ちの操作]
#   補足: [テンプレートの編集はセーブを書きません（LeagueEditingの保存先はnull）。未保存は保存の失敗などで定義が保存と違う時だけ起きます。進行中の編集（season_mode）はテンプレートを書かず、編集の後に season_saver で進行中のセーブへ書きます]
# }
class_name LeagueEditorSession
extends RefCounted

signal changed

const UNSAVED_GUARD: String = "未保存の変更があります。もう一度同じ操作を押すと、保存せずに進みます"
const UNSAVED_CLOSE: String = "未保存の変更があります。もう一度閉じると、保存せずに閉じます"
const DELETE_TEMPLATE_CONFIRM: String = "もう一度『削除』を押すと、このテンプレートを削除します"
const DELETE_LEAGUE_CONFIRM: String = "もう一度『削除』を押すと、このリーグを削除します"
const DELETE_TOURNAMENT_CONFIRM: String = "もう一度『削除』を押すと、このトーナメントを削除します"
const PRIORITY_TEMPLATE_NOTE: String = "優先リーグはテンプレートには保存されません。進行中のリーグの『リーグ戦編集』で変更できます"
const DEFAULT_RANK_LIMIT: int = 4
const DEFAULT_PREFERRED_DAY: int = 40
const SCHEDULE_PER_PAGE: int = 8
const KIND_LEAGUE: String = "league"
const KIND_TOURNAMENT: String = "tournament"
const MODE_TEAMS: String = "teams"
const MODE_SCHEDULE: String = "schedule"

var locations: LeagueEditorLocations
var base_choices: Array = []
var state: LeagueSeasonState = null
var editing: LeagueEditing = null
var template_id: String = LeagueTemplateFiles.DEFAULT_ID
var entries: Array = []
var message: String = ""
var message_is_error: bool = false
var view_league: String = ""
var view_tournament: String = ""
var kind: String = KIND_LEAGUE
var mode: String = MODE_TEAMS
var team_folder: String = LeagueEditorRows.ALL_FOLDERS
var team_filter: String = ""
var schedule_page: int = 0
var detail_team_id: String = ""
var season_mode: bool = false
var season_saver: Callable = Callable()
var _saved_key: String = ""
var _pending: String = ""
# 進行中の編集が保存できず残っているか（季節編集は照合の文字で判定できないため、この印で表します）
var _unsaved: bool = false
# 開けないテンプレートの理由（開けている時は空。開けない時は編集を止めます）
var unavailable: String = ""


# {
#   責務: [_init: 保存先とチーム選択肢を受け取り、標準テンプレートを開きます]
#   処理: [1: 保存先と選択肢を覚えます; 2: 標準テンプレートを開きます（失敗は案内に出します）]
#   引数: [location: 保存先（LeagueEditorLocations）; choices: チーム選択肢の配列（変更しません）]
#   戻り値: [void: ファイルは作りません]
# }
func _init(location: LeagueEditorLocations, choices: Array) -> void:
	locations = location
	base_choices = choices
	# 保存先が無い時（進行中の編集）は、テンプレートを読まずに attach_season を待ちます。
	if location == null:
		return
	# 開けない時の案内は open_template の中（_enter_unavailable）で出します
	var failure: String = open_template(LeagueTemplateFiles.DEFAULT_ID)
	if not failure.is_empty():
		return


# {
#   責務: [attach_season: 進行中のセーブの状態を編集対象にします。テンプレートは読まず、書きもしません]
#   処理: [1: 状態を差し替え、テンプレートへの保存を止めたLeagueEditingを作ります; 2: 保存済みの照合を今の内容にします; 3: 表示の選択を整えます; 4: 変化を知らせます]
#   引数: [season: 進行中の状態（セーブと同じ参照）; saver: 編集が成功した後に呼ぶ関数（保存の失敗の文を返し、成功なら空を返す）]
#   戻り値: [void: 状態だけを変えます]
# }
func attach_season(season: LeagueSeasonState, saver: Callable) -> void:
	state = season
	season_mode = true
	season_saver = saver
	editing = LeagueEditing.new(season, "", "", null, false)
	_saved_key = _snapshot()
	_unsaved = false
	_pending = ""
	detail_team_id = ""
	schedule_page = 0
	view_league = _first_or_keep(league_names(), view_league)
	view_tournament = _first_or_keep(tournament_names(), view_tournament)
	changed.emit()


# {
#   責務: [open_template: テンプレートを読み、編集中の状態を作り直します。保存はしません]
#   処理: [1: 標準は無い時に既定値を使い、個別は読めなければ失敗にします; 2: 読込の形で状態を作り、選択肢と結び付けます; 3: 表示の初期値と保存済みの照合用の文字を作ります]
#   引数: [id: テンプレートID（空は標準）]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func open_template(id: String) -> String:
	var resolved: String = id if not id.is_empty() else LeagueTemplateFiles.DEFAULT_ID
	var checked: Dictionary = LeagueTemplateFiles.load_template(resolved, locations.read_path(), locations.template_dir)
	var missing_default: bool = resolved == LeagueTemplateFiles.DEFAULT_ID and not FileAccess.file_exists(locations.read_path())
	if not checked["ok"] and not missing_default:
		var reason: String = str(checked["error"])
		_enter_unavailable(resolved, reason)
		return reason
	unavailable = ""
	var template: Dictionary = LeagueTemplateFiles.load_competition(resolved, locations.read_path(), locations.template_dir)
	var fresh: LeagueSeasonState = LeagueSeasonState.new()
	LeagueSaveCodec.apply_template(fresh, template)
	LeagueTeamRefresh.new_season(fresh, base_choices)
	state = fresh
	editing = LeagueEditing.new(fresh, locations.save_path, locations.template_dir, null)
	template_id = resolved
	entries = LeagueTemplateFiles.list_templates(locations.read_path(), locations.template_dir)
	_saved_key = _snapshot()
	_pending = ""
	detail_team_id = ""
	schedule_page = 0
	view_league = _first_or_keep(league_names(), view_league)
	view_tournament = _first_or_keep(tournament_names(), view_tournament)
	changed.emit()
	return ""


# {
#   責務: [_enter_unavailable: 開けないテンプレートを選んだ状態にします。編集は止め、ファイルは書きません]
#   処理: [1: 状態と編集を空にします; 2: テンプレートIDと理由を覚えます; 3: 一覧を読み直して画面へ知らせます]
#   引数: [id: 選んだテンプレートID; reason: 開けない理由]
#   戻り値: [void: 状態だけを変えます]
# }
func _enter_unavailable(id: String, reason: String) -> void:
	state = null
	editing = null
	template_id = id
	unavailable = reason
	entries = LeagueTemplateFiles.list_templates(locations.read_path(), locations.template_dir)
	_saved_key = ""
	_unsaved = false
	_pending = ""
	detail_team_id = ""
	schedule_page = 0
	view_league = ""
	view_tournament = ""
	say(unavailable_text(), true)


# {
#   責務: [can_edit: 今のテンプレートを編集できるかを返します]
#   処理: [1: 状態と編集の両方があるかを返します]
#   引数: []
#   戻り値: [bool: 編集できればtrue]
# }
func can_edit() -> bool:
	return state != null and editing != null


# {
#   責務: [is_dirty: 編集中の定義が保存済みと違うかを返します（保存の失敗で残った変更を表します）]
#   処理: [1: 今の内容の照合用の文字と保存済みの文字を比べます]
#   引数: []
#   戻り値: [bool: 未保存の変更があればtrue]
# }
func is_dirty() -> bool:
	if season_mode:
		return _unsaved
	return state != null and _snapshot() != _saved_key


# {
#   責務: [league_names: 定義順のリーグ名を返します]
#   処理: [1: 状態のリーグ名を返します]
#   引数: []
#   戻り値: [Array: リーグ名の配列]
# }
func league_names() -> Array:
	return state.league_names() if state != null else []


# {
#   責務: [tournament_names: 定義順のトーナメント名を返します]
#   処理: [1: 名前が空でない定義の名前を順に集めます]
#   引数: []
#   戻り値: [Array: トーナメント名の配列]
# }
func tournament_names() -> Array:
	var names: Array = []
	if state == null:
		return names
	for entry: Variant in (state.tournaments if state != null else []):
		if entry is Dictionary and not str((entry as Dictionary).get("トーナメント名", "")).is_empty():
			names.append(str((entry as Dictionary)["トーナメント名"]))
	return names


# {
#   責務: [tournament_definition: トーナメント名から定義を返します]
#   処理: [1: 一致する最初の定義を返します; 2: 無ければ空の辞書を返します]
#   引数: [name: トーナメント名]
#   戻り値: [Dictionary: 定義（無ければ空）]
# }
func tournament_definition(name: String) -> Dictionary:
	if state == null:
		return {}
	for entry: Variant in (state.tournaments if state != null else []):
		if entry is Dictionary and str((entry as Dictionary).get("トーナメント名", "")) == name:
			return entry as Dictionary
	return {}


# {
#   責務: [team_rows: 今の絞込で、チーム配置の行を作ります]
#   処理: [1: 状態のチーム選択肢をLeagueEditingRowsへ渡します]
#   引数: []
#   戻り値: [Array: 行の辞書の配列]
# }
func team_rows() -> Array:
	return LeagueEditorRows.build_rows(state.team_choices if state != null else [], team_folder, team_filter)


# {
#   責務: [schedule_fixtures: 表示中のリーグの日程（通常の試合のみ）を、日・節・ホーム名の順で返します]
#   処理: [1: リーグと種類で絞ります; 2: 日・節・ホーム名で並べます]
#   引数: []
#   戻り値: [Array: 試合の辞書の配列]
# }
func schedule_fixtures() -> Array:
	var result: Array = []
	if state == null:
		return result
	for fixture: Variant in (state.fixtures if state != null else []):
		if fixture is Dictionary and str((fixture as Dictionary).get("league", "")) == view_league and str((fixture as Dictionary).get("fixture_type", "REGULAR")) == "REGULAR":
			result.append(fixture)
	result.sort_custom(_fixture_before)
	return result


# {
#   責務: [suggest_copy_name: 複製の既定の名前を、既存と重ならないように作ります]
#   処理: [1: 「今の名前 のコピー」を基本にします; 2: 重なれば2から番号を付けます; 3: 40字に切ります]
#   引数: []
#   戻り値: [String: 提案する名前]
# }
func suggest_copy_name() -> String:
	var existing: Dictionary = {}
	for entry: Dictionary in entries:
		existing[str(entry["name"])] = true
	var base: String = "%s のコピー" % (state.template_name if state != null else "テンプレート")
	var candidate: String = base
	var number: int = 2
	while existing.has(candidate):
		candidate = "%s%d" % [base, number]
		number += 1
	return candidate.substr(0, LeagueTemplateFiles.MAX_NAME_LENGTH)


# {
#   責務: [select_template: 別のテンプレートを開きます（未保存の変更は確認してから捨てます）]
#   処理: [1: 同じIDなら何もしません; 2: 未保存なら確認を求めます; 3: 開いて案内を出します]
#   引数: [id: 開くテンプレートID]
#   戻り値: [bool: 開けたらtrue]
# }
func select_template(id: String) -> bool:
	if id == template_id:
		return false
	if not discard_gate("template:" + id):
		return false
	var failure: String = open_template(id)
	if not failure.is_empty():
		# 開けないテンプレートへも切り替えます（編集は止まり、案内は open_template が出します）
		return true
	say("テンプレート『%s』を開きました" % state.template_name, false)
	return true


# {
#   責務: [reload_template: 保存済みの内容を読み直し、未保存の変更を捨てます]
#   処理: [1: 未保存なら確認を求めます; 2: 読み直して案内を出します]
#   引数: []
#   戻り値: [bool: 読み直せたらtrue]
# }
func reload_template() -> bool:
	if not discard_gate("reload"):
		return false
	var failure: String = open_template(template_id)
	if not failure.is_empty():
		return false
	say("保存済みの内容を読み込みました", false)
	return true


# {
#   責務: [save_template: 編集中の定義をテンプレートへ保存します]
#   処理: [1: 保存先と内容を渡して書きます; 2: 成功なら保存済みの照合を更新します; 3: 失敗の理由を案内に出します]
#   引数: []
#   戻り値: [bool: 保存できたらtrue]
# }
func save_template() -> bool:
	if not can_edit():
		say(unavailable_text(), true)
		return false
	var saved: Dictionary = LeagueTemplateFiles.save_template(template_id, state.template_name, state.definitions, state.tournaments, locations.save_path, locations.template_dir)
	if not saved["ok"]:
		say(str(saved["error"]), true)
		return false
	_saved_key = _snapshot()
	_pending = ""
	entries = LeagueTemplateFiles.list_templates(locations.read_path(), locations.template_dir)
	say("テンプレートを保存しました", false)
	return true


# {
#   責務: [duplicate_template: 編集中の内容を新しいテンプレートとして複製し、それを開きます]
#   処理: [1: 名前が空なら提案名を使います; 2: 未保存なら確認を求めます; 3: 複製して開き、失敗は理由を出します]
#   引数: [name: 新しい名前（空なら提案）]
#   戻り値: [bool: 複製して開けたらtrue]
# }
func duplicate_template(name: String) -> bool:
	if not can_edit():
		say(unavailable_text(), true)
		return false
	var wanted: String = LeagueTemplateFiles.py_strip(name)
	# 空か今の名前と同じなら提案名にします（Pythonと同じ）
	if wanted.is_empty() or wanted == state.template_name:
		wanted = suggest_copy_name()
	if not discard_gate("duplicate"):
		return false
	var created: Dictionary = LeagueTemplateFiles.create_template(wanted, {"リーグ一覧": state.definitions, "トーナメント一覧": state.tournaments}, locations.save_path, locations.template_dir)
	if not created["ok"]:
		say(str(created["error"]), true)
		return false
	var failure: String = open_template(str(created["id"]))
	if not failure.is_empty():
		say(failure, true)
		return false
	say("テンプレート『%s』を複製しました" % state.template_name, false)
	return true


# {
#   責務: [rename_template: 今のテンプレートの名前を変えます（保存済みの内容で書き、読み直します）]
#   処理: [1: 未保存なら確認を求めます; 2: 改名の失敗は理由を出します; 3: 成功したら読み直して案内を出します]
#   引数: [name: 新しい名前]
#   戻り値: [bool: 改名できたらtrue]
# }
func rename_template(name: String) -> bool:
	if not discard_gate("rename"):
		return false
	var failure: String = LeagueTemplateFiles.rename_template(template_id, name, locations.save_path, locations.template_dir)
	if not failure.is_empty():
		say(failure, true)
		return false
	var reloaded: String = open_template(template_id)
	if not reloaded.is_empty():
		say(reloaded, true)
		return false
	say("テンプレート名を変更しました", false)
	return true


# {
#   責務: [delete_template: 今のテンプレートを削除し、標準テンプレートを開きます]
#   処理: [1: 標準は拒否します; 2: 二度押しの確認を求めます; 3: 削除して標準を開きます]
#   引数: []
#   戻り値: [bool: 削除できたらtrue]
# }
func delete_template() -> bool:
	if template_id == LeagueTemplateFiles.DEFAULT_ID:
		say("標準テンプレートは削除できません", true)
		return false
	if not arm("delete_template", DELETE_TEMPLATE_CONFIRM):
		return false
	var failure: String = LeagueTemplateFiles.delete_template(template_id, locations.template_dir)
	if not failure.is_empty():
		say(failure, true)
		return false
	var opened: String = open_template(LeagueTemplateFiles.DEFAULT_ID)
	if not opened.is_empty():
		say(opened, true)
		return false
	say("テンプレートを削除しました", false)
	return true


# {
#   責務: [request_close: 画面を閉じてよいかを返します（未保存なら一度目は止め、二度目で捨てて閉じます）]
#   処理: [1: 未保存が無ければ閉じられます; 2: 確認済みなら閉じます; 3: 初回は確認の案内を出して止めます]
#   引数: []
#   戻り値: [bool: 閉じてよければtrue]
# }
func request_close() -> bool:
	if not is_dirty():
		return true
	return arm("close", UNSAVED_CLOSE)


# {
#   責務: [discard_gate: 未保存の変更を捨てて進む操作を、二度押しで確認します]
#   処理: [1: 未保存が無ければ通します; 2: 同じ操作の二度目なら通します; 3: それ以外は確認の案内を出して止めます]
#   引数: [key: 操作の名前]
#   戻り値: [bool: 進んでよければtrue]
# }
func discard_gate(key: String) -> bool:
	if not is_dirty():
		_pending = ""
		return true
	return arm(key, UNSAVED_GUARD)


# {
#   責務: [arm: 二度押しの確認を行います。同じ操作の二度目で通します]
#   処理: [1: 確認待ちと同じ操作なら確認を解除して通します; 2: 違えば確認待ちにして案内を出します]
#   引数: [key: 操作の名前; text: 一度目に出す案内]
#   戻り値: [bool: 通してよければtrue]
# }
func arm(key: String, text: String) -> bool:
	if _pending == key:
		_pending = ""
		return true
	_pending = key
	say(text, true)
	return false


# {
#   責務: [is_pending: 指定の操作が確認待ちかを返します]
#   処理: [1: 確認待ちの名前と比べます]
#   引数: [key: 操作の名前]
#   戻り値: [bool: 確認待ちならtrue]
# }
func is_pending(key: String) -> bool:
	return _pending == key


# {
#   責務: [finish_edit: 定義の編集の結果を受け、成功なら保存済みの照合を更新します]
#   処理: [1: 失敗なら案内に理由を出します（保存済みの照合は変えません）; 2: 成功なら照合を更新します; 3: 進行中の編集は保存を呼び、失敗なら反映した旨と理由を出します; 4: 成功の案内を出します]
#   引数: [failure: 編集の失敗の説明（成功は空）; success: 成功時の案内]
#   戻り値: [bool: 成功ならtrue]
# }
func finish_edit(failure: String, success: String) -> bool:
	_pending = ""
	if not failure.is_empty():
		say(failure, true)
		return false
	# 進行中の編集は成功の後にセーブへ書きます。書けなければ保存済みの照合を更新せず、未保存の印を残します。
	if season_saver.is_valid():
		var error: String = str(season_saver.call())
		if not error.is_empty():
			_unsaved = true
			say("%s。ただし保存できませんでした：%s" % [success, error], true)
			return true
		_unsaved = false
	_saved_key = _snapshot()
	say(success, false)
	return true


# {
#   責務: [say: 案内の文を変え、画面へ知らせます]
#   処理: [1: 文と失敗の印を覚えます; 2: changedを出します]
#   引数: [text: 案内; is_error: 失敗の案内ならtrue]
#   戻り値: [void: 状態だけを変えます]
# }
func say(text: String, is_error: bool) -> void:
	message = text
	message_is_error = is_error
	changed.emit()


# {
#   責務: [set_kind: リーグとトーナメントの編集を切り替えます]
#   処理: [1: 種類を変え、頁と詳細を戻します; 2: changedを出します]
#   引数: [value: KIND_LEAGUEかKIND_TOURNAMENT]
#   戻り値: [void: 表示だけを変えます]
# }
func set_kind(value: String) -> void:
	_pending = ""
	kind = value
	schedule_page = 0
	detail_team_id = ""
	changed.emit()


# {
#   責務: [set_mode: チーム配置と日程の表示を切り替えます]
#   処理: [1: 表示を変え、頁と詳細を戻します; 2: changedを出します]
#   引数: [value: MODE_TEAMSかMODE_SCHEDULE]
#   戻り値: [void: 表示だけを変えます]
# }
func set_mode(value: String) -> void:
	_pending = ""
	mode = value
	schedule_page = 0
	detail_team_id = ""
	changed.emit()


# {
#   責務: [select_league: 表示中のリーグを変えます]
#   処理: [1: 定義にあるリーグなら変えます; 2: 頁を戻します]
#   引数: [name: リーグ名]
#   戻り値: [void: 表示だけを変えます]
# }
func select_league(name: String) -> void:
	_pending = ""
	if league_names().has(name):
		view_league = name
		schedule_page = 0
		changed.emit()


# {
#   責務: [cycle_league: 表示中のリーグを前後へ回します]
#   処理: [1: 一覧の位置に足して循環させます; 2: 選び直します]
#   引数: [amount: 前後の数（負で前）]
#   戻り値: [void: 表示だけを変えます]
# }
func cycle_league(amount: int) -> void:
	_pending = ""
	var names: Array = league_names()
	if names.is_empty():
		return
	var index: int = names.find(view_league)
	select_league(str(names[posmod(maxi(index, 0) + amount, names.size())]))


# {
#   責務: [select_tournament: 表示中のトーナメントを変えます]
#   処理: [1: 定義にあるトーナメントなら変えます]
#   引数: [name: トーナメント名]
#   戻り値: [void: 表示だけを変えます]
# }
func select_tournament(name: String) -> void:
	_pending = ""
	if tournament_names().has(name):
		view_tournament = name
		changed.emit()


# {
#   責務: [cycle_tournament: 表示中のトーナメントを前後へ回します]
#   処理: [1: 一覧の位置に足して循環させます; 2: 選び直します]
#   引数: [amount: 前後の数（負で前）]
#   戻り値: [void: 表示だけを変えます]
# }
func cycle_tournament(amount: int) -> void:
	_pending = ""
	var names: Array = tournament_names()
	if names.is_empty():
		return
	var index: int = names.find(view_tournament)
	select_tournament(str(names[posmod(maxi(index, 0) + amount, names.size())]))


# {
#   責務: [set_team_filter: チームの絞込（フォルダと名前）を変えます]
#   処理: [1: 値を覚えます; 2: changedを出します]
#   引数: [folder: フォルダ名（全件はALL_FOLDERS）; text: 名前の絞込]
#   戻り値: [void: 表示だけを変えます]
# }
func set_team_filter(folder: String, text: String) -> void:
	_pending = ""
	team_folder = folder
	team_filter = text
	changed.emit()


# {
#   責務: [open_detail: チームの詳細を開きます]
#   処理: [1: チームIDを覚えます]
#   引数: [team_id: チームID（空なら閉じます）]
#   戻り値: [void: 表示だけを変えます]
# }
func open_detail(team_id: String) -> void:
	_pending = ""
	detail_team_id = team_id
	changed.emit()


# {
#   責務: [set_schedule_page: 日程の頁を変えます]
#   処理: [1: 0以上に収めます; 2: changedを出します]
#   引数: [page: 頁の番号]
#   戻り値: [void: 表示だけを変えます]
# }
func set_schedule_page(page: int) -> void:
	_pending = ""
	schedule_page = maxi(0, page)
	changed.emit()


# {
#   責務: [_snapshot: 保存の照合に使う、テンプレートの内容の文字を作ります]
#   処理: [1: 名前・リーグ・トーナメントをJSON文字にします]
#   引数: []
#   戻り値: [String: 照合用の文字（状態が無ければ空）]
# }
func _snapshot() -> String:
	if state == null:
		return ""
	if state == null:
		return ""
	return JSON.stringify({"name": state.template_name, "leagues": state.definitions, "tournaments": state.tournaments})


# {
#   責務: [_first_or_keep: 今の名前が一覧にあればそれを、無ければ先頭を返します]
#   処理: [1: 今の名前が一覧にあるか確かめます; 2: 無ければ先頭（空なら空）を返します]
#   引数: [names: 候補の名前; current: 今の名前]
#   戻り値: [String: 選ぶ名前]
# }
func _first_or_keep(names: Array, current: String) -> String:
	if names.has(current):
		return current
	return str(names[0]) if not names.is_empty() else ""


# {
#   責務: [_fixture_before: 試合の並び順（日・節・ホーム名）を決めます]
#   処理: [1: 日を比べます; 2: 同じなら節、最後にホーム名を比べます]
#   引数: [left: 左の試合; right: 右の試合]
#   戻り値: [bool: leftを先に並べるならtrue]
# }
static func _fixture_before(left: Variant, right: Variant) -> bool:
	var a: Dictionary = left as Dictionary
	var b: Dictionary = right as Dictionary
	if JsonValue.integer(a.get("day", 0)) != JsonValue.integer(b.get("day", 0)):
		return JsonValue.integer(a.get("day", 0)) < JsonValue.integer(b.get("day", 0))
	if JsonValue.integer(a.get("round", 0)) != JsonValue.integer(b.get("round", 0)):
		return JsonValue.integer(a.get("round", 0)) < JsonValue.integer(b.get("round", 0))
	return str(a.get("home_name", "")) < str(b.get("home_name", ""))


# {
#   責務: [_unavailable_text: 編集できない理由の文を返します]
#   処理: [1: 開けない理由があればそれを返します; 2: 無ければ一般の文を返します]
#   引数: []
#   戻り値: [String: 理由の文]
# }
func unavailable_text() -> String:
	if unavailable.is_empty():
		return "テンプレートを開けないため編集できません"
	return "テンプレートを開けないため編集できません：%s" % unavailable
