# {
#   責務: [GodotLeagueSchedulePanel: 次の試合日の日程と、直近の同日結果を表示します]
#   フィールド: [next_label: 次の試合日の見出し; fixture_list: 次の試合日の日程; result_label: 結果の見出し; result_list: 直近の結果]
# }
class_name GodotLeagueSchedulePanel
extends VBoxContainer

var next_label: Label
var fixture_list: ItemList
var result_label: Label
var result_list: ItemList


# {
#   責務: [_ready: 見出しと一覧を作ります]
#   処理: [1: 日程と結果の見出し・一覧を縦に並べます]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	add_theme_constant_override("separation", 8)
	next_label = UiLayout.label("", 18)
	add_child(next_label)
	fixture_list = _list("次の試合日の日程")
	result_label = UiLayout.label("", 18)
	add_child(result_label)
	result_list = _list("直近の同日結果")


# {
#   責務: [show_session: 日程と直近の結果を読み直します]
#   処理: [1: 次の試合日の試合を並べます; 2: 直近の結果をPKつきで並べます（無ければ案内）]
#   引数: [session: 表示するセッション]
#   戻り値: [void]
# }
func show_session(session: LeagueProgressSession) -> void:
	var day: Variant = session.next_day()
	var fixtures: Array = session.next_fixtures()
	next_label.text = "今季の日程は終了しました" if day == null else "次の試合日　%d日目（全%d試合）" % [day, fixtures.size()]
	fixture_list.clear()
	for fixture: Dictionary in fixtures:
		var label: String = str(fixture.get("competition_label", ""))
		if label.is_empty():
			label = "%s 第%d節" % [str(fixture.get("league", "")), int(JsonValue.number(fixture.get("round", 0), 0.0))]
		_add(fixture_list, "%s　%s vs %s" % [label, str(fixture.get("home_name", "")), str(fixture.get("away_name", ""))])
	result_label.text = "直近の同日結果　year%d %d日目" % [session.state.year, session.state.day]
	result_list.clear()
	for value: Variant in session.state.last_results:
		_add(result_list, result_text(value as Dictionary))
	if session.state.last_results.is_empty():
		_add(result_list, "この日の結果はまだありません")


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
