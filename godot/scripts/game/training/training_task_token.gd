# {
#   責務: [TrainingTaskToken: 試合で得た育成用の課題1件と、その由来（どの選手・どのイベント・どの試合・何週目か）を保持します]
#   フィールド: [task_id: 課題の種類のID（カタログのid）; category: 課題のカテゴリ（finishingなど）; source_player_id: 由来となった自クラブの選手ID; source_event_type: 由来となったイベントの種類; source_match_id: 由来となった試合のID; rarity: レア度（1〜3）; earned_week: 取得した季の週（0開始）]
#   補足: [在庫の個数は CampaignState.training_inventory で集計し、このtokenは由来を残すために一件ずつ保存します]
# }
class_name TrainingTaskToken
extends RefCounted

var task_id: StringName = &""
var category: StringName = &""
var source_player_id: String = ""
var source_event_type: StringName = &""
var source_match_id: String = ""
var rarity: int = 1
var earned_week: int = 0


# {
#   責務: [copy: このtokenの独立した複製を作ります（値だけの型なので、中身を写すだけで足ります）]
#   処理: [1: 新しいtokenを作る; 2: 全フィールドを写す]
#   引数: []
#   戻り値: [TrainingTaskToken: 元と共有しない新しいtoken]
# }
func copy() -> TrainingTaskToken:
	var result: TrainingTaskToken = TrainingTaskToken.new()
	result.task_id = task_id
	result.category = category
	result.source_player_id = source_player_id
	result.source_event_type = source_event_type
	result.source_match_id = source_match_id
	result.rarity = rarity
	result.earned_week = earned_week
	return result
