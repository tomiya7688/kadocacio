# {
#   責務: [ClubEconomyService: クラブの経営の窓口です。公式戦の結果による支持率と収入の反映、契約とオファーの確保、季の締め（規模と予算の更新・収支の締め）を、一度だけ正しく行います]
#   フィールド: [_rules: 検証済みの係数（ClubEconomyRules）]
#   補足: [状態の正本は CampaignState.club_state の SECTION_KEY の項目です。変更は作業用のClubStateで検証してから行い、失敗した時は何も変えません。次の季へ進む処理は #167 で作り、ここでは close_season の呼び出しまでを扱います]
# }
class_name ClubEconomyService
extends RefCounted

const ERROR_ALREADY_APPLIED: String = "この試合は既に反映済みです"
const ERROR_SEASON_CLOSED: String = "この季は既に締め済みです"

var _rules: ClubEconomyRules = null


# {
#   責務: [_init: 検証済みの係数を受け取って保持します]
#   処理: [1: 係数を保持する]
#   引数: [rules: ClubEconomyRules.load_from_path などで検証済みの係数]
#   戻り値: [void: 窓口を作ります]
# }
func _init(rules: ClubEconomyRules) -> void:
	_rules = rules


# {
#   責務: [rules: 保持している係数を返します]
#   処理: [1: 保持している係数を返す]
#   引数: []
#   戻り値: [ClubEconomyRules: 係数]
# }
func rules() -> ClubEconomyRules:
	return _rules


# {
#   責務: [budget_for: 規模と支持率から年間予算を求めます（base_budget × lerp(0.85, 1.15, 支持率/100) を四捨五入）]
#   処理: [1: 規模の基本予算を取る; 2: 支持率を0〜1の割合にして倍率の範囲へ写す; 3: 基本予算に倍率を掛けて四捨五入する]
#   引数: [rules: 係数; scale: クラブ規模（1〜5）; rating: 支持率（0〜100）]
#   戻り値: [int: 年間予算（整数）]
# }
static func budget_for(rules: ClubEconomyRules, scale: int, rating: float) -> int:
	var base: int = rules.budget_base_by_scale.get(scale, 0) as int
	var multiplier: float = lerpf(rules.budget_multiplier_min, rules.budget_multiplier_max, clampf(rating, 0.0, 100.0) / 100.0)
	return roundi(float(base) * multiplier)


# {
#   責務: [income_for: 規模と支持率から公式戦1試合の収入を求めます（base × lerp(0.8, 1.2, 支持率/100) を四捨五入）]
#   処理: [1: 規模の基本の収入を取る; 2: 支持率を0〜1の割合にして倍率の範囲へ写す; 3: 基本の収入に倍率を掛けて四捨五入する]
#   引数: [rules: 係数; scale: クラブ規模（1〜5）; rating: 試合の前の支持率（0〜100）]
#   戻り値: [int: 1試合の収入（整数）]
# }
static func income_for(rules: ClubEconomyRules, scale: int, rating: float) -> int:
	var base: int = rules.income_base_by_scale.get(scale, 0) as int
	var multiplier: float = lerpf(rules.income_multiplier_min, rules.income_multiplier_max, clampf(rating, 0.0, 100.0) / 100.0)
	return roundi(float(base) * multiplier)


# {
#   責務: [read_club: キャンペーンの状態から経営の状態を読みます（項目が無い時は既定値）]
#   処理: [1: club_stateがnullか辞書か確かめる; 2: 辞書なら自分の項目を取り出す; 3: ClubState.from_sectionで既定値と検証を行う]
#   引数: [state: キャンペーンの状態]
#   戻り値: [Dictionary: ok・club（読めた状態の新しい複製）・error]
#   副作用: [無し（状態は変えません）]
# }
func read_club(state: CampaignState) -> Dictionary:
	if state.club_state != null and not state.club_state is Dictionary:
		return {"ok": false, "club": null, "error": "club_stateが辞書ではありません"}
	var section: Variant = null
	if state.club_state is Dictionary:
		section = (state.club_state as Dictionary).get(ClubState.SECTION_KEY, null)
	return ClubState.from_section(section, state.club_id, _rules)


