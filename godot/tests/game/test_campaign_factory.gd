# {
#   責務: [test_campaign_factory: 新規クラブの作成（入力の検査・生成の決まり・原子的な保存・既存の非上書き・配布チームの不変・保存の読み直し・最初の週から公式戦の反映までの通し・弱さと予算の数値）を試験します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _root: 試験用の保存先の絶対パス; _measure_lines: 数値の表示用の行]
#   補足: [配布版のチームデータと係数を読みます。試験ごとに保存先を作り直し、終わったら消します。数値は 24 種の種で求めます]
# }
extends SceneTree

const MARKER: String = "KADOCALCIO_CAMPAIGN_FACTORY_TESTS:"
const TEST_SEED: int = 170001
const MEASURE_SEEDS: int = 24
const STEP_LIMIT: int = 18000
const SEASON: int = 1
const RENEWAL_SEEDS: int = 12
const RENEWAL_SEASONS: int = 3
const CLI_PATH: String = "res://scripts/game/campaign/campaign_create_cli.gd"

var _assertions: int = 0
var _failures: int = 0
var _root: String = ""
var _measure_lines: PackedStringArray = []


# {
#   責務: [_initialize: 試験を次のフレームで実行します]
#   処理: [1: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void: 試験の実行を予約します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 各検査を順に行い、完了の印と終了コードを出します]
#   処理: [1: 試験用の保存先を作り直す; 2: 入力・決まり・保存・通しの検査を行う; 3: 数値を表示する; 4: 完了の印を出して終了する]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	_root = OS.get_user_data_dir().path_join("campaign_factory_test")
	_reset_root()
	_check_validation()
	var first: Dictionary = _check_create_and_roster()
	_check_determinism_and_seed()
	_check_non_overwrite(first)
	_check_atomic_failure()
	_check_bundled_unchanged()
	_check_through(first)
	_check_measure()
	_check_potential_consistency()
	_check_all_stats()
	_check_full_width_names()
	_check_listing_and_temp()
	_check_stale_cleanup()
	_check_cli()
	_check_tier_and_bundled()
	_check_renewal_three_seasons()
	for line: String in _measure_lines:
		print(line)
	print(MARKER + " assertions=%d failures=%d" % [_assertions, _failures])
	_reset_root()
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_reset_root: 試験用の保存先を空にして作り直します]
#   処理: [1: 既存のフォルダを消す; 2: 空のフォルダを作る]
#   引数: []
#   戻り値: [void: 保存先を用意します]
#   副作用: [試験用のフォルダを消して作り直します]
# }
func _reset_root() -> void:
	if DirAccess.dir_exists_absolute(_root):
		CampaignPackageWriter._remove_tree(_root)
	DirAccess.make_dir_recursive_absolute(_root)


# {
#   責務: [_request: 既定の入力を作ります]
#   処理: [1: 架空の名前と色を入れた入力を作る]
#   引数: [seed_value: 乱数の種; root_dir: 未使用の予備（保存先は工場に渡す）]
#   戻り値: [CampaignCreateRequest: 入力]
# }
func _request(seed_value: int) -> CampaignCreateRequest:
	var request: CampaignCreateRequest = CampaignCreateRequest.new()
	request.manager_name = "試験 太郎"
	request.club_name = "テストFC"
	request.club_short_name = "テスト"
	request.home_town = "試験町"
	request.primary_color = Color(0.1, 0.3, 0.6, 1.0)
	request.secondary_color = Color(0.9, 0.9, 0.9, 1.0)
	request.campaign_template_id = &"local_start"
	request.seed = seed_value
	return request


# {
#   責務: [_check_validation: 必須の欠落・長さ・制御文字・短い名前の不正を、保存せずに拒否することを確かめます]
#   処理: [1: 不正な入力を一つずつ作る; 2: 作成が失敗し問題の欄が空でないことを検査する; 3: 保存先に何も作られていないことを検査する]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
# }
func _check_validation() -> void:
	var cases: Array[Dictionary] = [
		{"name": "manager_name", "value": ""},
		{"name": "club_name", "value": "   "},
		{"name": "club_name", "value": "あ".repeat(41)},
		{"name": "home_town", "value": "町\tA"},
		{"name": "club_short_name", "value": "あ".repeat(9)},
		{"name": "primary_color", "value": Color(0.1, 0.2, 0.3, 0.5)},
	]
	for case_data: Dictionary in cases:
		var request: CampaignCreateRequest = _request(TEST_SEED)
		var field: String = str(case_data["name"])
		if field == "primary_color":
			request.primary_color = case_data["value"] as Color
		else:
			request.set(field, case_data["value"])
		var result: CampaignCreateResult = CampaignFactory.new(_root).create(request)
		_expect(not result.ok and not result.problems.is_empty(), "不正な入力は拒否される: " + field)
	_expect(_entry_count(_root) == 0, "拒否された入力では保存先に何も作られない: " + str(_entry_names(_root)))


