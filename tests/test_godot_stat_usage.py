"""Godot能力値対応表の生成・未参照主キー検出・合成入力での回帰を検査します。"""

from __future__ import annotations

import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from scripts.core.paths import PROJECT_ROOT
from scripts.tools import godot_stat_usage as usage


LEGACY_KEYS = {"Kick", "Speed", "Stamina", "Technique", "Jump", "Physical"}


# {
#   責務: [write_synthetic_project: 合成の契約・player.py・GDファイルを一時ディレクトリに作ります]
#   処理: [1: 主キーAlphaと旧キーKickの契約を書きます; 2: Alphaだけを読むplayer.pyを書きます; 3: 渡された本文のGDファイルを書きます]
#   引数: [root: 一時ディレクトリのパス; gd_text: godot/scripts/match/a.gd に書く本文]
#   戻り値: [None: 合成入力のファイルを作成します]
# }
def write_synthetic_project(root: Path, gd_text: str) -> None:
    # 契約はAlphaを主キー、KickをAlphaの旧キーとして置きます。
    contract = {
        "stat_keys": ["Alpha", "Kick"],
        "style_fields": {},
        "stat_fallbacks": {"Alpha": "Kick"},
    }
    (root / "godot/data").mkdir(parents=True)
    (root / "godot/data/team_contract.json").write_text(json.dumps(contract), encoding="utf-8")
    (root / "scripts/match").mkdir(parents=True)
    (root / "scripts/match/player.py").write_text('self.alpha = player_stat(raw, "Alpha", legacy_key="Kick")\n', encoding="utf-8")
    (root / "godot/scripts/match").mkdir(parents=True)
    (root / "godot/scripts/match/a.gd").write_text(gd_text, encoding="utf-8")


