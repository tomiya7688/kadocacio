# {
#   責務: [team_payload_validation_tests: チーム入力の診断順・早期終了・自由な編成とJSONのエラー位置を実エンジンで検査します]
#   フィールド: [_assertions: 実行した検査の数; _failures: 条件を満たさなかった検査の数]
# }
extends SceneTree

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 検証の回帰試験を順に実行します]
#   処理: [1: 診断順・編成・JSON位置の試験を呼びます; 2: 検査結果の終了処理を呼びます]
#   引数: []
#   戻り値: [void: 各試験へ処理を渡します]
# }
func _initialize() -> void:
	# 独立した検証項目を呼び出し、最後に一度だけ結果を出力します。
	_test_diagnostic_order()
	_test_formation_semantics()
	_test_json_error_lines()
	_test_fast_accept_matches_slow_path()
	_finish()


# {
#   責務: [_test_diagnostic_order: 複数の不正項目がある入力の診断順と、型不正で止まる範囲を検査します]
#   処理: [1: 最上位・選手一覧・チーム情報の早期終了を確認します; 2: 選手・編成・戦術・ゾーン・IDの順を確認します]
#   引数: []
#   戻り値: [void: 想定した診断と一致しない条件を失敗として記録します]
# }
func _test_diagnostic_order() -> void:
	# 上位の型が不正なら、未検証の値を下位の処理へ渡しません。
	_assert_diagnostics(null, [["payload_type", "$"]], "payload shape")
	_assert_diagnostics({"選手一覧": null, "チーム情報": null, "チームID": "bad"}, [["players_type", "選手一覧"]], "players shape")
	_assert_diagnostics({"選手一覧": [], "チーム情報": null, "チームID": "bad"}, [
		["starter_count", "フォーメーション"], ["goalkeeper_required", "フォーメーション"], ["info_type", "チーム情報"]
	], "info shape after formation")
	# 不正な背番号は配置の集計を止めず、診断を既存の順序で残します。
	_assert_diagnostics({"選手一覧": [null, {"PositionY": "1.5"}, {"PositionY": 11, "JerseyNumber": "1.2"}, {"PositionX": 0, "PositionY": 2}],
		"チーム情報": {"戦術": "不明", "ゾーン手前": 8, "ゾーン奥": 3}, "チームID": "bad"}, [
		["player_type", "選手一覧[0]"], ["position_type", "選手一覧[1].ポジションX/Y"],
		["number_type", "選手一覧[2].背番号"], ["position_range", "選手一覧[3].ポジションX/Y"],
		["starter_count", "フォーメーション"], ["tactic_unknown", "チーム情報.戦術"],
		["zone_range", "チーム情報.ゾーン"], ["team_id_invalid", "チームID"]
	], "combined diagnostics")
	# ゾーンが整数表記でなければ、範囲の判定は追加しません。
	_assert_diagnostics({"選手一覧": _valid_roster(), "チーム情報": {"ゾーン手前": "1.5"}, "チームID": "bad"}, [
		["zone_type", "チーム情報.ゾーン"], ["team_id_invalid", "チームID"]
	], "zone shape")


# {
#   責務: [_test_formation_semantics: GK必須・7〜11人・FW/MF/DF人数自由の編成契約を検査します]
#   処理: [1: 有効な偏った編成を確認します; 2: 座標の型・範囲が人数集計へ与える既存の意味を確認します]
#   引数: []
#   戻り値: [void: 編成の受理や診断に違いがあれば失敗として記録します]
# }
func _test_formation_semantics() -> void:
	# MF/DFが0人でも、7人とGKの条件を満たせば有効です。
	_assert_diagnostics({"選手一覧": _valid_roster()}, [], "six forwards")
	var all_keepers: Array[Dictionary] = _valid_roster()
	for player: Dictionary in all_keepers:
		player["PositionY"] = 11
	_assert_diagnostics({"選手一覧": all_keepers}, [], "all keepers")
	# 配置の型不正は集計を止めますが、範囲不正は診断を残して人数を集計します。
	var invalid_type: Array[Dictionary] = _valid_roster()
	invalid_type[0]["PositionX"] = "1.0"
	_assert_diagnostics({"選手一覧": invalid_type}, [
		["position_type", "選手一覧[0].ポジションX/Y"], ["starter_count", "フォーメーション"], ["goalkeeper_required", "フォーメーション"]
	], "unusable keeper position")
	var invalid_range: Array[Dictionary] = _valid_roster()
	invalid_range[6]["PositionY"] = 12
	_assert_diagnostics({"選手一覧": invalid_range}, [["position_range", "選手一覧[6].ポジションX/Y"]], "range error still counted")
	# 日本語の配置を英語キーより優先し、入力そのものは書き換えません。
	var japanese: Array[Dictionary] = _valid_roster()
	japanese[1].merge({"ポジションX": 2, "ポジションY": 1, "PositionY": 12}, true)
	_assert_diagnostics({"選手一覧": japanese}, [], "Japanese precedence")


