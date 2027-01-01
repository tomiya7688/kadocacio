# {
#   責務: [LeagueAutoRules: オート進行で観戦する試合と、指定できるチームを、Python参照のchoose_auto_watch_fixture・league_auto_focus_choicesと同じ条件で選びます]
#   フィールド: []
#   補足: [状態を書き換えません（設定の正規化だけは行います）。乱数は件数を受けて番号を返す関数として受け取ります]
# }
class_name LeagueAutoRules
extends RefCounted


# {
#   責務: [watch_candidates: 観戦してよい試合を、元の順で返します]
#   処理: [1: 設定を正規化します; 2: 未消化の試合を集めます; 3: 観戦なしなら空、指定チームだけならそのチームの試合に絞ります]
#   引数: [fixtures: 試合辞書の配列; config: オート進行の設定]
#   戻り値: [Array: 候補の試合辞書の配列]
# }
static func watch_candidates(fixtures: Array, config: LeagueAutoConfig) -> Array:
	config.normalize()
	var result: Array = []
	if config.watch_mode == LeagueAutoConfig.WATCH_NONE:
		return result
	for fixture_value: Variant in fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if fixture.get("played", false) == true:
			continue
		if config.watch_mode == LeagueAutoConfig.WATCH_FOCUS and config.focus_team_id != str(fixture.get("home_id", "")) and config.focus_team_id != str(fixture.get("away_id", "")):
			continue
		result.append(fixture)
	return result


# {
#   責務: [choose_watch_fixture: 候補から観戦する1試合を選びます]
#   処理: [1: 候補を求めます; 2: 無ければ空を返します; 3: pickが返す番号の試合を返します]
#   引数: [fixtures: 試合辞書の配列; config: 設定; pick: 件数を受けて0以上件数未満の番号を返す関数]
#   戻り値: [Dictionary: 観戦する試合（無ければ空）]
# }
static func choose_watch_fixture(fixtures: Array, config: LeagueAutoConfig, pick: Callable) -> Dictionary:
	var candidates: Array = watch_candidates(fixtures, config)
	if candidates.is_empty():
		return {}
	var index: int = pick.call(candidates.size())
	return candidates[index] as Dictionary


# {
#   責務: [focus_choices: 指定できるチームを名前順に返します]
#   処理: [1: 選択中の大会の試合に出るチームIDを集めます; 2: そのチームだけ（試合が無ければ全チーム）を、小文字にした名前順（同じ名前は元の順）に並べます]
#   引数: [state: リーグ進行の状態]
#   戻り値: [Array: 選択データの配列]
# }
static func focus_choices(state: LeagueSeasonState) -> Array:
	var participating: Dictionary = {}
	for fixture_value: Variant in state.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if not LeagueSeasonProgress.fixture_selected(state, fixture):
			continue
		participating[str(fixture.get("home_id", ""))] = true
		participating[str(fixture.get("away_id", ""))] = true
	var keyed: Array = []
	for choice_value: Variant in state.team_choices:
		var choice: Dictionary = choice_value as Dictionary
		if participating.is_empty() or participating.has(str(choice.get("id", ""))):
			keyed.append([str(choice.get("name", "")).to_lower(), keyed.size(), choice])
	keyed.sort_custom(func(left: Array, right: Array) -> bool:
		return str(left[0]) < str(right[0]) or (str(left[0]) == str(right[0]) and (left[1] as int) < (right[1] as int)))
	return keyed.map(func(entry: Array) -> Dictionary: return entry[2] as Dictionary)


# {
#   責務: [resolve_focus: 指定チームが一覧に無ければ先頭へ寄せます]
#   処理: [1: 一覧が空なら指定を空にします; 2: 指定のIDが無ければ先頭のIDにします]
#   引数: [choices: focus_choicesの結果; config: 設定（focus_team_idを書き換えます）]
#   戻り値: [bool: 指定できるチームがあればtrue]
# }
static func resolve_focus(choices: Array, config: LeagueAutoConfig) -> bool:
	if choices.is_empty():
		config.focus_team_id = ""
		return false
	for choice: Dictionary in choices:
		if str(choice.get("id", "")) == config.focus_team_id:
			return true
	config.focus_team_id = str((choices[0] as Dictionary).get("id", ""))
	return true
