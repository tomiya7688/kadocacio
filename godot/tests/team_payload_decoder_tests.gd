# {
#   責務: [team_payload_decoder_tests: キー互換のコピー分離と、換算済みレコードの再読込・ユニフォーム正規化を実エンジンで検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数]
# }
extends SceneTree

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 変換の独立した回帰試験を実行します]
#   処理: [1: キー互換・能力再読込・ユニフォームの試験を呼びます; 2: 結果を出力して終了します]
#   引数: []
#   戻り値: [void: 各試験と終了処理へ制御を渡します]
# }
func _initialize() -> void:
	# 試験ごとに入力を作り、元チームやユーザーのセーブへ接続しません。
	_test_alias_copy_isolation()
	_test_current_record_roundtrip()
	_test_uniform_normalization()
	_finish()


# {
#   責務: [_test_alias_copy_isolation: 日本語優先の互換変換が、入れ子データを元入力と共有しないことを確認します]
#   処理: [1: 優先キーと未知項目の保持を確認します; 2: 出力の配列・辞書を編集して元入力の不変性を確認します]
#   引数: []
#   戻り値: [void: 元入力へ変更が漏れた場合は試験失敗を記録します]
# }
func _test_alias_copy_isolation() -> void:
	# スキル一覧と不正能力の元値もrawに残るため、配列と辞書の双方を検査します。
	var source: Dictionary = {"名前": "日本語", "Name": "English", "スキル": ["unknown", {"nested": [1]}], "メンタル": {"nested": [2]}, "extra": {"nested": [3]}}
	var original: Dictionary = source.duplicate(true)
	var normalized: Dictionary = TeamPayloadDecoder.canonical_keys(source)
	_expect((normalized["Name"] == "日本語") as bool, "Japanese key precedence")
	(normalized["Skills"] as Array).append("changed")
	((normalized["Skills"] as Array)[1]["nested"] as Array)[0] = 9
	((normalized["Mental"] as Dictionary)["nested"] as Array)[0] = 9
	((normalized["extra"] as Dictionary)["nested"] as Array)[0] = 9
	_expect((source == original) as bool, "canonical aliases own nested values")
	# 正準名だけの入力でも、変換後の編集が元データへ戻らないことを確認します。
	var english: Dictionary = {"Skills": ["unknown"]}
	var copied: Dictionary = TeamPayloadDecoder.canonical_keys(english)
	(copied["Skills"] as Array).append("changed")
	_expect((english["Skills"] as Array).size() == 1, "English alias copy isolation")


# {
#   責務: [_test_current_record_roundtrip: 旧JSONから換算した能力が、試合用レコードの再読込でも同じ強さになることを確認します]
#   処理: [1: 旧日本語JSONを定義へ変換します; 2: 正準キーを編集したレコードを再読込します; 3: 能力・元項目・配置・控えを確認します]
#   引数: []
#   戻り値: [void: 能力の巻き戻りやコピー共有、控えの扱いに違いがあれば失敗を記録します]
# }
func _test_current_record_roundtrip() -> void:
	# メタデータなしの旧1250は現行の最大値へ換算され、日本語の元項目も保持されます。
	var payload: Dictionary = _legacy_payload()
	var definition: PlayerDefinition = TeamPayloadDecoder.decode(payload, "legacy.json").starters[0]
	_expect(is_equal_approx(definition.normalized_stats["ShotPower"] as float, 1.0), "legacy maximum conversion")
	var record: Dictionary = definition.to_record()
	var decoded: PlayerDefinition = TeamPayloadDecoder.decode_record(record, 0.5)
	_expect(is_equal_approx(decoded.normalized_stats["ShotPower"] as float, 1.0), "converted ability survives record roundtrip")
	_expect((decoded.raw["シュート力"] == 1250) as bool, "original Japanese value retained")
	# 試合や調整による正準値の変更を、古い日本語別名で上書きしないようにします。
	var edited: Dictionary = record.duplicate(true)
	(edited["raw"] as Dictionary)["ShotPower"] = StatScale.current_bounds()[0]
	var edited_player: PlayerDefinition = TeamPayloadDecoder.decode_record(edited, 0.5)
	_expect(is_equal_approx(edited_player.normalized_stats["ShotPower"] as float, 0.0), "current canonical ability wins")
	(edited_player.raw["Skills"] as Array).append("changed")
	(edited_player.slot as Array)[1] = 42.0
	_expect(((edited["raw"]["Skills"] as Array).size() == 1 and (edited["slot"] as Array)[1] != 42.0) as bool, "record copy isolation")
	# 控えのslotはnullであり、配列として複製してはいけません。
	var bench_payload: Dictionary = _legacy_payload()
	(bench_payload["選手一覧"] as Array).append({"名前": "控え", "ポジションY": 0})
	var bench_definition: PlayerDefinition = TeamPayloadDecoder.decode(bench_payload, "bench.json").bench[0]
	var bench: PlayerDefinition = TeamPayloadDecoder.decode_record(bench_definition.to_record(), 0.5)
	_expect(bench.slot == null and bench.position_y == 0, "bench record accepted")


