# {
#   責務: [league_season_tests: リーグ進行（トーナメント・入替戦・日付進行・結果記録・年度切替）を、Python参照の操作列と状態の記録と照合します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _oracle: 読込済みのPython参照fixture]
# }
extends SceneTree

const REQUIRED_EVENTS: Array[String] = [
	"bye", "later_round", "champion", "multi_round_champion", "search_forward", "search_backward",
	"pk_home", "pk_away", "playoffs_created", "playoff_promoted", "playoff_kept", "playoff_tie",
	"prior_ranking_history", "prior_ranking_fallback", "watch_hit", "watch_missed", "watched_completed",
	"year_switch", "year_three", "fulltime_ignored", "already_played_ignored", "duplicate_result",
	"sort_tie", "standings_from_snapshot",
]
const REQUIRED_DATA_TAGS: Array[String] = ["three_level_chain", "lower_under_two", "name_collision", "multi_membership"]

var _assertions: int = 0
var _failures: int = 0
var _oracle: Dictionary = {}


# {
#   責務: [_initialize: fixtureを読み込み、事象の被覆・文字列とダイジェスト・シナリオの再生を順に照合します]
#   処理: [1: --oracleの指定を確認して読み込みます; 2: 読込失敗は失敗として記録します; 3: 被覆・ダイジェスト・文字列順・シナリオを照合し、結果を出力します]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	# 読込に失敗した場合は、後続の照合を行わず失敗として終えます。
	if not _load_oracle():
		_expect(false, "league season oracle must load")
		_finish()
		return
	_test_coverage()
	_test_digests()
	_test_string_order()
	_test_scenarios()
	_finish()


# {
#   責務: [_load_oracle: コマンド引数で指定されたfixtureを厳密なJSONとして読み込みます]
#   処理: [1: 引数が--oracleと1件だけか確認します; 2: StrictJsonReaderで読み、辞書であることを確かめます]
#   引数: []
#   戻り値: [bool: 読込に成功した場合true]
# }
func _load_oracle() -> bool:
	# 引数の誤りや非標準JSONは、空の検査で成功扱いにしません。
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
#   責務: [_test_coverage: fixtureが要求された事象とデータの性質を全て含むことを確かめます]
#   処理: [1: 必須の事象を一つずつ調べます; 2: 必須のデータの性質を一つずつ調べます; 3: シナリオ数を下限と比べます]
#   引数: []
#   戻り値: [void: 不足があれば試験失敗を記録します]
# }
func _test_coverage() -> void:
	# 検査の網羅が弱いと照合が通るだけになるため、必須の事象を明示して確かめます。
	var events: Array = _oracle["events"] as Array
	for tag: String in REQUIRED_EVENTS:
		_expect(events.has(tag), "coverage event present: " + tag)
	var data_tags: Array = _oracle["data_tags"] as Array
	for tag: String in REQUIRED_DATA_TAGS:
		_expect(data_tags.has(tag), "coverage data tag present: " + tag)
	_expect((_oracle["scenarios"] as Array).size() >= 24, "scenario count >= 24")


# {
#   責務: [_test_digests: 試合IDなどのSHA-256先頭2バイトを、Python参照と照合します]
#   処理: [1: 各文字列のダイジェストを本番の関数で求めます; 2: 先頭と2番目のバイトを期待値と比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_digests() -> void:
	# 日本語を含む試合IDでも、UTF-8のダイジェストが一致することを確かめます。
	for row: Dictionary in _oracle["digest_cases"] as Array:
		var text: String = str(row["text"])
		var digest: PackedByteArray = LeagueTournamentRules.fixture_digest(text)
		_expect(digest[0] == _to_int(row["first"]) and digest[1] == _to_int(row["second"]), "digest matches Python: " + text)


# {
#   責務: [_test_string_order: 文字列の大小関係が、Pythonの比較と一致することを確かめます]
#   処理: [1: 全ての組について、Godotの比較結果を期待値と比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_string_order() -> void:
	# 最終結果の並べ替えは文字列の比較に依存するため、組の全てを照合します。
	for row: Dictionary in _oracle["string_order_cases"] as Array:
		var left: String = str(row["left"])
		var right: String = str(row["right"])
		var same_order: bool = (left < right) == (row["less"] == true)
		_expect(same_order, "string order matches Python: " + left + " < " + right)


