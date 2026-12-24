# {
#   責務: [TeamEditorNumber: チーム編集で使うPythonの文字列・数値・真偽判定を、Python参照と同じ規則で再現します]
#   フィールド: []
# }
class_name TeamEditorNumber
extends RefCounted


# {
#   責務: [to_number: 編集用の数値入力をPythonのfloat変換と同じ規則で実数にします]
#   処理: [1: 真偽値と数値を0/1や値として扱います; 2: 文字列は前後の空白と全角数字を整えてから10進表記だけを解釈します; 3: 解釈できない入力はNaNを返します]
#   引数: [value: JSONから読んだ値]
#   戻り値: [float: 有限・非有限を含む実数。解釈できない値はNaN。非有限かどうかは呼び出し元が判定します]
# }
static func to_number(value: Variant) -> float:
	# Pythonのfloat()と同様に、真偽値・数値・10進数の文字列を受理します。
	if value is bool:
		return 1.0 if (value as bool) else 0.0
	if value is int or value is float:
		return as_float(value)
	if value is String:
		var text: String = py_strip(value as String)
		text = _fullwidth_digits_to_ascii(text)
		var pattern: RegEx = RegEx.create_from_string("^[+-]?((\\d(_?\\d)*)(\\.(\\d(_?\\d)*)?)?|\\.\\d(_?\\d)*)([eE][+-]?\\d(_?\\d)*)?$")
		if pattern.search(text) != null:
			return text.replace("_", "").to_float()
	return NAN


# {
#   責務: [as_float: 型の確定した数値のVariantを、Godotの型付き変数で実数として取り出します]
#   処理: [1: 実数の型付き変数へ代入して変換します]
#   引数: [value: intまたはfloatと確定している値]
#   戻り値: [float: 同じ数値の実数]
# }
static func as_float(value: Variant) -> float:
	# 型付きconstructorはVariant引数を受けないため、代入で変換します。
	var result: float = value
	return result


# {
#   責務: [as_int: 有限な数値のVariantを整数へ切り捨てて取り出します]
#   処理: [1: as_floatで実数にします; 2: 0方向へ切り捨てた整数を返します]
#   引数: [value: 範囲検査を済ませたintまたはfloat]
#   戻り値: [int: 0方向へ切り捨てた整数]
# }
static func as_int(value: Variant) -> int:
	# 範囲外の値は呼び出し側が先に除外するため、ここでは変換だけを行います。
	var number: float = as_float(value)
	var result: int = int(number)
	return result


# {
#   責務: [optional_number: 数値として有限に解釈できる入力だけを返し、それ以外はnullにします]
#   処理: [1: to_numberで実数にします; 2: NaNと無限大をnullへ置き換えます]
#   引数: [value: JSONから読んだ値]
#   戻り値: [Variant: 有限なfloat、または解釈できない場合のnull]
# }
# {
#   責務: [py_round: 有限な実数をPythonのround(x)と同じく最も近い整数へ丸め、.5は偶数側へ寄せます]
#   処理: [1: 床値と小数部を求めます; 2: 小数部が0.5なら偶数側を選びます; 3: それ以外は近い側を選びます]
#   引数: [value: 有限な実数]
#   戻り値: [int: 丸めた整数]
# }
static func py_round(value: float) -> int:
	var floor_value: float = floorf(value)
	var fraction: float = value - floor_value
	if fraction > 0.5:
		return int(floor_value) + 1
	if fraction < 0.5:
		return int(floor_value)
	return int(floor_value) if fmod(floor_value, 2.0) == 0.0 else int(floor_value) + 1


# {
#   責務: [optional_number: 有限な数値へ変換し、変換できない値はnullで返します]
#   処理: [1: 数値へ変換します; 2: 非有限ならnullを返します]
#   引数: [value: 任意の入力値]
#   戻り値: [Variant: 有限な実数またはnull]
# }
static func optional_number(value: Variant) -> Variant:
	# Pythonの_numberと同じく、非有限値は未指定と同じ扱いにします。
	var number: float = to_number(value)
	return null if not is_finite(number) else number


