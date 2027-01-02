# {
#   責務: [CampaignMatchRun: キャンペーンの観戦で1試合を、作成（開始前）・開始・進行・終了の順に、出来事の記録つきの試合核として扱います。監督の窓（試合前・ハーフタイム・中断・得点後）では続けるまで止め、予約を試合核へ渡します]
#   フィールド: [error: 開始・進行の失敗の理由（正常なら空）; gate: 監督の命令の受付口（局面は試合の状態から読む）; _kernel: 試合核; _recorder: 出来事の記録器; _driver: 記録つきの刻み駆動; _record: 作り終えた記録; _started: 開始済みか; _continue_windows_automatically: 窓で止めずに続けるか（既定は止める）; _resumed: 今の窓で「続ける」が押されたか; _window: 今の窓の局面（変わると新しい窓）; _window_hold: 今の中断を止めるか; _wait_next_stoppage: 次の中断で1回止めるか; _handed: 窓で試合核へ引き渡した予約の命令; _handover_results: 引き渡した予約の試合核での結果（番号・受理・理由）; _managed_side: 監督が観戦する自チームの側（home・away）; _next_id: 予約の番号の最後の値; _reserved: 受理されて未適用の交代の予約（番号・側・退く選手・入る選手）; _stall_reason: 今止まっている理由（進まない時に読む文字）; _closed: 試合の終わりで予約を閉じたか]
#   補足: [開始は作成と分けます（作成の後、開始の前は局面が試合前になり、試合前の命令を受け付けます）。記録は試合の結果を変えず、読むだけです。窓で止まっても試合の計算は変えず、刻みを送らないだけです]
# }
class_name CampaignMatchRun
extends RefCounted

var error: String = ""
var gate: ManagerCommandGate = ManagerCommandGate.new()
var _kernel: MatchKernel = null
var _recorder: ReplayRecorder = null
var _driver: RecordingStepDriver = null
var _record: MatchReplayRecord = null
var _steps: int = 0
var _match_id: String = ""
var _seed_text: String = ""
var _started: bool = false
var _continue_windows_automatically: bool = false
var _resumed: bool = false
var _window: String = ""
# 今の窓を止めるかを、窓に入った時に決めた結果です（中断は選択された時だけ止まります）。
var _window_hold: bool = false
# 監督が「次に止まったら待つ」を選んだかです（次の中断で1回だけ止めて解除します）。
var _wait_next_stoppage: bool = false
var _handed: Array[Dictionary] = []
var _handover_results: Array[Dictionary] = []
var _managed_side: String = "home"
var _next_id: int = 0
var _reserved: Array[Dictionary] = []
var _stall_reason: String = ""
var _closed: bool = false


# {
#   責務: [create: 入力から試合核を作ります（まだ開始しません。出来事の記録と操作の記録を付けます）]
#   処理: [1: 入力を複製し、前半終了の案内を止める設定を入れる（窓の扱いは試合核の一つの仕組みに統一）; 2: AIの交代を切る時は監督の側に印を入れる; 3: 試合核を入力から作る; 4: 出来事の記録と操作の記録を付ける（START の前に必要）; 5: 命令の受付口を今の局面へ結び、検証を差し込む]
#   引数: [payload: 試合核の入力の辞書（LeagueMatchSimulator と同じ形）; match_id: 試合のID; seed_text: 試合の種の文字列; managed_side: 監督が観戦する自チームの側（home・away）; ai_substitution: 自チームのAIの交代を動かすか（既定は動かす）]
#   戻り値: [CampaignMatchRun: 作れた時は開始前の実行（局面は試合前）。失敗時は error に理由が入る]
#   副作用: [試合核を作ります（まだ START しません）。入力の複製だけを変え、呼び出し側の辞書は変えません]
# }
static func create(payload: Dictionary, match_id: String, seed_text: String, managed_side: String = "home", ai_substitution: bool = true) -> CampaignMatchRun:
	var run: CampaignMatchRun = CampaignMatchRun.new()
	run._match_id = match_id
	run._seed_text = seed_text
	run._managed_side = managed_side if managed_side in ["home", "away"] else "home"
	var source: Dictionary = payload.duplicate(true)
	var repro: Variant = source.get("repro_input")
	if repro is Dictionary and (repro as Dictionary).get("settings") is Dictionary:
		var settings: Dictionary = (repro as Dictionary)["settings"] as Dictionary
		settings["hold_half_time"] = true
		if not ai_substitution:
			settings["ai_substitution_off"] = [run._managed_side]
	run._kernel = MatchKernel.from_input(source)
	if not run._kernel.error.is_empty():
		run.error = "試合の作成に失敗: " + run._kernel.error
		return run
	if not run._kernel.enable_action_log():
		run.error = "出来事の記録を付けられません: " + run._kernel.error
		return run
	if not run._kernel.enable_operation_record():
		run.error = "操作の記録を付けられません: " + run._kernel.error
		return run
	run.gate.bind_phase(Callable(run, "phase"))
	run.gate.set_validator(Callable(run, "_check_command"))
	return run


