class_name LeagueEditing
extends RefCounted

# {
#   責務: [LeagueEditing: 開幕前後のリーグ・大会・所属・上下関係・試合日の編集を、Python参照のLeagueManagerの編集操作と同じ結果で行います。画面と試合の計算には依存しません]
#   フィールド: [SCHEDULE_VERSION: 日程の版（Python参照と同じ値）; MAX_LEAGUES: リーグの上限; MAX_TOURNAMENTS: 大会の上限; _state: 編集する状態; _default_path: 標準テンプレートの保存先; _template_dir: 個別テンプレートのフォルダ; _saves: 使用中のセーブ（無ければnull）]
#   補足: [失敗は文字列で返します（成功は空）。Pythonの例外に当たる箇所も、同じ文言を返します。定義の書込みに失敗した時は、その時点までの変更を残します]
# }
const SCHEDULE_VERSION: int = 5
const MAX_LEAGUES: int = 999
const MAX_TOURNAMENTS: int = 999
const LEAGUE_NAME_LIMIT: int = 30
const TOURNAMENT_NAME_LIMIT: int = 30
const PARTICIPATIONS: Array = ["リーグ全体", "前年順位"]
const PALETTE: Array = ["#E35D5B", "#4C83D1", "#50A56C", "#B17AD4", "#D99B39", "#42A7A1", "#D36F9B"]

var _state: LeagueSeasonState
var _default_path: String = ""
var _template_dir: String = ""
var _saves: LeagueSaveStore = null
var _persist_template: bool = true


# {
#   責務: [_init: 編集対象の状態と保存先を受け取ります]
#   処理: [1: 状態と保存先を覚えます; 2: 使用中のセーブが無ければnullのままにします; 3: テンプレートへの保存の有無を覚えます]
#   引数: [state: 編集する状態; default_path: 標準テンプレートの保存先; template_dir: 個別テンプレートのフォルダ; saves: 使用中のセーブ（無ければnull）; persist_template: 定義をテンプレートへも保存するか（進行中の編集は偽にし、セーブだけを変えます）]
#   戻り値: [void: 状態は変えません]
# }
func _init(state: LeagueSeasonState, default_path: String, template_dir: String, saves: LeagueSaveStore = null, persist_template: bool = true) -> void:
	_state = state
	_default_path = default_path
	_template_dir = template_dir
	_saves = saves
	_persist_template = persist_template


# {
#   責務: [season_has_started: 試合が1つでも終わっていれば開幕後とみなします]
#   処理: [1: 試合を順に見て、played が真のものが1つでもあるかを返します]
#   引数: []
#   戻り値: [bool: 開幕後ならtrue]
# }
func season_has_started() -> bool:
	for fixture_value: Variant in _state.fixtures:
		if (fixture_value as Dictionary).get("played"):
			return true
	return false


# {
#   責務: [add_league: 新しいリーグを末尾に追加します]
#   処理: [1: 開幕後なら拒否します; 2: 名前を30字に切って検査します; 3: 定義を追加し、テンプレートと状態を保存します]
#   引数: [league_name: 新しいリーグ名]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func add_league(league_name: String) -> String:
	if season_has_started():
		return "開幕後はリーグを追加できません"
	var name: String = LeagueTemplateFiles.py_strip(league_name).substr(0, LEAGUE_NAME_LIMIT)
	if name.is_empty():
		return "リーグ名が空です"
	if name.contains("|"):
		return "リーグ名に | は使用できません"
	if _state.league_names().has(name):
		return "同じ名前のリーグが既にあります"
	if _state.definitions.size() >= MAX_LEAGUES:
		return "リーグは最大%d個までです" % MAX_LEAGUES
	var names: Array = _state.league_names()
	_state.definitions.append({
		"リーグ名": name,
		"表示色": PALETTE[_state.definitions.size() % PALETTE.size()],
		"開幕日": 14,
		"最終節日": 330,
		"上位リーグ": names[names.size() - 1] if not names.is_empty() else "",
		"所属チーム": [],
	})
	var failure: String = _persist_definitions()
	if not failure.is_empty():
		return failure
	_state.team_signature[name] = []
	_save()
	return ""


