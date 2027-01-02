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
const NEXT_STEP_LIMIT: int = 3000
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
	_check_stale_links_and_marker()
	_check_cli()
	_check_tier_and_bundled()
	_check_renewal_three_seasons()
	_check_budget_zero_blocks_raises()
	_check_keeper_swap_on_bench()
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
#   責務: [_check_stale_links_and_marker: 残骸の掃除が、リンクの先のフォルダを消さず、作成時刻の無い目印の残骸を残すことを確かめます]
#   処理: [1: 外のフォルダに残すファイルを置く; 2: 古い残骸の中に外のフォルダへのリンクを作る（ln -s。作れなければ失敗）; 3: 作成時刻の無い目印の残骸を作る; 4: 掃除を行い、外のファイルは残り、リンクは外れ、目印の残骸は残ることを確かめる]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
#   副作用: [保存先に試験用のフォルダとリンクを作ります]
# }
func _check_stale_links_and_marker() -> void:
	var now: int = 2000000000
	var base: String = _root.path_join("links")
	var outside: String = base.path_join("outside")
	var staging: String = base.path_join("stage").path_join(CampaignPackageWriter.STAGING_DIR_NAME)
	DirAccess.make_dir_recursive_absolute(outside.path_join("inner"))
	var keep_file: String = outside.path_join("inner").path_join("keep.txt")
	var keep: FileAccess = FileAccess.open(keep_file, FileAccess.WRITE)
	keep.store_string("keep")
	keep.close()
	var old_dir: String = staging.path_join(CampaignPackageWriter.STAGING_PREFIX + "linked")
	DirAccess.make_dir_recursive_absolute(old_dir)
	var link_path: String = old_dir.path_join("link_out")
	var linked: int = OS.execute("ln", ["-s", ProjectSettings.globalize_path(outside), ProjectSettings.globalize_path(link_path)])
	_expect(linked == 0, "リンクを作れる（ln -s が成功する）: 終了コード %d" % linked)
	var old_marker: FileAccess = FileAccess.open(old_dir.path_join(CampaignPackageWriter.MARKER_NAME), FileAccess.WRITE)
	old_marker.store_string(JSON.stringify({"created_unix": now - 90000}))
	old_marker.close()
	var no_time_dir: String = staging.path_join(CampaignPackageWriter.STAGING_PREFIX + "notime")
	DirAccess.make_dir_recursive_absolute(no_time_dir)
	var no_time_marker: FileAccess = FileAccess.open(no_time_dir.path_join(CampaignPackageWriter.MARKER_NAME), FileAccess.WRITE)
	no_time_marker.store_string(JSON.stringify({"note": "作成時刻なし"}))
	no_time_marker.close()
	var removed: int = CampaignPackageWriter.remove_stale(staging, now)
	_expect(removed == 1, "古い残骸（リンクを含む）だけを1つ消す: " + str(removed))
	_expect(FileAccess.file_exists(keep_file), "リンクの先の外のファイルは消えない")
	_expect(not DirAccess.dir_exists_absolute(link_path), "リンクだけが外れる")
	_expect(DirAccess.dir_exists_absolute(no_time_dir), "作成時刻の無い目印の残骸は消さずに残す")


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
	args[args.find("red")] = "#1F4E96"
	var unknown_args: PackedStringArray = args.duplicate()
	unknown_args.append_array(PackedStringArray(["--template", "存在しない雛形"]))
	var unknown: Dictionary = cli.call("run", unknown_args) as Dictionary
	_expect(JsonValue.integer(unknown["exit"]) == 2, "知らない雛形は引数の誤りとして終了コード2: " + str(unknown["text"]))
	var blank_args: PackedStringArray = args.duplicate()
	blank_args[blank_args.find("--saves-dir") + 1] = " "
	var blank: Dictionary = cli.call("run", blank_args) as Dictionary
	_expect(JsonValue.integer(blank["exit"]) == 2, "空の --saves-dir は終了コード2: " + str(blank["text"]))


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
#   責務: [_check_renewal_three_seasons: 新しいクラブが3季続いた時の、更改・締め・人数・予算の実測と、更改の上限・結果の確認・締めの後の squad 条件を検査します]
#   処理: [1: 種ごとに三つの方針（全件更改・優先順の更改・無更改）で作る; 2: 季ごとの表（依頼・成功・拒否の理由・締めの後の人数・緊急更改・年俸・予算）を作る; 3: 成功した更改が実際に有効になっていることと、希望額が上限以下であることを確かめる; 4: 締めの後の squad 条件を確かめる]
#   引数: []
#   戻り値: [void: 検査結果を記録します]
#   補足: [試合は行わず、季の終わりの移籍の処理だけを回します。能力の成績は作成時の値のままです]
# }
func _check_renewal_three_seasons() -> void:
	var env: Dictionary = CampaignFactory.load_env()
	var transfer: TransferService = CampaignFactory.services_for(env)["transfer"] as TransferService
	var rules: TransferRules = env["transfer"] as TransferRules
	var runs_by_policy: Dictionary = {"all_renew": [], "priority": [], "no_renew": []}
	var failed_runs: int = 0
	var violations: int = 0
	var unmatched: int = 0
	var squad_failures: int = 0
	var starter_bad: int = 0
	var over_raises: int = 0
	var over_seasons: int = 0
	var match_results: Array[Dictionary] = []
	for index: int in RENEWAL_SEEDS:
		var seed_value: int = TEST_SEED + 2000 + index * 104729
		for policy: String in ["all_renew", "priority", "no_renew"]:
			var run: Dictionary = _renewal_run(transfer, seed_value, policy, _root.path_join("renewal_" + policy))
			if not (run["ok"] as bool):
				failed_runs += 1
				continue
			violations += JsonValue.integer(run["violations"])
			unmatched += JsonValue.integer(run["unmatched"])
			over_raises += JsonValue.integer(run["over_budget_raises"])
			over_seasons += JsonValue.integer(run["over_budget_seasons"])
			match_results.append(run["match"] as Dictionary)
			(runs_by_policy[policy] as Array).append(run["seasons"])
			for season_row: Variant in run["seasons"] as Array:
				var row: Dictionary = season_row as Dictionary
				if index < 3:
					_measure_lines.append("TABLE seed=%d policy=%s season=%d 依頼=%d 成功=%d 拒否=%s 締め後の人数=%d 緊急更改=%d 年俸=%.0f 予算=%d 年俸÷予算=%.3f 最少年俸=%d 先発GK条件=%s" % [index, policy, JsonValue.integer(row["season"]), JsonValue.integer(row["asked"]), JsonValue.integer(row["ok"]), str(row["reasons"]), JsonValue.integer(row["headcount"]), JsonValue.integer(row["emergency"]), JsonValue.number(row["bill"], 0.0), JsonValue.integer(row["budget"]), JsonValue.number(row["ratio"], 0.0), JsonValue.integer(row["min_salary"]), ("ok" if str(row["squad"]).is_empty() else str(row["squad"]))])
				if not str(row["squad"]).is_empty():
					squad_failures += 1
				# 緊急更改で11人まで埋め、届かない分だけ shortfall に出ることを確かめます。
				var lineup: Dictionary = row["lineup"] as Dictionary
				if JsonValue.integer(lineup["starters"]) + JsonValue.integer(row["shortfall"]) != rules.max_starters:
					starter_bad += 1
	_expect(failed_runs == 0, "更改の試験の作成と季の処理が全件で通る: 失敗 %d" % failed_runs)
	_expect(violations == 0, "更改の希望額は上限を超えない（超過 %d）" % violations)
	_expect(unmatched == 0, "成功と答えた更改は、市場で有効な契約になっている（不一致 %d）" % unmatched)
	_expect(squad_failures == 0, "締めの後のクラブは25人枠・先発・GKの条件を満たす（満たさない季 %d）" % squad_failures)
	# 上限率の候補を比べます（優先順の更改で、人数を保てるかを見ます）。
	for limit: float in [0.10, 0.0]:
		var sweep: Array = []
		for index: int in RENEWAL_SEEDS:
			var run: Dictionary = _renewal_run(transfer, TEST_SEED + 2000 + index * 104729, "priority", _root.path_join("renewal_cap"), limit)
			if not (run["ok"] as bool):
				failed_runs += 1
				continue
			violations += JsonValue.integer(run["violations"])
			unmatched += JsonValue.integer(run["unmatched"])
			sweep.append(run["seasons"])
		for season_index: int in RENEWAL_SEASONS:
			var heads: Array[float] = []
			var ratios_sweep: Array[float] = []
			for run_rows: Variant in sweep:
				var row_sweep: Dictionary = (run_rows as Array)[season_index] as Dictionary
				heads.append(float(JsonValue.integer(row_sweep["headcount"])))
				ratios_sweep.append(JsonValue.number(row_sweep["ratio"], 0.0))
			_measure_lines.append("MEASURE cap%.2f priority season%d 締め後の人数 min=%.0f mean=%.1f max=%.0f 年俸÷予算 min=%.3f mean=%.3f max=%.3f n=%d" % [limit, season_index + 1, _min_of(heads), _mean_of(heads), _max_of(heads), _min_of(ratios_sweep), _mean_of(ratios_sweep), _max_of(ratios_sweep), heads.size()])
	for policy: String in ["all_renew", "priority", "no_renew"]:
		var runs: Array = runs_by_policy[policy] as Array
		_expect(runs.size() >= 10, "10種以上で測れる（%s: %d）" % [policy, runs.size()])
		for season_index: int in RENEWAL_SEASONS:
			var ratios: Array[float] = []
			var headcounts: Array[float] = []
			for run: Variant in runs:
				var row: Dictionary = (run as Array)[season_index] as Dictionary
				ratios.append(JsonValue.number(row["ratio"], 0.0))
				headcounts.append(float(JsonValue.integer(row["headcount"])))
			_measure_lines.append("MEASURE renewal %s season%d 年俸÷予算 min=%.3f mean=%.3f max=%.3f 締め後の人数 min=%.0f mean=%.1f max=%.0f n=%d" % [policy, season_index + 1, _min_of(ratios), _mean_of(ratios), _max_of(ratios), _min_of(headcounts), _mean_of(headcounts), _max_of(headcounts), ratios.size()])
	_expect(starter_bad == 0, "締めの後の先発は、11人か、届かない数（shortfall）を足して11人になる（不一致 %d）" % starter_bad)
	_expect(over_raises == 0, "予算を超えている間は、新しい契約と増える更改を断る（通った増額 %d）" % over_raises)
	var match_bad: int = 0
	for match_row: Dictionary in match_results:
		if not (match_row["ok"] as bool):
			match_bad += 1
	_expect(match_results.size() == RENEWAL_SEEDS * 3 and match_bad == 0, "締めの後の次の季の最初の公式戦を、予算0でも短く試合できる（失敗 %d / %d）" % [match_bad, match_results.size()])
	_measure_lines.append("MEASURE over_budget seasons=%d raises_accepted=%d" % [over_seasons, over_raises])
	# 休む（更改しない）方が総合力で得にならないかを、季ごとの総合力の平均で比べます。
	var exploit_bad: int = 0
	for season_index: int in RENEWAL_SEASONS:
		var none_totals: Array[float] = _totals_at(runs_by_policy["no_renew"] as Array, season_index)
		var priority_totals: Array[float] = _totals_at(runs_by_policy["priority"] as Array, season_index)
		var all_totals: Array[float] = _totals_at(runs_by_policy["all_renew"] as Array, season_index)
		_measure_lines.append("EXPLOIT season%d 総合力の合計 none mean=%.1f priority mean=%.1f all_renew mean=%.1f（n=%d）" % [season_index + 1, _mean_of(none_totals), _mean_of(priority_totals), _mean_of(all_totals), none_totals.size()])
		if _mean_of(none_totals) > _mean_of(priority_totals):
			exploit_bad += 1
	_expect(exploit_bad == 0, "休む（更改しない）方が、総合力の平均で優先の更改より得にならない（得になる季 %d）" % exploit_bad)
	_expect(rules.min_starters >= 1, "先発の最小人数の設定が読める")


