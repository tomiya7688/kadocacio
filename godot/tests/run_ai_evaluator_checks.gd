# {
#   責務: [run_ai_evaluator_checks: AI評価CLIの純粋な判定（入力の検査・計画・変換・集計）を、Python参照fixtureと照合します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数]
#   補足: [--oracle にPython参照fixtureのパスを渡します。試合は動かさず、判定関数だけを照らします]
# }
extends SceneTree

const MARKER: String = "KADOCALCIO_AI_EVALUATOR_TESTS"
const AiEvaluatorCliScript = preload("res://scripts/evaluator/ai_evaluator_cli.gd")

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: fixtureを読み、各判定を照合して完了マーカーを出します]
#   処理: [1: --oracle を読む; 2: 入力・並列・パラメータを照合する; 3: 計画・書き換え・集計を照合する; 4: 試合の打ち切り時間の既定を照合する; 5: 件数を出して終了コードを設定する]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	var oracle_path: String = str(_arguments().get("oracle", ""))
	var loaded: Dictionary = StrictJsonReader.read_file(oracle_path)
	if not loaded.get("data") is Dictionary:
		_expect(false, "fixtureの読込み")
		_finish()
		return
	var oracle: Dictionary = loaded["data"] as Dictionary
	_check_values(oracle)
	_check_processes(oracle)
	_check_parameters(oracle)
	_check_plans(oracle)
	_check_variants(oracle)
	_check_aggregate(oracle)
	_check_wall_seconds_default()
	_finish()


# {
#   責務: [_check_wall_seconds_default: --wall-secondsの既定を照合します（--full-matchだけなら無制限の0、明示したらその値、どちらも無ければ30）]
#   処理: [1: 三つの引数の並びをCliOptionsにする; 2: 数値を読む関数（_numbers）に通す; 3: 打ち切り時間の値を照合する]
#   引数: []
#   戻り値: [void: 照合の結果を数えます]
#   副作用: [試合は動かさず、数値を読む関数だけを呼びます]
# }
func _check_wall_seconds_default() -> void:
	var cases: Array = [
		[PackedStringArray(["--full-match"]), 0.0, "--full-matchだけの既定（0）"],
		[PackedStringArray(["--full-match", "--wall-seconds", "12"]), 12.0, "--full-matchと--wall-seconds 12"],
		[PackedStringArray([]), 30.0, "どちらも無しの既定（30）"],
	]
	for case_value: Variant in cases:
		var case_row: Array = case_value as Array
		var parsed: CliOptions = CliOptions.parse(case_row[0] as PackedStringArray, AiEvaluatorCliScript.FLAGS, AiEvaluatorCliScript.OPTIONS)
		var numbers: Dictionary = AiEvaluatorCliScript._numbers(parsed)
		_expect(TeamEditorNumber.truthy(numbers["ok"]), "打ち切り時間の読取り %s" % str(case_row[2]))
		_expect(is_equal_approx(TeamEditorNumber.as_float(numbers["wall_seconds"]), TeamEditorNumber.as_float(case_row[1])), "打ち切り時間 %s" % str(case_row[2]))


# {
#   責務: [_arguments: 引数の名前と値の組を辞書にします]
#   処理: [1: 先頭から二つずつ読む; 2: 名前の「--」を外して入れる]
#   引数: []
#   戻り値: [Dictionary: 名前から値]
# }
func _arguments() -> Dictionary:
	var parsed: Dictionary = {}
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var index: int = 0
	while index + 1 < args.size():
		parsed[args[index].trim_prefix("--")] = args[index + 1]
		index += 2
	return parsed


