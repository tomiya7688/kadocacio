# {
#   責務: [PracticeMatchOffer: 公式戦がない週に選べる練習試合の候補一件（相手・強さ・時間・報酬と疲労の倍率）を表し、保存の辞書と相互に変換します]
#   フィールド: [offer_id: 練習試合のID（保存の試合IDとして使う）; season・available_week: 候補の季と週（0開始）; category: 候補の内訳（same_tier・adjacent_tier・strong）; opponent_team_id: 相手のチームID; opponent_strength・own_strength: 相手と自クラブの強さ; duration_minutes: 試合時間（分）; reward_multiplier: 課題の報酬の倍率（強さの比と逓減の積）; fatigue_multiplier: 疲労の倍率（格上ほど大きい）]
#   補足: [候補は状態と候補の一覧から決まるため、同じ週に作り直しても同じ値になります。選んだ候補は週の状態へ辞書で保存します]
# }
class_name PracticeMatchOffer
extends RefCounted

const KEY_OFFER_ID: String = "offer_id"
const KEY_SEASON: String = "season"
const KEY_AVAILABLE_WEEK: String = "available_week"
const KEY_CATEGORY: String = "category"
const KEY_OPPONENT: String = "opponent_team_id"
const KEY_OPPONENT_STRENGTH: String = "opponent_strength"
const KEY_OWN_STRENGTH: String = "own_strength"
const KEY_DURATION: String = "duration_minutes"
const KEY_REWARD: String = "reward_multiplier"
const KEY_FATIGUE: String = "fatigue_multiplier"

var offer_id: String = ""
var season: int = 1
var available_week: int = 0
var category: String = ""
var opponent_team_id: String = ""
var opponent_strength: float = 0.0
var own_strength: float = 0.0
var duration_minutes: int = 45
var reward_multiplier: float = 1.0
var fatigue_multiplier: float = 1.0


# {
#   責務: [to_dictionary: 候補を保存用の辞書へ変えます]
#   処理: [1: 全てのフィールドを既定の名前で入れる]
#   引数: []
#   戻り値: [Dictionary: JSONへ書ける辞書]
# }
func to_dictionary() -> Dictionary:
	return {
		KEY_OFFER_ID: offer_id,
		KEY_SEASON: season,
		KEY_AVAILABLE_WEEK: available_week,
		KEY_CATEGORY: category,
		KEY_OPPONENT: opponent_team_id,
		KEY_OPPONENT_STRENGTH: opponent_strength,
		KEY_OWN_STRENGTH: own_strength,
		KEY_DURATION: duration_minutes,
		KEY_REWARD: reward_multiplier,
		KEY_FATIGUE: fatigue_multiplier,
	}


# {
#   責務: [from_dictionary: 保存の辞書から候補を読み、型と範囲を確かめます]
#   処理: [1: 必須キーの有無と型（整数・実数・文字列）を確かめる; 2: 試合時間・季・週は整数、強さと倍率は有限の正の実数にする; 3: 候補を作る]
#   引数: [value: 保存から読んだ値]
#   戻り値: [Dictionary: ok（成功の真偽）・offer（成功時の候補、失敗時はnull）・error（失敗の理由）]
#   エラー: [キーが無い・型が違う・値が範囲外の時は理由つきで失敗を返す]
# }
static func from_dictionary(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return _failure("練習試合の候補がオブジェクトではありません")
	var data: Dictionary = value as Dictionary
	for key: String in [KEY_OFFER_ID, KEY_SEASON, KEY_AVAILABLE_WEEK, KEY_CATEGORY, KEY_OPPONENT, KEY_OPPONENT_STRENGTH, KEY_OWN_STRENGTH, KEY_DURATION, KEY_REWARD, KEY_FATIGUE]:
		if not data.has(key):
			return _failure("練習試合の候補の必須キーがありません: " + key)
	if not data[KEY_OFFER_ID] is String or (data[KEY_OFFER_ID] as String).is_empty():
		return _failure("練習試合のIDが不正です")
	if not data[KEY_OPPONENT] is String or (data[KEY_OPPONENT] as String).is_empty():
		return _failure("相手のチームIDが不正です")
	if not data[KEY_CATEGORY] is String:
		return _failure("候補の内訳が文字列ではありません")
	var season_value: Variant = _whole(data[KEY_SEASON])
	var week_value: Variant = _whole(data[KEY_AVAILABLE_WEEK])
	var duration_value: Variant = _whole(data[KEY_DURATION])
	if season_value == null or (season_value as int) < 1 or week_value == null or (week_value as int) < 0 or duration_value == null or (duration_value as int) < 1:
		return _failure("練習試合の季・週・時間が不正です")
	var opponent_value: Variant = _positive(data[KEY_OPPONENT_STRENGTH])
	var own_value: Variant = _positive(data[KEY_OWN_STRENGTH])
	var reward_value: Variant = _positive(data[KEY_REWARD])
	var fatigue_value: Variant = _positive(data[KEY_FATIGUE])
	if opponent_value == null or own_value == null or reward_value == null or fatigue_value == null:
		return _failure("練習試合の強さか倍率が不正です")
	var offer: PracticeMatchOffer = PracticeMatchOffer.new()
	offer.offer_id = data[KEY_OFFER_ID] as String
	offer.season = season_value as int
	offer.available_week = week_value as int
	offer.category = data[KEY_CATEGORY] as String
	offer.opponent_team_id = data[KEY_OPPONENT] as String
	offer.opponent_strength = opponent_value as float
	offer.own_strength = own_value as float
	offer.duration_minutes = duration_value as int
	offer.reward_multiplier = reward_value as float
	offer.fatigue_multiplier = fatigue_value as float
	return {"ok": true, "offer": offer, "error": ""}


# {
#   責務: [_positive: 有限の正の実数を読みます（整数も実数として受けます）]
#   処理: [1: 数なら実数にする; 2: 有限で0より大きいか確かめる]
#   引数: [value: JSONの値]
#   戻り値: [Variant: 実数（不正なら null）]
# }
static func _positive(value: Variant) -> Variant:
	if not (value is float or value is int):
		return null
	var number: float = PracticeMatchRules.real_of(value)
	if not is_finite(number) or number <= 0.0:
		return null
	return number


# {
#   責務: [_whole: 整数として読めるJSONの値を整数にします]
#   処理: [1: int ならそのまま返す; 2: 小数部の無い有限の実数なら整数にする; 3: それ以外は null]
#   引数: [value: JSONの値]
#   戻り値: [Variant: 整数（不正なら null）]
# }
static func _whole(value: Variant) -> Variant:
	if value is int:
		return value
	if value is float and is_finite(value as float) and absf(value as float) < 9.0e18 and (value as float) == floorf(value as float):
		return PracticeMatchRules.whole_of(value as float)
	return null


# {
#   責務: [_failure: 失敗の結果の辞書を作ります]
#   処理: [1: ok を偽にし、理由を入れ、offer は null にする]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [Dictionary: ok=false・offer=null・error]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "offer": null, "error": message}
