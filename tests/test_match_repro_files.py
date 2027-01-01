"""Keep new reproduction JSON files create-only and free of partial leftovers."""

import json
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from scripts.tools.match_repro_files import write_new_json


# {
#   責務: [MatchReproFilesTests: 再現JSONの新規作成専用の保存契約を外部境界から検査する]
#   フィールド: []
# }
class MatchReproFilesTests(unittest.TestCase):
    # {
    #   責務: [test_writes_new_file_with_japanese_json: 新規保存が日本語を保持した有効なJSONと末尾改行を書くことを確認する]
    #   処理: [1: 一時フォルダに新しい保存先を作る; 2: 日本語を含む値を保存する; 3: 読み直した値と末尾改行を確認する]
    #   引数: []
    #   戻り値: [None: 内容が違う場合は試験失敗]
    # }
    def test_writes_new_file_with_japanese_json(self):
        # 保存形式が人の確認と再読込の両方で同じ値になることを確かめる。
        with TemporaryDirectory() as folder:
            destination = Path(folder) / "入力.json"
            write_new_json(destination, {"name": "試験ホーム", "value": 1})
            text = destination.read_text(encoding="utf-8")
            self.assertEqual(json.loads(text), {"name": "試験ホーム", "value": 1})
            self.assertTrue(text.endswith("\n"))
            self.assertIn("試験ホーム", text)

    # {
    #   責務: [test_never_overwrites_existing_file: 既存ファイルを上書きせず元のバイトを保つことを確認する]
    #   処理: [1: 既存ファイルを作る; 2: 同じ宛先へ保存を試みる; 3: 例外と元のバイトを確認する]
    #   引数: []
    #   戻り値: [None: 上書きや例外の欠落は試験失敗]
    # }
    def test_never_overwrites_existing_file(self):
        # 調査証拠の保護を、既存ファイルの元バイトで確かめる。
        with TemporaryDirectory() as folder:
            destination = Path(folder) / "existing.json"
            original = b"existing evidence\r\n"
            destination.write_bytes(original)
            with self.assertRaises(FileExistsError):
                write_new_json(destination, {"value": 2})
            self.assertEqual(destination.read_bytes(), original)
            self.assertEqual(
                sorted(p.name for p in Path(folder).iterdir()), ["existing.json"]
            )

    # {
    #   責務: [test_non_finite_value_leaves_no_file: NaNを含む値では宛先も一時ファイルも作らないことを確認する]
    #   処理: [1: 非有限値を含む値を保存する; 2: ValueErrorを確認する; 3: フォルダが空のままであることを確認する]
    #   引数: []
    #   戻り値: [None: 部分ファイルや一時ファイルが残ると試験失敗]
    # }
    def test_non_finite_value_leaves_no_file(self):
        # 文字列化の失敗が、ディスク上の部分ファイルに変わらないことを確かめる。
        with TemporaryDirectory() as folder:
            destination = Path(folder) / "report.json"
            with self.assertRaises(ValueError):
                write_new_json(destination, {"value": float("nan")})
            self.assertEqual(list(Path(folder).iterdir()), [])

    # {
    #   責務: [test_failed_publish_removes_temporary_file: 公開に失敗した時も宛先と一時ファイルが残らないことを確認する]
    #   処理: [1: os.linkの失敗を模擬する; 2: OSErrorを確認する; 3: フォルダが空のままであることを確認する]
    #   引数: []
    #   戻り値: [None: 残骸が1件でもあれば試験失敗]
    # }
    def test_failed_publish_removes_temporary_file(self):
        # 途中失敗の一時ファイルを残さない後始末を確かめる。
        with TemporaryDirectory() as folder:
            destination = Path(folder) / "input.json"
            with patch(
                "scripts.tools.match_repro_files.os.link",
                side_effect=OSError("disk full"),
            ):
                with self.assertRaises(OSError):
                    write_new_json(destination, {"value": 3})
            self.assertEqual(list(Path(folder).iterdir()), [])


if __name__ == "__main__":
    unittest.main()
