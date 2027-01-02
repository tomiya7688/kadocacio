# {
#   責務: [test_campaign_competitions: 遊べる大会の設定の検証、昇降格・入替戦・参加資格・日程のずらし・長期の記録の保存、5シーズンの通しを検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; CAMPAIGN_ID・CAMPAIGN_SEED: 通しの試験のキャンペーン; SEASONS: 通しで進める季の数; WEEKS: 季の週数; BUDGET: 試験の年間予算]
#   補足: [通しは試合の結果を乱数で仮に入れます（実際の試合は計算しません）。同じ種なら同じ結果で、途中で保存して読み直しても結果が同じことを確かめます]
# }
extends SceneTree

const CAMPAIGN_ID: String = "camp_competition"
const CAMPAIGN_SEED: int = 770033
const SEASONS: int = 5
const WEEKS: int = 52
const BUDGET: int = 5000000
const CUP_ID: String = "playable_cup"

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
#   責務: [_run: 全ての区分を順に実行し、完了の印と終了コードを出します]
#   処理: [1: 設定の検証; 2: 昇降格と入替戦; 3: 参加資格; 4: 日程のずらし; 5: 長期の記録の保存; 6: 5シーズンの通し（保存と読み直しを含む）; 7: 完了の印を出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	var env: Dictionary = _load_env()
	if env.is_empty():
		print("KADOCALCIO_CAMPAIGN_COMPETITION_TESTS: %d assertions, %d failures" % [_assertions, _failures + 1])
		quit(1)
		return
	_check_config()
	_check_promotion_direct()
	_check_playoff()
	_check_duplicate_membership()
	_check_qualification()
	_check_schedule(env)
	_check_progress_save()
	_check_cup_and_schedule_rules()
	_check_schedule_rules(env)
	_check_cup_fill(env)
	_check_thresholds(env)
	_check_multi_season(env)
	print("KADOCALCIO_CAMPAIGN_COMPETITION_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_config: 配布版の設定を読み、不正な設定（トップの昇格・ボトムの降格・枠の不一致・重複ID・未知の式）を拒否することを確かめます]
#   処理: [1: 配布版を読み、階層とカップの数を確かめる; 2: 不正な変更を一つずつ加えて拒否されるか確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_config() -> void:
	var loaded: Dictionary = CampaignCompetitionRules.load_from_path(CampaignCompetitionRules.DEFAULT_PATH)
	_expect(_ok(loaded), "配布版の大会の設定を読める: " + str(loaded["error"]))
	if not (_ok(loaded)):
		return
	var rules: CampaignCompetitionRules = loaded["rules"] as CampaignCompetitionRules
	_expect(rules.league_ids().size() == 3 and rules.cup_ids() == [CUP_ID], "階層3のリーグと1つのカップを読める")
	_expect(rules.total_teams() == 18, "配布版のチーム数の合計は18")
	_expect(rules.upper_id("playable_league_2") == "playable_league_1" and rules.lower_id("playable_league_2") == "playable_league_3", "上下の大会を階層から引ける")
	var top_promotion: Dictionary = _payload()
	((top_promotion["leagues"] as Array)[0] as Dictionary)["promotion"] = {"direct": 1, "playoff": 0, "target_competition_id": "playable_league_2"}
	_expect(not _ok(CampaignCompetitionRules.from_payload(top_promotion)), "最上位の昇格を拒否する")
	var bottom_relegation: Dictionary = _payload()
	((bottom_relegation["leagues"] as Array)[2] as Dictionary)["relegation"] = {"direct": 1, "playoff": 0, "target_competition_id": "playable_league_2"}
	_expect(not _ok(CampaignCompetitionRules.from_payload(bottom_relegation)), "最下位の降格を拒否する")
	var mismatch: Dictionary = _payload()
	((mismatch["leagues"] as Array)[1] as Dictionary)["promotion"] = {"direct": 2, "playoff": 1, "target_competition_id": "playable_league_1"}
	_expect(not _ok(CampaignCompetitionRules.from_payload(mismatch)), "昇格と降格の枠が合わない設定を拒否する")
	var duplicate: Dictionary = _payload()
	((duplicate["leagues"] as Array)[1] as Dictionary)["id"] = "playable_league_1"
	_expect(not _ok(CampaignCompetitionRules.from_payload(duplicate)), "大会IDの重複を拒否する")
	var unknown: Dictionary = _payload()
	((unknown["cups"] as Array)[0] as Dictionary)["qualification"] = {"best_of": 3}
	_expect(not _ok(CampaignCompetitionRules.from_payload(unknown)), "未知の参加資格の式を拒否する")
	var missing_cup: Dictionary = _payload()
	((missing_cup["cups"] as Array)[0] as Dictionary)["qualification"] = {"previous_cup_winner": {"competition_id": "no_such_cup"}}
	_expect(not _ok(CampaignCompetitionRules.from_payload(missing_cup)), "存在しないカップを参照する式を拒否する")


# {
#   責務: [_check_promotion_direct: 直接の昇格2・降格2を、チーム数と所属の数を保って入れ替えることを確かめます]
#   処理: [1: 二階層（各6チーム・直接2）の設定を作る; 2: 順位表から直接の入れ替えを求める; 3: 移った組と所属の数を確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_promotion_direct() -> void:
	var payload: Dictionary = _two_tier_payload(2, 0)
	var loaded: Dictionary = CampaignCompetitionRules.from_payload(payload)
	_expect(_ok(loaded), "直接2の設定を読める: " + str(loaded["error"]))
	var rules: CampaignCompetitionRules = loaded["rules"] as CampaignCompetitionRules
	var standings: Dictionary = {"l1": _rows("a", 6), "l2": _rows("b", 6)}
	var memberships: Dictionary = _memberships_of(["a1", "a2", "a3", "a4", "a5", "a6"], "l1", ["b1", "b2", "b3", "b4", "b5", "b6"], "l2")
	var resolved: Dictionary = PromotionService.resolve_season_membership(rules, standings, memberships)
	_expect(_ok(resolved), "直接の昇降格を求められる: " + str(resolved["error"]))
	var next: Dictionary = resolved["memberships"] as Dictionary
	_expect(str(next["b1"]) == "l1" and str(next["b2"]) == "l1", "下の大会の上位2チームが上の大会へ上がる")
	_expect(str(next["a5"]) == "l2" and str(next["a6"]) == "l2", "上の大会の下位2チームが下の大会へ落ちる")
	_expect(str(next["a1"]) == "l1" and str(next["b3"]) == "l2", "枠の外のチームは動かない")
	_expect((resolved["moves"] as Array).size() == 4, "直接の移動は4件")
	_expect(PromotionService.validate_memberships(rules, next).is_empty(), "移動の後も大会ごとのチーム数は6のまま")


# {
#   責務: [_check_playoff: 入替戦の組（上の大会の手前・下の大会の次）を作り、勝敗で所属が入れ替わることと、未消化の拒否を確かめます]
#   処理: [1: 直接1・入替戦1の設定で入替戦を作る; 2: 組の相手を確かめる; 3: 下の大会が勝った時の入れ替えと、上が勝った時に動かないことを確かめる; 4: 未消化の入替戦を拒否する]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_playoff() -> void:
	var rules: CampaignCompetitionRules = (CampaignCompetitionRules.from_payload(_two_tier_payload(1, 1))["rules"] as CampaignCompetitionRules)
	var standings: Dictionary = {"l1": _rows("a", 6), "l2": _rows("b", 6)}
	var built: Dictionary = PromotionService.build_playoff(rules, standings, 1)
	_expect(_ok(built) and (built["fixtures"] as Array).size() == 1, "入替戦の試合を1件作れる")
	var fixture: Dictionary = (built["fixtures"] as Array)[0] as Dictionary
	_expect(fixture["home_id"] == "a5" and fixture["away_id"] == "b2", "上の大会の手前（5位）と下の大会の次（2位）を組む")
	_expect(fixture["fixture_type"] == "PLAYOFF" and fixture["day"] == LeagueScheduleRules.promotion_playoff_day(1), "入替戦は季末の入替戦の日")
	var memberships: Dictionary = _memberships_of(["a1", "a2", "a3", "a4", "a5", "a6"], "l1", ["b1", "b2", "b3", "b4", "b5", "b6"], "l2")
	var unplayed: Dictionary = PromotionService.resolve_playoff_results(rules, [fixture], memberships)
	_expect(not (_ok(unplayed)), "未消化の入替戦は結果にしない")
	fixture["played"] = true
	fixture["home_score"] = 0
	fixture["away_score"] = 1
	var lost: Dictionary = PromotionService.resolve_playoff_results(rules, [fixture], memberships)
	_expect(_ok(lost) and str((lost["memberships"] as Dictionary)["b2"]) == "l1" and str((lost["memberships"] as Dictionary)["a5"]) == "l2", "下の大会が勝つと両チームの所属が入れ替わる")
	fixture["home_score"] = 2
	fixture["away_score"] = 0
	var won: Dictionary = PromotionService.resolve_playoff_results(rules, [fixture], memberships)
	_expect(_ok(won) and str((won["memberships"] as Dictionary)["a5"]) == "l1" and str((won["memberships"] as Dictionary)["b2"]) == "l2", "上の大会が勝つと所属は変わらない")
	fixture["home_score"] = 1
	fixture["away_score"] = 1
	var tied: Dictionary = PromotionService.resolve_playoff_results(rules, [fixture], memberships)
	var tied_side: String = PromotionService.decided_side(fixture)
	_expect(_ok(tied) and (tied_side == "home" or tied_side == "away"), "同点はPKの決まりで勝者が一つに決まる")


# {
#   責務: [_check_duplicate_membership: 同じチームを二つの大会へ同時に入れる所属と、人数の合わない所属を拒否することを確かめます]
#   処理: [1: 一人が二つの大会にいる所属を渡して拒否を確かめる; 2: 人数が違う所属を拒否する; 3: 正しい所属は通す]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_duplicate_membership() -> void:
	var rules: CampaignCompetitionRules = (CampaignCompetitionRules.from_payload(_two_tier_payload(0, 0))["rules"] as CampaignCompetitionRules)
	var duplicate: Dictionary = {"a1": ["l1"], "a2": ["l1", "l2"]}
	_expect(not _ok(PromotionService.memberships_from_participations(rules, duplicate)), "同じチームの二重所属を拒否する")
	var short: Dictionary = _memberships_of(["a1", "a2", "a3", "a4", "a5"], "l1", ["b1", "b2", "b3", "b4", "b5", "b6"], "l2")
	_expect(not PromotionService.validate_memberships(rules, short).is_empty(), "大会のチーム数が違う所属を拒否する")
	var valid: Dictionary = {}
	for index: int in 6:
		valid["a%d" % (index + 1)] = ["l1"]
		valid["b%d" % (index + 1)] = ["l2"]
	_expect(_ok(PromotionService.memberships_from_participations(rules, valid)), "正しい所属は一対一に写せる")


# {
#   責務: [_check_qualification: 順位・前回優勝・階層の式がチームを正しく選ぶことを確かめます]
#   処理: [1: 順位の式で上位のチームを選ぶ; 2: any で複数の大会の条件を合わせる; 3: 前回優勝の式で前の優勝者だけを選ぶ; 4: 階層の式で上の階層のチームを選ぶ]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_qualification() -> void:
	var standings: Dictionary = {"l1": _rows("a", 6), "l2": _rows("b", 6)}
	var history: Dictionary = {"tier_by_competition": {"l1": 1, "l2": 2}, "previous_winners": {CUP_ID: "b3"}}
	var top_two: Array[String] = QualificationService.qualified_teams({"league_rank_at_most": {"competition_id": "l1", "rank": 2}}, history, standings)
	_expect(str(top_two) == str(["a1", "a2"]), "順位2以内のチームを選ぶ: %s" % str(top_two))
	var mixed: Array[String] = QualificationService.qualified_teams({"any": [{"league_rank_at_most": {"competition_id": "l1", "rank": 1}}, {"league_rank_at_most": {"competition_id": "l2", "rank": 1}}]}, history, standings)
	_expect(str(mixed) == str(["a1", "b1"]), "any は二つの大会の首位を選ぶ: %s" % str(mixed))
	var previous: Array[String] = QualificationService.qualified_teams({"previous_cup_winner": {"competition_id": CUP_ID}}, history, standings)
	_expect(str(previous) == str(["b3"]), "前回優勝のチームだけを選ぶ")
	var tier_one: Array[String] = QualificationService.qualified_teams({"all": [{"tier_at_most": 1}, {"league_rank_at_most": {"competition_id": "l1", "rank": 3}}]}, history, standings)
	_expect(str(tier_one) == str(["a1", "a2", "a3"]), "all は階層と順位の両方を満たすチームだけを選ぶ")


# {
#   責務: [_check_schedule: 配布版の設定で最初の季の日程を作り、1週に1試合、カップの週の空け、同じ種で同じ日程を確かめます]
#   処理: [1: 18チームで最初の季を作る; 2: 全チームの週ごとの試合数が1以下か確かめる; 3: カップの参加チームがカップの週にリーグを持たないことを確かめる; 4: 同じ種で二回作り、結果が一致するか確かめる]
#   引数: [env: 試験の係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_schedule(env: Dictionary) -> void:
	var services: Dictionary = _services(env)
	var advance: SeasonAdvanceService = services["advance"] as SeasonAdvanceService
	var choices: Array = _synthetic_choices(18)
	var first: Dictionary = advance.begin_league(CAMPAIGN_SEED, 1, choices)
	_expect(_ok(first), "最初の季のリーグを作れる: " + str(first["error"]))
	if not (_ok(first)):
		return
	var league: LeagueSeasonState = first["league"] as LeagueSeasonState
	_expect(league.fixtures.size() == 3 * 30 + 2, "レギュラーは3大会×30試合、カップの1回戦は2試合（参加4チーム）: %d" % league.fixtures.size())
	var weeks: Dictionary = {}
	var clash: bool = false
	for fixture_value: Variant in league.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		var week: int = CampaignCalendar.week_of_day((fixture["day"] as int))
		for team_id: String in [str(fixture["home_id"]), str(fixture["away_id"])]:
			var key: String = "%s@%d" % [team_id, week]
			if weeks.has(key):
				clash = true
			weeks[key] = true
	_expect(not clash, "同じチームが同じ週に二試合ない（1週1試合）")
	var cup_weeks: Array[int] = [12, 24]
	var cup_teams: Array = []
	for fixture_value: Variant in league.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if fixture.get("fixture_type") == "CUP":
			cup_teams.append(str(fixture["home_id"]))
			cup_teams.append(str(fixture["away_id"]))
	var shifted_clear: bool = true
	for fixture_value: Variant in league.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if fixture.get("fixture_type") != "REGULAR":
			continue
		var week: int = CampaignCalendar.week_of_day((fixture["day"] as int))
		if cup_weeks.has(week) and (cup_teams.has(fixture["home_id"]) or cup_teams.has(fixture["away_id"])):
			shifted_clear = false
	_expect(shifted_clear, "カップの週には参加チームのリーグ試合を置かない（ずらし済み）")
	var again: Dictionary = advance.begin_league(CAMPAIGN_SEED, 1, choices)
	_expect(JSON.stringify(_fixture_list(league)) == JSON.stringify(_fixture_list(again["league"] as LeagueSeasonState)), "同じ種なら同じ日程になる")
	var other: Dictionary = advance.begin_league(CAMPAIGN_SEED + 1, 1, choices)
	_expect(JSON.stringify(_fixture_list(league)) != JSON.stringify(_fixture_list(other["league"] as LeagueSeasonState)), "種が違えばリーグの並びが変わる")


# {
#   責務: [_check_progress_save: 長期の記録の保存と読み直し、古い保存の読込、不正な値の拒否を確かめます]
#   処理: [1: 記録を二季分作る; 2: 辞書にして JSON に通し、読み直して同じ内容か確かめる; 3: キャンペーンの保存に入れて読み直す; 4: 項目が空の時は項目を書かない; 5: 未知の項目と負の値を拒否する]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_progress_save() -> void:
	var progress: CampaignProgress = CampaignProgress.new()
	progress.record_season(1, 2, 1, "playable_league_2", "playable_league_1", true, {CUP_ID: 2}, false, {"a1": "playable_league_1"})
	progress.record_season(2, 1, 4, "playable_league_1", "playable_league_2", false, {CUP_ID: 1}, true, {"a1": "playable_league_2"})
	progress.cup_winners[CUP_ID] = "a1"
	var text: String = JSON.stringify(progress.to_dict())
	var parsed: Dictionary = CampaignProgress.from_dict(JSON.parse_string(text))
	_expect(_ok(parsed), "記録を保存の形から読める: " + str(parsed["error"]))
	_expect(JSON.stringify((parsed["progress"] as CampaignProgress).to_dict()) == text, "読み直しで記録の値が変わらない（実数の表記でも同じ）")
	_expect(progress.highest_tier_reached == 1 and (progress.best_league_rank_by_tier["1"] as int) == 4 and (progress.best_league_rank_by_tier["2"] as int) == 1, "最高の階層と階層ごとの最高順位を記録する")
	_expect(progress.promotions.size() == 1 and progress.relegations.size() == 1 and progress.major_titles.size() == 1, "昇格と優勝の記録を残す")
	var created: Dictionary = CampaignService.new(CampaignCalendar.new(LeagueSeasonState.new())).create_campaign(CAMPAIGN_ID, CAMPAIGN_SEED, 1, "a1", "playable_league")
	var state: CampaignState = created["state"] as CampaignState
	var without: Dictionary = CampaignSaveCodec.encode(state)
	_expect(not without.has("campaign_progress"), "記録が空の時は保存に項目を書かない")
	state.progress = progress
	var saved: Dictionary = JSON.parse_string(JSON.stringify(CampaignSaveCodec.encode(state))) as Dictionary
	var decoded: Dictionary = CampaignSaveCodec.decode(saved)
	_expect(_ok(decoded), "記録を含む保存を読める: " + str(decoded["error"]))
	if _ok(decoded):
		var restored: CampaignState = decoded["state"] as CampaignState
		_expect(JSON.stringify(restored.progress.to_dict()) == JSON.stringify(progress.to_dict()), "キャンペーンの保存の読み直しで記録が同じ")
	var bad: Dictionary = progress.to_dict()
	bad["seasons_completed"] = -1
	_expect(not _ok(CampaignProgress.from_dict(bad)), "負の季の数を拒否する")
	var unknown: Dictionary = progress.to_dict()
	unknown["extra"] = 1
	_expect(not _ok(CampaignProgress.from_dict(unknown)), "未知の項目を拒否する")
	_expect(_ok(CampaignProgress.from_dict({})) and (CampaignProgress.from_dict({})["progress"] as CampaignProgress).is_default(), "項目が無い古い記録は空として読める")


# {
#   責務: [_check_multi_season: 配布版の設定で5シーズンを仮の結果で進め、日程・人数・年俸・記録の整合と、同じ種の結果の一致、途中の保存と読み直しの一致を確かめます]
#   処理: [1: 一回目は通しで進める; 2: 同じ種でもう一回進め、結果が同じか確かめる; 3: 三回目は2季目の終わりで保存して読み直し、同じ結果か確かめる; 4: 一回目の整合（季・週・記録・所属）を確かめる]
#   引数: [env: 試験の係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
# {
#   責務: [_check_multi_season: 5シーズンの通し（保存と読み直し・同じ種・予算0と更改なし・早い締め・昇降格・公式戦の数・怪我と停止の持ち越し）を確かめます]
#   処理: [1: 標準の通しを行い数と整合を確かめる; 2: 予算0・更改なしの通しを行う; 3: 残りの週を飛ばす通しを行う]
#   引数: [env: 係数の一式]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_multi_season(env: Dictionary) -> void:
	var first: Dictionary = _run_seasons(env, -1, {})
	_expect(_ok(first), "5シーズンを最後まで進められる: " + str(first["error"]))
	if not (_ok(first)):
		return
	_expect((first["seasons_completed"] as int) == SEASONS and (first["season"] as int) == SEASONS + 1, "5シーズン締めて次の季（6）になる")
	_expect((first["history_count"] as int) == SEASONS and (first["membership_count"] as int) == SEASONS, "リーグの履歴と所属の履歴が5シーズン分ある")
	_expect((first["fixture_total"] as int) > 0 and (first["club_fixtures"] as int) > 0, "クラブの公式戦が各季にある")
	var regular: Array = first["regular_counts"] as Array
	var cups: Array = first["cup_counts"] as Array
	var same_counts: bool = regular.size() == SEASONS and cups.size() == SEASONS
	for index: int in regular.size():
		same_counts = same_counts and regular[index] == regular[0] and cups[index] == cups[0]
	_expect(same_counts and (regular[0] as int) > 0 and (cups[0] as int) > 0, "季ごとのリーグ・カップの公式戦の数が同じで、0より多い")
	_expect((first["up_moves"] as int) > 0 and (first["down_moves"] as int) > 0, "5シーズンの中で昇格と降格の両方が起きる（上 %d・下 %d）" % [first["up_moves"] as int, first["down_moves"] as int])
	_expect(first["probe_ok"] == true, "季末に残り3週の怪我と残り1試合の停止を持つと、次の季で正しく減って復帰する: " + str(first["probe"]))
	_expect(first["age_ok"] == true, "年齢は季ごとに52週進む")
	_expect(first["pair_older"] == "league", "リーグの季が古い時は、古い方を示して拒否する")
	_expect(str(first["double_error"]).contains("締め済み"), "同じ季を二度締めると締め済みと分かるエラーになる: " + str(first["double_error"]))
	var second: Dictionary = _run_seasons(env, -1, {})
	_expect(_ok(second) and second["digest"] == first["digest"], "同じ種なら5シーズンの結果が同じ")
	var reloaded: Dictionary = _run_seasons(env, 2, {})
	_expect(_ok(reloaded), "2季目の終わりで保存して読み直しても続けられる: " + str(reloaded["error"]))
	_expect(_ok(reloaded) and reloaded["digest"] == first["digest"], "途中の保存と読み直しでも結果が同じ")
	# 予算0・誰も更改しない場合でも、先発とGKは緊急更改で保たれ、5季続けて締められます。
	var poor: Dictionary = _run_seasons(env, -1, {"budget": 0, "renew": false})
	_expect(_ok(poor) and (poor["seasons_completed"] as int) == SEASONS, "予算0で誰も更改しなくても5季続けて締められる: " + str(poor["error"]))
	_expect(_ok(poor) and (poor["emergency_total"] as int) > 0, "切れる選手だけで足りない分は緊急更改で残る（%d人）" % [poor["emergency_total"] as int])
	var poor_again: Dictionary = _run_seasons(env, -1, {"budget": 0, "renew": false})
	_expect(_ok(poor_again) and poor_again["digest"] == poor["digest"], "緊急更改があっても同じ種なら結果が同じ")
	# 公式戦が済んだ時点で残りの週を飛ばして締めても、年齢は季ごとに52週進みます。
	var early: Dictionary = _run_seasons(env, -1, {"budget": 0, "renew": false, "early": true})
	_expect(_ok(early) and (early["early_closed"] as int) == SEASONS, "公式戦が済めば残りの週を飛ばして締められる: " + str(early["error"]))
	_expect(_ok(early) and early["age_ok"] == true, "残りの週を飛ばしても年齢は季ごとに52週進む")
	_expect(_ok(early) and (early["close_weeks"] as Array).has(WEEKS) == false, "早く締めた季は52週目より前に締められる")


# {
#   責務: [_run_seasons: 一回分の通しを行います（options で予算・更改の有無・早い締めを変え、reload_season が 0 以上ならその季の締めの後で保存して読み直します）]
#   処理: [1: 初期化しチームを登録する; 2: 週ごとに仮の結果を入れて進める; 3: 季末に（更改するなら更改して）季を締める; 4: 締めごとに数・所属の動き・年齢・緊急更改・予算の超過を集める; 5: 指定の季の締めの後で保存して読み直す; 6: 締め後の確認（二度目の締め・所属の古さ・怪我の持ち越し）を行う]
#   引数: [env: 試験の係数; reload_season: 読み直す季（締めた季の番号。負なら読み直さない）; options: budget（初期の予算、省略時は BUDGET）・renew（既定 true、偽なら更改しない）・early（偽なら週52で締める、真なら公式戦が済んだら締める。renew が偽の時だけ）・probe（真なら1季目の締めで怪我と停止を持たせて確かめる）]
#   戻り値: [Dictionary: {ok, error, digest, season, seasons_completed, history_count, membership_count, fixture_total, club_fixtures, regular_counts, cup_counts, up_moves, down_moves, emergency_total, early_closed, close_weeks, age_ok, probe_ok, probe, pair_older, double_error}]
#   補足: [既定値のまま呼ぶと従来の通しと同じ結果になります]
# }
func _run_seasons(env: Dictionary, reload_season: int, options: Dictionary) -> Dictionary:
	var budget: int = options.get("budget", BUDGET) as int
	var renew: bool = options.get("renew", true) as bool
	var early: bool = (options.get("early", false) as bool) and not renew
	var probe: bool = options.get("probe", true) as bool
	var services: Dictionary = _services(env)
	var advance: SeasonAdvanceService = services["advance"] as SeasonAdvanceService
	var transfer: TransferService = services["transfer"] as TransferService
	var economy: ClubEconomyService = services["economy"] as ClubEconomyService
	var rules: CampaignCompetitionRules = env["competition"] as CampaignCompetitionRules
	var choices: Array = _club_choices()
	var begun: Dictionary = advance.begin_league(CAMPAIGN_SEED, 1, choices)
	if not (_ok(begun)):
		return _result_fail(str(begun["error"]))
	var league: LeagueSeasonState = begun["league"] as LeagueSeasonState
	var club_id: String = str((choices[0] as Dictionary)["id"])
	var campaign: CampaignService = _campaign_for(env, league, transfer)
	var created: Dictionary = campaign.create_campaign(CAMPAIGN_ID, CAMPAIGN_SEED, 1, club_id, "playable_league")
	if not (_ok(created)):
		return _result_fail(str(created["error"]))
	var state: CampaignState = created["state"] as CampaignState
	var club_raw: Dictionary = TransferPlayerIds.scope_choice(club_id, choices[0] as Dictionary)
	var registered: Dictionary = transfer.register_team_contracts(state, club_raw)
	if not (_ok(registered)):
		return _result_fail("クラブの登録: " + str(registered["error"]))
	var club_state: ClubState = economy.read_club(state)["club"] as ClubState
	club_state.annual_budget = budget
	economy.save_club(state, club_state)
	var club_fixtures: int = 0
	var fixture_total: int = 0
	var regular_counts: Array = []
	var cup_counts: Array = []
	var up_moves: int = 0
	var down_moves: int = 0
	var emergency_total: int = 0
	var early_closed: int = 0
	var close_weeks: Array = []
	var age_ok: bool = true
	var age_player: String = ""
	var last_age: int = -1
	var probe_ok: bool = false
	var probe_detail: Dictionary = {}
	var injected: bool = false
	var pair_older: String = ""
	var double_error: String = ""
	while state.progress.seasons_completed < SEASONS:
		_play_week(league, state.season, state.week_index)
		var prepared: Dictionary = advance.prepare_playoffs(state.season, league)
		if not (_ok(prepared)):
			return _result_fail("入替戦の準備: " + str(prepared["error"]))
		if state.week.official_fixture_id != "":
			club_fixtures += 1
			var marked: Error = campaign.mark_match_completed(state, state.week.official_fixture_id)
			if marked != OK:
				return _result_fail("公式戦の完了を記録できない: " + str(JsonValue.integer(marked)))
		var advanced: CampaignAdvanceResult = campaign.advance_week(state)
		if not advanced.ok:
			return _result_fail("週を進められない: " + str(advanced.error))
		# 1季目の最後の週の前に、怪我（残り3週）と出場停止（残り1試合）を選手に付けます（締めをまたぐ確認のため）。
		if probe and not injected and state.season == 1 and state.week_index == WEEKS - 1:
			var keys: Array = state.player_campaign_states.keys()
			keys.sort()
			injected = _inject(state, str(keys[0]), rules.league_ids()[0])
		var closed: Dictionary = {}
		var closing: bool = false
		var close_season: int = state.season
		var close_week: int = state.week_index
		var before_memberships: Dictionary = league.league_memberships.duplicate(true)
		var regular: int = 0
		var cups: int = 0
		for fixture: Dictionary in league.fixtures:
			if fixture.get("fixture_type") == "REGULAR":
				regular += 1
			elif fixture.get("fixture_type") == "CUP":
				cups += 1
		if early:
			# 公式戦が済んでいなければ拒否され、何も変わりません。
			closed = advance.advance_season(state, league)
			closing = _ok(closed)
		if not closing and state.week_index == WEEKS:
			if renew:
				var renewed: String = _renew_all(transfer, state)
				if not renewed.is_empty():
					return _result_fail(renewed)
			closed = advance.advance_season(state, league)
			if not (_ok(closed)):
				return _result_fail("季を締められない: " + str(closed["error"]))
			closing = true
		if not closing:
			continue
		var player_ids: Array = state.player_campaign_states.keys()
		player_ids.sort()
		if age_player.is_empty() and not player_ids.is_empty():
			age_player = str(player_ids[0])
		if probe and close_season == 1:
			probe_detail = _probe_carry(state, env, rules.league_ids()[0], age_player)
		fixture_total += league.fixtures.size()
		regular_counts.append(regular)
		cup_counts.append(cups)
		close_weeks.append(close_week)
		if close_week < WEEKS:
			early_closed += 1
		emergency_total += (closed["emergency_renewals"] as Array).size()
		for team_value: Variant in before_memberships.keys():
			var team_id: String = str(team_value)
			var before_tier: int = rules.tier_of(str(before_memberships[team_id]))
			var after_tier: int = rules.tier_of(str(league.league_memberships.get(team_id, before_memberships[team_id])))
			if after_tier < before_tier:
				up_moves += 1
			elif after_tier > before_tier:
				down_moves += 1
		if not age_player.is_empty():
			var age_now: int = _age_of(state, age_player)
			if last_age >= 0 and age_now - last_age != WEEKS:
				age_ok = false
			last_age = age_now
		if close_season == 1:
			var stale: LeagueSeasonState = LeagueSeasonState.new()
			stale.year = 1
			pair_older = str(advance.check_pair(state, stale)["older"])
			double_error = str(advance.advance_season(state, league, close_season)["error"])
		if reload_season == state.progress.seasons_completed:
			var reloaded: Dictionary = _reload(state, league, choices)
			if not (_ok(reloaded)):
				return _result_fail(str(reloaded["error"]))
			state = reloaded["state"] as CampaignState
			league = reloaded["league"] as LeagueSeasonState
			services = _services(env)
			advance = services["advance"] as SeasonAdvanceService
			transfer = services["transfer"] as TransferService
			economy = services["economy"] as ClubEconomyService
			campaign = _campaign_for(env, league, transfer)
		var check: String = _season_check(state, league, transfer, rules, economy)
		if not check.is_empty():
			return _result_fail(check)
	probe_ok = _probe_ok(probe_detail)
	var digest: String = _digest(state, league)
	return {
		"ok": true, "error": "", "digest": digest, "season": state.season,
		"seasons_completed": state.progress.seasons_completed, "history_count": league.history.size(),
		"membership_count": state.progress.membership_history.size(), "fixture_total": fixture_total, "club_fixtures": club_fixtures,
		"regular_counts": regular_counts, "cup_counts": cup_counts, "up_moves": up_moves, "down_moves": down_moves,
		"emergency_total": emergency_total, "early_closed": early_closed, "close_weeks": close_weeks, "age_ok": age_ok,
		"probe_ok": probe_ok, "probe": probe_detail, "pair_older": pair_older, "double_error": double_error,
	}


# {
#   責務: [_inject: 選手に怪我（残り3週・最後の週に発生）と出場停止（残り1試合）を付けます（締めをまたぐ確認の試験用）]
#   処理: [1: 選手の状態を読む; 2: 怪我と停止の値を最後の週に合わせて書く; 3: 辞書へ書き戻す]
#   引数: [state: キャンペーンの状態（書き換える）; player_id: 選手ID; competition_id: 停止を付ける大会ID]
#   戻り値: [bool: 付けられた時は真]
# }
func _inject(state: CampaignState, player_id: String, competition_id: String) -> bool:
	var entry: Dictionary = state.player_campaign_states[player_id] as Dictionary
	var parsed: Dictionary = PlayerAvailabilityState.read(entry)
	if not (_ok(parsed)):
		return false
	var availability: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
	availability.injury_id = "sprain"
	availability.injury_weeks_remaining = 3
	availability.injury_week = WEEKS - 1
	availability.suspended_matches_by_competition = {competition_id: 1}
	availability.suspension_weeks_by_competition = {competition_id: WEEKS - 1}
	availability.write(entry)
	return true


# {
#   責務: [_probe_carry: 1季目の締めの後の状態で、怪我の残り週と出場停止が次の季の週で正しく減るかを作業用の複製で調べます]
#   処理: [1: 選手の怪我を残り3週・最後の週に付けた状態を作る; 2: 次の季の週0・1・2で怪我と停止を順に進める; 3: 残りと停止の推移を返す]
#   引数: [state: 1季目の締め後の状態（書き換えない）; env: 係数; competition_id: 大会ID; player_id: 選手ID]
#   戻り値: [Dictionary: {remaining（週ごとの残り週）, suspended（週ごとの停止の残り試合）, injured_after（3週目の終わりに怪我が残るか）}]
#   補足: [怪我と停止は締めの前に付けたものを想定するため、締めの後の状態に付けた値を使います（締め前に付けた値が締めで正しく戻されるかを確かめる）]
# }
func _probe_carry(state: CampaignState, env: Dictionary, competition_id: String, player_id: String) -> Dictionary:
	var fatigue: FatigueRules = env["fatigue"] as FatigueRules
	var copy: CampaignState = state.copy()
	var injury: InjuryService = InjuryService.new(fatigue)
	var suspension: SuspensionService = SuspensionService.new(fatigue)
	var played: Array[String] = [competition_id]
	var remaining: Array = []
	var suspended: Array = []
	var injured_after: bool = false
	for week: int in range(0, 3):
		var entry: Dictionary = copy.player_campaign_states[player_id] as Dictionary
		var availability: PlayerAvailabilityState = PlayerAvailabilityState.read(entry)["state"] as PlayerAvailabilityState
		injury.tick(availability, week)
		suspension.tick_week(availability, week, played)
		availability.write(entry)
		remaining.append(availability.injury_weeks_remaining)
		suspended.append(availability.suspended_in(competition_id))
		injured_after = availability.is_injured()
	return {"remaining": remaining, "suspended": suspended, "injured_after": injured_after}


# {
#   責務: [_probe_ok: 怪我と停止の推移が「残り3週→2→1→0で復帰、停止1試合は次の試合週で消化」になっているかを返します]
#   処理: [1: 怪我の残りが 2・1・0 か確かめる; 2: 停止が最初の週に0になったか確かめる; 3: 3週目の終わりに怪我が無いか確かめる]
#   引数: [detail: _probe_carry の結果]
#   戻り値: [bool: 正しければ真]
# }
func _probe_ok(detail: Dictionary) -> bool:
	if detail.is_empty():
		return false
	var remaining: Array = detail["remaining"] as Array
	var suspended: Array = detail["suspended"] as Array
	return remaining == [2, 1, 0] and (suspended[0] as int) == 0 and detail["injured_after"] == false


# {
#   責務: [_age_of: 選手のキャリアの年齢（週）を読みます]
#   処理: [1: 選手の状態からキャリアを読む; 2: 年齢の週数を返す]
#   引数: [state: キャンペーンの状態; player_id: 選手ID]
#   戻り値: [int: 年齢（週）]
# }
func _age_of(state: CampaignState, player_id: String) -> int:
	var entry: Dictionary = state.player_campaign_states[player_id] as Dictionary
	var parsed: Dictionary = PlayerCareerState.from_dictionary(player_id, entry[PlayerCareerState.DICTIONARY_KEY])
	return (parsed["career"] as PlayerCareerState).age_weeks


# {
#   責務: [_default_payload: 配布版の大会の設定を、変更して試せるように複製で読みます]
#   処理: [1: 配布版のJSONを読む; 2: 辞書として複製して返す]
#   引数: []
#   戻り値: [Dictionary: 配布版の大会の設定（読めない時は空）]
# }
func _default_payload() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CampaignCompetitionRules.DEFAULT_PATH))
	if not parsed is Dictionary:
		return {}
	return (parsed as Dictionary).duplicate(true)