# {
#   責務: [add_tournament: 新しい大会を追加し、最初のリーグを参加元にします]
#   処理: [1: 開幕後なら拒否します; 2: 名前を30字に切って検査します; 3: 大会を追加して選択し、日程を作り直して保存します]
#   引数: [tournament_name: 新しい大会名]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func add_tournament(tournament_name: String) -> String:
	if season_has_started():
		return "開幕後はトーナメントを追加できません"
	var name: String = LeagueTemplateFiles.py_strip(tournament_name).substr(0, TOURNAMENT_NAME_LIMIT)
	if name.is_empty():
		return "トーナメント名が空です"
	if name.contains("|"):
		return "トーナメント名に | は使用できません"
	if _tournament_names().has(name) or _state.league_names().has(name):
		return "同じ名前の大会が既にあります"
	if _state.tournaments.size() >= MAX_TOURNAMENTS:
		return "トーナメントは最大%d個までです" % MAX_TOURNAMENTS
	var names: Array = _state.league_names()
	var source: String = str(names[0]) if not names.is_empty() else ""
	_state.tournaments.append({
		"トーナメント名": name,
		"表示色": "#D87C3F",
		"参加方式": "リーグ全体",
		"対象リーグ": source,
		"対象リーグ一覧": [source] if not source.is_empty() else [],
		"前年順位上限": 4,
		"開始希望日": 40,
	})
	_state.selected_tournaments[name] = true
	var failure: String = _persist_definitions()
	if not failure.is_empty():
		return failure
	_rebuild_schedule()
	return ""


# {
#   責務: [delete_tournament: 指定の大会を削除します]
#   処理: [1: 開幕後と無い大会を拒否します; 2: 一覧・選択・進行から外します; 3: 定義を保存し、日程を作り直します]
#   引数: [tournament_name: 削除する大会名]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func delete_tournament(tournament_name: String) -> String:
	if season_has_started():
		return "開幕後はトーナメントを削除できません"
	if not _tournament_names().has(tournament_name):
		return "削除するトーナメントが見つかりません"
	var kept: Array = []
	for entry: Variant in _state.tournaments:
		if (entry as Dictionary).get("トーナメント名") != tournament_name:
			kept.append(entry)
	_state.tournaments = kept
	_state.selected_tournaments.erase(tournament_name)
	_state.tournament_progress.erase(tournament_name)
	var failure: String = _persist_definitions()
	if not failure.is_empty():
		return failure
	_rebuild_schedule()
	return ""


# {
#   責務: [rename_tournament: 大会の名前を変えます]
#   処理: [1: 開幕後・無い大会・空・| ・重複を順に検査します; 2: 名前を変えて選択を引き継ぎます; 3: 定義を保存し、日程を作り直します]
#   引数: [old_name: 今の大会名; new_name: 新しい名前]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func rename_tournament(old_name: String, new_name: String) -> String:
	if season_has_started():
		return "開幕後はトーナメント名を変更できません"
	var definition: Dictionary = _tournament_definition(old_name)
	var name: String = LeagueTemplateFiles.py_strip(new_name).substr(0, TOURNAMENT_NAME_LIMIT)
	if definition.is_empty():
		return "変更するトーナメントが見つかりません"
	if name.is_empty():
		return "トーナメント名が空です"
	if name.contains("|"):
		return "トーナメント名に | は使用できません"
	if name != old_name and (_tournament_names().has(name) or _state.league_names().has(name)):
		return "同じ名前の大会が既にあります"
	definition["トーナメント名"] = name
	if _state.selected_tournaments.has(old_name):
		_state.selected_tournaments.erase(old_name)
		_state.selected_tournaments[name] = true
	var failure: String = _persist_definitions()
	if not failure.is_empty():
		return failure
	_rebuild_schedule()
	return ""


