"""開発者CLIのファイル書込みを一時ファイル経由の原子的な置換にそろえる。

実装は scripts/core/atomic_file.py にある。ここはCLIが使う公開関数と、試験の差し替え点を持つ薄い層。
"""

from __future__ import annotations

from pathlib import Path

from scripts.core import atomic_file


# {
#   責務: [_write_content: 開いた一時ファイルへ内容を書く。失敗注入テストの差し替え点]
#   処理: [1: 渡された内容をそのまま書き込む]
#   引数: [handle: 書込み先の開いたファイル; content: 書く文字列またはバイト列]
#   戻り値: [None: ファイルへ書く。失敗はOSError]
# }
def _write_content(handle, content) -> None:
    handle.write(content)


# {
#   責務: [atomic_write_bytes: バイト列をCLIの書込み経路で原子的に置き換える]
#   処理: [1: 共通処理へ委ね、書込み関数に_write_contentを渡す]
#   引数: [path: 書込み先; data: 書くバイト列]
#   戻り値: [None: 対象を置き換える。失敗はOSErrorなど]
# }
def atomic_write_bytes(path: Path, data: bytes) -> None:
    atomic_file.atomic_write_bytes(path, data, writer=_write_content)


# {
#   責務: [atomic_write_text: 文字列をCLIの書込み経路で原子的に置き換える]
#   処理: [1: 共通処理へ委ね、書込み関数に_write_contentを渡す]
#   引数: [path: 書込み先; text: 書く文字列; encoding: 文字コード]
#   戻り値: [None: 対象を置き換える。失敗はOSErrorなど]
# }
def atomic_write_text(path: Path, text: str, *, encoding: str = "utf-8") -> None:
    atomic_file.atomic_write_text(path, text, encoding=encoding, writer=_write_content)
