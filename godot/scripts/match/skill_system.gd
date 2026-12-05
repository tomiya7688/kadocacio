# {
#   責務: [SkillSystem: スキルの発動可否の判定・発動・集計を行います]
#   補足: [Pythonのtry_activate_player_skill・should_activate・Player.activate_skillと同じ順序と乱数消費です。選手の自信は能力の基準値を使い、スキルごとの効果本体は各システムが担当します]
# }
class_name SkillSystem
extends RefCounted
## Skill activation gate ported from Match.try_activate_player_skill (#132).


# {
#   責務: [holds: 選手がスキルを持っているかを返します]
#   処理: [1: 定義のスキル一覧に含まれるか]
#   引数: [player: 選手; skill: スキル名]
#   戻り値: [bool: 持っていればtrue]
# }
static func holds(player: PlayerState, skill: String) -> bool:
	return skill in player.definition.skills


# {
#   責務: [activate: クールダウンを確認してスキルを有効化し、持続とクールダウンを設定します]
#   処理: [1: 未知・未所持・クールダウン中は拒否; 2: スキルのコマンドと持続秒を設定; 3: クールダウンを設定]
#   引数: [player: 選手; skill: スキル名; duration: 持続秒（負ならコマンドの拘束秒）]
#   戻り値: [bool: 有効化できたらtrue]
# }
static func activate(player: PlayerState, skill: String, duration: float = -1.0) -> bool:
	if not SkillRules.COMMAND.has(skill) or not holds(player, skill) or (player.body.skill_cooldowns.get(skill, 0.0) as float) > 0.0:
		return false
	var command: String = SkillRules.COMMAND[skill] as String
	player.body.skill_command = command
	player.body.skill_timer = CommandSpecs.commitment(command) if duration < 0.0 else duration
	player.body.skill_cooldowns[skill] = SkillRules.COOLDOWN[skill]
	return true


# {
#   責務: [should_activate: 状況と知性から発動を試みるかを乱数で決めます]
#   処理: [1: 未所持・クールダウン中は偽（乱数を使わない）; 2: 基礎確率に発動重みを掛け; 3: 乱数を1回消費して比較]
#   引数: [player: 選手; skill: スキル名; intelligence: 知性; situation_quality: 状況; execution_quality: 実行; rng: 試合専用乱数]
#   戻り値: [bool: 試みるならtrue]
# }
static func should_activate(player: PlayerState, skill: String, intelligence: float, situation_quality: float, execution_quality: float, rng: Object) -> bool:
	if not holds(player, skill) or (player.body.skill_cooldowns.get(skill, 0.0) as float) > 0.0:
		return false
	var probability: float = SkillRules.activation_probability(intelligence, situation_quality, execution_quality)
	probability *= SkillRules.WEIGHT.get(skill, 0.65) as float
	return (rng.call("random") as float) < probability


# {
#   責務: [try_activate: スキルの発動を試み、成功すればスキルの行動を開始します]
#   処理: [1: 未知・未所持・GK専用の不一致・実行中は拒否; 2: 検討間隔を確認して設定; 3: スタミナと温存を状況へ反映; 4: 自信で補正; 5: 発動判定と有効化; 6: スタミナを消費し集計; 7: 成功確率を判定]
#   引数: [state: 試合状態; player: 選手; skill: スキル名; situation_quality: 状況; execution_quality: 実行; rng: 試合専用乱数; duration: 持続秒（負で既定）; force_decision: 検討間隔を無視するか]
#   戻り値: [bool: スキルが成功したらtrue]
#   副作用: [スキル状態・スタミナ・集計・乱数を更新します]
# }
static func try_activate(state: MatchState, player: PlayerState, skill: String, situation_quality: float, execution_quality: float, rng: Object,
		duration: float = -1.0, force_decision: bool = false) -> bool:
	if not SkillRules.COMMAND.has(skill) or not holds(player, skill):
		return false
	if skill in ["セービングオーラ", "先読みセーブ", "スイーパーキーパー"] and not PassDecisionSystem.is_keeper(player):
		return false
	var body: PlayerBodyState = player.body
	if body.skill_command != "IDLE":
		return false
	if not force_decision and (body.skill_consider_cooldowns.get(skill, 0.0) as float) > 0.0:
		return false
	if not force_decision:
		body.skill_consider_cooldowns[skill] = 0.55
	var command: String = SkillRules.COMMAND[skill] as String
	var stamina_cost: float = StaminaRules.command_cost(command)
	var situation: float = situation_quality
	if player.stamina < stamina_cost and situation < 0.90:
		return false
	var conserve: float = PlayerBodySystem.conservation(player)
	if conserve > 0.0:
		situation *= 1.0 - conserve * (0.30 + clampf(stamina_cost / 5.8, 0.0, 1.0) * 0.48)
	situation *= 0.82 + PlayerBodySystem.stat(player, "Confidence") * 0.36
	var intelligence: float = PlayerBodySystem.effective_intelligence(player)
	if not should_activate(player, skill, intelligence, situation, execution_quality, rng):
		return false
	if not activate(player, skill, duration):
		return false
	PlayerBodySystem.spend_stamina(player, body.skill_command)
	state.skill_attempt_counts[skill] = (state.skill_attempt_counts.get(skill, 0) as int) + 1
	var success_quality: float = clampf(execution_quality * 0.76 + intelligence * 0.14 + PlayerBodySystem.technique_success_factor(player) * 0.10, 0.0, 1.0)
	var success_probability: float = clampf(0.14 + success_quality * 0.80, 0.14, 0.96)
	if (rng.call("random") as float) >= success_probability:
		body.skill_command = "IDLE"
		body.skill_timer = 0.0
		state.skill_failure_counts[skill] = (state.skill_failure_counts.get(skill, 0) as int) + 1
		return false
	state.skill_activation_counts[skill] = (state.skill_activation_counts.get(skill, 0) as int) + 1
	return true
