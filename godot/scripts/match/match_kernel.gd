# {
#   責務: [MatchKernel: 明示接続された試合段階へ固定更新と操作を配信する演算核です]
#   フィールド: [error: 直近の拒否理由; rng: 試合専用乱数; _state: 外部へ共有しない試合状態; _systems: 選手・判断・ボールの呼出先; _system_owners: 受信側を生存させる強参照; _started: 開始済みか]
# }
class_name MatchKernel
extends RefCounted
## Fixed-step foundation, not a complete football match. Missing systems fail closed.

var error: String = ""
var rng: ObservedMatchRandom
var _state: MatchState
var _systems: Dictionary = {}
var _system_owners: Dictionary = {}
var _started: bool = false
# 読込時の入力（再生用に複製して保持する）と、受理した操作の記録（enable_operation_recordの後だけ増えます）。
var _input_payload: Dictionary = {}
var _recording: bool = false
var _recorded: Array = []


static func from_input(payload: Variant, audit_rng: bool = false) -> MatchKernel:
	var kernel: MatchKernel = MatchKernel.new()
	var input: MatchInputRecord = MatchInputRecord.read(payload)
	if not input.is_valid():
		kernel.error = input.error
		return kernel
	var record: Dictionary = input.to_payload()
	var repro: Dictionary = record["repro_input"] as Dictionary
	var teams: Dictionary = repro["teams"] as Dictionary
	var settings: Dictionary = repro["settings"] as Dictionary
	for side: String in ["home", "away"]:
		var team: Dictionary = teams[side] as Dictionary
		if not _valid_team_options(team) or not _valid_starters(team["starters"] as Array):
			kernel.error = "invalid normalized starters"
			return kernel
	kernel.rng = ObservedMatchRandom.new(settings["seed"] as String)
	kernel.rng.enabled = audit_rng
	kernel._input_payload = record.duplicate(true)
	kernel._state = MatchSetup.create(record, kernel.rng)
	return kernel


static func _valid_team_options(team: Dictionary) -> bool:
	var loyalty: Variant = team.get("tactical_discipline", 0.5)
	if not (loyalty is int or loyalty is float) or not is_finite(loyalty as float) or (loyalty as float) < 0 or (loyalty as float) > 1:
		return false
	if not team.get("tactic", "BALANCE") is String or not team.get("bench", []) is Array:
		return false
	for item: Variant in team.get("bench", []) as Array:
		if not item is Dictionary:
			return false
	return true


static func _valid_starters(records: Array) -> bool:
	if records.size() < 7 or records.size() > 11:
		return false
	var keepers: int = 0
	for item: Variant in records:
		if not item is Dictionary:
			return false
		var record: Dictionary = item as Dictionary
		if not record.get("raw") is Dictionary or not record.get("name") is String or not MatchProtocol.is_integer(record.get("number")) or not record.get("slot") is Array:
			return false
		var slot: Array = record["slot"] as Array
		if slot.size() != 3 or not ["FW", "MF", "DF", "GK"].has(slot[0]):
			return false
		for coordinate: Variant in slot.slice(1):
			if not (coordinate is int or coordinate is float) or not is_finite(coordinate as float) or (coordinate as float) < 0 or (coordinate as float) > 1:
				return false
		keepers += 1 if slot[0] == "GK" else 0
	return keepers > 0


func register_system(stage: String, update: Callable) -> bool:
	if not ["players", "decisions", "ball"].has(stage) or not update.is_valid() or not update.get_object() is RefCounted:
		error = "invalid simulation stage"
		return false
	_systems[stage] = update
	# A Callable does not retain a RefCounted receiver. Keep a strong owner to
	# prevent a valid stage becoming a dangling callback between fixed ticks.
	_system_owners[stage] = update.get_object()
	error = ""
	return true


