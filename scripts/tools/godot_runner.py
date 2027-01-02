"""Developer entry for pinned Godot launch, real-engine checks and smoke tests."""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
from pathlib import Path
from contextlib import ExitStack
from typing import Callable, Sequence

from scripts.core.paths import PROJECT_ROOT, USER_LOG_DIR


GODOT_PROJECT = PROJECT_ROOT / "godot"
ERROR_LINE = re.compile(r"(?m)^\s*(?:SCRIPT ERROR|ERROR):")
# 存在しない実行ファイルを意図して起動する検査が出す、Windows版Godotの子プロセス作成失敗の行だけを許します。
# 行全体に一致させ、許す行は決まったパス（nonexistent・bin\false）と --kadocalcio-worker の引数を含むものに限ります。
EXPECTED_MISSING_CHILD = re.compile(
    r"(?m)^[ \t]*ERROR: Could not create child process: "
    r"[\\/](?:nonexistent[\\/]kadocalcio-engine(?:-missing)?|bin[\\/]false)"
    r"[ \t]+.*--kadocalcio-worker.*$"
)


def resolve_engine(explicit: str | None = None) -> Path:
    """An explicit/environment path fails closed, never silently falls back."""
    requested = explicit or os.environ.get("GODOT_BIN")
    if requested:
        resolved = shutil.which(requested) or requested
        candidate = Path(resolved).expanduser().resolve()
        if not candidate.is_file():
            raise ValueError(f"Godot executable not found: {candidate}")
        return candidate
    for name in ("godot_console", "godot", "godot4"):
        resolved = shutil.which(name)
        if resolved:
            return Path(resolved).resolve()
    raise ValueError("Set GODOT_BIN or pass --engine with a Godot console executable.")


def validate_engine(engine: Path, project: Path) -> str:
    expected = (project / "engine_version.txt").read_text(encoding="utf-8").strip()
    result = subprocess.run(
        [str(engine), "--version"], capture_output=True, text=True,
        encoding="utf-8", errors="replace", timeout=15, check=False,
    )
    version = result.stdout.strip()
    if result.returncode or not version.startswith(expected + ".stable."):
        raise ValueError(f"Expected Godot {expected} stable; got {version!r}")
    return version


def engine_command(engine: Path, project: Path, *args: str) -> list[str]:
    return [str(engine), "--path", str(project), *args]


# {
#   責務: [_print_safely: 標準出力の文字コードで表せない文字があっても、落ちずに出力します]
#   処理: [1: 表せない文字だけをbackslashreplaceで置き換えます; 2: 出力します]
#   引数: [text: 出力する文字列; end: 末尾に付ける文字列]
#   戻り値: [None: 標準出力へ書きます]
# }
def _print_safely(text: str, end: str = "\n") -> None:
    encoding = sys.stdout.encoding or "utf-8"
    print(text.encode(encoding, "backslashreplace").decode(encoding), end=end)


# 同時に動く検査の表示が行の途中で混ざらないよう、標準出力と標準エラーの一組の表示を一つずつ行います。
_OUTPUT_LOCK = threading.Lock()


# {
#   責務: [_print_pair: 一つの検査の標準出力と標準エラーを、混ざらないように一組で表示します]
#   処理: [1: 表示の鍵を取る; 2: 標準出力を出す; 3: 標準エラーを出す]
#   引数: [stdout: 標準出力の文字列; stderr: 標準エラーの文字列]
#   戻り値: [None: 標準出力へ書きます]
#   副作用: [表示の鍵を一時的に占有します]
# }
def _print_pair(stdout: str, stderr: str) -> None:
    with _OUTPUT_LOCK:
        _print_safely(stdout, end="")
        _print_safely(stderr, end="")


# {
#   責務: [_output_text: 時間切れの例外に残った出力を、表示できる文字列へ直します]
#   処理: [1: Noneなら空文字にする; 2: bytesならutf-8で読み、読めない文字は置き換える; 3: 文字列はそのまま返す]
#   引数: [value: 例外に残った出力（None・bytes・strのいずれか）]
#   戻り値: [str: 表示する文字列]
# }
def _output_text(value: bytes | str | None) -> str:
    if value is None:
        return ""
    if isinstance(value, bytes):
        return value.decode("utf-8", errors="replace")
    return value


# {
#   責務: [run_checked: Godotを実行し、終了コード・エラー行・完了の印で成否を判定します（許されたエラー行だけは除いて判定します）]
#   処理: [1: 実行して出力を表示します（時間切れでも途中の出力を表示してから同じ例外を投げ直します）; 2: allowed_errors に一致した行を除いた出力で終了コードとエラー行を調べます; 3: 元の出力で完了の印を確かめます]
#   引数: [command: 実行する引数列; timeout: 制限時間（秒）; markers: 出力に必要な印; allowed_errors: エラー行の判定から除く行の正規表現（Noneなら除かない）]
#   戻り値: [int: 成功は0、失敗は非0]
#   エラー: [subprocess.TimeoutExpired: 制限時間を超えた時（途中の出力は表示済み）]
# }
def run_checked(command: Sequence[str], timeout: float, markers: Sequence[str] = (), allowed_errors: re.Pattern[str] | None = None) -> int:
    """Godot can log import/script errors and still exit 0; fail on either."""
    try:
        result = subprocess.run(
            list(command), capture_output=True, text=True, encoding="utf-8",
            errors="replace", timeout=timeout, check=False,
        )
    except subprocess.TimeoutExpired as error:
        # 時間切れの原因を調べられるよう、それまでの出力を見せてから同じ例外を投げ直します。
        _print_pair(_output_text(error.stdout), _output_text(error.stderr))
        raise
    _print_pair(result.stdout, result.stderr)
    output = result.stdout + result.stderr
    # 許すと指定された行だけをエラー判定から外します。終了コードと完了の印は元の出力で調べます。
    error_output = allowed_errors.sub("", output) if allowed_errors is not None else output
    if result.returncode or ERROR_LINE.search(error_output):
        return result.returncode or 1
    if any(marker not in output for marker in markers):
        print("FAIL: missing Godot completion marker")
        return 1
    return 0


# {
#   責務: [check_scripts: 全ての .gd の構文を実Godotで検査します（--import は単独で先に行います）]
#   処理: [1: --import を単独で実行する; 2: syntax が偽なら ここで終える; 3: .godot 以外の .gd を並び順に --check-only で検査する; 4: jobs が2以上なら同時に動かし、結果は並び順で最初の失敗を返す]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一回のGodot実行の上限秒; jobs: 同時に動かす数（1は逐次で最初の失敗で止まる）; syntax: 構文検査を行うか（既定は真。台2以降は import だけ行い、構文検査は台1に任せる）]
#   戻り値: [int: 全て成功なら0、最初の失敗の終了コード]
# }
def check_scripts(engine: Path, project: Path, timeout: float, jobs: int = 1, syntax: bool = True) -> int:
    status = run_checked(engine_command(engine, project, "--headless", "--import"), timeout)
    if status or not syntax:
        return status
    commands = [
        engine_command(engine, project, "--headless", "--check-only", "--script", str(script))
        for script in sorted(project.rglob("*.gd"))
        if ".godot" not in script.relative_to(project).parts
    ]
    if jobs <= 1:
        for command in commands:
            status = run_checked(command, timeout)
            if status:
                return status
        return 0
    # 並列でも結果は並び順で見て、最初の失敗の終了コードを返します。
    with ThreadPoolExecutor(max_workers=jobs) as pool:
        futures = [pool.submit(run_checked, command, timeout) for command in commands]
        statuses = [future.result() for future in futures]
    return next((status for status in statuses if status), 0)


def check_error_detection(engine: Path, project: Path, timeout: float) -> int:
    """Exercise known-bad fixtures in ignored temporary files, not game sources."""
    output_root = USER_LOG_DIR / "godot"
    output_root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="parse-", dir=output_root) as temporary:
        for kind in ("syntax", "type"):
            target = Path(temporary) / f"invalid_{kind}.gd"
            shutil.copyfile(project / "tests" / "fixtures" / f"invalid_{kind}.gd.txt", target)
            result = subprocess.run(engine_command(
                engine, project, "--headless", "--check-only", "--script", str(target),
            ), capture_output=True, text=True, encoding="utf-8", errors="replace",
                timeout=timeout, check=False)
            if not result.returncode or "Parse Error" not in result.stdout + result.stderr:
                print(f"FAIL: Godot did not reject the {kind} fixture")
                return 1
            print(f"PASS: Godot rejected the {kind} fixture (exit {result.returncode})")
    return 0


def run_smoke(engine: Path, project: Path, timeout: float, headless: bool) -> int:
    options = ["--headless"] if headless else ["--windowed"]
    return run_checked(engine_command(
        engine, project, *options, "--audio-driver", "Dummy", "--quit-after", "120", "--", "--smoke-exit",
    ), timeout, ("KADOCALCIO_BOOTSTRAP_READY", "KADOCALCIO_BOOTSTRAP_STOP"))


