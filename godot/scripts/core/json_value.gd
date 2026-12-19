# {
#   責務: [JsonValue: チームJSONのスカラー値を、Python参照実装と同じ意味で変換します]
#   フィールド: []
# }
class_name JsonValue
extends RefCounted


# {
#   責務: [number: JSONの値を数値として読み、変換できない入力には指定された既定値を使います]
#   処理: [1: 真偽値と数値を直接変換します; 2: 文字列の特殊値と数値表記を解釈します; 3: 未対応の入力には既定値を返します]
#   引数: [value: 変換前のスカラー値; fallback: 数値として解釈できない場合の値]
#   戻り値: [float: 変換した値。NaNと無限大は保持し、範囲検証は呼び出し元が行います]
# }
static func number(value: Variant, fallback: float) -> float:
	# 真偽値もPythonのfloat変換では0/1になるため、数値と同じ入力として扱います。
	if value is bool:
		return 1.0 if (value as bool) else 0.0
	if value is int or value is float:
		return value as float
	# JSON外から渡される文字列では、前後の空白と非有限値の表記も解釈します。
	if value is String:
		var text: String = (value as String).strip_edges()
		match text.to_lower():
			"nan", "+nan", "-nan": return NAN
			"inf", "+inf", "infinity", "+infinity": return INF
			"-inf", "-infinity": return -INF
		if text.is_valid_float():
			return text.to_float()
	# 呼び出し元が能力値などの用途ごとに指定した既定値へ戻します。
	return fallback


# {
#   責務: [integer_valid: 配置座標などを整数へ変換する前に、受け付ける入力形式を判定します]
#   処理: [1: 真偽値と整数を受理します; 2: 実数の有限性と変換範囲を確認します; 3: 文字列の整数表記を確認します]
#   引数: [value: 整数変換の候補値]
#   戻り値: [bool: 整数入力として扱える形式ならtrue。配置範囲そのものは検証しません]
# }
static func integer_valid(value: Variant) -> bool:
	# 型が既に整数相当の場合は、ここでは配置上の最小値や最大値を制限しません。
	if value is bool or value is int:
		return true
	# 非有限値と大きすぎる実数は、Godotの整数変換へ渡さないようにします。
	if value is float:
		return is_finite(value as float) and absf(value as float) < 9.0e18
	# 小数表記の文字列は、Pythonのint文字列変換と同様に受理しません。
	return value is String and (value as String).strip_edges().is_valid_int()


# {
#   責務: [integer: 整数入力として検証した値を、配置などに使う整数へ変換します]
#   処理: [1: 真偽値を0/1へ変換します; 2: 整数文字列を解釈します; 3: 数値を整数へ変換します]
#   引数: [value: integer_validで形式を確認した値。必要な用途の範囲検証も呼び出し元が行います]
#   戻り値: [int: 変換した整数。有限実数の小数部は0方向へ切り捨てます]
# }
static func integer(value: Variant) -> int:
	# boolをGodot固有の表現にせず、Pythonと同じ0/1へ揃えます。
	if value is bool:
		return 1 if (value as bool) else 0
	# 検証済みの文字列は、前後の空白を除いて整数として解釈します。
	if value is String:
		return (value as String).strip_edges().to_int()
	# 数値入力は、参照実装のint変換と同じ切り捨て方法を使います。
	return value as int


# {
#   責務: [text: チーム名などに使う値を、Python参照の文字列表現へ揃えます]
#   処理: [1: nullと真偽値をPythonの表記へ変換します; 2: その他の値を文字列にします]
#   引数: [value: 文字列として扱う値]
#   戻り値: [String: nullはNone、真偽値はTrue/False、それ以外はGodotのstr変換結果]
# }
static func text(value: Variant) -> String:
	# nullとboolはエンジン間で表記が異なるため、Pythonの綴りを明示します。
	if value == null:
		return "None"
	if value is bool:
		return "True" if (value as bool) else "False"
	# 特殊な互換表記を必要としない値は、通常の文字列変換を使います。
	return str(value)


# {
#   責務: [python_clamp: Python参照の上下限制限を、NaNの扱いを含めて再現します]
#   処理: [1: NaNには上限を使い、それ以外は指定範囲へ制限します]
#   引数: [value: 制限する実数; minimum: 下限; maximum: 下限以上の上限]
#   戻り値: [float: 指定範囲内の値。NaNはmaximumへ置き換えます]
# }
static func python_clamp(value: float, minimum: float, maximum: float) -> float:
	# Pythonのmin(maximum, NaN)は先頭のmaximumを選ぶため、その結果に揃えます。
	return maximum if is_nan(value) else clampf(value, minimum, maximum)


# {
#   責務: [round_even: 能力スケール換算の丸めを、Pythonの偶数丸めへ揃えます]
#   処理: [1: ちょうど半端が0.5の値は隣接する偶数を選びます; 2: それ以外は最も近い整数へ丸めます]
#   引数: [value: 有限でGodotの整数範囲内に収まる実数]
#   戻り値: [int: 最も近い整数。同距離なら偶数。入力の有限性と範囲は呼び出し元が保証します]
# }
static func round_even(value: float) -> int:
	# floorを基準にすることで、負数の0.5境界でも隣接する偶数を選べます。
	var base: float = floorf(value)
	if value - base == 0.5:
		return int(base) if int(base) % 2 == 0 else int(base) + 1
	# 半端が0.5でなければ、GodotとPythonの最近接丸めは同じ結果になります。
	return int(roundf(value))
