# {
#   責務: [PracticeMatchPool: 練習試合の相手の候補を、キャンペーンの種・季・週から決定論的に選びます（同格・隣の階層・強敵の三つの内訳）]
#   フィールド: [CATEGORY_ORDER: 内訳を選ぶ固定の順番]
#   補足: [入力の並び順や辞書の順に結果が左右されないよう、チームIDの昇順に並べ直してから抽選します。同じチームは一週に一度だけ選びます。候補が足りない時は数を減らします（0除算や空の配列の添字を使いません）]
# }
class_name PracticeMatchPool
extends RefCounted

const CATEGORY_ORDER: Array[String] = ["same_tier", "adjacent_tier", "strong"]
const SUBSYSTEM_PREFIX: String = "practice_offer:"


# {
#   責務: [choose: 自クラブ以外の候補から、内訳ごとの数だけ相手を決定論的に選びます]
#   処理: [1: 候補を有効なもの（IDが空でなく、階層が整数、強さが有限で正）だけに絞り、IDの昇順にし、同じIDは一つにする; 2: 内訳の順に、まだ選ばれていない候補から内訳の条件に合うものを集める; 3: キャンペーンの種・季・週と内訳から作った乱数の流れで、内訳の数だけ取り出す; 4: 選んだ相手と内訳の組を順に返す]
#   引数: [club_id: 自クラブのID; own_tier: 自クラブの階層; own_strength: 自クラブの強さ; teams: 候補の辞書の一覧（team_id・tier・strengthを持つ）; rules: 練習試合の係数（内訳ごとの数を読む）; campaign_seed: キャンペーンの種; season: 季; week_index: 週（0開始）]
#   戻り値: [Array[Dictionary]: 一件ごとに team（選んだ候補の辞書）と category（内訳の名前）を持つ。候補が足りなければ少ない]
# }
static func choose(club_id: String, own_tier: int, own_strength: float, teams: Array, rules: PracticeMatchRules, campaign_seed: int, season: int, week_index: int) -> Array[Dictionary]:
	var pool: Array[Dictionary] = _valid_sorted(club_id, teams)
	var used: Dictionary = {}
	var chosen: Array[Dictionary] = []
	for category: String in CATEGORY_ORDER:
		var candidates: Array[Dictionary] = []
		for team: Dictionary in pool:
			if used.has(str(team["team_id"])):
				continue
			if _matches(category, team, own_tier, own_strength):
				candidates.append(team)
		var rng: RandomNumberGenerator = CampaignRandomStream.create(campaign_seed, season, week_index, StringName(SUBSYSTEM_PREFIX + category))
		var wanted: int = mini(rules.offer_count(category), candidates.size())
		for _draw: int in range(wanted):
			var index: int = rng.randi_range(0, candidates.size() - 1)
			var picked: Dictionary = candidates[index]
			candidates.remove_at(index)
			used[str(picked["team_id"])] = true
			chosen.append({"team": picked, "category": category})
	return chosen


# {
#   責務: [_valid_sorted: 候補の一覧から有効な辞書だけを、チームIDの昇順・重複なしで作ります]
#   処理: [1: 辞書でない・IDが空・階層が整数でない・強さが有限で正でないものを除く; 2: 自クラブのIDを除く; 3: 同じIDの二件目以降を除く; 4: IDの昇順に並べる]
#   引数: [club_id: 自クラブのID; teams: 候補の辞書の一覧]
#   戻り値: [Array[Dictionary]: 有効な候補（team_id・tier・strength を正規化して持つ）]
# }
static func _valid_sorted(club_id: String, teams: Array) -> Array[Dictionary]:
	var seen: Dictionary = {}
	var result: Array[Dictionary] = []
	for item: Variant in teams:
		if not item is Dictionary:
			continue
		var data: Dictionary = item as Dictionary
		var team_id: String = str(data.get("team_id", ""))
		if team_id.is_empty() or team_id == club_id or seen.has(team_id):
			continue
		var tier_value: Variant = data.get("tier")
		if not (tier_value is int or (tier_value is float and is_finite(tier_value as float) and (tier_value as float) == floorf(tier_value as float))):
			continue
		var strength_value: Variant = data.get("strength")
		if not (strength_value is float or strength_value is int) or not is_finite(PracticeMatchRules.real_of(strength_value)) or PracticeMatchRules.real_of(strength_value) <= 0.0:
			continue
		seen[team_id] = true
		result.append({"team_id": team_id, "tier": PracticeMatchRules.whole_of(tier_value), "strength": PracticeMatchRules.real_of(strength_value)})
	result.sort_custom(func(left: Dictionary, right: Dictionary) -> bool: return str(left["team_id"]) < str(right["team_id"]))
	return result


# {
#   責務: [_matches: 候補が内訳の条件に合うかを確かめます]
#   処理: [1: 同格は階層が自クラブと同じ; 2: 隣の階層は階層の差が1; 3: 強敵は強さが自クラブ以上（自クラブが0以下なら全ての正の強さ）]
#   引数: [category: 内訳の名前; team: 有効な候補; own_tier: 自クラブの階層; own_strength: 自クラブの強さ]
#   戻り値: [bool: 条件に合えばtrue]
# }
static func _matches(category: String, team: Dictionary, own_tier: int, own_strength: float) -> bool:
	var tier: int = PracticeMatchRules.whole_of(team["tier"])
	if category == "same_tier":
		return tier == own_tier
	if category == "adjacent_tier":
		return absi(tier - own_tier) == 1
	if category == "strong":
		return own_strength <= 0.0 or PracticeMatchRules.real_of(team["strength"]) >= own_strength
	return false