func apply(payload: Variant) -> bool:
	var operation: MatchOperation = MatchOperation.read(payload)
	if _state == null or not operation.is_valid():
		error = "invalid session/operation"
		return false
	error = ""
	# 監督の変更は開始の前後どちらでも受け付け、受理された時だけ記録します（検査は apply_tactics と同じ道です）。
	if operation.kind == "TACTICS":
		return apply_tactics(operation.to_payload()["request"] as Dictionary)["accepted"] as bool
	if operation.kind == "START":
		if _started:
			error = "START may only occur once"
			return false
		rng.purpose = "start"
		MatchSetup.start(_state, rng)
		_started = true
		_record_operation(operation)
		return true
	if not _started:
		error = "START required"
		return false
	# 監督の交代は試合が止まっている窓だけ受け付け、受理された時だけ記録します（検査は apply_substitution と同じ道です）。
	if operation.kind == "SUBSTITUTE":
		var substituted: Dictionary = apply_substitution(operation.to_payload()["request"] as Dictionary)
		if not (substituted["accepted"] as bool):
			error = str(substituted["reason"])
		return substituted["accepted"] as bool
	if operation.kind == "SET_SPEED":
		_state.speed_multiplier = operation.to_payload()["value"] as int
	elif operation.kind == "PAUSE" or operation.kind == "RESUME":
		_state.paused = operation.kind == "PAUSE"
		# 前半終了の案内を止める設定の時、続けるの入力（RESUME）で案内を終えます。
		if operation.kind == "RESUME" and (_state.clock.get_meta("hold_half_time", false) as bool) and _state.clock.banner == "HALF TIME":
			_state.clock.banner_timer = 0.0
	else:
		var stepped: bool = _step(operation.to_payload()["dt"] as float)
		# 構造化の記録は試合状態を読むだけで、記録が無効な時は何もしません。
		MatchActionRecorder.observe_step(_state)
		if stepped and _recording:
			_recorded.append(operation.to_payload())
		return stepped
	_record_operation(operation)
	return true


# {
#   責務: [enable_operation_record: 以後に受理した操作を順に記録する設定にします（再生用の入力を作るため）]
#   処理: [1: 記録の有効フラグを立てる; 2: 既存の記録は残す]
#   引数: []
#   戻り値: [bool: 試合状態があり記録を始めたらtrue]
#   副作用: [_recording を true にします。記録は受理した操作だけを追加し、拒否した操作は入れません]
# }
func enable_operation_record() -> bool:
	if _state == null:
		return false
	_recording = true
	return true


# {
#   責務: [recorded_input: 読込時の入力と、記録した操作の列から、再生に使える入力の辞書を作ります]
#   処理: [1: 読込時の入力を複製する; 2: operations を記録の列で置き換える]
#   引数: []
#   戻り値: [Dictionary: MatchInputRecord で読める入力。入力が無い時は空の辞書]
# }
func recorded_input() -> Dictionary:
	if _input_payload.is_empty():
		return {}
	var result: Dictionary = _input_payload.duplicate(true)
	result["operations"] = _recorded.duplicate(true)
	return result


# {
#   責務: [_record_operation: 受理した操作を記録の列へ足します（記録が無効な時は何もしません）]
#   処理: [1: 記録が無効なら戻る; 2: 操作の辞書を複製して足す]
#   引数: [operation: 受理した操作（MatchOperation）]
#   戻り値: [void]
#   副作用: [_recorded を書き換えます（記録が有効な時だけ）]
# }
func _record_operation(operation: MatchOperation) -> void:
	if _recording:
		_recorded.append(operation.to_payload())


