# {
#   責務: [TeamEditorTunerOpponents: 対戦相手の候補を複数選択の一覧にし、重み・分類・重点か予備かを各行に添えて表示します]
#   フィールド: [tuner: チューナーの状態; rows: 相手のIDから選択欄の部品; list: 行を並べる箱]
#   補足: [一覧は候補の順のままです。探索が始まった後は、探索の重みと対象の集合を読むだけで、変えません]
# }
class_name TeamEditorTunerOpponents
extends ScrollContainer

const ROW_HEIGHT: float = 34.0
const VISIBLE_ROWS: int = 3

var tuner: TeamEditorTuner
var rows: Dictionary = {}
var list: VBoxContainer
var _keys: PackedStringArray = PackedStringArray()


# {
#   責務: [_init: チューナーの状態を受け取り、一覧の箱を作ります]
#   処理: [1: 縦だけ動く枠を作る; 2: 行を並べる箱を入れる; 3: 高さを既定の行数に合わせ、余りの高さは取らない]
#   引数: [state: チューナーの状態]
#   戻り値: [void: 子部品を作ります]
# }
func _init(state: TeamEditorTuner = null) -> void:
	tuner = state
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# 高さは既定の行数で止め、右の欄の縦の余りを吸わせません（余りは欄の上の部品を画面の外へ押し出すため）。
	custom_minimum_size.y = ROW_HEIGHT * VISIBLE_ROWS
	list = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	add_child(list)


# {
#   責務: [refresh: 候補の行を作り直し、選択の状態と探索での重みを表示します]
#   処理: [1: 候補が変わった行だけ作る; 2: 選ばれた行の文字に重み・分類・重点か予備かを添える; 3: 計算中は行を押せなくする]
#   引数: []
#   戻り値: [void: 表示を更新します]
# }
func refresh() -> void:
	var keys: PackedStringArray = PackedStringArray()
	for choice: Variant in tuner.choices:
		keys.append(str((choice as Dictionary).get("id", "")))
	if keys != _keys:
		_rebuild(keys)
	var search: TeamTunerSession = tuner.run.tuner
	var busy: bool = tuner.is_busy()
	for choice: Variant in tuner.choices:
		var definition: Dictionary = choice as Dictionary
		var choice_id: String = str(definition.get("id", ""))
		var row: CheckBox = rows[choice_id] as CheckBox
		var chosen: bool = tuner.selected.has(choice_id)
		if row.button_pressed != chosen:
			row.set_pressed_no_signal(chosen)
		var label: String = str(definition.get("name", "TEAM"))
		if chosen and search != null:
			label += _search_suffix(search, choice_id)
		row.text = label
		row.tooltip_text = label
		# 計算中は選択を変えても探索に効かないため、押せないようにします。
		row.disabled = busy


# {
#   責務: [_rebuild: 候補の並びが変わった時に、行を作り直します]
#   処理: [1: 既存の行を外す; 2: 候補の順に行を作る; 3: 押された時の処理をつなぐ]
#   引数: [keys: 候補のIDの並び]
#   戻り値: [void: 行を作り直します]
# }
func _rebuild(keys: PackedStringArray) -> void:
	for child: Node in list.get_children():
		list.remove_child(child)
		child.queue_free()
	rows.clear()
	_keys = keys
	for choice: Variant in tuner.choices:
		var choice_id: String = str((choice as Dictionary).get("id", ""))
		var row: CheckBox = CheckBox.new()
		row.accessibility_name = "対戦相手 " + str((choice as Dictionary).get("name", "TEAM"))
		row.clip_text = true
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.custom_minimum_size.y = ROW_HEIGHT
		row.toggled.connect(func(_on: bool) -> void: tuner.toggle_opponent(choice_id))
		list.add_child(row)
		rows[choice_id] = row
	if tuner.choices.is_empty():
		var empty: Label = Label.new()
		empty.text = "対戦できる別のチームがありません"
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(empty)


# {
#   責務: [_search_suffix: 選ばれた相手に付ける重み・分類・重点か予備かの文字を返します]
#   処理: [1: 重みが決まっていなければ偵察中か空を返す; 2: 全評価（精度重視）か重点・予備の区分を添える]
#   引数: [search: 探索の状態; choice_id: 相手のID]
#   戻り値: [String: 行に添える文字（空なら何もしない）]
# }
func _search_suffix(search: TeamTunerSession, choice_id: String) -> String:
	if not search.opponent_weights_ready:
		return "　偵察中" if not search.finished else ""
	var weight: float = TeamTunerField.number(search.opponent_weights.get(choice_id, 1.0), 1.0)
	var match_class: String = str(search.opponent_classes.get(choice_id, "偵察前"))
	var active_label: String = "全評価"
	if search.evaluation_mode != "accuracy":
		active_label = "重点" if search.active_opponent_keys.has(choice_id) else "予備"
	return "　×%.2f %s [%s]" % [weight, match_class, active_label]