# {
#   責務: [start: 作った試合を開始し、刻みの登録と記録器を付けます（開始の時に試合前の命令を引き渡します）]
#   処理: [1: 二重開始と失敗済みを拒否する; 2: 試合前の戦術・陣形の予約を開始の前に試合核へ適用する; 3: START を送る; 4: 刻みの登録をする; 5: 記録器と駆動を付ける; 6: 試合前の交代（メンバー変更として扱う）を開始の直後（キックオフの前）に適用する]
#   引数: []
#   戻り値: [bool: 開始できたら真。失敗時は error に理由が入る]
#   副作用: [試合核を開始します。以後、局面は試合の状態から決まります]
# }
func start() -> bool:
	if _started or not error.is_empty() or _kernel == null:
		return false
	# 試合前の予約のうち、戦術と陣形は開始の前に渡します（開始の後は試合中の窓として扱うため）。交代は開始の直後（キックオフの前）に渡します。
	var pending: Array[Dictionary] = gate.take_handover()
	var before_start: Array[Dictionary] = []
	var after_start: Array[Dictionary] = []
	for command: Dictionary in pending:
		if str(command.get("kind", "")) == ManagerHandover.KIND_SUBSTITUTION:
			after_start.append(command)
		else:
			before_start.append(command)
	_handed.append_array(pending)
	_forget_reserved(pending)
	_handover_results.append_array(ManagerHandover.apply(_kernel, before_start))
	if not _kernel.apply({"kind": "START"}):
		error = "開始に失敗: " + _kernel.error
		return false
	if not MatchTickSchedule.register(_kernel):
		error = "刻みの登録に失敗: " + _kernel.error
		return false
	_recorder = ReplayRecorder.new()
	if not _recorder.attach(_kernel, _match_id, _seed_text):
		error = _recorder.error
		return false
	_driver = RecordingStepDriver.new(_kernel, _recorder)
	_driver.hold_check = Callable(self, "_hold_now")
	_started = true
	var member_results: Array[Dictionary] = ManagerHandover.apply(_kernel, after_start)
	# 試合前の交代は、交代の受付ではなくメンバー変更として結果に残します（画面の表示の名前）。
	for result: Dictionary in member_results:
		if str(result["kind"]) == ManagerHandover.KIND_SUBSTITUTION:
			result["label"] = "メンバー変更"
	_handover_results.append_array(member_results)
	return true


# {
#   責務: [set_continue_windows_automatically: 監督の窓（ハーフタイム・中断・得点後）で止めずに続けるかを決めます（既定は止める。画面なしで回す計測や自動の実行では真にします）]
#   処理: [1: 真偽を保持する]
#   引数: [on: 真なら窓で止めず続ける（予約は窓の入口で適用される）; 偽なら「続ける」が押されるまで止める]
#   戻り値: [void: 今後の窓の扱いを変えます]
# }
func set_continue_windows_automatically(on: bool) -> void:
	_continue_windows_automatically = on


