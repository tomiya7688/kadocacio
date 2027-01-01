# {
#   責務: [DistributionSmoke: 配布版のEXEが、編集用のGodotやPythonなしで、チーム・試合・リーグ・各画面を動かせるかを一時領域の中で確かめ、結果のJSONと終了コードを出します。通常の起動では使いません]
#   フィールド: [FLAG: 起動引数（ユーザー引数の後ろに付けます）; STEPS: 試合を進める刻みの上限; RESULT_NAME: 結果を書くファイル名; _checks: 検査ごとの結果; _failures: 失敗数]
#   補足: [保存はMigrationPathsの利用者データの下に作り、終わる前に消します。KADOCALCIO_DATA_ROOTを指定すれば、その下の一時フォルダで動きます]
# }
class_name DistributionSmoke
extends RefCounted

const FLAG: String = "--kadocalcio-smoke"
const STEPS: int = 300
const RESULT_NAME: String = "distribution_smoke.json"
const MARKER: String = "KADOCALCIO_DISTRIBUTION_SMOKE:"
const ROUTES: PackedStringArray = ["menu", "league_start", "league_progress", "league_editor", "team_editor", "match_test"]
const SMOKE_LEAGUE_NAME: String = "配布スモーク"
const CHILD_WAIT_MSEC: int = 120000

var _checks: Array = []
var _failures: int = 0


# {
#   責務: [requested: 起動引数に自己検査の指定があるかを返します]
#   処理: [1: 引数の一覧に指定の文字列があるかを調べる]
#   引数: [arguments: ユーザー引数の一覧（OS.get_cmdline_user_args()）]
#   戻り値: [bool: 指定があればtrue]
# }
static func requested(arguments: PackedStringArray) -> bool:
	return arguments.has(FLAG)


# {
#   責務: [start: 自己検査を実行し、結果を書いて終了コードで終わります]
#   処理: [1: 検査を順に実行する; 2: 結果のJSONを利用者データのlogsへ書き、標準出力にも出す; 3: 成功なら0、失敗なら1で終了する]
#   引数: [host: 画面の親（KadocalcioBootstrap）]
#   戻り値: [void: 終了要求を出します]
# }
static func start(host: KadocalcioBootstrap) -> void:
	var smoke: DistributionSmoke = DistributionSmoke.new()
	var report: Dictionary = smoke.run(host)
	var exit_code: int = 0 if report["ok"] else 1
	host.get_tree().quit(exit_code)


# {
#   責務: [run: 全ての検査を実行し、結果の辞書を返します]
#   処理: [1: チームの読込を調べる; 2: 試合を短く進める; 3: チームを保存して読み直す; 4: リーグを作って保存し、再開する; 5: 各画面を開く; 6: 結果を書く]
#   引数: [host: 画面の親]
#   戻り値: [Dictionary: ok（全て成功）・checks（検査ごとの結果）・paths（使った場所）]
# }
func run(host: KadocalcioBootstrap) -> Dictionary:
	var catalog: TeamCatalog = TeamJsonRepository.new().discover(MigrationPaths.team_roots())
	_record("teams", catalog.teams.size() > 0, "%d チームを読み込みました" % catalog.teams.size())
	_check_match(catalog)
	_check_child_match(catalog)
	_check_team_save(catalog)
	_check_uniform_save()
	var league: LeagueStartSession = _check_league(catalog)
	_check_screens(host, catalog, league)
	return _finish()


# {
#   責務: [_record: 一件の検査の結果を記録し、失敗を数えます]
#   処理: [1: 結果の辞書を作って一覧へ入れる; 2: 失敗なら失敗数を増やす]
#   引数: [name: 検査の名前; passed: 成否; detail: 人向けの説明]
#   戻り値: [void]
# }
func _record(name: String, passed: bool, detail: String) -> void:
	_checks.append({"name": name, "ok": passed, "detail": detail})
	if not passed:
		_failures += 1


# {
#   責務: [_check_match: 先頭の2チームで試合を作り、START後に上限まで刻みを進めて拒否されないことを確かめます]
#   処理: [1: チームが2未満なら失敗にする; 2: 試合入力を作りカーネルを作る; 3: STARTと刻みの登録をする; 4: 上限まで刻みを進め、拒否があれば止める]
#   引数: [catalog: 読込済みのチーム一覧]
#   戻り値: [void: 結果はrecordで記録します]
# }
func _check_match(catalog: TeamCatalog) -> void:
	if catalog.teams.size() < 2:
		_record("match", false, "試合に必要な2チームがありません")
		return
	var values: Dictionary = MatchProtocol.values()
	var payload: Dictionary = {"format": values["input_format"], "version": values["version"],
		"repro_input": {"format": "kadocalcio.match-repro-input", "version": 1,
			"settings": {"fixed_physics_dt": values["max_dt"], "seed": "20270101", "max_steps": STEPS,
				"venue_mode": "NEUTRAL", "ai_rethink_multiplier": 1.0},
			"teams": {"home": catalog.teams[0].to_choice(), "away": catalog.teams[1].to_choice()}, "commands": []},
		"operations": [{"kind": "START"}]}
	var kernel: MatchKernel = MatchKernel.from_input(payload)
	var passed: bool = kernel.error.is_empty() and kernel.apply({"kind": "START"}) and MatchTickSchedule.register(kernel)
	var steps: int = 0
	while passed and steps < STEPS and kernel.is_playing():
		passed = kernel.apply({"kind": "STEP", "dt": values["max_dt"]})
		steps += 1
	_record("match", passed and steps > 0, "%d 刻み進めました（%s）" % [steps, kernel.error])


