# {
#   責務: [PracticeMatchService: 公式戦がない週に練習試合の候補を作り、一つを選び、試合の結果を課題・稼働・連携へ反映します（順位・カップ・支持率・公式の記録には触れません）]
#   フィールド: [_rules: 練習試合の係数; _rewards: 課題報酬サービス（公式戦と同じ部品）; _availability: 稼働の反映（疲労・怪我・キャリア。公式戦と同じ部品）; _cohesion: 連携と戦術の慣れの反映（公式戦と同じ部品）]
#   補足: [1週に選べるのは一試合だけです。公式戦がある週、既に選んだ週、今週の試合を反映済みの週は候補を作らず選べません。反映は作業用の複製で行い、失敗した時は元のまま返します]
# }
class_name PracticeMatchService
extends RefCounted

const STEPS_KEY: String = "step_limit"
const FINISH_REASONS: Array[String] = ["fulltime", "step_limit"]

var _rules: PracticeMatchRules = null
var _rewards: MatchTaskRewardService = null
var _availability: AvailabilityMatchService = null
var _cohesion: CohesionMatchService = null
# 今週の練習試合の完了の印を、公式戦と同じ窓口（CampaignService）で立てます。
var _campaign: CampaignService = null


# {
#   責務: [_init: 練習試合の係数・課題の報酬・稼働・連携・キャンペーンの窓口を受け取り、練習試合の窓口を作ります]
#   処理: [1: 係数・報酬・稼働・連携・キャンペーンの窓口を保持する]
#   引数: [rules: 練習試合の係数; rewards: 課題の報酬; availability: 稼働の反映; cohesion: 連携の反映; campaign: キャンペーンの窓口（今週の練習試合の完了の印に使う）]
#   戻り値: [void: 何も返しません]
# }
func _init(rules: PracticeMatchRules, rewards: MatchTaskRewardService, availability: AvailabilityMatchService, cohesion: CohesionMatchService, campaign: CampaignService) -> void:
	_rules = rules
	_rewards = rewards
	_availability = availability
	_cohesion = cohesion
	_campaign = campaign


# {
#   責務: [build_offers: 公式戦がない週の練習試合の候補（最大で内訳の合計）を、キャンペーンの種・季・週から決定論的に作ります]
#   処理: [1: 今週が練習試合を作れる週か確かめる（公式戦が無く、未選択で、未反映）; 2: 試合時間を確かめる（負の値なら既定の時間。選べない時間なら空）; 3: 自クラブの階層と強さを候補の一覧から読む（無い・不正なら空）; 4: 候補を内訳ごとに選ぶ; 5: 強さの比から報酬と疲労の倍率を作り、同じ相手の直近の回数で報酬を逓減する; 6: 候補を作って返す]
#   引数: [state: キャンペーンの状態（読むだけ）; teams: 候補の辞書の一覧（team_id・tier・strengthを持つ。自クラブを含む）; duration_minutes: 試合時間（分）。負の値なら既定の時間（45分）。係数の選べる時間に無い値は候補を作らない]
#   戻り値: [Array[PracticeMatchOffer]: 候補の一覧（作れなければ空）]
#   副作用: [状態は変えません]
# }
func build_offers(state: CampaignState, teams: Array, duration_minutes: int = -1) -> Array[PracticeMatchOffer]:
	var offers: Array[PracticeMatchOffer] = []
	if not _is_open(state):
		return offers
	var duration: int = _rules.default_duration() if duration_minutes < 0 else duration_minutes
	if not _rules.allowed_durations().has(duration):
		return offers
	var own: Dictionary = _own_entry(state.club_id, teams)
	if own.is_empty():
		return offers
	var own_tier: int = PracticeMatchRules.whole_of(own["tier"])
	var own_strength: float = PracticeMatchRules.real_of(own["strength"])
	var chosen: Array[Dictionary] = PracticeMatchPool.choose(state.club_id, own_tier, own_strength, teams, _rules, state.seed, state.season, state.week_index)
	for entry: Dictionary in chosen:
		var team: Dictionary = entry["team"] as Dictionary
		var opponent: String = str(team["team_id"])
		var ratio: float = PracticeMatchRules.real_of(team["strength"]) / own_strength
		var repeat: int = PracticeMatchHistory.repeat_count(state.practice_history, state.season, state.week_index, opponent, _rules.window_weeks())
		var offer: PracticeMatchOffer = PracticeMatchOffer.new()
		offer.offer_id = "practice-s%d-w%d-%s" % [state.season, state.week_index, opponent]
		offer.season = state.season
		offer.available_week = state.week_index
		offer.category = str(entry["category"])
		offer.opponent_team_id = opponent
		offer.opponent_strength = PracticeMatchRules.real_of(team["strength"])
		offer.own_strength = own_strength
		offer.duration_minutes = duration
		offer.reward_multiplier = _rules.reward_multiplier_for(ratio) * _rules.repeat_multiplier(repeat)
		offer.fatigue_multiplier = _rules.fatigue_multiplier_for(ratio)
		offers.append(offer)
	return offers


