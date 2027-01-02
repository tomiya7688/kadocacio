# {
#   責務: [TacticsCommandGate: 監督の戦術の変更（SET_TACTICS・SET_MARK_TARGET・SET_ROLE）を、許された窓と版で受け付けて試合の表へ反映します]
#   フィールド: [SIDES: 受け付けるチームの側; COMMAND_FIELDS: 命令ごとに変えてよい項目; SUBSTITUTION_FIELDS: 交代の停止の間に変えてよい項目]
#   補足: [窓は PRE_MATCH（開始前）・HALF_TIME（前半終了の案内の間）・STOPPAGE_SUBSTITUTION（交代が成立した再開待ちの間）の三つです。PLAYING・MATCH_ENDEDは拒否します。拒否した時は何も変えません。乱数は使いません]
# }
class_name TacticsCommandGate
extends RefCounted

const SIDES: Array[String] = ["home", "away"]
const SUBSTITUTION_FIELDS: Array[String] = ["attack_mentality", "pressing", "role_overrides"]
const COMMAND_FIELDS: Dictionary = {
	"SET_TACTICS": ["formation_id", "attack_mentality", "defensive_line", "width", "pressing", "tempo"],
	"SET_MARK_TARGET": ["key_opponent_player_id", "marking_mode"],
	"SET_ROLE": ["role_overrides"],
}


# {
#   責務: [apply: 戦術の変更の一件を窓・版・検査の順に確かめ、通った時だけ試合へ反映します]
#   処理: [1: 要求の形（側・命令・版・項目）を検査する; 2: 今の窓を求め、命令が許されるか確かめる; 3: 版が一致するか確かめる; 4: 変更後の辞書を作り、検査と名簿の照合と表の作成を行う; 5: 変わった時だけ表・版・選手の係数を付け替え、記録を残す]
#   引数: [state: 試合状態; started: 試合が開始済みか; request: {team_side・command・expected_revision・fields}]
#   戻り値: [Dictionary: accepted（受理の真偽）・changed（中身が変わったか）・reason（拒否の理由。受理時は空）・new_revision（変更後の版）・effective_phase（判定した窓）・event_id（記録の番号。記録が無い時は0）]
#   副作用: [受理で変わった時だけ、チームの戦術の辞書・版・表・選手の係数・形状のキャッシュ・試合の記録を書き換えます。拒否では何も書き換えません]
# }
static func apply(state: MatchState, started: bool, request: Dictionary) -> Dictionary:
	var side: String = str(request.get("team_side", ""))
	if not SIDES.has(side):
		return _reject("team_sideが不正です", 0, "")
	var team: TeamState = state.home if side == "home" else state.away
	var opponent: TeamState = state.away if side == "home" else state.home
	var current_revision: int = team.get_meta(MatchTacticsTable.REVISION_KEY, 0) as int
	var phase: String = phase_of(state, started, team)
	var command: String = str(request.get("command", ""))
	if not COMMAND_FIELDS.has(command):
		return _reject("未知の命令です: " + command, current_revision, phase)
	var fields: Variant = request.get("fields")
	if not fields is Dictionary:
		return _reject("fieldsは辞書にしてください", current_revision, phase)
	var window_error: String = _window_error(phase, command, fields as Dictionary)
	if not window_error.is_empty():
		return _reject(window_error, current_revision, phase)
	var expected: Variant = request.get("expected_revision")
	if not (expected is int or expected is float) or int(expected as float) != current_revision:
		return _reject("版が一致しません（古い更新）", current_revision, phase)
	var current_payload: Dictionary = team.get_meta(MatchTacticsTable.PAYLOAD_KEY, {}) as Dictionary
	var merged: Dictionary = merge(current_payload, command, fields as Dictionary)
	if merged.is_empty():
		return _reject("項目の値が不正です", current_revision, phase)
	var normalized: Dictionary = MatchTacticsTable.normalize(merged)
	if not (normalized["ok"] as bool):
		return _reject(str(normalized["error"]), current_revision, phase)
	var payload: Dictionary = normalized["payload"] as Dictionary
	# 陣形が変わる時だけ、先発の配置を計画します（書き換えは受理が決まってから）。役割は配置後の値で確かめます。
	# 表がまだ無い最初の変更は、標準の戦術（全部0）を基準にします。標準と同じ変更は「変更なし」です。
	var old_payload: Dictionary = team.get_meta(MatchTacticsTable.PAYLOAD_KEY, MatchTacticsTable.normalize({})["payload"]) as Dictionary
	var formation_changed: bool = str(payload.get("formation_id", "")) != str(old_payload.get("formation_id", ""))
	var planned: Dictionary = TacticsFormation.plan(team.formation_cells(), str(payload.get("formation_id", "")) if formation_changed else "")
	if not (planned["ok"] as bool):
		return _reject(str(planned["error"]), current_revision, phase)
	var starter_roles: Dictionary = team.seat_roles_for_cells(planned["cells"] as Array)
	var roster_error: String = MatchTacticsTable.check_roster(payload, team.live_roster_ids(), opponent.live_roster_ids(), starter_roles)
	if not roster_error.is_empty():
		return _reject(roster_error, current_revision, phase)
	var built: Dictionary = MatchTacticsTable.build(payload, starter_roles)
	if not (built["ok"] as bool):
		return _reject(str(built["error"]), current_revision, phase)
	if payload == old_payload:
		return {"accepted": true, "changed": false, "reason": "", "new_revision": current_revision, "effective_phase": phase, "event_id": 0}
	# ここから先は受理です。表・版・選手の係数・形状のキャッシュをまとめて付け替えます。
	MatchTacticsTable.attach(team, built["table"] as MatchTacticsTable, payload, current_revision + 1)
	# 陣形が変わった時だけ、先発の定義の配置を書き換え、ゾーンの順番を作り直します（試合の選手は定義を参照します）。
	if formation_changed:
		team.apply_formation_cells(planned["cells"] as Array)
	if state.shape_position_cache != null:
		(state.shape_position_cache as Dictionary).clear()
	var event_id: int = 0
	if started:
		state.events.append("監督の戦術変更（%s）" % _phase_label(phase), state.clock)
		event_id = state.events.last_sequence()
	return {"accepted": true, "changed": true, "reason": "", "new_revision": current_revision + 1, "effective_phase": phase, "event_id": event_id}


