# {
#   責務: [WorkerJobRegistry: 仕事の種類から計算用の処理への対応を1箇所にまとめる表です（新しい仕事はここへ1行足します）]
#   フィールド: [KIND_LEAGUE_MATCH: リーグの試合の計算の種類; KIND_AI_EVALUATOR: AI評価の1試合の計算の種類; KIND_TEAM_TUNER: チームチューナーの1試合の評価の種類; KIND_LEAGUE_EVAL: リーグ評価の1試合の計算の種類]
#   処理: [1: 種類を受け取る; 2: 対応する WorkerChildSession を作る; 3: 未知の種類は null を返す]
#   補足: [チームチューナーの評価（TeamTunerMatchRunner.evaluate_job）も同じ表にあります。1件を関数で計算する種類は WorkerFunctionSession を使います]
# }
class_name WorkerJobRegistry
extends RefCounted

const KIND_LEAGUE_MATCH: String = "league_match"
const KIND_AI_EVALUATOR: String = "ai_evaluator"
const KIND_TEAM_TUNER: String = "team_tuner"
const KIND_LEAGUE_EVAL: String = "league_eval"


# {
#   責務: [create_session: 仕事の種類に対応する計算用の処理を作ります]
#   処理: [1: 種類で分岐する; 2: 試合の処理（リーグ・AI評価）なら共有の遅延読込みを先に済ませる; 3: 対応する処理を new する（AI評価は AiEvaluatorJob.run、リーグ評価は LeagueEvalJob.run を関数として渡す）; 4: 未知の種類は null]
#   引数: [kind: 仕事の種類]
#   戻り値: [WorkerChildSession: 作った処理。未知の種類は null]
# }
static func create_session(kind: String) -> WorkerChildSession:
	match kind:
		KIND_LEAGUE_MATCH:
			# 子の中でも親と同じ順に共有の遅延読込みを済ませ、計算結果のわずかな違いを防ぎます。
			LeagueThreadWarmup.prepare()
			return LeagueMatchChildSession.new()
		KIND_AI_EVALUATOR:
			# AI評価も親と同じ順に共有の遅延読込みを済ませ、子の中で1件ずつ計算します。
			LeagueThreadWarmup.prepare()
			return WorkerFunctionSession.new(Callable(AiEvaluatorJob, "run"))
		KIND_TEAM_TUNER:
			# チューナーの試合も親と同じ順に共有の静的な契約を読み込み、子の中で1件ずつ計算します。
			TeamTunerWorkerPool.prewarm()
			return WorkerFunctionSession.new(Callable(TeamTunerMatchRunner, "evaluate_job"))
		KIND_LEAGUE_EVAL:
			# リーグ評価も親と同じ順に共有の遅延読込みを済ませ、子の中で1件ずつ計算します。
			LeagueThreadWarmup.prepare()
			return WorkerFunctionSession.new(Callable(LeagueEvalJob, "run"))
	return null
