"""知性指標 fixture 生成器が、判断差・危険罰則・配置ケースと原本検査の各分岐を通ることを検査する。"""

import json
import shutil
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from scripts.core.settings import FIELD
from scripts.tools import godot_intelligence_fixture as module


class IntelligenceFixtureTests(unittest.TestCase):
    """choice_metrics・risk_metrics・配置ケースと write_intelligence_fixture の正常系・失敗系を確認する。"""

    @classmethod
    def setUpClass(cls) -> None:
        """実エンジンで fixture を一度だけ生成し、以降のテストで共有する。"""
        cls._directory = tempfile.TemporaryDirectory()
        cls.output = Path(cls._directory.name) / "generated"
        cls.path, cls.hashes = module.write_intelligence_fixture(cls.output)
        cls.document = json.loads(cls.path.read_text(encoding="utf-8"))
        cls.intelligence = cls.document["intelligence"]

    @classmethod
    def tearDownClass(cls) -> None:
        """共有した一時ディレクトリを削除する。"""
        cls._directory.cleanup()

    def copy_fixture(self, directory: Path) -> Path:
        """生成済み fixture を指定ディレクトリへ複製し、そのパスを返す。"""
        target = directory / "fixture.json"
        shutil.copyfile(self.path, target)
        return target

    def test_choice_metrics_covers_every_gap_and_intelligence(self) -> None:
        """choice_metrics が僅差・明白な差の全組を一度ずつ数え、正解数が試行数の範囲に収まることを確認する。"""
        rows = module.choice_metrics()
        self.assertEqual(len(module.GAPS) * len(module.INTELLIGENCES), len(rows))
        self.assertEqual({(g, i) for g in module.GAPS for i in module.INTELLIGENCES},
                         {(row["gap"], row["intelligence"]) for row in rows})
        for row in rows:
            with self.subTest(gap=row["gap"], intelligence=row["intelligence"]):
                self.assertGreaterEqual(row["correct"], 0)
                self.assertLessEqual(row["correct"], module.TRIALS)

    def test_choice_metrics_is_deterministic(self) -> None:
        """choice_metrics が固定乱数seedにより同じ結果を返すことを確認する。"""
        self.assertEqual(module.choice_metrics(), module.choice_metrics())

    def test_risk_metrics_returns_one_row_per_intelligence(self) -> None:
        """risk_metrics が知性ごとに1行を作り、引数と罰則の2値を記録することを確認する。"""
        rows = module.risk_metrics()
        self.assertEqual(list(module.INTELLIGENCES), [row["intelligence"] for row in rows])
        for row in rows:
            with self.subTest(intelligence=row["intelligence"]):
                self.assertEqual([0.12, 0.9, 0.35, 0.75], row["args"])
                self.assertEqual(2, len(row["penalty"]))

    def test_base_layout_places_every_player_and_the_actor_away_from_owner(self) -> None:
        """base_layout が22人分の位置を作り、判断する選手を保持者から離して置くことを確認する。"""
        layout = module.base_layout()
        self.assertEqual(22, len([name for name in layout if name.startswith(("HOME:", "AWAY:"))]))
        self.assertEqual([float(FIELD.centerx), float(FIELD.centery)], layout[module.OWNER])
        self.assertAlmostEqual(220.0, abs(layout[module.ACTOR][0] - layout[module.OWNER][0]))

    def test_make_cases_covers_crowd_and_occupancy_kinds_for_each_intelligence(self) -> None:
        """make_cases が混雑8段階と占有3段階を、知性ごとに作ることを確認する。"""
        cases = module.make_cases()
        self.assertEqual(len(module.INTELLIGENCES) * (8 + 3), len(cases))
        self.assertEqual({"crowd", "occupancy"}, {case["kind"] for case in cases})
        crowd_counts = {case["count"] for case in cases if case["kind"] == "crowd"}
        self.assertEqual(set(range(8)), crowd_counts)
        occupancy_counts = {case["count"] for case in cases if case["kind"] == "occupancy"}
        self.assertEqual(set(range(3)), occupancy_counts)
        self.assertEqual(set(module.INTELLIGENCES), {case["intelligence"] for case in cases})

    def test_make_cases_is_deterministic(self) -> None:
        """make_cases が同じケース列を返すことを確認する。"""
        self.assertEqual(module.make_cases(), module.make_cases())

    def test_output_is_written_under_given_directory(self) -> None:
        """出力先が指定ディレクトリの fixture.json で、原本ハッシュ辞書を返すことを確認する。"""
        self.assertEqual("fixture.json", self.path.name)
        self.assertEqual(self.output, self.path.parent)
        self.assertTrue(self.path.is_file())
        self.assertIsInstance(self.hashes, dict)
        self.assertIn("input", self.document)

    def test_generated_document_keeps_intelligence_sections(self) -> None:
        """生成 fixture の intelligence に試行数・判断差・罰則・ケースが揃っていることを確認する。"""
        self.assertEqual(module.TRIALS, self.intelligence["trials"])
        self.assertEqual(len(module.GAPS) * len(module.INTELLIGENCES), len(self.intelligence["choices"]))
        self.assertEqual(len(module.INTELLIGENCES), len(self.intelligence["risks"]))
        self.assertEqual(len(module.make_cases()), len(self.intelligence["cases"]))

    def test_generated_cases_record_expected_observations(self) -> None:
        """各ケースの expected に順位・混雑・価値・レーン・押し離しの観測値が入ることを確認する。"""
        required = {"rank", "congestion", "value", "occupancy", "lane", "widening", "pushed", "push"}
        for case in self.intelligence["cases"]:
            with self.subTest(kind=case["kind"], count=case["count"]):
                self.assertTrue(required <= set(case["expected"]))
                self.assertEqual(module.OWNER, case["owner"])
                self.assertEqual(module.ACTOR, case["actor"])
                self.assertEqual(module.MATES[-1], case["pusher"])

    def test_write_intelligence_fixture_checks_sources_on_success(self) -> None:
        """正常終了時も原本変更検査が hashes で呼ばれ、intelligence キーが書かれることを確認する。"""
        with tempfile.TemporaryDirectory() as directory:
            source = self.copy_fixture(Path(directory))
            with mock.patch.object(module, "write_fixture", return_value=(source, {})), \
                    mock.patch.object(module, "assert_sources_unchanged") as check, \
                    mock.patch.object(module, "choice_metrics", return_value=[]), \
                    mock.patch.object(module, "risk_metrics", return_value=[]), \
                    mock.patch.object(module, "make_cases", return_value=[]):
                path, hashes = module.write_intelligence_fixture(Path(directory))
            check.assert_called_once_with({})
            self.assertEqual(source, path)
            self.assertEqual({}, hashes)
            document = json.loads(source.read_text(encoding="utf-8"))
            self.assertEqual({"trials": module.TRIALS, "choices": [], "risks": [], "cases": []},
                             document["intelligence"])

    def test_write_intelligence_fixture_checks_sources_when_generation_fails(self) -> None:
        """ケース生成が例外で終わっても原本変更検査が実行され、例外が呼び出し側へ伝わることを確認する。"""
        with tempfile.TemporaryDirectory() as directory:
            source = self.copy_fixture(Path(directory))
            with mock.patch.object(module, "write_fixture", return_value=(source, {})), \
                    mock.patch.object(module, "assert_sources_unchanged") as check, \
                    mock.patch.object(module, "make_cases", side_effect=RuntimeError("boom")):
                with self.assertRaises(RuntimeError):
                    module.write_intelligence_fixture(Path(directory))
            check.assert_called_once_with({})

    def test_write_intelligence_fixture_propagates_source_change_error(self) -> None:
        """原本変更検査が失敗した場合に、例外が成功扱いされず呼び出し側へ伝わることを確認する。"""
        with tempfile.TemporaryDirectory() as directory:
            source = self.copy_fixture(Path(directory))
            with mock.patch.object(module, "write_fixture", return_value=(source, {})), \
                    mock.patch.object(module, "assert_sources_unchanged", side_effect=ValueError("changed")), \
                    mock.patch.object(module, "choice_metrics", return_value=[]), \
                    mock.patch.object(module, "risk_metrics", return_value=[]), \
                    mock.patch.object(module, "make_cases", return_value=[]):
                with self.assertRaises(ValueError):
                    module.write_intelligence_fixture(Path(directory))


if __name__ == "__main__":
    unittest.main()