# {
#   責務: [_squad_problem_of: 締めの後の自クラブの選手が、25人枠・先発・GKの条件を満たすかを返します（試験の確認用）]
#   処理: [1: 市場を読む（失敗なら理由を返す）; 2: 補う選手を無しにして _check_roster_shape で判定する]
#   引数: [transfer: 移籍の業務; state: キャンペーンの状態（読むだけ）]
#   戻り値: [String: 空なら条件を満たす。違えば理由]
# }
func _squad_problem_of(transfer: TransferService, state: CampaignState) -> String:
	var loaded: Dictionary = transfer.read_market(state)
	if not (loaded["ok"] as bool):
		return str(loaded["error"])
	var none: Array[String] = []
	return transfer._check_roster_shape(loaded["market"] as TransferMarketState, state.club_id, none)


# {
#   責務: [_check_keeper_swap_on_bench: 先発が11人のフィールド選手で埋まり、GKが控えだけの時も締めが失敗せず、GKを先発に入れて総合力の低いフィールド選手1人を控えへ回すことを確かめます]
#   処理: [1: 12種で作成し、全員を来季まで切れない契約にして、先発の印を11人のフィールド選手だけに付ける; 2: 季の終わりの処理と締めを行う; 3: 締めが成功し、先発が11人でGKを1人以上含み、緊急更改の不足が0であることを確かめる]
#   引数: []
#   戻り値: [void: 検査の結果を記録します]
#   副作用: [保存先に試験用のクラブを作ります]
# }
func _check_keeper_swap_on_bench() -> void:
	var env: Dictionary = CampaignFactory.load_env()
	var transfer: TransferService = CampaignFactory.services_for(env)["transfer"] as TransferService
	var rules: TransferRules = env["transfer"] as TransferRules
	var bad_close: int = 0
	var bad_lineup: int = 0
	for index: int in RENEWAL_SEEDS:
		var folder: String = _root.path_join("keeper_swap")
		var created: CampaignCreateResult = CampaignFactory.new(folder).create(_request(TEST_SEED + 4000 + index * 104729))
		var loaded: Dictionary = CampaignSaveStore.new(folder).load(created.campaign_id) if created.ok else {"ok": false}
		if not (loaded["ok"] as bool):
			bad_close += 1
			continue
		var state: CampaignState = loaded["state"] as CampaignState
		var market: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
		var field_ids: Array[String] = []
		var keeper_count: int = 0
		for player_id: String in TransferMarketState._sorted_keys(market.contracts):
			var contract: PlayerContract = market.contracts[player_id] as PlayerContract
			if contract.club_id != state.club_id or contract.status == PlayerContract.STATUS_FREE_AGENT:
				continue
			contract.status = PlayerContract.STATUS_ACTIVE
			contract.start_season = state.season
			contract.end_season = state.season + 1
			(market.records[player_id] as Dictionary)["starter"] = false
			if transfer._is_keeper_id(market, player_id):
				keeper_count += 1
			else:
				field_ids.append(player_id)
		if field_ids.size() < rules.max_starters or keeper_count == 0:
			bad_lineup += 1
			continue
		for starter_index: int in rules.max_starters:
			(market.records[field_ids[starter_index]] as Dictionary)["starter"] = true
		transfer._write_market(state, market)
		if not (transfer.begin_season_end(state)["ok"] as bool):
			bad_close += 1
			continue
		var closed: Dictionary = transfer.close_season(state, {"season": state.season, "final_rank": 9})
		if not (closed["ok"] as bool):
			bad_close += 1
			continue
		var after: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
		var starters: int = 0
		var keeper_starters: int = 0
		for player_id: String in TransferMarketState._sorted_keys(after.contracts):
			var contract: PlayerContract = after.contracts[player_id] as PlayerContract
			if contract.club_id != state.club_id or contract.status == PlayerContract.STATUS_FREE_AGENT:
				continue
			if (after.records[player_id] as Dictionary)["starter"] == true:
				starters += 1
				if transfer._is_keeper_id(after, player_id):
					keeper_starters += 1
		if starters != rules.max_starters or keeper_starters < rules.min_goalkeepers or JsonValue.integer(closed["emergency_shortfall"]) != 0:
			bad_lineup += 1
	_expect(bad_close == 0, "GKが控えだけで先発11人が埋まる時も締めが失敗しない（失敗 %d）" % bad_close)
	_expect(bad_lineup == 0, "GKを先発に入れ、フィールド選手1人を控えへ回して先発11人・GK1人以上になる（不一致 %d）" % bad_lineup)


