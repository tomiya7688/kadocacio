# {
#   責務: [CampaignService: キャンペーンの週進行を行うapplication serviceです。試合・特訓の記録と、advance_weekの固定順の更新を、この一か所で行います]
#   フィールド: [PHASE_ORDER: advance_weekの固定順（2〜7の差し込み口の名前）; _calendar: 公式戦を読むカレンダー; _phases: 差し込み口の名前からCampaignWeekPhaseへの辞書（未指定は既定の何もしない部品）]
#   補足: [状態を変える操作はこのサービスを通します。GUIは状態を直接書き換えません]
# }
class_name CampaignService
extends RefCounted

const PHASE_ORDER: Array[StringName] = [&"negotiation", &"availability", &"fatigue_recovery", &"autonomous_training", &"cohesion_decay", &"contract_season"]

var _calendar: CampaignCalendar = null
var _phases: Dictionary = {}


# {
#   責務: [_init: カレンダーと差し込み口を受け取り、固定順の各差し込み口を揃えます]
#   処理: [1: カレンダーを保持する; 2: 固定順の各名前について、渡された部品か既定の何もしない部品を選ぶ]
#   引数: [calendar: 公式戦を読むカレンダー; phases: 差し込み口の名前からCampaignWeekPhaseへの辞書（省略可。固定順以外の鍵は無視します）]
#   戻り値: [void: 差し込み口を揃えた状態を作ります]
# }
func _init(calendar: CampaignCalendar, phases: Dictionary = {}) -> void:
	_calendar = calendar
	for phase_id: StringName in PHASE_ORDER:
		var given: Variant = phases.get(phase_id, null)
		if given is CampaignWeekPhase:
			_phases[phase_id] = given
		else:
			_phases[phase_id] = CampaignWeekPhase.new(phase_id)


# {
#   責務: [create_campaign: 新しいキャンペーンの状態を作り、第1週の公式戦をカレンダーから入れます。保存や既存の状態には触れません]
#   処理: [1: campaign_idが保存用の規則に合うか確かめる; 2: 季が1以上で、クラブIDが空でないか確かめる; 3: 第1週の状態を作り基本の値を入れる; 4: カレンダーから季の第0週の公式戦を読んで入れる]
#   引数: [campaign_id: キャンペーンのID（保存フォルダ名と同じ規則）; campaign_seed: 乱数の基になる64ビットの値; season: 季（1開始）; club_id: 利用者のクラブのチームID; competition_state_id: 参照するリーグ状態のID]
#   戻り値: [Dictionary: ok（成功の真偽）・state（成功時の新しい状態、失敗時はnull）・error（失敗の理由。成功時は空文字）]
#   エラー: [不正なcampaign_id（規則外の文字・予約名・長すぎる）; 季が1未満; 空のclub_id]
#   副作用: [無し（新しい状態を返すだけです）]
#   補足: [カレンダーが無い時は第1週の公式戦を空にします（日程を作らず、読むだけです）]
# }
func create_campaign(campaign_id: String, campaign_seed: int, season: int, club_id: String, competition_state_id: String) -> Dictionary:
	if not CampaignSaveCodec.is_valid_campaign_id(campaign_id):
		return {"ok": false, "state": null, "error": "campaign_idが不正です"}
	if season < 1:
		return {"ok": false, "state": null, "error": "seasonは1以上で指定します"}
	if club_id.is_empty():
		return {"ok": false, "state": null, "error": "club_idが空です"}
	var state: CampaignState = CampaignState.new()
	state.campaign_id = campaign_id
	state.seed = campaign_seed
	state.season = season
	state.week_index = 0
	state.club_id = club_id
	state.competition_state_id = competition_state_id
	# 第1週は季の0週目に残っている公式戦を、カレンダーから読んで入れます。
	state.week = WeekState.new()
	state.week.official_fixture_id = "" if _calendar == null else _calendar.official_fixture_id(season, 0, club_id)
	return {"ok": true, "state": state, "error": ""}
# {
#   責務: [can_play_match: 今週の公式戦を行えるかを返します]
#   処理: [1: 今週に公式戦のIDがあるか調べる; 2: 試合が未完了で練習試合を行っていないか調べる]
#   引数: [state: キャンペーンの状態]
#   戻り値: [bool: 行えればtrue]
# }
func can_play_match(state: CampaignState) -> bool:
	var week: WeekState = state.week
	return week.official_fixture_id != "" and not week.match_completed and week.practice_fixture_id.is_empty()


# {
#   責務: [mark_practice_completed: 今週の練習試合を完了として記録します（公式戦の印と同じ規則の練習試合版。#168）]
#   処理: [1: 今週に公式戦があれば拒否する; 2: 今週が既に試合済みなら拒否する; 3: 選んだ練習試合のIDと一致するか確かめる; 4: 完了を記録する]
#   引数: [state: キャンペーンの状態（作業用の複製を渡す）; fixture_id: 完了した練習試合のID]
#   戻り値: [Error: 記録できたらOK。拒否の理由はエラーの種類で返す]
#   副作用: [成功時だけ、今週の試合完了の印を立てます]
#   エラー: [ERR_UNAVAILABLE: 今週に公式戦がある; ERR_ALREADY_IN_USE: 今週の試合が既に済んでいる; ERR_INVALID_PARAMETER: IDが今週選んだ練習試合と一致しない]
# }
func mark_practice_completed(state: CampaignState, fixture_id: String) -> Error:
	var week: WeekState = state.week
	if not week.official_fixture_id.is_empty():
		return ERR_UNAVAILABLE
	if week.match_completed:
		return ERR_ALREADY_IN_USE
	if week.practice_fixture_id.is_empty() or week.practice_fixture_id != fixture_id:
		return ERR_INVALID_PARAMETER
	week.match_completed = true
	return OK


