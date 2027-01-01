# {
#   責務: [league_match_simulator_tests: リーグ試合の描画なし計算（種・記録・消化済み・欠落・刻み上限・会場・通し1試合）を実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数; _oracle: Python参照の種の期待値; _home: ホームの選択データ; _away: アウェイの選択データ]
#   補足: [試合全体のPython照合ではありません。得点がPythonと一致することは検査しません]
# }
extends SceneTree

const HOME_FILE: String = "kadoka_original_A/AOBA UNITED.json"
const AWAY_FILE: String = "kadoka_original_A/LOAD SPIn.json"
const SHORT_STEP_LIMIT: int = 400
const SEED_FLOOR_TEXT: String = "9223372036854775808"

var _assertions: int = 0
var _failures: int = 0
var _oracle: Dictionary = {}
var _home: Dictionary = {}
var _away: Dictionary = {}


# {
#   責務: [_initialize: 検査本体を遅延呼出しへ登録します]
#   処理: [1: SceneTree初期化後に_runを実行する]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_expect: 条件を数え、偽なら失敗として記録します]
#   処理: [1: 検査数を増やす; 2: 偽なら失敗数を増やしてエラーを出す]
#   引数: [condition: 成否; label: 診断名]
#   戻り値: [void]
# }
func _expect(condition: Variant, label: String) -> void:
	_assertions += 1
	if not (condition as bool):
		_failures += 1
		push_error(label)


# {
#   責務: [_as_int: 辞書の値を整数として取り出します]
#   処理: [1: 値を整数として返す]
#   引数: [value: 整数として扱う値]
#   戻り値: [int: 整数の値]
# }
func _as_int(value: Variant) -> int:
	return value as int


# {
#   責務: [_finish: 通過数と失敗数を出力し、結果に応じて終了します]
#   処理: [1: 検査数から失敗数を引いて通過数を求める; 2: マーカー行を出す; 3: 失敗が無ければ0で終了する]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _finish() -> void:
	print("KADOCALCIO_LEAGUE_MATCH_SIMULATOR_TESTS: passed=%d failed=%d" % [_assertions - _failures, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_run: オラクルと公開チームを読み、各検査を順に実行して終了します]
#   処理: [1: --oracleを読む（失敗は記録）; 2: 公開チームを読む; 3: 種・短い刻みの決定性・欠落・消化済み・刻み上限・拒否・結果の形・会場を検査; 4: 通し1試合を検査; 5: 終了する]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	_expect(_load_oracle(), "league match seed oracle must load")
	_home = _choice(HOME_FILE)
	_away = _choice(AWAY_FILE)
	if _home.is_empty() or _away.is_empty():
		_finish()
		return
	_check_seeds()
	_check_short_determinism()
	_check_already_played()
	_check_missing_choice()
	_check_short_limit_records_nothing()
	_check_rejected_match()
	_check_result_keys()
	_check_venue_and_payload()
	_check_full_match()
	_finish()


# {
#   責務: [_load_oracle: --oracleで指定されたPython参照の種のJSONを読みます]
#   処理: [1: 引数から--oracleの次の値を探す; 2: JSONを読んで辞書か確かめる; 3: 辞書なら保存して真を返す]
#   引数: []
#   戻り値: [bool: 読めたらtrue]
# }
func _load_oracle() -> bool:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var index: int = args.find("--oracle")
	if index < 0 or index + 1 >= args.size():
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[index + 1]))
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	_oracle = parsed as Dictionary
	return true


# {
#   責務: [_check_seeds: 試合の種がPythonのleague_fixture_seedと同じ10進文字列になることを検査します]
#   処理: [1: オラクルの各試合で種を計算して期待値と比べる; 2: 符号付きで負になる値（2^63以上）が少なくとも一つあることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_seeds() -> void:
	var cases: Array = _oracle.get("cases", []) as Array
	_expect(cases.size() >= 5, "oracle has the expected seed cases")
	var high_bit_seen: bool = false
	for item: Variant in cases:
		var entry: Dictionary = item as Dictionary
		var text: String = LeagueMatchSimulator.fixture_seed_text(entry["fixture_id"], entry["home_name"], entry["away_name"])
		_expect(text == str(entry["seed"]), "seed matches Python for fixture " + str(entry["fixture_id"]))
		if _at_least_signed_limit(text):
			high_bit_seen = true
	_expect(high_bit_seen, "a seed at or above 2^63 is covered")


