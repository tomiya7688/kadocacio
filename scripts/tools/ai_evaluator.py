"""描画なしで選手パラメータの差を比較する開発者ツール。

開発者CLI契約に従い、--json、--dry-run、--debug を持ちます。JSONとCSVは一時ファイル経由で書き、同じ秒の既存ファイルを上書きしません。
"""

from __future__ import annotations

import argparse
import contextlib
import csv
import io
import json
import os
import sys
import traceback
from concurrent.futures import ProcessPoolExecutor
from copy import deepcopy
from datetime import datetime
from multiprocessing import get_context
from pathlib import Path
from statistics import mean

from scripts.core.paths import AI_EVALUATION_DIR
from scripts.core.performance_settings import (
    limited_worker_count,
    load_performance_settings,
    normalize_cpu_limit,
    worker_duty_cycle,
)
from scripts.match.match_engine import Match
from scripts.core.settings import MATCH_SECONDS
from scripts.core.match_telemetry import MatchTelemetry
from scripts.core.simulation_limits import SimulationLimits
from scripts.core.simulation_runtime import run_headless_match
from scripts.core.stat_scale import PLAYER_STAT_MAX, PLAYER_STAT_MIN
from scripts.team.team_data import PLAYER_KEY_ALIASES, discover_team_choices
from scripts.tools.cli_atomic_write import atomic_write_bytes, atomic_write_text
from scripts.tools.cli_exit_code import ExitCode
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_parser import ContractArgumentParser
from scripts.tools.cli_render import configure_console_streams, emit
from scripts.tools.cli_result import CliResult
from scripts.tools.cli_runner import classify_error


OUTPUT_DIR = AI_EVALUATION_DIR
COMMAND = "ai-evaluator"


# {
#   責務: [EvaluatorInputError: 評価の入力（チーム・パラメータ・値・並列数・試合数）の誤りを、分類名つきで伝える]
#   フィールド: [rule: 安定した分類名（例: unknown-team）; message: 人向けの理由]
#   補足: [ValueErrorを継承し、既存の呼出し元が従来どおり捕まえられるようにする]
# }
class EvaluatorInputError(ValueError):
    # {
    #   責務: [__init__: 分類名と理由を持つ入力エラーを作る]
    #   処理: [1: 理由を例外メッセージとして保持する; 2: 分類名を記録する]
    #   引数: [rule: 安定した分類名; message: 人向けの理由]
    #   戻り値: [None: 例外を初期化する]
    # }
    def __init__(self, rule: str, message: str) -> None:
        super().__init__(message)
        self.rule = rule


# {
#   責務: [_find_team: チーム名（部分一致も可）から評価対象のチームを選ぶ]
#   処理: [1: 空欄なら指定の位置のチームを返す; 2: 完全一致、次に部分一致で探す; 3: 見つからなければ入力エラーにする]
#   引数: [choices: チームの一覧; text: 指定のチーム名; fallback_index: 空欄の時の位置]
#   戻り値: [dict: 選んだチーム]
#   エラー: [EvaluatorInputError: 指定のチームが無い（終了コード2）]
# }
def _find_team(choices: list[dict], text: str, fallback_index: int) -> dict:
    query = text.strip().casefold()
    if query:
        exact = next((choice for choice in choices if choice["name"].casefold() == query), None)
        if exact:
            return exact
        partial = next((choice for choice in choices if query in choice["name"].casefold()), None)
        if partial:
            return partial
        raise EvaluatorInputError("unknown-team", f"チームが見つかりません: {text}")
    return choices[min(fallback_index, len(choices) - 1)]


# {
#   責務: [_canonical_parameter: 選手パラメータの名前（別名も可）を正式名にする]
#   処理: [1: 正式名または別名と一致するものを探す; 2: 無ければ入力エラーにする]
#   引数: [name: 指定の選手パラメータ名]
#   戻り値: [str: 正式名]
#   エラー: [EvaluatorInputError: 該当するパラメータが無い（終了コード2）]
# }
def _canonical_parameter(name: str) -> str:
    query = name.strip()
    for canonical, aliases in PLAYER_KEY_ALIASES.items():
        if query == canonical or query in aliases:
            return canonical
    raise EvaluatorInputError("unknown-parameter", f"選手パラメータが見つかりません: {name}")