# {
#   責務: [_valid_roster: 配置検査に使う独立した7人の入力を作ります]
#   処理: [1: GK一人とFW六人の配置辞書を順に組み立てます]
#   引数: []
#   戻り値: [Array[Dictionary]: 呼び出しごとに新しい配置入力。名前・能力は検査の対象外です]
# }
func _valid_roster() -> Array[Dictionary]:
	# 各試験の入力変更が別の試験へ漏れないよう、毎回新しい辞書を作ります。
	var players: Array[Dictionary] = []
	for index: int in 7:
		players.append({"PositionX": index + 1, "PositionY": 11 if index == 0 else 1})
	return players


# {
#   責務: [_test_json_error_lines: 構文エラーの診断が利用者向けの1始まりの行番号になることを検査します]
#   処理: [1: 本解析とトークン事前検査のエラー位置を確認します; 2: エスケープ済み文字列が誤検出されないことを確認します]
#   引数: []
#   戻り値: [void: 診断の位置や正常な文字列の受理が異なれば失敗として記録します]
# }
func _test_json_error_lines() -> void:
	# コロン欠落は本解析、末尾カンマと未エスケープ改行は事前検査で検出されます。
	for row: Array in [['{"x" 1}', 1], ['{\n"x" 1\n}', 2], ['{\n"x": 1,\n}', 3], ['"raw\nnewline"', 1]]:
		var result: Dictionary = StrictJsonReader.parse(row[0] as String)
		_expect((not (result["error"] as String).is_empty() and result["data"] == null) as bool, "JSON invalid result")
		_expect((result["line"] == row[1]) as bool, "JSON one-based line")
	# カンマや括弧・Unicodeのエスケープは、文字列内ならJSONの構造として扱いません。
	var valid: Dictionary = StrictJsonReader.parse('"comma,} \\ud83d\\ude42"')
	_expect(((valid["error"] as String).is_empty() and valid["data"] == "comma,} 🙂") as bool, "escaped string accepted")


