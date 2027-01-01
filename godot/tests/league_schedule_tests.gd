# {
#   責務: [league_schedule_tests: リーグ日程・入替戦日・順位表の純粋計算を、Python参照のfixtureと照合します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _oracle: 読込済みのPython参照fixture]
# }
extends SceneTree

var _assertions: int = 0
var _failures: int = 0
var _oracle: Dictionary = {}


# {
#   責務: [_initialize: fixtureを読み込み、各領域の照合を順に実行します]
#   処理: [1: --oracleの指定を確認して読み込みます; 2: 読込失敗は失敗として記録します; 3: 各領域の照合を呼び、結果を出力します]
#   引数: []
#   戻り値: [void: 完了時に終了コードを設定して終了します]
# }
func _initialize() -> void:
	# 読込に失敗した場合は、後続の照合を行わず失敗として終えます。
	if not _load_oracle():
		_expect(false, "league schedule oracle must load")
		_finish()
		return
	_test_coverage()
	_test_round_robin()
	_test_promotion_playoff_day()
	_test_regular_fixtures()
	_test_standings()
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
#   責務: [_test_coverage: fixtureが要求されたケース数を満たすことを確かめます]
#   処理: [1: 総当り・入替戦日・日程・順位の件数を下限と比べます; 2: 複数リーグ所属を含む日程があることを確かめます]
#   引数: []
#   戻り値: [void: 不足があれば試験失敗を記録します]
# }
func _test_coverage() -> void:
	# 件数が不足すると照合が弱くなるため、下限を明示して確かめます。
	_expect((_oracle["round_robin"] as Array).size() >= 22, "round robin case count >= 22")
	_expect((_oracle["promotion_playoff_day"] as Array).size() >= 40, "promotion day case count >= 40")
	_expect((_oracle["regular_fixtures"] as Array).size() >= 80, "regular fixture case count >= 80")
	_expect((_oracle["standings"] as Array).size() >= 120, "standings case count >= 120")
	var counts: Dictionary = _oracle["counts"] as Dictionary
	_expect(_to_int(counts["multi_league"]) > 0, "regular fixtures include multi-league teams")


# {
#   責務: [_test_round_robin: 総当りの各節をPython参照と照合します]
#   処理: [1: 各チーム一覧を型付き配列にします; 2: 節の配列を期待値と比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_round_robin() -> void:
	# 奇数・偶数・0と1チームの境界を含め、節の並びまで一致させます。
	for row: Dictionary in _oracle["round_robin"] as Array:
		var actual: Array = LeagueScheduleRules.round_robin_rounds(_string_array(row["team_ids"]))
		var expected: Array = row["rounds"] as Array
		_expect(actual == expected, "round robin matches Python: " + str(row["name"]))


# {
#   責務: [_test_promotion_playoff_day: 入替戦日の計算をPython参照と照合します]
#   処理: [1: 各年の結果を整数へ直して比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_promotion_playoff_day() -> void:
	# 1年目から40年目までの曜日の循環を全て照合します。
	for row: Dictionary in _oracle["promotion_playoff_day"] as Array:
		var actual: int = LeagueScheduleRules.promotion_playoff_day(_to_int(row["year"]))
		var expected: int = _to_int(row["day"])
		_expect(actual == expected, "promotion playoff day: " + str(row["name"]))


# {
#   責務: [_test_regular_fixtures: レギュラー日程の作成と衝突解消をPython参照と照合します]
#   処理: [1: リーグ定義を型のままGodotへ渡します; 2: 作られた試合の配列を期待値と比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_regular_fixtures() -> void:
	# 開始日の小数はPythonのint変換と同じく切り捨てるため、入力は加工せずに渡します。
	for row: Dictionary in _oracle["regular_fixtures"] as Array:
		var leagues: Array = []
		for entry: Dictionary in row["leagues"] as Array:
			leagues.append({
				"name": str(entry["name"]),
				"team_ids": _string_array(entry["team_ids"]),
				"definition": entry["definition"],
			})
		var actual: Array[Dictionary] = LeagueScheduleRules.build_regular_fixtures(
			_to_int(row["year"]), leagues, row["names_by_id"] as Dictionary, row["memberships"] as Dictionary,
		)
		var expected: Array = _as_integers(row["fixtures"]) as Array
		_expect(actual == expected, "regular fixtures match Python: " + str(row["name"]))


# {
#   責務: [_test_standings: 順位表の行と並びをPython参照と照合します]
#   処理: [1: チームと試合を渡して順位を計算します; 2: 行の配列を期待値と比べます]
#   引数: []
#   戻り値: [void: 差分があれば試験失敗を記録します]
# }
func _test_standings() -> void:
	# 同点の並びと対象外の試合の除外を、行単位で照合します。
	for row: Dictionary in _oracle["standings"] as Array:
		var actual: Array[Dictionary] = LeagueStandingsRules.calculate(
			str(row["league_name"]), row["teams"] as Array, row["fixtures"] as Array,
		)
		var expected: Array = _as_integers(row["rows"]) as Array
		_expect(actual == expected, "standings match Python: " + str(row["name"]))


# {
#   責務: [_string_array: JSONの配列を型付きの文字列配列へ変換します]
#   処理: [1: 各要素を文字列にして追加します]
#   引数: [value: JSONの配列]
#   戻り値: [Array[String]: 文字列の配列]
# }
func _string_array(value: Variant) -> Array[String]:
	# チームIDは型付き配列で渡すため、JSONの値を文字列に揃えます。
	var result: Array[String] = []
	for item: Variant in value as Array:
		result.append(str(item))
	return result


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
#   責務: [_as_integers: 期待値の数値を整数へ揃え、JSON由来のfloatと比べられるようにします]
#   処理: [1: floatは整数へ切り捨てます; 2: 配列と辞書は中身を再帰的に変換します; 3: その他はそのまま返します]
#   引数: [value: 期待値のJSON由来の値]
#   戻り値: [Variant: 整数へ揃えた値]
# }
func _as_integers(value: Variant) -> Variant:
	# 期待値だけを変換し、入力の小数は実装が受け取る形のまま残します。
	if value is float:
		return int(value as float)
	if value is Array:
		var items: Array = []
		for item: Variant in value as Array:
			items.append(_as_integers(item))
		return items
	if value is Dictionary:
		var converted: Dictionary = {}
		var source: Dictionary = value as Dictionary
		for key: Variant in source.keys():
			converted[key] = _as_integers(source[key])
		return converted
	return value


# {
#   責務: [_expect: 一つの条件を数え、満たされない場合は失敗として記録します]
#   処理: [1: 検査数を増やします; 2: 条件が偽なら失敗数を増やし、詳細を出力します]
#   引数: [condition: 満たすべき条件; detail: 失敗時に出す説明]
#   戻り値: [void: 状態だけを更新します]
# }
func _expect(condition: bool, detail: String) -> void:
	# 複数の差分を一回の実行で見つけられるよう、失敗後も残りを照合します。
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("League schedule assertion: " + detail)


# {
#   責務: [_finish: 完了マーカーを出力し、失敗の有無を終了コードに反映します]
#   処理: [1: 検査数と失敗数を出力します; 2: 失敗が0なら終了コード0で終えます]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _finish() -> void:
	# 専用のマーカーがない実行は、途中終了として扱われます。
	print("KADOCALCIO_LEAGUE_SCHEDULE_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
