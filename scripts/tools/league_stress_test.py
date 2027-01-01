"""大規模リーグ負荷試験（90試合同時実行）を起動し、計測結果をJSONに保存する開発者ツール。

設定は「引数 > 環境変数（KADOKA_STRESS_*） > 既定値」の順に決めます。
--dry-run はゲームを起動せず、決まった設定と保存先だけを表示します。
"""

from __future__ import annotations

import argparse
import contextlib
import json
import os
import statistics
import sys
import time
import traceback
from collections import namedtuple
from datetime import datetime
from pathlib import Path
from typing import Callable, Mapping, Sequence

import pygame

from scripts.app.game_app import Game
from scripts.core.paths import PERFORMANCE_LOG_DIR
from scripts.tools.cli_atomic_write import atomic_write_text
from scripts.tools.cli_exit_code import ExitCode
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_parser import ContractArgumentParser
from scripts.tools.cli_render import configure_console_streams, emit
from scripts.tools.cli_result import CliResult


COMMAND = "league-stress-test"
DEFAULT_MATCHES = 90
DEFAULT_SPEED = 1
DEFAULT_SECONDS = 30.0
MIN_MATCHES = 2
MIN_SPEED = 1
MIN_SECONDS = 5.0
AUTO_CLOSE_DELAY = 5.0
LOG_DIR = PERFORMANCE_LOG_DIR

# {
#   責務: [StressSettings: 負荷試験の決まった設定と出力指定を運ぶ不変の記録]
#   フィールド: [matches: 試合数; speed: 表示する試合の速度倍率; seconds: 計測の上限秒; legacy_visible_update: 旧方式の表示更新を使うか; json_mode: 結果をJSONで出すか;
#     output: 結果JSONの追加出力先（無ければNone）; dry_run: 計画だけ表示するか; overwrite: --outputの既存ファイルを上書きするか]
#   副作用: [なし]
#   エラー: [なし]
#   補足: [名前付きタプルで表す。環境変数を読むのはresolve_settingsだけにする]
# }
StressSettings = namedtuple(
    "StressSettings",
    ["matches", "speed", "seconds", "legacy_visible_update", "json_mode", "output", "dry_run", "overwrite"],
)


# {
#   責務: [build_parser: 負荷試験の引数（共通引数と試合設定）を持つ解析器を作る]
#   処理: [1: 書込み系の共通引数を持つ解析器を作る; 2: 試合数・速度・計測秒・旧方式の表示更新を足す]
#   引数: []
#   戻り値: [ContractArgumentParser: 引数の解析器]
# }
def build_parser() -> ContractArgumentParser:
    parser = ContractArgumentParser(
        COMMAND,
        prog="python -m scripts.tools.league_stress_test",
        description="大規模リーグ負荷試験（90試合同時実行）を起動します。",
        dry_run_help="ゲームを起動せず、決まった設定と保存先の予定だけを表示する",
        overwrite_help="--outputの既存ファイルを上書きする",
    )
    parser.add_argument(
        "--matches", type=int, help=f"試合数（既定 {DEFAULT_MATCHES}、{MIN_MATCHES}未満は{MIN_MATCHES}）。環境変数より優先"
    )
    parser.add_argument(
        "--speed", type=int, help=f"表示する試合の速度（既定 {DEFAULT_SPEED}、{MIN_SPEED}未満は{MIN_SPEED}）。環境変数より優先"
    )
    parser.add_argument(
        "--seconds",
        type=float,
        help=f"計測の上限秒（既定 {DEFAULT_SECONDS:g}、{MIN_SECONDS:g}未満は{MIN_SECONDS:g}）。環境変数より優先",
    )
    parser.add_argument(
        "--legacy-visible-update",
        action="store_true",
        help="旧方式の表示更新を使う（環境変数 KADOKA_STRESS_LEGACY=1 と同じ）",
    )
    return parser


# {
#   責務: [_env_number: 環境変数の数値を指定の型で読む]
#   処理: [1: 未設定または空なら既定値; 2: 指定の型へ変換する（不正な値は例外のまま伝える）]
#   引数: [environ: 環境変数の対応表; name: 変数名; default: 既定値; cast: 変換関数]
#   戻り値: [int | float: 読んだ値または既定値]
# }
def _env_number(environ: Mapping[str, str], name: str, default, cast: Callable):
    raw = environ.get(name)
    if raw is None or raw == "":
        return default
    return cast(raw)


