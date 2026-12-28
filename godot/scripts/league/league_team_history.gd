# {
#   責務: [LeagueTeamHistory: チーム別の戦績（チームの一覧・年度ごとのリーグ名・順位・試合結果）を、Python参照のLeagueManagerと同じ規則で読み出します]
#   フィールド: []
#   補足: [読み取り専用で状態を書き換えません。公開の関数は複製を返し、内部の関数（_で始まるもの）は読むだけで複製しません。小文字化はcasefoldの代わりにto_lowerを使うため、一部の文字（例: ß）で並び順がPythonと異なります。nullの名前やIDは空の文字（名前はIDの代わり）として扱い、表示に"<null>"を出しません]
# }
class_name LeagueTeamHistory
extends RefCounted


# {
#   責務: [text_of: 読み込んだ値を表示や照合に使う文字にします]
#   処理: [1: nullならfallbackを返します; 2: それ以外は文字列に変換します]
#   引数: [value: 読み込んだ値; fallback: nullの時に使う文字]
#   戻り値: [String: 文字]
# }
static func text_of(value: Variant, fallback: String = "") -> String:
	return fallback if value == null else str(value)


# {
#   責務: [team_list_key: チーム一覧を作り直すかを判断する条件を返します（Pythonのhistorical_teamsのキャッシュ条件と同じ）]
#   処理: [1: 履歴の件数と今年を入れます; 2: 選択肢のIDを並べ、IDと名前の組を入れます]
#   引数: [state: リーグ進行の状態]
#   戻り値: [Array: 条件の配列（前回と == で比べます）]
# }
static func team_list_key(state: LeagueSeasonState) -> Array:
	var key: Array = [state.history.size(), state.year]
	var choice_ids: Array = state.choices_by_id.keys()
	choice_ids.sort()
	for choice_key: Variant in choice_ids:
		var choice: Variant = state.choices_by_id[choice_key]
		var choice_name: String = text_of((choice as Dictionary).get("name")) if choice is Dictionary else ""
		key.append([str(choice_key), choice_name])
	return key


# {
#   責務: [historical_teams: 選択肢と履歴の全チームを、名前の小文字の順で複製して返します]
#   処理: [1: 内部でチーム一覧を作ります; 2: 各項目を複製して返します]
#   引数: [state: リーグ進行の状態]
#   戻り値: [Array: {team_id, name} の辞書の配列]
# }
static func historical_teams(state: LeagueSeasonState) -> Array:
	var ordered: Array = []
	for team: Dictionary in _team_entries(state):
		ordered.append(team.duplicate(true))
	return ordered


# {
#   責務: [_team_entries: 全チームを名前の小文字の順で、複製せずに作ります]
#   処理: [1: 選択肢のチームを名前付きで登録します（名前が無ければIDを名前にします）; 2: 新しい年から順に、順位表と試合結果に出るチームを未登録の時だけ足します; 3: 小文字の名前で並べ、同じ名前は登録の順を保ちます]
#   引数: [state: リーグ進行の状態]
#   戻り値: [Array: {team_id, name} の辞書の配列（読むだけで書き換えないこと）]
# }
static func _team_entries(state: LeagueSeasonState) -> Array:
	var teams: Dictionary = {}
	var order: Array = []
	for choice_key: Variant in state.choices_by_id.keys():
		var choice_id: String = str(choice_key)
		var choice: Variant = state.choices_by_id[choice_key]
		var choice_name: String = text_of((choice as Dictionary).get("name"), choice_id) if choice is Dictionary else choice_id
		_register_team(teams, order, choice_id, choice_name)
	for year: int in LeagueSeasonHistory.available_years(state):
		for league_name: String in league_names_for_year(state, year):
			for row: Variant in LeagueSeasonHistory.standings_ref_for_year(state, league_name, year):
				if not row is Dictionary:
					continue
				var entry: Dictionary = row as Dictionary
				var team_id: String = text_of(entry.get("team_id"))
				if not team_id.is_empty():
					_register_team(teams, order, team_id, text_of(entry.get("name"), team_id))
		for result: Variant in _results_ref(state, year):
			for side: String in ["home", "away"]:
				var result_entry: Dictionary = result as Dictionary
				var side_id: String = text_of(result_entry.get(side + "_id"))
				if not side_id.is_empty():
					_register_team(teams, order, side_id, text_of(result_entry.get(side + "_name"), side_id))
	var entries: Array = []
	for index: int in order.size():
		var team: Dictionary = teams[order[index]] as Dictionary
		entries.append([str(team["name"]).to_lower(), index, team])
	entries.sort_custom(_compare_team_entries)
	var sorted: Array = []
	for entry: Array in entries:
		sorted.append(entry[2])
	return sorted