# {
#   責務: [GodotStatUsageMainTests: write_docとmainの全分岐を一時ディレクトリの合成入力で検査します]
#   フィールド: []
# }
class GodotStatUsageMainTests(unittest.TestCase):
    # {
    #   責務: [run_main: PROJECT_ROOTを一時ディレクトリへ差し替えてmainを実行し、標準出力と終了コードを返します]
    #   処理: [1: PROJECT_ROOTを差し替えます; 2: 標準出力を捕捉します; 3: main(argv)を呼びます]
    #   引数: [root: 一時ディレクトリのパス; argv: CLI引数のリスト]
    #   戻り値: [tuple[str, int]: 標準出力の文字列と終了コードです]
    # }
    def run_main(self, root: Path, argv: list[str]) -> tuple[str, int]:
        # 実リポジトリのdocを書き換えないよう、必ず一時ディレクトリを参照させます。
        buffer = io.StringIO()
        with mock.patch.object(usage, "PROJECT_ROOT", root), contextlib.redirect_stdout(buffer):
            code = usage.main(argv)
        return buffer.getvalue(), code

    # {
    #   責務: [test_write_doc_creates_parent_and_saves_render: write_docが無いdocディレクトリを作り、生成本文を保存することを確認します]
    #   処理: [1: docディレクトリが無い一時ディレクトリを用意します; 2: write_docを呼びます; 3: 返却パスと保存本文を比べます]
    #   引数: []
    #   戻り値: [None: 保存結果の誤りを試験失敗へ反映します]
    # }
    def test_write_doc_creates_parent_and_saves_render(self):
        # 親ディレクトリの作成と本文の一致を同時に確かめます。
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            write_synthetic_project(root, 'var x = "Alpha"\n')
            self.assertFalse((root / "doc").exists())
            path = usage.write_doc(root)
            self.assertEqual(path, root / usage.DOC_RELATIVE)
            self.assertTrue(path.is_file())
            self.assertEqual(path.read_text(encoding="utf-8"), usage.render_markdown(usage.build_rows(root)))

    # {
    #   責務: [test_main_without_args_prints_table_only: 引数なしで対応表を標準出力へ出し、ファイルを作らないことを確認します]
    #   処理: [1: 合成入力を作ります; 2: 引数なしでmainを呼びます; 3: 出力本文・終了コード・docの不在を確認します]
    #   引数: []
    #   戻り値: [None: 表示や副作用の誤りを試験失敗へ反映します]
    # }
    def test_main_without_args_prints_table_only(self):
        # 表示だけの経路では、保存先を作らないことも確認します。
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            write_synthetic_project(root, 'var x = "Alpha"\n')
            output, code = self.run_main(root, [])
            self.assertEqual(output, usage.render_markdown(usage.build_rows(root)))
            self.assertEqual(code, 0)
            self.assertFalse((root / usage.DOC_RELATIVE).exists())

    # {
    #   責務: [test_main_write_saves_doc_and_reports_path: --writeで対応表を保存し、保存先を表示することを確認します]
    #   処理: [1: 合成入力を作ります; 2: --writeでmainを呼びます; 3: 表示文・保存本文・終了コードを確認します]
    #   引数: []
    #   戻り値: [None: 保存の誤りを試験失敗へ反映します]
    # }
    def test_main_write_saves_doc_and_reports_path(self):
        # 表示文の保存先は write_doc が返すパスと同じである必要があります。
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            write_synthetic_project(root, 'var x = "Alpha"\n')
            output, code = self.run_main(root, ["--write"])
            expected_path = root / usage.DOC_RELATIVE
            self.assertEqual(output, f"GODOT STAT USAGE: GENERATED {expected_path}\n")
            self.assertEqual(code, 0)
            self.assertEqual(
                expected_path.read_text(encoding="utf-8"),
                usage.render_markdown(usage.build_rows(root)),
            )

    # {
    #   責務: [test_main_check_passes_when_all_used_and_fresh: 全主キーが参照済みで表も最新なら PASS と終了コード0になることを確認します]
    #   処理: [1: 合成入力と最新の表を作ります; 2: --checkでmainを呼びます; 3: PASS表示と終了コード0を確認します]
    #   引数: []
    #   戻り値: [None: 判定の誤りを試験失敗へ反映します]
    # }
    def test_main_check_passes_when_all_used_and_fresh(self):
        # 未参照も陳腐化もない場合だけ成功にします。
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            write_synthetic_project(root, 'var x = "Alpha"\n')
            usage.write_doc(root)
            output, code = self.run_main(root, ["--check"])
            self.assertEqual(output, "GODOT STAT USAGE: PASS\n")
            self.assertEqual(code, 0)

    # {
    #   責務: [test_main_check_reports_unused_and_missing_doc: 未参照の主キーと表の欠落を両方報告し、終了コード1を返すことを確認します]
    #   処理: [1: 参照しないGDを置き、表を作らない; 2: --checkでmainを呼びます; 3: 未参照行と陳腐化行の順序と終了コードを確認します]
    #   引数: []
    #   戻り値: [None: 報告内容の誤りを試験失敗へ反映します]
    # }
    def test_main_check_reports_unused_and_missing_doc(self):
        # 表が無い場合は欠落も陳腐化として扱うため、2行とも出ます。
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            write_synthetic_project(root, "var x = 1\n")
            output, code = self.run_main(root, ["--check"])
            self.assertEqual(
                output,
                "GODOT STAT USAGE: UNUSED PRIMARY KEYS: Alpha\n"
                "GODOT STAT USAGE: STALE; run python -m scripts.tools.godot_stat_usage --write\n",
            )
            self.assertEqual(code, 1)

    # {
    #   責務: [test_main_check_reports_stale_doc_only: 参照は揃っていて表だけが古い場合に、陳腐化だけを報告することを確認します]
    #   処理: [1: 参照済みのGDと古い表を作ります; 2: --checkでmainを呼びます; 3: 陳腐化の行だけと終了コード1を確認します]
    #   引数: []
    #   戻り値: [None: 陳腐化判定の誤りを試験失敗へ反映します]
    # }
    def test_main_check_reports_stale_doc_only(self):
        # 未参照の行が出ないことも同時に確認します。
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            write_synthetic_project(root, 'var x = "Alpha"\n')
            (root / usage.DOC_RELATIVE).parent.mkdir(parents=True)
            (root / usage.DOC_RELATIVE).write_text("古い表\n", encoding="utf-8")
            output, code = self.run_main(root, ["--check"])
            self.assertEqual(
                output,
                "GODOT STAT USAGE: STALE; run python -m scripts.tools.godot_stat_usage --write\n",
            )
            self.assertNotIn("UNUSED", output)
            self.assertEqual(code, 1)

    # {
    #   責務: [test_main_check_reports_error_when_contract_missing: 契約ファイルが無いときにERRORを表示し、終了コード2を返すことを確認します]
    #   処理: [1: 契約を置かない一時ディレクトリを用意します; 2: --checkでmainを呼びます; 3: ERR表示と終了コード2を確認します]
    #   引数: []
    #   戻り値: [None: 例外時の終了コードの誤りを試験失敗へ反映します]
    # }
    def test_main_check_reports_error_when_contract_missing(self):
        # OSErrorは成功と誤表示せず、終了コード2へ反映されることを確認します。
        with tempfile.TemporaryDirectory() as folder:
            output, code = self.run_main(Path(folder), ["--check"])
            self.assertTrue(output.startswith("GODOT STAT USAGE: ERROR: "), output)
            self.assertEqual(code, 2)

    # {
    #   責務: [test_main_check_reports_error_when_contract_is_invalid_json: 契約JSONが壊れているときにERRORを表示し、終了コード2を返すことを確認します]
    #   処理: [1: 壊れたJSONの契約を作ります; 2: --checkでmainを呼びます; 3: ERR表示と終了コード2を確認します]
    #   引数: []
    #   戻り値: [None: 構文エラーの扱いの誤りを試験失敗へ反映します]
    # }
    def test_main_check_reports_error_when_contract_is_invalid_json(self):
        # ValueErrorも同じ経路で終了コード2になることを確認します。
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "godot/data").mkdir(parents=True)
            (root / "godot/data/team_contract.json").write_text("{", encoding="utf-8")
            output, code = self.run_main(root, ["--check"])
            self.assertTrue(output.startswith("GODOT STAT USAGE: ERROR: "), output)
            self.assertEqual(code, 2)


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