# {
#   責務: [mark_match_completed: 今週の公式戦を完了として記録します]
#   処理: [1: 今週が既に試合済みか練習試合済みなら拒否する; 2: IDが今週の公式戦と一致するか確かめる; 3: 完了を記録する]
#   引数: [state: キャンペーンの状態; fixture_id: 完了した試合のID]
#   戻り値: [Error: 記録できたらOK。拒否の理由はエラーの種類で返す]
#   副作用: [成功時だけ、今週の試合完了の印を立てます]
#   エラー: [ERR_ALREADY_IN_USE: 今週の試合が既に一つ済んでいる; ERR_INVALID_PARAMETER: IDが今週の公式戦ではない]
# }
func mark_match_completed(state: CampaignState, fixture_id: String) -> Error:
	var week: WeekState = state.week
	if week.match_completed or not week.practice_fixture_id.is_empty():
		return ERR_ALREADY_IN_USE
	if week.official_fixture_id.is_empty() or week.official_fixture_id != fixture_id:
		return ERR_INVALID_PARAMETER
	week.match_completed = true
	return OK


# {
#   責務: [can_train_player: 選手に今週の特訓をできるかを返します]
#   処理: [1: 選手IDが空でないか調べる; 2: 今週まだ特訓していないか調べる]
#   引数: [state: キャンペーンの状態; player_id: 選手ID]
#   戻り値: [bool: 特訓できればtrue]
# }
func can_train_player(state: CampaignState, player_id: String) -> bool:
	return not player_id.is_empty() and not state.week.trained_player_ids.has(player_id)


# {
#   責務: [mark_player_trained: 選手の今週の特訓を記録します（1選手1週1回）]
#   処理: [1: 選手IDが空なら拒否する; 2: 今週既に特訓済みなら拒否する; 3: 一覧へ追加する]
#   引数: [state: キャンペーンの状態; player_id: 特訓した選手ID]
#   戻り値: [Error: 記録できたらOK]
#   副作用: [成功時だけ、今週の特訓一覧へ選手IDを加えます]
#   エラー: [ERR_INVALID_PARAMETER: 選手IDが空; ERR_ALREADY_EXISTS: 今週既に特訓済み]
# }
func mark_player_trained(state: CampaignState, player_id: String) -> Error:
	if player_id.is_empty():
		return ERR_INVALID_PARAMETER
	if state.week.trained_player_ids.has(player_id):
		return ERR_ALREADY_EXISTS
	state.week.trained_player_ids.append(player_id)
	return OK


# {
#   責務: [advance_week: 今週を次の週へ進め、固定順の週の処理を行い、保存できる結果を返します。拒否か失敗の時は状態を一切変えません]
#   処理: [1: 今週の公式戦が未消化なら拒否する; 2: 作業用の複製を作る; 3: PHASE_ORDERの順に差し込み口を呼ぶ（失敗で中断）; 4: カレンダーから次の週の公式戦を読む; 5: 週の番号を1増やし、新しい週の状態を作る; 6: 作業用の複製を元の状態へ写す; 7: 保存用の辞書を作って成功の結果を返す]
#   引数: [state: 進める対象のキャンペーンの状態]
#   戻り値: [CampaignAdvanceResult: 成否・理由・前後の週・次の公式戦・保存用の辞書]
#   副作用: [成功した時だけ state の内容を新しい週へ置き換えます]
#   エラー: [ERR_UNAVAILABLE: 今週の公式戦が未消化; 差し込み口の失敗: その差し込み口のエラー]
#   補足: [差し込み口は作業用の複製に対して呼ばれるため、途中で失敗しても元の状態は変わりません]
# }
func advance_week(state: CampaignState) -> CampaignAdvanceResult:
	# 今週の公式戦を消化していなければ、次の週へ進めません。
	if state.week.official_fixture_id != "" and not state.week.match_completed:
		return CampaignAdvanceResult.failed(ERR_UNAVAILABLE, "今週の公式戦が未消化のため進められません")
	# 途中の失敗で元の状態を壊さないよう、作業用の複製で全ての処理を行います。
	var work: CampaignState = state.copy()
	var phase_error: Error = _run_phases(work)
	if phase_error != OK:
		return CampaignAdvanceResult.failed(phase_error, "週の処理が失敗したため進められません")
	var before: int = work.week_index
	# カレンダーが無い時は次の週の公式戦を空にします（日程を作らず、読むだけです）。
	var next_fixture: String = "" if _calendar == null else _calendar.official_fixture_id(work.season, before + 1, work.club_id)
	work.week_index = before + 1
	work.week = WeekState.new()
	work.week.official_fixture_id = next_fixture
	# 全ての処理が成功した時だけ、元の状態へ写します。
	state.assign_from(work)
	var saved: Dictionary = CampaignSaveCodec.encode(state)
	return CampaignAdvanceResult.succeeded(before, state.week_index, state.season, next_fixture, saved)


# {
#   責務: [_run_phases: 固定順の差し込み口を一つずつ呼びます]
#   処理: [1: PHASE_ORDERの順に各差し込み口の名前を取り出す; 2: 差し込み口のapplyを作業用の状態で呼ぶ; 3: 失敗の値が出たら中断してそのエラーを返す]
#   引数: [work: 作業用の複製の状態]
#   戻り値: [Error: 全て成功ならOK。最初に失敗した差し込み口のエラー]
# }
func _run_phases(work: CampaignState) -> Error:
	for phase_id: StringName in PHASE_ORDER:
		var phase: CampaignWeekPhase = _phases[phase_id] as CampaignWeekPhase
		var error: Error = phase.apply(work)
		if error != OK:
			return error
	return OK
