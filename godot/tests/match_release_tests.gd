# {
#   責務: [match_release_tests: 試合を途中で捨てた後に、試合のオブジェクトが残らないことを実エンジンで検査します]
#   フィールド: [_assertions: 検査の件数; _failures: 失敗の件数]
#   補足: [連携相手の参照が強参照の輪を作ると、試合を捨てても解放されません。種・刻み数を変えて、捨てた後のOBJECT_COUNTの増加が0であることを確かめます。読み取り専用のteams/だけを使い、ファイルは書きません]
# }
extends SceneTree

# 検査する（種, 刻み数, 連携を張るか）の組。種1100・200刻みは連携の輪が残った既知の再現です。連携ありの組は、捨てる直前に相互の連携相手を張って輪を作ります。
const CASES: Array = [["1100", 200, false], ["1100", 260, false], ["1101", 260, false], ["1102", 320, false], ["1103", 380, false], ["1104", 440, false], ["1105", 500, false], ["1106", 560, false], ["1100", 1, false], ["1100", 5, false], ["1100", 0, false], ["1100", 200, true], ["1101", 120, true], ["1102", 60, true]]

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 検査を遅延実行へ登録します]
#   処理: [1: SceneTree初期化後に_runを実行する]
#   引数: []
#   戻り値: []
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_expect: 条件を1件数え、失敗なら名前を出力します]
#   処理: [1: 検査件数を増やす; 2: 条件が偽なら失敗件数を増やし名前を出す]
#   引数: [condition: 検査する条件; label: 失敗時に出す名前]
#   戻り値: []
# }
func _expect(condition: bool, label: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + label)


# {
#   責務: [_run: 参照の持ち方と、捨てた試合のオブジェクト増加を検査し、結果を出して終了します]
#   処理: [1: 連携相手のプロパティがnullを保てるかを確かめる; 2: 各ケースの前後でOBJECT_COUNTを比べる; 3: 結果を出して終了する]
#   引数: []
#   戻り値: []
# }
func _run() -> void:
	var body: PlayerBodyState = PlayerBodyState.new()
	_expect(body.combination_partner == null, "new body has no partner")
	body.combination_partner = null
	_expect(body.combination_partner == null, "null partner stays null")

	var base: String = ProjectSettings.globalize_path("res://../teams").simplify_path()
	var teams: Array[TeamDefinition] = TeamJsonRepository.new().discover(PackedStringArray([base.path_join("kadoka_original_A"), base.path_join("kadoka_original_B")])).teams
	if teams.size() < 2:
		_expect(false, "two public teams are required")
		_finish()
		return
	# 初回の読込みで増える分を基準から外すため、短い試合を1つ先に動かします。
	_one(teams, "1", 5, false)
	for case_item: Array in CASES:
		var seed_text: String = case_item[0] as String
		var steps: int = case_item[1] as int
		var link: bool = case_item[2] as bool
		var before: int = int(Performance.get_monitor(Performance.OBJECT_COUNT))
		var error: String = _one(teams, seed_text, steps, link)
		var left: int = int(Performance.get_monitor(Performance.OBJECT_COUNT)) - before
		_expect(error.is_empty(), "session created seed=%s steps=%d link=%s %s" % [seed_text, steps, link, error])
		_expect(left == 0, "objects left after discard seed=%s steps=%d link=%s left=%d" % [seed_text, steps, link, left])
	_finish()


# {
#   責務: [_one: 種と刻み数で試合を作り、必要なら連携の輪を張ってから途中で捨てます]
#   処理: [1: 試合を作る; 2: 指定の刻み数だけ進める; 3: linkなら相互の連携相手を張る; 4: 参照を手放して戻る]
#   引数: [teams: 公開チーム（先頭2つを使う）; seed_text: 試合の種; steps: 進める刻み数; link: 連携の輪を張るか]
#   戻り値: [String: 作れなかった時の理由。作れた時は空文字]
# }
func _one(teams: Array[TeamDefinition], seed_text: String, steps: int, link: bool) -> String:
	var session: MatchViewSession = MatchViewSession.create(teams[0], teams[1], "HOME", seed_text)
	if session.kernel == null:
		return session.error
	for index: int in steps:
		session.kernel.apply({"kind": "STEP", "dt": MatchProtocol.values()["max_dt"]})
	if link:
		_link_partners(session)
	return ""


# {
#   責務: [_link_partners: 同じチームの選手を相互の連携相手にして、強参照の輪を作ります]
#   処理: [1: 試合状態のホーム選手から先頭3人を取る; 2: A→B・B→C・C→Aの連携相手を張る; 3: 連携の残り時間を長くして捨てるまで続くようにする; 4: 張れたことを検査する]
#   引数: [session: 進めた試合]
#   戻り値: [void]
# }
func _link_partners(session: MatchViewSession) -> void:
	var state: MatchState = session.kernel.get("_state") as MatchState
	_expect(state != null and state.home.players.size() >= 3, "home team has three players to link")
	if state == null or state.home.players.size() < 3:
		return
	var players: Array[PlayerState] = [state.home.players[0], state.home.players[1], state.home.players[2]]
	for index: int in players.size():
		var owner: PlayerState = players[index]
		var partner: PlayerState = players[(index + 1) % players.size()]
		owner.body.combination_partner = partner
		owner.body.combination_timer = 100.0
	for index: int in players.size():
		_expect(players[index].body.combination_partner == players[(index + 1) % players.size()], "partner link %d set" % index)


# {
#   責務: [_finish: 件数を出して終了コードを決めます]
#   処理: [1: 件数を1行で出す; 2: 失敗が無ければ0で終了する]
#   引数: []
#   戻り値: []
# }
func _finish() -> void:
	print("KADOCALCIO_MATCH_RELEASE_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)
