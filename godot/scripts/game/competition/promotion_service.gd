# {
#   責務: [PromotionService: 季の順位から直接の昇降格を決め、入替戦の組を作り、その結果で所属を書き換えます（所属の検証を含む）]
#   フィールド: []
#   補足: [所属は チームID → 大会ID の一対一の辞書で表します。同じチームを二つの大会へ同時に入れることは拒否します。入替戦の同点はPKとして試合IDのSHA-256の先頭バイトの偶奇で決めます（既存のリーグと同じ決まり）]
# }
class_name PromotionService
extends RefCounted


# {
#   責務: [initial_memberships: チームIDの一覧を大会の定義の順に割り当て、最初の季の所属を作ります]
#   処理: [1: チームIDを重複なく昇順に並べる; 2: 総数が大会のチーム数の合計と一致するか確かめる; 3: 階層の上から順に必要な人数を切り出して割り当てる]
#   引数: [rules: 大会の設定; team_ids: 全チームのID]
#   戻り値: [Dictionary: {ok, memberships（チームIDから大会IDへの辞書）, error}]
#   エラー: [重複したチームID; チーム数の不一致]
# }
static func initial_memberships(rules: CampaignCompetitionRules, team_ids: Array) -> Dictionary:
	var sorted_ids: Array[String] = []
	var seen: Dictionary = {}
	for raw: Variant in team_ids:
		var team_id: String = str(raw)
		if seen.has(team_id):
			return _failure("チームIDが重複しています: " + team_id)
		seen[team_id] = true
		sorted_ids.append(team_id)
	sorted_ids.sort()
	if sorted_ids.size() != rules.total_teams():
		return _failure("チーム数が大会の合計（%d）と一致しません: %d" % [rules.total_teams(), sorted_ids.size()])
	var memberships: Dictionary = {}
	var cursor: int = 0
	for league: Dictionary in rules.leagues:
		for index: int in JsonValue.integer(league["teams"]):
			memberships[sorted_ids[cursor]] = str(league["id"])
			cursor += 1
	return {"ok": true, "memberships": memberships, "error": ""}


# {
#   責務: [memberships_from_participations: チームごとの所属の一覧（複数可）から一対一の所属を作り、二重所属を拒否します]
#   処理: [1: チームごとに所属の一覧を調べ、二つ以上あれば拒否する; 2: 一つの大会へ写す; 3: 大会ごとの人数を検証する]
#   引数: [rules: 大会の設定; participations: チームIDから大会IDの一覧の辞書]
#   戻り値: [Dictionary: {ok, memberships, error}]
#   エラー: [同じチームが二つ以上の大会に所属（重複所属）; 未知の大会; 所属の無いチーム]
# }
static func memberships_from_participations(rules: CampaignCompetitionRules, participations: Dictionary) -> Dictionary:
	var memberships: Dictionary = {}
	var keys: Array = participations.keys()
	keys.sort()
	for team_value: Variant in keys:
		var team_id: String = str(team_value)
		var list: Array = participations[team_value] as Array
		if list.size() != 1:
			return _failure("同じチームを二つ以上の大会へ同時に所属させることはできません: " + team_id)
		memberships[team_id] = str(list[0])
	var checked: String = validate_memberships(rules, memberships)
	if not checked.is_empty():
		return _failure(checked)
	return {"ok": true, "memberships": memberships, "error": ""}


# {
#   責務: [validate_memberships: 所属が設定どおりか（大会の存在・人数）を検証します]
#   処理: [1: 所属先が存在する大会か確かめる; 2: 大会ごとの人数が設定のチーム数と一致するか確かめる]
#   引数: [rules: 大会の設定; memberships: チームIDから大会IDへの辞書]
#   戻り値: [String: 問題の説明（無ければ空文字）]
# }
static func validate_memberships(rules: CampaignCompetitionRules, memberships: Dictionary) -> String:
	var counts: Dictionary = {}
	for league_id: String in rules.league_ids():
		counts[league_id] = 0
	for team_value: Variant in memberships.keys():
		var league_id: String = str(memberships[team_value])
		if not counts.has(league_id):
			return "所属先の大会が存在しません: %s（%s）" % [league_id, str(team_value)]
		counts[league_id] = JsonValue.integer(counts[league_id]) + 1
	for league: Dictionary in rules.leagues:
		var league_id: String = str(league["id"])
		if JsonValue.integer(counts[league_id]) != JsonValue.integer(league["teams"]):
			return "大会のチーム数が設定と一致しません: %s（%d/%d）" % [league_id, JsonValue.integer(counts[league_id]), JsonValue.integer(league["teams"])]
	return ""