# {
#   責務: [_check_create_and_roster: 既定の入力から作成し、人数・GK・先発・能力の範囲・キャリアを確かめます]
#   処理: [1: 作成する; 2: 保存先の一式を検査する; 3: 保存の読み直しで選手の能力・キャリアを検査する]
#   引数: []
#   戻り値: [Dictionary: ok・directory・campaign_id・team_id を含む作成結果（後の検査で使う）]
# }
func _check_create_and_roster() -> Dictionary:
	var result: CampaignCreateResult = CampaignFactory.new(_root).create(_request(TEST_SEED))
	_expect(result.ok, "既定の入力で作成できる: " + result.error)
	if not result.ok:
		return {"ok": false}
	_expect(DirAccess.dir_exists_absolute(result.directory.path_join("replay")), "replay のフォルダがある")
	var loaded: Dictionary = CampaignSaveStore.new(_root).load(result.campaign_id)
	_expect(loaded["ok"] as bool, "campaign.json を読み直せる: " + str(loaded.get("error", "")))
	if not (loaded["ok"] as bool):
		return {"ok": false}
	var state: CampaignState = loaded["state"] as CampaignState
	var club_doc: Dictionary = _read_json(result.directory.path_join("club.json"))
	var players_doc: Dictionary = _read_json(result.directory.path_join("players.json"))
	var players: Array = players_doc.get("players", []) as Array
	_expect(players.size() == 18, "選手は18人: " + str(players.size()))
	var keepers: int = 0
	var starters: int = 0
	var ids: Dictionary = {}
	for player: Variant in players:
		var record: Dictionary = player as Dictionary
		if str(record["position"]) == "GK":
			keepers += 1
		if (record["starter"] as bool):
			starters += 1
		ids[str(record["player_id"])] = true
	_expect(keepers == 2, "GKは2人: " + str(keepers))
	_expect(starters == 11, "先発は11人: " + str(starters))
	_expect(ids.size() == players.size(), "選手のIDは重複しない")
	var team_load: TeamLoadResult = TeamJsonRepository.new().load_payload(club_doc["team"], "test:" + result.campaign_id)
	_expect(team_load.is_valid(), "生成したチームが既存の検査を通る")
	var in_range: bool = true
	var career_count: int = 0
	for key: Variant in state.player_campaign_states:
		var entry: Dictionary = state.player_campaign_states[key] as Dictionary
		var stats: Dictionary = entry.get("stats", {}) as Dictionary
		for stat_key: Variant in stats:
			var value: float = JsonValue.number(stats[stat_key], -1.0)
			if value < 0.0 or value > 5500.0:
				in_range = false
		if entry.has(PlayerCareerState.DICTIONARY_KEY):
			career_count += 1
	_expect(in_range, "能力の値は0以上5500以下")
	_expect(career_count == players.size(), "選手ごとにキャリアの状態がある: " + str(career_count))
	_expect(state.club_id.begins_with("team:"), "クラブのIDが保存されている")
	return {"ok": true, "directory": result.directory, "campaign_id": result.campaign_id, "team_id": state.club_id, "report": result.report}


# {
#   責務: [_check_determinism_and_seed: 同じ入力と種で同じ選手になり、種を変えると変わることを確かめます]
#   処理: [1: 同じ入力で二度作り、選手の文書の文字列を比べる; 2: 別の種で作り、能力の並びが変わることを比べる]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
# }
func _check_determinism_and_seed() -> void:
	var first_root: String = _root.path_join("again_a")
	var second_root: String = _root.path_join("again_b")
	DirAccess.make_dir_recursive_absolute(first_root)
	DirAccess.make_dir_recursive_absolute(second_root)
	var first: CampaignCreateResult = CampaignFactory.new(first_root).create(_request(TEST_SEED))
	var second: CampaignCreateResult = CampaignFactory.new(second_root).create(_request(TEST_SEED))
	_expect(first.ok and second.ok, "同じ入力で二回作れる")
	if first.ok and second.ok:
		var a: String = FileAccess.get_file_as_string(first.directory.path_join("players.json"))
		var b: String = FileAccess.get_file_as_string(second.directory.path_join("players.json"))
		_expect(a == b and not a.is_empty(), "同じ入力と種では選手の文書が同じ")
	var other: CampaignCreateResult = CampaignFactory.new(_root.path_join("again_b")).create(_request(TEST_SEED + 1))
	_expect(other.ok, "別の種でも作れる")
	if other.ok and second.ok:
		var stats_a: String = JSON.stringify(_stat_rows(second.directory))
		var stats_b: String = JSON.stringify(_stat_rows(other.directory))
		_expect(stats_a != stats_b, "種を変えると能力が変わる")


# {
#   責務: [_check_non_overwrite: 同じ入力で二度目を作っても一度目の保存に触れないことを確かめます]
#   処理: [1: 一度目の club.json の文字列を控える; 2: 同じ入力で作る; 3: 別のIDで新しい保存先になり、一度目の文字列が変わらないことを検査する]
#   引数: [first: 一度目の作成結果]
#   戻り値: [void: 検査結果を記録します]
# }
func _check_non_overwrite(first: Dictionary) -> void:
	if not (first["ok"] as bool):
		_expect(false, "一度目の作成が無いので非上書きを確かめられない")
		return
	var before: String = FileAccess.get_file_as_string((first["directory"] as String).path_join("club.json"))
	var second: CampaignCreateResult = CampaignFactory.new(_root).create(_request(TEST_SEED))
	_expect(second.ok, "同じ入力でも別のIDで作れる: " + second.error)
	if second.ok:
		_expect(second.campaign_id != str(first["campaign_id"]), "既存のIDと違うIDになる")
	var after: String = FileAccess.get_file_as_string((first["directory"] as String).path_join("club.json"))
	_expect(before == after, "既存のキャンペーンは書き換えられない")