# {
#   責務: [select_offer: 今週の練習試合として候補を一つ選び、週の状態へ記録します]
#   処理: [1: 公式戦が無く、未選択で、未反映の週か確かめる; 2: 候補の一覧から同じIDの候補を探す; 3: 今季・今週の候補か確かめる; 4: 週の練習試合のIDと候補の辞書を入れる]
#   引数: [state: キャンペーンの状態（選んだ候補を書き込む）; offers: build_offersが作った候補の一覧; offer_id: 選ぶ候補のID]
#   戻り値: [Error: 成功はOK。公式戦がある週は ERR_UNAVAILABLE、選択済み・反映済みは ERR_ALREADY_IN_USE、候補が無い・今週のものでない時は ERR_INVALID_PARAMETER]
#   副作用: [成功した時だけ state.week の練習試合のIDと候補を変えます]
# }
func select_offer(state: CampaignState, offers: Array[PracticeMatchOffer], offer_id: String) -> Error:
	if not state.week.official_fixture_id.is_empty():
		return ERR_UNAVAILABLE
	if not state.week.practice_fixture_id.is_empty() or state.week.match_completed:
		return ERR_ALREADY_IN_USE
	for offer: PracticeMatchOffer in offers:
		if offer.offer_id != offer_id:
			continue
		if offer.season != state.season or offer.available_week != state.week_index:
			return ERR_INVALID_PARAMETER
		state.week.practice_fixture_id = offer.offer_id
		state.week.practice_offer = offer.to_dictionary()
		return OK
	return ERR_INVALID_PARAMETER


# {
#   責務: [build_match_request: 選んだ練習試合の依頼（試合の辞書・刻み上限・記録の有無・試合時間）を作ります]
#   処理: [1: 今週選んだ候補と一致するか確かめる; 2: 先発と控えに怪我の選手がいれば理由つきで拒否する（出場停止は大会ごとのため拒否しない）; 3: 試合時間に比例した刻み上限を作る（公式戦の上限に対する割合）; 4: 依頼の辞書を返す]
#   引数: [state: キャンペーンの状態（読むだけ）; offer: 選んだ候補; lineup: 自クラブの出場の選手（starters・bench の選手の記録の配列を持つ辞書）]
#   戻り値: [Dictionary: ok・error・fixture・step_limit・record_actions・duration_minutes]
#   エラー: [ok=false: 候補が今週のものと一致しない、または怪我の選手が先発か控えに入っている（errorに理由と選手IDを入れる）]
# }
func build_match_request(state: CampaignState, offer: PracticeMatchOffer, lineup: Dictionary) -> Dictionary:
	if offer == null or state.week.practice_fixture_id != offer.offer_id:
		return _request_failure("選んだ練習試合と候補が一致しません")
	var injured: Array[String] = _injured_ids(state, _lineup_records(lineup))
	if not injured.is_empty():
		return _request_failure("怪我の選手は練習試合に出せません: " + ", ".join(injured))
	var full: float = PracticeMatchRules.real_of(_rules.full_match_minutes())
	var steps: int = maxi(1, roundi(PracticeMatchRules.real_of(LeagueMatchSimulator.DEFAULT_STEP_LIMIT) * PracticeMatchRules.real_of(offer.duration_minutes) / full))
	return {
		"ok": true,
		"error": "",
		"fixture": {"id": offer.offer_id, "year": offer.season, "home_id": state.club_id, "away_id": offer.opponent_team_id, "played": false},
		STEPS_KEY: steps,
		"record_actions": true,
		"duration_minutes": offer.duration_minutes,
	}