# {
#   責務: [_run_league_season_check: リーグ進行の照合を隔離fixtureで実行し、原本の不変を確かめます]
#   処理: [1: 参照fixtureを隔離領域へ書きます; 2: Godotの照合を実行します; 3: 実行の後で原本の指紋を照合します]
#   引数: [engine: Godot実行ファイル; project: Godotプロジェクト; timeout: 制限時間（秒）]
#   戻り値: [int: Godot照合の終了コード（成功は0）]
# }
def _run_league_season_check(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_league_season_fixture import write_fixture as write_league_season_fixture
    from scripts.tools.godot_team_oracle import assert_sources_unchanged

    # リーグ進行のfixtureも隔離フォルダへ書き、書き出し後に原本の不変を照合します。
    oracle, fingerprints = write_league_season_fixture()
    try:
        return run_checked(engine_command(
            engine, project, "--headless", "--script", "res://tests/league_season_tests.gd",
            "--", "--oracle", str(oracle),
        ), timeout, ("KADOCALCIO_LEAGUE_SEASON_TESTS:",))
    finally:
        assert_sources_unchanged(fingerprints)


# {
#   責務: [_run_league_team_history_check: チーム別戦績の読み出しを隔離fixtureで照合し、原本の不変を確かめます]
#   処理: [1: 参照fixtureを隔離領域へ書きます; 2: Godotの照合を実行します; 3: 実行の後で原本の指紋を照合します]
#   引数: [engine: Godot実行ファイル; project: Godotプロジェクト; timeout: 制限時間（秒）]
#   戻り値: [int: Godot照合の終了コード（成功は0）]
# }
def _run_league_team_history_check(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_league_team_history_fixture import write_fixture as write_team_history_fixture
    from scripts.tools.godot_team_oracle import assert_sources_unchanged

    oracle, fingerprints = write_team_history_fixture()
    try:
        return run_checked(
            engine_command(
                engine,
                project,
                "--headless",
                "--script",
                "res://tests/league_team_history_tests.gd",
                "--",
                "--oracle",
                str(oracle),
            ),
            timeout,
            ("KADOCALCIO_LEAGUE_TEAM_HISTORY_TESTS:",),
        )
    finally:
        assert_sources_unchanged(fingerprints)


# {
#   責務: [_run_league_save_check: リーグのセーブ処理を隔離fixtureで照合し、Godotの保存をPythonで読み返します]
#   処理: [1: 参照fixtureを隔離領域へ書きます; 2: Godotの照合を実行します; 3: Godotが書いたセーブを参照で読み返し、原本の指紋を照合します]
#   引数: [engine: Godot実行ファイル; project: Godotプロジェクト; timeout: 制限時間（秒）]
#   戻り値: [int: 成功は0、照合か読み返しの失敗は非0]
# }
def _run_league_save_check(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_league_save_fixture import verify_godot_saves, write_fixture
    from scripts.tools.godot_team_oracle import assert_sources_unchanged

    oracle, fingerprints = write_fixture()
    try:
        status = run_checked(engine_command(
            engine, project, "--headless", "--script", "res://tests/run_league_save_checks.gd",
            "--", "--oracle", str(oracle),
        ), timeout, ("KADOCALCIO_LEAGUE_SAVE_TESTS:",))
        if status:
            return status
        document = json.loads(oracle.read_text(encoding="utf-8"))
        problems = verify_godot_saves(oracle.parent / "godot_saves", document)
        for problem in problems:
            _print_safely(f"FAIL: {problem}")
        return 1 if problems else 0
    finally:
        assert_sources_unchanged(fingerprints)


# {
#   責務: [_run_team_editor_check: チーム編集処理の照合を隔離fixtureで実行し、原本の不変を確かめます]
#   処理: [1: 隔離フォルダへfixtureを書き出します; 2: team_editor_tests.gd を実行します; 3: 実行の前後で原本の指紋を照合します]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は終了コードをそのまま返す]
# }
def _run_team_editor_check(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_team_editor_fixture import write_fixture
    from scripts.tools.godot_team_oracle import assert_sources_unchanged

    # 編集用のfixtureは隔離フォルダへ書き、書き出し後の検査で原本の不変を照合してから終了します。
    oracle, fingerprints = write_fixture()
    try:
        return run_checked(engine_command(
            engine, project, "--headless", "--script", "res://tests/team_editor_tests.gd",
            "--", "--oracle", str(oracle),
        ), timeout, ("KADOCALCIO_TEAM_EDITOR_TESTS:",))
    finally:
        assert_sources_unchanged(fingerprints)


# {
#   責務: [_run_team_rank_check: 能力ランクの換算と目標値の換算をPython参照のfixtureで照合します]
#   処理: [1: 隔離フォルダへfixtureを書き出します; 2: team_rank_tests.gd を実行します]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は終了コードをそのまま返す]
# }
def _run_team_rank_check(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_team_rank_fixture import write_fixture as write_rank_fixture

    # 入力は契約とPython参照の値だけで、チーム原本は開かないため指紋の照合は行いません。
    oracle = write_rank_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/team_rank_tests.gd",
        "--", "--oracle", str(oracle),
    ), timeout, ("KADOCALCIO_TEAM_RANK_TESTS:",))


# {
#   責務: [_run_team_file_check: チームファイル操作の照合を隔離fixtureで実行し、原本の不変を確かめます]
#   処理: [1: 隔離フォルダへfixtureを書き出します; 2: team_file_store_tests.gd を実行します; 3: 実行の前後で原本の指紋を照合します]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は終了コードをそのまま返す]
# }
def _run_team_file_check(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_team_file_fixture import write_fixture as write_team_file_fixture
    from scripts.tools.godot_team_oracle import assert_sources_unchanged

    # チームファイル操作のfixtureも隔離フォルダへ書き、書き出し後に原本の不変を照合してから実行します。
    oracle, fingerprints = write_team_file_fixture()
    try:
        return run_checked(engine_command(
            engine, project, "--headless", "--script", "res://tests/team_file_store_tests.gd",
            "--", "--oracle", str(oracle),
        ), timeout, ("KADOCALCIO_TEAM_FILE_TESTS:",))
    finally:
        assert_sources_unchanged(fingerprints)


# {
#   責務: [_run_team_repair_check: チームのひな形・選手追加・修復の照合を、合成データの隔離fixtureで実行します]
#   処理: [1: 隔離フォルダへfixtureを書き出します; 2: run_team_repair_checks.gd を実行します]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は終了コードをそのまま返す]
# }
def _run_team_repair_check(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_team_repair_fixture import write_fixture as write_repair_fixture

    # 入力は合成データだけで、チーム原本の場所は開かないため指紋の照合は行いません。
    oracle = write_repair_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/run_team_repair_checks.gd",
        "--", "--oracle", str(oracle),
    ), timeout, ("KADOCALCIO_TEAM_REPAIR_TESTS:",))


# {
#   責務: [run_team_tuner_checks: チューナーの純粋計算・採点・調整サービス・探索の流れを、Python参照fixtureで照合します]
#   処理: [1: 隔離フォルダへfixtureを書き出します; 2: run_team_tuner_checks.gd を実行します]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は終了コードをそのまま返す]
# }
def run_team_tuner_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_team_tuner_fixture import write_fixture as write_tuner_fixture

    # 入力は合成データと公開の既定設定だけで、チーム原本は開かないため指紋の照合は行いません。
    oracle = write_tuner_fixture()
    code = run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/run_team_tuner_checks.gd",
        "--", "--oracle", str(oracle),
    ), timeout, ("KADOCALCIO_TEAM_TUNER_TESTS:",))
    if code != 0:
        return code
    return run_team_tuner_runtime_checks(engine, project, timeout)


# {
#   責務: [run_team_tuner_runtime_checks: 実試合の評価・裏の実行・中止の試験を行い、続けて CLI を実プロセスで起動して4種の終了コードを確かめます]
#   処理: [1: 読み取り専用のチームファイルを選び、隔離フォルダへ入力を書く; 2: run_team_tuner_runtime_checks.gd を実行する（存在しない実行ファイルを起動する試験の既知のエラー行だけを許す）; 3: CLIを0・2・3・4の入力で起動し、終了コードを照合する]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は失敗した検査の終了コード（CLIの不一致は1）]
#   副作用: [隔離フォルダ（一時）へ入力JSONを書きます。チームファイルは読むだけです]
# }
def run_team_tuner_runtime_checks(engine: Path, project: Path, timeout: float) -> int:
    team = PROJECT_ROOT / "teams" / "kadoka_original_B" / "熊本ファイアーズ.json"
    opponent = PROJECT_ROOT / "teams" / "kadoka_original_B" / "多摩グリーンズ.json"
    with tempfile.TemporaryDirectory(prefix="team-tuner-runtime-") as folder:
        root = Path(folder)
        code = run_checked(engine_command(
            engine, project, "--headless", "--script", "res://tests/run_team_tuner_runtime_checks.gd",
            "--", "--team", str(team), "--opponent", str(opponent),
        ), timeout, ("KADOCALCIO_TEAM_TUNER_RUNTIME:",), allowed_errors=EXPECTED_MISSING_CHILD)
        if code != 0:
            return code
        return _run_team_tuner_cli_exit_checks(engine, project, timeout, root, team, opponent)


# {
#   責務: [_is_team_output: CLIの出力の最良案が、対象チームと同じ選手の人数のチームかを返します]
#   処理: [1: 出力JSONの最良案を読む; 2: 対象チームの選手の人数と比べる]
#   引数: [output_path: 出力JSON; team: 対象チームのファイル]
#   戻り値: [bool: 同じ人数のチームならtrue]
# }
def _is_team_output(output_path: Path, team: Path) -> bool:
    best = json.loads(output_path.read_text(encoding="utf-8")).get("best_payload")
    players = json.loads(team.read_text(encoding="utf-8")).get("選手一覧", [])
    return isinstance(best, dict) and len(best.get("選手一覧", [])) == len(players)


# {
#   責務: [_run_team_tuner_cli_exit_checks: CLIを実プロセスで起動し、終了コード0・2・3・4を確かめます（個人対象を含む）]
#   処理: [1: 短い試合の入力（成功）・存在しないチームの入力（入力誤り）・合図ファイルのある入力（中止）・刻み上限1の入力（完走0）を書く; 2: それぞれ起動して終了コードを照合する; 3: 成功の時は出力JSONの最良案があることを確かめる]
#   引数: [engine: 実行ファイル; project: プロジェクト; timeout: 上限秒; root: 隔離フォルダ; team: 候補のチーム; opponent: 相手のチーム]
#   戻り値: [int: 全て一致すれば0、一つでも違えば1]
# }
def _run_team_tuner_cli_exit_checks(engine: Path, project: Path, timeout: float, root: Path, team: Path, opponent: Path) -> int:
    base = {"team": str(team), "opponents": [str(opponent)], "scope": "team", "trials": 2, "workers": 2,
            "seed": "7", "mode": "accuracy", "step_limit": 4000, "match_seconds": 120, "stagnant_limit": 3}
    cancel = root / "cancel.flag"
    cancel.write_text("中止", encoding="utf-8")
    cases = (
        ("成功", dict(base), None, 0),
        ("入力誤り", {"team": str(root / "missing.json"), "opponents": []}, None, 2),
        ("途中中止", dict(base), cancel, 3),
        ("完走0", dict(base, step_limit=1), None, 4),
        ("個人成功", dict(base, scope="player", player_index=0), None, 0),
        ("個人範囲外", dict(base, scope="player", player_index=9999), None, 2),
    )
    failures = 0
    for name, source, cancel_path, expected in cases:
        input_path = root / f"{name}.json"
        output_path = root / f"{name}.out.json"
        input_path.write_text(json.dumps(source, ensure_ascii=False), encoding="utf-8")
        args = ["--input", str(input_path), "--output", str(output_path)]
        if cancel_path is not None:
            args += ["--cancel", str(cancel_path)]
        completed = subprocess.run(engine_command(
            engine, project, "--headless", "--script", "res://scripts/tuner/team_tuner_cli.gd", "--", *args,
        ), capture_output=True, text=True, timeout=timeout, check=False)
        if completed.returncode != expected:
            failures += 1
            print(f"KADOCALCIO_TEAM_TUNER_CLI_FAILURE: {name} 終了コード {completed.returncode}（期待 {expected}）")
        elif expected == 0 and not _is_team_output(output_path, team):
            failures += 1
            print(f"KADOCALCIO_TEAM_TUNER_CLI_FAILURE: {name} 出力に最良案（チーム）がありません")
    failures += _check_output_guard(engine, project, timeout, root, team, opponent)
    print(f"KADOCALCIO_TEAM_TUNER_CLI: 4件の終了コード照合と出力先の検査、失敗{failures}件")
    return 1 if failures else 0


# {
#   責務: [_check_output_guard: 出力先が入力・チーム・相手のファイルと同じ時（表記を変えた場合も含む）、何も書かず終了コード2になることを確かめます]
#   処理: [1: チーム・相手のコピーを作る; 2: 「./」を含む表記の出力先を指定して起動する; 3: 終了コードが2で、コピーの中身が変わっていないことを確かめる]
#   引数: [engine: 実行ファイル; project: プロジェクト; timeout: 上限秒; root: 隔離フォルダ; team: 候補のチーム; opponent: 相手のチーム]
#   戻り値: [int: 失敗の件数]
# }
def _check_output_guard(engine: Path, project: Path, timeout: float, root: Path, team: Path, opponent: Path) -> int:
    failures = 0
    base = {"scope": "team", "trials": 1, "workers": 1, "seed": "7", "mode": "accuracy",
            "step_limit": 4000, "match_seconds": 120, "stagnant_limit": 3}
    for label in ("チーム", "相手"):
        copy = root / f"guard_{label}.json"
        if label == "チーム":
            shutil.copyfile(team, copy)
            source = dict(base, team=str(copy), opponents=[str(opponent)])
        else:
            shutil.copyfile(opponent, copy)
            source = dict(base, team=str(team), opponents=[str(copy)])
        before = copy.read_bytes()
        input_path = root / f"guard_{label}_input.json"
        input_path.write_text(json.dumps(source, ensure_ascii=False), encoding="utf-8")
        alias = f"{root}/./{copy.name}"
        completed = subprocess.run(engine_command(
            engine, project, "--headless", "--script", "res://scripts/tuner/team_tuner_cli.gd", "--",
            "--input", str(input_path), "--output", alias,
        ), capture_output=True, text=True, timeout=timeout, check=False)
        if completed.returncode != 2 or copy.read_bytes() != before:
            failures += 1
            print(f"KADOCALCIO_TEAM_TUNER_CLI_FAILURE: 出力先が{label}のファイルと同じ時に書き換えました（終了コード {completed.returncode}）")
    return failures


# {
#   責務: [run_team_tuner_screen_checks: チューナー画面の状態・操作・離脱・適用と取消し・配置を、一時フォルダだけを使って検査します]
#   処理: [1: ログ領域の下に一時フォルダを作ります; 2: team_tuner_screen_tests.gd を --data-root 付きで実行します; 3: 検査の終了コードを返します]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗は終了コード]
# }
def run_team_tuner_screen_checks(engine: Path, project: Path, timeout: float) -> int:
    output_root = USER_LOG_DIR / "godot"
    output_root.mkdir(parents=True, exist_ok=True)
    # 試合の評価は画面の検査の中で決まった結果に置き換え、保存先は一時フォルダだけに限ります。
    with tempfile.TemporaryDirectory(prefix="team-tuner-", dir=output_root) as temporary:
        # 決まった結果の画面の検査の次に、刻み上限を小さくした実試合の検査を行います。最初の失敗で止めます。
        for script, marker in (
            ("team_tuner_screen_tests.gd", "KADOCALCIO_TEAM_TUNER_SCREEN_TESTS:"),
            ("team_tuner_parallel_screen_tests.gd", "KADOCALCIO_TEAM_TUNER_PARALLEL_SCREEN_TESTS:"),
        ):
            status = run_checked(engine_command(
                engine, project, "--headless", "--script", f"res://tests/{script}",
                "--", "--data-root", temporary,
            ), timeout, (marker,))
            if status:
                return status
    return 0


# {
#   責務: [_run_formation_uniform_check: 陣形とユニフォームの編集・入出力をPython参照のfixtureで照合する]
#   処理: [1: 隔離フォルダへfixtureを書き出します; 2: team_formation_uniform_tests.gd を実行します]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は終了コードをそのまま返す]
# }
def _run_formation_uniform_check(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_formation_uniform_fixture import write_fixture as write_formation_fixture

    # 入力は合成データと隔離フォルダだけで、チーム原本や実ユニフォームは開きません。
    oracle = write_formation_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/team_formation_uniform_tests.gd",
        "--", "--oracle", str(oracle),
    ), timeout, ("KADOCALCIO_FORMATION_UNIFORM_TESTS:",))


