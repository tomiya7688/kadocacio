"""変更されたPythonファイルだけを固定版Ruffで確認する。

既存の未整形ファイルは、基準コミットで未整形だったものに限り検査対象から外し、件数と名前を表示する。
"""

from __future__ import annotations

import os
import re
import subprocess
import sys
from collections import namedtuple
from pathlib import Path
from typing import Callable, Sequence

from scripts.tools.cli_exit_code import ExitCode
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_parser import ContractArgumentParser
from scripts.tools.cli_render import configure_console_streams, emit
from scripts.tools.cli_result import CliResult

EXIT_OK = 0
EXIT_UNFORMATTED = 1
EXIT_ERROR = 2
PYTHON_PATHSPEC = "*.py"
CONFIG_NAME = "ruff.toml"
COMMAND = "check-changed-format"
LEGACY_REASON = "基準時点で未整形だった既存Pythonは検査対象外"
REGULAR_MODES = frozenset({"100644", "100755"})
ZERO_SHA = re.compile(r"^0+$")

# {
#   責務: [Runner: Ruffの呼出しを差し替え可能にする型]
#   引数: [args: ruffへ渡す引数; stdin: 標準入力に渡すバイト列またはNone]
#   戻り値: [subprocess.CompletedProcess: 終了コード・標準出力・標準エラー]
# }
Runner = Callable[[Sequence[str], "bytes | None"], subprocess.CompletedProcess]


# {
#   責務: [CheckError: 確認を中止すべき状態（不正な基準・ruff未導入・通常でないファイル等）を表す例外]
#   処理: [1: 標準のRuntimeErrorを別名で使う（クラス宣言を増やさず、1ファイル1クラスの規則を守る）]
#   引数: []
#   戻り値: [なし]
#   副作用: [なし]
#   エラー: [なし。呼出し元が終了コード2へ変換する]
#   補足: [未整形の検出（終了コード1）とは区別する]
# }
CheckError = RuntimeError


# {
#   責務: [Change: git diffまたはls-filesから得た、確認対象候補の1件を表す不変の記録]
#   フィールド: [status: A/M/R/T; path: 現在のパス; base_path: 基準側のパス; base_blob: 基準側のblob; base_mode: 基準側のmode; mode: 現在のmode]
#   副作用: [なし]
#   エラー: [なし]
#   補足: [改名は基準側の旧パスで判定する。クラス宣言を増やさないため名前付きタプルで表す]
# }
Change = namedtuple("Change", ["status", "path", "base_path", "base_blob", "base_mode", "mode"])


# {
#   責務: [git_run: 親のGIT_変数を除いたgit操作を実行し、結果を終了コードとともに返す]
#   処理: [1: GIT_で始まる環境変数を除く; 2: git -C rootで指定引数を実行する]
#   引数: [root: リポジトリのルート; arguments: git以降の引数]
#   戻り値: [subprocess.CompletedProcess: 終了コードと出力のバイト列]
# }
def git_run(root: Path, *arguments: str) -> subprocess.CompletedProcess:
    # 親プロセスのindexやGIT_DIRを読むと、別リポジトリを検査してしまうため除く。
    environment = {name: value for name, value in os.environ.items() if not name.upper().startswith("GIT_")}
    return subprocess.run(
        ["git", "-C", str(root), *arguments],
        capture_output=True,
        env=environment,
        check=False,
        timeout=300,
    )


# {
#   責務: [git_bytes: git操作の標準出力を取得し、失敗は説明付きで中止する]
#   処理: [1: git_runで実行する; 2: 失敗時はCheckErrorにする; 3: 標準出力を返す]
#   引数: [root: リポジトリのルート; arguments: git以降の引数]
#   戻り値: [bytes: git標準出力]
# }
def git_bytes(root: Path, *arguments: str) -> bytes:
    result = git_run(root, *arguments)
    if result.returncode != 0:
        detail = result.stderr.decode("utf-8", "replace").strip()
        raise CheckError(f"git {arguments[0]} が失敗しました: {detail}")
    return result.stdout