# {
#   責務: [_step: 一固定時間の時計と接続済み段階の実行を指揮します]
#   処理: [1: ポーズ・終了と、未解決の接触・変換できない境界を確認します; 2: 更新上限と必須段階の存在を時計更新前に検査します; 3: 外から置かれた境界を再開へ変換します; 4: 時計と前後半遷移を反映します; 5: 再開準備中はスローイン→セットプレーの順の更新（旧形の準備状態は登録段階）、通常中は各段階を順に呼びます; 6: 段階が出した境界を同じ刻みで再開へ変換します]
#   引数: [dt: 操作契約で検証済みの固定秒]
#   戻り値: [bool: 受理ならtrue。未接続・未解決・上限超過はerrorへ理由を保存してfalse]
#   補足: [Pythonのupdate_stepの順（時計→throw_in→restart→通常更新）と、update_loose_ball内での場外→再開開始に合わせます。得点（GOAL）は場外と同じ位置でGoalSystemが解決し、再開の準備は始めません。ball_contactの解決器は未配線です]
# }
func _step(dt: float) -> bool:
	# 停止は受理しますが、未解決の物理イベントを時計だけで追い越しません。
	if _state.paused or _state.clock.state == "FULLTIME":
		return true
	if _state.ball_contact != null or not BoundaryRestartSystem.can_resolve(_state):
		error = "unresolved ball contact/boundary: migration resolver required"  # ball_contactなど未配線の解決器
		return false
	if _state.step >= _state.max_steps:
		error = "physics step budget exhausted"
		return false
	var boundary_pending: bool = _state.ball_boundary != null
	var banner_active: bool = _state.clock.banner_timer > 0
	var waiting: bool = BoundaryRestartSystem.is_waiting(_state)
	# No clock-only live-play fallback. Later migration units supply these stages.
	if not banner_active or waiting or boundary_pending:
		for stage: String in ["players", "decisions", "ball"]:
			if not _systems.has(stage):
				error = "unimplemented simulation stage: " + stage
				return false
	rng.purpose = "step"
	# 試合時計の準備停止と、演算経過・段階の固定更新を区別します。
	rng.step = _state.step + 1
	if boundary_pending:
		# 段階の外から置かれた境界も、この刻みの時計より先に再開へ変換します。
		BoundaryRestartSystem.resolve(_state, rng)
		banner_active = _state.clock.banner_timer > 0
		waiting = BoundaryRestartSystem.is_waiting(_state)
	var transition: String = _state.clock.advance(dt, waiting)
	_state.step += 1
	if banner_active and _state.ball.owner != null:
		_state.ball.position.x = _state.ball.owner.position.x + _state.ball.control_offset
		_state.ball.position.y = _state.ball.owner.position.y + _state.ball.control_offset_y
	if transition == "HALFTIME":
		# 前後半の再配置と終了は通常の選手段階を呼ぶ前に確定します。
		_state.events.append("ハーフタイム", _state.clock)
		MatchSetup.reset_positions(_state, _state.away, rng)
		return true
	if transition == "FULLTIME":
		_state.pending_kick.clear()
		_state.restart.clear()
		_state.throw_in.clear()
		_state.events.append("試合終了", _state.clock)
		return true
	if waiting:
		# Pythonと同じく、再開準備中はスローイン・セットプレーの更新だけで刻みを終えます。
		if BoundaryRestartSystem.update(_state, dt, rng):
			return true
		# 投げ手やtypeを持たない旧形の準備状態は、従来どおり登録段階で配置だけを進めます。
		for stage: String in ["players", "decisions", "ball"]:
			(_systems[stage] as Callable).call(_state, dt, rng)
	elif not banner_active:
		for stage: String in ["players", "decisions", "ball"]:
			(_systems[stage] as Callable).call(_state, dt, rng)
	# 場外はPythonのupdate_loose_ballと同じ刻みで再開の開始へ変換します（得点もここで解決します）。
	BoundaryRestartSystem.resolve(_state, rng)
	return true


func observe(after_sequence: int = 0) -> Dictionary:
	if not _started or after_sequence < 0:
		error = "START and nonnegative event cursor required"
		return {}
	return MatchSnapshot.capture(_state, after_sequence)


# {
#   責務: [enable_action_log: 構造化された試合の記録を有効にします（STARTの前に呼ぶと試合の最初から記録されます）]
#   処理: [1: 試合状態が無い・既に開始済みなら拒否する; 2: 空の記録を試合状態へ置く]
#   引数: []
#   戻り値: [bool: 有効にできたらtrue（拒否の時は error に理由が入ります）]
#   副作用: [試合状態の記録を空の MatchActionLog にします。試合の進行（結果）は変えません]
# }
func enable_action_log() -> bool:
	if _state == null or _started:
		error = "action log must be enabled before START"
		return false
	MatchActionRecorder.attach(_state, MatchActionLog.new())
	return true


# {
#   責務: [action_log: 構造化された試合の記録を返します（有効でなければnull）]
#   処理: [1: 試合状態が無ければnullを返す; 2: 記録を返す]
#   引数: []
#   戻り値: [MatchActionLog: 記録（読むだけに使います）。無効ならnull]
# }
func action_log() -> MatchActionLog:
	return MatchActionRecorder.log_of(_state) if _state != null else null


# {
#   責務: [finish_actions: 試合の終わりの記録（保持の区間を閉じ、走行距離と体力を作る）を完成させます]
#   処理: [1: 試合状態が無ければ何もしない; 2: MatchActionRecorder.finishへ渡す]
#   引数: []
#   戻り値: [void: 記録を完成させます]
#   副作用: [記録が有効なら出来事を加えます（試合の進行は変えません）]
# }
func finish_actions() -> void:
	if _state != null:
		MatchActionRecorder.finish(_state)


