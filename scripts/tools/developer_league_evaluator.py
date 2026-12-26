"""実際のMatchエンジンでリーグを放置運転し、AI・順位・性能ログを保存する開発者ツール。

開発者CLI契約に従い、--json（結果の標準出力）、--dry-run（計画のみ）、--output（結果JSON）、--overwrite、--debug を持ちます。
"""

from __future__ import annotations

import argparse
import contextlib
import json
import sys
import traceback
from datetime import datetime
from pathlib import Path

from scripts.core.paths import DEVELOPMENT_EVALUATION_DIR
from scripts.core.performance_settings import (
    LEAGUE_SIMULATION_MODES,
    load_performance_settings,
    normalize_cpu_limit,
    normalize_league_simulation_mode,
)
from scripts.league.league_manager import LeagueManager, load_league_definitions
from scripts.tools.cli_atomic_write import atomic_write_text
from scripts.tools.cli_exit_code import ExitCode
from scripts.tools.cli_failure import CliFailure
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_parser import ContractArgumentParser
from scripts.tools.cli_render import configure_console_streams, emit
from scripts.tools.cli_result import CliResult
from scripts.tools.cli_runner import OutputConflictError, classify_error, ensure_output_separate
from scripts.tools.league_evaluation_runner import LeagueEvaluationRunner


COMMAND = "developer-league-evaluator"
CHECKPOINT_NAME = "checkpoint.json"


# {
#   責務: [build_parser: 評価の引数（共通引数と評価の設定）を持つ解析器を作る]
#   処理: [1: 共通引数つきの解析器を作る; 2: テンプレート・リーグ・時間などの評価引数を足す]
#   引数: []
#   戻り値: [ContractArgumentParser: 引数の解析器]
# }
def build_parser() -> ContractArgumentParser:
    parser = ContractArgumentParser(
        COMMAND,
        prog="python -m scripts.tools.developer_league_evaluator",
        description="実際のMatchエンジンでリーグを放置運転し、AI・順位・性能ログを保存します",
        dry_run_help="試合を始めず、決まった設定と保存先の予定だけを表示する",
        overwrite_help="--outputの既存ファイルを上書きする",
    )
    parser.add_argument("--template", default=None, help="リーグテンプレートID。省略時はdefault")
    parser.add_argument("--leagues", default=None, help="対象リーグ名のカンマ区切り。allで全リーグ")
    parser.add_argument("--hours", type=float, default=None, help="今回の実時間上限。0で無制限（新規既定8時間）")
    parser.add_argument("--seasons", type=int, default=None, help="完走年度数。0で時間上限まで継続")
    parser.add_argument(
        "--quality",
        default=None,
        choices=tuple(LEAGUE_SIMULATION_MODES),
        help="ULTRA_PRECISE / PRECISE / NORMAL / LIGHT",
    )
    parser.add_argument("--cpu-limit", type=int, default=None, help="CPU演算枠の上限（10～100）")
    parser.add_argument("--processes", default=None, help="同時ワーカー数またはauto")
    parser.add_argument("--max-processes", type=int, default=None, help="auto時を含む同時ワーカー安全上限")
    parser.add_argument("--sample-every-steps", type=int, default=None, help="AI統計のサンプル間隔。既定18固定ステップ")
    parser.add_argument("--max-matchdays", type=int, default=None, help="開発用の試合日上限。0で無制限")
    parser.add_argument(
        "--stop-on-error", action=argparse.BooleanOptionalAction, default=None, help="1試合の失敗で全評価を止める"
    )
    parser.add_argument("--output-name", default=None, help="新規ログフォルダ名")
    parser.add_argument("--resume", type=Path, default=None, help="checkpoint.jsonまたはその親フォルダから再開")
    parser.add_argument("--list-templates", action="store_true", help="テンプレート一覧を表示して終了（--jsonで機械可読）")
    return parser


# {
#   責務: [_check_processes: --processesが auto か1以上の整数であることを確かめる]
#   処理: [1: 未指定またはautoなら通す; 2: 整数に変換し1未満なら入力エラーにする; 3: 数字でない値も入力エラーにする]
#   引数: [value: --processesの値（未指定ならNone）]
#   戻り値: [None: 正しければ何もしない。誤りはCliFailure（終了コード2）]
# }
def _check_processes(value: str | None) -> None:
    if value is None or value == "auto":
        return
    try:
        valid = int(value) >= 1
    except ValueError:
        valid = False
    if not valid:
        raise CliFailure("invalid-processes", ExitCode.USAGE, f"--processesは auto か1以上の整数で指定してください: {value}")


