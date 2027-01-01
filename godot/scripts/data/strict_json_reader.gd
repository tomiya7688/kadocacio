# {
#   責務: [StrictJsonReader: Godotが許容するJSONの非標準表記を事前に拒否し、読込値または位置付きエラーを返します]
#   フィールド: []
# }
class_name StrictJsonReader
extends RefCounted

# 速い全体検査で使う正規表現を、初回だけ作って再利用する静的変数です。
static var _token_regex: RegEx
static var _string_regex: RegEx
static var _trailing_comma_regex: RegEx


# {
#   責務: [read_file: 指定ファイルを読み取り専用で開き、厳密JSON解析へ渡します]
#   処理: [1: 読み取り用に開けなければ読込エラーを返します; 2: 本文を解析入口へ渡します]
#   引数: [path: 呼び出し元が読込範囲を確認したファイルパス]
#   戻り値: [Dictionary: data・error・lineを持つ読込結果。ファイルを開けない場合はdataがnullでlineは0です]
# }
static func read_file(path: String) -> Dictionary:
	# 保存・生成は行わず、読込失敗も正常なデータとして返さないようにします。
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"data": null, "error": "ファイルを読み込めません", "line": 0}
	# JSONの表記と構文の扱いは、メモリ入力と同じ解析入口へ集約します。
	return parse(file.get_as_text())


# {
#   責務: [parse: BOMを許容し、非標準トークンと構文不正を位置付きの結果へ変換します]
#   処理: [1: 先頭BOMを除き、速い全体検査で通らない入力だけ字句を位置付きで検査します; 2: Godot本解析で構造を検査します; 3: 読込値または1始まりのエラー行を返します]
#   引数: [text: JSONの本文。Object復元やチーム固有の検証は行いません]
#   戻り値: [Dictionary: 成功はdataと空error・line=0、失敗はdata=nullと説明・1始まりのline]
# }
static func parse(text: String) -> Dictionary:
	# Godot本解析が受理してしまう末尾カンマなどを、標準JSONの段階で拒否します。
	text = text.trim_prefix("\ufeff")
	# 速い全体検査が通った入力は、遅い字句検査の位置算出を省きます。
	var invalid: int = -1
	if not _fast_accept(text):
		invalid = _invalid_token(text)
	if invalid >= 0:
		return {"data": null, "error": "JSONのトークンが不正です", "line": text.substr(0, invalid).count("\n") + 1}
	# 事前検査は字句だけを扱い、コロン欠落や構造の整合性は本解析へ任せます。
	var parser: JSON = JSON.new()
	var status: Error = parser.parse(text)
	if status != OK:
		# 本解析は0始まりなので、事前検査と利用者向け診断の1始まりに揃えます。
		return {"data": null, "error": parser.get_error_message(), "line": parser.get_error_line() + 1}
	return {"data": parser.data, "error": "", "line": 0}


# {
#   責務: [_fast_accept: 標準JSONの字句だけで構成された入力を正規表現で速く判定し、遅い字句検査を省けるかを決めます]
#   処理: [1: 正規表現を未作成なら一度だけ作ります; 2: 文字列・区切り・スカラーで本文全体が覆われるか確認します; 3: 文字列の中身を除いた本文に末尾カンマがないか確認します]
#   引数: [text: BOMを除いたJSON本文]
#   戻り値: [bool: trueなら_invalid_tokenは必ず-1を返します。falseは遅い字句検査で位置を求める必要がある入力です]
#   補足: [RegEx.subは照合エラー時に空文字列を返すため、番兵が残ることを成功条件にして誤受理を防ぎます]
# }
static func _fast_accept(text: String) -> bool:
	# 正規表現は毎回作らず、初回に作った静的変数を使い回します。
	if _token_regex == null:
		# 正しい文字列の表記は、遅い経路の_string_endと同じ規則で書きます。
		var string_pattern: String = "\"(?:[^\"\\\\\\x00-\\x1f]|\\\\[\"\\\\/bfnrt]|\\\\u(?:[dD][89abAB][0-9a-fA-F]{2}\\\\u[dD][c-fC-F][0-9a-fA-F]{2}|(?![dD][89a-fA-F])[0-9a-fA-F]{4}))*\""
		# 区切りと空白の並びは、遅い経路と同じ文字集合で作ります。
		var delimiter_pattern: String = "[{}\\[\\],: \\t\\n\\r]+"
		# スカラーは区切りの直前までを1トークンとして扱います。
		var scalar_pattern: String = "(?:null|true|false|-?(?:0|[1-9][0-9]*)(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)(?![^{}\\[\\],:\" \\t\\n\\r])"
		_token_regex = RegEx.create_from_string("(?:%s|%s|%s)" % [string_pattern, delimiter_pattern, scalar_pattern])
		_string_regex = RegEx.create_from_string(string_pattern)
		_trailing_comma_regex = RegEx.create_from_string(",[ \\t\\n\\r]*[}\\]]")
	# 番兵は照合対象に含まれない制御文字で、照合エラー時の空文字列と正常な全置換を区別するために末尾へ付けます。
	var sentinel: String = String.chr(1)
	# 番兵だけが残れば全文字がトークンで覆われたとみなし、それ以外は遅い経路に位置を求めさせます。
	if _token_regex.sub(text + sentinel, "", true) != sentinel:
		return false
	# 文字列の中身は構造と無関係なので、空の文字列に置き換えてから末尾カンマを探します。番兵が残らなければ照合エラーとして拒否します。
	var structure: String = _string_regex.sub(text + sentinel, "\"\"", true)
	if not structure.ends_with(sentinel):
		return false
	return _trailing_comma_regex.search(structure) == null


