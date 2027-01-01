"""Godot版負荷試験の参照fixture生成器が、計測の集計・対戦表・p50の参照値を作り、厳密なJSONとして書けることを検査する。"""

import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from scripts.tools import godot_league_stress_fixture as module


class LeagueStressFixtureTests(unittest.TestCase):
    """_p50・_timing_cases・_fixture_cases・document・write_fixture の正常系と失敗系を確認する。"""

    @classmethod
    def setUpClass(cls) -> None:
        """参照結果を一度だけ作り、以降のテストで共有する。"""
        cls.document = module.document()

    def test_p50_uses_the_same_position_rule_as_the_other_percentiles(self) -> None:
        """50パーセンタイルが、昇順の位置 int((件数-1)*0.5) の値をミリ秒で返すことを確認する。"""
        self.assertEqual(0.0, module._p50([]))
        self.assertEqual(20.0, module._p50([0.03, 0.01, 0.02]))
        self.assertEqual(20.0, module._p50([0.01, 0.02, 0.03, 0.04]))

    def test_timing_cases_keep_every_python_summary_key_and_p50(self) -> None:
        """計測の参照がPython本体の全ての項目とp50_msを持つことを確認する。"""
        expected_keys = {
            "samples",
            "average_ms",
            "p50_ms",
            "p95_ms",
            "p99_ms",
            "max_ms",
            "over_33ms",
            "over_50ms",
        }
        for case in self.document["timing"]:
            with self.subTest(name=case["name"]):
                self.assertEqual(expected_keys, set(case["summary"]))

    def test_timing_cases_include_the_empty_and_threshold_samples(self) -> None:
        """空の標本と閾値の境目（33.334ミリ秒・50ミリ秒）を含む標本が参照にあることを確認する。"""
        by_name = {case["name"]: case for case in self.document["timing"]}
        self.assertEqual(0, by_name["空の標本"]["summary"]["samples"])
        self.assertEqual(0.0, by_name["空の標本"]["summary"]["max_ms"])
        threshold = by_name["閾値の境目を含む標本"]["summary"]
        self.assertGreater(threshold["over_33ms"], 0)
        self.assertGreater(threshold["over_50ms"], 0)
        self.assertLess(threshold["over_50ms"], threshold["over_33ms"])

    def test_fixture_cases_match_build_fixtures_order_and_keys(self) -> None:
        """対戦表の参照が、試合の並びと項目名を Python 本体の build_fixtures と同じに保つことを確認する。"""
        case = next(item for item in self.document["fixtures"] if item["name"] == "三チーム・五試合")
        expected = case["expected"]
        self.assertEqual(5, len(expected))
        self.assertEqual("stress90:001", expected[0]["id"])
        self.assertEqual(["t1", "t2"], [expected[0]["home_id"], expected[0]["away_id"]])
        self.assertEqual(["t3", "t1"], [expected[1]["home_id"], expected[1]["away_id"]])
        self.assertEqual(
            {
                "id",
                "year",
                "league",
                "round",
                "day",
                "home_id",
                "away_id",
                "home_name",
                "away_name",
                "fixture_type",
                "competition_label",
                "played",
                "home_score",
                "away_score",
                "watched",
            },
            set(expected[0]),
        )

    def test_duplicate_ids_take_the_next_team(self) -> None:
        """同じIDの組になったとき、対戦の相手が次のチームへずれることを確認する。"""
        case = next(item for item in self.document["fixtures"] if item["name"] == "同じIDを含む選択肢")
        first = case["expected"][0]
        self.assertEqual("x", first["home_id"])
        self.assertEqual("y", first["away_id"])

    def test_too_few_choices_record_an_empty_reference(self) -> None:
        """選択肢が一つの場合は Python 本体が例外になるため、参照を空として記録することを確認する。"""
        case = next(item for item in self.document["fixtures"] if item["name"] == "選択肢が一つ（誤り）")
        self.assertEqual([], case["expected"])

    def test_document_is_strict_json(self) -> None:
        """document が NaN などを含まず、厳密なJSONとして書けることを確認する。"""
        json.dumps(self.document, allow_nan=False)
        self.assertEqual(module.FORMAT, self.document["format"])
        self.assertEqual(module.VERSION, self.document["version"])

    def test_write_fixture_writes_into_the_fixture_root(self) -> None:
        """write_fixture が指定の保存先へ同じ内容のJSONを書き、そのパスを返すことを確認する。"""
        with tempfile.TemporaryDirectory() as folder:
            with mock.patch.object(module, "FIXTURE_ROOT", Path(folder) / "nested"):
                path = module.write_fixture()
            self.assertEqual(module.FIXTURE_NAME, path.name)
            written = json.loads(path.read_text(encoding="utf-8"))
        self.assertEqual(self.document["fixtures"], written["fixtures"])


if __name__ == "__main__":
    unittest.main()
