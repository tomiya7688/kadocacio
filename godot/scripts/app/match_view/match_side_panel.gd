class_name MatchSidePanel
extends PanelContainer
# {
#   責務: [MatchSidePanel: 右端の観戦情報欄（統計・試合ログ・選手一覧の入口）を置きます]
#   フィールド: [stats: 統計の部品; log: 試合ログの部品; list_button: 選手一覧を開閉するボタン]
#   補足: [案内と操作帯を避けて右端に置きます。高さは中身に合わせ、空の板を残しません。試合の状態は読まず、親が渡した値だけを表示します]
# }

signal player_list_pressed

const MARGIN: int = 8
# 欄の内側の幅（幅240から左右の余白8pxを引いた値）。中身の部品はこの幅に揃えます。
const INNER_WIDTH: float = 224.0
# 板の下端から操作帯までの余白（px）。
const BAND_GAP: float = 8.0

var stats: MatchStatsBlock
var log: MatchLogBlock
var list_button: Button


# {
#   責務: [_ready: 欄の配置・余白と三つの部品を作ります]
#   処理: [1: 右端の上寄せの配置を決め、高さは中身に任せる; 2: 左右上下に余白を入れる; 3: 統計・ログ・入口ボタンを縦に並べる]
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
	list_button.custom_minimum_size = Vector2(INNER_WIDTH, 32)
	list_button.pressed.connect(player_list_pressed.emit)
	column.add_child(list_button)


# {
#   責務: [_process: 毎フレーム、試合ログの表示行数を操作帯の手前に収まる数へ合わせます]
#   処理: [1: 操作帯の上端を求める; 2: ログの上端からボタンの下の余白までを引いて、ログに使える高さを出す; 3: ログへ渡す]
#   引数: [_delta: 前フレームからの経過秒（使わない）]
#   戻り値: [void]
# }
func _process(_delta: float) -> void:
	_fit_log_to_band()


# {
#   責務: [_fit_log_to_band: 試合ログの古い行から隠し、板の下端が操作帯の手前に収まるようにします]
#   処理: [1: 親の観戦画面の操作帯の上端を求める; 2: ボタンの下の余白と板の下の余白を除いた高さを出す; 3: ログの高さの上限として渡す]
#   引数: []
#   戻り値: [void]
# }
func _fit_log_to_band() -> void:
	var hud: MatchHud = get_parent() as MatchHud
	if hud == null or hud.controls == null or log == null:
		return
	var below: float = list_button.get_combined_minimum_size().y + 10.0 + float(MARGIN)
	var max_height: float = hud.controls.global_position.y - BAND_GAP - log.global_position.y - below
	log.fit_to_height(max_height)
