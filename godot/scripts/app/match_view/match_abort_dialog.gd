# {
#   責務: [MatchAbortDialog: 試合を途中でやめる前に、続けるか中断するかを尋ねる確認欄を出します（試合は進めません）]
#   フィールド: [continue_button: 続ける（既定の焦点）; abort_button: 中断する; message_label: 結果が記録されるかの案内; _backdrop: 後ろの操作を受けない暗幕; _panel: 確認の枠]
#   補足: [暗幕は全面で入力を受け、後ろのHUDのボタンを押せないようにします。Escは観戦画面が「続ける」として扱います]
# }
class_name MatchAbortDialog
extends Control

signal continue_pressed
signal abort_pressed

const LEAGUE_NOTICE: String = "観戦を中断しました。結果は記録していません（「観戦する」で最初から見直せます）"
const LEAGUE_BODY: String = "途中でやめると、この試合はリーグの結果に記録されません。\nリーグの進行画面へ戻ります。"
const MATCH_BODY: String = "途中でやめると、この試合の結果は残りません。\n試合テストのチーム選択へ戻ります。"

var continue_button: Button
var abort_button: Button
var message_label: Label
var _backdrop: ColorRect
var _panel: PanelContainer


# {
#   責務: [_ready: 暗幕と確認の枠を作り、最初は隠しておきます]
#   処理: [1: 全面の暗幕を置きます; 2: 文と「続ける」「中断する」を中央に並べます; 3: 隠します]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.0, 0.0, 0.0, 0.55)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = PanelContainer.new()
	add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.offset_left = -330
	_panel.offset_right = 330
	_panel.offset_top = -150
	_panel.offset_bottom = 150
	var column: VBoxContainer = VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 18)
	_panel.add_child(column)
	column.add_child(UiLayout.label("試合を中断しますか？", 28))
	message_label = UiLayout.label("", 18)
	message_label.accessibility_name = "中断の案内"
	column.add_child(message_label)
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	column.add_child(row)
	continue_button = UiLayout.button("続ける")
	continue_button.accessibility_name = "試合を続ける"
	continue_button.pressed.connect(continue_pressed.emit)
	row.add_child(continue_button)
	abort_button = UiLayout.button("中断する")
	abort_button.accessibility_name = "試合を中断する"
	abort_button.pressed.connect(abort_pressed.emit)
	row.add_child(abort_button)
	hide()


# {
#   責務: [open: 案内を選んで確認欄を出し、既定の「続ける」へ焦点を置きます]
#   処理: [1: リーグの観戦か試合テストかで案内を選びます; 2: 表示して「続ける」へ焦点を移します]
#   引数: [league: リーグの観戦ならtrue]
#   戻り値: [void]
# }
func open(league: bool) -> void:
	message_label.text = LEAGUE_BODY if league else MATCH_BODY
	show()
	continue_button.grab_focus()


# {
#   責務: [close: 確認欄を隠します]
#   処理: [1: 隠します]
#   引数: []
#   戻り値: [void]
# }
func close() -> void:
	hide()