# {
#   責務: [_check_cup_and_schedule_rules: カップの参加数と回戦数の組（全回戦）と日程の優先の設定を読込時に検査します]
#   処理: [1: 配布版が通りカップ優先が既定であることを確かめる; 2: 参加数が回戦数に合わない・奇数で組めない・優先の値が真偽値でない設定を拒否することを確かめる]
#   引数: []
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_cup_and_schedule_rules() -> void:
	var valid: Dictionary = CampaignCompetitionRules.from_payload(_default_payload())
	_expect(_ok(valid) and (valid["rules"] as CampaignCompetitionRules).cup_priority, "配布版の大会の設定は通り、カップ優先が既定になる")
	var cases: Array = [
		["参加数が回戦数に合わない（3）", "teams", 3],
		["参加数が回戦数に合わない（6）", "teams", 6],
		["全回戦で組めない（12・回戦2は途中で奇数）", "teams", 12],
		["参加数が無い", "teams", null],
		["回戦数を増やすと参加数が合わない", "rounds", 3],
	]
	for case_value: Variant in cases:
		var case_list: Array = case_value as Array
		var payload: Dictionary = _default_payload()
		var cup: Dictionary = (payload["cups"] as Array)[0] as Dictionary
		if case_list[2] == null:
			cup.erase(case_list[1] as String)
		else:
			cup[case_list[1] as String] = case_list[2]
		_expect(not _ok(CampaignCompetitionRules.from_payload(payload)), "拒否する: " + str(case_list[0]))
	var bad_priority: Dictionary = _default_payload()
	bad_priority["schedule"] = {"cup_priority": "yes"}
	_expect(not _ok(CampaignCompetitionRules.from_payload(bad_priority)), "カップ優先の値が真偽値でなければ拒否する")


