# {
#   責務: [SeasonAdvanceService: 季を次の季へ進める唯一の窓口です。順位の確定・昇降格・入替戦・カップの回戦・クラブと契約の締め・警告と今季の集計のリセット・次の季の日程・季と週の更新を、この順番で行います]
#   フィールド: [_rules: 大会の設定（検証済み）; _transfer: 移籍の窓口（季末の契約と経営の締めに使う）; _suspension: 出場停止の窓口（警告のリセットに使う）]
#   補足: [季末の処理の順番は次の通り。1: 未消化の公式戦が無いことの確認; 2: 順位の確定; 3: 直接の昇降格; 4: 入替戦の結果による所属の確定; 5: 次の季の日程とカップの参加チームの作成; 6: クラブと契約の締め（TransferService.close_season）; 7: 警告の累積と今季の集計のリセット; 8: 季の記録（CampaignProgress）; 9: 季と週の更新。作業用の複製とリーグの計算結果を全て作ってから、成功した時だけ反映します]
# }
class_name SeasonAdvanceService
extends RefCounted

const SCHEDULE_SUBSYSTEM: String = "league/schedule/"
const WEEK_DAYS: int = 7

var _rules: CampaignCompetitionRules = null
var _transfer: TransferService = null
var _suspension: SuspensionService = null
# 飛ばした週の怪我・疲労・年齢を進めるための係数とキャリアの窓口。
var _fatigue_rules: FatigueRules = null
var _growth: PlayerGrowthService = null


# {
#   責務: [_init: 大会の設定と三つの窓口を受け取って保持します]
#   処理: [1: 設定・移籍・出場停止の窓口を保持する; 2: 疲労の係数と成長の窓口を保持する]
#   引数: [rules: 大会の設定（検証済み）; transfer: 移籍の窓口; suspension: 出場停止の窓口; fatigue_rules: 疲労・怪我の係数（飛ばした週の回復に使う）; growth: 成長の窓口（飛ばした週の年齢に使う）]
#   戻り値: [void: 窓口を作ります]
# }
func _init(rules: CampaignCompetitionRules, transfer: TransferService, suspension: SuspensionService, fatigue_rules: FatigueRules, growth: PlayerGrowthService) -> void:
	_rules = rules
	_transfer = transfer
	_suspension = suspension
	_fatigue_rules = fatigue_rules
	_growth = growth


# {
#   責務: [begin_league: 最初の季のリーグ状態を、チームの一覧と設定から作ります（所属はチームIDの順で割り当てます）]
#   処理: [1: 所属をチームIDの順で割り当てる; 2: begin_league_placed へ渡す]
#   引数: [campaign_seed: キャンペーンの種; season: 最初の季（1以上）; team_choices: チームの選択データの一覧（id と name を持つ）]
#   戻り値: [Dictionary: {ok, league（新しいリーグ状態。失敗時は null）, error}]
#   副作用: [無し（新しいリーグ状態を返すだけです）]
# }
func begin_league(campaign_seed: int, season: int, team_choices: Array) -> Dictionary:
	var team_ids: Array = []
	for raw: Variant in team_choices:
		team_ids.append(str((raw as Dictionary).get("id", "")))
	var initial: Dictionary = PromotionService.initial_memberships(_rules, team_ids)
	if not (initial["ok"] as bool):
		return _fail(str(initial["error"]))
	return begin_league_placed(campaign_seed, season, team_choices, initial["memberships"] as Dictionary)


# {
#   責務: [begin_league_placed: 所属を呼び出し側が決めた最初の季のリーグ状態を作ります（新規クラブの配置など、チームIDの順と違う所属に使います）]
#   処理: [1: チームIDの重複を確かめ、選択データを辞書にする; 2: 所属の検証（大会ごとのクラブ数・設定にない大会・所属の欠け）を行う; 3: 最初の季は順位表が無いので、所属から参加資格を求める; 4: 次の季の日程を作る; 5: リーグ状態を組み立てる]
#   引数: [campaign_seed: キャンペーンの種; season: 最初の季（1以上）; team_choices: チームの選択データの一覧（id と name を持つ）; memberships: チームIDから大会IDへの所属（チームの一覧と同じ集合であること）]
#   戻り値: [Dictionary: {ok, league（新しいリーグ状態。失敗時は null）, error}]
#   副作用: [無し（新しいリーグ状態を返すだけです）]
#   補足: [所属の数が大会の設定と合わない・一覧に無いチームがある時は失敗として返します]
# }
func begin_league_placed(campaign_seed: int, season: int, team_choices: Array, memberships: Dictionary) -> Dictionary:
	var choices_by_id: Dictionary = {}
	var team_ids: Array = []
	for raw: Variant in team_choices:
		var choice: Dictionary = raw as Dictionary
		var team_id: String = str(choice.get("id", ""))
		if team_id.is_empty() or choices_by_id.has(team_id):
			return _fail("チームIDが空か重複しています: " + team_id)
		choices_by_id[team_id] = choice
		team_ids.append(team_id)
	if memberships.size() != team_ids.size():
		return _fail("所属の数がチームの数と一致しません")
	for team_id: String in team_ids:
		if not memberships.has(team_id):
			return _fail("所属のないチームがあります: " + team_id)
	# 階層ごとのクラブ数が大会の設定と一致するかを確かめます（数が違うと日程と昇降格が崩れるため）。
	var counts: Dictionary = {}
	for team_id: String in team_ids:
		var league_id: String = str(memberships[team_id])
		counts[league_id] = JsonValue.integer(counts.get(league_id, 0)) + 1
	for definition: Dictionary in _rules.leagues:
		var league_id: String = str(definition["id"])
		if JsonValue.integer(counts.get(league_id, 0)) != JsonValue.integer(definition["teams"]):
			return _fail("大会のクラブ数が設定と一致しません: " + league_id)
	if counts.size() != _rules.leagues.size():
		return _fail("設定にない大会の所属があります")
	var standings: Dictionary = _sorted_standings(memberships, choices_by_id)
	var cups: Dictionary = _cup_teams(standings, {"tier_by_competition": _tiers(), "previous_winners": {}})
	if not (cups["ok"] as bool):
		return _fail(str(cups["error"]))
	var built: Dictionary = build_next_season_calendar(campaign_seed, season, memberships, choices_by_id, cups["teams"] as Dictionary)
	if not (built["ok"] as bool):
		return _fail(str(built["error"]))
	var league: LeagueSeasonState = LeagueSeasonState.new()
	league.year = season
	league.day = 1
	league.definitions = built["definitions"] as Array
	league.choices_by_id = choices_by_id
	league.team_choices = team_choices.duplicate(true)
	league.league_memberships = memberships.duplicate(true)
	league.league_participations = _participations(memberships)
	league.fixtures = built["fixtures"] as Array
	league.team_signature = league.current_signature()
	return {"ok": true, "league": league, "error": ""}


