# {
#   責務: [test_match_tactics: 監督の戦術（窓・版・名簿の照合・係数の向き・保存と試合中の変更の分離・画面を使わない命令）を検査します]
#   フィールド: [_assertions: 検査条件の数; _failures: 満たされなかった条件の数; _kernel_tick_count: 試合を進めた刻み数]
#   補足: [参照fixtureを使わず、同梱の選手データから試合を作ります。試合の刻みは必要な分だけ進めます]
# }
extends SceneTree

const SEED_TEXT: String = "20260101"
const DT: float = 0.05
const HALF_STEPS_LIMIT: int = 7000
const FULL_STEPS_LIMIT: int = 10800

var _assertions: int = 0
var _failures: int = 0


# {
#   責務: [_initialize: 試験を次のフレームで実行します]
#   処理: [1: _run を遅延呼び出しにする]
#   引数: []
#   戻り値: [void: 試験の実行を予約します]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 各検査を順に実行し、完了の印と終了コードを出します]
#   処理: [1: 係数の読込と検査を行う; 2: 窓・版・名簿・係数の向き・保存・画面を使わない命令を順に検査する; 3: 完了の印と終了コードを出す]
#   引数: []
#   戻り値: [void: プロセスを終了します]
# }
func _run() -> void:
	_check_rules()
	_check_input_validation()
	_check_window_and_revision()
	_check_roster_rules()
	_check_mentality_table()
	_check_width_spacing()
	_check_defensive_line()
	_check_pressing_table()
	_check_formation()
	_check_substitute_roles()
	_check_key_opponent_leaves()
	_check_tempo_interval()
	_check_press_fatigue()
	_check_service_split()
	_check_command_adapter()
	_check_standard_is_no_table()
	_check_substitution_formation()
	_check_key_markers()
	_check_attack_posture()
	_check_recorded_replay()
	_check_hold_half_time()
	_check_pre_match_checks()
	print("KADOCALCIO_MATCH_TACTICS_TESTS: %d assertions, %d failures" % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


# {
#   責務: [_expect: 一つの条件を記録します]
#   引数: [condition: 満たすべき条件; message: 失敗時の説明]
#   戻り値: [void]
#   副作用: [検査数と失敗数を書き換えます]
# }
func _expect(condition: Variant, message: String) -> void:
	_assertions += 1
	if not (condition as bool):
		_failures += 1
		push_error("TACTICS FAIL: " + message)


# {
#   責務: [_team: 名簿の形に合わせたチーム入力を作ります（番号順の先発と控えに選手IDを付けます）]
#   処理: [1: 同梱のチーム一覧から指定の番号を複製する; 2: 先発と控えの選手IDを player_ids として付ける]
#   引数: [index: チーム一覧の番号; tactics: 戦術の辞書（空なら付けない）]
#   戻り値: [Dictionary: チームの入力]
# }
func _team(index: int, tactics: Dictionary) -> Dictionary:
	var team: Dictionary = (AiEvaluatorTeams.team_choices()[index] as Dictionary).duplicate(true)
	var starter_ids: Array = []
	for record: Variant in team["starters"] as Array:
		starter_ids.append(_bench_id(record as Dictionary))
	var bench_ids: Array = []
	for record: Variant in team.get("bench", []) as Array:
		bench_ids.append(_bench_id(record as Dictionary))
	team["player_ids"] = {"starters": starter_ids, "bench": bench_ids}
	if not tactics.is_empty():
		team["tactics"] = tactics
	return team


# {
#   責務: [_bench_id: 選手の記録から選手IDを返します（ベンチの識別と同じ規則）]
#   引数: [record: 選手の記録]
#   戻り値: [String: 選手ID]
# }
func _bench_id(record: Dictionary) -> String:
	var raw: Dictionary = record.get("raw", {}) as Dictionary
	for key: String in ["ID", "選手ID"]:
		var value: Variant = raw.get(key, null)
		if value != null and str(value) != "":
			return str(value)
	return str(record.get("number", 0))


# {
#   責務: [_kernel: 戦術を付けた試合の核を作ります（開始はしません）]
#   処理: [1: 両チームの入力を作る; 2: 試合入力から核を作る]
#   引数: [home_tactics: ホームの戦術（空なら無し）; away_tactics: アウェイの戦術]
#   戻り値: [MatchKernel: 核（失敗時は error に理由）]
# }
func _kernel(home_tactics: Dictionary, away_tactics: Dictionary = {}, seed_text: String = SEED_TEXT) -> MatchKernel:
	var payload: Dictionary = AiEvaluatorJob._payload(_team(1, home_tactics), _team(2, away_tactics), seed_text)
	return MatchKernel.from_input(payload)


# {
#   責務: [_kernel_with_bench: 控えのあるホームの試合の核を作ります（控えは、もう一方のチームの先発三人です）]
#   処理: [1: ホームの入力を複製し控えを付ける; 2: 試合入力から核を作る]
#   引数: [home_tactics: ホームの戦術; seed_text: 試合の種]
#   戻り値: [MatchKernel: 核（失敗時は error に理由）]
# }
func _kernel_with_bench(home_tactics: Dictionary, seed_text: String = SEED_TEXT) -> MatchKernel:
	var home_team: Dictionary = _team(1, home_tactics)
	var bench_records: Array = (_team(2, {})["starters"] as Array).slice(0, 3)
	home_team["bench"] = bench_records
	(home_team["player_ids"] as Dictionary)["bench"] = bench_records.map(func(record: Variant) -> String: return _bench_id(record as Dictionary))
	return MatchKernel.from_input(AiEvaluatorJob._payload(home_team, _team(2, {}), seed_text))


# {
#   責務: [_start: 核を開始し、刻みの登録をします]
#   引数: [kernel: 試合の核]
#   戻り値: [bool: 開始できたか]
# }
func _start(kernel: MatchKernel) -> bool:
	if not kernel.apply({"kind": "START"}):
		return false
	return MatchTickSchedule.register(kernel)


# {
#   責務: [_int: 値を整数にします（試験の戻り値の読み取り用）]
#   引数: [value: 値]
#   戻り値: [int: 整数]
# }
func _int(value: Variant) -> int:
	return int(value as float)


# {
#   責務: [_request: 命令の要求の辞書を作ります]
#   引数: [side: home・away; command: 命令; revision: 期待する版; fields: 変える項目]
#   戻り値: [Dictionary: 要求]
# }
func _request(side: String, command: String, revision: int, fields: Dictionary) -> Dictionary:
	return {"team_side": side, "command": command, "expected_revision": revision, "fields": fields}


# {
#   責務: [_check_rules: 係数の配布版が読め、幅の外の値を拒否することを検査します]
#   処理: [1: 配布版を読む; 2: 幅を超える値を入れた係数の検査が失敗することを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_rules() -> void:
	var loaded: Dictionary = TacticsCoefficients.load_rules()
	_expect(loaded["ok"] as bool, "配布版の戦術の係数を読める: " + str(loaded["error"]))
	var rules: Dictionary = (loaded["rules"] as Dictionary).duplicate(true)
	(rules["mentality"] as Dictionary)["shot_per_level"] = 0.5
	_expect(TacticsCoefficients.validate(rules) != "", "係数の幅を超える値を拒否する")
	rules = (loaded["rules"] as Dictionary).duplicate(true)
	rules["levels"] = {"min": -3, "max": 3}
	_expect(TacticsCoefficients.validate(rules) != "", "水準が-2..2でなければ拒否する")
	_expect(TacticsCoefficients.formation_names().has("4-4-2"), "既存の陣形名（4-4-2）を読める")


# {
#   責務: [_check_input_validation: 試合の入力の戦術の形（名前・範囲・陣形・役割・マーク）を検査します]
#   処理: [1: 未知の名前と範囲外を拒否する; 2: 陣形の不明と役割の不明を拒否する; 3: 正しい入力は受理する]
#   引数: []
#   戻り値: [void]
# }
func _check_input_validation() -> void:
	_expect(MatchTacticsTable.read({"tactics": {"attack_mentality": 3}})["ok"] == false, "水準が3は拒否する")
	_expect(MatchTacticsTable.read({"tactics": {"unknown": 1}})["ok"] == false, "未知の名前は拒否する")
	_expect(MatchTacticsTable.read({"tactics": {"formation_id": "9-9-9"}})["ok"] == false, "既存にない陣形は拒否する")
	_expect(MatchTacticsTable.read({"tactics": {"marking_mode": "zone"}})["ok"] == false, "マークの仕方の不明は拒否する")
	_expect(MatchTacticsTable.read({"tactics": {"role_overrides": {"p1": "GK2"}}})["ok"] == false, "役割の不明は拒否する")
	_expect((MatchTacticsTable.read({"tactics": {"attack_mentality": 2}})["ok"] as bool), "正しい入力は受理する")
	var bad: Dictionary = AiEvaluatorJob._payload(_team(1, {"tactics_bad": 1}), _team(2, {}), SEED_TEXT)
	_expect(MatchInputRecord.read(bad).is_valid() == false, "試合の入力は未知の戦術の項目を拒否する")
	var good: Dictionary = AiEvaluatorJob._payload(_team(1, {"attack_mentality": 2}), _team(2, {}), SEED_TEXT)
	_expect(MatchInputRecord.read(good).is_valid(), "試合の入力は正しい戦術を受理する")


# {
#   責務: [_check_window_and_revision: 窓（試合前・前半終了・交代の停止・試合中・終了）と版（古い更新）の扱いを検査します]
#   処理: [1: 試合前の変更は受理される; 2: 古い版は拒否され何も変わらない; 3: 試合の開始後の試合中は拒否される; 4: 前半終了の案内の間は受理される; 5: 交代の停止の間は限定項目だけ受理される]
#   引数: []
#   戻り値: [void]
# }
func _check_window_and_revision() -> void:
	var kernel: MatchKernel = _kernel({})
	_expect(kernel.error.is_empty(), "試合の核を作れる: " + kernel.error)
	var first: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"attack_mentality": 1}))
	_expect(first["accepted"] as bool and first["effective_phase"] == "PRE_MATCH" and _int(first["new_revision"]) == 1, "試合前の変更は受理される（版1）")
	var stale: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"attack_mentality": 2}))
	_expect(not (stale["accepted"] as bool) and _int(stale["new_revision"]) == 1, "古い版は拒否され版は変わらない")
	var state: MatchState = kernel._state
	_expect(_int(state.home.get_meta(MatchTacticsTable.REVISION_KEY, -1)) == 1, "拒否の後も版は1のまま")
	_expect((state.home.get_meta(MatchTacticsTable.PAYLOAD_KEY) as Dictionary)["attack_mentality"] == 1, "拒否の後も戦術は変わらない")
	_expect(_start(kernel), "試合を開始できる")
	var playing: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 1, {"attack_mentality": 2}))
	_expect(not (playing["accepted"] as bool) and playing["effective_phase"] == "PLAYING", "プレー中（キックオフの案内の間を含む）は拒否する")
	var steps: int = 0
	while not (state.clock.halftime_done and state.clock.banner == "HALF TIME") and steps < HALF_STEPS_LIMIT:
		kernel.apply({"kind": "STEP", "dt": DT})
		steps += 1
	_expect(state.clock.halftime_done, "前半終了の案内に届く")
	_expect(state.clock.banner_timer > 0.0, "前半終了の案内は残り時間を持つ")
	var half_ok: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 1, {"attack_mentality": 2, "defensive_line": 1}))
	_expect(half_ok["accepted"] as bool and half_ok["effective_phase"] == "HALF_TIME" and _int(half_ok["new_revision"]) == 2, "前半終了の案内の間は全項目を受理する（版2）")
	state.clock.banner_timer = 0.0
	var resumed: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 2, {"tempo": 1}))
	_expect(not (resumed["accepted"] as bool) and resumed["effective_phase"] == "PLAYING", "案内が終わって再開すると拒否する")
	# 交代の停止の間の窓を、再開待ちの状態と交代の記録で作って確かめます。
	state.clock.banner = ""
	state.clock.banner_timer = 0.0
	# ファウル（フリーキック）による停止では、交代があっても窓は開きません。
	state.restart = {"type": "FREE_KICK"}
	state.home.set_meta(MatchTacticsTable.SUBSTITUTION_KEY, true)
	var foul_stop: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 2, {"pressing": 1}))
	_expect(not (foul_stop["accepted"] as bool) and foul_stop["effective_phase"] == "PLAYING", "フリーキックの停止では交代があっても拒否する")
	# 場外（コーナーキック）の停止で交代が成立した時だけ窓が開き、強度（プレス）を受理します。
	state.restart = {"type": "CORNER_KICK"}
	var sub_ok: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 2, {"pressing": 1}))
	_expect(sub_ok["accepted"] as bool and sub_ok["effective_phase"] == "STOPPAGE_SUBSTITUTION", "交代の停止の間は強度（プレス）を受理する")
	var sub_bad: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 3, {"width": 1}))
	_expect(not (sub_bad["accepted"] as bool), "交代の停止の間は横幅を拒否する")
	var sub_mark: Dictionary = kernel.apply_tactics(_request("home", "SET_MARK_TARGET", 3, {"marking_mode": "close"}))
	_expect(not (sub_mark["accepted"] as bool), "交代の停止の間はマークを拒否する")
	state.restart = {}
	state.home.remove_meta(MatchTacticsTable.SUBSTITUTION_KEY)
	var finished: String = state.clock.state
	state.clock.state = "FULLTIME"
	var ended: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 3, {"tempo": 1}))
	_expect(not (ended["accepted"] as bool) and ended["effective_phase"] == "MATCH_ENDED", "試合の終了後は拒否する")
	state.clock.state = finished


