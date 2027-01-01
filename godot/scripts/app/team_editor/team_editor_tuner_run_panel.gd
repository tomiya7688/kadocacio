# {
#   責務: [TeamEditorTunerRunPanel: 試合シミュレーションの設定（時間・終了・裏能力・評価）、相手の選択、開始と中止、進み具合、適用と取消しを右の欄に表示します]
#   フィールド: [tuner: チューナーの状態; time_edit: 時間上限の入力; end_button: 終了条件の切替; hidden_button: 裏能力の切替; eval_button: 評価方式の切替; opponents: 対戦相手の一覧; start_button: 開始・中止; progress: 進み具合の棒; status: 状態文; changed_label: 直近の変更数; apply_button: 最良案の適用; undo_button: 適用前に戻す]
#   補足: [計算は進めません。開始と中止は手順の担当に任せ、毎フレームの進みは親の画面が進めます]
# }
class_name TeamEditorTunerRunPanel
extends VBoxContainer

const DEFAULT_STATUS_PREFIX: String = "各分野の開始時平均を±%s以内に固定し、能力配分だけを試合で最適化します"

var tuner: TeamEditorTuner
var time_caption: Label
var time_edit: LineEdit
var end_button: Button
var hidden_button: Button
var eval_button: Button
var opponent_count: Label
var opponents: TeamEditorTunerOpponents
var exclusion_note: Label
var start_button: Button
var progress: ProgressBar
var status: Label
var activity: Label
var changed_label: Label
var apply_button: Button
var undo_button: Button


# {
#   責務: [_init: チューナーの状態を受け取り、右の欄の部品を組み立てます]
#   処理: [1: 見出しと時間・終了・裏能力・評価の行を作る; 2: 対戦相手の一覧と件数を作る; 3: 開始・進み具合・状態文・適用と取消しを並べる]
#   引数: [state: チューナーの状態]
#   戻り値: [void: 子部品を作ります]
# }
func _init(state: TeamEditorTuner = null) -> void:
	tuner = state
	custom_minimum_size.x = 360
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	add_child(TeamEditorTunerRunPanel._title("ヘッドレス試合シミュレーション", 16))
	var time_row: HBoxContainer = HBoxContainer.new()
	time_row.add_theme_constant_override("separation", 6)
	add_child(time_row)
	time_caption = TeamEditorWidgets.caption("時間上限（秒）")
	time_row.add_child(time_caption)
	time_edit = LineEdit.new()
	time_edit.accessibility_name = "時間上限（秒）"
	time_edit.custom_minimum_size.x = 84
	time_edit.max_length = 5
	time_edit.text_changed.connect(func(text: String) -> void: tuner.set_time_limit(text))
	time_row.add_child(time_edit)
	end_button = TeamEditorWidgets.button("", func() -> void: tuner.toggle_end_mode())
	end_button.custom_minimum_size.x = 150
	end_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	time_row.add_child(end_button)
	var option_row: HBoxContainer = HBoxContainer.new()
	option_row.add_theme_constant_override("separation", 6)
	add_child(option_row)
	hidden_button = TeamEditorWidgets.button("", func() -> void: tuner.toggle_hidden())
	hidden_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option_row.add_child(hidden_button)
	eval_button = TeamEditorWidgets.button("", func() -> void: tuner.toggle_evaluation())
	eval_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option_row.add_child(eval_button)
	var opponent_row: HBoxContainer = HBoxContainer.new()
	add_child(opponent_row)
	opponent_count = TeamEditorWidgets.caption("")
	opponent_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opponent_row.add_child(opponent_count)
	opponents = TeamEditorTunerOpponents.new(tuner)
	add_child(opponents)
	# 編集中のチームを相手から外す理由を、相手の一覧の下に出します。
	exclusion_note = UiLayout.label("編集中のチームは、自分との対戦を避けるため相手に含めません", 12)
	exclusion_note.clip_text = true
	exclusion_note.tooltip_text = exclusion_note.text
	add_child(exclusion_note)
	start_button = TeamEditorWidgets.button("", _on_start_pressed)
	start_button.custom_minimum_size.y = 44
	add_child(start_button)
	progress = ProgressBar.new()
	progress.min_value = 0.0
	progress.max_value = 100.0
	progress.show_percentage = false
	progress.custom_minimum_size.y = 14
	progress.accessibility_name = "進み具合"
	add_child(progress)
	status = UiLayout.label("", 13)
	status.max_lines_visible = 2
	status.accessibility_name = "状態"
	add_child(status)
	activity = UiLayout.label("", 13)
	activity.clip_text = true
	activity.accessibility_name = "評価の経過"
	add_child(activity)
	var result_row: HBoxContainer = HBoxContainer.new()
	result_row.add_theme_constant_override("separation", 6)
	add_child(result_row)
	changed_label = TeamEditorWidgets.caption("")
	changed_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	changed_label.clip_text = true
	changed_label.accessibility_name = "変更数"
	result_row.add_child(changed_label)
	apply_button = TeamEditorWidgets.button("最良案を適用", func() -> void: TeamEditorTunerFlow.apply_pending(tuner))
	apply_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	result_row.add_child(apply_button)
	undo_button = TeamEditorWidgets.button("適用前に戻す", func() -> void: TeamEditorTunerFlow.undo(tuner))
	undo_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	result_row.add_child(undo_button)