# {
#   責務: [_check_schedule_rules: 次の季の日程で、ずらしが起きる・最終週を越えるとエラーになる・カップ優先の切り替えが効くことを確かめます]
#   処理: [1: カップ優先で日程を作り、配布版で試合がずれることを確かめる（カップ優先でない日程と比べる）; 2: 全てのリーグの試合が最終週までに収まることを確かめる; 3: 最終週が短い設定では理由付きで失敗することを確かめる; 4: カップ優先でない日程でもカップの試合が同じ週に二試合しないことを確かめる]
#   引数: [env: 係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_schedule_rules(env: Dictionary) -> void:
	var advance: SeasonAdvanceService = _advance_with(env, env["competition"] as CampaignCompetitionRules)
	var begun: Dictionary = advance.begin_league(CAMPAIGN_SEED, 1, _club_choices())
	if not (_ok(begun)):
		_expect(false, "日程の試験の初期化: " + str(begun["error"]))
		return
	var league: LeagueSeasonState = begun["league"] as LeagueSeasonState
	var ids: Array = league.league_memberships.keys()
	ids.sort()
	# 1部のリーグの全チーム（6つ）を参加チームにします。
	var cup_teams: Array = []
	for team_key: Variant in ids:
		if str(league.league_memberships[team_key]) == "playable_league_1":
			cup_teams.append(str(team_key))
	_expect(cup_teams.size() == 6, "1部から参加チームを6つ選べる（%d件）" % cup_teams.size())
	# 基準の日程（優先でない）から1部の試合がある週を一つ選び、カップの週をその週と次の週にします。
	var base_payload: Dictionary = _default_payload()
	base_payload["schedule"] = {"cup_priority": false}
	var base_rules: Dictionary = CampaignCompetitionRules.from_payload(base_payload)
	var base_sample: Dictionary = _advance_with(env, base_rules["rules"] as CampaignCompetitionRules).build_next_season_calendar(CAMPAIGN_SEED, 2, league.league_memberships, league.choices_by_id, {CUP_ID: cup_teams})
	_expect(_ok(base_sample), "基準の日程が作れる: " + str(base_sample["error"]))
	if not (_ok(base_sample)):
		return
	var league_week: int = -1
	for base_value: Variant in base_sample["fixtures"] as Array:
		var base_fixture: Dictionary = base_value as Dictionary
		if str(base_fixture["fixture_type"]) == "REGULAR" and str(base_fixture["league"]) == "playable_league_1" and league_week < 0:
			var candidate_week: int = CampaignCalendar.week_of_day(base_fixture["day"] as int)
			if candidate_week >= 1 and candidate_week <= 39:
				league_week = candidate_week
	var cup_weeks: Array = [league_week, league_week + 1]
	var payload_true: Dictionary = _default_payload()
	((payload_true["cups"] as Array)[0] as Dictionary)["calendar_weeks"] = cup_weeks
	var payload_false: Dictionary = payload_true.duplicate(true)
	payload_true["schedule"] = {"cup_priority": true}
	payload_false["schedule"] = {"cup_priority": false}
	var rules_true: Dictionary = CampaignCompetitionRules.from_payload(payload_true)
	var rules_false: Dictionary = CampaignCompetitionRules.from_payload(payload_false)
	_expect(_ok(rules_true) and _ok(rules_false), "カップの週を替えた大会の設定が通る")
	if not (_ok(rules_true) and _ok(rules_false)):
		return
	var priority: Dictionary = _advance_with(env, rules_true["rules"] as CampaignCompetitionRules).build_next_season_calendar(CAMPAIGN_SEED, 2, league.league_memberships, league.choices_by_id, {CUP_ID: cup_teams})
	_expect(_ok(priority), "カップ優先の次の季の日程が作れる: " + str(priority["error"]))
	if not (_ok(priority)):
		return
	var plain: Dictionary = _advance_with(env, rules_false["rules"] as CampaignCompetitionRules).build_next_season_calendar(CAMPAIGN_SEED, 2, league.league_memberships, league.choices_by_id, {CUP_ID: cup_teams})
	_expect(_ok(plain), "カップ優先でない次の季の日程が作れる: " + str(plain["error"]))
	if not (_ok(plain)):
		return
	var plain_days: Dictionary = {}
	for fixture_value: Variant in plain["fixtures"] as Array:
		var fixture: Dictionary = fixture_value as Dictionary
		plain_days[str(fixture["id"])] = fixture["day"]
	var shifted: int = 0
	var last_days: Dictionary = {}
	for definition_value: Variant in priority["definitions"] as Array:
		last_days[str((definition_value as Dictionary)["リーグ名"])] = (definition_value as Dictionary)["最終節日"] as int
	var inside: bool = true
	for fixture_value: Variant in priority["fixtures"] as Array:
		var fixture: Dictionary = fixture_value as Dictionary
		if str(fixture["fixture_type"]) != "REGULAR":
			continue
		if plain_days.has(str(fixture["id"])) and plain_days[str(fixture["id"])] != fixture["day"]:
			shifted += 1
		if (fixture["day"] as int) > (last_days[str(fixture["league"])] as int):
			inside = false
	_expect(shifted > 0, "カップの週が入るため、リーグの試合が後の週へずれる（%d件）" % shifted)
	_expect(inside, "ずらした試合も各リーグの最終週までに収まる")
	var short_payload: Dictionary = _default_payload()
	for league_value: Variant in short_payload["leagues"] as Array:
		(league_value as Dictionary)["calendar_weeks"] = [0, 2]
	var short_rules: Dictionary = CampaignCompetitionRules.from_payload(short_payload)
	if _ok(short_rules):
		var short_advance: SeasonAdvanceService = _advance_with(env, short_rules["rules"] as CampaignCompetitionRules)
		var short_built: Dictionary = short_advance.build_next_season_calendar(CAMPAIGN_SEED, 2, league.league_memberships, league.choices_by_id, {CUP_ID: cup_teams})
		_expect(not _ok(short_built) and str(short_built["error"]).contains("最終週までに収まりません"), "最終週に収まらない日程は理由付きで拒否する: " + str(short_built["error"]))
	else:
		_expect(false, "短い最終週の設定は読める: " + str(short_rules["error"]))


