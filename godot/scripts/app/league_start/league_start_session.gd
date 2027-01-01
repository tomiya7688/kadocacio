# {
#   責務: [LeagueStartSession: リーグ戦を開始する画面の状態です。セーブの一覧・新規作成・再開・削除の確認を、画面に依存せず扱います]
#   フィールド: [batch: 裏の試合計算（画面をまたいで持ち、メニューへ戻る時に止めます）; _active_progress: 計算の記録先を保つ最後に開いた進行の状態（画面を外れても参照を切らないため）; store: セーブ置き場の操作（LeagueSaveStore）; templates: 新規作成に使うテンプレートの選択・複製・改名・削除（編集の状態。保存はしません）; current_state: 再開または作成した状態; adoption_notice: 旧単独セーブの引き継ぎの結果の文（無ければ空）; current_file: current_stateに対応する置き場直下のファイル名（無ければ空）; pending_delete: 削除の確認待ちのファイル名]
#   補足: [一覧を開いただけではファイルを書きません。旧単独セーブは、自動セーブが無い時に限り自動セーブへ複製し、元のファイルは変えません。引き継ぎの印で、同じ旧ファイルを二度目は複製しません]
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
var batch: LeagueMatchBatch = null
var _active_progress: LeagueProgressSession = null
var pending_delete: String = ""
var adoption_notice: String = ""
# 旧版（Python版）の単独セーブの名前。置き場の直下にあります。
const LEGACY_NAME: String = "league_state.json"
# 引き継ぎの印の名前です。利用者データの config の下にあり、セーブ一覧（saves）には出ません。
const MARK_NAME: String = "legacy_adoption.json"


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
	adoption_notice = _adopt_legacy(base.path_join("user_data/saves"), config.path_join(MARK_NAME))
	templates = LeagueEditorSession.new(LeagueEditorLocations.new(data_root, user_root), base_choices(catalog))
	if not preferred_template.is_empty() and _contains(templates.entries, preferred_template):
		templates.open_template(preferred_template)


# {
#   責務: [_adopt_legacy: 旧版の単独セーブを、自動セーブが無い時に限り自動セーブとして複製し、結果の文を返します。一度引き継いだ（または確認した）旧ファイルは印で覚え、利用者が自動セーブを消しても複製し直しません]
#   処理: [1: 旧ファイルが無ければ何もしない; 2: 今の旧ファイルの大きさとSHA-256を印と比べ、同じなら何もしない; 3: 自動セーブがあれば、印が無い時だけ今の旧ファイルを確認済みとして印を付ける; 4: 無ければ保存の部品で複製し、成功したら印を付ける（失敗は印を付けず次回に再試行）; 5: 複製後の自動セーブに診断があれば壊れている旨を文にする]
#   引数: [saves_dir: セーブ置き場のOS絶対パス; mark_path: 引き継ぎの印のOS絶対パス]
#   戻り値: [String: 利用者へ示す文（何もしなければ空）]
#   副作用: [自動セーブが無く旧ファイルがある時だけ、自動セーブを1つ作ります。印のファイルを作ります（旧ファイルは変えません）]
#   エラー: [複製に失敗したら、その理由を文に含めます（画面は開いたままです）]
# }
func _adopt_legacy(saves_dir: String, mark_path: String) -> String:
	var legacy: String = saves_dir.path_join(LEGACY_NAME)
	var target: String = saves_dir.path_join(LeagueSaveFiles.DEFAULT_NAME + ".json")
	if not FileAccess.file_exists(legacy):
		return ""
	var now: Dictionary = _fingerprint(legacy)
	var mark: Dictionary = _read_mark(mark_path)
	if _same_fingerprint(mark, now):
		return ""
	if FileAccess.file_exists(target):
		# 印が無い初めての確認の時だけ、確認済みの印を付けます。印と違う時は何もせず、後で自動セーブが消えた時の引き継ぎを残します。
		if mark.is_empty():
			_write_mark(mark_path, now)
		return ""
	var failure: String = store.adopt_legacy_state(legacy)
	if not failure.is_empty():
		return "旧版のセーブを引き継げませんでした（元のファイルは変更していません）: %s" % failure
	_write_mark(mark_path, now)
	for info: Dictionary in store.list_saves():
		if str(info["file_name"]) == target.get_file() and not (info["errors"] as Array).is_empty():
			return "旧版のセーブを自動セーブへ引き継ぎましたが、壊れていて読めません（元のファイルは変更していません）: %s" % str((info["errors"] as Array)[0])
	return "旧版のセーブを自動セーブへ引き継ぎました（元のファイルは変更していません）"


# {
#   責務: [_fingerprint: 旧ファイルの大きさとSHA-256を返します（中身が変わったかを印と比べるため）]
#   処理: [1: ファイルの中身を読み、大きさを数える; 2: SHA-256を計算する]
#   引数: [path: 旧ファイルのOS絶対パス]
#   戻り値: [Dictionary: size（バイト数）・sha256（16進の文字列）]
# }
static func _fingerprint(path: String) -> Dictionary:
	return {"size": FileAccess.get_file_as_bytes(path).size(), "sha256": FileAccess.get_sha256(path)}


