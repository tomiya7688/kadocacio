# {
#   責務: [LeagueStressFixtures: 負荷試験の仮想の対戦表（90試合など）を、Python版 build_fixtures と同じ並びと同じ項目で作ります]
#   補足: [チームの選択肢は id と name を持つ辞書の配列です。対戦の組は選択肢を循環させて決め、同じチームの組になったら次のチームへずらします]
# }
class_name LeagueStressFixtures
extends RefCounted

const ROUND: int = 1
const FIXTURE_TYPE: String = "REGULAR"
const COMPETITION_LABEL: String = "90試合同時実行テスト"


# {
#   責務: [build: 試合数ぶんの仮想の対戦表を作ります]
#   処理: [1: 選択肢が2つ未満なら空の配列を返す; 2: 対戦の組を循環させて選ぶ; 3: 同じチームの組は次のチームへずらす; 4: 試合の項目を Python 版と同じ名前で入れる]
#   引数: [choices: チームの選択肢（id と name を持つ辞書の配列）; match_count: 試合数; year: 年度; day: 日; league: リーグ名]
#   戻り値: [Array: 対戦表（試合の辞書の配列）。選択肢が2つ未満の時は空（呼び出し側で件数を確かめること）]
# }
static func build(choices: Array, match_count: int, year: int, day: int, league: String) -> Array:
	var fixtures: Array = []
	if choices.size() < 2:
		return fixtures
	var count: int = choices.size()
	for index: int in range(match_count):
		var home: Dictionary = choices[(index * 2) % count] as Dictionary
		var away: Dictionary = choices[(index * 2 + 1) % count] as Dictionary
		if str(home["id"]) == str(away["id"]):
			away = choices[(index * 2 + 2) % count] as Dictionary
		fixtures.append({
			"id": "stress90:%03d" % (index + 1),
			"year": year,
			"league": league,
			"round": ROUND,
			"day": day,
			"home_id": str(home["id"]),
			"away_id": str(away["id"]),
			"home_name": str(home["name"]),
			"away_name": str(away["name"]),
			"fixture_type": FIXTURE_TYPE,
			"competition_label": COMPETITION_LABEL,
			"played": false,
			"home_score": null,
			"away_score": null,
			"watched": false,
		})
	return fixtures
