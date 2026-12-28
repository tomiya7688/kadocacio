# {
#   責務: [league_team_history_tests: チーム別戦績の読み出しを、Python参照fixtureと照合し、Pythonが読めない壊れた値の扱いを個別に確かめます]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _oracle: 読込済みのPython参照fixture]
# }
extends SceneTree

var _assertions: int = 0
var _failures: int = 0
var _oracle: Dictionary = {}


# {
#   責務: [_initialize: fixtureを読み込み、場合の照合・文字列の大小・壊れた値・複製の独立を順に確かめます]
#   処理: [1: --oracleの指定を確認して読み込みます; 2: 読込失敗は失敗として記録します; 3: 各検査を実行し、結果を出力します]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	if not _load_oracle():
		_expect(false, "league team history oracle must load")
		_finish()
		return
	_test_cases()
	_test_string_order()
	_test_broken_values()
	_test_null_values()
	_test_copies_are_independent()
	_test_list_key()
	_finish()


# {
#   責務: [_test_null_values: null の名前とIDが「<null>」として出ず、空の扱いと代わりのIDになることを確かめます]
#   処理: [1: nullの名前・IDを含む履歴を作ります; 2: チーム一覧が代わりのIDを名前に使うことを比べます; 3: リーグ名と結果の読み出しに<null>が出ないことを比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_null_values() -> void:
	var state: LeagueSeasonState = LeagueSeasonState.new()
	state.year = 3
	state.definitions = [{"リーグ名": null}, {"リーグ名": "東部リーグ"}]
	state.choices_by_id = {"t1": {"id": "t1", "name": null}}
	state.season_standings_snapshot = {"東部リーグ": []}
	state.history = [{
		"year": 2,
		"leagues": {"東部リーグ": {"standings": [{"team_id": null, "name": null}, {"team_id": "t2", "name": null}], "results": [{"fixture_id": null, "home_id": "t2", "home_name": null, "away_id": null, "away_name": null, "day": 1, "round": 1}]}},
	}]
	_expect_same(LeagueTeamHistory.text_of(null, "x"), "x", "null text uses the fallback")
	_expect_same(LeagueTeamHistory.historical_teams(state), [
		{"team_id": "t1", "name": "t1"},
		{"team_id": "t2", "name": "t2"},
	], "a null name is replaced by the id and a null id is skipped")
	_expect_same(LeagueTeamHistory.league_names_for_year(state, 3), ["東部リーグ"], "a null league name is skipped")
	var rows: Array = LeagueTeamHistory.team_standings_for_year(state, "t2", 2)
	_expect_same(rows.size(), 1, "the team's rank is found after a null id row")
	var results: Array = LeagueTeamHistory.team_results_for_year(state, "t2", 2)
	_expect_same(results.size(), 1, "the team's result is found by id")
	_expect_same(LeagueTeamHistory.text_of((results[0] as Dictionary).get("fixture_id")), "", "a null fixture id is empty text")


# {
#   責務: [_test_list_key: チーム一覧を作り直す条件が、履歴の件数・年・選択肢の変化にだけ反応することを確かめます]
#   処理: [1: 試合の消化だけでは条件が変わらないことを比べます; 2: 履歴の件数・年・選択肢の名前で変わることを比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_list_key() -> void:
	var state: LeagueSeasonState = LeagueSeasonState.new()
	state.year = 2
	state.definitions = [{"リーグ名": "東部リーグ"}]
	state.choices_by_id = {"t1": {"id": "t1", "name": "Alpha"}}
	state.fixtures = [_fixture("a", 1, 1, false)]
	var before: Array = LeagueTeamHistory.team_list_key(state)
	state.fixtures[0]["played"] = true
	_expect(LeagueTeamHistory.team_list_key(state) == before, "a played match keeps the team list key")
	state.choices_by_id["t1"] = {"id": "t1", "name": "Beta"}
	var renamed: Array = LeagueTeamHistory.team_list_key(state)
	_expect(renamed != before, "a renamed choice changes the team list key")
	# 履歴の追加は、名前を変えた後の条件を基準にして比べます（名前の変更だけで成功しないようにするため）。
	state.history = [{"year": 1, "leagues": {}}]
	_expect(LeagueTeamHistory.team_list_key(state) != renamed, "a new history entry changes the team list key")