# {
#   責務: [set_wait_at_next_stoppage: 次の中断で試合を1回止めて監督の「続ける」を待つかを決めます（既定は止めない）]
#   処理: [1: 真偽を保持する]
#   引数: [on: 真なら次の中断で1回止める（止めた後は自動で解除）; 偽なら待たない]
#   戻り値: [void: 次の中断の扱いを変えます]
#   副作用: [次の中断の判定に使われます（試合核は変えません）]
# }
func set_wait_at_next_stoppage(on: bool) -> void:
	_wait_next_stoppage = on


# {
#   責務: [waits_at_next_stoppage: 次の中断で待つ選択が有効かを返します（帯のボタンの表示に使います）]
#   処理: [1: 選択の有無を返す]
#   引数: []
#   戻り値: [bool: 次の中断で待つ選択が有効なら真]
# }
func waits_at_next_stoppage() -> bool:
	return _wait_next_stoppage


# {
#   責務: [continue_window: 今の窓（ハーフタイム・中断・得点後）を続けます（「続ける」ボタンの入口）]
#   処理: [1: 窓の局面でなければ偽; 2: 今の窓を続ける印を付ける]
#   引数: []
#   戻り値: [bool: 窓を続けたら真]
#   副作用: [次の刻みから試合を進めます]
# }
func continue_window() -> bool:
	var current: String = phase()
	if current != MatchViewPolicy.HALF_TIME and current != MatchViewPolicy.STOPPAGE:
		return false
	_resumed = true
	return true


# {
#   責務: [is_held: 今、監督の窓で試合が止まっているかを返します（表示で「続ける」を出す判断に使います）]
#   処理: [1: 開始前・終了後は偽; 2: 窓の判定を読む]
#   引数: []
#   戻り値: [bool: 止まっていれば真]
# }
func is_held() -> bool:
	return _started and _hold_now()


# {
#   責務: [stall_reason: 直前の刻みの送りが止まった理由の文字を返します（進まない時に理由を読むため）]
#   処理: [1: 止まった理由を返す（進んでいれば空）]
#   引数: []
#   戻り値: [String: 止まった理由（空なら止まっていない）]
# }
func stall_reason() -> String:
	return _stall_reason


# {
#   責務: [_hold_reason: 今の窓で止まっている時の理由の文字を返します]
#   処理: [1: ハーフタイムなら続ける方法を示す; 2: 中断・得点後なら続ける方法を示す; 3: それ以外は空]
#   引数: []
#   戻り値: [String: 理由の文字（止まらない局面では空）]
# }
func _hold_reason() -> String:
	var current: String = phase()
	if current == MatchViewPolicy.HALF_TIME:
		return "ハーフタイムの案内で止まっています。continue_window() で続けるか、set_continue_windows_automatically(true) で自動に続けてください"
	if current == MatchViewPolicy.STOPPAGE:
		return "監督の窓（中断・得点後）で止まっています。continue_window() で続けてください"
	return ""