# {
#   責務: [build_next_season_calendar: 季の所属と参加チームから、リーグのレギュラー日程とカップの1回戦（と次の回戦の週の空け）を作ります]
#   処理: [1: 所属を検証する; 2: 入替戦の週を求め、それより前だけに日程を置く; 3: 大会ごとに種と季から決まる順でチームを並べ、既存の日程の作り方（LeagueScheduleRules.build_regular_fixtures）で作る; 4: カップの1回戦を作り、全回戦の週は参加チーム全員について空ける; 5: リーグの試合を、同じチームが同じ週に二試合にならないよう次の空いた週へずらす（カップを優先）; 6: 同じ週の二試合が無いか最後に確かめる]
#   引数: [campaign_seed: キャンペーンの種; season: 作る季（年）; memberships: チームIDから大会IDへの所属; choices_by_id: チームIDから選択データ（名前を使う）; cup_teams: カップIDから参加チームIDの配列]
#   戻り値: [Dictionary: {ok, fixtures（試合辞書の配列）, definitions（大会の定義の配列）, error}]
#   副作用: [無し]
#   補足: [リーグの試合を動かせるのは入替戦の週より前の日だけです。ずらしても季の上限を超える時は失敗として返します]
# }
func build_next_season_calendar(campaign_seed: int, season: int, memberships: Dictionary, choices_by_id: Dictionary, cup_teams: Dictionary) -> Dictionary:
	var checked: String = PromotionService.validate_memberships(_rules, memberships)
	if not checked.is_empty():
		return _fail(checked)
	var playoff_week: int = CampaignCalendar.week_of_day(LeagueScheduleRules.promotion_playoff_day(season))
	var names: Dictionary = {}
	for team_value: Variant in choices_by_id.keys():
		names[team_value] = (choices_by_id[team_value] as Dictionary).get("name", team_value)
	var definitions: Array = []
	var leagues: Array = []
	# 各リーグの最終日（calendar_weeks の最終週の終わり）。ずらした試合はこの日までに収めます。
	var limits: Dictionary = {}
	for league_id: String in _rules.league_ids():
		var team_ids: Array = []
		var keys: Array = memberships.keys()
		keys.sort()
		for team_value: Variant in keys:
			if str(memberships[team_value]) == league_id:
				team_ids.append(str(team_value))
		# 並び順は種と季と大会IDから決めるため、同じ種なら同じ日程になります。
		var rng: RandomNumberGenerator = CampaignRandomStream.create(campaign_seed, season, 0, StringName(SCHEDULE_SUBSYSTEM + league_id))
		_shuffle(team_ids, rng)
		var weeks: Array = _rules.definition(league_id)["calendar_weeks"] as Array
		var definition: Dictionary = {
			"リーグ名": league_id, "表示色": "", "開幕日": JsonValue.integer(weeks[0]) * WEEK_DAYS + 1,
			"最終節日": (JsonValue.integer(weeks[1]) + 1) * WEEK_DAYS, "上位リーグ": "",
		}
		definitions.append(definition)
		limits[league_id] = definition["最終節日"] as int
		leagues.append({"name": league_id, "team_ids": team_ids, "definition": definition})
	var regular: Array = LeagueScheduleRules.build_regular_fixtures(season, leagues, names, memberships)
	var occupied: Dictionary = {}
	var cup_fixtures: Array = []
	for cup: Dictionary in _rules.cups:
		var cup_id: String = str(cup["id"])
		var teams: Array = (cup_teams.get(cup_id, []) as Array).duplicate()
		teams.sort()
		var weeks: Array = cup["calendar_weeks"] as Array
		if teams.is_empty() or teams.size() % 2 != 0:
			return _fail("カップの参加チームは1以上の偶数にしてください: " + cup_id)
		for week_value: Variant in weeks:
			if JsonValue.integer(week_value) >= playoff_week:
				return _fail("カップの週が入替戦の週と重なります: " + cup_id)
			# カップ優先の時だけ、カップの週を先に全チームで確保します（リーグの試合は後の週へずらします）。
			if _rules.cup_priority:
				for team_value: Variant in teams:
					_mark(occupied, str(team_value), JsonValue.integer(week_value))
		for match_index: int in floori(teams.size() * 0.5):
			var home_id: String = str(teams[match_index * 2])
			var away_id: String = str(teams[match_index * 2 + 1])
			cup_fixtures.append({
				"id": "season%d:CUP:%s:R1:M%d" % [season, cup_id, match_index + 1],
				"year": season, "league": "", "cup": cup_id, "round": 1,
				"day": JsonValue.integer(weeks[0]) * WEEK_DAYS + 1, "home_id": home_id, "away_id": away_id,
				"home_name": names.get(home_id, home_id), "away_name": names.get(away_id, away_id),
				"fixture_type": "CUP", "played": false, "home_score": null, "away_score": null, "watched": false,
			})
	regular.sort_custom(_by_day_then_id)
	for fixture: Dictionary in regular:
		var home_id: String = str(fixture["home_id"])
		var away_id: String = str(fixture["away_id"])
		var week: int = CampaignCalendar.week_of_day(JsonValue.integer(fixture["day"]))
		var offset: int = (JsonValue.integer(fixture["day"]) - 1) % WEEK_DAYS
		var placed: bool = false
		var limit_day: int = limits.get(str(fixture.get("league", "")), 0) as int
		for shift: int in range(0, 60):
			var target_week: int = week + shift
			var target_day: int = target_week * WEEK_DAYS + offset + 1
			if target_day > limit_day:
				break
			if _is_free(occupied, home_id, target_week) and _is_free(occupied, away_id, target_week):
				fixture["day"] = target_day
				_mark(occupied, home_id, target_week)
				_mark(occupied, away_id, target_week)
				placed = true
				break
		if not placed:
			return _fail("リーグの試合が大会の最終週までに収まりません: " + str(fixture["id"]))
	# カップ優先でない時は、リーグの試合を置いた後に、カップの試合を空いている週へ置きます（同じ週に二試合はさせません）。
	if not _rules.cup_priority:
		for cup_fixture: Dictionary in cup_fixtures:
			var cup_weeks: Array = _rules.definition(str(cup_fixture["cup"]))["calendar_weeks"] as Array
			var home: String = str(cup_fixture["home_id"])
			var away: String = str(cup_fixture["away_id"])
			var cup_placed: bool = false
			for week_value: Variant in cup_weeks:
				var cup_week: int = JsonValue.integer(week_value)
				if _is_free(occupied, home, cup_week) and _is_free(occupied, away, cup_week):
					cup_fixture["day"] = cup_week * WEEK_DAYS + 1
					_mark(occupied, home, cup_week)
					_mark(occupied, away, cup_week)
					cup_placed = true
					break
			if not cup_placed:
				return _fail("カップの試合をリーグの後の空いた週に置けません: " + str(cup_fixture["id"]))
	var fixtures: Array = cup_fixtures + regular
	var seen: Dictionary = {}
	for fixture: Dictionary in fixtures:
		for team_id: String in [str(fixture["home_id"]), str(fixture["away_id"])]:
			var key: String = "%s@%d" % [team_id, CampaignCalendar.week_of_day(JsonValue.integer(fixture["day"]))]
			if seen.has(key):
				return _fail("同じ週に同じチームが二試合あります: " + key)
			seen[key] = true
	return {"ok": true, "fixtures": fixtures, "definitions": definitions, "error": ""}


