"""Godot版リーグ評価CLIの集計・CSV・小数表記・入力検査のPython参照結果をfixtureとして書き出します。試合は動かさず、合成の試合行だけを使います。チーム原本は読みません。"""

from __future__ import annotations

import argparse
import json
import tempfile
from collections import Counter
from pathlib import Path

from scripts.core.match_telemetry import INACTIVE_COMMANDS
from scripts.core.team_telemetry import TeamTelemetry
from scripts.tools.cli_failure import CliFailure
from scripts.tools.developer_league_evaluator import _check_processes
from scripts.tools.godot_team_editor_fixture import FIXTURE_ROOT
from scripts.tools.league_evaluation_report import build_summary, write_csv_reports

FORMAT = "kadocalcio.godot-league-evaluator-fixture"
VERSION = 1
FIXTURE_NAME = "league_evaluator_oracle.json"
PROCESS_CASES = ("auto", "1", "4", "0", "-1", "x", " 4")
FLOAT_CASES = (55.0, 0.5, 0.25, 0.1, 1 / 3, 0.30000000000000004, 8.0, 12.5, 2 / 3, 100.0, 0.0)


# {
#   責務: [_row: 合成の試合の行を一件作ります（試合経路が記録する項目と同じ名前）]
#   処理: [1: 試合ID・チーム・得点・シュート・支配率・時間を入れる; 2: 完走と評価の失敗の印を入れる]
#   引数: [fixture_id: 試合ID; home: ホームのID; away: アウェイのID; home_score: ホームの得点; away_score: アウェイの得点; fulltime: 完走か; failed: 評価の失敗か]
#   戻り値: [dict: 試合の行]
# }
def _row(
    fixture_id: str, home: str, away: str, home_score: int, away_score: int, *, fulltime: bool = True, failed: bool = False
) -> dict:
    names = {"a": "合成A", "b": "合成B", "c": "合成C"}
    return {
        "fixture_id": fixture_id,
        "year": 1,
        "day": 1,
        "league": "合成リーグ",
        "tournament": "",
        "round": 1,
        "fixture_type": "REGULAR",
        "competition_label": "",
        "home_id": home,
        "away_id": away,
        "home_name": names[home],
        "away_name": names[away],
        "home_score": home_score,
        "away_score": away_score,
        "home_shots": 5 + home_score,
        "away_shots": 4 + away_score,
        "home_possession": 55.0,
        "away_possession": 45.0,
        "goal_scorers": [],
        "engine_steps": 120,
        "wall_seconds": 0.0,
        "fulltime": fulltime,
        "evaluation_failed": failed,
    }


# {
#   責務: [_team_telemetry: 行動の並びから、試合経路が記録するチームの観測の辞書をPython版の集計で作ります]
#   処理: [1: 行動の並びをCounterにする（最初に現れた順を保つ）; 2: 件数・混雑・横幅・奪取などを合成の値で入れる; 3: TeamTelemetry.as_dict で辞書にする]
#   引数: [commands: 行動名の並び（一人一回の観測）; crowded: 混雑の人数; width: 横幅の合計; takeaways: 奪取; turnovers: 失い; ball: ボールまでの距離の合計]
#   戻り値: [dict: 観測の辞書（command_counts ほか）]
# }
def _team_telemetry(commands: list[str], *, crowded: int, width: float, takeaways: int, turnovers: int, ball: float) -> dict:
    samples = len(commands)
    return TeamTelemetry(
        command_counts=Counter(commands),
        player_samples=samples,
        active_samples=sum(1 for command in commands if command not in INACTIVE_COMMANDS),
        nearest_teammate_total=1.25 * samples,
        nearest_teammate_samples=samples,
        crowded_player_samples=crowded,
        team_width_total=width,
        team_shape_samples=2,
        ball_distance_total=ball,
        ball_distance_samples=samples,
        takeaways=takeaways,
        turnovers=turnovers,
    ).as_dict()


# {
#   責務: [_telemetry_rows: 行動・混雑・体力の欄を0でない値で持つ、合成の試合の行の一覧を返します（計測欄の集計の検査に使います）]
#   処理: [1: 同数の行動を含む並びを作り、最初に現れた順の違いを検査に入れる; 2: 割り切れない小数の体力を入れる; 3: 計測欄を持たない失敗の行を一件混ぜる]
#   引数: []
#   戻り値: [list[dict]: 試合の行]
# }
def _telemetry_rows() -> list[dict]:
    first = _row("t1", "a", "b", 2, 1)
    first.update(
        {
            "wall_seconds": 0.0,
            "home_telemetry": _team_telemetry(
                ["待機", "守備", "待機", "守備", "パス", "ドリブル", "ドリブル", "パス"],
                crowded=3,
                width=61.5,
                takeaways=2,
                turnovers=1,
                ball=812.25,
            ),
            "away_telemetry": _team_telemetry(
                ["パス", "シュート", "パス", "待機", "守備", "待機", "守備"],
                crowded=2,
                width=48.0,
                takeaways=1,
                turnovers=2,
                ball=640.5,
            ),
            "home_remaining_stamina": 0.71,
            "away_remaining_stamina": 0.63,
        }
    )
    second = _row("t2", "b", "c", 0, 0)
    second.update(
        {
            "home_telemetry": _team_telemetry(
                ["待機", "待機", "守備", "パス"],
                crowded=1,
                width=30.25,
                takeaways=0,
                turnovers=3,
                ball=415.75,
            ),
            "away_telemetry": _team_telemetry(
                ["守備", "パス", "待機", "ドリブル", "パス"],
                crowded=4,
                width=77.125,
                takeaways=3,
                turnovers=0,
                ball=901.0,
            ),
            "home_remaining_stamina": 1 / 3,
            "away_remaining_stamina": 0.9,
        }
    )
    third = _row("t3", "c", "a", 1, 3)
    third.update(
        {
            "home_telemetry": _team_telemetry(
                ["シュート", "守備", "守備", "待機", "パス", "待機"],
                crowded=2,
                width=55.5,
                takeaways=1,
                turnovers=1,
                ball=700.125,
            ),
            "away_telemetry": _team_telemetry(
                ["待機", "待機", "パス", "パス", "ドリブル"],
                crowded=0,
                width=40.0,
                takeaways=2,
                turnovers=2,
                ball=520.0,
            ),
            "home_remaining_stamina": 0.55,
            "away_remaining_stamina": 2 / 3,
        }
    )
    failed = _row("t4", "b", "a", 0, 2, fulltime=False, failed=True)
    return [first, second, third, failed]


