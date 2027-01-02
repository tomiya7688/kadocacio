# {
#   責務: [test_team_cohesion: 連携・戦術理解（組の値・チームの値・役割とゾーンと戦術の慣れ・週の低下・保存・試合の入力の係数・出場の分数）を固定の入力で検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _rules: 配布版の連携の係数; _service: 連携の計算; CAMPAIGN_ID・CAMPAIGN_SEED: 試験のキャンペーン; CLUB_ID: 試験のクラブ; SQUAD_ROLES: 先発11人の役割; DIGEST_STEPS: 試合入力の比較の刻み数]
#   補足: [参照fixtureを使わず、配布版の係数とチームを読みます。試合の計算は刻み数を抑えて行います]
# }
extends SceneTree

const CAMPAIGN_ID: String = "camp_cohesion"
const CAMPAIGN_SEED: int = 770011
const CLUB_ID: String = "club_a"
const OTHER_TEAM: String = "club_b"
const TACTIC: String = "BALANCE"
const SQUAD_ROLES: Array[String] = ["GK", "DF", "DF", "DF", "DF", "MF", "MF", "MF", "MF", "FW", "FW"]
const FULL_SECONDS: float = 5400.0
const DIGEST_STEPS: int = 1500
const DIGEST_EVERY: int = 50
const DT: float = 0.05
const DECISION_STEPS: int = 6000

var _assertions: int = 0
var _failures: int = 0
var _rules: CohesionRules = null
var _service: CohesionService = null


