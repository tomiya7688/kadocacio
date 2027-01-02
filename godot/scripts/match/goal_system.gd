# {
#   責務: [GoalSystem: 得点（GOALの境界イベント）の記録・自信の増減・案内・再配置を受け持ちます]
#   フィールド: []
#   補足: [Pythonのhandle_goalに対応します。キックオフの再配置は失点側が行います]
# }
class_name GoalSystem
extends RefCounted

# 得点者の履歴に残す最大件数（Pythonのgoal_scorers[-8:]と同じ）。
const MAX_GOAL_SCORERS: int = 8


# {
#   責務: [handle_goal: 一点の得点を記録し、両チームの自信を動かし、失点側のキックオフで再配置します]
#   処理: [1: 得点側のscoreを1増やす; 2: 最後に触れた選手が得点側なら得点者名にその選手名、そうでなければ得点側の略称を使い、前者なら自信を0.12上げる; 3: 得点側の全員の自信を0.025上げ、失点側の全員の自信をGKなら0.032、それ以外なら0.018下げる; 4: 「GOAL! 名前」をイベントへ追加; 5: 分と名前をgoal_scorersへ追加し末尾8件へ切り詰める; 6: 案内「GOAL  略称」を2.2秒表示; 7: 「得点」を契機に保留中の戦術変更・交代を反映; 8: 失点側のキックオフで再配置する]
#   引数: [state: 試合状態; scoring_team: 得点した側のチーム; rng: 試合乱数]
#   戻り値: [void]
#   副作用: [score・選手のconfidence・events・goal_scorers・clockの案内・保留中の変更・名簿・選手とボールの位置・再開状態を更新し、交代と再配置で乱数を消費します]
#   補足: [得点者がオウンゴール相当（失点側の選手）やなし（null）のときは、自信の上げは行わず略称を名前として記録します]
# }
static func handle_goal(state: MatchState, scoring_team: TeamState, rng: ObservedMatchRandom) -> void:
	scoring_team.score += 1
	var scorer: PlayerState = state.ball.last_touch
	var scorer_is_scoring_side: bool = scorer != null and scoring_team.players.has(scorer)
	var short_name: String = scoring_team.choice["short"] as String
	var scorer_name: String = scorer.definition.name if scorer_is_scoring_side else short_name
	if scorer_is_scoring_side:
		PlayerBodySystem.adjust_confidence(scorer, 0.12)
	var conceding: TeamState = state.away if scoring_team == state.home else state.home
	for teammate: PlayerState in scoring_team.players:
		PlayerBodySystem.adjust_confidence(teammate, 0.025)
	for defender: PlayerState in conceding.players:
		PlayerBodySystem.adjust_confidence(defender, -0.032 if PassDecisionSystem.is_keeper(defender) else -0.018)
	state.events.append("GOAL! %s" % scorer_name, state.clock)
	# 構造化の記録。得点者が不明（オウンゴール相当）の時は選手IDを空のままにします。
	MatchActionRecorder.end_play(state)
	MatchActionRecorder.record(state, &"goal", scoring_team, scorer if scorer_is_scoring_side else null, null, {})
	state.goal_scorers.append([int(floorf(state.clock.game_time / 60.0)), scorer_name])
	while state.goal_scorers.size() > MAX_GOAL_SCORERS:
		state.goal_scorers.pop_front()
	state.clock.banner = "GOAL  %s" % short_name
	state.clock.banner_timer = 2.2
	SubstitutionSystem.apply_pending_manager_changes(state, "得点", rng)
	MatchSetup.reset_positions(state, conceding, rng)
