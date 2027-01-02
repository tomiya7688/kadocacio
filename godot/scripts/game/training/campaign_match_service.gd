# {
#   責務: [CampaignMatchService: リーグで消化済みの公式戦の結果と試合の記録を、キャンペーンの試合の完了・課題の報酬・受け取り済みの印へ一度だけ反映する窓口です]
#   フィールド: [_campaign: 試合の完了を記録する週の進行サービス; _rewards: 課題の報酬を作って在庫へ加えるサービス]
#   補足: [順番は固定です: リーグで消化（played）→ この窓口で記録（試合の完了→課題の報酬→クラブの経営→選手の稼働→連携→今季の出場時間・得点→今週の大会の消化→受け取り済みの印）→ CampaignService.advance_week。リーグで未消化の試合は記録しません。状態は作業用の複製で変えて、全て成功した時だけ戻します。結果にIDが揃っている時だけ、リーグの試合との一致を確かめます]
# }
class_name CampaignMatchService
extends RefCounted

const MATCH_ACTIONS_KEY: String = "match_actions"

var _campaign: CampaignService = null
var _rewards: MatchTaskRewardService = null
var _availability: AvailabilityMatchService = null
var _club: ClubEconomyService = null
var _competitions: CampaignCompetitionRules = null
var _cohesion: CohesionMatchService = null


# {
#   責務: [_init: 週の進行サービス・課題報酬サービス・稼働の反映（省略可）を受け取って保持します]
#   処理: [1: サービスを保持する; 2: 大会の設定（省略時は既定の大会の設定）を保持し、大会ごとの黄色カード数と支持率の倍率を公式戦の反映に渡す]
#   引数: [competitions: 大会の設定（大会IDごとの黄色カード数・支持率の倍率を読む。省略時は反映の既定値を使う）; campaign: 週の進行サービス; rewards: 課題報酬サービス（課題カタログを持つもの）; availability: 試合の記録から選手の疲労・怪我・出場停止を反映するサービス（省略時は反映しない）; club: 公式戦の結果で支持率と収入を反映する経営サービス（省略時は反映しない）; cohesion: 試合の記録からクラブの連携と選手の戦術の慣れを反映するサービス（省略時は反映しない）]
#   戻り値: [void: 窓口を作ります]
# }
func _init(campaign: CampaignService, rewards: MatchTaskRewardService, availability: AvailabilityMatchService = null, club: ClubEconomyService = null, cohesion: CohesionMatchService = null, competitions: CampaignCompetitionRules = null) -> void:
	_campaign = campaign
	_rewards = rewards
	_availability = availability
	_club = club
	_cohesion = cohesion
	_competitions = competitions


