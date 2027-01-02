# {
#   責務: [ManagerAiSystem: 監督が定期的に試合を見直し、戦術変更と選手交代の「待ち」を書き込みます]
#   補足: [Pythonのmatch_engineのupdate_manager_ai・review_manager_team・role_rating・bench_role_rating（#131）と同じ順序・同じ乱数の消費順です。待ちの適用（戦術の切替・交代の実行）はSubstitutionSystem.apply_pending_manager_changesが担当し、ここでは書き込むだけです。判断式はManagerDecisionRules、監督の値はManagerProfileにあります]
# }
class_name ManagerAiSystem
extends RefCounted

# 役割ごとの評価に使う能力。kindが"stat"は正規化能力、"behavior"は選手タイプを混ぜた傾向。
const ROLE_ATTRIBUTES: Dictionary = {
	"FW": ["ShotPower", "ShotAccuracy", "ShootingTechnique", "DribbleTechnique", "DashSpeed"],
	"MF": ["PassAccuracy", "PassPower", "PassingTechnique", "DribbleTechnique", "StaminaManagement"],
	"DF": ["StealTechnique", "PassInterception", "ShotBlocking", "CollisionPhysical", "DashSpeed"],
	"GK": ["GoalStopping", "JumpJudgment", "JumpHeight", "PassAccuracy", "PassingTechnique"],
}
const DEFAULT_ATTRIBUTES: Array[String] = ["DashSpeed", "PassingTechnique"]


# {
#   責務: [update: 両チームの見直し時刻が来ていれば、次の見直し時刻を決めて見直します]
#   処理: [1: ホーム・アウェイの順に、監督が居ない・時刻前なら飛ばす; 2: 次の見直し時刻を試合時刻+見直し間隔にする（乱数を消費）; 3: そのチームを見直す]
#   引数: [state: 試合状態; _dt: 未使用（刻み幅）; rng: 試合乱数]
#   戻り値: [void]
#   副作用: [manager_next_review・pending_tactic・pending_substitution・イベント記録を更新し、乱数を消費します]
# }
static func update(state: MatchState, _dt: float, rng: Object) -> void:
	var random: ObservedMatchRandom = rng as ObservedMatchRandom
	for team: TeamState in [state.home, state.away]:
		var profile: ManagerProfile = ManagerProfile.from_team(team)
		if not profile.is_active() or state.clock.game_time < team.manager_next_review:
			continue
		team.manager_next_review = state.clock.game_time + ManagerDecisionRules.review_interval(profile, random)
		review_team(state, team, random)


