# {
#   責務: [TeamEditorTunerPanel: チームチューナーの画面を組み立て、表示対象・分野カード・単体の選手・試合の欄を並べます]
#   フィールド: [tuner: チューナーの状態; info_label: チームの概要; scope_label: 現在の表示・調整対象; targets: 分野カード; player_caption: 単体調整の選手名; previous_button・next_button: 選手の前後; player_scope_button・team_scope_button: 表示対象の切替; adjust_button: 自動調整; note: 操作の注意; run_panel: 試合の欄; message: 案内]
#   補足: [状態はチューナーが持ち、この画面は表示と押下の中継だけを行います。狭い窓では本体を縦に送れるようにします]
# }
class_name TeamEditorTunerPanel
extends VBoxContainer

const SCOPE_PLAYER_BG: Color = Color("f6c85f")
const SCOPE_TEAM_BG: Color = Color("7fe0a6")
const SCOPE_TEXT: Color = Color("10181d")

var tuner: TeamEditorTuner
var info_label: Label
var scope_box: PanelContainer
var scope_label: Label
var targets: TeamEditorTunerTargets
var player_caption: Label
var previous_button: Button
var next_button: Button
var player_scope_button: Button
var team_scope_button: Button
var adjust_button: Button
var note: Label
var run_panel: TeamEditorTunerRunPanel
var message: Label


# {
#   責務: [_init: チューナーの状態を受け取り、画面の部品を組み立てます]
#   処理: [1: 見出しと概要を作る; 2: 本体を左（分野と単体）と右（試合）に分けて縦の送りの中に入れる; 3: 案内の欄を下に置く]
#   引数: [state: チューナーの状態]
#   戻り値: [void: 子部品を作ります]
# }
func _init(state: TeamEditorTuner = null) -> void:
	tuner = state
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	var header: HBoxContainer = HBoxContainer.new()
	add_child(header)
	header.add_child(TeamEditorTunerRunPanel._title("チームチューナー", 20))
	info_label = TeamEditorTunerRunPanel._title("", 13)
	info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_label.accessibility_name = "チームの概要"
	header.add_child(info_label)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)
	var body: HBoxContainer = HBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	scroll.add_child(body)
	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 8)
	body.add_child(left)
	_build_left(left)
	run_panel = TeamEditorTunerRunPanel.new(tuner)
	body.add_child(run_panel)
	message = UiLayout.label("", 14)
	message.max_lines_visible = 3
	message.accessibility_name = "チューナーの案内"
	add_child(message)


# {
#   責務: [_build_left: 左の欄（表示対象・分野カード・単体の選手・操作）を組み立てます]
#   処理: [1: 表示対象の帯を作る; 2: 分野カードを並べる; 3: 単体の選手の行と表示対象の切替・自動調整を並べる]
#   引数: [left: 左の欄の箱]
#   戻り値: [void: 子部品を追加します]
# }
func _build_left(left: VBoxContainer) -> void:
	scope_box = PanelContainer.new()
	scope_box.add_theme_stylebox_override("panel", _scope_style(SCOPE_TEAM_BG))
	left.add_child(scope_box)
	scope_label = TeamEditorTunerRunPanel._title("", 14)
	scope_label.add_theme_color_override("font_color", SCOPE_TEXT)
	scope_label.accessibility_name = "現在の表示・調整対象"
	scope_box.add_child(scope_label)
	targets = TeamEditorTunerTargets.new(tuner)
	left.add_child(targets)
	var player_row: HBoxContainer = HBoxContainer.new()
	player_row.add_theme_constant_override("separation", 6)
	left.add_child(player_row)
	player_caption = TeamEditorTunerRunPanel._title("", 14)
	player_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_row.add_child(player_caption)
	previous_button = TeamEditorWidgets.button("◀", func() -> void: tuner.step_player(-1))
	previous_button.custom_minimum_size = Vector2(52, 36)
	previous_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	player_row.add_child(previous_button)
	next_button = TeamEditorWidgets.button("▶", func() -> void: tuner.step_player(1))
	next_button.custom_minimum_size = Vector2(52, 36)
	next_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	player_row.add_child(next_button)
	var scope_row: HBoxContainer = HBoxContainer.new()
	scope_row.add_theme_constant_override("separation", 6)
	left.add_child(scope_row)
	player_scope_button = TeamEditorWidgets.button("選手単体", func() -> void: tuner.set_scope(true))
	player_scope_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scope_row.add_child(player_scope_button)
	team_scope_button = TeamEditorWidgets.button("チーム全体", func() -> void: tuner.set_scope(false))
	team_scope_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scope_row.add_child(team_scope_button)
	adjust_button = TeamEditorWidgets.button("選択中の対象を基準値へ自動調整", func() -> void: TeamEditorTunerFlow.adjust_selected(tuner))
	adjust_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(adjust_button)
	note = UiLayout.label("◀▶と表示対象の切替は能力値を変えません。自動調整を押した時だけ能力値を変更します", 12)
	note.accessibility_name = "操作の注意"
	left.add_child(note)


