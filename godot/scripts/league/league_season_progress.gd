# {
#   責務: [LeagueSeasonProgress: 日程の作成・日付の進行・結果の記録・年度の切替を、状態の遷移としてPython参照と同じ規則で行います]
#   フィールド: [YEAR_DAYS: 1年の日数（この日を過ぎると翌年へ切り替えます）]
# }
class_name LeagueSeasonProgress
extends RefCounted

const YEAR_DAYS: int = 365


# {
#   責務: [build_all_schedules: 全リーグのレギュラー日程とトーナメントの1回戦を作ります]
#   処理: [1: 定義順のリーグごとに所属チームと定義を集めます; 2: レギュラー日程を作り、複数所属の衝突を解消します; 3: トーナメントの1回戦を追加します]
#   引数: [state: リーグ進行の状態（tournament_progressを書き換えます）]
#   戻り値: [Array: 試合辞書の配列]
# }
static func build_all_schedules(state: LeagueSeasonState) -> Array:
	var leagues: Array = []
	for league_name: String in state.league_names():
		var team_ids: Array = []
		for choice: Dictionary in state.teams_in_league(league_name):
			team_ids.append(str(choice.get("id", "")))
		leagues.append({"name": league_name, "team_ids": team_ids, "definition": state.league_definition(league_name)})
	var names_by_id: Dictionary = {}
	for team_id: Variant in state.choices_by_id.keys():
		names_by_id[team_id] = (state.choices_by_id[team_id] as Dictionary).get("name", team_id)
	var fixtures: Array = LeagueScheduleRules.build_regular_fixtures(state.year, leagues, names_by_id, state.league_memberships)
	LeagueTournamentRules.add_first_rounds(state, fixtures)
	return fixtures


# {
#   責務: [fixture_selected: 試合が現在の選択（リーグ・トーナメント）に含まれるかを調べます]
#   処理: [1: トーナメントはトーナメント名で、入替戦は上位・下位のどちらかで調べます; 2: リーグ戦はリーグ名で調べます]
#   引数: [state: リーグ進行の状態; fixture: 試合辞書]
#   戻り値: [bool: 選択に含まれていればtrue]
# }
static func fixture_selected(state: LeagueSeasonState, fixture: Dictionary) -> bool:
	if fixture.get("fixture_type") == "TOURNAMENT":
		return state.selected_tournaments.has(str(fixture.get("tournament", "")))
	if fixture.get("fixture_type") == "PLAYOFF":
		return state.selected_leagues.has(str(fixture.get("upper_league", ""))) or state.selected_leagues.has(str(fixture.get("lower_league", "")))
	return state.selected_leagues.has(fixture.get("league"))


# {
#   責務: [fixtures_on_day: 指定の日の試合を、現在の年と条件で絞って返します]
#   処理: [1: 年と日が一致する試合を集めます; 2: 必要なら選択外と消化済みを除きます]
#   引数: [state: リーグ進行の状態; day: 日; selected_only: 選択中のみにするか; unplayed_only: 未消化のみにするか]
#   戻り値: [Array: 試合辞書の配列]
# }
static func fixtures_on_day(state: LeagueSeasonState, day: int, selected_only: bool, unplayed_only: bool) -> Array:
	var result: Array = []
	for fixture_value: Variant in state.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if fixture.get("year") != state.year or fixture.get("day") != day:
			continue
		if selected_only and not fixture_selected(state, fixture):
			continue
		if unplayed_only and (fixture.get("played", false) == true):
			continue
		result.append(fixture)
	return result


# {
#   責務: [next_matchday: 現在日より後で最も近い未消化の選択試合の日を返します]
#   処理: [1: 入替戦を作る処理を先に行います; 2: 選択中で未消化かつ現在日より後の試合の日を集めます; 3: 最小の日を返します]
#   引数: [state: リーグ進行の状態（入替戦の作成で書き換えることがあります）]
#   戻り値: [Variant: 日の整数、無ければnull]
# }
static func next_matchday(state: LeagueSeasonState) -> Variant:
	LeaguePromotionRules.ensure_playoffs(state)
	var found: bool = false
	var best: int = 0
	for fixture_value: Variant in state.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if not fixture_selected(state, fixture) or (fixture.get("played", false) == true):
			continue
		var day: int = int(JsonValue.number(fixture.get("day", 0), 0.0))
		if day <= state.day:
			continue
		if not found or day < best:
			best = day
			found = true
	return best if found else null


