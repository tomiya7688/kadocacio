"""読んだテンプレート一件（既定を含む）の位置と内容を持つ型。pygameに依存しない。"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path


# {
#   責務: [TemplateEntry: 読んだテンプレート一件（既定を含む）の位置と内容を保持する]
#   フィールド: [template_id: テンプレートID（既定は default）; path: 保存先のファイル; is_default: 既定（leagues.json）か;
#     payload: 読めた元のJSON内容。読めなければNone]
# }
@dataclass
class TemplateEntry:
    template_id: str
    path: Path
    is_default: bool
    payload: dict | None