# {
#   責務: [_check_roster_rules: 重点の相手・役割の名簿の照合を検査します]
#   処理: [1: 相手の名簿に無い選手のマークを拒否する; 2: 相手の名簿の選手は受理する; 3: 控えへの役割は拒否する; 4: 先発の役割の変更は受理する]
#   引数: []
#   戻り値: [void]
# }
func _check_roster_rules() -> void:
	var kernel: MatchKernel = _kernel({})
	var state: MatchState = kernel._state
	var away_ids: Array = state.away.roster_ids()
	var home_starter: String = str((_team(1, {})["player_ids"] as Dictionary)["starters"][1])
	var bad: Dictionary = kernel.apply_tactics(_request("home", "SET_MARK_TARGET", 0, {"key_opponent_player_id": "not-in-roster", "marking_mode": "close"}))
	_expect(not (bad["accepted"] as bool), "相手の名簿に無い選手のマークを拒否する")
	var good: Dictionary = kernel.apply_tactics(_request("home", "SET_MARK_TARGET", 0, {"key_opponent_player_id": str(away_ids[0]), "marking_mode": "close"}))
	_expect(good["accepted"] as bool, "相手の名簿の選手のマークを受理する")
	var unknown_role: Dictionary = kernel.apply_tactics(_request("home", "SET_ROLE", 1, {"role_overrides": {home_starter: "ST"}}))
	_expect(not (unknown_role["accepted"] as bool), "既存にない役割は拒否する")
	var not_on_pitch: Dictionary = kernel.apply_tactics(_request("home", "SET_ROLE", 1, {"role_overrides": {"missing-id": "FW"}}))
	_expect(not (not_on_pitch["accepted"] as bool), "名簿に無い選手の役割は拒否する")
	var role: Dictionary = kernel.apply_tactics(_request("home", "SET_ROLE", 1, {"role_overrides": {home_starter: "FW"}}))
	_expect(role["accepted"] as bool and _int(role["new_revision"]) == 2, "先発の役割の変更は受理する（版2）")