# {
#   責務: [resolve_base: 検査の基準コミットを決める。空・全ゼロは直前コミット、親なしはNone]
#   処理: [1: 空または全ゼロならHEAD^を解決する; 2: それ以外は不正な基準を拒否する; 3: 基準とHEADの分岐点（merge-base）を求める; 4: 共通の祖先が無ければ中止する]
#   引数: [root: リポジトリのルート; base: CIまたは利用者が渡した基準]
#   戻り値: [str | None: 比較に使うコミットのSHA（分岐点）。親がない初回コミットはNone（全追跡を検査）]
# }
def resolve_base(root: Path, base: str) -> str | None:
    # 手動実行やブランチ初回pushでは基準が空または全ゼロになるため、直前コミットと比べる。
    if not base or ZERO_SHA.match(base):
        result = git_run(root, "rev-parse", "--verify", "--quiet", "HEAD^")
        return result.stdout.decode("ascii").strip() if result.returncode == 0 else None
    result = git_run(root, "rev-parse", "--verify", "--quiet", f"{base}^{{commit}}")
    if result.returncode != 0:
        raise CheckError(f"基準コミットが不正です: {base}")
    # 基準側だけが先に進んだ場合も触っていないファイルを除くため、分岐点と比べる。
    merge = git_run(root, "merge-base", result.stdout.decode("ascii").strip(), "HEAD")
    if merge.returncode != 0:
        raise CheckError(f"基準と現在のHEADに共通の祖先がありません: {base}")
    return merge.stdout.decode("ascii").strip()


# {
#   責務: [parse_raw: git diff --raw -z の出力を確認対象の候補に変換する]
#   処理: [1: メタ情報とパスを順に読む; 2: 改名・コピーは旧パスと新パスを保持する]
#   引数: [output: git diff --raw -z の標準出力]
#   戻り値: [list[Change]: 追加・変更・改名・型変更の候補]
# }
def parse_raw(output: bytes) -> list[Change]:
    fields = output.split(b"\0")
    changes: list[Change] = []
    index = 0
    while index < len(fields) and fields[index]:
        # 形式は ":<基準mode> <現在mode> <基準blob> <現在blob> <状態>" で、後続が1または2パス。
        meta = fields[index].decode("ascii").split(" ")
        base_mode = meta[0][1:]
        mode = meta[1]
        base_blob = meta[2]
        status = meta[4][0]
        if status in ("R", "C"):
            base_path = fields[index + 1].decode("utf-8")
            path = fields[index + 2].decode("utf-8")
            index += 3
        else:
            base_path = fields[index + 1].decode("utf-8")
            path = base_path
            index += 2
        changes.append(Change(status, path, base_path, base_blob, base_mode, mode))
    return changes


# {
#   責務: [parse_ls_files: 初回コミット時の追跡済みPythonを確認対象の候補に変換する]
#   処理: [1: 各行のmode・blob・パスを読む; 2: 全件を追加扱いにする]
#   引数: [output: git ls-files -s -z の標準出力]
#   戻り値: [list[Change]: 追加扱いの候補]
# }
def parse_ls_files(output: bytes) -> list[Change]:
    changes: list[Change] = []
    for entry in output.split(b"\0"):
        if not entry:
            continue
        # 形式は "<mode> <blob> <stage>\t<path>"。
        meta, path = entry.decode("utf-8").split("\t", 1)
        mode, blob, _stage = meta.split(" ")
        changes.append(Change("A", path, None, blob, None, mode))
    return changes


# {
#   責務: [list_changes: 基準から現在HEADまでに追加・変更・改名されたPythonを列挙する]
#   処理: [1: 基準がない場合は追跡済みPythonを列挙する; 2: 基準がある場合は差分を列挙する; 3: 通常ファイル以外を拒否する]
#   引数: [root: リポジトリのルート; base: 基準コミットのSHAまたはNone]
#   戻り値: [list[Change]: 確認候補。削除は含まない]
# }
def list_changes(root: Path, base: str | None) -> list[Change]:
    if base is None:
        changes = parse_ls_files(git_bytes(root, "ls-files", "-s", "-z", "--", PYTHON_PATHSPEC))
    else:
        output = git_bytes(
            root,
            "diff",
            "--raw",
            "-z",
            "-M",
            "--no-abbrev",
            "--no-ext-diff",
            "--no-textconv",
            "--diff-filter=ACMRT",
            base,
            "HEAD",
            "--",
            PYTHON_PATHSPEC,
        )
        changes = parse_raw(output)
    for change in changes:
        # シンボリックリンクや部分リポジトリは、整形の対象にせず拒否する。
        if change.mode not in REGULAR_MODES:
            raise CheckError(f"通常のPythonファイルではありません: {change.path} (mode {change.mode})")
    return changes


