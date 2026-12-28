# {
#   責務: [GodotLeagueTeamHistoryPanel: チーム別の戦績（年度とチームの選択、年度の順位、試合結果の一覧）を表示します]
#   フィールド: [year_select: 戦績の年度の選択; team_select: 戦績のチームの選択（一覧から選びます）; team_label: 選んでいるチームの位置; previous_button: 前のチーム; next_button: 次のチーム; rank_note: 順位の空の時の文; ranks: 年度の順位の表; results_label: 試合結果の件数と空の時の文; results: 試合結果の表; show_count: show_sessionを呼んだ回数（検査用）; team_list_build_count: チーム一覧を作り直した回数（検査用）; _session: 表示中のセッション; _year: 選んでいる年（0なら今年に追従）; _years_shown: 年度の選択に出している年の一覧; _team_id: 選んでいるチームID（空なら未選択）; _teams: チーム一覧の保持; _teams_key: _teamsを作った時の条件; _team_item_ids: チーム選択の各行のID; _team_item_labels: チーム選択の各行の文字]
#   補足: [状態を書き換えないため、計算中も操作できます。表は全ての行を送り、表の中で上下に動かします。チーム一覧は条件（履歴の件数・年・選択肢）が変わった時だけ作り直し、選択の一覧は中身が同じなら作り直しません]
# }
class_name GodotLeagueTeamHistoryPanel
extends VBoxContainer

const RANK_COLUMNS: PackedStringArray = ["リーグ", "順位", "チーム数", "勝点", "勝", "分", "敗", "得点", "失点", "得失点"]
const RESULT_COLUMNS: PackedStringArray = ["日", "大会", "会場", "相手", "得点", "勝敗"]

var year_select: OptionButton
var team_select: OptionButton
var team_label: Label
var previous_button: Button
var next_button: Button
var rank_note: Label
var ranks: Tree
var results_label: Label
var results: Tree
var show_count: int = 0
var team_list_build_count: int = 0
var _session: LeagueProgressSession
var _year: int = 0
var _years_shown: Array = []
var _team_id: String = ""
var _teams: Array = []
var _teams_key: Array = []
var _team_item_ids: PackedStringArray = []
var _team_item_labels: PackedStringArray = []


# {
#   責務: [_ready: 年度・チームの選択と2つの表の部品を作ります]
#   処理: [1: 年度の選択を作ります; 2: 前へ・チームの選択・次へ・位置の文字を一列に作ります; 3: 順位表と試合結果の表を作り、列の名前を置きます; 4: 選択の変更を結び付けます]
#   引数: []
#   戻り値: [void]
# }
func _ready() -> void:
	add_theme_constant_override("separation", 8)
	var year_row: HBoxContainer = HBoxContainer.new()
	year_row.add_theme_constant_override("separation", 12)
	add_child(year_row)
	year_select = OptionButton.new()
	year_select.accessibility_name = "戦績の年度"
	year_select.custom_minimum_size.x = 200
	year_row.add_child(year_select)
	var team_row: HBoxContainer = HBoxContainer.new()
	team_row.add_theme_constant_override("separation", 8)
	add_child(team_row)
	previous_button = _team_button("◀ 前のチーム")
	team_row.add_child(previous_button)
	team_select = OptionButton.new()
	team_select.accessibility_name = "戦績のチーム"
	team_select.custom_minimum_size = Vector2(240, 40)
	team_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	team_row.add_child(team_select)
	next_button = _team_button("次のチーム ▶")
	team_row.add_child(next_button)
	team_label = UiLayout.label("", 16)
	team_label.clip_text = true
	team_row.add_child(team_label)
	rank_note = UiLayout.label("", 14)
	add_child(rank_note)
	ranks = _table("戦績のリーグ順位", RANK_COLUMNS)
	ranks.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ranks.size_flags_stretch_ratio = 1.0
	add_child(ranks)
	results_label = UiLayout.label("", 16)
	add_child(results_label)
	results = _table("戦績の試合結果", RESULT_COLUMNS)
	results.size_flags_vertical = Control.SIZE_EXPAND_FILL
	results.size_flags_stretch_ratio = 2.0
	add_child(results)
	year_select.item_selected.connect(_on_year_selected)
	team_select.item_selected.connect(_on_team_selected)
	previous_button.pressed.connect(_cycle.bind(-1))
	next_button.pressed.connect(_cycle.bind(1))


# {
#   責務: [_team_button: チームを切り替える押しボタンを作ります]
#   処理: [1: 文言と読み上げ名を同じにし、高さを既存の操作部品に合わせます]
#   引数: [text: 文言]
#   戻り値: [Button: ボタン]
# }
func _team_button(text: String) -> Button:
	var button: Button = UiLayout.button(text)
	button.accessibility_name = text
	button.custom_minimum_size.y = 40
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return button