# {
#   責務: [refresh: 表示対象・概要・選手の行・操作の有効と無効を、チューナーの状態に合わせて書き直します]
#   処理: [1: 下書きが無ければ何もしない; 2: チームの概要と表示対象の帯を書く; 3: 選手の行と選択の強調を書く; 4: 分野カードと試合の欄を更新する; 5: 計算中は自動調整を止める]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func refresh() -> void:
	if tuner.draft == null:
		return
	var busy: bool = tuner.is_busy()
	var info: Dictionary = tuner.draft.info()
	var summary: String = "%s　戦術:%s　ゾーン:%s〜%s　忠実さ:%s" % [
		str(info.get("チーム名", "チーム")), str(info.get("戦術", "?")),
		str(info.get("ゾーン手前", "?")), str(info.get("ゾーン奥", "?")), str(info.get("戦術への忠実さ", "?")),
	]
	info_label.text = summary
	info_label.tooltip_text = summary
	var player_scope: bool = tuner.scope_is_player()
	var target_text: String = ("選手単体：%s" % tuner.player_name()) if player_scope else "チーム全体"
	scope_label.text = "現在の表示・調整対象　" + target_text
	scope_label.tooltip_text = scope_label.text
	scope_box.add_theme_stylebox_override("panel", _scope_style(SCOPE_PLAYER_BG if player_scope else SCOPE_TEAM_BG))
	player_caption.text = "単体調整対象：%s" % tuner.player_name()
	player_caption.tooltip_text = player_caption.text
	var has_player: bool = tuner.has_player()
	previous_button.disabled = not has_player
	next_button.disabled = not has_player
	player_scope_button.text = ("● 選手単体" if player_scope else "選手単体")
	player_scope_button.disabled = not has_player
	team_scope_button.text = ("● チーム全体" if not player_scope else "チーム全体")
	player_scope_button.accessibility_name = player_scope_button.text
	team_scope_button.accessibility_name = team_scope_button.text
	previous_button.accessibility_name = "前の選手"
	next_button.accessibility_name = "次の選手"
	adjust_button.accessibility_name = adjust_button.text
	adjust_button.disabled = busy or tuner.draft == null
	targets.refresh()
	run_panel.refresh()
	message.text = tuner.message
	message.tooltip_text = tuner.message
	message.add_theme_color_override("font_color", Color("ffb3a1") if tuner.is_error else Color("edf4f2"))


# {
#   責務: [refresh_progress: 計算中の進み具合だけを書き直します（毎フレーム呼ばれます）]
#   処理: [1: 試合の欄の進み具合と状態文を更新する]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func refresh_progress() -> void:
	run_panel.refresh_progress()


# {
#   責務: [_scope_style: 表示対象の帯の背景を作ります]
#   処理: [1: 背景色を入れる; 2: 角を丸める]
#   引数: [color: 背景色]
#   戻り値: [StyleBoxFlat: 帯の見た目]
# }
func _scope_style(color: Color) -> StyleBoxFlat:
	var band: StyleBoxFlat = StyleBoxFlat.new()
	band.bg_color = color
	band.set_corner_radius_all(6)
	band.content_margin_left = 12
	band.content_margin_right = 12
	band.content_margin_top = 4
	band.content_margin_bottom = 4
	return band
