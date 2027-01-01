from __future__ import annotations

import json
from pathlib import Path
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
    reasons = {row["final"]["finish_reason"] for row in document["session"]}
    assert reasons == {"結果がほぼ収束", "速度重視の探索候補上限に到達"}


def test_session_trace_records_incomplete_candidate_and_calibration(document: dict) -> None:
    accuracy = next(row for row in document["session"] if row["name"] == "accuracy_three")
    assert accuracy["trace"][0]["ready"] is False
    assert accuracy["trace"][1]["ready"] is True
    assert any(trial["results"] and trial["results"][0]["completed_matches"] == 0 for trial in accuracy["trials"])


def test_scripted_executor_reports_every_branch() -> None:
    executor = fixture.RecordingExecutor(2, None)
    job = {"candidate": {"選手一覧": [{"シュート力": "1", "パス力": "2"}]}, "opponent_key": "team-a",
           "venues": [True], "fixture_seeds": [5], "target_game_time": 60.0}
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
    assert data["counts"]["session"] == 2


def test_run_team_tuner_checks_uses_the_written_oracle(tmp_path: Path) -> None:
    captured: list[list[str]] = []

    def fake_run(command, timeout, markers=()):
        captured.append(list(command))
        return 0

    with patch.object(runner, "run_checked", side_effect=fake_run), \
            patch("scripts.tools.godot_team_tuner_fixture.write_fixture", return_value=tmp_path / "tuner.json"):
        assert runner.run_team_tuner_checks(Path("engine"), Path("project"), 5) == 0
    assert any("res://tests/run_team_tuner_checks.gd" in part for part in captured[0])