# {
#   責務: [_check_leagues: 指定のリーグ名がテンプレートにあるかを確かめる]
#   処理: [1: allだけの指定なら通す; 2: それ以外は各名前がテンプレートのリーグ名にあるか調べる; 3: 無い名前があれば入力エラーにする]
#   引数: [template_id: リーグテンプレートID; leagues: 指定のリーグ名の一覧]
#   戻り値: [None: 正しければ何もしない。誤りはCliFailure（終了コード2）]
# }
def _check_leagues(template_id: str, leagues: list[str]) -> None:
    if leagues == ["all"]:
        return
    known = {str(entry["リーグ名"]) for entry in load_league_definitions(template_id)}
    unknown = [name for name in leagues if name not in known]
    if unknown:
        raise CliFailure("unknown-league", ExitCode.USAGE, "リーグが見つかりません: " + ", ".join(unknown))


# {
#   責務: [_new_config: 引数から新規の評価設定を決め、テンプレートとリーグ名の誤りを入力エラーにする]
#   処理: [1: テンプレートIDが存在するか確かめる; 2: リーグ名を検査する; 3: 時間・年度・品質などを既定値つきで決める]
#   引数: [args: 解析済みの引数]
#   戻り値: [dict: 評価の設定]
#   エラー: [CliFailure: テンプレートまたはリーグ名の誤り（終了コード2）]
# }
def _new_config(args: argparse.Namespace) -> dict:
    settings = load_performance_settings()
    template_id = args.template or "default"
    known_template_ids = {str(entry["id"]) for entry in LeagueManager.template_entries()}
    if template_id not in known_template_ids:
        raise CliFailure("unknown-template", ExitCode.USAGE, f"リーグテンプレートが見つかりません: {template_id}")
    leagues = [part.strip() for part in (args.leagues or "all").split(",") if part.strip()]
    _check_leagues(template_id, leagues)
    return {
        "template_id": template_id,
        "leagues": leagues,
        "hours": 8.0 if args.hours is None else max(0.0, args.hours),
        "seasons": 0 if args.seasons is None else max(0, args.seasons),
        "quality": normalize_league_simulation_mode(args.quality or settings.league_simulation_mode),
        "cpu_limit": normalize_cpu_limit(args.cpu_limit if args.cpu_limit is not None else settings.cpu_limit_percent),
        "processes": args.processes or "auto",
        "max_processes": max(1, args.max_processes or 8),
        "sample_every_steps": max(1, args.sample_every_steps or 18),
        "max_matchdays": max(0, args.max_matchdays or 0),
        "stop_on_error": bool(args.stop_on_error) if args.stop_on_error is not None else False,
    }


# {
#   責務: [_resume_payload: 再開元のチェックポイントを読み、保存フォルダと内容を返す]
#   処理: [1: パスがcheckpoint.jsonか親フォルダかを決める; 2: 無ければ入力エラー（終了コード2）にする; 3: JSONを読み、設定を持つ辞書か確かめる]
#   引数: [path: --resumeの値]
#   戻り値: [tuple[Path, dict]: 保存フォルダとチェックポイントの内容]
#   エラー: [CliFailure: 指定先が無い（2）・内容が不正（1）。JSONや文字コードの誤りは分類して1にする]
# }
def _resume_payload(path: Path) -> tuple[Path, dict]:
    checkpoint_path = path if path.name.casefold() == CHECKPOINT_NAME else path / CHECKPOINT_NAME
    if not checkpoint_path.is_file():
        raise CliFailure("resume-not-found", ExitCode.USAGE, f"再開するチェックポイントがありません: {checkpoint_path}")
    payload = json.loads(checkpoint_path.read_text(encoding="utf-8-sig"))
    if not isinstance(payload, dict) or not isinstance(payload.get("config"), dict):
        raise CliFailure("invalid-data", ExitCode.VALIDATION, "有効な評価チェックポイントではありません")
    return checkpoint_path.parent, payload


# {
#   責務: [_resume_config: 保存された設定に、今回の引数の指定を上書きする]
#   処理: [1: 保存された設定を複製する; 2: 指定のあった項目だけ正規化して上書きする]
#   引数: [saved: 保存された設定; args: 解析済みの引数]
#   戻り値: [dict: 再開に使う設定]
# }
def _resume_config(saved: dict, args: argparse.Namespace) -> dict:
    config = dict(saved)
    if args.hours is not None:
        config["hours"] = max(0.0, args.hours)
    if args.seasons is not None:
        config["seasons"] = max(0, args.seasons)
    if args.quality is not None:
        config["quality"] = normalize_league_simulation_mode(args.quality)
    if args.cpu_limit is not None:
        config["cpu_limit"] = normalize_cpu_limit(args.cpu_limit)
    if args.processes is not None:
        config["processes"] = args.processes
    if args.max_processes is not None:
        config["max_processes"] = max(1, args.max_processes)
    if args.sample_every_steps is not None:
        config["sample_every_steps"] = max(1, args.sample_every_steps)
    if args.max_matchdays is not None:
        config["max_matchdays"] = max(0, args.max_matchdays)
    if args.stop_on_error is not None:
        config["stop_on_error"] = bool(args.stop_on_error)
    return config


