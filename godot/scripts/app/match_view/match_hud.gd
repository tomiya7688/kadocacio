# {
#   責務: [MatchHud: スコア・時計・チーム名と観戦の操作部品、終了時と失敗時の結果表示を持ちます（試合は進めません）]
#   フィールド: [home_label・score_label・away_label・clock_label: 上部の表示; banner_label: 案内; pause_button・speed_select・zoom_out_button・zoom_in_button・zoom_label・back_button: 下部の操作; result_panel・result_label・result_back_button: 結果表示; scoreboardとcontrols: 上下の帯]
# }
class_name MatchHud
extends Control

signal pause_pressed
signal speed_selected(value: int)
signal zoom_requested(step: int)
signal back_pressed
# 結果欄の「もう一度」が押された時に出します（リーグの観戦では表示しません）。
signal rematch_pressed

var scoreboard: PanelContainer
var controls: PanelContainer
var home_label: Label
var score_label: Label
var away_label: Label
var clock_label: Label
var banner_label: Label
var pause_button: Button
var speed_select: OptionButton
var zoom_out_button: Button
var zoom_label: Label
var zoom_in_button: Button
var back_button: Button
var result_panel: PanelContainer
var result_label: Label
var result_back_button: Button
var result_rematch_button: Button
# スキップ中の進み具合の文です。空のときは案内を出しません。
var skip_text: String = ""


# {
#   責務: [_ready: 上下の帯・案内・結果欄を作ります]
#   処理: [1: 帯を作ります; 2: 案内と結果欄を作ります]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_scoreboard()
	_build_controls()
	banner_label = _text("", 36, "案内")
	banner_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(banner_label)
	banner_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	banner_label.offset_top = 90
	banner_label.offset_bottom = 150
	banner_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.545))
	banner_label.add_theme_color_override("font_outline_color", Color(0.05, 0.07, 0.1))
	banner_label.add_theme_constant_override("outline_size", 10)
	_build_result()


# {
#   責務: [_build_scoreboard: 上部のスコア帯を作ります]
#   処理: [1: チーム名・得点・時計を横に並べます]
#   引数: []
#   戻り値: [void]
# }
func _build_scoreboard() -> void:
	scoreboard = PanelContainer.new()
	add_child(scoreboard)
	scoreboard.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	scoreboard.offset_left = 16
	scoreboard.offset_right = -16
	scoreboard.offset_top = 10
	scoreboard.offset_bottom = 74
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	scoreboard.add_child(row)
	home_label = _team_label(row, "ホームチーム", HORIZONTAL_ALIGNMENT_RIGHT)
	score_label = _text("", 34, "スコア")
	score_label.custom_minimum_size.x = 160
	row.add_child(score_label)
	away_label = _team_label(row, "アウェイチーム", HORIZONTAL_ALIGNMENT_LEFT)
	clock_label = _text("", 24, "試合時計")
	clock_label.custom_minimum_size.x = 210
	row.add_child(clock_label)


# {
#   責務: [_build_controls: 下部の操作帯を作ります]
#   処理: [1: 一時停止・速度・ズーム・戻るを横に並べ、読み上げ名を付けます]
#   引数: []
#   戻り値: [void]
# }
func _build_controls() -> void:
	controls = PanelContainer.new()
	add_child(controls)
	controls.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	controls.offset_left = 16
	controls.offset_right = -16
	controls.offset_top = -74
	controls.offset_bottom = -10
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	controls.add_child(row)
	pause_button = _button(row, "一時停止 (P)", "一時停止", pause_pressed.emit)
	speed_select = OptionButton.new()
	speed_select.custom_minimum_size = Vector2(150, 48)
	speed_select.accessibility_name = "再生速度"
	speed_select.tooltip_text = "再生速度（数字キー1〜6）"
	for value: Variant in MatchProtocol.values()["speeds"] as Array:
		speed_select.add_item("速度 ×%d" % int(value as float))
		speed_select.set_item_metadata(speed_select.item_count - 1, int(value as float))
	speed_select.item_selected.connect(_on_speed_item)
	row.add_child(speed_select)
	zoom_out_button = _button(row, "縮小 (-)", "ズームを縮小", zoom_requested.emit.bind(-1))
	zoom_label = _text("", 18, "ズーム倍率")
	zoom_label.custom_minimum_size.x = 120
	row.add_child(zoom_label)
	zoom_in_button = _button(row, "拡大 (=)", "ズームを拡大", zoom_requested.emit.bind(1))
	back_button = _button(row, "戻る", "チーム選択へ戻る", back_pressed.emit)


