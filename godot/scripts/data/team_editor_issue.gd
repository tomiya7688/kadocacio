# {
#   責務: [TeamEditorIssue: 編集用の検証で見つけた一件の問題を、Python参照のEditorIssueと同じ形で保持します]
#   フィールド: [path: 問題の場所（例: 選手3.名前）; message: 利用者へ見せる日本語の説明; fixable: 編集画面から直せる問題ならtrue]
# }
class_name TeamEditorIssue
extends RefCounted

var path: String = ""
var message: String = ""
var fixable: bool = true


# {
#   責務: [_init: 問題の場所・説明・修正可否を設定します]
#   処理: [1: 三つの値をそのまま保持します]
#   引数: [issue_path: 問題の場所; issue_message: 問題の説明; can_fix: 修正可能ならtrue]
#   戻り値: [void: 生成された問題の値を設定します]
# }
func _init(issue_path: String = "", issue_message: String = "", can_fix: bool = true) -> void:
	# Python参照の既定値 fixable=True を保ちます。
	path = issue_path
	message = issue_message
	fixable = can_fix


# {
#   責務: [to_text: Python参照のstr(EditorIssue)と同じ「場所: 説明」の表記を返します]
#   処理: [1: pathとmessageを「: 」でつなぎます]
#   引数: []
#   戻り値: [String: 「path: message」の形式の文字列]
# }
func to_text() -> String:
	# 表示と照合の両方で、Python側のstr()と同じ形を使います。
	return path + ": " + message
