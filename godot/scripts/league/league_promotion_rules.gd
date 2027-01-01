# {
#   責務: [LeaguePromotionRules: 入替戦の作成と結果による昇降格を、Python参照と同じ規則で行います]
#   フィールド: []
# }
class_name LeaguePromotionRules
extends RefCounted


# {
#   責務: [ensure_playoffs: 上位リーグとの入替戦を、条件が揃ったリーグ組ごとに作ります]
#   処理: [1: 下位リーグごとに上位リーグを求め、同じ年の入替戦が無いか調べます; 2: 両リーグのレギュラー試合が全て消化済みで各2チーム以上なら、順位表を今季のスナップショットへ登録します（既存は上書きしません）; 3: 上位の下位と下位の上位を組む2試合を作ります]
#   引数: [state: リーグ進行の状態（試合・順位表を書き換えます）]
#   戻り値: [Array: 今回作った入替戦の試合辞書の配列]
# }
static func ensure_playoffs(state: LeagueSeasonState) -> Array:
	var created: Array = []
	var playoff_day: int = LeagueScheduleRules.promotion_playoff_day(state.year)
	for lower_league: String in state.league_names():
		var upper_league: String = state.upper_league(lower_league)
		if upper_league == "":
			continue
		var prefix: String = "year%d:PLAYOFF:%s:%s:" % [state.year, upper_league, lower_league]
		if _has_fixture_prefix(state, prefix):
			continue
		var regular: Array = []
		var all_played: bool = true
		for fixture_value: Variant in state.fixtures:
			var fixture: Dictionary = fixture_value as Dictionary
			if str(fixture.get("fixture_type", "REGULAR")) != "REGULAR":
				continue
			if not [upper_league, lower_league].has(fixture.get("league")):
				continue
			regular.append(fixture)
			if not (fixture.get("played", false) == true):
				all_played = false
		if regular.is_empty() or not all_played:
			continue
		var upper_table: Array = state.calculate_standings(upper_league)
		var lower_table: Array = state.calculate_standings(lower_league)
		if upper_table.size() < 2 or lower_table.size() < 2:
			continue
		# 今季の順位表は初回の登録を残し、後からの計算で上書きしません。
		if not state.season_standings_snapshot.has(upper_league):
			state.season_standings_snapshot[upper_league] = upper_table.duplicate(true)
		if not state.season_standings_snapshot.has(lower_league):
			state.season_standings_snapshot[lower_league] = lower_table.duplicate(true)
		# 上位の最下位と下位の首位、上位の下から2位と下位の2位を組みます。
		var pairings: Array = [
			[upper_table[upper_table.size() - 1], lower_table[0], 1],
			[upper_table[upper_table.size() - 2], lower_table[1], 2],
		]
		for pairing: Array in pairings:
			var upper_row: Dictionary = pairing[0] as Dictionary
			var lower_row: Dictionary = pairing[1] as Dictionary
			var match_number: int = pairing[2]
			var fixture: Dictionary = {
				"id": prefix + str(match_number),
				"year": state.year,
				"league": upper_league,
				"upper_league": upper_league,
				"lower_league": lower_league,
				"round": 999,
				"day": playoff_day,
				"home_id": upper_row.get("team_id", ""),
				"away_id": lower_row.get("team_id", ""),
				"home_name": upper_row.get("name", ""),
				"away_name": lower_row.get("name", ""),
				"fixture_type": "PLAYOFF",
				"competition_label": "%s⇔%s 入れ替え戦%d" % [upper_league, lower_league, match_number],
				"played": false,
				"home_score": null,
				"away_score": null,
				"watched": false,
			}
			state.fixtures.append(fixture)
			created.append(fixture)
	if not created.is_empty():
		state.request_save()
	return created


