# {
#   責務: [BoundaryRestartSystem: 境界イベントからの再開開始と、再開準備中の毎刻みの更新を受け持ちます]
#   フィールド: []
#   補足: [Pythonのupdate_loose_ballの場外分岐（y方向はstart_throw_in、x方向はstart_goal_line_restart）と、update_stepの「throw_in→restart」の順の更新に対応します。GOAL（得点）はGoalSystem.handle_goalで解決します。ball_contact（接触の成否）は未配線で、カーネルが従来どおり停止します]
# }
class_name BoundaryRestartSystem
extends RefCounted


# {
#   責務: [is_waiting: 再開準備中（試合時計を止め自由ボールを動かさない状態）かを返します]
#   処理: [1: throw_inが空でなければ準備中; 2: restartが空でなく、typeが空文字でなければ準備中（typeが空文字なのはキック開始後にapproachを残した残りです）]
#   引数: [state: 試合状態]
#   戻り値: [bool: 準備中ならtrue]
#   補足: [Pythonのrestart_waiting = throw_in_team is not None or bool(restart_type)に対応します。typeを持たない旧形の辞書も準備中として扱います]
# }
static func is_waiting(state: MatchState) -> bool:
	if not state.throw_in.is_empty():
		return true
	return not state.restart.is_empty() and state.restart.get("type", null) != ""


# {
#   責務: [can_resolve: 未解決の境界イベントがこのシステムで再開へ変換できるかを、状態を変えずに返します]
#   処理: [1: 境界が無ければtrue; 2: THROW_IN・GOAL_KICK・CORNER_KICK・GOALならtrue; 3: それ以外はfalse]
#   引数: [state: 試合状態]
#   戻り値: [bool: 変換できる（または境界が無い）ならtrue]
# }
static func can_resolve(state: MatchState) -> bool:
	return state.ball_boundary == null or state.ball_boundary.kind in ["THROW_IN", "GOAL_KICK", "CORNER_KICK", "GOAL"]


# {
#   責務: [resolve: 未解決の境界イベントを再開の開始へ変換します]
#   処理: [1: 境界が無ければtrue; 2: THROW_INならシュート結果を消し境界を空にしてstart_throw_in; 3: GOAL_KICKとCORNER_KICKならシュート結果を消し境界を空にしてstart_goal_line_restart; 4: GOALなら境界を空にしてhandle_goal（再開の準備は始めません。Pythonのreturnと同じ）; 5: それ以外は境界を残してfalse]
#   引数: [state: 試合状態; rng: 試合乱数]
#   戻り値: [bool: 境界が残っていなければtrue。未移行の種類ならfalse]
#   副作用: [ball_boundary・ボール・選手・throw_in・restart・目標位置・イベント・案内・restart_counts・score・goal_scorersを更新し、交代や戦術の適用・再配置で乱数を消費します]
# }
static func resolve(state: MatchState, rng: ObservedMatchRandom) -> bool:
	var event: BallBoundaryEvent = state.ball_boundary
	if event == null:
		return true
	if event.kind == "THROW_IN":
		# Pythonと同じく、スローインの開始前にシュート結果を消します。
		state.ball.shot_outcome = ""
		state.ball_boundary = null
		ThrowInSystem.start_throw_in(state, rng)
		return true
	if event.kind == "GOAL_KICK" or event.kind == "CORNER_KICK":
		# 種類はボールの位置と最後の接触者から開始関数が改めて決めます（検出と同じ式）。
		state.ball.shot_outcome = ""
		state.ball_boundary = null
		SetPieceSystem.start_goal_line_restart(state, rng)
		return true
	if event.kind == "GOAL":
		# 得点側は境界のチーム名（HOMEなら右ゴール側でホーム得点）で決まります。
		state.ball_boundary = null
		GoalSystem.handle_goal(state, state.home if event.side == "HOME" else state.away, rng)
		return true
	return false


# {
#   責務: [update: 再開準備中の一刻みを、スローイン・セットプレーの順で進めます]
#   処理: [1: 投げ手の居るthrow_inならupdate_throw_inを呼んでtrue; 2: typeが空でなくteamを持つrestartならupdate_set_pieceを呼んでtrue; 3: どちらでもなければfalse]
#   引数: [state: 試合状態; dt: 固定更新秒; rng: 試合乱数]
#   戻り値: [bool: 再開の更新を行ったらtrue。旧形の準備状態などはfalseで、呼び出し側が登録段階を使います]
#   副作用: [update_throw_in・update_set_pieceの副作用（選手・ボール・再開状態・予約キック・イベント・乱数）]
# }
static func update(state: MatchState, dt: float, rng: ObservedMatchRandom) -> bool:
	if state.throw_in.get("team") != null and state.throw_in.get("thrower") != null:
		ThrowInSystem.update_throw_in(state, dt, rng)
		return true
	if state.restart.get("type", "") is String and not (state.restart.get("type", "") as String).is_empty() and state.restart.get("team") != null:
		SetPieceSystem.update_set_piece(state, dt, rng)
		return true
	return false
