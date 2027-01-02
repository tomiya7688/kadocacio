class_name CampaignStandardPhases
extends RefCounted

# {
#   責務: [CampaignStandardPhases: 週の進行の標準の段階の組（移籍・稼働・疲労の回復・自律の成長・連携の低下）を一か所で作ります。呼び出し側が段階を忘れて疲労が回復しない事故を防ぎます（#168）]
#   フィールド: [なし（状態を持たず、段階の組を作る静的な関数だけを持つ）]
#   副作用: [なし（段階の部品を新しく作って返すだけです）]
#   補足: [段階の名前は CampaignService.PHASE_ORDER と同じです。試験と練習試合の比較はこの組を使います]
# }


# {
#   責務: [build: 週の進行に差し込む標準の段階の組を作ります]
#   処理: [1: 稼働の段階と疲労の回復の段階を係数から作る; 2: 移籍・自律の成長・連携の低下の段階を、渡された窓口から作る; 3: 段階の名前と段階の組を辞書にして返す]
#   引数: [fatigue: 疲労の係数; growth: 成長の窓口; transfer: 移籍の窓口（null可。その時は移籍の段階を入れない）; cohesion: 連携の係数（null可。その時は連携の段階を入れない）]
#   戻り値: [Dictionary: 段階の名前から段階の部品への辞書（CampaignService.new の第二引数に渡す）]
#   補足: [窓口や係数が null の段階は入れません。疲労の回復の段階は fatigue が必須です（null なら空の辞書を返し、呼び出し側が検出できます）]
# }
static func build(fatigue: FatigueRules, growth: PlayerGrowthService, transfer: TransferService, cohesion: CohesionRules) -> Dictionary:
	var phases: Dictionary = {}
	if fatigue == null:
		return phases
	phases[&"availability"] = AvailabilityWeekPhase.new(fatigue)
	phases[&"fatigue_recovery"] = FatigueWeekPhase.new(fatigue)
	if transfer != null:
		phases[&"negotiation"] = TransferWeekPhase.new(transfer)
	if growth != null:
		phases[&"autonomous_training"] = PlayerGrowthWeekPhase.new(growth)
	if cohesion != null:
		phases[&"cohesion_decay"] = CohesionWeekPhase.new(cohesion)
	return phases