# {
#   責務: [_run_team_screen_check: チームエディタの状態と画面の検査を、一時フォルダだけを使って順に実行します]
#   処理: [1: ログ領域の下に一時フォルダを作ります; 2: 状態、画面の順に実行し、失敗した時点で返します]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 全検査成功0、最初の非0終了コード]
# }
def _run_team_screen_check(engine: Path, project: Path, timeout: float) -> int:
    output_root = USER_LOG_DIR / "godot"
    output_root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="team-editor-", dir=output_root) as temporary:
        for script, marker in (
            ("team_editor_session_tests.gd", "KADOCALCIO_TEAM_EDITOR_SESSION_TESTS:"),
            ("team_editor_screen_tests.gd", "KADOCALCIO_TEAM_EDITOR_SCREEN_TESTS:"),
            ("team_formation_screen_tests.gd", "KADOCALCIO_FORMATION_SCREEN_TESTS:"),
        ):
            status = run_checked(engine_command(
                engine, project, "--headless", "--script", f"res://tests/{script}", "--", "--data-root", temporary,
            ), timeout, (marker,))
            if status:
                return status
    return 0


# {
#   責務: [run_uniform_preview_checks: ユニフォームの試合表示プレビュー・色の抽出・増減ボタンの長押しの検査を、一時フォルダだけを使って実行します]
#   処理: [1: ログ領域の下に一時フォルダを作ります; 2: team_uniform_preview_tests.gd を --data-root 付きで実行します; 3: 検査の終了コードを返します]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒（最低180秒）]
#   戻り値: [int: 成功0、失敗は終了コード]
# }
def run_uniform_preview_checks(engine: Path, project: Path, timeout: float) -> int:
    output_root = USER_LOG_DIR / "godot"
    output_root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="uniform-preview-", dir=output_root) as temporary:
        return run_checked(engine_command(
            engine, project, "--headless", "--script", "res://tests/team_uniform_preview_tests.gd",
            "--", "--data-root", temporary,
        ), max(timeout, 180.0), ("KADOCALCIO_UNIFORM_PREVIEW_TESTS:",))


# {
#   責務: [_run_team_parser_checks: チームの検証・復号・保存庫の3検査を順に実行します]
#   処理: [1: 検証、復号、保存庫の順にスクリプトを実行; 2: 失敗した時点で終了コードを返す]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 全検査成功0、最初の非0終了コード]
# }
def _run_team_parser_checks(engine: Path, project: Path, timeout: float) -> int:
    for script, marker in (
        ("team_payload_validation_tests.gd", "KADOCALCIO_TEAM_VALIDATION_TESTS:"),
        ("team_payload_decoder_tests.gd", "KADOCALCIO_TEAM_DECODER_TESTS:"),
        ("team_json_repository_tests.gd", "KADOCALCIO_TEAM_REPOSITORY_TESTS:"),
    ):
        status = run_checked(engine_command(
            engine, project, "--headless", "--script", f"res://tests/{script}",
        ), timeout, (marker,))
        if status:
            return status
    return 0


# {
#   責務: [run_team_checks: チーム関連のGodot検査を、オラクル後の原本検査と合わせて順に実行する]
#   処理: [1: オラクルを生成し team_data_tests を実行; 2: finally で原本の不変性を確認; 3: 失敗がなければ後続の検査を順に実行]
#   補足: [後続の検査は、検証・復号・保存庫・編集・チームファイル・修復・陣形とユニフォーム・編集画面の順です]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 全検査成功0、最初の非0終了コードをそのまま返す]
# }
def run_team_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_team_oracle import assert_sources_unchanged, write_oracle

    oracle, fingerprints = write_oracle()
    try:
        status = run_checked(engine_command(
            engine, project, "--headless", "--script", "res://tests/team_data_tests.gd",
            "--", "--oracle", str(oracle),
        ), timeout, ("KADOCALCIO_TEAM_TESTS:",))
    finally:
        assert_sources_unchanged(fingerprints)
    if status:
        return status
    status = _run_team_parser_checks(engine, project, timeout)
    if status:
        return status
    stages = (
        _run_team_editor_check, _run_team_rank_check, _run_team_file_check, _run_team_repair_check,
        _run_formation_uniform_check, _run_team_screen_check, run_uniform_preview_checks,
    )
    for stage in stages:
        status = stage(engine, project, timeout)
        if status:
            return status
    from scripts.tools.godot_league_schedule_fixture import write_fixture as write_league_schedule_fixture

    # リーグ日程と順位表のfixtureも隔離フォルダへ書き、書き出し後に原本の不変を照合します。
    oracle, fingerprints = write_league_schedule_fixture()
    try:
        status = run_checked(engine_command(
            engine, project, "--headless", "--script", "res://tests/league_schedule_tests.gd",
            "--", "--oracle", str(oracle),
        ), timeout, ("KADOCALCIO_LEAGUE_SCHEDULE_TESTS:",))
    finally:
        assert_sources_unchanged(fingerprints)
    if status:
        return status
    return _first_failure((
        lambda: _run_league_season_check(engine, project, timeout),
        lambda: _run_league_team_history_check(engine, project, timeout),
        lambda: _run_league_save_check(engine, project, timeout),
        lambda: _run_league_editor_check(engine, project, timeout),
    ))


# {
#   責務: [_first_failure: 段を順に実行し、最初に失敗した段の終了コードを返します]
#   処理: [1: 段を順に呼びます; 2: 0以外が出た時点で止めます; 3: 全段が成功なら0を返します]
#   引数: [stages: 引数なしで終了コードを返す関数の列]
#   戻り値: [int: 最初の失敗の終了コード。全て成功なら0]
# }
def _first_failure(stages: tuple) -> int:
    for stage in stages:
        status = stage()
        if status:
            return status
    return 0


# {
#   責務: [_run_league_editor_check: リーグの編集操作とテンプレートの読み書きを、一時フォルダのPython参照fixtureで照合します]
#   処理: [1: 参照の操作列を書き出し原本の不変を確かめます; 2: Godotの検査を実行します; 3: 原本の指紋を照合します]
#   引数: [engine: Godotの実行ファイル; project: Godotプロジェクト; timeout: 秒数の上限]
#   戻り値: [int: 成功は0、照合の失敗は非0]
# }
def _run_league_editor_check(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_league_editor_fixture import write_fixture as write_league_editor_fixture
    from scripts.tools.godot_team_oracle import assert_sources_unchanged

    oracle, fingerprints = write_league_editor_fixture()
    try:
        return run_checked(engine_command(
            engine, project, "--headless", "--script", "res://tests/run_league_editor_checks.gd",
            "--", "--oracle", str(oracle),
        ), timeout, ("KADOCALCIO_LEAGUE_EDITOR_TESTS:",))
    finally:
        assert_sources_unchanged(fingerprints)


# {
#   責務: [run_match_view_checks: 3D観戦の進行・座標・HUD・画面遷移を、隔離フォルダで検査します]
#   処理: [1: ログ領域の下に一時フォルダを作ります; 2: match_view_tests.gd を実行します]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は終了コードをそのまま返す]
# }
def run_match_view_checks(engine: Path, project: Path, timeout: float) -> int:
    output_root = USER_LOG_DIR / "godot"
    output_root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="match-view-", dir=output_root) as temporary:
        return run_checked(engine_command(
            engine, project, "--headless", "--script", "res://tests/match_view_tests.gd",
            "--", "--data-root", temporary,
        ), max(timeout, 180.0), ("KADOCALCIO_MATCH_VIEW_TESTS:",))


# {
#   責務: [run_match_operation_checks: 試合中の操作（スキップと通常再生の一致、中断の確認、キー、選択の保持、再戦、描画の重なり）を、検査ごとに別の一時フォルダで実Godotに検査させます]
#   処理: [1: ExitStackで検査ごとの一時フォルダを作る; 2: 操作の検査と描画の検査を順に実行する; 3: 最初の失敗の終了コードを返す]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 全検査成功0、失敗時は最初の非0終了コード]
# }
def run_match_operation_checks(engine: Path, project: Path, timeout: float) -> int:
    output_root = USER_LOG_DIR / "godot"
    output_root.mkdir(parents=True, exist_ok=True)
    statuses: list[int] = []
    for script, marker in (
        ("res://tests/match_operation_tests.gd", "KADOCALCIO_MATCH_OPERATION_TESTS:"),
        ("res://tests/match_operation_layout_tests.gd", "KADOCALCIO_MATCH_OPERATION_LAYOUT_TESTS:"),
    ):
        with ExitStack() as stack:
            temporary = stack.enter_context(tempfile.TemporaryDirectory(prefix="match-operation-", dir=output_root))
            statuses.append(run_checked(engine_command(
                engine, project, "--headless", "--script", script, "--", "--data-root", temporary,
            ), max(timeout, 240.0), (marker,)))
        if statuses[-1]:
            return statuses[-1]
    return 0


# {
#   責務: [run_match_release_checks: 試合を途中で捨てた後にオブジェクトが残らないかを、実エンジンで検査します]
#   処理: [1: match_release_tests.gd を実行します; 2: 完了の印と失敗の有無で結果を判定します]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_match_release_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/match_release_tests.gd",
    ), max(timeout, 180.0), ("KADOCALCIO_MATCH_RELEASE_TESTS:",))

def run_ui_checks(engine: Path, project: Path, timeout: float, headless: bool) -> int:
    from scripts.tools.godot_ui_contract import check_contract

    if not check_contract():
        print("FAIL: stale Godot UI contract; regenerate explicitly with --write")
        return 1
    options = ["--headless"] if headless else ["--windowed", "--audio-driver", "Dummy"]
    arguments = [] if headless else ["--", "--ui-window-test"]
    return run_checked(engine_command(
        engine, project, *options, "--script", "res://tests/run_tests.gd", *arguments,
    ), timeout, ("KADOCALCIO_TESTS:",))


# {
#   責務: [run_match_checks: 実Godotの境界再出力を参照観測と照合する]
#   処理: [1: 公開fixtureを生成; 2: 隔離出力で実エンジンを実行; 3: 差分を保存し全終了経路で原本保持を確認]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 正常一致0、不一致1、エンジン失敗はその終了コード]
# }
def run_match_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_match_fixture import write_fixture

    fixture, fingerprints = write_fixture()
    return run_native_trace_check(engine, project, timeout, fixture, fingerprints,
                                  "match_contract_tests.gd", "KADOCALCIO_MATCH_CONTRACT_TESTS:")


def run_kernel_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_kernel_fixture import write_kernel_fixture

    fixture, fingerprints = write_kernel_fixture()
    return run_native_trace_check(engine, project, timeout, fixture, fingerprints,
                                  "match_kernel_tests.gd", "KADOCALCIO_MATCH_KERNEL_TESTS:")


def run_native_trace_check(engine: Path, project: Path, timeout: float, fixture: Path,
                           fingerprints: dict[str, str], script: str, marker: str) -> int:
    from scripts.core.match_trace_comparison import compare_traces
    from scripts.tools.godot_team_oracle import assert_sources_unchanged

    try:
        with tempfile.TemporaryDirectory(prefix="native-", dir=fixture.parent) as temporary:
            native = Path(temporary) / "trace.json"
            status = run_checked(engine_command(
                engine, project, "--headless", "--script", "res://tests/" + script,
                "--", "--fixture", str(fixture), "--output", str(native),
            ), timeout, (marker,))
            if status:
                return status
            report = compare_traces(json.loads(fixture.read_text(encoding="utf-8"))["reference"], json.loads(native.read_text(encoding="utf-8")))
            (fixture.parent / "diff.json").write_text(json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False), encoding="utf-8")
            print("MATCH OBSERVATIONS: PASS" if report["same_observations"] else "MATCH OBSERVATIONS: DIFFER")
            return 0 if report["same_observations"] else 1
    finally:
        assert_sources_unchanged(fingerprints)


# {
#   責務: [run_ball_checks: 公開参照データから実Godotの自由ボール規則を照合する]
#   処理: [1: ボールfixtureと原本ハッシュを生成; 2: 共通の外部観測照合処理へ委譲]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 外部試験と観測比較の終了コード。全試合互換は認定しない]
# }
def run_ball_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_ball_fixture import write_ball_fixture

    fixture, fingerprints = write_ball_fixture()
    return run_native_trace_check(engine, project, timeout, fixture, fingerprints,
                                  "ball_physics_tests.gd", "KADOCALCIO_BALL_TESTS:")