# {
#   責務: [_check_mentality_table: 攻撃の姿勢の係数が -2/+2 で、シュートの効用とリスクの係数が逆向きに動くことを検査します]
#   処理: [1: -2 と +2 の表を作る; 2: シュートの係数は +2 が大きく、リスクの係数は +2 が小さい; 3: 係数が標準の時は表が無い]
#   引数: []
#   戻り値: [void]
# }
func _check_mentality_table() -> void:
	var plus: Dictionary = MatchTacticsTable.build(_payload_of({"attack_mentality": 2}), {})
	var minus: Dictionary = MatchTacticsTable.build(_payload_of({"attack_mentality": -2}), {})
	var plus_table: MatchTacticsTable = plus["table"] as MatchTacticsTable
	var minus_table: MatchTacticsTable = minus["table"] as MatchTacticsTable
	_expect(plus_table.shot_factor > 1.0 and minus_table.shot_factor < 1.0, "攻撃の姿勢 +2 はシュートの係数を上げ、-2 は下げる")
	_expect(plus_table.risk_factor < 1.0 and minus_table.risk_factor > 1.0, "攻撃の姿勢 +2 はパスとドリブルの危険の係数を下げ、-2 は上げる")
	_expect(is_equal_approx(plus_table.shot_factor - 1.0, 1.0 - minus_table.shot_factor), "係数の変化は向きの正負で対称（既定の幅）")
	_expect((MatchTacticsTable.build(_payload_of({}), {})["table"] as MatchTacticsTable) == null, "標準の戦術では表を作らない")


# {
#   責務: [_check_width_spacing: 横幅の -2/+2 で、陣形の平均の横の間隔が広がり・狭まることを検査します]
#   処理: [1: 横幅 -2 と +2 のチームで開始の陣形位置を求める; 2: 外の選手の中心からの平均の距離を比べる]
#   引数: []
#   戻り値: [void]
# }
func _check_width_spacing() -> void:
	var narrow: float = _average_spacing({"width": -2})
	var wide: float = _average_spacing({"width": 2})
	_expect(wide > narrow, "横幅 +2 は平均の横の間隔が広い（narrow=%.2f wide=%.2f）" % [narrow, wide])


# {
#   責務: [_average_spacing: 指定の戦術の試合を開始して、ホームの外の選手の中心線からの平均の距離を返します]
#   引数: [tactics: ホームの戦術]
#   戻り値: [float: 平均の距離]
# }
func _average_spacing(tactics: Dictionary) -> float:
	var kernel: MatchKernel = _kernel(tactics)
	_start(kernel)
	var state: MatchState = kernel._state
	var field: Array = MatchProtocol.values()["kernel"]["field"] as Array
	var center: float = (field[1] as float) + (field[3] as float) / 2.0
	var total: float = 0.0
	var count: int = 0
	for player: PlayerState in state.home.players:
		if PassDecisionSystem.is_keeper(player):
			continue
		var point: SimulationCoordinate = PositioningSystem.shape_position(state, player, false)
		total += absf(point.y - center)
		count += 1
	return total / maxf(1.0, float(count))


# {
#   責務: [_check_defensive_line: 守備ラインの -2/+2 で、守備の選手の平均の位置が前後に動くことを検査します]
#   処理: [1: 守備ラインごとに開始の陣形位置を求める; 2: 守備の選手の攻撃方向の平均の進行度を比べる]
#   引数: []
#   戻り値: [void]
# }
func _check_defensive_line() -> void:
	var low: float = _average_defender_progress({"defensive_line": -2})
	var high: float = _average_defender_progress({"defensive_line": 2})
	_expect(high > low, "守備ライン +2 は守備の平均が前へ動く（low=%.4f high=%.4f）" % [low, high])


# {
#   責務: [_average_defender_progress: 指定の戦術の試合で、ホームの守備の選手の平均の進行度を返します]
#   引数: [tactics: ホームの戦術]
#   戻り値: [float: 平均の進行度（0..1）]
# }
func _average_defender_progress(tactics: Dictionary) -> float:
	var kernel: MatchKernel = _kernel(tactics)
	_start(kernel)
	var state: MatchState = kernel._state
	var total: float = 0.0
	var count: int = 0
	for player: PlayerState in state.home.players:
		if player.definition.slot[0] != "DF":
			continue
		var point: SimulationCoordinate = PositioningSystem.shape_position(state, player, false)
		total += PassDecisionSystem.team_progress(state.home.direction, point.x)
		count += 1
	return total / maxf(1.0, float(count))


