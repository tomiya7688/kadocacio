# {
#   責務: [FatigueService: 疲労の加算・週の回復・試合への能力のペナルティを、係数データに従って計算します]
#   フィールド: [_rules: 係数（godot/data/game/fatigue_rules.json の検証済みの値）]
#   補足: [試合の出場量は、既存の試合記録（stamina）の走行距離で代用します（分数の記録が無いため）。計算は稼働の状態を書き換えるだけで、乱数は使いません]
# }
class_name FatigueService
extends RefCounted

var _rules: FatigueRules = null


# {
#   責務: [_init: 係数を受け取って保持します]
#   処理: [1: 係数を保持する]
#   引数: [rules: 検証済みの疲労の係数]
#   戻り値: [void: 計算の窓口を作ります]
# }
func _init(rules: FatigueRules) -> void:
	_rules = rules


# {
#   責務: [match_gain: 一試合の出場で増える疲労を計算します]
#   処理: [1: 走行距離を全試合の基準距離で割り、上限で収める（出場量）; 2: 残量比が低いほど強度を上げる; 3: 基本の加算に出場量と強度を掛ける]
#   引数: [distance: 試合の走行距離（出場が無ければ0）; stamina_ratio: 試合終了時の体力の比（0〜1）]
#   戻り値: [float: 増える疲労（0以上の実数）]
# }
func match_gain(distance: float, stamina_ratio: float) -> float:
	var load: float = clampf(distance / _rules.number("full_match_distance"), 0.0, _rules.number("max_distance_ratio"))
	var intensity: float = 1.0 + _rules.number("intensity_weight") * (1.0 - clampf(stamina_ratio, 0.0, 1.0))
	return _rules.number("match_base_gain") * load * intensity


# {
#   責務: [match_gain_by_minutes: 分数で測った出場で増える疲労を計算します（90分の出場が基準）]
#   処理: [1: 分数を全試合の分数で割り、上限で収める（出場量）; 2: 残量比が低いほど強度を上げる; 3: 基本の加算に出場量と強度を掛ける]
#   引数: [minutes: 出場の分数（0以上）; stamina_ratio: 試合終了時の体力の比（0〜1）]
#   戻り値: [float: 増える疲労（0以上の実数）]
# }
func match_gain_by_minutes(minutes: float, stamina_ratio: float) -> float:
	var load: float = clampf(minutes / _rules.number("full_match_minutes"), 0.0, _rules.number("max_distance_ratio"))
	var intensity: float = 1.0 + _rules.number("intensity_weight") * (1.0 - clampf(stamina_ratio, 0.0, 1.0))
	return _rules.number("match_base_gain") * load * intensity


# {
#   責務: [apply_match_load: 出場の分の疲労を稼働の状態へ加え、出場量を記録します]
#   処理: [1: 出場で増える疲労を計算し、負荷の倍率を掛ける; 2: 0〜100に収めて加える; 3: 直近の出場の走行距離を入れる]
#   引数: [state: 稼働の状態（書き換える）; distance: 走行距離; stamina_ratio: 試合終了時の体力の比; minutes: 出場の分数（取れない時は負の値。既定-1）; load_multiplier: 負荷の倍率（既定1.0。練習試合の強さの比に応じた係数。0以上）]
#   戻り値: [void: 稼働の状態を書き換えます]
#   補足: [分数が無い時は直近の出場の分数を0にします（分数が取れない古い記録）]
# }
func apply_match_load(state: PlayerAvailabilityState, distance: float, stamina_ratio: float, minutes: float = -1.0, load_multiplier: float = 1.0) -> void:
	# 分数が取れた時は分数で出場量を測り、取れない時は従来どおり走行距離で測ります。
	var gain: float = match_gain(distance, stamina_ratio) if minutes < 0.0 else match_gain_by_minutes(minutes, stamina_ratio)
	# 負荷の倍率は疲労の増える量にだけ一回掛けます（出場の分数や記録は変えません）。
	gain *= maxf(0.0, load_multiplier)
	state.fatigue = PlayerAvailabilityState.clamp_fatigue(state.fatigue + gain)
	state.last_match_distance = distance
	state.last_match_minutes = maxf(0.0, minutes)


