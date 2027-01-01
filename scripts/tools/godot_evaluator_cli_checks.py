"""Godot版の評価CLIと再現確認CLIを実プロセスで起動し、終了コード・出力・上書きしない保存を確かめます。試合は短い刻みに絞り、1起動を60秒以内に収めます。"""

from __future__ import annotations

import hashlib
import json
import platform
import subprocess
import tempfile
from pathlib import Path

AI_SCRIPT = "res://scripts/evaluator/ai_evaluator_cli.gd"
REPRO_SCRIPT = "res://scripts/evaluator/match_repro_cli.gd"
AI_MARKER = "KADOCALCIO_AI_EVALUATOR_CLI"
REPRO_MARKER = "KADOCALCIO_MATCH_REPRO_CLI"
LEAGUE_SCRIPT = "res://scripts/evaluator/league_evaluator_cli.gd"
LEAGUE_MARKER = "KADOCALCIO_LEAGUE_EVALUATOR_CLI"
STRESS_SCRIPT = "res://scripts/evaluator/league_stress_cli.gd"
STRESS_MARKER = "KADOCALCIO_LEAGUE_STRESS_CLI"
STRESS_LINE_PREFIX = "STRESS90_"
STRESS_CLI_CHECK_COUNT = 7
STRESS_PAYLOAD_KEYS = frozenset({"status", "command", "summary", "warnings", "errors", "artifacts"})
STRESS_SUMMARY_KEYS = frozenset(
    {
        "measurement_limit_reached",
        "configured_matches",
        "configured_speed",
        "legacy_visible_update",
        "elapsed_seconds",
        "played_matches",
        "rendered_matches",
        "headless_matches",
        "unplayed_matches",
        "worker_results",
        "errors",
        "rendered_score",
        "playing_frame_interval",
        "postmatch_frame_interval",
        "draw_time",
        "match_update_time",
        "league_poll_time",
    }
)
CLI_CHECK_COUNT = 10
TEAM_HOME = "熊本"
TEAM_AWAY = "多摩"


# {
#   責務: [_run: Godotの評価CLIか再現確認CLIを一度起動し、終了コードと標準出力・標準エラーを返します]
#   処理: [1: 共通の起動コマンドを作る; 2: 時間の上限つきで実行する; 3: 終了コードと出力を返す]
#   引数: [engine: 固定版の実行ファイル; project: Godotプロジェクト; timeout: 上限秒; script: 起動するスクリプト（res://の形）; args: CLIの引数]
#   戻り値: [tuple[int, str, str]: 終了コード・標準出力・標準エラー]
#   副作用: [Godotを一度起動します。引数の保存先以外には書きません]
# }
def _run(engine: Path, project: Path, timeout: float, script: str, args: list[str]) -> tuple[int, str, str]:
    from scripts.tools.godot_runner import engine_command

    completed = subprocess.run(
        engine_command(engine, project, "--headless", "--script", script, "--", *args),
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
        encoding="utf-8",
    )
    return completed.returncode, completed.stdout, completed.stderr


# {
#   責務: [_json_from_output: Godotの起動の版表示の後ろにあるJSONの一つを読みます]
#   処理: [1: 最初の「{」から末尾までを取り出す; 2: JSONとして読んで辞書を返す]
#   引数: [text: 標準出力]
#   戻り値: [dict: 読んだJSON]
# }
def _json_from_output(text: str) -> dict:
    return json.loads(text[text.index("{") :])


# {
#   責務: [_digest: ファイルの内容のSHA-256を返します（上書きされていないことの確認に使います）]
#   処理: [1: バイト列を読む; 2: ハッシュの16進数を返す]
#   引数: [path: 対象のファイル]
#   戻り値: [str: SHA-256の16進数]
# }
def _digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