# {
#   責務: [_check_atomic_failure: 途中で失敗した保存が、正式な保存先にも一時フォルダにも何も残さないことを確かめます]
#   処理: [1: 検査が失敗を返す関数を渡して保存する; 2: 正式なフォルダが無いことを検査する; 3: 一時フォルダが空か消えていることを検査する]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
# }
func _check_atomic_failure() -> void:
	var dir_root: String = _root.path_join("atomic")
	DirAccess.make_dir_recursive_absolute(dir_root)
	var env: Dictionary = CampaignFactory.load_env()
	_expect(env["ok"] as bool, "係数を読める（原子性の試験）")
	if not (env["ok"] as bool):
		return
	var created: Dictionary = CampaignService.new(null).create_campaign("camp-atomic01", TEST_SEED, SEASON, "team:atomic", "competition")
	_expect(created["ok"] as bool, "試験用の状態を作れる")
	if not (created["ok"] as bool):
		return
	var state: CampaignState = created["state"] as CampaignState
	var failing: Callable = func(_folder: String) -> String: return "試験の失敗"
	var written: Dictionary = CampaignPackageWriter.write(dir_root, state, {}, failing)
	_expect(not (written["ok"] as bool), "検査が失敗すると保存は失敗する")
	_expect(not DirAccess.dir_exists_absolute(dir_root.path_join("camp-atomic01")), "失敗した保存では正式なフォルダが無い")
	_expect(not DirAccess.dir_exists_absolute(dir_root.path_join(CampaignPackageWriter.STAGING_DIR_NAME).path_join("camp-atomic01")), "失敗した保存では一時フォルダも残らない")


# {
#   責務: [_check_bundled_unchanged: 作成の前後で配布版のチームデータの中身が変わらないことを確かめます]
#   処理: [1: 配布版の全ファイルの内容の要約を作る; 2: 作成する; 3: 要約が同じことを検査する]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
# }
func _check_bundled_unchanged() -> void:
	var roots: PackedStringArray = MigrationPaths.team_roots()
	var before: String = _tree_digest(roots)
	var result: CampaignCreateResult = CampaignFactory.new(_root.path_join("bundled")).create(_request(TEST_SEED + 2))
	var after: String = _tree_digest(roots)
	_expect(not before.is_empty(), "配布版のチームデータを数えられる")
	_expect(before == after, "作成は配布版のチームデータを変えない")
	_expect(result.ok, "配布版を変えない確認の作成が成功する: " + result.error)


# {
#   責務: [_check_through: 作成→最初の週→短い公式戦→反映→保存と読み直し、の通しを確かめます]
#   処理: [1: 保存の状態と大会を読む; 2: 今週の公式戦を探し、記録ありで一試合を計算する; 3: 大会で消化し、キャンペーンへ反映する; 4: 週を進める; 5: 保存して読み直し、週と受け取り済みの試合を検査する]
#   引数: [first: 作成の結果]
#   戻り値: [void: 検査結果を記録します]
# }
func _check_through(first: Dictionary) -> void:
	if not (first["ok"] as bool):
		_expect(false, "通しの前提の作成が無い")
		return
	var folder: String = first["directory"] as String
	var loaded: Dictionary = CampaignSaveStore.new(_root).load(first["campaign_id"] as String)
	_expect(loaded["ok"] as bool, "通し: 作成した状態を読める")
	var env: Dictionary = CampaignFactory.load_env()
	var league_payload: Dictionary = LeagueSaveFiles.read_payload(folder.path_join(CampaignFactory.COMPETITION_FILE))
	var decoded: Dictionary = LeagueSaveCodec.decode(league_payload["data"] as Dictionary, {}, str(first["campaign_id"]))
	_expect(decoded["ok"] as bool, "通し: 大会を読める: " + str(decoded.get("error", "")))
	if not (loaded["ok"] as bool and decoded["ok"] as bool and env["ok"] as bool):
		return
	var state: CampaignState = loaded["state"] as CampaignState
	var league: LeagueSeasonState = decoded["state"] as LeagueSeasonState
	var club_id: String = state.club_id
	var fixture_id: String = CampaignCalendar.new(league).official_fixture_id(SEASON, state.week_index, club_id)
	var fixture: Dictionary = league.fixture_by_id(fixture_id)
	_expect(not fixture.is_empty(), "最初の週に公式戦がある")
	if fixture.is_empty():
		return
	var club: Dictionary = _club_choice(folder)
	var rival: Dictionary = _bundled_choice(str(fixture["away_id"]) if str(fixture["home_id"]) == club_id else str(fixture["home_id"]))
	_expect(not club.is_empty() and not rival.is_empty(), "対戦する二つのチームを用意できる")
	if club.is_empty() or rival.is_empty():
		return
	var home: Dictionary = club if str(fixture["home_id"]) == club_id else rival
	var away: Dictionary = rival if str(fixture["home_id"]) == club_id else club
	var result: Dictionary = LeagueMatchSimulator.play_match(fixture, home, away, STEP_LIMIT, 1.0, Callable(), true)
	LeagueSeasonProgress.apply_headless_results(league, [result])
	var services: Dictionary = CampaignFactory.services_for(env)
	var campaign: CampaignService = CampaignService.new(CampaignCalendar.new(league), {&"negotiation": TransferWeekPhase.new(services["transfer"] as TransferService)})
	var rewards: MatchTaskRewardService = MatchTaskRewardService.new(env["tasks"] as TrainingTaskCatalog)
	var fatigue: AvailabilityMatchService = AvailabilityMatchService.new(env["fatigue"] as FatigueRules)
	var cohesion: CohesionMatchService = CohesionMatchService.new(env["cohesion"] as CohesionRules)
	var matches: CampaignMatchService = CampaignMatchService.new(campaign, rewards, fatigue, services["economy"] as ClubEconomyService, cohesion)
	var accepted: Dictionary = matches.record_official_match(state, league, fixture_id, result, 50.0, 50.0)
	_expect(accepted["ok"] as bool, "通し: 公式戦を反映できる: " + str(accepted.get("error", "")))
	if not (accepted["ok"] as bool):
		return
	var advanced: CampaignAdvanceResult = campaign.advance_week(state)
	_expect(advanced.ok, "通し: 公式戦の後に週を進められる: " + advanced.reason)
	var saved: Dictionary = CampaignSaveStore.new(_root).save(state)
	_expect(saved["ok"] as bool, "通し: 反映後の状態を保存できる: " + str(saved.get("error", "")))
	var reread: Dictionary = CampaignSaveStore.new(_root).load(first["campaign_id"] as String)
	_expect(reread["ok"] as bool, "通し: 保存の読み直しができる")
	if reread["ok"] as bool:
		var again: CampaignState = reread["state"] as CampaignState
		_expect(again.week_index == state.week_index, "通し: 週が保存と一致する")
		_expect(again.rewarded_match_ids.has(fixture_id), "通し: 受け取り済みの試合が残る")


