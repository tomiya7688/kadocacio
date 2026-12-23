"""CliResultを人向けまたはJSONで標準出力へ書く。"""

from __future__ import annotations

import json
import sys
from typing import TextIO

from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_result import CliResult


ACTION_LABELS = {"modified": "変更済み", "would_modify": "変更予定", "report": "結果ファイル"}


# {
#   責務: [_write_line: コンソールの文字コードで表せない文字があっても出力を失敗させない]
#   処理: [1: 出力先の文字コードで表せない文字を置き換える; 2: 改行を付けて書く]
#   引数: [stream: 出力先; text: 一行の文字列]
#   戻り値: [None: streamへ書く]
# }
def _write_line(stream: TextIO, text: str) -> None:
    encoding = getattr(stream, "encoding", None) or "utf-8"
    stream.write(text.encode(encoding, errors="replace").decode(encoding) + "\n")


# {
#   責務: [_issue_text: 警告とエラーを人が読める一行にする]
#   処理: [1: 分類名・対象・パス・理由を並べる]
#   引数: [label: 警告かエラーの見出し; issue: 表示する一件]
#   戻り値: [str: 表示行]
# }
def _issue_text(label: str, issue: CliIssue) -> str:
    return f"{label}: [{issue.rule}] {issue.target} {issue.path}: {issue.reason}"


# {
#   責務: [emit: 同じ結果を指定の形式で出力する]
#   処理: [1: JSON指定なら一つのオブジェクトをASCIIで標準出力へ書く; 2: それ以外は要約・対象・警告を標準出力、エラーを標準エラーへ書く]
#   引数: [result: 実行結果; json_mode: JSONで出力するか]
#   戻り値: [None: 標準出力と標準エラーへ書く]
# }
def emit(result: CliResult, *, json_mode: bool) -> None:
    if json_mode:
        # ASCIIにしてコンソールの文字コードに依存しないようにする。
        sys.stdout.write(json.dumps(result.to_dict(), ensure_ascii=True) + "\n")
        return
    _write_line(sys.stdout, result.summary.get("message", result.status))
    for key, value in result.summary.items():
        if key != "message":
            _write_line(sys.stdout, f"  {key}: {value}")
    for artifact in result.artifacts:
        _write_line(sys.stdout, f"  {ACTION_LABELS[artifact['action']]}: {artifact['path']}")
    for issue in result.warnings:
        _write_line(sys.stdout, _issue_text("警告", issue))
    for issue in result.errors:
        _write_line(sys.stderr, _issue_text("エラー", issue))
