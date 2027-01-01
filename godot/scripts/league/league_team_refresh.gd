# {
#   責務: [LeagueTeamRefresh: 読み込んだ状態へチームの選択肢を結び付け、所属・日程・選択をPython参照のrefresh_teamsと新規作成の規則で整えます。ファイルには触れません]
#   フィールド: [SCHEDULE_VERSION: 日程の作り方の版]
# }
class_name LeagueTeamRefresh
extends RefCounted

const SCHEDULE_VERSION: int = 5


# {
#   責務: [refresh: 保存済みスナップショットを優先して選択肢を作り、状態を整えます]
#   処理: [1: 復元できるスナップショットを外部の選択肢より優先します; 2: 古いチームIDを置き換えます; 3: 所属を補正します; 4: 構成や日程の版が変わっていれば日程を作り直します; 5: 表示名と選択を整えます]
#   引数: [state: 読み込んだ状態; base_choices: 外部のチーム選択肢（変更しません）]
#   戻り値: [void: 状態を更新します]
# }
static func refresh(state: LeagueSeasonState, base_choices: Array) -> void:
	_merge_choices(state, base_choices)
	_migrate_stale_ids(state)
	_repair_memberships(state)
	var signature: Dictionary = state.current_signature()
	if signature != state.team_signature or state.fixtures.is_empty() or state.schedule_version != SCHEDULE_VERSION:
		var had_schedule: bool = not state.fixtures.is_empty()
		state.team_signature = signature
		state.fixtures = LeagueSeasonProgress.build_all_schedules(state)
		state.schedule_version = SCHEDULE_VERSION
		state.watch_fixture_id = ""
		state.last_results = []
		# 古い日程で経過した日付は、新しい日程と安全に混ぜられません。
		if had_schedule:
			state.day = 1
	for fixture: Dictionary in state.fixtures:
		for side: String in ["home", "away"]:
			var team_id: String = str(fixture.get(side + "_id"))
			if state.choices_by_id.has(team_id):
				fixture[side + "_name"] = (state.choices_by_id[team_id] as Dictionary).get("name", fixture.get(side + "_name", ""))
	if state.selected_leagues.is_empty():
		_select_default_league(state)
	_intersect(state.selected_leagues, state.league_names())
	_intersect(state.selected_tournaments, _tournament_names(state))


# {
#   責務: [new_season: 新規枠の状態を作ります]
#   処理: [1: 選択肢と定義の所属を対応付けます; 2: 日程と署名を作ります; 3: スナップショットと初期の選択を作ります]
#   引数: [state: テンプレートだけを持つ新しい状態; base_choices: 外部のチーム選択肢（変更しません）]
#   戻り値: [void: 状態を更新します]
# }
static func new_season(state: LeagueSeasonState, base_choices: Array) -> void:
	state.team_choices = base_choices.duplicate(true)
	_index_choices(state)
	var configured: Dictionary = definition_participations(state.definitions)
	state.league_participations = configured.duplicate(true)
	for choice: Dictionary in state.team_choices:
		var team_id: String = str(choice.get("id"))
		var entries: Array = state.league_participations.get(team_id, []) as Array
		var league: String = str(choice["league"]) if choice.has("league") else _first(configured.get(team_id, []) as Array)
		if not entries.has(league):
			league = _first(entries)
		state.league_memberships[team_id] = league
		choice["league"] = league
	state.team_signature = state.current_signature()
	state.fixtures = LeagueSeasonProgress.build_all_schedules(state)
	state.schedule_version = SCHEDULE_VERSION
	update_snapshots(state)
	_select_default_league(state)
	for name: String in _tournament_names(state):
		state.selected_tournaments[name] = true