# {
#   責務: [_hold_now: 次の刻みの前に、窓で止まるかを判定します（窓の入口で予約を試合核へ適用します）]
#   処理: [1: 局面を読む; 2: 局面が変わった時は新しい窓として印を付け、試合前・ハーフタイム・中断・得点後の入口で予約を試合核へ適用する（中断は次の中断で待つ選択の時だけ1回止め、選択を解除する）; 3: ハーフタイムは、自動の続ける・「続ける」が押された時だけ試合核の続ける（RESUME）を送って止めずに進める; 4: 止める窓は真、それ以外は偽]
#   引数: []
#   戻り値: [bool: 窓で止まるなら真]
#   副作用: [窓の印・引き渡しの一覧・試合核の止まり（ハーフタイムの続ける）を変えます]
#   補足: [ハーフタイムの停止は試合核の hold_half_time の一つの仕組みだけです（続けるは RESUME）。この関数は試合核の停止を読み、止めずに進める時だけ続ける入力を送ります]
# }
func _hold_now() -> bool:
	var current: String = phase()
	if current != _window:
		_window = current
		_resumed = false
		if current == MatchViewPolicy.HALF_TIME or current == MatchViewPolicy.STOPPAGE:
			_apply_pending_handover()
		# 中断は「次に止まったら待つ」の時だけ1回止めて選択を解除します。
		_window_hold = false
		if current == MatchViewPolicy.STOPPAGE:
			_window_hold = _wait_next_stoppage
			_wait_next_stoppage = false
	if current == MatchViewPolicy.HALF_TIME:
		if _continue_windows_automatically or _resumed:
			_release_half_time()
			return false
		return true
	if current == MatchViewPolicy.STOPPAGE:
		return _window_hold and not (_continue_windows_automatically or _resumed)
	return false


# {
#   責務: [_release_half_time: 試合核のハーフタイムの案内を、続ける入力（RESUME）で終えます]
#   処理: [1: 案内が出ていて残りの時間があれば RESUME を送る; 2: それ以外は何もしない]
#   引数: []
#   戻り値: [void]
#   副作用: [試合核の停止と案内を変えます（RESUME は操作の記録に残ります）]
# }
func _release_half_time() -> void:
	if _kernel == null or _kernel._state == null:
		return
	var state: MatchState = _kernel._state
	if state.clock.banner == "HALF TIME" and state.clock.banner_timer > 0.0:
		_kernel.apply({"kind": "RESUME"})


# {
#   責務: [_apply_pending_handover: まだ引き渡していない予約を、今の試合核へ適用して結果を残します]
#   処理: [1: 閉じた後は何もしない; 2: 未引き渡しの予約を取り出す（引き渡し済みとして数える）; 3: 試合核へ順に適用する; 4: 適用した予約を未適用の一覧から外す; 5: 結果を追加する]
#   引数: []
#   戻り値: [Array[Dictionary]: 今回の適用の結果（一件ごとに id・kind・label・team・accepted・reason）]
#   副作用: [引き渡しの一覧・予約の一覧・結果の一覧を変えます。受理された命令だけ試合核を変えます]
# }
func _apply_pending_handover() -> Array[Dictionary]:
	if _kernel == null or _closed:
		return []
	var pending: Array[Dictionary] = gate.take_handover()
	_handed.append_array(pending)
	var results: Array[Dictionary] = ManagerHandover.apply(_kernel, pending)
	_forget_reserved(pending)
	_handover_results.append_array(results)
	return results


# {
#   責務: [close_unapplied_reservations: 中断が来ないまま試合が終わり、まだ適用されていない予約を、理由付きの拒否の結果として閉じます]
#   処理: [1: 閉じていれば空; 2: 未引き渡しの予約を取り出し、理由付きの拒否の結果を作る; 3: 未適用の交代の一覧から外し、結果を残す]
#   引数: []
#   戻り値: [Array[Dictionary]: 閉じた予約の結果（番号・種類・拒否の理由）]
#   副作用: [試合核は変えません。引き渡し・予約の一覧・結果の一覧を変えます]
# }
func close_unapplied_reservations() -> Array[Dictionary]:
	if _closed or _kernel == null:
		return []
	_closed = true
	var pending: Array[Dictionary] = gate.take_handover()
	_handed.append_array(pending)
	var results: Array[Dictionary] = []
	for command: Dictionary in pending:
		results.append(ManagerHandover.rejected(command, "試合の終わりまで中断がなかったため、適用されませんでした"))
	_forget_reserved(pending)
	_handover_results.append_array(results)
	return results


