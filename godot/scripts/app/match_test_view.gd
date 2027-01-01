class_name GodotMatchTestView
extends Control
## Exhibition setup only. Match execution lives in match_view/.

signal back_requested
signal start_requested(session: MatchViewSession)

var catalog: TeamCatalog
var home: TeamPicker
var away: TeamPicker
var venue: OptionButton
var venue_label: Label
var back_button: Button
var start_button: Button
var status_label: Label


# {
#   責務: [_ready: チーム・会場の選択と開始・戻るの画面を作ります]
#   処理: [1: 診断と両チームの選択欄を並べます; 2: 会場・理由欄・ボタンを並べます]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	var column: VBoxContainer = UiLayout.page(self, "試合テスト / チーム選択")
	var diagnostic_label: Label = UiLayout.label("有効なチーム %d件 / 読込診断 %d件（問題のあるファイルは選択対象外）" % [catalog.teams.size(), catalog.diagnostics.size()], 16)
	if not catalog.diagnostics.is_empty():
		var diagnostics: PackedStringArray = []
		for diagnostic: TeamDataDiagnostic in catalog.diagnostics:
			diagnostics.append(diagnostic.source + " / " + diagnostic.field + ": " + diagnostic.message)
		diagnostic_label.tooltip_text = "\n".join(diagnostics)
	column.add_child(diagnostic_label)
	var sides: HBoxContainer = HBoxContainer.new()
	sides.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sides.add_theme_constant_override("separation", 24)
	column.add_child(sides)
	home = _picker(sides, "HOME")
	away = _picker(sides, "AWAY")
	if away.teams.size() > 1:
		away._select(1)
	venue = OptionButton.new()
	for name: String in ["HOME側ホーム", "中立地", "AWAY側ホーム"]:
		venue.add_item(name)
	venue.selected = 1
	venue.item_selected.connect(_update_venue.unbind(1))
	column.add_child(venue)
	venue_label = UiLayout.label("", 16)
	column.add_child(venue_label)
	home.selection_changed.connect(_update_venue)
	away.selection_changed.connect(_update_venue)
	status_label = UiLayout.label("", 16)
	status_label.accessibility_name = "開始できない理由"
	status_label.hide()
	column.add_child(status_label)
	var footer: HBoxContainer = HBoxContainer.new()
	column.add_child(footer)
	start_button = UiLayout.button("試合を開始（3D観戦）")
	start_button.accessibility_name = "試合を開始"
	start_button.pressed.connect(start_match)
	footer.add_child(start_button)
	back_button = UiLayout.button("メインメニューに戻る")
	back_button.pressed.connect(back_requested.emit)
	footer.add_child(back_button)
	_update_venue()


func _picker(parent: HBoxContainer, label: String) -> TeamPicker:
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 1.0
	parent.add_child(column)
	column.add_child(UiLayout.label(label, 16))
	var picker: TeamPicker = TeamPicker.new()
	picker.teams = catalog.teams
	column.add_child(picker)
	return picker


# {
#   責務: [_update_venue: 会場名の表示と、開始できるかどうかを選択に合わせます]
#   処理: [1: 前の失敗理由を消します; 2: 両チームが選ばれた時だけ会場名と開始ボタンを有効にします]
#   引数: []
#   戻り値: [void]
# }
func _update_venue() -> void:
	if status_label != null:
		status_label.hide()
	if start_button != null:
		start_button.disabled = home.selected_team == null or away.selected_team == null
	venue_label.text = "チームを選択してください。"
	if home.selected_team != null and away.selected_team != null:
		venue_label.text = [home.selected_team.home_court, "中立スタジアム", away.selected_team.home_court][venue.selected] as String


# {
#   責務: [start_match: 選んだ2チームと会場で観戦用の試合を作り、開始を依頼します]
#   処理: [1: 試合を作ります; 2: 拒否されたら理由を表示して残ります; 3: 成功したら開始を通知します]
#   引数: []
#   戻り値: [void]
# }
func start_match() -> void:
	if home.selected_team == null or away.selected_team == null:
		return
	var session: MatchViewSession = MatchViewSession.create(home.selected_team, away.selected_team, MatchViewSession.VENUE_MODES[venue.selected])
	if not session.error.is_empty():
		show_rejection(session.error)
		return
	start_requested.emit(session)


