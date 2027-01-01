# {
#   責務: [TeamTunerCliRun: 読み込んだ設定でチューナーを動かし、出力の辞書と終了コードを作ります]
#   補足: [終了コードは 0=成功、2=入力誤り（入力の読込みで返すため、ここでは使いません）、3=途中中止、4=完走した試合が0 です]
# }
class_name TeamTunerCliRun
extends RefCounted

const EXIT_OK: int = 0
const EXIT_CANCELLED: int = 3
const EXIT_NO_COMPLETED: int = 4


# {
#   責務: [execute: 設定で探索を終わりまで進め、出力の辞書と終了コードを返します]
#   処理: [1: 個人対象なら調整サービスで開始案を作る; 2: 探索と試合の設定を作り、sessionを作る; 3: 裏のプールで候補を評価する（中止の確認つき）; 4: 最良案・採点・記録・終了理由を出力にまとめる; 5: 中止・完走0・成功の順に終了コードを決める]
#   引数: [config: TeamTunerCliInput.load が作った設定; cancel_path: 中止の合図ファイルのパス（空なら中止しない）]
#   戻り値: [Dictionary: exit_code（終了コード）と output（出力の辞書）]
#   副作用: [裏のスレッドを起動し、終わるまで待ち合わせます。ファイルは読むだけです]
# }
static func execute(config: Dictionary, cancel_path: String) -> Dictionary:
	var categories: Array = (TeamEditorContract.values()["tuner"] as Dictionary)["categories"] as Array
	var rng: PythonRandomStream = PythonRandomStream.new(str(config["seed"]))
	var start_payload: Dictionary = _start_payload(config, rng)
	var session: TeamTunerSession = TeamTunerSession.new(start_payload, config["opponents"] as Array, config["targets"] as Dictionary, categories, _session_options(config), rng)
	var pool: TeamTunerWorkerPool = TeamTunerWorkerPool.new(TeamEditorNumber.as_int(config["workers"]))
	TeamTunerWorkerPool.prewarm()
	var should_cancel: Callable = Callable(TeamTunerCliRun, "_cancel_requested").bind(cancel_path)
	TeamTunerParallelDriver.run(session, pool, TeamEditorNumber.as_int(config["trials"]), should_cancel)
	pool.dispose()
	var exit_code: int = EXIT_OK
	if session.cancelled:
		exit_code = EXIT_CANCELLED
	elif session.completed_matches == 0:
		exit_code = EXIT_NO_COMPLETED
	return {"exit_code": exit_code, "output": _output(session, config, exit_code)}


# {
#   責務: [_start_payload: 探索の開始案を作ります（全体は入力のまま、個人は調整サービスで選手の分だけ整えます）]
#   処理: [1: 全体なら入力のチームを使う; 2: 個人なら調整の依頼を作って選手の配分を整える]
#   引数: [config: 設定; rng: 乱数源]
#   戻り値: [Dictionary: 開始案のチームデータ]
#   副作用: [乱数を消費します（個人の場合）]
# }
static func _start_payload(config: Dictionary, rng: PythonRandomStream) -> Dictionary:
	var payload: Dictionary = config["payload"] as Dictionary
	if str(config["scope"]) != "player":
		return payload.duplicate(true)
	var request: TeamAdjustRequest = TeamAdjustRequest.new()
	request.scope = "player"
	request.player_index = TeamEditorNumber.as_int(config["player_index"])
	request.targets = config["targets"]
	return TeamAdjustService.adjust_team_payload(payload.duplicate(true), request, {}, rng)


# {
#   責務: [_session_options: 設定から探索の設定の辞書を作ります]
#   処理: [1: 速度・精度の方式と停滞の上限を入れる; 2: 時間上限（nullなら収束まで）と試合の長さ・刻み上限を入れる]
#   引数: [config: 設定]
#   戻り値: [Dictionary: TeamTunerSessionへ渡す設定]
# }
static func _session_options(config: Dictionary) -> Dictionary:
	return {"time_limit": config["time_limit"], "include_hidden": true, "stagnant_limit": TeamEditorNumber.as_int(config["stagnant_limit"]),
		"evaluation_mode": str(config["mode"]), "match_seconds": TeamTunerField.number(config["match_seconds"]), "step_limit": TeamEditorNumber.as_int(config["step_limit"])}


# {
#   責務: [_output: 探索の結果を出力の辞書にまとめます]
#   処理: [1: 最良案・採点（有限でなければnull）・指標を入れる; 2: 試行の記録と完走の数を入れる; 3: 終了の理由と終了コードを入れる]
#   引数: [session: 終わった探索; config: 設定; exit_code: 終了コード]
#   戻り値: [Dictionary: 出力の辞書]
# }
static func _output(session: TeamTunerSession, config: Dictionary, exit_code: int) -> Dictionary:
	var score: Variant = session.best_score if is_finite(session.best_score) else null
	return {
		"best_payload": session.best_payload, "score": score, "metrics": session.last_metrics,
		"trials": session.trials, "accepted_trials": session.accepted_trials, "stagnant_trials": session.stagnant_trials,
		"completed_matches": session.completed_matches, "finish_reason": session.finish_reason,
		"status_text": session.status_text(), "scope": config["scope"], "seed": config["seed"], "exit_code": exit_code,
	}


# {
#   責務: [_cancel_requested: 中止の合図ファイルがあるかを返します（主スレッドの確認で使います）]
#   処理: [1: パスが空なら中止しない; 2: ファイルの有無を読むだけで調べる]
#   引数: [cancel_path: 合図ファイルのパス]
#   戻り値: [bool: 合図があればtrue]
# }
static func _cancel_requested(cancel_path: String) -> bool:
	return not cancel_path.is_empty() and FileAccess.file_exists(cancel_path)