# {
#   責務: [submit: 監督の命令に番号を付けて受付口へ渡し、試合前・ハーフタイム・中断・得点後の窓の中なら、その場で試合核へ適用します]
#   処理: [1: 命令を複製し番号を付け、戦術と陣形には予約の時の版を書く; 2: 受付口で局面と検証を通す（拒否ならそのまま返す）; 3: 受理された交代は未適用の予約に足し、試合核へのつながりを付ける; 4: 開始後で窓の中なら未引き渡しを試合核へ適用する; 5: 受付の結果に番号と適用の結果（applied）を添えて返す]
#   引数: [command: 監督の命令の辞書（kind・team・payload）]
#   戻り値: [Dictionary: ok・error・phase と、受理された時は id と applied（一件ごとの結果）]
#   副作用: [受理で予約を加え、窓の中なら試合核を変えることがあります（受理された命令だけ）]
# }
func submit(command: Dictionary) -> Dictionary:
	var prepared: Dictionary = _prepare(command)
	var result: Dictionary = gate.submit(prepared)
	if not (result["ok"] as bool):
		return result
	_next_id = prepared["id"] as int
	result["id"] = _next_id
	if str(prepared.get("kind", "")) == ManagerHandover.KIND_SUBSTITUTION:
		var request: Dictionary = ManagerHandover.substitution_request(prepared)
		_reserved.append({"id": _next_id, "side": str(request["team_side"]), "out_player_id": str(request["out_player_id"]), "in_player_id": str(request["in_player_id"])})
		_sync_reserved_meta()
	var current: String = phase()
	if _started and (current == MatchViewPolicy.PRE_MATCH or current == MatchViewPolicy.HALF_TIME or current == MatchViewPolicy.STOPPAGE):
		result["applied"] = _apply_pending_handover()
	else:
		result["applied"] = []
	return result


# {
#   責務: [_prepare: 監督の命令を受付口へ渡す形に直します（番号を付け、戦術と陣形には予約の時の版を書き込みます）]
#   処理: [1: 命令を複製する; 2: 次の番号を付ける; 3: 戦術と陣形で版の指定が無ければ、予約の時の今の版を書く]
#   引数: [command: 監督の命令の辞書]
#   戻り値: [Dictionary: 番号・版を付けた命令]
#   副作用: [無し（呼び出し側の辞書は変えません）]
# }
func _prepare(command: Dictionary) -> Dictionary:
	var prepared: Dictionary = command.duplicate(true)
	prepared["id"] = _next_id + 1
	var kind: String = str(prepared.get("kind", ""))
	var side: String = str(prepared.get("team", "")).to_lower()
	var payload: Variant = prepared.get("payload")
	if (kind == ManagerHandover.KIND_TACTIC or kind == ManagerHandover.KIND_LINEUP) and payload is Dictionary and _kernel != null and side in ["home", "away"]:
		var fields: Dictionary = payload as Dictionary
		if not fields.has("expected_revision"):
			fields["expected_revision"] = _kernel.tactics_revision(side)
	return prepared


# {
#   責務: [_forget_reserved: 引き渡した命令のうち交代の予約を、未適用の一覧から外します]
#   処理: [1: 命令の番号を集める; 2: 未適用の交代で番号が一致するものを外す; 3: 残りでチームの予約の印を合わせる]
#   引数: [commands: 引き渡した（適用・閉じた）命令の一覧]
#   戻り値: [void]
#   副作用: [_reserved と、チームの予約の印（メタ情報）を変えます]
# }
func _forget_reserved(commands: Array[Dictionary]) -> void:
	if _reserved.is_empty():
		return
	var ids: Array[int] = []
	for command: Dictionary in commands:
		ids.append((command.get("id", 0) as int))
	var kept: Array[Dictionary] = []
	for item: Dictionary in _reserved:
		if not ids.has((item["id"] as int)):
			kept.append(item)
	_reserved = kept
	_sync_reserved_meta()