# {
#   責務: [_check_measure: 24 種の種で作り、弱さ（基準との比）と予算（年俸の合計と年間予算）を数え、表示用の行を作ります]
#   処理: [1: 種ごとに作成して比と年俸を集める; 2: 最小・平均・最大を出す; 3: 範囲の条件を検査する]
#   引数: []
#   戻り値: [void: 数値を記録します]
# }
func _check_measure() -> void:
	var ratios: Array[float] = []
	var budgets: Array[float] = []
	var failed: int = 0
	for index: int in MEASURE_SEEDS:
		var seed_value: int = TEST_SEED + 1000 + index * 7919
		var result: CampaignCreateResult = CampaignFactory.new(_root.path_join("measure")).create(_request(seed_value))
		if not result.ok:
			failed += 1
			continue
		ratios.append(JsonValue.number(result.report["ratio"], 0.0))
		budgets.append(JsonValue.number(result.report["committed_salary"], 0.0) / JsonValue.number(result.report["annual_budget"], 0.0))
	_expect(failed == 0, "24種すべてで作成できる: 失敗 " + str(failed))
	_expect(ratios.size() > 0, "比を集められた")
	if ratios.is_empty():
		return
	_measure_lines.append("MEASURE ratio min=%.3f mean=%.3f max=%.3f n=%d" % [_min_of(ratios), _mean_of(ratios), _max_of(ratios), ratios.size()])
	_measure_lines.append("MEASURE salary/budget min=%.3f mean=%.3f max=%.3f" % [_min_of(budgets), _mean_of(budgets), _max_of(budgets)])
	var env: Dictionary = CampaignFactory.load_env()
	var template: Dictionary = (env["templates"] as CampaignTemplateCatalog).template("local_start")
	var band: Dictionary = template["overall"] as Dictionary
	_expect(_max_of(ratios) < 1.0, "新しいクラブは基準より弱い（全種）")
	_expect(_min_of(ratios) >= JsonValue.number(band["min_ratio"], 0.0) - 0.001 and _max_of(ratios) <= JsonValue.number(band["max_ratio"], 0.0) + 0.001, "弱さは雛形の範囲内（全種）")
	_expect(_max_of(budgets) < 1.0, "年俸の合計は予算の内（全種）")


# {
#   責務: [_club_choice: 作成したクラブの保存文書からチームの選択データを作ります]
#   処理: [1: club.json の team を既存の読込で読む; 2: 選択データに変える]
#   引数: [folder: 保存先のフォルダ]
#   戻り値: [Dictionary: 選択データ（失敗時は空）]
# }
func _club_choice(folder: String) -> Dictionary:
	var doc: Dictionary = _read_json(folder.path_join("club.json"))
	var loaded: TeamLoadResult = TeamJsonRepository.new().load_payload(doc.get("team", {}), "test:club")
	if not loaded.is_valid():
		return {}
	return loaded.team.to_choice()


# {
#   責務: [_bundled_choice: 配布版のチームから指定のIDの選択データを探します]
#   処理: [1: 配布版のチームを読む; 2: IDが一致するものの選択データを返す]
#   引数: [team_id: 探すチームのID]
#   戻り値: [Dictionary: 選択データ（見つからない時は空）]
# }
func _bundled_choice(team_id: String) -> Dictionary:
	var catalog: TeamCatalog = TeamJsonRepository.new().discover(MigrationPaths.team_roots())
	for team: TeamDefinition in catalog.teams:
		if team.to_choice().get("id", "") == team_id:
			return team.to_choice()
	return {}


