"""AI評価CLIの純粋な判定（入力の検査・計画・変換・集計）のPython参照結果をGodot検査用のfixtureとして書き出します。入力は合成データだけで、チーム原本は読みません。"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
from unittest.mock import patch

from scripts.core.performance_settings import PerformanceSettings
from scripts.core.stat_scale import PLAYER_STAT_MAX, PLAYER_STAT_MIN
from scripts.team.team_data import PLAYER_KEY_ALIASES
from scripts.tools import ai_evaluator
from scripts.tools.ai_evaluator import EvaluatorInputError
from scripts.tools.godot_team_editor_fixture import FIXTURE_ROOT

FORMAT = "kadocalcio.godot-ai-evaluator-fixture"
VERSION = 1
FIXTURE_NAME = "ai_evaluator_oracle.json"
FIXED_CPU_COUNT = 8
SYNTHETIC_TEAMS = ("合成チームA", "合成チームB", "合成チームC")
VALUE_CASES = ("0,2750,5500", " 10 , ,20", "", "abc", "-1", "5501", "1,x")
PROCESS_CASES = ("auto", "1", "4", "0", "x")
PARAMETER_CASES = ("インテリジェンス", "Intelligence", "存在しない能力")


# {
#   責務: [_synthetic_team: 試合を動かさずに判定を試す合成のチームを作ります]
#   処理: [1: 名前と先発2人・控え1人を作る; 2: 各選手の生データに既定の値を入れる]
#   引数: [name: チーム名]
#   戻り値: [dict: 選択データと同じ形のチーム（starters・bench・raw）]
# }
def _synthetic_team(name: str) -> dict:
    def record(number: int) -> dict:
        return {"name": f"選手{number}", "number": number, "raw": {"インテリジェンス": "2750", "スピード": "1000"}}

    return {
        "id": f"synthetic:{name}",
        "name": name,
        "short": name[:2],
        "starters": [record(1), record(2)],
        "bench": [record(12)],
    }


# {
#   責務: [_plan_namespace: 計画の関数に渡す引数の名前空間を作ります]
#   処理: [1: 既定値で全項目を入れる; 2: 引数の上書きを入れる]
#   引数: [overrides: 上書きする項目]
#   戻り値: [argparse.Namespace: --processes・--matches などを持つ引数]
# }
def _plan_namespace(**overrides: object) -> argparse.Namespace:
    values = {
        "team": "",
        "opponent": "",
        "parameter": "インテリジェンス",
        "values": "0,2750,5500",
        "matches": 2,
        "game_minutes": 15.0,
        "full_match": False,
        "wall_seconds": 30.0,
        "processes": "1",
        "max_processes": 8,
        "cpu_limit": 100,
        "seed": 72401,
    }
    values.update(overrides)
    return argparse.Namespace(**values)


# {
#   責務: [_error_case: 入力の関数を呼び、成功か分類名つきの誤りかを辞書にします]
#   処理: [1: 関数を呼ぶ; 2: 例外なら分類名と理由、無ければ値を入れる]
#   引数: [call: 呼ぶ関数（引数なし）]
#   戻り値: [dict: ok・value・rule]
# }
def _error_case(call) -> dict:
    try:
        return {"ok": True, "value": call(), "rule": ""}
    except EvaluatorInputError as error:
        return {"ok": False, "value": None, "rule": error.rule}


# {
#   責務: [_full_process_count: CPU上限で絞る前の要求された本数（Pythonの _plan の full_process_count と同じ式）を返します]
#   処理: [1: auto なら論理コア数から1を引いた数（0なら1）; 2: 数字なら要求の数; 3: 上限と仕事の数で絞り、1以上にする]
#   引数: [namespace: 計画の引数; job_count: 仕事の数]
#   戻り値: [int: 要求された本数]
# }
def _full_process_count(namespace: argparse.Namespace, job_count: int) -> int:
    if namespace.processes == "auto":
        return max(1, min(FIXED_CPU_COUNT - 1 or 1, namespace.max_processes, job_count))
    return max(1, min(int(namespace.processes), namespace.max_processes, job_count))


# {
#   責務: [_plan_case: 合成チームの一覧で計画を作り、判定に使う項目だけを辞書にします]
#   処理: [1: 発見の関数と端末の値を固定して計画を作る; 2: 計画の項目（値・種・仕事の数・目標時間・並列数）を取り出す]
#   引数: [namespace: 引数の名前空間]
#   戻り値: [dict: ok・rule・値・種・仕事数・目標時間・並列数・CPU上限]
# }
def _plan_case(namespace: argparse.Namespace) -> dict:
    choices = [_synthetic_team(name) for name in SYNTHETIC_TEAMS]
    settings = PerformanceSettings(cpu_limit_percent=100)
    with (
        patch.object(ai_evaluator, "discover_team_choices", return_value=choices),
        patch.object(ai_evaluator, "load_performance_settings", return_value=settings),
        patch.object(ai_evaluator.os, "cpu_count", return_value=FIXED_CPU_COUNT),
    ):
        case = _error_case(lambda: ai_evaluator._plan(namespace))
    if not case["ok"]:
        return {"ok": False, "rule": case["rule"], "input": vars(namespace)}
    plan = case["value"]
    return {
        "ok": True,
        "rule": "",
        "input": vars(namespace),
        "parameter": plan["parameter"],
        "values": plan["values"],
        "seeds": plan["seeds"],
        "jobs": len(plan["jobs"]),
        "target_game_time": plan["target_game_time"],
        "cpu_count": plan["cpu_count"],
        "cpu_limit_percent": plan["cpu_limit_percent"],
        "requested_process_count": _full_process_count(namespace, len(plan["jobs"])),
        "process_count": plan["process_count"],
        "duty_cycle": plan["duty_cycle"],
        "target_team": plan["target"]["name"],
        "opponent_team": plan["opponent"]["name"],
    }


# {
#   責務: [_variant_case: 選手パラメータの書き換えの結果（名前と生データ）を辞書にします]
#   処理: [1: 合成チームの先発に値を入れる; 2: 名前と先発の生データのパラメータを取り出す]
#   引数: [value: 比較値]
#   戻り値: [dict: 名前・先発1人目の値・控えの値]
# }
def _variant_case(value: int) -> dict:
    variant = ai_evaluator._with_parameter(_synthetic_team(SYNTHETIC_TEAMS[0]), "インテリジェンス", value)
    return {
        "name": variant["name"],
        "starter": variant["starters"][0]["raw"]["インテリジェンス"],
        "bench": variant["bench"][0]["raw"]["インテリジェンス"],
    }


# {
#   責務: [_stable_summary: Python版の集計を、同数の行動を名前順にした並びへ直して返します]
#   処理: [1: Python版の_aggregateで集計する; 2: 行動の平均を多い順、同数は名前の昇順に並べ直す（Python版の同数の順は集合の順で不定）]
#   引数: [rows: 合成の試合の行]
#   戻り値: [dict: 並べ直した集計結果]
# }
def _stable_summary(rows: list[dict]) -> dict:
    summary = ai_evaluator._aggregate(rows)
    averages = summary["average_command_counts"]
    summary["average_command_counts"] = dict(sorted(averages.items(), key=lambda item: (-item[1], item[0])))
    return summary


# {
#   責務: [_aggregate_rows: 合成の試合の行を集計し、判定に使う値を辞書にします]
#   処理: [1: 二試合分の行（指標・行動の回数・完了の有無）を作る]
#   引数: []
#   戻り値: [list[dict]: 合成の試合の行]
# }
def _aggregate_rows() -> list[dict]:
    def row(index: int, fulltime: bool) -> dict:
        metrics = {
            key: float(index + position)
            for position, key in enumerate(
                (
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
            )
        }
        metrics["command_counts"] = {"IDLE": index + 1, "WALK": 2}
        return {
            "value": 0,
            "status": "measured",
            "simulation": {"fulltime": fulltime, "elapsed_seconds": 1.5 + index},
            "metrics": metrics,
        }

    return [row(0, True), row(2, False)]


# {
#   責務: [document: AI評価CLIの判定のPython参照結果を一つの辞書にまとめます]
#   処理: [1: 入力の検査の例（値・並列数・パラメータ）を作る; 2: 計画の例を作る; 3: 書き換えと集計の例を作る]
#   引数: []
#   戻り値: [dict: fixtureの本体]
# }
def document() -> dict:
    parameter_aliases = {key: list(aliases) for key, aliases in PLAYER_KEY_ALIASES.items()}
    return {
        "format": FORMAT,
        "version": VERSION,
        "stat_min": PLAYER_STAT_MIN,
        "stat_max": PLAYER_STAT_MAX,
        "values": {text: _error_case(lambda text=text: ai_evaluator._parse_values(text)) for text in VALUE_CASES},
        "processes": {text: _error_case(lambda text=text: ai_evaluator._parse_processes(text)) for text in PROCESS_CASES},
        "parameters": {
            name: _error_case(lambda name=name: ai_evaluator._canonical_parameter(name)) for name in PARAMETER_CASES
        },
        "parameter_aliases": parameter_aliases,
        "synthetic_teams": list(SYNTHETIC_TEAMS),
        "plans": {
            "default": _plan_case(_plan_namespace(team=SYNTHETIC_TEAMS[0], opponent=SYNTHETIC_TEAMS[1])),
            "full_match_four_processes": _plan_case(
                _plan_namespace(
                    team=SYNTHETIC_TEAMS[0], opponent=SYNTHETIC_TEAMS[2], full_match=True, processes="4", matches=3
                )
            ),
            "unknown_team": _plan_case(_plan_namespace(team="存在しない")),
            "bad_matches": _plan_case(_plan_namespace(matches=0)),
            "bad_processes": _plan_case(_plan_namespace(processes="0")),
            "bad_value": _plan_case(_plan_namespace(values="6000")),
            "cpu_limit_halves_four_processes": _plan_case(
                _plan_namespace(team=SYNTHETIC_TEAMS[0], opponent=SYNTHETIC_TEAMS[1], processes="4", matches=3, cpu_limit=50)
            ),
            "cpu_limit_duty_one_process": _plan_case(
                _plan_namespace(team=SYNTHETIC_TEAMS[0], opponent=SYNTHETIC_TEAMS[1], processes="1", cpu_limit=50)
            ),
            "cpu_limit_three_processes": _plan_case(
                _plan_namespace(team=SYNTHETIC_TEAMS[0], opponent=SYNTHETIC_TEAMS[2], processes="3", matches=2, cpu_limit=50)
            ),
            "cpu_limit_eight_processes": _plan_case(
                _plan_namespace(
                    team=SYNTHETIC_TEAMS[0],
                    opponent=SYNTHETIC_TEAMS[1],
                    processes="8",
                    matches=3,
                    values="0,2750,5500",
                    cpu_limit=10,
                )
            ),
        },
        "variants": {str(value): _variant_case(value) for value in (0, 2750, 5500, 6000, -5)},
        "aggregate": {"rows": _aggregate_rows(), "summary": _stable_summary(_aggregate_rows())},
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


__all__ = ("FIXTURE_NAME", "document", "write_fixture")