# {
#   責務: [_read_mark: 引き継ぎの印を読みます。無い・壊れている時は空を返します]
#   処理: [1: 無ければ空; 2: JSONの辞書として読めればそれを返す; 3: 読めなければ空]
#   引数: [path: 印のOS絶対パス]
#   戻り値: [Dictionary: size・sha256（無ければ空の辞書）]
# }
static func _read_mark(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed as Dictionary if parsed is Dictionary else {}


# {
#   責務: [_same_fingerprint: 印と今の旧ファイルの大きさ・SHA-256が一致するかを返します]
#   処理: [1: 印が空なら偽; 2: 大きさを整数にして比べる; 3: SHA-256の文字列を比べる]
#   引数: [mark: 印の内容; now: 今の旧ファイルの内容]
#   戻り値: [bool: 一致すればtrue]
# }
static func _same_fingerprint(mark: Dictionary, now: Dictionary) -> bool:
	if mark.is_empty():
		return false
	return TeamEditorNumber.as_int(mark.get("size", -1)) == TeamEditorNumber.as_int(now["size"]) and str(mark.get("sha256", "")) == str(now["sha256"])


# {
#   責務: [_write_mark: 引き継ぎの印を書きます（利用者データの config の下に作ります）]
#   処理: [1: 印のフォルダを作る; 2: 大きさとSHA-256をJSONで原子的に書く]
#   引数: [path: 印のOS絶対パス; fingerprint: 書く内容（size・sha256）]
#   戻り値: [void: 書けなくても画面は続けます]
#   副作用: [印のファイルを作ります]
#   補足: [書けなかった時は次回の画面で引き継ぎを再確認します]
# }
static func _write_mark(path: String, fingerprint: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	TeamFileStore.write_text_atomic(path, JSON.stringify(fingerprint, "  ") + "\n")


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
#   責務: [is_batch_busy: 裏の試合計算が動いているかを返します（画面を外れていても計算は続くため、bootstrapが見ます）]
#   処理: [1: 計算の組が無ければ偽; 2: あればbatch.is_busyを返す]
#   引数: []
#   戻り値: [bool: 計算中ならtrue]
# }
func is_batch_busy() -> bool:
	return batch != null and batch.is_busy()


# {
#   責務: [poll_batch: 画面を外れている間も、終わった裏の計算を記録します（bootstrapの毎フレームから呼びます）]
#   処理: [1: 計算の組が無ければ何もしない; 2: 記録先にしている進行の状態のpollを呼ぶ（無ければ作る）]
#   引数: []
#   戻り値: [bool: 状態や進み具合が変わればtrue]
# }
func poll_batch() -> bool:
	if not is_batch_busy():
		return false
	if _active_progress == null:
		open_progress()
	return _active_progress.poll()


# {
#   責務: [stop_watch_batch: 観戦に合わせて計算中の他会場を、観戦を途中でやめた時に止めます（完了分は記録し、残りは未消化のままです）]
#   処理: [1: 観戦に合わせる計算でなければ何もしない; 2: batch.shutdownで子を止めて待ち合わせる]
#   引数: []
#   戻り値: [void]
# }
func stop_watch_batch() -> void:
	if batch != null and batch.is_synced():
		batch.shutdown()


# {
#   責務: [stop_batch: 裏の計算を中止して全スレッドを待ち合わせます（メニューへ移る・終了する時に呼びます）]
#   処理: [1: 計算の組が無ければ何もしない; 2: batch.shutdownで中止と待ち合わせをする]
#   引数: []
#   戻り値: [void: 完了分の結果は記録されます]
# }
func stop_batch() -> void:
	if batch != null:
		batch.shutdown()


# {
#   責務: [open_progress: 読み込んだ状態を進める画面の状態を作ります]
#   処理: [1: 保存先を現在のファイルに合わせます（後の作成失敗などで別の枠を指すことがあるためです）; 2: 裏の計算を一つに保つため共有の計算を作るか再利用する; 3: 同じ置き場と状態でセッションを作る; 4: 同じ状態の前の進行から保存の失敗と、失敗した試合の文を引き継ぐ]
#   引数: []
#   戻り値: [LeagueProgressSession: 進行の状態（current_stateがある時だけ呼びます）]
#   補足: [前の進行が別のセーブの状態なら引き継ぎません。保存の失敗は次の保存が成功すると空になります]
# }
func open_progress() -> LeagueProgressSession:
	store.save_path = store.save_dir.path_join(current_file)
	if batch == null:
		batch = LeagueMatchBatch.new(current_state, Callable())
	var previous: LeagueProgressSession = _active_progress
	# 裏の計算の記録先を、この進行の状態に向けます。記録先は参照を保つため_active_progressに持ちます。
	_active_progress = LeagueProgressSession.new(store, current_state, batch)
	if previous != null and previous.state == current_state:
		# 観戦中に開き直しても、保存の失敗と裏の計算の失敗の文を消さないように引き継ぎます。
		_active_progress.save_error = previous.save_error
		if not batch.failures().is_empty():
			_active_progress.message = batch.summary
	return _active_progress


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