# {
#   責務: [apply_training_load: 特訓の疲労（予告の fatigue_delta）を稼働の状態へ加えます]
#   処理: [1: 0〜100に収めて加える]
#   引数: [state: 稼働の状態（書き換える）; delta: 加える疲労]
#   戻り値: [void: 稼働の状態を書き換えます]
# }
func apply_training_load(state: PlayerAvailabilityState, delta: float) -> void:
	state.fatigue = PlayerAvailabilityState.clamp_fatigue(state.fatigue + delta)


# {
#   責務: [apply_week_recovery: 週の回復を稼働の状態へ一回だけ行います]
#   処理: [1: 一定の回復（weekly_recovery）を計算する; 2: 今の疲労に比例する回復（weekly_recovery_ratio × 今の疲労）を足す; 3: 休養の選手は休養の上乗せを足す; 4: 0〜100に収めて引く]
#   引数: [state: 稼働の状態（書き換える）; rested: 今週休養を選んだか]
#   戻り値: [void: 稼働の状態を書き換えます]
#   補足: [比例の回復は、疲労が高いほど多く戻るため、上限か0のどちらかに張り付くのを防ぎます。weekly_recovery_ratio が無い古い係数は 0 として読まれます（FatigueRules）]
# }
func apply_week_recovery(state: PlayerAvailabilityState, rested: bool) -> void:
	var current: float = state.fatigue
	var amount: float = _rules.number("weekly_recovery") + _rules.number("weekly_recovery_ratio") * current + (_rules.number("rest_bonus") if rested else 0.0)
	state.fatigue = PlayerAvailabilityState.clamp_fatigue(current - amount)


# {
#   責務: [match_penalty: 疲労による能力の下げ幅（0〜最大）を返します]
#   処理: [1: 疲労が開始の値を超えた分を、開始から100までの割合にする（0〜1に収める）; 2: 最大の下げ幅を掛ける]
#   引数: [fatigue: 疲労（0〜100）]
#   戻り値: [float: 能力に掛ける下げ幅（0以上、最大値以下）]
# }
func match_penalty(fatigue: float) -> float:
	var start: float = _rules.number("start_fatigue")
	var span: float = maxf(PlayerAvailabilityState.FATIGUE_MAX - start, 1.0e-9)
	var over: float = clampf((fatigue - start) / span, 0.0, 1.0)
	return _rules.number("max_penalty") * over


# {
#   責務: [penalized_stats: 能力の値の辞書へ疲労の下げ幅を掛けた複製を返します（試合へ渡す複製に使います）]
#   処理: [1: 下げ幅から掛ける係数を作る; 2: 各能力を整数にして係数を掛け、四捨五入して能力の範囲に収める]
#   引数: [stats: 能力キーから整数の辞書（書き換えない）; fatigue: 疲労（0〜100）]
#   戻り値: [Dictionary: 能力キーから整数の新しい辞書]
#   補足: [下げ幅が0の時は元の値と同じです。初期の体力は試合核が直接受け取らないため、最大体力（MaxStamina）も同じ割合で下げて代用します]
# }
func penalized_stats(stats: Dictionary, fatigue: float) -> Dictionary:
	var factor: float = 1.0 - match_penalty(fatigue)
	var bounds: Array[float] = StatScale.current_bounds()
	var low: int = roundi(bounds[0])
	var high: int = roundi(bounds[1])
	var result: Dictionary = {}
	for key: Variant in stats:
		var value: int = TrainingService.whole_value(stats[key])
		result[str(key)] = clampi(roundi(float(value) * factor), low, high)
	return result
