import unittest
from unittest import mock

import pygame

from scripts.core.settings import (
    FIELD,
    SLIDE_START_MAX_DISTANCE,
    SLIDE_START_MIN_DISTANCE,
    STANDING_TACKLE_REACH,
)
from scripts.match import match_engine
from scripts.match.match_engine import Match
from scripts.match.player_commands import PlayerCommand
from scripts.match.skill_system import EARLY_READ_SAVE, SAVING_AURA, SWEEPER_KEEPER
from scripts.team.team_data import discover_team_choices


# {
#   責務: [SlideStartDistanceTests: スライディングが立ちタックルより離れた位置から開始できることと、開始帯の外では開始しないことを検証する]
#   フィールド: [match: 検証用の試合; owner: ボール保持者; defender: 最寄りの守備者]
# }
class SlideStartDistanceTests(unittest.TestCase):
    # {
    #   責務: [setUp: 滑り開始距離を比較できる試合状態を準備する]
    #   処理: [1: チームから試合と保持者・守備者を選ぶ; 2: 位置と速度を揃え中央座標を保存する]
    #   引数: []
    #   戻り値: [None: 各試験の初期状態を設定する]
    # }
    def setUp(self):
        choices = discover_team_choices()
        self.match = Match(choices[0], choices[1], "HOME", seed=41)
        self.match.start_new()
        self.match.state = "PLAYING"
        self.owner = [
            player for player in self.match.home.players if not player.is_keeper
        ][0]
        self.defender = [
            player for player in self.match.away.players if not player.is_keeper
        ][0]
        for player in self.match.home.players + self.match.away.players:
            player.pos.update(FIELD.left + 40, FIELD.top + 40)
            player.motion_velocity.update(0, 0)
        self.centre = pygame.Vector2(FIELD.centerx, FIELD.centery)

    # {
    #   責務: [slide_attempts_at: 守備者を保持者から指定距離に置き、開始確率を必ず通過させて試行数を返す]
    #   処理: [1: 保持者とボールを中央へ置く; 2: 守備者を距離だけ離す; 3: 開始確率を1にしてtry_tacklesを1回実行]
    #   引数: [distance: 守備者から保持者までの距離]
    #   戻り値: [int: 滑り開始の累計試行数]
    # }
    def slide_attempts_at(self, distance: float) -> int:
        self.owner.pos.update(self.centre)
        self.match.ball.owner = self.owner
        self.match.ball.pos.update(self.centre)
        self.defender.pos.update(self.centre.x + distance, self.centre.y)
        self.defender.stamina = self.defender.stamina_max
        before = self.match.slide_attempts
        with mock.patch.object(
            match_engine, "slide_start_probability", return_value=1.0
        ):
            self.match.try_tackles(0.05)
        return self.match.slide_attempts - before

    # {
    #   責務: [test_slide_band_starts_farther_than_standing_tackle_reach: 開始帯が立ちタックルの範囲外にあることを検証する]
    #   処理: [1: 帯の下限と立ちタックル距離を比較する; 2: 帯内の各距離で開始試行が発生することを確認する]
    #   引数: []
    #   戻り値: [None: 距離または試行数が不正なら失敗する]
    # }
    def test_slide_band_starts_farther_than_standing_tackle_reach(self):
        self.assertGreater(SLIDE_START_MIN_DISTANCE, STANDING_TACKLE_REACH)
        for distance in (
            SLIDE_START_MIN_DISTANCE + 0.5,
            (SLIDE_START_MIN_DISTANCE + SLIDE_START_MAX_DISTANCE) / 2,
            SLIDE_START_MAX_DISTANCE - 0.5,
        ):
            with self.subTest(distance=distance):
                self.setUp()
                self.assertEqual(self.slide_attempts_at(distance), 1)
                self.assertGreater(distance, STANDING_TACKLE_REACH)

    # {
    #   責務: [test_no_slide_inside_standing_reach_or_beyond_maximum: 開始帯の外で滑りを開始しないことを検証する]
    #   処理: [1: 下限未満と上限超過の距離ごとに試合を初期化する; 2: 開始試行数がゼロか確認する]
    #   引数: []
    #   戻り値: [None: 範囲外で試行が発生したら失敗する]
    # }
    def test_no_slide_inside_standing_reach_or_beyond_maximum(self):
        for distance in (
            STANDING_TACKLE_REACH - 1.0,
            SLIDE_START_MIN_DISTANCE - 0.5,
            SLIDE_START_MAX_DISTANCE + 0.5,
            120.0,
        ):
            with self.subTest(distance=distance):
                self.setUp()
                self.assertEqual(self.slide_attempts_at(distance), 0)


# {
#   責務: [KeeperOnlySkillTests: 確率判定を固定し、各GK専用スキルの非GK拒否とGK発動を検証する]
#   フィールド: [match: 検証用の試合]
# }
class KeeperOnlySkillTests(unittest.TestCase):
    # {
    #   責務: [setUp: GK専用スキルの試験用試合を初期化する]
    #   処理: [1: チームを選択する; 2: 固定シードで試合を開始する]
    #   引数: []
    #   戻り値: [None: 試験用の試合を保持する]
    # }
    def setUp(self):
        choices = discover_team_choices()
        self.match = Match(choices[0], choices[1], "HOME", seed=41)
        self.match.start_new()

    # {
    #   責務: [test_outfield_player_cannot_activate_keeper_skills: 非GKが各GK専用スキルを使えないことを検証する]
    #   処理: [1: 各スキルを非GKに付与する; 2: 発動拒否と確率判定の未実行、待機状態を確認する]
    #   引数: []
    #   戻り値: [None: 非GKが発動経路へ進んだら失敗する]
    # }
    def test_outfield_player_cannot_activate_keeper_skills(self):
        outfield = [
            player for player in self.match.home.players if not player.is_keeper
        ][0]
        for skill in (SAVING_AURA, EARLY_READ_SAVE, SWEEPER_KEEPER):
            with (
                self.subTest(skill=skill),
                mock.patch.object(
                    match_engine, "should_activate", return_value=True
                ) as activate,
            ):
                outfield.skills = frozenset([skill])
                outfield.skill_command = PlayerCommand.IDLE
                self.assertFalse(
                    self.match.try_activate_player_skill(
                        outfield, skill, 1.0, 1.0, None, True
                    )
                )
                activate.assert_not_called()
                self.assertIs(outfield.skill_command, PlayerCommand.IDLE)

    # {
    #   責務: [test_keeper_is_not_rejected_by_the_keeper_gate: GKが各専用スキルを発動できることを検証する]
    #   処理: [1: スキルごとに待機とクールダウンを戻す; 2: 確率判定を成功に固定して発動を確認する]
    #   引数: []
    #   戻り値: [None: GKの発動が拒否されたら失敗する]
    # }
    def test_keeper_is_not_rejected_by_the_keeper_gate(self):
        keeper = self.match.home.keeper
        for skill in (SAVING_AURA, EARLY_READ_SAVE, SWEEPER_KEEPER):
            with (
                self.subTest(skill=skill),
                mock.patch.object(match_engine, "should_activate", return_value=True),
                mock.patch.object(self.match.rng, "random", return_value=0.0),
            ):
                keeper.skills = frozenset([skill])
                keeper.skill_command = PlayerCommand.IDLE
                keeper.skill_timer = 0.0
                keeper.skill_cooldowns[skill] = 0.0
                keeper.stamina = keeper.stamina_max
                self.assertTrue(
                    self.match.try_activate_player_skill(
                        keeper, skill, 1.0, 1.0, None, True
                    )
                )


if __name__ == "__main__":
    unittest.main()
