"""開発者CLIの警告・エラー一件。"""

from __future__ import annotations

from dataclasses import dataclass


# {
#   責務: [CliIssue: 警告またはエラー一件の修正対象と理由を保持する]
#   フィールド: [target: 修正対象の種類; path: 対象のパスや引数。不明なら空文字; rule: 安定した分類名; reason: 理由の説明]
# }
@dataclass(frozen=True)
class CliIssue:
    target: str
    path: str
    rule: str
    reason: str