# {
#   責務: [_legacy_payload: 旧スケールの回帰試験に使う有効な編成を作ります]
#   処理: [1: GK一人とFW六人の日本語入力を組み立てます]
#   引数: []
#   戻り値: [Dictionary: メタデータなし・先発7人の独立したチーム入力]
# }
func _legacy_payload() -> Dictionary:
	# 変換入口の前提に合わせ、GKと最低先発人数を満たしたデータを使います。
	var players: Array[Dictionary] = []
	for index: int in 7:
		players.append({"名前": "選手%d" % index, "ポジションX": index + 1, "ポジションY": 11 if index == 0 else 1,
			"シュート力": 1250, "戦術への忠実さ": 30, "スキル": ["unknown"]})
	return {"選手一覧": players}


# {
#   責務: [_test_uniform_normalization: 不足画素・不正色・入力のコピー分離を確認します]
#   処理: [1: 不足と不正画素を正規化します; 2: 上半身と脚の補完色・固定サイズを確認します; 3: 出力を変更して元入力を確認します]
#   引数: []
#   戻り値: [void: パーツの補完や入力不変性に違いがあれば失敗を記録します]
# }
func _test_uniform_normalization() -> void:
	# パーツ名とサイズは導出契約を使い、試験へ別の正本を作りません。
	var definition: Dictionary = TeamContract.values()["uniform"] as Dictionary
	var sizes: Dictionary = definition["parts"] as Dictionary
	for part: String in sizes:
		var source: Dictionary = {"パーツ": {part: [["p", "#aabbcc", "invalid"]]}}
		var original: Dictionary = source.duplicate(true)
		var normalized: Dictionary = UniformDecoder.normalize(source)
		var rows: Array = normalized["パーツ"][part] as Array
		var size: Array = sizes[part] as Array
		var fallback: String = "S" if part.ends_with("脚") else "P"
		_expect(rows.size() == (size[1] as int) and (rows[0] as Array).size() == (size[0] as int), "uniform dimensions")
		_expect((rows[0][0] == "P" and rows[0][1] == "#AABBCC" and rows[0][2] == fallback) as bool, "uniform token and fallback")
		(rows[0] as Array)[0] = "changed"
		_expect((source == original) as bool, "uniform input unchanged")


# {
#   責務: [_expect: 一つの条件の成否を集計します]
#   処理: [1: 検査数を増やします; 2: 不一致なら失敗を報告します]
#   引数: [condition: 満たすべき条件; detail: 試験条件の説明]
#   戻り値: [void: 検査・失敗数を更新します]
# }
func _expect(condition: bool, detail: String) -> void:
	# 複数の不具合を一回で報告できるよう、失敗後も他の条件を検査します。
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("Team decoder assertion: " + detail)


# {
#   責務: [_finish: 完了マーカーと検査数を出力し、結果を終了コードへ反映します]
#   処理: [1: 結果を出力します; 2: 成功0・失敗1で終了します]
#   引数: []
#   戻り値: [void: 回帰試験のプロセスを終了します]
# }
func _finish() -> void:
	# 入口が検査の省略や途中終了を成功と扱わないよう、専用の完了マーカーを使います。
	print("KADOCALCIO_TEAM_DECODER_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
