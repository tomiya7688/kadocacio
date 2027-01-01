"""開発者CLIの失敗を分類名と終了コードつきで伝える例外。"""

from __future__ import annotations

from scripts.tools.cli_exit_code import ExitCode


# {
#   責務: [CliFailure: 失敗の分類名と終了コードを指定し、共通の失敗処理へそのまま渡す]
#   フィールド: [rule: 安定した分類名（例: gh-failed、no-issue）; code: 終了コード; message: 人向けの理由]
# }
class CliFailure(RuntimeError):
    # {
    #   責務: [__init__: 分類名・終了コード・理由を持つ失敗を作る]
    #   処理: [1: 理由を例外メッセージとして保持する; 2: 分類名と終了コードを記録する]
    #   引数: [rule: 安定した分類名; code: 終了コード; message: 人向けの理由]
    #   戻り値: [None: 例外を初期化する]
    # }
    def __init__(self, rule: str, code: ExitCode, message: str) -> None:
        super().__init__(message)
        self.rule = rule
        self.code = code
