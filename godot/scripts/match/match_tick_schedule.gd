# {
#   責務: [MatchTickSchedule: Pythonのupdate_step（通常更新）の処理順を、Godotカーネルの段階（players・decisions・ball）へ配線します]
#   フィールド: [_steps: 順序付きの処理一覧（name・stage・call・issue）; _stage_names: 段階名の固定順]
#   補足: [移植済みの処理だけを登録します。未移植の処理は空の関数で埋めず、未配線の一覧として返し、一つでも残る間はregisterが全段階の登録を拒否します。Pythonの時計系タイマーの減算は、バナー・再開準備中も毎刻み動きますが、カーネルは通常更新の段階だけを呼ぶため、ここでは通常更新中のみ減算します]
# }
class_name MatchTickSchedule
extends RefCounted

const STAGES: Array[String] = ["players", "decisions", "ball"]

var _steps: Array = []


# {
#   責務: [default_steps: Pythonのupdate_stepの順に並べた処理一覧を返します]
#   処理: [1: 順に タイマー減算・manager_ai・保持加算・保持停滞・動的状態・縦移動・移動・タックル・衝突・切り返し・保持者の判断・予約キック・ルーズボール・空中ジャンプを並べる; 2: 未移植はcallを空のCallableにして移行Issueを付ける; 3: ルーズボールは接触の解決器を接続したLooseBallSystemの呼出し; 4: 保持停滞・動的状態・縦移動はDynamicStateSystem、移動はMovementSystem（#130）]
#   引数: []
#   戻り値: [Array: {name, stage, call, issue}の配列。callが無効な項目が未配線]
# }
static func default_steps() -> Array:
	return [
		_step("tick_timers", "players", Callable(MatchTickSchedule, "_tick_timers"), ""),
		_step("update_manager_ai", "players", Callable(ManagerAiSystem, "update"), ""),
		_step("add_possession", "players", Callable(MatchTickSchedule, "_add_possession"), ""),
		_step("update_possession_stagnation", "players", Callable(DynamicStateSystem, "update_possession_stagnation"), ""),
		_step("update_dynamic_player_states", "players", Callable(DynamicStateSystem, "update_dynamic_player_states"), ""),
		_step("update_vertical_motion", "players", Callable(DynamicStateSystem, "update_vertical_motion"), ""),
		_step("update_player_movement", "players", Callable(MovementSystem, "update_player_movement"), ""),
		_step("try_tackles", "players", Callable(MatchTickSchedule, "_try_tackles"), ""),
		_step("resolve_player_collisions", "players", Callable(MatchTickSchedule, "_resolve_collisions"), ""),
		_step("enforce_goal_line_cutback", "players", Callable(MatchTickSchedule, "_enforce_cutback"), ""),
		_step("update_owner_decision", "decisions", Callable(MatchTickSchedule, "_owner_decision"), ""),
		# 予約キックは PendingKickApplySystem.update で進め、解放まで適用します（Python の update_pending_kick）。
		_step("update_pending_kick", "decisions", Callable(PendingKickApplySystem, "update"), ""),
		_step("update_loose_ball", "ball", Callable(LooseBallSystem.shared(), "update"), ""),
		_step("consider_aerial_jumps", "ball", Callable(MatchTickSchedule, "_aerial_jumps"), ""),
	]


# {
#   責務: [unwired: 一覧のうち未移植（callが無効）の処理を順に返します]
#   処理: [1: callが無効な項目の名前と移行Issueを集める]
#   引数: [steps: 処理一覧]
#   戻り値: [Array: {name, issue}の配列。空なら全て配線済み]
# }
static func unwired(steps: Array) -> Array:
	var result: Array = []
	for item: Variant in steps:
		var step: Dictionary = item as Dictionary
		if not (step["call"] as Callable).is_valid():
			result.append({"name": step["name"], "issue": step["issue"]})
	return result


