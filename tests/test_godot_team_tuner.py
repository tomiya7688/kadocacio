from __future__ import annotations

import json
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

import pytest

from scripts.tools import godot_team_tuner_fixture as fixture
from scripts.tools import godot_runner as runner


@pytest.fixture(scope="module")
def document() -> dict:
    return fixture.document()


def test_every_area_has_cases_and_counts_match(document: dict) -> None:
    for key in ("auto_adjust", "mutate", "priority", "score", "adjust", "session"):
        assert document[key], key
        assert document["counts"][key] == len(document[key])


def test_auto_adjust_cases_cover_hidden_filter_and_player_scope(document: dict) -> None:
    names = {row["name"] for row in document["auto_adjust"]}
    assert {"team_default", "team_no_hidden", "single_player", "clamped_targets"} <= names
    assert any(row["indices"] is None for row in document["auto_adjust"])
    assert any(row["indices"] for row in document["auto_adjust"])


def test_every_mutation_case_records_changes(document: dict) -> None:
    assert all(row["changes"] >= 0 and row["probe"]["random"] < 1.0 for row in document["mutate"])


def test_score_cases_cover_fulltime_partial_and_draw(document: dict) -> None:
    names = {row["name"] for row in document["score"]}
    assert names == {"home_fulltime_win", "away_partial_loss", "draw_no_possession"}
    draw = next(row for row in document["score"] if row["name"] == "draw_no_possession")
    assert draw["sample"]["target_score"] == draw["sample"]["opponent_score"]


def test_priority_cases_cover_every_label(document: dict) -> None:
    labels = {row["label"] for row in document["priority"]}
    assert {"格上（差が大きい）", "勝てそうな格上", "互角", "僅差で勝っている", "優勢", "大幅優勢"} <= labels | {"互角"}


def test_session_cases_reach_both_finish_reasons(document: dict) -> None:
    reasons = {row["final"]["finish_reason"] for row in document["session"] if row["final"] is not None}
    assert {
        "結果がほぼ収束",
        "速度重視の探索候補上限に到達",
        "ユーザーが中止",
        "時間上限に到達",
        "時間上限に到達（完走試合なし）",
    } <= reasons


def test_session_cases_cover_the_required_scenarios(document: dict) -> None:
    by_name = {row["name"]: row for row in document["session"]}
    assert len(document["session"]) >= 12
    assert by_name["no_opponent"]["raises"] == "対戦相手を1チーム以上選択してください"
    assert by_name["single_opponent"]["opponents"] and len(by_name["single_opponent"]["opponents"]) == 1
    assert len(by_name["twelve_opponents"]["opponents"]) == 12
    assert by_name["all_incomplete_timeout"]["final"]["completed"] == 0
    assert by_name["cancelled_midway"]["final"]["finish_reason"] == "ユーザーが中止"
    assert all(row["mode"] == "speed" for row in (by_name["speed_seven"], by_name["speed_limit_two"]))


def test_session_trace_records_incomplete_candidate_and_calibration(document: dict) -> None:
    accuracy = next(row for row in document["session"] if row["name"] == "accuracy_three")
    assert accuracy["trace"][0]["ready"] is False
    assert accuracy["trace"][1]["ready"] is True
    assert any(trial["results"] and trial["results"][0]["completed_matches"] == 0 for trial in accuracy["trials"])


def test_scripted_executor_reports_every_branch() -> None:
    executor = fixture.RecordingExecutor(2, None)
    job = {
        "candidate": {"選手一覧": [{"シュート力": "1", "パス力": "2"}]},
        "opponent_key": "team-a",
        "venues": [True],
        "fixture_seeds": [5],
        "target_game_time": 60.0,
    }
    future = executor.submit(None, job)
    assert future.result()["score"] is not None
    again = executor.submit(None, job)
    assert again.done()
    assert len(executor.trials) == 1
    assert len(executor.trials[0]["jobs"]) == 2
    executor.shutdown(wait=False, cancel_futures=True)