# {
#   責務: [_table: 列の名前を持つ読み取り用の表を作ります]
#   処理: [1: 見出しを出す設定の表を作り、列ごとに名前と切り詰めを入れます]
#   引数: [name_text: 読み上げ名; columns: 列の見出し]
#   戻り値: [Tree: 表]
# }
func _table(name_text: String, columns: PackedStringArray) -> Tree:
	var table: Tree = Tree.new()
	table.accessibility_name = name_text
	table.columns = columns.size()
	table.hide_root = true
	table.column_titles_visible = true
	for index: int in columns.size():
		table.set_column_title(index, columns[index])
		table.set_column_expand(index, index == 0 or index == 3)
		table.set_column_clip_content(index, true)
	return table


# {
#   責務: [show_session: セッションの状態で年度とチームの選択を合わせ、表を読み直します]
#   処理: [1: 年度の一覧が変わった時だけ作り直し、選んでいた年度を保ちます; 2: チームが無い時は、選んだリーグの首位のチームにします; 3: 表を更新します]
#   引数: [session: 表示するセッション; league_name: 順位表で選んでいるリーグ名（チームの初期値に使います）]
#   戻り値: [void]
# }
func show_session(session: LeagueProgressSession, league_name: String) -> void:
	show_count += 1
	if session != _session:
		_teams_key = []
	_session = session
	_sync_years(LeagueSeasonHistory.available_years(session.state))
	_ensure_team(league_name)
	_fill()


# {
#   責務: [_sync_years: 年度の選択を年の一覧に合わせ、選んでいる年を選択に反映します]
#   処理: [1: 一覧が変わった時だけ行を作り直します; 2: 選んでいる年が無ければ今年に戻します; 3: 選んでいる年を選択にします（信号は出しません）]
#   引数: [years: 表示できる年（新しい順）]
#   戻り値: [void]
# }
func _sync_years(years: Array) -> void:
	if years != _years_shown:
		_years_shown = years.duplicate()
		year_select.clear()
		for year: int in years:
			var current: bool = year == _session.state.year
			year_select.add_item("year%d %s戦績" % [year, "途中" if current else "確定"], year)
	if _year != 0 and not years.has(_year):
		_year = 0
	var target: int = _year if _year != 0 else _session.state.year
	year_select.select(maxi(years.find(target), 0))


# {
#   責務: [selected_year: 選んでいる年度を返します]
#   処理: [1: 選択が無ければ0を返します; 2: 選んだ行の年度を返します]
#   引数: []
#   戻り値: [int: 年度（無ければ0）]
# }
func selected_year() -> int:
	return 0 if year_select.selected < 0 else year_select.get_item_id(year_select.selected)


# {
#   責務: [selected_team_id: 選んでいるチームのIDを返します]
#   処理: [1: 未選択なら空の文字列を返します]
#   引数: []
#   戻り値: [String: チームID]
# }
func selected_team_id() -> String:
	return _team_id


# {
#   責務: [first_team_id: 順位表の行の並びで最初に読めるチームのIDを返します]
#   処理: [1: 辞書でない行と、IDが空の行は読み飛ばします; 2: 最初に読めたIDを返します; 3: 無ければ空の文字列を返します]
#   引数: [rows: 順位表の行]
#   戻り値: [String: チームID（無ければ空）]
# }
static func first_team_id(rows: Array) -> String:
	for row: Variant in rows:
		if row is Dictionary:
			var team_id: String = LeagueTeamHistory.text_of((row as Dictionary).get("team_id"))
			if not team_id.is_empty():
				return team_id
	return ""


# {
#   責務: [_teams_for: チーム一覧を、条件が変わった時だけ作り直して返します]
#   処理: [1: 今の条件を求めます; 2: 前回と違う時だけ一覧を作り、作った回数を数えます; 3: 保持している一覧を返します]
#   引数: []
#   戻り値: [Array: {team_id, name} の辞書の配列（読むだけで書き換えないこと）]
# }
func _teams_for() -> Array:
	var key: Array = LeagueTeamHistory.team_list_key(_session.state)
	if key != _teams_key:
		_teams = LeagueTeamHistory.historical_teams(_session.state)
		_teams_key = key
		team_list_build_count += 1
	return _teams


