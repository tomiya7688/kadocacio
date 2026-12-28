# {
#   責務: [LeagueSeasonHistory: 今季と過去の年度の順位表・入替戦の結果を、Python参照と同じ規則で読み出します]
#   フィールド: []
#   補足: [読み取り専用で、状態を書き換えません]
# }
class_name LeagueSeasonHistory
extends RefCounted


# {
#   責務: [available_years: 表示できる年を新しい順に返します]
#   処理: [1: 今年と履歴の正の年を重複なく集めます; 2: 降順に並べます]
#   引数: [state: リーグ進行の状態]
#   戻り値: [Array: 年の整数の配列]
# }
static func available_years(state: LeagueSeasonState) -> Array:
	var years: Array = [state.year]
	for entry: Variant in state.history:
		var year: int = _year_of(entry)
		if year > 0 and not years.has(year):
			years.append(year)
	years.sort()
	years.reverse()
	return years


# {
#   責務: [standings_for_year: 指定の年のリーグの順位表を返します]
#   処理: [1: 今年は現在の順位表にします; 2: 過去の年は履歴の順位表の複製にし、無ければ空にします]
#   引数: [state: リーグ進行の状態; league_name: リーグ名; year: 年]
#   戻り値: [Array: 順位行の配列]
# }
static func standings_for_year(state: LeagueSeasonState, league_name: String, year: int) -> Array:
	return standings_ref_for_year(state, league_name, year).duplicate(true)


# {
#   責務: [standings_ref_for_year: 指定の年のリーグの順位表を、複製せずに返します（読むだけの呼び出し元用）]
#   処理: [1: 今年は現在の順位表にします; 2: 過去の年は履歴の順位表をそのまま返し、無ければ空にします]
#   引数: [state: リーグ進行の状態; league_name: リーグ名; year: 年]
#   戻り値: [Array: 順位行の配列（呼び出し側は書き換えないこと）]
# }
static func standings_ref_for_year(state: LeagueSeasonState, league_name: String, year: int) -> Array:
	if year == state.year:
		return state.standings(league_name)
	var leagues: Variant = _history_entry(state, year).get("leagues", {})
	if not leagues is Dictionary:
		return []
	var league: Variant = (leagues as Dictionary).get(league_name, {})
	if not league is Dictionary:
		return []
	var table: Variant = (league as Dictionary).get("standings", [])
	return table as Array if table is Array else []


# {
#   責務: [promotion_events_for_year: 指定の年の入替戦の結果を返します]
#   処理: [1: 今年は現在の記録を複製します; 2: 過去の年は履歴の記録を複製し、無ければ空にします]
#   引数: [state: リーグ進行の状態; year: 年]
#   戻り値: [Array: 入替戦の結果の配列]
# }
static func promotion_events_for_year(state: LeagueSeasonState, year: int) -> Array:
	if year == state.year:
		return state.promotion_events.duplicate(true)
	var events: Variant = _history_entry(state, year).get("promotion_events", [])
	return (events as Array).duplicate(true) if events is Array else []


# {
#   責務: [entry_for_year: 指定の年の履歴を、読み取りのために返します]
#   処理: [1: 年が一致する最初の履歴を、そのまま返します（呼び出し側は書き換えず、返す値は複製します）]
#   引数: [state: リーグ進行の状態; year: 年]
#   戻り値: [Dictionary: 履歴（無ければ空）]
# }
static func entry_for_year(state: LeagueSeasonState, year: int) -> Dictionary:
	return _history_entry(state, year)


# {
#   責務: [_history_entry: 指定の年の履歴を返します]
#   処理: [1: 年が一致する最初の履歴を返し、無ければ空にします]
#   引数: [state: 状態; year: 年]
#   戻り値: [Dictionary: 履歴（無ければ空）]
# }
static func _history_entry(state: LeagueSeasonState, year: int) -> Dictionary:
	for entry: Variant in state.history:
		if _year_of(entry) == year:
			return entry as Dictionary
	return {}


# {
#   責務: [_year_of: 履歴の年を整数で返します]
#   処理: [1: 辞書でなければ0にし、yearの数値を整数にします]
#   引数: [entry: 履歴の値]
#   戻り値: [int: 年（読めなければ0）]
# }
static func _year_of(entry: Variant) -> int:
	if not entry is Dictionary:
		return 0
	return int(JsonValue.number((entry as Dictionary).get("year", 0), 0.0))