# {
#   責務: [_test_scenarios: 各シナリオを初期状態から再生し、操作ごとに結果と状態をPython参照と照合します]
#   処理: [1: 初期状態を作って比べます; 2: 操作を順に実行し、結果・保存回数・状態を比べます; 3: 最初の差分で、そのシナリオの再生を止めます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_scenarios() -> void:
	for scenario: Dictionary in _oracle["scenarios"] as Array:
		var name: String = str(scenario["name"])
		var state: LeagueSeasonState = _state_from_init(scenario["init"] as Dictionary)
		var initial_ok: bool = _expect_equal(_snapshot(state, true), scenario["initial"] as Dictionary, name + " initial state")
		if not initial_ok:
			continue
		var index: int = 0
		for step: Dictionary in scenario["steps"] as Array:
			var op: Dictionary = step["op"] as Dictionary
			var before: int = state.save_requests
			var result: Variant = _run_op(state, op)
			var label: String = "%s step %d (%s)" % [name, index, str(op["op"])]
			var expected_result: Variant = _normalize(step["result"])
			var same_result: bool = _normalize(result) == expected_result
			var result_ok: bool = _expect(same_result, label + " result")
			var delta_ok: bool = _expect(state.save_requests - before == _to_int(step["save_delta"]), label + " save requests")
			var state_ok: bool = _expect_equal(_snapshot(state, (step["state"] as Dictionary).has("history")), step["state"] as Dictionary, label + " state")
			if not (result_ok and delta_ok and state_ok):
				break
			index += 1


# {
#   責務: [_state_from_init: 初期条件から、Python参照と同じ初期日程を持つ状態を作ります]
#   処理: [1: 定義・選択肢・所属・選択を複製して写します; 2: 選択肢は一覧とIDの両方から同じ辞書を指すようにします; 3: 初期日程と所属の署名を作ります]
#   引数: [init: 初期条件の辞書]
#   戻り値: [LeagueSeasonState: 初期状態]
# }
func _state_from_init(init: Dictionary) -> LeagueSeasonState:
	var state: LeagueSeasonState = LeagueSeasonState.new()
	state.year = _to_int(init["year"])
	state.day = _to_int(init["day"])
	state.definitions = (init["definitions"] as Array).duplicate(true)
	state.tournaments = (init["tournaments"] as Array).duplicate(true)
	state.team_choices = (init["team_choices"] as Array).duplicate(true)
	for choice_value: Variant in state.team_choices:
		var choice: Dictionary = choice_value as Dictionary
		state.choices_by_id[str(choice["id"])] = choice
	state.league_memberships = (init["memberships"] as Dictionary).duplicate(true)
	state.league_participations = (init["participations"] as Dictionary).duplicate(true)
	for name: Variant in init["selected_leagues"] as Array:
		state.selected_leagues[str(name)] = true
	for name: Variant in init["selected_tournaments"] as Array:
		state.selected_tournaments[str(name)] = true
	state.fixtures = LeagueSeasonProgress.build_all_schedules(state)
	state.team_signature = state.current_signature()
	return state


# {
#   責務: [_run_op: 1件の操作を、Python参照と同じ名前と引数で実行します]
#   処理: [1: 操作名で分岐します; 2: 試合は識別子に、無ければnullに変換して返します]
#   引数: [state: リーグ進行の状態; op: 操作の辞書]
#   戻り値: [Variant: 操作の結果]
# }
func _run_op(state: LeagueSeasonState, op: Dictionary) -> Variant:
	var kind: String = str(op["op"])
	if kind == "advance_day":
		return _id_of(LeagueSeasonProgress.advance_day(state))
	if kind == "advance_to_next_matchday":
		return _id_of(LeagueSeasonProgress.advance_to_next_matchday(state))
	if kind == "next_matchday":
		return LeagueSeasonProgress.next_matchday(state)
	if kind == "ensure_playoffs":
		return _ids_of(LeaguePromotionRules.ensure_playoffs(state))
	if kind == "fixtures_on_day":
		var selected_only: bool = op["selected_only"] == true
		var unplayed_only: bool = op["unplayed_only"] == true
		var found: Array = LeagueSeasonProgress.fixtures_on_day(state, _to_int(op["day"]), selected_only, unplayed_only)
		return _ids_of(found)
	if kind == "set_day":
		state.day = _to_int(op["day"])
		return null
	if kind == "set_watch":
		state.watch_fixture_id = str(op["fixture_id"])
		return null
	if kind == "set_selection":
		state.selected_leagues = {}
		for name: Variant in op["leagues"] as Array:
			state.selected_leagues[str(name)] = true
		state.selected_tournaments = {}
		for name: Variant in op["tournaments"] as Array:
			state.selected_tournaments[str(name)] = true
		return null
	if kind == "apply_results":
		LeagueSeasonProgress.apply_headless_results(state, op["results"] as Array)
		return null
	if kind == "complete_watched":
		var remaining: Array = LeagueSeasonProgress.complete_watched_fixture(state, str(op["fixture_id"]), _to_int(op["home_score"]), _to_int(op["away_score"]))
		return _ids_of(remaining)
	if kind == "record_result":
		var target: Dictionary = state.fixture_by_id(str(op["fixture_id"]))
		var watched: bool = op["watched"] == true
		LeagueSeasonProgress.record_result(state, target, _to_int(op["home_score"]), _to_int(op["away_score"]), watched)
		return null
	if kind == "start_next_year":
		LeagueSeasonProgress.start_next_year(state)
		return null
	if kind == "standings":
		return state.standings(str(op["league"]))
	push_error("未知の操作: " + kind)
	return null