# {
#   責務: [_sync_reserved_meta: 監督の交代の予約があるチームに印を付け、無いチームの印を外します（AIの交代の待ちを残すかの判定に使います）]
#   処理: [1: 試合核が無ければ何もしない; 2: 両チームについて未適用の交代の予約があるかを見る; 3: 有れば印を付け、無ければ印を外す]
#   引数: []
#   戻り値: [void]
#   副作用: [両チームのメタ情報（SubstitutionGate.RESERVED_KEY）を変えます]
# }
func _sync_reserved_meta() -> void:
	if _kernel == null or _kernel._state == null:
		return
	var state: MatchState = _kernel._state
	for side: String in ["home", "away"]:
		var team: TeamState = state.home if side == "home" else state.away
		var has_reserve: bool = false
		for item: Dictionary in _reserved:
			if str(item["side"]) == side:
				has_reserve = true
		if has_reserve:
			team.set_meta(SubstitutionGate.RESERVED_KEY, true)
		elif team.has_meta(SubstitutionGate.RESERVED_KEY):
			team.remove_meta(SubstitutionGate.RESERVED_KEY)


# {
#   責務: [_check_command: 予約の受付の時に、命令の形と交代の決まり（予約を含む回数・同じ選手・同じ控え）を確かめます（局面は受付口が確かめます）]
#   処理: [1: 交代の指定が無い（空の payload）なら通す（引き渡しの時に理由付きで拒否する）; 2: 交代の指定があれば、既存の交代の検査で確かめる; 3: 未適用の予約を含めた回数・同じ退く選手・同じ入る選手を確かめる; 4: それ以外は通す]
#   引数: [command: 監督の命令の辞書（番号を含む）; _phase: 受付時の局面（未使用）]
#   戻り値: [Dictionary: ok（通ったか）・error（理由）]
#   副作用: [無し]
# }
func _check_command(command: Dictionary, _phase: String) -> Dictionary:
	if str(command.get("kind", "")) != ManagerHandover.KIND_SUBSTITUTION or _kernel == null or _kernel._state == null:
		return {"ok": true, "error": ""}
	var payload: Variant = command.get("payload", {})
	if not payload is Dictionary or (payload as Dictionary).is_empty():
		return {"ok": true, "error": ""}
	var request: Dictionary = ManagerHandover.substitution_request(command)
	var checked: Dictionary = SubstitutionGate.check(_kernel._state, request)
	if not (checked["ok"] as bool):
		return {"ok": false, "error": str(checked.get("reason", ""))}
	var conflict: String = _reservation_conflict(request, checked["team"] as TeamState)
	return {"ok": conflict.is_empty(), "error": conflict}


# {
#   責務: [_reservation_conflict: 新しい交代の予約が、未適用の予約と重ならず回数の上限を超えないかを返します]
#   処理: [1: 同じ側の未適用の予約の数を数える; 2: 同じ退く選手・同じ入る選手が未適用にあれば理由を返す; 3: 交代の回数と未適用の数の合計が上限以上なら理由を返す]
#   引数: [request: {team_side・out_player_id・in_player_id}; team: 対象のチーム]
#   戻り値: [String: 理由（問題が無ければ空）]
# }
func _reservation_conflict(request: Dictionary, team: TeamState) -> String:
	var side: String = str(request["team_side"])
	var count: int = 0
	for item: Dictionary in _reserved:
		if str(item["side"]) != side:
			continue
		count += 1
		if str(item["out_player_id"]) == str(request["out_player_id"]):
			return "同じ選手は二度交代できません（予約番号 %d と同じ退く選手）" % (item["id"] as int)
		if str(item["in_player_id"]) == str(request["in_player_id"]):
			return "同じ控えの選手は二度入れません（予約番号 %d と同じ入る選手）" % (item["id"] as int)
	if team.substitutions_used + count >= SubstitutionGate.MAX_SUBSTITUTIONS:
		return "交代は1チーム%d回までです（予約を含む。予約 %d 件・交代済み %d 回）" % [SubstitutionGate.MAX_SUBSTITUTIONS, count, team.substitutions_used]
	return ""


