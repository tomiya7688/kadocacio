# {
#   責務: [LeagueMatchRunner: リーグ1試合を描画なしで刻みごとに進める計算の単位です。逐次の計算もスレッドの計算も、この同じ手順で進めます]
#   フィールド: [fixture_id: 試合ID; _fixture・_home・_away: 試合と選択データ（呼出し元が複製した値を受けます）; _step_limit: 刻み上限; _multiplier: AIの再判断倍率; _kernel: 試合核; _match_state: 試合状態（計算スレッドだけが読み書きします）; _steps: 進めた刻み数; _done: 完了（終了・中止・拒否）したか; _result: 結果の辞書]
#   補足: [試合ごとに独立した試合核と乱数を持つため、スレッドが複数でも互いに影響しません。中止・拒否・刻み上限は結果のfinish_reasonで区別します]
# }
class_name LeagueMatchRunner
extends RefCounted

const END_SLACK: float = 0.001

var fixture_id: String = ""
var _fixture: Dictionary = {}
var _home: Dictionary = {}
var _away: Dictionary = {}
var _step_limit: int = 1
var _multiplier: float = 1.0
var _kernel: MatchKernel = null
var _match_state: MatchState = null
var _steps: int = 0
var _done: bool = false
# 構造化された試合の記録を作るか（既定はfalse。裏の計算で自クラブの試合だけtrueにします）
var _record_actions: bool = false
# 刻みの長さ（開始時に一度だけ共有の契約から読みます。毎刻み読むと全スレッドで共有の辞書を触ります）
var _max_dt: float = 0.0
var _result: Dictionary = {}


# {
#   責務: [_init: 試合と2チームの選択データ、刻み上限、AI倍率、構造化記録の有無を受け取ります]
#   処理: [1: 試合IDと入力を保持する; 2: 刻み上限を1以上にする; 3: 構造化記録の有無を保持する（既定は無効）]
#   引数: [fixture: 試合辞書; home: ホームの選択データ; away: アウェイの選択データ; step_limit: 刻み上限; ai_rethink_multiplier: AIの再判断倍率; record_actions: 構造化された試合の記録を作るか（既定false。結果にmatch_actionsを足します）]
#   戻り値: [void: 試合核はまだ作りません（startで作ります）]
# }
func _init(fixture: Dictionary, home: Dictionary, away: Dictionary, step_limit: int, ai_rethink_multiplier: float, record_actions: bool = false) -> void:
	_fixture = fixture
	_home = home
	_away = away
	fixture_id = str(fixture.get("id", ""))
	_step_limit = maxi(1, step_limit)
	_multiplier = ai_rethink_multiplier
	_record_actions = record_actions
	_result = _unfinished_result(fixture_id, "")


# {
#   責務: [start: 試合核を作り、STARTと刻みの登録を行います]
#   処理: [1: 種と入力から試合核を作る; 2: STARTを適用する; 3: 刻みの登録をする; 4: 失敗は拒否の結果として残す]
#   引数: []
#   戻り値: [bool: 始められればtrue（失敗時はresultに理由が入ります）]
# }
func start() -> bool:
	_max_dt = MatchProtocol.values()["max_dt"] as float
	var seed_text: String = LeagueMatchSimulator.fixture_seed_text(_fixture.get("id", ""), _home.get("name", ""), _away.get("name", ""))
	_kernel = MatchKernel.from_input(_payload(seed_text))
	if not _kernel.error.is_empty():
		_reject("kernel create: " + _kernel.error)
		return false
	# 構造化の記録は試合の最初から残すため、STARTの前に有効にします（結果は変わりません）。
	if _record_actions and not _kernel.enable_action_log():
		_reject("action log: " + _kernel.error)
		return false
	if not _kernel.apply({"kind": "START"}):
		_reject("START: " + _kernel.error)
		return false
	if not MatchTickSchedule.register(_kernel):
		_reject("register: " + _kernel.error)
		return false
	_match_state = _kernel._state
	return true


# {
#   責務: [advance: 目標の演算秒に届くまで、上限の刻み数だけ試合を進めます]
#   処理: [1: 完了していれば戻る; 2: 終了（試合終了か刻み上限）なら結果を作る; 3: 目標に届いていて上限内なら中止を確認して1刻み進める; 4: 拒否されたら理由を残して止める]
#   引数: [max_steps: この呼出しで進める刻みの上限; target_elapsed: 目標の演算秒（無限大なら止まるまで進める）; should_stop: 中止の確認（空なら確認しません）]
#   戻り値: [int: この呼出しで進めた刻み数]
#   副作用: [試合核と試合状態を進めます。完了時は結果を作ります]
# }
func advance(max_steps: int, target_elapsed: float, should_stop: Callable) -> int:
	var taken: int = 0
	while not _done:
		if _match_state.clock.state == "FULLTIME" or _steps >= _step_limit:
			_finish(_match_state.clock.state == "FULLTIME")
			break
		if taken >= max_steps or not (_match_state.clock.simulation_elapsed + END_SLACK < target_elapsed):
			break
		if should_stop.is_valid() and should_stop.call():
			_result["finish_reason"] = "cancelled"
			_done = true
			break
		if not _kernel.apply({"kind": "STEP", "dt": _max_dt}):
			_reject("刻み %d で拒否: %s" % [_steps + 1, _kernel.error])
			break
		_steps += 1
		taken += 1
	return taken


# {
#   責務: [is_done: 計算が終わった（終了・中止・拒否のどれか）かを返します]
#   処理: [1: 完了の印を返す]
#   引数: []
#   戻り値: [bool: 完了していればtrue]
# }
func is_done() -> bool:
	return _done


