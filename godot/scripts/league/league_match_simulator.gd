# {
#   責務: [LeagueMatchSimulator: リーグ試合を描画なしで1試合最後まで計算し、結果を既存のLeagueSeasonProgressで記録します（Pythonのsimulate_fixtureの同期経路に対応）]
#   フィールド: [DEFAULT_STEP_LIMIT: 既定の刻み上限（Pythonの MAX_FULL_MATCH_STEPS と同じ値）; SEED_BYTE_COUNT: 種に使うSHA256の先頭バイト数]
#   補足: [試合全体のPython照合（オラクル）ではありません。得点・時計の一致は検査しません]
# }
class_name LeagueMatchSimulator
extends RefCounted

const DEFAULT_STEP_LIMIT: int = 18000
const SEED_BYTE_COUNT: int = 8
const VENUE_MODE: String = "HOME"


# {
#   責務: [fixture_seed_text: 試合の種を、Pythonのleague_fixture_seedと同じ符号なし64bitの10進文字列で返します]
#   処理: [1: 「試合ID:ホーム名:アウェイ名」をUTF-8にしてSHA256を求める; 2: 先頭8バイトを大端の符号なし整数として10進文字列へ変換する]
#   引数: [fixture_id: 試合ID（Pythonのstr()と同じ表記にする）; home_name: ホームの選択名; away_name: アウェイの選択名]
#   戻り値: [String: 0以上の正規の10進文字列（先頭ゼロなし）]
# }
static func fixture_seed_text(fixture_id: Variant, home_name: Variant, away_name: Variant) -> String:
	var seed_source: String = str(fixture_id) + ":" + str(home_name) + ":" + str(away_name)
	var context: HashingContext = HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(seed_source.to_utf8_buffer())
	var digest: PackedByteArray = context.finish()
	return _unsigned_decimal(digest.slice(0, SEED_BYTE_COUNT))


# {
#   責務: [_unsigned_decimal: 大端のバイト列を符号なし整数とみなし、桁あふれせずに10進文字列へ変換します]
#   処理: [1: バイト列を10で割る長除算を繰り返し、余りを下位から集める; 2: 全バイトが0になったら終える; 3: 値が0なら"0"を返す]
#   引数: [bytes: 大端のバイト列]
#   戻り値: [String: 10進文字列]
# }
static func _unsigned_decimal(bytes: PackedByteArray) -> String:
	var working: Array[int] = []
	for byte_value: int in bytes:
		working.append(byte_value)
	var digits: String = ""
	while _has_nonzero(working):
		var remainder: int = 0
		for index: int in range(working.size()):
			# 余りは0〜9なので、余り*256+1バイトは小さく、整数の桁あふれはありません。
			var current: int = remainder * 256 + working[index]
			working[index] = current / 10
			remainder = current % 10
		digits = str(remainder) + digits
	return "0" if digits.is_empty() else digits


# {
#   責務: [_has_nonzero: 配列に0以外の値があるかを判定します]
#   処理: [1: 要素を順に見て0以外が一つでもあればtrueを返す]
#   引数: [values: 整数の配列]
#   戻り値: [bool: 0以外があればtrue]
# }
static func _has_nonzero(values: Array[int]) -> bool:
	for value: int in values:
		if value != 0:
			return true
	return false