# {
#   責務: [_invalid_token: 本解析前に、標準JSONで受け付けない字句の最初の位置を探します]
#   処理: [1: 空白・文字列・区切りを走査します; 2: 末尾カンマと文字列不正を検出します; 3: 真偽値・null・数値の表記を確認します]
#   引数: [text: BOMを除いた本文]
#   戻り値: [int: 不正字句の0始まり文字位置。問題がなければ-1。構造全体の妥当性は本解析が検査します]
# }
static func _invalid_token(text: String) -> int:
	# 数値は先頭ゼロや欠けた小数・指数を許さず、裸のNaN/Infinityも受理しません。
	var scalar: RegEx = RegEx.create_from_string("^(null|true|false|-?(0|[1-9][0-9]*)(\\.[0-9]+)?([eE][+-]?[0-9]+)?)$")
	var previous: String = ""
	var index: int = 0
	while index < text.length():
		var character: String = text[index]
		if character in [" ", "\n", "\r", "\t"]:
			index += 1
			continue
		if character == '"':
			# 文字列内のカンマや括弧は、構造上の区切りとして扱いません。
			var end: int = _string_end(text, index)
			if end < 0:
				return index
			index = end + 1
			previous = "string"
			continue
		if character in ["{", "}", "[", "]", ",", ":"]:
			# 空白を挟んでも、カンマの直後に閉じる区切りがあれば末尾カンマです。
			if previous == "," and character in ["}", "]"]:
				return index
			previous = character
			index += 1
			continue
		var start: int = index
		# 次の区切りまでを一つのスカラー表記として検査します。
		while index < text.length() and not text[index] in ["{", "}", "[", "]", ",", ":", '"', " ", "\n", "\r", "\t"]:
			index += 1
		if scalar.search(text.substr(start, index - start)) == null:
			return start
		previous = "scalar"
	return -1


# {
#   責務: [_string_end: エスケープとUnicodeを検査し、文字列の閉じる引用符を探します]
#   処理: [1: 引用符まで走査し未エスケープ制御文字を拒否します; 2: エスケープを確認します; 3: Unicodeコード単位とサロゲート対を確認します]
#   引数: [text: JSON本文; start: 開く引用符の0始まり文字位置]
#   戻り値: [int: 閉じる引用符の位置。不正・途中終了・孤立サロゲートは-1]
# }
static func _string_end(text: String, start: int) -> int:
	var index: int = start + 1
	while index < text.length():
		if text[index] == '"':
			return index
		if text.unicode_at(index) < 32:
			# 実際の改行や制御文字は、文字列内でエスケープされている必要があります。
			return -1
		if text[index] == "\\":
			# バックスラッシュに続く許可された表記だけを受け付けます。
			index += 1
			if index >= text.length() or not text[index] in ['"', "\\", "/", "b", "f", "n", "r", "t", "u"]:
				return -1
			if text[index] == "u":
				# 下位サロゲートの単独使用を拒否し、上位には対応する下位を要求します。
				var unit: int = _unicode_unit(text, index + 1)
				if unit < 0 or (unit >= 0xDC00 and unit <= 0xDFFF):
					return -1
				index += 4
				if unit >= 0xD800 and unit <= 0xDBFF:
					if text.substr(index + 1, 2) != "\\u":
						return -1
					var low: int = _unicode_unit(text, index + 3)
					if low < 0xDC00 or low > 0xDFFF:
						return -1
					index += 6
		index += 1
	return -1


# {
#   責務: [_unicode_unit: Unicodeエスケープの4桁16進数をコード単位として読みます]
#   処理: [1: 4文字すべてが16進数か確認します; 2: 整数へ変換します]
#   引数: [text: JSON本文; index: 16進数部分の開始位置]
#   戻り値: [int: 0..65535のコード単位。4桁不足や不正文字は-1]
# }
static func _unicode_unit(text: String, index: int) -> int:
	# 部分的な変換で不正エスケープを見逃さないよう、長さと全桁を先に確認します。
	var token: String = text.substr(index, 4)
	if token.length() != 4 or RegEx.create_from_string("^[0-9a-fA-F]{4}$").search(token) == null:
		return -1
	return token.hex_to_int()
