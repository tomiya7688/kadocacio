from __future__ import annotations

import io
import tempfile
import unittest
from copy import deepcopy
from pathlib import Path
from unittest.mock import patch

from scripts.core.stat_scale import current_scale_metadata
from scripts.tools import godot_team_contract as contract


# {
#   責務: [GodotTeamContractTests: Python正本からの契約導出・独立性・明示保存・失敗時の保護を検査します]
#   フィールド: []
# }
class GodotTeamContractTests(unittest.TestCase):
    # {
    #   責務: [test_derived_contract_matches_python_reference: 現行の契約値と能力の互換キーがPython正本と一致することを確認します]
    #   処理: [1: 保存済み契約の鮮度を確認します; 2: 導出値のスケール・能力・別名を確認します]
    #   引数: []
    #   戻り値: [None: 意味や既定値の変化を試験失敗へ反映します]
    # }
    def test_derived_contract_matches_python_reference(self):
        # 保存済みJSONの比較だけでなく、必要な互換キーも個別に確認します。
        self.assertTrue(contract.check_contract())
        data = contract.build_contract()
        self.assertEqual(data["scale"]["current"], current_scale_metadata())
        self.assertEqual(set(data["stat_keys"]), set(data["stat_fallbacks"]))
        self.assertEqual(data["stat_fallbacks"]["DashSpeed"], "Speed")
        self.assertEqual(data["stat_fallbacks"]["Intelligence"], "Mental")
        self.assertEqual(data["stat_fallbacks"]["ZoneMarking"], "ZoneMarking")
        self.assertEqual(data["stat_fallbacks"]["ShotPower"], "Kick")
        self.assertEqual(data["player_aliases"]["Name"][0], "名前")

    # {
    #   責務: [test_fallback_extraction_ignores_nonconstant_and_unrelated_calls: 静的に対象と判断できるplayer_statの旧キーだけを抽出する条件を確認します]
    #   処理: [1: 無関係な呼出しと定数・動的値の呼出しを隔離ソースへ書きます; 2: 元の抽出・既定値規則を確認します]
    #   引数: []
    #   戻り値: [None: 抽出条件の変化を試験失敗へ反映します]
    # }
    def test_fallback_extraction_ignores_nonconstant_and_unrelated_calls(self):
        # 実際のplayer.pyを変更せず、ASTの抽出条件だけを確認します。
        source = """
other(raw, 'Ignored')
obj.player_stat(raw, 'Ignored')
player_stat(raw)
player_stat(raw, variable)
player_stat(raw, 123)
player_stat(raw, 'DashSpeed', legacy_key='Speed')
player_stat(raw, 'ShotPower', legacy_key=variable)
"""
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "scripts/match").mkdir(parents=True)
            (root / "scripts/match/player.py").write_text(source, encoding="utf-8")
            with patch.object(contract, "PROJECT_ROOT", root):
                result = contract.stat_fallbacks()
        self.assertNotIn("Ignored", result)
        self.assertEqual(result["DashSpeed"], "Speed")
        self.assertEqual(result["ShotPower"], "Kick")

    # {
    #   責務: [test_contract_cli_detects_drift_and_explicitly_regenerates: 保存は明示した場合だけ行い、古い契約を成功と扱わないことを確認します]
    #   処理: [1: 隔離先の欠落契約を確認します; 2: 明示再生成と成功を確認します; 3: 内容の変更後に鮮度不一致を確認します]
    #   引数: []
    #   戻り値: [None: 保存・比較・終了コードの違いを試験失敗へ反映します]
    # }
    def test_contract_cli_detects_drift_and_explicitly_regenerates(self):
        # 正式のteam_contract.jsonを上書きせず、同じCLIを一時フォルダへ向けます。
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "data/contract.json"
            self.assertFalse(contract.check_contract(path))
            with patch.object(contract, "CONTRACT_PATH", path):
                self.assertEqual(contract.main(["--write"]), 0)
            self.assertTrue(contract.check_contract(path))
            with patch.object(contract, "check_contract", return_value=True):
                self.assertEqual(contract.main([]), 0)
            path.write_text("{}", encoding="utf-8")
            self.assertFalse(contract.check_contract(path))
            with patch.object(contract, "check_contract", return_value=False):
                self.assertEqual(contract.main([]), 1)

    # {
    #   責務: [test_contract_snapshot_does_not_mutate_reference_constants: 契約の編集がPython正本の共有辞書へ戻らないことを確認します]
    #   処理: [1: 原本を復元できる範囲で契約を作ります; 2: 別名とタイプの入れ子値を編集します; 3: 正本の不変を確認します]
    #   引数: []
    #   戻り値: [None: コピー共有を試験失敗へ反映し、失敗時も正本の値を復元します]
    # }
    def test_contract_snapshot_does_not_mutate_reference_constants(self):
        # 失敗する旧実装でも、他のテストやゲーム設定に変更を残さないようにします。
        player_type = next(iter(contract.TYPE_PREFERENCES))
        isolated_preference = deepcopy(contract.TYPE_PREFERENCES[player_type])
        with (
            patch.dict(contract.PLAYER_KEY_ALIASES),
            patch.dict(contract.TYPE_PREFERENCES, {player_type: isolated_preference}),
        ):
            aliases_before = deepcopy(contract.PLAYER_KEY_ALIASES)
            preferences_before = deepcopy(contract.TYPE_PREFERENCES)
            snapshot = contract.build_contract()
            snapshot["player_aliases"]["Name"] = ["変更"]
            snapshot["type_preferences"][player_type]["test_extension"] = 123
            self.assertEqual(contract.PLAYER_KEY_ALIASES, aliases_before)
            self.assertEqual(contract.TYPE_PREFERENCES, preferences_before)

    # {
    #   責務: [test_partial_write_preserves_existing_contract: 本文の書込途中で失敗しても既存契約が壊れないことを確認します]
    #   処理: [1: 隔離先へ既存本文を保存します; 2: 部分書込後に失敗するI/Oを模擬します; 3: 元本文と一時ファイルの後片付けを確認します]
    #   引数: []
    #   戻り値: [None: 既存データの破損・偽成功・一時ファイル残存を試験失敗へ反映します]
    # }
    def test_partial_write_preserves_existing_contract(self):
        # 復元不能な失敗を実ファイルでは発生させず、隔離した保存先だけを使います。
        with tempfile.TemporaryDirectory() as folder:
            target = Path(folder) / "contract.json"
            target.write_text("original\n", encoding="utf-8")
            original_write = Path.write_text

            # {
            #   責務: [fail_after_partial_write: 書込先に途中の本文だけを残して失敗するI/Oを模擬します]
            #   処理: [1: 部分本文を隔離先へ保存します; 2: PermissionErrorを送出します]
            #   引数: [path: 模擬書込先; text: 本来の本文; encoding: 呼び出し元が指定した文字コード]
            #   戻り値: [int: 値を返さず、書込失敗を送出します]
            # }
            def fail_after_partial_write(path, text, encoding=None):
                # 実チーム・正式契約には接続しない失敗注入です。
                original_write(path, "partial", encoding=encoding)
                raise PermissionError("simulated partial write")

            with (
                patch.object(contract, "CONTRACT_PATH", target),
                patch.object(contract, "contract_text", return_value="new\n"),
                patch.object(Path, "write_text", fail_after_partial_write),
            ):
                try:
                    status = contract.main(["--write"])
                except OSError:
                    # 旧実装でも破損を検査し、CLIの例外処理は別試験で確認します。
                    status = 2
            self.assertEqual(status, 2)
            self.assertEqual(target.read_text(encoding="utf-8"), "original\n")
            self.assertEqual(list(Path(folder).iterdir()), [target])

    # {
    #   責務: [test_cli_reports_io_and_source_errors: 読込・解析エラーを終了コード2で表示し、成功に置き換えないことを確認します]
    #   処理: [1: I/O・構文・静的導出の各失敗を模擬します; 2: CLIの状態とエラー表示を確認します]
    #   引数: []
    #   戻り値: [None: 例外漏れ・偽成功・説明不足を試験失敗へ反映します]
    # }
    def test_cli_reports_io_and_source_errors(self):
        # 削除や権限変更を使わず、契約比較の失敗だけを注入します。
        for error in (OSError("unreadable"), SyntaxError("broken source"), ValueError("invalid alias")):
            with self.subTest(error=type(error).__name__), patch.object(contract, "check_contract", side_effect=error), patch("sys.stdout", new_callable=io.StringIO) as output:
                self.assertEqual(contract.main([]), 2)
                self.assertIn("GODOT CONTRACT: ERROR", output.getvalue())

    # {
    #   責務: [test_replace_failure_preserves_existing_contract: 最後の置換が失敗しても旧本文と他ファイルを保持することを確認します]
    #   処理: [1: 隔離先へ旧本文と無関係なファイルを用意します; 2: 置換失敗を注入します; 3: 原本と一時ファイルの後片付けを確認します]
    #   引数: []
    #   戻り値: [None: 本文破損・不要な削除・偽成功を試験失敗へ反映します]
    # }
    def test_replace_failure_preserves_existing_contract(self):
        from scripts.tools import godot_team_contract_repository as repository

        # ファイルロックや実データの権限変更を行わず、置換失敗だけを模擬します。
        with tempfile.TemporaryDirectory() as folder:
            target = Path(folder) / "contract.json"
            other = Path(folder) / "keep.txt"
            target.write_text("original\n", encoding="utf-8")
            other.write_text("keep", encoding="utf-8")
            with (
                patch.object(contract, "CONTRACT_PATH", target),
                patch.object(contract, "contract_text", return_value="new\n"),
                patch.object(repository.os, "replace", side_effect=PermissionError("locked")),
            ):
                self.assertEqual(contract.main(["--write"]), 2)
            self.assertEqual(target.read_text(encoding="utf-8"), "original\n")
            self.assertEqual(other.read_text(encoding="utf-8"), "keep")
            self.assertEqual(set(Path(folder).iterdir()), {target, other})

    # {
    #   責務: [test_source_fallbacks_reject_invalid_or_conflicting_constants: 旧キーの誤型や矛盾を不正な契約へ書き出さないことを確認します]
    #   処理: [1: 誤型・矛盾を持つソースを解析します; 2: 同一の明示キーの繰返しは受理することも確認します]
    #   引数: []
    #   戻り値: [None: 不正定数の誤受理または一貫した定数の誤拒否を試験失敗へ反映します]
    # }
    def test_source_fallbacks_reject_invalid_or_conflicting_constants(self):
        from scripts.tools.godot_team_contract_builder import GodotTeamContractBuilder

        # 型不正や巡回順による最後勝ちを、生成前の説明付き失敗として扱います。
        for value in ("None", "1", "False"):
            with self.subTest(value=value), self.assertRaisesRegex(ValueError, "must be a string"):
                GodotTeamContractBuilder.extract_stat_fallbacks(f"player_stat(raw, 'DashSpeed', legacy_key={value})")
        source = "player_stat(raw, 'DashSpeed', legacy_key='Speed')\n"
        with self.assertRaisesRegex(ValueError, "Conflicting legacy_key"):
            GodotTeamContractBuilder.extract_stat_fallbacks(source + "player_stat(raw, 'DashSpeed', legacy_key='Kick')")
        self.assertEqual(GodotTeamContractBuilder.extract_stat_fallbacks(source * 2)["DashSpeed"], "Speed")


if __name__ == "__main__":
    unittest.main()
