# Godot能力値対応表

## 要約

- 目的: Godotの試合演算が契約の全能力値を参照しているかを、能力キーごとに追跡します。
- 状態: 生成物です。手で編集せず、正本は `godot/data/team_contract.json` と `scripts/match/player.py` です。未参照の主キーは `--check` で失敗します。
- 生成方法: `python -m scripts.tools.godot_stat_usage --write`
- 検査方法: `python -m scripts.tools.godot_stat_usage --check`
- 関連文書: [doc/Godot移行.md](Godot移行.md)

## 対応表

Godotの参照は `godot/scripts/match` と `godot/scripts/core` の `.gd` 内の文字列リテラルで判定します。Pythonの参照は参考列で、`scripts/match` の `.py` 内の文字列リテラルまたは属性アクセスで判定します。旧キーの行は、`stat_fallbacks` で旧キーを持つ主キーを示します。

| 能力キー | 区分 | Godotの参照ファイル | Pythonの参照ファイル |
| --- | --- | --- | --- |
| ShotPower | 主キー | godot/scripts/match/aerial_system.gd, godot/scripts/match/dynamic_state_system.gd, godot/scripts/match/manager_ai_system.gd, godot/scripts/match/owner_decision_system.gd, godot/scripts/match/shot_release_system.gd, godot/scripts/match/tackle_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| ShotAccuracy | 主キー | godot/scripts/match/aerial_system.gd, godot/scripts/match/manager_ai_system.gd, godot/scripts/match/owner_decision_system.gd, godot/scripts/match/set_piece_system.gd, godot/scripts/match/shot_release_system.gd, godot/scripts/match/tackle_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| PassAccuracy | 主キー | godot/scripts/match/keeper_distribution_system.gd, godot/scripts/match/manager_ai_system.gd, godot/scripts/match/pass_release_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| PassPower | 主キー | godot/scripts/match/clear_release_system.gd, godot/scripts/match/keeper_distribution_system.gd, godot/scripts/match/manager_ai_system.gd, godot/scripts/match/pass_decision_system.gd, godot/scripts/match/pass_release_system.gd, godot/scripts/match/throw_in_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| DashSpeed | 主キー | godot/scripts/match/ball_possession_system.gd, godot/scripts/match/carry_skill_rules.gd, godot/scripts/match/clear_release_system.gd, godot/scripts/match/defensive_action_system.gd, godot/scripts/match/manager_ai_system.gd, godot/scripts/match/movement_system.gd, godot/scripts/match/off_ball_system.gd, godot/scripts/match/pass_decision_system.gd, godot/scripts/match/set_piece_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| WalkSpeed | 主キー | godot/scripts/match/movement_system.gd, godot/scripts/match/set_piece_system.gd | scripts/match/match_engine.py, scripts/match/player.py |
| DribbleSpeed | 主キー | godot/scripts/match/movement_system.gd | scripts/match/match_engine.py, scripts/match/player.py |
| KickMotionSpeed | 主キー | godot/scripts/match/player_body_system.gd | scripts/match/player.py |
| MaxStamina | 主キー | godot/scripts/match/player_state.gd | scripts/match/player.py, scripts/match/prediction_system.py |
| StaminaRecovery | 主キー | godot/scripts/match/player_body_system.gd | scripts/match/player.py |
| StaminaManagement | 主キー | godot/scripts/match/ball_possession_system.gd, godot/scripts/match/carry_skill_rules.gd, godot/scripts/match/manager_ai_system.gd, godot/scripts/match/movement_system.gd, godot/scripts/match/owner_decision_system.gd, godot/scripts/match/player_body_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| FatigueResistance | 主キー | godot/scripts/match/player_body_system.gd | scripts/match/player.py, scripts/match/prediction_system.py |
| MistakeAvoidance | 主キー | godot/scripts/match/ball_contact_system.gd, godot/scripts/match/player_body_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| DribbleTechnique | 主キー | godot/scripts/match/carry_skill_rules.gd, godot/scripts/match/dynamic_state_system.gd, godot/scripts/match/keeper_contact_system.gd, godot/scripts/match/manager_ai_system.gd, godot/scripts/match/movement_system.gd, godot/scripts/match/owner_decision_system.gd, godot/scripts/match/pass_decision_system.gd, godot/scripts/match/tackle_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| TrapTechnique | 主キー | godot/scripts/match/aerial_system.gd, godot/scripts/match/ball_contact_system.gd, godot/scripts/match/keeper_contact_system.gd, godot/scripts/match/pass_decision_system.gd, godot/scripts/match/pass_release_system.gd, godot/scripts/match/tackle_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| PassInterception | 主キー | godot/scripts/match/aerial_system.gd, godot/scripts/match/ball_contact_system.gd, godot/scripts/match/defensive_action_system.gd, godot/scripts/match/manager_ai_system.gd, godot/scripts/match/movement_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| GoalStopping | 主キー | godot/scripts/match/aerial_system.gd, godot/scripts/match/ball_contact_system.gd, godot/scripts/match/keeper_contact_system.gd, godot/scripts/match/keeper_save_system.gd, godot/scripts/match/manager_ai_system.gd, godot/scripts/match/movement_system.gd, godot/scripts/match/owner_decision_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| ShootingTechnique | 主キー | godot/scripts/match/aerial_system.gd, godot/scripts/match/ball_contact_system.gd, godot/scripts/match/carry_skill_rules.gd, godot/scripts/match/dynamic_state_system.gd, godot/scripts/match/manager_ai_system.gd, godot/scripts/match/movement_system.gd, godot/scripts/match/off_ball_system.gd, godot/scripts/match/owner_decision_system.gd, godot/scripts/match/set_piece_system.gd, godot/scripts/match/shot_release_system.gd, godot/scripts/match/tackle_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| PassingTechnique | 主キー | godot/scripts/match/ball_contact_system.gd, godot/scripts/match/ball_possession_system.gd, godot/scripts/match/carry_skill_rules.gd, godot/scripts/match/dynamic_state_system.gd, godot/scripts/match/keeper_distribution_system.gd, godot/scripts/match/manager_ai_system.gd, godot/scripts/match/movement_system.gd, godot/scripts/match/off_ball_system.gd, godot/scripts/match/owner_decision_system.gd, godot/scripts/match/pass_decision_system.gd, godot/scripts/match/pass_release_system.gd, godot/scripts/match/tackle_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| StealTechnique | 主キー | godot/scripts/match/defensive_action_system.gd, godot/scripts/match/manager_ai_system.gd, godot/scripts/match/movement_system.gd, godot/scripts/match/positioning_system.gd, godot/scripts/match/tackle_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| CollisionPhysical | 主キー | godot/scripts/match/manager_ai_system.gd, godot/scripts/match/player_contact_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| DribblePhysical | 主キー | godot/scripts/match/carry_skill_rules.gd, godot/scripts/match/keeper_contact_system.gd, godot/scripts/match/movement_system.gd, godot/scripts/match/player_contact_system.gd, godot/scripts/match/tackle_system.gd | scripts/match/match_engine.py, scripts/match/player.py |
| PhysicalPlayQuality | 主キー | godot/scripts/match/defensive_action_system.gd, godot/scripts/match/movement_system.gd, godot/scripts/match/player_contact_system.gd, godot/scripts/match/positioning_system.gd, godot/scripts/match/tackle_system.gd | scripts/match/match_engine.py, scripts/match/player.py |
| JumpHeight | 主キー | godot/scripts/match/aerial_system.gd, godot/scripts/match/corner_phase_system.gd, godot/scripts/match/manager_ai_system.gd, godot/scripts/match/player_body_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| JumpAccuracy | 主キー | godot/scripts/match/aerial_system.gd, godot/scripts/match/ball_contact_query.gd, godot/scripts/match/ball_contact_system.gd, godot/scripts/match/keeper_save_system.gd, godot/scripts/match/player_body_system.gd, godot/scripts/match/player_state.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| JumpSpeed | 主キー | godot/scripts/match/aerial_system.gd, godot/scripts/match/player_body_system.gd | scripts/match/match_engine.py, scripts/match/player.py |
| JumpJudgment | 主キー | godot/scripts/match/aerial_system.gd, godot/scripts/match/keeper_save_system.gd, godot/scripts/match/manager_ai_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| HeadingPower | 主キー | godot/scripts/match/aerial_system.gd | scripts/match/match_engine.py, scripts/match/player.py |
| HeadingAccuracy | 主キー | godot/scripts/match/aerial_system.gd | scripts/match/match_engine.py, scripts/match/player.py |
| HeadingJudgment | 主キー | godot/scripts/match/aerial_system.gd, godot/scripts/match/corner_phase_system.gd | scripts/match/match_engine.py, scripts/match/player.py |
| Mental | 主キー | godot/scripts/match/movement_system.gd, godot/scripts/match/player_body_system.gd | scripts/match/match_engine.py, scripts/match/player.py |
| Intelligence | 主キー | godot/scripts/match/player_body_system.gd | scripts/match/manager_system.py, scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| SafePlay | 主キー | godot/scripts/match/foul_system.gd, godot/scripts/match/tackle_system.gd | scripts/match/match_engine.py, scripts/match/player.py, scripts/match/prediction_system.py |
| FreeKickSkill | 主キー | godot/scripts/match/foul_system.gd, godot/scripts/match/set_piece_system.gd | scripts/match/match_engine.py, scripts/match/player.py |
| PenaltyKickSkill | 主キー | godot/scripts/match/foul_system.gd, godot/scripts/match/set_piece_system.gd | scripts/match/match_engine.py, scripts/match/player.py |
| GoalKickSkill | 主キー | godot/scripts/match/set_piece_system.gd | scripts/match/match_engine.py, scripts/match/player.py |
| ThrowInSkill | 主キー | godot/scripts/match/throw_in_system.gd | scripts/match/match_engine.py, scripts/match/player.py |
| CornerKickSkill | 主キー | godot/scripts/match/set_piece_system.gd | scripts/match/match_engine.py, scripts/match/player.py |
| ZoneMarking | 行動傾向 | godot/scripts/match/defensive_action_system.gd | scripts/match/match_engine.py, scripts/match/player_style_system.py |
| ManMarking | 行動傾向 | godot/scripts/match/defensive_action_system.gd, godot/scripts/match/tackle_system.gd | scripts/match/match_engine.py, scripts/match/player_style_system.py |
| Pressing | 行動傾向 | godot/scripts/match/defensive_action_system.gd, godot/scripts/match/dynamic_state_system.gd, godot/scripts/match/movement_system.gd | scripts/match/match_engine.py, scripts/match/player_style_system.py |
| ShotBlocking | 行動傾向 | godot/scripts/match/corner_phase_system.gd, godot/scripts/match/defensive_action_system.gd, godot/scripts/match/manager_ai_system.gd, godot/scripts/match/movement_system.gd | scripts/match/match_engine.py, scripts/match/player_style_system.py |
| Interception | 行動傾向 | godot/scripts/match/corner_phase_system.gd, godot/scripts/match/defensive_action_system.gd, godot/scripts/match/movement_system.gd | scripts/match/match_engine.py, scripts/match/player_style_system.py |
| Support | 行動傾向 | godot/scripts/match/off_ball_system.gd, godot/scripts/match/pass_decision_system.gd | scripts/match/match_engine.py, scripts/match/player_style_system.py |
| Triangle | 行動傾向 | godot/scripts/match/off_ball_system.gd | scripts/match/match_engine.py, scripts/match/player_style_system.py |
| LoseMark | 行動傾向 | godot/scripts/match/off_ball_system.gd | scripts/match/match_engine.py, scripts/match/player_style_system.py |
| Overlap | 行動傾向 | godot/scripts/match/dynamic_state_system.gd, godot/scripts/match/off_ball_system.gd | scripts/match/match_engine.py, scripts/match/player_style_system.py |
| DiagonalRun | 行動傾向 | godot/scripts/match/dynamic_state_system.gd, godot/scripts/match/off_ball_system.gd | scripts/match/match_engine.py, scripts/match/player_style_system.py |
| RunIntoSpace | 行動傾向 | godot/scripts/match/carry_skill_rules.gd, godot/scripts/match/dynamic_state_system.gd, godot/scripts/match/off_ball_system.gd, godot/scripts/match/pass_decision_system.gd | scripts/match/match_engine.py, scripts/match/player_style_system.py |
| GoalPoaching | 行動傾向 | godot/scripts/match/corner_phase_system.gd, godot/scripts/match/dynamic_state_system.gd, godot/scripts/match/movement_system.gd, godot/scripts/match/off_ball_system.gd | scripts/match/match_engine.py, scripts/match/player_style_system.py |
| Confidence | 主キー | godot/scripts/match/dynamic_state_system.gd, godot/scripts/match/player_state.gd | scripts/match/match_engine.py, scripts/match/player.py |
| Kick | 旧キー | 対応する主キー: PassAccuracy, PassPower, ShotAccuracy, ShotPower | - |
| Speed | 旧キー | 対応する主キー: DashSpeed, DribbleSpeed, KickMotionSpeed, WalkSpeed | - |
| Stamina | 旧キー | 対応する主キー: FatigueResistance, MaxStamina, StaminaManagement, StaminaRecovery | - |
| Technique | 旧キー | 対応する主キー: DribbleTechnique, GoalStopping, MistakeAvoidance, PassInterception, PassingTechnique, ShootingTechnique, StealTechnique, TrapTechnique | - |
| Jump | 旧キー | 対応する主キー: HeadingAccuracy, HeadingJudgment, HeadingPower, JumpAccuracy, JumpHeight, JumpJudgment, JumpSpeed | - |
| Physical | 旧キー | 対応する主キー: CollisionPhysical, DribblePhysical, PhysicalPlayQuality | - |