# {
#   責務: [_new_output_dir: 新規評価の保存先を決める（作らない。dry-runでも使うため）]
#   処理: [1: 名前から安全な名前を作る; 2: 既存と重ならない名前を選ぶ]
#   引数: [name: --output-nameの値（省略時は日時）]
#   戻り値: [Path: 保存先フォルダ（まだ作っていない）]
# }
def _new_output_dir(name: str | None) -> Path:
    stem = (name or datetime.now().strftime("league_eval_%Y%m%d_%H%M%S")).strip()
    safe = "".join("_" if character in '<>:"/\\|?*' else character for character in stem).strip(" .")
    output = DEVELOPMENT_EVALUATION_DIR / (safe or datetime.now().strftime("league_eval_%Y%m%d_%H%M%S"))
    suffix = 2
    candidate = output
    while candidate.exists():
        candidate = output.with_name(f"{output.name}_{suffix}")
        suffix += 1
    return candidate


# {
#   責務: [_output_issue: --outputの指定が書けるかを、評価を始める前に確かめる]
#   処理: [1: フォルダ指定は誤り; 2: 上書き指定の無い既存ファイルは誤り]
#   引数: [args: 解析済みの引数]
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
#   責務: [_failure: 入力・実行の失敗を、契約の形の結果にまとめる]
#   処理: [1: 終了コードから要約の文言を選ぶ; 2: 分類名と理由を一件のエラーにする]
#   引数: [rule: 分類名; code: 終了コード; reason: 理由; artifacts: 変更済みの対象（無ければ空）]
#   戻り値: [CliResult: 失敗の結果]
# }
def _failure(rule: str, code: ExitCode, reason: str, artifacts: list[dict] | None = None) -> CliResult:
    artifacts = artifacts or []
    messages = {
        ExitCode.USAGE: "入力に誤りがあります",
        ExitCode.VALIDATION: "入力データが不正です",
        ExitCode.PARTIAL: "一部の結果を書いた後で失敗しました",
    }
    return CliResult(
        command=COMMAND,
        exit_code=code,
        summary={"message": messages.get(code, "評価の実行に失敗しました"), "dry_run": False, "changed": len(artifacts)},
        errors=[CliIssue("argument" if code == ExitCode.USAGE else "file", "", rule, reason)],
        artifacts=artifacts,
    )


# {
#   責務: [_announce: 開始時の保存先と設定を、従来どおりの表示で出す（JSON指定時は標準エラー）]
#   処理: [1: 出力先を決める; 2: 保存先と設定の一行ずつを書く]
#   引数: [output_dir: 保存先; config: 評価の設定; json_mode: JSON指定か]
#   戻り値: [None: 出力先へ書く]
# }
def _announce(output_dir: Path, config: dict, json_mode: bool) -> None:
    stream = sys.stderr if json_mode else sys.stdout
    print(f"評価ログ: {output_dir}", flush=True, file=stream)
    print(
        f"設定: template={config['template_id']} leagues={','.join(config['leagues'])} "
        f"hours={config['hours']} seasons={config['seasons']} quality={config['quality']} "
        f"cpu={config['cpu_limit']}% processes={config['processes']}",
        flush=True,
        file=stream,
    )


# {
#   責務: [_plan_result: dry-runの計画を、試合もフォルダも作らずに結果にまとめる]
#   処理: [1: 設定と保存先の予定を要約にする; 2: --outputは書かない旨を警告にする; 3: 予定の対象をwould_modifyの変更対象にする]
#   引数: [output_dir: 保存先の予定; config: 評価の設定; checkpoint_path: チェックポイントの予定の場所; output: --outputの値（無ければNone）; resumed: 再開かどうか]
#   戻り値: [CliResult: dry-runの結果（成功）]
# }
def _plan_result(output_dir: Path, config: dict, checkpoint_path: Path, output: str | None, resumed: bool) -> CliResult:
    summary = {
        "message": "評価の計画のみ（試合は始めず、フォルダも作りません）",
        "dry_run": True,
        "changed": 0,
        "template_id": config["template_id"],
        "leagues": config["leagues"],
        "hours": config["hours"],
        "seasons": config["seasons"],
        "quality": config["quality"],
        "cpu_limit": config["cpu_limit"],
        "processes": config["processes"],
        "resumed": resumed,
        "output_directory": str(output_dir),
    }
    warnings = [CliIssue("output", output, "dry-run-no-output", "dry-runのため結果ファイルは書きません")] if output else []
    artifacts = [
        {"path": str(output_dir / "summary.json"), "action": "would_modify"},
        {"path": str(checkpoint_path), "action": "would_modify"},
    ]
    return CliResult(COMMAND, ExitCode.SUCCESS, summary, warnings=warnings, artifacts=artifacts)