# {
#   責務: [save_club: 経営の状態を、キャンペーンの club_state の自分の項目へ書きます（他の項目は残します）]
#   処理: [1: club_stateがnullか辞書か確かめる; 2: 辞書の複製を作る（nullなら空の辞書）; 3: 複製の SECTION_KEY の項目へ保存用の辞書を入れる; 4: 複製を club_state へ入れる]
#   引数: [state: 書き込み先のキャンペーンの状態（作業用の複製を渡すこと）; club: 保存する経営の状態]
#   戻り値: [Error: 書けたらOK。club_stateが辞書でない時はERR_INVALID_DATA]
#   副作用: [成功した時だけ state.club_state を置き換えます]
# }
func save_club(state: CampaignState, club: ClubState) -> Error:
	if state.club_state != null and not state.club_state is Dictionary:
		return ERR_INVALID_DATA
	var container: Dictionary = {}
	if state.club_state is Dictionary:
		container = (state.club_state as Dictionary).duplicate(true)
	container[ClubState.SECTION_KEY] = club.to_section()
	state.club_state = container
	return OK


# {
#   責務: [can_commit_salary: 年俸の契約を今の予算で行えるかを返します]
#   処理: [1: 額が1以上か調べる; 2: 使える予算以下か調べる]
#   引数: [club: 経営の状態; amount: 年俸の額（整数）]
#   戻り値: [bool: 契約できればtrue]
#   副作用: [無し]
# }
func can_commit_salary(club: ClubState, amount: int) -> bool:
	return amount >= 1 and amount <= club.available_budget()


# {
#   責務: [commit_salary: 年俸の額を契約済みへ加えます（使える予算を超える契約は拒否します）]
#   処理: [1: 額が1以上か調べる; 2: 使える予算以下か調べる; 3: 契約の合計へ加える]
#   引数: [club: 経営の状態（成功時だけ書き換える）; amount: 年俸の額（整数）]
#   戻り値: [Error: 契約できたらOK]
#   副作用: [成功時だけ committed_salary を増やします]
#   エラー: [ERR_INVALID_PARAMETER: 額が1未満; ERR_UNAVAILABLE: 使える予算を超える]
# }
func commit_salary(club: ClubState, amount: int) -> Error:
	if amount < 1:
		return ERR_INVALID_PARAMETER
	if amount > club.available_budget():
		return ERR_UNAVAILABLE
	club.committed_salary += amount
	return OK


# {
#   責務: [change_committed_salary_forced: 季の締めの緊急更改として、予算を見ずに確定の年俸の一人分を古い金額から新しい金額へ変えます]
#   処理: [1: 古い金額が確定の年俸以下か、新しい金額が1以上か確かめる; 2: 予算の確認をせず、差額を確定の年俸へ加える]
#   引数: [club: 経営の状態（成功時だけ書き換える）; old_amount: 今の年俸; new_amount: 新しい年俸]
#   戻り値: [Error: 成功はOK。金額が不正な時は ERR_INVALID_PARAMETER]
#   副作用: [成功した時だけ確定の年俸を変えます。超えた分は締めの結果の next_budget_overrun に記録されます]
#   補足: [緊急更改の年俸の超過を許すための窓口で、通常の更改（change_committed_salary）の予算の確認は行いません]
# }
func change_committed_salary_forced(club: ClubState, old_amount: int, new_amount: int) -> Error:
	if old_amount < 0 or new_amount < 1 or old_amount > club.committed_salary:
		return ERR_INVALID_PARAMETER
	club.committed_salary += new_amount - old_amount
	return OK


# {
#   責務: [change_committed_salary: 確定の年俸の一人分を古い金額から新しい金額へ一度に変えます（更改）]
#   処理: [1: 古い金額が確定の年俸以下か、新しい金額が1以上か確かめる; 2: 増える時は、増えた分が使える予算に収まるか確かめる（減る時は予算の超過中でも許す）; 3: 確定の年俸を増減する]
#   引数: [club: 経営の状態（成功時だけ書き換える）; old_amount: 今の年俸; new_amount: 新しい年俸]
#   戻り値: [Error: 成功はOK。金額が不正な時は ERR_INVALID_PARAMETER、予算が足りない時は ERR_UNAVAILABLE]
#   副作用: [成功した時だけ確定の年俸を変えます（失敗時は何も変えません）]
#   補足: [予算を超えている間は、年俸を増やす更改だけが拒否されます。減らす更改で予算内へ戻せます]
# }
func change_committed_salary(club: ClubState, old_amount: int, new_amount: int) -> Error:
	if old_amount < 0 or new_amount < 1 or old_amount > club.committed_salary:
		return ERR_INVALID_PARAMETER
	var increase: int = new_amount - old_amount
	if increase > 0 and increase > club.available_budget():
		return ERR_UNAVAILABLE
	club.committed_salary += increase
	return OK


