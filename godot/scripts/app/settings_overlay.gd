# {
#   責務: [GodotSettingsOverlay: 表示と希望値の設定欄を出し、オート進行中は停止の操作も出します]
#   フィールド: [preferences: 保存する設定; cpu・modes・dimensions・render_quality・fullscreen・gpu: 設定の部品（render_qualityは描画品質の選択欄）; close_button: 閉じる; auto_stop_button: オート進行の停止; status: 案内]
# }
class_name GodotSettingsOverlay
extends Control
## Native, keyboard/IME-capable settings controls. Simulation knobs are pending.

signal close_requested
signal display_changed
signal auto_stop_requested
signal skip_requested
signal abort_requested

var preferences: UiPreferences
var cpu: SpinBox
var modes: OptionButton
var dimensions: OptionButton
var render_quality: OptionButton
var fullscreen: CheckButton
var gpu: CheckButton
var close_button: Button
var auto_stop_button: Button
var skip_button: Button
var abort_button: Button
var status: Label


# {
#   責務: [_ready: 設定欄の部品を組み立てます]
#   処理: [1: 設定の部品と案内を並べます; 2: 隠したオート停止と閉じるボタンを置きます]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	var column: VBoxContainer = UiLayout.page(self, "設定 / Escで戻る")
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var form: VBoxContainer = VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 8)
	scroll.add_child(form)
	var contract: Dictionary = UiContract.values()
	form.add_child(UiLayout.label("CPU演算枠の上限（OS全体の使用率を制限する値ではありません）", 18))
	cpu = SpinBox.new()
	cpu.min_value = contract["cpu_min"] as float
	cpu.max_value = contract["cpu_max"] as float
	cpu.step = 1.0
	cpu.suffix = "%"
	cpu.value = preferences.cpu_limit
	cpu.value_changed.connect(_change_cpu)
	form.add_child(cpu)
	form.add_child(UiLayout.label("リーグ裏試合の計算モード", 18))
	modes = OptionButton.new()
	var definitions: Dictionary = contract["modes"] as Dictionary
	for key: String in definitions:
		var definition: Dictionary = definitions[key] as Dictionary
		modes.add_item(definition["label"] as String)
		var index: int = modes.item_count - 1
		modes.set_item_metadata(index, key)
		modes.set_item_tooltip(index, definition["description"] as String)
		if key == preferences.simulation_mode:
			modes.selected = index
	modes.item_selected.connect(_change_mode)
	form.add_child(modes)
	form.add_child(UiLayout.label("ウィンドウサイズ（16:9を維持）", 18))
	dimensions = OptionButton.new()
	for size: Array in contract["window_sizes"] as Array:
		dimensions.add_item("%d × %d" % [size[0] as int, size[1] as int])
	dimensions.selected = preferences.window_size_index
	dimensions.item_selected.connect(_change_dimensions)
	form.add_child(dimensions)
	form.add_child(UiLayout.label("描画品質（観戦画面の影とアンチエイリアス。弱いGPUでは軽量）", 18))
	render_quality = OptionButton.new()
	for index: int in MatchRenderQuality.VALUES.size():
		render_quality.add_item(MatchRenderQuality.LABELS[index])
		render_quality.set_item_tooltip(index, MatchRenderQuality.TOOLTIPS[index])
		if MatchRenderQuality.VALUES[index] == preferences.render_quality:
			render_quality.selected = index
	render_quality.item_selected.connect(_change_render_quality)
	form.add_child(render_quality)
	fullscreen = CheckButton.new()
	fullscreen.text = "全画面表示 / F11"
	fullscreen.button_pressed = preferences.fullscreen
	fullscreen.toggled.connect(_change_fullscreen)
	form.add_child(fullscreen)
	gpu = CheckButton.new()
	gpu.text = "GPU描画の希望設定を保存"
	gpu.button_pressed = preferences.gpu_rendering
	gpu.toggled.connect(_change_gpu)
	form.add_child(gpu)
	form.add_child(UiLayout.label("CPU上限は裏の試合の並列数と稼働割合に、計算モードは裏の試合と観戦のAI判断頻度に適用します（次に計算を始める時から反映）。\nGodotの画面描画はGPUを使用します。GPUによる試合演算は未実装です。", 16))
	status = UiLayout.label("Godot専用設定へ保存します。Python版の設定・チーム・セーブは変更しません。", 16)
	column.add_child(status)
	# 試合の観戦中だけ見せます（スキップと中断は、確認の欄へ進む前にここから行えます）。
	skip_button = UiLayout.button("試合をスキップ（結果まで早送り）")
	skip_button.visible = false
	skip_button.pressed.connect(skip_requested.emit)
	column.add_child(skip_button)
	abort_button = UiLayout.button("試合を中断（結果は記録しません）")
	abort_button.visible = false
	abort_button.pressed.connect(abort_requested.emit)
	column.add_child(abort_button)
	# リーグのオート進行中だけ見せます（観戦中もここから止められます）。
	auto_stop_button = UiLayout.button("オート進行を停止")
	auto_stop_button.visible = false
	auto_stop_button.pressed.connect(auto_stop_requested.emit)
	column.add_child(auto_stop_button)
	close_button = UiLayout.button("設定を保存して閉じる")
	close_button.pressed.connect(close_requested.emit)
	column.add_child(close_button)


func _change_cpu(value: float) -> void:
	preferences.cpu_limit = int(value)


func _change_mode(index: int) -> void:
	preferences.simulation_mode = modes.get_item_metadata(index) as String


func _change_dimensions(index: int) -> void:
	preferences.window_size_index = index
	display_changed.emit()


# {
#   責務: [_change_render_quality: 描画品質の選択を希望値へ写します]
#   処理: [1: 選んだ項目の保存値を設定へ入れます（画面への反映は設定を閉じた時に行います）]
#   引数: [index: 選んだ項目の番号]
#   戻り値: [void]
#   副作用: [設定の描画品質を書き換えます。保存は設定を閉じる時です]
# }
func _change_render_quality(index: int) -> void:
	preferences.render_quality = MatchRenderQuality.VALUES[index]


func _change_fullscreen(value: bool) -> void:
	preferences.fullscreen = value
	display_changed.emit()


func _change_gpu(value: bool) -> void:
	preferences.gpu_rendering = value


func sync_display() -> void:
	fullscreen.set_pressed_no_signal(preferences.fullscreen)