# {
#   責務: [_check_pressing_table: プレスの係数（効用と疲労）の向きを検査します]
#   処理: [1: プレス +2 は効用の加算が正で、疲労の掛け率が1より大きい; 2: 選手へ同じ掛け率が付く]
#   引数: []
#   戻り値: [void]
# }
func _check_pressing_table() -> void:
	var table: MatchTacticsTable = (MatchTacticsTable.build(_payload_of({"pressing": 2}), {})["table"] as MatchTacticsTable)
	_expect(table.press_bonus > 0.0 and table.drain_factor > 1.0, "プレス +2 は効用を上げ、疲労を増やす")
	var kernel: MatchKernel = _kernel({"pressing": 2})
	_start(kernel)
	var player: PlayerState = kernel._state.home.players[1]
	_expect(is_equal_approx(player.get_meta(MatchTacticsTable.PLAYER_DRAIN_KEY, 1.0) as float, table.drain_factor), "選手にプレスの疲労の掛け率が付く")


# {
#   責務: [_count_rows: 配置（position_y）が範囲に入る選手定義の人数を数えます]
#   引数: [definitions: PlayerDefinition の並び; low: 下限; high: 上限]
#   戻り値: [int: 人数]
# }
func _count_rows(definitions: Array, low: int, high: int) -> int:
	var count: int = 0
	for value: Variant in definitions:
		var definition: PlayerDefinition = value as PlayerDefinition
		if definition.position_y >= low and definition.position_y <= high:
			count += 1
	return count


# {
#   責務: [_template_rows: 既存の陣形の雛形で、配置（y）が範囲に入るマスの数を返します]
#   引数: [formation: 陣形名; low: 下限; high: 上限]
#   戻り値: [int: マスの数]
# }
func _template_rows(formation: String, low: int, high: int) -> int:
	var count: int = 0
	for cell: Variant in (TeamEditorContract.values()["formation_templates"][formation] as Array):
		if int((cell as Array)[1] as float) >= low and int((cell as Array)[1] as float) <= high:
			count += 1
	return count


# {
#   責務: [_check_formation: 陣形（formation_id）が試合前と前半終了の案内の間に先発の並びを変え、不正な陣形と交代の停止では変えないことを検査します]
#   処理: [1: 不正な陣形を拒否し配置を変えない; 2: 試合前に3-5-2へ変え、DFの人数が雛形と一致することを確かめる; 3: 開始後も選手へ反映される; 4: 前半終了の案内の間に5-4-1へ変え、交代の停止では陣形を拒否する]
#   引数: []
#   戻り値: [void]
#   副作用: [試合の核を進めます（検査用の試合）]
# }
func _check_formation() -> void:
	var kernel: MatchKernel = _kernel({})
	var home: TeamState = kernel._state.home
	var before: int = _count_rows(home.definitions, 8, 10)
	var bad: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"formation_id": "9-9-9"}))
	_expect(not (bad["accepted"] as bool) and _count_rows(home.definitions, 8, 10) == before, "既存にない陣形は拒否し、配置は変えない")
	var changed: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"formation_id": "3-5-2"}))
	_expect(changed["accepted"] as bool, "試合前に陣形を変えられる: " + str(changed))
	_expect(_count_rows(home.definitions, 8, 10) == _template_rows("3-5-2", 8, 10), "試合前に3-5-2のDFの人数（3）へ変わる")
	_expect(_count_rows(home.definitions, 11, 11) == 1, "GKは一人のまま")
	_expect(_start(kernel), "陣形を変えた後も試合を開始できる")
	var on_pitch: Array = []
	for player: PlayerState in home.players:
		on_pitch.append(player.definition)
	_expect(_count_rows(on_pitch, 8, 10) == _template_rows("3-5-2", 8, 10), "開始後の選手にも3-5-2の配置が反映される")
	var state: MatchState = kernel._state
	var steps: int = 0
	# 陣形を変えた試合は止まり（案内・交代）が増えるため、前半終了は全時間（10800刻み）の中で待ちます。
	while not (state.clock.halftime_done and state.clock.banner == "HALF TIME") and steps < FULL_STEPS_LIMIT:
		kernel.apply({"kind": "STEP", "dt": DT})
		steps += 1
	var half: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 1, {"formation_id": "5-4-1"}))
	_expect(half["accepted"] as bool and half["effective_phase"] == "HALF_TIME", "前半終了の案内の間に陣形を変えられる")
	var on_pitch_after: Array = []
	for player: PlayerState in home.players:
		on_pitch_after.append(player.definition)
	_expect(_count_rows(on_pitch_after, 8, 10) == _template_rows("5-4-1", 8, 10), "前半終了の後は選手の配置が5-4-1のDFの人数（5）へ変わる")
	state.clock.banner_timer = 0.0
	state.clock.banner = ""
	state.restart = {"type": "THROW_IN"}
	home.set_meta(MatchTacticsTable.SUBSTITUTION_KEY, true)
	var in_stoppage: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 2, {"formation_id": "4-4-2"}))
	_expect(not (in_stoppage["accepted"] as bool), "交代の停止の間は陣形を拒否する")
	state.restart = {}
	home.remove_meta(MatchTacticsTable.SUBSTITUTION_KEY)


# {
#   責務: [_check_substitute_roles: 退く選手の役割の加算が、入る選手へ引き継がれ、表を作り直しても残ることを検査します]
#   処理: [1: 先発のDFにFWの役割を指定する; 2: 開始後、退く選手の役割の加算を入る選手へ引き継ぐ; 3: 引き継ぎの後に表を作り直しても残る]
#   引数: []
#   戻り値: [void]
# }
func _check_substitute_roles() -> void:
	var kernel: MatchKernel = _kernel({})
	var home: TeamState = kernel._state.home
	var outgoing: PlayerState = null
	for player: PlayerState in home.players:
		if player.definition.position_y >= 8 and player.definition.position_y <= 10:
			outgoing = player
			break
	var outgoing_id: String = outgoing.get_meta(JudgementTable.PLAYER_META_KEY, "") as String
	var role: Dictionary = kernel.apply_tactics(_request("home", "SET_ROLE", 0, {"role_overrides": {outgoing_id: "FW"}}))
	_expect(role["accepted"] as bool, "先発のDFにFWの役割を指定できる")
	_start(kernel)
	var incoming: PlayerState = null
	for player: PlayerState in home.players:
		if player != outgoing and player.definition.position_y == outgoing.definition.position_y:
			incoming = player
			break
	var table: MatchTacticsTable = MatchTacticsTable.of(home)
	var shift: float = table.role_shifts[outgoing_id] as float
	_expect(shift > 0.0, "DFからFWへの役割の加算は正（%.3f）" % shift)
	var replacement: String = "incoming-test-id"
	incoming.set_meta(JudgementTable.PLAYER_META_KEY, replacement)
	MatchTacticsTable.inherit_role(home, outgoing, incoming)
	MatchTacticsTable.attach_player(incoming, MatchTacticsTable.of(home))
	_expect(is_equal_approx(incoming.get_meta(MatchTacticsTable.PLAYER_ROLE_KEY, 0.0) as float, shift), "入る選手は退く選手の役割の加算を引き継ぐ")
	# 標準の戦術へ戻す作り直しでも、引き継いだ役割は表に残ることを確かめます。
	MatchTacticsTable.attach(home, null, home.get_meta(MatchTacticsTable.PAYLOAD_KEY, {}) as Dictionary, 9)
	var after: MatchTacticsTable = MatchTacticsTable.of(home)
	_expect(after != null and is_equal_approx(after.role_shifts.get(replacement, 0.0) as float, shift), "表を作り直しても引き継いだ役割は残る")