# {
#   責務: [settle_offer_reserve: 保留の予約を確定の年俸へ一度に移します（予約の金額が一致しない時は何も変えません）]
#   処理: [1: 予約が有り金額が一致するか確かめる; 2: 予約の項目と合計から外し、確定の年俸へ加える]
#   引数: [club: 経営の状態（成功時だけ書き換える）; offer_id: 予約のオファーID; amount: 予約した年俸（整数）]
#   戻り値: [Error: 成功はOK。予約が無いか金額が違う時は ERR_INVALID_PARAMETER]
#   副作用: [成功した時だけ予約の項目・予約の合計・確定の年俸を変えます（予約の解放と確定の間で失敗の穴が出ません）]
# }
func settle_offer_reserve(club: ClubState, offer_id: String, amount: int) -> Error:
	if amount < 1 or not club.offer_reserves.has(offer_id) or (club.offer_reserves[offer_id] as int) != amount:
		return ERR_INVALID_PARAMETER
	club.offer_reserves.erase(offer_id)
	club.cash_reserved_for_offers -= amount
	club.committed_salary += amount
	return OK


# {
#   責務: [release_salary: 契約の年俸の確定を外します（契約の終了・解雇・更改で使う）]
#   処理: [1: 金額が1以上で確定済みの年俸以下かを確かめる; 2: 確定済みの年俸から差し引く]
#   引数: [club: 対象のクラブの経営の状態（書き換える）; amount: 外す年俸（整数）]
#   戻り値: [Error: 成功はOK。金額が不正なら ERR_INVALID_PARAMETER]
#   副作用: [成功した時だけ club.committed_salary を減らします]
# }
func release_salary(club: ClubState, amount: int) -> Error:
	if amount < 1 or amount > club.committed_salary:
		return ERR_INVALID_PARAMETER
	club.committed_salary -= amount
	return OK


# {
#   責務: [reserve_offer: オファーのために額を確保し、使える予算を減らします]
#   処理: [1: オファーIDが空でなく額が1以上か調べる; 2: 同じオファーIDの確保が無いか調べる; 3: 使える予算以下か調べる; 4: 確保の辞書と合計へ加える]
#   引数: [club: 経営の状態（成功時だけ書き換える）; offer_id: オファーのID; amount: 確保する額（整数）]
#   戻り値: [Error: 確保できたらOK]
#   副作用: [成功時だけ offer_reserves と cash_reserved_for_offers を変えます]
#   エラー: [ERR_INVALID_PARAMETER: IDが空・額が1未満; ERR_ALREADY_EXISTS: 同じIDが確保済み; ERR_UNAVAILABLE: 使える予算を超える]
# }
func reserve_offer(club: ClubState, offer_id: String, amount: int) -> Error:
	if offer_id.is_empty() or amount < 1:
		return ERR_INVALID_PARAMETER
	if club.offer_reserves.has(offer_id):
		return ERR_ALREADY_EXISTS
	if amount > club.available_budget():
		return ERR_UNAVAILABLE
	club.offer_reserves[offer_id] = amount
	club.cash_reserved_for_offers += amount
	return OK


# {
#   責務: [release_offer_reserve: オファーの確保を取り消し、使える予算を元へ戻します]
#   処理: [1: 確保の辞書にIDがあるか調べる; 2: 確保の額を取り出して辞書から消す; 3: 確保の合計から引く]
#   引数: [club: 経営の状態（成功時だけ書き換える）; offer_id: オファーのID]
#   戻り値: [Error: 取り消せたらOK]
#   副作用: [成功時だけ offer_reserves と cash_reserved_for_offers を変えます]
#   エラー: [ERR_DOES_NOT_EXIST: そのIDの確保が無い]
# }
func release_offer_reserve(club: ClubState, offer_id: String) -> Error:
	if not club.offer_reserves.has(offer_id):
		return ERR_DOES_NOT_EXIST
	var amount: int = club.offer_reserves[offer_id] as int
	club.offer_reserves.erase(offer_id)
	club.cash_reserved_for_offers -= amount
	return OK


