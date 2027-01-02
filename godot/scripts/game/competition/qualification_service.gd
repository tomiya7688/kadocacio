# {
#   責務: [QualificationService: カップの参加資格の式を、順位表と過去の優勝の記録に当てはめて参加チームを求めます]
#   フィールド: []
#   補足: [式は CampaignCompetitionRules で検証済みの前提です。結果はチームIDの昇順で、辞書や並び順に依存しません]
# }
class_name QualificationService
extends RefCounted


# {
#   責務: [qualified_teams: 参加資格の式に合うチームのIDを昇順で返します]
#   処理: [1: 順位表からチームごとの所属大会・順位・階層を作る; 2: 全チームについて式を当てはめる; 3: 合うチームを重複なく昇順に並べる]
#   引数: [rule: 参加資格の式; history: {tier_by_competition: 大会IDから階層, previous_winners: カップIDから前回優勝のチームID}; standings: 大会IDから順位表（順位の高い順の行の配列。各行は team_id を持つ）]
#   戻り値: [Array[String]: 参加チームのIDの昇順の一覧]
#   補足: [同じチームが複数の大会の順位表にあっても、所属は1つだけに決まる前提です（重複は PromotionService の検証で拒否）]
# }
static func qualified_teams(rule: Dictionary, history: Dictionary, standings: Dictionary) -> Array[String]:
	var placement: Dictionary = _placement(standings)
	var tiers: Dictionary = history.get("tier_by_competition", {}) as Dictionary
	var winners: Dictionary = history.get("previous_winners", {}) as Dictionary
	var result: Array[String] = []
	var candidates: Array = placement.keys()
	candidates.sort()
	for team_value: Variant in candidates:
		var team_id: String = str(team_value)
		if _matches(rule, team_id, placement, tiers, winners):
			result.append(team_id)
	return result


# {
#   責務: [_placement: 順位表から、チームIDごとの所属大会と順位（1始まり）を作ります]
#   処理: [1: 大会ごとの行を順に読む; 2: 行の順番を順位として記録する]
#   引数: [standings: 大会IDから順位表の配列]
#   戻り値: [Dictionary: チームIDから {competition_id, rank} の辞書]
# }
static func _placement(standings: Dictionary) -> Dictionary:
	var placement: Dictionary = {}
	var competitions: Array = standings.keys()
	competitions.sort()
	for competition_value: Variant in competitions:
		var rows: Array = standings[competition_value] as Array
		for index: int in rows.size():
			var team_id: String = str((rows[index] as Dictionary).get("team_id", ""))
			if team_id.is_empty() or placement.has(team_id):
				continue
			placement[team_id] = {"competition_id": str(competition_value), "rank": index + 1}
	return placement


# {
#   責務: [_matches: チームが一つの式に合うかを、再帰的に調べます]
#   処理: [1: all は全ての子が合う時; 2: any は一つでも合う時; 3: league_rank_at_most は所属の順位が指定以下の時; 4: previous_cup_winner は前回優勝のチームの時; 5: tier_at_most は所属の階層が指定以下の時]
#   引数: [rule: 式; team_id: 調べるチームID; placement: _placement の結果; tiers: 大会の階層; winners: カップの前回優勝]
#   戻り値: [bool: 合えばtrue]
# }
static func _matches(rule: Dictionary, team_id: String, placement: Dictionary, tiers: Dictionary, winners: Dictionary) -> bool:
	var key: String = str(rule.keys()[0])
	var value: Variant = rule[key]
	var place: Dictionary = placement.get(team_id, {}) as Dictionary
	match key:
		"all":
			for child: Variant in value as Array:
				if not _matches(child as Dictionary, team_id, placement, tiers, winners):
					return false
			return true
		"any":
			for child: Variant in value as Array:
				if _matches(child as Dictionary, team_id, placement, tiers, winners):
					return true
			return false
		"league_rank_at_most":
			var spec: Dictionary = value as Dictionary
			if str(place.get("competition_id", "")) != str(spec["competition_id"]):
				return false
			return JsonValue.integer(place.get("rank", 0)) >= 1 and JsonValue.integer(place["rank"]) <= JsonValue.integer(spec["rank"])
		"previous_cup_winner":
			var cup_id: String = str((value as Dictionary)["competition_id"])
			return str(winners.get(cup_id, "")) == team_id and not team_id.is_empty()
		"tier_at_most":
			if place.is_empty():
				return false
			var tier: int = JsonValue.integer(tiers.get(str(place["competition_id"]), 0))
			return tier >= 1 and tier <= JsonValue.integer(value)
		_:
			return false