# {
#   責務: [py_text: 値をPythonのstr()に近い文字列へ変換し、編集用の文字列比較を揃えます]
#   処理: [1: nullと真偽値をPythonの綴りにします; 2: 整数と整数値の実数を整数の表記にします; 3: 文字列はそのまま返します]
#   引数: [value: JSONから読んだ値]
#   戻り値: [String: Pythonのstr()に近い文字列。既知の差: 整数値の実数（11.0は"11"）、-0.0、1e16以上の実数、配列と辞書]
# }
static func py_text(value: Variant) -> String:
	# Godotの JSON 読込は 11 と 11.0 をどちらも実数にし区別できないため、整数値は整数の表記で統一します。
	# この差はPythonの str(11.0) == "11.0" と食い違うため既知の差として、fixtureで分けて検査します。
	if value == null:
		return "None"
	if value is bool:
		return "True" if (value as bool) else "False"
	if value is int:
		return str(value)
	if value is float:
		var number: float = value as float
		if is_finite(number) and number == floorf(number) and absf(number) < 1.0e16:
			return str(int(number))
		return str(number)
	return str(value)


# {
#   責務: [truthy: Pythonの真偽判定と同じく、空や0やnullを偽として扱います]
#   処理: [1: nullと真偽値を直接判定します; 2: 数値は0以外、文字列・配列・辞書は空でないことで判定します]
#   引数: [value: 判定する値]
#   戻り値: [bool: Pythonで真として扱われる場合true]
# }
static func truthy(value: Variant) -> bool:
	# x or 既定値 の形を、Pythonと同じ偽値の集合で再現します。
	if value == null:
		return false
	if value is bool:
		return value as bool
	if value is int or value is float:
		return (value as float) != 0.0
	if value is String:
		return not (value as String).is_empty()
	if value is Array:
		return not (value as Array).is_empty()
	if value is Dictionary:
		return not (value as Dictionary).is_empty()
	return true


# {
#   責務: [py_strip: 文字列の前後からPythonのstr.strip()と同じ空白を除きます]
#   処理: [1: 先頭と末尾からPythonの空白文字を順に取り除きます]
#   引数: [text: 整える文字列]
#   戻り値: [String: 前後の空白を除いた新しい文字列]
# }
static func py_strip(text: String) -> String:
	# GodotのStrip_edgesは対象が異なるため、Pythonの空白集合を明示して使います。
	var start: int = 0
	var finish: int = text.length()
	while start < finish and _is_python_space(text.unicode_at(start)):
		start += 1
	while finish > start and _is_python_space(text.unicode_at(finish - 1)):
		finish -= 1
	return text.substr(start, finish - start)


# {
#   責務: [strip_chars: 前後から指定した文字だけを除くPythonのstrip(chars)を再現します]
#   処理: [1: 先頭から指定文字に含まれない位置を探します; 2: 末尾も同様に探し、その範囲を返します]
#   引数: [text: 整える文字列; chars: 除く文字の集合]
#   戻り値: [String: 指定文字を前後から除いた新しい文字列]
# }
static func strip_chars(text: String, chars: String) -> String:
	# 指定文字以外の空白や全角文字は変更しません。
	var start: int = 0
	var finish: int = text.length()
	while start < finish and chars.find(text.substr(start, 1)) >= 0:
		start += 1
	while finish > start and chars.find(text.substr(finish - 1, 1)) >= 0:
		finish -= 1
	return text.substr(start, finish - start)


# {
#   責務: [_is_python_space: 一文字がPythonのstr.isspaceで空白とされるかを判定します]
#   処理: [1: ASCII制御空白と空白を判定します; 2: Unicodeの空白コードを範囲表と比べます]
#   引数: [code: Unicodeのコードポイント]
#   戻り値: [bool: 空白ならtrue]
# }
static func _is_python_space(code: int) -> bool:
	# Godotの既定の空白判定ではなく、Python参照の空白集合に一致させます。
	if (code >= 9 and code <= 13) or (code >= 28 and code <= 32):
		return true
	if code == 0x85 or code == 0xA0 or code == 0x1680 or code == 0x2028 or code == 0x2029:
		return true
	if code == 0x202F or code == 0x205F or code == 0x3000:
		return true
	return code >= 0x2000 and code <= 0x200A


# {
#   責務: [_fullwidth_digits_to_ascii: 全角の数字を半角へ置き換え、Pythonのfloat変換の入力に揃えます]
#   処理: [1: 全角0〜9の範囲を一文字ずつ半角へ変換します]
#   引数: [text: 変換前の文字列]
#   戻り値: [String: 全角数字を半角にした新しい文字列]
# }
static func _fullwidth_digits_to_ascii(text: String) -> String:
	# Pythonは全角数字を数値として受理するため、その範囲だけを対応させます。
	var result: String = ""
	for index: int in text.length():
		var code: int = text.unicode_at(index)
		if code >= 0xFF10 and code <= 0xFF19:
			result += str(code - 0xFF10)
		else:
			result += text.substr(index, 1)
	return result
