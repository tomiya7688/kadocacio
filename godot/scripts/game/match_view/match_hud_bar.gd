# {
#   責務: [MatchHudBar: キャンペーンの観戦の上部の帯。局面の名前・得点・監督の命令の3つのボタン（局面で使えるものだけ押せる）を出します]
#   フィールド: [command_pressed: 監督の命令のボタンが押された時に種類（LINEUP・TACTIC・SUBSTITUTION）を渡す信号; _phase_label: 局面の名前; _score_label: 得点と分; _buttons: 命令の種類からボタン; _note: 選手は直接操作しないことの案内]
#   補足: [ボタンの可否は MatchViewPolicy の表に従います。押せても受付の可否は ManagerCommandGate が決めます]
# }
class_name MatchHudBar
extends HBoxContainer

signal command_pressed(kind: String)
# 窓（ハーフタイム・中断）で止まっている時に「続ける」が押された時に出す信号です。
signal continue_pressed
# 「次の中断で待つ」の切り替えが押された時に、選んだ状態（真偽）を出す信号です。
signal wait_next_stoppage_toggled(on: bool)

const PHASE_LABELS: Dictionary = {
	"PRE_MATCH": "試合前", "PLAYING": "試合中（交代を予約）", "STOPPAGE": "中断（交代のみ）",
	"HALF_TIME": "ハーフタイム", "FULL_TIME": "試合終了",
}
const COMMAND_LABELS: Dictionary = {"LINEUP": "メンバー", "TACTIC": "戦術", "SUBSTITUTION": "交代"}

var _phase_label: Label = null
var _score_label: Label = null
var _note: Label = null
var _buttons: Dictionary = {}
var _continue: Button = null
var _wait_toggle: Button = null


# {
#   責務: [_ready: 帯の部品（局面・得点・命令のボタン・案内）を作ります]
#   処理: [1: 局面と得点の文字を作る; 2: 命令のボタンを種類ごとに作って信号をつなぐ; 3: 案内の文字を作る]
#   引数: []
#   戻り値: [void: 子の部品を作ります]
# }
func _ready() -> void:
	add_theme_constant_override("separation", 12)
	alignment = BoxContainer.ALIGNMENT_BEGIN
	_phase_label = UiLayout.label("試合前", 20)
	_phase_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_phase_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	add_child(_phase_label)
	_score_label = UiLayout.label("0 - 0", 20)
	_score_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_score_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	add_child(_score_label)
	for kind: String in MatchViewPolicy.MANAGER_ACTIONS:
		var button: Button = UiLayout.button(COMMAND_LABELS[kind] as String)
		button.custom_minimum_size = Vector2(120, 40)
		button.size_flags_horizontal = Control.SIZE_SHRINK_END
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.pressed.connect(_on_pressed.bind(kind))
		add_child(button)
		_buttons[kind] = button
	# 窓で止まっている時だけ出る「続ける」です（既定は隠す）。
	_continue = UiLayout.button("続ける")
	_continue.custom_minimum_size = Vector2(120, 40)
	_continue.visible = false
	_continue.pressed.connect(continue_pressed.emit)
	add_child(_continue)
	# 次の中断で1回止めて待つかを切り替えるボタンです（押すと選択が変わり、止まる時は「続ける」で進めます）。
	_wait_toggle = UiLayout.button("次の中断で待つ")
	_wait_toggle.toggle_mode = true
	_wait_toggle.custom_minimum_size = Vector2(150, 40)
	_wait_toggle.toggled.connect(wait_next_stoppage_toggled.emit)
	add_child(_wait_toggle)
	_note = UiLayout.label("選手は直接動かせません。監督の命令だけ使えます。", 16)
	_note.autowrap_mode = TextServer.AUTOWRAP_OFF
	add_child(_note)
	set_phase(MatchViewPolicy.PRE_MATCH)