# {
#   責務: [_build_result: 中央の結果欄を作り、隠しておきます]
#   処理: [1: 文とボタンを縦に並べます]
#   引数: []
#   戻り値: [void]
# }
func _build_result() -> void:
	result_panel = PanelContainer.new()
	add_child(result_panel)
	result_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	result_panel.offset_left = -330
	result_panel.offset_right = 330
	result_panel.offset_top = -150
	result_panel.offset_bottom = 150
	var column: VBoxContainer = VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 20)
	result_panel.add_child(column)
	result_label = UiLayout.label("", 28)
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(result_label)
	result_back_button = UiLayout.button("チーム選択へ戻る")
	result_back_button.accessibility_name = "結果画面からチーム選択へ戻る"
	result_back_button.pressed.connect(back_pressed.emit)
	column.add_child(result_back_button)
	result_rematch_button = UiLayout.button("もう一度（R）")
	result_rematch_button.accessibility_name = "同じ組合せでもう一度試合を始める"
	result_rematch_button.pressed.connect(rematch_pressed.emit)
	result_rematch_button.hide()
	column.add_child(result_rematch_button)
	result_panel.hide()


# {
#   責務: [_text: 読み上げ名を持つ中央寄せの文字を作ります]
#   処理: [1: 文字と大きさと読み上げ名を設定します]
#   引数: [content: 文字; size_px: 大きさ; label_name: 読み上げ名]
#   戻り値: [Label: 新しい表示]
# }
func _text(content: String, size_px: int, label_name: String) -> Label:
	var node: Label = Label.new()
	node.text = content
	node.accessibility_name = label_name
	node.add_theme_font_size_override("font_size", size_px)
	node.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return node


# {
#   責務: [_team_label: 長い名前を省略表示するチーム名欄を作ります]
#   処理: [1: 幅を広げて省略表示にし、帯へ追加します]
#   引数: [row: 追加先; label_name: 読み上げ名; alignment: 寄せ方向]
#   戻り値: [Label: 新しい表示]
# }
func _team_label(row: HBoxContainer, label_name: String, alignment: HorizontalAlignment) -> Label:
	var node: Label = _text("", 28, label_name)
	node.horizontal_alignment = alignment
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.clip_text = true
	node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(node)
	return node


# {
#   責務: [_button: 読み上げ名を持つ操作ボタンを作ります]
#   処理: [1: ボタンを作り、操作を接続して追加します]
#   引数: [row: 追加先; content: 文字; spoken: 読み上げ名; action: 押した時の処理]
#   戻り値: [Button: 新しいボタン]
# }
func _button(row: HBoxContainer, content: String, spoken: String, action: Callable) -> Button:
	var node: Button = UiLayout.button(content)
	node.accessibility_name = spoken
	node.pressed.connect(action)
	row.add_child(node)
	return node


func _on_speed_item(index: int) -> void:
	speed_selected.emit(speed_select.get_item_metadata(index) as int)


# {
#   責務: [set_names: チーム名を表示します]
#   処理: [1: 名前と読み上げ名を設定します]
#   引数: [home: ホーム名; away: アウェイ名]
#   戻り値: [void]
# }
func set_names(home: String, away: String) -> void:
	_announce(home_label, home, "ホーム " + home)
	_announce(away_label, away, "アウェイ " + away)


