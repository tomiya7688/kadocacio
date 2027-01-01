"""書込み系開発者CLIの実行・失敗分類・結果出力。"""

from __future__ import annotations

import argparse
import json
import os
import sys
import traceback
from pathlib import Path
from typing import Callable, Iterable

from scripts.tools.cli_atomic_write import atomic_write_text
from scripts.tools.cli_exit_code import ExitCode
from scripts.tools.cli_failure import CliFailure
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_progress import CliProgress, _file_identity
from scripts.tools.cli_render import emit
from scripts.tools.cli_result import CliResult


# 壊れた入力データが原因とみなす例外。
DATA_ERRORS = (ValueError, TypeError, KeyError, AttributeError)


# {
#   責務: [OutputConflictError: 結果ファイルの出力先が変更対象と重なったことを、書込み前の中止として伝える]
#   処理: [1: 重なった対象の表示名を文字列として保持する; 2: _executeが使い方の誤り（終了コード2）へ変換する]
#   フィールド: [message: 重なった対象の表示名]
#   副作用: [なし。例外を投げるだけで、ファイルには触れない]
#   補足: [変更処理より前に投げること。投げた時点で何も書いていない前提]
# }
class OutputConflictError(Exception):
    pass


# {
#   責務: [_normalized: パスを比較用の正規形にする（大文字小文字・相対表記の違いを同一とみなす）]
#   処理: [1: 絶対パスへ解決する; 2: OSの規則で大文字小文字を正規化する]
#   引数: [path: 比較するパス]
#   戻り値: [Path: 比較用の正規形]
# }
def _normalized(path: str | Path) -> Path:
    return Path(os.path.normcase(str(Path(path).resolve())))


# {
#   責務: [ensure_output_separate: 結果ファイルの出力先が変更対象と重ならないことを、書込み前に確かめる]
#   処理: [1: 出力先が無ければ何もしない; 2: 変更対象のどれかと同じパスなら例外にする; 3: 出力先が書込み先フォルダの中なら例外にする]
#   引数: [output: --outputの値（無ければNone）; targets: 変更対象のパス; folders: 中へ書かない書込み先フォルダ（バックアップ先など）]
#   戻り値: [None: 重ならない。重なればOutputConflictError]
# }
def ensure_output_separate(output: str | None, targets: Iterable[str | Path], folders: Iterable[str | Path] = ()) -> None:
    if not output:
        return
    out = _normalized(output)
    for target in targets:
        if _normalized(target) == out:
            raise OutputConflictError(str(target))
    for folder in folders:
        normalized = _normalized(folder)
        if out == normalized or normalized in out.parents:
            raise OutputConflictError(str(folder))


# {
#   責務: [_classify: 例外を安定した分類名と終了コードへ対応付ける]
#   処理: [1: 呼出し側が分類を指定した失敗はその分類名と終了コードを使う; 2: 文字コードとJSON構文を先に判定; 3: データ不正・入出力・中断・その他を判定する]
#   引数: [error: 発生した例外]
#   戻り値: [tuple: 分類名と終了コード]
# }
def _classify(error: BaseException) -> tuple[str, ExitCode]:
    if isinstance(error, CliFailure):
        return error.rule, error.code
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
#   責務: [classify_error: 例外を分類名と終了コードへ対応付ける（他の開発者CLIからの公開入口）]
#   処理: [1: _classifyへ委ねる]
#   引数: [error: 発生した例外]
#   戻り値: [tuple: 分類名と終了コード]
# }
def classify_error(error: BaseException) -> tuple[str, ExitCode]:
    return _classify(error)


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
#   引数: [command: コマンド名; args: 解析済み引数; operation: CliProgressを受け要約・説明・警告を返す処理; progress: 処理位置と変更対象の記録先]
#   戻り値: [CliResult: 実行結果]
# }
def _execute(command: str, args: argparse.Namespace, operation: Callable, progress: CliProgress) -> CliResult:
    result = CliResult(command=command)
    try:
        summary, message, warnings = operation(progress)
        result.warnings.extend(warnings)
    except OutputConflictError as error:
        # 変更の前に止めたので、ファイルは変更していない。
        result.exit_code = ExitCode.USAGE
        result.errors.append(CliIssue("output", str(args.output), "output-conflicts", f"変更対象と重なります: {error}"))
        summary, message = dict(progress.details), "出力先が変更対象と重なるため中止しました（ファイルは変更していません）"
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
#   責務: [_deliver_report: 指定の結果ファイルを、既存データを壊さない時だけ書く]
#   処理: [1: 出力先の指定が無いか変更対象と重なれば何もしない; 2: dry-runは書かずに警告する;
#     3: 出力先の検査が終わらないまま既存ファイルがあれば、書かずに警告する; 4: 書いて、OSErrorと中断は結果へ反映する。
#     置換の前に止まった時はreportのartifactを外し、置換の後なら残す（識別情報の比較で判定）]
#   引数: [args: 解析済み引数; result: 実行結果; progress: 出力先の検査が済んだかの記録]
#   戻り値: [None: ファイルを書き、resultへ記録する。終了コードは書込み失敗・中断の時だけ変える（変更済みがあれば4、無ければ分類どおり）]
# }
def _deliver_report(args: argparse.Namespace, result: CliResult, progress: CliProgress) -> None:
    if not args.output or any(item.rule == "output-conflicts" for item in result.errors):
        return
    if args.dry_run:
        result.warnings.append(CliIssue("output", args.output, "dry-run-no-output", "dry-runのため結果ファイルは書きません"))
        return
    if not progress.output_checked and Path(args.output).exists():
        result.warnings.append(
            CliIssue(
                "output",
                args.output,
                "output-not-checked",
                "変更対象と重ならないことを確かめる前に終わったため、既存のファイルへ結果を書きません",
            )
        )
        return
    output = Path(args.output)
    report = {"path": args.output, "action": "report"}
    result.artifacts.append(report)
    before = _file_identity(output)
    try:
        _write_report(output, result)
    except (OSError, KeyboardInterrupt) as error:
        # 置換の前に止まったなら結果ファイルは書けていないので、reportの記録を外す。
        if _file_identity(output) == before:
            result.artifacts.remove(report)
        rule, code = _classify(error)
        wrote = any(item["action"] == "modified" for item in result.artifacts)
        result.exit_code = ExitCode.PARTIAL if wrote else code
        result.errors.append(CliIssue("output", args.output, rule, f"{type(error).__name__}: {error}"))


# {
#   責務: [run_mutation: 書込み系CLIの出力指定・実行・出力を共通の順序で行う]
#   処理: [1: 出力先の誤りは処理前に終了; 2: 処理を実行; 3: 指定の結果ファイルを_deliver_reportの条件に従って書く; 4: 結果を表示する]
#   引数: [command: コマンド名; args: 解析済み引数; operation: CliProgressを受け要約・説明・警告を返す処理]
#   戻り値: [int: 終了コード]
# }
def run_mutation(command: str, args: argparse.Namespace, operation: Callable) -> int:
    issue = _output_issue(args)
    if issue:
        result = CliResult(command, ExitCode.USAGE, {"message": "出力先の指定に誤りがあります"}, errors=[issue])
    else:
        progress = CliProgress()
        result = _execute(command, args, operation, progress)
        _deliver_report(args, result, progress)
    emit(result, json_mode=args.json)
    return int(result.exit_code)
