"""チーム能力値の自動調整の結果（変更件数と調整前後の要約）。"""

from __future__ import annotations

from dataclasses import dataclass, field


# {
#   責務: [AdjustOutcome: 自動調整の結果（変更件数・基準値・調整前後の要約）を値として返す]
#   フィールド: [changes: 変更した能力値の項目数; changed_players: 値が変わった選手数; targets: 使った基準値; include_hidden: 使った裏パラメータ設定;
#     before: 調整前のカテゴリ別（平均, ランク）; after: 調整後のカテゴリ別（平均, ランク）]
# }
@dataclass(frozen=True)
class AdjustOutcome:
    changes: int
    changed_players: int
    targets: dict[str, int]
    include_hidden: bool
    before: dict[str, tuple[float, str]] = field(default_factory=dict)
    after: dict[str, tuple[float, str]] = field(default_factory=dict)
