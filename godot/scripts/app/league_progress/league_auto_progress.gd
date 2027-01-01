# {
#   責務: [LeagueAutoProgress: オート進行の状態です。今の進行画面のセッションに対して、1回の呼び出しで1段階だけ進め、止める理由を判定します]
#   フィールド: [config: 設定（アプリの実行中だけ保持します）; running: オート進行中か; notice: 直近の開始・停止の文; pick: 観戦する試合を選ぶ乱数（件数を受けて番号を返す関数）; matchdays: 今回開始した試合日の数; _expected: 直前の段階で消化されるはずの試合ID; _result_wait: 観戦の結果を見せた秒数]
#   補足: [画面に依存しません。セッションは画面を作り直すたびに変わるため、毎回引数で受け取ります]
# }
class_name LeagueAutoProgress
extends RefCounted

const RESULT_DELAY: float = 1.5
const STARTED: String = "デバッグ用オート進行を開始しました"
const STOPPED: String = "オート進行を停止しました（進行中の試合は最後まで処理します）"
const NEED_SELECTION: String = "オート進行するリーグかトーナメントを選択してください"
const NO_FOCUS: String = "フォーカスするチームが見つかりません"
const NO_SEASON: String = "次のシーズンへ進めなかったためオート進行を停止しました"
const NO_FIXTURES: String = "進行できる試合がないためオート進行を停止しました"
const FAILED: String = "オート進行を停止しました: %s。成功した試合は反映済み、失敗した試合は未消化です"
const MISSING_TEAM: String = "%s: チームデータが見つかりません"
const NOT_COMPUTED: String = "試合を計算できませんでした"
const SAVE_FAILED: String = "保存に失敗したためオート進行を停止しました"
const UNRECORDED: String = "観戦が最後まで進んでいないため、オート進行を停止しました"
const UNSTARTABLE: String = "観戦を開始できないため、オート進行を停止しました"
const PLAYBACK_STOPPED: String = "試合の進行が止まったため、オート進行を停止しました"

var config: LeagueAutoConfig = LeagueAutoConfig.new()
var running: bool = false
var notice: String = ""
var pick: Callable
var matchdays: int = 0
var _expected: Array[String] = []
var _result_wait: float = 0.0


# {
#   責務: [_init: 観戦する試合を選ぶ乱数を用意します]
#   処理: [1: 乱数の生成器を毎回違う種にし、番号を返す関数にします]
#   引数: []
#   戻り値: [void]
# }
func _init() -> void:
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.randomize()
	pick = func(count: int) -> int: return random.randi_range(0, count - 1)


# {
#   責務: [start: オート進行を開始します（最初の段階は次のstepで行います）]
#   処理: [1: 実行中・計算中は何もしません; 2: 大会が未選択か、指定チームが無ければ理由を出して開始しません; 3: 設定を正規化して実行中にします]
#   引数: [session: 今の進行画面のセッション]
#   戻り値: [bool: 開始したらtrue]
# }
func start(session: LeagueProgressSession) -> bool:
	if running or session.is_busy():
		return false
	config.normalize()
	if session.state.selected_leagues.is_empty() and session.state.selected_tournaments.is_empty():
		session.message = NEED_SELECTION
		return false
	if config.watch_mode == LeagueAutoConfig.WATCH_FOCUS and not LeagueAutoRules.resolve_focus(LeagueAutoRules.focus_choices(session.state), config):
		session.message = NO_FOCUS
		return false
	running = true
	matchdays = 0
	_expected.clear()
	_result_wait = 0.0
	notice = STARTED
	session.auto_running = true
	session.message = STARTED
	return true


# {
#   責務: [stop: オート進行を止めます。進行中の試合の計算と観戦は中止しません]
#   処理: [1: 停止中は何もしません; 2: 状態を戻して理由を控えます; 3: セッションがあれば手動の操作を戻し、理由を表示します]
#   引数: [session: 今の進行画面のセッション（観戦中や画面の切替ではnull）; message: 理由（空なら表示を変えません）]
#   戻り値: [void]
# }
func stop(session: LeagueProgressSession, message: String = "") -> void:
	if not running:
		return
	notice = message
	running = false
	_expected.clear()
	_result_wait = 0.0
	if session == null:
		return
	session.auto_running = false
	if not message.is_empty():
		session.message = message
		session.stop_notice = message


# {
#   責務: [step: 1段階だけ進めます（計算の開始、観戦の要求、年度の切替、停止のいずれか）]
#   処理: [1: 停止中は何もしません; 2: 保存に失敗していれば止めます; 3: 計算中は待ちます; 4: 消化されるはずの試合が残っていれば止めます（同じ日を繰り返さないためです）; 5: 未消化の試合があればその日を始め、無ければ次の試合日へ、それも無ければ翌年へ進みます]
#   引数: [session: 今の進行画面のセッション]
#   戻り値: [bool: 表示を読み直す必要があればtrue]
# }
func step(session: LeagueProgressSession) -> bool:
	if not running:
		return false
	if _stop_on_save_error(session):
		return true
	if session.is_busy():
		return false
	if not _expected.is_empty():
		var reason: String = _unplayed_reason(session)
		if not reason.is_empty():
			stop(session, FAILED % reason)
			return true
		_expected.clear()
	var pending: Array = session.pending_fixtures()
	if not pending.is_empty():
		_begin(session, pending, false)
		return true
	var day: Variant = session.next_day()
	if _stop_on_save_error(session):
		return true
	if day == null:
		_next_season(session)
		return true
	var fixtures: Array = session.next_fixtures()
	if fixtures.is_empty():
		stop(session, NO_FIXTURES)
	else:
		_begin(session, fixtures, true)
	return true