# {
#   責務: [record_official_match: 消化済みの公式戦の結果と試合の記録から課題の報酬を作り、キャンペーンへ同じ試合で一度だけ反映します]
#   処理: [1: リーグでその試合が消化済みか確かめる; 2: 同じ試合IDの報酬を受け取り済みでないか確かめる; 3: 試合の記録（match_actions）が結果にあるか確かめる; 3.5: 結果に試合IDと両チームのIDがあれば、リーグの試合と一致するか確かめる（一致しなければ何も変えない）; 4: 作業用の複製で試合の完了を記録する（今週の公式戦でなければ拒否）; 5: 試合の記録から報酬の条件を作り、課題を作って在庫へ加える; 6: 稼働の反映（疲労・怪我・出場停止）を行う（窓口がある時）; 7: 連携の反映（クラブの連携と選手の戦術の慣れ、出場の区間から）を行う（窓口がある時）; 8: 今週消化した大会と受け取り済みの試合IDを入れる; 9: 全て成功した時だけ元の状態へ写す]
#   引数: [state: キャンペーンの状態; league: リーグ状態（消化の有無を読む）; fixture_id: 公式戦のID; result: 試合の結果の辞書（match_actionsを持つこと）; own_strength: 自クラブの強さ; opponent_strength: 相手の強さ]
#   戻り値: [Dictionary: ok（成功の真偽）・error（失敗の理由。成功時は空）・token_count（取得した課題の数）]
#   副作用: [成功した時だけ state の試合の完了・課題の在庫と由来・受け取り済みの試合IDを変えます。失敗した時は何も変えません]
#   エラー: [リーグで未消化の試合; 受け取り済みの試合; 試合の記録が無い結果; 結果の試合IDか両チームIDがリーグの試合と違う結果; 今週の公式戦ではない試合（CampaignService.mark_match_completedの拒否）]
# }
func record_official_match(state: CampaignState, league: LeagueSeasonState, fixture_id: String, result: Dictionary, own_strength: float, opponent_strength: float) -> Dictionary:
	if fixture_id.is_empty() or league == null:
		return _failure("試合IDかリーグ状態が不正です")
	var fixture: Dictionary = league.fixture_by_id(fixture_id)
	if fixture.is_empty() or fixture.get("played", false) != true:
		return _failure("リーグで消化していない試合は記録できません: " + fixture_id)
	if state.rewarded_match_ids.has(fixture_id):
		return _failure("同じ試合の報酬は受け取り済みです: " + fixture_id)
	if not result.get(MATCH_ACTIONS_KEY) is Array:
		return _failure("試合の記録（match_actions）が無い結果では報酬を作れません: " + fixture_id)
	# 結果に試合IDと両チームのIDがあれば、リーグの試合と一致するか確かめます（別の試合の結果は記録しません）。無い結果は従来どおり通します。
	if result.has("fixture_id") and result.has("home_id") and result.has("away_id"):
		var result_matches: bool = str(result["fixture_id"]) == fixture_id and str(result["home_id"]) == str(fixture.get("home_id", "")) and str(result["away_id"]) == str(fixture.get("away_id", ""))
		if not result_matches:
			return _failure("結果の試合がリーグの試合と一致しません: " + fixture_id)
	# 途中で失敗しても元の状態を変えないよう、作業用の複製で全ての処理を行います。
	var work: CampaignState = state.copy()
	var completed: Error = _campaign.mark_match_completed(work, fixture_id)
	if completed != OK:
		return _failure("試合の完了を記録できません: " + error_string(completed))
	var context: RewardContext = RewardContext.new(true, own_strength, opponent_strength, work.seed, work.season, work.week_index)
	var tokens: Array[TrainingTaskToken] = _rewards.build_rewards({"match_id": fixture_id, "own_team_id": work.club_id}, _events_from(result), context)
	_rewards.apply_rewards(work, tokens)
	# クラブの支持率と今季の収入も同じ作業用の複製で反映し、失敗した時は何も残しません（同じ試合は受け取り済みの印で一度だけ）。
	# 大会の規則（黄色カードの基準と支持率の倍率）は大会のIDから引きます。規則が無い時は既定の値（-1・1.0）を使います。
	var competition: String = str(fixture.get("league", ""))
	if competition.is_empty():
		competition = str(fixture.get("cup", ""))
	if competition.is_empty():
		competition = state.competition_state_id
	var yellow_threshold: int = -1
	var supporter_multiplier: float = 1.0
	if _competitions != null and not _competitions.definition(competition).is_empty():
		var definition: Dictionary = _competitions.definition(competition)
		yellow_threshold = definition["yellow_card_threshold"] as int
		supporter_multiplier = definition["supporter_multiplier"] as float
	if _club != null:
		var club_change: Dictionary = _club.apply_official_result_to_campaign(work, fixture, context, str(fixture.get("event_kind", "normal")), supporter_multiplier)
		if not (club_change["ok"] as bool):
			return _failure("クラブの経営を記録できません: " + str(club_change["error"]))
	# 稼働の反映も同じ作業用の複製で行い、失敗した時は課題も試合の完了も残しません。
	if _availability != null:
		var applied: Error = _availability.apply_match(work, competition, _events_from(result), yellow_threshold)
		if applied != OK:
			return _failure("選手の試合後の状態を記録できません: " + error_string(applied))
	# 連携と戦術の慣れも同じ複製で反映します（出場の記録が無ければ何もしません）。
	if _cohesion != null:
		var cohesion_applied: Error = _cohesion.apply_match(work, _events_from(result))
		if cohesion_applied != OK:
			return _failure("クラブの連携を記録できません: " + error_string(cohesion_applied))
	# 今季の選手の出場数と得点も同じ作業用の複製で1試合分だけ加えます（移籍市場の実績の係数に使う）。
	var season_applied: Error = PlayerSeasonRecord.apply_match(work, _events_from(result))
	if season_applied != OK:
		return _failure("選手の今季の記録を作れません: " + error_string(season_applied))
	# 今週この大会の公式戦を消化したことを記録します（週の終わりの出場停止の消化に使う）。
	if not competition.is_empty() and not work.week.played_competition_ids.has(competition):
		work.week.played_competition_ids.append(competition)
	work.rewarded_match_ids.append(fixture_id)
	state.assign_from(work)
	return {"ok": true, "error": "", "token_count": tokens.size()}


# {
#   責務: [_events_from: 結果のmatch_actionsから出来事の辞書の一覧を複製して取り出します]
#   処理: [1: 配列でなければ空を返す; 2: 辞書の要素だけを複製して順に詰める]
#   引数: [result: 試合の結果の辞書]
#   戻り値: [Array[Dictionary]: 出来事の辞書の一覧（発生順）]
# }
static func _events_from(result: Dictionary) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var actions: Variant = result.get(MATCH_ACTIONS_KEY, [])
	if not actions is Array:
		return events
	for item: Variant in actions as Array:
		if item is Dictionary:
			events.append((item as Dictionary).duplicate(true))
	return events


# {
#   責務: [_failure: 失敗の結果の辞書を作ります（状態は変えません）]
#   処理: [1: 成功の真偽を偽にし、理由と課題の数0を入れる]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [Dictionary: ok=false・error・token_count=0]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message, "token_count": 0}
