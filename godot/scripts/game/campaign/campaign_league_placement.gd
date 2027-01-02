# {
#   責務: [CampaignLeaguePlacement: 新規クラブを最下位の階層へ入れる時の所属と、入れ替えるクラブを決めます（クラブの数を保つ決まり）]
#   補足: [決まり: 配布チームをチームIDの昇順に並べ、先頭から大会の合計数（18）を取ってリーグを作る（所属の割り当ては PromotionService.initial_memberships と同じ順）。最下位の階層の中でチームIDが最も大きいクラブを入れ替えの相手にし、新規クラブを同じ階層へ入れる。入れ替えで外れたクラブは配布データのまま残し、キャンペーンのリーグには入れない]
# }
class_name CampaignLeaguePlacement
extends RefCounted


# {
#   責務: [plan: 新規クラブの所属と入れ替えるクラブを決めます（配布チームは変えません）]
#   処理: [1: 配布チームのIDを昇順に並べ、重複と件数（大会の合計以上）を確かめる; 2: 先頭から大会の合計数を取り、大会の順に所属を割り当てる; 3: 最下位の大会の中でIDが最も大きいクラブを入れ替えの相手にする; 4: 相手を外し、新規クラブを最下位の大会へ入れる]
#   引数: [rules: 大会の設定（CampaignCompetitionRules）; pool_ids: 配布チームのIDの一覧（重複なし）; new_team_id: 新規クラブのID; start_tier: 開始の階層（最下位の階層の番号と一致すること）]
#   戻り値: [Dictionary: ok（成功の真偽）・kept_ids（キャンペーンに残す配布チームのID）・bottom_ids（最下位の大会に元々いた配布チームのID。入れ替えで外すクラブを含む。基準の強さに使う）・memberships（全チームのIDから大会IDへの所属。新規クラブを含む）・replaced_id（入れ替えで外したID）・league_id（新規クラブの大会ID）・error]
#   副作用: [無し]
# }
static func plan(rules: CampaignCompetitionRules, pool_ids: Array[String], new_team_id: String, start_tier: int) -> Dictionary:
	if rules.leagues.is_empty():
		return _failure("大会の設定に階層がありません")
	var bottom: Dictionary = rules.leagues[rules.leagues.size() - 1]
	if JsonValue.integer(bottom["tier"]) != start_tier:
		return _failure("開始の階層が最下位の階層と一致しません")
	var total: int = rules.total_teams()
	var sorted: Array[String] = pool_ids.duplicate()
	sorted.sort()
	for index: int in range(1, sorted.size()):
		if sorted[index] == sorted[index - 1]:
			return _failure("配布チームのIDが重複しています: " + sorted[index])
	if sorted.size() < total:
		return _failure("配布チームが足りません: %d件（必要は%d件）" % [sorted.size(), total])
	if new_team_id.is_empty() or sorted.has(new_team_id):
		return _failure("新規クラブのIDが空か、配布チームと重なっています")
	var league: Array[String] = sorted.slice(0, total)
	var memberships: Dictionary = {}
	var cursor: int = 0
	for definition: Dictionary in rules.leagues:
		for index: int in JsonValue.integer(definition["teams"]):
			memberships[league[cursor]] = str(definition["id"])
			cursor += 1
	# 最下位の階層のクラブのうち、IDが最も大きいクラブを入れ替えの相手にします（league は昇順なので末尾）。
	var replaced: String = ""
	var bottom_ids: Array[String] = []
	for team_id: String in league:
		if str(memberships[team_id]) == str(bottom["id"]):
			replaced = team_id
			bottom_ids.append(team_id)
	memberships.erase(replaced)
	var kept: Array[String] = []
	for team_id: String in league:
		if team_id != replaced:
			kept.append(team_id)
	memberships[new_team_id] = str(bottom["id"])
	return {"ok": true, "kept_ids": kept, "bottom_ids": bottom_ids, "memberships": memberships, "replaced_id": replaced, "league_id": str(bottom["id"]), "error": ""}


# {
#   責務: [_failure: 失敗の結果を作ります]
#   処理: [1: ok を偽にし、理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: ok・kept_ids・memberships・replaced_id・league_id・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "kept_ids": [], "bottom_ids": [], "memberships": {}, "replaced_id": "", "league_id": "", "error": message}