# {
#   責務: [configure_tournament: 大会の参加元・参加方式・順位の上限・希望日を、指定された項目だけ変えます]
#   処理: [1: 開幕後と無い大会を拒否します; 2: 指定された項目を順に検査して書き換えます（途中で失敗すると、それまでの変更は残します）; 3: 定義を保存し、日程を作り直します]
#   引数: [tournament_name: 大会名; source_league: 参加元のリーグ1つ（nullなら変えない）; source_leagues: 参加元の一覧（nullなら変えない）; participation: 参加方式（nullなら変えない）; rank_limit: 前年順位の上限（nullなら変えない）; preferred_day: 開始希望日（nullなら変えない）]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func configure_tournament(tournament_name: String, source_league: Variant = null, source_leagues: Variant = null,
		participation: Variant = null, rank_limit: Variant = null, preferred_day: Variant = null) -> String:
	if season_has_started():
		return "開幕後はトーナメント設定を変更できません"
	var definition: Dictionary = _tournament_definition(tournament_name)
	if definition.is_empty():
		return "トーナメントが見つかりません"
	if source_league != null:
		var league: String = str(source_league)
		if not _state.league_names().has(league):
			return "対象リーグが見つかりません"
		definition["対象リーグ"] = league
		definition["対象リーグ一覧"] = [league]
	if source_leagues != null:
		var wanted: Dictionary = {}
		for value: Variant in (source_leagues as Array):
			wanted[str(value)] = true
		var cleaned: Array = []
		for name: Variant in _state.league_names():
			if wanted.has(name):
				cleaned.append(name)
		if cleaned.is_empty():
			return "参加元リーグを1つ以上選んでください"
		definition["対象リーグ一覧"] = cleaned
		definition["対象リーグ"] = cleaned[0]
	if participation != null:
		if not PARTICIPATIONS.has(participation):
			return "参加方式が不正です"
		definition["参加方式"] = participation
	if rank_limit != null:
		definition["前年順位上限"] = clampi(JsonValue.integer(rank_limit), 1, 999)
	if preferred_day != null:
		var latest: int = LeagueScheduleRules.promotion_playoff_day(_state.year) - 14
		definition["開始希望日"] = maxi(1, mini(latest, JsonValue.integer(preferred_day)))
	var failure: String = _persist_definitions()
	if not failure.is_empty():
		return failure
	_rebuild_schedule()
	return ""


# {
#   責務: [toggle_tournament_source: 大会の参加元に、リーグを入れたり外したりします]
#   処理: [1: 大会と参加元を確かめます; 2: 今の参加元から1つ足すか外します（最後の1つは外せません）; 3: configure_tournamentで保存します]
#   引数: [tournament_name: 大会名; league_name: 切り替えるリーグ名]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func toggle_tournament_source(tournament_name: String, league_name: String) -> String:
	var definition: Dictionary = _tournament_definition(tournament_name)
	if definition.is_empty() or not _state.league_names().has(league_name):
		return "参加元リーグが見つかりません"
	var raw: Variant = definition.get("対象リーグ一覧")
	# Python参照の「対象リーグ一覧 or [対象リーグ]」と同じく、空や無い時は単独の参加元を使います。
	var current: Array = [definition.get("対象リーグ", "")]
	if _truthy(raw):
		current = raw as Array
	var sources: Array = []
	for name: Variant in current:
		if _state.league_names().has(name):
			sources.append(name)
	if sources.has(league_name):
		if sources.size() <= 1:
			return "参加元リーグは1つ以上必要です"
		sources.erase(league_name)
	else:
		sources.append(league_name)
	return configure_tournament(tournament_name, null, sources)


# {
#   責務: [assign_team_to_league: チームの所属リーグを、参加の入れ替えとして変えます]
#   処理: [1: 開幕後と無いチームを拒否します; 2: 指定のリーグの参加を切り替えます（空なら全リーグから外します）; 3: 優先リーグを補い、保存済みの場合はスナップショットを作ります; 4: 定義を保存し、日程を作り直します]
#   引数: [team_id: チームID; league_name: 配置先のリーグ名（空なら全部外す）]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func assign_team_to_league(team_id: String, league_name: String) -> String:
	if season_has_started():
		return "開幕後はチーム配置を変更できません。新しいリーグ戦で編集してください"
	if not _state.choices_by_id.has(team_id):
		return "有効なチームが見つかりません"
	if not league_name.is_empty() and not _state.league_names().has(league_name):
		return "配置先リーグが見つかりません"
	var participating: Array = (_state.league_participations.get(team_id, []) as Array).duplicate()
	if not league_name.is_empty():
		var definition: Dictionary = _state.league_definition(league_name)
		var members: Array = definition.get_or_add("所属チーム", []) as Array
		var member_ids: Array = []
		for value: Variant in members:
			member_ids.append(str(value))
		if participating.has(league_name):
			participating.erase(league_name)
			definition["所属チーム"] = _without(members, team_id)
		else:
			participating.append(league_name)
			if not member_ids.has(team_id):
				members.append(team_id)
	else:
		participating = []
		for definition: Dictionary in _state.definitions:
			definition["所属チーム"] = _without(definition.get("所属チーム", []) as Array, team_id)
	_state.league_participations[team_id] = _in_league_order(participating)
	var kept: Array = _state.league_participations[team_id]
	var priority: String = str(_state.league_memberships.get(team_id, ""))
	if not kept.has(priority):
		priority = str(kept[0]) if not kept.is_empty() else ""
	_state.league_memberships[team_id] = priority
	(_state.choices_by_id[team_id] as Dictionary)["league"] = priority
	if _has_save_path() and not kept.is_empty():
		_state.team_snapshots[team_id] = LeagueTeamSnapshot.from_choice(_state.choices_by_id[team_id] as Dictionary)
	var failure: String = _persist_definitions()
	if not failure.is_empty():
		return failure
	_rebuild_schedule()
	return ""


