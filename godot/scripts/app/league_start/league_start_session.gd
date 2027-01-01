# {
#   責務: [LeagueStartSession: リーグ戦を開始する画面の状態です。セーブの一覧・新規作成・再開・削除の確認を、画面に依存せず扱います]
#   フィールド: [store: セーブ置き場の操作（LeagueSaveStore）; templates: 新規作成に使うテンプレートの選択・複製・改名・削除（編集の状態。保存はしません）; current_state: 再開または作成した状態; adoption_notice: 旧単独セーブの引き継ぎの結果の文（無ければ空）（無ければnull）; current_file: current_stateに対応する置き場直下のファイル名（無ければ空）; pending_delete: 削除の確認待ちのファイル名]
#   補足: [一覧を開いただけではファイルを書きません。旧単独セーブは、自動セーブが無い時に限り自動セーブへ複製し、元のファイルは変えません]
# }
class_name LeagueStartSession
extends RefCounted

const NOTE: String = "『リーグを進める』で進行画面を開きます。予約した試合は3Dで観戦できます。"
const DELETE_CONFIRM: String = "もう一度『削除する』を押すと削除します"
const DELETED: String = "セーブデータを削除しました"

var store: LeagueSaveStore
# テンプレートの選択・複製・改名・削除に使う状態（開けない時は理由を持ちます）
var templates: LeagueEditorSession
var current_state: LeagueSeasonState = null
var current_file: String = ""
var pending_delete: String = ""
var adoption_notice: String = ""
# 旧版（Python版）の単独セーブの名前。置き場の直下にあります。
const LEGACY_NAME: String = "league_state.json"


# {
#   責務: [_init: データ基準からセーブ置き場・テンプレート・選択肢を組み立てます]
#   処理: [1: 標準テンプレートの保存先を決めます（user_data/config/leagues.json があればそれ、無ければ leagues.json）; 2: テンプレートを読みます; 3: 選択肢を作り、セーブ置き場を作ります]
#   引数: [data_root: 同梱データの基準のOS絶対パス; catalog: 読込済みのチーム一覧（nullなら選択肢は空）; preferred_template: 最初に選ぶテンプレートID（一覧に無ければ標準）; user_root: 利用者データの親（空ならdata_rootと同じ）]
#   戻り値: [void: ファイルは作りません]
# }
func _init(data_root: String, catalog: TeamCatalog, preferred_template: String = "", user_root: String = "") -> void:
	var base: String = user_root if not user_root.is_empty() else data_root
	var config: String = base.path_join("user_data/config")
	var default_path: String = config.path_join("leagues.json")
	if not FileAccess.file_exists(default_path):
		default_path = data_root.path_join("leagues.json")
	var template: Dictionary = LeagueTemplateFiles.load_competition("", default_path, config.path_join("league_templates"))
	store = LeagueSaveStore.new(base.path_join("user_data/saves"), template, base_choices(catalog))
	adoption_notice = _adopt_legacy(base.path_join("user_data/saves"))
	templates = LeagueEditorSession.new(LeagueEditorLocations.new(data_root, user_root), base_choices(catalog))
	if not preferred_template.is_empty() and _contains(templates.entries, preferred_template):
		templates.open_template(preferred_template)


# {
#   責務: [_adopt_legacy: 旧版の単独セーブを、自動セーブが無い時に限り自動セーブとして複製し、結果の文を返します]
#   処理: [1: 旧ファイルか自動セーブが無ければ何もしない; 2: 保存の部品で複製する（元は変えず、上書きしない）; 3: 複製後の自動セーブに診断があれば壊れている旨を文にする; 4: 成功の文を返す]
#   引数: [saves_dir: セーブ置き場のOS絶対パス]
#   戻り値: [String: 利用者へ示す文（何もしなければ空）]
#   副作用: [自動セーブが無く旧ファイルがある時だけ、自動セーブを1つ作ります]
#   エラー: [複製に失敗したら、その理由を文に含めます（画面は開いたままです）]
# }
func _adopt_legacy(saves_dir: String) -> String:
	var legacy: String = saves_dir.path_join(LEGACY_NAME)
	var target: String = saves_dir.path_join(LeagueSaveFiles.DEFAULT_NAME + ".json")
	if not FileAccess.file_exists(legacy) or FileAccess.file_exists(target):
		return ""
	var failure: String = store.adopt_legacy_state(legacy)
	if not failure.is_empty():
		return "旧版のセーブを引き継げませんでした（元のファイルは変更していません）: %s" % failure
	for info: Dictionary in store.list_saves():
		if str(info["file_name"]) == target.get_file() and not (info["errors"] as Array).is_empty():
			return "旧版のセーブを自動セーブへ引き継ぎましたが、壊れていて読めません（元のファイルは変更していません）: %s" % str((info["errors"] as Array)[0])
	return "旧版のセーブを自動セーブへ引き継ぎました（元のファイルは変更していません）"


