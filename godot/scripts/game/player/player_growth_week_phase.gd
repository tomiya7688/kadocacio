# {
#   責務: [PlayerGrowthWeekPhase: advance_weekの「自主練と成長」の段階（autonomous_training）です。選手ごとに週の自主練と衰えを一回だけ行います]
#   フィールド: [_service: 選手の成長を計算するサービス]
#   補足: [CampaignService の差し込み口として渡します。段階の中で失敗すると、週の進行全体が拒否され元の状態は変わりません]
# }
class_name PlayerGrowthWeekPhase
extends CampaignWeekPhase

var _service: PlayerGrowthService = null


# {
#   責務: [_init: 成長のサービスを受け取り、段階の名前を autonomous_training にします]
#   処理: [1: 段階の名前を autonomous_training で親へ渡す; 2: サービスを保持する]
#   引数: [service: 選手の成長を計算するサービス]
#   戻り値: [void: 段階を作ります]
# }
func _init(service: PlayerGrowthService) -> void:
	super(&"autonomous_training")
	_service = service


# {
#   責務: [apply: 今週の全選手について、キャリアの補完・自主練・衰えを一回ずつ行います]
#   処理: [1: キャリアの無い古い保存を補う（失敗なら拒否）; 2: 選手IDを昇順に並べる; 3: 選手ごとに今週の特訓の有無を入れて成長を計算する（辞書の書き換えは成長のサービスが行う）; 4: 失敗が出たら中断してそのエラーを返す]
#   引数: [_state: advance_weekが作る作業用の複製（この中で書き換えます）]
#   戻り値: [Error: 全員成功ならOK。最初に失敗した選手のエラー（ERR_INVALID_DATA）]
#   副作用: [作業用の複製の選手の辞書（stats・career）を書き換えます]
# }
func apply(state: CampaignState) -> Error:
	var filled: Error = _service.ensure_careers(state)
	if filled != OK:
		return filled
	var keys: Array[String] = []
	for key: Variant in state.player_campaign_states.keys():
		keys.append(str(key))
	keys.sort()
	for player_id: String in keys:
		var player: Dictionary = state.player_campaign_states[player_id] as Dictionary
		var parsed: Dictionary = PlayerCareerState.from_dictionary(player_id, player[PlayerCareerState.DICTIONARY_KEY])
		if not (parsed["ok"] as bool):
			return ERR_INVALID_DATA
		var career: PlayerCareerState = parsed["career"] as PlayerCareerState
		# 特訓か出場のあった選手は、今週の活動として数えます（出場は試合の反映で記録されます）。
		var active: bool = state.week.trained_player_ids.has(player_id) or PlayerAvailabilityState.played_this_week(player, state.week_index)
		var context: GrowthContext = GrowthContext.new(state.seed, state.season, state.week_index, active)
		var result: GrowthResult = _service.apply_weekly_growth(player, career, context)
		if not result.ok:
			return result.error
	return OK