# {
#   責務: [_check_cup_fill: カップの参加枠の埋め方（前回優勝との重なりは繰り上げ、枠を超える時は拒否）を確かめます]
#   処理: [1: 前回優勝の枠を足した式で、重なる時に順位の次のチームで埋まることを確かめる; 2: 枠が1つの時に超えると理由付きで拒否されることを確かめる]
#   引数: [env: 係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_cup_fill(env: Dictionary) -> void:
	var tiers: Dictionary = {"playable_league_1": 1, "playable_league_2": 2, "playable_league_3": 3}
	var standings: Dictionary = {}
	for league_id: String in ["playable_league_1", "playable_league_2", "playable_league_3"]:
		var rows: Array = []
		for index: int in range(1, 7):
			rows.append({"team_id": "%s_%d" % [league_id, index], "name": "%s_%d" % [league_id, index]})
		standings[league_id] = rows
	var payload: Dictionary = _default_payload()
	var cup: Dictionary = (payload["cups"] as Array)[0] as Dictionary
	cup["qualification"] = {"any": [
		{"league_rank_at_most": {"competition_id": "playable_league_1", "rank": 2}},
		{"previous_cup_winner": {"competition_id": CUP_ID}},
	]}
	var loaded: Dictionary = CampaignCompetitionRules.from_payload(payload)
	_expect(_ok(loaded), "前回優勝の枠を足した大会の設定が読める: " + str(loaded["error"]))
	if not (_ok(loaded)):
		return
	var advance: SeasonAdvanceService = _advance_with(env, loaded["rules"] as CampaignCompetitionRules)
	var history: Dictionary = {"tier_by_competition": tiers, "previous_winners": {CUP_ID: "playable_league_1_3"}}
	var filled: Dictionary = advance._cup_teams(standings, history)
	var teams: Array = (filled.get("teams", {}) as Dictionary).get(CUP_ID, []) as Array
	_expect(_ok(filled) and teams.size() == 4 and teams.has("playable_league_1_3") and teams.has("playable_league_1_4"), "前回優勝が順位の枠と重なる時は次の順位で繰り上げて枠を埋める: " + str(filled.get("error", "")))
	var tight: Dictionary = _default_payload()
	var tight_cup: Dictionary = (tight["cups"] as Array)[0] as Dictionary
	tight_cup["qualification"] = cup["qualification"]
	tight_cup["rounds"] = 1
	tight_cup["teams"] = 2
	tight_cup["calendar_weeks"] = [12]
	var tight_rules: Dictionary = CampaignCompetitionRules.from_payload(tight)
	_expect(_ok(tight_rules), "枠が2の大会の設定が読める: " + str(tight_rules["error"]))
	if _ok(tight_rules):
		var tight_advance: SeasonAdvanceService = _advance_with(env, tight_rules["rules"] as CampaignCompetitionRules)
		var over: Dictionary = tight_advance._cup_teams(standings, {"tier_by_competition": tiers, "previous_winners": {CUP_ID: "playable_league_2_1"}})
		_expect(not _ok(over) and str(over["error"]).contains("参加枠を超えました"), "参加枠を超える時は理由付きで拒否する: " + str(over["error"]))


