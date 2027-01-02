# {
#   責務: [MatchSetup: 初期名簿・試合開始状態とキックオフ配置を構成します]
#   フィールド: []
# }
class_name MatchSetup
extends RefCounted
## Match-local initial rosters/formation/kickoff, preserving reference draw order.


# {
#   責務: [create: 検証済み入力から未開始の試合状態を構成します]
#   処理: [1: 設定を独立状態へ保持します; 2: 両チームを順に構成します; 3: AIの交代を切るチームに印を付けます; 4: ホーム側の初期キックオフ配置を設定します]
#   引数: [input: 正式な試合入力; rng: 初期状態用の試合乱数]
#   戻り値: [MatchState: 元入力と座標を共有しない試合状態]
# }
static func create(input: Dictionary, rng: ObservedMatchRandom) -> MatchState:
	# 初期状態の構成だけを担当し、通常プレイの段階は実行しません。
	var source: Dictionary = input["repro_input"] as Dictionary
	var teams: Dictionary = source["teams"] as Dictionary
	var settings: Dictionary = source["settings"] as Dictionary
	var state: MatchState = MatchState.new()
	state.max_steps = settings["max_steps"] as int
	state.venue_mode = settings["venue_mode"] as String
	state.ai_rethink_multiplier = settings["ai_rethink_multiplier"] as float
	# 任意の設定: 前半終了の案内を、利用者が続ける（RESUME）まで止めます（無い時は従来どおり2.4秒で自動再開）。
	state.clock.set_meta("hold_half_time", settings.get("hold_half_time", false) as bool)
	state.home = TeamState.new(teams["home"] as Dictionary, "HOME", 1, rng)
	state.away = TeamState.new(teams["away"] as Dictionary, "AWAY", -1, rng)
	# 任意の設定: AIの交代を動かさないチームに印を付けます（監督が観戦する側の既定は動かす）。
	for side_value: Variant in settings.get("ai_substitution_off", []) as Array:
		var off_team: TeamState = state.home if str(side_value) == "home" else state.away
		off_team.set_meta(SubstitutionGate.AI_OFF_KEY, true)
	apply_venue_roles(state)
	reset_positions(state, state.home, rng)
	return state


# {
#   責務: [apply_venue_roles: 会場区分から両チームの会場役割を決め、所属する全選手の身体状態へ写します]
#   処理: [1: 会場区分が未知ならHOMEとして state.venue_mode へ書く（Pythonの既定と同じ）; 2: HOMEならhome=HOME・away=AWAY、AWAYならhome=AWAY・away=HOME、それ以外は両方NEUTRAL; 3: 両チームの全選手の body.venue_role をチームの値へ写す]
#   引数: [state: 両チームを持つ試合状態]
#   戻り値: [void]
#   副作用: [state.venue_mode・両チームのvenue_role・全選手のbody.venue_roleを書き換えます。乱数は使いません]
#   補足: [Pythonのmatch_engineのvenue_mode分岐と同じ規則です。試合の開始時の再設定（reset_roster）も同じ値を写します]
# }
static func apply_venue_roles(state: MatchState) -> void:
	if not ["HOME", "AWAY", "NEUTRAL"].has(state.venue_mode):
		state.venue_mode = "HOME"
	if state.venue_mode == "HOME":
		state.home.venue_role = "HOME"
		state.away.venue_role = "AWAY"
	elif state.venue_mode == "AWAY":
		state.home.venue_role = "AWAY"
		state.away.venue_role = "HOME"
	else:
		state.home.venue_role = "NEUTRAL"
		state.away.venue_role = "NEUTRAL"
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			player.body.venue_role = team.venue_role