# {
#   責務: [process_day: 現在日の処理を行い、観戦中の試合があればそれを返します]
#   処理: [1: 入替戦を作ります; 2: 現在日の未消化の選択試合に観戦中のIDがあるかを調べます; 3: 直近の結果を空にして保存を要求し、観戦試合があればそれを返します]
#   引数: [state: リーグ進行の状態]
#   戻り値: [Variant: 観戦中の試合辞書、無ければnull]
# }
static func process_day(state: LeagueSeasonState) -> Variant:
	LeaguePromotionRules.ensure_playoffs(state)
	var watched: Variant = null
	for fixture: Dictionary in fixtures_on_day(state, state.day, true, true):
		if fixture.get("id") == state.watch_fixture_id:
			watched = fixture
			break
	state.last_results = []
	state.request_save()
	return watched


# {
#   責務: [advance_day: 1日進め、年末なら翌年へ切り替えてから日の処理を行います]
#   処理: [1: 日が年末未満なら1日進めます; 2: 年末なら翌年へ切り替えます; 3: process_dayの結果を返します]
#   引数: [state: リーグ進行の状態]
#   戻り値: [Variant: 観戦中の試合辞書、無ければnull]
# }
static func advance_day(state: LeagueSeasonState) -> Variant:
	if state.day >= YEAR_DAYS:
		start_next_year(state)
	else:
		state.day += 1
	return process_day(state)


# {
#   責務: [advance_to_next_matchday: 次の選択試合の日まで進めます]
#   処理: [1: 次の試合日を求めます; 2: 無ければ1日進めます; 3: あればその日へ移して日の処理を行います]
#   引数: [state: リーグ進行の状態]
#   戻り値: [Variant: 観戦中の試合辞書、無ければnull]
# }
static func advance_to_next_matchday(state: LeagueSeasonState) -> Variant:
	var next_day: Variant = next_matchday(state)
	if next_day == null:
		return advance_day(state)
	var next_day_value: int = next_day
	state.day = next_day_value
	return process_day(state)


# {
#   責務: [apply_headless_results: ヘッドレスで行った試合の結果を、未消化の試合へ適用します]
#   処理: [1: 現在日の既存の結果と、keep_idsに含まれる結果を引き継ぎます; 2: 結果ごとに、未消化で完了済み（fulltimeがtrue）の試合だけ記録します; 3: 直近の結果を並べ、入替戦を作って保存を要求します]
#   引数: [state: リーグ進行の状態; results: 結果辞書の配列; keep_ids: 日が違っても直近の結果に残す試合IDの集合（1試合ずつ適用する呼出し元が、過去の試合の一括分を保つために使います）]
#   戻り値: [void: 試合と直近の結果を書き換えます]
# }
static func apply_headless_results(state: LeagueSeasonState, results: Array, keep_ids: Dictionary = {}) -> void:
	var accumulated: Array = []
	var known: Dictionary = {}
	for result_value: Variant in state.last_results:
		var previous: Dictionary = result_value as Dictionary
		if int(JsonValue.number(previous.get("day", -1), -1.0)) == state.day or keep_ids.has(str(previous.get("fixture_id", ""))):
			accumulated.append(previous)
			known[str(previous.get("fixture_id", ""))] = true
	for result_value: Variant in results:
		var result: Dictionary = result_value as Dictionary
		var fixture: Dictionary = state.fixture_by_id(str(result.get("fixture_id", "")))
		if fixture.is_empty() or (fixture.get("played", false) == true):
			continue
		# 完了の判定はPythonと同じく、真偽値のtrueだけを完了とみなします。
		var fulltime: Variant = result.get("fulltime", true)
		if not (typeof(fulltime) == TYPE_BOOL and fulltime == true):
			continue
		record_result(state, fixture, int(JsonValue.number(result.get("home_score", 0), 0.0)), int(JsonValue.number(result.get("away_score", 0), 0.0)), false)
		LeaguePromotionRules.resolve_playoff(state, fixture)
		fixture["match_stats"] = {
			"home_shots": int(JsonValue.number(result.get("home_shots", 0), 0.0)),
			"away_shots": int(JsonValue.number(result.get("away_shots", 0), 0.0)),
			"home_possession": float(JsonValue.number(result.get("home_possession", 0.0), 0.0)),
			"away_possession": float(JsonValue.number(result.get("away_possession", 0.0), 0.0)),
			"goal_scorers": result.get("goal_scorers", []),
			"engine_steps": int(JsonValue.number(result.get("engine_steps", 0), 0.0)),
		}
		var fixture_id: String = str(fixture.get("id", ""))
		if not known.has(fixture_id):
			accumulated.append(result_from_fixture(fixture))
			known[fixture_id] = true
	state.last_results = _sort_results(accumulated)
	LeaguePromotionRules.ensure_playoffs(state)
	state.request_save()


