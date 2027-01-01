"""チーム能力値の自動調整の依頼条件（画面とCLIで共有する値）。"""

from __future__ import annotations

from dataclasses import dataclass


# {
#   責務: [AdjustRequest: 自動調整の依頼条件を表す（GUIの操作とCLIの引数を同じ形にする）]
#   フィールド: [scope: "team"（チーム全体）か"player"（選手1人）; player_index: scopeがplayerの時の選手の位置（0始まり）;
#     targets: 基準値の上書き（カテゴリIDから値へ。指定時は設定へ保存する）; include_hidden: 裏パラメータを含むか（Noneなら設定に従う）]
# }
@dataclass(frozen=True)
class AdjustRequest:
    scope: str = "team"
    player_index: int | None = None
    targets: dict[str, int] | None = None
    include_hidden: bool | None = None