# {
#   責務: [run_body_checks: 身体能力計算の参照値をPythonから生成し実Godotの式と照合する]
#   処理: [1: 参照fixtureを生成; 2: 実エンジンでbody_rules_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_body_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_body_fixture import write_body_fixture

    fixture = write_body_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/body_rules_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_BODY_TESTS:",))


# {
#   責務: [run_body_state_checks: 選手の身体状態遷移の参照値を生成し実Godotの更新と照合する]
#   処理: [1: Pythonの選手を操作列で動かしfixtureを生成; 2: 実エンジンでbody_state_tests.gdを実行; 3: 全終了経路で原本保持を確認]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_body_state_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_body_state_fixture import write_body_state_fixture

    fixture, _ = write_body_state_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/body_state_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_BODY_STATE_TESTS:",))


# {
#   責務: [run_contact_checks: 選手同士の接触の参照値を生成し実Godotの解決と照合する]
#   処理: [1: Pythonの接触解決を代表条件で動かしfixtureを生成; 2: 実エンジンでplayer_contact_tests.gdを実行; 3: 全終了経路で原本保持を確認]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_contact_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_contact_fixture import write_contact_fixture

    fixture, _ = write_contact_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/player_contact_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_PLAYER_CONTACT_TESTS:",))


# {
#   責務: [run_kick_checks: 予約キックと結果分類の参照値を生成し実Godotの更新と照合する]
#   処理: [1: Pythonの予約キックと結果分類を動かしfixtureを生成; 2: 実エンジンでkick_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_kick_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_kick_fixture import write_kick_fixture

    fixture, _ = write_kick_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/kick_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_KICK_TESTS:",))


# {
#   責務: [run_slide_checks: スライディング開始と弾き飛ばしによるボール解放の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonの滑り開始と解放を多数の条件で動かしfixtureを生成; 2: 実エンジンでslide_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_slide_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_slide_fixture import write_slide_fixture

    fixture, _ = write_slide_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/slide_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_SLIDE_TESTS:",))


# {
#   責務: [run_match_pose_checks: 選手の姿勢の計算がPythonのdraw_playerの投影の点と一致するかを実Godotで検査する]
#   処理: [1: Pythonの描画の式を多数の入力で動かし参照値を作る; 2: 実エンジンでmatch_pose_tests.gdを実行する; 3: 完了の印と失敗の有無で判定する]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_match_pose_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_pose_fixture import write_pose_fixture

    fixture = write_pose_fixture()
    return run_checked(
        engine_command(
            engine,
            project,
            "--headless",
            "--script",
            "res://tests/match_pose_tests.gd",
            "--",
            "--fixture",
            str(fixture),
        ),
        timeout,
        ("KADOCALCIO_MATCH_POSE_TESTS:",),
    )


# {
#   責務: [run_match_stand_checks: 観客席の配置・レア観客の除外・照明の設定を実Godotで検査する]
#   処理: [1: 実エンジンでmatch_stand_tests.gdを実行する; 2: 完了の印と失敗の有無で判定する]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、失敗やエンジン失敗は非0]
# }
def run_match_stand_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(
        engine_command(engine, project, "--headless", "--script", "res://tests/match_stand_tests.gd"),
        timeout,
        ("KADOCALCIO_MATCH_STAND_TESTS:",),
    )


# {
#   責務: [run_match_visual_checks: 審判・胸の模様・レア観客の画像・スタンドの部品数、描画が試合の状態を変えないことを実Godotで検査する]
#   処理: [1: 実エンジンでmatch_visual_tests.gdを実行する; 2: 完了の印と失敗の有無で判定する]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、失敗やエンジン失敗は非0]
# }
def run_match_visual_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(
        engine_command(engine, project, "--headless", "--script", "res://tests/match_visual_tests.gd"),
        timeout,
        ("KADOCALCIO_MATCH_VISUAL_TESTS:",),
    )


# {
#   責務: [run_keeper_contact_checks: GKの足元への飛び込みとボール接触の解決の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonのキーパー接触を多数の条件で動かしfixtureを生成; 2: 実エンジンでkeeper_contact_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_keeper_contact_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_keeper_contact_fixture import write_keeper_contact_fixture

    fixture, _ = write_keeper_contact_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/keeper_contact_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_KEEPER_CONTACT_TESTS:",))


# {
#   責務: [run_keeper_save_checks: 飛来球へのGKの反応と読み位置の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonのprepare_keeper_readとkeeper_saveを多数の条件で動かしfixtureを生成; 2: 実エンジンでkeeper_save_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_keeper_save_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_keeper_save_fixture import write_keeper_save_fixture

    fixture, _ = write_keeper_save_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/keeper_save_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_KEEPER_SAVE_TESTS:",))


# {
#   責務: [run_corner_phase_checks: コーナー局面の生成・反撃先・残り秒の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonのarrange_corner_playersなどを多数の条件で動かしfixtureを生成; 2: 実エンジンでcorner_phase_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_corner_phase_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_corner_phase_fixture import write_corner_phase_fixture

    fixture, _ = write_corner_phase_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/corner_phase_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_CORNER_PHASE_TESTS:",))


# {
#   責務: [run_set_piece_checks: セットプレーの配置・移動・開始と交代待ちの適用の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonのstart_set_pieceなどを多数の条件で動かしfixtureを生成; 2: 実エンジンでset_piece_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_set_piece_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_set_piece_fixture import write_set_piece_fixture

    fixture, _ = write_set_piece_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/set_piece_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_SET_PIECE_TESTS:",))


# {
#   責務: [run_set_piece_kick_checks: セットプレーのキック実行（update_set_piece）の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonのupdate_set_pieceを多数の条件で動かしfixtureを生成; 2: 実エンジンでset_piece_kick_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_set_piece_kick_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_set_piece_kick_fixture import write_set_piece_kick_fixture

    fixture, _ = write_set_piece_kick_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/set_piece_kick_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_SET_PIECE_KICK_TESTS:",))


# {
#   責務: [run_throw_in_checks: スローインの開始と実行（start_throw_in・update_throw_in）の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonのstart_throw_inとupdate_throw_inを多数の条件で動かしfixtureを生成; 2: 実エンジンでthrow_in_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_throw_in_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_throw_in_fixture import write_throw_in_fixture

    fixture, _ = write_throw_in_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/throw_in_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_THROW_IN_TESTS:",))


# {
#   責務: [run_boundary_restart_checks: 境界からの再開（場外→再開の開始と再開準備中の毎刻みの更新）の参照値を生成し、実Godotの核の演算と照合する]
#   処理: [1: Pythonのupdate_loose_ballとupdate_stepを多数の条件で動かしfixtureを生成; 2: 実エンジンでboundary_restart_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_boundary_restart_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_boundary_restart_fixture import write_boundary_restart_fixture

    fixture, _ = write_boundary_restart_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/boundary_restart_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_BOUNDARY_RESTART_TESTS:",))


# {
#   責務: [run_aerial_checks: 空中ジャンプの判断とヘディングの打ち出しの参照値を生成し、実Godotの演算と照合する]
#   処理: [1: Pythonのconsider_aerial_jumpsとheader_ballを多数の条件で動かしfixtureを生成; 2: 実エンジンでaerial_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_aerial_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_aerial_fixture import write_aerial_fixture

    fixture, _ = write_aerial_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/aerial_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_AERIAL_TESTS:",))


# {
#   責務: [run_ball_contact_checks: ルーズボールの接触解決の参照値を生成し、実Godotの演算と照合する]
#   処理: [1: Pythonのupdate_loose_ballの接触ループを多数の条件で動かしfixtureを生成; 2: 実エンジンでball_contact_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_ball_contact_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_ball_contact_fixture import write_ball_contact_fixture

    fixture, _ = write_ball_contact_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/ball_contact_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_BALL_CONTACT_TESTS:",))


# {
#   責務: [run_loose_ball_checks: ルーズボール更新全体（update_loose_ball）の参照値を生成し、実Godotの演算と照合する]
#   処理: [1: Pythonのupdate_loose_ballを飛行・場外・得点・セーブ・接触の多数の条件で動かしfixtureを生成; 2: 実エンジンでloose_ball_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_loose_ball_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_loose_ball_fixture import write_loose_ball_fixture

    fixture, _ = write_loose_ball_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/loose_ball_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_LOOSE_BALL_TESTS:",))


# {
#   責務: [run_goal_checks: 得点（GOAL境界の解決とhandle_goal）の参照値を生成し、実Godotの演算と照合する]
#   処理: [1: Pythonのhandle_goalを得点側・最後の接触・得点者の履歴・交代待ちの多数の条件で動かしfixtureを生成; 2: 実エンジンでgoal_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_goal_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_goal_fixture import write_goal_fixture

    fixture, _ = write_goal_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/goal_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_GOAL_TESTS:",))


# {
#   責務: [run_foul_checks: 反則の宣告とレフェリーの進行の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonのcall_foulとupdate_refereeを多数の条件で動かしfixtureを生成; 2: 実エンジンでfoul_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_foul_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_foul_fixture import write_foul_fixture

    fixture, _ = write_foul_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/foul_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_FOUL_TESTS:",))


# {
#   責務: [run_positioning_checks: 陣形の基準位置（shape_position）の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonのshape_positionなどを多数の条件で動かしfixtureを生成; 2: 実エンジンでpositioning_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_positioning_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_positioning_fixture import write_positioning_fixture

    fixture, _ = write_positioning_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/positioning_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_POSITIONING_TESTS:",))


# {
#   責務: [run_release_checks:パス・シュート・クリアの解放の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonの解放を多数の条件で動かしfixtureを生成; 2: 実エンジンでrelease_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_release_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_release_fixture import write_release_fixture

    fixture, _ = write_release_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/release_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_RELEASE_TESTS:",))


# {
#   責務: [run_pending_kick_checks: 予約キックの適用（パス・オフサイド・パント・シュート・クリア・取消し）の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonの実エンジンで予約キックを多数の条件で動かしfixtureを生成; 2: 実エンジンでpending_kick_apply_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_pending_kick_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_pending_kick_fixture import write_pending_kick_fixture

    fixture, _ = write_pending_kick_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/pending_kick_apply_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_PENDING_KICK_TESTS:",))


# {
#   責務: [run_tackle_checks: タックルとスライドのキックの参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonのタックルとスライドのキックを多数の条件で動かしfixtureを生成; 2: 実エンジンでtackle_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_tackle_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_tackle_fixture import write_tackle_fixture

    fixture, _ = write_tackle_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/tackle_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_TACKLE_TESTS:",))


# {
#   責務: [run_owner_decision_checks: 保持者の判断・キャリーのスキル選択・切り返しの参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonの保持者の判断を多数の条件で動かしfixtureを生成; 2: 実エンジンでowner_decision_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_owner_decision_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_owner_decision_fixture import write_owner_decision_fixture

    fixture, _ = write_owner_decision_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/owner_decision_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_OWNER_DECISION_TESTS:",))


# {
#   責務: [run_pass_decision_checks: パス経路評価・受け手選択・GK配球・知性式の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonの意思決定を多数の条件で動かしfixtureを生成; 2: 実エンジンでpass_decision_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_pass_decision_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_pass_decision_fixture import write_pass_decision_fixture

    fixture, _ = write_pass_decision_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/pass_decision_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_PASS_DECISION_TESTS:",))


# {
#   責務: [run_skill_checks: スキルの発動判定・クールダウン・タイマーの参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonのスキル処理を多数の条件で動かしfixtureを生成; 2: 実エンジンでskill_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_skill_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_skill_fixture import write_skill_fixture

    fixture, _ = write_skill_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/skill_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_SKILL_TESTS:",))


# {
#   責務: [run_movement_checks: 移動系（保持の停滞・動的状態・縦移動・選手の移動と攻守のオフボール判断）の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonの実エンジンで移動系を多数の条件で動かしfixtureを生成; 2: 実エンジンでmovement_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_movement_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_movement_fixture import write_movement_fixture

    fixture, _ = write_movement_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/movement_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_MOVEMENT_TESTS:",))


# {
#   責務: [run_intelligence_checks: 知性による判断差と密集抑制の指標の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonの判断式と実エンジンの配置指標でfixtureを生成; 2: 実エンジンでintelligence_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_intelligence_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_intelligence_fixture import write_intelligence_fixture

    fixture, _ = write_intelligence_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/intelligence_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_INTELLIGENCE_TESTS:",))


