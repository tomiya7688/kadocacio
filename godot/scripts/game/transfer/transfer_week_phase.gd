# {
#   責務: [TransferWeekPhase: 週の進行の交渉の段階（negotiation）で、保留のオファーの返答を決め、次の週の候補を選び直します]
#   フィールド: [_service: 移籍市場の窓口]
#   補足: [CampaignService.advance_week の作業用の複製の上で動くため、失敗した時は週全体が進みません。次の週の候補は、進める前の週の値から決まります]
# }
class_name TransferWeekPhase
extends CampaignWeekPhase

var _service: TransferService = null


# {
#   責務: [_init: 段階の名前（negotiation）と移籍市場の窓口を保持します]
#   処理: [1: 段階の名前を negotiation にする; 2: 窓口を保持する]
#   引数: [service: 移籍市場の窓口]
#   戻り値: [void: 段階を作ります]
# }
func _init(service: TransferService) -> void:
	super(&"negotiation")
	_service = service


# {
#   責務: [apply: 週の終わりに返答を決め、次の週の候補を決めます]
#   処理: [1: resolve_week で保留のオファーの返答を決める; 2: 次の週（week_index + 1）の候補を refresh_pool で選び直す]
#   引数: [state: 作業用のキャンペーンの状態（進行の途中の複製）]
#   戻り値: [Error: 成功はOK。どちらかが失敗すると ERR_INVALID_DATA を返し、週は進みません]
#   副作用: [作業用の状態の移籍市場・クラブの経営・選手の状態を書き換えます]
# }
func apply(state: CampaignState) -> Error:
	var resolved: Dictionary = _service.resolve_week(state)
	if not (resolved["ok"] as bool):
		return ERR_INVALID_DATA
	var pooled: Dictionary = _service.refresh_pool(state, state.week_index + 1)
	if not (pooled["ok"] as bool):
		return ERR_INVALID_DATA
	return OK
