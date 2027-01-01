"""裏試合の並列数・CPU割合・計算モード・他会場速報の表示規則のPython参照値を、Godot検査用のfixtureとして書き出します。

Pythonの関数をそのまま呼んで期待値を作るため、Godot側の式が違えば検査が失敗します。
CPU数だけは実機に依存しないよう、os.cpu_countを各場合ごとに差し替えて求めます。
"""

from __future__ import annotations

import json
from pathlib import Path
from unittest.mock import patch

from scripts.core.paths import USER_LOG_DIR
from scripts.core.performance_settings import (
    LEAGUE_SIMULATION_MODES,
    limited_worker_count,
    normalize_cpu_limit,
    worker_duty_cycle,
)
from scripts.league.league_live_view import (
    clamp_other_match_scroll,
    merged_live_results,
    other_match_max_scroll,
    visible_other_matches,
)
from scripts.league.league_worker_budget import recommended_worker_count

FIXTURE_ROOT = USER_LOG_DIR / "godot" / "league_parallel"
FIXTURE_NAME = "league_parallel_oracle.json"
FORMAT_NAME = "kadocalcio.league-parallel-oracle"
FORMAT_VERSION = 1
GIB = 1024**3
MIB = 1024**2


# {
#   責務: [budget_case: 並列数の1場合を、Pythonの式で期待値にします]
#   処理: [1: os.cpu_countを論理コア数に差し替え、CPU上限なし（100）でrecommended_worker_countを求める（Pythonのsessionと同じ）; 2: CPU上限をlimited_worker_countで1回だけ掛けて並列数を求める; 3: 稼働割合を求める]
#   引数: [tasks: 試合数; logical: 論理コア数; available: 空きメモリのバイト数; cpu_limit: CPU上限の割合; reserve: 画面用の1コアを残すか]
#   戻り値: [dict: 入力と、full_budget・workers・duty_cycleの期待値]
# }
def budget_case(tasks: int, logical: int, available: int, cpu_limit: int, reserve: bool) -> dict:
    with patch("os.cpu_count", return_value=logical):
        full = recommended_worker_count(tasks, reserve_for_ui=reserve, available_memory=available)
    workers = limited_worker_count(full, cpu_limit)
    return {
        "tasks": tasks,
        "logical_cores": logical,
        "available_memory": available,
        "cpu_limit": cpu_limit,
        "reserve_for_ui": reserve,
        "full_budget": full,
        "workers": workers,
        "duty_cycle": worker_duty_cycle(full, cpu_limit, workers),
    }


# {
#   責務: [build_budget_cases: 並列数の検査の場合を作ります（上限・メモリ不足・1コア・観戦中の余力を含む）]
#   処理: [1: 論理コア数・メモリ・CPU上限・課題数の組を並べる; 2: 各組をPythonの式で求める]
#   引数: []
#   戻り値: [list[dict]: budget_caseの配列]
# }
def build_budget_cases() -> list[dict]:
    combos = [
        (12, 4, 8 * GIB, 100, False),
        (12, 4, 8 * GIB, 100, True),
        (12, 4, 8 * GIB, 50, False),
        (12, 8, 16 * GIB, 100, True),
        (12, 16, 32 * GIB, 100, True),
        (12, 16, 32 * GIB, 25, False),
        (12, 32, 64 * GIB, 100, False),
        (3, 16, 64 * GIB, 100, True),
        (1, 4, 8 * GIB, 100, True),
        (12, 8, 2 * GIB, 100, False),
        (12, 8, 1 * GIB, 100, True),
        (12, 6, 5 * GIB, 75, True),
        (12, 1, 8 * GIB, 10, False),
        (12, 2, 8 * GIB, 100, True),
        (10, 12, 6 * GIB, 10, True),
        (12, 16, 32 * GIB, 50, False),
    ]
    # 論理16・試合12（観戦中の画面用1コアを残すと物理7本まで）で、空きメモリだけを段階的に減らします。
    # 余力1.5GB＋320MB×k は k本、境界の1バイト手前は k-1本、余力未満と0は最低の1本になります。
    reserve = 1536 * MIB
    per_match = 320 * MIB
    memory_steps = [
        reserve + per_match * 1,
        reserve + per_match * 2,
        reserve + per_match * 3,
        reserve + per_match * 3 - 1,
        reserve - 1,
        0,
    ]
    combos.extend((12, 16, available, 100, True) for available in memory_steps)
    return [budget_case(*combo) for combo in combos]


