# {
#   責務: [InjuryService: 試合後と特訓後の怪我の判定と、週ごとの残り週の減算を行います]
#   フィールド: [SUBSYSTEM_PREFIX: 怪我の乱数の流れの接頭辞; _rules: 係数（怪我の確率・種類）]
#   補足: [怪我の抽選は CampaignRandomStream から作り、キャンペーンの種・季・週・選手IDだけで決まります（選手の処理順や辞書の順に依りません）]
# }
class_name InjuryService
extends RefCounted

const SUBSYSTEM_PREFIX: String = "availability/injury/"

var _rules: FatigueRules = null


# {
#   責務: [_init: 係数を受け取って保持します]
#   処理: [1: 係数を保持する]
#   引数: [rules: 検証済みの疲労の係数]
#   戻り値: [void: 判定の窓口を作ります]
# }
func _init(rules: FatigueRules) -> void:
	_rules = rules


# {
#   責務: [probability: 怪我の起きる確率を計算します]
#   処理: [1: 基本の確率に疲労と出場量の加点を足す; 2: 疲労への耐性（0〜1）が高いほど下げる; 3: 0〜最大値に収める]
#   引数: [base: 基本の確率（試合後か特訓後か）; fatigue: 疲労（0〜100）; load_ratio: 出場量の比（0〜上限）; resistance: 疲労耐性の正規化した値（0〜1）]
#   戻り値: [float: 怪我の確率（0〜最大値）]
# }
func probability(base: float, fatigue: float, load_ratio: float, resistance: float) -> float:
	var raw: float = base + _rules.number("fatigue_weight") * (fatigue / PlayerAvailabilityState.FATIGUE_MAX) + _rules.number("load_weight") * load_ratio
	raw *= 1.0 - _rules.number("resistance_weight") * clampf(resistance, 0.0, 1.0)
	return clampf(raw, 0.0, _rules.number("max_probability"))


# {
#   責務: [roll: 怪我の判定を一回行い、怪我が起きたら種類と残り週を稼働の状態へ入れます]
#   処理: [1: 既に怪我中なら判定しない; 2: 確率を計算する; 3: 状態だけで決まる乱数の流れを作る; 4: 一回目の乱数が確率未満なら怪我とし、二回目の乱数で種類を重みから選ぶ]
#   引数: [state: キャンペーンの状態（種・季・週を読む）; player_id: 選手ID; availability: 稼働の状態（書き換える）; source: 判定の場面（match か training）; base: 基本の確率; load_ratio: 出場量の比; resistance: 疲労耐性の正規化した値]
#   戻り値: [bool: 怪我が起きた時は真]
#   副作用: [怪我が起きた時だけ、稼働の状態の怪我の種類・残り週・怪我の週を書き換えます]
# }
func roll(state: CampaignState, player_id: String, availability: PlayerAvailabilityState, source: String, base: float, load_ratio: float, resistance: float) -> bool:
	if availability.is_injured():
		return false
	var chance: float = probability(base, availability.fatigue, load_ratio, resistance)
	var rng: RandomNumberGenerator = CampaignRandomStream.create(state.seed, state.season, state.week_index, StringName(SUBSYSTEM_PREFIX + source + "/" + player_id))
	if rng.randf() >= chance:
		return false
	var duration: Dictionary = _pick_duration(rng)
	availability.injury_id = duration["id"] as String
	availability.injury_weeks_remaining = duration["weeks"] as int
	availability.injury_week = state.week_index
	return true


# {
#   責務: [tick: 週の終わりに怪我の残り週を一つ減らし、0になったら復帰させます]
#   処理: [1: 怪我中でなければ何もしない; 2: 怪我が起きた週の終わりは減らさない（その週の試合の後に起きたため）; 3: 残り週を1減らし、0なら怪我の種類を消す]
#   引数: [availability: 稼働の状態（書き換える）; week_index: 今週の番号]
#   戻り値: [void: 稼働の状態を書き換えます]
# }
func tick(availability: PlayerAvailabilityState, week_index: int) -> void:
	if not availability.is_injured() or week_index <= availability.injury_week:
		return
	availability.injury_weeks_remaining -= 1
	if availability.injury_weeks_remaining <= 0:
		availability.injury_weeks_remaining = 0
		availability.injury_id = ""


# {
#   責務: [_pick_duration: 怪我の種類を重みに従って乱数で一つ選びます]
#   処理: [1: 重みの合計を求める; 2: 合計に乱数を掛けた値を順に引いて、最初に超えた種類を選ぶ]
#   引数: [rng: 怪我の乱数の流れ]
#   戻り値: [Dictionary: id・weeks（選んだ種類）]
# }
func _pick_duration(rng: RandomNumberGenerator) -> Dictionary:
	var items: Array[Dictionary] = _rules.durations()
	var total: float = 0.0
	for item: Dictionary in items:
		total += item["weight"] as float
	var target: float = rng.randf() * total
	var accumulated: float = 0.0
	for item: Dictionary in items:
		accumulated += item["weight"] as float
		if target < accumulated:
			return item
	return items[items.size() - 1]