# {
#   責務: [prepare_playoffs: 通常の日程が済んだ後に入替戦を作り、カップの次の回戦を作ります（何度呼んでも作りすぎません）]
#   処理: [1: 季が一致するか確かめる; 2: 通常の日程が全て済んでいれば、入替戦が未作成の時だけ作る; 3: 各カップで直前の回戦が全て済み次の回戦が無い時だけ、勝者で次の回戦を作る; 4: 追加した試合だけをリーグへ足す]
#   引数: [season: 季（リーグの年と一致させる）; league: リーグ状態（試合を追加する）]
#   戻り値: [Dictionary: {ok, created（追加した試合数）, error}]
#   副作用: [成功し、追加があった時だけ league.fixtures を増やし、保存を要求します]
#   補足: [通常の日程が未消化の間は何もせず ok で 0 件を返します。入替戦は季末の順位が確定した後に作るため、advance_season の前に呼びます]
# }
func prepare_playoffs(season: int, league: LeagueSeasonState) -> Dictionary:
	if league == null or league.year != season:
		return _fail("リーグの年と季が一致しません")
	var additions: Array = []
	if _regular_all_played(league, season):
		if _fixtures_of(league, season, "PLAYOFF").is_empty():
			var built: Dictionary = PromotionService.build_playoff(_rules, _tables(league), season)
			if not (built["ok"] as bool):
				return _fail(str(built["error"]))
			additions.append_array(built["fixtures"] as Array)
	for cup: Dictionary in _rules.cups:
		var cup_id: String = str(cup["id"])
		var rounds: int = JsonValue.integer(cup["rounds"])
		var weeks: Array = cup["calendar_weeks"] as Array
		for round_number: int in range(1, rounds):
			if not _cup_round(league, season, cup_id, round_number + 1).is_empty():
				continue
			var current: Array = _cup_round(league, season, cup_id, round_number)
			if current.is_empty():
				break
			var all_played: bool = true
			for fixture: Dictionary in current:
				if fixture.get("played", false) != true:
					all_played = false
			if not all_played:
				break
			if current.size() % 2 != 0:
				return _fail("カップの勝者の人数が奇数です: " + cup_id)
			for match_index: int in floori(current.size() * 0.5):
				var left: Dictionary = current[match_index * 2] as Dictionary
				var right: Dictionary = current[match_index * 2 + 1] as Dictionary
				var left_winner: String = _winner(left)
				var right_winner: String = _winner(right)
				additions.append({
					"id": "season%d:CUP:%s:R%d:M%d" % [season, cup_id, round_number + 1, match_index + 1],
					"year": season, "league": "", "cup": cup_id, "round": round_number + 1,
					"day": JsonValue.integer(weeks[round_number]) * WEEK_DAYS + 1, "home_id": left_winner, "away_id": right_winner,
					"home_name": left_winner, "away_name": right_winner,
					"fixture_type": "CUP", "played": false, "home_score": null, "away_score": null, "watched": false,
				})
	if additions.is_empty():
		return {"ok": true, "created": 0, "error": ""}
	for fixture: Variant in additions:
		league.fixtures.append(fixture)
	league.request_save()
	return {"ok": true, "created": additions.size(), "error": ""}


