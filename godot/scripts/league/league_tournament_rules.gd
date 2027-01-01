# {
#   責務: [LeagueTournamentRules: トーナメントの参加者・組合せ・空き日・勝ち上がり・PK決着を、Python参照と同じ規則で行います]
#   フィールド: []
# }
class_name LeagueTournamentRules
extends RefCounted


# {
#   責務: [fixture_digest: 試合IDのSHA-256ダイジェストを返します]
#   処理: [1: 試合IDをUTF-8の文字列として扱い、SHA-256を計算します]
#   引数: [fixture_id: 試合ID]
#   戻り値: [PackedByteArray: 32バイトのダイジェスト]
# }
static func fixture_digest(fixture_id: String) -> PackedByteArray:
	return fixture_id.sha256_buffer()


# {
#   責務: [participants: トーナメント定義から参加チームIDの順序付き一覧を作ります]
#   処理: [1: 対象リーグ一覧（空なら対象リーグ）のうち存在するリーグを選びます; 2: 所属チームを重複なく集めます; 3: 参加方式が前年順位なら前年の上位チームに置き換えます]
#   引数: [state: リーグ進行の状態; definition: トーナメント定義]
#   戻り値: [Array: 参加チームIDの配列]
# }
static func participants(state: LeagueSeasonState, definition: Dictionary) -> Array:
	# 対象リーグ一覧が無い・空の時は、対象リーグの単一値を使います。
	var listed: Variant = definition.get("対象リーグ一覧")
	var sources_raw: Array = []
	if listed == null or (listed is Array and (listed as Array).is_empty()):
		sources_raw = [definition.get("対象リーグ", "")]
	else:
		sources_raw = listed as Array
	var league_names: Array = state.league_names()
	var sources: Array = []
	for raw: Variant in sources_raw:
		if league_names.has(str(raw)):
			sources.append(str(raw))
	var current: Array = []
	for league_name: String in sources:
		for choice: Dictionary in state.teams_in_league(league_name):
			current.append(str(choice.get("id", "")))
	current = _unique(current)
	if definition.get("参加方式") != "前年順位":
		return current
	var limit: int = maxi(1, int(JsonValue.number(definition.get("前年順位上限", 4), 4.0)))
	var previous: Dictionary = _previous_season(state)
	var ranked: Array = []
	for league_name: String in sources:
		var rows: Array = _previous_rows(previous, league_name)
		var league_ranked: Array = []
		for row_value: Variant in rows:
			var row: Dictionary = row_value as Dictionary
			var team_id: String = str(row.get("team_id", ""))
			if state.choices_by_id.has(team_id):
				league_ranked.append(team_id)
		# 前年の順位が無い時は、現在の所属の並びを使います。
		if league_ranked.is_empty():
			for choice: Dictionary in state.teams_in_league(league_name):
				league_ranked.append(str(choice.get("id", "")))
		ranked.append_array(league_ranked.slice(0, limit))
	return _unique(ranked)


# {
#   責務: [next_free_day: 希望日から、トーナメントを置ける空き日を探します]
#   処理: [1: 希望日を現在日と入替戦の7日前の範囲に収めます; 2: 後ろへ空きを探します; 3: 後ろに無ければ現在日まで前へ探します]
#   引数: [state: リーグ進行の状態; preferred: 希望日; occupied: 占有されている日の集合（値はtrue）]
#   戻り値: [int: 選んだ日（空きが無い時は占有されたままの日）]
# }
static func next_free_day(state: LeagueSeasonState, preferred: int, occupied: Dictionary) -> int:
	var maximum: int = LeagueScheduleRules.promotion_playoff_day(state.year) - 7
	var day: int = maxi(state.day, mini(maximum, preferred))
	while occupied.has(day) and day < maximum:
		day += 1
	while occupied.has(day) and day > state.day:
		day -= 1
	return day