# {
#   責務: [team_in_league: チームが指定リーグに参加しているか、または優先しているかを返します]
#   処理: [1: 参加一覧に含むかを見ます; 2: 優先リーグと一致するかを見ます]
#   引数: [team_id: チームID; league_name: リーグ名]
#   戻り値: [bool: 所属していればtrue]
# }
func team_in_league(team_id: String, league_name: String) -> bool:
	return _state.team_in_league(team_id, league_name)


# {
#   責務: [set_priority_league: チームの優先リーグを、参加中のリーグへ変えます]
#   処理: [1: 開幕後と非参加リーグを拒否します; 2: 優先リーグと表示用の所属を変えます; 3: 日程を作り直して保存します]
#   引数: [team_id: チームID; league_name: 優先するリーグ名]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func set_priority_league(team_id: String, league_name: String) -> String:
	if season_has_started():
		return "開幕後は優先リーグを変更できません"
	if not team_in_league(team_id, league_name):
		return "参加していないリーグは優先できません"
	_state.league_memberships[team_id] = league_name
	if _state.choices_by_id.has(team_id):
		(_state.choices_by_id[team_id] as Dictionary)["league"] = league_name
	_rebuild_schedule()
	return ""


# {
#   責務: [rename_league: リーグ名を変え、参照している上位リーグ・大会・参加・所属・選択を追随させます]
#   処理: [1: 開幕後・無いリーグ・空・| ・重複を順に検査します; 2: 定義と参照を置き換えます; 3: 定義を保存し、日程を作り直します]
#   引数: [old_name: 今のリーグ名; new_name: 新しい名前]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func rename_league(old_name: String, new_name: String) -> String:
	if season_has_started():
		return "開幕後はリーグ名を変更できません"
	if not _state.league_names().has(old_name):
		return "変更するリーグが見つかりません"
	var name: String = LeagueTemplateFiles.py_strip(new_name).substr(0, LEAGUE_NAME_LIMIT)
	if name.is_empty():
		return "リーグ名が空です"
	if name.contains("|"):
		return "リーグ名に | は使用できません"
	if name != old_name and _state.league_names().has(name):
		return "同じ名前のリーグが既にあります"
	var renamed: Dictionary = _state.league_definition(old_name)
	renamed["リーグ名"] = name
	for definition: Dictionary in _state.definitions:
		if definition.get("上位リーグ") == old_name:
			definition["上位リーグ"] = name
	for tournament: Dictionary in _state.tournaments:
		if tournament.get("対象リーグ") == old_name:
			tournament["対象リーグ"] = name
		tournament["対象リーグ一覧"] = _replaced(tournament.get("対象リーグ一覧", []) as Array, old_name, name)
	for team_id: Variant in _state.league_participations.keys():
		_state.league_participations[team_id] = _replaced(_state.league_participations[team_id] as Array, old_name, name)
	for team_id: Variant in _state.league_memberships.keys():
		if _state.league_memberships[team_id] == old_name:
			_state.league_memberships[team_id] = name
			if _state.choices_by_id.has(team_id):
				(_state.choices_by_id[team_id] as Dictionary)["league"] = name
	if _state.selected_leagues.has(old_name):
		_state.selected_leagues.erase(old_name)
		_state.selected_leagues[name] = true
	var failure: String = _persist_definitions()
	if not failure.is_empty():
		return failure
	_rebuild_schedule()
	return ""


