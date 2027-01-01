"""再現確認のGodot参照fixture生成器が、入力の変更・最初の違い・書き出しの各分岐を通ることを検査する。"""

import copy
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from scripts.tools import godot_match_repro_fixture as module


class MatchReproFixtureTests(unittest.TestCase):
    """_starter・_mutations・_record_cases・_difference_cases・_difference_index・document・write_fixture の正常系と失敗系を確認する。"""

    @classmethod
    def setUpClass(cls) -> None:
        """参照結果を一度だけ作り、以降のテストで共有する。"""
        cls.document = module.document()

    def test_starter_assigns_goalkeeper_and_positions(self) -> None:
        """_starter が一番目を GK、以降を DF・MF・FW の順に割り振ることを確認する。"""
        self.assertEqual("GK", module._starter(1)["slot"][0])
        self.assertEqual("DF", module._starter(2)["slot"][0])
        self.assertEqual("MF", module._starter(6)["slot"][0])
        self.assertEqual("FW", module._starter(11)["slot"][0])

    def test_mutations_apply_change_and_remove(self) -> None:
        """_mutations の変更・削除の関数が、浅い鍵と深い鍵の両方で記録を書き換えることを確認する。"""
        mutations = dict(module._mutations())
        record = copy.deepcopy(module._base_record())
        self.assertEqual(record, mutations["正常"](copy.deepcopy(record)))
        changed = mutations["版違い"](copy.deepcopy(record))
        self.assertEqual(2, changed["version"])
        removed = mutations["ホームのidが無い"](copy.deepcopy(record))
        self.assertNotIn("id", removed["teams"]["home"])
        emptied = mutations["先発が空"](copy.deepcopy(record))
        self.assertEqual([], emptied["teams"]["away"]["starters"])
        no_settings = mutations["settingsが無い"](copy.deepcopy(record))
        self.assertNotIn("settings", no_settings)

    def test_record_cases_cover_accepted_and_rejected_inputs(self) -> None:
        """_record_cases が受け入れの例と拒否の例の両方を作り、拒否には記録を残すことを確認する。"""
        cases = self.document["records"]
        self.assertTrue(cases["正常"]["ok"])
        self.assertFalse(cases["形式違い"]["ok"])
        self.assertIn("record", cases["形式違い"])

    def test_difference_cases_record_first_difference_index(self) -> None:
        """_difference_cases が同じ・途中の違い・長さの違い・空の組の位置を記録することを確認する。"""
        indexes = [case["index"] for case in self.document["differences"]]
        self.assertEqual([None, None, 1, 1, 0], indexes)

    def test_difference_index_returns_none_for_identical_histories(self) -> None:
        """_difference_index が同じ履歴でNone、違う履歴で最初の位置を返すことを確認する。"""
        event = {"kind": "PASS", "time": 1.0, "team": "HOME"}
        self.assertIsNone(module._difference_index([event], [event]))
        self.assertEqual(0, module._difference_index([event], []))

    def test_document_contains_records_and_differences(self) -> None:
        """document が形式・版・記録・違いを含み、書き出せる値だけを持つことを確認する。"""
        self.assertEqual(module.FORMAT, self.document["format"])
        self.assertEqual(module.VERSION, self.document["version"])
        json.dumps(self.document, allow_nan=False)

    def test_write_fixture_writes_into_the_fixture_root(self) -> None:
        """write_fixture が指定の保存先へJSONを書き、そのパスを返すことを確認する。"""
        with tempfile.TemporaryDirectory() as folder:
            with mock.patch.object(module, "FIXTURE_ROOT", Path(folder) / "nested"):
                path = module.write_fixture()
            self.assertEqual(module.FIXTURE_NAME, path.name)
            written = json.loads(path.read_text(encoding="utf-8"))
        self.assertEqual(module.FORMAT, written["format"])


if __name__ == "__main__":
    unittest.main()