# {
#   責務: [_at_least_signed_limit: 10進文字列が2^63以上かを桁数と辞書順で判定します]
#   処理: [1: 桁数が多ければtrue; 2: 桁数が同じなら2^63の表記と比べる]
#   引数: [text: 10進文字列]
#   戻り値: [bool: 2^63以上ならtrue]
# }
func _at_least_signed_limit(text: String) -> bool:
	if text.length() != SEED_FLOOR_TEXT.length():
		return text.length() > SEED_FLOOR_TEXT.length()
	return text >= SEED_FLOOR_TEXT


# {
#   責務: [_check_short_determinism: 同じ試合を短い刻み上限で2回計算して、結果が一致することを検査します（完了までの通し計算ではありません）]
#   処理: [1: 同じ試合を刻み上限400で2回計算する; 2: 2回の結果が辞書として一致するか確かめる; 3: 刻み数が上限と一致し未完了であることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_short_determinism() -> void:
	var fixture: Dictionary = _fixture()
	var first: Dictionary = LeagueMatchSimulator.play_match(fixture, _home, _away, SHORT_STEP_LIMIT, 1.0)
	var second: Dictionary = LeagueMatchSimulator.play_match(fixture, _home, _away, SHORT_STEP_LIMIT, 1.0)
	_expect(str(first["finish_reason"]) == "step_limit" and not (first["fulltime"] as bool), "short run stops at the step limit: " + str(first.get("failure", "")))
	_expect(_as_int(first["engine_steps"]) == SHORT_STEP_LIMIT, "short run plays exactly the limit")
	_expect(first == second, "same match gives the same result on two short runs")


# {
#   責務: [_check_already_played: 消化済みの試合は計算せず、記録された結果をそのまま返すことを検査します]
#   処理: [1: 消化済みの試合を作る; 2: simulate_fixtureの結果が記録済みの点数と一致するか確かめる; 3: 試合統計が付かず直近の結果も増えないことを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_already_played() -> void:
	var state: LeagueSeasonState = _state({"played": true, "home_score": 7, "away_score": 5})
	var result: Dictionary = LeagueMatchSimulator.simulate_fixture(state, "F1", SHORT_STEP_LIMIT, 1.0)
	_expect(_as_int(result["home_score"]) == 7 and _as_int(result["away_score"]) == 5, "played fixture returns the recorded score")
	_expect(not (state.fixtures[0] as Dictionary).has("match_stats"), "played fixture gets no new match stats")
	_expect(state.last_results.is_empty(), "played fixture adds no result")


# {
#   責務: [_check_missing_choice: どちらかのチームが選択肢に無ければ0-0として記録されることを検査します]
#   処理: [1: アウェイを選択肢から外した状態を作る; 2: simulate_fixtureで0-0の記録と試合の消化を確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_missing_choice() -> void:
	var state: LeagueSeasonState = _state({})
	state.choices_by_id.erase("A")
	var result: Dictionary = LeagueMatchSimulator.simulate_fixture(state, "F1", SHORT_STEP_LIMIT, 1.0)
	_expect(_as_int(result["home_score"]) == 0 and _as_int(result["away_score"]) == 0, "missing team records 0-0")
	_expect((state.fixtures[0] as Dictionary).get("played", false) == true, "missing team fixture is played")