# {
#   責務: [wait_result: 観戦の結果を短い間だけ見せ、進行画面へ戻る時を知らせます]
#   処理: [1: 経過を足し、規定の秒に達したら0へ戻してtrueを返します]
#   引数: [delta: 経過秒]
#   戻り値: [bool: 戻る時ならtrue]
# }
func wait_result(delta: float) -> bool:
	if not running:
		return false
	_result_wait += maxf(0.0, delta)
	if _result_wait < RESULT_DELAY:
		return false
	_result_wait = 0.0
	return true


# {
#   責務: [_begin: 1試合日を始めます。観戦する試合を選び、日付を進めて計算か観戦を始めます]
#   処理: [1: 両チームがある試合から観戦する試合を選びます; 2: セッションに開始を依頼します; 3: 消化されるはずの試合を控えます（観戦する場合は、観戦する試合と同じ日の試合だけです。他の日の残りは次の段階で扱います）; 4: 保存に失敗すれば止めます]
#   引数: [session: セッション; fixtures: この段階の未消化の試合; advance: 日付を次の試合日へ進めるか]
#   戻り値: [void]
# }
func _begin(session: LeagueProgressSession, fixtures: Array, advance: bool) -> void:
	var playable: Array = fixtures.filter(func(fixture: Dictionary) -> bool: return session.has_teams(fixture))
	var watched: Dictionary = LeagueAutoRules.choose_watch_fixture(playable, config, pick)
	var watched_id: String = str(watched.get("id", ""))
	matchdays += 1
	session.auto_begin(watched_id, advance)
	# 観戦の後に同時に計算されるのは観戦した試合の日の試合だけです。過去日の観戦は、残りの日を次の段階で計算します。
	_expected.clear()
	var watch_day: int = int(JsonValue.number(watched.get("day", session.state.day), 0.0)) if not watched.is_empty() else session.state.day
	for fixture: Dictionary in fixtures:
		var fixture_id: String = str(fixture.get("id", ""))
		if watched.is_empty() or fixture_id == watched_id or int(JsonValue.number(fixture.get("day", 0), 0.0)) == watch_day:
			_expected.append(fixture_id)
	_stop_on_save_error(session)


# {
#   責務: [_next_season: 次の試合日が無い時に、年末へ飛んで翌年へ進みます]
#   処理: [1: 翌年へ進めなければ止めます; 2: 保存に失敗すれば止めます; 3: 翌年にも試合が無ければ止めます]
#   引数: [session: セッション]
#   戻り値: [void]
# }
func _next_season(session: LeagueProgressSession) -> void:
	var advanced: bool = session.start_next_season()
	if _stop_on_save_error(session):
		return
	if not advanced:
		stop(session, NO_SEASON)
		return
	if session.pending_fixtures().is_empty() and session.next_day() == null:
		stop(session, NO_FIXTURES)


# {
#   責務: [_stop_on_save_error: 保存に失敗していればオート進行を止めます]
#   処理: [1: save_errorがあれば理由を出して止めます（失敗の内容はセッションの表示に続きます）]
#   引数: [session: セッション]
#   戻り値: [bool: 止めたらtrue]
# }
func _stop_on_save_error(session: LeagueProgressSession) -> bool:
	if session.save_error.is_empty():
		return false
	stop(session, SAVE_FAILED)
	return true


# {
#   責務: [_unplayed_reason: 消化されるはずの試合が残った理由を作ります]
#   処理: [1: 未消化の試合を調べ、チームが欠けた試合はその旨にします; 2: それ以外は計算の失敗の説明を並べます]
#   引数: [session: セッション]
#   戻り値: [String: 理由（残りが無ければ空）]
# }
func _unplayed_reason(session: LeagueProgressSession) -> String:
	var reasons: PackedStringArray = []
	var failed: bool = false
	for fixture_id: String in _expected:
		var fixture: Dictionary = session.state.fixture_by_id(fixture_id)
		if fixture.is_empty() or fixture.get("played", false) == true:
			continue
		if session.has_teams(fixture):
			failed = true
		else:
			reasons.append(MISSING_TEAM % fixture_id)
	if failed:
		var details: PackedStringArray = session.batch.failures()
		reasons.append_array(details if not details.is_empty() else PackedStringArray([NOT_COMPUTED]))
	if reasons.size() > 2:
		return " / ".join(reasons.slice(0, 2)) + " / 他%d件" % (reasons.size() - 2)
	return " / ".join(reasons)