# {
#   責務: [review_team: 一チームの戦術変更と交代を見直し、必要なら待ちを書きます]
#   処理: [1: 監督が居なければ何もしない; 2: 戦術の待ちが無く最後の変更から十分経っていれば、得点差・シュート差・保持割合・陣地から目標を作り戦術を選ぶ; 3: 選ばれたら戦術の待ちとイベントを書く; 4: AIの交代を切っていないチームで、交代の待ちが無く交代3回未満で控えが居て12%以降なら、疲れた選手と控えの全組合せの効用を作り（組合せごとに乱数）、最大が必要値以上なら交代の待ちとイベントを書く]
#   引数: [state: 試合状態; team: 見直すチーム; rng: 試合乱数]
#   戻り値: [void]
#   副作用: [pending_tactic・pending_substitution・イベント記録を更新し、乱数を消費します]
# }
static func review_team(state: MatchState, team: TeamState, rng: ObservedMatchRandom) -> void:
	var profile: ManagerProfile = ManagerProfile.from_team(team)
	if not profile.is_active():
		return
	var opponent: TeamState = state.away if team == state.home else state.home
	var game_time: float = state.clock.game_time
	var match_seconds: float = (MatchProtocol.values()["kernel"] as Dictionary)["match_seconds"] as float
	var match_progress: float = clampf(game_time / match_seconds, 0.0, 1.0)

	if team.pending_tactic == null and game_time - team.manager_last_change >= 250.0 - profile.tactic_aggression * 115.0:
		var possession_total: float = team.possession + opponent.possession
		var possession_share: float = team.possession / possession_total if possession_total > 0.0 else 0.5
		var progress: float = clampf(PassDecisionSystem.team_progress(team.direction, state.ball.position.x), 0.0, 1.0)
		var target: float = ManagerDecisionRules.tactic_target(profile, team.score - opponent.score, team.shots - opponent.shots, possession_share, progress, match_progress, rng)
		var selected: Variant = ManagerDecisionRules.choose_tactic(profile, team.tactic, target, match_progress, rng)
		if selected != null:
			team.pending_tactic = selected
			state.events.append("%s監督が戦術変更を準備" % profile.name, state.clock)

	# 監督の試合でAIの交代を動かさない設定のチームは、交代の待ちを書きません（監督の交代だけが入ります）。
	var ai_substitution_off: bool = team.get_meta(SubstitutionGate.AI_OFF_KEY, false) as bool
	if not ai_substitution_off and team.pending_substitution == null and team.substitutions_used < 3 and not team.bench.is_empty() and match_progress >= 0.12:
		var threshold: float = (clampf(0.30 + profile.substitution_aggression * 0.39 + float(match_progress) * 0.12, 0.30, 0.81))  # 展開: substitution_fatigue_threshold
		var best_utility: float = 0.0
		var best_outgoing: PlayerState = null
		var best_reserve: Dictionary = {}
		for outgoing: PlayerState in team.players:
			var ratio: float = (outgoing.stamina / outgoing.stamina_max if outgoing.stamina_max > 0.0 else 0.0)  # 展開: stamina_ratio
			if outgoing.sent_off or ratio >= threshold:
				continue
			var role: String = (outgoing.definition.slot as Array)[0] as String
			var current_rating: float = role_rating(outgoing)
			for reserve: Dictionary in team.bench:
				var reserve_rating: float = bench_role_rating(reserve, role)
				var fatigue_need: float = threshold - ratio
				var improvement: float = reserve_rating - current_rating
				var utility: float = fatigue_need * 1.18 + improvement * 0.52
				utility += match_progress * 0.07
				utility += rng.uniform(-0.20, 0.20) * (1.0 - profile.intelligence)
				# Pythonのmaxと同じく、同値なら先に出た組合せを残す。
				if best_outgoing == null or utility > best_utility:
					best_utility = utility
					best_outgoing = outgoing
					best_reserve = reserve
		if best_outgoing != null:
			var required: float = 0.14 - profile.substitution_aggression * 0.10
			if best_utility >= required:
				team.pending_substitution = [best_outgoing, best_reserve]
				state.events.append("%s監督が交代を準備" % profile.name, state.clock)


# {
#   責務: [role_rating: 場の選手の、役割に合う能力の疲労・会場補正後の平均を返します]
#   処理: [1: 役割ごとの能力を選ぶ（未知の役割は走力とパス技術）; 2: 各能力を実効値にして平均する（ShotBlockingは選手タイプを混ぜた傾向）]
#   引数: [player: 選手]
#   戻り値: [float: 実効能力の平均]
# }
static func role_rating(player: PlayerState) -> float:
	var role: String = (player.definition.slot as Array)[0] as String
	var keys: Array = ROLE_ATTRIBUTES.get(role, DEFAULT_ATTRIBUTES) as Array
	var total: float = 0.0
	for key: String in keys:
		var value: float = PlayerBodySystem.behavior(player, "shot_blocking") if key == "ShotBlocking" else (player.definition.normalized_stats[key] as float)  # 展開: stat
		total += PlayerBodySystem.effective_stat(player, value)
	return total / float(keys.size())


# {
#   責務: [bench_role_rating: 控えの記録から、役割に合う能力の平均を返します（疲労・会場補正は無し）]
#   処理: [1: 役割ごとの能力を選ぶ; 2: 記録のrawから値を読み（無ければ旧キーKick、それも無ければ既定値）0..1へ正規化して平均する]
#   引数: [record: 控えの記録; role: 評価する役割]
#   戻り値: [float: 能力の平均]
# }
static func bench_role_rating(record: Dictionary, role: String) -> float:
	var raw: Dictionary = record.get("raw", {}) as Dictionary
	var keys: Array = ROLE_ATTRIBUTES.get(role, DEFAULT_ATTRIBUTES) as Array
	var default_value: float = ((TeamContract.values()["scale"] as Dictionary)["player_default"]) as float
	var total: float = 0.0
	for key: String in keys:
		total += StatScale.normalize(raw.get(key, raw.get("Kick", default_value)), default_value)
	return total / float(keys.size())