# {
#   責務: [_test_fast_accept_matches_slow_path: 速い全体検査の判定と、遅い字句検査・parseの結果が一致することを検査します]
#   処理: [1: 正規表現が有効に作られたか確認します; 2: 受理・拒否の境界入力ごとに速い検査の判定を確認します; 3: 速い検査が通った入力で遅い字句検査が-1になることを確認します; 4: parseのdata・error・lineを期待値と比較します]
#   引数: []
#   戻り値: [void: 期待と異なる判定や結果があれば失敗として記録します]
# }
func _test_fast_accept_matches_slow_path() -> void:
	# 正規表現が無効だと速い検査は常に失敗し、性能の利点を失うため先に確認します。
	StrictJsonReader._fast_accept("[]")
	_expect(StrictJsonReader._token_regex.is_valid() and StrictJsonReader._string_regex.is_valid(), "fast regex compiled")
	_expect(StrictJsonReader._trailing_comma_regex.is_valid(), "trailing comma regex compiled")
	# 番兵付きの照合で、正しい入力は受理され、末尾カンマや覆われない制御文字を含む入力は拒否されます。
	_expect(StrictJsonReader._fast_accept('{"a":[1,"b"]}'), "sentinel accepts valid input")
	_expect(not StrictJsonReader._fast_accept('{"a":[1,"b"],}'), "sentinel rejects trailing comma")
	_expect(not StrictJsonReader._fast_accept("[1" + String.chr(1) + "]"), "sentinel rejects raw control char")
	# 各行は、入力、速い検査の期待値、読込成功の期待値、失敗時の1始まり行番号です。
	for row: Array in [
		['[1,]', false, false, 1],
		['{"a":1 , }', false, false, 1],
		['{\n"a":1,\n}', false, false, 3],
		['"raw\nnewline"', false, false, 1],
		['"\\q"', false, false, 1],
		['"\\ud800"', false, false, 1],
		['"\\udc00"', false, false, 1],
		['"\\ud83d\\u0041"', false, false, 1],
		['NaN', false, false, 1],
		['Infinity', false, false, 1],
		['01', false, false, 1],
		['1.', false, false, 1],
		['.5', false, false, 1],
		['1e', false, false, 1],
		['truefalse', false, false, 1],
		['"a\tb"', false, false, 1],
		['{"x" 1}', true, false, 1],
		['{\n"x" 1\n}', true, false, 2],
		['[1 2]', true, false, 1],
		['{"a":",}"}', true, true, 0],
		['"comma,} \\ud83d\\ude42"', true, true, 0],
		['"raw 🙂 pair"', true, true, 0],
		["\ufeff{\"a\": 1}", true, true, 0],
		['{"名前":{"配列":[1,2.5,-3e2,"日本語\\u3042",true,null]},"数":[0,-0.5,10]}', true, true, 0],
	]:
		var text: String = row[0] as String
		var body: String = text.trim_prefix("\ufeff")
		var fast: bool = StrictJsonReader._fast_accept(body)
		_expect(fast == (row[1] as bool), "fast accept verdict: " + body)
		# 速い検査が受理した入力は、遅い字句検査でも不正位置がないことが必須です。
		if fast:
			_expect(StrictJsonReader._invalid_token(body) == -1, "fast accept implies no token error: " + body)
		var result: Dictionary = StrictJsonReader.parse(text)
		var error: String = result["error"] as String
		_expect((error.is_empty() and result["data"] != null) == (row[2] as bool), "parse validity: " + body)
		_expect((result["line"] as int) == (row[3] as int), "parse error line: " + body)


# {
#   責務: [_assert_diagnostics: 一入力の診断順・出所と、入力の不変性を確認します]
#   処理: [1: 変更前の入力を複製して検証を実行します; 2: 診断の数・コード・項目・出所と元入力を比較します]
#   引数: [payload: チーム入力; expected: 診断コードと項目経路の順序付き一覧; label: 失敗位置を区別する試験名]
#   戻り値: [void: 比較が不一致なら失敗として記録します]
# }
func _assert_diagnostics(payload: Variant, expected: Array, label: String) -> void:
	# 検証は元JSONを変更しない契約なので、診断だけでなく入力も比較します。
	var original: Variant = (payload as Dictionary).duplicate(true) if payload is Dictionary else payload
	var actual: Array[TeamDataDiagnostic] = TeamPayloadValidator.validate(payload, "validation.json")
	_expect((payload == original) as bool, label + ": source unchanged")
	_expect(actual.size() == expected.size(), label + ": diagnostic count")
	# 要素数が異なる場合でも範囲外アクセスをせず、共通範囲の位置を報告します。
	for index: int in mini(actual.size(), expected.size()):
		var wanted: Array = expected[index] as Array
		_expect((actual[index].code == wanted[0] and actual[index].field == wanted[1]) as bool, label + ": diagnostic order")
		_expect(actual[index].source == "validation.json" and actual[index].line == 0, label + ": source location")
		_expect(not actual[index].message.is_empty(), label + ": human message")


# {
#   責務: [_expect: 一つの検査条件を集計し、不一致の内容を報告します]
#   処理: [1: 検査数を増やします; 2: 不一致なら失敗数と説明を記録します]
#   引数: [condition: 満たすべき条件; detail: 条件を特定する説明]
#   戻り値: [void: 試験の集計だけを更新します]
# }
func _expect(condition: bool, detail: String) -> void:
	# 条件が不成立でも残りの試験を続け、まとめて結果を返します。
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("Team validation assertion: " + detail)


# {
#   責務: [_finish: 検証件数を出力し、失敗を終了コードへ反映します]
#   処理: [1: 完了マーカーと件数を出力します; 2: 成功0・失敗1で終了します]
#   引数: []
#   戻り値: [void: 検査プロセスを終了します]
# }
func _finish() -> void:
	# ラッパーが未実行や途中終了を成功と誤認しないよう、専用マーカーを出力します。
	print("KADOCALCIO_TEAM_VALIDATION_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