def _with_parameter(choice: dict, parameter: str, value: int) -> dict:
    changed = deepcopy(choice)
    for record in tuple(changed.get("starters", ())) + tuple(changed.get("bench", ())):
        record["raw"][parameter] = str(round(max(PLAYER_STAT_MIN, min(PLAYER_STAT_MAX, int(value)))))
    changed["name"] = f"{choice['name']} [{parameter}={value}]"
    return changed


def _run_evaluation_job(job: dict) -> dict:
    if job["target_is_home"]:
        match = Match(job["target"], job["opponent"], "NEUTRAL", seed=int(job["seed"]))
        target = match.home
        opponent = match.away
    else:
        match = Match(job["opponent"], job["target"], "NEUTRAL", seed=int(job["seed"]))
        target = match.away
        opponent = match.home
    match.state = "PLAYING"
    telemetry = MatchTelemetry(match)
    result = run_headless_match(
        match,
        SimulationLimits(
            wall_time_limit=job["wall_time_limit"],
            target_game_time=job["target_game_time"],
            sample_every_steps=18,
            cpu_duty_cycle=job.get("cpu_duty_cycle", 1.0),
        ),
        telemetry,
    )
    possession_total = target.possession + opponent.possession
    metrics = telemetry.team_metrics(target)
    metrics.update(
        {
            "goals_for": float(target.score),
            "goals_against": float(opponent.score),
            "shots_for": float(target.shots),
            "shots_against": float(opponent.shots),
            "possession_share": target.possession / possession_total if possession_total else 0.5,
            "remaining_stamina": mean(player.stamina_ratio for player in target.players),
        }
    )
    return {
        "value": job["value"],
        "seed": job["seed"],
        "target_is_home": job["target_is_home"],
        "simulation": {
            "reason": result.reason,
            "steps": result.steps,
            "elapsed_seconds": result.elapsed_seconds,
            "game_time": result.game_time,
            "fulltime": result.fulltime,
        },
        "metrics": metrics,
    }


def _aggregate(rows: list[dict]) -> dict:
    numeric_keys = (
        "goals_for",
        "goals_against",
        "shots_for",
        "shots_against",
        "possession_share",
        "remaining_stamina",
        "action_diversity",
        "active_ratio",
        "average_nearest_teammate_distance",
        "crowded_player_ratio",
        "average_team_width",
        "average_distance_to_ball",
        "takeaways",
        "turnovers",
    )
    aggregated = {key: mean(float(row["metrics"].get(key, 0.0)) for row in rows) for key in numeric_keys}
    aggregated["completed_matches"] = sum(bool(row["simulation"]["fulltime"]) for row in rows)
    aggregated["evaluated_matches"] = len(rows)
    aggregated["average_runtime_seconds"] = mean(float(row["simulation"]["elapsed_seconds"]) for row in rows)
    commands: dict[str, float] = {}
    names = {name for row in rows for name in row["metrics"].get("command_counts", {})}
    for name in names:
        commands[name] = mean(float(row["metrics"].get("command_counts", {}).get(name, 0)) for row in rows)
    aggregated["average_command_counts"] = dict(sorted(commands.items(), key=lambda item: item[1], reverse=True))
    return aggregated


