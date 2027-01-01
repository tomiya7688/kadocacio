# {
#   責務: [LeagueSeasonState: リーグ進行の状態（年・日・試合・履歴・所属・選択・トーナメント進行）を保持し、読取専用の問い合わせを提供します]
#   フィールド: [year: 現在の年; day: 現在の日; definitions: リーグ定義の配列; tournaments: トーナメント定義の配列; team_choices: 選択肢の配列（表示順を保つ）; choices_by_id: IDから選択肢への辞書（team_choicesと同じ辞書を指す）; fixtures: 試合辞書の配列; history: 年度履歴の辞書の配列; league_memberships: IDから優先所属リーグへの辞書; league_participations: IDから所属リーグ一覧への辞書; season_standings_snapshot: リーグ名から今季の順位表への辞書; promotion_events: 入替戦の結果の配列; tournament_progress: トーナメント名から進行の辞書; selected_leagues: 選択中リーグ名の集合（値はtrue）; selected_tournaments: 選択中トーナメント名の集合（値はtrue）; watch_fixture_id: 観戦中の試合ID; last_results: 直近の結果の配列; team_signature: リーグ名から所属チームID一覧への辞書; template_id: テンプレートID; template_name: テンプレート名; save_name: セーブ枠の名前; schedule_version: 日程の版; team_snapshots: IDから保存チームスナップショットへの辞書; extra_keys: セーブの未知の最上位キー; save_requests: Pythonのsave()に当たる保存要求の回数]
# }
class_name LeagueSeasonState
extends RefCounted

var year: int = 1
var day: int = 1
var definitions: Array = []
var tournaments: Array = []
var team_choices: Array = []
var choices_by_id: Dictionary = {}
var fixtures: Array = []
var history: Array = []
var league_memberships: Dictionary = {}
var league_participations: Dictionary = {}
var season_standings_snapshot: Dictionary = {}
var promotion_events: Array = []
var tournament_progress: Dictionary = {}
var selected_leagues: Dictionary = {}
var selected_tournaments: Dictionary = {}
var watch_fixture_id: String = ""
var last_results: Array = []
var team_signature: Dictionary = {}
var save_requests: int = 0
var template_id: String = "default"
var template_name: String = "標準テンプレート"
var save_name: String = "自動セーブ"
var schedule_version: int = 0
var team_snapshots: Dictionary = {}
var extra_keys: Dictionary = {}


# {
#   責務: [league_names: 定義順のリーグ名一覧を返します]
#   処理: [1: 各定義のリーグ名を文字列にして並べます]
#   引数: []
#   戻り値: [Array: リーグ名の配列]
# }
func league_names() -> Array:
	var names: Array = []
	for entry: Dictionary in definitions:
		names.append(str(entry.get("リーグ名", "")))
	return names


# {
#   責務: [league_definition: 指定リーグの定義を返します]
#   処理: [1: リーグ名が一致する最初の定義を返します; 2: 無ければ空の辞書を返します]
#   引数: [league_name: リーグ名]
#   戻り値: [Dictionary: リーグ定義（無ければ空）]
# }
func league_definition(league_name: String) -> Dictionary:
	for entry: Dictionary in definitions:
		if entry.get("リーグ名") == league_name:
			return entry
	return {}


# {
#   責務: [upper_league: 指定リーグの上位リーグ名を返します]
#   処理: [1: 定義の上位リーグを前後の空白を除いて読みます; 2: 登録済みで自分自身ではない時だけ採用します]
#   引数: [league_name: 下位側のリーグ名]
#   戻り値: [String: 上位リーグ名（無ければ空文字）]
# }
func upper_league(league_name: String) -> String:
	var upper: String = str(league_definition(league_name).get("上位リーグ", "")).strip_edges()
	if league_names().has(upper) and upper != league_name:
		return upper
	return ""


# {
#   責務: [team_in_league: チームが指定リーグに所属しているかを調べます]
#   処理: [1: 所属の一覧に含まれるかを調べます; 2: 優先所属リーグが一致するかを調べます]
#   引数: [team_id: チームID; league_name: リーグ名]
#   戻り値: [bool: 所属していればtrue]
# }
func team_in_league(team_id: String, league_name: String) -> bool:
	var participations: Array = league_participations.get(team_id, []) as Array
	if participations.has(league_name):
		return true
	return str(league_memberships.get(team_id, "")) == league_name


