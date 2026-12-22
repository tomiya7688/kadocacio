"""Godot能力値対応表の生成・未参照主キー検出・合成入力での回帰を検査します。"""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

from scripts.core.paths import PROJECT_ROOT
from scripts.tools import godot_stat_usage as usage


LEGACY_KEYS = {"Kick", "Speed", "Stamina", "Technique", "Jump", "Physical"}


# {
#   責務: [GodotStatUsageTests: 実契約での主キー参照・旧キー分類・表の鮮度と合成入力の未参照検出を検査します]
#   フィールド: []
# }
class GodotStatUsageTests(unittest.TestCase):
    # {
    #   責務: [test_all_primary_keys_are_used_in_godot: 全主キーと行動傾向がGodotの試合演算で参照されていることを確認します]
    #   処理: [1: 実契約から未参照キーを求めます; 2: 空であることを確認します]
    #   引数: []
    #   戻り値: [None: 未参照キーがあれば試験失敗です]
    # }
    def test_all_primary_keys_are_used_in_godot(self):
        # 失敗時は未参照キーを表示し、どの能力が未使用かを読み取れるようにします。
        self.assertEqual(usage.unused_primary_keys(PROJECT_ROOT), [])

    # {
    #   責務: [test_legacy_keys_are_classified_and_mapped: 旧キー6種が旧キーに分類され、それぞれに対応する主キーがあることを確認します]
    #   処理: [1: 実契約の対応行を組み立てます; 2: 旧キーの集合を比べます; 3: 各旧キーの対応主キーが1件以上あることを確認します]
    #   引数: []
    #   戻り値: [None: 分類や対応の欠落を試験失敗へ反映します]
    # }
    def test_legacy_keys_are_classified_and_mapped(self):
        # 旧キーの集合が変わったら、表とこの試験の両方を見直す前提にします。
        rows = usage.build_rows(PROJECT_ROOT)
        legacy = {row.key: row for row in rows if row.kind == usage.KIND_LEGACY}
        self.assertEqual(set(legacy), LEGACY_KEYS)
        for key, row in legacy.items():
            self.assertGreaterEqual(len(row.related_keys), 1, key)

    # {
    #   責務: [test_doc_matches_generated_table: 保存済みの対応表が現在の生成結果と一致することを確認します]
    #   処理: [1: 実契約の対応行を組み立てます; 2: 保存済みファイルと本文を比べます]
    #   引数: []
    #   戻り値: [None: 表の陳腐化を試験失敗へ反映します]
    # }
    def test_doc_matches_generated_table(self):
        # 差分が出た場合は --write で明示的に再生成する前提です。
        rows = usage.build_rows(PROJECT_ROOT)
        self.assertTrue(usage.doc_is_current(rows, PROJECT_ROOT))

    # {
    #   責務: [test_synthetic_input_detects_unused_key: 一時ディレクトリの合成入力で未参照の主キーだけを検出できることを確認します]
    #   処理: [1: 契約・player.py・GDファイルを一時ディレクトリに作ります; 2: 未参照キーと参照済みキーを比べます; 3: 行動傾向のsnake参照も数えることを確認します]
    #   引数: []
    #   戻り値: [None: 検出結果の誤りを試験失敗へ反映します]
    # }
    def test_synthetic_input_detects_unused_key(self):
        contract = {
            "stat_keys": ["Alpha", "Beta", "ZoneMarking", "Kick"],
            "style_fields": {"zone_marking": "ZoneMarking"},
            "stat_fallbacks": {"Alpha": "Kick", "Beta": "Kick", "ZoneMarking": "ZoneMarking", "Kick": "Kick"},
        }
        player = (
            'self.alpha = player_stat(raw, "Alpha", legacy_key="Kick")\n'
            'self.beta = player_stat(raw, "Beta", legacy_key="Kick")\n'
            'self.zone = player_stat(raw, "ZoneMarking")\n'
        )
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "godot/data").mkdir(parents=True)
            (root / "godot/data/team_contract.json").write_text(json.dumps(contract), encoding="utf-8")
            (root / "scripts/match").mkdir(parents=True)
            (root / "scripts/match/player.py").write_text(player, encoding="utf-8")
            (root / "godot/scripts/match").mkdir(parents=True)
            # Alphaは直接、ZoneMarkingはsnake_caseの文字列で参照します。Betaは参照しません。
            (root / "godot/scripts/match/a.gd").write_text('var x = "Alpha"\nvar z = "zone_marking"\n', encoding="utf-8")
            self.assertEqual(usage.unused_primary_keys(root), ["Beta"])
            rows = {row.key: row for row in usage.build_rows(root)}
        self.assertEqual(rows["Alpha"].godot_files, ("godot/scripts/match/a.gd",))
        self.assertEqual(rows["ZoneMarking"].kind, usage.KIND_STYLE)
        self.assertEqual(rows["Kick"].kind, usage.KIND_LEGACY)
        self.assertEqual(rows["Kick"].related_keys, ("Alpha", "Beta"))


if __name__ == "__main__":
    unittest.main()
