"""書込み系CLIの処理位置と変更対象の記録。"""

from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path


# {
#   責務: [CliProgress: 途中で失敗しても変更済みの対象と失敗位置を特定できるようにする]
#   フィールド: [current: 処理中のファイル; changed: 書き換えたファイル。dry-runでは書き換える予定のファイル; skipped: 対象外として読み飛ばしたファイル]
# }
@dataclass
class CliProgress:
    current: Path | None = None
    changed: list[Path] = field(default_factory=list)
    skipped: list[Path] = field(default_factory=list)
