# {
#   責務: [match_full_run_tests: 既定の刻み表を登録したカーネルで、キックオフからFULLTIMEまで通しで進むことを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: 試合全体のPython照合（オラクル）ではありません。通しで拒否されず終わること、得点・時計・イベントの妥当性、同じseedで同じ結果になることだけを確かめます
# }
extends SceneTree

const SEED_TEXT: String = "20260101"
const STEP_DT: float = 0.05
const STEP_BUDGET: int = 30000
const MATCH_SECONDS: float = 5400.0
const HOME_FILE: String = "kadoka_original_A/AOBA UNITED.json"
const AWAY_FILE: String = "kadoka_original_A/LOAD SPIn.json"

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 検査本体を遅延呼出しへ登録します]
#   処理: [1: SceneTree初期化後に_runを実行]
#   引数: []
#   戻り値: [void]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_expect: 条件を数え、失敗を記録します]
#   処理: [1: 検査数を増やす; 2: 偽ならエラーを出す]
#   引数: [condition: 成否; label: 診断名]
#   戻り値: [void]
# }
func _expect(condition: bool, label: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error(label)


# {
#   責務: [_finish: 通過数と失敗数を出力し、結果に応じて終了します]
#   処理: [1: 検査数から失敗数を引いて通過数を求める; 2: マーカー行を出す; 3: 失敗が無ければ0で終了]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _finish() -> void:
	print("KADOCALCIO_MATCH_FULL_RUN_TESTS: passed=%d failed=%d" % [_assertions - _failures, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_run: 2チームの通し試合を2回回し、FULLTIME・時計・イベント・得点・決定性を検査して終了します]
#   処理: [1: 公開チームの読込; 2: 1回目の通し試合を検査; 3: 同じ入力で2回目を回し、得点・イベント列（文と順序）・刻み数の一致を検査; 4: 終了]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	var home: Dictionary = _choice(HOME_FILE)
	var away: Dictionary = _choice(AWAY_FILE)
	if home.is_empty() or away.is_empty():
		_finish()
		return
	var first: Dictionary = _play(_payload(home, away))
	_expect(first["ok"] as bool, "full match reaches FULLTIME without rejection: " + (first["failure"] as String))
	if not (first["ok"] as bool):
		_finish()
		return
	var texts: Array = first["event_texts"] as Array
	_expect(texts.has("試合終了"), "event log has 試合終了")
	_expect(texts.has("ハーフタイム"), "event log has ハーフタイム")
	_expect(_is_score(first["home_score"]) and _is_score(first["away_score"]), "scores are nonnegative integers")
	var game_time: float = first["game_time"]
	_expect(game_time >= MATCH_SECONDS - 1.0, "match clock reaches about 90 minutes: " + str(first["game_time"]))
	print("FULL RUN: steps=%d seconds=%.1f score=%d-%d events=%d" % [first["steps"], (first["elapsed_ms"] as int) / 1000.0,
		first["home_score"], first["away_score"], texts.size()])
	var second: Dictionary = _play(_payload(home, away))
	_expect(second["ok"] as bool, "second full match reaches FULLTIME without rejection: " + (second["failure"] as String))
	if second["ok"] as bool:
		var same_score: bool = first["home_score"] == second["home_score"] and first["away_score"] == second["away_score"]
		_expect(same_score, "same seed gives the same final score")
		var same_events: bool = first["event_texts"] == second["event_texts"]
		_expect(same_events, "same seed gives the same event log")
		var same_steps: bool = (first["steps"] as int) == (second["steps"] as int)
		_expect(same_steps, "same seed gives the same step count")
	_finish()


# {
#   責務: [_choice: 公開チームのJSONを読み、試合入力用の選択データへ変換します]
#   処理: [1: teams/の絶対パスとチームフォルダを求める; 2: TeamJsonRepositoryで読込と検証; 3: 診断が無ければto_choiceの結果を返す]
#   引数: [file: teams/からの相対パス]
#   戻り値: [Dictionary: 選択データ。読込に失敗したら空で、検査も失敗として記録します]
# }
func _choice(file: String) -> Dictionary:
	var root: String = ProjectSettings.globalize_path("res://../teams").simplify_path()
	var result: TeamLoadResult = TeamJsonRepository.new().load_file(root.path_join(file), root)
	_expect(result.diagnostics.is_empty() and result.team != null, "public team loads: " + file)
	if result.team == null:
		return {}
	return result.team.to_choice()


# {
#   責務: [_payload: 2チームと既定のseedからSTART前の試合入力を組み立てます]
#   処理: [1: MatchProtocolの形式・版・固定刻みを使う; 2: 中立会場・既定の上限・文字列seedを設定; 3: STARTだけの操作列を付ける]
#   引数: [home: ホームの選択データ; away: アウェーの選択データ]
#   戻り値: [Dictionary: 検証対象の入力。呼出しごとに新しい値を返します]
# }
func _payload(home: Dictionary, away: Dictionary) -> Dictionary:
	var values: Dictionary = MatchProtocol.values()
	return {"format": values["input_format"], "version": values["version"],
		"repro_input": {"format": "kadocalcio.match-repro-input", "version": 1,
			"settings": {"fixed_physics_dt": values["max_dt"], "seed": SEED_TEXT, "max_steps": STEP_BUDGET,
				"venue_mode": "NEUTRAL", "ai_rethink_multiplier": 1.0},
			"teams": {"home": home, "away": away}, "commands": []},
		"operations": [{"kind": "START"}]}


# {
#   責務: [_play: 一試合をキックオフからFULLTIMEまで既定の刻み表で進め、結果を集めます]
#   処理: [1: カーネルを作りSTARTと刻み表の登録を行う; 2: FULLTIMEまで毎刻みSTEPし、拒否なら刻み番号・error・時計を記録して止める; 3: 上限到達前に終わらなければ失敗を記録する; 4: 終了後の得点・時計・イベント文を集める]
#   引数: [payload: _payloadで作った試合入力]
#   戻り値: [Dictionary: ok・failure（失敗理由）・steps（刻み数）・game_time・home_score・away_score・event_texts・elapsed_ms（所要ミリ秒）]
#   副作用: [カーネルと乱数を作り直します。外部の状態は変更しません]
# }
func _play(payload: Dictionary) -> Dictionary:
	var result: Dictionary = {"ok": false, "failure": "", "steps": 0, "game_time": 0.0, "home_score": -1, "away_score": -1, "event_texts": [], "elapsed_ms": 0}
	var kernel: MatchKernel = MatchKernel.from_input(payload)
	if not kernel.error.is_empty():
		result["failure"] = "kernel create: " + kernel.error
		return result
	if not kernel.apply({"kind": "START"}):
		result["failure"] = "START: " + kernel.error
		return result
	if not MatchTickSchedule.register(kernel):
		result["failure"] = "register: " + kernel.error
		return result
	var started: int = Time.get_ticks_msec()
	var steps: int = 0
	# 半時の通知はPLAYINGのまま進むため、試合中はis_playingが真です。FULLTIMEで止まります。
	while kernel.is_playing() and steps < STEP_BUDGET:
		if not kernel.apply({"kind": "STEP", "dt": STEP_DT}):
			result["failure"] = "刻み %d で拒否: %s（時計 %s秒）" % [steps + 1, kernel.error, str(_game_time(kernel))]
			return result
		steps += 1
	result["elapsed_ms"] = Time.get_ticks_msec() - started
	result["steps"] = steps
	var observed: Dictionary = kernel.observe()
	var status: Dictionary = (observed["snapshot"] as Dictionary)["status"] as Dictionary
	result["game_time"] = status["game_time"]
	result["home_score"] = status["home_score"]
	result["away_score"] = status["away_score"]
	if status["state"] != "FULLTIME":
		result["failure"] = "刻み上限 %d でもFULLTIMEに届かず（時計 %s秒）" % [STEP_BUDGET, str(status["game_time"])]
		return result
	var texts: Array = []
	for item: Variant in observed["events"] as Array:
		texts.append((item as Dictionary)["text"])
	result["event_texts"] = texts
	result["ok"] = true
	return result


# {
#   責務: [_game_time: 観測の試合時計を返します]
#   処理: [1: 観測のstatusからgame_timeを取り出す]
#   引数: [kernel: 開始済みのカーネル]
#   戻り値: [Variant: 試合時計（秒）]
# }
func _game_time(kernel: MatchKernel) -> Variant:
	return ((kernel.observe()["snapshot"] as Dictionary)["status"] as Dictionary)["game_time"]


# {
#   責務: [_is_score: 得点の値が0以上の整数かを判定します]
#   処理: [1: 整数型か確かめる; 2: 0以上か確かめる]
#   引数: [value: 得点の値]
#   戻り値: [bool: 0以上の整数ならtrue]
# }
func _is_score(value: Variant) -> bool:
	return typeof(value) == TYPE_INT and (value as int) >= 0
