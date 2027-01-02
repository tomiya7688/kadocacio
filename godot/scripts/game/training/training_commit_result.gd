# {
#   責務: [TrainingCommitResult: 特訓の確定の結果（成否・理由・消費した課題・能力の前後・付いた技・型・疲労）を保持します]
#   フィールド: [ok: 成功の真偽; error: 失敗の理由（成功時は空）; player_id: 対象選手ID; recipe_id: 使ったレシピID; consumed_task_ids: 消費した課題IDの一覧; stats_before: 特訓前の能力値; stats_after: 特訓後の能力値; applied_skills: 今回付いた技; player_type_before: 特訓前の型; player_type_after: 特訓後の型; fatigue_after: 特訓後の疲労の値]
#   補足: [失敗の時は状態を変えていないので、他の項目は空か初期値のままです]
# }
class_name TrainingCommitResult
extends RefCounted

var ok: bool = false
var error: String = ""
var player_id: String = ""
var recipe_id: String = ""
var consumed_task_ids: Array[String] = []
var stats_before: Dictionary = {}
var stats_after: Dictionary = {}
var applied_skills: Array[String] = []
var player_type_before: String = ""
var player_type_after: String = ""
var fatigue_after: int = 0


# {
#   責務: [succeeded: 成功の結果を作ります]
#   処理: [1: 各項目を写して成功の真偽を真にする]
#   引数: [player_id: 対象選手ID; recipe_id: 使ったレシピID; consumed: 消費した課題IDの一覧; before: 特訓前の能力値; after: 特訓後の能力値; skills: 今回付いた技; type_before: 特訓前の型; type_after: 特訓後の型; fatigue: 特訓後の疲労]
#   戻り値: [TrainingCommitResult: 成功の結果]
# }
static func succeeded(player_id: String, recipe_id: String, consumed: Array[String], before: Dictionary, after: Dictionary, skills: Array[String], type_before: String, type_after: String, fatigue: int) -> TrainingCommitResult:
	var result: TrainingCommitResult = TrainingCommitResult.new()
	result.ok = true
	result.player_id = player_id
	result.recipe_id = recipe_id
	result.consumed_task_ids = consumed.duplicate()
	result.stats_before = before.duplicate(true)
	result.stats_after = after.duplicate(true)
	result.applied_skills = skills.duplicate()
	result.player_type_before = type_before
	result.player_type_after = type_after
	result.fatigue_after = fatigue
	return result


# {
#   責務: [failed: 失敗の結果を作ります（状態は変えていません）]
#   処理: [1: 成功の真偽を偽にし、理由を入れる]
#   引数: [message: 利用者へ示す理由]
#   戻り値: [TrainingCommitResult: 失敗の結果]
# }
static func failed(message: String) -> TrainingCommitResult:
	var result: TrainingCommitResult = TrainingCommitResult.new()
	result.ok = false
	result.error = message
	return result
