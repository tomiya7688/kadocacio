"""オート進行のPython参照fixtureが、Python版の規則どおりで決定的なことを確かめます。"""

from __future__ import annotations

import json
from pathlib import Path

from scripts.tools import godot_league_auto_fixture as fixture


def test_fixture_is_deterministic_and_written_as_utf8(tmp_path: Path) -> None:
    path, fingerprints = fixture.write_fixture(tmp_path)
    assert json.loads(path.read_text(encoding="utf-8")) == fixture.fixture_document()
    assert len(fingerprints) == len(fixture.SOURCES)


def test_default_output_is_the_isolated_log_folder(tmp_path: Path, monkeypatch) -> None:
    monkeypatch.setattr(fixture, "FIXTURE_ROOT", tmp_path / "auto")
    path, _ = fixture.write_fixture()
    assert path == tmp_path / "auto" / "oracle.json"


def test_choice_cases_cover_each_python_branch() -> None:
    cases = fixture.choice_cases()
    mixed = [case for case in cases if case["list"] == "mixed"]
    assert all(case["chosen"] == "" for case in mixed if case["mode"] == "NONE")
    assert all("m3" not in case["candidates"] for case in mixed)
    focused = [case for case in mixed if case["mode"] == "FOCUS" and case["focus"] == "a"]
    assert focused and all(case["candidates"] == ["m1"] for case in focused)
    assert all(case["chosen"] == "" for case in mixed if case["mode"] == "FOCUS" and case["focus"] == "ghost")
    assert all(case["normalized_mode"] == "RANDOM" for case in mixed if case["mode"] == "BROKEN")


def test_focus_cases_filter_and_sort_like_the_game() -> None:
    cases = {case["name"]: case for case in fixture.focus_cases()}
    assert cases["league_only"]["expected"] == ["t3", "t4", "t2", "t1"]
    assert cases["league_only"]["resolved"] == "t4"
    assert len(cases["no_participants"]["expected"]) == 6
    assert cases["no_teams"]["resolved"] == ""
