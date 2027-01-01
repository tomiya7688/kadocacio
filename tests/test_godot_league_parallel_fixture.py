"""裏試合の並列数・計算モード・他会場速報のfixtureが、Pythonの式と一致して書き出されることを確かめます。"""

from __future__ import annotations

import json
from pathlib import Path
from unittest.mock import patch

from scripts.core.performance_settings import LEAGUE_SIMULATION_MODES, limited_worker_count, worker_duty_cycle
from scripts.league.league_worker_budget import recommended_worker_count
from scripts.tools import godot_league_parallel_fixture as fixture
from scripts.tools import godot_runner


def test_budget_cases_match_python_formulas_with_patched_cpu_count():
    # 各場合を、Pythonの式を同じ入力で直接呼んだ値と比べます。
    cases = fixture.build_budget_cases()
    assert len(cases) >= 10
    for case in cases:
        with patch("os.cpu_count", return_value=case["logical_cores"]):
            # Pythonのsessionと同じく、基準は上限なし（既定100）で求め、上限は後で1回だけ掛けます。
            full = recommended_worker_count(
                case["tasks"],
                reserve_for_ui=case["reserve_for_ui"],
                available_memory=case["available_memory"],
            )
        workers = limited_worker_count(full, case["cpu_limit"])
        assert case["full_budget"] == full
        assert case["workers"] == workers
        assert case["duty_cycle"] == worker_duty_cycle(full, case["cpu_limit"], workers)


def test_cpu_limit_is_applied_once_as_in_the_session():
    # 上限50%では基準（full_budget）は上限なしの値のままで、並列数だけが半分になることを確かめます（二重に掛けると基準も半分になります）。
    case = fixture.budget_case(12, 16, 32 * fixture.GIB, 50, False)
    assert case["full_budget"] == 8
    assert case["workers"] == 4
    assert case["duty_cycle"] == 1.0


def test_session_budget_matches_the_fixture_rule_for_cpu_limit():
    # Pythonのsessionと同じ手順（上限なしの基準→上限を1回）の値と、fixtureの値が一致することを確かめます。
    with patch("os.cpu_count", return_value=16):
        full = recommended_worker_count(12, reserve_for_ui=False, available_memory=32 * fixture.GIB)
    assert full == 8
    assert limited_worker_count(full, 50) == 4


def test_memory_steps_reduce_workers_one_by_one_with_the_boundary():
    # 論理16・試合12で、余力＋320MB×k は k本、境界の1バイト手前は k-1本、余力未満と0は1本になることを確かめます。
    reserve = 1536 * fixture.MIB
    per_match = 320 * fixture.MIB
    cases = [
        case
        for case in fixture.build_budget_cases()
        if case["logical_cores"] == 16 and case["cpu_limit"] == 100 and case["reserve_for_ui"]
    ]
    by_memory = {case["available_memory"]: case["workers"] for case in cases}
    assert by_memory[reserve + per_match * 1] == 1
    assert by_memory[reserve + per_match * 2] == 2
    assert by_memory[reserve + per_match * 3] == 3
    assert by_memory[reserve + per_match * 3 - 1] == 2
    assert by_memory[reserve - 1] == 1
    assert by_memory[0] == 1


def test_mode_cases_use_the_performance_definitions():
    # 計算モードの倍率は設定の定義と同じで、CPU上限の正規化は既存の規則と同じです。
    modes = fixture.build_mode_cases()
    assert modes["modes"] == {name: float(value["ai_rethink_multiplier"]) for name, value in LEAGUE_SIMULATION_MODES.items()}
    assert {case["expected"] for case in modes["normalize_cpu"]} >= {10, 37, 100}


def test_live_cases_cover_merge_scroll_and_visible_rows():
    # 確定結果の重ね合わせ・スクロール範囲・表示範囲の期待値を確かめます。
    live = fixture.build_live_cases()
    assert any(row["state"] == "FULLTIME" for row in live["merged"])
    assert [case["expected"] for case in live["max_scroll"]][:2] == [0, 0]
    assert all(case["expected_last"] - case["expected_first"] <= 27 for case in live["visible"])


def test_write_fixture_writes_only_the_log_folder(tmp_path, monkeypatch):
    # 出力先を一時フォルダへ向け、書かれたJSONの形式と中身を確かめます。
    monkeypatch.setattr(fixture, "FIXTURE_ROOT", tmp_path / "league_parallel")
    path = fixture.write_fixture()
    assert path.parent == tmp_path / "league_parallel"
    payload = json.loads(path.read_text(encoding="utf-8"))
    assert payload["format"] == fixture.FORMAT_NAME
    assert payload["version"] == fixture.FORMAT_VERSION
    assert set(payload) >= {"budget", "mode", "live"}


def test_run_league_parallel_checks_runs_the_script_with_the_fixture(tmp_path):
    # 検査の実行が参照値を作ってからGodotの検査を走らせることを確かめます。
    oracle = tmp_path / "oracle.json"
    with (
        patch.object(fixture, "write_fixture", return_value=oracle),
        patch.object(godot_runner, "run_checked", return_value=0) as checked,
    ):
        status = godot_runner.run_league_parallel_checks(Path("engine"), Path("project"), 5)
    assert status == 0
    command = checked.call_args.args[0]
    assert "res://tests/league_parallel_tests.gd" in command
    assert str(oracle) in command
