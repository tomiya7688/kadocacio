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
	_expect(JudgementMultipliers.factor_of({}, "pass_receive") == 1.0, "入力に項目が無ければ係数は1.0")


# {
#   責務: [_check_input_validation: 試合の入力の係数の読込（幅・未知の名前・数でない値・辞書でない）を確かめます]
#   処理: [1: 正しい値は成功する; 2: 幅の外・未知の名前・NaN・辞書でないものは失敗する; 3: 無い名前は1.0で埋める]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_input_validation() -> void:
	_expect((JudgementMultipliers.read({"judgement_multipliers": {"pass_receive": 1.08, "support_move": 0.9}})["ok"] as bool), "幅の中の係数は読める")
	_expect(not (JudgementMultipliers.read({"judgement_multipliers": {"pass_receive": 1.09}})["ok"] as bool), "パスの係数は±8%の外を拒否する")
	_expect(not (JudgementMultipliers.read({"judgement_multipliers": {"support_move": 0.89}})["ok"] as bool), "サポートの係数は±10%の外を拒否する")
	_expect(not (JudgementMultipliers.read({"judgement_multipliers": {"unknown": 1.0}})["ok"] as bool), "未知の名前を拒否する")
	_expect(not (JudgementMultipliers.read({"judgement_multipliers": {"defensive_cover": "1.0"}})["ok"] as bool), "数でない値を拒否する")
	_expect(not (JudgementMultipliers.read({"judgement_multipliers": 1.0})["ok"] as bool), "辞書でない項目を拒否する")
	var partial: Dictionary = JudgementMultipliers.read({"judgement_multipliers": {"defensive_cover": 1.05}})["values"] as Dictionary
	_expect((partial["pass_receive"] as float) == 1.0 and (partial["defensive_cover"] as float) == 1.05, "無い名前は1.0で埋める")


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
#   責務: [_check_match_input_changes: 試合の入力に係数を渡さない時と1.0の時は同じ結果で、係数を渡すと結果が変わることを、同じ種で確かめます]
#   処理: [1: 配布版のチームの先頭二つを取る; 2: 係数なし・係数1.0・係数を渡した（幅の上限）の三つの試合を同じ刻み数で進める; 3: 係数なしと1.0は同じ、係数ありは違う]
#   引数: []
#   戻り値: [void: 検査の結果を数えます]
# }
func _check_match_input_changes() -> void:
	var teams: Array = AiEvaluatorTeams.team_choices()
	_expect(teams.size() >= 2, "試合の検査に使うチームが2つ以上ある")
	if teams.size() < 2:
		return
	var home: Dictionary = (teams[0] as Dictionary).duplicate(true)
	var away: Dictionary = (teams[1] as Dictionary).duplicate(true)
	var plain: String = _digest(home, away)
	var neutral_home: Dictionary = home.duplicate(true)
	neutral_home["judgement_multipliers"] = {"pass_receive": 1.0, "support_move": 1.0, "defensive_cover": 1.0}
	var neutral_away: Dictionary = away.duplicate(true)
	neutral_away["judgement_multipliers"] = {"pass_receive": 1.0, "support_move": 1.0, "defensive_cover": 1.0}
	_expect(_digest(neutral_home, neutral_away) == plain, "係数が1.0の入力は係数なしと同じ結果")
	var boosted_home: Dictionary = home.duplicate(true)
	boosted_home["judgement_multipliers"] = {"pass_receive": 1.08, "support_move": 1.1, "defensive_cover": 1.1}
	var damped_home: Dictionary = home.duplicate(true)
	damped_home["judgement_multipliers"] = {"pass_receive": 0.92, "support_move": 0.9, "defensive_cover": 0.9}
	var boosted: String = _digest(boosted_home, away)
	var damped: String = _digest(damped_home, away)
	_expect(boosted != plain and damped != plain and boosted != damped, "係数を渡すと判断が変わる（同じ種で再現する）")
	_expect(_digest(boosted_home, away) == boosted, "同じ入力なら同じ結果になる（再現する）")
	var bad: Dictionary = home.duplicate(true)
	bad["judgement_multipliers"] = {"pass_receive": 1.5}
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
#   責務: [_judgement_of: 保存された状態から、判断の係数と連携の値をまとめて返します（比較用）]
#   処理: [1: クラブの連携を読む; 2: 先発の係数を求める; 3: 連携の値と係数を辞書にする]
#   引数: [state: キャンペーンの状態]
#   戻り値: [Dictionary: team_value・judgement]
# }
func _judgement_of(state: CampaignState) -> Dictionary:
	var club: TeamCohesionState = TeamCohesionState.read(state.club_state, CLUB_ID, _rules)["state"] as TeamCohesionState
	var fams: Dictionary = {}
	for player_id: String in state.player_campaign_states.keys():
		fams[player_id] = PlayerTacticalFamiliarity.read(state.player_campaign_states[player_id], player_id)["record"]
	return {"team_value": club.team_value, "judgement": _service.judgement_multipliers(club, fams, _starters(CLUB_ID), TACTIC)}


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