# {
#   責務: [show_frame: 得点・時計・案内・停止状態・速度・ズームを表示へ反映します]
#   処理: [1: 値と読み上げ名を更新します; 2: 速度の選択とボタンの文言を合わせます; 3: 終了なら結果を表示します]
#   引数: [frame: 読み取り値; zoom: ズーム倍率]
#   戻り値: [void]
# }
func show_frame(frame: MatchFrame, zoom: float) -> void:
	_announce(score_label, "%d - %d" % [frame.home_score, frame.away_score], "スコア %d対%d" % [frame.home_score, frame.away_score])
	var seconds: int = int(frame.game_time)
	var half: String = "後半" if frame.second_half else "前半"
	var clock: String = "%s %02d:%02d" % [half, seconds / 60, seconds % 60]
	_announce(clock_label, clock, "試合時計 " + clock)
	if result_panel.visible:
		banner_label.text = ""
	elif not skip_text.is_empty():
		banner_label.text = skip_text
	else:
		banner_label.text = "一時停止" if frame.paused else (frame.banner if frame.banner_timer > 0 else "")
	var pause_text: String = "再開 (P)" if frame.paused else "一時停止 (P)"
	if pause_button.text != pause_text:
		pause_button.text = pause_text
		pause_button.accessibility_name = "再開" if frame.paused else "一時停止"
	for index: int in speed_select.item_count:
		if speed_select.get_item_metadata(index) as int == frame.speed and speed_select.selected != index:
			speed_select.select(index)
	_announce(zoom_label, "ズーム %d%%" % roundi(zoom * 100.0), "ズーム %d%%" % roundi(zoom * 100.0))
	if frame.phase == "FULLTIME":
		show_result("試合終了\n%s  %d - %d  %s" % [home_label.text, frame.home_score, frame.away_score, away_label.text])


# {
#   責務: [set_skip_progress: スキップ中の進み具合を案内欄へ出し、終わりなら案内を消します]
#   処理: [1: 負の値なら案内を消す; 2: 0以上なら百分率の文を作って表示する]
#   引数: [ratio: 0〜1の進み具合。負の値は終了]
#   戻り値: [void]
# }
func set_skip_progress(ratio: float) -> void:
	skip_text = "" if ratio < 0.0 else "スキップ中 %d%%" % roundi(ratio * 100.0)
	banner_label.text = skip_text


# {
#   責務: [set_operation_enabled: 一時停止と速度の操作を有効・無効にします（結果欄が出ている間は有効にしません）]
#   処理: [1: 結果欄が出ていなければ有効・無効を合わせる; 2: 結果欄が出ていれば無効のままにする]
#   引数: [enabled: 有効にするならtrue]
#   戻り値: [void]
# }
func set_operation_enabled(enabled: bool) -> void:
	var usable: bool = enabled and not result_panel.visible
	pause_button.disabled = not usable
	speed_select.disabled = not usable


# {
#   責務: [show_result: 結果または失敗理由を中央に表示し、進行の操作を無効にします]
#   処理: [1: 初めて表示する時だけ文言を設定してボタンへフォーカスを移します]
#   引数: [message: 表示する文]
#   戻り値: [void]
# }
func show_result(message: String) -> void:
	if result_panel.visible:
		return
	_announce(result_label, message, message)
	result_panel.show()
	pause_button.disabled = true
	speed_select.disabled = true
	banner_label.text = ""
	if result_back_button.is_inside_tree():
		result_back_button.grab_focus()


# {
#   責務: [_announce: 文字が変わった時だけ表示と読み上げ名を更新します]
#   処理: [1: 差があれば両方を書き換えます]
#   引数: [node: 対象; content: 表示する文; spoken: 読み上げ名]
#   戻り値: [void]
# }
func _announce(node: Label, content: String, spoken: String) -> void:
	if node.text != content:
		node.text = content
		node.accessibility_name = spoken