# {
#   責務: [apply_result: 完了した練習試合の結果を、課題・稼働（疲労と怪我）・連携へ一度だけ反映します（順位・カップ・支持率・公式の記録・出場停止と警告は変えません）]
#   処理: [1: 選んだ練習試合があり、公式戦が無く、未反映で、結果のIDが一致し、完了した試合か確かめる; 2: 作業用の複製を作る; 3: 強さの比の報酬と逓減の倍率で課題を作って在庫へ加える（警告の元になるカードは使わない）; 4: 疲労の倍率を走行距離へ掛けて稼働を反映する; 5: 連携を反映する; 6: 同じ相手の履歴を窓の外を捨てて今週の一件を加える; 7: 今週の試合を完了にして受け取り済みの印を付け、全て成功した時だけ状態へ写す]
#   引数: [state: キャンペーンの状態（成功した時だけ書き換える）; result: 試合の結果の辞書（fixture_id・finish_reason・failureを持つ）; events: 試合の出来事の辞書の配列（record_actionsで得たもの）]
#   戻り値: [Dictionary: ok・error・token_count（取得した課題の数）]
#   副作用: [成功した時だけ state の課題・在庫・選手の稼働と連携・練習試合の履歴・今週の完了・受け取り済みの試合IDを変えます。失敗した時は何も変えません]
# }
func apply_result(state: CampaignState, result: Dictionary, events: Array[Dictionary]) -> Dictionary:
	var offer_result: Dictionary = PracticeMatchOffer.from_dictionary(state.week.practice_offer)
	if state.week.practice_fixture_id.is_empty() or not (offer_result["ok"] as bool):
		return _failure("今週は練習試合が選ばれていません")
	if not state.week.official_fixture_id.is_empty():
		return _failure("公式戦がある週は練習試合を反映できません")
	if state.week.match_completed:
		return _failure("今週の試合は反映済みです")
	var offer: PracticeMatchOffer = offer_result["offer"] as PracticeMatchOffer
	if str(result.get("fixture_id", "")) != offer.offer_id:
		return _failure("結果の試合が選んだ練習試合と一致しません")
	if not str(result.get("failure", "")).is_empty() or not FINISH_REASONS.has(str(result.get("finish_reason", ""))):
		return _failure("完了していない試合は反映できません")
	if state.rewarded_match_ids.has(offer.offer_id):
		return _failure("同じ練習試合の報酬は受け取り済みです: " + offer.offer_id)
	# 途中で失敗しても元の状態を変えないよう、作業用の複製で全ての処理を行います。
	var work: CampaignState = state.copy()
	var cleaned: Array[Dictionary] = _without_cards(events)
	# 強さの比は練習試合では1.0として渡し、効きは報酬の倍率（Issueの0.75〜1.5）だけにします。
	var context: RewardContext = RewardContext.new(false, offer.own_strength, offer.own_strength, work.seed, work.season, work.week_index)
	context.reward_multiplier = offer.reward_multiplier
	var tokens: Array[TrainingTaskToken] = _rewards.build_rewards({"match_id": offer.offer_id, "own_team_id": work.club_id}, cleaned, context)
	_rewards.apply_rewards(work, tokens)
	var applied: Error = _availability.apply_match(work, "", cleaned, -1, offer.fatigue_multiplier)
	if applied != OK:
		return _failure("選手の試合後の状態を記録できません: " + error_string(applied))
	var cohesion_applied: Error = _cohesion.apply_match(work, cleaned)
	if cohesion_applied != OK:
		return _failure("クラブの連携を記録できません: " + error_string(cohesion_applied))
	work.practice_history = PracticeMatchHistory.with_new_entry(work.practice_history, work.season, work.week_index, offer.opponent_team_id, offer.offer_id, _rules.window_weeks())
	var marked: Error = _campaign.mark_practice_completed(work, offer.offer_id)
	if marked != OK:
		return _failure("週の試合完了を記録できません: " + error_string(marked))
	work.rewarded_match_ids.append(offer.offer_id)
	state.assign_from(work)
	return {"ok": true, "error": "", "token_count": tokens.size()}