# {
#   責務: [_initialize: 試験を次のフレームで実行します]
#   処理: [1: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void: 試験の実行を予約します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 係数と各検査を順に実行し、完了の印と終了コードを出します]
#   処理: [1: 配布版の係数を読む（失敗なら検査を止める）; 2: 各検査を順に行う; 3: 完了の印を出して終了する]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	var loaded: Dictionary = CohesionRules.load_from_path(CohesionRules.DEFAULT_PATH)
	_expect(loaded["ok"] as bool, "配布版の連携の係数を読める: " + str(loaded["error"]))
	if loaded["ok"] as bool:
		_rules = loaded["rules"] as CohesionRules
		_service = CohesionService.new(_rules)
		_check_factor_curve()
		_check_judgement_apply()
		_check_substitution_judgement_ids()
		_check_pass_receiver_choice()
		_check_bench_and_tables()
		_check_review_fixes()
		_check_input_validation()
		_check_record_growth()
		_check_new_member_pair()
		_check_role_change()
		_check_cap_and_tactics()
		_check_order_independence()
		_check_weekly_decay()
		_check_save_round_trip()
		_check_old_save_defaults()
		_check_failure_keeps_state()
		_check_minutes_from_events()
		_check_fatigue_minutes()
		_check_match_input_changes()
		_check_real_match_minutes()
	print("KADOCALCIO_TEAM_COHESION_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_check_factor_curve: 連携の値から係数への対応（0で1−強さ、50で1、100で1+強さ）を確かめます]
#   処理: [1: 0・50・100・範囲外の値の係数を求める; 2: 期待の値と比べる]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_factor_curve() -> void:
	var strength: float = _rules.strength("pass_receive")
	_expect(is_equal_approx(CohesionService.factor(0.0, strength), 1.0 - strength), "連携0の係数は1−強さ")
	_expect(CohesionService.factor(50.0, strength) == 1.0, "連携50の係数は厳密に1.0")
	_expect(is_equal_approx(CohesionService.factor(100.0, strength), 1.0 + strength), "連携100の係数は1+強さ")
	_expect(is_equal_approx(CohesionService.factor(250.0, strength), 1.0 + strength), "範囲外の連携は100として扱う")
	_expect(_rules.strength("pass_receive") == 0.08 and _rules.strength("support_move") == 0.1 and _rules.strength("defensive_cover") == 0.1,
		"判断の強さは±8%・±10%・±10%")
	var limits: Dictionary = JudgementMultipliers.LIMITS
	_expect(is_equal_approx(limits["pass_receive"] as float, _rules.strength("pass_receive")), "試合側の幅と連携の係数の強さが一致する（パス）")
	_expect(is_equal_approx(limits["support_move"] as float, _rules.strength("support_move")), "試合側の幅と連携の係数の強さが一致する（サポート）")
	_expect(is_equal_approx(limits["defensive_cover"] as float, _rules.strength("defensive_cover")), "試合側の幅と連携の係数の強さが一致する（守備）")


# {
#   責務: [_check_judgement_apply: 係数を判断の評価へ掛ける規則を確かめます（係数1.0は同じ値、正は掛け、負は割る）]
#   処理: [1: 係数1.0で正・負の評価が同じ値; 2: 係数1.1で正は大きく、負は0へ近づく（良く評価される）]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_judgement_apply() -> void:
	_expect(JudgementMultipliers.apply(0.37, 1.0) == 0.37 and JudgementMultipliers.apply(-0.81, 1.0) == -0.81, "係数1.0は評価を変えない")
	_expect(is_equal_approx(JudgementMultipliers.apply(2.0, 1.1), 2.2), "正の評価は係数を掛ける")
	_expect(JudgementMultipliers.apply(-2.0, 1.1) > -2.0 and is_equal_approx(JudgementMultipliers.apply(-2.0, 1.1), -2.0 / 1.1), "負の評価は係数で割り、係数が大きいほど良くなる")


# {
#   責務: [_check_substitution_judgement_ids: 同じ試合で控えの三人を前から順に入れても、それぞれ自分の選手IDを判断の表の鍵として持つことを確かめます]
#   処理: [1: 先発11人と控え3人の入力を作り、判断の係数を付ける; 2: 控えの先頭を三回入れ替える; 3: 入った選手の選手IDが控えの並びの順（sub_a・sub_b・sub_c）と一致することを見る]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_substitution_judgement_ids() -> void:
	var starters: Array = []
	var starter_ids: Array = []
	for index: int in 11:
		starters.append(_sub_record(index + 1, 11 if index == 0 else 5))
		starter_ids.append("start_%02d" % index)
	var bench: Array = []
	var bench_ids: Array = ["sub_a", "sub_b", "sub_c"]
	for index: int in bench_ids.size():
		bench.append(_sub_record(12 + index, 0))
	var choice: Dictionary = {"short": "SUB", "tactic": "BALANCE", "tactical_discipline": 0.5, "starters": starters, "bench": bench,
		"player_ids": {"starters": starter_ids, "bench": bench_ids}, "judgement_multipliers": {"support_move": {starter_ids[0]: 1.0}}}
	var away: Dictionary = choice.duplicate(true)
	away.erase("player_ids")
	away.erase("judgement_multipliers")
	var state: MatchState = MatchState.new()
	state.home = TeamState.new(choice, "HOME", 1, ObservedMatchRandom.new("7001"))
	state.away = TeamState.new(away, "AWAY", -1, ObservedMatchRandom.new("7002"))
	var rng: ObservedMatchRandom = ObservedMatchRandom.new("7003")
	for index: int in bench_ids.size():
		var outgoing: PlayerState = state.home.players[index + 1] as PlayerState
		var seat: int = state.home.players.find(outgoing)
		var done: bool = SubstitutionSystem.execute_substitution(state, state.home, outgoing, state.home.bench[0] as Dictionary, rng)
		_expect(done, "控えの%d人目を入れられる" % (index + 1))
		var incoming: PlayerState = state.home.players[seat] as PlayerState
		var bound: String = str(incoming.get_meta(JudgementTable.PLAYER_META_KEY, ""))
		var expected: String = str(bench_ids[index])
		_expect(bound == expected, "交代%d人目の選手は自分の選手IDを持つ（期待 %s、実際 %s）" % [index + 1, expected, bound])


# {
#   責務: [_sub_record: 交代の検査用に一人分の選手レコードを作ります]
#   処理: [1: 背番号と配置Yから名前と配置を入れる; 2: 配置Yが0なら控えとして扱う]
#   引数: [number: 背番号; position_y: 配置Y]
#   戻り値: [Dictionary: TeamPayloadDecoder.decode_recordの入力]
# }
func _sub_record(number: int, position_y: int) -> Dictionary:
	var raw: Dictionary = {"Name": "SUB-%02d" % number, "JerseyNumber": number, "PositionX": (number % 7) * 3 + 1, "PositionY": position_y}
	var slot: Array = ["SUB", 0.0, 0.0]
	if position_y == 11:
		slot = ["GK", 0.055, 0.5]
	elif position_y > 0:
		slot = ["DF", 0.5, 0.5]
	return {"name": "SUB-%02d" % number, "number": number, "slot": slot, "raw": raw}


# {
#   責務: [_check_input_validation: 試合の入力の係数の読込（幅・未知の名前・数でない値・形・選手IDの並び）を確かめます]
#   処理: [1: 正しい入力は表になる; 2: 幅の外・未知の名前・NaN・形の違いは失敗する; 3: 選手IDの並びが無い・数が合わない入力は失敗する]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_input_validation() -> void:
	var ids: Array = _squad_ids(CLUB_ID)
	var read_good: Dictionary = JudgementMultipliers.read(_choice_with({"pass_receive": {ids[0]: {ids[1]: 1.08}}, "support_move": {ids[0]: 0.9}, "defensive_cover": {ids[2]: 1.05}}))
	_expect(read_good["ok"] as bool and read_good["table"] != null, "幅の中の係数は読める")
	if read_good["table"] != null:
		var table: JudgementTable = read_good["table"] as JudgementTable
		_expect(is_equal_approx(((table.pass_pairs[ids[0]] as Dictionary)[ids[1]]) as float, 1.08), "パスの組の係数を表へ入れる")
	_expect(not _ok({"pass_receive": {ids[0]: {ids[1]: 1.09}}}), "パスは±8%の外を拒否する")
	_expect(not _ok({"support_move": {ids[0]: 0.89}}), "サポートは±10%の外を拒否する")
	_expect(not _ok({"defensive_cover": {ids[0]: 1.11}}), "カバーは±10%の外を拒否する")
	_expect(not _ok({"unknown": {ids[0]: 1.0}}), "未知の名前を拒否する")
	_expect(not _ok({"support_move": {ids[0]: "1.0"}}), "数でない値を拒否する")
	_expect(not _ok({"support_move": 1.0}), "名前の中身が辞書でないものを拒否する")
	_expect(not _ok({"pass_receive": {ids[0]: 1.0}}), "パスの値は受け手の辞書でなければ拒否する")
	_expect(not _ok({"pass_receive": {ids[0]: {ids[1]: NAN}}}), "NaNを拒否する")
	var no_ids: Dictionary = _choice_with({"support_move": {ids[0]: 1.0}})
	no_ids.erase("player_ids")
	_expect(not (JudgementMultipliers.read(no_ids)["ok"] as bool), "係数があるのに選手IDの並びが無ければ拒否する")
	var short_bench: Dictionary = _choice_with({"support_move": {ids[0]: 1.0}})
	(short_bench["player_ids"] as Dictionary)["bench"] = ["bench_a"]
	_expect(not (JudgementMultipliers.read(short_bench)["ok"] as bool), "控えの選手IDの数が合わなければ拒否する")
	var none: Dictionary = JudgementMultipliers.read({"starters": [], "bench": []})
	_expect(none["ok"] as bool and none["table"] == null, "項目が無ければ表は作らず成功する")


# {
#   責務: [_check_record_growth: 同じ11人が10試合続けて出ると、組の値とチームの値が上がることを確かめます]
#   処理: [1: 既存の11人を登録して初期値を作る; 2: 10試合分の出場を記録する; 3: チームと組の値が初期値より上がり、100を超えないことを見る]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_record_growth() -> void:
	var club: TeamCohesionState = TeamCohesionState.default_state(CLUB_ID, _rules)
	var fams: Dictionary = _established_fams(_squad_ids(CLUB_ID))
	var first_team: float = club.team_value
	var pair_before: float = _service.pair_value(club, fams, _squad_id(CLUB_ID, 0), _squad_id(CLUB_ID, 1))
	for _match: int in 10:
		_service.record_match(club, fams, _squad_appearances(CLUB_ID, 0.0), TACTIC)
	_expect(club.team_value > first_team, "同じ11人の10試合でチームの値が上がる")
	var pair_after: float = _service.pair_value(club, fams, _squad_id(CLUB_ID, 0), _squad_id(CLUB_ID, 1))
	_expect(is_equal_approx(pair_before, _rules.number("pair_value")) and pair_after > pair_before, "同時に出た組の値が上がる（初期値10から）")
	_expect(is_equal_approx(pair_after, 50.0), "全試合を90分出場の組は pair_gain×10 だけ上がる（10+40）")
	_expect(club.weeks_since_match == 0 and (fams[_squad_id(CLUB_ID, 0)] as PlayerTacticalFamiliarity).weeks_since_played == 0, "出場の週数は0になる")
	_expect(club.tactic_values.has(TACTIC) and (club.tactic_values[TACTIC] as float) > _rules.number("tactic_value"), "使った戦術の慣れが上がる")


# {
#   責務: [_check_new_member_pair: 新加入の組の値が0で、既存同士の組は初期値10になることを確かめます]
#   処理: [1: 既存の二人の組と、既存と新加入の組の値を比べる; 2: 新加入の役割・ゾーンの初期値を確かめる]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_new_member_pair() -> void:
	var club: TeamCohesionState = TeamCohesionState.default_state(CLUB_ID, _rules)
	var fams: Dictionary = _established_fams(["old_a", "old_b"])
	fams["newbie"] = PlayerTacticalFamiliarity.default_record("newbie", false)
	_expect(_service.pair_value(club, fams, "old_a", "old_b") == 10.0, "既存同士の組の初期値は10")
	_expect(_service.pair_value(club, fams, "old_a", "newbie") == 0.0, "新加入を含む組の初期値は0")
	var newcomer: PlayerTacticalFamiliarity = fams["newbie"] as PlayerTacticalFamiliarity
	_expect(newcomer.role_value("DF", _rules) == _rules.number("new_member_role_value"), "新加入の役割の初期値は10")
	_expect((fams["old_a"] as PlayerTacticalFamiliarity).role_value("DF", _rules) == _rules.number("role_value"), "既存の役割の初期値は20")


# {
#   責務: [_check_role_change: 役割が変わった時に、旧い役割の値を新しい役割に使わないことを確かめます]
#   処理: [1: 選手をDFとして出場させる; 2: その後FWの値を読むと初期値のままであることを見る; 3: DFの値は上がっている]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_role_change() -> void:
	var club: TeamCohesionState = TeamCohesionState.default_state(CLUB_ID, _rules)
	var fams: Dictionary = _established_fams(["shifter"])
	_service.record_match(club, fams, [_appearance("shifter", "DF", 0.0, FULL_SECONDS)], TACTIC)
	var record: PlayerTacticalFamiliarity = fams["shifter"] as PlayerTacticalFamiliarity
	_expect(record.role_value("DF", _rules) > _rules.number("role_value"), "DFで出た分だけDFの値が上がる")
	_expect(record.role_value("FW", _rules) == _rules.number("role_value"), "FWの値は旧いDFの値を使わず初期値のまま")


# {
#   責務: [_check_cap_and_tactics: 値が100を超えないことと、戦術を変えても他の戦術の値が消えないことを確かめます]
#   処理: [1: 同じ11人を長く出場させる; 2: 組・チーム・役割の値が100以下; 3: 別の戦術で出場しても前の戦術の値が残る]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_cap_and_tactics() -> void:
	var club: TeamCohesionState = TeamCohesionState.default_state(CLUB_ID, _rules)
	var fams: Dictionary = _established_fams(_squad_ids(CLUB_ID))
	for _match: int in 60:
		_service.record_match(club, fams, _squad_appearances(CLUB_ID, 0.0), TACTIC)
	_expect(club.team_value <= 100.0 and club.team_value > 90.0, "チームの値は上がり続けても100を超えない")
	var capped: bool = true
	for key: Variant in club.pair_values.keys():
		capped = capped and (club.pair_values[key] as float) <= 100.0
	_expect(capped, "組の値は100を超えない")
	var tactic_before: float = club.tactic_values[TACTIC] as float
	_service.record_match(club, fams, _squad_appearances(CLUB_ID, 0.0), "ATTACK")
	_expect((club.tactic_values[TACTIC] as float) == tactic_before and club.tactic_values.has("ATTACK"), "戦術を変えても他の戦術の慣れは消えない")


# {
#   責務: [_check_order_independence: 出場の一覧の順を変えても、同じ結果になることを確かめます]
#   処理: [1: 同じ出場を順を変えて二回記録する; 2: 保存の辞書が同じになることを見る]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_order_independence() -> void:
	var rows: Array = _squad_appearances(CLUB_ID, 0.0)
	var reversed_rows: Array = rows.duplicate()
	reversed_rows.reverse()
	var first: Dictionary = _recorded_snapshot(rows)
	var second: Dictionary = _recorded_snapshot(reversed_rows)
	_expect(first == second, "出場の一覧の順を変えても結果は同じ")


# {
#   責務: [_check_weekly_decay: 低下がadvance_weekの中で一週に一回だけ、四週以上出ていない組とクラブを下げることを確かめます]
#   処理: [1: 登録した状態で試合を一回記録して保存する; 2: 三週進めても低下しないことを見る; 3: 四週目の一回で低下し、一回の進行で週の数が一つだけ進むことを見る]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_weekly_decay() -> void:
	var campaign: CampaignService = CampaignService.new(null, {&"cohesion_decay": CohesionWeekPhase.new(_rules)})
	var state: CampaignState = _campaign_with_squad(campaign)
	var club: TeamCohesionState = TeamCohesionState.read(state.club_state, CLUB_ID, _rules)["state"] as TeamCohesionState
	club.team_value = 60.0
	club.pair_values[TeamCohesionState.pair_key(_squad_id(CLUB_ID, 0), _squad_id(CLUB_ID, 1))] = 40.0
	state.club_state = club.write_to(state.club_state)
	for _week: int in 3:
		_expect(campaign.advance_week(state).ok, "週の進行は成功する")
	var after_three: TeamCohesionState = TeamCohesionState.read(state.club_state, CLUB_ID, _rules)["state"] as TeamCohesionState
	_expect(after_three.team_value == 60.0 and after_three.weeks_since_match == 3, "三週目までは低下しない（週の数は進む）")
	_expect(campaign.advance_week(state).ok, "四週目の進行は成功する")
	var after_four: TeamCohesionState = TeamCohesionState.read(state.club_state, CLUB_ID, _rules)["state"] as TeamCohesionState
	var expected: float = TeamCohesionState.quantize(60.0 * (1.0 - _rules.number("weekly_rate")))
	_expect(after_four.team_value == expected and after_four.weeks_since_match == 4, "四週目に一回だけ低下する")
	var key: String = TeamCohesionState.pair_key(_squad_id(CLUB_ID, 0), _squad_id(CLUB_ID, 1))
	_expect((after_four.pair_values[key] as float) == TeamCohesionState.quantize(40.0 * (1.0 - _rules.number("weekly_rate"))), "四週以上出ていない組も一回だけ低下する")


# {
#   責務: [_check_save_round_trip: 保存して読み直した後も、連携の値と判断の係数が同じになることを確かめます]
#   処理: [1: 記録した状態を保存の辞書にしてJSONへ往復させる; 2: 読み直した状態の係数と値を元と比べる]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_save_round_trip() -> void:
	var campaign: CampaignService = CampaignService.new(null)
	var state: CampaignState = _campaign_with_squad(campaign)
	var club: TeamCohesionState = TeamCohesionState.default_state(CLUB_ID, _rules)
	var fams: Dictionary = _established_fams(_squad_ids(CLUB_ID))
	for _match: int in 3:
		_service.record_match(club, fams, _squad_appearances(CLUB_ID, 0.0), TACTIC)
	state.club_state = club.write_to(state.club_state)
	for player_id: String in fams.keys():
		(fams[player_id] as PlayerTacticalFamiliarity).write(state.player_campaign_states[player_id] as Dictionary)
	var before: Dictionary = _judgement_of(state)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(CampaignSaveCodec.encode(state)))
	var decoded: Dictionary = CampaignSaveCodec.decode(saved)
	_expect(decoded["ok"] as bool, "保存の辞書を読み直せる: " + str(decoded["error"]))
	if decoded["ok"] as bool:
		var loaded: CampaignState = decoded["state"] as CampaignState
		_expect(_judgement_of(loaded) == before, "保存の前後で判断の係数と連携の値が同じ")
		_expect(CampaignSaveCodec.encode(loaded) == CampaignSaveCodec.encode(state), "保存の内容も読み直しても同じ")