# {
#   責務: [_team_source_text: チームの元ファイルの中身を、読込ルートの中から探して返します]
#   処理: [1: 読込ルートを順に見て、相対パスのファイルがあれば読む; 2: 見つからなければ空の文字列を返す]
#   引数: [team: 読込済みのチーム（sourceは読込ルートからの相対パス）]
#   戻り値: [String: ファイルの中身（無ければ空）]
# }
# {
#   責務: [_check_child_match: 書き出した実行ファイルで裏試合を子プロセスに計算させ、逐次の計算と全項目で一致することを確かめます]
#   処理: [1: 2チームがなければ失敗; 2: 逐次で1試合を計算する; 3: 同じ試合を計算用プロセス（子）へ渡して結果を待つ; 4: 辞書の全項目が一致するかを記録する]
#   引数: [catalog: 読み込んだチーム一覧]
#   戻り値: [void]
# }
func _check_child_match(catalog: TeamCatalog) -> void:
	if catalog.teams.size() < 2:
		_record("child_match", false, "子プロセスの検査に必要な2チームがありません")
		return
	var home: Dictionary = catalog.teams[0].to_choice()
	var away: Dictionary = catalog.teams[1].to_choice()
	var fixture: Dictionary = {"id": "distribution-smoke-child", "home_name": home.get("name", ""), "away_name": away.get("name", ""), "league": "配布"}
	var sequential: Dictionary = LeagueMatchSimulator.play_match(fixture, home, away, STEPS, 1.0)
	var pool: LeagueMatchPool = LeagueMatchPool.new(LeagueLiveBoard.new(), LeagueSyncClock.new())
	pool.start_full([{"fixture_id": fixture["id"], "label": "配布", "fixture": fixture, "home": home, "away": away}], 1, 1.0, Callable(), STEPS, 1.0)
	var child: Dictionary = {}
	var started: int = Time.get_ticks_msec()
	while pool.is_running() and Time.get_ticks_msec() - started < CHILD_WAIT_MSEC:
		for envelope_value: Variant in pool.drain():
			child = (envelope_value as Dictionary).get("result", {}) as Dictionary
		OS.delay_msec(5)
	for envelope_value: Variant in pool.drain():
		child = (envelope_value as Dictionary).get("result", {}) as Dictionary
	pool.join_all()
	var same: bool = not child.is_empty() and child == sequential
	_record("child_match", same and pool.spawn_count() >= 1, "子プロセスで1試合を計算し、逐次と全項目で比べました: 一致=%s 起動=%d" % [str(same), pool.spawn_count()])


func _team_source_text(team: TeamDefinition) -> String:
	for root: String in MigrationPaths.team_roots():
		var path: String = root.path_join(team.source)
		if FileAccess.file_exists(path):
			return FileAccess.get_file_as_string(path)
	return ""


# {
#   責務: [_check_team_save: 同梱のチームを利用者のチームフォルダへ書き、読み直して同じIDで戻ることを確かめます]
#   処理: [1: 先頭チームの元ファイルを読む; 2: 利用者のチームフォルダへ書く; 3: 書いたファイルを読み直す; 4: 一時のファイルを消す]
#   引数: [catalog: 読込済みのチーム一覧]
#   戻り値: [void: 結果はrecordで記録します]
# }
func _check_team_save(catalog: TeamCatalog) -> void:
	if catalog.teams.is_empty():
		_record("team_save", false, "保存する元のチームがありません")
		return
	var team: TeamDefinition = catalog.teams[0]
	var payload: Variant = JSON.parse_string(_team_source_text(team))
	var folder: String = MigrationPaths.team_write_root(MigrationPaths.user_root(), true)
	DirAccess.make_dir_recursive_absolute(folder)
	var target: String = folder.path_join("distribution_smoke_team.json")
	var written: Dictionary = TeamFileStore.write_json_atomic(target, payload)
	var loaded: TeamLoadResult = TeamJsonRepository.new().load_file(target, folder) if written["ok"] else null
	var passed: bool = loaded != null and loaded.team != null and loaded.diagnostics.is_empty() and loaded.team.team_id == team.team_id
	var diagnostic: String = "" if loaded == null or loaded.diagnostics.is_empty() else str(loaded.diagnostics[0].message)
	_record("team_save", passed, "保存と再読込を確かめました: 書込=%s 読込診断=%s" % [str(written["error"]), diagnostic])
	DirAccess.remove_absolute(target)


