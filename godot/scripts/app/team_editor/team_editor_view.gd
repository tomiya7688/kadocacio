# {
#   責務: [GodotTeamEditorView: チームエディタの画面。一覧と編集の切り替えと案内の表示を行い、操作は状態クラスへ中継します]
#   フィールド: [session: 画面の状態（add_childの前に設定します）; tuner_evaluator: チューナーの試合評価（add_childの前に設定します。空なら裏のプールで実試合を評価します）; cpu_limit_percent: チューナーのCPU上限（%。設定の値を入れます）; heading: 見出し; message: 案内; list_panel: 一覧; editor: 編集の外枠; back_button: 一覧へ戻る; save_button: 保存; tab_buttons: 切替; info_panel: チーム情報; player_panel: 選手; issue_panel: 問題; uniform_panel: ユニフォーム; tuner: チューナーの状態; tuner_panel: チューナーの画面; _editing: 直前に編集中だったか; _leave_pending: 計算を止めてから一覧へ戻るか]
# }
class_name GodotTeamEditorView
extends Control

signal back_requested

# 見出しの既定の文と、未保存の印を残すためのチーム名の表示上限です。
const LIST_TITLE: String = "チームエディタ"
const TITLE_NAME_LIMIT: int = 40

var session: TeamEditorSession
var heading: Label
var message: Label
var list_panel: TeamEditorListPanel
var editor: VBoxContainer
var back_button: Button
var save_button: Button
var tab_buttons: Array[Button] = []
var info_panel: TeamEditorInfoPanel
var player_panel: TeamEditorPlayerPanel
var issue_panel: TeamEditorIssuePanel
var uniform_panel: TeamEditorUniformPanel
var tuner: TeamEditorTuner
var tuner_panel: TeamEditorTunerPanel
var tuner_evaluator: Callable = Callable()
# チューナーの同時実行数の上限に使うCPU上限（%）。既定は100です。
var cpu_limit_percent: int = 100
var _editing: bool = false
var _leave_pending: bool = false


# {
#   責務: [_ready: 部品を組み立て、状態の変更を表示へつなぎます]
#   処理: [1: 見出しと案内を作ります; 2: 一覧と編集の部品を作ります; 3: changedをつないで一度表示します]
#   引数: []
#   戻り値: [void: 画面を作ります]
# }
func _ready() -> void:
	if session == null:
		session = TeamEditorSession.new(TeamEditorLocations.new(MigrationPaths.data_root(), not OS.has_feature("editor"), MigrationPaths.user_root()))
	var compact: Theme = MenuTheme.build()
	compact.default_font_size = 16
	# CheckBox既定の押下枠は余白が無く、選択時に印と文字が重なるため、他の状態と同じ枠にします。
	compact.set_stylebox("pressed", "CheckBox", compact.get_stylebox("pressed", "Button"))
	compact.set_stylebox("hover_pressed", "CheckBox", compact.get_stylebox("pressed", "Button"))
	theme = compact
	var margin: MarginContainer = MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	var column: VBoxContainer = VBoxContainer.new()
	margin.add_child(column)
	heading = UiLayout.label(LIST_TITLE, 24)
	# 長いチーム名で見出しが折り返したり、画面からはみ出したりしないようにします。
	heading.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading.clip_text = true
	heading.accessibility_name = LIST_TITLE
	column.add_child(heading)
	message = UiLayout.label("", 16)
	message.accessibility_name = "案内"
	message.max_lines_visible = 3
	column.add_child(message)
	list_panel = TeamEditorListPanel.new(session)
	list_panel.menu_requested.connect(back_requested.emit)
	column.add_child(list_panel)
	editor = VBoxContainer.new()
	editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(editor)
	_build_editor()
	session.changed.connect(refresh)
	refresh()


# {
#   責務: [focus_start: 一覧へキーボードの焦点を置きます]
#   処理: [1: 一覧へ焦点を移します]
#   引数: []
#   戻り値: [void: 焦点だけを変えます]
# }
func focus_start() -> void:
	list_panel.list.grab_focus()