# {
#   責務: [refresh_templates: テンプレートの一覧を読み直し、選ぶテンプレートを決め直します（編集画面で変わった内容を反映します）]
#   処理: [1: 一覧をファイルから読み直します; 2: 希望のIDが一覧にあればそれを選びます; 3: 無ければ今のIDが一覧にあればそのまま、無ければ標準を開きます]
#   引数: [preferred_id: 希望のテンプレートID（空なら希望無し。一覧に無ければ無視します）]
#   戻り値: [void: 選ぶテンプレートの状態を変えます]
# }
func refresh_templates(preferred_id: String = "") -> void:
	var fresh: Array = LeagueTemplateFiles.list_templates(templates.locations.read_path(), templates.locations.template_dir)
	var target: String = templates.template_id
	if not preferred_id.is_empty() and _contains(fresh, preferred_id):
		target = preferred_id
	elif not _contains(fresh, target):
		target = LeagueTemplateFiles.DEFAULT_ID
	templates.open_template(target)


# {
#   責務: [_contains: 指定のテンプレートIDが一覧にあるかを返します]
#   処理: [1: 一覧の項目のIDを順に比べます]
#   引数: [entries: テンプレートの一覧; id: テンプレートID]
#   戻り値: [bool: あればtrue]
# }
func _contains(entries: Array, id: String) -> bool:
	for entry: Dictionary in entries:
		if str(entry["id"]) == id:
			return true
	return false


# {
#   責務: [base_choices: チーム一覧を、セーブ用の選択肢（種類JSON・略称つき）へ変換します]
#   処理: [1: catalogがnullなら空を返します; 2: 各チームを選択肢にし、種類と略称を補います]
#   引数: [catalog: 読込済みのチーム一覧]
#   戻り値: [Array: 選択肢の辞書の配列]
# }
static func base_choices(catalog: TeamCatalog) -> Array:
	var choices: Array = []
	if catalog == null:
		return choices
	for team: TeamDefinition in catalog.teams:
		var choice: Dictionary = team.to_choice()
		choice["kind"] = "JSON"
		if str(choice["short"]).is_empty():
			choice["short"] = str(choice["name"]).left(3)
		choices.append(choice)
	return choices


# {
#   責務: [list_saves: セーブ置き場の全件を診断付きで返します（書き込みません）]
#   処理: [1: store.list_savesへ委ねます]
#   引数: []
#   戻り値: [Array: LeagueSaveDiagnostics.inspectの結果の配列]
# }
func list_saves() -> Array:
	return store.list_saves()


# {
#   責務: [create: 新しいセーブを作り、現在の状態にします]
#   処理: [1: 名前で新規作成します（空白だけなら自動セーブ名になります）; 2: 失敗ならその理由を返し、現在の状態とファイル名は変えません; 3: 成功なら現在の状態とそのファイル名にします]
#   引数: [name: 入力されたセーブ名]
#   戻り値: [Dictionary: ok・message]
# }
func create(name: String) -> Dictionary:
	if templates.state == null:
		return {"ok": false, "message": templates.unavailable_text()}
	# 選んだテンプレートを保存済みの内容から読み、新しいセーブの元にします
	var template: Dictionary = LeagueTemplateFiles.load_competition(templates.template_id, templates.locations.read_path(), templates.locations.template_dir)
	var result: Dictionary = store.create_new_save(name, template)
	if not result["ok"]:
		var reason: String = str(result["error"])
		return {"ok": false, "message": reason if not reason.is_empty() else "新しいセーブを作成できません"}
	current_state = result["state"] as LeagueSeasonState
	current_file = str(result["path"]).get_file()
	return {"ok": true, "message": "新しいリーグ戦を作成しました"}


