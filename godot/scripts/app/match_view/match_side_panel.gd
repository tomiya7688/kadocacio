class_name MatchSidePanel
extends PanelContainer
# {
#   責務: [MatchSidePanel: 右端の観戦情報欄（統計・試合ログ・選手一覧の入口）を置きます]
#   フィールド: [stats: 統計の部品; log: 試合ログの部品; list_button: 選手一覧を開閉するボタン]
#   補足: [案内と操作帯を避けて右端に置きます。試合の状態は読まず、親が渡した値だけを表示します]
# }

signal player_list_pressed

var stats: MatchStatsBlock
var log: MatchLogBlock
var list_button: Button


# {
#   責務: [_ready: 欄の配置と三つの部品を作ります]
#   処理: [1: 右端の配置を決める; 2: 統計・ログ・入口ボタンを縦に並べる]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	offset_left = -256.0
	offset_right = -16.0
	offset_top = 160.0
	offset_bottom = -84.0
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	stats = MatchStatsBlock.new()
	column.add_child(stats)
	log = MatchLogBlock.new()
	column.add_child(log)
	list_button = Button.new()
	list_button.text = "選手一覧 (L)"
	list_button.accessibility_name = "選手一覧を開く（キー L）"
	list_button.custom_minimum_size = Vector2(232, 32)
	list_button.pressed.connect(player_list_pressed.emit)
	column.add_child(list_button)