# {
#   責務: [simulate_fixture: 指定の試合を計算して（消化済みなら計算せず）結果を記録し、記録後の試合の結果を返します]
#   処理: [1: 試合IDで試合を探し、無ければ空を返す; 2: 消化済みならその結果を返す; 3: どちらかのチームが無ければ0-0の結果にする; 4: それ以外は描画なしで1試合を計算する; 5: LeagueSeasonProgress.apply_headless_resultsで記録する; 6: 記録後の試合の結果を返す]
#   引数: [state: リーグ進行の状態（記録で書き換えます）; fixture_id: 試合ID; step_limit: 刻み上限; ai_rethink_multiplier: AIの再判断倍率]
#   戻り値: [Dictionary: LeagueSeasonProgress.result_from_fixtureと同じ形の結果。試合が無ければ空]
#   副作用: [未消化の試合の結果・試合統計・直近の結果・保存要求を、apply_headless_resultsで書き換えます。完了していない試合は記録されません]
# }
static func simulate_fixture(state: LeagueSeasonState, fixture_id: String, step_limit: int = DEFAULT_STEP_LIMIT, ai_rethink_multiplier: float = 1.0) -> Dictionary:
	var fixture: Dictionary = state.fixture_by_id(fixture_id)
	if fixture.is_empty():
		return {}
	if fixture.get("played", false) == true:
		return LeagueSeasonProgress.result_from_fixture(fixture)
	var home_choice: Variant = state.choices_by_id.get(str(fixture.get("home_id", "")), null)
	var away_choice: Variant = state.choices_by_id.get(str(fixture.get("away_id", "")), null)
	var result: Dictionary = missing_team_result(fixture_id, home_choice, away_choice)
	if result.is_empty():
		result = play_match(fixture, home_choice as Dictionary, away_choice as Dictionary, step_limit, ai_rethink_multiplier)
	LeagueSeasonProgress.apply_headless_results(state, [result])
	return LeagueSeasonProgress.result_from_fixture(state.fixture_by_id(fixture_id))


# {
#   責務: [missing_team_result: どちらかのチームが無い試合の0-0の結果を作ります]
#   処理: [1: 両チームがあれば空を返し、欠けていれば0-0の結果を返します]
#   引数: [fixture_id: 試合ID; home: ホームの選択データ（無ければnull）; away: アウェイの選択データ（無ければnull）]
#   戻り値: [Dictionary: 0-0の結果（両チームがあれば空）]
# }
static func missing_team_result(fixture_id: String, home: Variant, away: Variant) -> Dictionary:
	if home != null and away != null:
		return {}
	return {"fixture_id": fixture_id, "home_score": 0, "away_score": 0}


# {
#   責務: [play_match: 1試合をキックオフから刻み上限まで描画なしで進め、結果の辞書を作ります]
#   処理: [1: 種と試合入力を作りカーネルを生成する; 2: STARTと刻み表の登録を行う; 3: FULLTIMEか刻み上限まで毎刻みSTEPし、拒否されたら理由を入れて止め、中止が要求されたら未完了で止める; 4: 終了時の1回の観測から得点・シュート・保持率・試合時間を、試合状態から得点者の履歴を集める]
#   引数: [fixture: 試合辞書; home: ホームの選択データ; away: アウェイの選択データ; step_limit: 刻み上限; ai_rethink_multiplier: AIの再判断倍率; should_stop: 中止の確認（trueを返せば止めます。空なら確認しません）]
#   戻り値: [Dictionary: fixture_id・home_score・away_score・home_shots・away_shots・home_possession・away_possession・goal_scorers・game_time・engine_steps・fulltime・finish_reason（fulltime / step_limit / rejected / cancelled）・failure（拒否時の理由、無ければ空）]
#   副作用: [カーネルと試合用乱数を作ります。外部の状態は変更しません]
# }
static func play_match(fixture: Dictionary, home: Dictionary, away: Dictionary, step_limit: int, ai_rethink_multiplier: float, should_stop: Callable = Callable()) -> Dictionary:
	var fixture_id: String = str(fixture.get("id", ""))
	var seed_text: String = fixture_seed_text(fixture.get("id", ""), home.get("name", ""), away.get("name", ""))
	var result: Dictionary = _unfinished_result(fixture_id, "")
	var kernel: MatchKernel = MatchKernel.from_input(_payload(home, away, seed_text, step_limit, ai_rethink_multiplier))
	if not kernel.error.is_empty():
		return _rejected_result(result, "kernel create: " + kernel.error)
	if not kernel.apply({"kind": "START"}):
		return _rejected_result(result, "START: " + kernel.error)
	if not MatchTickSchedule.register(kernel):
		return _rejected_result(result, "register: " + kernel.error)
	# 毎刻みの完了確認だけは、観測を毎回作る遅さを避けるため試合状態の時計を直接読みます（書換えはしません）。
	var match_state: MatchState = kernel._state
	var steps: int = 0
	var dt: float = MatchProtocol.values()["max_dt"] as float
	while match_state.clock.state != "FULLTIME" and steps < step_limit:
		if should_stop.is_valid() and should_stop.call():
			result["finish_reason"] = "cancelled"
			return result
		if not kernel.apply({"kind": "STEP", "dt": dt}):
			return _rejected_result(result, "刻み %d で拒否: %s" % [steps + 1, kernel.error])
		steps += 1
	# 終了時の1回だけ観測し、得点・シュート・保持率・試合時間は観測の値から読みます。
	var observation: Dictionary = kernel.observe()["snapshot"] as Dictionary
	var status: Dictionary = observation["status"] as Dictionary
	var home_observed: Dictionary = observation["home"] as Dictionary
	var away_observed: Dictionary = observation["away"] as Dictionary
	var fulltime: bool = status["state"] == "FULLTIME"
	result["home_score"] = status["home_score"] as int
	result["away_score"] = status["away_score"] as int
	result["home_shots"] = home_observed["shots"] as int
	result["away_shots"] = away_observed["shots"] as int
	result["home_possession"] = home_observed["possession"] as float
	result["away_possession"] = away_observed["possession"] as float
	# 得点者の履歴は観測に含まれないため、試合状態（_state）から読みます（書換えはしません）。
	result["goal_scorers"] = match_state.goal_scorers.duplicate(true)
	result["game_time"] = status["game_time"] as float
	result["engine_steps"] = steps
	result["fulltime"] = fulltime
	result["finish_reason"] = "fulltime" if fulltime else "step_limit"
	return result


