# {
#   責務: [GodotLeagueEditorView: リーグ編集画面の外枠です。テンプレートの帯・リーグとトーナメントの切替・チーム配置と日程を組み合わせ、操作は状態クラスへ中継します]
#   フィールド: [session: 画面の状態（add_childの前に設定します）; actions: 操作の中継; heading: 見出し; message: 案内; template_bar: テンプレートの帯; kind_buttons: リーグとトーナメントの切替; league_panel: リーグの操作; tournament_panel: トーナメントの操作; team_panel: チーム配置; schedule_panel: 日程]
#   補足: [閉じる・メニューへ戻るは未保存の確認を通してからback_requestedを出します。Escは詳細を開いている時は詳細を閉じ、それ以外は戻る操作と同じです]
# }
class_name GodotLeagueEditorView
extends Control

signal back_requested

const LIST_TITLE: String = "リーグ編集"
const TITLE_NAME_LIMIT: int = 30

var session: LeagueEditorSession
var actions: LeagueEditorActions
var heading: Label
var message: Label
var template_bar: LeagueEditorTemplateBar
var kind_buttons: Array[Button] = []
var league_panel: LeagueEditorLeaguePanel
var tournament_panel: LeagueEditorTournamentPanel
var team_panel: LeagueEditorTeamPanel
var schedule_panel: LeagueEditorSchedulePanel


# {
#   責務: [_ready: 状態と中継を用意し、帯・切替・各表示を組み立てます]
#   処理: [1: 状態が無ければ既定の保存先で作ります（検査では画面の前に渡します）; 2: 見た目の文字の大きさをそろえます; 3: 見出し・案内・帯・切替を並べます; 4: リーグとトーナメントと日程・チーム配置の表示を作り、状態の変化をつなぎます]
#   引数: []
#   戻り値: [void: 子部品を追加します]
# }
func _ready() -> void:
	if session == null:
		session = LeagueEditorSession.new(LeagueEditorLocations.new(MigrationPaths.data_root()), [])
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
	outer.add_child(column)
	heading = UiLayout.label(LIST_TITLE, 22)
	heading.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading.clip_text = true
	heading.accessibility_name = LIST_TITLE
	column.add_child(heading)
	message = UiLayout.label("", 15)
	message.max_lines_visible = 2
	message.accessibility_name = "案内"
	column.add_child(message)
	template_bar = LeagueEditorTemplateBar.new(session)
	# 未保存の確認は帯の側で済ませているため、ここでは二重に確認せず、そのまま中継します。
	template_bar.back_requested.connect(back_requested.emit)
	column.add_child(template_bar)
	var kinds: HBoxContainer = HBoxContainer.new()
	column.add_child(kinds)
	for entry: Array in [["リーグ編集", LeagueEditorSession.KIND_LEAGUE], ["トーナメント編集", LeagueEditorSession.KIND_TOURNAMENT]]:
		var button: Button = TeamEditorWidgets.button(str(entry[0]), session.set_kind.bind(str(entry[1])))
		button.toggle_mode = true
		kinds.add_child(button)
		kind_buttons.append(button)
	league_panel = LeagueEditorLeaguePanel.new(session, actions)
	column.add_child(league_panel)
	team_panel = LeagueEditorTeamPanel.new(session, actions)
	column.add_child(team_panel)
	schedule_panel = LeagueEditorSchedulePanel.new(session, actions)
	column.add_child(schedule_panel)
	tournament_panel = LeagueEditorTournamentPanel.new(session, actions)
	column.add_child(tournament_panel)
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
#   責務: [refresh: 見出し・案内・切替・表示する部品を今の状態に合わせます]
#   処理: [1: 見出しに未保存の印を付けます; 2: 案内の色と文を写します; 3: 種類と表示の切替を写します; 4: 種類と表示に応じて部品の表示を決めます]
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
	message.add_theme_color_override("font_color", Color(0.62, 0.16, 0.12) if session.message_is_error else Color(0.19, 0.41, 0.27))
	var league: bool = session.kind == LeagueEditorSession.KIND_LEAGUE
	kind_buttons[0].button_pressed = league
	kind_buttons[1].button_pressed = not league
	league_panel.visible = league
	team_panel.visible = league and session.mode == LeagueEditorSession.MODE_TEAMS
	schedule_panel.visible = league and session.mode == LeagueEditorSession.MODE_SCHEDULE
	tournament_panel.visible = not league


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