# {
#   責務: [build_mode_cases: 計算モードの倍率と、保存値の正規化の場合を作ります]
#   処理: [1: 定義のモードごとの倍率を並べる; 2: 保存値の正規化の例（大小文字・未知・不正・範囲外）を作る]
#   引数: []
#   戻り値: [dict: modes（モード名から倍率）・normalize_cpu（入力と期待値の配列）]
# }
def build_mode_cases() -> dict:
    modes = {name: float(definition["ai_rethink_multiplier"]) for name, definition in LEAGUE_SIMULATION_MODES.items()}
    cpu_inputs = [5, 150, 37.6, "50", "abc", None, 100, 10]
    return {
        "modes": modes,
        "normalize_cpu": [
            {"input": value if value is not None else "null", "expected": normalize_cpu_limit(value)} for value in cpu_inputs
        ],
    }


# {
#   責務: [build_live_cases: 他会場速報の行の規則（確定結果の重ね合わせ・スクロール範囲・表示範囲）の期待値を作ります]
#   処理: [1: 速報と確定結果の例を作り、merged_live_resultsの結果を求める; 2: 会場数ごとの最大スクロールを求める; 3: 行の位置ごとの表示範囲を求める]
#   引数: []
#   戻り値: [dict: merged・max_scroll・visible]
# }
def build_live_cases() -> dict:
    statuses = [
        {
            "fixture_id": f"M{index}",
            "league": "1部",
            "home_name": f"ホーム{index}",
            "away_name": f"アウェイ{index}",
            "game_time": 60.0 * index + 0.5,
            "minute": index,
            "home_score": index % 3,
            "away_score": index % 2,
            "state": "PLAYING",
        }
        for index in range(12)
    ]
    statuses.append(
        {"fixture_id": "M99", "league": "2部", "home_name": "X", "away_name": "Y", "minute": 33, "state": "PLAYING"}
    )
    results = [{"fixture_id": "M2", "home_score": 4, "away_score": 1}, {"fixture_id": "M99", "home_score": 0, "away_score": 2}]
    counts = [0, 1, 3, 4, 27, 28, 30]
    scrolls = [-1, 0, 1, 2, 9]
    return {
        "statuses": statuses,
        "results": results,
        "merged": merged_live_results(statuses, results),
        "max_scroll": [{"count": count, "expected": other_match_max_scroll(count)} for count in counts],
        "clamp_scroll": [{"row": row, "count": 30, "expected": clamp_other_match_scroll(row, 30)} for row in scrolls],
        "visible": [
            {
                "row": row,
                "expected_first": visible_other_matches(statuses, row)[1],
                "expected_last": visible_other_matches(statuses, row)[2],
            }
            for row in scrolls
        ],
    }


# {
#   責務: [build_fixture: 全ての期待値をまとめた辞書を作ります]
#   処理: [1: 並列数・モード・速報の各組を作る; 2: 形式と版を付ける]
#   引数: []
#   戻り値: [dict: 書き出すfixture]
# }
def build_fixture() -> dict:
    return {
        "format": FORMAT_NAME,
        "version": FORMAT_VERSION,
        "budget": build_budget_cases(),
        "mode": build_mode_cases(),
        "live": build_live_cases(),
    }


# {
#   責務: [write_fixture: 期待値をJSONとして一時フォルダ（ログ領域）へ書き出します]
#   処理: [1: 出力先を作る; 2: fixtureを作って書く; 3: 保存先を返す]
#   引数: []
#   戻り値: [Path: 書き出したfixtureのパス]
# }
def write_fixture() -> Path:
    FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
    path = FIXTURE_ROOT / FIXTURE_NAME
    path.write_text(json.dumps(build_fixture(), ensure_ascii=False, indent=2), encoding="utf-8")
    return path