# {
#   責務: [_check_old_save_defaults: 連携の項目が無い古い保存を、初期値で読めることを確かめます]
#   処理: [1: club_stateを空、選手の慣れを無くした保存を作る; 2: 読み直して初期値（チームの値20）になることを見る; 3: 読み直しを二回しても同じ値]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_old_save_defaults() -> void:
	var campaign: CampaignService = CampaignService.new(null)
	var state: CampaignState = _campaign_with_squad(campaign)
	state.club_state = null
	for player_id: String in state.player_campaign_states.keys():
		(state.player_campaign_states[player_id] as Dictionary).erase(PlayerTacticalFamiliarity.KEY)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(CampaignSaveCodec.encode(state)))
	var first: CampaignState = CampaignSaveCodec.decode(saved)["state"] as CampaignState
	var second: CampaignState = CampaignSaveCodec.decode(saved)["state"] as CampaignState
	var club: TeamCohesionState = TeamCohesionState.read(first.club_state, CLUB_ID, _rules)["state"] as TeamCohesionState
	_expect(club.team_value == _rules.number("team_value") and club.pair_values.is_empty(), "古い保存はチームの値が初期値で読まれる")
	_expect(_judgement_of(first) == _judgement_of(second), "古い保存は読み直しても同じ係数")


# {
#   責務: [_check_failure_keeps_state: 保存の値が壊れていて週の進行が拒否される時、状態が一切変わらないことを確かめます]
#   処理: [1: 登録選手の慣れを壊す; 2: 週の進行を行い失敗を見る; 3: 保存の内容が前と同じ]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_failure_keeps_state() -> void:
	var campaign: CampaignService = CampaignService.new(null, {&"cohesion_decay": CohesionWeekPhase.new(_rules)})
	var state: CampaignState = _campaign_with_squad(campaign)
	state.player_campaign_states[_squad_id(CLUB_ID, 0)] = "壊れた項目"
	var before: Dictionary = CampaignSaveCodec.encode(state)
	var result: CampaignAdvanceResult = campaign.advance_week(state)
	_expect(not result.ok, "壊れた慣れがあれば週の進行は拒否される")
	_expect(CampaignSaveCodec.encode(state) == before and state.week_index == 0, "拒否された後も状態は一切変わらない")