# {
#   責務: [_payload: 2チームと種から、STARTだけを含む試合入力を組み立てます]
#   処理: [1: MatchProtocolの形式・版を使う; 2: 会場HOME・刻み上限・AI倍率と文字列の種を設定する; 3: STARTの操作を付ける]
#   引数: [home: ホームの選択データ; away: アウェイの選択データ; seed_text: 10進文字列の種; step_limit: 刻み上限; ai_rethink_multiplier: AIの再判断倍率]
#   戻り値: [Dictionary: MatchKernel.from_inputに渡す試合入力]
# }
static func _payload(home: Dictionary, away: Dictionary, seed_text: String, step_limit: int, ai_rethink_multiplier: float) -> Dictionary:
	var values: Dictionary = MatchProtocol.values()
	return {"format": values["input_format"], "version": values["version"],
		"repro_input": {"format": "kadocalcio.match-repro-input", "version": 1,
			"settings": {"fixed_physics_dt": values["max_dt"], "seed": seed_text, "max_steps": step_limit,
				"venue_mode": VENUE_MODE, "ai_rethink_multiplier": ai_rethink_multiplier},
			"teams": {"home": home, "away": away}, "commands": []},
		"operations": [{"kind": "START"}]}


# {
#   責務: [_unfinished_result: 未完了の試合の結果の初期値を作ります]
#   処理: [1: 得点・統計を0、完了フラグを偽にした辞書を作る; 2: 拒否理由は空にする]
#   引数: [fixture_id: 試合ID; failure: 拒否理由（無ければ空）]
#   戻り値: [Dictionary: 未完了の結果]
# }
static func _unfinished_result(fixture_id: String, failure: String) -> Dictionary:
	return {"fixture_id": fixture_id, "home_score": 0, "away_score": 0, "home_shots": 0, "away_shots": 0,
		"home_possession": 0.0, "away_possession": 0.0, "goal_scorers": [], "game_time": 0.0,
		"engine_steps": 0, "fulltime": false, "finish_reason": "step_limit", "failure": failure}


# {
#   責務: [_rejected_result: 拒否された試合の結果を、理由つきの未完了として作ります]
#   処理: [1: 結果の完了フラグを偽にする; 2: 終了理由をrejectedにする; 3: 拒否理由を入れる]
#   引数: [result: 未完了の結果; failure: 拒否理由]
#   戻り値: [Dictionary: 拒否の結果（記録対象にはなりません）]
# }
static func _rejected_result(result: Dictionary, failure: String) -> Dictionary:
	result["fulltime"] = false
	result["finish_reason"] = "rejected"
	result["failure"] = failure
	return result
