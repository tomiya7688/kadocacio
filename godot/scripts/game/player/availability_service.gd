# {
#   責務: [AvailabilityService: 選手の出場・特訓の可否の問い合わせと、試合へ渡すチームの複製（疲労の反映）を行う窓口です]
#   フィールド: [_fatigue: 疲労の下げ幅の計算]
#   補足: [ラインナップの検証は、この窓口の can_play を共通の参照にします（ラインナップの画面は #171）。状態は書き換えません（複製を作るだけです）]
# }
class_name AvailabilityService
extends RefCounted

var _fatigue: FatigueService = null


# {
#   責務: [_init: 係数を受け取り、疲労の計算の部品を作ります]
#   処理: [1: 疲労の計算を作る]
#   引数: [rules: 検証済みの疲労の係数]
#   戻り値: [void: 窓口を作ります]
# }
func _init(rules: FatigueRules) -> void:
	_fatigue = FatigueService.new(rules)


# {
#   責務: [can_play: 選手が大会の試合に出られるかを返します]
#   処理: [1: 選手の状態があり読めるか確かめる（無ければ出られない）; 2: 怪我中でないか調べる; 3: 大会の出場停止の残りが0か調べる]
#   引数: [state: キャンペーンの状態; player_id: 選手ID; competition_id: 大会ID]
#   戻り値: [bool: 出られれば真]
# }
func can_play(state: CampaignState, player_id: String, competition_id: String) -> bool:
	if state == null or not state.player_campaign_states.has(player_id):
		return false
	var parsed: Dictionary = PlayerAvailabilityState.read(state.player_campaign_states[player_id])
	if not (parsed["ok"] as bool):
		return false
	var availability: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
	return not availability.is_injured() and availability.suspended_in(competition_id) == 0


# {
#   責務: [training_block_reason: 選手に特訓させられない理由を返します（特訓できれば空）]
#   処理: [1: 選手の状態が無い・読めないなら空を返す（特訓側の検証に任せる）; 2: 怪我中なら理由を返す]
#   引数: [state: キャンペーンの状態; player_id: 選手ID]
#   戻り値: [String: 特訓できない理由。できる時は空文字]
# }
func training_block_reason(state: CampaignState, player_id: String) -> String:
	if state == null or not state.player_campaign_states.has(player_id):
		return ""
	var parsed: Dictionary = PlayerAvailabilityState.read(state.player_campaign_states[player_id])
	if not (parsed["ok"] as bool):
		return ""
	if (parsed["state"] as PlayerAvailabilityState).is_injured():
		return "怪我のため特訓できません: " + player_id
	return ""


# {
#   責務: [build_match_team: 疲労で下げた能力を試合用の複製へ反映し、特訓の反映（TrainingService.build_match_team）に渡します]
#   処理: [1: 状態の複製を作る; 2: 選手ごとに、能力が数で揃っている選手だけ疲労の下げ幅を複製の能力へ掛ける; 3: 複製の状態で特訓の反映を行う]
#   引数: [state: キャンペーンの状態（書き換えない）; team_choice: 元のチームデータ（書き換えない）; training: 特訓の窓口]
#   戻り値: [Dictionary: 試合へ渡すチームデータの複製]
#   補足: [能力が数でない選手は下げずに、特訓の反映の側で元の値のまま渡されます（0を渡さないため）]
# }
func build_match_team(state: CampaignState, team_choice: Dictionary, training: TrainingService) -> Dictionary:
	if state == null:
		return training.build_match_team(state, team_choice)
	var work: CampaignState = state.copy()
	for player_id: String in sorted_ids(work):
		var entry: Dictionary = work.player_campaign_states[player_id] as Dictionary
		var parsed: Dictionary = PlayerAvailabilityState.read(entry)
		if not (parsed["ok"] as bool) or not entry.get("stats") is Dictionary:
			continue
		if not _stats_are_numbers(entry["stats"] as Dictionary):
			continue
		var availability: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
		entry["stats"] = _fatigue.penalized_stats(entry["stats"] as Dictionary, availability.fatigue)
	return training.build_match_team(work, team_choice)


# {
#   責務: [_stats_are_numbers: 能力の辞書の全ての値が整数か有限の実数かを確かめます]
#   処理: [1: 各値を確かめる; 2: 数でない値が一つでもあれば偽を返す]
#   引数: [stats: 能力の辞書]
#   戻り値: [bool: 全て数なら真]
# }
static func _stats_are_numbers(stats: Dictionary) -> bool:
	for key: Variant in stats:
		var value: Variant = stats[key]
		if not (value is int or value is float):
			return false
		if value is float and not is_finite(JsonValue.number(value, NAN)):
			return false
	return true


# {
#   責務: [sorted_ids: キャンペーンの選手IDを昇順の一覧にします（処理順を固定するため）]
#   処理: [1: 鍵を文字列にして集める; 2: 昇順に並べる]
#   引数: [state: キャンペーンの状態]
#   戻り値: [Array[String]: 選手IDの昇順の一覧]
# }
static func sorted_ids(state: CampaignState) -> Array[String]:
	var ids: Array[String] = []
	for key: Variant in state.player_campaign_states.keys():
		ids.append(str(key))
	ids.sort()
	return ids


# {
#   責務: [resistance_of: 選手の疲労耐性を0〜1に正規化した値を返します（能力が無ければ中央の0.5）]
#   処理: [1: 能力の辞書から FatigueResistance を読む; 2: 無ければ0.5; 3: 能力の範囲で正規化する]
#   引数: [entry: 選手の状態の辞書]
#   戻り値: [float: 疲労耐性（0〜1）]
# }
static func resistance_of(entry: Dictionary) -> float:
	var stats: Variant = entry.get("stats", {})
	if not stats is Dictionary or not (stats as Dictionary).has("FatigueResistance"):
		return 0.5
	return StatScale.normalize((stats as Dictionary)["FatigueResistance"], 0.5)