# {
#   責務: [_check_minutes_from_events: 試合の出場の記録から、クラブの連携と戦術の慣れを一度だけ反映し、並びを変えても同じ結果になることを確かめます]
#   処理: [1: 出場の区間つきの出来事を作る; 2: 反映の結果の連携の値が上がる; 3: 出来事の順を変えても同じ状態になる]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_minutes_from_events() -> void:
	var service: CohesionMatchService = CohesionMatchService.new(_rules)
	var events: Array[Dictionary] = _events_for(CLUB_ID)
	var reversed_events: Array[Dictionary] = events.duplicate()
	reversed_events.reverse()
	var first: CampaignState = _campaign_with_squad(CampaignService.new(null))
	var second: CampaignState = _campaign_with_squad(CampaignService.new(null))
	_expect(service.apply_match(first, events) == OK and service.apply_match(second, reversed_events) == OK, "出場の記録から反映できる")
	var club: TeamCohesionState = TeamCohesionState.read(first.club_state, CLUB_ID, _rules)["state"] as TeamCohesionState
	# 初回は直近の並びが無いので連携の上がりは0です。同じ先発で二回目を反映すると上がります。
	_expect(club.team_value == _rules.number("team_value") and club.tactic_values.has(TACTIC), "初回は戦術の慣れだけが記録され、連携は上がらない")
	_expect(service.apply_match(first, events) == OK and service.apply_match(second, reversed_events) == OK, "二回目の出場を反映できる")
	var club_again: TeamCohesionState = TeamCohesionState.read(first.club_state, CLUB_ID, _rules)["state"] as TeamCohesionState
	_expect(club_again.team_value > _rules.number("team_value"), "同じ先発が続くと連携が上がる")
	_expect(CampaignSaveCodec.encode(first) == CampaignSaveCodec.encode(second), "出来事の順を変えても保存の内容は同じ")
	var other: Array[Dictionary] = []
	for event: Dictionary in events:
		var row: Dictionary = event.duplicate(true)
		row["team_id"] = OTHER_TEAM
		other.append(row)
	var untouched: CampaignState = _campaign_with_squad(CampaignService.new(null))
	var before_other: Dictionary = CampaignSaveCodec.encode(untouched)
	_expect(service.apply_match(untouched, other) == OK and CampaignSaveCodec.encode(untouched) == before_other, "相手クラブの出場は反映しない")


# {
#   責務: [_check_fatigue_minutes: 分数が取れる時は、90分出場の疲労が30分出場より大きいことを確かめます]
#   処理: [1: 係数を読み、分数の疲労の式を比べる; 2: 稼働の反映で分数を入れた選手の直近の分数が保存される]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_fatigue_minutes() -> void:
	var loaded: Dictionary = FatigueRules.load_from_path(FatigueRules.DEFAULT_PATH)
	_expect(loaded["ok"] as bool, "配布版の疲労の係数を読める")
	if not (loaded["ok"] as bool):
		return
	var fatigue: FatigueService = FatigueService.new(loaded["rules"] as FatigueRules)
	_expect(fatigue.match_gain_by_minutes(90.0, 1.0) > fatigue.match_gain_by_minutes(30.0, 1.0), "90分出場の疲労は30分より大きい")
	var campaign: CampaignState = CampaignService.new(null).create_campaign(CAMPAIGN_ID, CAMPAIGN_SEED, 1, CLUB_ID, "league_main")["state"] as CampaignState
	campaign.player_campaign_states["full"] = {}
	campaign.player_campaign_states["half"] = {}
	var availability: AvailabilityMatchService = AvailabilityMatchService.new(loaded["rules"] as FatigueRules)
	var full_events: Array[Dictionary] = [{"event_type": "stamina", "team_id": CLUB_ID, "player_id": "full", "metadata": {"distance": 0.0, "stamina_ratio": 1.0, "minutes": 90.0}}]
	var half_events: Array[Dictionary] = [{"event_type": "stamina", "team_id": CLUB_ID, "player_id": "half", "metadata": {"distance": 0.0, "stamina_ratio": 1.0, "minutes": 30.0}}]
	_expect(availability.apply_match(campaign, "league_main", full_events) == OK and availability.apply_match(campaign, "league_main", half_events) == OK, "分数の記録を稼働へ反映できる")
	var full_fatigue: float = (PlayerAvailabilityState.read(campaign.player_campaign_states["full"])["state"] as PlayerAvailabilityState).fatigue
	var half_fatigue: float = (PlayerAvailabilityState.read(campaign.player_campaign_states["half"])["state"] as PlayerAvailabilityState).fatigue
	_expect(full_fatigue > half_fatigue and half_fatigue > 0.0, "稼働の反映でも90分出場が30分出場より疲れる")
	var full_state: PlayerAvailabilityState = PlayerAvailabilityState.read(campaign.player_campaign_states["full"])["state"] as PlayerAvailabilityState
	var saved: Dictionary = full_state.to_dictionary()
	_expect(is_equal_approx(saved["last_match_minutes"] as float, 90.0), "直近の出場の分数が保存される")


# {
#   責務: [_check_match_input_changes: 試合の入力に係数を渡さない時と空の係数の時は同じ結果で、係数を渡すと結果が変わることを、同じ種で確かめます]
#   処理: [1: 配布版のチームの先頭二つを、選手IDつきにする; 2: 係数なしと空の係数の試合は同じ; 3: 係数を渡した試合は違い、同じ入力は同じ結果になる; 4: 幅の外は試合の開始で拒否する]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_match_input_changes() -> void:
	var teams: Array = AiEvaluatorTeams.team_choices()
	_expect(teams.size() >= 2, "試合の検査に使うチームが2つ以上ある")
	if teams.size() < 2:
		return
	var home: Dictionary = _with_ids(teams[0] as Dictionary)
	var away: Dictionary = (teams[1] as Dictionary).duplicate(true)
	var ids: Array = home["player_ids"]["starters"] as Array
	var plain: String = _digest(home, away)
	var empty_home: Dictionary = home.duplicate(true)
	empty_home["judgement_multipliers"] = {}
	_expect(_digest(empty_home, away) == plain, "係数の項目が空の入力は係数なしと同じ結果")
	var boosted_home: Dictionary = home.duplicate(true)
	boosted_home["judgement_multipliers"] = _uniform(ids, 1.08, 1.1, 1.1)
	var damped_home: Dictionary = home.duplicate(true)
	damped_home["judgement_multipliers"] = _uniform(ids, 0.92, 0.9, 0.9)
	var boosted: String = _digest(boosted_home, away)
	var damped: String = _digest(damped_home, away)
	_expect(boosted != plain and damped != plain and boosted != damped, "係数を渡すと判断が変わる（同じ種で再現する）")
	_expect(_digest(boosted_home, away) == boosted, "同じ入力なら同じ結果になる（再現する）")
	var bad: Dictionary = home.duplicate(true)
	bad["judgement_multipliers"] = {"support_move": {ids[0]: 1.5}}
	var payload: Dictionary = AiEvaluatorJob._payload(bad, away, "20260101")
	_expect(not MatchKernel.from_input(payload).error.is_empty(), "幅の外の係数は試合の入力で拒否する")