# {
#   責務: [_expect_case: 一つの起動の結果が期待どおりかを照合し、違えば表示します]
#   処理: [1: 終了コードを照合する; 2: 条件（真偽）が偽なら失敗として表示する]
#   引数: [name: 検査名; code: 実際の終了コード; expected: 期待の終了コード; ok: 追加の条件の結果; detail: 追加の表示内容; marker: 表示の接頭辞]
#   戻り値: [int: 失敗の件数]
# }
def _expect_case(name: str, code: int, expected: int, ok: bool, detail: str = "", marker: str = AI_MARKER) -> int:
    if code != expected or not ok:
        print(f"{marker}_FAILURE: {name} 終了コード {code}（期待 {expected}） {detail}")
        return 1
    return 0


# {
#   責務: [run_ai_evaluator_cli_checks: 評価CLIの正常・入力誤り・dry-run・時間切れ・上書きしない・並列2の起動を確かめます]
#   処理: [1: dry-runを起動して計画の種類を照合する; 2: 入力誤りの終了コードと分類名を照合する; 3: 短い試合を2件動かし、JSONとCSVの存在と件数を照合する; 4: 時間切れで途中打ち切りになることを照合する; 5: 同じ保存先で再実行し、既存のJSONが変わらないことを照合する; 6: 並列2の要求で子プロセス2本により計算されることを照合する]
#   引数: [engine: 実行ファイル; project: プロジェクト; timeout: 一起動の上限秒]
#   戻り値: [int: 失敗の件数（0なら成功）]
#   副作用: [一時フォルダへJSONとCSVを書きます（チームの原本は読むだけです）]
# }
def run_ai_evaluator_cli_checks(engine: Path, project: Path, timeout: float) -> int:
    failures = 0
    with tempfile.TemporaryDirectory(prefix="ai-evaluator-cli-") as folder:
        root = Path(folder)
        base = [
            "--team",
            TEAM_HOME,
            "--opponent",
            TEAM_AWAY,
            "--values",
            "0,2750",
            "--matches",
            "1",
            "--game-minutes",
            "1",
            "--output-dir",
            str(root),
            "--json",
        ]
        code, out, _ = _run(engine, project, timeout, AI_SCRIPT, ["--dry-run", *base])
        plan = _json_from_output(out) if code == 0 else {}
        failures += _expect_case("dry-run", code, 0, plan.get("summary", {}).get("kind") == "planned")
        code, out, _ = _run(engine, project, timeout, AI_SCRIPT, ["--team", TEAM_HOME, "--values", "6000", "--json"])
        issues = _json_from_output(out).get("errors", []) if code == 2 else []
        failures += _expect_case("入力誤り", code, 2, bool(issues) and issues[0].get("rule") == "invalid-value")
        code, out, _ = _run(engine, project, timeout, AI_SCRIPT, base)
        files = sorted(root.glob("ai_evaluation_*.json"))
        first_digest = _digest(files[0]) if files else ""
        summary = _json_from_output(out).get("summary", {}) if code == 0 else {}
        failures += _expect_case(
            "正常", code, 0, len(files) == 1 and summary.get("measured_matches") == 2, f"JSON件数 {len(files)}"
        )
        code, out, _ = _run(engine, project, timeout, AI_SCRIPT, [*base[:-1], "--wall-seconds", "0.000001", "--json"])
        summary = _json_from_output(out).get("summary", {}) if code == 0 else {}
        failures += _expect_case("時間切れ", code, 0, summary.get("truncated_matches") == 2)
        code, out, _ = _run(engine, project, timeout, AI_SCRIPT, base)
        files = sorted(root.glob("ai_evaluation_*.json"))
        failures += _expect_case("上書きしない", code, 0, len(files) == 3 and _digest(files[0]) == first_digest)
        code, out, _ = _run(engine, project, timeout, AI_SCRIPT, [*base, "--processes", "2"])
        summary = _json_from_output(out).get("summary", {}) if code == 0 else {}
        failures += _expect_case(
            "並列2の起動", code, 0, summary.get("process_count") == 2 and summary.get("measured_matches") == 2
        )
    print(f"{AI_MARKER}: 6件の起動の照合、失敗{failures}件")
    return 1 if failures else 0