# {
#   責務: [run_tick_schedule_checks: 毎刻みの配線の呼出し順と未配線の拒否を実Godotで検査する]
#   処理: [1: 参照fixtureなしで match_tick_schedule_tests.gd を実行（順序と拒否の検査で、試合全体のPython照合ではない）]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_tick_schedule_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/match_tick_schedule_tests.gd",
    ), timeout, ("KADOCALCIO_MATCH_TICK_SCHEDULE_TESTS:",))


# 通し試合の検査は実測約300秒（2026-12-23、単独実行）かかる。遅い環境でも収まるよう、既定の--timeout(60秒)より長い下限を設ける。
FULL_RUN_MIN_TIMEOUT = 600.0


# {
#   責務: [run_full_run_checks: 既定の刻み表を登録した試合を、キックオフからFULLTIMEまで通しで進められるかを実Godotで検査する]
#   処理: [1: 参照fixtureなしで match_full_run_tests.gd を実行（拒否・終了・決定性の検査で、試合全体のPython照合ではない）; 2: 上限秒は max(timeout, FULL_RUN_MIN_TIMEOUT) とし、通し試合の実測約300秒（2026-12-23、単独実行）が時間切れにならないようにする]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒（下限600秒未満なら600秒に引き上げる）]
#   戻り値: [int: 一致0、拒否・終了条件の不成立やエンジン失敗は非0]
# }
def run_full_run_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/match_full_run_tests.gd",
    ), max(timeout, FULL_RUN_MIN_TIMEOUT), ("KADOCALCIO_MATCH_FULL_RUN_TESTS:",))


# 描画なしのリーグ1試合（通し1回を含む）の検査。実測の最長は約140秒。
# 外側の上限（--timeout 250 × 4 = 1000秒）より先に切れないと、止まった検査の途中の出力が失われるため、下限は600秒にする。
LEAGUE_MATCH_MIN_TIMEOUT = 600.0


# {
#   責務: [run_league_match_simulator_checks: リーグ試合の描画なし計算（種・記録・消化済み・欠落・刻み上限・会場・通し1試合）をPython参照の種のfixtureで検査する]
#   処理: [1: 種の期待値fixtureを書き出す; 2: Godotの検査を--oracle付きで実行する; 3: 終了コードを返す]
#   引数: [engine: Godot実行ファイル; project: Godotプロジェクト; timeout: 制限時間（秒）]
#   戻り値: [int: 検査の終了コード（成功は0）]
# }
def run_league_match_simulator_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_league_match_fixture import write_fixture

    oracle = write_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/league_match_simulator_tests.gd",
        "--", "--oracle", str(oracle),
    ), max(timeout, LEAGUE_MATCH_MIN_TIMEOUT), ("KADOCALCIO_LEAGUE_MATCH_SIMULATOR_TESTS:",))


# {
#   責務: [run_league_parallel_checks: 裏試合の並列数・CPU割合・計算モード・他会場速報の規則をPython参照値と照合し、並列と逐次の試合結果の一致と中止・失敗の隔離を実Godotで検査する]
#   処理: [1: Python参照値のfixtureを書き出す; 2: league_parallel_tests.gdを--oracle付きで実行する（刻み上限は検査用に短くしてあります。存在しない実行ファイルを起動する試験の既知のエラー行だけを許す）; 3: 終了コードを返す]
#   引数: [engine: Godot実行ファイル; project: Godotプロジェクト; timeout: 制限時間（秒）]
#   戻り値: [int: 検査の終了コード（成功は0）]
# }
def run_league_parallel_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_league_parallel_fixture import write_fixture

    oracle = write_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/league_parallel_tests.gd",
        "--", "--oracle", str(oracle),
    ), max(timeout, LEAGUE_MATCH_MIN_TIMEOUT), ("KADOCALCIO_LEAGUE_PARALLEL_TESTS:",), allowed_errors=EXPECTED_MISSING_CHILD)


# {
#   責務: [run_league_worker_process_checks: 計算用プロセスの通信・親の死亡・中止・異常終了からの回復・起動失敗の戻し・1/2/3プロセスの一致を実Godotで検査する]
#   処理: [1: league_worker_process_tests.gdを実行する（刻み上限は検査用に短くしてあります。起動失敗の試験の既知のエラー行だけを許す）; 2: 終了コードを返す]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 検査全体の上限秒]
#   戻り値: [int: 全検査成功0、失敗時は非0終了コード]
# }
def run_league_worker_process_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/league_worker_process_tests.gd",
    ), max(timeout, LEAGUE_MATCH_MIN_TIMEOUT), ("KADOCALCIO_LEAGUE_WORKER_PROCESS_TESTS:",), allowed_errors=EXPECTED_MISSING_CHILD)


# {
#   責務: [run_league_start_checks: リーグ戦を開始する画面の一覧・新規・再開・削除・戻るを、一時フォルダだけを使って実Godotで検査する]
#   処理: [1: ログ領域の下に一時フォルダを作る; 2: 一時フォルダをデータ基準にしてleague_start_screen_tests.gdを実行する]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 全検査成功0、失敗時は非0終了コード]
# }
def run_league_start_checks(engine: Path, project: Path, timeout: float) -> int:
    output_root = USER_LOG_DIR / "godot"
    output_root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="league-start-", dir=output_root) as temporary:
        return run_checked(engine_command(
            engine, project, "--headless", "--script", "res://tests/league_start_screen_tests.gd",
            "--", "--data-root", temporary,
        ), timeout, ("KADOCALCIO_LEAGUE_START_SCREEN_TESTS:",))


# {
#   責務: [run_league_editor_screen_checks: リーグ編集の状態と画面の検査を、一時フォルダだけを使って実Godotで順に実行する]
#   処理: [1: ログ領域の下に一時フォルダを作る; 2: 状態、画面の順に--data-rootを渡して実行する; 3: 最初の失敗の終了コードを返す]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 全検査成功0、失敗時は非0終了コード]
# }
def run_league_editor_screen_checks(engine: Path, project: Path, timeout: float) -> int:
    output_root = USER_LOG_DIR / "godot"
    output_root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="league-editor-", dir=output_root) as temporary:
        for script, marker in (
            ("league_editor_session_tests.gd", "KADOCALCIO_LEAGUE_EDITOR_SESSION_TESTS:"),
            ("league_editor_screen_tests.gd", "KADOCALCIO_LEAGUE_EDITOR_SCREEN_TESTS:"),
        ):
            status = run_checked(engine_command(
                engine, project, "--headless", "--script", f"res://tests/{script}", "--", "--data-root", temporary,
            ), timeout, (marker,))
            if status:
                return status
    return 0


# {
#   責務: [run_league_progress_checks: リーグを進める画面の進行・中止・失敗・切替・年度またぎ・保存失敗・後始末を、一時フォルダだけを使って実Godotで検査する]
#   処理: [1: ログ領域の下に一時フォルダを作る; 2: 一時フォルダをデータ基準にしてleague_progress_screen_tests.gdを実行する]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 全検査成功0、失敗時は非0終了コード]
# }
def run_league_progress_checks(engine: Path, project: Path, timeout: float) -> int:
    output_root = USER_LOG_DIR / "godot"
    output_root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="league-progress-", dir=output_root) as temporary:
        return run_checked(engine_command(
            engine, project, "--headless", "--script", "res://tests/league_progress_screen_tests.gd",
            "--", "--data-root", temporary,
        ), timeout, ("KADOCALCIO_LEAGUE_PROGRESS_SCREEN_TESTS:",))


# {
#   責務: [run_league_auto_checks: リーグのオート進行の規則（Python照合）と進行・停止・失敗・観戦を、一時フォルダだけを使って実Godotで検査する]
#   処理: [1: Pythonの実コードで参照値を作る; 2: 一時フォルダをデータ基準にしてleague_auto_tests.gdを実行する（観戦の待ちを含むため上限は250秒以上）; 3: 実行の後で原本の指紋を照合する]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 全検査成功0、失敗時は非0終了コード]
# }
def run_league_auto_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_league_auto_fixture import write_fixture
    from scripts.tools.godot_team_oracle import assert_sources_unchanged

    oracle, fingerprints = write_fixture()
    output_root = USER_LOG_DIR / "godot"
    output_root.mkdir(parents=True, exist_ok=True)
    try:
        with tempfile.TemporaryDirectory(prefix="league-auto-", dir=output_root) as temporary:
            return run_checked(engine_command(
                engine, project, "--headless", "--script", "res://tests/league_auto_tests.gd",
                "--", "--data-root", temporary, "--oracle", str(oracle),
            ), max(timeout, 250.0), ("KADOCALCIO_LEAGUE_AUTO_TESTS:",))
    finally:
        assert_sources_unchanged(fingerprints)


# {
#   責務: [run_venue_role_checks: 会場役割（HOME・AWAY・NEUTRAL）のチーム・全選手への写しと交代の引継ぎを実Godotで検査する]
#   処理: [1: 参照fixtureなしで venue_role_tests.gd を実行（Pythonの会場分岐と交代規則の照合で、試合全体のPython照合ではない）]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_venue_role_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/venue_role_tests.gd",
    ), timeout, ("KADOCALCIO_VENUE_ROLE_TESTS:",))


# {
#   責務: [run_distribution_root_checks: 配布版の同梱データと利用者データの場所の決め方を、引数と一時領域だけで実Godotに検査する]
#   処理: [1: distribution_roots_tests.gd を実行する（EXEや既定の保存先には触れない）]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 全検査成功0、失敗時は非0終了コード]
# }
def run_distribution_root_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/distribution_roots_tests.gd",
    ), timeout, ("KADOCALCIO_DISTRIBUTION_ROOT_TESTS:",))


# {
#   責務: [run_legacy_adoption_checks: 旧版の単独セーブを、リーグ開始で自動セーブへ引き継ぐ条件と結果を、一時領域だけで実Godotに検査する]
#   処理: [1: league_legacy_adoption_tests.gd を実行する（既定の保存先には触れない）]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 全検査成功0、失敗時は非0終了コード]
# }
def run_legacy_adoption_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/league_legacy_adoption_tests.gd",
    ), timeout, ("KADOCALCIO_LEGACY_ADOPTION_TESTS:",))


# {
#   責務: [run_manager_ai_checks: 監督AI（見直し間隔・戦術の目標と選択・交代の評価・待ちの書込み）の参照値を生成し実Godotの演算と照合する]
#   処理: [1: Pythonの実エンジンで監督AIを多数の条件で動かしfixtureを生成; 2: 実エンジンでmanager_ai_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_manager_ai_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_manager_fixture import write_manager_fixture

    fixture, _ = write_manager_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/manager_ai_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_MANAGER_AI_TESTS:",))


# {
#   責務: [run_prediction_checks: 勝敗予想（期待得点・勝ち分け・百分率・境界ケース）と支配率の丸めの参照値を生成し、実Godotの演算と照合する]
#   処理: [1: Pythonの実エンジンで予想の境界ケースと丸めの参照値を作る; 2: 実エンジンでmatch_prediction_tests.gdを実行]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 一致0、不一致やエンジン失敗は非0]
# }
def run_prediction_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_prediction_fixture import write_prediction_fixture

    fixture, _ = write_prediction_fixture()
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/match_prediction_tests.gd", "--", "--fixture", str(fixture),
    ), timeout, ("KADOCALCIO_PREDICTION_TESTS:",))


# 一つの検査の待ち時間の上限は --timeout の何倍か（複数のGodot実行を含む検査があるため）。
CHECK_WALL_FACTOR = 4
# 時間切れ・起動失敗の終了コードです（Godotの失敗と同じ2）。
CHILD_FAILURE_STATUS = 2
# 同じ時間を測る・同じ保存先（user:// や user_data/）へ書く検査は、他と同時に動かさずに最後に一つずつ動かします。
SERIAL_CHECK_NAMES = frozenset({
    "run_team_checks",
    "run_full_run_checks",
    "run_team_tuner_checks",
    "run_team_tuner_screen_checks",
    "run_league_match_simulator_checks",
    "run_league_start_checks",
    "run_campaign_factory_checks",
    "run_campaign_renewal_checks",
    "run_new_campaign_screen_checks",
    "run_league_progress_checks",
    "run_league_auto_checks",
    "run_league_parallel_checks",
    "run_league_worker_process_checks",
    "run_legacy_adoption_checks",
    "run_distribution_root_checks",
    "run_match_release_checks",
})


