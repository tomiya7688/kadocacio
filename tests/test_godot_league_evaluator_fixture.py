"""リーグ評価CLIのGodot参照fixture生成器が、集計・CSV・小数表記・--processes の検査の参照値を作り、書き出せることを検査する。"""

import csv
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from scripts.tools import godot_league_evaluator_fixture as module


class LeagueEvaluatorFixtureTests(unittest.TestCase):
    """_rows・_csv_texts・_process_cases・document・write_fixture の正常系と失敗系を確認する。"""

    @classmethod
    def setUpClass(cls) -> None:
        """参照結果を一度だけ作り、以降のテストで共有する。"""
        cls.document = module.document()

    def test_rows_mix_win_draw_and_failed_match(self) -> None:
        """合成の試合が勝ち・引き分け・未完走の評価失敗を含むことを確認する。"""
        rows = module._rows()
        self.assertTrue(any(row["evaluation_failed"] for row in rows))
        self.assertTrue(any(row["home_score"] == row["away_score"] and row["fulltime"] for row in rows))
        self.assertTrue(all(row["wall_seconds"] == 0.0 for row in rows))

    def test_telemetry_rows_carry_nonzero_measurements(self) -> None:
        """計測の欄（行動・混雑・体力）を0でない値で持ち、同数の行動の並びを含むことを確認する。"""
        rows = module._telemetry_rows()
        self.assertTrue(any(row["home_telemetry"]["command_counts"] for row in rows if "home_telemetry" in row))
        self.assertTrue(any(row["home_telemetry"]["crowded_player_ratio"] > 0.0 for row in rows if "home_telemetry" in row))
        self.assertTrue(any(row["home_remaining_stamina"] > 0.0 for row in rows if "home_remaining_stamina" in row))
        first = rows[0]["home_telemetry"]["command_counts"]
        self.assertEqual(list(first.items())[0][1], list(first.values())[0])
        self.assertEqual(list(first), list(dict(sorted(first.items(), key=lambda item: -item[1])).keys()))
        self.assertIn("telemetry_csv", self.document)
        self.assertIn("telemetry_summary", self.document)

    def test_csv_texts_start_with_bom_and_use_crlf(self) -> None:
        """書き出したCSVの全文がBOMで始まり、改行がCRLFであることを確認する。"""
        csv_texts = self.document["csv"]
        for name, text in csv_texts.items():
            with self.subTest(file=name):
                self.assertTrue(text.startswith("\ufeff"))
                if name != "commands":
                    self.assertIn("\r\n", text)

    def test_team_csv_has_the_python_column_order(self) -> None:
        """チーム表の見出しが Python 版の列の順と一致することを確認する。"""
        header = next(csv.reader(io.StringIO(self.document["csv"]["team_summary"].lstrip("\ufeff"))))
        self.assertEqual(
            [
                "team_id",
                "team_name",
                "matches",
                "won",
                "drawn",
                "lost",
                "goals_for",
                "goals_against",
                "shots_for",
                "shots_against",
                "takeaways",
                "turnovers",
                "goal_difference",
                "average_possession_share",
                "average_remaining_stamina",
                "average_crowded_ratio",
                "average_team_width",
            ],
            header,
        )

    def test_process_cases_accept_auto_and_reject_zero(self) -> None:
        """--processes の例に、受け入れる値と拒否する値の両方が含まれることを確認する。"""
        processes = self.document["processes"]
        self.assertTrue(processes["auto"])
        self.assertTrue(processes["4"])
        self.assertFalse(processes["0"])
        self.assertFalse(processes["x"])

    def test_py_float_cases_record_python_repr(self) -> None:
        """小数の参照が Python の repr と同じ表記を持つことを確認する。"""
        for item in self.document["py_float"]:
            with self.subTest(value=item["value"]):
                self.assertEqual(repr(item["value"]), item["text"])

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
        self.assertEqual(self.document["summary"], written["summary"])


if __name__ == "__main__":
    unittest.main()
