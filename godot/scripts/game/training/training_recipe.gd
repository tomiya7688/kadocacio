# {
#   責務: [TrainingRecipe: 特訓のレシピ1件（対象の課題の組み合わせ・消費の有無・能力の上がり幅・疲労・技と型の確率）を保持します。値は TrainingRecipeCatalog が検証してから作ります]
#   フィールド: [id: レシピのID（汎用は generic_1〜3）; requires: 必要な課題IDの並び（順番は問わない・重複あり）; consume: 課題を在庫から消費するか; stat_deltas: 能力キーから上がり幅（整数）; fatigue_delta: 疲労の加算（整数）; skill_chances: 技の抽選（skill と chance の辞書の配列）; type_shifts: 型の抽選（型名から確率）; generic: 汎用のレシピか]
#   補足: [能力キー・技・型は data/team_contract.json の正準名だけを使います。課題の組み合わせは key_of で並びに依らない一意の文字列にします]
# }
class_name TrainingRecipe
extends RefCounted

var id: String = ""
var requires: Array[String] = []
var consume: bool = true
var stat_deltas: Dictionary = {}
var fatigue_delta: int = 0
var skill_chances: Array[Dictionary] = []
var type_shifts: Dictionary = {}
var generic: bool = false


# {
#   責務: [key_of: 課題IDの一覧から、並びに依らない一意の文字列を作ります（重複は数えます）]
#   処理: [1: 文字列へ写す; 2: 並びを整える; 3: 区切り記号でつなぐ]
#   引数: [task_ids: 課題IDの一覧（StringName・String のどちらでもよい）]
#   戻り値: [String: 並べ替えた課題IDを | で連結した文字列（空の一覧は空文字）]
#   補足: [同じIDを2つ持つ組み合わせは別の文字列になるため、多重集合として照合できます]
# }
static func key_of(task_ids: Array) -> String:
	var names: Array[String] = []
	for task_id: Variant in task_ids:
		names.append(str(task_id))
	names.sort()
	return "|".join(names)


# {
#   責務: [copy: レシピの独立した複製を作ります（配列と辞書の中身も複製します）]
#   処理: [1: 単純な値を写す; 2: 課題の並びを写す; 3: 技の抽選を一件ずつ複製する; 4: 型の抽選と上がり幅を複製する]
#   引数: []
#   戻り値: [TrainingRecipe: 元と共有しない新しいレシピ]
# }
func copy() -> TrainingRecipe:
	var result: TrainingRecipe = TrainingRecipe.new()
	result.id = id
	for task_id: String in requires:
		result.requires.append(task_id)
	result.consume = consume
	result.stat_deltas = stat_deltas.duplicate(true)
	result.fatigue_delta = fatigue_delta
	for chance: Dictionary in skill_chances:
		result.skill_chances.append(chance.duplicate(true))
	result.type_shifts = type_shifts.duplicate(true)
	result.generic = generic
	return result