# {
#   責務: [_snapshot: 状態の検査用の全体を、Python参照と同じキーで作ります]
#   処理: [1: 年・日・試合・結果・所属・入替戦・進行・観戦・選択肢の所属・保存回数を写します; 2: 指定があれば年度履歴も写します]
#   引数: [state: リーグ進行の状態; include_history: 年度履歴を含めるか]
#   戻り値: [Dictionary: 比べるための状態の辞書]
# }
func _snapshot(state: LeagueSeasonState, include_history: bool) -> Dictionary:
	var choices: Dictionary = {}
	for team_id: Variant in state.choices_by_id.keys():
		choices[team_id] = (state.choices_by_id[team_id] as Dictionary).get("league")
	var snapshot: Dictionary = {
		"year": state.year,
		"day": state.day,
		"fixtures": state.fixtures,
		"last_results": state.last_results,
		"league_memberships": state.league_memberships,
		"league_participations": state.league_participations,
		"season_standings_snapshot": state.season_standings_snapshot,
		"promotion_events": state.promotion_events,
		"tournament_progress": state.tournament_progress,
		"watch_fixture_id": state.watch_fixture_id,
		"team_signature": state.team_signature,
		"choices": choices,
		"save_requests": state.save_requests,
	}
	if include_history:
		snapshot["history"] = state.history
	return snapshot


# {
#   責務: [_expect_equal: 状態をJSONの期待値と比べ、差分があれば記録します]
#   処理: [1: 両方を数値の表現を揃えてから比べます; 2: 一致しなければ失敗として記録します]
#   引数: [actual: 実際の状態; expected: 期待値; detail: 失敗時の説明]
#   戻り値: [bool: 一致すればtrue]
# }
func _expect_equal(actual: Dictionary, expected: Dictionary, detail: String) -> bool:
	var same: bool = _normalize(actual) == _normalize(expected)
	return _expect(same, detail)


# {
#   責務: [_normalize: 整数値の小数を整数へ揃え、小数部のある値はそのまま残します]
#   処理: [1: 配列と辞書は中身を再帰的に変換します; 2: 整数値のfloatだけをintにします; 3: その他はそのまま返します]
#   引数: [value: 比較する値]
#   戻り値: [Variant: 数値の表現を揃えた値]
# }
func _normalize(value: Variant) -> Variant:
	# JSONの数値は全てfloatとして読まれるため、整数値はintに揃えて比べます。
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
#   責務: [_id_of: 試合辞書から試合IDを返します]
#   処理: [1: 試合の辞書なら識別子を返します; 2: 無ければnullを返します]
#   引数: [fixture: 試合辞書またはnull]
#   戻り値: [Variant: 試合ID、無ければnull]
# }
func _id_of(fixture: Variant) -> Variant:
	if fixture is Dictionary and not (fixture as Dictionary).is_empty():
		return (fixture as Dictionary).get("id")
	return null


# {
#   責務: [_ids_of: 試合辞書の配列を試合IDの配列に変換します]
#   処理: [1: 各試合の識別子を順に集めます]
#   引数: [fixtures: 試合辞書の配列]
#   戻り値: [Array: 試合IDの配列]
# }
func _ids_of(fixtures: Array) -> Array:
	var ids: Array = []
	for fixture: Variant in fixtures:
		ids.append((fixture as Dictionary).get("id"))
	return ids


# {
#   責務: [_to_int: JSON由来の数値を整数へ変換します]
#   処理: [1: JSONの数値はfloatとして読まれるため、整数へ切り捨てます]
#   引数: [value: JSON由来の数値]
#   戻り値: [int: 切り捨てた整数]
# }
func _to_int(value: Variant) -> int:
	# 期待値と入力の数値を、Pythonのint()と同じく小数部を切り捨てて扱います。
	return int(value as float)


# {
#   責務: [_expect: 一つの条件を数え、満たされない場合は失敗として記録します]
#   処理: [1: 検査数を増やします; 2: 条件が偽なら失敗数を増やし、詳細を出力します]
#   引数: [condition: 満たすべき条件; detail: 失敗時に出す説明]
#   戻り値: [bool: 条件を満たせばtrue]
# }
func _expect(condition: bool, detail: String) -> bool:
	# 複数の差分を一回の実行で見つけられるよう、失敗後も残りを照合します。
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("League season assertion: " + detail)
	return condition


# {
#   責務: [_finish: 完了マーカーを出力し、失敗の有無を終了コードに反映します]
#   処理: [1: 検査数と失敗数を出力します; 2: 失敗が0なら終了コード0で終えます]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _finish() -> void:
	# 専用のマーカーがない実行は、途中終了として扱われます。
	print("KADOCALCIO_LEAGUE_SEASON_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