# {
#   責務: [teams_in_league: 指定リーグの所属チームの選択肢を名前順に返します]
#   処理: [1: 所属するチームを表示順のまま集めます; 2: 小文字の名前で並べ、同じ名前は元の順番を保ちます]
#   引数: [league_name: リーグ名]
#   戻り値: [Array: 所属チームの選択肢の配列]
# }
func teams_in_league(league_name: String) -> Array:
	var entries: Array = []
	for choice_value: Variant in team_choices:
		var choice: Dictionary = choice_value as Dictionary
		if not team_in_league(str(choice.get("id", "")), league_name):
			continue
		# 並びの鍵は [小文字の名前, 元の位置] とし、同名の時も順序を安定させます。
		entries.append([str(choice.get("name", "")).to_lower(), entries.size(), choice])
	entries.sort_custom(_compare_by_name_then_index)
	var result: Array = []
	for entry: Array in entries:
		result.append(entry[2])
	return result


# {
#   責務: [current_signature: リーグごとの現在の所属チームID一覧を作ります]
#   処理: [1: 定義順のリーグごとに所属チームのIDを並べます]
#   引数: []
#   戻り値: [Dictionary: リーグ名からチームID一覧への辞書]
# }
func current_signature() -> Dictionary:
	var signature: Dictionary = {}
	for league_name: String in league_names():
		var ids: Array = []
		for choice: Dictionary in teams_in_league(league_name):
			ids.append(str(choice.get("id", "")))
		signature[league_name] = ids
	return signature


# {
#   責務: [calculate_standings: 現在の試合から指定リーグの順位表を計算します]
#   処理: [1: 所属チームの選択肢を名前順に求めます; 2: LeagueStandingsRulesで消化済みのレギュラー試合を集計します]
#   引数: [league_name: リーグ名]
#   戻り値: [Array: 順位行の配列]
# }
func calculate_standings(league_name: String) -> Array:
	return LeagueStandingsRules.calculate(league_name, teams_in_league(league_name), fixtures)


# {
#   責務: [standings: 今季の確定した順位表があればその複製、無ければ現在の計算結果を返します]
#   処理: [1: 今季の順位表が登録されていれば深い複製を返します; 2: 無ければcalculate_standingsの結果を返します]
#   引数: [league_name: リーグ名]
#   戻り値: [Array: 順位行の配列]
# }
func standings(league_name: String) -> Array:
	if season_standings_snapshot.has(league_name):
		return (season_standings_snapshot[league_name] as Array).duplicate(true)
	return calculate_standings(league_name)


# {
#   責務: [fixture_by_id: 試合IDから試合辞書を返します]
#   処理: [1: 試合の配列を先頭から調べ、IDが一致する最初の試合を返します]
#   引数: [fixture_id: 試合ID]
#   戻り値: [Dictionary: 試合辞書（見つからなければ空）]
# }
func fixture_by_id(fixture_id: String) -> Dictionary:
	for fixture_value: Variant in fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		if fixture.get("id") == fixture_id:
			return fixture
	return {}


# {
#   責務: [request_save: 保存が必要になったことを数えます（実際の保存はしません）]
#   処理: [1: 保存要求の回数を1増やします]
#   引数: []
#   戻り値: [void: 状態の回数だけを更新します]
# }
func request_save() -> void:
	save_requests += 1


# {
#   責務: [_compare_by_name_then_index: 所属チームの並び鍵を比べます]
#   処理: [1: 小文字の名前を比べます; 2: 同じなら元の位置を比べます]
#   引数: [left: 左の並び鍵; right: 右の並び鍵]
#   戻り値: [bool: leftを先に置くならtrue]
# }
static func _compare_by_name_then_index(left: Array, right: Array) -> bool:
	if left[0] != right[0]:
		return left[0] < right[0]
	return left[1] < right[1]
