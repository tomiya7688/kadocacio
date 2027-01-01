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
            full = recommended_worker_count(
                case["tasks"],
                reserve_for_ui=case["reserve_for_ui"],
                cpu_limit_percent=case["cpu_limit"],
                available_memory=case["available_memory"],
            )
        workers = limited_worker_count(full, case["cpu_limit"])
        assert case["full_budget"] == full
        assert case["workers"] == workers
        assert case["duty_cycle"] == worker_duty_cycle(full, case["cpu_limit"], workers)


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
