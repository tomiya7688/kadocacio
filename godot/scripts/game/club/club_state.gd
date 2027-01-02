# {
#   責務: [ClubState: クラブの経営の状態（支持率・規模・年間予算・契約の額・オファーの確保・季の収支・目標順位・反映済みの試合）を保持し、CampaignStateのclub_stateの中の自分の項目へ読み書きします]
#   フィールド: [SECTION_KEY: club_state の中で自分の項目を置く鍵; FORMAT_VERSION: 項目の版; club_id: クラブのチームID; supporter_rating: 支持率（0〜100の実数）; club_scale: クラブ規模（1〜5の整数）; annual_budget: 年間予算（整数）; committed_salary: 契約済みの年俸の合計（整数）; cash_reserved_for_offers: オファーのために確保した額の合計（整数、offer_reservesの合計と一致）; offer_reserves: オファーIDから確保額への辞書; season_income: 今季の収入の合計（整数）; season_expense: 今季の支出の合計（整数）; target_finish_rank: 目標順位（1以上）; applied_match_ids: 今季に支持率と収入を反映した公式戦のID; last_closed_season: 最後に締めた季（0は未締め）]
#   処理概要: [available_budget: 予算から契約とオファーの確保を引いた額を返す; to_section: 保存用の辞書を作る; from_section: 保存の辞書から読み、項目が無い時は既定値にする]
#   補足: [保存の形式は club_state の中の SECTION_KEY の辞書です。項目の無い古い保存は既定値で読みます。数値は読み直しても整数・実数の型が揃うように読みます]
# }
class_name ClubState
extends RefCounted

const SECTION_KEY: String = "club_economy"
const FORMAT_VERSION: int = 1

var club_id: String = ""
var supporter_rating: float = 50.0
var club_scale: int = 3
var annual_budget: int = 0
var committed_salary: int = 0
var cash_reserved_for_offers: int = 0
var offer_reserves: Dictionary = {}
var season_income: int = 0
var season_expense: int = 0
var target_finish_rank: int = 8
var applied_match_ids: Array[String] = []
var last_closed_season: int = 0


# {
#   責務: [available_budget: 今の契約とオファーの確保を考えた、まだ使える予算を返します]
#   処理: [1: 年間予算から契約の合計を引く; 2: オファーの確保の合計を引く]
#   引数: []
#   戻り値: [int: 使える予算（負になりうる。負の時は新しい契約を拒否します）]
# }
func available_budget() -> int:
	return annual_budget - committed_salary - cash_reserved_for_offers


# {
#   責務: [copy: 状態の独立した複製を作ります（辞書と配列の中身も複製します）]
#   処理: [1: 単純な値を写す; 2: オファーの確保と反映済みの試合IDを一件ずつ写す]
#   引数: []
#   戻り値: [ClubState: 元と共有しない新しい状態]
# }
func copy() -> ClubState:
	var result: ClubState = ClubState.new()
	result.club_id = club_id
	result.supporter_rating = supporter_rating
	result.club_scale = club_scale
	result.annual_budget = annual_budget
	result.committed_salary = committed_salary
	result.cash_reserved_for_offers = cash_reserved_for_offers
	result.offer_reserves = offer_reserves.duplicate(true)
	result.season_income = season_income
	result.season_expense = season_expense
	result.target_finish_rank = target_finish_rank
	for match_id: String in applied_match_ids:
		result.applied_match_ids.append(match_id)
	result.last_closed_season = last_closed_season
	return result


# {
#   責務: [to_section: 自分の項目を保存用の辞書にします]
#   処理: [1: 全ての項目を型どおりの値で入れる（整数は整数、支持率は実数）; 2: 反映済みの試合IDを配列にする]
#   引数: []
#   戻り値: [Dictionary: club_state の SECTION_KEY の中身]
# }
func to_section() -> Dictionary:
	var matches: Array = []
	for match_id: String in applied_match_ids:
		matches.append(match_id)
	return {
		"format_version": FORMAT_VERSION,
		"club_id": club_id,
		"supporter_rating": supporter_rating,
		"club_scale": club_scale,
		"annual_budget": annual_budget,
		"committed_salary": committed_salary,
		"cash_reserved_for_offers": cash_reserved_for_offers,
		"offer_reserves": offer_reserves.duplicate(true),
		"season_income": season_income,
		"season_expense": season_expense,
		"target_finish_rank": target_finish_rank,
		"applied_match_ids": matches,
		"last_closed_season": last_closed_season,
	}