# {
#   責務: [_check_uniform_save: ユニフォームを利用者データ側へ書き出せることを確かめ、書いたファイルを消します]
#   処理: [1: 開いた状態で新規のチームを作る; 2: 書出しを行い、利用者側の uniforms に書けたかを確かめる; 3: 書いたファイルと空になったフォルダを消す]
#   引数: []
#   戻り値: [void: 結果はrecordで記録します]
#   補足: [同梱（data_root）ではなく利用者データの親へ書くことを、配布版の書き出しで確かめます]
# }
func _check_uniform_save() -> void:
	var session: TeamEditorSession = TeamEditorSession.new(TeamEditorLocations.new(MigrationPaths.data_root(), true, MigrationPaths.user_root()))
	session.create("initial", "", "中", "balanced")
	var result: Dictionary = session.export_uniform()
	var path: String = session.uniform_root().path_join(TeamUniformFile.safe_filename(session.draft.info().get("チーム名", "")))
	var passed: bool = (result["ok"] as bool) and FileAccess.file_exists(path)
	_record("uniform_save", passed, "ユニフォームの書出し: %s" % str(result["message"]))
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(session.uniform_root())


# {
#   責務: [_check_league: 新しいリーグを作って保存し、別の画面の部品で読み直せることを確かめ、作った枠を消します]
#   処理: [1: 開始画面の部品で新規作成する; 2: 同じ枠を別の部品で再開する; 3: 作った枠を消す; 4: 結果を記録する]
#   引数: [catalog: 読込済みのチーム一覧]
#   戻り値: [LeagueStartSession: 再開に成功した部品（失敗や作れない時はnull）。進行画面の検査に使います]
# }
func _check_league(catalog: TeamCatalog) -> LeagueStartSession:
	var first: LeagueStartSession = LeagueStartSession.new(MigrationPaths.data_root(), catalog, "", MigrationPaths.user_root())
	var created: Dictionary = first.create(SMOKE_LEAGUE_NAME)
	var file_name: String = first.current_file
	if not created["ok"] or file_name.is_empty():
		_record("league", false, "リーグを作れません: %s" % str(created["message"]))
		return null
	var second: LeagueStartSession = LeagueStartSession.new(MigrationPaths.data_root(), catalog, "", MigrationPaths.user_root())
	var resumed: Dictionary = second.resume(file_name)
	var removed: String = second.store.delete_save(file_name)
	var passed: bool = (resumed["ok"] as bool) and second.current_state != null and removed.is_empty()
	_record("league", passed, "作成・保存・再開・削除を確かめました: %s" % str(resumed["message"]))
	return second if passed else null


# {
#   責務: [_check_screens: 主要な画面と設定画面を開き、試合の観戦画面も開けることを確かめます]
#   処理: [1: 画面の一覧を順に表示して現在の画面の名前を確かめる（進行画面の前に、再開した部品を渡す）; 2: 設定画面を開いて閉じる; 3: 試合の観戦画面を開く; 4: メニューへ戻す]
#   引数: [host: 画面の親; catalog: 読込済みのチーム一覧; league: 再開したリーグの部品（無ければnull）]
#   戻り値: [void: 結果はrecordで記録します]
# }
func _check_screens(host: KadocalcioBootstrap, catalog: TeamCatalog, league: LeagueStartSession) -> void:
	for route: String in ROUTES:
		if route == "league_progress" and league != null:
			host.set("_league_session", league)
		host.show_route(route)
		_record("screen " + route, host.current_route == route and host.page != null, route)
	host.open_settings()
	_record("settings", host.settings.visible, "設定画面")
	host.close_settings()
	if catalog.teams.size() >= 2:
		var session: MatchViewSession = MatchViewSession.create(catalog.teams[0], catalog.teams[1], "NEUTRAL", "distribution-smoke")
		host.start_match(session)
		_record("screen match_view", host.page is GodotMatchView, "観戦画面")
	host.show_route("menu")


# {
#   責務: [_finish: 結果の辞書を作り、利用者データのlogsへ書いて標準出力にも出します]
#   処理: [1: 場所と結果を辞書にまとめる; 2: JSONとして整形する; 3: logsへ書く（失敗しても結果は返す）; 4: 印付きで標準出力へ出す]
#   引数: []
#   戻り値: [Dictionary: ok（失敗が無ければtrue）・checks・paths（同梱と利用者の場所・退避の有無）]
# }
func _finish() -> Dictionary:
	var report: Dictionary = {
		"ok": _failures == 0,
		"checks": _checks,
		"paths": {"data_root": MigrationPaths.data_root(), "user_root": MigrationPaths.user_root(),
			"exported": OS.has_feature("template"), "fallback": not MigrationPaths.fallback_notice().is_empty()},
	}
	var text: String = JSON.stringify(report, "  ")
	var folder: String = MigrationPaths.user_root().path_join("user_data/logs")
	DirAccess.make_dir_recursive_absolute(folder)
	var file: FileAccess = FileAccess.open(folder.path_join(RESULT_NAME), FileAccess.WRITE)
	if file != null:
		file.store_string(text)
		file.close()
	print(MARKER + text)
	return report