# {
#   責務: [delete_league: リーグを削除し、所属の振り直しと参照の補正を行います]
#   処理: [1: 開幕後・無いリーグ・最後の1つを拒否します; 2: 定義と参照から外し、優先リーグを参加中のものへ振り直します; 3: 選択を補い、定義を保存して日程を作り直します]
#   引数: [league_name: 削除するリーグ名]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func delete_league(league_name: String) -> String:
	if season_has_started():
		return "開幕後はリーグを削除できません"
	if not _state.league_names().has(league_name):
		return "削除するリーグが見つかりません"
	if _state.definitions.size() <= 1:
		return "最後のリーグは削除できません"
	var kept: Array = []
	for entry: Variant in _state.definitions:
		if (entry as Dictionary).get("リーグ名") != league_name:
			kept.append(entry)
	_state.definitions = kept
	for definition: Dictionary in _state.definitions:
		if definition.get("上位リーグ") == league_name:
			definition["上位リーグ"] = ""
	for team_id: Variant in _state.league_memberships.keys():
		if _state.league_memberships[team_id] == league_name:
			_state.league_memberships[team_id] = ""
			if _state.choices_by_id.has(team_id):
				(_state.choices_by_id[team_id] as Dictionary)["league"] = ""
	_state.selected_leagues.erase(league_name)
	var names: Array = _state.league_names()
	var replacement: String = str(names[0]) if not names.is_empty() else ""
	for tournament: Dictionary in _state.tournaments:
		if tournament.get("対象リーグ") == league_name:
			tournament["対象リーグ"] = replacement
		tournament["対象リーグ一覧"] = _without(tournament.get("対象リーグ一覧", []) as Array, league_name)
	for team_id: Variant in _state.league_participations.keys():
		var remaining: Array = _without(_state.league_participations[team_id] as Array, league_name)
		_state.league_participations[team_id] = remaining
		if not remaining.has(_state.league_memberships.get(team_id, "")):
			_state.league_memberships[team_id] = str(remaining[0]) if not remaining.is_empty() else ""
	if _state.selected_leagues.is_empty() and not names.is_empty():
		_state.selected_leagues[names[0]] = true
	var failure: String = _persist_definitions()
	if not failure.is_empty():
		return failure
	_rebuild_schedule()
	return ""


# {
#   責務: [set_fixture_day: 未消化の試合の日を変えます。入替戦は固定です]
#   処理: [1: 試合が無い・消化済み・入替戦を拒否します; 2: 今日から年末の手前までの範囲に収めます; 3: 状態を保存します]
#   引数: [fixture_id: 試合ID; day: 新しい日]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func set_fixture_day(fixture_id: String, day: int) -> String:
	var fixture: Dictionary = _state.fixture_by_id(fixture_id)
	if fixture.is_empty():
		return "試合が見つかりません"
	if fixture.get("played"):
		return "終了済みの試合日は変更できません"
	if fixture.get("fixture_type") == "PLAYOFF":
		return "入れ替え戦は12月第2土曜日固定です"
	var maximum: int = LeagueScheduleRules.promotion_playoff_day(_state.year) - 7
	fixture["day"] = maxi(_state.day, mini(maximum, day))
	_save()
	return ""


# {
#   責務: [upper_league: リーグの上位リーグ名を、存在する別のリーグに限って返します]
#   処理: [1: 定義の上位リーグを整えます; 2: 存在し自分以外なら返し、それ以外は空にします]
#   引数: [league_name: リーグ名]
#   戻り値: [String: 上位リーグ名（無ければ空）]
# }
func upper_league(league_name: String) -> String:
	var upper: String = LeagueTemplateFiles.py_strip(JsonValue.text(_state.league_definition(league_name).get("上位リーグ", "")))
	return upper if _state.league_names().has(upper) and upper != league_name else ""