# {
#   責務: [from_section: 保存の辞書から経営の状態を読みます。項目が無い時は既定値、値が不正な時は失敗にします]
#   処理: [1: 辞書が無い（null）なら既定値の状態を作る; 2: 版とクラブIDを確かめる; 3: 項目ごとに、無ければ既定値、あれば型と範囲を確かめて読む; 4: オファーの確保の合計が保存の値と一致するか確かめる; 5: 全て通った時だけ状態を返す]
#   引数: [section: club_state の SECTION_KEY の値（null・辞書のいずれか）; expected_club_id: キャンペーンのクラブID; rules: 既定値と範囲の係数]
#   戻り値: [Dictionary: ok（成功の真偽）・club（成功時の状態、失敗時はnull）・error（失敗の理由）]
#   エラー: [辞書でない; 版が違う; クラブIDが違う; 支持率・規模・予算・額の範囲外または型違い; 確保の合計の不一致]
#   副作用: [無し（新しい状態を返すだけです）]
# }
static func from_section(section: Variant, expected_club_id: String, rules: ClubEconomyRules) -> Dictionary:
	var club: ClubState = ClubState.new()
	club.club_id = expected_club_id
	club.supporter_rating = rules.supporter_initial
	club.club_scale = rules.scale_initial
	club.target_finish_rank = rules.default_target_finish_rank
	club.annual_budget = ClubEconomyService.budget_for(rules, club.club_scale, club.supporter_rating)
	if section == null:
		return _ok(club)
	if not section is Dictionary:
		return _failure("club_economyの項目が辞書ではありません")
	var data: Dictionary = section as Dictionary
	var version: Variant = _whole(data.get("format_version", FORMAT_VERSION))
	if version != FORMAT_VERSION:
		return _failure("club_economyの版が対応していません")
	if data.has("club_id") and data["club_id"] != expected_club_id:
		return _failure("club_economyのクラブIDがキャンペーンと一致しません")
	var error: String = club._read_values(data, rules)
	if not error.is_empty():
		return _failure(error)
	# 予算が保存に無い古い保存は、読んだ規模と支持率から既定の式で求めます。
	if not data.has("annual_budget"):
		club.annual_budget = ClubEconomyService.budget_for(rules, club.club_scale, club.supporter_rating)
	return _ok(club)


# {
#   責務: [_read_values: 保存の辞書の各項目を、無ければ既定値のまま、あれば検証して状態へ入れます]
#   処理: [1: 支持率の実数と範囲を読む; 2: 規模・予算・契約・季の収支・目標順位の整数を読み範囲を確かめる; 3: オファーの確保を読み、正の整数か確かめて合計を作る; 4: 保存の確保の合計と照合する; 5: 反映済みの試合IDを文字列の一覧として読み、重複を拒否する; 6: 締めた季を読む]
#   引数: [data: 保存の辞書; rules: 係数]
#   戻り値: [String: 失敗の理由（成功時は空文字）]
#   副作用: [成功した時だけ自分の項目を書き換えます]
# }
func _read_values(data: Dictionary, rules: ClubEconomyRules) -> String:
	if data.has("supporter_rating"):
		var rating: Variant = _real(data["supporter_rating"])
		if rating == null or (rating as float) < rules.supporter_min or (rating as float) > rules.supporter_max:
			return "支持率が範囲外か数値ではありません"
		supporter_rating = rating as float
	if data.has("club_scale"):
		var scale_value: Variant = _whole(data["club_scale"])
		if scale_value == null or (scale_value as int) < rules.scale_min or (scale_value as int) > rules.scale_max:
			return "クラブ規模が範囲外です"
		club_scale = scale_value as int
	var integers: Dictionary = {}
	for key: String in ["annual_budget", "committed_salary", "cash_reserved_for_offers", "season_income", "season_expense", "last_closed_season"]:
		if data.has(key):
			var value: Variant = _whole(data[key])
			if value == null or (value as int) < 0:
				return key + "は0以上の整数で保存されている必要があります"
			integers[key] = value as int
	if data.has("target_finish_rank"):
		var target: Variant = _whole(data["target_finish_rank"])
		if target == null or (target as int) < 1:
			return "target_finish_rankは1以上の整数で保存されている必要があります"
		target_finish_rank = target as int
	if integers.has("annual_budget"):
		annual_budget = integers["annual_budget"] as int
	if integers.has("committed_salary"):
		committed_salary = integers["committed_salary"] as int
	if integers.has("season_income"):
		season_income = integers["season_income"] as int
	if integers.has("season_expense"):
		season_expense = integers["season_expense"] as int
	if integers.has("last_closed_season"):
		last_closed_season = integers["last_closed_season"] as int
	var error: String = _read_reserves(data, integers)
	if not error.is_empty():
		return error
	return _read_applied_matches(data)


