"""チームのひな形・選手追加・修復のPython参照fixtureが、Godot検査へ渡せる形で作られることを確かめます。"""

from __future__ import annotations

import json
import random

import pytest

from scripts.core.stat_scale import STAT_SCALE_METADATA_KEY, current_scale_metadata
from scripts.team import team_editor_data as editor
from scripts.tools import godot_team_repair_fixture as repair_fixture


@pytest.fixture(scope="module")
def document() -> dict:
    # 生成は一度だけ行い、各検査で同じ参照を使います。
    return repair_fixture.fixture_document()


def test_fixture_covers_every_template_mode(document: dict) -> None:
    # 三つのモードが参照に含まれ、どれも検査されることを確かめます。
    modes = {case["mode"] for case in document["template"]}
    assert modes == set(repair_fixture.TEMPLATE_MODES)


def test_template_plan_covers_every_profile_in_target_mode() -> None:
    # 目標モードは全プロファイルを使い、使われない軸だけを畳むことを確かめます。
    profile_ids = ["balanced", "physical"]
    plan: dict = {}
    for entry in repair_fixture.template_plan(profile_ids):
        # 同じモードの行が複数あるため、先に現れた行を基準の行とします。
        plan.setdefault(entry[0], entry[1:])
    assert plan["target"][3] == tuple(profile_ids)
    assert plan["initial"][1] == ("中",)
    assert plan["random"][2] == (2979,)


def test_repair_cases_have_unique_names_and_seeds() -> None:
    # 場合分けの名前と乱数の種が重ならず、Godot側の照合が一対一になることを確かめます。
    cases = repair_fixture.repair_fixture_cases()
    assert len({case["name"] for case in cases}) == len(cases)
    assert len({case["seed"] for case in cases}) == len(cases)


def test_repaired_output_has_no_issues_for_healthy_team(document: dict) -> None:
    # 正常なチームは修復後も検証を通り、修復が不要な場合を壊さないことを確かめます。
    healthy = next(case for case in document["repair"] if case["name"] == "healthy")
    assert healthy["issues"] == []


def test_repair_keeps_template_issues_empty_for_initial_team() -> None:
    # 初期モードのひな形は検証を通り、修復の出発点として使えることを確かめます。
    team = editor.create_team_template("initial")
    assert editor.validate_payload(team) == []


def test_add_player_does_not_consume_random(document: dict) -> None:
    # 選手追加が乱数を引かないことを、後続の値が入力のみで決まることから確かめます。
    results = {case["label"]: case for case in document["add_player"]}
    assert results["empty"]["index"] == 0
    assert results["gaps"]["output"]["選手一覧"][-1]["背番号"] == "2"


def test_round_trip_uses_isolated_folder(document: dict) -> None:
    # 保存の往復は隔離フォルダに限り、チーム原本の場所を指さないことを確かめます。
    root = document["round_trip_root"]
    assert "roundtrip" in root
    assert "teams" not in root.replace("\\", "/").split("/")


def test_write_fixture_emits_valid_strict_json() -> None:
    # 書き出しは非標準のNaNを含まない厳密なJSONになり、件数欄が実長と一致することを確かめます。
    output = repair_fixture.write_fixture()
    data = json.loads(output.read_text(encoding="utf-8"), parse_constant=lambda name: pytest.fail(name))
    assert data["counts"] == {key: len(data[key]) for key in ("template", "add_player", "repair")}


def test_mutate_and_set_player_helpers() -> None:
    # 変異の補助が元の基準を書き換えず、指定の項目だけを変えることを確かめます。
    base = repair_fixture.base_team()
    changed = repair_fixture.mutate(lambda payload: repair_fixture._set_player(payload, 0, "名前", "変更"))
    assert changed["選手一覧"][0]["名前"] == "変更"
    assert repair_fixture.base_team()["選手一覧"][0]["名前"] == base["選手一覧"][0]["名前"]


@pytest.mark.parametrize("payload", [None, 5, "文字列", [1, 2]])
def test_non_dict_repair_carries_current_scale_metadata(payload: object) -> None:
    # 辞書でない入力の修復結果にも現行の尺度情報が付き、読み直しても能力値が再換算されないことを確かめます。
    repaired = editor.repair_payload(payload, random.Random("scale"))
    assert repaired[STAT_SCALE_METADATA_KEY] == current_scale_metadata()
    again = editor.normalize_editor_payload(repaired)
    for before, after in zip(repaired["選手一覧"], again["選手一覧"]):
        for field in editor.STAT_FIELDS:
            assert after[field] == before[field]


def test_template_edge_targets_are_in_the_fixture(document: dict) -> None:
    # 1e20・-1e20・2979.7 の目標値が参照に入り、Godot検査で照合されることを確かめます。
    targets = {case["target"] for case in document["template"] if case["mode"] == "target"}
    assert {1e20, -1e20, 2979.7} <= targets
