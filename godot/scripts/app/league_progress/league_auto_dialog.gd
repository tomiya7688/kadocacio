# {
#   責務: [GodotLeagueAutoDialog: オート進行の設定（観戦の方法・速さ・指定チーム）を選ぶ欄です]
#   フィールド: [mode_select: 観戦の方法; speed_select: 観戦の速さ; team_select: 指定チーム; start_button: この設定で開始; cancel_button: 閉じる; _config: 書き換える設定]
#   補足: [選んだ値はすぐ設定へ写します（Python版と同じく、閉じても残ります）]
# }
class_name GodotLeagueAutoDialog
extends VBoxContainer

signal start_requested
signal cancelled

var mode_select: OptionButton
var speed_select: OptionButton
var team_select: OptionButton
var start_button: Button
var cancel_button: Button
var _config: LeagueAutoConfig


# {
#   責務: [_ready: 見出し・3つの選択・開始と閉じるのボタンを組み立てます]
#   処理: [1: 読み上げ名を付けた選択を縦に並べます; 2: 操作の通知をつなぎます]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	add_theme_constant_override("separation", 8)
	add_child(UiLayout.label("デバッグ用オート進行の設定", 24))
	mode_select = _select("観戦の方法")
	speed_select = _select("観戦の速さ")
	team_select = _select("指定チーム")
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	add_child(row)
	cancel_button = UiLayout.button("キャンセル")
	row.add_child(cancel_button)
	start_button = UiLayout.button("この設定で開始")
	row.add_child(start_button)
	mode_select.item_selected.connect(_on_mode_selected)
	speed_select.item_selected.connect(_on_speed_selected)
	team_select.item_selected.connect(_on_team_selected)
	cancel_button.pressed.connect(cancelled.emit)
	start_button.pressed.connect(start_requested.emit)


# {
#   責務: [open: 設定と指定できるチームを欄へ写して見せます]
#   処理: [1: 設定を正規化します; 2: 選択肢を作り直して現在の値を選びます; 3: 指定チーム以外では指定の欄を無効にし、最初の欄へ移ります]
#   引数: [config: 設定; choices: 指定できるチームの選択データ]
#   戻り値: [void]
# }
func open(config: LeagueAutoConfig, choices: Array) -> void:
	_config = config
	config.normalize()
	LeagueAutoRules.resolve_focus(choices, config)
	mode_select.clear()
	for mode: String in LeagueAutoConfig.WATCH_MODES:
		mode_select.add_item(LeagueAutoConfig.WATCH_MODE_LABELS[mode] as String)
		mode_select.set_item_metadata(mode_select.item_count - 1, mode)
	mode_select.select(LeagueAutoConfig.WATCH_MODES.find(config.watch_mode))
	speed_select.clear()
	for speed: int in LeagueAutoConfig.speeds():
		speed_select.add_item("観戦の速さ ×%d" % speed)
		speed_select.set_item_metadata(speed_select.item_count - 1, speed)
	speed_select.select(LeagueAutoConfig.speeds().find(config.speed_multiplier))
	team_select.clear()
	for choice: Dictionary in choices:
		team_select.add_item(str(choice.get("name", "")))
		team_select.set_item_metadata(team_select.item_count - 1, str(choice.get("id", "")))
		if str(choice.get("id", "")) == config.focus_team_id:
			team_select.select(team_select.item_count - 1)
	team_select.disabled = config.watch_mode != LeagueAutoConfig.WATCH_FOCUS
	show()
	mode_select.grab_focus()


# {
#   責務: [_select: 読み上げ名を持つ選択を作って置きます]
#   処理: [1: 長い項目で広がらない設定にして追加します]
#   引数: [spoken: 読み上げ名]
#   戻り値: [OptionButton: 選択]
# }
func _select(spoken: String) -> OptionButton:
	var select: OptionButton = OptionButton.new()
	select.accessibility_name = spoken
	select.tooltip_text = spoken
	select.fit_to_longest_item = false
	select.clip_text = true
	select.custom_minimum_size.y = 40
	add_child(select)
	return select


# {
#   責務: [_on_mode_selected: 観戦の方法を設定へ写します]
#   処理: [1: 方法を写し、指定チームの欄の有効無効を合わせます]
#   引数: [index: 行番号]
#   戻り値: [void]
# }
func _on_mode_selected(index: int) -> void:
	_config.watch_mode = mode_select.get_item_metadata(index) as String
	team_select.disabled = _config.watch_mode != LeagueAutoConfig.WATCH_FOCUS


# {
#   責務: [_on_speed_selected: 観戦の速さを設定へ写します]
#   処理: [1: 選んだ速度を写します]
#   引数: [index: 行番号]
#   戻り値: [void]
# }
func _on_speed_selected(index: int) -> void:
	_config.speed_multiplier = speed_select.get_item_metadata(index) as int


# {
#   責務: [_on_team_selected: 指定チームを設定へ写します]
#   処理: [1: 選んだチームIDを写します]
#   引数: [index: 行番号]
#   戻り値: [void]
# }
func _on_team_selected(index: int) -> void:
	_config.focus_team_id = team_select.get_item_metadata(index) as String