# {
#   責務: [ruff_diagnostic: ruffの終了時の標準エラーと標準出力を、エラー文に入れる一行の診断にする]
#   処理: [1: 標準エラーを優先し、無ければ標準出力を取る; 2: UTF-8で読み、前後の空白を除く; 3: 空なら理由が無い旨を返す]
#   引数: [result: ruffの実行結果]
#   戻り値: [str: 診断の文字列（ファイル名・行・理由を含むruffの出力）]
# }
def ruff_diagnostic(result: subprocess.CompletedProcess) -> str:
    raw = result.stderr or result.stdout or b""
    text = raw.decode("utf-8", "replace").strip()
    return text or "ruffは診断を出力しませんでした"


# {
#   責務: [base_is_formatted: 基準コミット時点の内容が固定版Ruffで整形済みかを判定する]
#   処理: [1: 基準のblobを標準入力としてruff format --checkへ渡す; 2: 終了コード0は整形済み、1は未整形、それ以外は中止する]
#   引数: [root: リポジトリのルート; change: 判定対象; runner: Ruffの呼出し]
#   戻り値: [bool: 整形済みならTrue]
# }
def base_is_formatted(root: Path, change: Change, runner: Runner) -> bool:
    content = git_bytes(root, "cat-file", "blob", change.base_blob or "")
    result = runner(
        [
            "format",
            "--check",
            "--no-cache",
            "--force-exclude",
            "--config",
            str(root / CONFIG_NAME),
            "--stdin-filename",
            change.base_path or change.path,
            "-",
        ],
        content,
    )
    if result.returncode in (0, 1):
        return result.returncode == 0
    detail = ruff_diagnostic(result)
    raise CheckError(f"基準時点の整形確認がruffの終了コード{result.returncode}で失敗しました: {change.path}\n{detail}")


# {
#   責務: [select_targets: 必須確認とする現在のパスと、もともと未整形で対象外のパスを分ける]
#   処理: [1: 追加は必須確認にする; 2: 変更・改名は基準時点で整形済みだった場合だけ必須にする; 3: 両方の一覧を返す]
#   引数: [root: リポジトリのルート; changes: 候補; runner: Ruffの呼出し]
#   戻り値: [tuple[list[str], list[str]]: (必須確認のパス, 対象外のパス)]
# }
def select_targets(root: Path, changes: list[Change], runner: Runner) -> tuple[list[str], list[str]]:
    targets: list[str] = []
    legacy: list[str] = []
    for change in changes:
        # 基準が無い、または基準が通常ファイルでない変更は、新規と同じく必須にする。
        if change.status == "A" or change.base_blob is None or change.base_mode not in REGULAR_MODES:
            targets.append(change.path)
        elif base_is_formatted(root, change, runner):
            targets.append(change.path)
        else:
            legacy.append(change.path)
    return targets, legacy


# {
#   責務: [make_ruff_runner: リポジトリのルートで固定版Ruffを実行する既定の呼出しを作る]
#   処理: [1: python -m ruffを現在のPythonで起動する関数を返す]
#   引数: [root: 実行ディレクトリとなるリポジトリのルート]
#   戻り値: [Runner: ruffを実行する関数]
# }
def make_ruff_runner(root: Path) -> Runner:
    # {
    #   責務: [run: 指定の引数でリポジトリのルートからpython -m ruffを実行する]
    #   処理: [1: 設定はルートのruff.tomlに任せ、引数だけを渡す; 2: 標準入力を渡して終了コードと出力を返す]
    #   引数: [arguments: ruffへ渡す引数; stdin: 標準入力のバイト列またはNone]
    #   戻り値: [subprocess.CompletedProcess: 終了コード・標準出力・標準エラー]
    # }
    def run(arguments: Sequence[str], stdin: bytes | None) -> subprocess.CompletedProcess:
        # 設定と除外はルートのruff.tomlで決まるため、引数に含めた設定だけを使う。
        return subprocess.run(
            [sys.executable, "-m", "ruff", *arguments],
            cwd=root,
            input=stdin,
            capture_output=True,
            check=False,
            timeout=600,
        )

    return run


