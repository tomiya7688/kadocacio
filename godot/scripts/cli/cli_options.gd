# {
#   責務: [CliOptions: コマンドライン引数を「--名前 値」と「--フラグ」に分け、未知の引数や値の欠落を誤りとして返します]
#   フィールド: [values: 名前から値（文字列）またはフラグの真偽; error: 解釈の誤りの説明（無ければ空）; rule: 誤りの分類名（無ければ空）]
#   補足: [使い方: CliOptions.parse(OS.get_cmdline_user_args(), ["--json"], ["--team", "--seed"])。「--名前=値」も受けます。Python版の引数解析器と同じく、誤りは終了コード2にします]
# }
class_name CliOptions
extends RefCounted

var values: Dictionary = {}
var error: String = ""
var rule: String = ""


# {
#   責務: [parse: 引数の配列を、既知の値の名前とフラグの名前で分けて解釈します]
#   処理: [1: 先頭から順に読み、「--」で始まるものだけを名前として扱う; 2: フラグはtrueにする; 3: 値の名前は次の引数か「=」の後の値を取る; 4: 未知の名前・値の欠落・余りの引数は誤りにして止める]
#   引数: [args: 引数の配列; flags: フラグの名前の配列（値を取らない）; options: 値を取る名前の配列]
#   戻り値: [CliOptions: 解釈の結果（誤りは error と rule に入る）]
# }
static func parse(args: PackedStringArray, flags: PackedStringArray, options: PackedStringArray) -> CliOptions:
	var parsed: CliOptions = CliOptions.new()
	var index: int = 0
	while index < args.size():
		var token: String = args[index]
		if not token.begins_with("--"):
			return parsed._fail("invalid-usage", "余分な引数です: " + token)
		var body: String = token.trim_prefix("--")
		var name: String = body
		var inline_value: String = ""
		var has_inline: bool = false
		if body.contains("="):
			name = body.get_slice("=", 0)
			inline_value = body.substr(name.length() + 1)
			has_inline = true
		if flags.has(name):
			if has_inline:
				return parsed._fail("invalid-usage", "フラグに値は付けられません: --" + name)
			parsed.values[name] = true
			index += 1
			continue
		if not options.has(name):
			return parsed._fail("invalid-usage", "不明な引数です: --" + name)
		if has_inline:
			parsed.values[name] = inline_value
			index += 1
			continue
		if index + 1 >= args.size() or args[index + 1].begins_with("--"):
			return parsed._fail("invalid-usage", "値が必要です: --" + name)
		parsed.values[name] = args[index + 1]
		index += 2
	return parsed


# {
#   責務: [_fail: 解釈の誤りを記録して自分を返します]
#   処理: [1: 分類名と説明を入れる; 2: 自分を返す]
#   引数: [code: 分類名; message: 人向けの説明]
#   戻り値: [CliOptions: 誤りを記録した自分]
# }
func _fail(code: String, message: String) -> CliOptions:
	rule = code
	error = message
	return self


# {
#   責務: [has: フラグまたは値の名前が指定されたかを返します]
#   処理: [1: 名前の有無を調べる]
#   引数: [name: 名前（--は付けない）]
#   戻り値: [bool: 指定されていればtrue]
# }
func has(name: String) -> bool:
	return values.has(name)


# {
#   責務: [text: 値の文字列を返し、無ければ既定値を返します]
#   処理: [1: 値があれば文字列にして返す; 2: 無ければ既定値を返す]
#   引数: [name: 名前; fallback: 指定が無い時の値]
#   戻り値: [String: 指定の値または既定値]
# }
func text(name: String, fallback: String) -> String:
	if not values.has(name) or values[name] is bool:
		return fallback
	return str(values[name])
