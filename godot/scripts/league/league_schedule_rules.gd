# {
#   責務: [LeagueScheduleRules: リーグ日程の総当り・入替戦日・レギュラー日程の作成と日程衝突の解消を、Python参照と同じ規則で行います]
#   フィールド: []
# }
class_name LeagueScheduleRules
extends RefCounted


# {
#   責務: [round_robin_rounds: チーム一覧から総当りの各節を、Python参照と同じ順序で作ります]
#   処理: [1: 奇数なら休みの枠を足します; 2: 回転表で前半の節を作ります; 3: 前半の節の主客を入れ替えた後半を連結します]
#   引数: [team_ids: 参加チームIDの順序付き一覧]
#   戻り値: [Array: 各節の配列。節は [home, away] の配列の配列で、チームが2未満なら空の配列です]
# }
static func round_robin_rounds(team_ids: Array[String]) -> Array:
	# 休みの枠はnullで表し、試合を作る時に読み飛ばします。
	var rotation: Array = []
	for team_id: String in team_ids:
		rotation.append(team_id)
	if rotation.size() % 2 == 1:
		rotation.append(null)
	if rotation.size() < 2:
		return []
	var first_leg: Array = []
	for round_index: int in range(rotation.size() - 1):
		var pairings: Array = []
		for index: int in range(floori(rotation.size() / 2.0)):
			var first: Variant = rotation[index]
			var second: Variant = rotation[rotation.size() - 1 - index]
			if first == null or second == null:
				continue
			# 節ごとに主客を交互に入れ替え、同じ組が偏らないようにします。
			if (round_index + index) % 2 == 1:
				var swap: Variant = first
				first = second
				second = swap
			pairings.append([first, second])
		first_leg.append(pairings)
		# 先頭を固定し、末尾を先頭の次へ回します。
		var last: Variant = rotation[rotation.size() - 1]
		var middle: Array = rotation.slice(1, rotation.size() - 1)
		rotation = [rotation[0], last] + middle
	var result: Array = first_leg.duplicate()
	for games: Array in first_leg:
		var swapped: Array = []
		for pair: Array in games:
			swapped.append([pair[1], pair[0]])
		result.append(swapped)
	return result


# {
#   責務: [promotion_playoff_day: 年から入れ替え戦の日番号を求めます]
#   処理: [1: 年の1月1日の曜日を求めます; 2: 12月第2土曜の日番号を求め、7日前を返します]
#   引数: [year: 1以上の年（1未満は1として扱います）]
#   戻り値: [int: 入れ替え戦の日番号]
# }
static func promotion_playoff_day(year: int) -> int:
	# 負の剰余をPythonと揃えるため、posmodで0以上に正規化します。
	var jan_first_weekday: int = posmod(maxi(1, year) - 1, 7)
	var december_first_weekday: int = posmod(jan_first_weekday + 334, 7)
	return 335 + posmod(5 - december_first_weekday, 7) + 7


# {
#   責務: [build_regular_fixtures: 全リーグのレギュラー日程を作り、最後に複数リーグの日程衝突を解消します]
#   処理: [1: リーグごとに開始日と最終節日を既定値とclampで決めます; 2: 節ごとの日付を偶数丸めで割り当てます; 3: 試合辞書を作り、衝突を解消します]
#   引数: [year: 年; leagues: {"name","team_ids","definition"} の配列; names_by_id: チームIDから表示名への辞書; memberships: チームIDから優先リーグ名への辞書]
#   戻り値: [Array[Dictionary]: レギュラー試合の辞書の配列（Python参照と同じキーと順序）]
# }
static func build_regular_fixtures(year: int, leagues: Array, names_by_id: Dictionary, memberships: Dictionary) -> Array[Dictionary]:
	var fixtures: Array[Dictionary] = []
	var maximum_day: int = promotion_playoff_day(year) - 7
	for entry: Dictionary in leagues:
		var league_name: String = str(entry.get("name", ""))
		var team_ids: Array[String] = []
		for raw_id: Variant in entry.get("team_ids", []) as Array:
			team_ids.append(str(raw_id))
		var rounds: Array = round_robin_rounds(team_ids)
		var definition: Dictionary = entry.get("definition", {}) as Dictionary
		# 開幕日が無ければ開始日、それも無ければ14日とし、1日未満にはしません。
		var start_day: int = maxi(1, int(JsonValue.number(definition.get("開幕日", definition.get("開始日", 14)), 14.0)))
		# 最終節日は開始日未満と入れ替え戦の7日前までに収めます。PythonのclampがNaNを扱わないためmin/maxで直接書きます。
		var requested_final: float = JsonValue.number(definition.get("最終節日", 330), 330.0)
		var clamped_final: float = maxf(float(start_day), minf(float(maximum_day), requested_final))
		var final_day: int = int(clamped_final)
		for round_index: int in range(1, rounds.size() + 1):
			var games: Array = rounds[round_index - 1] as Array
			var match_day: int = 0
			if rounds.size() <= 1:
				match_day = JsonValue.round_even((start_day + final_day) * 0.5)
			else:
				var progress: float = float(round_index - 1) / float(rounds.size() - 1)
				match_day = JsonValue.round_even(float(start_day) + float(final_day - start_day) * progress)
			for match_index: int in range(1, games.size() + 1):
				var pair: Array = games[match_index - 1] as Array
				var home_id: String = str(pair[0])
				var away_id: String = str(pair[1])
				fixtures.append({
					"id": "year%d:%s:R%d:M%d" % [year, league_name, round_index, match_index],
					"year": year,
					"league": league_name,
					"round": round_index,
					"day": match_day,
					"home_id": home_id,
					"away_id": away_id,
					"home_name": names_by_id.get(home_id, home_id),
					"away_name": names_by_id.get(away_id, away_id),
					"fixture_type": "REGULAR",
					"played": false,
					"home_score": null,
					"away_score": null,
					"watched": false,
				})
	resolve_multi_league_conflicts(fixtures, memberships, year)
	return fixtures