# {
#   責務: [_ensure_team: 選んでいるチームが一覧に無い時、選んだリーグの首位（無ければ先頭）にします]
#   処理: [1: 全チームのIDを集めます; 2: 選んでいるチームが含まれていれば何もしません; 3: 含まれていなければ、年度の順位表の首位か先頭にします]
#   引数: [league_name: 順位表で選んでいるリーグ名]
#   戻り値: [void]
# }
func _ensure_team(league_name: String) -> void:
	var ids: PackedStringArray = _team_ids(_teams_for())
	if ids.has(_team_id):
		return
	_team_id = ids[0] if not ids.is_empty() else ""
	if league_name.is_empty():
		return
	var top: String = first_team_id(LeagueSeasonHistory.standings_for_year(_session.state, league_name, selected_year()))
	if ids.has(top):
		_team_id = top


# {
#   責務: [_team_ids: 一覧の各チームのIDを返します]
#   処理: [1: 一覧の順に、チームIDを文字にして集めます]
#   引数: [teams: チームの一覧]
#   戻り値: [PackedStringArray: チームIDの配列]
# }
func _team_ids(teams: Array) -> PackedStringArray:
	var ids: PackedStringArray = []
	for team: Variant in teams:
		ids.append(LeagueTeamHistory.text_of((team as Dictionary).get("team_id")))
	return ids


# {
#   責務: [_sync_team_select: チーム選択の行を一覧に合わせます。中身が同じなら作り直さないため、開いた一覧や入力の位置は保たれます]
#   処理: [1: 行の文字とIDを作ります; 2: 前回と同じなら何もしません; 3: 違う時だけ行を作り直します; 4: 一覧が空なら選択を無効にします]
#   引数: [teams: チームの一覧]
#   戻り値: [void]
# }
func _sync_team_select(teams: Array) -> void:
	team_select.disabled = teams.is_empty()
	var labels: PackedStringArray = []
	for index: int in teams.size():
		var team_name: String = LeagueTeamHistory.text_of((teams[index] as Dictionary).get("name"))
		labels.append("%d. %s" % [index + 1, team_name])
	var ids: PackedStringArray = _team_ids(teams)
	if labels == _team_item_labels and ids == _team_item_ids:
		return
	_team_item_labels = labels
	_team_item_ids = ids
	team_select.clear()
	for index: int in labels.size():
		team_select.add_item(labels[index], index)


# {
#   責務: [_index_of_team: 選んでいるチームの一覧の位置を返します]
#   処理: [1: 一覧の中でIDが一致する位置を探します; 2: 無ければ0にします]
#   引数: [teams: チームの一覧]
#   戻り値: [int: 位置]
# }
func _index_of_team(teams: Array) -> int:
	for index: int in teams.size():
		if LeagueTeamHistory.text_of((teams[index] as Dictionary).get("team_id")) == _team_id:
			return index
	return 0


# {
#   責務: [_fill: 選んだ年度とチームの順位と試合結果を表に入れます]
#   処理: [1: チームが無ければ空の文を出して操作を止めます; 2: 選択の行を合わせ、選んだチームの位置を出します; 3: 年度の順位を行にします; 4: 試合結果を行にし、件数を出します]
#   引数: []
#   戻り値: [void]
# }
func _fill() -> void:
	ranks.clear()
	results.clear()
	rank_note.text = ""
	results_label.text = ""
	var teams: Array = _teams_for()
	_sync_team_select(teams)
	if teams.is_empty():
		team_label.text = "表示できるチーム履歴がありません"
		previous_button.disabled = true
		next_button.disabled = true
		return
	var index: int = _index_of_team(teams)
	_team_id = LeagueTeamHistory.text_of((teams[index] as Dictionary).get("team_id"))
	team_select.select(index)
	team_label.text = "%d / %d" % [index + 1, teams.size()]
	team_label.tooltip_text = team_label.text
	previous_button.disabled = false
	next_button.disabled = false
	var year: int = selected_year()
	_fill_ranks(year)
	_fill_results(year)


# {
#   責務: [_fill_ranks: 選んだチームの年度の順位を行にします]
#   処理: [1: 年の順位の行を、リーグ・順位・チーム数・勝点・勝分敗・得失点に分けます; 2: 行が無ければ空の文を出します]
#   引数: [year: 年度]
#   戻り値: [void]
# }
func _fill_ranks(year: int) -> void:
	var rows: Array = LeagueTeamHistory.team_standings_for_year(_session.state, _team_id, year)
	if rows.is_empty():
		rank_note.text = "この年度のリーグ順位はありません"
		return
	var root: TreeItem = ranks.create_item()
	for row: Variant in rows:
		var entry: Dictionary = row as Dictionary
		var league: String = LeagueTeamHistory.text_of(entry.get("league"))
		var team_count: int = LeagueSeasonHistory.standings_ref_for_year(_session.state, league, year).size()
		var item: TreeItem = ranks.create_item(root)
		item.set_text(0, league)
		item.set_text(1, "%d位" % int(JsonValue.number(entry.get("rank", 0), 0.0)))
		item.set_text(2, "%dチーム" % team_count)
		item.set_text(3, _number_text(entry, "points"))
		item.set_text(4, _number_text(entry, "won"))
		item.set_text(5, _number_text(entry, "drawn"))
		item.set_text(6, _number_text(entry, "lost"))
		item.set_text(7, _number_text(entry, "gf"))
		item.set_text(8, _number_text(entry, "ga"))
		item.set_text(9, "%+d" % int(JsonValue.number(entry.get("gd", 0), 0.0)))