# {
#   責務: [resolve_season_membership: 季末の順位から直接の昇格と降格を決め、所属を書き換えた新しい辞書を返します]
#   処理: [1: 所属を検証する; 2: 大会の順位表の行数が設定と一致するか確かめる; 3: 階層の隣り合う組ごとに、下の大会の上位 promotion.direct 件と、上の大会の下位 relegation.direct 件を入れ替える]
#   引数: [rules: 大会の設定; standings: 大会IDから順位表（順位の高い順）; memberships: 季の所属]
#   戻り値: [Dictionary: {ok, memberships（直接の昇降格を反映した新しい辞書）, moves（{team_id, from, to, kind: direct} の配列）, error}]
#   副作用: [引数の辞書は書き換えません]
#   補足: [入替戦の組は build_playoff が作るため、ここでは入替戦の対象（順位の枠の外側）には触れません]
# }
static func resolve_season_membership(rules: CampaignCompetitionRules, standings: Dictionary, memberships: Dictionary) -> Dictionary:
	var checked: String = validate_memberships(rules, memberships)
	if not checked.is_empty():
		return _failure(checked)
	var next: Dictionary = memberships.duplicate(true)
	var moves: Array = []
	for league: Dictionary in rules.leagues:
		var league_id: String = str(league["id"])
		var rows: Variant = standings.get(league_id, [])
		if not rows is Array or (rows as Array).size() != JsonValue.integer(league["teams"]):
			return _failure("順位表の行数が大会のチーム数と一致しません: " + league_id)
	for league: Dictionary in rules.leagues:
		var upper: String = rules.upper_id(str(league["id"]))
		if upper.is_empty():
			continue
		var lower: String = str(league["id"])
		var upper_rows: Array = standings[upper] as Array
		var lower_rows: Array = standings[lower] as Array
		var promotion: Dictionary = league["promotion"] as Dictionary
		# 下の大会の上位の枠を上の大会へ、上の大会の下位の枠を下の大会へ入れ替えます。
		for index: int in JsonValue.integer(promotion["direct"]):
			var riser: String = str((lower_rows[index] as Dictionary)["team_id"])
			moves.append({"team_id": riser, "from": lower, "to": upper, "kind": "direct"})
			next[riser] = upper
		for index: int in JsonValue.integer(promotion["direct"]):
			var faller: String = str((upper_rows[upper_rows.size() - 1 - index] as Dictionary)["team_id"])
			moves.append({"team_id": faller, "from": upper, "to": lower, "kind": "direct"})
			next[faller] = lower
	var result_check: String = validate_memberships(rules, next)
	if not result_check.is_empty():
		return _failure(result_check)
	return {"ok": true, "memberships": next, "moves": moves, "error": ""}


# {
#   責務: [build_playoff: 季末の順位から、隣り合う大会の入替戦の試合を作ります（まだ消化していない試合）]
#   処理: [1: 階層ごとに、降格の入替戦の枠（relegation.playoff）が1以上の組を選ぶ; 2: 上の大会の候補（直接降格の手前）と下の大会の候補（直接昇格の次）を順位で選ぶ; 3: j番目の下の候補と、上の候補の後ろからj番目を組み、日と試合IDを付けて作る]
#   引数: [rules: 大会の設定; standings: 大会IDから順位表; year: 季（年）]
#   戻り値: [Dictionary: {ok, fixtures（試合辞書の配列。home が上の大会、away が下の大会）, error}]
#   補足: [入替戦の日は LeagueScheduleRules.promotion_playoff_day。試合の種類は PLAYOFF で、順位表には含まれません]
# }
static func build_playoff(rules: CampaignCompetitionRules, standings: Dictionary, year: int) -> Dictionary:
	var fixtures: Array = []
	var day: int = LeagueScheduleRules.promotion_playoff_day(year)
	for league: Dictionary in rules.leagues:
		var upper: String = rules.upper_id(str(league["id"]))
		var slots: int = JsonValue.integer((league["promotion"] as Dictionary)["playoff"])
		if upper.is_empty() or slots <= 0:
			continue
		var lower: String = str(league["id"])
		var upper_rows: Array = standings.get(upper, []) as Array
		var lower_rows: Array = standings.get(lower, []) as Array
		var upper_teams: int = JsonValue.integer(rules.definition(upper)["teams"])
		var direct_down: int = JsonValue.integer((rules.definition(upper)["relegation"] as Dictionary)["direct"])
		var direct_up: int = JsonValue.integer((league["promotion"] as Dictionary)["direct"])
		if upper_rows.size() != upper_teams or lower_rows.size() != JsonValue.integer(league["teams"]):
			return _failure("入替戦の順位表が揃っていません: " + lower)
		for slot: int in range(1, slots + 1):
			# 下の大会は直接昇格の次の順位、上の大会は直接降格の手前の順位から組みます。
			var lower_row: Dictionary = lower_rows[direct_up + slot - 1] as Dictionary
			var upper_row: Dictionary = upper_rows[upper_teams - direct_down - slot] as Dictionary
			var fixture_id: String = "season%d:PLAYOFF:%s:%s:%d" % [year, upper, lower, slot]
			fixtures.append({
				"id": fixture_id,
				"year": year,
				"league": upper,
				"upper_league": upper,
				"lower_league": lower,
				"round": 999,
				"day": day,
				"home_id": str(upper_row["team_id"]),
				"away_id": str(lower_row["team_id"]),
				"home_name": str(upper_row.get("name", "")),
				"away_name": str(lower_row.get("name", "")),
				"fixture_type": "PLAYOFF",
				"competition_label": "%s⇔%s 入替戦%d" % [upper, lower, slot],
				"played": false,
				"home_score": null,
				"away_score": null,
				"watched": false,
			})
	return {"ok": true, "fixtures": fixtures, "error": ""}


