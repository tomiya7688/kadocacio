# {
#   責務: [TeamTunerParallelDriver: 探索の候補ごとの仕事を裏のプールへ渡し、主スレッドのpollで結果を集めて探索を終わりまで進めます]
#   補足: [session.run_synchronously の並列版です。候補の仕事はsessionが作り、結果の採点もsessionが行います。中止はsessionとプールの両方へ伝えます]
# }
class_name TeamTunerParallelDriver
extends RefCounted


# {
#   責務: [run: 探索を終わり（または試行数の上限・中止）まで進めます]
#   処理: [1: 終わるまで候補ごとに仕事を作ってプールへ渡す; 2: pollの待ちの間も中止を確かめる; 3: 成功した結果だけをsessionへ渡す; 4: 試行数の上限に達したら終了理由を入れる]
#   引数: [session: 探索の状態; pool: 評価を行う裏のプール; max_trials: 候補数の上限; should_cancel: 中止の確認（trueで中止。空なら確認しない）]
#   戻り値: [void: 終了時はsessionのfinishedが真になります]
#   副作用: [スレッドを起動・待ち合わせします。中止時はプールを空にして全スレッドの終わりを待ちます]
# }
static func run(session: TeamTunerSession, pool: TeamTunerWorkerPool, max_trials: int, should_cancel: Callable) -> void:
	while not session.finished and session.trials < max_trials:
		if should_cancel.is_valid() and should_cancel.call():
			session.cancel()
			return
		var jobs: Array = session.begin_candidate()
		if session.finished or jobs.is_empty():
			break
		pool.begin(jobs)
		while not pool.poll():
			if should_cancel.is_valid() and should_cancel.call():
				pool.cancel()
				session.cancel()
				return
			if session.time_is_up():
				pool.cancel()
				session.stop_for_deadline()
				return
			OS.delay_msec(1)
		session.accept_results(_successful(pool.results()))
	if not session.finished:
		session.finished = true
		session.finish_reason = "試行数の上限に到達"


# {
#   責務: [_successful: 結果のうち、失敗（errorを持つ）を除いた成功の結果だけを返します]
#   処理: [1: 辞書でerrorを持たないものを順に残す]
#   引数: [results: 仕事の順に並んだ結果]
#   戻り値: [Array: 成功の結果（順序は保つ）]
# }
static func _successful(results: Array) -> Array:
	var successful: Array = []
	for value: Variant in results:
		if value is Dictionary and not (value as Dictionary).has("error"):
			successful.append(value)
	return successful
