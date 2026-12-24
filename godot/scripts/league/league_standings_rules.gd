# {
#   責務: [LeagueStandingsRules: リーグ順位表を、レギュラーの確定試合から勝点・得失点・並びを含めて計算します]
#   フィールド: []
# }
class_name LeagueStandingsRules
extends RefCounted


# {
#   責務: [calculate: 指定リーグの順位表を、Python参照の _calculate_standings と同じ行と並びで作ります]
#   処理: [1: 所属チームごとに0の行を作ります; 2: 同リーグの消化済みレギュラー試合だけを集計します; 3: 得失点差を求め、勝点・得失点差・総得点・勝数・名前の順に並べます]
#   引数: [league_name: 対象リーグ名; teams: {"id","name","short"} の配列; fixtures: 試合辞書の配列]
#   戻り値: [Array[Dictionary]: 順位行の配列。行は team_id・name・short・played・won・drawn・lost・gf・ga・gd・points を持ちます]
# }
static func calculate(league_name: String, teams: Array, fixtures: Array) -> Array[Dictionary]:
	var table: Dictionary = {}
	for team: Dictionary in teams:
		var team_id: String = str(team.get("id", ""))
		table[team_id] = {
			"team_id": team_id, "name": team.get("name", ""), "short": team.get("short", ""),
			"played": 0, "won": 0, "drawn": 0, "lost": 0,
			"gf": 0, "ga": 0, "gd": 0, "points": 0,
		}
	for fixture_value: Variant in fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		# 別リーグ・トーナメント・未消化の試合は順位に含めません。
		if fixture.get("league") != league_name:
			continue
		if fixture.get("fixture_type", "REGULAR") != "REGULAR":
			continue
		if not fixture.get("played", false):
			continue
		var home_key: String = str(fixture.get("home_id", ""))
		var away_key: String = str(fixture.get("away_id", ""))
		# 順位表にない相手（未知チーム）の試合は、どちらの行も更新しません。
		if not table.has(home_key) or not table.has(away_key):
			continue
		var home: Dictionary = table[home_key] as Dictionary
		var away: Dictionary = table[away_key] as Dictionary
		var home_score: int = int(JsonValue.number(fixture.get("home_score", 0), 0.0))
		var away_score: int = int(JsonValue.number(fixture.get("away_score", 0), 0.0))
		home["played"] = int(JsonValue.number(home["played"], 0.0)) + 1
		away["played"] = int(JsonValue.number(away["played"], 0.0)) + 1
		home["gf"] = int(JsonValue.number(home["gf"], 0.0)) + home_score
		home["ga"] = int(JsonValue.number(home["ga"], 0.0)) + away_score
		away["gf"] = int(JsonValue.number(away["gf"], 0.0)) + away_score
		away["ga"] = int(JsonValue.number(away["ga"], 0.0)) + home_score
		if home_score > away_score:
			home["won"] = int(JsonValue.number(home["won"], 0.0)) + 1
			home["points"] = int(JsonValue.number(home["points"], 0.0)) + 3
			away["lost"] = int(JsonValue.number(away["lost"], 0.0)) + 1
		elif away_score > home_score:
			away["won"] = int(JsonValue.number(away["won"], 0.0)) + 1
			away["points"] = int(JsonValue.number(away["points"], 0.0)) + 3
			home["lost"] = int(JsonValue.number(home["lost"], 0.0)) + 1
		else:
			home["drawn"] = int(JsonValue.number(home["drawn"], 0.0)) + 1
			away["drawn"] = int(JsonValue.number(away["drawn"], 0.0)) + 1
			home["points"] = int(JsonValue.number(home["points"], 0.0)) + 1
			away["points"] = int(JsonValue.number(away["points"], 0.0)) + 1
	# 並びの鍵は [-勝点, -得失点差, -総得点, -勝数, 小文字の名前, 元の位置] とします。
	var entries: Array = []
	var index: int = 0
	for row_value: Variant in table.values():
		var row: Dictionary = row_value as Dictionary
		row["gd"] = int(JsonValue.number(row["gf"], 0.0)) - int(JsonValue.number(row["ga"], 0.0))
		entries.append([
			-int(JsonValue.number(row["points"], 0.0)), -int(JsonValue.number(row["gd"], 0.0)), -int(JsonValue.number(row["gf"], 0.0)), -int(JsonValue.number(row["won"], 0.0)),
			str(row["name"]).to_lower(), index, row,
		])
		index += 1
	entries.sort_custom(_compare_entries)
	var result: Array[Dictionary] = []
	for entry: Array in entries:
		result.append(entry[6] as Dictionary)
	return result


# {
#   責務: [_compare_entries: 順位表の並び鍵を比べ、同点の行は元の位置で安定に並べます]
#   処理: [1: 先頭から5つの鍵を順に比べ、違いがあれば小さい方を先にします; 2: 全て同じなら元の位置で比べます]
#   引数: [left: 左の並び鍵; right: 右の並び鍵]
#   戻り値: [bool: leftを先に置くならtrue]
# }
static func _compare_entries(left: Array, right: Array) -> bool:
	# 完全に同点の行は、チーム一覧の順序（元の位置）を保ちます。
	for position: int in 5:
		if left[position] != right[position]:
			return left[position] < right[position]
	return left[5] < right[5]