# {
#   責務: [update_snapshots: 参加チームのうち、スナップショットが無いチームの分を追加します]
#   処理: [1: 所属のあるチームと試合に出るチームを集めます; 2: 保存済みの分は書き換えず、無いものだけ作ります]
#   引数: [state: リーグ進行の状態]
#   戻り値: [void: team_snapshotsへ追加します]
# }
static func update_snapshots(state: LeagueSeasonState) -> void:
	var ids: Dictionary = {}
	for team_id: Variant in state.league_participations:
		if not (state.league_participations[team_id] as Array).is_empty():
			ids[str(team_id)] = true
	for fixture: Dictionary in state.fixtures:
		for key: String in ["home_id", "away_id"]:
			ids[str(fixture.get(key, ""))] = true
	# 保存済みの能力は、外部のteamsが変わっても作り直しません。
	for team_id: String in ids:
		if not state.team_snapshots.has(team_id) and state.choices_by_id.has(team_id):
			state.team_snapshots[team_id] = LeagueTeamSnapshot.from_choice(state.choices_by_id[team_id] as Dictionary)


# {
#   責務: [definition_participations: 定義の所属チームから、チームごとの参加リーグを作ります]
#   処理: [1: 定義順に所属チームを集めます]
#   引数: [definitions: リーグ定義の配列]
#   戻り値: [Dictionary: チームIDからリーグ名の配列への辞書]
# }
static func definition_participations(definitions: Array) -> Dictionary:
	var result: Dictionary = {}
	for definition: Dictionary in definitions:
		for team_id: Variant in definition.get("所属チーム", []) as Array:
			if not result.has(str(team_id)):
				result[str(team_id)] = []
			(result[str(team_id)] as Array).append(str(definition.get("リーグ名", "")))
	return result


# {
#   責務: [_merge_choices: スナップショットを復元した選択肢と外部の選択肢を合わせます]
#   処理: [1: 復元できる保存チームを集めます; 2: 同じIDは保存側を使います; 3: 外部に無い保存チームを末尾に加えます]
#   引数: [state: 状態; base_choices: 外部の選択肢]
#   戻り値: [void: team_choicesとchoices_by_idを更新します]
# }
static func _merge_choices(state: LeagueSeasonState, base_choices: Array) -> void:
	var restored: Dictionary = {}
	for team_id: Variant in state.team_snapshots:
		var choice: Dictionary = LeagueTeamSnapshot.to_choice(state.team_snapshots[team_id])
		if not choice.is_empty():
			restored[str(team_id)] = choice
	state.team_choices = []
	var seen: Dictionary = {}
	for external: Dictionary in base_choices:
		var team_id: String = str(external.get("id", ""))
		state.team_choices.append((restored.get(team_id, external) as Dictionary).duplicate(true))
		seen[team_id] = true
	for team_id: String in restored:
		if not seen.has(team_id):
			state.team_choices.append((restored[team_id] as Dictionary).duplicate(true))
	_index_choices(state)


# {
#   責務: [_index_choices: IDから選択肢への辞書を作り直します]
#   処理: [1: 選択肢と同じ辞書を指すように登録します]
#   引数: [state: 状態]
#   戻り値: [void: choices_by_idを更新します]
# }
static func _index_choices(state: LeagueSeasonState) -> void:
	state.choices_by_id = {}
	for choice: Dictionary in state.team_choices:
		state.choices_by_id[str(choice.get("id", ""))] = choice