# {
#   責務: [_check_short_limit_records_nothing: 刻み上限で未完了の試合は記録されないことを検査します]
#   処理: [1: 未消化の試合を刻み上限400でsimulate_fixtureする; 2: 試合が未消化のままか、直近の結果が空のままかを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_short_limit_records_nothing() -> void:
	var state: LeagueSeasonState = _state({})
	var result: Dictionary = LeagueMatchSimulator.simulate_fixture(state, "F1", SHORT_STEP_LIMIT, 1.0)
	_expect(str(result.get("fixture_id", "")) == "F1", "unfinished match returns the fixture result")
	_expect((state.fixtures[0] as Dictionary).get("played", false) == false, "unfinished match stays unplayed")
	_expect(state.last_results.is_empty(), "unfinished match records no result")


# {
#   責務: [_check_venue_and_payload: 試合入力の会場がHOMEであることを検査します]
#   処理: [1: 試合入力を組み立てる; 2: 設定のvenue_modeがHOMEで、NEUTRALでないことを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_venue_and_payload() -> void:
	var payload: Dictionary = LeagueMatchSimulator._payload(_home, _away, "1", SHORT_STEP_LIMIT, 1.0)
	var settings: Dictionary = (payload["repro_input"] as Dictionary)["settings"] as Dictionary
	_expect(str(settings["venue_mode"]) == "HOME", "league match is played at HOME")
	_expect(str(settings["seed"]) == "1", "payload carries the seed as decimal text")


# {
#   責務: [_check_full_match: 1試合を刻み上限まで通しで計算し、完了の記録・統計・再計算の省略を検査します（通し計算は1回だけ）]
#   処理: [1: 未消化の試合を既定の刻み上限で計算する（時間を測る）; 2: FULLTIMEで完了し記録・試合統計・直近の結果が入ったかを確かめる; 3: 同じ試合を再度呼んで再計算せず同じ結果を返すかを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_full_match() -> void:
	var state: LeagueSeasonState = _state({})
	var started: int = Time.get_ticks_msec()
	var result: Dictionary = LeagueMatchSimulator.simulate_fixture(state, "F1")
	var fixture: Dictionary = state.fixtures[0] as Dictionary
	var stats: Dictionary = fixture.get("match_stats", {}) as Dictionary
	print("LEAGUE MATCH FULL: seconds=%.1f steps=%d score=%d-%d" % [(Time.get_ticks_msec() - started) / 1000.0,
		_as_int(stats.get("engine_steps", 0)), _as_int(result.get("home_score", -1)), _as_int(result.get("away_score", -1))])
	# 刻み上限で未完了の試合は記録されないため、記録済みなら完了（FULLTIME）しています。
	_expect(fixture.get("played", false) == true, "full match reaches FULLTIME and is recorded")
	_expect(_as_int(fixture.get("home_score", -1)) == _as_int(result.get("home_score", -2)), "recorded home score matches the result")
	_expect(_as_int(fixture.get("away_score", -1)) == _as_int(result.get("away_score", -2)), "recorded away score matches the result")
	_expect(_as_int(stats.get("engine_steps", 0)) > 0 and _as_int(stats.get("engine_steps", 0)) < LeagueMatchSimulator.DEFAULT_STEP_LIMIT, "match stats keep a step count below the limit")
	_expect(stats.get("goal_scorers", null) is Array, "match stats keep goal scorers")
	_expect(state.last_results.size() == 1, "full match adds one result")
	var goals: int = _as_int(result.get("home_score", 0)) + _as_int(result.get("away_score", 0))
	_expect(goals >= (stats["goal_scorers"] as Array).size(), "goal scorers do not exceed the goals")
	var again: Dictionary = LeagueMatchSimulator.simulate_fixture(state, "F1")
	_expect(again == result, "played match is not recalculated")