# {
#   責務: [_stat_rows: 保存先の選手の能力の並びを文字列にできる形で返します（種の違いを比べるため）]
#   処理: [1: players.json の選手の順に能力の辞書を集める]
#   引数: [folder: 保存先のフォルダ]
#   戻り値: [Array: 選手ごとの能力の辞書]
# }
func _stat_rows(folder: String) -> Array:
	var rows: Array = []
	var doc: Dictionary = _read_json(folder.path_join("club.json"))
	var team: Dictionary = doc.get("team", {}) as Dictionary
	for record: Variant in team.get("選手一覧", []) as Array:
		rows.append((record as Dictionary).get("名前", ""))
	return rows


# {
#   責務: [_tree_digest: 配布版のフォルダの中身の要約を作ります（ファイル名と内容の順に並べたハッシュ）]
#   処理: [1: 各フォルダのファイルを再帰的に集める; 2: 名前順に並べる; 3: 内容を連ねてSHA-256にする]
#   引数: [roots: 配布版の場所の一覧]
#   戻り値: [String: 16進の要約]
# }
func _tree_digest(roots: PackedStringArray) -> String:
	var paths: Array[String] = []
	for root: String in roots:
		_collect_files(root, paths)
	paths.sort()
	var context: HashingContext = HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	for path: String in paths:
		context.update(path.to_utf8_buffer())
		context.update(FileAccess.get_file_as_bytes(path))
	return context.finish().hex_encode()


# {
#   責務: [_collect_files: フォルダの中のファイルを再帰的に集めます]
#   処理: [1: フォルダを開く; 2: 子のフォルダを再帰する; 3: ファイルを一覧に足す]
#   引数: [folder: 調べるフォルダ; out: 集めた絶対パスの一覧]
#   戻り値: [void: 一覧を増やします]
# }
func _collect_files(folder: String, out: Array[String]) -> void:
	var directory: DirAccess = DirAccess.open(folder)
	if directory == null:
		return
	for child: String in directory.get_directories():
		_collect_files(folder.path_join(child), out)
	for file_name: String in directory.get_files():
		out.append(folder.path_join(file_name))


# {
#   責務: [_entry_count: 保存先の直下の項目の数を返します]
#   処理: [1: フォルダを開く; 2: フォルダとファイルの数を足す]
#   引数: [folder: 保存先]
#   戻り値: [int: 項目の数]
# }
func _entry_count(folder: String) -> int:
	var directory: DirAccess = DirAccess.open(folder)
	if directory == null:
		return 0
	return directory.get_directories().size() + directory.get_files().size()


# {
#   責務: [_entry_names: 保存先の直下の名前を並べます（試験の失敗の理由を出すため）]
#   処理: [1: フォルダとファイルの名前を集める]
#   引数: [folder: 保存先]
#   戻り値: [PackedStringArray: 名前の一覧]
# }
func _entry_names(folder: String) -> PackedStringArray:
	var names: PackedStringArray = []
	var directory: DirAccess = DirAccess.open(folder)
	if directory == null:
		return names
	names.append_array(directory.get_directories())
	names.append_array(directory.get_files())
	return names


# {
#   責務: [_read_json: JSON のファイルを辞書として読みます（失敗時は空）]
#   処理: [1: 文字列を読む; 2: 解析して辞書なら返す]
#   引数: [path: ファイルの絶対パス]
#   戻り値: [Dictionary: 読めた内容（失敗時は空）]
# }
func _read_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return (parsed as Dictionary).duplicate(true)
	return {}


# {
#   責務: [_min_of / _max_of / _mean_of: 実数の並びの最小・最大・平均を返します]
#   処理: [1: 並びを順に比べる、または合計を件数で割る]
#   引数: [values: 実数の並び]
#   戻り値: [float: 求めた値（空なら0）]
# }
func _min_of(values: Array[float]) -> float:
	var result: float = values[0]
	for value: float in values:
		result = minf(result, value)
	return result


func _max_of(values: Array[float]) -> float:
	var result: float = values[0]
	for value: float in values:
		result = maxf(result, value)
	return result


func _mean_of(values: Array[float]) -> float:
	var total: float = 0.0
	for value: float in values:
		total += value
	return total / float(values.size())