# {
#   責務: [_migrate_stale_ids: 旧いパス由来のIDを、現在の一意なチームIDへ置き換えます]
#   処理: [1: 旧ID別名とファイル名の索引を作ります; 2: 定義と所属が参照する未知のIDを探します; 3: 候補が一つの時だけ全項目で置き換えます]
#   引数: [state: 状態]
#   戻り値: [void: 状態のIDを置き換えます]
# }
static func _migrate_stale_ids(state: LeagueSeasonState) -> void:
	var aliases: Dictionary = {}
	var filenames: Dictionary = {}
	for choice: Dictionary in state.team_choices:
		var team_id: String = str(choice.get("id", ""))
		for alias: Variant in choice.get("legacy_ids", []):
			_add_candidate(aliases, str(alias), team_id)
		var source: String = str(choice.get("source", ""))
		if not source.is_empty():
			_add_candidate(filenames, source.get_slice("/", source.get_slice_count("/") - 1).to_lower(), team_id)
	var referenced: Dictionary = {}
	for definition: Dictionary in state.definitions:
		for team_id: Variant in definition.get("所属チーム", []) as Array:
			referenced[str(team_id)] = true
	for team_id: Variant in state.league_memberships.keys() + state.league_participations.keys():
		referenced[str(team_id)] = true
	for old_id: String in referenced:
		if state.choices_by_id.has(old_id):
			continue
		var candidates: Dictionary = aliases.get(old_id, {}) as Dictionary
		if candidates.size() != 1:
			var path: String = old_id.trim_prefix("json:")
			candidates = filenames.get(path.get_slice("/", path.get_slice_count("/") - 1).to_lower(), {}) as Dictionary
		if candidates.size() == 1:
			_replace_everywhere(state, old_id, str(candidates.keys()[0]))


# {
#   責務: [_add_candidate: 索引の鍵へ候補IDを重複なく加えます]
#   処理: [1: 無ければ作り、IDを登録します]
#   引数: [index: 索引; key: 鍵; team_id: 候補]
#   戻り値: [void: 索引を更新します]
# }
static func _add_candidate(index: Dictionary, key: String, team_id: String) -> void:
	if not index.has(key):
		index[key] = {}
	(index[key] as Dictionary)[team_id] = true


# {
#   責務: [_replace_everywhere: チームIDを参照する項目すべてで置き換えます]
#   処理: [1: Python参照と同じ項目を順に置き換えます]
#   引数: [state: 状態; old_id: 旧ID; new_id: 新ID]
#   戻り値: [void: 状態を更新します]
# }
static func _replace_everywhere(state: LeagueSeasonState, old_id: String, new_id: String) -> void:
	for property: String in ["definitions", "league_memberships", "league_participations", "fixtures", "last_results",
			"history", "team_signature", "season_standings_snapshot", "promotion_events", "tournament_progress"]:
		state.set(property, _replace(state.get(property), old_id, new_id))


# {
#   責務: [_replace: 値の中の旧IDを、辞書の鍵と値の両方で置き換えます]
#   処理: [1: 辞書と配列は再帰して作り直します; 2: 旧IDの文字列は新IDにします]
#   引数: [value: 対象; old_id: 旧ID; new_id: 新ID]
#   戻り値: [Variant: 置き換えた値]
# }
static func _replace(value: Variant, old_id: String, new_id: String) -> Variant:
	if value is Dictionary:
		var result: Dictionary = {}
		for key: Variant in value as Dictionary:
			result[new_id if str(key) == old_id else key] = _replace((value as Dictionary)[key], old_id, new_id)
		return result
	if value is Array:
		return (value as Array).map(func(item: Variant) -> Variant: return _replace(item, old_id, new_id))
	if value is String and value == old_id:
		return new_id
	return value


