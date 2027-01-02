# {
#   責務: [test_match_record_equal: 出来事の記録（窓つきの実行と記録器）を付けても、試合の状態が記録なしと1刻みも変わらないことを、短い試合で確かめます]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; STEPS: 比べる刻みの数; CHECK_EVERY: 状態を読む刻みの間隔]
#   補足: [GUIを使わずにSceneTreeのスクリプトとして実行します。記録なしは試合核だけで進め、記録ありは CampaignMatchRun で進めて、同じ刻みの状態の指紋を比べます]
# }
extends SceneTree

const SEED_TEXT: String = "20260101"
const STEPS: int = 1000
const CHECK_EVERY: int = 100

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 記録なしと記録ありの状態の指紋を刻みごとに比べ、完了の印と終了コードを出します]
#   処理: [1: 記録なしの試合核を作って開始する; 2: 記録ありの実行を作って開始する; 3: 同じ刻み数ずつ進めて指紋を比べる; 4: 結果を数えて印を出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _initialize() -> void:
	var teams: Array = AiEvaluatorTeams.team_choices()
	var payload: Dictionary = AiEvaluatorJob._payload(teams[1] as Dictionary, teams[2] as Dictionary, SEED_TEXT)
	var plain: MatchKernel = MatchKernel.from_input(payload)
	_expect(plain.error.is_empty(), "記録なしの試合核が作れる")
	_expect(plain.apply({"kind": "START"}), "記録なしの試合が開始できる")
	_expect(MatchTickSchedule.register(plain), "記録なしの刻みが登録できる")
	var run: CampaignMatchRun = CampaignMatchRun.create(payload, "equal", SEED_TEXT)
	_expect(run.error.is_empty() and run.start(), "記録ありの試合が開始できる: " + run.error)
	run.set_continue_windows_automatically(true)
	var plain_marks: Array = []
	var record_marks: Array = []
	var step_dt: float = MatchProtocol.values()["max_dt"] as float
	for step: int in range(1, STEPS + 1):
		plain.apply({"kind": "STEP", "dt": step_dt})
		if step % CHECK_EVERY == 0:
			plain_marks.append(_fingerprint(plain))
	for chunk: int in STEPS / CHECK_EVERY:
		run.advance_steps(CHECK_EVERY)
		record_marks.append(_fingerprint(run.kernel()))
	_expect(run.error.is_empty(), "記録ありの刻みが拒否されない: " + run.error)
	_expect(plain_marks.size() == STEPS / CHECK_EVERY, "比べた刻みの数が想定どおり")
	_expect(plain_marks == record_marks, "記録の有無で試合の状態（時計・得点・シュート・球・選手の位置・乱数）が1刻みも変わらない")
	print("KADOCALCIO_MATCH_RECORD_EQUAL_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_fingerprint: 試合核の状態の指紋（時計・得点・シュート・球・全選手の位置・乱数の回数）を文字列で返します]
#   処理: [1: 主要な数値を並べた配列を作る; 2: 配列を文字列にする]
#   引数: [kernel: 指紋を取る試合核]
#   戻り値: [String: 状態の指紋]
# }
func _fingerprint(kernel: MatchKernel) -> String:
	var state: MatchState = kernel._state
	var values: Array = [state.clock.game_time, state.home.score, state.away.score, state.home.shots, state.away.shots,
		state.ball.position.x, state.ball.position.y, kernel.rng.word_count]
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			values.append(player.position.x)
			values.append(player.position.y)
	return var_to_str(values)


# {
#   責務: [_expect: 条件を一つ検査し、満たされなければ失敗として数えます]
#   処理: [1: 検査数を増やす; 2: 偽なら失敗数を増やして理由を出す]
#   引数: [condition: 満たすべき条件; message: 条件の説明]
#   戻り値: [void: 結果を数えます]
# }
func _expect(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		print("FAIL: " + message)