# {
#   責務: [_parse_values: 比較値の文字列を、範囲内の整数の一覧にする]
#   処理: [1: カンマで分け空欄を除く; 2: 整数にできない値は入力エラーにする; 3: 0から最大値の範囲外は入力エラーにする; 4: 一つも無ければ入力エラーにする]
#   引数: [text: --valuesの文字列]
#   戻り値: [list[int]: 比較値の一覧]
#   エラー: [EvaluatorInputError: 値の誤り（終了コード2）]
# }
def _parse_values(text: str) -> list[int]:
    values: list[int] = []
    for part in text.split(","):
        if not part.strip():
            continue
        try:
            number = int(part)
        except ValueError:
            raise EvaluatorInputError("invalid-value", f"比較値は整数で指定してください: {part}") from None
        if not PLAYER_STAT_MIN <= number <= PLAYER_STAT_MAX:
            raise EvaluatorInputError(
                "invalid-value", f"比較値は{PLAYER_STAT_MIN}～{PLAYER_STAT_MAX}で指定してください: {number}"
            )
        values.append(number)
    if not values:
        raise EvaluatorInputError("invalid-value", "比較する値を1つ以上指定してください")
    return values


# {
#   責務: [_parse_processes: --processesを auto か1以上の整数にする]
#   処理: [1: autoはそのまま返す; 2: 整数にできない値は入力エラーにする; 3: 1未満は入力エラーにする]
#   引数: [text: --processesの文字列]
#   戻り値: [str | int: "auto" または並列数]
#   エラー: [EvaluatorInputError: 数字でない・1未満の値（終了コード2）]
# }
def _parse_processes(text: str) -> str | int:
    if text == "auto":
        return text
    try:
        count = int(text)
    except ValueError:
        raise EvaluatorInputError("invalid-processes", f"--processesは auto か整数で指定してください: {text}") from None
    if count < 1:
        raise EvaluatorInputError("invalid-processes", f"--processesは1以上で指定してください: {text}")
    return count


# {
#   責務: [_plan: 試合を動かさず、対象・値・ジョブ・並列数の計画を作る]
#   処理: [1: 入力を検査して対象と選手パラメータを決める; 2: 比較値と試合数・並列数を検査する; 3: 値ごとの試合のジョブを作る; 4: CPU枠に合わせた並列数と負荷率を決める]
#   引数: [args: 解析済みの引数]
#   戻り値: [dict: 対象・値・ジョブ・並列数などの計画]
#   エラー: [EvaluatorInputError: 入力の誤り（終了コード2）]
# }
def _plan(args: argparse.Namespace) -> dict:
    choices = discover_team_choices()
    target = _find_team(choices, args.team, 0)
    opponent = _find_team(choices, args.opponent, 1)
    parameter = _canonical_parameter(args.parameter)
    values = _parse_values(args.values)
    if args.matches < 1:
        raise EvaluatorInputError("invalid-value", f"--matchesは1以上で指定してください: {args.matches}")
    processes = _parse_processes(args.processes)
    seeds = [args.seed + index for index in range(args.matches)]
    target_game_time = None if args.full_match else min(MATCH_SECONDS, max(60.0, args.game_minutes * 60.0))
    jobs = []
    for value in values:
        variant = _with_parameter(target, parameter, value)
        for index, seed in enumerate(seeds):
            jobs.append(
                {
                    "target": variant,
                    "opponent": opponent,
                    "value": value,
                    "seed": seed,
                    "target_is_home": index % 2 == 0,
                    "wall_time_limit": None if args.wall_seconds <= 0 else args.wall_seconds,
                    "target_game_time": target_game_time,
                }
            )
    cpu_count = os.cpu_count() or 1
    configured_limit = load_performance_settings().cpu_limit_percent
    cpu_limit_percent = normalize_cpu_limit(args.cpu_limit if args.cpu_limit is not None else configured_limit)
    if processes == "auto":
        full_process_count = max(1, min(cpu_count - 1 or 1, args.max_processes, len(jobs)))
    else:
        full_process_count = max(1, min(processes, args.max_processes, len(jobs)))
    process_count = limited_worker_count(full_process_count, cpu_limit_percent)
    duty_cycle = worker_duty_cycle(full_process_count, cpu_limit_percent, process_count)
    for job in jobs:
        job["cpu_duty_cycle"] = duty_cycle
    return {
        "target": target,
        "opponent": opponent,
        "parameter": parameter,
        "values": values,
        "seeds": seeds,
        "jobs": jobs,
        "target_game_time": target_game_time,
        "cpu_count": cpu_count,
        "cpu_limit_percent": cpu_limit_percent,
        "process_count": process_count,
        "duty_cycle": duty_cycle,
    }