func is_ready() -> bool:
	return _started


# {
#   責務: [observe_ball: 現在のボールと未解決の境界・接触候補を観測します]
#   処理: [1: 未開始なら空を返します; 2: ボール・検出値を独立したペイロードへ変換します]
#   引数: []
#   戻り値: [Dictionary: ボール単体の部分観測。時間や乱数を進めません]
# }
func observe_ball() -> Dictionary:
	if not _started:
		return {}
	return {"ball": BallObservation.capture(_state.ball),
		"boundary": null if _state.ball_boundary == null else _state.ball_boundary.to_payload(),
		"contact": null if _state.ball_contact == null else _state.ball_contact.to_payload()}


func is_playing() -> bool:
	return _state != null and _state.clock.state == "PLAYING"


func is_paused() -> bool:
	return _state != null and _state.paused


func speed() -> int:
	return _state.speed_multiplier if _state != null else 1


# {
#   責務: [apply_substitution: 監督の交代の一件を、試合が止まっている窓で受け付け（SubstitutionGate）、受理された時だけ記録します]
#   処理: [1: 試合状態が無ければ拒否する; 2: 開始の有無と要求を交代の受付へ渡す; 3: 受理された時だけ記録の列へ足す; 4: 受付の結果を返す]
#   引数: [request: {team_side（home・away）・out_player_id（退く選手の判断ID）・in_player_id（入る選手の判断ID）}]
#   戻り値: [Dictionary: accepted・changed・reason（拒否の理由）・window（判定した窓）・team_side・out_player_id・in_player_id]
#   副作用: [受理された時だけ、選手・控え・交代の回数・出場の記録を変え、記録の列へ足します。拒否の時は何も変えません]
# }
func apply_substitution(request: Dictionary) -> Dictionary:
	if _state == null:
		return {"accepted": false, "changed": false, "reason": "試合状態がありません", "window": "", "team_side": "", "out_player_id": "", "in_player_id": ""}
	var result: Dictionary = SubstitutionGate.apply(_state, _started, request, rng)
	if result["accepted"] as bool and _recording:
		_recorded.append({"kind": "SUBSTITUTE", "request": request.duplicate(true)})
	return result


# {
#   責務: [tactics_revision: チームの戦術の今の版を返します（監督の予約を渡す時の既定の版に使います）]
#   処理: [1: 試合状態が無い・側が不正なら0; 2: チームのメタ情報の版を返す]
#   引数: [team_side: home か away]
#   戻り値: [int: 今の版（無ければ0）]
# }
func tactics_revision(team_side: String) -> int:
	if _state == null or not ["home", "away"].has(team_side):
		return 0
	var team: TeamState = _state.home if team_side == "home" else _state.away
	return team.get_meta(MatchTacticsTable.REVISION_KEY, 0) as int


# {
#   責務: [apply_tactics: 監督の戦術の変更の一件を、試合の命令の受付（TacticsCommandGate）へ渡します]
#   処理: [1: 試合状態が無ければ拒否する; 2: 開始の有無と要求を受付へ渡す; 3: 受付の結果（受理・理由・版・窓・記録の番号）を返す]
#   引数: [request: {team_side（home・away）・command（SET_TACTICS・SET_MARK_TARGET・SET_ROLE）・expected_revision・fields}]
#   戻り値: [Dictionary: accepted・reason・new_revision・effective_phase・event_id]
#   副作用: [受理された時だけ、戦術の表・選手の係数・形状のキャッシュ・試合の記録を変えます。拒否の時は何も変えません]
# }
func apply_tactics(request: Dictionary) -> Dictionary:
	if _state == null:
		return {"accepted": false, "reason": "試合状態がありません", "new_revision": 0, "effective_phase": "", "event_id": 0}
	var result: Dictionary = TacticsCommandGate.apply(_state, _started, request)
	# 受理された変更だけを、操作の列へ同じ位置で記録します（拒否した命令は記録しません）。
	if result["accepted"] as bool and _recording:
		_recorded.append({"kind": "TACTICS", "request": request.duplicate(true)})
	return result
