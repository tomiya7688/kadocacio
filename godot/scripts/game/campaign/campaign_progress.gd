# {
#   責務: [CampaignProgress: 利用者のクラブの長期の記録（最高の階層・階層ごとの最高順位・カップの最高の回戦・昇降格・完了した季・主要な優勝・前回のカップ優勝・所属の履歴）を保持します]
#   フィールド: [highest_tier_reached: 到達した最も高い階層（1が最上位、0は未到達）; best_league_rank_by_tier: 階層の文字列から最高順位（0は無し）; cup_best_round_by_competition: カップIDから最高の回戦（0は無し）; promotions: 昇格の記録の配列; relegations: 降格の記録の配列; seasons_completed: 締めた季の数; major_titles: 最上位リーグの優勝の記録の配列; cup_winners: カップIDから直近の優勝チームID; membership_history: 季ごとの所属の記録の配列]
#   補足: [保存は to_dict と from_dict で行います。数値は読み直しで整数に戻し、辞書の並び順には依存しません]
# }
class_name CampaignProgress
extends RefCounted

var highest_tier_reached: int = 0
var best_league_rank_by_tier: Dictionary = {}
var cup_best_round_by_competition: Dictionary = {}
var promotions: Array = []
var relegations: Array = []
var seasons_completed: int = 0
var major_titles: Array = []
var cup_winners: Dictionary = {}
var membership_history: Array = []


# {
#   責務: [is_default: 記録が初期の空の状態かを返します（保存項目を書くかどうかの判定に使います）]
#   処理: [1: 数と一覧と辞書が全て空・0なら true を返す]
#   引数: []
#   戻り値: [bool: 初期の状態ならtrue]
# }
func is_default() -> bool:
	return highest_tier_reached == 0 and best_league_rank_by_tier.is_empty() and cup_best_round_by_competition.is_empty() and promotions.is_empty() and relegations.is_empty() and seasons_completed == 0 and major_titles.is_empty() and cup_winners.is_empty() and membership_history.is_empty()


# {
#   責務: [copy: 記録の独立した複製を作ります]
#   処理: [1: 保存の形へ変換してから読み直す（参照を共有しない）]
#   引数: []
#   戻り値: [CampaignProgress: 元と共有しない新しい記録]
# }
func copy() -> CampaignProgress:
	var result: CampaignProgress = from_dict(to_dict())["progress"] as CampaignProgress
	return result


# {
#   責務: [to_dict: 記録を保存用の辞書にします]
#   処理: [1: 数と辞書は複製して写す; 2: 一覧は深く複製する]
#   引数: []
#   戻り値: [Dictionary: 保存用の辞書（JSONへ書ける型だけを使う）]
# }
func to_dict() -> Dictionary:
	return {
		"highest_tier_reached": highest_tier_reached,
		"best_league_rank_by_tier": best_league_rank_by_tier.duplicate(true),
		"cup_best_round_by_competition": cup_best_round_by_competition.duplicate(true),
		"promotions": promotions.duplicate(true),
		"relegations": relegations.duplicate(true),
		"seasons_completed": seasons_completed,
		"major_titles": major_titles.duplicate(true),
		"cup_winners": cup_winners.duplicate(true),
		"membership_history": membership_history.duplicate(true),
	}


