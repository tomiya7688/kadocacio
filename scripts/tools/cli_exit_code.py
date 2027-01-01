"""開発者CLIで共通の終了コード。"""

from __future__ import annotations

from enum import IntEnum


# {
#   責務: [ExitCode: 開発者CLIの終了コードを失敗の分類ごとに固定する]
#   フィールド: [SUCCESS: 成功; VALIDATION: 入力データの検証失敗; USAGE: 引数や出力指定の誤り; EXECUTION: 入出力などの実行失敗; PARTIAL: 一部を書いた後の失敗]
# }
class ExitCode(IntEnum):
    SUCCESS = 0
    VALIDATION = 1
    USAGE = 2
    EXECUTION = 3
    PARTIAL = 4