# {
#   責務: [_check_values: 比較値の検査を照合します]
#   処理: [1: 各入力を parse_values に通す; 2: 成否・分類名・値の配列を照合する]
#   引数: [oracle: fixtureの本体]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_values(oracle: Dictionary) -> void:
	var cases: Dictionary = oracle["values"] as Dictionary
	for text: Variant in cases.keys():
		var expected: Dictionary = cases[text] as Dictionary
		var actual: Dictionary = AiEvaluatorOptions.parse_values(str(text))
		_expect(TeamEditorNumber.truthy(actual["ok"]) == TeamEditorNumber.truthy(expected["ok"]), "値 %s の成否" % str(text))
		_expect(str(actual["rule"]) == str(expected["rule"]), "値 %s の分類名" % str(text))
		if expected["ok"]:
			_expect(_int_array(actual["value"]) == _int_array(expected["value"]), "値 %s の配列" % str(text))


# {
#   責務: [_check_processes: 並列数の検査を照合します]
#   処理: [1: 各入力を parse_processes に通す; 2: 成否・分類名・値を照合する]
#   引数: [oracle: fixtureの本体]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_processes(oracle: Dictionary) -> void:
	var cases: Dictionary = oracle["processes"] as Dictionary
	for text: Variant in cases.keys():
		var expected: Dictionary = cases[text] as Dictionary
		var actual: Dictionary = AiEvaluatorOptions.parse_processes(str(text))
		_expect(TeamEditorNumber.truthy(actual["ok"]) == TeamEditorNumber.truthy(expected["ok"]), "並列 %s の成否" % str(text))
		_expect(str(actual["rule"]) == str(expected["rule"]), "並列 %s の分類名" % str(text))
		if expected["ok"]:
			var want: Variant = expected["value"]
			var text_want: String = str(want) if want is String else str(TeamEditorNumber.as_int(want))
			_expect(str(actual["value"]) == text_want, "並列 %s の値" % str(text))


# {
#   責務: [_check_parameters: 選手パラメータの正式名の解決を照合します]
#   処理: [1: 各名前を canonical_parameter に通す（別名の表はfixtureのものを使う）; 2: 成否と正式名・分類名を照合する]
#   引数: [oracle: fixtureの本体]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_parameters(oracle: Dictionary) -> void:
	var aliases: Dictionary = oracle["parameter_aliases"] as Dictionary
	var cases: Dictionary = oracle["parameters"] as Dictionary
	for name: Variant in cases.keys():
		var expected: Dictionary = cases[name] as Dictionary
		var actual: Dictionary = AiEvaluatorOptions.canonical_parameter(str(name), aliases)
		_expect(TeamEditorNumber.truthy(actual["ok"]) == TeamEditorNumber.truthy(expected["ok"]), "能力名 %s の成否" % str(name))
		_expect(str(actual["rule"]) == str(expected["rule"]), "能力名 %s の分類名" % str(name))
		if expected["ok"]:
			_expect(str(actual["value"]) == str(expected["value"]), "能力名 %s の正式名" % str(name))