# {
#   責務: [run_match_repro_cli_checks: 再現確認CLIの一致・不一致・入力の誤り・保存の上書き防止と、Python版による入力の読み直しを確かめます]
#   処理: [1: 短い試合で一致と終了コード0を照合する; 2: 途中で止めて完走していなければ終了コード1になることを照合する; 3: 会場の誤りを終了コード2で拒否することを照合する; 4: 入力を保存し、Python版の検査で読めることを照合する; 5: 保存先の報告を二度目に書くと拒否され、最初の内容が変わらないことを照合する]
#   引数: [engine: 実行ファイル; project: プロジェクト; timeout: 一起動の上限秒]
#   戻り値: [int: 失敗の件数（0なら成功）]
#   副作用: [一時フォルダへ入力と報告を書きます]
# }
def run_match_repro_cli_checks(engine: Path, project: Path, timeout: float) -> int:
    from scripts.tools.match_repro_input import restore_input_record

    failures = 0
    short = ["--max-steps", "300", "--render-every", "25"]
    with tempfile.TemporaryDirectory(prefix="match-repro-cli-") as folder:
        root = Path(folder)
        input_path = root / "input.json"
        report_path = root / "report.json"
        code, out, _ = _run(
            engine, project, timeout, REPRO_SCRIPT, [*short, "--allow-partial", "--save-input", str(input_path)]
        )
        result = _json_from_output(out) if code == 0 else {}
        failures += _expect_case(
            "短い試合の一致", code, 0, result.get("same_state") is True and result.get("headless_repeat_same") is True
        )
        code, _, _ = _run(engine, project, timeout, REPRO_SCRIPT, [*short])
        failures += _expect_case("途中で止まった試合", code, 1, True)
        code, _, err = _run(engine, project, timeout, REPRO_SCRIPT, ["--venue", "X"])
        failures += _expect_case("会場の誤り", code, 2, "エラー" in err)
        saved = json.loads(input_path.read_text(encoding="utf-8")) if input_path.exists() else {}
        failures += _expect_case("入力の保存", 0 if saved else 1, 0, bool(saved))
        python_ok = False
        if saved:
            try:
                restore_input_record(saved)
                python_ok = True
            except ValueError:
                python_ok = False
        failures += _expect_case("Python版での読み直し", 0, 0, python_ok)
        _run(engine, project, timeout, REPRO_SCRIPT, [*short, "--allow-partial", "--save-report", str(report_path)])
        first_digest = _digest(report_path) if report_path.exists() else ""
        code_again, _, err = _run(
            engine, project, timeout, REPRO_SCRIPT, [*short, "--allow-partial", "--save-report", str(report_path)]
        )
        failures += _expect_case(
            "報告の上書き防止", code_again, 2, bool(first_digest) and _digest(report_path) == first_digest, err[:200]
        )
    print(f"{REPRO_MARKER}: 5件の起動の照合、失敗{failures}件")
    return 1 if failures else 0


__all__ = ("run_ai_evaluator_cli_checks", "run_match_repro_cli_checks")


