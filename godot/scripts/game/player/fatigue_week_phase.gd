# {
#   責務: [FatigueWeekPhase: advance_week の「疲労の回復」の段階（fatigue_recovery）です。全選手の週の回復を一回だけ行い、休養の選手は上乗せを得ます]
#   フィールド: [_fatigue: 疲労の回復の計算]
#   補足: [段階の中で失敗すると、週の進行全体が拒否され元の状態は変わりません]
# }
class_name FatigueWeekPhase
extends CampaignWeekPhase

var _fatigue: FatigueService = null


# {
#   責務: [_init: 係数を受け取り、段階の名前を fatigue_recovery にします]
#   処理: [1: 段階の名前を fatigue_recovery で親へ渡す; 2: 疲労の計算を作る]
#   引数: [rules: 検証済みの疲労の係数]
#   戻り値: [void: 段階を作ります]
# }
func _init(rules: FatigueRules) -> void:
	super(&"fatigue_recovery")
	_fatigue = FatigueService.new(rules)


# {
#   責務: [apply: 全選手の疲労を今週の回復の分だけ下げます]
#   処理: [1: 選手IDを昇順に並べる; 2: 選手ごとに稼働の状態を読み、休養の有無で回復を計算して書き戻す（壊れた状態は失敗）]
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
		_fatigue.apply_week_recovery(availability, state.week.rested_player_ids.has(player_id))
		availability.write(entry as Dictionary)
	return OK