# {
#   責務: [_check_plans: 計画の各例を、同じ入力で作って照合します]
#   処理: [1: 各例の入力（Python版の引数）を要求の辞書にする; 2: 計画を作り、成否・分類名・値・仕事数・目標時間・並列数を照合する]
#   引数: [oracle: fixtureの本体]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_plans(oracle: Dictionary) -> void:
	var choices: Array = _synthetic_choices(oracle["synthetic_teams"] as Array)
	var cases: Dictionary = oracle["plans"] as Dictionary
	for name: Variant in cases.keys():
		var expected: Dictionary = cases[name] as Dictionary
		var input: Dictionary = expected.get("input", {}) as Dictionary
		var request: Dictionary = {
			"choices": choices, "aliases": oracle["parameter_aliases"], "cpu_count": 8,
			"team": str(input.get("team", "")), "opponent": str(input.get("opponent", "")),
			"parameter": str(input.get("parameter", "")), "values": str(input.get("values", "")),
			"matches": TeamEditorNumber.as_int(input.get("matches", 2)), "game_minutes": TeamEditorNumber.as_float(input.get("game_minutes", 15.0)),
			"full_match": TeamEditorNumber.truthy(input.get("full_match", false)), "wall_seconds": TeamEditorNumber.as_float(input.get("wall_seconds", 30.0)),
			"processes": str(input.get("processes", "1")), "max_processes": TeamEditorNumber.as_int(input.get("max_processes", 8)),
			"cpu_limit": TeamEditorNumber.as_int(input.get("cpu_limit", 100)), "seed": TeamEditorNumber.as_int(input.get("seed", 72401)),
		}
		var actual: Dictionary = AiEvaluatorPlan.build(request)
		_expect(TeamEditorNumber.truthy(actual["ok"]) == TeamEditorNumber.truthy(expected["ok"]), "計画 %s の成否" % str(name))
		_expect(str(actual["rule"]) == str(expected["rule"]), "計画 %s の分類名（実際 %s）" % [str(name), str(actual["rule"])])
		if not expected["ok"]:
			continue
		var plan: Dictionary = actual["plan"] as Dictionary
		_expect(_int_array(plan["values"]) == _int_array(expected["values"]), "計画 %s の比較値" % str(name))
		_expect((plan["jobs"] as Array).size() == TeamEditorNumber.as_int(expected["jobs"]), "計画 %s の仕事数" % str(name))
		_expect(is_equal_approx(TeamEditorNumber.as_float(plan["target_game_time"]), TeamEditorNumber.as_float(expected["target_game_time"] if expected["target_game_time"] != null else -1.0)), "計画 %s の目標時間" % str(name))
		_expect(TeamEditorNumber.as_int(plan["requested_process_count"]) == TeamEditorNumber.as_int(expected["requested_process_count"]), "計画 %s の並列数" % str(name))
		_expect(TeamEditorNumber.as_int(plan["process_count"]) == TeamEditorNumber.as_int(expected["process_count"]), "計画 %s の実際の本数（CPU上限後）" % str(name))
		_expect(absf(TeamEditorNumber.as_float(plan["duty_cycle"]) - TeamEditorNumber.as_float(expected["duty_cycle"])) < 0.000001, "計画 %s の稼働割合" % str(name))
		for job_value: Variant in plan["jobs"] as Array:
			_expect(absf(TeamEditorNumber.as_float((job_value as Dictionary)["cpu_duty_cycle"]) - TeamEditorNumber.as_float(expected["duty_cycle"])) < 0.000001, "計画 %s の仕事の稼働割合" % str(name))
		_expect(str((plan["target"] as Dictionary)["name"]) == str(expected["target_team"]), "計画 %s の対象チーム" % str(name))


# {
#   責務: [_check_variants: 選手パラメータの書き換えを照合します]
#   処理: [1: 各比較値で with_parameter を呼ぶ; 2: 名前・先発と控えの生データを照合する]
#   引数: [oracle: fixtureの本体]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_variants(oracle: Dictionary) -> void:
	var team: Dictionary = _synthetic_choices(oracle["synthetic_teams"] as Array)[0] as Dictionary
	var cases: Dictionary = oracle["variants"] as Dictionary
	for value: Variant in cases.keys():
		var expected: Dictionary = cases[value] as Dictionary
		var changed: Dictionary = AiEvaluatorVariant.with_parameter(team, "インテリジェンス", str(value).to_int())
		var starter: Dictionary = (changed["starters"] as Array)[0] as Dictionary
		var bench: Dictionary = (changed["bench"] as Array)[0] as Dictionary
		_expect(str(changed["name"]) == str(expected["name"]), "書換え %s の名前" % str(value))
		_expect(str((starter["raw"] as Dictionary)["インテリジェンス"]) == str(expected["starter"]), "書換え %s の先発" % str(value))
		_expect(str((bench["raw"] as Dictionary)["インテリジェンス"]) == str(expected["bench"]), "書換え %s の控え" % str(value))


