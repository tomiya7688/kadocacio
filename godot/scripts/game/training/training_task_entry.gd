# {
#   責務: [TrainingTaskEntry: 課題カタログの1件（どのイベントの種類から、どのカテゴリの、どのレア度の課題を作るか）を保持します]
#   フィールド: [id: 課題の種類のID（カタログ内で一意）; category: 課題のカテゴリ; event_types: 候補になるイベントの種類の一覧; weight: 候補になりやすさの基礎値（正の数）; rarity: レア度（1〜3）]
#   補足: [データはres://data/game/training_tasks.jsonに置き、この型は検証済みの値だけを持ちます]
# }
class_name TrainingTaskEntry
extends RefCounted

var id: StringName = &""
var category: StringName = &""
var event_types: Array[StringName] = []
var weight: float = 1.0
var rarity: int = 1