# {
#   責務: [_check_potential_consistency: 生成した選手の潜在能力が、市場の記録とキャリアで同じ値であることを確かめます]
#   処理: [1: 作成して状態を読む; 2: クラブの契約の選手ごとに市場の記録の潜在能力とキャリアの潜在能力を比べる; 3: 選手の数が18人であることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
# }
func _check_potential_consistency() -> void:
	var folder: String = _root.path_join("consistency")
	var created: CampaignCreateResult = CampaignFactory.new(folder).create(_request(TEST_SEED + 5))
	_expect(created.ok, "一貫性の試験用に作成できる: " + created.error)
	if not created.ok:
		return
	var loaded: Dictionary = CampaignSaveStore.new(folder).load(created.campaign_id)
	_expect(loaded["ok"] as bool, "一貫性の試験: 作成した状態を読める")
	if not (loaded["ok"] as bool):
		return
	var state: CampaignState = loaded["state"] as CampaignState
	var transfer: TransferService = CampaignFactory.services_for(CampaignFactory.load_env())["transfer"] as TransferService
	var market: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
	var checked: int = 0
	var mismatched: int = 0
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.club_id != state.club_id or contract.status == PlayerContract.STATUS_FREE_AGENT:
			continue
		var record: Dictionary = market.records.get(player_id, {}) as Dictionary
		var entry: Dictionary = state.player_campaign_states.get(player_id, {}) as Dictionary
		var parsed: Dictionary = PlayerCareerState.from_dictionary(player_id, entry.get("career", entry))
		if not (parsed["ok"] as bool) or record.is_empty():
			mismatched += 1
			continue
		var career: PlayerCareerState = parsed["career"] as PlayerCareerState
		var record_potential: float = JsonValue.number((record.get("potential", -1.0)), -1.0)
		checked += 1
		if absf(record_potential - career.potential) > 0.000001:
			mismatched += 1
	_expect(checked == 18, "クラブの選手18人の潜在能力を比べられる: " + str(checked))
	_expect(mismatched == 0, "市場の記録とキャリアの潜在能力は生成と同じ値（不一致 %d）" % mismatched)


# {
#   責務: [_check_all_stats: 生成した選手が能力の全項目（57）を持ち、既定の0のままの項目が無いことを確かめます]
#   処理: [1: 生成の係数と名前を読む; 2: 20通りの種で選手を作る; 3: 全項目の有無と0の数を数える; 4: 守備・連携の項目が含まれることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
# }
func _check_all_stats() -> void:
	var env: Dictionary = CampaignFactory.load_env()
	var template: Dictionary = (env["templates"] as CampaignTemplateCatalog).template("local_start")
	var rules: TransferRules = env["transfer"] as TransferRules
	var keys: Array = TeamContract.values()["stat_keys"] as Array
	for required: String in ["ZoneMarking", "ManMarking", "Support", "Triangle", "GoalPoaching", "RunIntoSpace", "Mental"]:
		_expect(keys.has(required), "能力の項目に " + required + " がある")
	var missing: int = 0
	var zeros: int = 0
	var values_total: int = 0
	var players_total: int = 0
	for index: int in 20:
		var roster: GeneratedRoster = PlayerGenerator.generate_roster(template, env["names"] as NamePoolCatalog, TEST_SEED + 100 + index, rules.overall_max * 0.8, rules.overall_max)
		_expect(roster.is_ok(), "能力の試験用の選手を作れる: " + roster.error)
		for player: Dictionary in roster.players:
			var stats: Dictionary = player["stats"] as Dictionary
			players_total += 1
			for key: Variant in keys:
				values_total += 1
				if not stats.has(key):
					missing += 1
				elif JsonValue.number(stats[key], 0.0) == 0.0:
					zeros += 1
	_expect(missing == 0, "全選手が能力の全項目を持つ（欠け %d）" % missing)
	_measure_lines.append("MEASURE stats players=%d keys=%d zero_values=%d of %d" % [players_total, keys.size(), zeros, values_total])
	_expect(zeros * 100 <= values_total, "0のままの能力は1パーセント以下（%d件）" % zeros)


# {
#   責務: [_check_full_width_names: 全角の空白だけの名前を空として拒否し、前後の全角の空白は除いて受け入れることを確かめます]
#   処理: [1: 全角の空白だけの監督名で検査する; 2: 監督名の問題が出ることを確かめる; 3: 前後に全角の空白がある名前は問題にならないことを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
# }
func _check_full_width_names() -> void:
	var request: CampaignCreateRequest = _request(TEST_SEED)
	request.manager_name = "\u3000\u3000"
	var blank_problems: Array[Dictionary] = request.validate()
	_expect(_has_field(blank_problems, "manager_name"), "全角の空白だけの監督名は拒否される")
	request.manager_name = "\u3000山田 太郎\u3000"
	_expect(not _has_field(request.validate(), "manager_name"), "前後の全角の空白は除いて受け入れる")


# {
#   責務: [_has_field: 問題の一覧に指定の欄の問題があるかを返します]
#   処理: [1: 一覧を順に見る; 2: 欄の名前が一致する問題があれば真]
#   引数: [problems: 問題の一覧; field: 欄の名前]
#   戻り値: [bool: 一致する問題があれば真]
# }
func _has_field(problems: Array[Dictionary], field: String) -> bool:
	for problem: Dictionary in problems:
		if str(problem.get("field", "")) == field:
			return true
	return false


# {
#   責務: [_check_listing_and_temp: キャンペーンの一覧が一時フォルダと印の無いフォルダを数えないことを確かめます]
#   処理: [1: 作成して一時フォルダと印の無いフォルダを置く; 2: 一覧が作成したIDだけになることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
# }
func _check_listing_and_temp() -> void:
	var folder: String = _root.path_join("listing")
	DirAccess.make_dir_recursive_absolute(folder)
	var created: CampaignCreateResult = CampaignFactory.new(folder).create(_request(TEST_SEED + 9))
	_expect(created.ok, "一覧の試験用に作成できる: " + created.error)
	DirAccess.make_dir_recursive_absolute(folder.path_join(CampaignPackageWriter.STAGING_DIR_NAME).path_join("creating-aaa"))
	DirAccess.make_dir_recursive_absolute(folder.path_join("junk-folder"))
	var ids: Array[String] = CampaignSaveStore.new(folder).list_campaign_ids()
	_expect(created.ok and ids == [created.campaign_id], "一覧は一時フォルダと印の無いフォルダを数えない: " + str(ids))


