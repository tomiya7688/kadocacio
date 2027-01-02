# {
#   責務: [PlayerCareerState: 選手のキャリアの状態（年齢・潜在能力・曲線・端数の点・ピークと衰えの印・活動の空白）を保持し、キャンペーンの選手の辞書（career の項目）と相互に変換します]
#   フィールド: [player_id: 選手ID; age_weeks: 年齢（週）; potential: 潜在能力（0.0〜1.0）; curve_id: 成長曲線の名前; development_points: 週をまたいで貯める端数の点（有限の実数）; peak_reached: ピークに達したか; decline_enabled: 衰えを効かせるか; weeks_since_last_match: 活動していない週数（特訓した週は0）]
#   補足: [保存の値は整数と実数の区別に依らず読めます（JSONの読込で整数が実数になっても同じ値として扱います）。能力の値は含みません（選手の辞書の stats が持ちます）]
# }
class_name PlayerCareerState
extends RefCounted

const DICTIONARY_KEY: String = "career"

var player_id: String = ""
var age_weeks: int = 0
var potential: float = 0.0
var curve_id: StringName = &""
var development_points: float = 0.0
var peak_reached: bool = false
var decline_enabled: bool = true
var weeks_since_last_match: int = 0


# {
#   責務: [from_dictionary: 選手の辞書の career の値を読み、型を揃えた状態を作ります]
#   処理: [1: 辞書であることを確かめる; 2: 各項目を整数・実数・真偽・文字列として読む（整数値の実数も整数として受け付ける）; 3: 範囲（潜在能力0〜1、年齢は0以上、活動の週は0以上）を確かめる; 4: 状態を作って返す]
#   引数: [player_key: 選手ID（辞書の鍵）; value: 保存された career の値]
#   戻り値: [Dictionary: ok（成功の真偽）・career（成功時の状態、失敗時はnull）・error（失敗の理由。成功時は空文字）]
#   エラー: [辞書でない・項目が欠ける・型が違う・範囲外は理由つきで失敗]
# }
static func from_dictionary(player_key: String, value: Variant) -> Dictionary:
	if not value is Dictionary:
		return _failure("careerがオブジェクトではありません: " + player_key)
	var data: Dictionary = value as Dictionary
	var age: Variant = _whole_or_null(data.get("age_weeks"))
	var potential_value: Variant = _finite_or_null(data.get("potential"))
	var curve_value: Variant = data.get("curve_id")
	var points: Variant = _finite_or_null(data.get("development_points"))
	var peak: Variant = data.get("peak_reached")
	var decline: Variant = data.get("decline_enabled")
	var inactive: Variant = _whole_or_null(data.get("weeks_since_last_match"))
	if age == null or potential_value == null or not curve_value is String or points == null or not peak is bool or not decline is bool or inactive == null:
		return _failure("careerの項目の型が不正です: " + player_key)
	var potential_number: float = potential_value as float
	if potential_number < 0.0 or potential_number > 1.0 or (age as int) < 0 or (inactive as int) < 0 or (curve_value as String).is_empty():
		return _failure("careerの値が範囲外です: " + player_key)
	var career: PlayerCareerState = PlayerCareerState.new()
	career.player_id = player_key
	career.age_weeks = age as int
	career.potential = potential_number
	career.curve_id = StringName(curve_value as String)
	career.development_points = points as float
	career.peak_reached = peak as bool
	career.decline_enabled = decline as bool
	career.weeks_since_last_match = inactive as int
	return {"ok": true, "career": career, "error": ""}


# {
#   責務: [to_dictionary: 状態を保存用の辞書（career の項目）にします]
#   処理: [1: 整数は整数、実数は実数のまま項目を詰める; 2: 辞書を返す]
#   引数: []
#   戻り値: [Dictionary: age_weeks・potential・curve_id・development_points・peak_reached・decline_enabled・weeks_since_last_match を持つ辞書]
#   補足: [player_id は辞書の鍵が持つため、辞書には入れません]
# }
func to_dictionary() -> Dictionary:
	return {
		"age_weeks": age_weeks,
		"potential": potential,
		"curve_id": String(curve_id),
		"development_points": development_points,
		"peak_reached": peak_reached,
		"decline_enabled": decline_enabled,
		"weeks_since_last_match": weeks_since_last_match,
	}


# {
#   責務: [copy: 元と共有しない同じ内容の状態を作ります]
#   処理: [1: 新しい状態を作る; 2: 全項目を写す]
#   引数: []
#   戻り値: [PlayerCareerState: 複製]
# }
func copy() -> PlayerCareerState:
	var result: PlayerCareerState = PlayerCareerState.new()
	result.assign_from(self)
	return result


# {
#   責務: [assign_from: 別の状態の内容を自分へ写します]
#   処理: [1: 全項目を other から写す]
#   引数: [other: 写す元の状態]
#   戻り値: [void: 自分の内容を書き換えます]
#   副作用: [自分の全項目を変えます]
# }
func assign_from(other: PlayerCareerState) -> void:
	player_id = other.player_id
	age_weeks = other.age_weeks
	potential = other.potential
	curve_id = other.curve_id
	development_points = other.development_points
	peak_reached = other.peak_reached
	decline_enabled = other.decline_enabled
	weeks_since_last_match = other.weeks_since_last_match


# {
#   責務: [_failure: 読込の失敗を統一の形で返します]
#   処理: [1: ok を偽にして理由を入れる]
#   引数: [message: 失敗の理由]
#   戻り値: [Dictionary: ok（偽）・career（null）・error（理由）]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "career": null, "error": message}


# {
#   責務: [_finite_or_null: 有限の数なら実数を返し、それ以外は null を返します]
#   処理: [1: 真偽・文字列・欠落を除く; 2: 有限の数ならその実数を返す]
#   引数: [value: 読む値]
#   戻り値: [Variant: 有限の実数、または null]
# }
static func _finite_or_null(value: Variant) -> Variant:
	if not (value is int or value is float):
		return null
	var number: float = JsonValue.number(value, NAN)
	return number if is_finite(number) else null


# {
#   責務: [_whole_or_null: 整数値（小数表記の整数値も含む）なら int を返し、それ以外は null を返します]
#   処理: [1: 有限の数か確かめる; 2: 整数値ならintにして返す]
#   引数: [value: 読む値]
#   戻り値: [Variant: int、または null]
# }
static func _whole_or_null(value: Variant) -> Variant:
	var number: Variant = _finite_or_null(value)
	if number == null or floorf(number as float) != (number as float):
		return null
	return int(number as float)