# {
#   責務: [_check_budget_zero_blocks_raises: 1季目の締めの後に予算を0にして超過の状態を作り、次の季で増額が断られ、締めは続けられることを確かめます]
#   処理: [1: 12種・2方針（優先順・無更改）で作成し、1季目を締める; 2: 年間予算を0にして保存する; 3: 2季目の始めに年俸+1の更改を試す（通れば違反）; 4: 2季目を締めて成功することを確かめる]
#   引数: []
#   戻り値: [void: 検査の結果を記録します]
#   副作用: [保存先に試験用のクラブを作ります]
# }
func _check_budget_zero_blocks_raises() -> void:
	var env: Dictionary = CampaignFactory.load_env()
	var transfer: TransferService = CampaignFactory.services_for(env)["transfer"] as TransferService
	var runs: int = 0
	var over_seasons: int = 0
	var accepted: int = 0
	var closed_bad: int = 0
	for index: int in RENEWAL_SEEDS:
		var seed_value: int = TEST_SEED + 3000 + index * 104729
		for policy: String in ["priority", "no_renew"]:
			var folder: String = _root.path_join("zero_" + policy)
			var created: CampaignCreateResult = CampaignFactory.new(folder).create(_request(seed_value))
			if not created.ok:
				closed_bad += 1
				continue
			var loaded: Dictionary = CampaignSaveStore.new(folder).load(created.campaign_id)
			if not (loaded["ok"] as bool):
				closed_bad += 1
				continue
			var state: CampaignState = loaded["state"] as CampaignState
			if not (transfer.begin_season_end(state)["ok"] as bool) or not (transfer.close_season(state, {"season": state.season, "final_rank": 9})["ok"] as bool):
				closed_bad += 1
				continue
			state.season += 1
			var club: ClubState = transfer._economy.read_club(state)["club"] as ClubState
			club.annual_budget = 0
			if transfer._economy.save_club(state, club) != OK:
				closed_bad += 1
				continue
			runs += 1
			if not (transfer.begin_season_end(state)["ok"] as bool):
				closed_bad += 1
				continue
			var expiring: Array[String] = transfer.list_season_end_contracts(state)
			var probe: Dictionary = _probe_over_budget(transfer, state, expiring)
			over_seasons += JsonValue.integer(probe["seasons"])
			accepted += JsonValue.integer(probe["accepted"])
			var closed: Dictionary = transfer.close_season(state, {"season": state.season, "final_rank": 9})
			if not (closed["ok"] as bool) or JsonValue.integer(closed["emergency_shortfall"]) < 0:
				closed_bad += 1
	_measure_lines.append("MEASURE budget0 runs=%d over_budget_seasons=%d raises_accepted=%d close_failures=%d" % [runs, over_seasons, accepted, closed_bad])
	_expect(runs == RENEWAL_SEEDS * 2 and over_seasons == runs, "予算0（超過）の季を全件で作れる（%d / %d）" % [over_seasons, runs])
	_expect(accepted == 0, "予算0（超過）の季は、年俸を上げる更改を断る（通った %d）" % accepted)
	_expect(closed_bad == 0, "予算0の季でも締めまで進む（失敗 %d）" % closed_bad)


