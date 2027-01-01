# {
#   責務: [GodotLeagueSchedulePanel: 次の試合日の日程と観戦予約の操作、直近の同日結果を表示します]
#   フィールド: [next_label: 次の試合日の見出し; fixture_list: 次の試合日の日程; reserve_button: 選んだ試合の観戦予約と解除; result_label: 結果の見出し; result_list: 直近の結果; _fixture_ids: 一覧の行に対応する試合ID; _selected_id: 選んでいる試合ID（読み直しても保ちます）; _reserved_id: 予約中の試合ID; _busy: 裏の計算中かオート中か]
# }
class_name GodotLeagueSchedulePanel
extends VBoxContainer

signal reserve_requested(fixture_id: String)

const RESERVED_MARK: String = "【観戦予約】"

var next_label: Label
var fixture_list: ItemList
var reserve_button: Button
var _fixture_ids: PackedStringArray = []
var _selected_id: String = ""
var _reserved_id: String = ""
var _busy: bool = false
var result_label: Label
var result_list: ItemList


# {
#   責務: [_ready: 見出しと一覧を作ります]
#   処理: [1: 日程・予約ボタン・結果の見出しと一覧を縦に並べ、選択の通知をつなぎます]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	add_theme_constant_override("separation", 8)
	next_label = UiLayout.label("", 18)
	add_child(next_label)
	fixture_list = _list("次の試合日の日程")
	fixture_list.item_selected.connect(_on_fixture_selected)
	reserve_button = UiLayout.button("観戦予約")
	reserve_button.custom_minimum_size.y = 40
	add_child(reserve_button)
	reserve_button.pressed.connect(_on_reserve_pressed)
	result_label = UiLayout.label("", 18)
	add_child(result_label)
	result_list = _list("直近の同日結果")


# {
#   責務: [show_session: 日程と直近の結果を読み直します]
#   処理: [1: 次の試合日の試合を予約の印つきで並べ、選択を戻します; 2: 直近の結果をPKつきで並べます（無ければ案内）]
#   引数: [session: 表示するセッション]
#   戻り値: [void]
# }
func show_session(session: LeagueProgressSession) -> void:
	var day: Variant = session.next_day()
	var fixtures: Array = session.next_fixtures()
	next_label.text = "今季の日程は終了しました" if day == null else "次の試合日　%d日目（全%d試合）" % [day, fixtures.size()]
	fixture_list.clear()
	_fixture_ids = PackedStringArray()
	_reserved_id = session.state.watch_fixture_id
	_busy = session.is_busy() or session.auto_running
	for fixture: Dictionary in fixtures:
		var label: String = str(fixture.get("competition_label", ""))
		if label.is_empty():
			label = "%s 第%d節" % [str(fixture.get("league", "")), int(JsonValue.number(fixture.get("round", 0), 0.0))]
		var fixture_id: String = str(fixture.get("id", ""))
		var mark: String = RESERVED_MARK if fixture_id == _reserved_id else ""
		_fixture_ids.append(fixture_id)
		_add(fixture_list, "%s%s　%s vs %s" % [mark, label, str(fixture.get("home_name", "")), str(fixture.get("away_name", ""))])
	var selected: int = _fixture_ids.find(_selected_id)
	if selected >= 0:
		fixture_list.select(selected)
	else:
		_selected_id = ""
	_update_reserve_button()
	result_label.text = "直近の同日結果　year%d %d日目" % [session.state.year, session.state.day]
	result_list.clear()
	for value: Variant in session.state.last_results:
		_add(result_list, result_text(value as Dictionary))
	if session.state.last_results.is_empty():
		_add(result_list, "この日の結果はまだありません")


# {
#   責務: [_update_reserve_button: 予約ボタンの文言と有効無効を、選択に合わせます]
#   処理: [1: 予約中の試合を選んでいれば解除の文言にします; 2: 未選択・計算中・オート中は無効にします]
#   引数: []
#   戻り値: [void]
# }
func _update_reserve_button() -> void:
	var reserved: bool = not _selected_id.is_empty() and _selected_id == _reserved_id
	reserve_button.text = "観戦予約を解除" if reserved else "観戦予約"
	reserve_button.accessibility_name = "選んだ試合の観戦予約を解除" if reserved else "選んだ試合を観戦予約"
	reserve_button.disabled = _busy or _selected_id.is_empty()


# {
#   責務: [_on_fixture_selected: 選んだ試合を覚えます]
#   処理: [1: 行の試合IDを控えて予約ボタンを合わせます]
#   引数: [index: 行番号]
#   戻り値: [void]
# }
func _on_fixture_selected(index: int) -> void:
	_selected_id = _fixture_ids[index]
	_update_reserve_button()


# {
#   責務: [_on_reserve_pressed: 選んだ試合の予約の切替を画面へ依頼します]
#   処理: [1: 選択があれば通知します]
#   引数: []
#   戻り値: [void]
# }
func _on_reserve_pressed() -> void:
	if not _selected_id.is_empty():
		reserve_requested.emit(_selected_id)


# {
#   責務: [result_text: 1試合の結果の行を作ります]
#   処理: [1: 大会名・対戦・得点を並べ、PKがあれば添えます]
#   引数: [result: 結果の辞書]
#   戻り値: [String: 一行の文字]
# }
static func result_text(result: Dictionary) -> String:
	var score: String = "%d - %d" % [int(JsonValue.number(result.get("home_score", 0), 0.0)), int(JsonValue.number(result.get("away_score", 0), 0.0))]
	if result.get("home_penalties") != null:
		score += " (PK %d-%d)" % [int(JsonValue.number(result.get("home_penalties"), 0.0)), int(JsonValue.number(result.get("away_penalties", 0), 0.0))]
	var competition: String = str(result.get("tournament", ""))
	if competition.is_empty():
		competition = str(result.get("league", ""))
	var watched: String = "● " if result.get("watched", false) == true else ""
	return "%s%s　%s %s %s" % [watched, competition, str(result.get("home_name", "")), score, str(result.get("away_name", ""))]


# {
#   責務: [_list: 縦に伸びる一覧を作って置きます]
#   処理: [1: 一覧に読み上げ名を付けて追加します]
#   引数: [spoken: 読み上げ名]
#   戻り値: [ItemList: 一覧]
# }
func _list(spoken: String) -> ItemList:
	var list: ItemList = ItemList.new()
	list.accessibility_name = spoken
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.custom_minimum_size.y = 80
	add_child(list)
	return list


# {
#   責務: [_add: 一覧に、全文をツールチップで読める行を足します]
#   処理: [1: 行を追加してツールチップを付けます]
#   引数: [list: 一覧; text: 行の文字]
#   戻り値: [void]
# }
func _add(list: ItemList, text: String) -> void:
	var index: int = list.add_item(text)
	list.set_item_tooltip(index, text)