# {
#   責務: [run_league_evaluator_cli_checks: リーグ評価CLIを実プロセスで起動し、dry-run・入力の誤り・再開の誤り・子プロセスによる未完走の記録（終了コード4）・本数による記録の一致・--stop-on-error の違い・既存の出力の保護を確かめます]
#   処理: [1: dry-runで保存先が作られないことを照合する; 2: 並列・リーグ・再開先の誤りを終了コード2と分類名で照合する; 3: 壊れたチェックポイントを終了コード1で照合する; 4: 刻みの上限を小さくした1日の実行を子プロセスで動かし、終了コード4・errors.jsonl・試合の行が残らないことを照合する; 5: 既存の --output を上書きしないことを照合する; 6: 本数1と2の未完走の記録が一致することを照合する; 7: --stop-on-error を付けても未完走の記録が変わらないことを照合する]
#   引数: [engine: 実行ファイル; project: プロジェクト; timeout: 一起動の上限秒]
#   戻り値: [int: 失敗の件数（0なら成功）]
#   副作用: [一時フォルダへ保存先と報告を書きます（リーグの保存・原本は読み書きしません）]
# }
def run_league_evaluator_cli_checks(engine: Path, project: Path, timeout: float) -> int:
    failures = 0
    with tempfile.TemporaryDirectory(prefix="league-evaluator-cli-") as folder:
        root = Path(folder)
        base = ["--output-dir", str(root), "--json"]
        code, out, _ = _run(engine, project, timeout, LEAGUE_SCRIPT, ["--dry-run", *base])
        plan = _json_from_output(out) if code == 0 else {}
        failures += _expect_case(
            "dry-run", code, 0, plan.get("summary", {}).get("dry_run") is True and not any(root.iterdir()), "", LEAGUE_MARKER
        )
        code, out, _ = _run(engine, project, timeout, LEAGUE_SCRIPT, ["--processes", "0", *base])
        issues = _json_from_output(out).get("errors", []) if code == 2 else []
        failures += _expect_case(
            "--processes の誤り", code, 2, bool(issues) and issues[0].get("rule") == "invalid-processes", "", LEAGUE_MARKER
        )
        code, out, _ = _run(engine, project, timeout, LEAGUE_SCRIPT, ["--leagues", "存在しないリーグ", *base])
        issues = _json_from_output(out).get("errors", []) if code == 2 else []
        failures += _expect_case(
            "リーグ名の誤り", code, 2, bool(issues) and issues[0].get("rule") == "unknown-league", "", LEAGUE_MARKER
        )
        code, out, _ = _run(engine, project, timeout, LEAGUE_SCRIPT, ["--resume", str(root / "なし"), *base])
        issues = _json_from_output(out).get("errors", []) if code == 2 else []
        failures += _expect_case(
            "再開先の不在", code, 2, bool(issues) and issues[0].get("rule") == "resume-not-found", "", LEAGUE_MARKER
        )
        broken = root / "broken"
        broken.mkdir()
        (broken / "checkpoint.json").write_text("{}", encoding="utf-8")
        code, _, _ = _run(engine, project, timeout, LEAGUE_SCRIPT, ["--resume", str(broken), *base])
        failures += _expect_case("壊れたチェックポイント", code, 1, True, "", LEAGUE_MARKER)
        output = root / "result.json"
        output.write_text("既存", encoding="utf-8")
        code, out, _ = _run(engine, project, timeout, LEAGUE_SCRIPT, ["--dry-run", "--output", str(output), *base])
        failures += _expect_case(
            "既存の --output を上書きしない", code, 2, output.read_text(encoding="utf-8") == "既存", "", LEAGUE_MARKER
        )
        code, out, _ = _run(
            engine,
            project,
            timeout,
            LEAGUE_SCRIPT,
            ["--processes", "1", "--max-matchdays", "1", "--step-limit", "20", "--hours", "0", *base],
        )
        runs = sorted(root.glob("league_eval_*"))
        run_dir = runs[0] if runs else root
        errors = (
            [json.loads(line) for line in (run_dir / "errors.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()]
            if (run_dir / "errors.jsonl").exists()
            else []
        )
        incomplete = [row for row in errors if row.get("event") == "match_incomplete_after_retry"]
        matches_path = run_dir / "matches.jsonl"
        failures += _expect_case(
            "未完走の記録（子プロセス）",
            code,
            4,
            bool(incomplete)
            and all(row.get("fixture_id") and row.get("finish_reason") for row in incomplete)
            and not (matches_path.exists() and matches_path.read_text(encoding="utf-8").strip()),
            f"記録 {len(incomplete)}件",
            LEAGUE_MARKER,
        )
        # 本数による記録の一致（子プロセス1本と2本）。未完走の記録は刻みの上限で決まる結果なので、並びを比べられます。
        by_processes: dict[str, list[dict]] = {}
        for name, processes in (("p1", "1"), ("p2", "2")):
            folder = root / name
            folder.mkdir()
            code, _, _ = _run(
                engine,
                project,
                timeout,
                LEAGUE_SCRIPT,
                [
                    "--processes",
                    processes,
                    "--max-matchdays",
                    "1",
                    "--step-limit",
                    "20",
                    "--hours",
                    "0",
                    "--output-dir",
                    str(folder),
                    "--json",
                ],
            )
            by_processes[name] = _incomplete_rows(folder)
            failures += _expect_case(
                f"本数{processes}の未完走の記録",
                code,
                4,
                bool(by_processes[name]),
                f"記録 {len(by_processes[name])}件",
                LEAGUE_MARKER,
            )
        failures += _expect_case(
            "本数1と2の未完走の記録が一致", 0, 0, by_processes["p1"] == by_processes["p2"], "", LEAGUE_MARKER
        )
        folder = root / "stop"
        folder.mkdir()
        code, _, _ = _run(
            engine,
            project,
            timeout,
            LEAGUE_SCRIPT,
            [
                "--processes",
                "2",
                "--max-matchdays",
                "1",
                "--step-limit",
                "20",
                "--hours",
                "0",
                "--stop-on-error",
                "--output-dir",
                str(folder),
                "--json",
            ],
        )
        failures += _expect_case(
            "--stop-on-error でも未完走の記録は変わらない",
            code,
            4,
            _incomplete_rows(folder) == by_processes["p2"],
            "",
            LEAGUE_MARKER,
        )
        print(f"{LEAGUE_MARKER}: {CLI_CHECK_COUNT}件の起動の照合、失敗{failures}件")
        return 1 if failures else 0


# {
#   責務: [_incomplete_rows: 保存先の errors.jsonl から未完走の記録（時刻の欄を除く）を試合ID順に読みます]
#   処理: [1: 保存先の最初の実行フォルダを探す; 2: errors.jsonl を読み、未完走の記録だけを残す; 3: 時刻の欄を外して試合ID順に並べる]
#   引数: [folder: 保存先の親フォルダ]
#   戻り値: [list[dict]: 未完走の記録（時刻を除く）]
#   副作用: [読むだけです]
# }
def _incomplete_rows(folder: Path) -> list[dict]:
    runs = sorted(folder.glob("league_eval_*"))
    path = (runs[0] if runs else folder) / "errors.jsonl"
    if not path.exists():
        return []
    rows = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]
    cleaned = [
        {key: value for key, value in row.items() if key != "created_at"}
        for row in rows
        if row.get("event") == "match_incomplete_after_retry"
    ]
    return sorted(cleaned, key=lambda row: str(row.get("fixture_id", "")))


# {
#   責務: [run_league_stress_cli_checks: 負荷試験CLIを実プロセスで起動し、dry-runの計画・数字でない引数の誤り・既存の--outputの保護・2試合の画面つき実行を確かめます]
#   処理: [1: dry-runで計画の項目（90試合の設定）を照合する; 2: 数字でない --matches を終了コード2と分類名で照合する; 3: 既存の --output を終了コード2で拒否し、中身を変えないことを照合する; 4: _check_stress_headless_run で2試合の実行を照合する]
#   引数: [engine: 実行ファイル; project: プロジェクト; timeout: 一起動の上限秒]
#   戻り値: [int: 失敗の件数（0なら成功）]
#   副作用: [一時フォルダへ既存の出力の見本を書きます。2試合の実行では画面を一度開きます（保存先は指定しません）]
# }
def run_league_stress_cli_checks(engine: Path, project: Path, timeout: float) -> int:
    failures = 0
    with tempfile.TemporaryDirectory(prefix="league-stress-cli-") as folder:
        root = Path(folder)
        code, out, _ = _run(engine, project, timeout, STRESS_SCRIPT, ["--dry-run", "--json"])
        summary = _json_from_output(out).get("summary", {}) if code == 0 else {}
        failures += _expect_case(
            "dry-run",
            code,
            0,
            summary.get("dry_run") is True and summary.get("matches") == 90,
            "",
            STRESS_MARKER,
        )
        code, out, _ = _run(engine, project, timeout, STRESS_SCRIPT, ["--matches", "x", "--json"])
        issues = _json_from_output(out).get("errors", []) if code == 2 else []
        failures += _expect_case(
            "数字でない --matches",
            code,
            2,
            bool(issues) and issues[0].get("rule") == "invalid-value",
            "",
            STRESS_MARKER,
        )
        output = root / "result.json"
        output.write_text("既存", encoding="utf-8")
        code, _, _ = _run(engine, project, timeout, STRESS_SCRIPT, ["--dry-run", "--output", str(output), "--json"])
        failures += _expect_case(
            "既存の --output を上書きしない",
            code,
            2,
            output.read_text(encoding="utf-8") == "既存",
            "",
            STRESS_MARKER,
        )
    failures += _check_stress_headless_run(engine, project, timeout)
    print(f"{STRESS_MARKER}: {STRESS_CLI_CHECK_COUNT}件の起動の照合、失敗{failures}件")
    return 1 if failures else 0


# {
#   責務: [_check_stress_headless_run: 2試合・--seconds 8 の実行で終了コード4と結果の項目がそろい、標準出力に進捗の行が混ざらず、一時フォルダが消え、常駐メモリが測れることを確かめます]
#   処理: [1: 2試合・8秒の実行を一度起動する（_run が --headless を付ける）; 2: 終了コード4と結果の項目（payload と summary の項目）がそろうかを照合する; 3: 標準出力に STRESS90_ の行が無いことを照合する; 4: summary の temp_removed が真であることを照合する; 5: Linuxでは main_rss_kb が正の整数、それ以外では null であることを照合する]
#   引数: [engine: 実行ファイル; project: プロジェクト; timeout: 一起動の上限秒]
#   戻り値: [int: 失敗の件数（0なら成功）]
#   副作用: [Godotを一度起動します。保存先は指定しません]
# }
def _check_stress_headless_run(engine: Path, project: Path, timeout: float) -> int:
    code, out, _ = _run(engine, project, timeout, STRESS_SCRIPT, ["--matches", "2", "--seconds", "8", "--json"])
    payload = _json_from_output(out) if code == 4 else {}
    summary = payload.get("summary", {})
    rss = summary.get("main_rss_kb")
    if platform.system() == "Linux":
        rss_ok = isinstance(rss, int) and not isinstance(rss, bool) and rss > 0
    else:
        rss_ok = rss is None
    failures = 0
    failures += _expect_case(
        "2試合の実行（子）",
        code,
        4,
        STRESS_PAYLOAD_KEYS <= set(payload) and STRESS_SUMMARY_KEYS <= set(summary),
        "",
        STRESS_MARKER,
    )
    failures += _expect_case(
        "--json の標準出力に STRESS90 の行が無い",
        code,
        4,
        STRESS_LINE_PREFIX not in out,
        "",
        STRESS_MARKER,
    )
    failures += _expect_case(
        "一時フォルダを消す（temp_removed）",
        code,
        4,
        summary.get("temp_removed") is True,
        "",
        STRESS_MARKER,
    )
    failures += _expect_case(
        "常駐メモリ（Linuxは正の整数）",
        code,
        4,
        rss_ok,
        f"main_rss_kb={rss!r}",
        STRESS_MARKER,
    )
    return failures