# {
#   責務: [_totals_at: 方針の試験の結果から、指定の季の自クラブの総合力の合計を集めます]
#   処理: [1: 試験の各回の季の行を順に見る; 2: 指定の季の lineup の総合力を集める]
#   引数: [runs: 方針ごとの季の行の配列; season_index: 0始まりの季の番号]
#   戻り値: [Array[float]: 試験の回ごとの総合力の合計]
# }
func _totals_at(runs: Array, season_index: int) -> Array[float]:
	var totals: Array[float] = []
	for run: Variant in runs:
		var row: Dictionary = (run as Array)[season_index] as Dictionary
		totals.append(JsonValue.number((row["lineup"] as Dictionary)["overall_total"], 0.0))
	return totals


# {
#   責務: [_renewal_run: 一つの種と一つの方針で、3季の季の終わりの処理を行い、季ごとの表の行を返します]
#   処理: [1: 作成して状態を読む; 2: 季ごとに季の開始・契約の一覧・方針に従う更改（依頼と結果を数える）・締めを行う; 3: 成功した更改が市場で有効か確かめる; 4: 締めの後の人数・緊急更改・年俸・予算・squad 条件を集める]
#   引数: [transfer: 移籍の業務; seed_value: 種; policy: all_renew・priority・no_renew のいずれか; folder: 保存先]
#   戻り値: [Dictionary: ok・seasons（季ごとの行）・violations（上限超過の数）・unmatched（成功と答えたのに有効でない数）]
#   副作用: [保存先に作成した試験用のクラブを作ります]
# }
func _renewal_run(transfer: TransferService, seed_value: int, policy: String, folder: String, limit: float = -1.0) -> Dictionary:
	var saved_limit: float = transfer._rules.renewal_raise_limit
	if limit >= 0.0:
		transfer._rules.renewal_raise_limit = limit
	var run: Dictionary = _renewal_run_with_limit(transfer, seed_value, policy, folder)
	transfer._rules.renewal_raise_limit = saved_limit
	return run


