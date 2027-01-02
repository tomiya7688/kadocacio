# {
#   責務: [test_campaign_match: リーグの公式戦の消化・試合の記録・課題の報酬・週の進行を、順番どおりに一つの流れとして検査します（未消化の拒否、同じ試合の二重反映の拒否、保存と読込の後の拒否、次の試合が前と違うこと）]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; CAMPAIGN_ID・CAMPAIGN_SEED: 試験のキャンペーン; STEP_LIMIT: 1試合の刻み上限]
#   補足: [1試合を記録ありで最後まで計算するため、実行には1分前後かかります。リーグの消化はLeagueSeasonProgress.apply_headless_resultsで行い、試合の記録はCampaignMatchServiceを通します]
# }
extends SceneTree

const CAMPAIGN_ID: String = "camp_match_flow"
const CAMPAIGN_SEED: int = 770011
const FIRST_FIXTURE: String = "fx_first"
const SECOND_FIXTURE: String = "fx_second"
const STEP_LIMIT: int = 18000

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 試験を次のフレームで実行します]
#   処理: [1: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void: 試験の実行を予約します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 3チームのリーグを作り、公式戦の消化から週の進行までの流れを検査して完了の印と終了コードを出します]
#   処理: [1: 配布版のチームを3つ選ぶ（足りなければ失敗）; 2: 2試合の日程のリーグと、第1週のキャンペーンを作る; 3: 消化前の記録の拒否を確かめる; 4: 公式戦を記録つきで消化して反映する; 5: 二度目の反映の拒否と保存・読込後の拒否を確かめる; 6: 週を進めて次の試合が前と違うことを確かめる]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	var teams: Array = AiEvaluatorTeams.team_choices()
	_expect(teams.size() >= 3, "3チーム以上が必要です: %d" % teams.size())
	if teams.size() >= 3:
		_check_flow(teams)
	print("KADOCALCIO_CAMPAIGN_MATCH_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_flow: 公式戦の消化と記録と週の進行の順番を一つずつ確かめます]
#   処理: [1: リーグ（第1週にfx_first、第2週にfx_second）とキャンペーンを作る; 2: リーグで未消化の試合の記録が拒否され状態が変わらないことを確かめる; 3: 記録つきで消化し、記録を反映する; 4: 二度目の反映が拒否されることを確かめる; 5: 保存して読み直し、読み直した状態でも拒否されることを確かめる; 6: 週を進め、次の公式戦がfx_secondで前と違うことを確かめる]
#   引数: [teams: 配布版のチームの選択データの配列（3つ以上）]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_flow(teams: Array) -> void:
	var club: Dictionary = teams[0] as Dictionary
	var rival: Dictionary = teams[1] as Dictionary
	var rival_two: Dictionary = teams[2] as Dictionary
	var club_id: String = str(club.get("id", ""))
	var league: LeagueSeasonState = LeagueSeasonState.new()
	league.year = 1
	league.day = 1
	league.choices_by_id = {club_id: club, str(rival.get("id", "")): rival, str(rival_two.get("id", "")): rival_two}
	var first: Dictionary = {"id": FIRST_FIXTURE, "year": 1, "day": 3, "home_id": club_id, "away_id": str(rival.get("id", "")), "played": false}
	var second: Dictionary = {"id": SECOND_FIXTURE, "year": 1, "day": 10, "home_id": str(rival_two.get("id", "")), "away_id": club_id, "played": false}
	league.fixtures = [first, second]
	var calendar: CampaignCalendar = CampaignCalendar.new(league)
	var campaign: CampaignService = CampaignService.new(calendar)
	var created: Dictionary = campaign.create_campaign(CAMPAIGN_ID, CAMPAIGN_SEED, 1, club_id, "league_main")
	_expect(created["ok"] as bool, "キャンペーンを作れる: " + str(created["error"]))
	if not (created["ok"] as bool):
		return
	var state: CampaignState = created["state"] as CampaignState
	_expect(state.week.official_fixture_id == FIRST_FIXTURE, "第1週の公式戦は fx_first: " + state.week.official_fixture_id)
	var loaded_catalog: Dictionary = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)
	if not (loaded_catalog["ok"] as bool):
		_expect(false, "配布版の課題カタログが読める: " + str(loaded_catalog["error"]))
		return
	var rewards: MatchTaskRewardService = MatchTaskRewardService.new(loaded_catalog["catalog"] as TrainingTaskCatalog)
	var matches: CampaignMatchService = CampaignMatchService.new(campaign, rewards)

	# 未消化の試合は記録できず、状態は変わらないことを確かめます。
	var before_unplayed: String = JSON.stringify(CampaignSaveCodec.encode(state))
	var refused: Dictionary = matches.record_official_match(state, league, FIRST_FIXTURE, {"match_actions": []}, 50.0, 50.0)
	_expect(not (refused["ok"] as bool), "リーグで未消化の試合は記録を拒否する")
	_expect(JSON.stringify(CampaignSaveCodec.encode(state)) == before_unplayed, "拒否された記録では状態が変わらない")

	# 記録つきで1試合を最後まで計算し、リーグで消化してからキャンペーンへ反映します。
	var result: Dictionary = LeagueMatchSimulator.play_match(first, club, rival, STEP_LIMIT, 1.0, Callable(), true)
	LeagueSeasonProgress.apply_headless_results(league, [result])
	_expect((league.fixture_by_id(FIRST_FIXTURE).get("played", false) as bool), "リーグで公式戦が消化済みになる")
	var no_record: Dictionary = result.duplicate(true)
	no_record.erase("match_actions")
	var refused_no_record: Dictionary = matches.record_official_match(state, league, FIRST_FIXTURE, no_record, 50.0, 50.0)
	_expect(not (refused_no_record["ok"] as bool), "試合の記録が無い結果は報酬を作らず拒否する")
	var accepted: Dictionary = matches.record_official_match(state, league, FIRST_FIXTURE, result, 50.0, 50.0)
	_expect(accepted["ok"] as bool, "消化済みの試合の記録は反映できる: " + str(accepted["error"]))
	_expect(state.week.match_completed, "反映と同時に今週の試合が完了する")
	_expect(state.rewarded_match_ids == ([FIRST_FIXTURE] as Array[String]), "受け取り済みの試合IDが入る")
	_expect(state.training_tokens.size() == (accepted["token_count"] as int), "取得した課題の数が由来の数と一致する")
	var counted: int = 0
	for item_name: StringName in state.training_inventory:
		counted += state.training_inventory[item_name] as int
	_expect(counted == state.training_tokens.size(), "在庫の合計が由来の数と一致する: %d" % counted)

	# 同じ試合の二度目の反映は拒否され、状態は変わりません。
	var before_again: String = JSON.stringify(CampaignSaveCodec.encode(state))
	var again: Dictionary = matches.record_official_match(state, league, FIRST_FIXTURE, result, 50.0, 50.0)
	_expect(not (again["ok"] as bool), "同じ試合の報酬は二度目を拒否する")
	_expect(JSON.stringify(CampaignSaveCodec.encode(state)) == before_again, "二度目の拒否で状態が変わらない")

	# 保存して読み直した後も、同じ試合は拒否されます。
	var text: String = JSON.stringify(CampaignSaveCodec.encode(state))
	var decoded: Dictionary = CampaignSaveCodec.decode(JSON.parse_string(text))
	_expect(decoded["ok"] as bool, "反映後の状態を保存から読める: " + str(decoded["error"]))
	if decoded["ok"] as bool:
		var reloaded: CampaignState = decoded["state"] as CampaignState
		_expect(reloaded.rewarded_match_ids == ([FIRST_FIXTURE] as Array[String]), "受け取り済みの試合IDが読み直しで戻る")
		var reloaded_again: Dictionary = matches.record_official_match(reloaded, league, FIRST_FIXTURE, result, 50.0, 50.0)
		_expect(not (reloaded_again["ok"] as bool), "読み直した後も同じ試合の報酬は拒否する")

	# 週を進め、次の公式戦が前の試合と違うことを確かめます。
	var advanced: CampaignAdvanceResult = campaign.advance_week(state)
	_expect(advanced.ok, "消化と反映の後は週を進められる: " + advanced.reason)
	_expect(state.week.official_fixture_id == SECOND_FIXTURE, "次の公式戦は fx_second（前と違う）: " + state.week.official_fixture_id)
	_expect(state.week.official_fixture_id != FIRST_FIXTURE, "次の試合が前の試合と同じにならない")
	_expect(state.rewarded_match_ids == ([FIRST_FIXTURE] as Array[String]), "週を進めても受け取り済みの試合IDは残る")
	var early: Dictionary = matches.record_official_match(state, league, SECOND_FIXTURE, result, 50.0, 50.0)
	_expect(not (early["ok"] as bool), "リーグで未消化の次の試合は記録できない")


# {
#   責務: [_expect: 一つの条件を数え、満たされなければ失敗として記録します]
#   処理: [1: 検査数を1増やす; 2: 条件が偽なら失敗数を増やし、内容を出力する]
#   引数: [condition: 満たすべき条件; detail: 失敗時に示す内容]
#   戻り値: [void: 失敗の記録だけを行います]
# }
func _expect(condition: bool, detail: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("  assertion failed: " + detail)
