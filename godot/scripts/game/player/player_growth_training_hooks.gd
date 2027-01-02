# {
#   責務: [PlayerGrowthTrainingHooks: TrainingHooks の伸びしろの差し込み口を差し替え、特訓の予告と確定の両方に成長の倍率を効かせます]
#   フィールド: [_service: 倍率を計算する成長のサービス; _state: 倍率の元になるキャンペーンの状態（TrainingService に渡すものと同じ状態を渡します）]
#   補足: [キャリアの無い選手と読めないキャリアは倍率1.0です。既存の TrainingService の検査は、既定の TrainingHooks のままで動きます]
# }
class_name PlayerGrowthTrainingHooks
extends TrainingHooks

var _service: PlayerGrowthService = null
var _state: CampaignState = null


# {
#   責務: [_init: 成長のサービスと、倍率の元になる状態を受け取ります]
#   処理: [1: サービスを保持する; 2: 状態を保持する]
#   引数: [service: 倍率を計算する成長のサービス; state: 特訓の予告と確定に使うキャンペーンの状態]
#   戻り値: [void: 差し込み口を作ります]
# }
func _init(service: PlayerGrowthService, state: CampaignState) -> void:
	_service = service
	_state = state


# {
#   責務: [growth_multiplier: 選手の能力の上がり幅に掛ける倍率を、キャリアから返します]
#   処理: [1: 状態から選手の辞書を探す; 2: career の項目を読む（失敗なら1.0）; 3: サービスの training_multiplier を返す]
#   引数: [player_id: 対象選手ID; _stat_key: 能力キー（倍率は能力に依らないため使わない）]
#   戻り値: [float: 上がり幅に掛ける倍率]
# }
func growth_multiplier(player_id: String, _stat_key: String) -> float:
	if _state == null or not _state.player_campaign_states.has(player_id):
		return 1.0
	var entry: Variant = _state.player_campaign_states[player_id]
	if not entry is Dictionary or not (entry as Dictionary).has(PlayerCareerState.DICTIONARY_KEY):
		return 1.0
	var parsed: Dictionary = PlayerCareerState.from_dictionary(player_id, (entry as Dictionary)[PlayerCareerState.DICTIONARY_KEY])
	if not (parsed["ok"] as bool):
		return 1.0
	return _service.training_multiplier(parsed["career"] as PlayerCareerState)