# {
#   責務: [_fill_results: 選んだチームの年度の試合結果を行にします]
#   処理: [1: 件数を文にします; 2: 結果が無ければ空の文を出します; 3: 日・大会・会場・相手・得点・勝敗の行を並べます]
#   引数: [year: 年度]
#   戻り値: [void]
# }
func _fill_results(year: int) -> void:
	var rows: Array = LeagueTeamHistory.team_results_for_year(_session.state, _team_id, year)
	results_label.text = "試合結果　%d試合" % rows.size()
	if rows.is_empty():
		results_label.text += "（この年度の試合結果はありません）"
		return
	var root: TreeItem = results.create_item()
	for row: Variant in rows:
		var entry: Dictionary = row as Dictionary
		var is_home: bool = str(entry.get("team_side", "")) == "home"
		var own: int = int(JsonValue.number(entry.get("home_score" if is_home else "away_score", 0), 0.0))
		var other: int = int(JsonValue.number(entry.get("away_score" if is_home else "home_score", 0), 0.0))
		var item: TreeItem = results.create_item(root)
		item.set_text(0, "%d日目" % int(JsonValue.number(entry.get("day", 0), 0.0)))
		item.set_text(1, _competition_text(entry))
		item.set_text(2, "HOME" if is_home else "AWAY")
		item.set_text(3, LeagueTeamHistory.text_of(entry.get("away_name" if is_home else "home_name")))
		item.set_text(4, "%d - %d" % [own, other])
		item.set_text(5, "勝" if own > other else "敗" if own < other else "分")


# {
#   責務: [_competition_text: 試合の大会名を、表示用の順（大会の表示名、大会名、リーグ名、試合）で返します]
#   処理: [1: 空でない最初の値を採ります]
#   引数: [entry: 試合結果]
#   戻り値: [String: 大会の名前]
# }
func _competition_text(entry: Dictionary) -> String:
	for key: String in ["competition_label", "tournament", "league"]:
		var text: String = LeagueTeamHistory.text_of(entry.get(key))
		if not text.is_empty():
			return text
	return "試合"


# {
#   責務: [_number_text: 順位行の整数の項目を文字にします]
#   処理: [1: 数値として読み、整数にして文字にします]
#   引数: [entry: 順位行; key: 項目名]
#   戻り値: [String: 文字]
# }
func _number_text(entry: Dictionary, key: String) -> String:
	return str(int(JsonValue.number(entry.get(key, 0), 0.0)))


# {
#   責務: [_on_year_selected: 年度の切替を覚えて表へ反映します]
#   処理: [1: 今年を選んだ時は今年に追従し、過去の年はその年を覚えます; 2: 表を作り直します]
#   引数: [index: 選んだ行]
#   戻り値: [void]
# }
func _on_year_selected(index: int) -> void:
	var year: int = year_select.get_item_id(index)
	_year = 0 if year == _session.state.year else year
	_fill()


# {
#   責務: [_on_team_selected: チーム選択で選んだチームへ切り替えます]
#   処理: [1: 行の位置からチームIDを求めます; 2: 範囲外なら何もしません; 3: 表を作り直します]
#   引数: [index: 選んだ行]
#   戻り値: [void]
# }
func _on_team_selected(index: int) -> void:
	if index < 0 or index >= _team_item_ids.size():
		return
	_team_id = _team_item_ids[index]
	_fill()


# {
#   責務: [_cycle: 選んでいるチームを一覧の前後へ動かします]
#   処理: [1: 一覧が空なら何もしません; 2: 末尾と先頭はつながるように位置を求めます; 3: 表を作り直します]
#   引数: [step: 動かす量（-1で前、1で次）]
#   戻り値: [void]
# }
func _cycle(step: int) -> void:
	var teams: Array = _teams_for()
	if teams.is_empty():
		return
	var index: int = (_index_of_team(teams) + step + teams.size()) % teams.size()
	_team_id = LeagueTeamHistory.text_of((teams[index] as Dictionary).get("team_id"))
	_fill()
