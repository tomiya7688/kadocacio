"""Stage and validate the user-facing layout of a Windows distribution build."""

from __future__ import annotations

import json
import shutil
from pathlib import Path
from typing import Sequence

from scripts.tools.cli_exit_code import ExitCode
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_parser import ContractArgumentParser
from scripts.tools.cli_progress import CliProgress
from scripts.tools.cli_render import emit
from scripts.tools.cli_result import CliResult
from scripts.tools.cli_runner import ensure_output_separate, run_mutation


ROOT = Path(__file__).resolve().parents[2]
ACTIONS = ("stage", "validate")
USER_DATA_DIRS = (
    Path("user_data/teams"),
    Path("user_data/saves"),
    Path("user_data/config"),
    Path("user_data/exports"),
    Path("user_data/logs"),
)
SEEDED_USER_FILES = (
    (Path("performance_settings.json"), Path("user_data/config/performance_settings.json")),
    (Path("leagues.json"), Path("user_data/config/leagues.json")),
    (Path("league_state.json"), Path("user_data/saves/league_state.json")),
)
REQUIRED_INTERNAL_DIRS = (
    Path("_internal/assets"),
    Path("_internal/teams"),
    Path("_internal/teameditor_templete"),
)
REQUIRED_INTERNAL_FILES = (
    Path("_internal/performance_settings.json"),
    Path("_internal/leagues.json"),
    Path("_internal/league_state.json"),
)
ALLOWED_ROOT_ENTRIES = {"Kadocacio.exe", "_internal", "user_data"}


# {
#   責務: [stage_user_data: 利用者のデータ用フォルダを作り、編集可能な設定ファイルを初期配置する]
#   処理: [1: 配布フォルダの有無を確かめる; 2: 全ての元ファイルの有無を書く前に確かめる; 3: dry-runでなければユーザーデータのフォルダを作る; 4: 配置先をdry-runなら予定に入れ、そうでなければ複製して記録する]
#   引数: [build_root: 配布フォルダ; source_root: 初期配置の元になるフォルダ; dry_run: Trueなら書かずに予定だけ記録する; progress: 処理位置と変更対象の記録先（省略時は新規）]
#   戻り値: [None: ファイルを作るか予定を記録する。配布フォルダや元ファイルが無ければFileNotFoundError]
# }
def stage_user_data(
    build_root: Path,
    source_root: Path = ROOT,
    *,
    dry_run: bool = False,
    progress: CliProgress | None = None,
) -> None:
    build_root = Path(build_root)
    source_root = Path(source_root)
    progress = progress or CliProgress()
    if not build_root.is_dir():
        raise FileNotFoundError(f"distribution root does not exist: {build_root}")

    # 元ファイルの欠落は1件も書く前に見つけ、変更なしの失敗にする。
    for source_relative, _ in SEEDED_USER_FILES:
        source = source_root / source_relative
        if not source.is_file():
            raise FileNotFoundError(f"required source file is missing: {source}")

    if not dry_run:
        for relative in USER_DATA_DIRS:
            (build_root / relative).mkdir(parents=True, exist_ok=True)

    for source_relative, target_relative in SEEDED_USER_FILES:
        source = source_root / source_relative
        target = build_root / target_relative
        if dry_run:
            progress.changed.append(target)
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        progress.record_write(target, lambda src=source, dst=target: shutil.copy2(src, dst))


def _has_files(path: Path) -> bool:
    return path.is_dir() and any(item.is_file() for item in path.rglob("*"))


# {
#   責務: [_json_issue: JSONファイルが読めて構文が正しいかを確かめ、誤りを分類名つきの一件にする]
#   処理: [1: 文字コードを指定して読み、JSONとして解釈する; 2: 読めなければ分類名invalid-jsonの一件を返す]
#   引数: [path: 検査するファイル; label: 表示用の相対パス]
#   戻り値: [CliIssue | None: 誤りがあれば一件、正しければNone]
# }
def _json_issue(path: Path, label: str) -> CliIssue | None:
    try:
        json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        return CliIssue("file", label, "invalid-json", f"invalid JSON: {label}: {exc}")
    return None


