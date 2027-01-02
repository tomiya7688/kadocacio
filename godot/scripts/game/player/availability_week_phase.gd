# {
#   責務: [AvailabilityWeekPhase: advance_week の「出場停止・怪我の残り週」の段階（availability）です。選手ごとに週の終わりの消化を一回だけ行います]
#   フィールド: [_injury: 怪我の残り週の減算; _suspension: 出場停止の消化]
#   補足: [段階の中で失敗すると、週の進行全体が拒否され元の状態は変わりません]
# }
class_name AvailabilityWeekPhase
extends CampaignWeekPhase

var _injury: InjuryService = null
var _suspension: SuspensionService = null


# {
#   責務: [_init: 係数を受け取り、段階の名前を availability にします]
#   処理: [1: 段階の名前を availability で親へ渡す; 2: 怪我と出場停止の部品を作る]
#   引数: [rules: 検証済みの疲労の係数]
#   戻り値: [void: 段階を作ります]
# }
func _init(rules: FatigueRules) -> void:
	super(&"availability")
	_injury = InjuryService.new(rules)
	_suspension = SuspensionService.new(rules)


# {
#   責務: [apply: 全選手の怪我の残り週と出場停止の残りを今週の分だけ消化します]
#   処理: [1: 選手IDを昇順に並べる; 2: 選手ごとに稼働の状態を読み、怪我を消化し、今週消化した大会の出場停止を消化して書き戻す（壊れた状態は失敗）]
#   引数: [state: advance_week が作る作業用の複製（この中で書き換えます）]
#   戻り値: [Error: 全員成功ならOK。壊れた選手の状態は ERR_INVALID_DATA]
#   副作用: [作業用の複製の選手の辞書（availability・fatigue）を書き換えます]
# }
func apply(state: CampaignState) -> Error:
	for player_id: String in AvailabilityService.sorted_ids(state):
		var entry: Variant = state.player_campaign_states[player_id]
		if not entry is Dictionary:
			return ERR_INVALID_DATA
		var parsed: Dictionary = PlayerAvailabilityState.read(entry)
		if not (parsed["ok"] as bool):
			return ERR_INVALID_DATA
		var availability: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
		_injury.tick(availability, state.week_index)
		_suspension.tick_week(availability, state.week_index, state.week.played_competition_ids)
		availability.write(entry as Dictionary)
	return OK
