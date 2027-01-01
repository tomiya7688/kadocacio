# {
#   責務: [TeamEditorIssuePanel: 読込の診断と検証結果を表示し、自動修正を実行します]
#   フィールド: [session: 表示と操作の対象; summary: 件数の案内; text: 指摘の一覧; repair_button: 自動修正]
# }
class_name TeamEditorIssuePanel
extends VBoxContainer

var session: TeamEditorSession
var summary: Label
var text: RichTextLabel
var repair_button: Button


# {
#   責務: [_init: 表示対象を受け取り、案内と一覧と修復ボタンを作ります]
#   処理: [1: 部品を縦に並べます]
#   引数: [target_session: 表示と操作の対象]
#   戻り値: [void: 子部品を追加します]
# }
func _init(target_session: TeamEditorSession = null) -> void:
	session = target_session
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	summary = UiLayout.label("", 16)
	add_child(summary)
	repair_button = TeamEditorWidgets.button("自動修正", session.repair)
	add_child(repair_button)
	text = UiLayout.text_area(200)
	text.accessibility_name = "問題の一覧"
	text.focus_mode = Control.FOCUS_ALL
	add_child(text)


# {
#   責務: [refresh: 現在の指摘を表示します]
#   処理: [1: 件数と各行を書き換えます; 2: 指摘が無くても試合側の検証が拒否する時は、その理由を示します]
#   引数: [issues: 指摘の文字列]
#   戻り値: [void: 表示を更新します]
# }
func refresh(issues: PackedStringArray) -> void:
	summary.text = "エラーはありません。試合に読み込めます。" if issues.is_empty() else "%d件あります。途中保存は可能です。" % issues.size()
	var rejected: PackedStringArray = session.draft.match_errors() if issues.is_empty() else PackedStringArray()
	if not rejected.is_empty():
		summary.text = "試合には読み込めません。途中保存は可能です。（%s）" % rejected[0]
	var body: String = "\n".join(issues)
	if text.text != body:
		text.text = body