# {
#   責務: [_check_real_match_minutes: 実際の試合の記録で、出場の分数が試合の時間の範囲に収まり、先発は試合の終わりまで出ていることを確かめます]
#   処理: [1: 記録を有効にして試合を刻み上限まで計算する; 2: 出場の記録（stamina）の入った時刻・出た時刻・分数を確かめる; 3: 先発で全体に出た選手が十一人以上あることを見る]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_real_match_minutes() -> void:
	var teams: Array = AiEvaluatorTeams.team_choices()
	if teams.size() < 2:
		return
	var result: Dictionary = LeagueMatchSimulator.play_match({"id": "cohesion_minutes"}, teams[0] as Dictionary, teams[1] as Dictionary, 1500, 1.0, Callable(), true)
	_expect(result.get("match_actions") is Array, "記録を有効にした試合は出来事の一覧を持つ")
	var game_time: float = float(result.get("game_time", 0.0) as float)
	var full_minutes: int = 0
	var within: bool = true
	for event: Variant in result.get("match_actions", []) as Array:
		if not event is Dictionary or str((event as Dictionary).get("event_type", "")) != "stamina":
			continue
		var data: Dictionary = (event as Dictionary)["metadata"] as Dictionary
		var minutes: float = float(data.get("minutes", -1.0) as float)
		within = within and minutes >= 0.0 and minutes <= game_time / 60.0 + 0.000001 and float(data.get("exit", 0.0) as float) >= float(data.get("entry", 0.0) as float)
		if is_equal_approx(minutes, game_time / 60.0) and float(data.get("entry", 1.0) as float) == 0.0:
			full_minutes += 1
	_expect(within, "出場の分数は0以上で、試合の時間の中に収まる")
	_expect(full_minutes >= 11, "先発で試合の終わりまで出た選手が十一人以上ある（分数が出場の区間から取れる）")


# {
#   責務: [_digest: 試合入力から一試合を刻み数だけ進め、ボールの観測の列の文字列（比較用）を返します]
#   処理: [1: 入力を作って試合核を始める; 2: 刻みごとに進め、一定の間隔でボールの観測を集める; 3: 列を文字列にする]
#   引数: [home: ホームのチームの辞書; away: アウェイのチームの辞書]
#   戻り値: [String: 観測の列（同じ入力なら同じ文字列）]
# }
func _digest(home: Dictionary, away: Dictionary) -> String:
	var payload: Dictionary = AiEvaluatorJob._payload(home, away, "20260101")
	var kernel: MatchKernel = MatchKernel.from_input(payload)
	if not kernel.error.is_empty() or not kernel.apply({"kind": "START"}):
		return "error:" + kernel.error
	if not MatchTickSchedule.register(kernel):
		return "error:schedule"
	var rows: Array = []
	for step: int in DIGEST_STEPS:
		if not kernel.apply({"kind": "STEP", "dt": DT}):
			break
		if step % DIGEST_EVERY == 0:
			rows.append(var_to_str(kernel.observe_ball()))
	return "\n".join(rows)


# {
#   責務: [_judgement_of: 保存された状態から、判断の係数の表と連携の値をまとめて返します（比較用）]
#   処理: [1: クラブの連携を読む; 2: 在籍の選手の慣れを読む; 3: 判断の表を作り、連携の値と一緒に辞書にする]
#   引数: [state: キャンペーンの状態]
#   戻り値: [Dictionary: team_value・judgement（判断の表）]
# }
func _judgement_of(state: CampaignState) -> Dictionary:
	var club: TeamCohesionState = TeamCohesionState.read(state.club_state, CLUB_ID, _rules)["state"] as TeamCohesionState
	var fams: Dictionary = {}
	for player_id: String in state.player_campaign_states.keys():
		fams[player_id] = PlayerTacticalFamiliarity.read(state.player_campaign_states[player_id], player_id)["record"]
	return {"team_value": club.team_value, "judgement": _service.judgement_input(club, fams, _roster(CLUB_ID), _squad_ids(CLUB_ID), TACTIC)}


# {
#   責務: [_recorded_snapshot: 出場の一覧を一回記録した後の保存の辞書を返します（順序の比較用）]
#   処理: [1: 既存の11人の慣れとクラブを作る; 2: 出場を記録する; 3: クラブと慣れを辞書にまとめる]
#   引数: [rows: 出場の一覧]
#   戻り値: [Dictionary: クラブの保存の辞書と選手ごとの慣れの辞書]
# }
func _recorded_snapshot(rows: Array) -> Dictionary:
	var club: TeamCohesionState = TeamCohesionState.default_state(CLUB_ID, _rules)
	var fams: Dictionary = _established_fams(_squad_ids(CLUB_ID))
	_service.record_match(club, fams, rows, TACTIC)
	var records: Dictionary = {}
	for player_id: String in fams.keys():
		records[player_id] = (fams[player_id] as PlayerTacticalFamiliarity).to_dictionary()
	return {"club": club.to_dictionary(), "players": records}


# {
#   責務: [_campaign_with_squad: 既存の11人を登録したキャンペーンの状態を作ります]
#   処理: [1: キャンペーンを作る; 2: クラブの連携を初期値にする; 3: 11人の慣れを既存の選手として登録する]
#   引数: [campaign: 週の進行サービス]
#   戻り値: [CampaignState: 試験用の状態]
# }
func _campaign_with_squad(campaign: CampaignService) -> CampaignState:
	var state: CampaignState = campaign.create_campaign(CAMPAIGN_ID, CAMPAIGN_SEED, 1, CLUB_ID, "league_main")["state"] as CampaignState
	state.club_state = TeamCohesionState.default_state(CLUB_ID, _rules).write_to(state.club_state)
	for player_id: String in _squad_ids(CLUB_ID):
		var entry: Dictionary = {}
		PlayerTacticalFamiliarity.default_record(player_id, true).write(entry)
		state.player_campaign_states[player_id] = entry
	return state


# {
#   責務: [_established_fams: 既存の選手の慣れの辞書を作ります]
#   処理: [1: 選手IDごとに既存の記録を作る]
#   引数: [ids: 選手IDの一覧]
#   戻り値: [Dictionary: 選手IDから慣れの記録]
# }
func _established_fams(ids: Array) -> Dictionary:
	var fams: Dictionary = {}
	for player_id: Variant in ids:
		fams[str(player_id)] = PlayerTacticalFamiliarity.default_record(str(player_id), true)
	return fams


