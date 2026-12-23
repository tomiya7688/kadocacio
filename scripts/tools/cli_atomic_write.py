"""開発者CLIのファイル書込みを一時ファイル経由の原子的な置換にそろえる。"""

from __future__ import annotations

import os
import shutil
import tempfile
from pathlib import Path


# {
#   責務: [_write_content: 開いた一時ファイルへ内容を書く。失敗注入テストの差し替え点]
#   処理: [1: 渡された内容をそのまま書き込む]
#   引数: [handle: 書込み先の開いたファイル; content: 書く文字列またはバイト列]
#   戻り値: [None: ファイルへ書く。失敗はOSError]
# }
def _write_content(handle, content) -> None:
    handle.write(content)


# {
#   責務: [_replace_with_temporary: 同じフォルダの一時ファイルへ内容を書いてから対象へ置き換える]
#   処理: [1: 一時ファイルを作る; 2: 内容を書いて保存する; 3: 既存ファイルの権限を写す; 4: 対象へ置き換える; 5: 失敗時は一時ファイルを消して例外を再送出する]
#   引数: [path: 置換先; content: 書く内容; binary: バイト列で書くか; encoding: 文字列の文字コード]
#   戻り値: [None: 対象を置き換える。失敗時は対象を変えずにOSErrorなどを再送出する]
# }
def _replace_with_temporary(path: Path, content, *, binary: bool, encoding: str = "utf-8") -> None:
    # 置換は同じフォルダで行うと、OSの移動が原子的な置換になる。
    descriptor, name = tempfile.mkstemp(dir=path.parent, prefix=path.name + ".", suffix=".tmp")
    temporary = Path(name)
    try:
        with os.fdopen(descriptor, "wb" if binary else "w", **({} if binary else {"encoding": encoding})) as handle:
            _write_content(handle, content)
            handle.flush()
            os.fsync(handle.fileno())
        if path.exists():
            shutil.copymode(path, temporary)
        os.replace(temporary, path)
    except BaseException:
        temporary.unlink(missing_ok=True)
        raise


# {
#   責務: [atomic_write_bytes: バイト列をファイルへ途中状態を残さず書く]
#   処理: [1: 同じフォルダの一時ファイルへ書く; 2: 対象へ置き換える; 3: 失敗時は元の内容を残す]
#   引数: [path: 書込み先; data: 書くバイト列]
#   戻り値: [None: 対象を置き換える。失敗はOSErrorなど]
# }
def atomic_write_bytes(path: Path, data: bytes) -> None:
    _replace_with_temporary(path, data, binary=True)


# {
#   責務: [atomic_write_text: 文字列をファイルへ途中状態を残さず書く]
#   処理: [1: 同じフォルダの一時ファイルへ書く（改行変換はPathのwrite_textと同じ）; 2: 対象へ置き換える]
#   引数: [path: 書込み先; text: 書く文字列; encoding: 文字コード]
#   戻り値: [None: 対象を置き換える。失敗はOSErrorなど]
# }
def atomic_write_text(path: Path, text: str, *, encoding: str = "utf-8") -> None:
    _replace_with_temporary(path, text, binary=False, encoding=encoding)