# {
#   責務: [_check_thresholds: 大会ごとの黄色カードの基準と支持率の倍率が、渡した時だけ規則の値より優先されることを確かめます]
#   処理: [1: 基準1を渡すと1枚で出場停止になる; 2: 基準を渡さないと規則の値のまま1枚では停止しない; 3: 支持率の倍率2を渡すと変化量が2倍になる]
#   引数: [env: 係数]
#   戻り値: [void: 条件を_expectで記録します]
# }
func _check_thresholds(env: Dictionary) -> void:
	var fatigue: FatigueRules = env["fatigue"] as FatigueRules
	var suspension: SuspensionService = SuspensionService.new(fatigue)
	var given: PlayerAvailabilityState = PlayerAvailabilityState.new()
	suspension.apply_card(given, "cup_probe", "YELLOW", 0, 1)
	_expect(given.suspended_in("cup_probe") > 0, "大会の黄色カードの基準を1と渡すと、1枚で出場停止になる")
	var default_state: PlayerAvailabilityState = PlayerAvailabilityState.new()
	suspension.apply_card(default_state, "cup_probe", "YELLOW", 0)
	_expect(default_state.suspended_in("cup_probe") == 0, "基準を渡さない時は規則の値のままで、1枚では出場停止にならない")
	var club_rules: ClubEconomyRules = env["club_rules"] as ClubEconomyRules
	var base: float = SupporterService.delta(club_rules, "win", 1.0, 1.0, "normal")
	var doubled: float = SupporterService.delta(club_rules, "win", 1.0, 1.0, "normal", 2.0)
	_expect(base != 0.0 and is_equal_approx(doubled, base * 2.0), "支持率の倍率2を渡すと変化量が2倍になる")


