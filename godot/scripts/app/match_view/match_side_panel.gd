class_name MatchSidePanel
extends PanelContainer
# {
#   責務: [MatchSidePanel: 右端の観戦情報欄（統計・試合ログ・選手一覧の入口）を置きます]
#   フィールド: [stats: 統計の部品; log: 試合ログの部品; list_button: 選手一覧を開閉するボタン]
#   補足: [案内と操作帯を避けて右端に置きます。高さは中身に合わせ、空の板を残しません。試合の状態は読まず、親が渡した値だけを表示します]
# }

signal player_list_pressed

const MARGIN: int = 8
const INNER_WIDTH: float = 224.0

var stats: MatchStatsBlock
var log: MatchLogBlock
var list_button: Button


# {
#   責務: [_ready: 欄の配置・余白と三つの部品を作ります]
#   処理: [1: 右端の上寄せの配置を決め、高さは中身に任せる; 2: 左右上下に余白を入れる; 3: 統計・ログ・入口ボタンを縦に並べ、幅を内側の幅に揃える]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -256.0
	offset_right = -16.0
	offset_top = 160.0
	# 下端を上端と同じにすると、Godotが中身の最小の高さまで自動で伸ばします。
	offset_bottom = 160.0
	var padding: MarginContainer = MarginContainer.new()
	for key: String in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		padding.add_theme_constant_override(key, MARGIN)
	padding.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(padding)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	padding.add_child(column)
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
	_narrow_to_inner_width(column)


# {
#   責務: [_narrow_to_inner_width: 中身の部品の最小幅を、欄の内側の幅を超えないよう縮めます]
#   処理: [1: 子孫の部品を順に調べる; 2: 最小幅が内側の幅を超える部品の最小幅だけを内側の幅に揃える]
#   引数: [node: 中身の根（余白の内側の縦の箱）]
#   戻り値: [void]
# }
func _narrow_to_inner_width(node: Node) -> void:
	for child: Node in node.find_children("*", "Control", true, false):
		var control: Control = child as Control
		if control.custom_minimum_size.x > INNER_WIDTH:
			control.custom_minimum_size.x = INNER_WIDTH
