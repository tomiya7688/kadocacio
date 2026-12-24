"""保存先を一時ファイル経由で置き換える共通処理。

固定名の一時ファイルを使うと、同名の既存ファイルを壊し、失敗時に一時ファイルを残す。
ここでは一意な名前の一時ファイルを同じフォルダに作り、書込みが終わってから置き換える。
"""

from __future__ import annotations

import os
import secrets
import shutil
import stat
from pathlib import Path


# {
#   責務: [write_content: 開いた一時ファイルへ内容を書く既定の書込み関数]
#   処理: [1: 渡された内容をそのまま書き込む]
#   引数: [handle: 書込み先の開いたファイル; content: 書く文字列またはバイト列]
#   戻り値: [None: ファイルへ書く。失敗はOSError]
# }
def write_content(handle, content) -> None:
    handle.write(content)


# {
#   責務: [_create_temporary: 置換先と同じフォルダに、まだ無い名前の一時ファイルを新しく作る]
#   処理: [1: 保存先名を含めない短い一意な名前（.<16桁の16進>.tmp）を作る; 2: 排他的に作成し、権限は通常のopenと同じくumaskに従う; 3: 既にあれば名前を作り直す]
#   引数: [path: 置換先のパス]
#   戻り値: [tuple[int, Path]: 開いた記述子と一時ファイルのパス]
#   補足: [保存先名を含めないのは、長い名前（日本語80字など）で一時名が255バイトの上限を超えないようにするためです]
# }
def _create_temporary(path: Path) -> tuple[int, Path]:
    # Windowsでも内容をそのまま書けるようにバイナリ指定を付ける。
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_BINARY", 0)
    while True:
        temporary = path.parent / f".{secrets.token_hex(8)}.tmp"
        try:
            return os.open(temporary, flags, 0o666), temporary
        except FileExistsError:
            continue


# {
#   責務: [_discard_temporary: 失敗時の一時ファイルを消す。読取専用でも消せるよう書込み属性を戻す]
#   処理: [1: 存在すれば書込み属性を戻す; 2: 一時ファイルを消す; 3: 消せなかったOSErrorを返す（例外は出さない）]
#   引数: [temporary: 消す一時ファイルのパス]
#   戻り値: [OSError | None: 消せなかった時の理由。消せたらNone]
# }
def _discard_temporary(temporary: Path) -> OSError | None:
    try:
        if temporary.exists():
            os.chmod(temporary, stat.S_IREAD | stat.S_IWRITE)
        temporary.unlink(missing_ok=True)
    except OSError as error:
        return error
    return None


# {
#   責務: [_attach_note: 例外に注記を付ける。Python 3.10以前では注記を付けず、元の例外をそのまま保つ]
#   処理: [1: add_noteがあれば注記を付ける; 2: 無ければ何もしない]
#   引数: [error: 注記を付ける元の例外; message: 注記の文章]
#   戻り値: [None: 例外を変えない]
#   補足: [add_noteは3.11以降にだけあるため、無い版でAttributeErrorが元の例外を隠さないよう判定する]
# }
def _attach_note(error: BaseException, message: str) -> None:
    add_note = getattr(error, "add_note", None)
    if add_note is not None:
        add_note(message)


# {
#   責務: [_replace_with_temporary: 一時ファイルへ内容を書いてから対象へ置き換える]
#   処理: [1: 一時ファイルを作る; 2: 内容を書いて保存する; 3: 既存の対象があれば権限を写す; 4: 対象へ置き換える; 5: 失敗時は一時ファイルを消して例外を再送出する]
#   引数: [path: 置換先; content: 書く内容; binary: バイト列で書くか; encoding: 文字列の文字コード;
#          newline: 文字列の改行の扱い（Noneは既定の改行変換）; writer: 書込み関数（Noneなら既定の関数）]
#   戻り値: [None: 対象を置き換える。失敗時は対象を変えずにOSErrorなどを再送出する]
# }
def _replace_with_temporary(
    path: Path,
    content,
    *,
    binary: bool,
    encoding: str = "utf-8",
    newline: str | None = None,
    writer=None,
) -> None:
    write = writer or write_content
    descriptor, temporary = _create_temporary(path)
    try:
        options = {} if binary else {"encoding": encoding, "newline": newline}
        with os.fdopen(descriptor, "wb" if binary else "w", **options) as handle:
            write(handle, content)
            handle.flush()
            os.fsync(handle.fileno())
        if path.exists():
            shutil.copymode(path, temporary)
        os.replace(temporary, path)
    except BaseException as error:
        # 後始末の失敗で元の例外を隠さず、消せなかった一時ファイルの場所を注記に残す。
        cleanup_error = _discard_temporary(temporary)
        if cleanup_error is not None:
            _attach_note(error, f"一時ファイルを消せませんでした: {temporary} ({cleanup_error})")
        raise


# {
#   責務: [atomic_write_bytes: バイト列をファイルへ途中状態を残さず書く]
#   処理: [1: 同じフォルダの一意な一時ファイルへ書く; 2: 対象へ置き換える; 3: 失敗時は元の内容を残し一時ファイルを消す]
#   引数: [path: 書込み先; data: 書くバイト列; writer: 書込み関数（Noneなら既定の関数）]
#   戻り値: [None: 対象を置き換える。失敗はOSErrorなど]
# }
def atomic_write_bytes(path: Path, data: bytes, *, writer=None) -> None:
    _replace_with_temporary(path, data, binary=True, writer=writer)


# {
#   責務: [atomic_write_text: 文字列をファイルへ途中状態を残さず書く]
#   処理: [1: 同じフォルダの一意な一時ファイルへ書く; 2: 対象へ置き換える; 3: 失敗時は元の内容を残し一時ファイルを消す]
#   引数: [path: 書込み先; text: 書く文字列; encoding: 文字コード; newline: 改行の扱い（Noneは既定の改行変換、"\n"なら変換しない）; writer: 書込み関数（Noneなら既定の関数）]
#   戻り値: [None: 対象を置き換える。失敗はOSErrorなど]
# }
def atomic_write_text(
    path: Path,
    text: str,
    *,
    encoding: str = "utf-8",
    newline: str | None = None,
    writer=None,
) -> None:
    _replace_with_temporary(path, text, binary=False, encoding=encoding, newline=newline, writer=writer)