# {
#   責務: [_is_open: 今週が練習試合を選べる（作れる）週かを確かめます]
#   処理: [1: 公式戦があれば偽; 2: 既に選んだか、反映済みなら偽; 3: それ以外は真]
#   引数: [state: キャンペーンの状態]
#   戻り値: [bool: 選べる週ならtrue]
# }
func _is_open(state: CampaignState) -> bool:
	if not state.week.official_fixture_id.is_empty():
		return false
	return state.week.practice_fixture_id.is_empty() and not state.week.match_completed


# {
#   責務: [_own_entry: 候補の一覧から自クラブの辞書（tier・strength）を探します]
#   処理: [1: team_idが自クラブの最初の辞書を探す; 2: 階層が整数で強さが有限で正のものだけ返す; 3: 無ければ空を返す]
#   引数: [club_id: 自クラブのID; teams: 候補の辞書の一覧]
#   戻り値: [Dictionary: team_id・tier・strength（無ければ空）]
# }
func _own_entry(club_id: String, teams: Array) -> Dictionary:
	for item: Variant in teams:
		if not item is Dictionary or str((item as Dictionary).get("team_id", "")) != club_id:
			continue
		var data: Dictionary = item as Dictionary
		var tier_value: Variant = data.get("tier")
		var strength_value: Variant = data.get("strength")
		var tier_ok: bool = tier_value is int or (tier_value is float and is_finite(tier_value as float) and (tier_value as float) == floorf(tier_value as float))
		var strength_ok: bool = (strength_value is float or strength_value is int) and is_finite(PracticeMatchRules.real_of(strength_value)) and PracticeMatchRules.real_of(strength_value) > 0.0
		if tier_ok and strength_ok:
			return {"team_id": club_id, "tier": PracticeMatchRules.whole_of(tier_value), "strength": PracticeMatchRules.real_of(strength_value)}
		return {}
	return {}


# {
#   責務: [eligible_player_ids: 画面が使う、練習試合に出られる選手の一覧（怪我の選手を除く）を返します]
#   処理: [1: 記録の選手を順に読む; 2: 怪我の選手（injury_id が空でない）を除く; 3: 順序を保ち重複を除いて返す]
#   引数: [state: キャンペーンの状態（読むだけ）; records: 選手の記録の配列（raw を持つ辞書）]
#   戻り値: [Array[String]: 出られる選手のIDの一覧]
#   補足: [出場停止は大会ごとのものなので、練習試合では除きません。怪我の判定は build_match_request と同じです]
# }
func eligible_player_ids(state: CampaignState, records: Array) -> Array[String]:
	var injured: Array[String] = _injured_ids(state, records)
	var result: Array[String] = []
	for record: Variant in records:
		if not record is Dictionary:
			continue
		var player_id: String = TransferPlayerIds.player_id_of(record as Dictionary)
		if not injured.has(player_id) and not result.has(player_id):
			result.append(player_id)
	return result