# 重い検査の目安の秒数です（ubuntu の実測。--shard で台に分けるときの重さに使います）。表に無い検査は DEFAULT_CHECK_SECONDS とします。
CHECK_SECONDS = {
    "run_campaign_factory_checks": 60,
    "run_league_parallel_checks": 147,
    "run_match_action_checks": 134,
    "run_league_evaluator_checks": 119,
    "run_owner_decision_checks": 97,
    "run_team_cohesion_checks": 88,
    "run_league_worker_process_checks": 86,
    "run_campaign_flow_checks": 82,
    "run_match_operation_checks": 82,
    "run_team_tuner_checks": 74,
    "run_full_run_checks": 54,
    "run_tackle_checks": 50,
    "run_league_auto_checks": 49,
    "run_team_checks": 49,
    "run_league_progress_checks": 49,
    "run_ball_contact_checks": 48,
    "run_campaign_match_checks": 47,
    "run_match_replay_full_checks": 30,
    "run_manager_handover_match_checks": 60,
    "run_manager_handover_checks": 20,
    "run_match_tactics_checks": 50,
    "run_match_tactics_match_checks": 100,
    "run_match_replay_checks": 12,
    "run_match_record_equal_checks": 20,
    "run_loose_ball_checks": 42,
    "run_skill_checks": 39,
    "run_team_tuner_screen_checks": 38,
    "run_movement_checks": 36,
    "run_league_match_simulator_checks": 30,
    "run_match_view_checks": 28,
    "run_match_repro_checks": 28,
}
# 表に無い検査の目安の秒数です。
DEFAULT_CHECK_SECONDS = 10


@dataclass(frozen=True)
class CheckRun:
    """一つの検査の結果です。"""

    name: str
    status: int
    seconds: float
    output: str


# {
#   責務: [child_command: 一つの検査を別のPythonプロセスで動かす引数を作ります]
#   処理: [1: 同じ道具を --one 付きで呼ぶ引数を並べる]
#   引数: [name: 検査の関数名; engine: 固定版実行ファイル; project: プロジェクト; timeout: 一回のGodot実行の上限秒]
#   戻り値: [list[str]: 子プロセスへ渡す引数]
# }
def child_command(name: str, engine: Path, project: Path, timeout: float) -> list[str]:
    return [sys.executable, "-m", "scripts.tools.godot_runner", "--engine", str(engine), "--timeout", str(timeout), "--one", name]


# {
#   責務: [_kill_tree: 子プロセスと、その下で動くGodotをまとめて止めます]
#   処理: [1: Windowsは taskkill /T で木ごと止める; 2: それ以外はプロセスグループへSIGKILLを送る（既に終わっていれば何もしない）]
#   引数: [process: 止める子プロセス; windows: Windowsの手順を使うか（既定は実行環境）]
#   戻り値: [None: 子プロセスを止めます]
#   副作用: [プロセスを終了させます]
# }
def _kill_tree(process: subprocess.Popen, windows: bool = os.name == "nt") -> None:
    if windows:
        subprocess.run(["taskkill", "/F", "/T", "/PID", str(process.pid)], capture_output=True, check=False)
        return
    try:
        os.killpg(process.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass


# {
#   責務: [run_check_process: 一つの検査を別プロセスで動かし、時間と出力を集めます]
#   処理: [1: 新しいプロセスグループで起動する; 2: 待ち時間の上限まで待つ; 3: 上限を超えたら木ごと止めて失敗にする; 4: 結果を返す]
#   引数: [name: 検査の関数名; engine: 固定版実行ファイル; project: プロジェクト; timeout: 一回のGodot実行の上限秒; wall_limit: 一検査の待ち時間の上限秒]
#   戻り値: [CheckRun: 終了コード・所要秒・出力（時間切れは2）]
#   副作用: [子プロセスとGodotを起動し、時間切れでは止めて回収します]
# }
def run_check_process(name: str, engine: Path, project: Path, timeout: float, wall_limit: float) -> CheckRun:
    env = {**os.environ, "PYTHONIOENCODING": "utf-8"}
    options = {"start_new_session": True} if os.name != "nt" else {"creationflags": subprocess.CREATE_NEW_PROCESS_GROUP}
    started = time.monotonic()
    process = subprocess.Popen(
        child_command(name, engine, project, timeout), cwd=str(PROJECT_ROOT), env=env,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace", **options,
    )
    try:
        output, _ = process.communicate(timeout=wall_limit)
        status = process.returncode
    except subprocess.TimeoutExpired:
        _kill_tree(process)
        output, _ = process.communicate()
        status = CHILD_FAILURE_STATUS
        output += f"\nFAIL: 時間切れ（{wall_limit:g}秒）\n"
    return CheckRun(name, status, time.monotonic() - started, output)


# {
#   責務: [_print_run: 終わった一つの検査の結果を、まとめて表示します]
#   処理: [1: 見出し（結果と所要秒）を出す; 2: 出力をそのまま出す]
#   引数: [run: 表示する結果]
#   戻り値: [None: 標準出力へ書きます]
# }
def _print_run(run: CheckRun) -> None:
    label = "OK" if run.status == 0 else f"FAIL（終了コード {run.status}）"
    _print_safely(f"== {run.name}: {label} {run.seconds:.1f}秒")
    _print_safely(run.output, end="" if run.output.endswith("\n") else "\n")


# {
#   責務: [run_checks_parallel: 検査を最大 jobs 個まで同時に動かし、失敗を全て並べて終了コードを返します]
#   処理: [1: 直列の組以外を jobs 個の並列で動かす; 2: 終わった検査ごとに表示する; 3: 直列の組を一つずつ動かす（失敗があっても全て動かす）; 4: 遅い順の一覧と失敗した検査の名前を出す; 5: 一覧の順で最初の失敗の終了コードを返す]
#   引数: [checks: 依存順の検査関数の組; engine: 固定版実行ファイル; project: プロジェクト; timeout: 一回のGodot実行の上限秒; jobs: 同時に動かす数; runner_fn: 一検査を動かす関数（試験で差し替える）]
#   戻り値: [int: 全て成功なら0、最初の失敗の終了コード]
#   副作用: [子プロセスを起動し、標準出力へ結果を書きます]
# }
def run_checks_parallel(
    checks: Sequence[Callable[..., int]], engine: Path, project: Path, timeout: float, jobs: int,
    runner_fn: Callable[..., CheckRun] = run_check_process,
) -> int:
    names = [check.__name__ for check in checks]
    wall_limit = timeout * CHECK_WALL_FACTOR
    runs: list[CheckRun] = []

    def attempt(name: str) -> CheckRun:
        return runner_fn(name, engine, project, timeout, wall_limit)

    def collect(run: CheckRun) -> None:
        runs.append(run)
        _print_run(run)

    started = time.monotonic()
    parallel = [name for name in names if name not in SERIAL_CHECK_NAMES]
    serial = [name for name in names if name in SERIAL_CHECK_NAMES]
    with ThreadPoolExecutor(max_workers=jobs) as pool:
        for future in as_completed([pool.submit(attempt, name) for name in parallel]):
            collect(future.result())
    for name in serial:
        collect(attempt(name))
    _print_safely(f"合計 {time.monotonic() - started:.1f}秒（同時 {jobs}）")
    _print_safely("所要時間（遅い順）:")
    for run in sorted(runs, key=lambda item: item.seconds, reverse=True):
        _print_safely(f"  {run.seconds:8.1f}秒 {run.name}")
    failed = [run for run in runs if run.status]
    if not failed:
        return 0
    _print_safely("失敗した検査: " + ", ".join(run.name for run in sorted(failed, key=lambda run: names.index(run.name))))
    return min(failed, key=lambda run: names.index(run.name)).status


# {
#   責務: [run_one_check: 名前で一つの検査だけを実行します（並列の子プロセス用）]
#   処理: [1: 検査の一覧から同じ名前の関数を探す; 2: 見つかれば実行して終了コードを返す; 3: 無ければ例外にする]
#   引数: [name: 検査の関数名; engine: 固定版実行ファイル; project: プロジェクト; timeout: 一回のGodot実行の上限秒]
#   戻り値: [int: 検査の終了コード]
#   エラー: [ValueError: 一覧に無い名前の時]
# }
def run_one_check(name: str, engine: Path, project: Path, timeout: float) -> int:
    for check in check_order():
        if check.__name__ == name:
            return check(engine, project, timeout)
    raise ValueError(f"検査が見つかりません: {name}")


# {
#   責務: [run_ai_evaluator_checks: AI評価CLIの判定をPython参照fixtureと照合し、続けてCLIを実プロセスで起動して終了コードと保存を確かめます]
#   処理: [1: fixtureを隔離フォルダへ書く; 2: run_ai_evaluator_checks.gd を実行する; 3: CLIの起動の照合を行う]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は失敗した検査の終了コード（CLIの不一致は1）]
#   副作用: [fixtureフォルダへ参照結果を書き、一時フォルダへCLIの出力を書きます]
# }
def run_ai_evaluator_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_ai_evaluator_fixture import write_fixture as write_ai_fixture
    from scripts.tools.godot_evaluator_cli_checks import run_ai_evaluator_cli_checks

    oracle = write_ai_fixture()
    code = run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/run_ai_evaluator_checks.gd",
        "--", "--oracle", str(oracle),
    ), timeout, ("KADOCALCIO_AI_EVALUATOR_TESTS:",))
    if code != 0:
        return code
    return run_ai_evaluator_cli_checks(engine, project, timeout)


# {
#   責務: [run_league_evaluator_checks: リーグ評価CLIの集計・CSV・小数表記・入力検査と、通し・再開・本数による一致・未完走の記録をPython参照fixtureと照合し、続けてCLIを実プロセスで起動します]
#   処理: [1: fixtureを隔離フォルダへ書く; 2: run_league_evaluator_checks.gd を実行する; 3: CLIの起動の照合を行う]
#   引数: [engine: 固定版の実行ファイル; project: Godotプロジェクト; timeout: 一起動の上限秒]
#   戻り値: [int: 終了コード（0なら成功）]
#   副作用: [fixtureを隔離フォルダへ書き、検査用の出力をuser://の下へ書きます（利用者のリーグの保存は読み書きしません）]
# }
def run_league_evaluator_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_league_evaluator_fixture import write_fixture as write_league_fixture
    from scripts.tools.godot_evaluator_cli_checks import run_league_evaluator_cli_checks

    oracle = write_league_fixture()
    code = run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/run_league_evaluator_checks.gd",
        "--", "--oracle", str(oracle),
    ), timeout, ("KADOCALCIO_LEAGUE_EVALUATOR_TESTS:",))
    if code != 0:
        return code
    return run_league_evaluator_cli_checks(engine, project, timeout)


# {
#   責務: [run_league_stress_checks: 90試合の負荷試験の集計・対戦表の並び・終了コード・引数の解釈をPython参照fixtureと照合し、続けてCLIを実プロセスで起動します]
#   処理: [1: fixtureを隔離フォルダへ書く; 2: run_league_stress_checks.gd を実行する; 3: CLIの起動の照合を行う（dry-run・数字でない引数・既存の出力・2試合の実行）]
#   引数: [engine: 固定版の実行ファイル; project: Godotプロジェクト; timeout: 一起動の上限秒]
#   戻り値: [int: 終了コード（0なら成功）]
#   副作用: [fixtureを隔離フォルダへ書き、一時フォルダへCLIの出力を書きます。CLIの検査では2試合の画面つき実行（--headless）を一度行い、保存先は指定しません]
# }
def run_league_stress_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_evaluator_cli_checks import run_league_stress_cli_checks
    from scripts.tools.godot_league_stress_fixture import write_fixture as write_stress_fixture

    oracle = write_stress_fixture()
    code = run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/run_league_stress_checks.gd",
        "--", "--oracle", str(oracle),
    ), timeout, ("KADOCALCIO_LEAGUE_STRESS_TESTS:",))
    if code != 0:
        return code
    return run_league_stress_cli_checks(engine, project, timeout)


# {
#   責務: [run_campaign_week_checks: キャンペーンの週進行（公式戦・特訓の記録、advance_weekの拒否と固定順、乱数の流れ、保存と読込、未来の版と不正なIDの拒否、繰り越し、新規作成）を、実Godotのheadlessで12件の試験として検査する]
#   処理: [1: 参照fixtureを使わずに test_campaign_week.gd を実行する（保存の試験は一時フォルダだけを使う）; 2: 完了の印 KADOCALCIO_CAMPAIGN_WEEK_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
#   副作用: [保存の試験はOSの一時フォルダに作り、終わりに消します]
# }
def run_campaign_week_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_campaign_week.gd",
    ), timeout, ("KADOCALCIO_CAMPAIGN_WEEK_TESTS:",))


# {
#   責務: [run_campaign_factory_checks: 新規クラブの作成（入力の検査・同じ種で同じ選手・種の違い・原子的な保存・既存の非上書き・配布チームの不変・最初の週から公式戦の反映までの通し・弱さと予算の数値）を実Godotで検査する]
#   処理: [1: test_campaign_factory.gd を headless で実行する（保存先は利用者データの一時フォルダ）; 2: 完了の印 KADOCALCIO_CAMPAIGN_FACTORY_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_campaign_factory_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_campaign_factory.gd",
    ), timeout, ("KADOCALCIO_CAMPAIGN_FACTORY_TESTS:",))


