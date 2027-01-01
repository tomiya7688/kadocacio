# {
#   責務: [CliConsole: CliResultの辞書を、人向けの行またはJSON一つとして標準出力と標準エラーへ書きます]
#   補足: [JSONはPython版と同じくASCIIだけにします（非ASCIIは\uXXXXに変える）。警告は標準出力、エラーは標準エラーへ書きます]
# }
class_name CliConsole
extends RefCounted

const ACTION_LABELS: Dictionary = {"modified": "変更済み", "would_modify": "変更予定", "report": "結果ファイル"}


# {
#   責務: [emit: 結果を指定の形式で出力します]
#   処理: [1: JSON指定なら一つのJSONをASCIIで標準出力へ書く; 2: それ以外は要約・対象・警告を標準出力、エラーを標準エラーへ書く]
#   引数: [result: CliResultの辞書（payloadを持つ）; json_mode: JSONで出すか]
#   戻り値: [void: 標準出力と標準エラーへ書く]
# }
static func emit(result: Dictionary, json_mode: bool) -> void:
	var payload: Dictionary = result["payload"] as Dictionary
	if json_mode:
		print(ascii_json(JSON.stringify(payload)))
		return
	var summary: Dictionary = payload["summary"] as Dictionary
	print(str(summary.get("message", payload["status"])))
	for key: Variant in summary.keys():
		if str(key) != "message":
			print("  %s: %s" % [str(key), str(summary[key])])
	for artifact_value: Variant in payload["artifacts"] as Array:
		var artifact: Dictionary = artifact_value as Dictionary
		print("  %s: %s" % [str(ACTION_LABELS.get(str(artifact["action"]), str(artifact["action"]))), str(artifact["path"])])
	for issue_value: Variant in payload["warnings"] as Array:
		print(_issue_text("警告", issue_value as Dictionary))
	for issue_value: Variant in payload["errors"] as Array:
		printerr(_issue_text("エラー", issue_value as Dictionary))


# {
#   責務: [ascii_json: JSON文字列の非ASCII文字を\uXXXXの形に置き換えます（U+FFFFを超える文字はサロゲートペアの二つの\uXXXXにします）]
#   処理: [1: 文字を一つずつ読む; 2: ASCIIの文字はそのまま; 3: U+FFFF以下は\uXXXXにする; 4: それより大きい文字は上位・下位のサロゲートへ分けて二つの\uXXXXにする]
#   引数: [text: JSON文字列]
#   戻り値: [String: ASCIIだけの文字列]
# }
static func ascii_json(text: String) -> String:
	var out: String = ""
	for index: int in text.length():
		var code: int = text.unicode_at(index)
		if code < 128:
			out += char(code)
		elif code <= 0xFFFF:
			out += "\\u%04x" % code
		else:
			var offset: int = code - 0x10000
			out += "\\u%04x\\u%04x" % [0xD800 + (offset >> 10), 0xDC00 + (offset & 0x3FF)]
	return out


# {
#   責務: [_issue_text: 警告またはエラーを人が読める一行にします]
#   処理: [1: 分類名・対象・パス・理由を並べる]
#   引数: [label: 見出し; issue: 一件の辞書]
#   戻り値: [String: 表示行]
# }
static func _issue_text(label: String, issue: Dictionary) -> String:
	return "%s: [%s] %s %s: %s" % [label, str(issue["rule"]), str(issue["target"]), str(issue["path"]), str(issue["reason"])]