# {
#   責務: [_repair_memberships: 所属と参加を、存在するリーグと選択肢に合わせて補います]
#   処理: [1: 空の所属は定義などから作ります; 2: 消えたリーグを外します; 3: 選択肢ごとに参加と優先所属を揃えます]
#   引数: [state: 状態]
#   戻り値: [void: 所属と選択肢のleagueを更新します]
# }
static func _repair_memberships(state: LeagueSeasonState) -> void:
	var names: Array = state.league_names()
	var configured: Dictionary = definition_participations(state.definitions)
	if state.league_participations.is_empty():
		if state.league_memberships.is_empty():
			state.league_participations = configured.duplicate(true)
		else:
			for team_id: Variant in state.league_memberships:
				var league: String = str(state.league_memberships[team_id])
				state.league_participations[str(team_id)] = [league] if names.has(league) else []
	if state.league_memberships.is_empty():
		for choice: Dictionary in state.team_choices:
			var team_id: String = str(choice.get("id"))
			state.league_memberships[team_id] = str(choice["league"]) if choice.has("league") else _first(configured.get(team_id, []) as Array)
	for team_id: Variant in state.league_memberships.keys():
		if not names.has(state.league_memberships[team_id]):
			state.league_memberships[team_id] = ""
	for team_id: Variant in state.league_participations.keys():
		var leagues: Array = state.league_participations[team_id] as Array
		state.league_participations[team_id] = names.filter(func(name: String) -> bool: return leagues.has(name))
	for choice: Dictionary in state.team_choices:
		_repair_choice(state, choice, names, configured)


# {
#   責務: [_repair_choice: 一チームの参加と優先所属を揃えます]
#   処理: [1: 参加が無ければ定義から作ります; 2: 選択肢の指定リーグを優先します; 3: 優先所属を参加リーグの中に収めます]
#   引数: [state: 状態; choice: 選択肢; names: リーグ名; configured: 定義の参加]
#   戻り値: [void: 状態と選択肢を更新します]
# }
static func _repair_choice(state: LeagueSeasonState, choice: Dictionary, names: Array, configured: Dictionary) -> void:
	var team_id: String = str(choice.get("id"))
	if not state.league_participations.has(team_id):
		state.league_participations[team_id] = (configured.get(team_id, []) as Array).duplicate()
	var explicit: String = str(choice.get("league", ""))
	if names.has(explicit):
		state.league_participations[team_id] = [explicit]
	if (state.league_participations[team_id] as Array).is_empty() and names.has(state.league_memberships.get(team_id, "")):
		state.league_participations[team_id] = [state.league_memberships[team_id]]
	var leagues: Array = state.league_participations[team_id] as Array
	if not leagues.has(state.league_memberships.get(team_id, "")):
		state.league_memberships[team_id] = _first(leagues)
	if state.league_memberships.has(team_id):
		choice["league"] = state.league_memberships[team_id]
	else:
		state.league_memberships[team_id] = _first(leagues)


# {
#   責務: [_first: 一覧の先頭を返します]
#   処理: [1: 空なら空文字にします]
#   引数: [values: 一覧]
#   戻り値: [String: 先頭の文字列]
# }
static func _first(values: Array) -> String:
	return "" if values.is_empty() else str(values[0])


# {
#   責務: [_select_default_league: 2チーム以上いる最初のリーグ（無ければ先頭）を選びます]
#   処理: [1: 対象を探して選択集合にします]
#   引数: [state: 状態]
#   戻り値: [void: selected_leaguesを置き換えます]
# }
static func _select_default_league(state: LeagueSeasonState) -> void:
	var names: Array = state.league_names()
	var playable: Array = names.filter(func(name: String) -> bool: return state.teams_in_league(name).size() >= 2)
	var source: Array = names if playable.is_empty() else playable
	state.selected_leagues = {} if source.is_empty() else {source[0]: true}


# {
#   責務: [_tournament_names: 定義順のトーナメント名を返します]
#   処理: [1: 名前を集めます]
#   引数: [state: 状態]
#   戻り値: [Array: トーナメント名]
# }
static func _tournament_names(state: LeagueSeasonState) -> Array:
	return state.tournaments.map(func(entry: Dictionary) -> String: return str(entry.get("トーナメント名", "")))


# {
#   責務: [_intersect: 存在しない名前を選択集合から外します]
#   処理: [1: 一覧に無い鍵を消します]
#   引数: [selected: 選択集合; names: 存在する名前]
#   戻り値: [void: 集合を更新します]
# }
static func _intersect(selected: Dictionary, names: Array) -> void:
	for name: Variant in selected.keys():
		if not names.has(name):
			selected.erase(name)
