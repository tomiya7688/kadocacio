"""能力ランクの換算fixtureと、表示用・目標値用のしきい値の一致を確かめます。"""

from __future__ import annotations

import json
from pathlib import Path

import pytest

from scripts.core.stat_scale import PLAYER_GRADE_THRESHOLDS, PLAYER_STAT_MAX
from scripts.team import team_rating
from scripts.team.team_template_profile import target_for_rank
from scripts.tools import godot_team_editor_contract as contract
from scripts.tools import godot_team_rank_fixture as fixture


def test_display_and_target_thresholds_are_equal() -> None:
    # 表示と目標値が別々のしきい値を読むと、片方だけ変わって食い違うため、一致しない時は失敗させます。
    display = [(str(e["rank"]), float(e["minimum"])) for e in team_rating.RANK_THRESHOLDS]
    target = [(str(e["rank"]), float(e["minimum"])) for e in PLAYER_GRADE_THRESHOLDS]
    assert display == target


def test_contract_rank_section_matches_python_reference() -> None:
    rank = contract.build()["rank"]
    assert rank["thresholds"] == [dict(e) for e in team_rating.RANK_THRESHOLDS]
    assert rank["target_thresholds"] == [dict(e) for e in PLAYER_GRADE_THRESHOLDS]
    assert [c["id"] for c in rank["categories"]] == [str(c["id"]) for c in team_rating.TUNER_CATEGORIES]
    for category in rank["categories"]:
        assert len(category["keys"]) == len(category["fields"])


def test_rank_document_covers_thresholds_and_missing_values() -> None:
    document = fixture.rank_document()
    ranks = {case["rank"] for case in document["averages"]}
    assert {str(e["rank"]) for e in team_rating.RANK_THRESHOLDS} <= ranks
    names = {case["name"] for case in document["entities"]}
    assert {"空の能力", "欠けた項目は0", "数値でない文字列とnull", "正準キーを優先"} <= names
    # 正準キーが優先されるため、平均は (1000 + 0 + 0 + 0) / 4 = 250 でE-になります（日本語の5000を使うとD）。
    precedence = next(case for case in document["entities"] if case["name"] == "正準キーを優先")
    assert precedence["grades"]["kick"] == "E-"
    assert all(case["text"] for case in document["entities"])


def test_target_cases_include_every_rank_and_unknown_rank() -> None:
    cases = fixture.target_cases()
    for rank in team_rating.RANK_THRESHOLDS:
        assert any(case["rank"] == rank["rank"] and case["thresholds"] is None for case in cases)
    unknown = next(case for case in cases if case["rank"] == "ZZ" and case["thresholds"] is None)
    assert unknown["target"] == round((0 + PLAYER_STAT_MAX) / 2)


@pytest.mark.parametrize(
    ("name", "rank", "expected"),
    [
        ("half_to_even_down", "P", 2750),  # 2750.5 は偶数側の2750へ丸める
        ("half_to_even_down", "Q", 0),  # 0.5 は偶数側の0へ丸める
        ("half_to_even_up", "R", 2752),  # 2751.5 は偶数側の2752へ丸める
        ("half_to_even_up", "S", 2),  # 1.5 は偶数側の2へ丸める
        ("clamped_top", "T", 5500),  # 中間が上限を超えるため能力の上限に収める
    ],
)
def test_target_rounding_matches_python_round(name: str, rank: str, expected: int) -> None:
    thresholds = fixture.SYNTHETIC_THRESHOLDS[name]
    assert target_for_rank(rank, thresholds) == expected


def test_write_fixture_writes_document_to_isolated_folder(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(fixture, "FIXTURE_ROOT", tmp_path)
    output = fixture.write_fixture()
    assert output == tmp_path / "oracle.json"
    assert json.loads(output.read_text(encoding="utf-8"))["targets"]


def test_write_fixture_refuses_stale_contract(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(fixture, "FIXTURE_ROOT", tmp_path)
    monkeypatch.setattr(fixture, "check_contract", lambda: False)
    with pytest.raises(ValueError, match="stale"):
        fixture.write_fixture()
    assert not (tmp_path / "oracle.json").exists()