# {
#   責務: [_read_reserves: オファーの確保を読み、保存の確保の合計と一致するか確かめます]
#   処理: [1: 辞書の鍵を文字列・値を正の整数として読む; 2: 合計を作る; 3: 保存の cash_reserved_for_offers があればその値と照合する]
#   引数: [data: 保存の辞書; integers: 読んだ整数の項目]
#   戻り値: [String: 失敗の理由（成功時は空文字）]
#   副作用: [成功した時だけ offer_reserves と cash_reserved_for_offers を書き換えます]
# }
func _read_reserves(data: Dictionary, integers: Dictionary) -> String:
	var reserves: Dictionary = {}
	if data.has("offer_reserves"):
		if not data["offer_reserves"] is Dictionary:
			return "offer_reservesが辞書ではありません"
		var source: Dictionary = data["offer_reserves"] as Dictionary
		for key: Variant in source.keys():
			var amount: Variant = _whole(source[key])
			if not key is String or (key as String).is_empty() or amount == null or (amount as int) < 1:
				return "offer_reservesの値は正の整数で保存されている必要があります"
			reserves[key as String] = amount as int
	var total: int = 0
	for key: String in reserves:
		total += reserves[key] as int
	if integers.has("cash_reserved_for_offers") and (integers["cash_reserved_for_offers"] as int) != total:
		return "cash_reserved_for_offersがoffer_reservesの合計と一致しません"
	offer_reserves = reserves
	cash_reserved_for_offers = total
	return ""


# {
#   責務: [_read_applied_matches: 反映済みの試合IDの一覧を読み、文字列で重複が無いか確かめます]
#   処理: [1: 配列か確かめる（無ければ空）; 2: 文字列だけを一件ずつ入れる; 3: 同じIDがあれば拒否する]
#   引数: [data: 保存の辞書]
#   戻り値: [String: 失敗の理由（成功時は空文字）]
#   副作用: [成功した時だけ applied_match_ids を書き換えます]
# }
func _read_applied_matches(data: Dictionary) -> String:
	if not data.has("applied_match_ids"):
		return ""
	if not data["applied_match_ids"] is Array:
		return "applied_match_idsが一覧ではありません"
	var ids: Array[String] = []
	var seen: Dictionary = {}
	for item: Variant in data["applied_match_ids"] as Array:
		if not item is String or seen.has(item):
			return "applied_match_idsが文字列の一覧ではないか、同じIDがあります"
		seen[item] = true
		ids.append(item as String)
	applied_match_ids = ids
	return ""


# {
#   責務: [_real: 保存の値を実数として読みます（整数で保存されていても実数にします）]
#   処理: [1: 整数と有限の実数を実数にする; 2: それ以外はnullを返す]
#   引数: [value: 保存の値]
#   戻り値: [Variant: 有限の実数（float）。読めない時はnull]
# }
static func _real(value: Variant) -> Variant:
	if value is int:
		return float(value as int)
	if value is float and is_finite(value as float):
		return value as float
	return null


# {
#   責務: [_whole: 保存の値を整数として読みます（小数表記の整数も受け付けます）]
#   処理: [1: intならそのまま; 2: 有限で整数値のfloatを整数にする; 3: それ以外はnullを返す（boolは数値として扱わない）]
#   引数: [value: 保存の値]
#   戻り値: [Variant: 整数（int）。整数でない時はnull]
# }
static func _whole(value: Variant) -> Variant:
	if value is int:
		return value as int
	if value is float:
		var number: float = value as float
		if is_finite(number) and absf(number) < 9.0e18 and number == floorf(number):
			return int(number)
	return null


# {
#   責務: [_ok: 成功の結果の辞書を作ります]
#   処理: [1: 成功の真偽を真にし、状態を入れる]
#   引数: [club: 読めた状態]
#   戻り値: [Dictionary: ok=true・club・error=""]
# }
static func _ok(club: ClubState) -> Dictionary:
	return {"ok": true, "club": club, "error": ""}


# {
#   責務: [_failure: 失敗の結果の辞書を作ります]
#   処理: [1: 成功の真偽を偽にし、状態をnullにし、理由を入れる]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [Dictionary: ok=false・club=null・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "club": null, "error": message}