# {
#   責務: [resume: 指定のセーブを読み込み、現在の状態にします。読込は成功しても読込後の書き戻しが失敗することがあるため、その結果も伝えます]
#   処理: [1: 読込を試します; 2: 失敗なら理由の先頭2件を連結し、現在の状態とファイル名は変えません; 3: 成功なら現在の状態とこのファイル名にします; 4: 書き戻しに失敗していれば、その理由をmessageに添えてsavedをfalseにします]
#   引数: [file_name: 置き場直下のファイル名]
#   戻り値: [Dictionary: ok・message・saved（読込に成功し書き戻しも成功したらtrue。読込失敗時は含みません）]
#   エラー: [読込の失敗はok=falseで返します。書き戻しの失敗は読込の成功のまま、saved=falseと理由つきのmessageで返します]
# }
func resume(file_name: String) -> Dictionary:
	var result: Dictionary = store.load_save(file_name)
	if not result["ok"]:
		var errors: Array = result["errors"]
		return {"ok": false, "message": " / ".join(PackedStringArray(errors.slice(0, 2)))}
	current_state = result["state"] as LeagueSeasonState
	current_file = file_name
	var save_error: String = store.last_save_error
	if not save_error.is_empty():
		return {"ok": true, "message": "セーブデータを読み込みました（保存に失敗しました: %s）" % save_error, "saved": false}
	return {"ok": true, "message": "セーブデータを読み込みました", "saved": true}


# {
#   責務: [request_delete: 削除を二段階で扱います。1回目は確認待ちにし、同じファイルへの2回目で削除します]
#   処理: [1: 確認待ちと違うファイルなら、確認をそのファイルへ移して止めます; 2: 同じファイルなら確認を解除し、current_fileと比べて読込中かを決めてから削除します; 3: 削除に成功して読込中だった時は現在の状態とファイル名を外します]
#   引数: [file_name: 置き場直下のファイル名]
#   戻り値: [Dictionary: deleted（削除できたか）・message]
# }
func request_delete(file_name: String) -> Dictionary:
	if pending_delete != file_name:
		pending_delete = file_name
		return {"deleted": false, "message": DELETE_CONFIRM}
	pending_delete = ""
	var loaded: bool = current_file == file_name
	var failure: String = store.delete_save(file_name)
	if not failure.is_empty():
		return {"deleted": false, "message": failure}
	if loaded:
		current_state = null
		current_file = ""
	return {"deleted": true, "message": DELETED}


# {
#   責務: [open_progress: 読み込んだ状態を進める画面の状態を作ります]
#   処理: [1: 保存先を現在のファイルに合わせます（後の作成失敗などで別の枠を指すことがあるためです）; 2: 同じ置き場と状態でセッションを作ります]
#   引数: []
#   戻り値: [LeagueProgressSession: 進行の状態（current_stateがある時だけ呼びます）]
# }
func open_progress() -> LeagueProgressSession:
	store.save_path = store.save_dir.path_join(current_file)
	return LeagueProgressSession.new(store, current_state)


# {
#   責務: [summary_text: 現在のセーブの概要と、進行画面と観戦の案内を返します]
#   処理: [1: 状態があれば名前・年・日・テンプレート・件数・消化試合を並べます; 2: 無ければ案内を出します; 3: 最後に案内を付けます]
#   引数: []
#   戻り値: [String: 表示用の複数行の文字列]
# }
func summary_text() -> String:
	var lines: PackedStringArray = []
	if current_state == null:
		lines.append("セーブを選ぶか、新規開始すると概要を表示します。")
	else:
		var played: int = 0
		for fixture: Variant in current_state.fixtures:
			if fixture is Dictionary and (fixture as Dictionary).get("played", false) == true:
				played += 1
		lines.append("セーブ名: %s" % current_state.save_name)
		lines.append("年: %d年目 / 日目: %d日目" % [current_state.year, current_state.day])
		lines.append("テンプレート: %s" % current_state.template_name)
		lines.append("リーグ数: %d" % current_state.definitions.size())
		lines.append("参加チーム数: %d" % current_state.team_choices.size())
		lines.append("消化試合数: %d / 全試合数: %d" % [played, current_state.fixtures.size()])
	lines.append("")
	lines.append(NOTE)
	return "\n".join(lines)
