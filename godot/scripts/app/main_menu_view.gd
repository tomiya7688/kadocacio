# {
#   責務: [GodotMainMenuView: 起動直後のメニューを表示し、4つの移行先の画面への遷移と設定・終了の意図を通知します。画面の切り替えは行いません]
#   フィールド: [route_buttons: 移行先のボタン（順に並びます）; settings_button: 設定のボタン; exit_button: 終了のボタン]
#   補足: [route_requested・settings_requested・exit_requestedの通知で意図だけを伝えます]
# }
class_name GodotMainMenuView
extends Control
## Four migration entry routes; exposes intent signals only.

signal route_requested(route: String)
signal settings_requested
signal exit_requested

var route_buttons: Array[Button] = []
var settings_button: Button
var exit_button: Button


# {
#   責務: [_ready: メニューの見出しと、移行先のボタンを組み立てます]
#   処理: [1: 見出しと注記を置きます; 2: 移行先ごとのボタンを2列に並べ、押下で route_requested を通知するようにします; 3: 配列 route_buttons に記録します]
#   引数: []
#   戻り値: [void: 子ノードを作ります]
# }
func _ready() -> void:
	var column: VBoxContainer = UiLayout.page(self, "カドカルチョ")
	column.add_child(UiLayout.label("GODOT EDITION  /  開発プレビュー", 16))
	column.add_child(UiLayout.label("チームデータと画面を段階移行中です。通常プレイは run_game.bat。", 18))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 16)
	column.add_child(grid)
	for entry: Array in [["league_start", "リーグ戦を開始", "セーブの新規開始・再開・削除 / 進行画面は移行待ち"], ["league_editor", "リーグ戦エディタ", "リーグ・大会・チーム配置・日程のテンプレート編集"], ["team_editor", "チームエディタ", "チームの作成・編集・保存"], ["match_test", "試合テスト", "チーム・会場を選んで3D観戦"]]:
		var control: Button = UiLayout.button((entry[1] as String) + "\n" + (entry[2] as String))
		control.custom_minimum_size.x = 400
		control.size_flags_vertical = Control.SIZE_EXPAND_FILL
		control.pressed.connect(route_requested.emit.bind(entry[0] as String))
		grid.add_child(control)
		route_buttons.append(control)
	var footer: HBoxContainer = HBoxContainer.new()
	column.add_child(footer)
	settings_button = UiLayout.button("設定  /  Esc")
	settings_button.pressed.connect(settings_requested.emit)
	footer.add_child(settings_button)
	exit_button = UiLayout.button("閉じる")
	exit_button.pressed.connect(exit_requested.emit)
	footer.add_child(exit_button)
