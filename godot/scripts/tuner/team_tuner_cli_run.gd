# {
#   責務: [TeamTunerCliRun: 読み込んだ設定でチューナーを動かし、出力の辞書と終了コードを作ります]
#   補足: [終了コードは 0=成功、2=入力誤り（入力の読込みで返すほか、個人対象の調整が失敗した時にも使います）、3=途中中止、4=完走した試合が0 です]
# }
class_name TeamTunerCliRun
extends RefCounted

const EXIT_OK: int = 0
const EXIT_INPUT: int = 2
const EXIT_CANCELLED: int = 3
const EXIT_NO_COMPLETED: int = 4


# {
#   責務: [execute: 設定で探索を終わりまで進め、出力の辞書と終了コードを返します]
#   処理: [1: 契約のtunerの設定を読む; 2: 個人対象なら調整サービスで開始案を作り、失敗なら入力誤りで終える; 3: 探索と試合の設定を作り、sessionを作る; 4: 裏のプールで候補を評価する（中止の確認つき）; 5: 最良案・採点・記録・終了理由を出力にまとめる; 6: 中止・完走0・成功の順に終了コードを決める]
#   引数: [config: TeamTunerCliInput.load が作った設定; cancel_path: 中止の合図ファイルのパス（空なら中止しない）]
#   戻り値: [Dictionary: exit_code（終了コード）と output（出力の辞書）]
#   副作用: [裏のスレッドを起動し、終わるまで待ち合わせます。ファイルは読むだけです]
# }
static func execute(config: Dictionary, cancel_path: String) -> Dictionary:
	var tuner_options: Dictionary = TeamEditorContract.values()["tuner"] as Dictionary
	var categories: Array = tuner_options["categories"] as Array
	var rng: PythonRandomStream = PythonRandomStream.new(str(config["seed"]))
	var start: Dictionary = _start_payload(config, rng, tuner_options)
	if not str(start["error"]).is_empty():
		return {"exit_code": EXIT_INPUT, "output": _failure_output(str(start["error"]), config)}
	var session: TeamTunerSession = TeamTunerSession.new(start["payload"] as Dictionary, config["opponents"] as Array, config["targets"] as Dictionary, categories, _session_options(config), rng)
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
#   責務: [_start_payload: 探索の開始案を作ります（全体は入力の複製のまま、個人は調整サービスで選手の分だけ整えます）]
#   処理: [1: 入力のチームの複製を作る; 2: 全体ならそれを返す; 3: 個人なら調整の依頼を作り、複製を調整サービスで書き換える; 4: 調整が失敗なら理由を返す]
#   引数: [config: 設定; rng: 乱数源; options: チューナーの既定設定（契約のtunerの写し）]
#   戻り値: [Dictionary: error（空なら成功）と payload（開始案のチームデータ。失敗時は空の辞書）]
#   副作用: [乱数を消費します（個人の場合）。入力の辞書は書き換えません]
# }
static func _start_payload(config: Dictionary, rng: PythonRandomStream, options: Dictionary) -> Dictionary:
	var payload: Dictionary = (config["payload"] as Dictionary).duplicate(true)
	if str(config["scope"]) != "player":
		return {"error": "", "payload": payload}
	var request: TeamAdjustRequest = TeamAdjustRequest.new()
	request.scope = "player"
	request.player_index = TeamEditorNumber.as_int(config["player_index"])
	request.targets = config["targets"]
	var result: Dictionary = TeamAdjustService.adjust_team_payload(payload, request, options, rng)
	if not str(result["error"]).is_empty():
		return {"error": str(result["error"]), "payload": {}}
	return {"error": "", "payload": payload}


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
#   責務: [_failure_output: 探索を始められなかった時の出力の辞書を作ります]
#   処理: [1: 理由を error と状態の文に入れる; 2: 探索の結果は空（最良案なし・完走0）にする]
#   引数: [reason: 失敗の理由; config: 設定]
#   戻り値: [Dictionary: 出力の辞書（exit_codeは入力誤り）]
# }
static func _failure_output(reason: String, config: Dictionary) -> Dictionary:
	return {
		"best_payload": null, "score": null, "metrics": {},
		"trials": 0, "accepted_trials": 0, "stagnant_trials": 0,
		"completed_matches": 0, "finish_reason": "入力誤り", "status_text": reason,
		"scope": config["scope"], "seed": config["seed"], "exit_code": EXIT_INPUT, "error": reason,
	}


# {
#   責務: [_cancel_requested: 中止の合図ファイルがあるかを返します（主スレッドの確認で使います）]
#   処理: [1: パスが空なら中止しない; 2: ファイルの有無を読むだけで調べる]
#   引数: [cancel_path: 合図ファイルのパス]
#   戻り値: [bool: 合図があればtrue]
# }
static func _cancel_requested(cancel_path: String) -> bool:
	return not cancel_path.is_empty() and FileAccess.file_exists(cancel_path)
