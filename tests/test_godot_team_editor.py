"""チーム編集サービスのPython参照・導出契約・fixtureの整合を確かめます。"""

from __future__ import annotations

import json
from copy import deepcopy

import pytest

from scripts.match.skill_system import ALL_SKILLS
from scripts.team import team_editor_data as editor
from scripts.tools import godot_team_editor_contract as contract
from scripts.tools import godot_team_editor_fixture as fixture


def _base() -> dict:
    # 正常系の基準は fixture の生成器と同じものを使い、二つの定義が食い違わないようにします。
    return fixture.base_team()


def test_editor_contract_is_current() -> None:
    # 導出契約の本文が正本から再生成した内容と一致し、古い契約を検査が見逃さないことを確かめます。
    assert contract.check_contract() is True


@pytest.mark.parametrize("skills", [[], ["存在しないスキル"]])
def test_editor_contract_skills_fall_back_to_all(monkeypatch: pytest.MonkeyPatch, skills: list[str]) -> None:
    # 絞り込みの結果が空なら、Python版の画面と同じく全スキルを選べることを確かめます。
    monkeypatch.setattr(contract, "_EDITOR_OPTIONS", {"skills": skills})
    assert contract.build()["editor_options"]["skills"] == list(ALL_SKILLS)


def test_base_team_has_no_issues() -> None:
    # 基準チームが検証を通ることを、後続の変異ケースの前提として確かめます。
    assert editor.validate_payload(_base()) == []


def test_normalize_does_not_mutate_input() -> None:
    # 正規化は入力を書き換えず、旧尺度の値も新しい辞書にだけ書くことを確かめます。
    team = _base()
    team.pop(editor.STAT_SCALE_METADATA_KEY)
    team["選手一覧"][0]["シュート力"] = "50"
    before = deepcopy(team)
    normalized = editor.normalize_editor_payload(team)
    assert team == before
    assert normalized["選手一覧"][0]["シュート力"] != "50"


def test_validate_does_not_mutate_input() -> None:
    # 検証の前後で入力が同じ内容であることを確かめます。
    team = _base()
    team["選手一覧"][1]["背番号"] = "abc"
    before = deepcopy(team)
    issues = editor.validate_payload(team)
    assert team == before
    assert [issue.path for issue in issues] == ["選手2.背番号"]


def test_tie_break_is_deterministic_and_keeper_is_fixed() -> None:
    # 同じ距離の選手が並ぶ場合も結果が毎回同じで、GKは固定されることを確かめます。
    def build() -> list[dict]:
        return [
            {"ポジションX": "5", "ポジションY": "8", "ポジション": "DF"},
            {"ポジションX": "5", "ポジションY": "8", "ポジション": "DF"},
            {"ポジションX": "5", "ポジションY": "8", "ポジション": "DF"},
            {"ポジションX": "8", "ポジションY": "11", "ポジション": "GK"},
        ]

    first = build()
    editor.apply_formation({"選手一覧": first}, "4-4-2")
    second = build()
    editor.apply_formation({"選手一覧": second}, "4-4-2")
    assert first == second
    assert first[3]["ポジション"] == "GK"
    cells = {(item["ポジションX"], item["ポジションY"]) for item in first[:3]}
    assert len(cells) == 3


@pytest.mark.parametrize(
    ("position_y", "role"),
    [(-1, "控え"), (0, "控え"), (1, "FW"), (4, "MF"), (8, "DF"), (11, "GK"), (12, "控え")],
)
def test_role_for_position_y(position_y: int, role: str) -> None:
    # 編集画面の役割名が、配置Yの帯どおりであることを確かめます。
    assert editor.role_for_position_y(position_y) == role


def test_folder_rejects_dot_segments_with_python_message() -> None:
    # 「..」を含むフォルダ名は例外で拒否し、文言が固定であることを確かめます。
    with pytest.raises(ValueError, match="フォルダ名に . や .. は使用できません"):
        editor.safe_team_folder("a/../b")


def test_filename_falls_back_to_default_name() -> None:
    # 偽値や空白だけの名前は既定名になり、禁止文字は置き換えられることを確かめます。
    assert editor.safe_team_filename("") == "新規チーム.json"
    assert editor.safe_team_filename(" . ") == "新規チーム.json"
    assert editor.safe_team_filename('a/b:"c"') == "a_b__c_.json"


def test_fixture_matches_python_reference_for_seed() -> None:
    # 生成したfixtureの基準チームの結果が、Pythonの直接の結果と一致することを確かめます。
    document = fixture.fixture_document()
    seed = next(row for row in document["normalize"] if row["name"] == "seed")
    assert seed["issues"] == []
    assert seed["normalized"] == json.loads(json.dumps(editor.normalize_editor_payload(_base()), ensure_ascii=False))
    assert len(document["formation"]) == 56
    assert {row["name"] for row in document["normalize"]} >= {"seed", "english_keys", "legacy_scale"}


def test_fixture_writer_keeps_public_team_sources_unchanged() -> None:
    # 書き出し後も公開チームの原本ハッシュが変わらないことを確かめます。
    path, before = fixture.write_fixture()
    assert path.is_file()
    from scripts.tools.godot_team_oracle import assert_sources_unchanged

    assert_sources_unchanged(before)
