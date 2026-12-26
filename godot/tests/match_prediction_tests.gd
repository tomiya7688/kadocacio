# {
#   責務: [match_prediction_tests: 勝敗予想（期待得点・勝ち分け・百分率・境界ケース）と支配率の丸めがPython実装と一致するかを実Godotで検査します]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [fixtureの入力から試合を開始し、Pythonと同じ操作（戦術・会場・控え・監督・欠員・退場・GK不在）を両側へ与えて比べます。GK不在はPythonでは例外、Godotでは予想なし（valid=false）として扱います]
# }
extends SceneTree

const TOLERANCE: float = 1e-9

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 検査本体を遅延呼出しへ登録します]
#   処理: [1: SceneTree初期化後に_runを実行]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: fixtureを読み、全ケースと単体の丸めを検査して結果を出力します]
#   処理: [1: 引数とfixtureを読む; 2: 境界ケースを一つずつ開始と操作を経て比べる; 3: 丸めと支配率の単体を比べる; 4: 結果を出力する]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != "--fixture":
		quit(2)
		return
	var parsed: Dictionary = StrictJsonReader.read_file(args[1])
	_assertions += 1
	if not (parsed["error"] as String).is_empty():
		_failures += 1
	else:
		var data: Dictionary = parsed["data"] as Dictionary
		var prediction: Dictionary = data["prediction"] as Dictionary
		var index: int = 0
		for item: Dictionary in prediction["cases"] as Array:
			_replay_case(data["input"] as Dictionary, item, index)
			index += 1
		_check_pure(prediction)
	print("KADOCALCIO_PREDICTION_TESTS: %d assertions, %d failures; forecast parity, boundary cases, percentage and possession rounding" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


# {
#   責務: [_replay_case: 一つの境界ケースを開始し、操作を与えてPythonの参照値と比べます]
#   処理: [1: 入力から試合を開始する; 2: 操作を両側へ与える; 3: 予想を求めて参照と比べる]
#   引数: [input: 正式試合入力; item: ケース（name・ops・expected）; index: ケース番号]
#   戻り値: [void]
# }
func _replay_case(input: Dictionary, item: Dictionary, index: int) -> void:
	var label: String = "prediction/%d/%s" % [index, item["name"] as String]
	var kernel: MatchKernel = MatchKernel.from_input(input.duplicate(true))
	_assertions += 1
	if not (kernel.error.is_empty() and kernel.apply({"kind": "START"})):
		_failures += 1
		push_error(label + ": start " + kernel.error)
		return
	_apply(kernel._state, item["ops"] as Array)
	var forecast: Dictionary = MatchPredictionRules.forecast(kernel._state)
	var expected: Dictionary = item["expected"] as Dictionary
	_same(forecast["valid"] as bool, expected["valid"] as bool, label + "/valid")
	if not (expected["valid"] as bool):
		return
	_same(forecast["home_xg"], expected["home_xg"], label + "/home_xg")
	_same(forecast["away_xg"], expected["away_xg"], label + "/away_xg")
	_same(forecast["probabilities"], expected["probabilities"], label + "/probabilities")
	_same(forecast["percentages"], expected["percentages"], label + "/percentages")
	_same(_without_valid(forecast["home_forecast"] as Dictionary), expected["home_forecast"], label + "/home_forecast")
	_same(_without_valid(forecast["away_forecast"] as Dictionary), expected["away_forecast"], label + "/away_forecast")


# {
#   責務: [_without_valid: 評価の辞書からvalid（評価できたかの印）を除きます]
#   処理: [1: 複製する; 2: validを消す]
#   引数: [forecast: MatchTeamForecastの結果]
#   戻り値: [Dictionary: Pythonの項目だけの辞書]
# }
func _without_valid(forecast: Dictionary) -> Dictionary:
	var copy: Dictionary = forecast.duplicate()
	copy.erase("valid")
	return copy


# {
#   責務: [_apply: 試合状態へ、Pythonの検査と同じ操作を与えます]
#   処理: [1: 側と種類を読む; 2: 戦術・会場・控え・監督を書く; 3: 選手の集合と退場を書く]
#   引数: [state: 開始済みの試合状態; operations: 操作の一覧]
#   戻り値: [void]: 試合状態だけを書き換えます（乱数は使いません）
# }
func _apply(state: MatchState, operations: Array) -> void:
	for raw: Variant in operations:
		var item: Dictionary = raw as Dictionary
		var team: TeamState = state.home if (item["side"] as String) == "HOME" else state.away
		var kind: String = item["kind"] as String
		var value: Variant = item.get("value")
		match kind:
			"tactic":
				team.tactic = value as String
			"venue":
				team.venue_role = value as String
				for player: PlayerState in team.players:
					player.body.venue_role = value as String
			"bench_clear":
				team.bench = []
			"bench_set":
				team.bench = (value as Array).duplicate(true)
			"manager":
				team.choice["manager"] = value as String
			"remove_role":
				var removed_role: String = value as String
				_keep_players(team, func(player: PlayerState) -> bool: return MatchTeamForecast.role_of(player) != removed_role)
			"remove_keeper":
				_keep_players(team, func(player: PlayerState) -> bool: return MatchTeamForecast.role_of(player) != "GK")
			"sent_off_keeper":
				for player: PlayerState in team.players:
					if MatchTeamForecast.role_of(player) == "GK":
						player.sent_off = true
			"sent_off":
				var remaining: int = value as int
				for player: PlayerState in team.players:
					if remaining <= 0:
						break
					if MatchTeamForecast.role_of(player) != "GK":
						player.sent_off = true
						remaining -= 1
			_:
				_failures += 1
				push_error("unknown operation " + kind)


# {
#   責務: [_keep_players: 条件に合う選手だけを残します]
#   処理: [1: 型付きの一覧へ条件に合う選手を集め直す; 2: 選手の一覧へ戻す]
#   引数: [team: 対象チーム; keep: 残す条件]
#   戻り値: [void]
# }
func _keep_players(team: TeamState, keep: Callable) -> void:
	var kept: Array[PlayerState] = []
	for player: PlayerState in team.players:
		if keep.call(player) as bool:
			kept.append(player)
	team.players = kept


# {
#   責務: [_check_pure: 三つ組の百分率・偶数丸め・支配率の丸めがPythonと一致するかを検査します]
#   処理: [1: 偶数丸めの値を比べる; 2: 確率の三つ組を比べる; 3: 支配率の百分率を比べる]
#   引数: [prediction: fixtureの予想部分]
#   戻り値: [void]
# }
func _check_pure(prediction: Dictionary) -> void:
	var pure: Dictionary = prediction["pure"] as Dictionary
	var expected: Dictionary = prediction["expected_pure"] as Dictionary
	var rounded: Array[int] = []
	for value: Variant in pure["round_values"] as Array:
		rounded.append(JsonValue.round_even(value as float))
	_same(rounded, _to_ints(expected["round"] as Array), "pure/round")
	var percentages: Array = []
	for triple: Variant in pure["triples"] as Array:
		var values: Array[float] = []
		for value: Variant in triple as Array:
			values.append(value as float)
		percentages.append(MatchPredictionRules.percentage_triplet(values))
	_same(percentages, expected["percentages"] as Array, "pure/percentages")
	var shares: Array = []
	for pair: Variant in pure["shares"] as Array:
		var values: Array = pair as Array
		shares.append(MatchPredictionRules.possession_percent(values[0] as float, values[1] as float))
	_same(shares, expected["share_percent"] as Array, "pure/share")


# {
#   責務: [_to_ints: 数値の一覧を整数の一覧にします]
#   処理: [1: 各値を整数にする]
#   引数: [values: 数値の一覧]
#   戻り値: [Array[int]: 整数の一覧]
# }
func _to_ints(values: Array) -> Array[int]:
	var result: Array[int] = []
	for value: Variant in values:
		result.append(int(value as float))
	return result


# {
#   責務: [_same: 二つの値が一致するかを記録します]
#   処理: [1: 配列は要素ごと; 2: 辞書はキーごと; 3: 数値は許容差つき; 4: 整数と文字は等価比較]
#   引数: [actual: Godotの値; expected: Python参照値; label: 診断名]
#   戻り値: [void]
# }
func _same(actual: Variant, expected: Variant, label: String) -> void:
	if expected is Array:
		var actual_array: Array = actual as Array
		_assertions += 1
		if actual_array.size() != (expected as Array).size():
			_failures += 1
			push_error(label + ": size")
			return
		for index: int in actual_array.size():
			_same(actual_array[index], (expected as Array)[index], label + "[%d]" % index)
		return
	if expected is Dictionary:
		var actual_dictionary: Dictionary = actual as Dictionary
		_assertions += 1
		if actual_dictionary.size() != (expected as Dictionary).size():
			_failures += 1
			push_error(label + ": keys")
			return
		for key: String in expected:
			_same(actual_dictionary.get(key), (expected as Dictionary)[key], label + "." + key)
		return
	_assertions += 1
	var ok: bool = false
	if expected is float or expected is int:
		var target: float = expected as float if expected is float else float(expected as int)
		var number: float = NAN
		if actual is float:
			number = actual as float
		elif actual is int:
			number = float(actual as int)
		ok = absf(number - target) <= TOLERANCE * maxf(1.0, absf(target))
	else:
		ok = actual == expected
	if not ok:
		_failures += 1
		push_error("%s: actual=%s expected=%s" % [label, str(actual), str(expected)])