# {
#   責務: [Verdict: 整形確認の判定結果（終了コード・確認対象・対象外・ruffの出力）を表示と分けて運ぶ不変の記録]
#   フィールド: [code: 0成功・1未整形・2中止（中止は例外で伝えるため0か1だけ）; targets: 必須確認のパス; legacy: 基準時点で未整形だった対象外のパス; stdout: ruffの標準出力のバイト列;
#     stderr: ruffの標準エラーのバイト列]
#   副作用: [なし]
#   エラー: [なし]
#   補足: [名前付きタプルで表す。表示は呼出し側が決める]
# }
Verdict = namedtuple("Verdict", ["code", "targets", "legacy", "stdout", "stderr"])


# {
#   責務: [check_changes: 変更されたPythonの整形を確認し、表示せずに判定結果を返す]
#   処理: [1: ruffと設定の存在を確かめる; 2: 基準と候補を求める; 3: 必須確認の対象をruffで確認する; 4: ruffの終了コードを0か1の判定にする]
#   引数: [root: リポジトリのルート; base: 基準; runner: Ruffの呼出し]
#   戻り値: [Verdict: 判定結果。中止（不正な基準・ruff未導入・未知の終了コード）はCheckError]
# }
def check_changes(root: Path, base: str, runner: Runner) -> Verdict:
    version = runner(["--version"], None)
    if version.returncode != 0:
        raise CheckError("ruffを実行できません。requirements-dev.txtの導入を確認してください")
    if not (root / CONFIG_NAME).is_file():
        raise CheckError(f"{CONFIG_NAME} がありません。既定の桁数で誤判定しないよう中止します")
    base_commit = resolve_base(root, base)
    changes = list_changes(root, base_commit)
    targets, legacy = select_targets(root, changes, runner)
    if not targets:
        return Verdict(EXIT_OK, targets, legacy, b"", b"")
    result = runner(
        [
            "format",
            "--check",
            "--no-cache",
            "--force-exclude",
            "--config",
            str(root / CONFIG_NAME),
            "--output-format=concise",
            "--",
            *targets,
        ],
        None,
    )
    if result.returncode == 0:
        return Verdict(EXIT_OK, targets, legacy, result.stdout, result.stderr)
    if result.returncode == 1:
        return Verdict(EXIT_UNFORMATTED, targets, legacy, result.stdout, result.stderr)
    detail = ruff_diagnostic(result)
    raise CheckError(f"ruff format --check が終了コード{result.returncode}で失敗しました\n{detail}")


# {
#   責務: [run_check: 変更されたPythonの整形を確認し、人向けの表示と終了コードを返す]
#   処理: [1: check_changesで判定する; 2: 対象外の一覧と確認対象の有無を表示する; 3: ruffの出力を表示し、判定に応じた一行を出す]
#   引数: [root: リポジトリのルート; base: 基準; runner: Ruffの呼出し]
#   戻り値: [int: 0は成功、1は未整形あり。中止は例外]
# }
def run_check(root: Path, base: str, runner: Runner) -> int:
    verdict = check_changes(root, base, runner)
    if verdict.legacy:
        print(f"基準時点で未整形だった既存Pythonは検査対象外です（{len(verdict.legacy)}件）:")
        for path in verdict.legacy:
            print(f"  - {path}")
    if not verdict.targets:
        print("確認対象の変更Pythonはありません。")
        return EXIT_OK
    print(verdict.stdout.decode("utf-8", "replace"), end="")
    print(verdict.stderr.decode("utf-8", "replace"), end="", file=sys.stderr)
    if verdict.code == EXIT_OK:
        print(f"整形確認OK: {len(verdict.targets)}件")
        return EXIT_OK
    print("整形されていないPythonがあります。対象ファイルを整形してから再確認してください。", file=sys.stderr)
    return EXIT_UNFORMATTED