# {
#   責務: [_load_oracle: コマンド引数で指定されたfixtureを厳密なJSONとして読み込みます]
#   処理: [1: 引数が--oracleと1件だけか確認します; 2: StrictJsonReaderで読み、辞書であることを確かめます]
#   引数: []
#   戻り値: [bool: 読込に成功した場合true]
# }
func _load_oracle() -> bool:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != "--oracle":
		push_error("--oracleにPython参照fixtureを指定してください")
		return false
	var result: Dictionary = StrictJsonReader.read_file(args[1])
	if result["error"] != "" or not result["data"] is Dictionary:
		push_error("fixtureを読めません: " + str(result["error"]))
		return false
	_oracle = result["data"] as Dictionary
	return true


# {
#   責務: [_test_cases: 各場合の年度・チーム・結果・順位をPython参照と照合します]
#   処理: [1: 場合の状態を作ります; 2: 年度、全チーム、年ごとのリーグ・全結果を比べます; 3: 各チームの順位と試合結果を比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_cases() -> void:
	for case_value: Variant in _oracle["cases"] as Array:
		var case: Dictionary = case_value as Dictionary
		var name: String = str(case["name"])
		var state: LeagueSeasonState = _state_from_document(case["state"] as Dictionary)
		var expected: Dictionary = case["expected"] as Dictionary
		_expect_same(LeagueSeasonHistory.available_years(state), expected["available_years"], name + " available years")
		_expect_same(LeagueTeamHistory.historical_teams(state), expected["historical_teams"], name + " historical teams")
		var years: Dictionary = expected["years"] as Dictionary
		for year_key: Variant in years.keys():
			var year: int = int(str(year_key))
			var year_row: Dictionary = years[year_key] as Dictionary
			var label: String = "%s year%d" % [name, year]
			_expect_same(LeagueTeamHistory.league_names_for_year(state, year), year_row["league_names"], label + " league names")
			_expect_same(LeagueTeamHistory.all_results_for_year(state, year), year_row["all_results"], label + " all results")
			var teams: Dictionary = year_row["teams"] as Dictionary
			for team_key: Variant in teams.keys():
				var team_id: String = str(team_key)
				var team_row: Dictionary = teams[team_key] as Dictionary
				var detail: String = "%s team %s" % [label, team_id]
				_expect_same(LeagueTeamHistory.team_standings_for_year(state, team_id, year), team_row["standings"], detail + " standings")
				_expect_same(LeagueTeamHistory.team_results_for_year(state, team_id, year), team_row["results"], detail + " results")


# {
#   責務: [_test_string_order: 結果の並べ替えに使う文字列の大小を、Python参照の組と照合します]
#   処理: [1: 各組の左が右より小さいかをGodotの比較で求めます; 2: Pythonの結果と比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_string_order() -> void:
	for row_value: Variant in _oracle["string_order_cases"] as Array:
		var row: Dictionary = row_value as Dictionary
		var left: String = str(row["left"])
		var right: String = str(row["right"])
		_expect((left < right) == (row["less"] == true) as bool, "string order matches Python: " + left + " < " + right)


