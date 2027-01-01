"""AI評価CLIのGodot参照fixture生成器が、入力の検査・計画・書き換え・集計の各分岐を通ることを検査する。"""

import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from scripts.tools import godot_ai_evaluator_fixture as module


class AiEvaluatorFixtureTests(unittest.TestCase):
    """_error_case・_plan_case・_variant_case・_stable_summary・document・write_fixture の正常系と失敗系を確認する。"""

    @classmethod
    def setUpClass(cls) -> None:
        """参照結果を一度だけ作り、以降のテストで共有する。"""
        cls.document = module.document()

    def test_error_case_reports_ok_value_and_rule(self) -> None:
        """_error_case が成功時は値、入力誤り時は分類名を返すことを確認する。"""
        self.assertEqual({"ok": True, "value": 3, "rule": ""}, module._error_case(lambda: 3))
        failing = module._error_case(lambda: module.ai_evaluator._parse_values("abc"))
        self.assertEqual({"ok": False, "value": None, "rule": "invalid-value"}, failing)

    def test_values_and_processes_cover_success_and_failure(self) -> None:
        """入力の例に成功と失敗の両方が含まれ、失敗には分類名があることを確認する。"""
        values = self.document["values"]
        self.assertTrue(values["0,2750,5500"]["ok"])
        self.assertFalse(values["abc"]["ok"])
        self.assertTrue(all(case["rule"] for case in values.values() if not case["ok"]))
        processes = self.document["processes"]
        self.assertTrue(processes["auto"]["ok"])
        self.assertFalse(processes["x"]["ok"])

    def test_parameters_record_canonical_or_rule(self) -> None:
        """能力名の例が正規化された名前か、分類名を持つことを確認する。"""
        parameters = self.document["parameters"]
        self.assertTrue(parameters["インテリジェンス"]["ok"])
        self.assertFalse(parameters["存在しない能力"]["ok"])

    def test_plan_case_success_records_plan_fields(self) -> None:
        """正常な計画の例が対象・相手・能力・仕事数などの項目を持つことを確認する。"""
        plan = self.document["plans"]["default"]
        self.assertTrue(plan["ok"])
        self.assertEqual("", plan["rule"])
        self.assertEqual(module.FIXED_CPU_COUNT, plan["cpu_count"])

    def test_plan_case_failure_records_rule(self) -> None:
        """不正な計画の例が成否の偽と分類名を持つことを確認する。"""
        plan = self.document["plans"]["bad_value"]
        self.assertFalse(plan["ok"])
        self.assertEqual("invalid-value", plan["rule"])
        self.assertIn("input", plan)

    def test_variant_case_rewrites_starter_and_bench(self) -> None:
        """_variant_case が先発と控えの能力値を同じ範囲の整数の文字列にすることを確認する。"""
        variant = module._variant_case(6000)
        self.assertEqual("5500", variant["starter"])
        self.assertEqual("5500", variant["bench"])
        self.assertIn("[インテリジェンス=6000]", variant["name"])

    def test_stable_summary_sorts_ties_by_name(self) -> None:
        """_stable_summary が同数の行動を名前順に並べ、多い順を保つことを確認する。"""
        summary = module._stable_summary(module._aggregate_rows())
        self.assertEqual(["IDLE", "WALK"], list(summary["average_command_counts"].keys()))
        rows = module._aggregate_rows()
        for row in rows:
            row["metrics"]["command_counts"] = {"WALK": 3, "IDLE": 1}
        ordered = module._stable_summary(rows)["average_command_counts"]
        self.assertEqual(["WALK", "IDLE"], list(ordered.keys()))

    def test_aggregate_rows_has_one_measured_and_one_truncated(self) -> None:
        """集計用の合成の行が完走と途中打ち切りを一件ずつ持つことを確認する。"""
        rows = module._aggregate_rows()
        self.assertEqual([True, False], [row["simulation"]["fulltime"] for row in rows])
        self.assertTrue(all(row["status"] == "measured" for row in rows))

    def test_document_contains_every_section(self) -> None:
        """document が入力・計画・書き換え・集計の各節を含み、書き出せる値だけを持つことを確認する。"""
        for key in (
            "values",
            "processes",
            "parameters",
            "parameter_aliases",
            "synthetic_teams",
            "plans",
            "variants",
            "aggregate",
        ):
            with self.subTest(section=key):
                self.assertIn(key, self.document)
        json.dumps(self.document, allow_nan=False)

    def test_write_fixture_writes_into_the_fixture_root(self) -> None:
        """write_fixture が指定の保存先へ同じ内容のJSONを書き、そのパスを返すことを確認する。"""
        with tempfile.TemporaryDirectory() as folder:
            with mock.patch.object(module, "FIXTURE_ROOT", Path(folder) / "nested"):
                path = module.write_fixture()
            self.assertEqual(module.FIXTURE_NAME, path.name)
            written = json.loads(path.read_text(encoding="utf-8"))
        self.assertEqual(module.FORMAT, written["format"])
        self.assertEqual(module.VERSION, written["version"])


if __name__ == "__main__":
    unittest.main()