# {
#   責務: [_stamp: 出力ファイル名の基になる時刻の名前を作る]
#   処理: [1: 現在時刻を秒単位の書式にする]
#   引数: []
#   戻り値: [str: 接頭辞つきの時刻の名前（拡張子なし）]
# }
def _stamp() -> str:
    return datetime.now().strftime("ai_evaluation_%Y%m%d_%H%M%S")


# {
#   責務: [_free_output_paths: JSONとCSVの組を、既存のどのファイルとも重ならない名前で決める]
#   処理: [1: 時刻の名前を基に候補を作る; 2: JSONかCSVのどちらかが既にあれば連番を付けた別の候補にする; 3: 両方とも無い組を返す]
#   引数: [folder: 保存先フォルダ]
#   戻り値: [tuple[Path, Path]: JSONとCSVの出力先]
# }
def _free_output_paths(folder: Path) -> tuple[Path, Path]:
    stem = _stamp()
    suffix = 1
    while True:
        name = stem if suffix == 1 else f"{stem}_{suffix}"
        json_path = folder / f"{name}.json"
        csv_path = folder / f"{name}.csv"
        if not json_path.exists() and not csv_path.exists():
            return json_path, csv_path
        suffix += 1


# {
#   責務: [_write_outputs: JSONとCSVを一時ファイル経由で書き、片方だけ残る失敗を防ぐ]
#   処理: [1: JSONを一時ファイル経由で書く; 2: CSVを一時ファイル経由で書く; 3: CSVが失敗したら今回書いたJSONを消して例外を伝える]
#   引数: [report: JSONに書く報告; grouped: 値ごとの集計; json_path: JSONの出力先; csv_path: CSVの出力先]
#   戻り値: [None: 両方のファイルを書く。失敗はOSError]
#   副作用: [失敗時は今回作ったJSONを消す（既存のファイルは触らない）]
# }
def _write_outputs(report: dict, grouped: dict, json_path: Path, csv_path: Path) -> None:
    buffer = io.StringIO()
    fieldnames = ["parameter_value"] + [key for key in next(iter(grouped.values())) if key != "average_command_counts"]
    writer = csv.DictWriter(buffer, fieldnames=fieldnames)
    writer.writeheader()
    for value, metrics in grouped.items():
        writer.writerow({"parameter_value": value, **{key: metrics[key] for key in fieldnames[1:]}})
    atomic_write_text(json_path, json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    try:
        atomic_write_bytes(csv_path, buffer.getvalue().encode("utf-8-sig"))
    except BaseException:
        with contextlib.suppress(OSError):
            json_path.unlink()
        raise


# {
#   責務: [evaluate: 計画どおりに試合を動かし、JSONとCSVを保存して戻り値を返す]
#   処理: [1: 計画を作る; 2: ジョブを1件ずつか並列で動かす; 3: 値ごとに集計し報告を作る; 4: 保存先を作り、重ならない名前で両方を書く]
#   引数: [args: 解析済みの引数]
#   戻り値: [tuple[dict, Path, Path]: 報告、JSONの出力先、CSVの出力先]
#   エラー: [EvaluatorInputError: 入力の誤り（試合を始める前）; OSError: 保存の失敗（今回のJSONは残さない）]
#   副作用: [試合の計算。保存先フォルダの作成とJSON・CSVの書込み]
# }
def evaluate(args: argparse.Namespace) -> tuple[dict, Path, Path]:
    plan = _plan(args)
    jobs = plan["jobs"]
    process_count = plan["process_count"]
    if process_count == 1:
        rows = [_run_evaluation_job(job) for job in jobs]
    else:
        with ProcessPoolExecutor(max_workers=process_count, mp_context=get_context("spawn")) as executor:
            rows = list(executor.map(_run_evaluation_job, jobs))
    values = plan["values"]
    grouped = {str(value): _aggregate([row for row in rows if row["value"] == value]) for value in values}
    report = {
        "format_version": 1,
        "created_at": datetime.now().isoformat(timespec="seconds"),
        "target_team": plan["target"]["name"],
        "opponent_team": plan["opponent"]["name"],
        "parameter": args.parameter,
        "canonical_parameter": plan["parameter"],
        "values": values,
        "matches_per_value": len(plan["seeds"]),
        "full_match": bool(args.full_match),
        "target_game_minutes": 90 if args.full_match else args.game_minutes,
        "wall_time_limit_per_match": None if args.wall_seconds <= 0 else args.wall_seconds,
        "cpu_count": plan["cpu_count"],
        "process_count": process_count,
        "cpu_limit_percent": plan["cpu_limit_percent"],
        "worker_duty_cycle": plan["duty_cycle"],
        "fixed_physics_dt": 0.05,
        "summary": grouped,
        "matches": rows,
    }
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    json_path, csv_path = _free_output_paths(OUTPUT_DIR)
    _write_outputs(report, grouped, json_path, csv_path)
    return report, json_path, csv_path


def build_parser() -> ContractArgumentParser:
    parser = ContractArgumentParser(
        COMMAND,
        prog="python -m scripts.tools.ai_evaluator",
        description="描画なしで選手パラメータの差を比較します",
        write_options=False,
    )
    parser.add_argument("--dry-run", action="store_true", help="試合を動かさず、決まった設定と出力先の予定だけを表示する")
    parser.add_argument("--debug", action="store_true", help="失敗時にstack traceを標準エラーへ表示")
    parser.add_argument("--team", default="", help="評価するチーム名（空欄なら一覧の先頭）")
    parser.add_argument("--opponent", default="", help="対戦相手名（空欄なら一覧の2番目）")
    parser.add_argument("--parameter", default="インテリジェンス", help="評価する選手パラメータ")
    parser.add_argument("--values", default="0,2750,5500", help="比較値（0～5500）。カンマ区切り")
    parser.add_argument("--matches", type=int, default=2, help="値ごとの試合数")
    parser.add_argument("--game-minutes", type=float, default=15.0, help="短時間評価の試合内分数")
    parser.add_argument("--full-match", action="store_true", help="90分終了まで評価")
    parser.add_argument("--wall-seconds", type=float, default=30.0, help="1試合の実時間上限。0で無制限")
    parser.add_argument("--processes", default="1", help="同時プロセス数。autoも指定可能")
    parser.add_argument("--max-processes", type=int, default=8, help="同時プロセスの安全上限")
    parser.add_argument("--cpu-limit", type=int, default=None, help="CPU演算枠の上限（10～100。省略時は共通設定）")
    parser.add_argument("--seed", type=int, default=72401, help="比較に共通使用する乱数シード")
    return parser


# {
#   責務: [_failure: 入力・実行の失敗を契約の形の結果にまとめる]
#   処理: [1: 終了コードから要約の文言を選ぶ; 2: 分類名と理由を一件のエラーにする]
#   引数: [rule: 分類名; code: 終了コード; reason: 理由]
#   戻り値: [CliResult: 失敗の結果]
# }
def _failure(rule: str, code: ExitCode, reason: str) -> CliResult:
    messages = {
        ExitCode.USAGE: "入力に誤りがあります",
        ExitCode.VALIDATION: "入力データが不正です",
    }
    return CliResult(
        COMMAND,
        code,
        {"message": messages.get(code, "AI評価を実行できませんでした"), "dry_run": False, "changed": 0},
        errors=[CliIssue("argument" if code == ExitCode.USAGE else "file", "", rule, reason)],
    )


# {
#   責務: [_dry_run_result: 計画と予定の出力先を、試合を動かさずに結果にまとめる]
#   処理: [1: 計画を作る; 2: 重ならない予定の出力先を決める（作らない）; 3: 要約と書かない旨の警告を作る]
#   引数: [args: 解析済みの引数]
#   戻り値: [CliResult: dry-runの結果（成功）]
#   エラー: [EvaluatorInputError: 入力の誤り（終了コード2）]
# }
def _dry_run_result(args: argparse.Namespace) -> CliResult:
    plan = _plan(args)
    json_path, csv_path = _free_output_paths(OUTPUT_DIR)
    summary = {
        "message": "AI評価の計画のみ（試合は動かさず、ファイルも書きません）",
        "dry_run": True,
        "changed": 0,
        "target_team": plan["target"]["name"],
        "opponent_team": plan["opponent"]["name"],
        "parameter": plan["parameter"],
        "values": plan["values"],
        "matches_per_value": len(plan["seeds"]),
        "jobs": len(plan["jobs"]),
        "process_count": plan["process_count"],
        "cpu_limit_percent": plan["cpu_limit_percent"],
    }
    warnings = [CliIssue("output", str(OUTPUT_DIR), "dry-run-no-output", "dry-runのためJSONとCSVは書きません")]
    artifacts = [
        {"path": str(json_path), "action": "would_modify"},
        {"path": str(csv_path), "action": "would_modify"},
    ]
    return CliResult(COMMAND, ExitCode.SUCCESS, summary, warnings=warnings, artifacts=artifacts)


# {
#   責務: [main: 引数から評価を実行するか計画だけを表示し、契約の終了コードを返す]
#   処理: [1: dry-runは計画だけ表示する; 2: 評価を実行する（JSON指定時は進行を標準エラーへ向ける）; 3: 入力の誤りは終了コード2、例外は分類して結果にする; 4: 結果を出力する]
#   引数: [argv: CLI引数（省略時はsys.argv）]
#   戻り値: [int: 0は成功、2は入力の誤り、1は入力データの不正、3は実行・保存の失敗]
#   副作用: [通常実行は試合を計算し、保存先フォルダにJSONとCSVを書く（dry-runは書かない）]
# }
def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    json_mode = bool(args.json)
    try:
        if args.dry_run:
            result = _dry_run_result(args)
            emit(result, json_mode=json_mode)
            return int(result.exit_code)
        redirect = contextlib.redirect_stdout(sys.stderr) if json_mode else contextlib.nullcontext()
        with redirect:
            report, json_path, csv_path = evaluate(args)
    except EvaluatorInputError as error:
        result = _failure(error.rule, ExitCode.USAGE, str(error))
    except KeyboardInterrupt:
        result = _failure("interrupted", ExitCode.EXECUTION, "中断されました（ファイルは変更していません）")
    except Exception as error:
        if args.debug:
            traceback.print_exc(file=sys.stderr)
        rule, code = classify_error(error)
        result = _failure(rule, code, f"{type(error).__name__}: {error}")
    else:
        result = CliResult(
            COMMAND,
            ExitCode.SUCCESS,
            {
                "message": "AI評価が終わりました",
                "dry_run": False,
                "changed": 2,
                "target_team": report["target_team"],
                "parameter": report["parameter"],
                "values": report["values"],
                "matches_per_value": report["matches_per_value"],
                "json_path": str(json_path),
                "csv_path": str(csv_path),
            },
            artifacts=[
                {"path": str(json_path), "action": "modified"},
                {"path": str(csv_path), "action": "modified"},
            ],
        )
        if json_mode:
            emit(result, json_mode=True)
        else:
            print(f"評価完了: {report['target_team']} / {report['parameter']}")
            for value, metrics in report["summary"].items():
                print(
                    f"  {value}: 支配率={metrics['possession_share'] * 100:.1f}% "
                    f"シュート={metrics['shots_for']:.2f} 密集率={metrics['crowded_player_ratio'] * 100:.1f}% "
                    f"完走={metrics['completed_matches']}/{metrics['evaluated_matches']}"
                )
            print(f"JSON: {json_path}")
            print(f"CSV : {csv_path}")
        return int(result.exit_code)
    emit(result, json_mode=json_mode)
    return int(result.exit_code)


if __name__ == "__main__":
    configure_console_streams()
    raise SystemExit(main())