# {
#   責務: [apply_official_result: 消化した公式戦の結果で、支持率と今季の収入を一度だけ反映します（練習試合は変化0）]
#   処理: [1: 練習試合なら何も変えずに変化0の結果を返す; 2: 試合が消化済みで、IDが空でなく、自クラブの試合か確かめる; 3: 同じIDの反映が無いか確かめる; 4: 重要度の倍率の鍵があるか確かめる; 5: 勝ち分け負けと強さの比から支持率の変化を求め、範囲へ収める; 6: 反映の前の支持率で収入を求める; 7: 支持率・収入・反映済みIDを書き換える]
#   引数: [club: 経営の状態（成功時だけ書き換える）; fixture: 消化済みの公式戦（id・home_id・away_id・home_score・away_score・played）; context: 報酬と同じ文脈（is_official・own_team_strength・opponent_strength）; event_kind: 試合の重要度（係数の event_multipliers の鍵）; supporter_multiplier: 大会ごとの支持率の倍率（省略時の1.0は変えない）]
#   戻り値: [Dictionary: ok・error・official（公式戦なら真）・supporter_before・supporter_after・delta・income]
#   副作用: [成功時だけ club の支持率・今季の収入・反映済みの試合IDを変えます。失敗時は変えません]
#   エラー: [未消化・IDの無い試合; 自クラブの試合ではない; 同じ試合の二重反映; 未知の重要度; 得点が整数でない]
#   補足: [ここで呼ばれた時点の状態は作業用の複製のこと。キャンペーンの試合の記録（CampaignMatchService）から呼ぶと、同じ試合は一度だけ反映されます]
# }
func apply_official_result(club: ClubState, fixture: Dictionary, context: RewardContext, event_kind: String, supporter_multiplier: float = 1.0) -> Dictionary:
	if not context.is_official:
		return _change_result(true, false, club.supporter_rating, club.supporter_rating, 0.0, 0, "")
	var match_id: String = str(fixture.get("id", ""))
	if match_id.is_empty() or fixture.get("played", false) != true:
		return _change_error("消化済みの公式戦のIDがありません")
	var home_id: String = str(fixture.get("home_id", ""))
	var away_id: String = str(fixture.get("away_id", ""))
	var own_is_home: bool = home_id == club.club_id
	if not own_is_home and away_id != club.club_id:
		return _change_error("自クラブの試合ではありません: " + match_id)
	if club.applied_match_ids.has(match_id):
		return _change_error(ERROR_ALREADY_APPLIED + ": " + match_id)
	if not _rules.event_multipliers.has(event_kind):
		return _change_error("未知の試合の重要度です: " + event_kind)
	var home_score: Variant = fixture.get("home_score", null)
	var away_score: Variant = fixture.get("away_score", null)
	if not home_score is int or not away_score is int:
		return _change_error("得点が整数ではありません: " + match_id)
	var own_score: int = (home_score as int) if own_is_home else (away_score as int)
	var opponent_score: int = (away_score as int) if own_is_home else (home_score as int)
	var result_kind: String = SupporterService.outcome(own_score, opponent_score)
	var change: float = SupporterService.delta(_rules, result_kind, context.own_team_strength, context.opponent_strength, event_kind, supporter_multiplier)
	var before: float = club.supporter_rating
	var after: float = SupporterService.apply(_rules, before, change)
	var income: int = income_for(_rules, club.club_scale, before)
	# 検証が全て済んでから書き換えるため、失敗時は club を変えません。
	club.supporter_rating = after
	club.season_income += income
	club.applied_match_ids.append(match_id)
	return _change_result(true, true, before, after, after - before, income, "")