# {
#   責務: [_check_aggregate: 集計の結果を照合します]
#   処理: [1: 行の配列を aggregate に通す; 2: 完走数・評価数・計測数・平均の項目と行動の平均を照合する]
#   引数: [oracle: fixtureの本体]
#   戻り値: [void: 照合の結果を数えます]
# }
func _check_aggregate(oracle: Dictionary) -> void:
	var block: Dictionary = oracle["aggregate"] as Dictionary
	var expected: Dictionary = block["summary"] as Dictionary
	var actual: Dictionary = AiEvaluatorAggregate.aggregate(block["rows"] as Array)
	for key: String in ["completed_matches", "evaluated_matches"]:
		_expect(TeamEditorNumber.as_int(actual[key]) == TeamEditorNumber.as_int(expected[key]), "集計 %s" % key)
	_expect(TeamEditorNumber.as_int(actual["measured_matches"]) == 2 and TeamEditorNumber.as_int(actual["truncated_matches"]) == 0, "計測と打ち切りの数")
	for key: String in AiEvaluatorAggregate.NUMERIC_KEYS:
		_expect(is_equal_approx(TeamEditorNumber.as_float(actual[key]), TeamEditorNumber.as_float(expected[key])), "集計の平均 %s" % key)
	_expect(is_equal_approx(TeamEditorNumber.as_float(actual["average_runtime_seconds"]), TeamEditorNumber.as_float(expected["average_runtime_seconds"])), "集計の所要時間")
	var counts: Dictionary = actual["average_command_counts"] as Dictionary
	var expected_counts: Dictionary = expected["average_command_counts"] as Dictionary
	_expect(counts.keys() == expected_counts.keys(), "行動の平均の並び")
	for name: Variant in expected_counts.keys():
		_expect(is_equal_approx(TeamEditorNumber.as_float(counts.get(name, -1.0)), TeamEditorNumber.as_float(expected_counts[name])), "行動の平均 %s" % str(name))


# {
#   責務: [_synthetic_choices: fixtureの合成チーム（Python版と同じ形）を試合用の選択データにします]
#   処理: [1: 名前ごとに先発2人・控え1人の生データを作る; 2: 配列にして返す]
#   引数: [names: チーム名の配列]
#   戻り値: [Array: 選択データの配列]
# }
func _synthetic_choices(names: Array) -> Array:
	var choices: Array = []
	for name_value: Variant in names:
		var name: String = str(name_value)
		var starters: Array = []
		for number: int in [1, 2]:
			starters.append({"name": "選手%d" % number, "number": number, "raw": {"インテリジェンス": "2750", "スピード": "1000"}})
		var bench: Array = [{"name": "選手12", "number": 12, "raw": {"インテリジェンス": "2750", "スピード": "1000"}}]
		choices.append({"id": "synthetic:" + name, "name": name, "short": name.substr(0, 2), "starters": starters, "bench": bench})
	return choices


# {
#   責務: [_int_array: 数値の配列を整数の配列にします（JSONの数値はfloatで読まれるため）]
#   処理: [1: 要素を整数にする; 2: 配列にする]
#   引数: [values: 数値の配列]
#   戻り値: [Array: 整数の配列]
# }
func _int_array(values: Variant) -> Array:
	var result: Array = []
	for value: Variant in values as Array:
		result.append(TeamEditorNumber.as_int(value))
	return result


# {
#   責務: [_expect: 条件を数え、満たされなければ失敗を表示します]
#   処理: [1: 件数を増やす; 2: 満たされなければ失敗の件数を増やして表示する]
#   引数: [condition: 満たすべき条件; detail: 表示する名前]
#   戻り値: [void: 件数を更新します]
# }
func _expect(condition: bool, detail: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("%s_FAILURE: %s" % [MARKER, detail])


# {
#   責務: [_finish: 件数を表示して終了コードを設定します]
#   処理: [1: 件数と失敗の数を表示する; 2: 失敗が無ければ0、あれば1で終える]
#   引数: []
#   戻り値: [void: 終了します]
# }
func _finish() -> void:
	print("%s: %d assertions, %d failures" % [MARKER, _assertions, _failures])
	quit(0 if _failures == 0 else 1)