# {
#   責務: [show_rejection: 開始できない理由を画面に表示します]
#   処理: [1: 文と読み上げ名を設定して表示します]
#   引数: [reason: 理由]
#   戻り値: [void]
# }
func show_rejection(reason: String) -> void:
	status_label.text = "試合を開始できません: " + reason
	status_label.accessibility_name = status_label.text
	status_label.show()


# {
#   責務: [setup_request: 選択中のチームと会場を返します]
#   処理: [1: 片方でも未選択なら空にします; 2: IDと会場名と会場区分をまとめます]
#   引数: []
#   戻り値: [Dictionary: home_id・away_id・venue・venue_mode。未選択なら空]
# }
func setup_request() -> Dictionary:
	if home.selected_team == null or away.selected_team == null:
		return {}
	return {"home_id": home.selected_team.team_id, "away_id": away.selected_team.team_id, "venue": venue_label.text,
		"venue_mode": MatchViewSession.VENUE_MODES[venue.selected]}


# {
#   責務: [selection: 今選んでいる2チームと会場を、画面を作り直しても戻せる形で返します]
#   処理: [1: 未選択のチームはIDを空にします; 2: 会場の番号を添えます]
#   引数: []
#   戻り値: [Dictionary: home_id・away_id（未選択は空文字）・venue（会場の番号）]
# }
func selection() -> Dictionary:
	return {"home_id": home.selected_team.team_id if home.selected_team != null else "",
		"away_id": away.selected_team.team_id if away.selected_team != null else "",
		"venue": venue.selected}


# {
#   責務: [restore_selection: 前に選んだチームと会場を戻します（見つからないチームは既定のまま）]
#   処理: [1: 空なら何もしない; 2: 両チームをIDで選ぶ; 3: 会場を戻して表示を合わせる]
#   引数: [memory: selectionが返した値]
#   戻り値: [void]
# }
func restore_selection(memory: Dictionary) -> void:
	if memory.is_empty():
		return
	var home_id: String = memory.get("home_id", "") as String
	var away_id: String = memory.get("away_id", "") as String
	if not home_id.is_empty():
		home.select_team_id(home_id)
	if not away_id.is_empty():
		away.select_team_id(away_id)
	venue.select(clampi(memory.get("venue", 1) as int, 0, venue.item_count - 1))
	_update_venue()


# {
#   責務: [_input: 試合テストのチーム・会場の選択（Q/E・A/D・V）と開始（Enter）のキーを扱います]
#   処理: [1: 表示中の押下だけを扱います; 2: 検索欄で文字を打っている時と変換中は譲ります; 3: Q/Eで自チーム、A/Dで相手チーム、Vで会場を替えます; 4: ボタンにフォーカスが無いEnterで開始を試みます]
#   引数: [event: 入力イベント]
#   戻り値: [void: 扱ったキーは消費します]
# }
func _input(event: InputEvent) -> void:
	var viewport: Viewport = get_viewport()
	if not is_visible_in_tree() or not event is InputEventKey or not event.is_pressed() or event.is_echo():
		return
	var focus: Control = get_viewport().gui_get_focus_owner()
	var key: int = (event as InputEventKey).keycode
	if key == KEY_ENTER or key == KEY_KP_ENTER:
		# ボタンが受けるEnterと、変換中の検索欄のEnterは譲ります。
		if focus is BaseButton or (focus is LineEdit and (focus as LineEdit).has_ime_text()):
			return
		start_match()
	elif focus is LineEdit:
		return
	elif key == KEY_Q:
		home.cycle(-1)
	elif key == KEY_E:
		home.cycle(1)
	elif key == KEY_A:
		away.cycle(-1)
	elif key == KEY_D:
		away.cycle(1)
	elif key == KEY_V:
		venue.select((venue.selected + 1) % venue.item_count)
		_update_venue()
	else:
		return
	viewport.set_input_as_handled()