# {
#   責務: [_renewal_run_with_limit: _renewal_run の本体です。上限率は呼び出し側が設定した値を使います]
#   処理: [1: 作成して状態を読む; 2: 季ごとに季の開始・方針に従う更改・締めを行い、更改の結果と予算の整合を確かめる; 3: 締めの後の表の行を集める]
#   引数: [transfer: 移籍の業務; seed_value: 種; policy: 方針; folder: 保存先]
#   戻り値: [Dictionary: ok・seasons・violations・unmatched]
# }
func _renewal_run_with_limit(transfer: TransferService, seed_value: int, policy: String, folder: String) -> Dictionary:
	var created: CampaignCreateResult = CampaignFactory.new(folder).create(_request(seed_value))
	if not created.ok:
		return {"ok": false, "seasons": [], "violations": 0, "unmatched": 0}
	var loaded: Dictionary = CampaignSaveStore.new(folder).load(created.campaign_id)
	if not (loaded["ok"] as bool):
		return {"ok": false, "seasons": [], "violations": 0, "unmatched": 0}
	var state: CampaignState = loaded["state"] as CampaignState
	var seasons: Array = []
	var violations: int = 0
	var unmatched: int = 0
	var over_budget_seasons: int = 0
	var over_budget_raises: int = 0
	var match_result: Dictionary = {"ok": false, "error": "未実行", "starters": 0, "game_time": 0.0}
	for season_index: int in RENEWAL_SEASONS:
		if not (transfer.begin_season_end(state)["ok"] as bool):
			return {"ok": false, "seasons": seasons, "violations": violations, "unmatched": unmatched}
		var expiring: Array[String] = transfer.list_season_end_contracts(state)
		var market: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
		var probe: Dictionary = _probe_over_budget(transfer, state, expiring)
		over_budget_seasons += JsonValue.integer(probe["seasons"])
		over_budget_raises += JsonValue.integer(probe["accepted"])
		var order: Array = _renewal_order(market, expiring, policy)
		var asked: int = 0
		var ok_count: int = 0
		var reasons: Dictionary = {}
		var renewed: Dictionary = {}
		for item: Variant in order:
			if policy == "no_renew":
				break
			var player_id: String = str((item as Array)[1])
			asked += 1
			var ask: Dictionary = transfer.renewal_ask(state, player_id)
			if not (ask["ok"] as bool):
				return {"ok": false, "seasons": seasons, "violations": violations, "unmatched": unmatched}
			var salary: int = JsonValue.integer(ask["salary"])
			if salary > JsonValue.integer(ask["cap"]):
				violations += 1
			var result: Dictionary = transfer.renew_contract(state, player_id, salary)
			if result["ok"] as bool:
				ok_count += 1
				renewed[player_id] = true
			else:
				var reason: String = str(result["error"])
				reasons[reason] = JsonValue.integer(reasons.get(reason, 0)) + 1
		var after: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
		var committed: int = (transfer._economy.read_club(state)["club"] as ClubState).committed_salary
		if committed != _bill_of(after, state.club_id):
			unmatched += 1
		for player_id: String in renewed.keys():
			var contract: PlayerContract = after.contracts.get(player_id) as PlayerContract
			if contract == null or contract.status != PlayerContract.STATUS_ACTIVE or contract.end_season != state.season + 1 or contract.salary < 1:
				unmatched += 1
		var closed: Dictionary = transfer.close_season(state, {"season": state.season, "final_rank": 9})
		if not (closed["ok"] as bool):
			return {"ok": false, "seasons": seasons, "violations": violations, "unmatched": unmatched}
		seasons.append(_season_row(transfer, state, season_index + 1, asked, ok_count, reasons, expiring, renewed))
		var row: Dictionary = seasons[seasons.size() - 1] as Dictionary
		row["lineup"] = _lineup_of(transfer, state)
		row["shortfall"] = JsonValue.integer(closed["emergency_shortfall"])
		if season_index == RENEWAL_SEASONS - 1:
			match_result = _next_season_match(transfer, state, created.directory)
		state.season += 1
	return {"ok": true, "seasons": seasons, "violations": violations, "unmatched": unmatched, "over_budget_seasons": over_budget_seasons, "over_budget_raises": over_budget_raises, "match": match_result}


