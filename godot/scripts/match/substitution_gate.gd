# {
#   責務: [SubstitutionGate: 監督の交代（退く選手と入る選手のID）を、試合が止まっている窓で受け付け、既存の交代の処理（SubstitutionSystem）へ渡して受理か拒否の理由を返します]
#   フィールド: [AI_OFF_KEY: 監督の試合でAIの交代を動かさないチームのメタ情報の名前（true の時 AI は交代を書きません）; RESERVED_KEY: 監督の交代の予約が今あるチームのメタ情報の名前（true の時 AI の交代の待ちを残します）; UNAVAILABLE_KEY: 控えの記録で怪我・出場停止の理由を入れる項目の名前（空でなければ入れません）; MAX_SUBSTITUTIONS: 1チームの交代の上限; SIDES: 受け付けるチームの側]
#   補足: [窓はハーフタイムの案内の間・中断（再開待ち）・得点後の案内の間の三つです。試合前（キックオフの前）は交代を受け付けず、メンバーの変更で選び直します。試合中・終了後・開始前は拒否します。回数・控え・退場・一度退いた選手の決まりは check で確かめ、GKは既存の処理どおり退く選手の席の役割を控えが引き継ぎます。拒否した時は何も変えません]
# }
class_name SubstitutionGate
extends RefCounted

const SIDES: Array[String] = ["home", "away"]
const AI_OFF_KEY: String = "ai_substitution_off"
const RESERVED_KEY: String = "manager_substitution_reserved"
const UNAVAILABLE_KEY: String = "unavailable_reason"
const MAX_SUBSTITUTIONS: int = 3


# {
#   責務: [apply: 監督の交代の一件を窓と決まりの順に確かめ、通った時だけ既存の交代の処理で入れ替えます]
#   処理: [1: 側を確かめる; 2: 今の窓を求め、止まっていなければ拒否する。試合前（PRE_MATCH）は理由を「メンバーの変更で選び直す」にして拒否する; 3: check で退く選手・入る選手・回数を確かめる; 4: 既存の交代の処理で入れ替える; 5: 監督の交代を優先し、そのチームのAIの交代の待ちを外す]
#   引数: [state: 試合状態; started: 試合が開始済みか; request: {team_side・out_player_id・in_player_id}; rng: 試合の乱数（交代で入る選手の作成に使う）]
#   戻り値: [Dictionary: accepted（受理の真偽）・changed（変わったか）・reason（拒否の理由。受理時は空）・window（判定した窓。拒否で判定できない時は空）・team_side・out_player_id・in_player_id]
#   副作用: [受理の時だけ、選手・控え・交代の回数・出場の記録・イベントを変えます。拒否では何も変えません]
# }
static func apply(state: MatchState, started: bool, request: Dictionary, rng: ObservedMatchRandom) -> Dictionary:
	var window: String = window_of(state, started)
	if window.is_empty():
		return _reject(window_error(state, started), "")
	if window == "PRE_MATCH":
		return _reject("試合前はメンバーの変更で選び直してください（交代は試合の中断で行います）", window)
	var checked: Dictionary = check(state, request)
	if not (checked["ok"] as bool):
		return _reject(str(checked["reason"]), window)
	var team: TeamState = checked["team"] as TeamState
	var out_id: String = str(request["out_player_id"])
	var in_id: String = str(request["in_player_id"])
	rng.purpose = "manager_substitution"
	if not SubstitutionSystem.execute_substitution(state, team, checked["outgoing"] as PlayerState, checked["reserve"] as Dictionary, rng):
		return _reject("交代を実行できませんでした", window)
	# 監督の交代が入ったので、同じチームのAIの交代の待ちは外します（同じ選手を二重に替えないため）。
	team.pending_substitution = null
	return {"accepted": true, "changed": true, "reason": "", "window": window, "team_side": str(request["team_side"]), "out_player_id": out_id, "in_player_id": in_id}


# {
#   責務: [check: 交代の指定が既存の決まりに合うかを、窓に関係なく確かめます（予約の検証と実行の前の検査で使います）]
#   処理: [1: 側とIDの形を確かめる; 2: チームの回数が上限未満か確かめる; 3: 退く選手が場に居て退場していないか確かめる（一度退いた選手は理由を分ける）; 4: 入る選手が控えに居るか確かめる（一度退いた選手は理由を分ける）; 5: 入る選手が怪我・出場停止でないか確かめる]
#   引数: [state: 試合状態; request: {team_side・out_player_id・in_player_id}]
#   戻り値: [Dictionary: ok（通ったか）・reason（理由。通った時は空）・team・outgoing（退く選手）・reserve（入る選手の控えの記録）]
#   副作用: [無し（試合の状態を変えません）]
# }
static func check(state: MatchState, request: Dictionary) -> Dictionary:
	var side: String = str(request.get("team_side", ""))
	if not SIDES.has(side):
		return _check_reject("team_sideが不正です")
	var out_id: String = str(request.get("out_player_id", ""))
	var in_id: String = str(request.get("in_player_id", ""))
	if out_id.is_empty() or in_id.is_empty():
		return _check_reject("退く選手と入る選手を指定してください")
	var team: TeamState = state.home if side == "home" else state.away
	if team.substitutions_used >= MAX_SUBSTITUTIONS:
		return _check_reject("交代は1チーム%d回までです" % MAX_SUBSTITUTIONS)
	var outgoing: PlayerState = _player_with_id(team.players, out_id)
	if outgoing == null:
		if _player_with_id(team.substituted_out, out_id) != null:
			return _check_reject("一度退いた選手は戻れません: " + out_id)
		return _check_reject("退く選手が場に居ません: " + out_id)
	if outgoing.sent_off:
		return _check_reject("退場した選手は替えられません: " + out_id)
	var reserve: Dictionary = _reserve_with_id(team.bench, in_id)
	if reserve.is_empty():
		if _player_with_id(team.substituted_out, in_id) != null:
			return _check_reject("一度退いた選手は戻れません: " + in_id)
		return _check_reject("入る選手が控えに居ません: " + in_id)
	var unavailable: String = str(reserve.get(UNAVAILABLE_KEY, ""))
	if not unavailable.is_empty():
		return _check_reject("怪我・出場停止の選手は入れません: %s（%s）" % [in_id, unavailable])
	return {"ok": true, "reason": "", "team": team, "outgoing": outgoing, "reserve": reserve}