# {
#   責務: [_title: 欄の見出しを作ります]
#   処理: [1: 文字の大きさを決める; 2: 一行に折り返しなしで置く]
#   引数: [text: 見出しの文字; font_size: 文字の大きさ]
#   戻り値: [Label: 親に追加していない見出し]
# }
static func _title(text: String, font_size: int) -> Label:
	var label: Label = TeamEditorWidgets.caption(text)
	label.add_theme_font_size_override("font_size", font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.clip_text = true
	return label


# {
#   責務: [refresh: 設定・相手・ボタンを、チューナーの状態に合わせて書き直します]
#   処理: [1: 時間上限の文字を入れる（入力中は書き換えない）; 2: 終了・裏能力・評価の文字と無効化を合わせる; 3: 相手の一覧と件数を更新する; 4: 開始・中止と適用・取消しの状態を合わせる; 5: 進み具合と状態文を更新する]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func refresh() -> void:
	var busy: bool = tuner.is_busy()
	var config: Dictionary = tuner.settings()
	var convergence_only: bool = str(config.get("終了条件", "")) == "収束まで"
	var limit_text: String = str(config.get("時間上限秒", ""))
	if not time_edit.has_focus() and time_edit.text != limit_text:
		time_edit.text = limit_text
	time_edit.editable = not busy
	time_caption.text = "時間（不使用）" if convergence_only else "時間上限（秒）"
	end_button.text = "終了：収束まで" if convergence_only else "終了：時間上限"
	end_button.disabled = busy
	end_button.accessibility_name = end_button.text
	var hidden: bool = TeamEditorNumber.truthy(config.get("裏パラメータ自動調整", true))
	hidden_button.text = "裏能力 " + ("ON" if hidden else "OFF")
	hidden_button.disabled = busy
	hidden_button.accessibility_name = hidden_button.text
	var accuracy: bool = str(config.get("評価モード", "精度重視")) != "速度重視"
	var minutes: float = TeamEditorNumber.as_float(tuner.options.get("speed_evaluation_minutes", 5.0))
	eval_button.text = "精度重視" if accuracy else "速度%s分" % _number_text(minutes)
	eval_button.disabled = busy
	eval_button.accessibility_name = eval_button.text
	opponent_count.text = "対戦相手（複数選択） %dチーム" % tuner.selected.size()
	opponent_count.tooltip_text = "このファイルのチームは相手に含みません"
	opponents.refresh()
	start_button.text = "シミュレーションを中止" if busy else "チーム全体を試合でチューニング開始"
	start_button.accessibility_name = start_button.text
	apply_button.disabled = busy or tuner.pending_best.is_empty()
	undo_button.disabled = busy or not tuner.has_apply
	_refresh_changes()
	refresh_progress()


# {
#   責務: [refresh_progress: 計算中の進み具合と状態文を更新します（毎フレーム呼ばれます）]
#   処理: [1: 進み具合を0..100へ直して棒に入れる; 2: 探索があれば探索の状態文、無ければ既定の文を入れる]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func refresh_progress() -> void:
	progress.value = clampf(tuner.run.progress() * 100.0, 0.0, 100.0)
	var search: TeamTunerSession = tuner.run.tuner
	var text: String = search.status_text() if search != null else _default_status()
	if status.text != text:
		status.text = text
		status.tooltip_text = text
	# 評価中の試合数と経過秒を、秒が変わるたびに示します（1試合は数十秒かかるため、動いていることを見せます）。
	var working: String = tuner.run.activity_text()
	if activity.text != working:
		activity.text = working
		activity.tooltip_text = working


# {
#   責務: [_refresh_changes: 直近の変更数と案内の色を示します]
#   処理: [1: 変更数が無ければ「変更なし」; 2: 変更数があれば項目数を示す]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func _refresh_changes() -> void:
	changed_label.text = "直近の変更：%d項目" % tuner.changed_items if tuner.changed_items >= 0 else "直近の変更：なし"
	changed_label.tooltip_text = changed_label.text


# {
#   責務: [_on_start_pressed: 開始・中止の押下を手順の担当へ渡します]
#   処理: [1: 計算中なら中止を依頼する; 2: そうでなければ開始を依頼する]
#   引数: []
#   戻り値: [void: 状態はチューナーの案内で示します]
# }
func _on_start_pressed() -> void:
	if tuner.is_busy():
		TeamEditorTunerFlow.cancel(tuner)
	else:
		TeamEditorTunerFlow.start(tuner)


# {
#   責務: [_default_status: 探索が無い時の状態文を返します]
#   処理: [1: 分野の許容差を表記する; 2: 既定の文に入れる]
#   引数: []
#   戻り値: [String: 状態文]
# }
func _default_status() -> String:
	return DEFAULT_STATUS_PREFIX % _number_text(StatScale.mean_tolerance())


# {
#   責務: [_number_text: 数値を整数なら整数、そうでなければ小数の表記にします]
#   処理: [1: 整数ならそのまま; 2: 小数なら末尾の0を省く]
#   引数: [value: 数値]
#   戻り値: [String: 表記]
# }
static func _number_text(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	var text: String = "%.3f" % value
	while text.ends_with("0"):
		text = text.left(text.length() - 1)
	return text.trim_suffix(".")
