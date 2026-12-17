# {
#   責務: [TeamOracleFixtureValidator: チーム照合用の参照fixtureが比較処理へ安全に渡せる構造か検査します]
#   フィールド: []
# }
class_name TeamOracleFixtureValidator
extends RefCounted


# {
#   責務: [validate: 参照fixtureの上位構造とケース・ファイルの必須項目を確認します]
#   処理: [1: 上位の型・必須一覧・出所を確認します; 2: ケースとファイルを順に検査して最初の問題を返します]
#   引数: [payload: JSON解析後の未検証値]
#   戻り値: [String: 正常時は空文字、不正時は項目経路付きの説明です。入力を書き換えません]
# }
static func validate(payload: Variant) -> String:
	# チームJSONの受理判定とは別に、照合のメタデータを型変換前に確認します。
	if not payload is Dictionary:
		return "fixture: オブジェクトが必要です"
	var fixture: Dictionary = payload as Dictionary
	if not fixture.get("cases") is Array:
		return "fixture.cases: 配列が必要です"
	var cases: Array = fixture["cases"] as Array
	if cases.is_empty():
		return "fixture.cases: 一件以上の参照ケースが必要です"
	if not fixture.get("files") is Array:
		return "fixture.files: 配列が必要です"
	if not _has_nonempty_string(fixture, "catalog_root"):
		return "fixture.catalog_root: 空でない文字列が必要です"
	# 順序を保って一度ずつ確認し、再帰比較に不要な深いコピーや能力検証は行いません。
	for index: int in cases.size():
		var case_error: String = _validate_case(cases[index], index)
		if not case_error.is_empty():
			return case_error
	var files: Array = fixture["files"] as Array
	for index: int in files.size():
		var file_error: String = _validate_file(files[index], index)
		if not file_error.is_empty():
			return file_error
	return ""


# {
#   責務: [_validate_case: 一ケースの出所・入力・期待成否と、正常ケースの比較値を確認します]
#   処理: [1: オブジェクト・出所・payloadの存在・boolのvalidを確認します; 2: valid=trueのときだけchoiceとparametersの型を確認します]
#   引数: [entry: 未検証ケース; index: エラー経路に使う一覧番号]
#   戻り値: [String: 正常時は空文字、不正時はケース内の項目経路です。payload自体の型は制限しません]
# }
static func _validate_case(entry: Variant, index: int) -> String:
	# 不正チームのテストではpayloadがnullや配列でもよいため、存在だけを要求します。
	var path: String = "fixture.cases[%d]" % index
	if not entry is Dictionary:
		return path + ": オブジェクトが必要です"
	var row: Dictionary = entry as Dictionary
	if not _has_nonempty_string(row, "source"):
		return path + ".source: 空でない文字列が必要です"
	if not row.has("payload"):
		return path + ".payload: 比較する入力が必要です"
	if not row.get("valid") is bool:
		return path + ".valid: boolが必要です"
	# 期待成否を数値や文字列の真偽へ暗黙変換せず、成功ケースだけ比較値を要求します。
	if row["valid"] as bool:
		if not row.get("choice") is Dictionary:
			return path + ".choice: オブジェクトが必要です"
		if not row.get("parameters") is Array:
			return path + ".parameters: 配列が必要です"
	return ""


# {
#   責務: [_validate_file: 一件のファイル照合指定に必要な文字列を確認します]
#   処理: [1: オブジェクトであることを確認します; 2: path・root・sourceが空でない文字列か確認します]
#   引数: [entry: 未検証のファイル指定; index: エラー経路に使う一覧番号]
#   戻り値: [String: 正常時は空文字、不正時はファイル指定内の項目経路です。ファイルI/Oは行いません]
# }
static func _validate_file(entry: Variant, index: int) -> String:
	# 実在とルート内の判定はTeamJsonRepositoryの検査へ任せます。
	var path: String = "fixture.files[%d]" % index
	if not entry is Dictionary:
		return path + ": オブジェクトが必要です"
	var file: Dictionary = entry as Dictionary
	for field: String in ["path", "root", "source"]:
		if not _has_nonempty_string(file, field):
			return path + "." + field + ": 空でない文字列が必要です"
	return ""


# {
#   責務: [_has_nonempty_string: 参照メタデータが意味のある文字列を持つか判定します]
#   処理: [1: 型がStringであり、前後空白を除いた値が空でないことを確認します]
#   引数: [value: 検査対象のオブジェクト; field: 文字列が必要なキー]
#   戻り値: [bool: 要求を満たせばtrueです。値の変換・書換えは行いません]
# }
static func _has_nonempty_string(value: Dictionary, field: String) -> bool:
	# 数値やnullを文字列化して、欠落を隠さないようにします。
	return value.get(field) is String and not (value[field] as String).strip_edges().is_empty()