# {
#   責務: [_check_key_opponent_leaves: 要注意選手が退場した時、マークの特別扱いが外れて通常の守備に戻ることを検査します]
#   処理: [1: 相手の先発を要注意選手に指定し、見つかることを確かめる; 2: 退場にすると見つからなくなる（null）]
#   引数: []
#   戻り値: [void]
# }
func _check_key_opponent_leaves() -> void:
	var kernel: MatchKernel = _kernel({})
	var away: TeamState = kernel._state.away
	var home: TeamState = kernel._state.home
	var key: PlayerState = away.players[0]
	var key_id: String = key.get_meta(JudgementTable.PLAYER_META_KEY, "") as String
	var marker: PlayerState = home.players[1]
	_expect(DefensiveActionSystem._key_opponent(kernel._state, marker, key_id) == key, "要注意選手が出場中なら見つかる")
	key.sent_off = true
	_expect(DefensiveActionSystem._key_opponent(kernel._state, marker, key_id) == null, "要注意選手が退場したら見つからず、通常の守備に戻る")


# {
#   責務: [_check_tempo_interval: テンポの係数が判断の間隔の掛け率を -2..+2 で単調に変え、判断の回数が平均で増減することを検査します]
#   処理: [1: 各水準の掛け率（1 - 水準 × 係数）を確かめる; 2: 二つの種で -2・0・+2 の判断の回数の平均を比べる]
#   引数: []
#   戻り値: [void]
# }
func _check_tempo_interval() -> void:
	var table_fast: MatchTacticsTable = MatchTacticsTable.build(_payload_of({"tempo": 2}), {})["table"] as MatchTacticsTable
	var table_slow: MatchTacticsTable = MatchTacticsTable.build(_payload_of({"tempo": -2}), {})["table"] as MatchTacticsTable
	_expect(table_fast.rethink_factor < 1.0 and table_slow.rethink_factor > 1.0, "テンポ +2 は判断の間隔を短くし、-2 は長くする")
	var totals: Dictionary = {-2: 0, 0: 0, 2: 0}
	for seed_text: String in ["20260101", "7"]:
		for level: int in [-2, 0, 2]:
			var home_input: Dictionary = _team(1, {"tempo": level} if level != 0 else {})
			var payload: Dictionary = AiEvaluatorJob._payload(home_input, _team(2, {}), seed_text)
			var kernel: MatchKernel = MatchKernel.from_input(payload)
			if not _start(kernel):
				_expect(false, "テンポの検査の試合を開始できる")
				return
			var last: Dictionary = {}
			for step: int in 1200:
				kernel.apply({"kind": "STEP", "dt": DT})
				for player: PlayerState in kernel._state.home.players:
					var timer: float = player.ai_rethink_timer
					if last.has(player.identity) and timer > (last[player.identity] as float) + 0.0001:
						totals[level] = (totals[level] as int) + 1
					last[player.identity] = timer
	print("KADOCALCIO_MATCH_TACTICS_DECISIONS: -2=%d 0=%d +2=%d (2 seeds, 1200 steps)" % [totals[-2], totals[0], totals[2]])
	_expect((totals[-2] as int) < (totals[0] as int) and (totals[0] as int) < (totals[2] as int), "テンポは判断の回数を増減させる（-2=%d, 0=%d, +2=%d）" % [totals[-2], totals[0], totals[2]])


# {
#   責務: [_check_press_fatigue: プレス +2 は、プレスの行動の一刻みあたりの疲労の減りを -2 より大きくすることを検査します]
#   処理: [1: 水準 -2 と +2 で同じ種の試合を進める; 2: プレスの行動の刻みごとに、前の刻みからの体力の減りを集める; 3: 一刻みあたりの減りを比べる]
#   引数: []
#   戻り値: [void]
# }
func _check_press_fatigue() -> void:
	var loss_per_press: Dictionary = {}
	for level: int in [-2, 2]:
		var home_input: Dictionary = _team(1, {"pressing": level})
		var kernel: MatchKernel = MatchKernel.from_input(AiEvaluatorJob._payload(home_input, _team(2, {}), SEED_TEXT))
		if not _start(kernel):
			_expect(false, "プレスの検査の試合を開始できる")
			return
		var state: MatchState = kernel._state
		var previous: Dictionary = {}
		var loss: float = 0.0
		var presses: int = 0
		for step: int in 1200:
			kernel.apply({"kind": "STEP", "dt": DT})
			for player: PlayerState in state.home.players:
				var before: float = previous.get(player.identity, player.stamina) as float
				if player.body.action_command == "PRESS":
					presses += 1
					loss += maxf(0.0, before - player.stamina)
				previous[player.identity] = player.stamina
		loss_per_press[level] = loss / maxf(1.0, float(presses))
	print("KADOCALCIO_MATCH_TACTICS_PRESS_LOSS: -2=%.5f +2=%.5f" % [loss_per_press[-2], loss_per_press[2]])
	_expect((loss_per_press[2] as float) > (loss_per_press[-2] as float), "プレス +2 は一刻みあたりの体力の減りを大きくする（-2=%.5f, +2=%.5f）" % [loss_per_press[-2], loss_per_press[2]])


