"""予約キック fixture 生成器が、ケース定義と実エンジン適用の各分岐を通り、参照値を一時場所へ書けることを検査する。"""

import json
import shutil
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from scripts.tools import godot_pending_kick_fixture as module


class PendingKickFixtureTests(unittest.TestCase):
    """make_cases の分岐と write_pending_kick_fixture の正常系・失敗系を確認する。"""

    @classmethod
    def setUpClass(cls) -> None:
        """実エンジンで fixture を一度だけ生成し、以降のテストで共有する。"""
        cls._directory = tempfile.TemporaryDirectory()
        cls.output = Path(cls._directory.name) / "generated"
        cls.path, cls.hashes = module.write_pending_kick_fixture(cls.output)
        cls.document = json.loads(cls.path.read_text(encoding="utf-8"))
        cls.cases = cls.document["pending_kick"]["cases"]

    @classmethod
    def tearDownClass(cls) -> None:
        """共有した一時ディレクトリを削除する。"""
        cls._directory.cleanup()

    def copy_fixture(self, directory: Path) -> Path:
        """生成済み fixture を指定ディレクトリへ複製し、そのパスを返す。"""
        target = directory / "fixture.json"
        shutil.copyfile(self.path, target)
        return target

    def test_make_cases_covers_every_kind_and_branch(self) -> None:
        """make_cases が全種別と、目標点・守備側向き・クリア対象・取消しの各分岐を作ることを確認する。"""
        cases = module.make_cases()
        self.assertEqual(186, len(cases))
        self.assertEqual({"pass", "punt", "shoot", "clear", "cancel"}, {case["kind"] for case in cases})
        passes = [case for case in cases if case["kind"] == "pass"]
        self.assertTrue(any(case["target_point"] is not None for case in passes))
        self.assertTrue(any(case["target_point"] is None for case in passes))
        self.assertEqual({1, -1}, {case["direction"] for case in cases})
        self.assertEqual({None, "mate", "opponent", "sent_off"}, {case.get("target_mode") for case in cases if case["kind"] == "clear"})
        self.assertTrue(all(case["target"] is None for case in cases if case["kind"] == "shoot"))
        self.assertTrue(all("keeper_y" in case for case in cases if case["kind"] == "shoot"))
        cancels = [case for case in cases if case["kind"] == "cancel"]
        self.assertEqual({0, 1}, {case["cancel_after"] for case in cancels})
        self.assertEqual({"PASS", "SHOOT", "CLEAR"}, {case["command"] for case in cancels})
        self.assertTrue(all(len(case["opponents"]) == 11 for case in cases))

    def test_make_cases_is_deterministic(self) -> None:
        """make_cases が固定乱数で同じケース列を返すことを確認する。"""
        self.assertEqual(module.make_cases(), module.make_cases())

    def test_output_is_written_under_given_directory(self) -> None:
        """出力先が指定ディレクトリの fixture.json で、原本ハッシュ辞書を返すことを確認する。"""
        self.assertEqual("fixture.json", self.path.name)
        self.assertEqual(self.output, self.path.parent)
        self.assertTrue(self.path.is_file())
        self.assertIsInstance(self.hashes, dict)
        self.assertIn("input", self.document)
        self.assertIn("reference", self.document)

    def test_generated_cases_keep_kinds_and_expected_keys(self) -> None:
        """生成ケースの種別と expected の観測キーが揃っていることを確認する。"""
        self.assertEqual(186, len(self.cases))
        self.assertEqual({"pass", "punt", "shoot", "clear", "cancel"}, {case["kind"] for case in self.cases})
        required = {"started", "position", "velocity", "owner", "events", "pass_counts", "shot_counts", "steps", "motion", "pending_cleared", "restart"}
        for case in self.cases:
            with self.subTest(kind=case["kind"], seed=case["seed"]):
                self.assertTrue(required <= set(case["expected"]))
                self.assertIsInstance(case["expected"]["started"], bool)

    def test_generated_cases_cover_restart_and_target_branches(self) -> None:
        """snapshot の再開あり・なし分岐と、受け手あり・なし分岐を生成結果が通ることを確認する。"""
        expected = [case["expected"] for case in self.cases]
        self.assertTrue(any(item["restart"] is not None for item in expected))
        self.assertTrue(any(item["restart"] is None for item in expected))
        self.assertTrue(any("target_action" in item for item in expected))
        self.assertTrue(any("target_action" not in item for item in expected))

    def test_generated_cases_cover_cancel_and_resolution_paths(self) -> None:
        """取消し後に予約が消えた場合と、刻みを進めて解決した場合の両方が含まれることを確認する。"""
        cancelled = [case for case in self.cases if case["cancel_after"] is not None]
        self.assertEqual(12, len(cancelled))
        self.assertTrue(all(case["expected"]["pending_cleared"] for case in self.cases))
        self.assertTrue(any(case["expected"]["steps"] > 0 for case in self.cases))
        self.assertTrue(all(0 <= case["expected"]["steps"] <= module.MAX_STEPS for case in self.cases))

    def test_generated_cases_record_engine_outcomes(self) -> None:
        """パス・シュートの集計とイベント通知が、実エンジン適用の結果として記録されることを確認する。"""
        pass_totals = sum(sum(case["expected"]["pass_counts"].values()) for case in self.cases)
        shot_totals = sum(sum(case["expected"]["shot_counts"].values()) for case in self.cases)
        self.assertGreater(pass_totals + shot_totals, 0)
        events = [event for case in self.cases for event in case["expected"]["events"]]
        self.assertIsInstance(events, list)

    def test_write_pending_kick_fixture_checks_sources_on_success(self) -> None:
        """正常終了時も原本変更検査が hashes で呼ばれることを確認する。"""
        with tempfile.TemporaryDirectory() as directory:
            source = self.copy_fixture(Path(directory))
            with mock.patch.object(module, "write_fixture", return_value=(source, {})), \
                    mock.patch.object(module, "assert_sources_unchanged") as check:
                with mock.patch.object(module, "make_cases", return_value=[]):
                    path, hashes = module.write_pending_kick_fixture(Path(directory))
            check.assert_called_once_with({})
            self.assertEqual(source, path)
            self.assertEqual({}, hashes)
            document = json.loads(source.read_text(encoding="utf-8"))
            self.assertEqual({"cases": []}, document["pending_kick"])

    def test_write_pending_kick_fixture_checks_sources_when_generation_fails(self) -> None:
        """ケース生成が例外で終わっても原本変更検査が実行され、例外が呼び出し側へ伝わることを確認する。"""
        with tempfile.TemporaryDirectory() as directory:
            source = self.copy_fixture(Path(directory))
            with mock.patch.object(module, "write_fixture", return_value=(source, {})), \
                    mock.patch.object(module, "assert_sources_unchanged") as check, \
                    mock.patch.object(module, "make_cases", side_effect=RuntimeError("boom")):
                with self.assertRaises(RuntimeError):
                    module.write_pending_kick_fixture(Path(directory))
            check.assert_called_once_with({})

    def test_write_pending_kick_fixture_propagates_source_change_error(self) -> None:
        """原本変更検査が失敗した場合に、例外が成功扱いされず呼び出し側へ伝わることを確認する。"""
        with tempfile.TemporaryDirectory() as directory:
            source = self.copy_fixture(Path(directory))
            with mock.patch.object(module, "write_fixture", return_value=(source, {})), \
                    mock.patch.object(module, "assert_sources_unchanged", side_effect=ValueError("changed")), \
                    mock.patch.object(module, "make_cases", return_value=[]):
                with self.assertRaises(ValueError):
                    module.write_pending_kick_fixture(Path(directory))


if __name__ == "__main__":
    unittest.main()
