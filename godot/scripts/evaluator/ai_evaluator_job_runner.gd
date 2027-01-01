# {
#   責務: [AiEvaluatorJobRunner: 仕事の配列を受けて結果の行の配列を返す、差し替え可能な計算の口です]
#   処理: [1: 今は1件ずつ（直列）に AiEvaluatorJob.run を呼ぶ; 2: 並列の仕組みが入った時は、同じ run の形を保ったまま中身だけ差し替える]
#   補足: [並列のワーカー（godot/scripts/worker/）が完成するまでは直列だけを使います。--processes が2以上の時は、呼出し元が「今は1件ずつ計算する」と明記します]
# }
class_name AiEvaluatorJobRunner
extends RefCounted


# {
#   責務: [run_all: 仕事の配列を順に計算し、同じ順番の結果の配列を返します]
#   処理: [1: 仕事を先頭から一件ずつ動かす; 2: 結果を同じ順番で集める]
#   引数: [jobs: AiEvaluatorJob.runに渡す仕事の辞書の配列]
#   戻り値: [Array: 行の辞書の配列（仕事と同じ順番）]
#   副作用: [試合の計算のみ。ファイルは書きません]
# }
static func run_all(jobs: Array) -> Array:
	var rows: Array = []
	for job: Variant in jobs:
		rows.append(AiEvaluatorJob.run(job as Dictionary))
	return rows