# {
#   責務: [make_round: 1回戦分（または勝者による次の回戦）の試合を作ります]
#   処理: [1: 奇数なら最後の1チームを不戦勝にします; 2: 残りを先頭から2チームずつ組みます; 3: 試合辞書をPython参照と同じキーで作ります]
#   引数: [state: リーグ進行の状態; name: トーナメント名; team_ids: 参加チームIDの配列; round_number: 回戦番号; day: 試合日]
#   戻り値: [Dictionary: fixtures（試合の配列）とbyes（不戦勝のIDの配列）を持つ辞書]
# }
static func make_round(state: LeagueSeasonState, name: String, team_ids: Array, round_number: int, day: int) -> Dictionary:
	var byes: Array = []
	var paired: Array = team_ids.duplicate()
	if paired.size() % 2 == 1:
		byes = [paired.back()]
		paired = paired.slice(0, paired.size() - 1)
	var fixtures: Array = []
	for index: int in range(0, paired.size(), 2):
		var home_id: String = str(paired[index])
		var away_id: String = str(paired[index + 1])
		var home: Dictionary = state.choices_by_id.get(home_id, {}) as Dictionary
		var away: Dictionary = state.choices_by_id.get(away_id, {}) as Dictionary
		fixtures.append({
			"id": "year%d:TOURNAMENT:%s:R%d:M%d" % [state.year, name, round_number, int(index / 2.0) + 1],
			"year": state.year, "league": name, "tournament": name,
			"round": round_number, "day": day,
			"home_id": home_id, "away_id": away_id,
			"home_name": home.get("name", home_id), "away_name": away.get("name", away_id),
			"fixture_type": "TOURNAMENT", "competition_label": "%s 第%d回戦" % [name, round_number],
			"played": false, "home_score": null, "away_score": null, "watched": false,
		})
	return {"fixtures": fixtures, "byes": byes}


# {
#   責務: [add_first_rounds: 全トーナメントの1回戦を試合一覧へ追加し、進行を作り直します]
#   処理: [1: 進行を空にします; 2: 参加が2未満のトーナメントは飛ばします; 3: 開始希望日の空き日に1回戦を置き、進行を記録します]
#   引数: [state: リーグ進行の状態（進行を書き換えます）; fixtures: リーグ戦の試合配列（末尾に追加します）]
#   戻り値: [void: fixturesとtournament_progressを書き換えます]
# }
static func add_first_rounds(state: LeagueSeasonState, fixtures: Array) -> void:
	var occupied: Dictionary = {}
	for fixture_value: Variant in fixtures:
		occupied[int(JsonValue.number((fixture_value as Dictionary).get("day", 0), 0.0))] = true
	state.tournament_progress = {}
	for definition_value: Variant in state.tournaments:
		var definition: Dictionary = definition_value as Dictionary
		var name: String = str(definition.get("トーナメント名", ""))
		var team_ids: Array = participants(state, definition)
		if team_ids.size() < 2:
			continue
		var preferred: int = int(JsonValue.number(definition.get("開始希望日", 40), 40.0))
		var day: int = next_free_day(state, preferred, occupied)
		var round: Dictionary = make_round(state, name, team_ids, 1, day)
		fixtures.append_array(round["fixtures"] as Array)
		occupied[day] = true
		state.tournament_progress[name] = {"round": 1, "byes": round["byes"], "champion_id": ""}