# {
#   責務: [_advance_with: 指定の大会の設定で季の窓口を作ります（規則だけ変えた試験に使います）]
#   処理: [1: 係数から移籍・経営・成長・出場停止の窓口を作る; 2: 指定の設定で季の窓口を作って返す]
#   引数: [env: 係数; rules: 大会の設定]
#   戻り値: [SeasonAdvanceService: 季の窓口]
# }
func _advance_with(env: Dictionary, rules: CampaignCompetitionRules) -> SeasonAdvanceService:
	return _services(env, rules)["advance"] as SeasonAdvanceService


# {
#   責務: [_play_week: 今週の試合（日が今週に入るもの）を仮の乱数の結果で消化します]
#   処理: [1: 今季で未消化の試合のうち、今週に入るものを順に選ぶ; 2: 種と試合IDから仮の得点を引く; 3: 結果を記録する]
#   引数: [league: リーグ状態（試合を書き換える）; season: 今季; week_index: 今週]
#   戻り値: [void: リーグの試合を書き換えます]
# }
func _play_week(league: LeagueSeasonState, season: int, week_index: int) -> void:
	for fixture_value: Variant in league.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if (fixture["year"] as int) != season or fixture.get("played", false) == true:
			continue
		if CampaignCalendar.week_of_day((fixture["day"] as int)) != week_index:
			continue
		var rng: RandomNumberGenerator = CampaignRandomStream.create(CAMPAIGN_SEED, season, week_index, StringName("result/" + str(fixture["id"])))
		LeagueSeasonProgress.record_result(league, fixture, rng.randi_range(0, 3), rng.randi_range(0, 3), false)


