"""書込み系開発者CLIの実行・失敗分類・結果出力。"""

from __future__ import annotations

import argparse
import json
import sys
import traceback
from pathlib import Path
from typing import Callable

from scripts.tools.cli_atomic_write import atomic_write_text
from scripts.tools.cli_exit_code import ExitCode
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_progress import CliProgress
from scripts.tools.cli_render import emit
from scripts.tools.cli_result import CliResult


# 壊れた入力データが原因とみなす例外。
DATA_ERRORS = (ValueError, TypeError, KeyError, AttributeError)


# {
#   責務: [_classify: 例外を安定した分類名と終了コードへ対応付ける]
#   処理: [1: 文字コードとJSON構文を先に判定; 2: データ不正・入出力・中断・その他を判定する]
#   引数: [error: 発生した例外]
#   戻り値: [tuple: 分類名と終了コード]
# }
def _classify(error: BaseException) -> tuple[str, ExitCode]:
    if isinstance(error, UnicodeError):
        return "invalid-encoding", ExitCode.VALIDATION
    if isinstance(error, json.JSONDecodeError):
        return "invalid-json", ExitCode.VALIDATION
    if isinstance(error, DATA_ERRORS):
        return "invalid-data", ExitCode.VALIDATION
    if isinstance(error, OSError):
        return "io-error", ExitCode.EXECUTION
    if isinstance(error, KeyboardInterrupt):
        return "interrupted", ExitCode.EXECUTION
    return "unexpected-error", ExitCode.EXECUTION


# {
#   責務: [_write_report: 結果JSONを途中状態が残らないように書き出す]
#   処理: [1: 親フォルダを作る; 2: 同じフォルダの一時ファイルへ書いて原子的に置き換える]
#   引数: [path: 出力先; result: 実行結果]
#   戻り値: [None: ファイルを書く。失敗はOSError]
# }
def _write_report(path: Path, result: CliResult) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    atomic_write_text(path, json.dumps(result.to_dict(), ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


# {
#   責務: [_output_issue: 変更を始める前に出力先の指定誤りを検出する]
#   処理: [1: フォルダ指定を拒否; 2: 上書き指定のない既存ファイルを拒否する]
#   引数: [args: 解析済み引数]
#   戻り値: [CliIssue | None: 問題があればその内容]
# }
def _output_issue(args: argparse.Namespace) -> CliIssue | None:
    if not args.output:
        return None
    path = Path(args.output)
    if path.is_dir():
        return CliIssue("output", str(path), "output-is-directory", "ファイルを指定してください")
    if path.exists() and not args.overwrite:
        return CliIssue("output", str(path), "output-exists", "上書きするには--overwriteを指定してください")
    return None


# {
#   責務: [_execute: 書込み処理を実行し成功・失敗・部分成功を結果にまとめる]
#   処理: [1: 処理を呼ぶ; 2: 例外は分類し、書込み後なら部分成功にする; 3: 変更対象と読み飛ばしを記録する]
#   引数: [command: コマンド名; args: 解析済み引数; operation: CliProgressを受け要約・説明・警告を返す処理]
#   戻り値: [CliResult: 実行結果]
# }
def _execute(command: str, args: argparse.Namespace, operation: Callable) -> CliResult:
    progress = CliProgress()
    result = CliResult(command=command)
    try:
        summary, message, warnings = operation(progress)
        result.warnings.extend(warnings)
    except (Exception, KeyboardInterrupt) as error:
        if args.debug:
            traceback.print_exc(file=sys.stderr)
        rule, result.exit_code = _classify(error)
        summary, message = dict(progress.details), "失敗しました（ファイルは変更していません）"
        if progress.changed and not args.dry_run:
            result.exit_code = ExitCode.PARTIAL
            message = "一部のファイルを変更した後で失敗しました"
        result.errors.append(CliIssue("file", str(progress.current or ""), rule, f"{type(error).__name__}: {error}"))
    result.summary = {"message": message, "dry_run": args.dry_run, "changed": len(progress.changed), **summary}
    action = "would_modify" if args.dry_run else "modified"
    result.artifacts = [{"path": str(path), "action": action} for path in progress.changed]
    result.warnings.extend(
        CliIssue("file", str(path), "skipped-non-object", "最上位がオブジェクトではないため対象外")
        for path in progress.skipped
    )
    return result


# {
#   責務: [run_mutation: 書込み系CLIの出力指定・実行・出力を共通の順序で行う]
#   処理: [1: 出力先の誤りは処理前に終了; 2: 処理を実行; 3: dry-run以外は指定の結果ファイルを書く; 4: 結果を表示する]
#   引数: [command: コマンド名; args: 解析済み引数; operation: CliProgressを受け要約・説明・警告を返す処理]
#   戻り値: [int: 終了コード]
# }
def run_mutation(command: str, args: argparse.Namespace, operation: Callable) -> int:
    issue = _output_issue(args)
    if issue:
        result = CliResult(command, ExitCode.USAGE, {"message": "出力先の指定に誤りがあります"}, errors=[issue])
    else:
        result = _execute(command, args, operation)
        if args.output and args.dry_run:
            result.warnings.append(
                CliIssue("output", args.output, "dry-run-no-output", "dry-runのため結果ファイルは書きません")
            )
        elif args.output:
            report = {"path": args.output, "action": "report"}
            result.artifacts.append(report)
            try:
                _write_report(Path(args.output), result)
            except OSError as error:
                result.artifacts.remove(report)
                wrote = any(item["action"] == "modified" for item in result.artifacts)
                result.exit_code = ExitCode.PARTIAL if wrote else ExitCode.EXECUTION
                result.errors.append(CliIssue("output", args.output, "io-error", f"{type(error).__name__}: {error}"))
    emit(result, json_mode=args.json)
    return int(result.exit_code)