# {
#   責務: [window_of: 今の試合で交代を受け付ける窓の名前を返します（止まっている時だけ窓が開きます）]
#   処理: [1: 開始前は空; 2: 終了後は空; 3: キックオフ前の案内の間（時計が0で前半前）は PRE_MATCH; 4: ハーフタイムの案内の間は HALF_TIME; 5: 再開待ち（中断）と得点後の案内の間は STOPPAGE; 6: それ以外は空]
#   引数: [state: 試合状態; started: 試合が開始済みか]
#   戻り値: [String: PRE_MATCH・HALF_TIME・STOPPAGE のいずれか。窓が閉じている時は空文字]
# }
static func window_of(state: MatchState, started: bool) -> String:
	if not started or state == null:
		return ""
	if state.clock.state == "FULLTIME":
		return ""
	if state.clock.game_time <= 0.0001 and not state.clock.halftime_done:
		return "PRE_MATCH"
	if state.clock.halftime_done and state.clock.banner == "HALF TIME" and state.clock.banner_timer > 0.0:
		return "HALF_TIME"
	if BoundaryRestartSystem.is_waiting(state) or is_goal_banner(state):
		return "STOPPAGE"
	return ""


# {
#   責務: [is_goal_banner: 得点後の案内（GOAL）が出ていて、その残り時間があるかを返します（得点後の再開の待ちとして扱うため）]
#   処理: [1: 試合状態が無ければ偽; 2: 案内の文字が GOAL で始まり残り時間が正なら真]
#   引数: [state: 試合状態]
#   戻り値: [bool: 得点後の案内の間なら真]
# }
static func is_goal_banner(state: MatchState) -> bool:
	if state == null:
		return false
	return state.clock.banner.begins_with("GOAL") and state.clock.banner_timer > 0.0


# {
#   責務: [window_error: 窓が閉じている時の拒否の理由を返します]
#   処理: [1: 開始前なら開始の理由; 2: 終了後なら終了の理由; 3: それ以外は試合が動いている理由]
#   引数: [state: 試合状態; started: 試合が開始済みか]
#   戻り値: [String: 拒否の理由]
# }
static func window_error(state: MatchState, started: bool) -> String:
	if not started:
		return "試合が始まっていないため交代できません"
	if state.clock.state == "FULLTIME":
		return "試合は終了しているため交代できません"
	return "試合が動いている間は交代できません（次の中断で引き渡します）"


# {
#   責務: [_player_with_id: 選手の一覧から判断IDが一致する選手を返します]
#   処理: [1: 一覧を順に見て、選手のメタ情報の判断IDが一致したものを返す; 2: 無ければ null]
#   引数: [players: 選手の一覧（PlayerStateの配列）; player_id: 判断ID]
#   戻り値: [PlayerState: 一致した選手（無ければ null）]
# }
static func _player_with_id(players: Array, player_id: String) -> PlayerState:
	for item: Variant in players:
		var player: PlayerState = item as PlayerState
		if player != null and str(player.get_meta(JudgementTable.PLAYER_META_KEY, "")) == player_id:
			return player
	return null


# {
#   責務: [_reserve_with_id: 控えの記録の一覧から判断IDが一致する記録を返します]
#   処理: [1: 一覧を順に見て、記録の判断IDが一致したものを返す; 2: 無ければ空の辞書]
#   引数: [bench: 控えの記録の配列; reserve_id: 判断ID]
#   戻り値: [Dictionary: 一致した控えの記録（無ければ空）]
# }
static func _reserve_with_id(bench: Array, reserve_id: String) -> Dictionary:
	for item: Variant in bench:
		var record: Dictionary = item as Dictionary
		if record != null and str(record.get(TeamState.BENCH_ID_KEY, "")) == reserve_id:
			return record
	return {}


# {
#   責務: [_reject: 拒否の戻り値を作ります（何も変えていないことを示す）]
#   引数: [reason: 拒否の理由; window: 判定した窓（空なら窓が閉じている）]
#   戻り値: [Dictionary: accepted=false・changed=false・reason・window]
# }
static func _reject(reason: String, window: String) -> Dictionary:
	return {"accepted": false, "changed": false, "reason": reason, "window": window, "team_side": "", "out_player_id": "", "in_player_id": ""}


# {
#   責務: [_check_reject: 検査の失敗の戻り値を作ります]
#   引数: [reason: 拒否の理由]
#   戻り値: [Dictionary: ok=false・reason]
# }
static func _check_reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