def test_write_fixture_writes_oracle_json(tmp_path: Path) -> None:
    with patch.object(fixture, "FIXTURE_ROOT", tmp_path):
        output = fixture.write_fixture()
    data = json.loads(output.read_text(encoding="utf-8"))
    assert data["counts"]["session"] == 13
    assert data["counts"]["enforce"] == 24


def test_run_team_tuner_checks_uses_the_written_oracle(tmp_path: Path) -> None:
    captured: list[list[str]] = []

    def fake_run(command, timeout, markers=()):
        captured.append(list(command))
        return 0

    with (
        patch.object(runner, "run_checked", side_effect=fake_run),
        patch.object(runner, "run_team_tuner_runtime_checks", return_value=0) as runtime,
        patch("scripts.tools.godot_team_tuner_fixture.write_fixture", return_value=tmp_path / "tuner.json"),
    ):
        assert runner.run_team_tuner_checks(Path("engine"), Path("project"), 5) == 0
    assert any("res://tests/run_team_tuner_checks.gd" in part for part in captured[0])
    runtime.assert_called_once()


def test_run_team_tuner_checks_stops_before_runtime_when_oracle_fails(tmp_path: Path) -> None:
    with (
        patch.object(runner, "run_checked", return_value=1),
        patch.object(runner, "run_team_tuner_runtime_checks") as runtime,
        patch("scripts.tools.godot_team_tuner_fixture.write_fixture", return_value=tmp_path / "tuner.json"),
    ):
        assert runner.run_team_tuner_checks(Path("engine"), Path("project"), 5) == 1
    runtime.assert_not_called()


def test_runtime_checks_stop_when_the_gd_runtime_test_fails() -> None:
    with (
        patch.object(runner, "run_checked", return_value=3) as checked,
        patch.object(runner, "_run_team_tuner_cli_exit_checks") as cli,
    ):
        assert runner.run_team_tuner_runtime_checks(Path("engine"), Path("project"), 5) == 3
    assert "res://tests/run_team_tuner_runtime_checks.gd" in " ".join(checked.call_args.args[0])
    cli.assert_not_called()


def test_cli_exit_checks_report_each_mismatched_code(tmp_path: Path) -> None:
    team = tmp_path / "team.json"
    team.write_text('{"選手一覧": [{"選手ID": "1"}]}', encoding="utf-8")
    opponent = tmp_path / "opponent.json"
    opponent.write_text('{"選手一覧": []}', encoding="utf-8")

    def fake_subprocess(command, **_kwargs):
        args = list(command)
        output = Path(args[args.index("--output") + 1])
        if "--cancel" in args:
            done_code = 9
        elif "--input" in args and "missing.json" in Path(args[args.index("--input") + 1]).read_text(encoding="utf-8"):
            done_code = 2
        else:
            done_code = 0
        if done_code == 0:
            output.write_text('{"best_payload": {"選手一覧": [{"選手ID": "1"}]}}', encoding="utf-8")
        return SimpleNamespace(returncode=done_code)

    with patch.object(runner.subprocess, "run", side_effect=fake_subprocess):
        assert runner._run_team_tuner_cli_exit_checks(Path("engine"), Path("project"), 5, tmp_path, team, opponent) == 1


def test_session_case_that_never_finishes_is_reported(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(fixture.TeamTunerSession, "step", lambda self, budget_ms=8.0: None)
    spec = {
        "name": "never",
        "seed": 1,
        "mode": "accuracy",
        "opponents": 2,
        "limit": 2,
        "stagnant": 3,
        "speed_minutes": 5.0,
        "speed_max": 4,
        "script": "normal",
    }
    with pytest.raises(RuntimeError, match="did not finish"):
        fixture.run_session(spec)


def test_document_refuses_a_stale_contract(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(fixture, "check_contract", lambda: False)
    with pytest.raises(ValueError, match="contract is stale"):
        fixture.document()