# {
#   責務: [_squad_id: クラブの先発の選手IDを番号で返します]
#   処理: [1: クラブIDと番号から選手IDを作る]
#   引数: [club: クラブID; index: 0開始の番号]
#   戻り値: [String: 選手ID]
# }
func _squad_id(club: String, index: int) -> String:
	return "%s_p%02d" % [club, index]


# {
#   責務: [_squad_ids: クラブの先発11人の選手IDを返します]
#   処理: [1: 番号ごとに選手IDを作る]
#   引数: [club: クラブID]
#   戻り値: [Array: 選手IDの一覧]
# }
func _squad_ids(club: String) -> Array:
	var ids: Array = []
	for index: int in SQUAD_ROLES.size():
		ids.append(_squad_id(club, index))
	return ids


# {
#   責務: [_starters: 先発の一覧（選手IDと役割）を返します]
#   処理: [1: 番号ごとに役割を付ける]
#   引数: [club: クラブID]
#   戻り値: [Array: player_idとroleの辞書の一覧]
# }
func _starters(club: String) -> Array:
	var rows: Array = []
	for index: int in SQUAD_ROLES.size():
		rows.append({"player_id": _squad_id(club, index), "role": SQUAD_ROLES[index]})
	return rows


# {
#   責務: [_appearance: 一人の出場の区間（秒）を作ります]
#   処理: [1: 選手ID・役割・ゾーン・入った時刻・出た時刻を入れる]
#   引数: [player_id: 選手ID; role: 役割; entry: 入った時刻（秒）; exit: 出た時刻（秒）]
#   戻り値: [Dictionary: 出場の区間の辞書]
# }
func _appearance(player_id: String, role: String, entry: float, exit: float) -> Dictionary:
	return {"player_id": player_id, "role": role, "zone": "zone_near", "entry": entry, "exit": exit}


# {
#   責務: [_squad_appearances: 先発11人の90分の出場の一覧を作ります]
#   処理: [1: 番号ごとに区間を作る]
#   引数: [club: クラブID; entry: 入った時刻（秒）]
#   戻り値: [Array: 出場の区間の辞書の一覧]
# }
func _squad_appearances(club: String, entry: float) -> Array:
	var rows: Array = []
	for index: int in SQUAD_ROLES.size():
		rows.append(_appearance(_squad_id(club, index), SQUAD_ROLES[index], entry, FULL_SECONDS))
	return rows


# {
#   責務: [_events_for: 先発11人の出場の記録（stamina の出来事）を作ります]
#   処理: [1: 番号ごとに区間と役割を metadata へ入れる]
#   引数: [club: クラブID]
#   戻り値: [Array[Dictionary]: 出来事の辞書の一覧]
# }
func _events_for(club: String) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for index: int in SQUAD_ROLES.size():
		events.append({"event_type": "stamina", "team_id": club, "player_id": _squad_id(club, index), "match_time": FULL_SECONDS,
			"metadata": {"distance": 30000.0, "stamina_ratio": 0.6, "entry": 0.0, "exit": FULL_SECONDS, "minutes": 90.0,
				"role": SQUAD_ROLES[index], "zone": "zone_near", "tactic": TACTIC}})
	return events