# {
#   責務: [_check_service_split: 保存された基本の戦術と試合中の変更が分かれていることを検査します]
#   処理: [1: 基本を読み込み、試合を始め、受理された変更を記録する; 2: 有効な戦術は変更を含み、保存は基本だけを返す]
#   引数: []
#   戻り値: [void]
# }
func _check_service_split() -> void:
	var service: TacticsService = TacticsService.new()
	var loaded: Dictionary = service.load({"base": {"attack_mentality": 1}, "revision": 3})
	_expect(loaded["ok"] as bool, "保存された基本の戦術を読める")
	service.begin_match()
	var response: Dictionary = {"accepted": true, "changed": true, "new_revision": 4, "event_id": 7}
	service.record_response({"command": "SET_TACTICS", "fields": {"attack_mentality": 2}}, response)
	_expect((service.effective_payload()["attack_mentality"] as float) == 2.0, "有効な戦術は試合中の変更を含む")
	var saved: Dictionary = service.save()
	_expect((saved["base"] as Dictionary)["attack_mentality"] == 1 and _int(saved["revision"]) == 3, "保存は基本の戦術と版だけを返す")
	_expect(service.override().effective_from_event_id == 7, "記録に有効になった記録の番号を残す")
	var pre: Dictionary = service.apply_pre_match(_request("home", "SET_TACTICS", 2, {"width": 1}), {"own_ids": [], "opponent_ids": [], "starter_roles": {}})
	_expect(not (pre["accepted"] as bool), "古い版の試合前の変更は拒否する")
	pre = service.apply_pre_match(_request("home", "SET_TACTICS", 3, {"width": 1}), {"own_ids": [], "opponent_ids": [], "starter_roles": {}})
	_expect(pre["accepted"] as bool and _int(pre["new_revision"]) == 4, "試合前の変更は基本を変えて版を上げる")


# {
#   責務: [_check_command_adapter: 画面を使わない命令の辞書が、試合の窓口まで届くことを検査します]
#   処理: [1: 命令の辞書を要求に直す; 2: 未知の命令と未知の項目は拒否する; 3: 試合の窓口で受理される]
#   引数: []
#   戻り値: [void]
# }
func _check_command_adapter() -> void:
	var bad: Dictionary = TacticsCommandAdapter.to_request({"command": "SET_WAR", "team_side": "home", "expected_revision": 0, "tactics": {"width": 1}})
	_expect(not (bad["ok"] as bool), "未知の命令は拒否する")
	var wrong: Dictionary = TacticsCommandAdapter.to_request({"command": "SET_MARK_TARGET", "team_side": "home", "expected_revision": 0, "tactics": {"width": 1}})
	_expect(not (wrong["ok"] as bool), "命令で許されない項目は拒否する")
	var request: Dictionary = TacticsCommandAdapter.to_request({"command": "SET_TACTICS", "team_id": "home_team", "expected_revision": 0, "tactics": {"tempo": -1}}, {"home_team": "home"})
	_expect(request["ok"] as bool, "画面を使わない命令の辞書を要求へ直せる")
	var kernel: MatchKernel = _kernel({})
	var response: Dictionary = kernel.apply_tactics(request["request"] as Dictionary)
	_expect(response["accepted"] as bool and _int(response["new_revision"]) == 1, "要求は試合の窓口で受理される")


# {
#   責務: [_check_standard_is_no_table: 標準の値を渡した試合が、渡さない試合と同じく表を持たないことを検査します]
#   処理: [1: 標準の戦術のチームの表が無い; 2: 標準の辞書の検査は受理される]
#   引数: []
#   戻り値: [void]
# }
func _check_standard_is_no_table() -> void:
	var kernel: MatchKernel = _kernel({"attack_mentality": 0, "defensive_line": 0, "width": 0, "pressing": 0, "tempo": 0})
	_expect(kernel.error.is_empty(), "標準の値の試合を作れる")
	_start(kernel)
	_expect(MatchTacticsTable.of(kernel._state.home) == null, "標準の値の試合は表を持たない")


# {
#   責務: [_payload_of: 戦術の辞書を検査済みの辞書にします（表の作成の試験用）]
#   引数: [tactics: 戦術の辞書]
#   戻り値: [Dictionary: 既定値を埋めた戦術]
# }
func _payload_of(tactics: Dictionary) -> Dictionary:
	return MatchTacticsTable.normalize(tactics)["payload"] as Dictionary


# {
#   責務: [_check_substitution_formation: 交代のあと（退場も含む）に陣形を変えても、今ピッチにいる選手の配置・役割・記録のIDが正しいことを検査します]
#   処理: [1: ハーフタイムの窓で2人交代し、1人を退場にする; 2: 陣形を5-4-1へ変える; 3: 全席の配置・役割・IDを確かめる; 4: 退いた選手のIDへの役割の指定が拒否されることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_substitution_formation() -> void:
	var kernel: MatchKernel = _kernel_with_bench({})
	_expect(kernel.error.is_empty(), "控えのあるチームの試合の入力を作れる（%s）" % kernel.error)
	_start(kernel)
	var state: MatchState = kernel._state
	var home: TeamState = state.home
	var outgoing_ids: Array = []
	var seats: Array = [1, 2]
	for seat: int in seats:
		var outgoing: PlayerState = home.players[seat]
		outgoing_ids.append(outgoing.get_meta(JudgementTable.PLAYER_META_KEY, "") as String)
		SubstitutionSystem.execute_substitution(state, home, outgoing, home.bench[0] as Dictionary, kernel.rng)
	home.players[5].sent_off = true
	state.clock.halftime_done = true
	state.clock.banner = "HALF TIME"
	state.clock.banner_timer = 1.0
	var changed: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"formation_id": "5-4-1"}))
	state.clock.banner_timer = 0.0
	_expect(changed["accepted"] as bool, "交代と退場のあとでも、ハーフタイムに陣形を5-4-1へ変えられる（%s）" % str(changed["reason"]))
	var cells: Array = home.seat_cell_list()
	_expect(cells.size() == 11, "席の配置は11席ある")
	var defenders: int = 0
	var all_match: bool = true
	var roles_match: bool = true
	for seat: int in home.players.size():
		var player: PlayerState = home.players[seat]
		var cell: Vector2i = cells[seat] as Vector2i
		all_match = all_match and player.definition.position_x == cell.x and player.definition.position_y == cell.y
		roles_match = roles_match and (player.definition.slot[0] as String) == TeamPayloadDecoder.role(cell.y)
		defenders += 1 if cell.y >= 8 and cell.y <= 10 else 0
	_expect(all_match, "全席の配置は、席の配置（入った選手も退いた選手の席の配置）と一致する")
	_expect(roles_match, "全席の役割は、配置のYから決まる役割と一致する")
	_expect(defenders == 5, "5-4-1の守備は5人（実際 %d）" % defenders)
	var on_pitch: Array = home.on_pitch_ids()
	var outgoing_on_pitch: bool = false
	for outgoing_id: String in outgoing_ids:
		outgoing_on_pitch = outgoing_on_pitch or on_pitch.has(outgoing_id)
	_expect(not outgoing_on_pitch and on_pitch.size() == 11, "退いた選手はピッチの記録に残らず、ピッチの選手は11人（退場を含む）")
	var role_on_outgoing: Dictionary = kernel.apply_tactics(_request("home", "SET_ROLE", 1, {"role_overrides": {outgoing_ids[0]: "FW"}}))
	_expect(not (role_on_outgoing["accepted"] as bool), "交代で退いた選手のIDへの役割の指定は拒否する")
	var zone_ok: bool = true
	# 控えに残る選手は、使える名簿（live_roster_ids）に入ります。
	_expect(home.live_roster_ids().size() == 11 + home.bench.size(), "使える名簿は、ピッチの11人と控えの人数の合計")
	for player: PlayerState in home.players:
		zone_ok = zone_ok and player.zone_rank >= 0.0 and player.zone_rank <= 1.0
	_expect(zone_ok, "ゾーンの順番は0から1の範囲にある")