# {
#   責務: [result: 完了した試合の結果の辞書を返します]
#   処理: [1: 結果の複製を返す]
#   引数: []
#   戻り値: [Dictionary: fixture_id・得点・統計・fulltime・finish_reason・failure などの辞書]
# }
func result() -> Dictionary:
	return _result.duplicate(true)


# {
#   責務: [simulation_elapsed: 試合の演算秒を返します（同期の目標と比べます）]
#   処理: [1: 試合がまだ無ければ0、あれば時計の値を返す]
#   引数: []
#   戻り値: [float: 演算秒]
# }
func simulation_elapsed() -> float:
	return _match_state.clock.simulation_elapsed if _match_state != null else 0.0


# {
#   責務: [match_state: 試合の状態（読み取り用）を返します。観測の計算（リーグ評価の1試合）が刻みごとに読みます]
#   処理: [1: 試合核を始めていれば試合状態を返す; 2: まだ始めていなければ null を返す]
#   引数: []
#   戻り値: [MatchState: 試合状態（始められていなければ null）]
#   副作用: [なし。状態を書き換えません]
# }
func match_state() -> MatchState:
	return _match_state


# {
#   責務: [status: 他会場速報に出す現在の得点・試合時間・状態を返します（読むだけです）]
#   処理: [1: 試合がまだ無ければ空の初期値; 2: 時計と得点を読んで辞書にする]
#   引数: []
#   戻り値: [Dictionary: fixture_id・game_time・minute・home_score・away_score・state]
# }
func status() -> Dictionary:
	if _match_state == null:
		return {"fixture_id": fixture_id, "game_time": 0.0, "minute": 0, "home_score": 0, "away_score": 0, "state": "PLAYING"}
	var game_time: float = _match_state.clock.game_time
	return {"fixture_id": fixture_id, "game_time": minf(5400.0, game_time), "minute": mini(90, int(game_time / 60.0)),
		"home_score": _match_state.home.score, "away_score": _match_state.away.score, "state": _match_state.clock.state}


# {
#   責務: [_finish: 終了時の1回の観測から結果を作って完了にします]
#   処理: [1: 観測から得点・シュート・保持率・試合時間を読む; 2: 得点者の履歴を試合状態から読む; 3: 完了の印と終了理由を入れる]
#   引数: [fulltime: 試合が終了したか]
#   戻り値: [void]
# }
func _finish(fulltime: bool) -> void:
	# 保持の区間と走行距離・体力の記録を、観測の前に完成させます（記録が無効なら何もしません）。
	_kernel.finish_actions()
	var observation: Dictionary = _kernel.observe()["snapshot"] as Dictionary
	var status_value: Dictionary = observation["status"] as Dictionary
	var home_observed: Dictionary = observation["home"] as Dictionary
	var away_observed: Dictionary = observation["away"] as Dictionary
	_result["home_score"] = status_value["home_score"] as int
	_result["away_score"] = status_value["away_score"] as int
	_result["home_shots"] = home_observed["shots"] as int
	_result["away_shots"] = away_observed["shots"] as int
	_result["home_possession"] = home_observed["possession"] as float
	_result["away_possession"] = away_observed["possession"] as float
	_result["goal_scorers"] = _match_state.goal_scorers.duplicate(true)
	_result["game_time"] = status_value["game_time"] as float
	_result["engine_steps"] = _steps
	_result["fulltime"] = fulltime
	_result["finish_reason"] = "fulltime" if fulltime else "step_limit"
	# 記録を有効にした時だけ、結果に出来事の一覧を足します（既定の結果の形は変えません）。
	if _record_actions and _kernel.action_log() != null:
		_result["match_actions"] = _kernel.action_log().to_array()
		# 蹴ったパスの総数（状態の結果の合計）。記録の pass_completed の件数と比べる試験に使います。
		var pass_total: int = 0
		for outcome_count: Variant in _match_state.pass_outcome_counts.values():
			pass_total += outcome_count as int
		_result["pass_sent_total"] = pass_total
	_done = true


# {
#   責務: [_reject: 試合を拒否された結果にして完了させます]
#   処理: [1: 完了フラグを偽にする; 2: 終了理由をrejectedにする; 3: 拒否理由を入れる]
#   引数: [failure: 拒否理由]
#   戻り値: [void]
# }
func _reject(failure: String) -> void:
	_result["fulltime"] = false
	_result["finish_reason"] = "rejected"
	_result["failure"] = failure
	_done = true


# {
#   責務: [_payload: 種と刻み上限を入れた試合入力を、LeagueMatchSimulatorの組立てで作ります]
#   処理: [1: LeagueMatchSimulator._payloadへ2チームと設定を渡す]
#   引数: [seed_text: 10進文字列の種]
#   戻り値: [Dictionary: MatchKernel.from_inputに渡す試合入力]
# }
func _payload(seed_text: String) -> Dictionary:
	return LeagueMatchSimulator._payload(_home, _away, seed_text, _step_limit, _multiplier)


# {
#   責務: [_unfinished_result: 未完了の試合の結果の初期値を作ります]
#   処理: [1: 得点・統計を0、完了フラグを偽にした辞書を作る; 2: 拒否理由は空にする]
#   引数: [id: 試合ID; failure: 拒否理由（無ければ空）]
#   戻り値: [Dictionary: 未完了の結果]
# }
static func _unfinished_result(id: String, failure: String) -> Dictionary:
	return {"fixture_id": id, "home_score": 0, "away_score": 0, "home_shots": 0, "away_shots": 0,
		"home_possession": 0.0, "away_possession": 0.0, "goal_scorers": [], "game_time": 0.0,
		"engine_steps": 0, "fulltime": false, "finish_reason": "step_limit", "failure": failure}