# {
#   責務: [advance_if_ready: 現在の回戦が全て消化済みなら、勝者で次の回戦を作るか優勝を決めます]
#   処理: [1: 優勝済みか進行が無ければ何もしません; 2: 現在の回戦の試合が全て消化済みか調べます; 3: 勝者（不戦勝を含む）を集め、1人なら優勝、2人以上なら次の回戦を作ります]
#   引数: [state: リーグ進行の状態; tournament_name: トーナメント名]
#   戻り値: [void: 試合一覧と進行を書き換えます]
# }
static func advance_if_ready(state: LeagueSeasonState, tournament_name: String) -> void:
	var progress: Dictionary = state.tournament_progress.get(tournament_name, {}) as Dictionary
	if progress.is_empty() or str(progress.get("champion_id", "")) != "":
		return
	var round_number: int = int(JsonValue.number(progress.get("round", 1), 1.0))
	var current: Array = []
	for fixture_value: Variant in state.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if fixture.has("tournament") and fixture["tournament"] == tournament_name and int(JsonValue.number(fixture.get("round", 0), 0.0)) == round_number:
			current.append(fixture)
	if current.is_empty():
		return
	for fixture_value: Variant in current:
		if not ((fixture_value as Dictionary).get("played", false) == true):
			return
	var winners: Array = (progress.get("byes", []) as Array).duplicate()
	for fixture_value: Variant in current:
		var fixture: Dictionary = fixture_value as Dictionary
		var home_score: int = int(JsonValue.number(fixture.get("home_score", 0), 0.0))
		var away_score: int = int(JsonValue.number(fixture.get("away_score", 0), 0.0))
		var home_won: bool = home_score > away_score
		if home_score == away_score:
			home_won = int(JsonValue.number(fixture.get("home_penalties", 0), 0.0)) > int(JsonValue.number(fixture.get("away_penalties", 0), 0.0))
		winners.append(str(fixture.get("home_id", "")) if home_won else str(fixture.get("away_id", "")))
	if winners.size() == 1:
		progress["champion_id"] = str(winners[0])
		return
	var occupied: Dictionary = {}
	var latest: int = 0
	for fixture_value: Variant in state.fixtures:
		occupied[int(JsonValue.number((fixture_value as Dictionary).get("day", 0), 0.0))] = true
	for fixture_value: Variant in current:
		latest = maxi(latest, int(JsonValue.number((fixture_value as Dictionary).get("day", 0), 0.0)))
	var day: int = next_free_day(state, latest + 1, occupied)
	var round: Dictionary = make_round(state, tournament_name, winners, round_number + 1, day)
	state.fixtures.append_array(round["fixtures"] as Array)
	progress["round"] = round_number + 1
	progress["byes"] = round["byes"]


# {
#   責務: [apply_penalties: 引き分けのトーナメント試合にPK結果を付けます]
#   処理: [1: 試合IDのSHA-256の先頭2バイトをbig-endianで読みます; 2: 偶数ならホームが5-4、奇数ならアウェイが5-4で勝ちとします]
#   引数: [fixture: 引き分けのトーナメント試合（home_penalties・away_penaltiesを書き込みます）]
#   戻り値: [void: 試合辞書のPK結果を書き換えます]
# }
static func apply_penalties(fixture: Dictionary) -> void:
	var digest: PackedByteArray = fixture_digest(str(fixture.get("id", "")))
	var seed_value: int = digest[0] * 256 + digest[1]
	var home_wins: bool = seed_value % 2 == 0
	fixture["home_penalties"] = 5 if home_wins else 4
	fixture["away_penalties"] = 4 if home_wins else 5


# {
#   責務: [_previous_season: 直前の年の年度履歴を返します]
#   処理: [1: 履歴を末尾から探し、年が現在年の前年のものを返します]
#   引数: [state: リーグ進行の状態]
#   戻り値: [Dictionary: 前年の履歴（無ければ空）]
# }
static func _previous_season(state: LeagueSeasonState) -> Dictionary:
	for index: int in range(state.history.size() - 1, -1, -1):
		var entry: Dictionary = state.history[index] as Dictionary
		if int(JsonValue.number(entry.get("year", 0), 0.0)) == state.year - 1:
			return entry
	return {}


# {
#   責務: [_previous_rows: 前年履歴からリーグの順位行を取り出します]
#   処理: [1: 履歴が無ければ空を返します; 2: 履歴のleagues・リーグ名・standingsを順に辿ります]
#   引数: [previous: 前年の履歴; league_name: リーグ名]
#   戻り値: [Array: 順位行の配列]
# }
static func _previous_rows(previous: Dictionary, league_name: String) -> Array:
	if previous.is_empty():
		return []
	var leagues: Dictionary = previous.get("leagues", {}) as Dictionary
	var league: Dictionary = leagues.get(league_name, {}) as Dictionary
	return league.get("standings", []) as Array


# {
#   責務: [_unique: 配列から重複を除き、最初に現れた順序を保ちます]
#   処理: [1: 値を辞書のキーとして順に登録し、登録順の一覧を返します]
#   引数: [values: 値の配列]
#   戻り値: [Array: 重複の無い配列]
# }
static func _unique(values: Array) -> Array:
	var seen: Dictionary = {}
	var result: Array = []
	for value: Variant in values:
		if not seen.has(value):
			seen[value] = true
			result.append(value)
	return result
