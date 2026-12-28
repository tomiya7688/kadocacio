"""選手の姿勢の参照値生成（Pythonの描画の投影記録）の分岐と、生成したfixtureの形を検査する。"""

import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import MagicMock, patch

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")

from scripts.tools import godot_pose_fixture as pose


class PoseFixtureTests(unittest.TestCase):
    """姿勢の参照値の入力、名前の対応、投影の記録、fixtureの書き出しを確かめる。"""

    # {
    #   責務: [test_case_copies_defaults_and_overrides_only_given_items: 既定の入力を壊さず、指定の項目だけを上書きすることを確かめる]
    #   処理: [1: 既定の入力を変えて作る; 2: 既定の配列が共有されないことを確かめる]
    #   引数: []
    #   戻り値: [None: 失敗は試験失敗]
    # }
    def test_case_copies_defaults_and_overrides_only_given_items(self):
        changed = pose._case(velocity=[1.0, 2.0], number=5)
        self.assertEqual([1.0, 2.0], changed["velocity"])
        self.assertEqual(5, changed["number"])
        self.assertEqual([0.0, 0.0], pose.DEFAULT_CASE["velocity"])
        self.assertEqual("HOME:1", changed["identity"])

    # {
    #   責務: [test_make_cases_is_fixed_and_covers_the_boundaries: 入力が毎回同じで、境界と水平姿勢・速い線を含むことを確かめる]
    #   処理: [1: 二回作って同じか見る; 2: 水平・直立・速い線・よろけ・ダイビングの境界がある]
    #   引数: []
    #   戻り値: [None: 失敗は試験失敗]
    # }
    def test_make_cases_is_fixed_and_covers_the_boundaries(self):
        cases = pose.make_cases()
        self.assertEqual(cases, pose.make_cases())
        self.assertTrue(any(case["heading"] == "DIVING" and case["z"] == 0.5 for case in cases))
        self.assertTrue(any(case["heading"] == "STANDING" and case["heading_timer"] > 0.48 for case in cases))
        self.assertTrue(any(case["velocity"] == [150.0, 0.0] for case in cases))
        self.assertTrue(any(case["slide_direction"] == [0.0, 0.0] for case in cases))
        self.assertTrue(any(case["identity"] == "AWAY:4" for case in cases))

    # {
    #   責務: [test_name_points_maps_each_path_and_rejects_a_wrong_count: 直立（線あり・なし）と水平の名前付けと、数が合わない時の失敗を確かめる]
    #   処理: [1: 直立の14点と線付きの16点を名前へ対応させる; 2: 水平の9点を対応させる; 3: 数が合わなければ失敗させる]
    #   引数: []
    #   戻り値: [None: 失敗は試験失敗]
    # }
    def test_name_points_maps_each_path_and_rejects_a_wrong_count(self):
        upright = [(float(index), 0.0, 1.0) for index in range(len(pose.UPRIGHT_NAMES))]
        named = pose.name_points(upright, horizontal=False)
        self.assertEqual(list(pose.UPRIGHT_NAMES), list(named))
        with_trail = upright + [(1.0, 2.0, 9.0), (3.0, 4.0, 9.0)]
        self.assertIn("trail_b", pose.name_points(with_trail, horizontal=False))
        horizontal = [(float(index), 0.0, 1.0) for index in range(len(pose.HORIZONTAL_NAMES))]
        self.assertEqual(list(pose.HORIZONTAL_NAMES), list(pose.name_points(horizontal, horizontal=True)))
        with self.assertRaises(ValueError):
            pose.name_points(upright[:5], horizontal=False)
        with self.assertRaises(ValueError):
            pose.name_points(upright, horizontal=True)

    # {
    #   責務: [test_find_player_picks_the_side_and_number: 識別名から側と番号の選手を選ぶことを確かめる]
    #   処理: [1: 偽の試合で HOME と AWAY を引く]
    #   引数: []
    #   戻り値: [None: 失敗は試験失敗]
    # }
    def test_find_player_picks_the_side_and_number(self):
        match = MagicMock()
        match.home.players = ["home0", "home1"]
        match.away.players = ["away0", "away1"]
        self.assertEqual("home1", pose.find_player(match, "HOME:1"))
        self.assertEqual("away0", pose.find_player(match, "AWAY:0"))

    # {
    #   責務: [test_probe_records_the_projection_and_draws_nothing: 描画の代わりが点を記録し、描画の呼出しを何もしないことを確かめる]
    #   処理: [1: 投影の記録と戻り値を見る; 2: 描画の代わりの戻り値を見る]
    #   引数: []
    #   戻り値: [None: 失敗は試験失敗]
    # }
    def test_probe_records_the_projection_and_draws_nothing(self):
        probe = pose.PoseProbe(MagicMock())
        origin, depth = probe.project(1, 2)
        self.assertEqual([(1.0, 2.0, 0.0)], probe.calls)
        self.assertEqual((0.0, 0.0), (origin.x, origin.y))
        self.assertEqual(1.0, depth)
        self.assertIsNone(probe.draw_block_limb(1, 2))
        self.assertIsNone(probe.draw_square_head(1, 2))
        self.assertIsInstance(probe.font(10, True), MagicMock)

    # {
    #   責務: [test_write_pose_fixture_adds_the_pose_cases_to_the_match_fixture: 参照値を生成して書き、水平と線の両方が入ることを確かめる]
    #   処理: [1: 一時フォルダへ書く; 2: 入力数・水平の数・線の数を確かめる]
    #   引数: []
    #   戻り値: [None: 失敗は試験失敗]
    # }
    def test_write_pose_fixture_adds_the_pose_cases_to_the_match_fixture(self):
        with tempfile.TemporaryDirectory() as directory:
            path = pose.write_pose_fixture(Path(directory))
            document = json.loads(Path(path).read_text(encoding="utf-8"))
        cases = document["pose"]["cases"]
        self.assertEqual(len(pose.make_cases()), len(cases))
        self.assertTrue(any(case["horizontal"] for case in cases))
        self.assertTrue(any("trail_a" in case["points"] for case in cases))
        self.assertTrue(
            all(
                len(case["points"]) in (len(pose.HORIZONTAL_NAMES), len(pose.UPRIGHT_NAMES), len(pose.UPRIGHT_NAMES) + 2)
                for case in cases
            )
        )

    # {
    #   責務: [test_main_writes_to_the_default_place_and_returns_zero: 既定の場所へ書いて0を返すことを確かめる]
    #   処理: [1: 書き出しを模擬して呼出しと戻り値を見る]
    #   引数: []
    #   戻り値: [None: 失敗は試験失敗]
    # }
    def test_main_writes_to_the_default_place_and_returns_zero(self):
        with patch.object(pose, "write_pose_fixture", return_value=Path("out.json")) as writer:
            self.assertEqual(0, pose.main())
        writer.assert_called_once_with()


if __name__ == "__main__":
    unittest.main()