# {
#   責務: [_expect: 条件を数え、満たされなければ理由を出します]
#   処理: [1: 検査の数を増やす; 2: 満たされなければ失敗の数を増やし、理由を出す]
#   引数: [condition: 満たすべき条件; message: 理由の文字列]
#   戻り値: [void: 検査の結果を数えます]
# }
func _expect(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		push_error("FAILED: " + message)
		print("FAILED: " + message)


# {
#   責務: [_check_pass_receiver_choice: 同じ局面で、連携の高い受け手が選ばれやすく、組を入れ替えると選ばれ方も入れ替わることを、同じ種の試合の多数の局面で数えます]
#   処理: [1: 係数なしの試合で、ボールを持つ味方の局面の受け手の回数を数え、よく選ばれる二人を選ぶ; 2: 同じ種で、係数なし・一人目を高くする表・二人目を高くする表の三つで同じ局面の受け手を数える; 3: 回数を比べる]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_pass_receiver_choice() -> void:
	var teams: Array = AiEvaluatorTeams.team_choices()
	if teams.size() < 2:
		return
	var home: Dictionary = _with_ids(teams[0] as Dictionary)
	var away: Dictionary = (teams[1] as Dictionary).duplicate(true)
	var ids: Array = home["player_ids"]["starters"] as Array
	var base: Dictionary = _sample_positions(home, away, ids, [])
	_expect((base["samples"] as int) > 0, "ボールを持つ味方の局面が十分にある")
	var plain_tally: Dictionary = (base["tally"] as Dictionary)["plain"] as Dictionary
	var ranked: Array = ids.duplicate()
	ranked.sort_custom(func(a: Variant, b: Variant) -> bool:
		var count_a: int = (plain_tally.get(str(a), 0) as int)
		var count_b: int = (plain_tally.get(str(b), 0) as int)
		return count_a > count_b if count_a != count_b else str(a) < str(b))
	var first: String = str(ranked[0])
	var second: String = str(ranked[1])
	var run: Dictionary = _sample_positions(home, away, ids, [first, second])
	var tally: Dictionary = run["tally"] as Dictionary
	var plain: Dictionary = tally["plain"] as Dictionary
	var under_first: Dictionary = tally[first] as Dictionary
	var under_second: Dictionary = tally[second] as Dictionary
	_expect(((under_first.get(first, 0)) as int) > ((plain.get(first, 0)) as int), "係数を付けた受け手は、付けない時より選ばれる")
	_expect(((under_first.get(first, 0)) as int) > ((under_first.get(second, 0)) as int), "同じ局面で連携の高い受け手が選ばれやすい")
	_expect(((under_second.get(second, 0)) as int) > ((under_first.get(second, 0)) as int), "組を入れ替えると、入れ替えた受け手が選ばれやすくなる")
	_expect(((under_first.get(first, 0)) as int) > ((under_second.get(first, 0)) as int), "組を入れ替えると、もとの受け手は選ばれにくくなる")


# {
#   責務: [_sample_positions: 同じ種の試合を進め、ボールを持つ味方の局面ごとに、係数なしと指定の選手を高くした表の三つ（等）で選ばれる受け手を数えます]
#   処理: [1: 係数なしの試合を始める; 2: 刻みごとに、ボールの持ち主が味方の時だけ、係数なし（plain）と指定の表ごとに受け手を選ばせて数える（表はチームのメタ情報に付け替える）; 3: 局面数と受け手の回数を返す]
#   引数: [home: 選手IDつきのチームの入力（係数は入れない）; away: 相手の入力; ids: 先発の選手ID; favourites: 連携を高くする選手IDの一覧（表は一人ずつ作る）]
#   戻り値: [Dictionary: samples（局面数）・tally（構成名から受け手の選手IDごとの回数。構成名は plain と各選手ID）]
# }
func _sample_positions(home: Dictionary, away: Dictionary, ids: Array, favourites: Array) -> Dictionary:
	var tally: Dictionary = {"plain": {}}
	var tables: Dictionary = {}
	for favourite: Variant in favourites:
		tables[str(favourite)] = _table_of(home, ids, str(favourite))
		tally[str(favourite)] = {}
	var kernel: MatchKernel = MatchKernel.from_input(AiEvaluatorJob._payload(home, away, "20260101"))
	if not kernel.error.is_empty() or not kernel.apply({"kind": "START"}) or not MatchTickSchedule.register(kernel):
		return {"samples": 0, "tally": tally}
	var state: MatchState = kernel._state
	var home_team: TeamState = state.home
	var samples: int = 0
	for step: int in DECISION_STEPS:
		if not kernel.apply({"kind": "STEP", "dt": DT}):
			break
		var owner: PlayerState = state.ball.owner
		if owner == null or not owner.identity.begins_with("HOME:"):
			continue
		samples += 1
		var configs: Array = ["plain"] + favourites.map(func(item: Variant) -> String: return str(item))
		for config: String in configs:
			home_team.remove_meta(JudgementTable.META_KEY)
			if config != "plain":
				home_team.set_meta(JudgementTable.META_KEY, tables[config])
			var chosen: Dictionary = PassDecisionSystem.choose_pass_target(state, owner, home_team.tactical_settings(owner)["pass_forward"] as float, kernel.rng)
			var target: PlayerState = chosen["target"] as PlayerState
			if target == null:
				continue
			var receiver: String = target.get_meta(JudgementTable.PLAYER_META_KEY, "") as String
			var counts: Dictionary = tally[config] as Dictionary
			counts[receiver] = ((counts.get(receiver, 0)) as int) + 1
	home_team.remove_meta(JudgementTable.META_KEY)
	return {"samples": samples, "tally": tally}


# {
#   責務: [_table_of: 一人の受け手の連携を高くした時の判断の表を、チームの入力の検査を通して作ります]
#   処理: [1: 先発の入力の複製に判断の係数を入れる; 2: 検査して表を取り出す]
#   引数: [home: 選手IDつきのチームの入力; ids: 先発の選手ID; favoured: 連携を高くする選手ID]
#   戻り値: [JudgementTable: 表（検査に失敗すれば null）]
# }
func _table_of(home: Dictionary, ids: Array, favoured: String) -> JudgementTable:
	var choice: Dictionary = home.duplicate(true)
	choice["judgement_multipliers"] = _builder_input(ids, favoured)
	return JudgementMultipliers.read(choice)["table"] as JudgementTable


# {
#   責務: [_check_bench_and_tables: 途中出場の選手にも係数の表が付き、表の入力の形（組・選手）を確かめます]
#   処理: [1: 控えの選手の表の鍵が、パスの組・サポート・カバーに入っていることを見る; 2: 係数の表が控えの選手に1.0以外を持つことを見る]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_bench_and_tables() -> void:
	var roster: Array = _roster(CLUB_ID)
	var starters: Array = _squad_ids(CLUB_ID)
	var bench_row: Dictionary = {"player_id": "club_a_bench0", "role": "FW", "zone": "zone_far"}
	roster.append(bench_row)
	var club: TeamCohesionState = TeamCohesionState.default_state(CLUB_ID, _rules)
	var table: Dictionary = _service.judgement_input(club, _established_fams(starters), roster, starters, TACTIC)
	var pass_row: Dictionary = table["pass_receive"] as Dictionary
	_expect(pass_row.has(starters[0]) and (pass_row[starters[0]] as Dictionary).has("club_a_bench0"), "途中出場の選手はパスの受け手の表に入る")
	_expect((table["support_move"] as Dictionary).has("club_a_bench0") and (table["defensive_cover"] as Dictionary).has("club_a_bench0"), "途中出場の選手はサポートとカバーの表に入る")
	_expect(not is_equal_approx((table["support_move"] as Dictionary)["club_a_bench0"] as float, 1.0), "途中出場の選手の係数は1.0以外になる（既定の慣れで効く）")


# {
#   責務: [_check_review_fixes: レビューで指摘された項目（既存の選手の扱い・係数データの幅・記録の上限・区切りを含むID・分数が0の記録）を確かめます]
#   処理: [1: 記録の無い古い保存は既存、開始後の登録は新加入; 2: 係数データの強さが幅を超えると読込で拒否する; 3: 上限を超えても出場・得点・カードは残る; 4: 「:」を含むIDでも組と係数を読み分ける; 5: 分数が0の出場は記録が古い形の時だけ距離で代用する]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_review_fixes() -> void:
	var old_entry: Dictionary = {}
	_expect((PlayerTacticalFamiliarity.read(old_entry, "old_p")["record"] as PlayerTacticalFamiliarity).role_value("GK", _rules) == _rules.number("role_value"), "記録の無い古い保存の選手は既存（役割の値は初期値）")
	var joined: Dictionary = {}
	PlayerTacticalFamiliarity.register(joined, "new_p", true)
	_expect((PlayerTacticalFamiliarity.read(joined, "new_p")["record"] as PlayerTacticalFamiliarity).role_value("GK", _rules) == _rules.number("new_member_role_value"), "開始後に入った選手は新加入（役割の値は新加入の初期値）")
	var existing: Dictionary = {}
	PlayerTacticalFamiliarity.register(existing, "start_p", false)
	PlayerTacticalFamiliarity.register(existing, "start_p", true)
	_expect(((existing["tactical_familiarity"] as Dictionary)["established"] as bool), "登録は既に記録がある選手を変えない")
	var payload: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CohesionRules.DEFAULT_PATH)) as Dictionary
	(payload["judgement"] as Dictionary)["pass_receive"] = {"strength": 0.2, "weights": {"pair": 0.5, "role": 0.25, "tactic": 0.25}}
	_expect(not (CohesionRules.from_payload(payload)["ok"] as bool), "係数データの強さが許容幅を超えれば読込で拒否する")
	var log: MatchActionLog = MatchActionLog.new()
	for index: int in MatchActionLog.MAX_EVENTS:
		log.append(MatchActionEvent.new(&"shot", 0.0, CLUB_ID, "p", "", {}))
	_expect(not log.append(MatchActionEvent.new(&"shot", 0.0, CLUB_ID, "p", "", {})), "上限を超えた通常の出来事は捨てる")
	_expect(log.append(MatchActionEvent.new(&"stamina", 0.0, CLUB_ID, "p", "", {"minutes": 90.0})), "上限を超えても出場の記録は残す")
	_expect(log.append(MatchActionEvent.new(&"goal", 0.0, CLUB_ID, "p", "", {})) and log.append(MatchActionEvent.new(&"card", 0.0, CLUB_ID, "p", "", {})), "上限を超えても得点とカードは残す")
	var colon_a: String = "p:1"
	var colon_b: String = "q:2"
	var key: String = TeamCohesionState.pair_key(colon_b, colon_a)
	_expect(TeamCohesionState.pair_key(colon_a, colon_b) == key and Array(TeamCohesionState.pair_ids(key)) == [colon_a, colon_b], "区切りの文字を含むIDでも組のキーを読み分ける")
	var colon_choice: Dictionary = _choice_with({"pass_receive": {colon_a: {colon_b: 1.05}}})
	colon_choice["player_ids"] = {"starters": [colon_a] + _squad_ids(CLUB_ID).slice(1), "bench": ["bench_a", "bench_b"]}
	var colon_read: Dictionary = JudgementMultipliers.read(colon_choice)
	_expect(colon_read["ok"] as bool and is_equal_approx(((colon_read["table"] as JudgementTable).pass_pairs[colon_a] as Dictionary)[colon_b] as float, 1.05), "区切りの文字を含むIDのパスの係数を読み分ける")
	var loaded: Dictionary = FatigueRules.load_from_path(FatigueRules.DEFAULT_PATH)
	if loaded["ok"] as bool:
		var campaign: CampaignState = CampaignService.new(null).create_campaign(CAMPAIGN_ID, CAMPAIGN_SEED, 1, CLUB_ID, "league_main")["state"] as CampaignState
		campaign.player_campaign_states["zero"] = {}
		campaign.player_campaign_states["old"] = {}
		var availability: AvailabilityMatchService = AvailabilityMatchService.new(loaded["rules"] as FatigueRules)
		var zero_events: Array[Dictionary] = [{"event_type": "stamina", "team_id": CLUB_ID, "player_id": "zero", "metadata": {"distance": 30000.0, "stamina_ratio": 1.0, "minutes": 0.0}}]
		var old_events: Array[Dictionary] = [{"event_type": "stamina", "team_id": CLUB_ID, "player_id": "old", "metadata": {"distance": 30000.0, "stamina_ratio": 1.0}}]
		_expect(availability.apply_match(campaign, "league_main", zero_events) == OK and availability.apply_match(campaign, "league_main", old_events) == OK, "分数が0の記録も古い形の記録も反映できる")
		var zero_state: PlayerAvailabilityState = PlayerAvailabilityState.read(campaign.player_campaign_states["zero"])["state"] as PlayerAvailabilityState
		var old_state: PlayerAvailabilityState = PlayerAvailabilityState.read(campaign.player_campaign_states["old"])["state"] as PlayerAvailabilityState
		_expect(zero_state.fatigue == 0.0, "分数が0の出場は距離で代用しない（疲れない）")
		_expect(old_state.fatigue > 0.0, "分数の項目が無い古い記録だけ距離で代用する")