# {
#   責務: [run_campaign_renewal_checks: 新しいクラブの3季の更改の比較（全件・優先順・無更改）・予算0での増額の拒否・GKの補い・次の季の短い試合を実Godotで検査する]
#   処理: [1: test_campaign_renewal.gd を headless で実行する（保存先は利用者データの一時フォルダ）; 2: 完了の印 KADOCALCIO_CAMPAIGN_RENEWAL_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_campaign_renewal_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_campaign_renewal.gd",
    ), timeout, ("KADOCALCIO_CAMPAIGN_RENEWAL_TESTS:",))


# {
#   責務: [run_new_campaign_screen_checks: 新規クラブの画面の入力検査（空欄・長さ・制御文字・色の形）・確認・Enterの送信・作成・Escで戻る を実Godotで検査する]
#   処理: [1: new_campaign_screen_tests.gd を headless で実行する（保存先は一時フォルダ）; 2: 完了の印 KADOCALCIO_NEW_CAMPAIGN_SCREEN_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_new_campaign_screen_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/new_campaign_screen_tests.gd",
    ), timeout, ("KADOCALCIO_NEW_CAMPAIGN_SCREEN_TESTS:",))


# {
#   責務: [run_match_task_reward_checks: 試合の課題報酬（イベントからの候補、決定論、強敵補正の統計、自クラブ限定、練習試合の係数、在庫と由来の保存）を、実Godotのheadlessで9件の試験として検査する]
#   処理: [1: 参照fixtureを使わずに test_match_task_rewards.gd を実行する（配布版の課題カタログを読む）; 2: 完了の印 KADOCALCIO_MATCH_TASK_REWARD_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_match_task_reward_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_match_task_rewards.gd",
    ), timeout, ("KADOCALCIO_MATCH_TASK_REWARD_TESTS:",))


# {
#   責務: [run_match_action_checks: 実際の1試合の構造化された出来事の記録（種類・得点との一致・同じ種での一致・記録の有無による結果の不変・課題への接続）を、実Godotのheadlessで検査する]
#   処理: [1: 参照fixtureを使わずに match_action_tests.gd を実行する（1試合を記録あり・記録なしで計算するため数分かかる）; 2: 完了の印 KADOCALCIO_MATCH_ACTION_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_match_action_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/match_action_tests.gd",
    ), timeout, ("KADOCALCIO_MATCH_ACTION_TESTS:",))


# {
#   責務: [run_campaign_match_checks: リーグの公式戦の消化・試合の記録・課題の報酬・週の進行の順番（未消化の拒否、二重反映の拒否、保存と読込の後の拒否、次の試合が前と違うこと）を、実Godotのheadlessで検査する]
#   処理: [1: 参照fixtureを使わずに test_campaign_match.gd を実行する（1試合を記録ありで計算する）; 2: 完了の印 KADOCALCIO_CAMPAIGN_MATCH_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_campaign_match_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_campaign_match.gd",
    ), timeout, ("KADOCALCIO_CAMPAIGN_MATCH_TESTS:",))


# {
#   責務: [run_match_replay_checks: 試合の記録と再生の模型（出来事の形・版と読み直し・壊れた記録の説明・文だけの出来事・再生器の順番と速さ・結果の要約）を検査します]
#   処理: [1: 参照fixtureを使わずに test_match_replay.gd を実行する（小さな記録を作る、1試合は計算しない）; 2: 完了の印 KADOCALCIO_MATCH_REPLAY_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_match_replay_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_match_replay.gd",
    ), timeout, ("KADOCALCIO_MATCH_REPLAY_TESTS:",))


# {
#   責務: [run_match_record_equal_checks: 出来事の記録を付けても試合の状態（指紋）が記録なしと1刻みも変わらないことを、短い試合で確かめます]
#   処理: [1: test_match_record_equal.gd を実行する; 2: 完了の印 KADOCALCIO_MATCH_RECORD_EQUAL_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_match_record_equal_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_match_record_equal.gd",
    ), timeout, ("KADOCALCIO_MATCH_RECORD_EQUAL_TESTS:",))


# {
#   責務: [run_match_replay_full_checks: 監督観戦の1試合（90分・記録あり）を計算し、記録の中身・時計・結果の一致・再生で状態が変わらないことを検査します]
#   処理: [1: 参照fixtureを使わずに test_match_replay_full.gd を実行する（1試合を記録ありで計算する）; 2: 完了の印 KADOCALCIO_MATCH_REPLAY_FULL_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_match_replay_full_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_match_replay_full.gd",
    ), timeout, ("KADOCALCIO_MATCH_REPLAY_FULL_TESTS:",))


# {
#   責務: [run_training_service_checks: 特訓の窓口（課題1〜3個・汎用と特別なレシピ・在庫と未特訓の検証・予告と確定の照合・原子的な更新・技と型の抽選・保存と読込後の制約・試合側の能力への反映）を検査します]
#   処理: [1: 参照fixtureを使わずに test_training_service.gd を実行する（配布版のチームと課題・レシピを読む）; 2: 完了の印 KADOCALCIO_TRAINING_SERVICE_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_training_service_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_training_service.gd",
    ), timeout, ("KADOCALCIO_TRAINING_SERVICE_TESTS:",))


# {
#   責務: [run_player_growth_checks: 選手の成長（伸びしろ・年齢・ピーク・衰え・週の自主練・特訓への倍率・保存と読み直し・段階の失敗の扱い）を検査します]
#   処理: [1: 参照fixtureを使わずに test_player_growth.gd を実行する（配布版の成長データとチームを読む）; 2: 完了の印 KADOCALCIO_PLAYER_GROWTH_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_player_growth_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_player_growth.gd",
    ), timeout, ("KADOCALCIO_PLAYER_GROWTH_TESTS:",))


# {
#   責務: [run_player_availability_checks: 選手の稼働（疲労・怪我・カードと出場停止・試合の記録からの反映・保存と古い保存・特訓の拒否）を検査します]
#   処理: [1: 参照fixtureを使わずに test_player_availability.gd を実行する（配布版の係数・課題・チームを読む）; 2: 完了の印 KADOCALCIO_PLAYER_AVAILABILITY_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_player_availability_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_player_availability.gd",
    ), timeout, ("KADOCALCIO_PLAYER_AVAILABILITY_TESTS:",))


# {
#   責務: [run_club_economy_checks: クラブの経営（支持率の変化・規模と予算の式・契約とオファーの確保・二重の反映と締めの拒否・保存と古い保存・公式戦からの反映・数シーズンの推移）を検査します]
#   処理: [1: 参照fixtureを使わずに test_club_economy.gd を実行する（配布版の係数を読む）; 2: 完了の印 KADOCALCIO_CLUB_ECONOMY_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_club_economy_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_club_economy.gd",
    ), timeout, ("KADOCALCIO_CLUB_ECONOMY_TESTS:",))


# {
#   責務: [run_transfer_market_checks: 移籍市場（候補・オファー・25人枠・予算の予約と確定・1年契約と契約更改・締めの契約の処理・保存と同じ種の結果）を検査します]
#   処理: [1: 配布版の係数を読んで test_transfer_market.gd を実行する; 2: 完了の印 KADOCALCIO_TRANSFER_MARKET_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_transfer_market_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_transfer_market.gd",
    ), timeout, ("KADOCALCIO_TRANSFER_MARKET_TESTS:",))


# {
#   責務: [run_team_cohesion_checks: 試合経験による連携・戦術の慣れ・判断の係数（入力の検査、保存の往復、週の低下、入力なしの試合の不変）を検査します]
#   処理: [1: 参照fixtureを使わずに test_team_cohesion.gd を実行する; 2: 完了の印 KADOCALCIO_TEAM_COHESION_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_team_cohesion_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_team_cohesion.gd",
    ), timeout, ("KADOCALCIO_TEAM_COHESION_TESTS:",))


# {
#   責務: [run_manager_handover_checks: 監督の交代（SUBSTITUTE）の決まり・予約の引き渡しの対応・AIの交代の切り替え・出場の記録を、開始直後の試合の核で検査します]
#   処理: [1: test_manager_handover.gd を実行する（刻みは進めない）; 2: 完了の印 KADOCALCIO_MANAGER_HANDOVER_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_manager_handover_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_manager_handover.gd",
    ), timeout, ("KADOCALCIO_MANAGER_HANDOVER_TESTS:",))


# {
#   責務: [run_manager_handover_match_checks: 監督の窓（試合前・ハーフタイム・中断）で予約を試合核へ適用し、その試合を記録から再生して観測が一致することを、1試合の途中まで検査します]
#   処理: [1: test_manager_handover_match.gd を実行する（一試合を途中まで計算する）; 2: 完了の印 KADOCALCIO_MANAGER_HANDOVER_MATCH_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_manager_handover_match_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_manager_handover_match.gd",
    ), timeout, ("KADOCALCIO_MANAGER_HANDOVER_MATCH_TESTS:",))


# {
#   責務: [run_match_tactics_checks: 監督の戦術の速い検査（名簿の照合・係数の向き・テンポと判断の間隔・プレスの疲労・保存と試合中の変更の分離・画面を使わない命令）を参照fixtureなしで検査します。試合を長く回す検査は run_match_tactics_match_checks]
#   処理: [1: 参照fixtureを使わずに test_match_tactics.gd を実行する; 2: 完了の印 KADOCALCIO_MATCH_TACTICS_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_match_tactics_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_match_tactics.gd",
    ), timeout, ("KADOCALCIO_MATCH_TACTICS_TESTS:",))


# {
#   責務: [run_match_tactics_match_checks: 監督の戦術のうち試合を長く回す検査（窓・版・陣形・記録の再生・続ける入力）を参照fixtureなしで検査します]
#   処理: [1: 参照fixtureを使わずに test_match_tactics_match.gd を実行する; 2: 完了の印 KADOCALCIO_MATCH_TACTICS_MATCH_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_match_tactics_match_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_match_tactics_match.gd",
    ), timeout, ("KADOCALCIO_MATCH_TACTICS_MATCH_TESTS:",))


# {
#   責務: [run_campaign_flow_checks: 新しいキャンペーンから登録・公式戦の記録・特訓・オファー・週の進行・保存・次の試合のチームデータまでの通しを検査します（同じ種で二回行い結果が同じことも確かめます）]
#   処理: [1: 配布版の係数を読んで test_campaign_flow.gd を実行する; 2: 完了の印 KADOCALCIO_CAMPAIGN_FLOW_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_campaign_flow_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_campaign_flow.gd",
    ), timeout, ("KADOCALCIO_CAMPAIGN_FLOW_TESTS:",))


# {
#   責務: [run_campaign_competition_checks: 大会の設定の読込・昇格と降格・入替戦・参加資格・二重所属・保存と読込・5季以上の連続進行（同じ種で同じ結果、途中の保存と読み直し）を検査します]
#   処理: [1: test_campaign_competitions.gd を実行する; 2: 完了の印 KADOCALCIO_CAMPAIGN_COMPETITION_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_campaign_competition_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_campaign_competitions.gd",
    ), timeout, ("KADOCALCIO_CAMPAIGN_COMPETITION_TESTS:",))


# {
#   責務: [run_practice_match_checks: 練習試合の係数の検証・候補の決定論・公式戦の週の拒否・実際のチームの1試合（45分）の反映・順位と支持率と公式記録と警告の不変・二重反映の拒否・保存と読込・季をまたぐ逓減・弱い相手と強敵の比較を、実Godotのheadlessで検査する]
#   処理: [1: 参照fixtureを使わずに test_practice_match.gd を実行する（実際の1試合を二回計算するため数分かかる）; 2: 完了の印 KADOCALCIO_PRACTICE_MATCH_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_practice_match_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_practice_match.gd",
    ), timeout, ("KADOCALCIO_PRACTICE_MATCH_TESTS:",))


# {
#   責務: [run_practice_balance_checks: 練習試合の12週の比較（実際の advance_week・公式戦のある週と無い週・五つの進み方・十種の種）を実Godotのheadlessで検査し、育成材料・疲労・怪我の表を出す]
#   処理: [1: 参照fixtureを使わずに test_practice_balance.gd を実行する（公式戦と練習試合を合わせて数百の試合を計算するため長い）; 2: 完了の印 KADOCALCIO_PRACTICE_BALANCE_TESTS: を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は非0]
# }
def run_practice_balance_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_practice_balance.gd",
        "--", "--seeds=3", "--samples=1", "--scenarios=strong",
    ), timeout, ("KADOCALCIO_PRACTICE_BALANCE_TESTS:",))


