# {
#   責務: [AiEvaluatorJobRunner: 評価の仕事の配列を、本数に応じて1件ずつ（本数1）か計算用の子プロセス（本数2以上）で計算し、同じ順番の結果を返します]
#   処理: [1: 本数が1以下なら今と同じく1件ずつ AiEvaluatorJob.run を呼ぶ; 2: 本数が2以上なら WorkerJobPool へ配り、終わるまで poll する; 3: 結果・実際の本数・代替の説明をまとめる]
#   補足: [子プロセスの仕組みは godot/scripts/worker/ にあります。同じ仕事は同じ結果になり、本数と稼働割合は時間だけを変えます。子を起動できない時は同じプロセス内で1件ずつ計算し、説明を notice に入れます]
# }
class_name AiEvaluatorJobRunner
extends RefCounted

const POLL_WAIT_MSEC: int = 5


# {
#   責務: [run_all: 仕事の配列を計算し、同じ順番の結果の配列・実際の本数・代替の説明を返します]
#   処理: [1: 本数が1以下なら逐次で計算する; 2: 2以上なら WorkerJobPool で子へ配り、終わるまで待つ; 3: 結果と説明を辞書にまとめる]
#   引数: [jobs: AiEvaluatorJob.runに渡す仕事の辞書の配列; process_count: 計算用の子プロセスの本数（CPU上限で絞った後の値）; duty_cycle: 1本の稼働割合（0.05〜1）]
#   戻り値: [Dictionary: rows（行の辞書の配列・仕事と同じ順番）; process_count（実際に使った本数。代替へ落ちた時は1）; notice（代替の説明。無ければ空文字）]
#   副作用: [本数が2以上の時は子プロセスを起動し、終わるまで（または中止まで）に全て終わらせます]
# }
static func run_all(jobs: Array, process_count: int, duty_cycle: float) -> Dictionary:
	if process_count <= 1:
		return {"rows": _run_serial(jobs, duty_cycle), "process_count": 1, "notice": ""}
	var pool: WorkerJobPool = WorkerJobPool.new(WorkerJobRegistry.KIND_AI_EVALUATOR, process_count, duty_cycle, Callable(AiEvaluatorJob, "run"))
	pool.begin(jobs)
	while not pool.poll():
		OS.delay_msec(POLL_WAIT_MSEC)
	var rows: Array = pool.results()
	var notice: String = pool.notice()
	pool.dispose()
	return {"rows": rows, "process_count": process_count if notice.is_empty() else 1, "notice": notice}


# {
#   責務: [_run_serial: 仕事を先頭から1件ずつ同じプロセス内で計算します（本数1の時の経路）]
#   処理: [1: 仕事の複製に稼働割合を入れる; 2: AiEvaluatorJob.run を順に呼ぶ; 3: 結果を同じ順番で集める]
#   引数: [jobs: 仕事の辞書の配列; duty_cycle: 稼働割合]
#   戻り値: [Array: 行の辞書の配列（仕事と同じ順番）]
# }
static func _run_serial(jobs: Array, duty_cycle: float) -> Array:
	var rows: Array = []
	for job_value: Variant in jobs:
		var job: Dictionary = (job_value as Dictionary).duplicate(true)
		job["cpu_duty_cycle"] = duty_cycle
		rows.append(AiEvaluatorJob.run(job))
	return rows
