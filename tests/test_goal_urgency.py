import unittest

import pygame

from scripts.match.match_engine import Match
from scripts.match.player_commands import PlayerCommand
from scripts.core.settings import FIELD
from scripts.team.team_data import discover_team_choices


# {
#   責務: [GoalUrgencyTests: ゴール付近の判断がスタミナ低下時も維持されることを検査します]
#   フィールド: [match: テスト用の試合]
# }
class GoalUrgencyTests(unittest.TestCase):
    def setUp(self):
        choices = discover_team_choices()
        self.match = Match(choices[0], choices[1], "HOME")
        self.match.state = "PLAYING"
        self.match.ball.owner = None
        self.match.ball.intended = None
        self.match.ball.flight_type = ""
        self.match.ball.vel.update(0, 0)

    def test_low_stamina_players_still_attack_and_defend_loose_goal_ball(self):
        ball_position = pygame.Vector2(FIELD.right - 115, FIELD.centery)
        self.match.ball.pos.update(ball_position)

        home_runners = [player for player in self.match.home.players if not player.is_keeper][:3]
        away_runners = [player for player in self.match.away.players if not player.is_keeper][:3]
        for index, player in enumerate(home_runners + away_runners):
            player.pos.update(ball_position.x - 170 - index % 3 * 18, FIELD.centery + (index % 3 - 1) * 34)
            player.stamina = player.stamina_max * 0.10

        self.match.update_player_movement(0.05)

        urgent_commands = {PlayerCommand.RECOVER_LOOSE_BALL, PlayerCommand.BLOCK_SHOT}
        self.assertTrue(any(player.action_command in urgent_commands for player in home_runners))
        self.assertTrue(any(player.action_command in urgent_commands for player in away_runners))
        self.assertTrue(any(player.movement_command is PlayerCommand.DASH for player in home_runners))
        self.assertTrue(any(player.movement_command is PlayerCommand.DASH for player in away_runners))

    # {
    #   責務: [test_goal_chance_is_taken_even_with_low_stamina: 得点機会は省スタミナより優先されることを検査する]
    #   処理: [1: ゴール前中央の保持者以外を遠くへ退避; 2: 満タン・低スタミナ・ゼロで20シードずつ判断; 3: 毎回SHOOTが予約されることを確認]
    #   引数: []
    #   戻り値: [None]
    # }
    def test_goal_chance_is_taken_even_with_low_stamina(self):
        choices = discover_team_choices()
        for ratio in (1.0, 0.05, 0.0):
            for seed in range(20):
                match = Match(choices[0], choices[1], "HOME", seed=seed)
                match.state = "PLAYING"
                owner = [
                    player for player in match.home.players if not player.is_keeper
                ][2]
                for index, player in enumerate(match.home.players + match.away.players):
                    if player is not owner and not player.is_keeper:
                        player.pos.update(
                            FIELD.left + 100 + index * 3, FIELD.top + 60 + index * 20
                        )
                owner.pos.update(FIELD.right - 130, FIELD.centery + 20)
                owner.stamina = owner.stamina_max * ratio
                match.ball.owner = owner
                match.ball.pos.update(owner.pos)
                match.pending_kick = None
                match.decision_timer = 0.0
                match.update_owner_decision(0.05)
                self.assertIsNotNone(match.pending_kick, (ratio, seed))
                self.assertIs(
                    match.pending_kick.command, PlayerCommand.SHOOT, (ratio, seed)
                )


if __name__ == "__main__":
    unittest.main()