# {
#   責務: [_check_key_markers: 重点の相手に寄る味方が、近い順に人数分だけ選ばれることを検査します]
#   処理: [1: 相手の一人を重点として、寄る味方を2人選ぶ; 2: 選ばれた二人がGK以外で、残りより近いことを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_key_markers() -> void:
	var kernel: MatchKernel = _kernel({})
	_start(kernel)
	var state: MatchState = kernel._state
	var key: PlayerState = state.away.players[6]
	var markers: Array = DefensiveActionSystem.key_markers(state, key, 2)
	_expect(markers.size() == 2, "重点の相手に寄る味方は2人（実際 %d）" % markers.size())
	var farthest_marker: float = 0.0
	for marker: Variant in markers:
		farthest_marker = maxf(farthest_marker, _distance(marker as PlayerState, key))
	var closer_other: bool = false
	for mate: PlayerState in state.home.players:
		if not PassDecisionSystem.is_keeper(mate) and not markers.has(mate) and _distance(mate, key) < farthest_marker:
			closer_other = true
	_expect(not closer_other, "寄る味方は、他の味方より相手に近い")


# {
#   責務: [_check_attack_posture: 攻撃の姿勢の加算（中盤・前線の目標、+2の外側の押し上げ、上限の検査）を確かめます]
#   処理: [1: +2の表の加算と押し上げの人数を確かめる; 2: 保持中の中盤・前線の目標が標準より前へ動くことを確かめる; 3: 外側の守備の印が2人だけ付くことを確かめる; 4: 上限を超える係数を拒否することを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_attack_posture() -> void:
	var standard: MatchKernel = _kernel({})
	_start(standard)
	var attacking: MatchKernel = _kernel({"attack_mentality": 2})
	_start(attacking)
	var table: MatchTacticsTable = MatchTacticsTable.of(attacking._state.home)
	_expect(table != null and absf(table.attack_shift - 0.06) < 0.0001, "攻撃の姿勢+2で保持中の加算は0.06")
	_expect(table != null and absf(table.recover_shift - 0.03) < 0.0001, "攻撃の姿勢+2で相手の保持中の戻りは0.03前へ")
	_expect(table != null and table.outside_back_count == 2, "攻撃の姿勢+2だけ外側の守備を2人押し上げる")
	var retreat: MatchKernel = _kernel({"attack_mentality": -2})
	_start(retreat)
	var retreat_table: MatchTacticsTable = MatchTacticsTable.of(retreat._state.home)
	_expect(retreat_table != null and retreat_table.outside_back_count == 2 and absf(retreat_table.outside_push + 0.04) < 0.0001, "攻撃の姿勢-2は外側の守備を2人引き下げる（両方の局面）")
	var marked: int = 0
	for player: PlayerState in attacking._state.home.players:
		if player.has_meta(MatchTacticsTable.PLAYER_OUTSIDE_KEY):
			marked += 1
			_expect(player.definition.slot[0] == "DF", "押し上げの印は守備の選手だけ")
	_expect(marked == 2, "押し上げの印は2人（実際 %d）" % marked)
	var forward_count: int = 0
	var midfield_count: int = 0
	for index: int in attacking._state.home.players.size():
		var base_player: PlayerState = standard._state.home.players[index]
		var player: PlayerState = attacking._state.home.players[index]
		if player.definition.slot[0] != "MF" and player.definition.slot[0] != "FW":
			continue
		var base_point: SimulationCoordinate = PositioningSystem.shape_position(standard._state, base_player, true)
		var point: SimulationCoordinate = PositioningSystem.shape_position(attacking._state, player, true)
		var base_progress: float = PassDecisionSystem.team_progress(standard._state.home.direction, base_point.x)
		var progress: float = PassDecisionSystem.team_progress(attacking._state.home.direction, point.x)
		midfield_count += 1
		if progress > base_progress + 0.001:
			forward_count += 1
	_expect(midfield_count > 0 and forward_count == midfield_count, "保持中は中盤・前線の目標が全員前へ動く（%d/%d）" % [forward_count, midfield_count])
	var rules: Dictionary = (TacticsCoefficients.load_rules()["rules"] as Dictionary).duplicate(true)
	(rules["limits"] as Dictionary)["zone_total_max"] = 0.2
	_expect(not TacticsCoefficients.validate(rules).is_empty(), "上限の係数が幅を超えれば拒否する")


# {
#   責務: [_check_recorded_replay: 試合前・ハーフタイム・交代の停止で受理した監督の変更を記録し、記録からの再生で最後の状態が一致することを検査します]
#   処理: [1: 記録を有効にして、試合前に受理・拒否の変更を一つずつ行う; 2: 開始して前半終了の窓で変更する; 3: 試合の最後まで進め、交代の停止の窓で受理できる変更を行う; 4: 記録の変更だけが残り、記録から同じ状態になることを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_recorded_replay() -> void:
	# 注意: 検査の試合では交代が全て前半に終わるため、後半の交代の停止での再生はここでは確かめていません（既知の残課題）。
	var plain_stoppage: int = _replay_one_match(SEED_TEXT)
	print("KADOCALCIO_MATCH_TACTICS_REPLAY_STOPPAGE_CHANGES: plain=%d" % plain_stoppage)


