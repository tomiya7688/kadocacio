# {
#   責務: [GodotLeagueStandingsPanel: 順位表（リーグと年の切替・入替戦の結果）を表示します]
#   フィールド: [league_select: リーグの選択; year_select: 年の選択; table: 順位表; events_label: 入替戦の結果; _session: 表示中のセッション; _year: 選んでいる年（0なら今年に追従）]
#   補足: [状態を書き換えないため、計算中も操作できます]
# }
class_name GodotLeagueStandingsPanel
extends VBoxContainer

const COLUMNS: PackedStringArray = ["順位", "チーム", "試", "勝", "分", "敗", "得", "失", "差", "勝点"]
const KEYS: PackedStringArray = ["played", "won", "drawn", "lost", "gf", "ga", "gd", "points"]

var league_select: OptionButton
var year_select: OptionButton
var table: Tree
var events_label: Label
var _session: LeagueProgressSession
var _year: int = 0


# {
#   責務: [_ready: 選択と表の部品を作ります]
#   処理: [1: リーグと年の選択を作ります; 2: 表・入替戦の結果・順位の決め方を置きます]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	add_theme_constant_override("separation", 8)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	add_child(row)
	league_select = OptionButton.new()
	league_select.accessibility_name = "順位表のリーグ"
	league_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	league_select.fit_to_longest_item = false
	row.add_child(league_select)
	year_select = OptionButton.new()
	year_select.accessibility_name = "順位表の年度"
	year_select.custom_minimum_size.x = 200
	row.add_child(year_select)
	table = Tree.new()
	table.accessibility_name = "順位表"
	table.columns = COLUMNS.size()
	table.hide_root = true
	table.column_titles_visible = true
	table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for index: int in COLUMNS.size():
		table.set_column_title(index, COLUMNS[index])
		table.set_column_expand(index, index == 1)
		table.set_column_clip_content(index, true)
		table.set_column_custom_minimum_width(index, 160 if index == 1 else 52)
	add_child(table)
	events_label = UiLayout.label("", 16)
	add_child(events_label)
	add_child(UiLayout.label("順位：勝点 → 得失点差 → 総得点 → 勝利数", 14))
	league_select.item_selected.connect(_on_league_selected)
	year_select.item_selected.connect(_on_year_selected)


# {
#   責務: [show_session: セッションの状態で選択肢と表を読み直します]
#   処理: [1: 選んでいたリーグと年を保って選択肢を作り直します; 2: 表と入替戦の結果を更新します]
#   引数: [session: 表示するセッション]
#   戻り値: [void]
# }
func show_session(session: LeagueProgressSession) -> void:
	_session = session
	var previous: String = selected_league()
	league_select.clear()
	for name: String in session.state.league_names():
		league_select.add_item(name)
		if name == previous:
			league_select.select(league_select.item_count - 1)
	year_select.clear()
	for year: int in LeagueSeasonHistory.available_years(session.state):
		year_select.add_item("year%d %s" % [year, "途中成績" if year == session.state.year else "最終成績"], year)
		if year == _year:
			year_select.select(year_select.item_count - 1)
	_fill()


# {
#   責務: [selected_league: 選んでいるリーグ名を返します]
#   処理: [1: 選択が無ければ空にします]
#   引数: []
#   戻り値: [String: リーグ名]
# }
func selected_league() -> String:
	return "" if league_select.selected < 0 else league_select.get_item_text(league_select.selected)


# {
#   責務: [_fill: 選んだリーグと年の順位表を表にします]
#   処理: [1: 順位行を並べます; 2: そのリーグの入替戦の昇格・降格を文にします]
#   引数: []
#   戻り値: [void]
# }
func _fill() -> void:
	table.clear()
	events_label.text = ""
	if _session == null or year_select.selected < 0 or league_select.selected < 0:
		return
	var league: String = selected_league()
	var year: int = year_select.get_item_id(year_select.selected)
	var root: TreeItem = table.create_item()
	var rank: int = 0
	for row: Variant in LeagueSeasonHistory.standings_for_year(_session.state, league, year):
		rank += 1
		var entry: Dictionary = row as Dictionary
		var item: TreeItem = table.create_item(root)
		item.set_text(0, str(rank))
		item.set_text(1, str(entry.get("name", "")))
		item.set_tooltip_text(1, str(entry.get("name", "")))
		for index: int in KEYS.size():
			item.set_text(index + 2, str(int(JsonValue.number(entry.get(KEYS[index], 0), 0.0))))
	var moves: PackedStringArray = []
	var has_events: bool = false
	for value: Variant in LeagueSeasonHistory.promotion_events_for_year(_session.state, year):
		var event: Dictionary = value as Dictionary
		if event.get("upper_league") != league and event.get("lower_league") != league:
			continue
		has_events = true
		if event.get("promoted", false) == true and moves.size() < 2:
			moves.append("↑%s / ↓%s" % [str(event.get("lower_team_name", "")), str(event.get("upper_team_name", ""))])
	if has_events:
		events_label.text = "入れ替え戦結果：" + ("　".join(moves) if not moves.is_empty() else "入れ替えなし")


# {
#   責務: [_on_league_selected: リーグの切替を表へ反映します]
#   処理: [1: 表を作り直します]
#   引数: [_index: 選んだ行（使いません）]
#   戻り値: [void]
# }
func _on_league_selected(_index: int) -> void:
	_fill()


# {
#   責務: [_on_year_selected: 年の切替を覚えて表へ反映します]
#   処理: [1: 今年を選んだ時は今年に追従し、過去の年はその年を覚えます; 2: 表を作り直します]
#   引数: [index: 選んだ行]
#   戻り値: [void]
# }
func _on_year_selected(index: int) -> void:
	var year: int = year_select.get_item_id(index)
	_year = 0 if year == _session.state.year else year
	_fill()