# {
#   責務: [record_result: 試合に点数を記録し、トーナメントのPKと勝ち上がりを反映します]
#   処理: [1: 完了・点数（0未満は0）・観戦の有無を書き込みます; 2: トーナメントで引き分けならPK結果を付けます; 3: トーナメントなら回戦の勝ち上がりを確かめます]
#   引数: [state: リーグ進行の状態; fixture: 試合辞書; home_score: ホームの得点; away_score: アウェイの得点; watched: 観戦試合ならtrue]
#   戻り値: [void: 試合とトーナメント進行を書き換えます]
# }
static func record_result(state: LeagueSeasonState, fixture: Dictionary, home_score: int, away_score: int, watched: bool) -> void:
	var home_final: int = maxi(0, home_score)
	var away_final: int = maxi(0, away_score)
	fixture["played"] = true
	fixture["home_score"] = home_final
	fixture["away_score"] = away_final
	fixture["watched"] = watched
	var is_tournament: bool = fixture.get("fixture_type") == "TOURNAMENT"
	if is_tournament and home_final == away_final:
		LeagueTournamentRules.apply_penalties(fixture)
	if is_tournament:
		LeagueTournamentRules.advance_if_ready(state, str(fixture.get("tournament", "")))


# {
#   責務: [result_from_fixture: 試合辞書から結果の辞書を作ります]
#   処理: [1: 試合の識別・日程・得点・PKを、Python参照と同じキーで写します; 2: 無い値は既定値（PKは空）にします]
#   引数: [fixture: 試合辞書]
#   戻り値: [Dictionary: 結果の辞書]
# }
static func result_from_fixture(fixture: Dictionary) -> Dictionary:
	return {
		"fixture_id": fixture.get("id", ""),
		"year": fixture.get("year", 0),
		"league": fixture.get("league", ""),
		"tournament": fixture.get("tournament", ""),
		"round": fixture.get("round", 0),
		"day": fixture.get("day", 0),
		"home_id": fixture.get("home_id", ""),
		"away_id": fixture.get("away_id", ""),
		"home_name": fixture.get("home_name", ""),
		"away_name": fixture.get("away_name", ""),
		"home_score": fixture.get("home_score", 0),
		"away_score": fixture.get("away_score", 0),
		"watched": fixture.get("watched", false),
		"fixture_type": fixture.get("fixture_type", "REGULAR"),
		"competition_label": fixture.get("competition_label", ""),
		"home_penalties": fixture.get("home_penalties"),
		"away_penalties": fixture.get("away_penalties"),
	}


