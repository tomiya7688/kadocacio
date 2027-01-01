"""Create the developer match reproduction JSON files without overwriting them."""

from __future__ import annotations

import json
import os
import uuid
from pathlib import Path


# {
#   責務: [write_new_json: 調査用JSONを既存ファイルを上書きせず新規作成し、途中失敗の部分ファイルを残さない]
#   処理: [1: 有限値のJSON文字列を先に作り、失敗時はディスクに触れない; 2: 同じフォルダに一意な一時ファイルへ全文を書く; 3: os.linkで宛先名を排他的に付け、既存があれば失敗させる; 4: 成否にかかわらず一時ファイルを消す]
#   引数: [path: 親フォルダが存在する新規の保存先; payload: 保存するJSON対応値]
#   戻り値: [None: 宛先に全文を保存する。既存先・親不存在・書込失敗はOSError、非有限値はValueError]
# }
def write_new_json(path: Path, payload: object) -> None:
    # 文字列化を先に終えるので、NaNなどの不正値では一時ファイルも作られない。
    text = json.dumps(payload, ensure_ascii=False, indent=2, allow_nan=False) + "\n"
    # 同じフォルダの一意な名前を使い、os.linkで宛先を排他的に付ける（os.replaceは上書きするので使わない）。
    temporary = path.with_name(f".{path.name}.{uuid.uuid4().hex}.tmp")
    try:
        with temporary.open("x", encoding="utf-8") as output:
            output.write(text)
        os.link(temporary, path)
    finally:
        # 既存先での失敗や途中失敗の一時ファイルを残さない。
        temporary.unlink(missing_ok=True)
