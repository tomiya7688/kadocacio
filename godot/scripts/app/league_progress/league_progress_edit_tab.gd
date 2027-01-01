# {
#   責務: [GodotLeagueProgressEditTab: 進行中のセーブのリーグ・上下関係・配置・優先・トーナメント・試合日を、リーグ編集の部品で開く進行画面のタブです]
#   フィールド: [edit: 進行中の状態を編集する状態（テンプレートは読まず書きません）; body: 種類の切替と各表示; notice: 計算中・オート中の案内; message: 操作の結果と失敗の理由; edited: 編集をセーブへ書いた後に出す（順位表と日程を読み直します）; _actions: 操作の中継; _progress: 開いている進行の状態（無ければnull）]
#   補足: [編集の後はセーブへ書き、失敗の理由を案内に出します。計算中・オート中は表示を隠します（進行の操作ボタンを無効にする条件と同じです）]
# }
class_name GodotLeagueProgressEditTab
extends VBoxContainer

signal edited

const TAB_NAME: String = "リーグ戦編集"
const LOCKED_TEXT: String = "計算中またはオート中は編集できません。停止してから開いてください"
const OK_COLOR: Color = Color("75c6b0")
const ERROR_COLOR: Color = Color("ffb4a8")

var edit: LeagueEditorSession
var body: LeagueEditorBody
var notice: Label
var message: Label
var _actions: LeagueEditorActions
var _progress: LeagueProgressSession = null


# {
#   責務: [_ready: 編集の状態と操作を作り、案内・本体を組み立てます]
#   処理: [1: タブの名前を付けます; 2: 保存先の無い編集の状態（進行の状態を後から載せます）と操作を作ります; 3: 案内・結果・本体を並べます; 4: 見えた時に表示を合わせるよう、表示の変化をつなぎます]
#   引数: []
#   戻り値: [void: 子部品を追加します]
# }
func _ready() -> void:
	name = TAB_NAME
	var compact: Theme = MenuTheme.build()
	compact.default_font_size = 16
	theme = compact
	edit = LeagueEditorSession.new(null, [])
	_actions = LeagueEditorActions.new(edit)
	notice = UiLayout.label(LOCKED_TEXT, 15)
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(notice)
	message = UiLayout.label("", 15)
	message.max_lines_visible = 2
	message.accessibility_name = "リーグ戦編集の案内"
	add_child(message)
	body = LeagueEditorBody.new(edit, _actions)
	add_child(body)
	edit.changed.connect(_refresh_message)
	visibility_changed.connect(_on_visibility_changed)
	_refresh_message()


# {
#   責務: [show_session: 開いている進行の状態を編集対象にし、計算中・オート中は編集の表示を隠します]
#   処理: [1: 進行の状態が変わっていれば編集の状態へ載せ直します; 2: 計算中かオート中なら案内を出して本体を隠します; 3: 見えている時だけ表示の部品を読み直します]
#   引数: [progress: 開いている進行の状態]
#   戻り値: [void: 表示と編集の状態だけを変えます]
# }
func show_session(progress: LeagueProgressSession) -> void:
	_progress = progress
	if edit.state != progress.state:
		edit.attach_season(progress.state, _save_after_edit)
	var locked: bool = progress.is_busy() or progress.auto_running
	notice.visible = locked
	body.visible = not locked
	if is_visible_in_tree():
		edit.changed.emit()


# {
#   責務: [_save_after_edit: 編集の後に進行のセーブへ書き、結果を返します（テンプレートは書きません）]
#   処理: [1: 進行の保存先が無ければ理由を返します; 2: 途中保存と同じ経路で書きます; 3: 成否にかかわらず順位表と日程の読み直しを求めます]
#   引数: []
#   戻り値: [String: 保存の失敗の理由（成功は空）]
# }
func _save_after_edit() -> String:
	if _progress == null:
		return "進行中のセーブがありません"
	var saved: bool = _progress.save_now()
	edited.emit()
	if saved:
		return ""
	return _progress.save_error if not _progress.save_error.is_empty() else "保存先がありません"


# {
#   責務: [_refresh_message: 編集の案内を、成功は読める緑・失敗は読める赤で写します]
#   処理: [1: 文を写します; 2: 失敗の印に合わせて色を変えます]
#   引数: []
#   戻り値: [void: 表示だけを変えます]
# }
func _refresh_message() -> void:
	message.text = edit.message
	message.add_theme_color_override("font_color", ERROR_COLOR if edit.message_is_error else OK_COLOR)


# {
#   責務: [_on_visibility_changed: タブが見えるようになった時、最新の状態で表示を読み直します]
#   処理: [1: 見えていて状態があれば変化を知らせます]
#   引数: []
#   戻り値: [void: 表示だけを変えます]
# }
func _on_visibility_changed() -> void:
	if is_visible_in_tree() and _progress != null:
		show_session(_progress)