# {
#   責務: [run_check_json: 同じ判定をCliResultのJSONにして標準出力へ書き、終了コードを人向けと同じにする]
#   処理: [1: check_changesで判定する; 2: 対象外は警告、未整形は分類つきのエラーにする; 3: 中止はusage（2）のエラーにする; 4: emitで出力する]
#   引数: [root: リポジトリのルート; base: 基準; runner: Ruffの呼出し]
#   戻り値: [int: 人向けと同じ終了コード（0・1・2）]
# }
def run_check_json(root: Path, base: str, runner: Runner) -> int:
    try:
        verdict = check_changes(root, base, runner)
    except (CheckError, subprocess.TimeoutExpired) as error:
        result = CliResult(
            command=COMMAND,
            exit_code=ExitCode.USAGE,
            summary={"message": "整形確認を中止しました"},
            errors=[CliIssue("file", "", "check-aborted", str(error))],
        )
        emit(result, json_mode=True)
        return int(ExitCode.USAGE)
    result = CliResult(
        command=COMMAND,
        exit_code=ExitCode(verdict.code),
        summary={
            "message": _json_message(verdict),
            "checked": len(verdict.targets),
            "skipped_legacy": len(verdict.legacy),
            "targets": verdict.targets,
        },
        warnings=[CliIssue("file", path, "legacy-unformatted-skipped", LEGACY_REASON) for path in verdict.legacy],
    )
    if verdict.code == EXIT_UNFORMATTED:
        output = verdict.stdout.decode("utf-8", "replace").strip()
        result.errors.append(CliIssue("file", "", "unformatted", output or "整形されていないPythonがあります"))
    emit(result, json_mode=True)
    return verdict.code


# {
#   責務: [_json_message: 判定結果の人向けの一行をJSONのsummary.messageにする]
#   処理: [1: 未整形なら対象の整形を促す文; 2: 対象が無ければ無い旨; 3: 通過なら件数を入れる]
#   引数: [verdict: 判定結果]
#   戻り値: [str: 要約の一行]
# }
def _json_message(verdict: Verdict) -> str:
    if verdict.code == EXIT_UNFORMATTED:
        return "整形されていないPythonがあります。対象ファイルを整形してから再確認してください。"
    if not verdict.targets:
        return "確認対象の変更Pythonはありません。"
    return f"整形確認OK: {len(verdict.targets)}件"


# {
#   責務: [main: 基準と出力形式を受け取り、変更Pythonの整形確認を実行する]
#   処理: [1: 引数を読む（--jsonで出力形式を決める）; 2: 既定のruffまたは注入された呼出しで確認する; 3: 中止は説明付きで終了コード2にする]
#   引数: [argv: コマンドライン引数（省略時はsys.argv）; root: 検査するリポジトリ（省略時は本ファイルの所在から決める）; run_ruff: ruffの呼出し（試験用）]
#   戻り値: [int: 終了コード。0成功、1未整形、2中止]
# }
def main(argv: Sequence[str] | None = None, *, root: Path | None = None, run_ruff: Runner | None = None) -> int:
    parser = ContractArgumentParser(COMMAND, description="変更されたPythonだけを固定版Ruffで確認します。", write_options=False)
    parser.add_argument("--base", default="", help="比較の基準コミット。空または全ゼロならHEAD^を使います。")
    arguments = parser.parse_args(argv)
    repository = root or Path(__file__).resolve().parents[2]
    runner = run_ruff or make_ruff_runner(repository)
    if arguments.json:
        return run_check_json(repository, arguments.base, runner)
    try:
        return run_check(repository, arguments.base, runner)
    except (CheckError, subprocess.TimeoutExpired) as error:
        print(f"整形確認を中止しました: {error}", file=sys.stderr)
        return EXIT_ERROR


if __name__ == "__main__":
    configure_console_streams()
    raise SystemExit(main())