# {
#   責務: [_upper_league_problem: 上位リーグの候補を設定できない理由を、保存せずに検査して返します]
#   処理: [1: 対象リーグの存在を確かめます; 2: 上位の存在と自己参照を確かめます; 3: 開幕後でないかを確かめます; 4: 上位の連鎖をたどって循環を検査します]
#   引数: [league_name: 対象のリーグ名; upper: 整えた新しい上位リーグ名（空なら無し）]
#   戻り値: [String: 設定できない理由（設定できる時は空）]
# }
func _upper_league_problem(league_name: String, upper: String) -> String:
	if not _state.league_names().has(league_name):
		return "リーグが見つかりません"
	if not upper.is_empty() and not _state.league_names().has(upper):
		return "上位リーグが見つかりません"
	if upper == league_name:
		return "同じリーグを上位には設定できません"
	if season_has_started():
		return "開幕後は上下関係を変更できません"
	var cursor: String = upper
	var visited: Dictionary = {league_name: true}
	while not cursor.is_empty():
		if visited.has(cursor):
			return "リーグの上下関係が循環します"
		visited[cursor] = true
		cursor = upper_league(cursor)
	return ""


# {
#   責務: [set_upper_league: リーグの上位リーグを設定します。循環や開幕後の変更は拒否し、保存の失敗はその理由を返します]
#   処理: [1: 整えた上位名を_upper_league_problemで検査します; 2: 問題があればその理由を返します; 3: 上位を書き換え、入替戦と順位の記録を消して保存します; 4: 保存に失敗すれば理由を返します]
#   引数: [league_name: 対象のリーグ名; upper_league_name: 新しい上位リーグ名（空なら無し）]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func set_upper_league(league_name: String, upper_league_name: String) -> String:
	var upper: String = LeagueTemplateFiles.py_strip(upper_league_name)
	var problem: String = _upper_league_problem(league_name, upper)
	if not problem.is_empty():
		return problem
	var target: Dictionary = _state.league_definition(league_name)
	target["上位リーグ"] = upper
	var kept: Array = []
	for fixture_value: Variant in _state.fixtures:
		if (fixture_value as Dictionary).get("fixture_type") != "PLAYOFF":
			kept.append(fixture_value)
	_state.fixtures = kept
	_state.season_standings_snapshot = {}
	var failure: String = _persist_definitions()
	if not failure.is_empty():
		return failure
	_save()
	return ""


# {
#   責務: [cycle_upper_league: 上位リーグを候補の中で順に回し、最初に設定できたものにします]
#   処理: [1: 空と他のリーグを候補にします; 2: 今の位置から amount ずつ進めます; 3: 検査で設定できない候補は読み飛ばします; 4: 検査を通った最初の候補の保存結果をそのまま返します; 5: 候補が全て不可なら失敗します]
#   引数: [league_name: 対象のリーグ名; amount: 進める数（負も可）]
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func cycle_upper_league(league_name: String, amount: int) -> String:
	var choices: Array = [""]
	for name: Variant in _state.league_names():
		if name != league_name:
			choices.append(name)
	var current: String = upper_league(league_name)
	var start: int = choices.find(current) if choices.has(current) else 0
	for offset: int in range(1, choices.size() + 1):
		var candidate: String = str(choices[posmod(start + amount * offset, choices.size())])
		# 検査で設定できない候補（循環・開幕後など）だけを読み飛ばします。
		if not _upper_league_problem(league_name, candidate).is_empty():
			continue
		# 検査を通った候補は保存まで行います。保存の失敗は次の候補へ進まず、その理由をそのまま返します。
		return set_upper_league(league_name, candidate)
	return "有効な上位リーグを設定できません"


# {
#   責務: [_rebuild_schedule: 現在の定義から日程を作り直し、編集の後の表示用の値を消します]
#   処理: [1: チームの署名を取り直します; 2: 日程を作ります; 3: 途中の表示値を消し、版を書きます; 4: 保存します]
#   引数: []
#   戻り値: [void: 状態を更新します]
# }
func _rebuild_schedule() -> void:
	_state.team_signature = _state.current_signature()
	_state.fixtures = LeagueSeasonProgress.build_all_schedules(_state)
	_state.watch_fixture_id = ""
	_state.last_results = []
	_state.season_standings_snapshot = {}
	_state.promotion_events = []
	_state.schedule_version = SCHEDULE_VERSION
	_save()


