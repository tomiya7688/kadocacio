# {
#   責務: [TrainingPreview: 特訓の計算結果の予告（対象・レシピ・能力の変化・疲労・技と型の候補・検証の失敗理由・状態の照合用のハッシュ）を保持します。commitは、このpreviewと現在の状態が一致する時だけ進めます]
#   フィールド: [player_id: 対象選手ID; task_ids: 選んだ課題IDの一覧; recipe_id: 対応するレシピのID（無ければ空）; before_stats: 特訓前の能力値（キーから整数）; stat_deltas: 実際の上がり幅（倍率適用後、上限・下限で切った後。after_stats - before_stats と同じ）; after_stats: 特訓後の能力値（0〜5500に収めた後）; fatigue_delta: 疲労の加算; possible_skills: 技の抽選の候補（skillとchanceの辞書の配列）; possible_type_shift: 型の抽選の候補（型名から確率）; validation_errors: 検証の失敗理由（空なら実行できる）; deterministic_roll_key: 技と型の抽選に使う決定的な鍵; state_hash: 作った時点の状態の照合用ハッシュ]
#   補足: [JSONの数値が実数に戻っても照合が変わらないよう、ハッシュは整数と同じ値の実数を同じ文字列にして作ります]
# }
class_name TrainingPreview
extends RefCounted

var player_id: String = ""
var task_ids: Array[StringName] = []
var recipe_id: String = ""
var before_stats: Dictionary = {}
var stat_deltas: Dictionary = {}
var after_stats: Dictionary = {}
var fatigue_delta: int = 0
var possible_skills: Array[Dictionary] = []
var possible_type_shift: Dictionary = {}
var validation_errors: Array[String] = []
var deterministic_roll_key: String = ""
var state_hash: String = ""


# {
#   責務: [is_valid: 検証の失敗理由が無く、commitへ進めるかを返します]
#   処理: [1: 検証の失敗理由の件数が0かを確かめる]
#   引数: []
#   戻り値: [bool: 失敗理由が無ければ真]
# }
func is_valid() -> bool:
	return validation_errors.is_empty()


# {
#   責務: [to_dictionary: preview の全項目を、比較と記録に使える辞書へ写します]
#   処理: [1: 課題IDを文字列の一覧へ直す; 2: 各項目を複製して辞書へ詰める]
#   引数: []
#   戻り値: [Dictionary: 全項目の辞書（返した値を変えても preview へ影響しません）]
# }
func to_dictionary() -> Dictionary:
	var ids: Array[String] = []
	for task_id: StringName in task_ids:
		ids.append(String(task_id))
	return {
		"player_id": player_id,
		"task_ids": ids,
		"recipe_id": recipe_id,
		"before_stats": before_stats.duplicate(true),
		"stat_deltas": stat_deltas.duplicate(true),
		"after_stats": after_stats.duplicate(true),
		"fatigue_delta": fatigue_delta,
		"possible_skills": possible_skills.duplicate(true),
		"possible_type_shift": possible_type_shift.duplicate(true),
		"validation_errors": validation_errors.duplicate(),
		"deterministic_roll_key": deterministic_roll_key,
		"state_hash": state_hash,
	}