# {
#   責務: [_replay_one_match: 一試合で、試合前・ハーフタイム・交代の停止の変更を記録し、記録からの再生で最後の状態が一致するかを検査します]
#   処理: [1: 記録を有効にして、試合前に受理と拒否の変更を行う; 2: 開始して前半終了の窓で変更する; 3: 最後まで進め、交代の停止の窓で受理できる変更を行う; 4: 記録を再生し、状態の一致を確かめる]
#   引数: [seed_text: 試合の種]
#   戻り値: [int: 交代の停止で受理した変更の数]
# }
func _replay_one_match(seed_text: String) -> int:
	var kernel: MatchKernel = _kernel_with_bench({"pressing": 2}, seed_text)
	_expect(kernel.enable_operation_record(), "操作の記録を始められる")
	_expect(kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"attack_mentality": 1}))["accepted"] as bool, "試合前の変更を受理する")
	_expect(not (kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"attack_mentality": 2}))["accepted"] as bool), "古い版の変更は拒否する")
	_start(kernel)
	var state: MatchState = kernel._state
	var steps: int = 0
	while not (state.clock.halftime_done and state.clock.banner == "HALF TIME") and steps < HALF_STEPS_LIMIT:
		kernel.apply({"kind": "STEP", "dt": DT})
		steps += 1
	_expect(kernel.apply_tactics(_request("home", "SET_TACTICS", 1, {"defensive_line": 1}))["accepted"] as bool, "前半終了の窓の変更を受理する")
	var stoppage_changes: int = 0
	var revision: int = 2
	steps = 0
	while state.clock.state != "FULLTIME" and steps < FULL_STEPS_LIMIT:
		if state.clock.banner_timer <= 0.0 and BoundaryRestartSystem.is_waiting(state) and state.home.get_meta(MatchTacticsTable.SUBSTITUTION_KEY, false) as bool:
			if kernel.apply_tactics(_request("home", "SET_TACTICS", revision, {"pressing": 1}))["accepted"] as bool:
				stoppage_changes += 1
				revision += 1
		kernel.apply({"kind": "STEP", "dt": DT})
		steps += 1
	var recorded: Dictionary = kernel.recorded_input()
	var tactics_ops: int = 0
	for operation: Variant in recorded["operations"] as Array:
		tactics_ops += 1 if (operation as Dictionary)["kind"] == "TACTICS" else 0
	_expect(tactics_ops == 2 + stoppage_changes, "受理した変更だけが記録に残る（拒否は残らない）")
	var replay: MatchKernel = MatchKernel.from_input(recorded)
	_expect(replay.error.is_empty(), "記録は試合の入力として読める（%s）" % replay.error)
	var replayed: bool = true
	for operation: Variant in recorded["operations"] as Array:
		if not replayed:
			break
		replayed = replay.apply(operation as Dictionary)
		# 開始の操作の後に、刻みの段階を登録します（_start と同じ順序）。
		if replayed and (operation as Dictionary)["kind"] == "START":
			replayed = MatchTickSchedule.register(replay)
	_expect(replayed, "記録の操作は全部、再生で受理される")
	_expect(replay.observe().hash() == kernel.observe().hash(), "記録からの再生の最後の状態は元の試合と一致する（種 %s・交代の停止の変更 %d）" % [seed_text, stoppage_changes])
	return stoppage_changes


# {
#   責務: [_check_hold_half_time: 前半終了の案内を止める設定で、続ける入力（RESUME）まで時計と窓が進まないことを検査します]
#   処理: [1: 設定を付けて前半終了まで進める; 2: 多くの刻みの後も時計と案内が進まず窓が開いたままか確かめる; 3: RESUMEで案内を終え、時計が進むことを確かめる]
#   引数: []
#   戻り値: [void]
# }
func _check_hold_half_time() -> void:
	var payload: Dictionary = AiEvaluatorJob._payload(_team(1, {}), _team(2, {}), SEED_TEXT)
	(payload["repro_input"] as Dictionary)["settings"]["hold_half_time"] = true
	var kernel: MatchKernel = MatchKernel.from_input(payload)
	_start(kernel)
	var state: MatchState = kernel._state
	var steps: int = 0
	while not (state.clock.halftime_done and state.clock.banner == "HALF TIME") and steps < HALF_STEPS_LIMIT:
		kernel.apply({"kind": "STEP", "dt": DT})
		steps += 1
	var held_time: float = state.clock.game_time
	for index: int in 200:
		kernel.apply({"kind": "STEP", "dt": DT})
	_expect(is_equal_approx(state.clock.game_time, held_time) and state.clock.banner_timer > 0.0, "続ける入力が無い間は、時計も案内も進まない")
	var window: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"width": 1}))
	_expect(window["effective_phase"] == "HALF_TIME", "止まっている間は前半終了の窓のまま")
	_expect(kernel.apply({"kind": "RESUME"}), "続ける入力（RESUME）を受理する")
	_expect(state.clock.banner_timer == 0.0, "続ける入力で案内が終わる")
	for index: int in 20:
		kernel.apply({"kind": "STEP", "dt": DT})
	_expect(state.clock.game_time > held_time, "続けた後は時計が進む")


# {
#   責務: [_check_pre_match_checks: 試合前の保存の検査が、試合中と同じ命令名・項目・陣形の計画の道を通ることを検査します]
#   処理: [1: 未知の命令を拒否する; 2: 命令に無い項目（要注意選手）を拒否する; 3: 無い陣形（9-9-9）を計画の段階で拒否する; 4: 全部0の最初の変更は変更なし（版は動かない）]
#   引数: []
#   戻り値: [void]
# }
func _check_pre_match_checks() -> void:
	var kernel: MatchKernel = _kernel({})
	var home_cells: Array = TacticsFormation.cells_of(kernel._state.home.definitions)
	var service: TacticsService = TacticsService.new()
	service.load({})
	var roster: Dictionary = {"own_ids": [], "opponent_ids": [], "starter_roles": {}}
	var bogus: Dictionary = service.apply_pre_match({"team_side": "home", "command": "SET_BOGUS", "expected_revision": 0, "fields": {}}, roster)
	_expect(not (bogus["accepted"] as bool), "試合前でも未知の命令は拒否する")
	var wrong_field: Dictionary = service.apply_pre_match({"team_side": "home", "command": "SET_TACTICS", "expected_revision": 0, "fields": {"key_opponent_player_id": "x"}}, roster)
	_expect(not (wrong_field["accepted"] as bool), "試合前でも命令に無い項目は拒否する")
	var formation_roster: Dictionary = {"own_ids": [], "opponent_ids": [], "starter_roles": {}, "cells": home_cells,
		"starter_ids": []}
	var bad_formation: Dictionary = service.apply_pre_match({"team_side": "home", "command": "SET_TACTICS", "expected_revision": 0, "fields": {"formation_id": "9-9-9"}}, formation_roster)
	_expect(not (bad_formation["accepted"] as bool), "試合前でも陣形の計画の検査を通る（9-9-9は拒否）")
	var zero: Dictionary = kernel.apply_tactics(_request("home", "SET_TACTICS", 0, {"attack_mentality": 0, "defensive_line": 0, "width": 0, "pressing": 0, "tempo": 0}))
	_expect(zero["accepted"] as bool and not (zero["changed"] as bool) and _int(zero["new_revision"]) == 0, "全部0の変更は変更なしとして受理し、版は動かさない")


# {
#   責務: [_distance: 二人の選手の位置の距離を返します]
#   引数: [a: 選手; b: 選手]
#   戻り値: [float: 平面上の距離]
# }
func _distance(a: PlayerState, b: PlayerState) -> float:
	var dx: float = a.position.x - b.position.x
	var dy: float = a.position.y - b.position.y
	return sqrt(dx * dx + dy * dy)