# {
#   責務: [register: 全処理が配線済みの時だけ、段階ごとの呼出しをカーネルへ登録します]
#   処理: [1: 未配線が残るなら何も登録せず、kernelのerrorへ名前を書いて拒否; 2: 段階ごとに順序を保つ呼出しを登録]
#   引数: [kernel: 登録先のカーネル; steps: 処理一覧（省略時は既定の順序）]
#   戻り値: [bool: 登録できたらtrue。未配線や登録失敗はfalse]
#   副作用: [kernelの登録段階とerrorを更新します]
# }
static func register(kernel: MatchKernel, steps: Array = []) -> bool:
	var list: Array = default_steps() if steps.is_empty() else steps
	var missing: Array = unwired(list)
	if not missing.is_empty():
		var names: PackedStringArray = PackedStringArray()
		for item: Variant in missing:
			names.append((item as Dictionary)["name"] as String)
		kernel.error = "unwired simulation steps: " + ", ".join(names)
		return false
	var schedule: MatchTickSchedule = MatchTickSchedule.new()
	schedule._steps = list
	for stage: String in STAGES:
		if not kernel.register_system(stage, Callable(schedule, "_run_stage").bind(stage)):
			return false
	return true


# {
#   責務: [_step: 処理一覧の一項目を作ります]
#   処理: [1: 辞書へまとめる]
#   引数: [name: Pythonの関数名; stage: 段階名; call: (state, dt, rng)形の呼出し。未移植なら無効; issue: 未移植の移行Issue]
#   戻り値: [Dictionary: 一項目]
# }
static func _step(name: String, stage: String, call: Callable, issue: String) -> Dictionary:
	return {"name": name, "stage": stage, "call": call, "issue": issue}


# {
#   責務: [_run_stage: 一段階に属する処理を一覧の順に呼びます]
#   処理: [1: decisionsとball段階は、再開準備に入っていたら何もしない（Pythonのrestart_type早期return）; 2: 段階の項目を順に呼ぶ]
#   引数: [state: 試合状態; dt: 経過秒; rng: 試合専用乱数; stage: bindで渡された段階名]
#   戻り値: [void]
#   副作用: [呼んだ処理が試合状態と乱数を更新します]
# }
func _run_stage(state: MatchState, dt: float, rng: Object, stage: String) -> void:
	if stage != "players" and BoundaryRestartSystem.is_waiting(state):
		return
	for item: Variant in _steps:
		var step: Dictionary = item as Dictionary
		if step["stage"] == stage:
			(step["call"] as Callable).call(state, dt, rng)


# {
#   責務: [_tick_timers: Pythonのupdate_stepの冒頭と同じ式で時計系タイマーを減算します]
#   処理: [1: コーナー局面の残り秒; 2: 各チームのヘディング奪取待ち・カテナチオ・カテナチオの再検討・カウンターの残り秒を0未満にせず減算（Pythonと同じ順）; 3: 再接触禁止の残り秒]
#   引数: [state: 試合状態; dt: 経過秒; _rng: 未使用]
#   戻り値: [void]
#   副作用: [corner・header_intercept_cooldown・catenaccio_timer・catenaccio_cooldown・counterattack_timer・knockback_pair_cooldownsを更新します]
# }
static func _tick_timers(state: MatchState, dt: float, _rng: Object) -> void:
	CornerPhaseSystem.tick_corner_phase(state, dt)
	for side: String in ["HOME", "AWAY"]:
		state.header_intercept_cooldown[side] = maxf(0.0, (state.header_intercept_cooldown[side] as float) - dt)
		state.catenaccio_timer[side] = maxf(0.0, (state.catenaccio_timer[side] as float) - dt)
		state.catenaccio_cooldown[side] = maxf(0.0, (state.catenaccio_cooldown[side] as float) - dt)
		state.counterattack_timer[side] = maxf(0.0, (state.counterattack_timer[side] as float) - dt)
	PlayerContactSystem.tick_cooldowns(state, dt)


# {
#   責務: [_add_possession: ボール保持者のチームへ保持秒を加えます]
#   処理: [1: 保持者がいればそのチームのpossessionへdtを加算]
#   引数: [state: 試合状態; dt: 経過秒; _rng: 未使用]
#   戻り値: [void]
#   副作用: [保持者のチームのpossessionを更新します]
# }
static func _add_possession(state: MatchState, dt: float, _rng: Object) -> void:
	var owner: PlayerState = state.ball.owner
	if owner != null:
		var team: TeamState = state.home if owner.identity.begins_with("HOME:") else state.away
		team.possession += dt