# {
#   責務: [cancel_offer: 試合をする前に、今週選んだ練習試合を取り消します（報酬も履歴も変わりません）]
#   処理: [1: 今週に公式戦があれば拒否する; 2: 今週の試合が済んでいれば拒否する; 3: 選んだ練習試合が無ければ拒否する; 4: 選んだ練習試合のIDと候補の辞書を空にする]
#   引数: [state: キャンペーンの状態（書き換える）]
#   戻り値: [Error: 取り消せたらOK。拒否の理由はエラーの種類で返す]
#   副作用: [成功時だけ、今週の練習試合の選択を消します]
#   エラー: [ERR_UNAVAILABLE: 今週に公式戦がある; ERR_ALREADY_IN_USE: 今週の試合が既に済んでいる; ERR_DOES_NOT_EXIST: 選んだ練習試合が無い]
# }
func cancel_offer(state: CampaignState) -> Error:
	if not state.week.official_fixture_id.is_empty():
		return ERR_UNAVAILABLE
	if state.week.match_completed:
		return ERR_ALREADY_IN_USE
	if state.week.practice_fixture_id.is_empty():
		return ERR_DOES_NOT_EXIST
	state.week.practice_fixture_id = ""
	state.week.practice_offer = {}
	return OK


# {
#   責務: [_lineup_records: 出場の一覧（starters と bench）を一つの選手の記録の配列にします]
#   処理: [1: starters と bench の値を順に読む; 2: 配列の値だけを連結する]
#   引数: [lineup: 出場の一覧の辞書]
#   戻り値: [Array: 選手の記録の配列（無ければ空）]
# }
static func _lineup_records(lineup: Dictionary) -> Array:
	var records: Array = []
	for key: String in ["starters", "bench"]:
		var value: Variant = lineup.get(key, [])
		if value is Array:
			records.append_array(value as Array)
	return records


# {
#   責務: [_injured_ids: 選手の記録のうち、怪我の選手のIDを順序を保って返します]
#   処理: [1: 記録を順に読む; 2: 選手の状態を読み、怪我の種類が空でなければ一覧へ入れる（重複は入れない）]
#   引数: [state: キャンペーンの状態（読むだけ）; records: 選手の記録の配列]
#   戻り値: [Array[String]: 怪我の選手のIDの一覧]
# }
static func _injured_ids(state: CampaignState, records: Array) -> Array[String]:
	var result: Array[String] = []
	for record: Variant in records:
		if not record is Dictionary:
			continue
		var player_id: String = TransferPlayerIds.player_id_of(record as Dictionary)
		var entry: Variant = state.player_campaign_states.get(player_id)
		if entry == null:
			continue
		var parsed: Dictionary = PlayerAvailabilityState.read(entry)
		if not (parsed.get("ok", false) as bool):
			continue
		if not (parsed["state"] as PlayerAvailabilityState).injury_id.is_empty() and not result.has(player_id):
			result.append(player_id)
	return result


# {
#   責務: [_without_cards: 出来事から警告の元になるカードを除いた複製を作ります（練習試合では警告と出場停止を変えないため）]
#   処理: [1: 辞書の要素だけを複製する; 2: カードの出来事（AvailabilityMatchService.CARD_EVENT）を除く]
#   引数: [events: 試合の出来事の辞書の配列]
#   戻り値: [Array[Dictionary]: カードを除いた複製]
# }
static func _without_cards(events: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for event: Dictionary in events:
		if str(event.get("event_type", "")) == AvailabilityMatchService.CARD_EVENT:
			continue
		result.append(event.duplicate(true))
	return result


# {
#   責務: [_failure: 反映の失敗の結果の辞書を作ります（状態は変えません）]
#   処理: [1: ok を偽にし、理由と課題の数0を入れる]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [Dictionary: ok=false・error・token_count=0]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message, "token_count": 0}


# {
#   責務: [_request_failure: 試合の依頼の失敗の辞書を作ります]
#   処理: [1: ok を偽にし、理由を入れる]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [Dictionary: ok=false・error]
# }
static func _request_failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
