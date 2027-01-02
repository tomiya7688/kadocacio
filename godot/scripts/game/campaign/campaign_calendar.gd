# {
#   責務: [CampaignCalendar: 既存のリーグ状態の日程から、キャンペーンの週に対応する公式戦を読み取る小さなカレンダーです。日程は作らず、読むだけです]
#   フィールド: [_league: 読み取り元のリーグ状態（日程と試合の完了を持つ）]
#   補足: [週は日の1始まりで7日ずつ区切ります（1〜7日が週0、8〜14日が週1）。キャンペーンの季はリーグの年と対応させます]
# }
class_name CampaignCalendar
extends RefCounted

const DAYS_PER_WEEK: int = 7

var _league: LeagueSeasonState = null


# {
#   責務: [_init: 読み取り元のリーグ状態を受け取ります]
#   処理: [1: リーグ状態を保持する（日程は作らない）]
#   引数: [league: 既存のリーグ状態（日程の取得元）]
#   戻り値: [void: 状態だけを作ります]
# }
func _init(league: LeagueSeasonState) -> void:
	_league = league


# {
#   責務: [weeks_per_season: 1シーズン（1年）の週数を返します（リーグの1年の日数を7日の週で区切った数）]
#   処理: [1: リーグの1年の日数を週の日数で割り、切り捨てる]
#   引数: []
#   戻り値: [int: 1シーズンの週数（現行は52）]
#   補足: [年齢の週への換算（選手の成長）に使います。週の区切りは week_of_day と同じです]
# }
static func weeks_per_season() -> int:
	return floori(float(LeagueSeasonProgress.YEAR_DAYS) / float(DAYS_PER_WEEK))


# {
#   責務: [week_of_day: リーグの日（1始まり）がキャンペーンのどの週に入るかを返します]
#   処理: [1: 1未満の日は週なしとして-1を返す; 2: 日から1を引き、7日で割った商を返す]
#   引数: [day: リーグの日]
#   戻り値: [int: 週の番号（0開始）。週なしは-1]
# }
static func week_of_day(day: int) -> int:
	if day < 1:
		return -1
	# 7日ごとの区切りを実数で割って切り捨てます（整数除算の警告を避けるため）。
	return floori(float(day - 1) / float(DAYS_PER_WEEK))


# {
#   責務: [official_fixture_id: 指定の季と週までに残っている、クラブの未消化の公式戦のうち一番早いものを返します。消化しきれない試合は翌週へ繰り越されます]
#   処理: [1: リーグ状態が無い・クラブ名が空・週が負なら空を返す; 2: 未消化で同じ季・自クラブの試合のうち、週が指定の週以下のものを集める; 3: 日が早いものを選び、同じ日はIDの順で早いものを選ぶ; 4: 候補が無ければ空を返す]
#   引数: [season: キャンペーンの季（リーグの年と同じ値）; week_index: 季の中の週（0開始）。この週までに残った試合を対象にする; club_id: クラブのチームID]
#   戻り値: [String: 公式戦のID。無ければ空文字]
#   補足: [同じ週に2試合あっても、日とIDの順で1試合ずつ返します。前の週に消化できなかった試合も、指定の週以下なので次に返されます]
# }
func official_fixture_id(season: int, week_index: int, club_id: String) -> String:
	if _league == null or club_id.is_empty() or week_index < 0:
		return ""
	var found: bool = false
	var best_id: String = ""
	var best_day: int = 0
	for fixture_value: Variant in _league.fixtures:
		var fixture: Dictionary = fixture_value as Dictionary
		# 既に消化した試合は、今後の公式戦の候補ではありません。
		if fixture.get("played", false) == true:
			continue
		if int(JsonValue.number(fixture.get("year", 0), 0.0)) != season:
			continue
		var day: int = int(JsonValue.number(fixture.get("day", 0), 0.0))
		# 日が1未満の試合は週が無いため、選びません。指定の週より後の試合もまだ対象外です。
		var week: int = week_of_day(day)
		if week < 0 or week > week_index:
			continue
		if str(fixture.get("home_id", "")) != club_id and str(fixture.get("away_id", "")) != club_id:
			continue
		var fixture_id: String = str(fixture.get("id", ""))
		# 日が早いものを優先し、同じ日ならIDの文字列順で決めます（日程の並び順に依存しないため）。
		if not found or day < best_day or (day == best_day and fixture_id < best_id):
			found = true
			best_day = day
			best_id = fixture_id
	return best_id if found else ""