# {
#   責務: [_run_result: 評価を実行し、終了状態を契約の終了コードと結果へ対応付ける]
#   処理: [1: 保存先に評価ランナーを作って実行する（JSON指定時は標準出力を標準エラーへ向ける）; 2: 集計・保存先・状態を要約にする; 3: errorとinterruptedは一部を書いた後の失敗（終了コード4）にする]
#   引数: [output_dir: 保存先; config: 評価の設定; checkpoint: 再開の内容（新規はNone）; json_mode: JSON指定か]
#   戻り値: [CliResult: 実行結果]
#   副作用: [保存先フォルダにログ・チェックポイント・集計を書く]
#   エラー: [例外はそのまま伝える（呼出し元が分類する）]
# }
def _run_result(output_dir: Path, config: dict, checkpoint: dict | None, json_mode: bool) -> CliResult:
    redirect = contextlib.redirect_stdout(sys.stderr) if json_mode else contextlib.nullcontext()
    with redirect:
        runner = LeagueEvaluationRunner(config, output_dir, checkpoint=checkpoint)
        summary = runner.run()
    checkpoint_path = output_dir / CHECKPOINT_NAME
    artifacts = [
        {"path": str(runner.summary_path), "action": "modified"},
        {"path": str(checkpoint_path), "action": "modified"},
    ]
    result = CliResult(
        command=COMMAND,
        exit_code=ExitCode.SUCCESS,
        summary={
            "message": "評価が終わりました",
            "dry_run": False,
            "changed": len(artifacts),
            "status": summary["status"],
            "completed_matches": summary["completed_matches"],
            "completed_seasons": summary["completed_seasons"],
            "failed_matches": summary["failed_matches"],
            "output_directory": str(output_dir),
            "summary_path": str(runner.summary_path),
            "checkpoint_path": str(checkpoint_path),
        },
        artifacts=artifacts,
    )
    status = summary["status"]
    if status == "error":
        result.exit_code = ExitCode.PARTIAL
        result.summary["message"] = "評価がエラーで止まりました（途中まで保存しています）"
        result.errors.append(
            CliIssue(
                "file", str(runner.errors_path), "run-failed", "評価中にエラーが起きました。errors.jsonlを確認してください"
            )
        )
    elif status == "interrupted":
        result.exit_code = ExitCode.PARTIAL
        result.summary["message"] = "中断されました（--resumeで再開できます）"
        result.errors.append(
            CliIssue("file", str(checkpoint_path), "interrupted", "中断されました。チェックポイントから--resumeで再開できます")
        )
    return result