# {
#   責務: [_persist_definitions: 状態の定義と大会を、今のテンプレートとして保存します]
#   処理: [1: テンプレートへの保存が偽なら何もせず成功とします; 2: 標準か個別かを決めて保存します; 3: 失敗の説明を返します]
#   引数: []
#   戻り値: [String: 失敗の説明（成功は空）]
# }
func _persist_definitions() -> String:
	if not _persist_template:
		return ""
	var saved: Dictionary = LeagueTemplateFiles.save_template(
		_state.template_id, _state.template_name, _state.definitions, _state.tournaments, _default_path, _template_dir,
	)
	return "" if saved["ok"] else str(saved["error"])


# {
#   責務: [_save: 保存が必要になったことを数え、使用中のセーブがあれば書き出します]
#   処理: [1: 保存要求を1増やします; 2: 保存先があれば保存します]
#   引数: []
#   戻り値: [void: 状態と保存先を更新します]
# }
func _save() -> void:
	_state.request_save()
	if _has_save_path():
		_saves.save(_state)


# {
#   責務: [_has_save_path: 使用中のセーブの保存先があるかを返します]
#   処理: [1: セーブが無ければ偽; 2: 保存先の空でないかを返します]
#   引数: []
#   戻り値: [bool: 保存先があればtrue]
# }
func _has_save_path() -> bool:
	return _saves != null and not _saves.save_path.is_empty()


# {
#   責務: [_tournament_definition: 大会名から大会の定義を返します]
#   処理: [1: 一致する最初の定義を返します; 2: 無ければ空の辞書を返します]
#   引数: [tournament_name: 大会名]
#   戻り値: [Dictionary: 大会定義（無ければ空）]
# }
func _tournament_definition(tournament_name: String) -> Dictionary:
	for entry: Variant in _state.tournaments:
		if (entry as Dictionary).get("トーナメント名") == tournament_name:
			return entry as Dictionary
	return {}


# {
#   責務: [_tournament_names: 大会名を定義順に返します]
#   処理: [1: 各定義の名前を文字列にして並べます]
#   引数: []
#   戻り値: [Array: 大会名の配列]
# }
func _tournament_names() -> Array:
	var names: Array = []
	for entry: Variant in _state.tournaments:
		names.append(str((entry as Dictionary).get("トーナメント名", "")))
	return names


# {
#   責務: [_without: 配列から指定の値を全て除いた新しい配列を返します]
#   処理: [1: 文字列にした値で比べ、一致しないものを集めます]
#   引数: [values: 元の配列; removed: 除く値]
#   戻り値: [Array: 除いた配列]
# }
func _without(values: Array, removed: String) -> Array:
	var kept: Array = []
	for value: Variant in values:
		if str(value) != removed:
			kept.append(value)
	return kept


# {
#   責務: [_replaced: 配列の中の旧名を新名に置き換えた新しい配列を返します]
#   処理: [1: 各要素が旧名と一致すれば新名、それ以外はそのままにします]
#   引数: [values: 元の配列; old_name: 旧名; new_name: 新名]
#   戻り値: [Array: 置き換えた配列]
# }
func _replaced(values: Array, old_name: String, new_name: String) -> Array:
	var result: Array = []
	for value: Variant in values:
		result.append(new_name if value == old_name else value)
	return result


# {
#   責務: [_in_league_order: 参加一覧をリーグの定義順に並べ直します]
#   処理: [1: 定義順に、参加一覧に含まれる名前だけを集めます]
#   引数: [participating: 参加中のリーグ名の配列]
#   戻り値: [Array: 定義順の配列]
# }
func _in_league_order(participating: Array) -> Array:
	var ordered: Array = []
	for name: Variant in _state.league_names():
		if participating.has(name):
			ordered.append(name)
	return ordered


# {
#   責務: [_truthy: Pythonの真偽判定に近い方法で値が有効かを返します]
#   処理: [1: nullは偽、文字列・配列・辞書は空でなければ真、数値は0でなければ真とします]
#   引数: [value: 判定する値]
#   戻り値: [bool: 真ならtrue]
# }
func _truthy(value: Variant) -> bool:
	if value == null:
		return false
	if value is Array:
		return not (value as Array).is_empty()
	if value is String:
		return not (value as String).is_empty()
	return true