# {
#   責務: [resolve_settings: 引数・環境変数・既定値から、下限を適用した設定を決める]
#   処理: [1: 試合数・速度・秒を「引数 > 環境変数 > 既定値」で選ぶ; 2: 下限未満は下限にする; 3: 旧方式は引数があるか環境変数が1の時に有効にする]
#   引数: [args: build_parserで解析した引数; environ: 環境変数の対応表]
#   戻り値: [StressSettings: 実行の設定]
# }
def resolve_settings(args: argparse.Namespace, environ: Mapping[str, str]) -> StressSettings:
    matches = args.matches if args.matches is not None else _env_number(environ, "KADOKA_STRESS_MATCHES", DEFAULT_MATCHES, int)
    speed = args.speed if args.speed is not None else _env_number(environ, "KADOKA_STRESS_SPEED", DEFAULT_SPEED, int)
    seconds = (
        args.seconds if args.seconds is not None else _env_number(environ, "KADOKA_STRESS_SECONDS", DEFAULT_SECONDS, float)
    )
    legacy = bool(args.legacy_visible_update) or environ.get("KADOKA_STRESS_LEGACY", "0") == "1"
    return StressSettings(
        matches=max(MIN_MATCHES, matches),
        speed=max(MIN_SPEED, speed),
        seconds=max(MIN_SECONDS, seconds),
        legacy_visible_update=legacy,
        json_mode=bool(args.json),
        output=args.output,
        dry_run=bool(args.dry_run),
        overwrite=bool(args.overwrite),
    )


# {
#   責務: [_report: 進行や結果の一行を、JSON指定時は標準エラー、それ以外は標準出力へ書く]
#   処理: [1: 出力先を決める; 2: 一行を書いて即時に流す]
#   引数: [line: 書く一行; settings: 実行の設定]
#   戻り値: [None: 出力先へ書く]
# }
def _report(line: str, settings: StressSettings) -> None:
    print(line, flush=True, file=sys.stderr if settings.json_mode else sys.stdout)


# {
#   責務: [build_fixtures: 試合数ぶんの仮想の対戦表を作る]
#   処理: [1: 有効なチームが2つ未満なら例外にする; 2: 対戦の組を循環させて対戦表を作る; 3: 同じチームの組は次のチームへずらす]
#   引数: [game: リーグ状態と対戦候補を持つゲーム; match_count: 試合数]
#   戻り値: [list[dict]: 対戦表]
# }
def build_fixtures(game: Game, match_count: int) -> list[dict]:
    choices = list(game.team_choices)
    if len(choices) < 2:
        raise RuntimeError("90試合テストには有効なチームが2つ以上必要です")

    fixtures: list[dict] = []
    for index in range(match_count):
        home = choices[(index * 2) % len(choices)]
        away = choices[(index * 2 + 1) % len(choices)]
        if str(home["id"]) == str(away["id"]):
            away = choices[(index * 2 + 2) % len(choices)]
        fixtures.append(
            {
                "id": f"stress90:{index + 1:03d}",
                "year": game.league_manager.year,
                "league": "Aリーグ",
                "round": 1,
                "day": game.league_manager.day,
                "home_id": str(home["id"]),
                "away_id": str(away["id"]),
                "home_name": str(home["name"]),
                "away_name": str(away["name"]),
                "fixture_type": "REGULAR",
                "competition_label": "90試合同時実行テスト",
                "played": False,
                "home_score": None,
                "away_score": None,
                "watched": False,
            }
        )
    return fixtures