# {
#   責務: [run_match_repro_checks: 再現確認の入力検査・出来事の違い・画面なしと画面ありの一致をPython参照fixtureと実試合で照合し、続けてCLIを起動します]
#   処理: [1: fixtureを隔離フォルダへ書く; 2: run_match_repro_checks.gd を実行する; 3: 再現確認CLIの起動の照合を行う]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は失敗した検査の終了コード（CLIの不一致は1）]
#   副作用: [fixtureフォルダへ参照結果を書き、一時フォルダへ入力と報告を書きます]
# }
# {
#   責務: [run_fatigue_balance_checks: 疲労の係数の目標（張り付かない・休むと下がる・強敵の方が疲れる・特訓で行き詰まらない）を、実際の FatigueService で確かめます]
#   処理: [1: test_fatigue_balance.gd を実行する（試合の記録を使わず、60秒以内に終わる）; 2: 完了の印を確かめる]
#   引数: [engine: 固定版実行ファイル; project: Godotプロジェクト; timeout: 一検査の上限秒]
#   戻り値: [int: 成功0、失敗時は終了コードに準じた値]
#   副作用: [ファイルを書きません]
# }
def run_fatigue_balance_checks(engine: Path, project: Path, timeout: float) -> int:
    return run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/game/test_fatigue_balance.gd",
    ), timeout, ("KADOCALCIO_FATIGUE_BALANCE_TESTS:",))


def run_match_repro_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.godot_evaluator_cli_checks import run_match_repro_cli_checks
    from scripts.tools.godot_match_repro_fixture import write_fixture as write_repro_fixture

    oracle = write_repro_fixture()
    code = run_checked(engine_command(
        engine, project, "--headless", "--script", "res://tests/run_match_repro_checks.gd",
        "--", "--oracle", str(oracle),
    ), timeout, ("KADOCALCIO_MATCH_REPRO_TESTS:",))
    if code != 0:
        return code
    return run_match_repro_cli_checks(engine, project, timeout)


# {
#   責務: [check_order: 完全な検査の依存順の一覧を返します（呼び出し時に名前を解決するため、差し替えの試験も効きます）]
#   処理: [1: 依存順に並べた検査関数を一つの組にして返す]
#   引数: []
#   戻り値: [tuple: 検査関数の組（順番が依存順）]
# }
def check_order() -> tuple[Callable[..., int], ...]:
    return (run_team_checks, run_match_checks, run_kernel_checks, run_ball_checks, run_body_checks, run_body_state_checks, run_contact_checks, run_kick_checks, run_slide_checks, run_keeper_contact_checks, run_keeper_save_checks, run_corner_phase_checks, run_positioning_checks, run_set_piece_checks, run_set_piece_kick_checks, run_throw_in_checks, run_boundary_restart_checks, run_aerial_checks, run_ball_contact_checks, run_loose_ball_checks, run_goal_checks, run_foul_checks, run_release_checks, run_pending_kick_checks, run_pass_decision_checks, run_skill_checks, run_tackle_checks, run_owner_decision_checks, run_movement_checks, run_intelligence_checks, run_tick_schedule_checks, run_full_run_checks, run_team_tuner_checks, run_team_tuner_screen_checks, run_league_match_simulator_checks, run_league_start_checks, run_league_progress_checks, run_league_auto_checks, run_league_parallel_checks, run_league_worker_process_checks, run_venue_role_checks, run_legacy_adoption_checks, run_distribution_root_checks, run_manager_ai_checks, run_prediction_checks, run_match_view_checks, run_match_operation_checks, run_match_pose_checks, run_match_release_checks, run_league_editor_screen_checks, run_match_stand_checks, run_match_visual_checks, run_ai_evaluator_checks, run_match_repro_checks, run_league_evaluator_checks, run_league_stress_checks, run_campaign_week_checks, run_match_task_reward_checks, run_match_action_checks, run_campaign_match_checks, run_match_tactics_checks, run_match_tactics_match_checks, run_match_replay_checks, run_match_record_equal_checks, run_match_replay_full_checks, run_manager_handover_checks, run_manager_handover_match_checks, run_training_service_checks, run_player_growth_checks, run_player_availability_checks, run_team_cohesion_checks, run_club_economy_checks, run_transfer_market_checks, run_campaign_flow_checks, run_campaign_competition_checks, run_practice_match_checks, run_fatigue_balance_checks, run_practice_balance_checks, run_campaign_factory_checks, run_campaign_renewal_checks, run_new_campaign_screen_checks)


# {
#   責務: [shard_assignments: 検査ごとに入る台の番号（0始まり）を決定論的に決めます]
#   処理: [1: 重い順（同じ重さは依存順）に並べる; 2: 合計の秒数が最も小さい台（同じなら番号の小さい台）へ入れる; 3: 依存順の位置ごとの台の番号を返す]
#   引数: [checks: 依存順の検査関数の組; count: 台の数（1以上）]
#   戻り値: [list[int]: checks と同じ並びの台の番号（0始まり）]
# }
def shard_assignments(checks: Sequence[Callable[..., int]], count: int) -> list[int]:
    weights = [CHECK_SECONDS.get(check.__name__, DEFAULT_CHECK_SECONDS) for check in checks]
    loads = [0] * count
    assignments = [0] * len(checks)
    for position in sorted(range(len(checks)), key=lambda item: (-weights[item], item)):
        target = min(range(count), key=lambda shard: (loads[shard], shard))
        loads[target] += weights[position]
        assignments[position] = target
    return assignments


# {
#   責務: [shard_checks: 指定の台に入る検査だけを、依存順のまま返します]
#   処理: [1: shard_assignments で台を決める; 2: 指定の台（1始まり）に入った検査を元の順で集める]
#   引数: [checks: 依存順の検査関数の組; index: 台の番号（1から count まで）; count: 台の数]
#   戻り値: [tuple: 指定の台の検査関数の組（依存順）]
# }
def shard_checks(checks: Sequence[Callable[..., int]], index: int, count: int) -> tuple[Callable[..., int], ...]:
    assignments = shard_assignments(checks, count)
    return tuple(check for check, shard in zip(checks, assignments) if shard == index - 1)


# {
#   責務: [execute: 指定モードの検査を依存順に実行して失敗時に後続を止める]
#   処理: [1: run以外で構文を検査（smoke・ui-testは skip_scripts の時に省く）; 2: モード固有または全検査を順に実行（shard 指定時は台の検査だけ）; 3: 台1だけが smoke・ui-test・UI検査を行う; 4: 最初の失敗コードを返す]
#   引数: [mode: 実行モード; engine: 固定版実行ファイル; project: プロジェクト; timeout: 一検査の上限秒; headless: 非表示指定; jobs: 同時に動かす検査の数（1は従来どおり直列）; skip_scripts: smoke・ui-testで構文検査を省くか（同じコミットのtest成功後にだけ使う）; shard: (i, n) の台の指定（None は全検査を一つの台で行う従来の動き）]
#   戻り値: [int: 実行した検査の終了コード]
# }
def execute(mode: str, engine: Path, project: Path, timeout: float, headless: bool, jobs: int = 1, skip_scripts: bool = False, shard: tuple[int, int] | None = None) -> int:
    if mode == "run":
        options = ["--headless"] if headless else []
        return subprocess.call(engine_command(engine, project, *options))
    # 台の指定が無い時と台1だけが、UI検査・smoke（全体の補助）を行います。
    owns_shared = shard is None or shard[0] == 1
    status = 0
    if not (skip_scripts and mode in ("smoke", "ui-test")):
        # 既定（jobs 1・台の指定なし）の呼び出しは従来どおり、引数を増やしません。
        script_options = {} if owns_shared else {"syntax": False}
        if jobs > 1:
            script_options["jobs"] = jobs
        status = check_scripts(engine, project, timeout, **script_options)
    if status or mode == "check":
        return status
    if mode == "ui-test":
        return run_ui_checks(engine, project, timeout, headless)
    if mode == "smoke":
        return run_smoke(engine, project, timeout, headless)
    if owns_shared:
        status = run_ui_checks(engine, project, timeout, True)
        if status:
            return status
    checks = check_order()
    if shard is not None:
        checks = shard_checks(checks, *shard)
    if jobs > 1:
        status = run_checks_parallel(checks, engine, project, timeout, jobs)
        if status:
            return status
    else:
        # 参照照合は依存順に並べ、最初の失敗で止めます。
        for check in checks:
            status = check(engine, project, timeout)
            if status:
                return status
    status = check_error_detection(engine, project, timeout)
    if status or not owns_shared:
        return status
    return run_smoke(engine, project, timeout, True)


def positive_timeout(value: str) -> float:
    timeout = float(value)
    if not 0 < timeout <= 900:
        raise argparse.ArgumentTypeError("timeout must be in (0, 900] seconds")
    return timeout


def positive_jobs(value: str) -> int:
    jobs = int(value)
    if jobs < 1:
        raise argparse.ArgumentTypeError("jobs must be at least 1")
    return jobs


# {
#   責務: [parse_shard: 台の指定 "i/n"（例 1/2）を読み、1 <= i <= n を確かめます]
#   処理: [1: 数字の形 i/n か調べる; 2: n が1以上で i が 1 から n の間か調べる; 3: (i, n) を返す]
#   引数: [value: コマンドラインの値]
#   戻り値: [tuple[int, int]: 台の番号 i と台の数 n]
#   エラー: [argparse.ArgumentTypeError: 形か範囲が不正な時]
# }
def parse_shard(value: str) -> tuple[int, int]:
    match = re.fullmatch(r"([0-9]+)/([0-9]+)", value)
    if match is None:
        raise argparse.ArgumentTypeError(f"shard must look like i/n, for example 1/2: {value}")
    index, count = int(match.group(1)), int(match.group(2))
    if count < 1 or not 1 <= index <= count:
        raise argparse.ArgumentTypeError(f"shard must satisfy 1 <= i <= n: {value}")
    return index, count


# {
#   責務: [main: コマンドの引数を読み、指定の検査を実行して終了コードを返します]
#   処理: [1: 引数を読む; 2: --skip-script-check を check・test で指定されたら argparse の誤りにする; 3: 子プロセス用の --one か通常の実行へ振り分ける]
#   引数: [argv: 引数列（省略時は標準の引数）]
#   戻り値: [int: 成功0、運用上の失敗は2、検査の失敗は検査の終了コード]
#   エラー: [SystemExit: 引数の誤り（argparse）の時]
# }
def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", nargs="?", default="run", choices=("run", "check", "test", "smoke", "ui-test"))
    parser.add_argument("--engine", help="Pinned Godot executable (or set GODOT_BIN)")
    parser.add_argument("--headless", action="store_true", help="Run/smoke/ui-test without a window; test is always headless")
    parser.add_argument("--timeout", type=positive_timeout, default=60.0, help="Per-check timeout, not normal gameplay")
    parser.add_argument("--jobs", type=positive_jobs, default=1, help="test: checks to run at once (1 = serial, as before)")
    parser.add_argument(
        "--skip-script-check", action="store_true",
        help="smoke/ui-test 用。同じコミットで test が成功した直後にだけ使う",
    )
    parser.add_argument("--shard", type=parse_shard, default=None, help="test: run shard i of n (e.g. 1/2); each check runs in exactly one shard")
    parser.add_argument("--one", help=argparse.SUPPRESS)
    args = parser.parse_args(argv)
    # 構文検査を省けるのは smoke と ui-test だけです（check と test で省くと検査の意味が無くなります）。
    if args.skip_script_check and args.mode in ("check", "test"):
        parser.error("--skip-script-check is only for smoke and ui-test")
    # 台の指定は test の全検査を分ける時だけ使えます（--one の子プロセスや他のモードでは意味がありません）。
    if args.shard is not None and args.one:
        parser.error("--shard cannot be used with --one")
    if args.shard is not None and args.mode != "test":
        parser.error("--shard is only for test")
    try:
        engine = resolve_engine(args.engine)
        if args.one:
            # 並列の子プロセス用: 一つの検査だけを動かします（Godotの版は親が検査済み）。
            return run_one_check(args.one, engine, GODOT_PROJECT, args.timeout)
        print(f"Godot: {validate_engine(engine, GODOT_PROJECT)} ({engine})", flush=True)
        # 既定（--jobs 1）の呼び出しは従来どおり、引数を増やしません。
        options = {} if args.jobs == 1 else {"jobs": args.jobs}
        if args.shard is not None:
            options["shard"] = args.shard
        if args.skip_script_check:
            options["skip_scripts"] = True
        return execute(args.mode, engine, GODOT_PROJECT, args.timeout, args.headless, **options)
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        print(f"GODOT FAILED: {error}")
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