# {
#   責務: [from_dict: 保存用の辞書から記録を作ります（型と範囲を検証し、数値は整数に戻します）]
#   処理: [1: 未知のキーと必須の型を確かめる; 2: 整数の項目を整数に戻す（負の値は拒否）; 3: 一覧と辞書の中の値の型を確かめる; 4: 全て正しい時だけ作る]
#   引数: [value: 保存の辞書（欠けた項目は既定値として読む）]
#   戻り値: [Dictionary: {ok: bool, progress: CampaignProgress（失敗時は null）, error: String}]
#   エラー: [オブジェクトでない; 整数でない値; 未知のキー; 一覧の中身が辞書でない]
# }
static func from_dict(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return _failure("campaign_progressがオブジェクトではありません")
	var data: Dictionary = value as Dictionary
	var allowed: Array = ["highest_tier_reached", "best_league_rank_by_tier", "cup_best_round_by_competition", "promotions", "relegations", "seasons_completed", "major_titles", "cup_winners", "membership_history"]
	for key: Variant in data.keys():
		if not allowed.has(str(key)):
			return _failure("campaign_progressに未知のキーがあります: " + str(key))
	var progress: CampaignProgress = CampaignProgress.new()
	var tier: Variant = _non_negative(data.get("highest_tier_reached", 0))
	var seasons: Variant = _non_negative(data.get("seasons_completed", 0))
	if tier == null or seasons == null:
		return _failure("campaign_progressの整数の項目が不正です")
	progress.highest_tier_reached = tier as int
	progress.seasons_completed = seasons as int
	for key: String in ["best_league_rank_by_tier", "cup_best_round_by_competition", "cup_winners"]:
		var section: Variant = data.get(key, {})
		if not section is Dictionary:
			return _failure(key + "がオブジェクトではありません")
		for inner_key: Variant in (section as Dictionary).keys():
			var inner: Variant = (section as Dictionary)[inner_key]
			if key == "cup_winners":
				if not inner is String:
					return _failure("cup_winnersの値が文字列ではありません")
				continue
			if _non_negative(inner) == null:
				return _failure(key + "の値が整数ではありません")
		var copied: Dictionary = {}
		for inner_key: Variant in (section as Dictionary).keys():
			copied[str(inner_key)] = (section as Dictionary)[inner_key] if key == "cup_winners" else _non_negative((section as Dictionary)[inner_key])
		match key:
			"best_league_rank_by_tier":
				progress.best_league_rank_by_tier = copied
			"cup_best_round_by_competition":
				progress.cup_best_round_by_competition = copied
			_:
				progress.cup_winners = copied
	for key: String in ["promotions", "relegations", "major_titles", "membership_history"]:
		var list: Variant = data.get(key, [])
		if not list is Array:
			return _failure(key + "が配列ではありません")
		var items: Array = []
		for item_value: Variant in list as Array:
			var normalized: Dictionary = _normalize_item(key, item_value)
			if normalized.is_empty():
				return _failure(key + "の中身が不正です")
			items.append(normalized)
		match key:
			"promotions":
				progress.promotions = items
			"relegations":
				progress.relegations = items
			"major_titles":
				progress.major_titles = items
			_:
				progress.membership_history = items
	return {"ok": true, "progress": progress, "error": ""}


# {
#   責務: [record_season: 締めた季の結果（クラブの階層・順位・昇降格・カップの回戦・所属）を記録に足します]
#   処理: [1: 締めた季の数を1増やす; 2: 最も高い階層と階層ごとの最高順位を更新する; 3: 昇格・降格・最上位の優勝を記録する; 4: カップの最高の回戦を更新する; 5: 所属の履歴を足す]
#   引数: [season: 締めた季; club_tier: クラブの階層; club_rank: 階層の中の順位; club_league: クラブの大会ID; moved_to: 次の季の大会ID（変わらなければ空）; moved_up: 昇格ならtrue（降格ならfalse。moved_toが空なら無視）; cup_rounds: カップIDからクラブが戦った最高の回戦; champion: 最上位リーグの優勝ならtrue; memberships: 締めた季の所属（チームIDから大会ID）]
#   戻り値: [void: 記録を書き換えます]
#   副作用: [この記録の内容だけを変えます]
# }
func record_season(season: int, club_tier: int, club_rank: int, club_league: String, moved_to: String, moved_up: bool, cup_rounds: Dictionary, champion: bool, memberships: Dictionary) -> void:
	seasons_completed += 1
	if highest_tier_reached == 0 or club_tier < highest_tier_reached:
		highest_tier_reached = club_tier
	var tier_key: String = str(club_tier)
	var best: int = JsonValue.integer(best_league_rank_by_tier.get(tier_key, 0))
	if best == 0 or club_rank < best:
		best_league_rank_by_tier[tier_key] = club_rank
	if not moved_to.is_empty() and moved_to != club_league:
		var entry: Dictionary = {"season": season, "from": club_league, "to": moved_to}
		if moved_up:
			promotions.append(entry)
		else:
			relegations.append(entry)
	if champion:
		major_titles.append({"season": season, "competition_id": club_league})
	for cup_id: Variant in cup_rounds.keys():
		var round_value: int = JsonValue.integer(cup_rounds[cup_id])
		if round_value > JsonValue.integer(cup_best_round_by_competition.get(str(cup_id), 0)):
			cup_best_round_by_competition[str(cup_id)] = round_value
	var snapshot: Dictionary = {}
	for team_value: Variant in memberships.keys():
		snapshot[str(team_value)] = str(memberships[team_value])
	membership_history.append({"season": season, "memberships": snapshot})


# {
#   責務: [_normalize_item: 記録の一件を、読み直しで型が変わらない形（整数・文字列）にそろえます]
#   処理: [1: 季が整数か確かめる; 2: 項目の種類ごとに必要な文字列・辞書の型を確かめる; 3: 整数と文字列に写した新しい辞書を返す]
#   引数: [key: 記録の種類（promotions・relegations・major_titles・membership_history）; value: 一件の値]
#   戻り値: [Dictionary: 正しい時は型をそろえた辞書。不正なら空の辞書]
# }
static func _normalize_item(key: String, value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	var item: Dictionary = value as Dictionary
	var season: Variant = _non_negative(item.get("season"))
	if season == null:
		return {}
	match key:
		"promotions", "relegations":
			if not item.get("from") is String or not item.get("to") is String:
				return {}
			return {"season": season, "from": str(item["from"]), "to": str(item["to"])}
		"major_titles":
			if not item.get("competition_id") is String:
				return {}
			return {"season": season, "competition_id": str(item["competition_id"])}
		_:
			if not item.get("memberships") is Dictionary:
				return {}
			var memberships: Dictionary = {}
			for team_value: Variant in (item["memberships"] as Dictionary).keys():
				var league_value: Variant = (item["memberships"] as Dictionary)[team_value]
				if not league_value is String:
					return {}
				memberships[str(team_value)] = str(league_value)
			return {"season": season, "memberships": memberships}


# {
#   責務: [_non_negative: 0以上の整数として読める値を int で返し、そうでなければ null を返します]
#   処理: [1: JsonValue で整数か確かめる; 2: 0未満は拒否する; 3: int に変換する]
#   引数: [value: 検査する値]
#   戻り値: [Variant: int（0以上の整数）または null]
# }
static func _non_negative(value: Variant) -> Variant:
	if not JsonValue.integer_valid(value):
		return null
	var number: int = JsonValue.integer(value)
	if number < 0:
		return null
	return number


# {
#   責務: [_failure: 失敗の結果を作ります]
#   処理: [1: ok を偽、progress を null にして理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: {ok: false, progress: null, error: 理由}]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "progress": null, "error": message}