# {
#   責務: [_register_team: チームを登録簿に、まだ無ければ入れます]
#   処理: [1: 既に登録があれば何もしません（先に登録された名前を優先します）; 2: 無ければ登録順を覚えて入れます]
#   引数: [teams: チームIDから {team_id, name} の登録簿; order: 登録順のチームID; team_id: チームID; name: 名前]
#   戻り値: [void: 登録簿と登録順を書き換えます]
# }
static func _register_team(teams: Dictionary, order: Array, team_id: String, name: String) -> void:
	if teams.has(team_id):
		return
	teams[team_id] = {"team_id": team_id, "name": name}
	order.append(team_id)


# {
#   責務: [league_names_for_year: 指定の年に存在したリーグ名を順に返します]
#   処理: [1: 今年は登録のリーグ名を、空でないものだけ返します; 2: 過去の年は履歴のリーグの名前を、履歴の順に返します（無い・辞書でない時は空）]
#   引数: [state: リーグ進行の状態; year: 年]
#   戻り値: [Array: リーグ名の文字列の配列]
# }
static func league_names_for_year(state: LeagueSeasonState, year: int) -> Array:
	var names: Array = []
	if year == state.year:
		for entry: Variant in state.definitions:
			if entry is Dictionary:
				var name: String = text_of((entry as Dictionary).get("リーグ名"))
				if not name.is_empty():
					names.append(name)
		return names
	var leagues: Variant = LeagueSeasonHistory.entry_for_year(state, year).get("leagues", {})
	if leagues is Dictionary:
		for name: Variant in (leagues as Dictionary).keys():
			names.append(str(name))
	return names


# {
#   責務: [team_standings_for_year: 指定のチームが、指定の年に各リーグの順位表で何位だったかを返します]
#   処理: [1: 年のリーグごとに順位表を調べます; 2: チームの行を複製し、年・リーグ・順位（1始まり）を加えます]
#   引数: [state: リーグ進行の状態; team_id: チームID; year: 年]
#   戻り値: [Array: 順位行の複製の配列（リーグの順）]
# }
static func team_standings_for_year(state: LeagueSeasonState, team_id: String, year: int) -> Array:
	var standings: Array = []
	for league_name: String in league_names_for_year(state, year):
		var table: Array = LeagueSeasonHistory.standings_ref_for_year(state, league_name, year)
		for index: int in table.size():
			var row: Variant = table[index]
			if not row is Dictionary or text_of((row as Dictionary).get("team_id")) != team_id:
				continue
			var item: Dictionary = (row as Dictionary).duplicate(true)
			item["year"] = year
			item["league"] = league_name
			item["rank"] = index + 1
			standings.append(item)
	return standings


# {
#   責務: [team_results_for_year: 指定のチームの、指定の年の試合結果を日・回戦・IDの順で返します]
#   処理: [1: 年の全結果から、IDが一致するものを選びます; 2: IDが両方空の古い結果は、その年の名前に一致した時だけ選びます; 3: 所属側（home/away）を加えて日・回戦・IDの順に並べます]
#   引数: [state: リーグ進行の状態; team_id: チームID; year: 年]
#   戻り値: [Array: 試合結果の複製の配列]
# }
static func team_results_for_year(state: LeagueSeasonState, team_id: String, year: int) -> Array:
	var known_names: Dictionary = {}
	var choice: Variant = state.choices_by_id.get(team_id, {})
	if choice is Dictionary:
		var choice_name: String = text_of((choice as Dictionary).get("name"))
		if not choice_name.is_empty():
			known_names[choice_name] = true
	for row: Variant in team_standings_for_year(state, team_id, year):
		var name: String = text_of((row as Dictionary).get("name"))
		if not name.is_empty():
			known_names[name] = true
	var matched: Array = []
	for result: Variant in _results_ref(state, year):
		var result_entry: Dictionary = result as Dictionary
		var ids: Array = [text_of(result_entry.get("home_id")), text_of(result_entry.get("away_id"))]
		var names: Array = [text_of(result_entry.get("home_name")), text_of(result_entry.get("away_name"))]
		var side: String = ""
		if ids[0] == team_id or ids[1] == team_id:
			side = "home" if ids[0] == team_id else "away"
		elif ids[0] == "" and ids[1] == "" and (known_names.has(names[0]) or known_names.has(names[1])):
			side = "home" if known_names.has(names[0]) else "away"
		else:
			continue
		var item: Dictionary = result_entry.duplicate(true)
		if not item.has("year"):
			item["year"] = year
		item["team_side"] = side
		matched.append(item)
	var entries: Array = []
	for index: int in matched.size():
		var item: Dictionary = matched[index] as Dictionary
		entries.append([
			int(JsonValue.number(item.get("day", 0), 0.0)),
			int(JsonValue.number(item.get("round", 0), 0.0)),
			text_of(item.get("fixture_id")),
			index,
			item,
		])
	entries.sort_custom(_compare_result_entries)
	var ordered: Array = []
	for entry: Array in entries:
		ordered.append(entry[4])
	return ordered