# {
#   責務: [NinetyMatchStressGame: 1試合を表示し残りを裏で同時に進めて、フレームと試合更新の時間を計測するゲーム]
#   フィールド: [_settings: 実行の設定; summary: 終了時に作った計測結果; log_path: 保存したJSONのパス（未保存ならNone）]
# }
class NinetyMatchStressGame(Game):
    # {
    #   責務: [__init__: 対戦表と計測の状態を作り、最初の試合を開始する]
    #   処理: [1: 保存を止めたリーグ状態を作る; 2: 対戦表と計測の変数を初期化する; 3: 最初の試合を開始し、表示の速度と更新方式を設定する; 4: 開始の一行を出す]
    #   引数: [settings: 実行の設定]
    #   戻り値: [None: ゲームを初期化する]
    # }
    def __init__(self, settings: StressSettings) -> None:
        super().__init__()
        self._settings = settings
        self.summary: dict = {}
        self.log_path: Path | None = None
        pygame.display.set_caption("カドカルチョ - 90試合同時実行テスト")

        # This run must not alter the user's league save.  The normal league
        # fixture/session code is used, but persistence is disabled in memory.
        self.league_manager.save = lambda: None
        self.league_manager.selected_leagues = {"Aリーグ"}
        self.league_manager.last_results = []
        self.league_manager.fixtures = build_fixtures(self, settings.matches)
        self.league_manager.watch_fixture_id = self.league_manager.fixtures[0]["id"]

        self._stress_started = time.perf_counter()
        self._last_report = self._stress_started
        self._completed_at: float | None = None
        self._session_errors: list[str] = []
        self._session_result_count = 0
        self._summary_written = False
        self._last_frame_started_at = time.perf_counter()
        self._playing_frame_intervals: list[float] = []
        self._postmatch_frame_intervals: list[float] = []
        self._draw_times: list[float] = []
        self._match_update_times: list[float] = []
        self._league_poll_times: list[float] = []

        self.start_league_fixture(self.league_manager.fixtures[0])
        self.match.speed_multiplier = settings.speed
        if settings.legacy_visible_update:
            self.visible_simulation.advance = lambda match, dt: match.update(dt) or 0
        self._original_visible_advance = self.visible_simulation.advance
        self.visible_simulation.advance = self._timed_visible_advance
        session = self.league_simulation_session
        workers = session.worker_count if session is not None else 0
        waves = session.estimated_waves if session is not None else 0
        memory_gb = session.available_memory_gb if session is not None else 0.0
        _report(
            "STRESS90_START "
            + json.dumps(
                {
                    "total_matches": settings.matches,
                    "rendered_matches": 1,
                    "headless_matches": settings.matches - 1,
                    "visible_speed": settings.speed,
                    "workers": workers,
                    "estimated_waves": waves,
                    "available_memory_gb": round(memory_gb, 2),
                },
                ensure_ascii=False,
            ),
            settings,
        )

    # {
    #   責務: [update_league_simulations: 裏の試合の進み具合を集計し、終了・上限の判定をする]
    #   処理: [1: 裏の試合の進み具合を記録する; 2: 5秒ごとに進捗を出す; 3: 全試合の終了で結果を書く; 4: 終了後の待ちや計測上限で止める]
    #   引数: []
    #   戻り値: [None: ゲームの状態を更新する]
    # }
    def update_league_simulations(self) -> None:
        settings = self._settings
        poll_started = time.perf_counter()
        previous_session = self.league_simulation_session
        super().update_league_simulations()
        self._league_poll_times.append(time.perf_counter() - poll_started)
        if previous_session is not None and self.league_simulation_session is None:
            self._session_errors.extend(previous_session.errors)
            self._session_result_count += len(previous_session.results)

        now = time.perf_counter()
        if now - self._last_report >= 5.0:
            self._last_report = now
            session = self.league_simulation_session
            statuses = list(session.live_status.values()) if session is not None else []
            minutes = [int(status.get("minute", 0)) for status in statuses]
            _report(
                "STRESS90_PROGRESS "
                + json.dumps(
                    {
                        "elapsed_seconds": round(now - self._stress_started, 1),
                        "visible_minute": min(90, int(self.match.game_time // 60)),
                        "headless_minute_min": min(minutes) if minutes else 90,
                        "headless_minute_max": max(minutes) if minutes else 90,
                        "headless_batches_completed": session.completed if session is not None else settings.matches - 1,
                        "headless_matches_completed": session.display_completed
                        if session is not None
                        else settings.matches - 1,
                    },
                    ensure_ascii=False,
                ),
                settings,
            )

        all_done = self.match.state == "FULLTIME" and self.league_match_finalized and self.league_simulation_session is None
        if all_done and self._completed_at is None:
            self._completed_at = now
            self._write_summary(timed_out=False)
        if self._completed_at is not None and now - self._completed_at >= AUTO_CLOSE_DELAY:
            self.running = False
        elif now - self._stress_started >= settings.seconds:
            self._write_summary(timed_out=True)
            if self.league_simulation_session is not None:
                self.league_simulation_session.cancel()
                self.league_simulation_session = None
            self.running = False

    # {
    #   責務: [_timed_visible_advance: 表示する試合の更新時間を記録しながら本来の更新を呼ぶ]
    #   処理: [1: 開始時刻を取る; 2: 本来の更新を呼ぶ; 3: 経過時間を記録する]
    #   引数: [match: 更新する試合; dt: 経過秒]
    #   戻り値: [int: 本来の更新の戻り値]
    # }
    def _timed_visible_advance(self, match, dt: float) -> int:
        started = time.perf_counter()
        result = self._original_visible_advance(match, dt)
        self._match_update_times.append(time.perf_counter() - started)
        return result

    # {
    #   責務: [draw: 描画時間とフレーム間隔を試合の状態ごとに記録する]
    #   処理: [1: 前フレームからの間隔を取る; 2: 描画時間を計る; 3: 試合の状態に応じて間隔を振り分ける]
    #   引数: []
    #   戻り値: [None: 描画して記録する]
    # }
    def draw(self) -> None:
        frame_started = time.perf_counter()
        interval = frame_started - self._last_frame_started_at
        self._last_frame_started_at = frame_started
        state_before_draw = self.match.state
        started = time.perf_counter()
        super().draw()
        self._draw_times.append(time.perf_counter() - started)
        if state_before_draw == "PLAYING":
            self._playing_frame_intervals.append(interval)
        else:
            self._postmatch_frame_intervals.append(interval)

    # {
    #   責務: [_timing_summary: 時間の列を件数・平均・95/99パーセンタイル・最大・閾値超えの件数にまとめる]
    #   処理: [1: 空なら全て0を返す; 2: 昇順に並べて各値を求める; 3: 閾値（33msと50ms）を超えた件数を数える]
    #   引数: [samples: 秒単位の時間の列]
    #   戻り値: [dict: 計測の要約（ミリ秒）]
    # }
    @staticmethod
    def _timing_summary(samples: list[float]) -> dict[str, float | int]:
        if not samples:
            return {
                "samples": 0,
                "average_ms": 0.0,
                "p95_ms": 0.0,
                "p99_ms": 0.0,
                "max_ms": 0.0,
                "over_33ms": 0,
                "over_50ms": 0,
            }
        ordered = sorted(samples)

        def percentile(ratio):
            # 順序付き配列から、割合ratioに当たる値を選ぶ
            return ordered[min(len(ordered) - 1, int((len(ordered) - 1) * ratio))]

        return {
            "samples": len(samples),
            "average_ms": round(statistics.fmean(samples) * 1000.0, 3),
            "p95_ms": round(percentile(0.95) * 1000.0, 3),
            "p99_ms": round(percentile(0.99) * 1000.0, 3),
            "max_ms": round(max(samples) * 1000.0, 3),
            "over_33ms": sum(value > 0.033334 for value in samples),
            "over_50ms": sum(value > 0.050 for value in samples),
        }

    # {
    #   責務: [_write_summary: 計測結果を一度だけ作り、表示と保存先のJSONへ出す]
    #   処理: [1: 二度目以降は何もしない; 2: 試合の集計と計測の要約を作る; 3: 結果を表示し、保存先へ原子的に書く]
    #   引数: [timed_out: 計測の上限で止めたか]
    #   戻り値: [None: summaryとlog_pathを設定し、ファイルを書く]
    #   副作用: [LOG_DIR配下にJSONを作る]
    # }
    def _write_summary(self, *, timed_out: bool) -> None:
        if self._summary_written:
            return
        self._summary_written = True
        settings = self._settings
        played = [fixture for fixture in self.league_manager.fixtures if fixture.get("played")]
        watched = [fixture for fixture in played if fixture.get("watched")]
        headless = [fixture for fixture in played if not fixture.get("watched")]
        summary = {
            "measurement_limit_reached": timed_out,
            "configured_matches": settings.matches,
            "configured_speed": settings.speed,
            "legacy_visible_update": settings.legacy_visible_update,
            "elapsed_seconds": round(time.perf_counter() - self._stress_started, 3),
            "played_matches": len(played),
            "rendered_matches": len(watched),
            "headless_matches": len(headless),
            "unplayed_matches": settings.matches - len(played),
            "worker_results": self._session_result_count,
            "errors": self._session_errors,
            "rendered_score": (
                f"{watched[0]['home_name']} {watched[0]['home_score']}-{watched[0]['away_score']} {watched[0]['away_name']}"
                if watched
                else "not completed"
            ),
            "playing_frame_interval": self._timing_summary(self._playing_frame_intervals),
            "postmatch_frame_interval": self._timing_summary(self._postmatch_frame_intervals),
            "draw_time": self._timing_summary(self._draw_times),
            "match_update_time": self._timing_summary(self._match_update_times),
            "league_poll_time": self._timing_summary(self._league_poll_times),
        }
        self.summary = summary
        _report("STRESS90_RESULT " + json.dumps(summary, ensure_ascii=False), settings)
        LOG_DIR.mkdir(parents=True, exist_ok=True)
        stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
        output = LOG_DIR / f"league_stress_{settings.matches}_{stamp}.json"
        atomic_write_text(output, json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf-8")
        self.log_path = output
        _report(f"STRESS90_LOG {output}", settings)


# {
#   責務: [_output_problem: --outputが書けない指定（フォルダ・上書き禁止の既存ファイル）かを、実行の前に調べる]
#   処理: [1: 指定が無ければ問題なし; 2: フォルダは拒否; 3: 親フォルダが無ければ拒否（計測の前に分かるように）; 4: 既存ファイルは--overwriteが無ければ拒否]
#   引数: [settings: 実行の設定]
#   戻り値: [CliIssue | None: 問題があればその内容]
# }
def _output_problem(settings: StressSettings) -> CliIssue | None:
    if not settings.output:
        return None
    path = Path(settings.output)
    if path.is_dir():
        return CliIssue("output", str(path), "output-is-directory", "ファイルを指定してください")
    if not path.parent.is_dir():
        return CliIssue("output", str(path), "output-parent-missing", "保存先の親フォルダが存在しません")
    if path.exists() and not settings.overwrite:
        return CliIssue("output", str(path), "output-exists", "上書きするには--overwriteを指定してください")
    return None


# {
#   責務: [_usage: 出力先の誤りを、ゲームを起動せずに使い方の誤り（終了コード2）として報告する]
#   処理: [1: 誤りの結果を作る; 2: 指定の形式で出力する]
#   引数: [settings: 実行の設定; issue: 見つかった誤り]
#   戻り値: [int: 終了コード2]
# }
def _usage(settings: StressSettings, issue: CliIssue) -> int:
    result = CliResult(COMMAND, ExitCode.USAGE, {"message": "出力先の指定に誤りがあります"}, errors=[issue])
    emit(result, json_mode=settings.json_mode)
    return int(ExitCode.USAGE)


# {
#   責務: [_settings_error: 環境変数の誤り（数値にできない値など）を、ゲームを起動せずに使い方の誤り（終了コード2）として報告する]
#   処理: [1: 誤りの結果を作る; 2: 指定の形式（--jsonならJSON）で出力する]
#   引数: [json_mode: JSONで出力するか; error: 環境変数を読んだ時のValueError]
#   戻り値: [int: 終了コード2]
# }
def _settings_error(json_mode: bool, error: ValueError) -> int:
    issue = CliIssue("argument", "", "invalid-environment", f"{type(error).__name__}: {error}")
    result = CliResult(COMMAND, ExitCode.USAGE, {"message": "環境変数の指定に誤りがあります"}, errors=[issue])
    emit(result, json_mode=json_mode)
    return int(ExitCode.USAGE)


# {
#   責務: [_execution_failure: ゲームの生成・実行・既定ログ保存の例外を、実行失敗として報告する。診断ログが残っていれば部分成功にする]
#   処理: [1: --debug指定時だけstack traceを標準エラーへ出す; 2: 保存済みの診断ログがあればartifactsに入れ終了コード4にする; 3: 無ければ終了コード3にする; 4: 指定の形式で出力する]
#   引数: [settings: 実行の設定; error: 捕まえた例外; debug: --debugの指定; game: 作れたゲーム（生成前の失敗ならNone）]
#   戻り値: [int: 診断ログが残っていれば4（ExitCode.PARTIAL）、無ければ3（ExitCode.EXECUTION）]
#   副作用: [標準出力へ結果を出す。診断ログは既にLOG_DIRへ保存済み]
# }
def _execution_failure(settings: StressSettings, error: Exception, debug: bool, game=None) -> int:
    if debug:
        traceback.print_exception(error, file=sys.stderr)
    log_path = game.log_path if game is not None else None
    artifacts = [{"path": str(log_path), "action": "modified"}] if log_path else []
    issue = CliIssue("file", str(log_path or ""), "run-failed", f"{type(error).__name__}: {error}")
    if log_path:
        # 診断ログを書いたので一部を変更した後の失敗（契約の終了コード4）。
        code = ExitCode.PARTIAL
        message = "負荷試験の実行に失敗しました（診断ログは残っています）"
    else:
        code = ExitCode.EXECUTION
        message = "負荷試験の実行に失敗しました"
    result = CliResult(
        COMMAND,
        code,
        {"message": message, "changed": len(artifacts)},
        errors=[issue],
        artifacts=artifacts,
    )
    emit(result, json_mode=settings.json_mode)
    return int(code)


# {
#   責務: [_plan: ゲームを起動せず、決まった設定と保存先の予定だけを表示する]
#   処理: [1: 設定の要約を作る; 2: --outputは書かない旨を警告にする; 3: 結果を出力する]
#   引数: [settings: 実行の設定]
#   戻り値: [int: 0]
# }
def _plan(settings: StressSettings) -> int:
    summary = {
        "message": "負荷試験の計画のみ（ゲームは起動しません）",
        "dry_run": True,
        "changed": 0,
        "matches": settings.matches,
        "speed": settings.speed,
        "seconds": settings.seconds,
        "legacy_visible_update": settings.legacy_visible_update,
        "log_dir": str(LOG_DIR),
    }
    warnings = (
        [CliIssue("output", settings.output, "dry-run-no-output", "dry-runのため結果ファイルは書きません")]
        if settings.output
        else []
    )
    emit(CliResult(COMMAND, ExitCode.SUCCESS, summary, warnings=warnings), json_mode=settings.json_mode)
    return 0


# {
#   責務: [_finish: 負荷試験の結果を出力する。時間切れは警告にして終了コードは0のままにする]
#   処理: [1: 上限で止まったかを警告にする; 2: JSON指定なら要約と保存先を出す; 3: 人向けは従来の表示だけにする]
#   引数: [settings: 実行の設定; game: 終えたゲーム（summaryとlog_pathを持つ）]
#   戻り値: [int: 0]
# }
def _finish(settings: StressSettings, game) -> int:
    summary = dict(game.summary)
    if not settings.json_mode:
        return 0
    warnings = []
    if summary.get("measurement_limit_reached"):
        warnings.append(
            CliIssue("file", str(game.log_path or ""), "measurement-limit-reached", "計測の上限時間で打ち切りました")
        )
    artifacts = [{"path": str(game.log_path), "action": "modified"}] if game.log_path else []
    if settings.output:
        artifacts.append({"path": settings.output, "action": "modified"})
    result_summary = {
        "message": "負荷試験が終わりました",
        "dry_run": False,
        "changed": len(artifacts),
        "played_matches": summary.get("played_matches", 0),
        "rendered_matches": summary.get("rendered_matches", 0),
        "headless_matches": summary.get("headless_matches", 0),
        "measurement_limit_reached": summary.get("measurement_limit_reached", False),
        "elapsed_seconds": summary.get("elapsed_seconds", 0.0),
    }
    emit(CliResult(COMMAND, ExitCode.SUCCESS, result_summary, warnings=warnings, artifacts=artifacts), json_mode=True)
    return 0


# {
#   責務: [_execute_game: ゲームを作って実行し、必ず結果を書く。JSON指定時は標準出力の診断を標準エラーへ向ける]
#   処理: [1: JSON指定なら標準出力を標準エラーへ向ける; 2: ゲームを作ったら作成済みの一覧へ入れ、呼出し元が例外後も診断ログを見られるようにする; 3: ゲームを実行する; 4: 終了時に結果が無ければ時間切れとして書く]
#   引数: [settings: 実行の設定; game_factory: ゲームを作る関数（省略時はNinetyMatchStressGame）; created: 作れたゲームを入れる一覧（例外後も残る）]
#   戻り値: [object: 終えたゲーム（summaryとlog_pathを持つ）]
#   エラー: [Exception: 生成・実行・結果保存の例外はそのまま伝える（呼出し元が終了コード3か4にする）]
# }
def _execute_game(settings: StressSettings, game_factory: Callable | None, created: list):
    redirect = contextlib.redirect_stdout(sys.stderr) if settings.json_mode else contextlib.nullcontext()
    with redirect:
        game = (game_factory or NinetyMatchStressGame)(settings)
        created.append(game)
        try:
            game.run()
        finally:
            if not game._summary_written:
                game._write_summary(timed_out=True)
    return game


# {
#   責務: [_output_failure: 計測後の--outputの書込み失敗を、実行失敗（終了コード3）として報告する]
#   処理: [1: 保存済みの計測結果（LOG_DIR）をartifactsに残す; 2: 書けなかった--outputはartifactsに入れない; 3: 人向けとJSONの両方で同じ終了コードを返す]
#   引数: [settings: 実行の設定; game: 終えたゲーム（log_pathを持つ）; error: 書込みで起きたOSError]
#   戻り値: [int: 終了コード3（ExitCode.EXECUTION）]
#   副作用: [標準出力へ結果を出す]
# }
def _output_failure(settings: StressSettings, game, error: OSError) -> int:
    artifacts = [{"path": str(game.log_path), "action": "modified"}] if game.log_path else []
    issue = CliIssue("output", str(settings.output), "output-write-failed", f"{type(error).__name__}: {error}")
    result = CliResult(
        COMMAND,
        ExitCode.EXECUTION,
        {"message": "計測は終わりましたが、--outputへ書けませんでした", "changed": len(artifacts)},
        errors=[issue],
        artifacts=artifacts,
    )
    emit(result, json_mode=settings.json_mode)
    return int(ExitCode.EXECUTION)


# {
#   責務: [main: 引数と環境変数から設定を決め、負荷試験を実行するか計画だけを表示する]
#   処理: [1: 引数を解析して設定を決める（環境変数の誤りは終了コード2）; 2: 出力先の誤りは起動前に終了コード2にする; 3: dry-runは計画だけ表示する;
#     4: ゲームを実行し、必ず結果を書く（例外は終了コード3）; 5: 結果を出力する]
#   引数: [argv: CLI引数（省略時はsys.argv）; game_factory: 設定を受けてゲームを作る関数（試験の差し替え点。省略時はNinetyMatchStressGame）]
#   戻り値: [int: 0は完了（時間切れを含む）、2は使い方の誤り、3は実行・--outputの書込み失敗（ファイル未変更）、4は診断ログを残した実行失敗（部分成功）]
#   副作用: [実行時はゲームを起動し、LOG_DIRにJSONを書く。--outputの指定があれば同じ内容を書く]
# }
def main(argv: Sequence[str] | None = None, *, game_factory: Callable | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        settings = resolve_settings(args, os.environ)
    except ValueError as error:
        return _settings_error(bool(args.json), error)
    issue = _output_problem(settings)
    if issue is not None:
        return _usage(settings, issue)
    if settings.dry_run:
        return _plan(settings)
    created: list = []
    try:
        game = _execute_game(settings, game_factory, created)
    except Exception as error:
        # 作れたゲームがあれば、保存済みの診断ログの場所を失敗の結果へ渡す。
        return _execution_failure(settings, error, debug=bool(args.debug), game=created[0] if created else None)
    if settings.output:
        try:
            atomic_write_text(
                Path(settings.output), json.dumps(game.summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
            )
        except OSError as error:
            return _output_failure(settings, game, error)
    return _finish(settings, game)


if __name__ == "__main__":
    configure_console_streams()
    raise SystemExit(main())