# {
#   責務: [_issue: 配布フォルダの構造の不備を一件のデータ不正として作る]
#   処理: [1: 修正対象をファイルとして設定する; 2: 分類名invalid-dataと理由を入れる]
#   引数: [path: 対象の相対パス; reason: 人向けの理由]
#   戻り値: [CliIssue: 分類名invalid-dataの一件]
# }
def _issue(path: str, reason: str) -> CliIssue:
    return CliIssue("file", path, "invalid-data", reason)


# {
#   責務: [_user_data_issues: 利用者のデータ用フォルダと初期設定ファイルの不備を集める]
#   処理: [1: 必要なフォルダの有無を確かめる; 2: 初期設定ファイルの有無と構文を確かめる]
#   引数: [build_root: 検査する配布フォルダ]
#   戻り値: [list[CliIssue]: 見つかった不備。無ければ空]
# }
def _user_data_issues(build_root: Path) -> list[CliIssue]:
    issues: list[CliIssue] = []
    for relative in USER_DATA_DIRS:
        if not (build_root / relative).is_dir():
            issues.append(_issue(relative.as_posix(), f"missing directory: {relative.as_posix()}"))

    for _, target_relative in SEEDED_USER_FILES:
        target = build_root / target_relative
        if not target.is_file():
            issues.append(_issue(target_relative.as_posix(), f"missing user data file: {target_relative.as_posix()}"))
            continue
        json_issue = _json_issue(target, target_relative.as_posix())
        if json_issue:
            issues.append(json_issue)
    return issues


# {
#   責務: [_internal_issues: 内部フォルダと内部の初期ファイルの不備を集める]
#   処理: [1: 必要なフォルダの有無と中身を確かめる; 2: 必要なファイルの有無と構文を確かめる]
#   引数: [build_root: 検査する配布フォルダ]
#   戻り値: [list[CliIssue]: 見つかった不備。無ければ空]
# }
def _internal_issues(build_root: Path) -> list[CliIssue]:
    issues: list[CliIssue] = []
    for relative in REQUIRED_INTERNAL_DIRS:
        directory = build_root / relative
        if not directory.is_dir():
            issues.append(_issue(relative.as_posix(), f"missing internal directory: {relative.as_posix()}"))
        elif not _has_files(directory):
            issues.append(_issue(relative.as_posix(), f"internal directory is empty: {relative.as_posix()}"))

    for relative in REQUIRED_INTERNAL_FILES:
        path = build_root / relative
        if not path.is_file():
            issues.append(_issue(relative.as_posix(), f"missing internal file: {relative.as_posix()}"))
            continue
        json_issue = _json_issue(path, relative.as_posix())
        if json_issue:
            issues.append(json_issue)
    return issues


# {
#   責務: [validation_issues: 配布フォルダの構造の不備を一件ずつ分類名つきで集める（書込みはしない）]
#   処理: [1: 根フォルダの有無を確かめる; 2: 実行ファイルと利用者データを検査する; 3: 内部フォルダと内部ファイルを検査する; 4: 根直下の想定外の項目を検査する]
#   引数: [build_root: 検査する配布フォルダ]
#   戻り値: [list[CliIssue]: 不備の一覧。無ければ空]
# }
def validation_issues(build_root: Path) -> list[CliIssue]:
    build_root = Path(build_root)
    if not build_root.is_dir():
        return [_issue(str(build_root), f"distribution root does not exist: {build_root}")]

    issues: list[CliIssue] = []
    if not (build_root / "Kadocacio.exe").is_file():
        issues.append(_issue("Kadocacio.exe", "missing Kadocacio.exe"))
    issues.extend(_user_data_issues(build_root))
    issues.extend(_internal_issues(build_root))

    unexpected = sorted(entry.name for entry in build_root.iterdir() if entry.name not in ALLOWED_ROOT_ENTRIES)
    if unexpected:
        issues.append(_issue(", ".join(unexpected), "unexpected distribution root entries: " + ", ".join(unexpected)))
    return issues