# {
#   責務: [_test_broken_values: Pythonでは例外になる壊れた値について、読み飛ばすか既定値にする規則を確かめます]
#   処理: [1: 辞書でない履歴・文字列の年・辞書でない順位行を含む状態を作ります; 2: 年度と全チームが壊れた値を除いて読めることを確かめます; 3: 試合の日が読めない値は0、消化済みの判定は真偽の規則に従うことを確かめます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_broken_values() -> void:
	var state: LeagueSeasonState = LeagueSeasonState.new()
	state.year = 3
	state.definitions = [{"リーグ名": "東部リーグ"}]
	state.choices_by_id = {"t1": {"id": "t1", "name": "Alpha"}}
	state.season_standings_snapshot = {"東部リーグ": []}
	state.history = [
		5,
		"x",
		null,
		{"year": "abc", "leagues": {"東部リーグ": {"standings": [{"team_id": "t1", "name": "Alpha"}], "results": []}}},
		{"year": 2, "leagues": {"東部リーグ": {"standings": [7, {"team_id": "t2", "name": "Beta"}], "results": []}}, "results": []},
	]
	_expect_same(LeagueSeasonHistory.available_years(state), [3, 2], "entries that are not years are skipped")
	_expect_same(LeagueTeamHistory.historical_teams(state), [
		{"team_id": "t1", "name": "Alpha"},
		{"team_id": "t2", "name": "Beta"},
	], "non-dictionary standings rows are skipped")
	state.fixtures = [
		5,
		_fixture("b", "x", 1, 1),
		_fixture("a", 1, 1, true),
		_fixture("c", 1, 1, ""),
		_fixture("d", 1, 1, 0),
	]
	_expect_same(_ids(LeagueTeamHistory.all_results_for_year(state, 3)), ["b", "a"], "unreadable day is 0 and truthy played counts")
	_expect_same(_ids(LeagueTeamHistory.team_results_for_year(state, "t1", 3)), ["b", "a"], "results with day 0 come first")


# {
#   責務: [_test_copies_are_independent: 返した値を書き換えても状態と次の読み出しが変わらないことを確かめます]
#   処理: [1: 履歴と全結果の複製を作ります; 2: 返した値を書き換えます; 3: 状態の履歴と次の読み出しが元と同じか比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_copies_are_independent() -> void:
	var state: LeagueSeasonState = LeagueSeasonState.new()
	state.year = 2
	state.definitions = [{"リーグ名": "東部リーグ"}]
	state.choices_by_id = {"t1": {"id": "t1", "name": "Alpha"}}
	state.season_standings_snapshot = {"東部リーグ": []}
	state.history = [{"year": 1, "leagues": {}, "results": [{"fixture_id": "f1", "home_id": "t1", "home_name": "Alpha", "day": 1, "round": 1}]}]
	var before: Array = state.history.duplicate(true)
	var teams: Array = LeagueTeamHistory.historical_teams(state)
	(teams[0] as Dictionary)["name"] = "changed"
	var results: Array = LeagueTeamHistory.all_results_for_year(state, 1)
	(results[0] as Dictionary)["home_name"] = "changed"
	var team_results: Array = LeagueTeamHistory.team_results_for_year(state, "t1", 1)
	(team_results[0] as Dictionary)["home_name"] = "changed"
	_expect_same(state.history, before, "the stored history is not changed by returned values")
	_expect_same(LeagueTeamHistory.historical_teams(state)[0], {"team_id": "t1", "name": "Alpha"}, "a second read is not changed")
	_expect_same(_ids(LeagueTeamHistory.all_results_for_year(state, 1)), ["f1"], "a second result read is not changed")


# {
#   責務: [_fixture: 壊れた値を含む試合の辞書を作ります]
#   処理: [1: 日と消化済みの値を指定の値にし、他は固定の値にします]
#   引数: [fid: 試合ID; day: 日の値; round_no: 回戦; played: 消化済みの値]
#   戻り値: [Dictionary: 試合の辞書]
# }
func _fixture(fid: String, day: Variant, round_no: int, played: Variant) -> Dictionary:
	return {
		"id": fid, "year": 3, "league": "東部リーグ", "tournament": "", "round": round_no, "day": day,
		"home_id": "t1", "away_id": "t2", "home_name": "Alpha", "away_name": "Beta",
		"home_score": 1, "away_score": 0, "watched": false, "fixture_type": "REGULAR",
		"competition_label": "", "home_penalties": null, "away_penalties": null,
		"played": played,
	}