# {
#   責務: [_write_output: 結果JSONを--outputへ途中状態が残らないように書く]
#   処理: [1: 親フォルダを作る; 2: 結果を一時ファイル経由で置き換える]
#   引数: [path: 出力先; result: 書く結果]
#   戻り値: [None: ファイルを書く。失敗はOSError]
# }
def _write_output(path: Path, result: CliResult) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    atomic_write_text(path, json.dumps(result.to_dict(), ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


# {
#   責務: [_run: 引数の検査から評価の実行・結果の保存までを行い、結果と表示の要否を返す]
#   処理: [1: 入力を検査して設定と保存先を決める（誤りは入力エラー）; 2: 出力先の誤りを終了コード2にする; 3: dry-runは計画だけ返す; 4: 実行して結果を返す; 5: --outputがあれば結果JSONを書く]
#   引数: [args: 解析済みの引数]
#   戻り値: [tuple[CliResult, bool]: 結果と、契約の形で出力するか（falseなら従来の表示で済ませる）]
#   エラー: [CliFailureと各例外はmainで分類する]
# }
def _run(args: argparse.Namespace) -> tuple[CliResult, bool]:
    json_mode = bool(args.json)
    _check_processes(args.processes)
    if args.resume is not None:
        output_dir, checkpoint = _resume_payload(args.resume)
        config = _resume_config(checkpoint["config"], args)
    else:
        output_dir = _new_output_dir(args.output_name)
        checkpoint = None
        config = _new_config(args)
    checkpoint_path = output_dir / CHECKPOINT_NAME
    issue = _output_issue(args)
    if issue is not None:
        return _failure(issue.rule, ExitCode.USAGE, issue.reason), True
    try:
        ensure_output_separate(args.output, [checkpoint_path], folders=[output_dir])
    except OutputConflictError as error:
        return _failure("output-conflicts", ExitCode.USAGE, f"変更対象と重なります: {error}"), True
    if args.dry_run:
        return _plan_result(output_dir, config, checkpoint_path, args.output, checkpoint is not None), True
    _announce(output_dir, config, json_mode)
    result = _run_result(output_dir, config, checkpoint, json_mode)
    if args.output:
        report = {"path": args.output, "action": "report"}
        result.artifacts.append(report)
        try:
            _write_output(Path(args.output), result)
        except OSError as error:
            result.artifacts.remove(report)
            changed = any(item["action"] == "modified" for item in result.artifacts)
            result.exit_code = ExitCode.PARTIAL if changed else ExitCode.EXECUTION
            result.errors.append(CliIssue("output", args.output, "output-write-failed", f"{type(error).__name__}: {error}"))
    return result, False


# {
#   責務: [_list_templates: テンプレート一覧を表示する（通常は従来の形式、--jsonでは機械可読）]
#   処理: [1: テンプレート一覧を読む; 2: JSON指定ならidと名前の配列を結果にする; 3: 通常は「id<TAB>名前」を一行ずつ書く]
#   引数: [json_mode: JSON指定か]
#   戻り値: [int: 0]
# }
def _list_templates(json_mode: bool) -> int:
    entries = LeagueManager.template_entries()
    if json_mode:
        templates = [{"id": str(entry["id"]), "name": str(entry["name"])} for entry in entries]
        summary = {"message": "テンプレート一覧", "dry_run": False, "changed": 0, "templates": templates}
        emit(CliResult(COMMAND, ExitCode.SUCCESS, summary), json_mode=True)
        return int(ExitCode.SUCCESS)
    for entry in entries:
        print(f"{entry['id']}\t{entry['name']}")
    return int(ExitCode.SUCCESS)


# {
#   責務: [_print_text_tail: 従来どおりの終了表示のあとに、問題があれば標準エラーへ一行ずつ書く]
#   処理: [1: 集計と保存先を従来の形式で書く; 2: 警告・エラーを標準エラーへ書く]
#   引数: [result: 実行結果]
#   戻り値: [None: 出力先へ書く]
# }
def _print_text_tail(result: CliResult) -> None:
    summary = result.summary
    print(
        f"終了: {summary.get('status', result.status)} / {summary.get('completed_matches', 0)}試合 / "
        f"{summary.get('completed_seasons', 0)}年度 / 失敗{summary.get('failed_matches', 0)}試合",
        flush=True,
    )
    if "summary_path" in summary:
        print(f"集計: {summary['summary_path']}", flush=True)
    for issue in result.errors:
        print(f"エラー: [{issue.rule}] {issue.reason}", file=sys.stderr, flush=True)


# {
#   責務: [main: 引数から評価を実行するか計画だけを表示し、契約の終了コードを返す]
#   処理: [1: テンプレート一覧は表示して終える; 2: _runで結果を得る; 3: 中断と例外は分類して失敗の結果にする; 4: 結果を出力し終了コードを返す]
#   引数: [argv: CLI引数（省略時はsys.argv）]
#   戻り値: [int: 0は成功、2は入力の誤り、1は入力データの不正、3は実行失敗、4は一部の結果を書いた後の失敗・中断]
#   副作用: [保存先フォルダにログを書く（dry-runと一覧は書かない）。--outputの指定があれば結果JSONを書く]
# }
def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    if args.list_templates:
        return _list_templates(bool(args.json))
    try:
        result, render = _run(args)
    except CliFailure as error:
        result, render = _failure(error.rule, error.code, str(error)), True
    except KeyboardInterrupt:
        result, render = _failure("interrupted", ExitCode.EXECUTION, "中断されました"), True
    except Exception as error:
        if args.debug:
            traceback.print_exc(file=sys.stderr)
        rule, code = classify_error(error)
        result, render = _failure(rule, code, f"{type(error).__name__}: {error}"), True
    if args.json or render:
        emit(result, json_mode=bool(args.json))
    else:
        _print_text_tail(result)
    return int(result.exit_code)


if __name__ == "__main__":
    configure_console_streams()
    raise SystemExit(main())