# {
#   責務: [advance_season: 季末の処理を一度に行い、キャンペーンの季と週と、リーグの次の季を更新します]
#   処理: [1: 季が一致し未締めであることを確かめる; 2: 未消化の公式戦・入替戦・カップの決勝が無いか確かめる; 3: 順位を確定し直接の昇降格を決める; 4: 入替戦の結果で所属を確定する; 5: 次の季の日程とカップの参加を作る; 6: 作業用の複製で契約の締めと警告・集計のリセットと季の記録を行う; 7: 季と週を次の季へ進め、成功した時だけ反映する]
#   引数: [state: キャンペーンの状態（成功時に季と週を書き換える）; league: リーグ状態（成功時に次の季へ切り替える）]
#   戻り値: [Dictionary: {ok, error, season（締めた季）, next_season, moves（直接の昇降格）, swaps（入替戦の結果）, cup_winners（カップIDから優勝チーム）, next_fixture_id（次の季の最初の公式戦）, close（契約の締めの結果）}]
#   副作用: [成功した時だけ、状態・リーグ・移籍市場・経営の状態を一度に書き換えます。失敗時は何も変えません]
#   補足: [同じ季は二度締めません（締めた後は季が進むため、二回目は年の不一致か未消化で拒否されます）]
# }
func advance_season(state: CampaignState, league: LeagueSeasonState, closing_season: int = -1) -> Dictionary:
	if state == null or league == null:
		return _fail("状態かリーグがありません")
	# 締める季を指定した時は、今の季と一致することを確かめます（既に締めた季を指定すると締め済みとして拒否します）。
	if closing_season >= 0 and closing_season < state.season:
		return _fail("季 %d は既に締め済みです（今の季は %d です）" % [closing_season, state.season])
	if closing_season >= 0 and closing_season != state.season:
		return _fail("締める季 %d が今の季 %d と一致しません" % [closing_season, state.season])
	var paired: Dictionary = check_pair(state, league)
	if not (paired["ok"] as bool):
		return _fail(str(paired["error"]))
	var season: int = state.season
	if state.progress.seasons_completed != season - 1:
		return _fail("この季は既に締め済みです（同じ季は一度だけ締められます）")
	var gate: String = _season_gate(league, season)
	if not gate.is_empty():
		return _fail(gate)
	var memberships: Dictionary = league.league_memberships.duplicate(true)
	var checked: String = PromotionService.validate_memberships(_rules, memberships)
	if not checked.is_empty():
		return _fail(checked)
	var tables: Dictionary = _tables(league)
	var direct: Dictionary = PromotionService.resolve_season_membership(_rules, tables, memberships)
	if not (direct["ok"] as bool):
		return _fail(str(direct["error"]))
	var playoffs: Array = _fixtures_of(league, season, "PLAYOFF")
	var resolved: Dictionary = PromotionService.resolve_playoff_results(_rules, playoffs, direct["memberships"] as Dictionary)
	if not (resolved["ok"] as bool):
		return _fail(str(resolved["error"]))
	var next_memberships: Dictionary = resolved["memberships"] as Dictionary
	var club_id: String = state.club_id
	var club_league: String = str(memberships.get(club_id, ""))
	if club_league.is_empty():
		return _fail("クラブが大会に所属していません")
	var club_rank: int = _rank_of(tables[club_league] as Array, club_id)
	var moved_to: String = str(next_memberships[club_id])
	var moved_up: bool = _rules.tier_of(moved_to) < _rules.tier_of(club_league)
	var moved_down: bool = _rules.tier_of(moved_to) > _rules.tier_of(club_league)
	var champion: bool = club_league == _rules.league_ids()[0] and club_rank == 1
	var winners: Dictionary = _cup_winners(league, season)
	var cup_rounds: Dictionary = _club_cup_rounds(league, season, club_id)
	var next_year: int = season + 1
	var history: Dictionary = {"tier_by_competition": _tiers(), "previous_winners": winners}
	var cups: Dictionary = _cup_teams(tables, history)
	if not (cups["ok"] as bool):
		return _fail(str(cups["error"]))
	var built: Dictionary = build_next_season_calendar(state.seed, next_year, next_memberships, league.choices_by_id, cups["teams"] as Dictionary)
	if not (built["ok"] as bool):
		return _fail(str(built["error"]))
	var work: CampaignState = state.copy()
	# 残りの週は試合が無くても進むため、怪我・疲労・年齢を週ごとに進めてから締めます。
	_skip_remaining_weeks(work)
	var begun: Dictionary = _transfer.begin_season_end(work)
	if not (begun["ok"] as bool):
		return _fail(str(begun["error"]))
	var closed: Dictionary = _transfer.close_season(work, {"season": season, "final_rank": club_rank})
	if not (closed["ok"] as bool):
		return _fail(str(closed["error"]))
	_reset_players(work)
	var moved_label: String = moved_to if moved_up or moved_down else ""
	work.progress.record_season(season, _rules.tier_of(club_league), club_rank, club_league, moved_label, moved_up, cup_rounds, champion, memberships)
	for cup_id: Variant in winners.keys():
		work.progress.cup_winners[str(cup_id)] = str(winners[cup_id])
	work.season = next_year
	work.week_index = 0
	var next_view: LeagueSeasonState = LeagueSeasonState.new()
	next_view.year = next_year
	next_view.fixtures = built["fixtures"] as Array
	var next_fixture: String = CampaignCalendar.new(next_view).official_fixture_id(next_year, 0, club_id)
	work.week = WeekState.new()
	work.week.official_fixture_id = next_fixture
	state.assign_from(work)
	_apply_league(league, season, built, next_memberships, tables, playoffs)
	return {
		"ok": true, "error": "", "season": season, "next_season": next_year,
		"moves": direct["moves"], "swaps": resolved["swaps"], "cup_winners": winners,
		"next_fixture_id": next_fixture, "close": closed,
		"emergency_renewals": closed["emergency_renewals"], "overrun": closed["overrun"],
	}