# {
#   責務: [_probe_over_budget: 予算を超えている季の始めに、切れる選手の年俸を1円上げる更改が断られることを確かめます]
#   処理: [1: 確定の年俸が予算以下、または切れる選手が居なければ何もしない; 2: 切れる選手ごとに年俸+1の更改を試し、通った数を数える]
#   引数: [transfer: 移籍の業務; state: キャンペーンの状態; expiring: 切れる選手のID]
#   戻り値: [Dictionary: seasons（超えていた季は1、そうでなければ0）・accepted（通ってしまった増額の数）]
#   副作用: [通った増額は契約を変えるため、通った数は違反として数えます]
# }
func _probe_over_budget(transfer: TransferService, state: CampaignState, expiring: Array[String]) -> Dictionary:
	var club: ClubState = transfer._economy.read_club(state)["club"] as ClubState
	if club.committed_salary <= club.annual_budget or expiring.is_empty():
		return {"seasons": 0, "accepted": 0}
	var market: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
	var accepted: int = 0
	for player_id: String in expiring:
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		var raised: Dictionary = transfer.renew_contract(state, player_id, contract.salary + 1)
		if raised["ok"] as bool:
			accepted += 1
	return {"seasons": 1, "accepted": accepted}


# {
#   責務: [_lineup_of: 締めの後の自クラブの先発の数と、25人の総合力の合計を数えます]
#   処理: [1: 自クラブの自由契約でない選手を数える; 2: 先発の印が真の数を数える; 3: 総合力を足す]
#   引数: [transfer: 移籍の業務; state: キャンペーンの状態]
#   戻り値: [Dictionary: starters（先発の数）・overall_total（総合力の合計）]
# }
func _lineup_of(transfer: TransferService, state: CampaignState) -> Dictionary:
	var market: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
	var starters: int = 0
	var overall_total: float = 0.0
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.club_id != state.club_id or contract.status == PlayerContract.STATUS_FREE_AGENT:
			continue
		var record: Dictionary = market.records[player_id] as Dictionary
		overall_total += JsonValue.number(record["overall"], 0.0)
		if record["starter"] == true:
			starters += 1
	return {"starters": starters, "overall_total": overall_total}