# {
#   責務: [start_next_year: 年度の記録を残し、翌年の日程を作って切り替えます]
#   処理: [1: 各リーグの順位表と結果を履歴へ複製して入れます; 2: 年を進め、日・今季の順位表・入替戦の記録を初期化します; 3: 翌年の日程を作り直して保存を要求します]
#   引数: [state: リーグ進行の状態]
#   戻り値: [void: 状態を書き換えます]
# }
static func start_next_year(state: LeagueSeasonState) -> void:
	var champions: Dictionary = {}
	var league_history: Dictionary = {}
	for league_name: String in state.league_names():
		var table: Array = state.standings(league_name)
		if not table.is_empty():
			champions[league_name] = (table[0] as Dictionary).get("name", "")
		var results: Array = []
		for fixture_value: Variant in state.fixtures:
			var fixture: Dictionary = fixture_value as Dictionary
			if fixture.get("league") == league_name and (fixture.get("played", false) == true):
				results.append(result_from_fixture(fixture))
		league_history[league_name] = {
			"champion": (table[0] as Dictionary).get("name", "") if not table.is_empty() else "",
			"standings": table.duplicate(true),
			"results": results,
		}
	var all_results: Array = []
	var playoffs: Array = []
	for fixture_value: Variant in state.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if (fixture.get("played", false) == true):
			all_results.append(result_from_fixture(fixture))
		if fixture.get("fixture_type") == "PLAYOFF":
			playoffs.append(result_from_fixture(fixture))
	state.history.append({
		"year": state.year,
		"champions": champions,
		"leagues": league_history,
		"results": all_results,
		"promotion_playoffs": playoffs,
		"promotion_events": state.promotion_events.duplicate(true),
	})
	state.year += 1
	state.day = 1
	state.season_standings_snapshot = {}
	state.promotion_events = []
	state.fixtures = build_all_schedules(state)
	state.watch_fixture_id = ""
	state.last_results = []
	state.request_save()


# {
#   責務: [complete_watched_fixture: 観戦した試合の結果を記録し、同日の残りの試合を返します]
#   処理: [1: 未消化の試合だけ記録します（無ければ何もせず空を返します）; 2: 残りの同日の未消化試合を先に求めます; 3: 現在日の記録済みの結果を残し、同じ試合は外して観戦の結果を足し、リーグ・回戦・ホーム名の順に並べます; 4: 観戦を解除して入替戦を作り保存を要求します]
#   引数: [state: リーグ進行の状態; fixture_id: 観戦した試合ID; home_score: ホームの得点; away_score: アウェイの得点]
#   戻り値: [Array: 同日の残りの未消化の選択試合の配列]
# }
static func complete_watched_fixture(state: LeagueSeasonState, fixture_id: String, home_score: int, away_score: int) -> Array:
	var watched: Dictionary = state.fixture_by_id(fixture_id)
	if watched.is_empty() or (watched.get("played", false) == true):
		return []
	record_result(state, watched, home_score, away_score, true)
	LeaguePromotionRules.resolve_playoff(state, watched)
	# apply_headless_resultsと同じく、現在日の結果だけを残します。観戦した試合は同じIDの古い項目を外してから足します。
	var accumulated: Array = []
	for result_value: Variant in state.last_results:
		var previous: Dictionary = result_value as Dictionary
		if int(JsonValue.number(previous.get("day", -1), -1.0)) == state.day and str(previous.get("fixture_id", "")) != fixture_id:
			accumulated.append(previous)
	accumulated.append(result_from_fixture(watched))
	var remaining: Array = fixtures_on_day(state, state.day, true, true)
	state.last_results = _sort_results(accumulated)
	state.watch_fixture_id = ""
	LeaguePromotionRules.ensure_playoffs(state)
	state.request_save()
	return remaining


# {
#   責務: [_sort_results: 直近の結果を リーグ・回戦・ホーム名 の順に並べます]
#   処理: [1: 元の位置を最後の鍵として各結果に付けます; 2: 鍵の順に比べて並べ、同じ鍵でも元の順番を保ちます]
#   引数: [results: 結果辞書の配列]
#   戻り値: [Array: 並べ替えた結果の配列]
# }
static func _sort_results(results: Array) -> Array:
	var entries: Array = []
	for index: int in results.size():
		var result: Dictionary = results[index] as Dictionary
		entries.append([str(result.get("league", "")), int(JsonValue.number(result.get("round", 0), 0.0)), str(result.get("home_name", "")), index, result])
	entries.sort_custom(_compare_result_entries)
	var ordered: Array = []
	for entry: Array in entries:
		ordered.append(entry[4])
	return ordered


# {
#   責務: [_compare_result_entries: 結果の並び鍵を比べます]
#   処理: [1: リーグ・回戦・ホーム名を順に比べます; 2: 全て同じなら元の位置で比べます]
#   引数: [left: 左の並び鍵; right: 右の並び鍵]
#   戻り値: [bool: leftを先に置くならtrue]
# }
static func _compare_result_entries(left: Array, right: Array) -> bool:
	for position: int in 3:
		if left[position] != right[position]:
			return left[position] < right[position]
	return left[3] < right[3]