# {
#   責務: [_season_gate: 季末の処理を始めてよいか（未消化・入替戦・カップの決勝の有無）を調べます]
#   処理: [1: 今季の試合が全て消化済みか調べる; 2: 入替戦が必要な組があれば作られているか調べる; 3: カップごとに決勝が作られ消化済みか調べる]
#   引数: [league: リーグ状態; season: 季]
#   戻り値: [String: 進めない理由（進めるなら空文字）]
# }
func _season_gate(league: LeagueSeasonState, season: int) -> String:
	for fixture_value: Variant in league.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if JsonValue.integer(fixture.get("year", 0)) == season and fixture.get("played", false) != true:
			return "未消化の公式戦が残っているため進められません: " + str(fixture.get("id", ""))
	var needs_playoff: bool = false
	for league_def: Dictionary in _rules.leagues:
		if JsonValue.integer((league_def["promotion"] as Dictionary)["playoff"]) > 0:
			needs_playoff = true
	if needs_playoff and _fixtures_of(league, season, "PLAYOFF").is_empty():
		return "入替戦が作られていないため進められません（prepare_playoffs を先に行います）"
	for cup: Dictionary in _rules.cups:
		var final: Array = _cup_round(league, season, str(cup["id"]), JsonValue.integer(cup["rounds"]))
		if final.is_empty():
			return "カップの決勝が作られていないため進められません: " + str(cup["id"])
	return ""


# {
#   責務: [_regular_all_played: 今季の通常の試合が全て消化済みかを返します]
#   処理: [1: 今季の REGULAR の試合を調べ、未消化が一つでもあれば false を返す]
#   引数: [league: リーグ状態; season: 季]
#   戻り値: [bool: 全て消化済みならtrue]
# }
func _regular_all_played(league: LeagueSeasonState, season: int) -> bool:
	for fixture_value: Variant in league.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if JsonValue.integer(fixture.get("year", 0)) == season and fixture.get("fixture_type", "REGULAR") == "REGULAR" and fixture.get("played", false) != true:
			return false
	return true


# {
#   責務: [_apply_league: 季の結果を履歴へ残し、リーグ状態を次の季へ切り替えます（すべての計算が済んだ後にだけ呼びます）]
#   処理: [1: 今季の結果と順位を履歴の形で足す; 2: 年・日・日程・定義・所属・参加を次の季のものにする; 3: 今季の順位表と入替の記録を空にする; 4: 保存を要求する]
#   引数: [league: リーグ状態（書き換える）; season: 締めた季; built: 次の季の日程と定義; memberships: 次の季の所属; tables: 今季の順位表; playoffs: 今季の入替戦の試合]
#   戻り値: [void: リーグ状態を書き換えます]
#   副作用: [リーグの履歴・年・日程・所属が変わります]
# }
func _apply_league(league: LeagueSeasonState, season: int, built: Dictionary, memberships: Dictionary, tables: Dictionary, playoffs: Array) -> void:
	var results: Array = []
	for fixture_value: Variant in league.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if JsonValue.integer(fixture.get("year", 0)) == season and fixture.get("played", false) == true:
			results.append(LeagueSeasonProgress.result_from_fixture(fixture))
	var playoff_results: Array = []
	for fixture_value: Variant in playoffs:
		playoff_results.append(LeagueSeasonProgress.result_from_fixture(fixture_value as Dictionary))
	var by_league: Dictionary = {}
	for league_id: String in _rules.league_ids():
		var table: Array = tables[league_id] as Array
		by_league[league_id] = {
			"champion": (table[0] as Dictionary).get("name", "") if not table.is_empty() else "",
			"standings": table.duplicate(true),
			"results": [],
		}
	league.history.append({
		"year": season, "champions": _champions(tables), "leagues": by_league,
		"results": results, "promotion_playoffs": playoff_results, "promotion_events": league.promotion_events.duplicate(true),
	})
	league.year = season + 1
	league.day = 1
	league.definitions = built["definitions"] as Array
	league.league_memberships = memberships.duplicate(true)
	league.league_participations = _participations(memberships)
	league.fixtures = built["fixtures"] as Array
	league.season_standings_snapshot = {}
	league.promotion_events = []
	league.watch_fixture_id = ""
	league.last_results = []
	league.team_signature = league.current_signature()
	league.request_save()