# {
#   責務: [resolve_multi_league_conflicts: 同じチームの同日試合を、優先リーグの日程を残して別日へずらします]
#   処理: [1: 優先リーグの所属数が多い順、日、IDの順（元の位置を最後の鍵）に並べます; 2: 各試合で両チームが空いている最も近い日へ、後ろを先に探して移します; 3: 見つからなければ前へ探し、それでも無ければ元の日を残します]
#   引数: [fixtures: 試合辞書の配列（dayを直接書き換えます）; memberships: チームIDから優先リーグ名への辞書; year: 年（入替戦日の上限計算に使います）]
#   戻り値: [void: fixturesの日付を書き換えます]
# }
static func resolve_multi_league_conflicts(fixtures: Array, memberships: Dictionary, year: int) -> void:
	var maximum: int = promotion_playoff_day(year) - 7
	# 並びの鍵は [-優先数, 日, ID, 元の位置] とし、同じ鍵でも元の位置で順序を決めます。
	var entries: Array = []
	for index: int in fixtures.size():
		var fixture: Dictionary = fixtures[index] as Dictionary
		var priority: int = 0
		for key: String in ["home_id", "away_id"]:
			if memberships.get(str(fixture.get(key, "")), "") == fixture.get("league", ""):
				priority += 1
		entries.append([-priority, int(JsonValue.number(fixture.get("day", 0), 0.0)), str(fixture.get("id", "")), index])
	entries.sort_custom(_compare_entries)
	var occupied: Dictionary = {}
	for entry: Array in entries:
		var fixture: Dictionary = fixtures[entry[3]] as Dictionary
		var team_ids: Array[String] = [str(fixture.get("home_id", "")), str(fixture.get("away_id", ""))]
		var day: int = int(JsonValue.number(fixture.get("day", 1), 1.0))
		for team_id: String in team_ids:
			if not occupied.has(team_id):
				occupied[team_id] = {}
		if _any_occupied(occupied, team_ids, day):
			var candidate: int = day + 1
			while candidate <= maximum and _any_occupied(occupied, team_ids, candidate):
				candidate += 1
			if candidate > maximum:
				candidate = day - 1
				while candidate >= 1 and _any_occupied(occupied, team_ids, candidate):
					candidate -= 1
			if candidate >= 1:
				day = candidate
				fixture["day"] = day
		for team_id: String in team_ids:
			var days: Dictionary = occupied[team_id] as Dictionary
			days[day] = true


# {
#   責務: [_compare_entries: 衝突解消の並び鍵を比べ、安定な全順序を与えます]
#   処理: [1: 先頭から3つの鍵を順に比べ、違いがあれば小さい方を先にします; 2: 全て同じなら元の位置で比べます]
#   引数: [left: 左の並び鍵; right: 右の並び鍵]
#   戻り値: [bool: leftを先に置くならtrue]
# }
static func _compare_entries(left: Array, right: Array) -> bool:
	# 鍵が同じ試合はPythonの安定ソートと同じく元の位置の順に並べます。
	for position: int in 3:
		if left[position] != right[position]:
			return left[position] < right[position]
	return left[3] < right[3]


# {
#   責務: [_any_occupied: 指定の日に、いずれかのチームが既に試合を入れているかを調べます]
#   処理: [1: 各チームの占有日の集合を順に調べます; 2: 一つでも占有していればtrueを返します]
#   引数: [occupied: チームIDから占有日集合への辞書; team_ids: 調べるチームIDの二つ; day: 調べる日]
#   戻り値: [bool: 占有されているならtrue]
# }
static func _any_occupied(occupied: Dictionary, team_ids: Array[String], day: int) -> bool:
	# 占有の記録がないチームは、空いているものとして扱います。
	for team_id: String in team_ids:
		if occupied.has(team_id) and (occupied[team_id] as Dictionary).has(day):
			return true
	return false