# {
#   責務: [handover_results: 試合核へ引き渡した予約の結果の一覧を返します（番号・種類・表示の名前・受理の真偽・理由を #171 の画面から読むため）]
#   処理: [1: 結果の一覧を複製して返す]
#   引数: []
#   戻り値: [Array[Dictionary]: 引き渡しの結果（適用順。一件ごとに id・kind・label・team・accepted・reason）]
# }
func handover_results() -> Array[Dictionary]:
	return _handover_results.duplicate(true)


# {
#   責務: [handed_over: #164 へ引き渡した予約の命令の一覧を返します（試合核への適用は #164 の担当）]
#   処理: [1: 引き渡し一覧の複製を返す]
#   引数: []
#   戻り値: [Array[Dictionary]: 引き渡した命令（引き渡し順）]
# }
func handed_over() -> Array[Dictionary]:
	return _handed.duplicate(true)


# {
#   責務: [advance_steps: 試合を指定の刻み数だけ進め、刻みごとに出来事の記録を読みます（窓で止まる時はそこで止め、止まった理由を残します）]
#   処理: [1: 止まった理由を空にする; 2: 開始前・失敗済み・終わった試合は進めない; 3: 窓で止まるなら理由を残して止まる; 4: 指定数まで STEP を送り、各刻みの後に記録器へ知らせる; 5: 試合核が拒否したら理由を残して止まる]
#   引数: [count: 進める刻みの上限数]
#   戻り値: [int: 実際に進めた刻み数（拒否・窓・終了で止まった時は少ない）]
#   副作用: [試合核の刻みを進めます（通常の STEP と同じ）。記録の内部の状態を更新します。止まった理由を残します]
# }
func advance_steps(count: int) -> int:
	_stall_reason = ""
	var taken: int = 0
	while taken < count and error.is_empty() and not is_finished():
		if _hold_now():
			_stall_reason = _hold_reason()
			break
		if not _kernel.apply({"kind": "STEP", "dt": MatchProtocol.values()["max_dt"] as float}):
			error = "刻み %d で拒否: %s" % [_steps + 1, _kernel.error]
			break
		_recorder.observe_step()
		_steps += 1
		taken += 1
	return taken


# {
#   責務: [advance_real: 実時間（1倍速の秒）に合わせて試合を進め、観戦と同じ待ち時間の扱いで刻みを送ります（窓で止まる時は送りません）]
#   処理: [1: 開始前・失敗済み・終わった試合なら進めない; 2: 記録つきの駆動部で実時間ぶんの STEP を送る（窓では駆動部が止まる）; 3: 駆動部の拒否は理由を残して止まる; 4: 一刻みも進まず窓で止まる時は止まった理由を残す]
#   引数: [real_dt: 前回からの実時間の秒; max_steps: 一回で送る刻みの上限]
#   戻り値: [int: 送った刻み数（拒否時は -1）]
#   副作用: [試合核の刻みを進めます。記録の内部の状態を更新します]
# }
func advance_real(real_dt: float, max_steps: int) -> int:
	_stall_reason = ""
	if not error.is_empty() or is_finished() or _driver == null:
		return 0
	var taken: int = _driver.advance(real_dt, max_steps)
	if taken < 0:
		error = "実時間の刻みで拒否: %s" % _kernel.error
		return taken
	if taken == 0 and is_held():
		_stall_reason = _hold_reason()
	return taken


# {
#   責務: [is_finished: 試合が終わったか（試合時計が終了したか、まだ開始していないか）を返します]
#   処理: [1: 試合核が無ければ真; 2: 試合核が再生中でなければ真]
#   引数: []
#   戻り値: [bool: 進められない（終わった・開始前）ならtrue]
# }
func is_finished() -> bool:
	return _kernel == null or not _kernel.is_playing()