# {
#   責務: [_renew_all: 季末に切れる契約を全て更改し、切れる契約が残らないようにします]
#   処理: [1: 季末の処理を始める（何度呼んでも同じ）; 2: 切れる契約の選手ごとに、今の年俸で更改する; 3: 失敗の理由を返す]
#   引数: [transfer: 移籍の窓口; state: キャンペーンの状態]
#   戻り値: [String: 失敗の理由（成功なら空文字）]
# }
func _renew_all(transfer: TransferService, state: CampaignState) -> String:
	var begun: Dictionary = transfer.begin_season_end(state)
	if not (_ok(begun)):
		return "季末の処理を始められない: " + str(begun["error"])
	for player_id: String in transfer.list_season_end_contracts(state):
		var market: TransferMarketState = transfer.read_market(state)["market"] as TransferMarketState
		var salary: int = (market.contracts[player_id] as PlayerContract).salary
		var renewed: Dictionary = transfer.renew_contract(state, player_id, salary)
		if not (_ok(renewed)):
			return "更改できない: %s（%s）" % [player_id, str(renewed["error"])]
	return ""


# {
#   責務: [_season_check: 季を締めた後の整合（季と週・所属・記録の数・先発の人数・年俸の合計）を確かめます]
#   処理: [1: 季と週を確かめる; 2: 大会ごとのチーム数が設定どおりか確かめる; 3: クラブの契約の人数が先発の最低人数以上か確かめる; 4: 契約の年俸が負にならないか、確定の年俸の合計が契約の合計と一致するか確かめる; 5: 長期の記録の季の数を確かめる]
#   引数: [state: キャンペーンの状態; league: リーグ状態; transfer: 移籍の窓口; rules: 大会の設定; economy: 経営の窓口]
#   戻り値: [String: 問題の説明（無ければ空文字）]
# }
func _season_check(state: CampaignState, league: LeagueSeasonState, transfer: TransferService, rules: CampaignCompetitionRules, economy: ClubEconomyService) -> String:
	if state.week_index != 0 or league.year != state.season:
		return "季の切り替えが揃っていません"
	if not PromotionService.validate_memberships(rules, league.league_memberships).is_empty():
		return "所属が設定と一致しません"
	var market: TransferMarketState = transfer.read_market(state)["market"] as TransferMarketState
	var roster: int = 0
	var salary_total: int = 0
	for player_id: String in market.contracts.keys():
		var contract: PlayerContract = market.contracts[player_id] as PlayerContract
		if contract.club_id == state.club_id and contract.status != PlayerContract.STATUS_FREE_AGENT:
			roster += 1
			salary_total += contract.salary
			if contract.salary < 0:
				return "年俸が負になっています"
	if roster < transfer.rules().min_starters:
		return "クラブの人数が先発の最低人数を割りました: %d" % roster
	var club: ClubState = economy.read_club(state)["club"] as ClubState
	if club.committed_salary != salary_total:
		return "確定の年俸の合計が契約の合計と一致しません: %d と %d" % [club.committed_salary, salary_total]
	if state.progress.seasons_completed != state.season - 1:
		return "長期の記録の季の数が合いません"
	return ""


# {
#   責務: [_reload: 状態とリーグを保存の文字列にして読み直します（チームの選択データは外から渡すため、読み直しの後に入れ直します）]
#   処理: [1: キャンペーンを保存の形にして読む; 2: リーグを保存の形にして読む; 3: 選択データを入れ直す]
#   引数: [state: キャンペーンの状態; league: リーグ状態; choices: チームの選択データの一覧]
#   戻り値: [Dictionary: {ok, error, state, league}]
# }
func _reload(state: CampaignState, league: LeagueSeasonState, choices: Array) -> Dictionary:
	var campaign_text: String = JSON.stringify(CampaignSaveCodec.encode(state))
	var league_text: String = JSON.stringify(LeagueSaveCodec.encode(league, "reload"))
	var decoded_state: Dictionary = CampaignSaveCodec.decode(JSON.parse_string(campaign_text) as Dictionary)
	if not (_ok(decoded_state)):
		return {"ok": false, "error": "キャンペーンの読み直し: " + str(decoded_state["error"]), "state": null, "league": null}
	var decoded_league: Dictionary = LeagueSaveCodec.decode(JSON.parse_string(league_text) as Dictionary, {}, "reload")
	if not (_ok(decoded_league)):
		return {"ok": false, "error": "リーグの読み直し: " + str(decoded_league.get("error", "")), "state": null, "league": null}
	var restored: LeagueSeasonState = decoded_league["state"] as LeagueSeasonState
	restored.choices_by_id = league.choices_by_id.duplicate(true)
	restored.team_choices = choices.duplicate(true)
	return {"ok": true, "error": "", "state": decoded_state["state"], "league": restored}


# {
#   責務: [_digest: キャンペーンとリーグの保存の内容を、数値の表記の差（1144 と 1144.0）を除いて文字列にします]
#   処理: [1: キャンペーンの保存の辞書を作る; 2: リーグの保存の辞書を作る; 3: 整数と同じ値の実数を整数に直して文字列にする]
#   引数: [state: キャンペーンの状態; league: リーグ状態]
#   戻り値: [String: 比べるための文字列]
#   補足: [読み直しで実数になった値は数値として同じなので、表記だけの差は結果の差として扱いません]
# }
func _digest(state: CampaignState, league: LeagueSeasonState) -> String:
	var campaign: Variant = _canonical(CampaignSaveCodec.encode(state))
	var league_saved: Variant = _canonical(LeagueSaveCodec.encode(league, "digest"))
	return JSON.stringify(campaign) + "|" + JSON.stringify(league_saved)


# {
#   責務: [_canonical: 値の中の整数と同じ値の実数を整数に直した複製を返します]
#   処理: [1: 辞書と配列は中身を再帰的に写す; 2: 実数で整数と同じ値なら整数にする; 3: それ以外はそのまま返す]
#   引数: [value: 変換する値]
#   戻り値: [Variant: 変換後の値]
# }
func _canonical(value: Variant) -> Variant:
	if value is Dictionary:
		var result: Dictionary = {}
		for key: Variant in (value as Dictionary).keys():
			result[key] = _canonical((value as Dictionary)[key])
		return result
	if value is Array:
		var items: Array = []
		for item: Variant in value as Array:
			items.append(_canonical(item))
		return items
	if value is float and is_finite(value as float) and floorf(value as float) == (value as float):
		return JsonValue.integer(value)
	return value


# {
#   責務: [_campaign_for: 本物の週の段階（移籍・出場可否・疲労・自律の成長）を差し込んだ進行の窓口を作ります]
#   処理: [1: 移籍・疲労・成長の窓口を係数から作る; 2: 段階の名前と段階の組を並べる; 3: カレンダーと一緒に進行の窓口を返す]
#   引数: [env: 係数の一式; league: 公式戦を読む今季の日程; transfer: 移籍の窓口]
#   戻り値: [CampaignService: 段階を差し込んだ進行の窓口]
# }
func _campaign_for(env: Dictionary, league: LeagueSeasonState, transfer: TransferService) -> CampaignService:
	var fatigue: FatigueRules = env["fatigue"] as FatigueRules
	var growth: PlayerGrowthService = PlayerGrowthService.new(env["growth"] as GrowthCurveCatalog)
	var phases: Dictionary = {
		&"negotiation": TransferWeekPhase.new(transfer),
		&"availability": AvailabilityWeekPhase.new(fatigue),
		&"fatigue_recovery": FatigueWeekPhase.new(fatigue),
		&"autonomous_training": PlayerGrowthWeekPhase.new(growth),
	}
	return CampaignService.new(CampaignCalendar.new(league), phases)


# {
#   責務: [_services: 試験で使う窓口の一式を係数から作ります（季の窓口には疲労の係数と成長の窓口も渡します）]
#   処理: [1: 経営・課題・成長・移籍・出場停止の窓口を作る; 2: 大会の設定（省略時は配布版）で季の窓口を作る; 3: 名前を付けた辞書で返す]
#   引数: [env: 係数の一式; rules: 大会の設定（省略時は env の大会の設定）]
#   戻り値: [Dictionary: economy・training・transfer・suspension・advance]
# }
func _services(env: Dictionary, rules: CampaignCompetitionRules = null) -> Dictionary:
	var economy: ClubEconomyService = ClubEconomyService.new(env["club_rules"] as ClubEconomyRules)
	var training: TrainingService = TrainingService.new(CampaignService.new(null), env["recipes"] as TrainingRecipeCatalog)
	var growth: PlayerGrowthService = PlayerGrowthService.new(env["growth"] as GrowthCurveCatalog)
	var transfer: TransferService = TransferService.new(env["transfer_rules"] as TransferRules, economy, training, growth)
	var fatigue: FatigueRules = env["fatigue"] as FatigueRules
	var suspension: SuspensionService = SuspensionService.new(fatigue)
	var chosen: CampaignCompetitionRules = rules if rules != null else env["competition"] as CampaignCompetitionRules
	var advance: SeasonAdvanceService = SeasonAdvanceService.new(chosen, transfer, suspension, fatigue, growth)
	return {"economy": economy, "training": training, "transfer": transfer, "suspension": suspension, "advance": advance}


