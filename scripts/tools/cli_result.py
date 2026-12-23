"""開発者CLIの共通出力モデル。"""

from __future__ import annotations

from dataclasses import asdict, dataclass, field

from scripts.tools.cli_exit_code import ExitCode
from scripts.tools.cli_issue import CliIssue


# {
#   責務: [CliResult: 人向け表示とJSON表示が共有する一回の実行結果を保持する]
#   フィールド: [command: コマンド名; exit_code: 終了コード; summary: 件数などの要約; warnings: 警告; errors: エラー; artifacts: 変更・生成した対象]
# }
@dataclass
class CliResult:
    command: str
    exit_code: ExitCode = ExitCode.SUCCESS
    summary: dict = field(default_factory=dict)
    warnings: list[CliIssue] = field(default_factory=list)
    errors: list[CliIssue] = field(default_factory=list)
    artifacts: list[dict] = field(default_factory=list)

    # {
    #   責務: [status: 終了コードから結果の状態語を導く]
    #   処理: [1: 成功はpass、部分成功はpartial、それ以外はfailにする]
    #   引数: []
    #   戻り値: [str: pass・partial・failのいずれか]
    # }
    @property
    def status(self) -> str:
        if self.exit_code == ExitCode.SUCCESS:
            return "pass"
        return "partial" if self.exit_code == ExitCode.PARTIAL else "fail"

    # {
    #   責務: [to_dict: JSON出力の固定した6項目を作る]
    #   処理: [1: 状態とコマンド名と要約を並べる; 2: 警告とエラーを辞書へ変換する]
    #   引数: []
    #   戻り値: [dict: status・command・summary・warnings・errors・artifacts]
    # }
    def to_dict(self) -> dict:
        return {
            "status": self.status,
            "command": self.command,
            "summary": self.summary,
            "warnings": [asdict(issue) for issue in self.warnings],
            "errors": [asdict(issue) for issue in self.errors],
            "artifacts": self.artifacts,
        }
