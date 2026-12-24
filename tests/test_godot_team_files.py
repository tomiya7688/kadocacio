"""チームファイル操作のPython参照・fixtureの生成・実フォルダへの非干渉を確かめます。"""

from __future__ import annotations

import json

from scripts.team import team_editor_data as editor
from scripts.tools import godot_team_file_fixture as fixture
from scripts.tools.godot_team_oracle import file_fingerprints, public_team_paths


def test_fixture_generation_is_deterministic() -> None:
    # 同じ入力から同じ参照データができ、Godot側の照合が毎回同じ結果になることを確かめます。
    first = json.dumps(fixture.fixture_document(), ensure_ascii=False, sort_keys=True)
    second = json.dumps(fixture.fixture_document(), ensure_ascii=False, sort_keys=True)
    assert first == second


def test_scenarios_cover_the_required_operations() -> None:
    # 保存・改名・移動・削除・一覧・旧ID置換・失敗時の扱いのケースが抜けないことを確かめます。
    cases = fixture.scenarios()
    names = {case["name"] for case in cases}
    for required in (
        "new_team_basic",
        "rename_updates_references",
        "move_to_folder",
        "rename_avoids_overwrite",
        "case_only_rename",
        "duplicate_names_are_numbered",
        "rejects_outside_and_bad_names",
        "delete_and_missing",
        "scan_folders",
        "save_missing_or_folder_source",
        "hidden_file_is_listed",
        "folder_name_collision_is_numbered",
        "hidden_folder_is_scanned",
    ):
        assert required in names
    operations = {step["op"] for case in cases for step in case["steps"]}
    assert {"save", "delete", "scan"} <= operations


def test_known_differences_are_listed_with_reasons() -> None:
    # Pythonと意図的に違う結果は、理由と期待値を必ず持つことを確かめます。
    for entry in fixture.known_godot_outcomes():
        assert entry["reason"]
        assert "godot_files" in entry  # 空の辞書（何も残らない結果）も期待値として持ちます
        assert entry["name"] in {case["name"] for case in fixture.scenarios()}


def test_fixture_run_does_not_touch_real_team_or_league_files() -> None:
    # 実行の前後で、チーム原本・連盟の保存先・設定の参照先が変わらないことを確かめます。
    guarded = [*public_team_paths(), fixture.LEAGUES_PATH, fixture.LEAGUE_STATE_PATH]
    guarded = [path for path in guarded if path.exists()]
    before = file_fingerprints(guarded)
    real_teams = editor.TEAMS_DIR
    fixture.fixture_document()
    assert editor.TEAMS_DIR == real_teams
    assert file_fingerprints(guarded) == before
