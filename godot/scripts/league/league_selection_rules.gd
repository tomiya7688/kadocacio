# {
#   責務: [LeagueSelectionRules: 進行する大会（リーグ・トーナメント）の切替を、Python参照のtoggle_league・toggle_tournamentと同じ規則で行います]
#   フィールド: []
#   補足: [保存はしません。変更はstate.request_saveで数えるので、呼出し元が保存します]
# }
class_name LeagueSelectionRules
extends RefCounted


# {
#   責務: [tournament_names: 定義順のトーナメント名を返します]
#   処理: [1: 定義のトーナメント名を順に集め、空の名前は除きます]
#   引数: [state: リーグ進行の状態]
#   戻り値: [Array: トーナメント名の配列]
# }
static func tournament_names(state: LeagueSeasonState) -> Array:
	var names: Array = []
	for entry: Variant in state.tournaments:
		var name: String = str((entry as Dictionary).get("トーナメント名", ""))
		if not name.is_empty():
			names.append(name)
	return names


# {
#   責務: [toggle_league: リーグの選択を切り替え、追加した時は未消化の過去の試合を返します]
#   処理: [1: 無いリーグ名は何もしません; 2: 外す時は、選択外になった観戦予約も解除します; 3: 追加する時は現在日までの未消化の試合を集め、直近の結果を空にします; 4: 保存を要求します]
#   引数: [state: リーグ進行の状態; league_name: リーグ名]
#   戻り値: [Array: 計算が必要な過去の試合の配列（外した時は空）]
# }
static func toggle_league(state: LeagueSeasonState, league_name: String) -> Array:
	if not state.league_names().has(league_name):
		return []
	var overdue: Array = []
	if state.selected_leagues.has(league_name):
		state.selected_leagues.erase(league_name)
		var watched: Dictionary = state.fixture_by_id(state.watch_fixture_id)
		if not watched.is_empty() and not LeagueSeasonProgress.fixture_selected(state, watched):
			state.watch_fixture_id = ""
	else:
		state.selected_leagues[league_name] = true
		overdue = _due_fixtures(state, "league", league_name)
		state.last_results = []
	state.request_save()
	return overdue


# {
#   責務: [toggle_tournament: トーナメントの選択を切り替え、追加した時は未消化の過去の試合を返します]
#   処理: [1: 無いトーナメント名は何もしません; 2: 外すか追加し、追加した時は現在日までの未消化の試合を集めます; 3: 保存を要求します]
#   引数: [state: リーグ進行の状態; tournament_name: トーナメント名]
#   戻り値: [Array: 計算が必要な過去の試合の配列（外した時は空）]
# }
static func toggle_tournament(state: LeagueSeasonState, tournament_name: String) -> Array:
	if not tournament_names(state).has(tournament_name):
		return []
	var overdue: Array = []
	if state.selected_tournaments.has(tournament_name):
		state.selected_tournaments.erase(tournament_name)
	else:
		state.selected_tournaments[tournament_name] = true
		overdue = _due_fixtures(state, "tournament", tournament_name)
	state.request_save()
	return overdue


# {
#   責務: [toggle_watch: 観戦予約を、Python参照のtoggle_watchと同じ規則で切り替えます（予約は常に1件です）]
#   処理: [1: 試合が無い・消化済み・大会が未選択なら何もしません; 2: 同じ試合なら解除し、別の試合なら付け替えます; 3: 保存を要求します]
#   引数: [state: リーグ進行の状態; fixture_id: 試合ID]
#   戻り値: [bool: 予約の状態を変えたらtrue]
# }
static func toggle_watch(state: LeagueSeasonState, fixture_id: String) -> bool:
	var fixture: Dictionary = state.fixture_by_id(fixture_id)
	if fixture.is_empty() or fixture.get("played", false) == true or not LeagueSeasonProgress.fixture_selected(state, fixture):
		return false
	state.watch_fixture_id = "" if state.watch_fixture_id == fixture_id else fixture_id
	state.request_save()
	return true


# {
#   責務: [_due_fixtures: 指定の大会の、現在日までの未消化の試合を返します]
#   処理: [1: キーの値が一致し未消化で、日が現在日以下の試合を集めます（日が無い試合は除きます）]
#   引数: [state: 状態; key: 大会を表すキー（leagueかtournament）; name: 大会名]
#   戻り値: [Array: 試合辞書の配列]
# }
static func _due_fixtures(state: LeagueSeasonState, key: String, name: String) -> Array:
	var result: Array = []
	for fixture_value: Variant in state.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if fixture.get(key) != name or fixture.get("played", false) == true:
			continue
		if int(JsonValue.number(fixture.get("day", LeagueSeasonProgress.YEAR_DAYS + 1), 0.0)) <= state.day:
			result.append(fixture)
	return result