# {
#   責務: [close_season: 季を締めます（規模と予算の更新、季の収支の締め）。同じ季は一度だけ締められます]
#   処理: [1: 季が未締めか確かめる; 2: 切れる契約の年俸（expiring_salary）が確定済みの年俸以下か確かめる; 3: 順位から目標の達成を求める; 4: 支持率と達成で規模を1季に最大1だけ上下させる（範囲内）; 5: 新しい規模と支持率から予算を求める; 6: 締める時点の年俸を今季の支払いとして数え、切れる契約の年俸を確定から外す; 7: 収入を0に戻し、今季の支出・締めた季・反映済みの試合を記録する]
#   引数: [club: 経営の状態（成功時だけ書き換える）; summary: {season: 締める季（1以上の整数）, final_rank: 最終順位（1以上の整数）, expiring_salary: 今季末に切れる契約の年俸の合計（省略時0。確定済みの年俸以下）}]
#   戻り値: [Dictionary: ok・error・season・final_rank・target_finish_rank・target_met・scale_before・scale_after・budget_before・budget_after・supporter_rating・season_income・season_expense・season_balance・released_salary（外した年俸）・next_committed_salary（次の季の確定済みの年俸）]
#   副作用: [成功時だけ規模・予算・今季の収入と支出・締めた季・反映済みの試合IDを変えます]
#   エラー: [季が不正・順位が不正; 同じ季か過去の季の締め（二重の締めの拒否）]
#   補足: [規模の判定: 支持率が上の境目以上かつ目標達成で+1、下の境目以下かつ未達で-1、それ以外は変えない。支出は締める時点の確定済みの年俸を季の締めに1回だけ数え、season_expense に保存します（結果と保存値は同じ）。切れる契約の年俸は締めで確定から外し、更改・継続の年俸だけが次の季の確定になります]
# }
func close_season(club: ClubState, summary: Dictionary) -> Dictionary:
	var season: Variant = ClubState._whole(summary.get("season", null))
	var final_rank: Variant = ClubState._whole(summary.get("final_rank", null))
	if season == null or (season as int) < 1 or final_rank == null or (final_rank as int) < 1:
		return _close_error("季と最終順位は1以上の整数で指定します")
	if (season as int) <= club.last_closed_season:
		return _close_error(ERROR_SEASON_CLOSED + ": %d" % (season as int))
	var expiring_value: Variant = ClubState._whole(summary.get("expiring_salary", 0))
	if expiring_value == null or (expiring_value as int) < 0 or (expiring_value as int) > club.committed_salary:
		return _close_error("切れる契約の年俸は確定済みの年俸以下の0以上の整数で指定します")
	var expiring: int = expiring_value as int
	var met: bool = (final_rank as int) <= club.target_finish_rank
	var scale_before: int = club.club_scale
	var scale_after: int = scale_before
	var step: int = _rules.scale_max_step_per_season
	if met and club.supporter_rating >= _rules.scale_up_rating:
		scale_after = mini(scale_before + step, _rules.scale_max)
	elif not met and club.supporter_rating <= _rules.scale_down_rating:
		scale_after = maxi(scale_before - step, _rules.scale_min)
	var budget_before: int = club.annual_budget
	var budget_after: int = budget_for(_rules, scale_after, club.supporter_rating)
	# 年俸は季の締めに1回だけ支払いとして数えます（締めを二度目に行えないため二重になりません）。
	var paid: int = club.committed_salary
	var income: int = club.season_income
	var result: Dictionary = {
		"ok": true, "error": "", "season": season as int, "final_rank": final_rank as int,
		"target_finish_rank": club.target_finish_rank, "target_met": met,
		"scale_before": scale_before, "scale_after": scale_after,
		"budget_before": budget_before, "budget_after": budget_after,
		"supporter_rating": club.supporter_rating, "season_income": income,
		"season_expense": paid, "season_balance": income - paid,
		"released_salary": expiring, "next_committed_salary": paid - expiring,
	}
	club.club_scale = scale_after
	club.annual_budget = budget_after
	club.committed_salary = paid - expiring
	# 次の季の予算を超えた分は、締めの結果に記録して許します（超えている間は新しい契約と増える更改を断ります）。
	result["next_budget_overrun"] = maxi(0, club.committed_salary - club.annual_budget)
	club.season_income = 0
	club.season_expense = paid
	club.last_closed_season = season as int
	club.applied_match_ids = []
	return result