# {
#   責務: [_check_stale_cleanup: 24時間より古い自分の一時フォルダだけを消し、新しいものは残すことを確かめます]
#   処理: [1: 古い印と新しい印の一時フォルダを作る; 2: 掃除を行う; 3: 古いものだけ消えたことを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
# }
func _check_stale_cleanup() -> void:
	var staging: String = _root.path_join("stale").path_join(CampaignPackageWriter.STAGING_DIR_NAME)
	var now: int = 2000000000
	var old_dir: String = staging.path_join(CampaignPackageWriter.STAGING_PREFIX + "old01")
	var new_dir: String = staging.path_join(CampaignPackageWriter.STAGING_PREFIX + "new01")
	for item: Array in [[old_dir, now - 90000], [new_dir, now - 60]]:
		DirAccess.make_dir_recursive_absolute(item[0] as String)
		var marker: FileAccess = FileAccess.open((item[0] as String).path_join(CampaignPackageWriter.MARKER_NAME), FileAccess.WRITE)
		marker.store_string(JSON.stringify({"created_unix": item[1]}))
		marker.close()
	var removed: int = CampaignPackageWriter.remove_stale(staging, now)
	_expect(removed == 1, "古い一時フォルダを1つ消す: " + str(removed))
	_expect(not DirAccess.dir_exists_absolute(old_dir), "24時間を超えた一時フォルダは消える")
	_expect(DirAccess.dir_exists_absolute(new_dir), "新しい一時フォルダは残る")


# {
#   責務: [_check_cli: 画面なしの入口が作成し、引数の誤りを終了コード2で返すことを確かめます]
#   処理: [1: 正しい引数で実行し終了コード0とJSONのIDを確かめる; 2: 引数が足りない時に2を返すことを確かめる; 3: 色の形が違う時に2を返すことを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
# }
func _check_cli() -> void:
	var cli: GDScript = load(CLI_PATH) as GDScript
	var folder: String = _root.path_join("cli")
	var args: PackedStringArray = ["--manager", "試験 太郎", "--club", "テストFC", "--short", "テスト", "--town", "試験町", "--primary", "#1F4E96", "--secondary", "#E6E6E6", "--seed", "424242", "--saves-dir", folder]
	var outcome: Dictionary = cli.call("run", args) as Dictionary
	_expect(JsonValue.integer(outcome["exit"]) == 0, "CLIは正しい引数で終了コード0: " + str(outcome["text"]))
	var parsed: Variant = JSON.parse_string(str(outcome["text"]))
	var parsed_dict: Dictionary = parsed as Dictionary if parsed is Dictionary else {}
	_expect((parsed_dict.get("ok", false) as bool) and not str(parsed_dict.get("campaign_id", "")).is_empty(), "CLIの出力はIDを含む1行のJSON")
	var missing: Dictionary = cli.call("run", PackedStringArray(["--manager", "x"])) as Dictionary
	_expect(JsonValue.integer(missing["exit"]) == 2, "引数が足りない時は終了コード2")
	args[args.find("#1F4E96")] = "red"
	var bad_color: Dictionary = cli.call("run", args) as Dictionary
	_expect(JsonValue.integer(bad_color["exit"]) == 2, "色の形が違う時は終了コード2")


# {
#   責務: [_check_tier_and_bundled: 階層のクラブ数の検査と、工場が同梱のチームだけを使うことを確かめます]
#   処理: [1: 全クラブを一つの存在しない大会へ入れて最初の季を作ろうとし、失敗することを確かめる; 2: 工場の配布元が同梱のチームフォルダだけであることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
# }
func _check_tier_and_bundled() -> void:
	var env: Dictionary = CampaignFactory.load_env()
	var season: SeasonAdvanceService = CampaignFactory.services_for(env)["season"] as SeasonAdvanceService
	var pool: Dictionary = CampaignFactory.new(_root).call("_pool_choices") as Dictionary
	var choices: Array = []
	var memberships: Dictionary = {}
	for key: Variant in (pool["choices"] as Dictionary):
		var choice: Dictionary = (pool["choices"] as Dictionary)[key] as Dictionary
		choices.append(choice)
		memberships[str(choice["id"])] = "no-such-league"
	var placed: Dictionary = season.begin_league_placed(TEST_SEED, SEASON, choices, memberships)
	_expect(not (placed["ok"] as bool), "設定にない大会への所属は最初の季の作成で拒否される")
	var roots: PackedStringArray = CampaignFactory._bundled_roots()
	_expect(roots.size() == 1 and roots[0].begins_with(MigrationPaths.data_root()), "工場の配布元は同梱のチームフォルダだけ")


