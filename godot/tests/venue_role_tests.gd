# {
#   責務: [venue_role_tests: 会場役割（HOME・AWAY・NEUTRAL）がチームと全選手へPythonと同じ規則で写り、交代の引継ぎがチームの値に従うかを実Godotで検査する]
#   フィールド: [_assertions: 検査数; _failures: 失敗数]
#   補足: [Pythonのmatch_engineの会場分岐と交代の規則の照合です。試合全体のPython照合ではありません]
# }
extends SceneTree

# 先発11人の配置Y（GK・DF・MF・FW）。配置Yで役割とslotが決まります。
const STARTER_ROWS: Array = [11, 9, 9, 9, 9, 5, 5, 5, 5, 2, 2]
# 交代で退場者の値に依存しないことを示すため、退場者へ入れる目印（HOME・AWAY・NEUTRALのどれでもない値）。
const SENTINEL: String = "SENTINEL"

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
#   責務: [_run: 三つの会場区分で役割の写し・試合開始時の再設定・交代の引継ぎを検査して終了します]
#   処理: [1: HOME・AWAY・NEUTRALごとに試合状態を作る; 2: MatchSetup.apply_venue_rolesの後の役割を照合する; 3: reset_rosterの後も同じ役割になることを照合する; 4: 退場者に別の値を入れて交代し、入る選手がチームの値になることを照合する]
#   引数: []
#   戻り値: [void]
# }
func _run() -> void:
	var expected: Dictionary = {"HOME": ["HOME", "AWAY"], "AWAY": ["AWAY", "HOME"], "NEUTRAL": ["NEUTRAL", "NEUTRAL"]}
	for mode: String in ["HOME", "AWAY", "NEUTRAL"]:
		var roles: Array = expected[mode] as Array
		var state: MatchState = _state(mode)
		MatchSetup.apply_venue_roles(state)
		_expect(state.venue_mode == mode, mode + " venue mode kept")
		_check_roles(state, roles, mode + " after setup")
		state.home.reset_roster(ObservedMatchRandom.new("1"))
		state.away.reset_roster(ObservedMatchRandom.new("2"))
		_check_roles(state, roles, mode + " after reset_roster")
		_check_substitution(state, roles, mode)
	# 未知の会場区分はPythonと同じくHOMEとして扱います。
	var unknown: MatchState = _state("UNKNOWN")
	MatchSetup.apply_venue_roles(unknown)
	_expect(unknown.venue_mode == "HOME", "unknown venue falls back to HOME")
	_check_roles(unknown, ["HOME", "AWAY"], "unknown venue")
	print("KADOCALCIO_VENUE_ROLE_TESTS: %d assertions, %d failures; team and player venue roles for HOME/AWAY/NEUTRAL, roster reset and substitution inheritance; not a whole-match Python oracle" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_state: 両チームを持つ未開始の試合状態を作ります]
#   処理: [1: 乱数を固定して両チームを作る; 2: 会場区分を設定する]
#   引数: [mode: 会場区分]
#   戻り値: [MatchState: 役割を未設定の試合状態]
# }
func _state(mode: String) -> MatchState:
	var state: MatchState = MatchState.new()
	state.venue_mode = mode
	state.home = TeamState.new(_choice("HOM", 1), "HOME", 1, ObservedMatchRandom.new("1"))
	state.away = TeamState.new(_choice("AWY", 12), "AWAY", -1, ObservedMatchRandom.new("2"))
	return state


# {
#   責務: [_choice: 先発11人と控え1人の最小限のチーム入力を作ります]
#   処理: [1: 先発は配置Yの列から作る; 2: 控えを一人付ける; 3: 戦術と忠実さを固定する]
#   引数: [short: 略称; number_base: 背番号の始まり]
#   戻り値: [Dictionary: TeamStateの入力]
# }
func _choice(short: String, number_base: int) -> Dictionary:
	var starters: Array = []
	for index: int in STARTER_ROWS.size():
		starters.append(_record(short, number_base + index, STARTER_ROWS[index] as int, index))
	return {"short": short, "tactic": "BALANCE", "tactical_discipline": 0.5, "starters": starters,
		"bench": [_record(short, number_base + 11, 0, 0)]}


# {
#   責務: [_record: 一人分の選手レコードを作ります]
#   処理: [1: 名前と背番号と配置を入れる; 2: 配置Yが0なら控えとして扱う]
#   引数: [short: 略称; number: 背番号; position_y: 配置Y; column: 列の番号]
#   戻り値: [Dictionary: TeamPayloadDecoder.decode_recordの入力]
# }
func _record(short: String, number: int, position_y: int, column: int) -> Dictionary:
	var raw: Dictionary = {"Name": "%s-%02d" % [short, number], "JerseyNumber": number, "PositionX": column * 3 + 1, "PositionY": position_y}
	var slot: Array = ["SUB", 0.0, 0.0]
	if position_y == 11:
		slot = ["GK", 0.055, 0.5]
	elif position_y > 0:
		slot = ["FW" if position_y <= 3 else ("MF" if position_y <= 7 else "DF"), 0.5, 0.5]
	return {"name": "%s-%02d" % [short, number], "number": number, "slot": slot, "raw": raw}


# {
#   責務: [_check_roles: 両チームと全選手の会場役割が期待値と一致するかを照合します]
#   処理: [1: 各チームの役割を期待値と比べる; 2: 所属する全選手の身体役割をチームの値と比べる]
#   引数: [state: 試合状態; roles: [HOMEの役割, AWAYの役割]; label: 診断名]
#   戻り値: [void]
# }
func _check_roles(state: MatchState, roles: Array, label: String) -> void:
	var teams: Array = [state.home, state.away]
	for index: int in teams.size():
		var team: TeamState = teams[index] as TeamState
		var expected_role: String = roles[index] as String
		_expect(team.venue_role == expected_role, label + " team " + team.side)
		_expect(team.players.size() == STARTER_ROWS.size(), label + " roster size " + team.side)
		for player: PlayerState in team.players:
			_expect(player.body.venue_role == team.venue_role and player.body.venue_role == expected_role, label + " player " + player.identity)


# {
#   責務: [_check_substitution: 両チームで交代し、入る選手が退場者の値に依らずチームの値になるかを照合します]
#   処理: [1: 各チームの先頭の選手の身体役割を目印にする; 2: 控えと交代する; 3: 入る選手の役割がチームの値と一致し、退場者は目印のままであることを照合する]
#   引数: [state: 試合状態; roles: [HOMEの役割, AWAYの役割]; label: 診断名]
#   戻り値: [void]
# }
func _check_substitution(state: MatchState, roles: Array, label: String) -> void:
	var teams: Array = [state.home, state.away]
	for index: int in teams.size():
		var team: TeamState = teams[index] as TeamState
		var expected_role: String = roles[index] as String
		var outgoing: PlayerState = team.players[0]
		outgoing.body.venue_role = SENTINEL
		var reserve: Dictionary = team.bench[0] as Dictionary
		var done: bool = SubstitutionSystem.execute_substitution(state, team, outgoing, reserve, ObservedMatchRandom.new("3"))
		_expect(done, label + " substitution " + team.side)
		var incoming: PlayerState = team.players[0]
		_expect(incoming != outgoing, label + " incoming differs " + team.side)
		_expect(incoming.body.venue_role == team.venue_role and incoming.body.venue_role == expected_role, label + " incoming role " + team.side)
		_expect(incoming.body.venue_role != SENTINEL, label + " incoming ignores outgoing " + team.side)
		_expect(outgoing.body.venue_role == SENTINEL, label + " outgoing unchanged " + team.side)