# {
#   責務: [_reset_players: 季末に警告を累積し直し、今季の集計を消します（怪我・疲労・年齢などの続く値は残します）]
#   処理: [1: 各選手の稼働の状態を読み、出場停止の警告のリセットを行って書き戻す; 2: 今季の集計の項目を消す]
#   引数: [work: 作業用のキャンペーンの状態（書き換える）]
#   戻り値: [void: 選手の状態を書き換えます]
# }
func _reset_players(work: CampaignState) -> void:
	for key_value: Variant in work.player_campaign_states.keys():
		var entry: Dictionary = work.player_campaign_states[key_value] as Dictionary
		if entry.has(PlayerAvailabilityState.DICTIONARY_KEY):
			var parsed: Dictionary = PlayerAvailabilityState.read(entry)
			if parsed["ok"] as bool:
				var availability: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
				# 記録した週を季の締めに合わせて戻します（次の季の週と比べられるようにするため）。
				availability.shift_weeks(CampaignCalendar.weeks_per_season() + 1)
				_suspension.reset_for_season_end(availability)
				availability.write(entry)
		entry.erase(PlayerSeasonRecord.KEY)


# {
#   責務: [_tables: 全大会の今季の順位表（順位の高い順）を作ります]
#   処理: [1: 大会ごとに calculate_standings を呼ぶ]
#   引数: [league: リーグ状態]
#   戻り値: [Dictionary: 大会IDから順位表の配列]
# }
func _tables(league: LeagueSeasonState) -> Dictionary:
	var tables: Dictionary = {}
	for league_id: String in _rules.league_ids():
		tables[league_id] = league.calculate_standings(league_id)
	return tables