# {
#   責務: [all_results_for_year: 指定の年の全ての消化済みの試合結果を、複製の配列で返します]
#   処理: [1: 内部で結果の一覧を読みます; 2: 各項目を複製して返します]
#   引数: [state: リーグ進行の状態; year: 年]
#   戻り値: [Array: 結果の辞書の複製の配列]
# }
static func all_results_for_year(state: LeagueSeasonState, year: int) -> Array:
	var copied: Array = []
	for result: Variant in _results_ref(state, year):
		copied.append((result as Dictionary).duplicate(true))
	return copied


# {
#   責務: [_results_ref: 指定の年の全ての消化済みの試合結果を、複製せずに返します]
#   処理: [1: 今年は消化済みの試合を結果にします; 2: 過去の年は結果の一覧の辞書を集めます; 3: 結果の一覧が無ければ、リーグの結果と入替戦の結果をIDで重複を除いて復元します]
#   引数: [state: リーグ進行の状態; year: 年]
#   戻り値: [Array: 結果の辞書の配列（読むだけで書き換えないこと）]
# }
static func _results_ref(state: LeagueSeasonState, year: int) -> Array:
	if year == state.year:
		var current: Array = []
		for fixture: Variant in state.fixtures:
			if fixture is Dictionary and _truthy((fixture as Dictionary).get("played")):
				current.append(LeagueSeasonProgress.result_from_fixture(fixture as Dictionary))
		return current
	var entry: Dictionary = LeagueSeasonHistory.entry_for_year(state, year)
	var stored: Variant = entry.get("results")
	if stored is Array:
		var items: Array = []
		for item: Variant in stored as Array:
			if item is Dictionary:
				items.append(item)
		return items
	# 古いセーブは結果の一覧を持たないため、リーグごとの結果と入替戦の結果から同じ規則で復元します。
	var reconstructed: Array = []
	var known: Dictionary = {}
	var leagues: Variant = entry.get("leagues", {})
	if leagues is Dictionary:
		for league: Variant in (leagues as Dictionary).values():
			if not league is Dictionary:
				continue
			var league_results: Variant = (league as Dictionary).get("results", [])
			if league_results is Array:
				for result: Variant in league_results as Array:
					_append_unknown_result(reconstructed, known, result)
	var playoffs: Variant = entry.get("promotion_playoffs", [])
	if playoffs is Array:
		for result: Variant in playoffs as Array:
			_append_unknown_result(reconstructed, known, result)
	return reconstructed


# {
#   責務: [_append_unknown_result: 辞書の結果を、既知のIDでなければ足します]
#   処理: [1: 辞書でなければ何もしません; 2: IDが空でなく既に登録済みなら何もしません; 3: 辞書を足し、空でないIDを登録します]
#   引数: [results: 結果の配列; known: 登録済みの試合ID; value: 結果の値]
#   戻り値: [void: 配列と登録済みIDを書き換えます]
# }
static func _append_unknown_result(results: Array, known: Dictionary, value: Variant) -> void:
	if not value is Dictionary:
		return
	var fixture_id: String = text_of((value as Dictionary).get("fixture_id"))
	if not fixture_id.is_empty() and known.has(fixture_id):
		return
	results.append(value)
	if not fixture_id.is_empty():
		known[fixture_id] = true


# {
#   責務: [_truthy: 値をPythonの真偽（None・0・空文字・空の配列と辞書は偽）で判定します]
#   処理: [1: 真偽値はそのまま返します; 2: 数値は0以外を真、文字列と配列と辞書は空でなければ真にします; 3: それ以外（null等）は偽にします]
#   引数: [value: 判定する値]
#   戻り値: [bool: 真ならtrue]
# }
static func _truthy(value: Variant) -> bool:
	if value is bool:
		return value as bool
	if value is int or value is float:
		return (value as float) != 0.0
	if value is String:
		return not (value as String).is_empty()
	if value is Array:
		return not (value as Array).is_empty()
	if value is Dictionary:
		return not (value as Dictionary).is_empty()
	return false


# {
#   責務: [_compare_team_entries: 2つのチームの並び順を返します]
#   処理: [1: 小文字の名前を比べます; 2: 同じなら登録の順を比べます]
#   引数: [left: [小文字の名前, 登録順, チーム]; right: 同じ形]
#   戻り値: [bool: leftをrightより前にする時true]
# }
static func _compare_team_entries(left: Array, right: Array) -> bool:
	if left[0] != right[0]:
		return left[0] < right[0]
	return left[1] < right[1]


# {
#   責務: [_compare_result_entries: 2つの試合結果の並び順を返します]
#   処理: [1: 日、回戦、試合IDの順に比べます; 2: 同じなら元の順を比べます]
#   引数: [left: [日, 回戦, 試合ID, 元の順, 結果]; right: 同じ形]
#   戻り値: [bool: leftをrightより前にする時true]
# }
static func _compare_result_entries(left: Array, right: Array) -> bool:
	for key: int in 3:
		if left[key] != right[key]:
			return left[key] < right[key]
	return left[3] < right[3]