# {
#   責務: [_ids: 試合結果の配列から試合IDの配列を作ります]
#   処理: [1: 各結果のfixture_idを順に集めます]
#   引数: [rows: 試合結果の配列]
#   戻り値: [Array: 試合IDの配列]
# }
func _ids(rows: Array) -> Array:
	var ids: Array = []
	for row: Variant in rows:
		ids.append(str((row as Dictionary).get("fixture_id", "")))
	return ids


# {
#   責務: [_state_from_document: Python参照の場合の入力から、リーグ進行の状態を作ります]
#   処理: [1: 年・履歴・リーグ名・選択肢・試合・順位表を写します; 2: 選択肢は一覧とIDの両方から同じ辞書を指すようにします]
#   引数: [document: 場合の入力]
#   戻り値: [LeagueSeasonState: 状態]
# }
func _state_from_document(document: Dictionary) -> LeagueSeasonState:
	var state: LeagueSeasonState = LeagueSeasonState.new()
	state.year = int(document["year"] as float)
	state.history = (document["history"] as Array).duplicate(true)
	for name: Variant in document["league_names"] as Array:
		state.definitions.append({"リーグ名": str(name)})
	for choice_value: Variant in document["choices"] as Array:
		var choice: Dictionary = (choice_value as Dictionary).duplicate(true)
		state.team_choices.append(choice)
		state.choices_by_id[str(choice["id"])] = choice
	state.fixtures = (document["fixtures"] as Array).duplicate(true)
	state.season_standings_snapshot = (document["snapshot"] as Dictionary).duplicate(true)
	return state


# {
#   責務: [_expect_same: 2つの値を数の表記を揃えて比べ、違えば失敗として記録します]
#   処理: [1: 両方を正規化して比べます; 2: 差があれば詳細を出します]
#   引数: [actual: 実際の値; expected: 期待する値; detail: 失敗時の説明]
#   戻り値: [bool: 同じならtrue]
# }
func _expect_same(actual: Variant, expected: Variant, detail: String) -> bool:
	var same: bool = _normalize(actual) == _normalize(expected)
	if not same:
		push_error("expected %s / actual %s" % [JSON.stringify(_normalize(expected)), JSON.stringify(_normalize(actual))])
	return _expect(same, detail)


# {
#   責務: [_normalize: 整数値の小数を整数へ揃えて、JSON由来の数値の表記差を消します]
#   処理: [1: 配列と辞書は中身を再帰的に変換します; 2: 整数値のfloatはintにします; 3: その他はそのまま返します]
#   引数: [value: 比較する値]
#   戻り値: [Variant: 表記を揃えた値]
# }
func _normalize(value: Variant) -> Variant:
	if value is float:
		var number: float = value as float
		if number == floor(number):
			return int(number)
		return number
	if value is Array:
		var items: Array = []
		for item: Variant in value as Array:
			items.append(_normalize(item))
		return items
	if value is Dictionary:
		var converted: Dictionary = {}
		var source: Dictionary = value as Dictionary
		for key: Variant in source.keys():
			converted[key] = _normalize(source[key])
		return converted
	return value


# {
#   責務: [_expect: 一つの条件を数え、満たされない場合は失敗として記録します]
#   処理: [1: 検査数を増やします; 2: 条件が偽なら失敗数を増やし、詳細を出力します]
#   引数: [condition: 満たすべき条件; detail: 失敗時に出す説明]
#   戻り値: [bool: 条件を満たせばtrue]
# }
func _expect(condition: bool, detail: String) -> bool:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("League team history assertion: " + detail)
	return condition


# {
#   責務: [_finish: 完了マーカーを出力し、失敗の有無を終了コードに反映します]
#   処理: [1: 検査数と失敗数を出力します; 2: 失敗が0なら終了コード0で終えます]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _finish() -> void:
	print("KADOCALCIO_LEAGUE_TEAM_HISTORY_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