# {
#   責務: [show_tab: 編集の表示を切り替えます]
#   処理: [1: 対象だけを表示してボタンの状態を合わせます]
#   引数: [index: 0=チーム情報、1=選手、2=問題]
#   戻り値: [void: 表示を切り替えます]
# }
func show_tab(index: int) -> void:
	var panels: Array[Control] = [info_panel, player_panel, issue_panel, uniform_panel, tuner_panel]
	for number: int in panels.size():
		panels[number].visible = number == index
		tab_buttons[number].set_pressed_no_signal(number == index)


# {
#   責務: [refresh: 状態に合わせて一覧か編集を表示し直します]
#   処理: [1: 見出しと案内を更新します; 2: 一覧なら一覧を、編集中なら各欄と件数を更新します; 3: 画面が切り替わった時は焦点を移します]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func refresh() -> void:
	message.text = session.message
	message.tooltip_text = session.message
	message.add_theme_color_override("font_color", Color("ffb3a1") if session.is_error else Color("edf4f2"))
	var editing: bool = session.draft != null
	var switched: bool = editing != _editing
	_editing = editing
	list_panel.visible = not editing
	editor.visible = editing
	heading.text = _title()
	heading.accessibility_name = heading.text
	if not editing:
		# 一覧へ戻った後は、前のチームの選択や案内を持ち越しません。
		tuner.detach()
		list_panel.refresh()
		if switched:
			focus_start()
		return
	var issues: PackedStringArray = session.draft.issues()
	if tuner.draft != session.draft:
		tuner.run.cpu_limit_percent = cpu_limit_percent
		tuner.attach(session.draft, session.tuner_choices(session.draft.source_relative))
	back_button.text = "破棄して戻る" if session.confirm_back else "一覧へ戻る"
	back_button.accessibility_name = back_button.text
	save_button.text = "新規JSON保存" if session.draft.source_relative.is_empty() else "JSONへ上書き"
	save_button.accessibility_name = save_button.text
	tab_buttons[2].text = "問題 %d件" % issues.size()
	tab_buttons[2].accessibility_name = tab_buttons[2].text
	info_panel.refresh()
	player_panel.refresh()
	uniform_panel.refresh()
	tuner_panel.refresh()
	issue_panel.refresh(issues)
	if switched:
		show_tab(0)
		player_panel.show_section(0)
		(info_panel.fields["チーム名"] as TeamEditorField).line.grab_focus()


# {
#   責務: [_exit_tree: 画面を解放する時に、チューナーの計算の子プロセスを止めて待ち合わせます（閉じる操作以外の解放やアプリの終了でも子を残さないための保険）]
#   処理: [1: チューナーが無ければ何もしない; 2: 計算中なら探索を中止し、子とスレッドを待ち合わせて片付ける]
#   引数: []
#   戻り値: [void]
#   副作用: [子プロセスを強制終了し、終わりを待ちます]
#   補足: [通常の閉じる操作は request_close で先に止めます。ここは直接の解放などの別経路のための保険です]
# }
func _exit_tree() -> void:
	if tuner != null:
		TeamEditorTunerFlow.cancel(tuner)


# {
#   責務: [request_close: ウィンドウを閉じてよいかを返します]
#   処理: [1: 反映待ちの入力を確定します; 2: 状態クラスの判定を返します]
#   引数: []
#   戻り値: [bool: 閉じてよければtrue]
# }
func request_close() -> bool:
	info_panel.commit_input()
	# 計算中は止めてから閉じます。止まり切らなければ、次の操作で閉じてもらいます。
	if tuner.is_busy():
		TeamEditorTunerFlow.cancel(tuner)
		TeamEditorTunerFlow.update(tuner, 0.0)
		if tuner.is_busy():
			TeamEditorTunerFlow.tell(tuner, "計算を止めています。止まったら、もう一度閉じてください", true)
			return false
	return session.request_close()