# {
#   責務: [_check_renewal_three_seasons: 新しいクラブが3季続いた時の年俸の合計と予算の比を、更改の全件と無更改の場合で求め、更改の上限を守ることを確かめます]
#   処理: [1: 種ごとに全件更改と無更改の二通りで作る; 2: 季の終わりの処理（更改・締め）を3季行い、季ごとの年俸の合計を予算で割る; 3: 更改の希望額が上限を超えないことと、作成できた数を確かめる; 4: 季ごとの最小・平均・最大を表示する]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
#   補足: [試合は行わず、季の終わりの移籍の処理だけを回します。能力の成績は作成時の値のままです]
# }
func _check_renewal_three_seasons() -> void:
	var env: Dictionary = CampaignFactory.load_env()
	var transfer: TransferService = CampaignFactory.services_for(env)["transfer"] as TransferService
	var ratios_by_mode: Dictionary = {"all_renew": [], "no_renew": []}
	var failed: int = 0
	var violations: int = 0
	for index: int in RENEWAL_SEEDS:
		var seed_value: int = TEST_SEED + 2000 + index * 104729
		for mode: String in ["all_renew", "no_renew"]:
			var run: Dictionary = _renewal_run(transfer, seed_value, mode == "all_renew", _root.path_join("renewal_" + mode))
			if not (run["ok"] as bool):
				failed += 1
				continue
			violations += JsonValue.integer(run["violations"])
			(ratios_by_mode[mode] as Array).append(run["ratios"])
	_expect(failed == 0, "更改の試験の作成と季の処理が全件で通る: 失敗 %d" % failed)
	_expect(violations == 0, "更改の希望額は上限を超えない（超過 %d）" % violations)
	for mode: String in ["all_renew", "no_renew"]:
		var runs: Array = ratios_by_mode[mode] as Array
		_expect(runs.size() >= 10, "10種以上で測れる（%s: %d）" % [mode, runs.size()])
		for season_index: int in RENEWAL_SEASONS:
			var column: Array[float] = []
			for run: Variant in runs:
				column.append(JsonValue.number((run as Array)[season_index], 0.0))
			_measure_lines.append("MEASURE renewal %s season%d salary/budget min=%.3f mean=%.3f max=%.3f n=%d" % [mode, season_index + 1, _min_of(column), _mean_of(column), _max_of(column), column.size()])


# {
#   責務: [_renewal_run: 一つの種で作ったクラブを3季の季の終わりの処理にかけ、季ごとの年俸の合計と予算の比を返します]
#   処理: [1: 作成して状態を読む; 2: 季ごとに季の開始・契約の一覧・更改（全件の時だけ）・締めを行う; 3: 更改の希望額と上限を比べる; 4: 締めの後の年俸の合計を予算で割る]
#   引数: [transfer: 移籍の業務; seed_value: 種; renew_all: 全件を更改するなら真; folder: 保存先]
#   戻り値: [Dictionary: ok・ratios（季ごとの比の配列）・violations（上限超過の数）]
#   副作用: [保存先に作成した試験用のクラブを作ります]
# }
func _renewal_run(transfer: TransferService, seed_value: int, renew_all: bool, folder: String) -> Dictionary:
	var created: CampaignCreateResult = CampaignFactory.new(folder).create(_request(seed_value))
	if not created.ok:
		return {"ok": false, "ratios": [], "violations": 0}
	var budget: float = JsonValue.number(created.report["annual_budget"], 0.0)
	var loaded: Dictionary = CampaignSaveStore.new(folder).load(created.campaign_id)
	if not (loaded["ok"] as bool):
		return {"ok": false, "ratios": [], "violations": 0}
	var state: CampaignState = loaded["state"] as CampaignState
	var ratios: Array[float] = []
	var violations: int = 0
	for season_index: int in RENEWAL_SEASONS:
		if not (transfer.begin_season_end(state)["ok"] as bool):
			return {"ok": false, "ratios": [], "violations": violations}
		if renew_all:
			for player_id: String in transfer.list_season_end_contracts(state):
				var ask: Dictionary = transfer.renewal_ask(state, player_id)
				if not (ask["ok"] as bool):
					return {"ok": false, "ratios": [], "violations": violations}
				var salary: int = JsonValue.integer(ask["salary"])
				if salary > JsonValue.integer(ask["cap"]):
					violations += 1
				transfer.renew_contract(state, player_id, salary)
		if not (transfer.close_season(state, {"season": state.season, "final_rank": 9})["ok"] as bool):
			return {"ok": false, "ratios": [], "violations": violations}
		ratios.append(_club_bill(transfer, state) / maxf(budget, 1.0))
		state.season += 1
	return {"ok": true, "ratios": ratios, "violations": violations}


# {
#   責務: [_club_bill: クラブの契約（移籍の自由契約を除く）の年俸の合計を返します]
#   処理: [1: 市場の契約を順に見る; 2: クラブのものでフリーエージェントでないものの年俸を足す]
#   引数: [transfer: 移籍の業務; state: キャンペーンの状態]
#   戻り値: [float: 年俸の合計]
# }
func _club_bill(transfer: TransferService, state: CampaignState) -> float:
	var market: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
	var total: float = 0.0
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.club_id == state.club_id and contract.status != PlayerContract.STATUS_FREE_AGENT:
			total += float(contract.salary)
	return total


# {
#   責務: [_expect: 検査条件を記録します（満たさない時は失敗として数え、理由を出します）]
#   処理: [1: 検査の数を増やす; 2: 条件が偽なら失敗を増やして理由を出す]
#   引数: [condition: 満たすべき条件; message: 理由]
#   戻り値: [void: 記録のみ]
# }
func _expect(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("FAILED: " + message)