# {
#   責務: [resolve_playoff_results: 消化済みの入替戦の結果で所属を入れ替え、入れ替えの記録を返します]
#   処理: [1: 各試合が消化済みか確かめる; 2: 勝者を決める（得点、同点はPK）; 3: 下の大会が勝った時だけ両チームの所属を入れ替える; 4: 所属の検証をして返す]
#   引数: [rules: 大会の設定; fixtures: 入替戦の試合辞書の配列; memberships: 直接の昇降格の後の所属]
#   戻り値: [Dictionary: {ok, memberships, swaps（{upper_team, lower_team, winner}の配列）, error}]
#   エラー: [未消化の入替戦; 所属が試合の組と合わない]
# }
static func resolve_playoff_results(rules: CampaignCompetitionRules, fixtures: Array, memberships: Dictionary) -> Dictionary:
	var next: Dictionary = memberships.duplicate(true)
	var swaps: Array = []
	for fixture_value: Variant in fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if fixture.get("fixture_type") != "PLAYOFF":
			continue
		if fixture.get("played", false) != true:
			return _failure("入替戦が未消化です: " + str(fixture.get("id", "")))
		var upper_team: String = str(fixture["home_id"])
		var lower_team: String = str(fixture["away_id"])
		var upper: String = str(fixture["upper_league"])
		var lower: String = str(fixture["lower_league"])
		if str(next.get(upper_team, "")) != upper or str(next.get(lower_team, "")) != lower:
			return _failure("入替戦の組が所属と一致しません: " + str(fixture["id"]))
		var winner: String = decided_side(fixture)
		if winner == "away":
			next[upper_team] = lower
			next[lower_team] = upper
		swaps.append({"upper_team": upper_team, "lower_team": lower_team, "winner": winner})
	var checked: String = validate_memberships(rules, next)
	if not checked.is_empty():
		return _failure(checked)
	return {"ok": true, "memberships": next, "swaps": swaps, "error": ""}


# {
#   責務: [decided_side: 消化済みの試合の勝者側（home または away）を返します]
#   処理: [1: 得点の多い側を勝者とする; 2: 同点なら試合IDのSHA-256の先頭バイトの最下位ビットが1ならaway、0ならhome]
#   引数: [fixture: 消化済みの試合辞書]
#   戻り値: [String: "home" か "away"]
#   補足: [既存の入替戦のPK規則（下の大会側が勝つのは奇数の時）と同じ決まりです]
# }
static func decided_side(fixture: Dictionary) -> String:
	var home_score: int = JsonValue.integer(fixture.get("home_score", 0))
	var away_score: int = JsonValue.integer(fixture.get("away_score", 0))
	if home_score != away_score:
		return "home" if home_score > away_score else "away"
	var digest: PackedByteArray = str(fixture.get("id", "")).sha256_buffer()
	return "away" if (digest[0] & 1) == 1 else "home"


# {
#   責務: [_failure: 失敗の結果を作ります]
#   処理: [1: ok を偽、memberships を空にして理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: {ok: false, memberships: {}, moves: [], error: 理由}]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "memberships": {}, "moves": [], "fixtures": [], "swaps": [], "error": message}
