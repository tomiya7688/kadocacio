# {
#   責務: [GodotLeagueEditorView: リーグ編集画面の外枠です。テンプレートの帯・リーグとトーナメントの切替・チーム配置と日程を組み合わせ、操作は状態クラスへ中継します]
#   フィールド: [session: 画面の状態（add_childの前に設定します）; actions: 操作の中継; heading: 見出し; message: 案内; template_bar: テンプレートの帯; back_button: メニューへ戻る（1行目の右端）; body: 種類の切替と各表示]
#   補足: [閉じる・メニューへ戻るは未保存の確認を通してからback_requestedを出します。Escは詳細を開いている時は詳細を閉じ、それ以外は戻る操作と同じです]
# }
class_name GodotLeagueEditorView
extends Control

signal back_requested

const LIST_TITLE: String = "リーグ編集"
const TITLE_NAME_LIMIT: int = 30
# 案内の色は背景に対して4.5:1以上の明暗差を取ります（メニューの枠の色と同系統）。
const OK_COLOR: Color = Color("75c6b0")
const ERROR_COLOR: Color = Color("ffb4a8")

var session: LeagueEditorSession
var actions: LeagueEditorActions
var heading: Label
var message: Label
var template_bar: LeagueEditorTemplateBar
var back_button: Button
var body: LeagueEditorBody


# {
#   責務: [_ready: 状態と中継を用意し、見出し・戻る・案内・帯・切替と各表示を組み立てます]
#   処理: [1: 状態が無ければ既定の保存先で作ります（検査では画面の前に渡します）; 2: 見た目の文字の大きさをそろえます; 3: 見出しと戻るを1行目に並べ、案内と帯を続けます; 4: 切替と表示を本体に任せ、状態の変化をつなぎます]
#   引数: []
#   戻り値: [void: 子部品を追加します]
# }
func _ready() -> void:
	if session == null:
		session = LeagueEditorSession.new(LeagueEditorLocations.new(MigrationPaths.data_root(), MigrationPaths.user_root()), [])
	actions = LeagueEditorActions.new(session)
	var compact: Theme = MenuTheme.build()
	compact.default_font_size = 16
	theme = compact
	var margin: MarginContainer = MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	var outer: ScrollContainer = ScrollContainer.new()
	outer.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(outer)
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(column)
	var top: HBoxContainer = HBoxContainer.new()
	column.add_child(top)
	heading = UiLayout.label(LIST_TITLE, 22)
	heading.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading.clip_text = true
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.accessibility_name = LIST_TITLE
	top.add_child(heading)
	back_button = TeamEditorWidgets.button("メニューへ戻る", _on_back)
	top.add_child(back_button)
	message = UiLayout.label("", 15)
	message.max_lines_visible = 2
	message.accessibility_name = "案内"
	column.add_child(message)
	template_bar = LeagueEditorTemplateBar.new(session)
	column.add_child(template_bar)
	body = LeagueEditorBody.new(session, actions)
	column.add_child(body)
	session.changed.connect(refresh)
	refresh()


# {
#   責務: [focus_start: キーボードの焦点をテンプレートの一覧へ置きます]
#   処理: [1: 一覧の選択へ焦点を移します]
#   引数: []
#   戻り値: [void: 焦点だけを変えます]
# }
func focus_start() -> void:
	template_bar.selector.grab_focus()


# {
#   責務: [request_close: 画面を閉じてよいかを返します（未保存なら確認を求めます）]
#   処理: [1: 状態の判定を返します]
#   引数: []
#   戻り値: [bool: 閉じてよければtrue]
# }
func request_close() -> bool:
	return session.request_close()


# {
#   責務: [refresh: 見出し・案内・本体を今の状態に合わせます]
#   処理: [1: 見出しに未保存の印を付けます; 2: 案内の色と文を写します（失敗は読める赤、成功は読める緑）; 3: 本体の表示を状態に合わせます]
#   引数: []
#   戻り値: [void: 表示だけを変えます]
# }
func refresh() -> void:
	if heading == null:
		return
	var title: String = LIST_TITLE
	if session.state != null:
		var template: String = session.state.template_name
		if template.length() > TITLE_NAME_LIMIT:
			template = template.left(TITLE_NAME_LIMIT) + "…"
		title = "%s　%s" % [LIST_TITLE, template]
	heading.text = title + ("  ●未保存" if session.is_dirty() else "")
	message.text = session.message
	message.add_theme_color_override("font_color", ERROR_COLOR if session.message_is_error else OK_COLOR)


# {
#   責務: [_on_back: 未保存の確認を通してから、メニューへ戻ることを知らせます]
#   処理: [1: 状態の判定を確かめます; 2: 許されたらback_requestedを出します]
#   引数: []
#   戻り値: [void: 画面の切替は受け手に任せます]
# }
func _on_back() -> void:
	if session.request_close():
		back_requested.emit()


# {
#   責務: [close_on_escape: Escで閉じるもの（開いているチームの詳細）があれば閉じます。bootstrapのEsc処理から呼ばれます]
#   処理: [1: 詳細を開いていなければfalseを返します; 2: 開いていれば閉じてtrueを返します]
#   引数: []
#   戻り値: [bool: 閉じたらtrue（設定は開きません）]
# }
func close_on_escape() -> bool:
	if session.detail_team_id.is_empty():
		return false
	session.open_detail("")
	return true


# {
#   責務: [_unhandled_input: Escで詳細を閉じるか、戻る操作をします]
#   処理: [1: ui_cancelでなければ何もしません; 2: 詳細を開いていれば閉じます; 3: それ以外は戻る操作と同じにします]
#   引数: [event: 入力の出来事]
#   戻り値: [void: 入力を扱えた時は扱い済みにします]
# }
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if not session.detail_team_id.is_empty():
		session.open_detail("")
	else:
		_on_back()
	get_viewport().set_input_as_handled()