# {
#   責務: [phase_of: 今の試合の窓（戦術を変えてよい時間帯）を返します]
#   処理: [1: 開始前ならPRE_MATCH; 2: 終了ならMATCH_ENDED; 3: 前半終了の案内の間ならHALF_TIME; 4: 再開待ちで、このチームに交代の記録があればSTOPPAGE_SUBSTITUTION; 5: それ以外はPLAYING]
#   引数: [state: 試合状態; started: 開始済みか; team: 対象のチーム]
#   戻り値: [String: 窓の名前]
# }
static func phase_of(state: MatchState, started: bool, team: TeamState) -> String:
	if not started:
		return "PRE_MATCH"
	if state.clock.state == "FULLTIME":
		return "MATCH_ENDED"
	if state.clock.halftime_done and state.clock.banner == "HALF TIME" and state.clock.banner_timer > 0.0:
		return "HALF_TIME"
	if BoundaryRestartSystem.is_waiting(state) and team.get_meta(MatchTacticsTable.SUBSTITUTION_KEY, false) as bool and _stoppage_allows_substitution(state):
		return "STOPPAGE_SUBSTITUTION"
	return "PLAYING"


# {
#   責務: [_stoppage_allows_substitution: 今の再開待ちが、交代の停止の窓を開く種類かを返します]
#   処理: [1: スローインの投げ手が居れば真; 2: ゴールキック・コーナーキックの再開なら真; 3: それ以外（フリーキック・PK・その他）は偽]
#   引数: [state: 試合状態]
#   戻り値: [bool: 窓を開いてよい停止ならtrue]
#   補足: [ボールが場外へ出た停止だけを対象にします（ファウルによる停止では開きません）。得点後は再開待ちにならないので開きません]
# }
static func _stoppage_allows_substitution(state: MatchState) -> bool:
	if not state.throw_in.is_empty():
		return true
	return str(state.restart.get("type", "")) in ["GOAL_KICK", "CORNER_KICK"]


