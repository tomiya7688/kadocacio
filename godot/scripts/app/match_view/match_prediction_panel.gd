class_name MatchPredictionPanel
extends PanelContainer
# {
#   責務: [MatchPredictionPanel: キックオフ前だけ、両チームの勝敗予想の百分率を上部中央に表示します]
#   フィールド: [_names: 勝ち・引き分け・負けの見出し; _values: 百分率の表示]
#   補足: [表示の値だけを持ち、試合状態や予想の計算は行いません。案内（KICK OFF）の下に置き、ピッチの中央を隠さないようにします]
# }

const HEADINGS: Array[String] = ["ホーム勝ち", "引き分け", "アウェイ勝ち"]

var _names: Array[Label] = []
var _values: Array[Label] = []


# {
#   責務: [_ready: 見出しと百分率の欄を三つ作り、マウス操作を通します]
#   処理: [1: 表示をマウスから除外する; 2: 三つの欄を横に並べる]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	offset_left = -210.0
	offset_right = 210.0
	offset_top = 156.0
	offset_bottom = 212.0
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	for index: int in HEADINGS.size():
		var column: VBoxContainer = VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(column)
		var name_label: Label = _label(12, HEADINGS[index])
		column.add_child(name_label)
		_names.append(name_label)
		var value_label: Label = _label(18, "--%")
		column.add_child(value_label)
		_values.append(value_label)
	hide()


# {
#   責務: [_label: 読み上げ名つきの中央寄せの文字を作ります]
#   処理: [1: 大きさと寄せを決め、読み上げ名を初期値にする]
#   引数: [size_px: 文字の大きさ; content: 初期の文字]
#   戻り値: [Label: 新しい表示]
# }
func _label(size_px: int, content: String) -> Label:
	var node: Label = Label.new()
	node.text = content
	node.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	node.add_theme_font_size_override("font_size", size_px)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.accessibility_name = content
	return node


# {
#   責務: [set_names: 見出しをホームのチーム名・引き分け・アウェイのチーム名にします]
#   処理: [1: 両端の見出しを名前へ置き換え、真ん中は引き分けのまま残す]
#   引数: [home: ホームのチーム名; away: アウェイのチーム名]
#   戻り値: [void]
# }
func set_names(home: String, away: String) -> void:
	_names[0].text = home.replace("_", " ")
	_names[2].text = away.replace("_", " ")
	for index: int in _names.size():
		_names[index].accessibility_name = _names[index].text


# {
#   責務: [show_forecast: 予想の百分率を表示します]
#   処理: [1: 三つの百分率を文字と読み上げ名へ写す; 2: 表示する]
#   引数: [percentages: ホーム勝ち・引き分け・アウェイ勝ちの整数百分率]
#   戻り値: [void]
# }
func show_forecast(percentages: Array[int]) -> void:
	for index: int in _values.size():
		var text: String = "%d%%" % percentages[index]
		_values[index].text = text
		_values[index].accessibility_name = "%s %s" % [HEADINGS[index], text]
	show()


# {
#   責務: [hide_forecast: 予想の表示を隠します]
#   処理: [1: 非表示にする]
#   引数: []
#   戻り値: [void]
# }
func hide_forecast() -> void:
	hide()
