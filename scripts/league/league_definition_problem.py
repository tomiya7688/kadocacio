"""リーグ定義の検査で見つけた問題一件の型と、その作り方。pygameに依存しない。"""

from __future__ import annotations

from dataclasses import dataclass

# 誤り（ゲームが読めない・意味が変わる）と注意（ゲームが補正して動く）を区別する印。
LEVEL_ERROR = "error"
LEVEL_WARNING = "warning"


# {
#   責務: [DefinitionProblem: テンプレートの検査で見つけた問題一件を保持する]
#   フィールド: [level: error（誤り）またはwarning（注意）; template_id: 対象のテンプレートID; path: 対象ファイルのパス;
#     location: JSON内の場所（例: リーグ一覧[2].上位リーグ）。ファイル全体ならば空文字; rule: 安定した分類名; reason: 人向けの理由]
# }
@dataclass(frozen=True)
class DefinitionProblem:
    level: str
    template_id: str
    path: str
    location: str
    rule: str
    reason: str


# {
#   責務: [make_problem: 問題一件を作る]
#   処理: [1: 引数をそのまま DefinitionProblem に入れる]
#   引数: [level: 誤りか注意か; template_id: テンプレートID; path: ファイルのパス; location: JSON内の場所; rule: 分類名; reason: 理由]
#   戻り値: [DefinitionProblem: 作った問題]
# }
def make_problem(level: str, template_id: str, path: str, location: str, rule: str, reason: str) -> DefinitionProblem:
    return DefinitionProblem(level, template_id, path, location, rule, reason)
