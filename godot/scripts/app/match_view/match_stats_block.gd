class_name MatchStatsBlock
extends VBoxContainer
# {
#   責務: [MatchStatsBlock: 両チームのシュート数と支配率を、右側の欄に表示します]
#   フィールド: [_shots: シュート数の表示; _bar: 支配率の帯; _percent: 支配率の文字]
#   補足: [値は親から受け取った数だけを表示します。支配率の丸めはMatchPredictionRulesと同じ偶数丸めです]
# }

var _shots: Label
var _bar: ProgressBar
var _percent: Label


# {
#   責務: [_ready: 見出し・シュート・支配率の部品を作ります]
#   処理: [1: 見出しを作る; 2: シュート数の行を作る; 3: 支配率の帯と文字を作る]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 4)
	add_child(_text("試合統計", 15, "試合統計"))
	_shots = _text("シュート -", 13, "シュート数")
	add_child(_shots)
	_bar = ProgressBar.new()
	_bar.min_value = 0.0
	_bar.max_value = 100.0
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(MatchSidePanel.INNER_WIDTH, 10)
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.accessibility_name = "支配率の帯"
	add_child(_bar)
	_percent = _text("支配率 -", 13, "支配率")
	add_child(_percent)


# {
#   責務: [show_frame: シュート数と支配率を表示へ反映します]
#   処理: [1: 支配時間の合計が0なら50%とする; 2: 偶数丸めの百分率で帯と文字を書き換える]
#   引数: [frame: 読み取り値の試合の状態]
#   戻り値: [void]
# }
func show_frame(frame: MatchFrame) -> void:
	var shots_text: String = "シュート %d - %d" % [frame.home_shots, frame.away_shots]
	_announce(_shots, shots_text, shots_text)
	var home_percent: int = MatchPredictionRules.possession_percent(frame.home_possession, frame.away_possession)
	_bar.value = float(home_percent)
	var percent_text: String = "支配率 ホーム %d%% / アウェイ %d%%" % [home_percent, 100 - home_percent]
	_announce(_percent, percent_text, percent_text)


# {
#   責務: [_text: 小さな文字の表示を作ります]
#   処理: [1: 文字と大きさと読み上げ名を設定し、マウスを通す]
#   引数: [content: 文字; size_px: 大きさ; label_name: 読み上げ名]
#   戻り値: [Label: 新しい表示]
# }
func _text(content: String, size_px: int, label_name: String) -> Label:
	var node: Label = Label.new()
	node.text = content
	node.accessibility_name = label_name
	node.add_theme_font_size_override("font_size", size_px)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.clip_text = true
	node.custom_minimum_size = Vector2(MatchSidePanel.INNER_WIDTH, 0)
	return node


# {
#   責務: [_announce: 文字が変わった時だけ表示と読み上げ名を更新します]
#   処理: [1: 差があれば両方を書き換える]
#   引数: [node: 対象; content: 表示する文; spoken: 読み上げ名]
#   戻り値: [void]
# }
func _announce(node: Label, content: String, spoken: String) -> void:
	if node.text != content:
		node.text = content
		node.accessibility_name = spoken