# {
#   責務: [_ok: 判断の入力（係数の項目だけ）が正しく読めるかを返します（検査の短縮用）]
#   処理: [1: 共通の選手IDの並びを持つ入力を作る; 2: 読込の成否を返す]
#   引数: [judgement: judgement_multipliers の値]
#   戻り値: [bool: 読めれば真]
# }
func _ok(judgement: Dictionary) -> bool:
	return JudgementMultipliers.read(_choice_with(judgement))["ok"] as bool


# {
#   責務: [_choice_with: 係数の入力つきのチームの入力を作ります（検査用の選手IDの並びを持つ）]
#   処理: [1: 先発11人と控え2人の記録を作る; 2: 選手IDの並びと係数の項目を入れる]
#   引数: [judgement: judgement_multipliers の値]
#   戻り値: [Dictionary: チームの入力]
# }
func _choice_with(judgement: Dictionary) -> Dictionary:
	var starters: Array = []
	for index: int in SQUAD_ROLES.size():
		starters.append({})
	return {"starters": starters, "bench": [{}, {}], "player_ids": {"starters": _squad_ids(CLUB_ID), "bench": ["bench_a", "bench_b"]},
		"judgement_multipliers": judgement}


# {
#   責務: [_with_ids: 配布版のチームに、選手IDの並び（記録の ID 項目）を付けます]
#   処理: [1: 先発の記録から ID（無ければ背番号）を取る; 2: 控えも同じく取り、player_ids に入れる]
#   引数: [team: 配布版のチームの入力]
#   戻り値: [Dictionary: 選手IDつきのチームの入力（複製）]
# }
func _with_ids(team: Dictionary) -> Dictionary:
	var copy: Dictionary = team.duplicate(true)
	var starter_ids: Array = []
	for record: Variant in copy["starters"] as Array:
		starter_ids.append(_record_id(record as Dictionary))
	var bench_ids: Array = []
	for record: Variant in copy.get("bench", []) as Array:
		bench_ids.append(_record_id(record as Dictionary))
	copy["player_ids"] = {"starters": starter_ids, "bench": bench_ids}
	return copy


# {
#   責務: [_record_id: 選手の記録から試合の選手IDを取ります（試合の記録と同じ規則: ID・選手ID・背番号の順）]
#   処理: [1: raw の ID と 選手ID を順に見て、空でない最初の値を使う; 2: 無ければ背番号]
#   引数: [record: 選手の記録]
#   戻り値: [String: 選手ID]
# }
func _record_id(record: Dictionary) -> String:
	var raw: Dictionary = record.get("raw", {}) as Dictionary
	for key: String in ["ID", "選手ID"]:
		var value: Variant = raw.get(key, null)
		if value != null and str(value) != "":
			return str(value)
	return str(record.get("number", 0))


# {
#   責務: [_uniform: 全てのパス・サポート・カバーに同じ係数を入れた入力を作ります]
#   処理: [1: 先発の全員から全員へのパスの係数を入れる; 2: サポートとカバーを選手ごとに入れる]
#   引数: [ids: 先発の選手ID; pass_factor: パスの係数; support: サポートの係数; cover: カバーの係数]
#   戻り値: [Dictionary: judgement_multipliers の値]
# }
func _uniform(ids: Array, pass_factor: float, support: float, cover: float) -> Dictionary:
	var pass_table: Dictionary = {}
	var support_table: Dictionary = {}
	var cover_table: Dictionary = {}
	for passer: Variant in ids:
		var row: Dictionary = {}
		for receiver: Variant in ids:
			if receiver != passer:
				row[str(receiver)] = pass_factor
		pass_table[str(passer)] = row
		support_table[str(passer)] = support
		cover_table[str(passer)] = cover
	return {"pass_receive": pass_table, "support_move": support_table, "defensive_cover": cover_table}


# {
#   責務: [_builder_input: 一人の受け手だけ連携を高くした時の判断の表を、連携のサービスで作ります]
#   処理: [1: 既定の連携のクラブを作る; 2: 受け手以外との組の値を90にする; 3: 連携のサービスで判断の表を作る]
#   引数: [ids: 先発の選手ID; favoured: 連携を高くする選手ID]
#   戻り値: [Dictionary: judgement_multipliers の値]
# }
func _builder_input(ids: Array, favoured: String) -> Dictionary:
	var club: TeamCohesionState = TeamCohesionState.default_state(CLUB_ID, _rules)
	for player_id: Variant in ids:
		if str(player_id) != favoured:
			club.pair_values[TeamCohesionState.pair_key(str(player_id), favoured)] = 90.0
	return _service.judgement_input(club, _established_fams(ids), _roster_of(ids), ids, TACTIC)




# {
#   責務: [_roster: クラブの先発の役割つき在籍の一覧を作ります]
#   処理: [1: 番号ごとに役割とゾーンを付ける]
#   引数: [club: クラブID]
#   戻り値: [Array: player_id・role・zoneの辞書の一覧]
# }
func _roster(club: String) -> Array:
	return _roster_of(_squad_ids(club))


# {
#   責務: [_roster_of: 選手IDの並びから役割つき在籍の一覧を作ります]
#   処理: [1: 番号ごとに役割（SQUAD_ROLES）とゾーンを付ける]
#   引数: [ids: 選手IDの並び]
#   戻り値: [Array: player_id・role・zoneの辞書の一覧]
# }
func _roster_of(ids: Array) -> Array:
	var rows: Array = []
	for index: int in ids.size():
		rows.append({"player_id": str(ids[index]), "role": SQUAD_ROLES[index % SQUAD_ROLES.size()], "zone": "zone_near"})
	return rows