# {
#   責務: [_load_env: 試験に必要な係数と大会の設定を読みます]
#   処理: [1: 配布版の係数・課題・成長・大会の設定を読む; 2: 失敗が一つでもあれば空を返す]
#   引数: []
#   戻り値: [Dictionary: 係数の一式（失敗時は空）]
# }
func _load_env() -> Dictionary:
	var transfer: Dictionary = TransferRules.load_from_path(TransferRules.DEFAULT_PATH)
	var club: Dictionary = ClubEconomyRules.load_from_path(ClubEconomyRules.DEFAULT_PATH)
	var fatigue: Dictionary = FatigueRules.load_from_path(FatigueRules.DEFAULT_PATH)
	var cohesion: Dictionary = CohesionRules.load_from_path(CohesionRules.DEFAULT_PATH)
	var growth: Dictionary = GrowthCurveCatalog.load_from_path(GrowthCurveCatalog.DEFAULT_PATH)
	var tasks: Dictionary = TrainingTaskCatalog.load_from_path(TrainingTaskCatalog.DEFAULT_PATH)
	var recipes: Dictionary = {}
	if tasks.get("ok", false) == true:
		recipes = TrainingRecipeCatalog.load_from_path(TrainingRecipeCatalog.DEFAULT_PATH, tasks["catalog"] as TrainingTaskCatalog)
	var competition: Dictionary = CampaignCompetitionRules.load_from_path(CampaignCompetitionRules.DEFAULT_PATH)
	for loaded: Dictionary in [transfer, club, fatigue, cohesion, growth, tasks, recipes, competition]:
		if not (loaded.get("ok", false) == true):
			print("  係数の読込に失敗: " + str(loaded.get("error", "")))
			return {}
	return {
		"transfer_rules": transfer["rules"], "club_rules": club["rules"], "fatigue": fatigue["rules"],
		"cohesion": cohesion["rules"], "growth": growth["catalog"], "recipes": recipes["catalog"],
		"competition": competition["rules"],
	}


# {
#   責務: [_club_choices: 試験のチームの一覧を作ります（先頭は実在のクラブ、残りは名前だけの仮のチーム）]
#   処理: [1: 配布版のチームの先頭を取る; 2: 残り17件を仮のチームにする]
#   引数: []
#   戻り値: [Array: チームの選択データの一覧]
# }
func _club_choices() -> Array:
	var teams: Array = AiEvaluatorTeams.team_choices()
	var choices: Array = [teams[0] as Dictionary]
	choices.append_array(_synthetic_choices(17))
	return choices


# {
#   責務: [_synthetic_choices: 名前だけの仮のチームを指定の数だけ作ります]
#   処理: [1: cpu01 から順に ID と名前を付ける]
#   引数: [count: 作る数]
#   戻り値: [Array: チームの選択データの一覧]
# }
func _synthetic_choices(count: int) -> Array:
	var result: Array = []
	for index: int in count:
		var team_id: String = "cpu%02d" % (index + 1)
		result.append({"id": team_id, "name": "仮チーム %s" % team_id, "short": team_id})
	return result


# {
#   責務: [_payload: 配布版の設定のJSONを読み、改変できる辞書を返します]
#   処理: [1: 配布版のファイルを解析する]
#   引数: []
#   戻り値: [Dictionary: 設定の辞書（改変して使う）]
# }
func _payload() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(CampaignCompetitionRules.DEFAULT_PATH)) as Dictionary


# {
#   責務: [_two_tier_payload: 二階層（各6チーム）の設定を作ります]
#   処理: [1: 上の大会の降格と下の大会の昇格に同じ枠を入れる; 2: カップは置かない]
#   引数: [direct: 直接の枠; playoff: 入替戦の枠]
#   戻り値: [Dictionary: 設定の辞書]
# }
func _two_tier_payload(direct: int, playoff: int) -> Dictionary:
	return {
		"format_version": 1,
		"leagues": [
			{"id": "l1", "type": "league", "tier": 1, "teams": 6, "rounds": "home_away",
				"promotion": {"direct": 0, "playoff": 0, "target_competition_id": ""},
				"relegation": {"direct": direct, "playoff": playoff, "target_competition_id": "l2"},
				"calendar_weeks": [0, 40], "yellow_card_threshold": 4, "supporter_multiplier": 1.0},
			{"id": "l2", "type": "league", "tier": 2, "teams": 6, "rounds": "home_away",
				"promotion": {"direct": direct, "playoff": playoff, "target_competition_id": "l1"},
				"relegation": {"direct": 0, "playoff": 0, "target_competition_id": ""},
				"calendar_weeks": [0, 40], "yellow_card_threshold": 4, "supporter_multiplier": 1.0},
		],
		"cups": [],
	}


# {
#   責務: [_rows: 順位表の行（team_id と name）を作ります]
#   処理: [1: prefix と番号から ID を作り、順位の高い順に並べる]
#   引数: [prefix: IDの接頭辞; count: 行数]
#   戻り値: [Array: 行の辞書の配列]
# }
func _rows(prefix: String, count: int) -> Array:
	var rows: Array = []
	for index: int in count:
		rows.append({"team_id": "%s%d" % [prefix, index + 1], "name": "%s%d" % [prefix, index + 1]})
	return rows


# {
#   責務: [_memberships_of: 二つの大会の所属の辞書を作ります]
#   処理: [1: 一つ目の大会の所属を入れる; 2: 二つ目の大会の所属を入れる]
#   引数: [first_ids: 一つ目の大会のチーム; first_league: 一つ目の大会ID; second_ids: 二つ目の大会のチーム; second_league: 二つ目の大会ID]
#   戻り値: [Dictionary: チームIDから大会IDの辞書]
# }
func _memberships_of(first_ids: Array, first_league: String, second_ids: Array, second_league: String) -> Dictionary:
	var result: Dictionary = {}
	for team_id: Variant in first_ids:
		result[str(team_id)] = first_league
	for team_id: Variant in second_ids:
		result[str(team_id)] = second_league
	return result


# {
#   責務: [_fixture_list: 日程を比べるための、試合の並びのまとまりを作ります]
#   処理: [1: 試合の ID・日・相手を順に集める]
#   引数: [league: リーグ状態]
#   戻り値: [Array: 試合の要約の配列]
# }
func _fixture_list(league: LeagueSeasonState) -> Array:
	var result: Array = []
	for fixture_value: Variant in league.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		result.append([str(fixture["id"]), (fixture["day"] as int), str(fixture["home_id"]), str(fixture["away_id"])])
	return result


# {
#   責務: [_result_fail: 通しの失敗の結果を作ります]
#   処理: [1: ok を偽にし、理由を入れる]
#   引数: [message: 理由]
#   戻り値: [Dictionary: 失敗の結果]
# }
func _result_fail(message: String) -> Dictionary:
	return {"ok": false, "error": message, "digest": "", "season": 0, "seasons_completed": 0, "history_count": 0, "membership_count": 0, "fixture_total": 0, "club_fixtures": 0}


# {
#   責務: [_ok: 結果の辞書の ok の値を真偽で返します]
#   処理: [1: ok の値が true と等しいかを返す]
#   引数: [result: ok を持つ結果の辞書]
#   戻り値: [bool: 成功ならtrue]
# }
func _ok(result: Dictionary) -> bool:
	return result.get("ok", false) == true


# {
#   責務: [_expect: 条件を一つ検査し、満たさない時は理由を表示して失敗の数を増やします]
#   処理: [1: 検査の数を増やす; 2: 条件が偽なら失敗の数を増やし理由を表示する]
#   引数: [condition: 満たすべき条件（真偽の値）; message: 理由の文言]
#   戻り値: [void: 検査の結果を記録します]
# }
func _expect(condition: Variant, message: String) -> void:
	_assertions += 1
	if not (condition == true):
		_failures += 1
		print("  失敗: " + message)