# {
#   責務: [resolve_playoff: 消化した入替戦の結果で昇降格と所属を書き換え、昇降格の記録を残します]
#   処理: [1: 同点なら試合IDのダイジェストでPK結果を決めます; 2: 下位が勝った時だけ、両チームの所属とリーグの参加を入れ替えます; 3: 所属の署名を作り直し、試合IDごとに1回だけ記録します]
#   引数: [state: リーグ進行の状態; fixture: 消化済みの入替戦の試合辞書（PK結果を書き込みます）]
#   戻り値: [void: 状態を書き換えます]
# }
static func resolve_playoff(state: LeagueSeasonState, fixture: Dictionary) -> void:
	if fixture.get("fixture_type") != "PLAYOFF":
		return
	for event_value: Variant in state.promotion_events:
		if (event_value as Dictionary).get("fixture_id") == fixture.get("id"):
			return
	var home_score: int = int(JsonValue.number(fixture.get("home_score", 0), 0.0))
	var away_score: int = int(JsonValue.number(fixture.get("away_score", 0), 0.0))
	var lower_wins: bool = false
	if home_score == away_score:
		var digest: PackedByteArray = LeagueTournamentRules.fixture_digest(str(fixture.get("id", "")))
		lower_wins = (digest[0] & 1) == 1
		fixture["home_penalties"] = 3 if lower_wins else 4
		fixture["away_penalties"] = 4 if lower_wins else 3
	else:
		lower_wins = away_score > home_score
	var upper_id: String = str(fixture.get("home_id", ""))
	var lower_id: String = str(fixture.get("away_id", ""))
	var upper_league: String = str(fixture.get("upper_league", ""))
	var lower_league: String = str(fixture.get("lower_league", ""))
	if lower_wins:
		var upper_entries: Array = _participations_or_default(state, upper_id, upper_league)
		var lower_entries: Array = _participations_or_default(state, lower_id, lower_league)
		state.league_participations[upper_id] = _replace_value(upper_entries, upper_league, lower_league)
		state.league_participations[lower_id] = _replace_value(lower_entries, lower_league, upper_league)
		state.league_memberships[upper_id] = lower_league
		state.league_memberships[lower_id] = upper_league
		# 選択肢は表示用の辞書と同じ参照なので、ここで所属を書き換えると一覧にも反映されます。
		if state.choices_by_id.has(upper_id):
			var upper_choice: Dictionary = state.choices_by_id[upper_id] as Dictionary
			upper_choice["league"] = lower_league
		if state.choices_by_id.has(lower_id):
			var lower_choice: Dictionary = state.choices_by_id[lower_id] as Dictionary
			lower_choice["league"] = upper_league
	state.team_signature = state.current_signature()
	state.promotion_events.append({
		"fixture_id": fixture.get("id"),
		"year": state.year,
		"upper_league": upper_league,
		"lower_league": lower_league,
		"upper_team_id": upper_id,
		"upper_team_name": fixture.get("home_name", ""),
		"lower_team_id": lower_id,
		"lower_team_name": fixture.get("away_name", ""),
		"promoted": lower_wins,
	})


# {
#   責務: [_has_fixture_prefix: 指定の接頭辞で始まるIDの試合が既にあるかを調べます]
#   処理: [1: 試合を先頭から調べ、IDが接頭辞で始まるものが一つでもあればtrueを返します]
#   引数: [state: リーグ進行の状態; prefix: 試合IDの接頭辞]
#   戻り値: [bool: 既にあればtrue]
# }
static func _has_fixture_prefix(state: LeagueSeasonState, prefix: String) -> bool:
	for fixture_value: Variant in state.fixtures:
		if str((fixture_value as Dictionary).get("id", "")).begins_with(prefix):
			return true
	return false


# {
#   責務: [_participations_or_default: チームの参加リーグ一覧を、無ければ既定値で作って返します]
#   処理: [1: 登録があればその一覧を返します; 2: 無ければ既定のリーグ一つで登録して返します]
#   引数: [state: リーグ進行の状態; team_id: チームID; default_league: 既定のリーグ名]
#   戻り値: [Array: 参加リーグ名の配列]
# }
static func _participations_or_default(state: LeagueSeasonState, team_id: String, default_league: String) -> Array:
	if not state.league_participations.has(team_id):
		state.league_participations[team_id] = [default_league]
	return state.league_participations[team_id] as Array


# {
#   責務: [_replace_value: 配列の中の指定の値を、別の値に置き換えた新しい配列を作ります]
#   処理: [1: 各要素を順に調べ、一致すれば置換後の値、無ければそのままの値を追加します]
#   引数: [values: 元の配列; from_value: 置き換える値; to_value: 置換後の値]
#   戻り値: [Array: 置き換えた新しい配列]
# }
static func _replace_value(values: Array, from_value: String, to_value: String) -> Array:
	var result: Array = []
	for value: Variant in values:
		result.append(to_value if value == from_value else value)
	return result