# {
#   責務: [set_phase: 局面の名前と、押せる命令を切り替えます]
#   処理: [1: 局面の名前を表示する; 2: 命令ごとに押せるかを表の許可で決める]
#   引数: [phase: 局面（MatchViewPolicy の定数）]
#   戻り値: [void: 表示を更新します]
#   副作用: [ボタンの押下可否と表示の文字を変えます]
# }
func set_phase(phase: String) -> void:
	if _phase_label != null:
		_phase_label.text = str(PHASE_LABELS.get(phase, phase))
	var blocked: PackedStringArray = PackedStringArray()
	for kind: String in _buttons.keys():
		var allowed: bool = MatchViewPolicy.manager_allowed(phase, kind)
		(_buttons[kind] as Button).disabled = not allowed
		(_buttons[kind] as Button).tooltip_text = "" if allowed else _reason_text(phase)
		if not allowed:
			blocked.append(COMMAND_LABELS[kind] as String)
	if _note != null:
		# 押せない命令がある時は、その理由を案内の文に並べます（帯を一段に保つため）。
		_note.text = "選手は直接動かせません。" if blocked.is_empty() else "%sは使えません（%s）" % ["・".join(blocked), _reason_text(phase)]


# {
#   責務: [_reason_text: 局面ごとに、監督の命令が使えない理由を短い日本語で返します]
#   処理: [1: 試合中は交代と戦術を止められないことを返す; 2: 試合前・ハーフタイム・中断・終了の理由を返す]
#   引数: [phase: 局面]
#   戻り値: [String: 理由の文]
# }
func _reason_text(phase: String) -> String:
	if phase == MatchViewPolicy.PLAYING:
		return "試合中は交代の予約のみ"
	if phase == MatchViewPolicy.FULL_TIME:
		return "試合は終了しました"
	return "この局面では使えません"


# {
#   責務: [set_score: 得点と分を表示します]
#   処理: [1: 得点と分の文字を作る]
#   引数: [home: ホームの得点; away: アウェイの得点; minute: 試合時計の分（0から90）]
#   戻り値: [void: 表示を更新します]
# }
func set_score(home: int, away: int, minute: int) -> void:
	if _score_label != null:
		_score_label.text = "%d - %d　%d分" % [home, away, minute]


# {
#   責務: [button_for: 命令の種類のボタンを返します（検査と差し替えに使います）]
#   処理: [1: 辞書から返す]
#   引数: [kind: 命令の種類]
#   戻り値: [Button: ボタン（無ければ null）]
# }
func button_for(kind: String) -> Button:
	return _buttons.get(kind, null) as Button


# {
#   責務: [_on_pressed: 命令のボタンが押されたことを、種類を添えて伝えます]
#   処理: [1: 信号を出す]
#   引数: [kind: 押された命令の種類]
#   戻り値: [void: 信号を出します]
# }
func _on_pressed(kind: String) -> void:
	command_pressed.emit(kind)


# {
#   責務: [set_score_shown: 得点と時計の表示を出すかを切り替えます（既存の観戦の上部の得点帯と二重に出さないため）]
#   処理: [1: 得点ラベルが無ければ何もしない; 2: 得点ラベルの表示の有無を変える]
#   引数: [shown: true なら得点と分を出す、false なら隠す（既存の得点帯に任せる）]
#   戻り値: [void: 表示を更新します]
#   副作用: [得点ラベルの表示が変わります（試合の状態は変えません）]
# }
func set_score_shown(shown: bool) -> void:
	if _score_label != null:
		_score_label.visible = shown


# {
#   責務: [set_window_held: 監督の窓で試合が止まっているかを表示し、「続ける」ボタンの出し分けをします]
#   処理: [1: 続けるボタンが無ければ何もしない; 2: 止まっている時だけボタンを出す]
#   引数: [held: 窓で止まっているか]
#   戻り値: [void: 表示を更新します]
#   副作用: [続けるボタンの表示が変わります（試合は変えません）]
# }
func set_window_held(held: bool) -> void:
	if _continue != null:
		_continue.visible = held


# {
#   責務: [set_wait_selected: 「次の中断で待つ」の表示を今の選択に合わせます（押した時の信号とは別に、試合側の状態を映します）]
#   処理: [1: ボタンが無ければ何もしない; 2: 押下の状態を選択に合わせる（信号は出さない）]
#   引数: [on: 次の中断で待つ選択が有効か]
#   戻り値: [void: 表示を更新します]
#   副作用: [ボタンの押下の状態だけを変えます（信号は出しません）]
# }
func set_wait_selected(on: bool) -> void:
	if _wait_toggle != null:
		_wait_toggle.set_pressed_no_signal(on)