# {
#   責務: [validate_distribution: 配布フォルダの構造の不備を人向けの文字列の一覧で返す]
#   処理: [1: validation_issuesで不備を集める; 2: 各不備の理由だけを取り出す]
#   引数: [build_root: 検査する配布フォルダ]
#   戻り値: [list[str]: 人向けの不備の文字列。無ければ空]
# }
def validate_distribution(build_root: Path) -> list[str]:
    return [issue.reason for issue in validation_issues(Path(build_root))]


# {
#   責務: [_run_validate: 配布フォルダを検査して結果を指定の形式で出す（書込みはしない）]
#   処理: [1: 書込み系の引数（--output、--dry-run）を拒否する; 2: 不備を集めて合否の見出しを決める; 3: 結果を出力し、不合格は終了コード1にする]
#   引数: [parser: 引数の解析器（誤りの報告に使う）; args: 解析済みの引数]
#   戻り値: [int: 終了コード（合格0、不合格1）。書込み系の引数は終了コード2で止まる]
# }
def _run_validate(parser: ContractArgumentParser, args) -> int:
    if args.output or args.dry_run:
        parser.error("validate は --output と --dry-run を受け付けません（書き込みません）")
    issues = validation_issues(args.build_root)
    passed = not issues
    result = CliResult(
        command="distribution-layout validate",
        exit_code=ExitCode.SUCCESS if passed else ExitCode.VALIDATION,
        summary={
            "message": "DISTRIBUTION LAYOUT: PASS" if passed else "DISTRIBUTION LAYOUT: FAIL",
            "dry_run": False,
            "changed": 0,
            "errors": len(issues),
        },
        errors=issues,
    )
    emit(result, json_mode=args.json)
    return int(result.exit_code)


# {
#   責務: [_build_parser: 配布フォルダの初期化と検査の引数を共通契約の形で作る]
#   処理: [1: 共通契約の解析器を作る; 2: 動作（stageまたはvalidate）と配布フォルダを位置引数にする; 3: 初期配置の元フォルダを任意引数にする]
#   引数: []
#   戻り値: [ContractArgumentParser: 引数の解析器]
# }
def _build_parser() -> ContractArgumentParser:
    parser = ContractArgumentParser(
        "distribution-layout",
        dry_run_help="stageで書かず、作る予定を表示（validateでは使えない）",
        description=__doc__,
    )
    parser.add_argument("action", choices=ACTIONS, help="stage（利用者データを作る）またはvalidate（検査する）")
    parser.add_argument("build_root", type=Path, help="配布フォルダ")
    parser.add_argument("--source-root", type=Path, default=ROOT, help="初期配置の元になるフォルダ")
    return parser


# {
#   責務: [main: 配布フォルダの初期化（stage）または検査（validate）を共通契約で実行する]
#   処理: [1: 引数を解析する; 2: validateなら検査して終了する; 3: stageなら出力先の衝突を書く前に確かめてから、初期配置を実行する]
#   引数: [argv: 引数列。Noneならsys.argv]
#   戻り値: [int: 終了コード（成功0、検査の不合格1、使い方の誤り2、実行の失敗3、一部の書込み後の失敗4）]
# }
def main(argv: Sequence[str] | None = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)
    if args.action == "validate":
        return _run_validate(parser, args)

    # {
    #   責務: [operation: 初期配置を実行し、衝突の検査を書き込みより前に行う]
    #   処理: [1: 出力先が変更対象（配置先のファイル・元ファイル）と配布フォルダの中に無いことを確かめる; 2: 初期配置を実行する]
    #   引数: [progress: 処理位置と変更対象の記録]
    #   戻り値: [tuple: 要約・説明・警告]
    # }
    def operation(progress: CliProgress):
        targets = [args.build_root / target for _, target in SEEDED_USER_FILES]
        sources = [args.source_root / source for source, _ in SEEDED_USER_FILES]
        ensure_output_separate(args.output, [*targets, *sources], folders=[args.build_root])
        progress.output_checked = True
        stage_user_data(args.build_root, args.source_root, dry_run=args.dry_run, progress=progress)
        verb = "would stage" if args.dry_run else "staged"
        return {}, f"{verb} user data: {args.build_root / 'user_data'}", []

    return run_mutation("distribution-layout stage", args, operation)


if __name__ == "__main__":  # pragma: no cover
    raise SystemExit(main())
