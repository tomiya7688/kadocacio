# {
#   責務: [FatigueTrainingHooks: TrainingHooks の疲労の差し込み口を差し替え、特訓の疲労の加算・怪我の判定・怪我中の特訓の拒否を行います。伸びしろの倍率は渡された別の差し込み口へ委ねます]
#   フィールド: [_growth: 伸びしろの倍率を返す差し込み口（既定は倍率1）; _rules: 係数; _fatigue: 疲労の加算; _injury: 怪我の判定; _availability: 特訓の可否の問い合わせ]
#   補足: [PlayerGrowthTrainingHooks を growth に渡せば、成長の倍率と疲労の両方が効きます。疲労の正本は稼働の状態（availability）です]
# }
class_name FatigueTrainingHooks
extends TrainingHooks

var _growth: TrainingHooks = null
var _rules: FatigueRules = null
var _fatigue: FatigueService = null
var _injury: InjuryService = null
var _availability: AvailabilityService = null


# {
#   責務: [_init: 係数と、伸びしろの差し込み口を受け取り、疲労の部品を作ります]
#   処理: [1: 係数を保持する; 2: 伸びしろの差し込み口が無ければ既定（倍率1）を使う; 3: 疲労・怪我・特訓の可否の部品を作る]
#   引数: [rules: 検証済みの疲労の係数; growth: 伸びしろの倍率を返す差し込み口（省略可。PlayerGrowthTrainingHooks など）]
#   戻り値: [void: 差し込み口を作ります]
# }
func _init(rules: FatigueRules, growth: TrainingHooks = null) -> void:
	_rules = rules
	_growth = growth if growth != null else TrainingHooks.new()
	_fatigue = FatigueService.new(rules)
	_injury = InjuryService.new(rules)
	_availability = AvailabilityService.new(rules)


# {
#   責務: [growth_multiplier: 能力の上がり幅に掛ける倍率を、渡された伸びしろの差し込み口から返します]
#   処理: [1: 委ねた差し込み口の倍率を返す]
#   引数: [player_id: 対象選手ID; stat_key: 能力キー]
#   戻り値: [float: 上がり幅に掛ける倍率]
# }
func growth_multiplier(player_id: String, stat_key: String) -> float:
	return _growth.growth_multiplier(player_id, stat_key)


# {
#   責務: [training_blocked: 怪我中の選手の特訓を拒否する理由を返します]
#   処理: [1: 稼働の状態の窓口に問い合わせる]
#   引数: [state: キャンペーンの状態; player_id: 対象選手ID]
#   戻り値: [String: 特訓できない理由（できる時は空）]
# }
func training_blocked(state: CampaignState, player_id: String) -> String:
	return _availability.training_block_reason(state, player_id)


# {
#   責務: [apply_fatigue: 特訓の疲労（予告の fatigue_delta）を選手の稼働の状態へ加えます]
#   処理: [1: 選手の稼働の状態を読む（壊れていれば失敗）; 2: 疲労を加えて0〜100に収める; 3: 選手の辞書へ書き戻す]
#   引数: [player_state: 選手の状態の辞書（作業用の複製。直接書き換える）; delta: 加える疲労]
#   戻り値: [Error: 成功はOK。壊れた状態は ERR_INVALID_DATA（呼び出し側は確定を取り消す）]
#   副作用: [player_state の availability と fatigue を書き換えます]
# }
func apply_fatigue(player_state: Dictionary, delta: int) -> Error:
	var parsed: Dictionary = PlayerAvailabilityState.read(player_state)
	if not (parsed["ok"] as bool):
		return ERR_INVALID_DATA
	var availability: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
	_fatigue.apply_training_load(availability, float(delta))
	availability.write(player_state)
	return OK


# {
#   責務: [after_training: 特訓の確定の後に一回だけ、怪我の判定を行います]
#   処理: [1: 選手の辞書と稼働の状態を読む（壊れていれば失敗）; 2: 特訓用の基本確率で怪我の判定を一回行う; 3: 選手の辞書へ書き戻す]
#   引数: [work: 作業用の複製の状態（書き換える）; player_id: 対象選手ID]
#   戻り値: [Error: 成功はOK。読めない時は ERR_INVALID_DATA]
#   副作用: [怪我が起きた時だけ、選手の稼働の状態の怪我の項目を書き換えます]
# }
func after_training(work: CampaignState, player_id: String) -> Error:
	if not work.player_campaign_states.has(player_id):
		return ERR_INVALID_DATA
	var entry: Dictionary = work.player_campaign_states[player_id] as Dictionary
	var parsed: Dictionary = PlayerAvailabilityState.read(entry)
	if not (parsed["ok"] as bool):
		return ERR_INVALID_DATA
	var availability: PlayerAvailabilityState = parsed["state"] as PlayerAvailabilityState
	_injury.roll(work, player_id, availability, "training", _rules.number("training_base_probability"), 0.0, AvailabilityService.resistance_of(entry))
	availability.write(entry)
	return OK