# {
#   責務: [apply_official_result_to_campaign: キャンペーンの club_state を読み、公式戦の結果を反映して書き戻します]
#   処理: [1: read_clubで読む; 2: apply_official_resultを作業用の状態に行う; 3: 成功した時だけ save_club で書き戻す]
#   引数: [state: 作業用のキャンペーンの状態（呼び出し元が複製を渡す）; fixture: 消化済みの公式戦; context: 報酬と同じ文脈; event_kind: 試合の重要度; supporter_multiplier: 大会ごとの支持率の倍率（省略時の1.0は変えない）]
#   戻り値: [Dictionary: apply_official_result と同じ形]
#   副作用: [成功時だけ state.club_state の自分の項目を書き換えます]
# }
func apply_official_result_to_campaign(state: CampaignState, fixture: Dictionary, context: RewardContext, event_kind: String, supporter_multiplier: float = 1.0) -> Dictionary:
	var loaded: Dictionary = read_club(state)
	if not (loaded["ok"] as bool):
		return _change_error(str(loaded["error"]))
	var club: ClubState = loaded["club"] as ClubState
	var change: Dictionary = apply_official_result(club, fixture, context, event_kind, supporter_multiplier)
	if not (change["ok"] as bool):
		return change
	var saved: Error = save_club(state, club)
	if saved != OK:
		return _change_error("club_stateへ保存できません: " + error_string(saved))
	return change


# {
#   責務: [close_season_in_campaign: キャンペーンの club_state を読み、季を締めて書き戻します（締める季は状態の季と一致させます）]
#   処理: [1: summaryのseasonが状態の季と一致するか確かめる; 2: read_clubで読む; 3: close_seasonを行う; 4: 成功した時だけ save_club で書き戻す]
#   引数: [state: キャンペーンの状態（作業用の複製を渡すこと）; summary: close_season と同じ形の辞書]
#   戻り値: [Dictionary: close_season と同じ形]
#   副作用: [成功時だけ state.club_state の自分の項目を書き換えます]
# }
func close_season_in_campaign(state: CampaignState, summary: Dictionary) -> Dictionary:
	if ClubState._whole(summary.get("season", null)) != state.season:
		return _close_error("締める季がキャンペーンの季と一致しません")
	var loaded: Dictionary = read_club(state)
	if not (loaded["ok"] as bool):
		return _close_error(str(loaded["error"]))
	var club: ClubState = loaded["club"] as ClubState
	var result: Dictionary = close_season(club, summary)
	if not (result["ok"] as bool):
		return result
	var saved: Error = save_club(state, club)
	if saved != OK:
		return _close_error("club_stateへ保存できません: " + error_string(saved))
	return result


# {
#   責務: [_change_result: 反映の結果の辞書を作ります]
#   処理: [1: 成功の真偽・公式戦の真偽・支持率の前後・変化・収入・理由を入れる]
#   引数: [ok: 成功の真偽; official: 公式戦なら真（練習試合は偽）; before: 反映の前の支持率; after: 反映の後の支持率; change: 変化量; income: 収入; message: 失敗の理由（成功時は空）]
#   戻り値: [Dictionary: 反映の結果]
# }
static func _change_result(ok: bool, official: bool, before: float, after: float, change: float, income: int, message: String) -> Dictionary:
	return {"ok": ok, "error": message, "official": official, "supporter_before": before, "supporter_after": after, "delta": change, "income": income}


# {
#   責務: [_change_error: 拒否された反映の結果の辞書を作ります（経営の状態は変えません）]
#   処理: [1: 成功をfalseにし、理由を入れ、変化を0にする]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [Dictionary: 反映の結果（ok=false）]
# }
static func _change_error(message: String) -> Dictionary:
	return _change_result(false, true, 0.0, 0.0, 0.0, 0, message)


# {
#   責務: [_close_error: 拒否された季の締めの結果の辞書を作ります（経営の状態は変えません）]
#   処理: [1: 成功をfalseにし、理由を入れ、他の値を0にする]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [Dictionary: 季の締めの結果（ok=false）]
# }
static func _close_error(message: String) -> Dictionary:
	return {"ok": false, "error": message, "season": 0, "final_rank": 0, "target_finish_rank": 0, "target_met": false, "scale_before": 0, "scale_after": 0, "budget_before": 0, "budget_after": 0, "supporter_rating": 0.0, "season_income": 0, "season_expense": 0, "season_balance": 0}