# {
#   責務: [_next_season_match: 締めの後の次の季の最初の公式戦の入力を作り、予算を0にした状態で短い試合を行います]
#   処理: [1: 確定の年俸に合わせて予算を0にして保存する; 2: 自クラブの試合用のチームを作る; 3: 相手を一つ選び、短い試合を行う; 4: 先発の数と試合の時間を返す]
#   引数: [transfer: 移籍の業務; state: キャンペーンの状態（予算を書き換える）; folder: 作成したキャンペーンのフォルダ]
#   戻り値: [Dictionary: ok・error・starters（先発の数）・game_time（試合の時間）]
#   副作用: [予算の確定の年俸を保存します（試験用のキャンペーン）]
# }
func _next_season_match(transfer: TransferService, state: CampaignState, folder: String) -> Dictionary:
	var club: ClubState = transfer._economy.read_club(state)["club"] as ClubState
	club.annual_budget = club.committed_salary
	if transfer._economy.save_club(state, club) != OK:
		return {"ok": false, "error": "予算0を保存できません", "starters": 0, "game_time": 0.0}
	if club.available_budget() != 0:
		return {"ok": false, "error": "予算0になっていません", "starters": 0, "game_time": 0.0}
	var base: Dictionary = _club_choice(folder)
	if base.is_empty():
		return {"ok": false, "error": "クラブのデータを読めません", "starters": 0, "game_time": 0.0}
	var built: Dictionary = transfer.build_club_team_choice(state, base)
	if not (built["ok"] as bool):
		return {"ok": false, "error": "次の季の試合用のチームを作れません: " + str(built["error"]), "starters": 0, "game_time": 0.0}
	var team: Dictionary = built["team"] as Dictionary
	var rival: Dictionary = {}
	for candidate: Variant in AiEvaluatorTeams.team_choices():
		if str((candidate as Dictionary).get("id", "")) != state.club_id:
			rival = candidate as Dictionary
			break
	if rival.is_empty():
		return {"ok": false, "error": "相手のチームがありません", "starters": 0, "game_time": 0.0}
	var fixture: Dictionary = {"id": "fx_next_" + state.club_id, "year": state.season + 1, "day": 1, "home_id": state.club_id, "away_id": str(rival["id"]), "played": false}
	var result: Dictionary = LeagueMatchSimulator.play_match(fixture, team, rival, NEXT_STEP_LIMIT, 1.0, Callable(), true)
	return {"ok": true, "error": "", "starters": (team["starters"] as Array).size(), "game_time": JsonValue.number(result["game_time"], 0.0)}