# {
#   責務: [_rows: 集計の検査に使う合成の試合の行の一覧を返します]
#   処理: [1: 勝ち・負け・引き分け・失敗の試合を混ぜた行を作る]
#   引数: []
#   戻り値: [list[dict]: 試合の行]
# }
def _rows() -> list[dict]:
    return [
        _row("f1", "a", "b", 2, 1),
        _row("f2", "b", "c", 0, 0),
        _row("f3", "c", "a", 1, 3),
        _row("f4", "a", "c", 1, 1),
        _row("f5", "b", "a", 0, 2, fulltime=False, failed=True),
    ]


# {
#   責務: [_csv_texts: Python版のCSV書出しの中身を、一時フォルダで作って文字列として返します]
#   処理: [1: 一時フォルダへ三つのCSVを書く; 2: BOMを含む文字列として読む]
#   引数: [rows: 試合の行]
#   戻り値: [dict: team_summary・commands・performance のCSV全文]
# }
def _csv_texts(rows: list[dict]) -> dict:
    with tempfile.TemporaryDirectory(prefix="league-evaluator-csv-") as folder:
        root = Path(folder)
        write_csv_reports(root, rows)
        return {
            "team_summary": (root / "team_summary.csv").read_bytes().decode("utf-8"),
            "commands": (root / "commands.csv").read_bytes().decode("utf-8"),
            "performance": (root / "performance.csv").read_bytes().decode("utf-8"),
        }


# {
#   責務: [_process_cases: --processes の検査の結果（受け入れたか）を値ごとに作ります]
#   処理: [1: 各値を検査関数に通す; 2: 誤りは受け入れない（真偽）として記録する]
#   引数: []
#   戻り値: [dict: 値から受け入れたかの真偽]
# }
def _process_cases() -> dict:
    cases: dict = {}
    for text in PROCESS_CASES:
        try:
            _check_processes(text)
            cases[text] = True
        except CliFailure:
            cases[text] = False
    return cases


# {
#   責務: [document: Godot検査用の参照結果（集計・CSV・小数表記・--processes の検査）をまとめます]
#   処理: [1: 合成の行から集計とCSVを作る; 2: 小数表記の参照（repr）を作る; 3: --processes の受け入れを作る]
#   引数: []
#   戻り値: [dict: fixtureの本体]
# }
def document() -> dict:
    rows = _rows()
    telemetry_rows = _telemetry_rows()
    seasons = [{"year": 1, "leagues": {}, "promotion_events": []}]
    return {
        "format": FORMAT,
        "version": VERSION,
        "rows": rows,
        "seasons": seasons,
        "summary": build_summary(rows, seasons, status="completed", elapsed_seconds=0.0),
        "csv": _csv_texts(rows),
        "telemetry_rows": telemetry_rows,
        "telemetry_summary": build_summary(telemetry_rows, seasons, status="completed", elapsed_seconds=0.0),
        "telemetry_csv": _csv_texts(telemetry_rows),
        "py_float": [{"value": value, "text": repr(value)} for value in FLOAT_CASES],
        "processes": _process_cases(),
    }


# {
#   責務: [write_fixture: 参照結果を隔離用のfixtureフォルダへ書き出します]
#   処理: [1: 保存先フォルダを作る; 2: 参照結果をJSONにして書く; 3: 保存先のパスを返す]
#   引数: []
#   戻り値: [Path: 書き出したfixtureのパス]
#   副作用: [fixtureフォルダにJSONを書きます（既存の同名ファイルは置き換えます）]
# }
def write_fixture() -> Path:
    FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
    output = FIXTURE_ROOT / FIXTURE_NAME
    output.write_text(json.dumps(document(), ensure_ascii=False, indent=1, allow_nan=False) + "\n", encoding="utf-8")
    return output


# {
#   責務: [main: fixtureを書き出し、保存先のパスを表示します（手作業の確認用）]
#   処理: [1: 引数を解釈する（今は引数なし）; 2: fixtureを書く; 3: パスを表示する]
#   引数: [argv: 引数（省略時はsys.argv）]
#   戻り値: [int: 0]
#   副作用: [fixtureフォルダにJSONを書きます]
# }
def main(argv: list[str] | None = None) -> int:
    argparse.ArgumentParser(description=__doc__).parse_args(argv)
    print(write_fixture())
    return 0


__all__ = ("FIXTURE_NAME", "document", "write_fixture")


if __name__ == "__main__":
    raise SystemExit(main())
