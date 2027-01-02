class_name PracticeTeamStrength
extends RefCounted

# {
#   責務: [PracticeTeamStrength: チームの先発の総合値から、練習試合と公式戦が共通で使うチームの強さを一つの関数で作ります。画面側が別々に計算しないための窓口です（#168）]
#   フィールド: [なし（静的な関数だけを持ちます）]
#   副作用: [なし。状態を読むだけで書き換えません]
#   エラー: [先発が空の時は0.0を返します（0除算はしません）]
#   補足: [総合値は既存の TransferPricing.overall_of を使い、疲労の下げ幅は既存の FatigueService.match_penalty を使います。成長は選手の記録（raw）に入っているため、渡すチームデータが成長後の値なら反映されます]
# }


# {
#   責務: [of_starters: 先発の選手の総合値の平均に、選手ごとの疲労の下げ幅を掛けてチームの強さを返します]
#   処理: [1: 先発が空なら0.0を返す; 2: 各先発の総合値（TransferPricing.overall_of）を求める; 3: 選手の疲労（無ければ0）から FatigueService.match_penalty の下げ幅を求め、総合値に（1 - 下げ幅）を掛ける; 4: 人数で割って平均を返す]
#   引数: [starters: 先発の選手の記録の配列（raw を持つ辞書。選手IDは TransferPlayerIds で求める）; fatigue_by_id: 選手IDから疲労（0〜100）への辞書（無い選手は0）; fatigue: 疲労の計算（下げ幅の係数を持つ）; overall_max: 総合値の上限（transfer_rules の値）]
#   戻り値: [float: 0〜overall_max のチームの強さ（先発が無ければ0.0）]
#   補足: [相手のチームの疲労を持たない時は、空の辞書を渡すと疲労の下げ幅は0になります]
# }
static func of_starters(starters: Array, fatigue_by_id: Dictionary, fatigue: FatigueService, overall_max: float) -> float:
	if starters.is_empty():
		return 0.0
	var total: float = 0.0
	var counted: int = 0
	for entry: Variant in starters:
		if not entry is Dictionary:
			continue
		var record: Dictionary = entry as Dictionary
		var player_id: String = TransferPlayerIds.player_id_of(record)
		var overall: float = TransferPricing.overall_of(record, overall_max)
		var level: float = fatigue_by_id.get(player_id, 0.0) as float
		var penalty: float = fatigue.match_penalty(level)
		total += overall * (1.0 - penalty)
		counted += 1
	if counted == 0:
		return 0.0
	return total / float(counted)


# {
#   責務: [fatigue_by_player: キャンペーンの状態から、指定した選手の現在の疲労の辞書を作ります]
#   処理: [1: 選手IDの一覧を順に読む; 2: 選手の状態の記録から稼働の状態を読み、疲労を辞書へ入れる; 3: 記録が無い選手は入れない（下げ幅0として扱う）]
#   引数: [state: キャンペーンの状態（読むだけ）; player_ids: 選手IDの一覧]
#   戻り値: [Dictionary: 選手IDから疲労（0〜100）への辞書]
# }
static func fatigue_by_player(state: CampaignState, player_ids: Array) -> Dictionary:
	var result: Dictionary = {}
	for item: Variant in player_ids:
		var player_id: String = str(item)
		var entry: Variant = state.player_campaign_states.get(player_id)
		if entry == null:
			continue
		var parsed: Dictionary = PlayerAvailabilityState.read(entry)
		if parsed.get("ok", false) as bool:
			result[player_id] = (parsed["state"] as PlayerAvailabilityState).fatigue
	return result