# {
#   責務: [_back: 反映待ちの入力を確定してから、一覧へ戻る操作をします]
#   処理: [1: 入力を確定します; 2: 状態クラスへ中継します]
#   引数: []
#   戻り値: [void: 表示はchangedで更新します]
# }
func _back() -> void:
	info_panel.commit_input()
	# 計算中は止めてから戻ります。止まった時に、_processで一覧へ戻します。
	if tuner.is_busy():
		TeamEditorTunerFlow.cancel(tuner)
		_leave_pending = true
		TeamEditorTunerFlow.tell(tuner, "計算を止めてから一覧へ戻ります")
		return
	session.back()


# {
#   責務: [_process: 計算を画面の毎フレームの予算の内で進め、止める操作の後に一覧へ戻します]
#   処理: [1: 編集中でなければ何もしない; 2: 計算を予算の内で進める; 3: 表示中なら進み具合を書き直す; 4: 止める操作の待ちが終わったら一覧へ戻す]
#   引数: [_delta: 前フレームからの経過秒（使いません）]
#   戻り値: [void: 表示と状態を更新します]
#   副作用: [計算が終わった時は、結果を下書きへ反映することがあります（保存はしません）]
# }
func _process(_delta: float) -> void:
	if tuner == null or session == null or session.draft == null:
		return
	var busy: bool = TeamEditorTunerFlow.update(tuner, TeamEditorTuner.DEFAULT_BUDGET_MS)
	if busy:
		tuner_panel.refresh_progress()
	elif _leave_pending:
		_leave_pending = false
		_back()


# {
#   責務: [_save: 反映待ちの入力を確定してから保存します]
#   処理: [1: 入力を確定します; 2: 状態クラスへ中継します]
#   引数: []
#   戻り値: [void: 表示はchangedで更新します]
# }
func _save() -> void:
	info_panel.commit_input()
	session.save()


# {
#   責務: [_build_editor: 編集の操作列と3つの表示を作ります]
#   処理: [1: 戻る・切替・保存を並べます; 2: 3つの表示を追加します]
#   引数: []
#   戻り値: [void: 子部品を追加します]
# }
func _build_editor() -> void:
	var bar: HBoxContainer = HBoxContainer.new()
	editor.add_child(bar)
	back_button = TeamEditorWidgets.button("一覧へ戻る", _back)
	bar.add_child(back_button)
	for title: String in ["チーム情報", "選手", "問題", "ユニフォーム", "チューナー"]:
		var tab: Button = TeamEditorWidgets.button(title, show_tab.bind(tab_buttons.size()))
		tab.toggle_mode = true
		bar.add_child(tab)
		tab_buttons.append(tab)
	save_button = TeamEditorWidgets.button("新規JSON保存", _save)
	bar.add_child(save_button)
	info_panel = TeamEditorInfoPanel.new(session)
	player_panel = TeamEditorPlayerPanel.new(session)
	issue_panel = TeamEditorIssuePanel.new(session)
	uniform_panel = TeamEditorUniformPanel.new(session)
	tuner = TeamEditorTuner.new(session, TeamEditorContract.values()["tuner"] as Dictionary)
	tuner.evaluator = tuner_evaluator
	tuner_panel = TeamEditorTunerPanel.new(tuner)
	for panel: Control in [info_panel, player_panel, issue_panel, uniform_panel, tuner_panel]:
		editor.add_child(panel)
	show_tab(0)


# {
#   責務: [_title: 見出しの文を返します（Python版の_draw_headerと同じ考え方です）]
#   処理: [1: 一覧では固定の文にします; 2: 編集中はチーム名（空なら編集中）を一行で返し、長ければ省略します; 3: 未保存なら印を付けます]
#   引数: []
#   戻り値: [String: 見出し]
# }
func _title() -> String:
	if session.draft == null:
		return LIST_TITLE
	var title: String = str(session.draft.info().get("チーム名", "")).replace("\r", "").replace("\n", " ")
	if title.is_empty():
		title = "編集中"
	elif title.length() > TITLE_NAME_LIMIT:
		title = title.left(TITLE_NAME_LIMIT) + "…"
	return title + ("  ●未保存" if session.draft.dirty else "")