# {
#   責務: [_try_tackles: タックル処理を(state, dt, rng)形で呼びます]
#   処理: [1: TackleSystem.try_tacklesへ委譲]
#   引数: [state: 試合状態; dt: 経過秒; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [呼出し先が試合状態と乱数を更新します]
# }
static func _try_tackles(state: MatchState, dt: float, rng: Object) -> void:
	TackleSystem.try_tackles(state, dt, rng as ObservedMatchRandom)


# {
#   責務: [_resolve_collisions: 選手同士の衝突解決を呼びます]
#   処理: [1: 試合状態を束縛した不動の体幹の耐える判定を作る; 2: PlayerContactSystem.resolveへ委譲]
#   引数: [state: 試合状態; _dt: 経過秒（接触解決は刻み幅を使わない）; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [呼出し先が試合状態と乱数を更新します]
# }
static func _resolve_collisions(state: MatchState, _dt: float, rng: Object) -> void:
	PlayerContactSystem.resolve(state, rng, Callable(MatchTickSchedule, "_resist_stable_core").bind(state))


# {
#   責務: [_resist_stable_core: 接触で敗者が不動の体幹を発動して耐えるかを判定します]
#   処理: [1: 身体の実行力を身体能力の65%と体さばきの35%の混合と知性で求める; 2: 状況を相対速度から0.42〜0.88に収める; 3: SkillSystem.try_activateで持続0.46秒として発動を試す]
#   引数: [loser: 敗者; relative_speed: 二人の相対速度; rng: 試合専用乱数; state: 試合状態（Callable.bindで末尾に渡る）]
#   戻り値: [bool: 耐えたらtrue]
#   副作用: [発動判定の乱数・スキル状態・スタミナ・発動集計を更新します]
# }
static func _resist_stable_core(loser: PlayerState, relative_speed: float, rng: Object, state: MatchState) -> bool:
	var body_execution: float = IntelligenceRules.blended_judgment(
		PlayerBodySystem.effective_stat(loser, PlayerBodySystem.stat(loser, "CollisionPhysical")) * 0.65
		+ PlayerBodySystem.effective_stat(loser, PlayerBodySystem.stat(loser, "PhysicalPlayQuality")) * 0.35,
		PlayerBodySystem.effective_intelligence(loser), 0.72)
	return SkillSystem.try_activate(state, loser, "不動の体幹", clampf(0.42 + relative_speed / 520.0, 0.42, 0.88), body_execution, rng, 0.46)


# {
#   責務: [_enforce_cutback: ゴールライン際の切り返しの強制を呼びます]
#   処理: [1: CarrySkillRules.enforce_goal_line_cutbackへ委譲]
#   引数: [state: 試合状態; dt: 経過秒; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [呼出し先が試合状態と乱数を更新します]
# }
static func _enforce_cutback(state: MatchState, _dt: float, _rng: Object) -> void:
	CarrySkillRules.enforce_goal_line_cutback(state)


# {
#   責務: [_owner_decision: 保持者の判断を呼びます]
#   処理: [1: OwnerDecisionSystem.updateへ委譲]
#   引数: [state: 試合状態; dt: 経過秒; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [呼出し先が試合状態と乱数を更新します]
# }
static func _owner_decision(state: MatchState, dt: float, rng: Object) -> void:
	OwnerDecisionSystem.update(state, dt, rng)


# {
#   責務: [_aerial_jumps: 空中ジャンプの判断を呼びます]
#   処理: [1: AerialSystem.consider_aerial_jumpsへ委譲]
#   引数: [state: 試合状態; dt: 経過秒; rng: 試合専用乱数]
#   戻り値: [void]
#   副作用: [呼出し先が試合状態と乱数を更新します]
# }
static func _aerial_jumps(state: MatchState, _dt: float, rng: Object) -> void:
	AerialSystem.consider_aerial_jumps(state, rng)