# {
#   責務: [_window_error: 今の窓で、この命令と項目が許されるかを返します]
#   処理: [1: PRE_MATCHとHALF_TIMEは全部許す; 2: STOPPAGE_SUBSTITUTIONは交代で変わる項目だけ許す（マークは拒否）; 3: それ以外は拒否する]
#   引数: [phase: 窓; command: 命令; fields: 変える項目]
#   戻り値: [String: 拒否の理由（許された時は空文字）]
# }
static func _window_error(phase: String, command: String, fields: Dictionary) -> String:
	if phase == "PRE_MATCH" or phase == "HALF_TIME":
		for key: Variant in fields.keys():
			if not (COMMAND_FIELDS[command] as Array).has(str(key)):
				return "この命令では変えられない項目です: " + str(key)
		return ""
	if phase == "STOPPAGE_SUBSTITUTION":
		if command == "SET_MARK_TARGET":
			return "交代の停止の間はマークを変えられません"
		for key: Variant in fields.keys():
			if not SUBSTITUTION_FIELDS.has(str(key)):
				return "交代の停止の間は変えられない項目です: " + str(key)
		return ""
	return "窓が閉じています: " + phase


# {
#   責務: [merge: 現在の戦術の辞書に命令の項目を重ねた辞書を作ります（役割は選手ごとに重ね、空の役割で外します）。試合中の変更と試合前の保存の両方が使います]
#   処理: [1: 現在の辞書を複製し、空なら既定値を使う; 2: 項目を上書きする; 3: 役割の辞書は選手ごとに足し引きする]
#   引数: [current: 現在の検査済みの戦術の辞書（空なら既定値）; command: 命令（COMMAND_FIELDSの名前）; fields: 変える項目]
#   戻り値: [Dictionary: 重ねた後の辞書（形式が不正な時は空）]
#   副作用: [無し（引数の辞書は変えません）]
# }
static func merge(current: Dictionary, command: String, fields: Dictionary) -> Dictionary:
	var merged: Dictionary = (MatchTacticsTable.normalize({})["payload"] as Dictionary) if current.is_empty() else current.duplicate(true)
	for key: Variant in fields.keys():
		if str(key) == "role_overrides":
			var overrides: Variant = fields[key]
			if not overrides is Dictionary:
				return {}
			var table: Dictionary = (merged.get("role_overrides", {}) as Dictionary).duplicate(true)
			for player_id: Variant in (overrides as Dictionary).keys():
				var role: Variant = (overrides as Dictionary)[player_id]
				if role is String and (role as String).is_empty():
					table.erase(str(player_id))
				else:
					table[str(player_id)] = role
			merged["role_overrides"] = table
		else:
			merged[str(key)] = fields[key]
	return merged


# {
#   責務: [_reject: 拒否の戻り値を作ります（何も変えていないことを示す）]
#   引数: [reason: 理由; revision: 今の版; phase: 判定した窓]
#   戻り値: [Dictionary: accepted=false と理由・版・窓]
# }
static func _reject(reason: String, revision: int, phase: String) -> Dictionary:
	return {"accepted": false, "reason": reason, "new_revision": revision, "effective_phase": phase, "event_id": 0}


# {
#   責務: [_phase_label: 窓の名前を記録用の日本語にします]
#   引数: [phase: 窓の名前]
#   戻り値: [String: 記録に書く名前]
# }
static func _phase_label(phase: String) -> String:
	match phase:
		"PRE_MATCH":
			return "試合前"
		"HALF_TIME":
			return "ハーフタイム"
		"STOPPAGE_SUBSTITUTION":
			return "交代の停止中"
	return phase