# {
#   責務: [phase: 今の観戦の局面（試合前・試合中・中断・ハーフタイム・試合終了）を試合の状態から返します]
#   処理: [1: 開始前は試合前; 2: キックオフの前（時計が0で前半前）は試合前; 3: 試合状態から終了・再開の待ち・得点後の案内・ハーフタイムの案内の有無を読む; 4: MatchViewPolicy.phase_for で局面にする]
#   引数: []
#   戻り値: [String: 局面の名前]
# }
func phase() -> String:
	if _kernel == null or not _started:
		return MatchViewPolicy.PRE_MATCH
	var state: MatchState = _kernel._state
	var finished: bool = state.clock.state == "FULLTIME"
	if not finished and state.clock.game_time <= 0.0001 and not state.clock.halftime_done:
		return MatchViewPolicy.PRE_MATCH
	var halftime: bool = state.clock.banner == "HALF TIME" and state.clock.banner_timer > 0.0
	var waiting: bool = BoundaryRestartSystem.is_waiting(state) or SubstitutionGate.is_goal_banner(state)
	return MatchViewPolicy.phase_for(true, finished, waiting, halftime)


# {
#   責務: [finish_record: 試合の終わりの記録を作り、出来事の記録を閉じて返します（中断が来なかった予約はここで理由付きで閉じます）]
#   処理: [1: 作り終えていればその記録を返す; 2: 未適用の予約を理由付きで閉じる; 3: 試合核の出来事の記録を閉じる（走行距離などの終わりの記録）; 4: 記録器から記録を作って返す]
#   引数: []
#   戻り値: [MatchReplayRecord: 試合の記録（開始していなければ空の記録）]
#   副作用: [出来事の記録を閉じ、以後の刻みの読み取りを止めます。未適用の予約の一覧を閉じます]
# }
func finish_record() -> MatchReplayRecord:
	if _kernel == null or _recorder == null:
		return MatchReplayRecord.new()
	if _record != null:
		return _record
	close_unapplied_reservations()
	_kernel.finish_actions()
	_record = _recorder.finish()
	return _record


# {
#   責務: [result: 試合の結果の辞書を返します（支配率は記録の最終結果と同じ1つの計算を使う）]
#   処理: [1: 終わっていなければ空; 2: 記録を閉じ、得点・シュートを試合状態から、支配率を記録の最終結果から入れる; 3: 出来事を match_actions に入れる]
#   引数: []
#   戻り値: [Dictionary: 試合の結果（home_score・away_score・home_shots・away_shots・home_possession・away_possession・goal_scorers・game_time・engine_steps・fulltime・finish_reason・match_actions）]
# }
func result() -> Dictionary:
	if not is_finished() or _kernel == null:
		return {}
	var record: MatchReplayRecord = finish_record()
	var state: MatchState = _kernel._state
	return {"home_score": state.home.score, "away_score": state.away.score,
		"home_shots": state.home.shots, "away_shots": state.away.shots,
		"home_possession": record.final_result.get("home_possession", 0.0),
		"away_possession": record.final_result.get("away_possession", 0.0),
		"goal_scorers": state.goal_scorers.duplicate(true), "game_time": state.clock.game_time,
		"engine_steps": _steps, "fulltime": state.clock.state == "FULLTIME",
		"finish_reason": "fulltime" if state.clock.state == "FULLTIME" else "step_limit",
		"match_actions": _kernel.action_log().to_array() if _kernel.action_log() != null else []}


# {
#   責務: [kernel: 試合核を返します（表示の駆動に渡すための入口。試合を変える操作は試合核の入口だけで行います）]
#   処理: [1: 試合核を返す]
#   引数: []
#   戻り値: [MatchKernel: 作成済みの試合核（無ければ null）]
# }
func kernel() -> MatchKernel:
	return _kernel


# {
#   責務: [recorder: 出来事の記録器を返します（表示の駆動が刻みの後に読ませるため）]
#   処理: [1: 記録器を返す]
#   引数: []
#   戻り値: [ReplayRecorder: 記録器（開始前は null）]
# }
func recorder() -> ReplayRecorder:
	return _recorder