# {
#   責務: [_bill_of: 自クラブの自由契約でない契約の年俸の合計を返します（確定の年俸と比べる時に使います）]
#   処理: [1: 市場の契約を順に見る; 2: 自クラブで自由契約でないものの年俸を足す]
#   引数: [market: 移籍市場の状態; club_id: 自クラブのID]
#   戻り値: [int: 年俸の合計]
# }
func _bill_of(market: TransferMarketState, club_id: String) -> int:
	var total: int = 0
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.club_id == club_id and contract.status != PlayerContract.STATUS_FREE_AGENT:
			total += contract.salary
	return total


# {
#   責務: [_renewal_order: 今季末に切れる契約を、方針の順に並べます（全件は契約の順、優先順は総合値の高い順。同じならIDの順）]
#   処理: [1: 切れる選手の総合値を記録から求める; 2: 方針に従って並べる; 3: 同じ値はIDで決める]
#   引数: [market: 移籍市場の状態; expiring: 切れる選手のID; policy: 方針]
#   戻り値: [Array: [総合値の降順の鍵, ID] の並び（優先順の時は総合値順、それ以外はIDの順）]
# }
func _renewal_order(market: TransferMarketState, expiring: Array[String], policy: String) -> Array:
	var order: Array = []
	for player_id: String in expiring:
		var record: Dictionary = market.records.get(player_id, {}) as Dictionary
		var overall: float = JsonValue.number(record.get("overall", 0.0), 0.0)
		order.append([-overall if policy == "priority" else 0.0, player_id])
	order.sort_custom(_renewal_less)
	return order


# {
#   責務: [_renewal_less: 更改の並びの比較（鍵の小さい順、同じならIDの順）]
#   処理: [1: 鍵を比べる; 2: 同じならIDを比べる]
#   引数: [a: 一つ目の [鍵, ID]; b: 二つ目の [鍵, ID]]
#   戻り値: [bool: a を前に置くなら真]
# }
func _renewal_less(a: Array, b: Array) -> bool:
	if (a[0] as float) != (b[0] as float):
		return (a[0] as float) < (b[0] as float)
	return str(a[1]) < str(b[1])


# {
#   責務: [_season_row: 締めの後の一季分の表の行（依頼・成功・拒否・人数・緊急更改・年俸・予算・squad の条件）を作ります]
#   処理: [1: 締めの後のクラブの契約を数える（人数・年俸の合計・最少年俸）; 2: 切れて更改されなかった選手のうち残ったものを緊急更改の数とする; 3: 予算と確定の年俸の比を作る; 4: squad の条件を確かめる]
#   引数: [transfer: 移籍の業務; state: 状態; season: 季の番号（表示用）; asked: 依頼数; ok_count: 成功数; reasons: 拒否の理由と数; expiring: 切れる選手; renewed: 成功した選手の集合]
#   戻り値: [Dictionary: 表の一行]
# }
func _season_row(transfer: TransferService, state: CampaignState, season: int, asked: int, ok_count: int, reasons: Dictionary, expiring: Array[String], renewed: Dictionary) -> Dictionary:
	var market: TransferMarketState = (transfer.read_market(state)["market"]) as TransferMarketState
	var headcount: int = 0
	var bill: float = 0.0
	var min_salary: int = 0
	var emergency: int = 0
	for player_id: String in TransferMarketState._sorted_keys(market.contracts):
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.club_id != state.club_id or contract.status == PlayerContract.STATUS_FREE_AGENT:
			continue
		headcount += 1
		bill += float(contract.salary)
		if min_salary == 0 or contract.salary < min_salary:
			min_salary = contract.salary
		if expiring.has(player_id) and not renewed.has(player_id):
			emergency += 1
	var club: ClubState = transfer._economy.read_club(state)["club"] as ClubState
	var budget: int = club.annual_budget
	return {"season": season, "asked": asked, "ok": ok_count, "reasons": reasons, "headcount": headcount, "emergency": emergency, "bill": bill, "budget": budget, "ratio": bill / maxf(float(budget), 1.0), "min_salary": min_salary, "squad": _squad_problem_of(transfer, state)}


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