# {
#   責務: [start: 試合開始時の名簿・判断時刻・通知と配置を設定します]
#   処理: [1: 両名簿と監督・選手の判断タイマーを作り直し、得点者の履歴を空にします; 2: 時計をプレイ状態へ変えて開始通知を追加します; 3: キックオフ位置を再設定します]
#   引数: [state: 初期化済み試合状態; rng: Pythonと同じ順で取得する試合乱数]
#   戻り値: [void: 開始直後の状態へ更新します]
# }
static func start(state: MatchState, rng: ObservedMatchRandom) -> void:
	# 構築時の抽選を使い回さず、参照実装と同じ開始時の順序で更新します。
	for team: TeamState in [state.home, state.away]:
		team.reset_roster(rng)
		team.reset_manager_state()
		team.manager_next_review = 150.0 + rng.uniform(0.0, 90.0)
		for player: PlayerState in team.players:
			player.personal_tactic_timer = rng.uniform(1.5, 4.0)
	state.goal_scorers.clear()
	state.clock.state = "PLAYING"
	state.clock.banner = "KICK OFF"
	state.clock.banner_timer = 2.8
	state.events.append("キックオフ！", state.clock)
	reset_positions(state, state.home, rng)


# {
#   責務: [reset_positions: 準備状態を解除して全選手とボールをキックオフへ再配置します]
#   処理: [1: 再開・予約キック・未解決の検出・セットプレー目標・コーナー局面・レフェリー動作を解除します; 2: 全選手を初期配置へ戻します; 3: FWを優先して中央に近い保持者を選びます; 4: ボールの飛行を解除して保持を設定します]
#   引数: [state: 配置を更新する試合状態; kickoff_team: キックオフする側; rng: 徘徊タイマー用の試合乱数]
#   戻り値: [void: スコアと時計・選手のスタミナは維持します]
# }
static func reset_positions(state: MatchState, kickoff_team: TeamState, rng: ObservedMatchRandom) -> void:
	# 構造化の記録: キックオフで届くのを待つパスは、プレーが切れたものとして消します。
	MatchActionRecorder.end_play(state)
	# 古い再開や未解決の接触を、再配置後へ持ち越しません。
	state.restart.clear()
	state.throw_in.clear()
	state.pending_kick.clear()
	state.ball_boundary = null
	state.ball_contact = null
	# セットプレー目標・コーナー局面・レフェリー動作もPythonと同じく解除します（restartの経過秒と停止秒はrestartごと消えます）。
	state.set_piece_targets.clear()
	CornerPhaseSystem.clear_corner_context(state)
	state.referee_active = false
	state.referee_card = ""
	state.referee_player = null
	for team: TeamState in [state.home, state.away]:
		for player: PlayerState in team.players:
			player.reset_position(rng)
	var field: Array = (MatchProtocol.values()["kernel"] as Dictionary)["field"] as Array
	var center_x: float = (field[0] as float) + (field[2] as float) / 2.0
	var center_y: float = (field[1] as float) + (field[3] as float) / 2.0
	var candidates: Array[PlayerState] = []
	# FWがいない合法な編成でも、フィールド選手を保持者の候補にできます。
	for player: PlayerState in kickoff_team.players:
		if (player.definition.slot as Array)[0] == "FW":
			candidates.append(player)
	if candidates.is_empty():
		for player: PlayerState in kickoff_team.players:
			if (player.definition.slot as Array)[0] != "GK":
				candidates.append(player)
	if candidates.is_empty():
		candidates = kickoff_team.players.duplicate()
	var owner: PlayerState = candidates[0]
	# 同距離は元の名簿順を維持し、追加の乱数を消費しません。
	var nearest: float = INF
	for player: PlayerState in candidates:
		var distance: float = pow(player.position.x - center_x, 2) + pow(player.position.y - center_y, 2)
		if distance < nearest:
			nearest = distance
			owner = player
	owner.position.set_values(center_x - kickoff_team.direction * 12, center_y)
	# ボールの飛行を解除した後で、キックオフの保持者とオフセットを設定します。
	owner.command = "KEEP_BALL"
	state.decision_timer = 0.8
	PlayerBodySystem.issue_action(owner, "KEEP_BALL", [center_x, center_y], 0.6, true)
	PlayerBodySystem.set_movement(owner, "IDLE")
	state.ball.position.set_values(center_x, center_y, 4.0)
	state.ball.velocity.set_values(0, 0)
	BallPossessionSystem.reset_flight(state.ball, center_x, center_y)
	state.ball.owner = owner
	state.ball.last_touch = owner
	state.ball.control_offset = kickoff_team.direction * 10.0
	state.ball.control_offset_y = 0.0