# {
#   責務: [_check_rejected_match: 片方のチームが計算を拒否される時、拒否の結果と未記録を検査します]
#   処理: [1: ホームの先発を空にした壊れた選択データを作る; 2: play_matchで終了理由がrejected・理由が空でない・完了していないことを確かめる; 3: simulate_fixtureで試合が未消化のまま、直近の結果も空であることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_rejected_match() -> void:
	var broken: Dictionary = _home.duplicate(true)
	broken["starters"] = []
	var result: Dictionary = LeagueMatchSimulator.play_match(_fixture(), broken, _away, SHORT_STEP_LIMIT, 1.0)
	_expect(str(result["finish_reason"]) == "rejected", "broken team is rejected")
	_expect(str(result.get("failure", "")) != "", "rejected match gives a reason")
	_expect(not (result["fulltime"] as bool), "rejected match is not fulltime")
	var state: LeagueSeasonState = _state({})
	state.choices_by_id["H"] = broken
	var recorded: Dictionary = LeagueMatchSimulator.simulate_fixture(state, "F1", SHORT_STEP_LIMIT, 1.0)
	_expect(str(recorded.get("fixture_id", "")) == "F1", "rejected match returns the fixture result")
	_expect((state.fixtures[0] as Dictionary).get("played", false) == false, "rejected match stays unplayed")
	_expect(state.last_results.is_empty(), "rejected match adds no result")


# {
#   責務: [_check_result_keys: 短い刻みの計算でも、結果の辞書に得点・統計・得点者などの全キーがあることを検査します]
#   処理: [1: 未消化の試合を刻み上限400で計算する; 2: 結果に必要なキーが全てあるかを1つずつ確かめる; 3: goal_scorersが配列であることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_result_keys() -> void:
	var result: Dictionary = LeagueMatchSimulator.play_match(_fixture(), _home, _away, SHORT_STEP_LIMIT, 1.0)
	var keys: Array = ["fixture_id", "home_score", "away_score", "home_shots", "away_shots", "home_possession", "away_possession",
		"goal_scorers", "game_time", "engine_steps", "fulltime", "finish_reason", "failure"]
	for key: String in keys:
		_expect(result.has(key), "short result has key " + key)
	_expect(result.get("goal_scorers", null) is Array, "short result goal_scorers is an array")


# {
#   責務: [_fixture: 検査用の未消化の試合辞書を作ります]
#   処理: [1: 試合ID・チーム・日程を入れた辞書を返す]
#   引数: []
#   戻り値: [Dictionary: 試合辞書]
# }
func _fixture() -> Dictionary:
	return {"id": "F1", "year": 1, "day": 1, "league": "L", "round": 1, "fixture_type": "REGULAR",
		"home_id": "H", "away_id": "A", "home_name": _home.get("name", ""), "away_name": _away.get("name", ""), "played": false}


# {
#   責務: [_state: 検査用のリーグ状態（試合1件・チーム2件・選択中のリーグ）を作ります]
#   処理: [1: 試合辞書に追加項目を重ねる; 2: 選択肢とリーグ選択を入れる; 3: 状態を返す]
#   引数: [overrides: 試合辞書に重ねる項目]
#   戻り値: [LeagueSeasonState: 検査用の状態]
# }
func _state(overrides: Dictionary) -> LeagueSeasonState:
	var state: LeagueSeasonState = LeagueSeasonState.new()
	var fixture: Dictionary = _fixture()
	fixture.merge(overrides, true)
	state.fixtures = [fixture]
	state.choices_by_id = {"H": _home, "A": _away}
	state.selected_leagues = {"L": true}
	return state


# {
#   責務: [_choice: 公開チームのJSONを読み、試合入力用の選択データへ変換します]
#   処理: [1: teams/の絶対パスを求める; 2: TeamJsonRepositoryで読込と検証; 3: 診断が無ければto_choiceの結果を返す]
#   引数: [file: teams/からの相対パス]
#   戻り値: [Dictionary: 選択データ。読込に失敗したら空で、検査も失敗として記録します]
# }
func _choice(file: String) -> Dictionary:
	var root: String = ProjectSettings.globalize_path("res://../teams").simplify_path()
	var result: TeamLoadResult = TeamJsonRepository.new().load_file(root.path_join(file), root)
	_expect(result.diagnostics.is_empty() and result.team != null, "public team loads: " + file)
	if result.team == null:
		return {}
	return result.team.to_choice()