# {
#   責務: [_sorted_standings: 最初の季の順位の代わりに、チームIDの順の行を大会ごとに作ります]
#   処理: [1: 大会ごとにチームIDを昇順に並べる; 2: 行に team_id と name を入れる]
#   引数: [memberships: 所属; choices_by_id: 選択データ]
#   戻り値: [Dictionary: 大会IDから行の配列]
# }
func _sorted_standings(memberships: Dictionary, choices_by_id: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for league_id: String in _rules.league_ids():
		var ids: Array = []
		for team_value: Variant in memberships.keys():
			if str(memberships[team_value]) == league_id:
				ids.append(str(team_value))
		ids.sort()
		var rows: Array = []
		for team_id: String in ids:
			rows.append({"team_id": team_id, "name": (choices_by_id.get(team_id, {}) as Dictionary).get("name", team_id)})
		result[league_id] = rows
	return result


# {
#   責務: [_cup_teams: 各カップの参加資格の式から、参加チームを求めます]
#   処理: [1: カップごとに QualificationService.qualified_teams を呼ぶ]
#   引数: [standings: 大会IDから順位表; history: 階層と前回優勝]
#   戻り値: [Dictionary: カップIDから参加チームIDの配列]
# }
func _cup_teams(standings: Dictionary, history: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for cup: Dictionary in _rules.cups:
		var cup_id: String = str(cup["id"])
		var count: int = JsonValue.integer(cup["teams"])
		var chosen: Array[String] = QualificationService.qualified_teams(cup["qualification"] as Dictionary, history, standings)
		if chosen.size() > count:
			return _fail("カップの参加枠を超えました（%d件、枠 %d）: %s" % [chosen.size(), count, cup_id])
		# 重なりで枠が空いた分は、階層の高い順・順位の高い順の次のチームで繰り上げて埋めます。
		for team_id: String in _ranked_teams(standings):
			if chosen.size() >= count:
				break
			if not chosen.has(team_id):
				chosen.append(team_id)
		if chosen.size() < count:
			return _fail("カップの参加チームが枠に足りません（%d件、枠 %d）: %s" % [chosen.size(), count, cup_id])
		result[cup_id] = chosen
	return {"ok": true, "teams": result, "error": ""}


# {
#   責務: [_ranked_teams: 大会の階層順・順位順に並べたチームIDの一覧を返します（繰り上げの順）]
#   処理: [1: 階層順のリーグを順に見る; 2: 各リーグの順位表の順にチームIDを集める]
#   引数: [standings: 大会IDから順位表（行は team_id を持つ）]
#   戻り値: [Array[String]: 上位から順のチームID]
# }
func _ranked_teams(standings: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for league_id: String in _rules.league_ids():
		for row_value: Variant in standings.get(league_id, []) as Array:
			result.append(str((row_value as Dictionary)["team_id"]))
	return result


# {
#   責務: [check_pair: リーグの状態とキャンペーンの季が同じ季かを確かめ、古い方を理由に示します]
#   処理: [1: 季が一致すれば成功; 2: リーグの年が小さければリーグの保存が古いと示す; 3: キャンペーンの季が小さければキャンペーンの保存が古いと示す]
#   引数: [state: キャンペーンの状態; league: リーグ状態]
#   戻り値: [Dictionary: {ok, error, older（古い方: state・league・空）}]
#   補足: [同じ保存の単位（キャンペーンとリーグを一緒に保存して読む）で書くことが前提です（#171 の約束）]
# }
func check_pair(state: CampaignState, league: LeagueSeasonState) -> Dictionary:
	if state == null or league == null:
		return {"ok": false, "error": "状態かリーグがありません", "older": ""}
	if league.year == state.season:
		return {"ok": true, "error": "", "older": ""}
	if league.year < state.season:
		return {"ok": false, "error": "リーグの保存が古いです（リーグは%d年、キャンペーンは%d季）。両方を同じ保存の単位で読み直してください" % [league.year, state.season], "older": "league"}
	return {"ok": false, "error": "キャンペーンの保存が古いです（キャンペーンは%d季、リーグは%d年）。両方を同じ保存の単位で読み直してください" % [state.season, league.year], "older": "state"}


# {
#   責務: [_skip_remaining_weeks: 公式戦が全て済んだ後に残りの週を飛ばし、怪我の残り週・疲労の回復・年齢を週ごとに進めます]
#   処理: [1: 今の週から季末までの週を順に回す; 2: 各選手の怪我を週の番号で進め、疲労を一週分回復させる; 3: 各選手のキャリアの年齢を一週進める]
#   引数: [work: 作業用の状態（書き換える）]
#   戻り値: [void: 作業用の選手の状態を書き換えます]
#   補足: [飛ばした週には試合も特訓も無いため、成長（練習による変化）と出場停止の消化は進めません]
# }
func _skip_remaining_weeks(work: CampaignState) -> void:
	var injury: InjuryService = InjuryService.new(_fatigue_rules)
	var fatigue: FatigueService = FatigueService.new(_fatigue_rules)
	var keys: Array = work.player_campaign_states.keys()
	keys.sort()
	for week: int in range(work.week_index, CampaignCalendar.weeks_per_season()):
		for key_value: Variant in keys:
			var entry: Dictionary = work.player_campaign_states[str(key_value)] as Dictionary
			if entry.has(PlayerAvailabilityState.DICTIONARY_KEY):
				var parsed: Dictionary = PlayerAvailabilityState.read(entry)
				if parsed["ok"] as bool:
					var availability: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
					injury.tick(availability, week)
					fatigue.apply_week_recovery(availability, false)
					availability.write(entry)
			if entry.has(PlayerCareerState.DICTIONARY_KEY):
				var career_parsed: Dictionary = PlayerCareerState.from_dictionary(str(key_value), entry[PlayerCareerState.DICTIONARY_KEY])
				if career_parsed["ok"] as bool:
					var career: PlayerCareerState = career_parsed["career"] as PlayerCareerState
					_growth.advance_age(career)
					entry[PlayerCareerState.DICTIONARY_KEY] = career.to_dictionary()


# {
#   責務: [_tiers: 大会IDから階層の辞書を作ります]
#   処理: [1: 大会ごとに階層を入れる]
#   引数: []
#   戻り値: [Dictionary: 大会IDから階層（int）]
# }
func _tiers() -> Dictionary:
	var result: Dictionary = {}
	for league_id: String in _rules.league_ids():
		result[league_id] = _rules.tier_of(league_id)
	return result


# {
#   責務: [_participations: 所属から、チームIDごとに一つの大会の一覧を作ります]
#   処理: [1: 所属の各チームについて大会IDを一件の配列にする]
#   引数: [memberships: 所属]
#   戻り値: [Dictionary: チームIDから大会IDの配列]
# }
func _participations(memberships: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for team_value: Variant in memberships.keys():
		result[str(team_value)] = [str(memberships[team_value])]
	return result


# {
#   責務: [_fixtures_of: 今季の指定の種類の試合を集めます]
#   処理: [1: 年と種類が一致する試合の複製を集める]
#   引数: [league: リーグ状態; season: 季; fixture_type: 試合の種類]
#   戻り値: [Array: 試合辞書の配列]
# }
func _fixtures_of(league: LeagueSeasonState, season: int, fixture_type: String) -> Array:
	var result: Array = []
	for fixture_value: Variant in league.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if JsonValue.integer(fixture.get("year", 0)) == season and fixture.get("fixture_type", "") == fixture_type:
			result.append(fixture)
	return result


# {
#   責務: [_cup_round: 指定のカップの指定の回戦の試合を、ID順で集めます]
#   処理: [1: カップIDと回戦が一致する試合を集める; 2: IDの昇順に並べる]
#   引数: [league: リーグ状態; season: 季; cup_id: カップID; round_number: 回戦（1始まり）]
#   戻り値: [Array: 試合辞書の配列（無ければ空）]
# }
func _cup_round(league: LeagueSeasonState, season: int, cup_id: String, round_number: int) -> Array:
	var result: Array = []
	for fixture_value: Variant in league.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if JsonValue.integer(fixture.get("year", 0)) == season and fixture.get("cup", "") == cup_id and JsonValue.integer(fixture.get("round", 0)) == round_number:
			result.append(fixture)
	result.sort_custom(_by_id)
	return result


# {
#   責務: [_cup_winners: 決勝が消化済みのカップについて、優勝チームを返します]
#   処理: [1: カップごとに最終回戦の試合を探す; 2: 消化済みなら勝者を求める]
#   引数: [league: リーグ状態; season: 季]
#   戻り値: [Dictionary: カップIDから優勝チームID]
# }
func _cup_winners(league: LeagueSeasonState, season: int) -> Dictionary:
	var result: Dictionary = {}
	for cup: Dictionary in _rules.cups:
		var cup_id: String = str(cup["id"])
		var final: Array = _cup_round(league, season, cup_id, JsonValue.integer(cup["rounds"]))
		if final.size() == 1 and (final[0] as Dictionary).get("played", false) == true:
			result[cup_id] = _winner(final[0] as Dictionary)
	return result


# {
#   責務: [_club_cup_rounds: クラブが今季に戦った各カップの最も進んだ回戦を返します]
#   処理: [1: 消化済みの試合のうち、クラブが含まれるカップ試合の回戦の最大を取る]
#   引数: [league: リーグ状態; season: 季; club_id: クラブのチームID]
#   戻り値: [Dictionary: カップIDから回戦（int）]
# }
func _club_cup_rounds(league: LeagueSeasonState, season: int, club_id: String) -> Dictionary:
	var result: Dictionary = {}
	for fixture_value: Variant in league.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if JsonValue.integer(fixture.get("year", 0)) != season or fixture.get("fixture_type") != "CUP" or fixture.get("played", false) != true:
			continue
		if str(fixture.get("home_id", "")) != club_id and str(fixture.get("away_id", "")) != club_id:
			continue
		var cup_id: String = str(fixture.get("cup", ""))
		result[cup_id] = maxi(JsonValue.integer(result.get(cup_id, 0)), JsonValue.integer(fixture.get("round", 0)))
	return result


# {
#   責務: [_winner: 消化済みの試合の勝者のチームIDを返します]
#   処理: [1: PromotionService.decided_side で勝者の側を求める; 2: 側に対応するIDを返す]
#   引数: [fixture: 消化済みの試合辞書]
#   戻り値: [String: 勝者のチームID]
# }
func _winner(fixture: Dictionary) -> String:
	return str(fixture["home_id"]) if PromotionService.decided_side(fixture) == "home" else str(fixture["away_id"])


# {
#   責務: [_rank_of: 順位表の中でチームの順位（1始まり）を返します]
#   処理: [1: 行を先頭から調べ、一致した位置に1を足す; 2: 無ければ0を返す]
#   引数: [rows: 順位表の行; team_id: チームID]
#   戻り値: [int: 順位（無ければ0）]
# }
func _rank_of(rows: Array, team_id: String) -> int:
	for index: int in rows.size():
		if str((rows[index] as Dictionary).get("team_id", "")) == team_id:
			return index + 1
	return 0


# {
#   責務: [_champions: 大会ごとの一位のチーム名を返します]
#   処理: [1: 順位表の先頭の名前を大会IDの辞書に入れる]
#   引数: [tables: 大会IDから順位表]
#   戻り値: [Dictionary: 大会IDから優勝者の名前]
# }
func _champions(tables: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for league_id: Variant in tables.keys():
		var table: Array = tables[league_id] as Array
		if not table.is_empty():
			result[str(league_id)] = (table[0] as Dictionary).get("name", "")
	return result


# {
#   責務: [_mark: チームがその週に試合を持つことを記録します]
#   処理: [1: チームIDの辞書の中に週を立てる]
#   引数: [occupied: チームIDから週の集合; team_id: チームID; week: 週]
#   戻り値: [void: 記録を書き換えます]
# }
func _mark(occupied: Dictionary, team_id: String, week: int) -> void:
	if not occupied.has(team_id):
		occupied[team_id] = {}
	(occupied[team_id] as Dictionary)[week] = true


# {
#   責務: [_is_free: チームがその週に試合を持っていないかを返します]
#   処理: [1: 記録が無ければ空きとする; 2: 記録があれば空いていないとする]
#   引数: [occupied: チームIDから週の集合; team_id: チームID; week: 週]
#   戻り値: [bool: 空いていればtrue]
# }
func _is_free(occupied: Dictionary, team_id: String, week: int) -> bool:
	return not (occupied.get(team_id, {}) as Dictionary).has(week)


# {
#   責務: [_shuffle: 配列を乱数の流れで並べ替えます（Fisher-Yates）]
#   処理: [1: 末尾から順に、0以上その位置以下の乱数の位置と入れ替える]
#   引数: [values: 並べ替える配列（書き換える）; rng: 乱数の流れ]
#   戻り値: [void: 配列を書き換えます]
# }
static func _shuffle(values: Array, rng: RandomNumberGenerator) -> void:
	for index: int in range(values.size() - 1, 0, -1):
		var other: int = rng.randi_range(0, index)
		var held: Variant = values[index]
		values[index] = values[other]
		values[other] = held


# {
#   責務: [_by_day_then_id: 試合を日、次に試合IDの順で比べます]
#   処理: [1: 日が違えば日で比べる; 2: 同じならIDで比べる]
#   引数: [left: 左の試合; right: 右の試合]
#   戻り値: [bool: leftを先に置くならtrue]
# }
static func _by_day_then_id(left: Dictionary, right: Dictionary) -> bool:
	if JsonValue.integer(left["day"]) != JsonValue.integer(right["day"]):
		return JsonValue.integer(left["day"]) < JsonValue.integer(right["day"])
	return str(left["id"]) < str(right["id"])


# {
#   責務: [_by_id: 試合をIDの順で比べます]
#   処理: [1: IDの文字列で比べる]
#   引数: [left: 左の試合; right: 右の試合]
#   戻り値: [bool: leftを先に置くならtrue]
# }
static func _by_id(left: Dictionary, right: Dictionary) -> bool:
	return str(left["id"]) < str(right["id"])


# {
#   責務: [_fail: 失敗の結果を作ります]
#   処理: [1: ok を偽にし、理由を入れ、状態を変えないことを示す空の値を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: {ok: false, error: 理由, season: 0, next_season: 0, moves: [], swaps: [], cup_winners: {}, next_fixture_id: "", close: {}}]
# }
static func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message, "season": 0, "next_season": 0, "moves": [], "swaps": [], "cup_winners": {}, "next_fixture_id": "", "close": {}, "memberships": {}, "fixtures": [], "definitions": []}
