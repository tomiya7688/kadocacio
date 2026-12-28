"""チーム別戦績のPython参照fixtureが、実際のLeagueManagerの規則と決定的に一致することを確かめます。"""

from __future__ import annotations

import json

import pytest

from scripts.tools import godot_league_team_history_fixture as fixture


def test_fixture_document_is_deterministic() -> None:
    # 同じ入力からは同じ参照結果が得られ、Godot検査の場合数が揃うことを確かめます。
    first = fixture.fixture_document()
    assert first == fixture.fixture_document()
    assert first["counts"] == {"cases": 5, "string_order": 11}


def test_current_season_results_are_played_only() -> None:
    # 今季の未消化の試合は結果に入らず、大会の試合は入ることを確かめます。
    _, state = fixture.scenario_current_and_history()
    results = fixture.evaluate(state)["years"]["3"]["all_results"]
    ids = [row["fixture_id"] for row in results]
    assert "year3:U1" not in ids
    assert "year3:C1" in ids
    assert len(ids) == 4


def test_same_day_and_round_sorted_by_fixture_id_text() -> None:
    # 同じチーム・同じ日・同じ回戦で、試合IDだけが違う year3:R9 と year3:R10 を、入力順（R9 が先）で用意します。
    # Python の並びは（日, 回戦, 試合IDの文字列）なので、文字列として R10 が R9 より前になることを確かめます。
    _, state = fixture.scenario_current_and_history()
    input_ids = [row.get("id") for row in state["fixtures"]]
    assert input_ids.index("year3:R9") < input_ids.index("year3:R10")
    team = fixture.evaluate(state)["years"]["3"]["teams"]["t1"]["results"]
    ids = [row["fixture_id"] for row in team]
    assert ids.index("year3:R10") < ids.index("year3:R9")
    assert ids.index("year3:R10") < ids.index("year3:C1")


def test_name_only_results_match_known_names_and_skip_unknown() -> None:
    # IDの無い古い結果は、その年の名前に一致するチームだけに入り、一致しない名前は入らないことを確かめます。
    _, state = fixture.scenario_current_and_history()
    expected = fixture.evaluate(state)["years"]["2"]["teams"]
    assert [row["fixture_id"] for row in expected["t7"]["results"]] == ["year2:N2"]
    assert expected["t7"]["results"][0]["team_side"] == "home"
    assert [row["fixture_id"] for row in expected["t4"]["results"]].count("year2:N2") == 1


def test_legacy_reconstruct_dedupes_only_known_ids() -> None:
    # resultsが無い年は、既知のIDだけ重複を除き、IDの無い結果は残すことを確かめます。
    _, state = fixture.scenario_legacy_reconstruct()
    rows = fixture.evaluate(state)["years"]["2"]["all_results"]
    ids = [row["fixture_id"] for row in rows]
    assert ids.count("year2:R2") == 1
    assert ids.count("year2:PO1") == 1
    assert ids.count("") == 3
    assert len(rows) == 7


def test_non_list_results_are_tolerated() -> None:
    # リストでない結果は、Pythonでも空として読まれるため、空の一覧になることを確かめます。
    _, state = fixture.scenario_legacy_reconstruct()
    document = fixture.evaluate(state)
    assert document["years"]["1"]["all_results"] != []
    assert document["years"]["3"]["all_results"] == []


def test_broken_years_and_leagues_follow_python() -> None:
    # 文字列の年と小数の年は読まれ、0や年の無い履歴は年度に入らず、辞書でないリーグは空になることを確かめます。
    _, state = fixture.scenario_tolerated_broken()
    document = fixture.evaluate(state)
    assert document["available_years"] == [3, 2, 1]
    assert document["years"]["1"]["league_names"] == ["東部リーグ", "西部リーグ"]
    assert document["years"]["1"]["teams"]["t1"]["standings"][0]["league"] == "西部リーグ"
    assert document["years"]["2"]["all_results"][0]["fixture_id"] == "year2:R5"


def test_no_history_uses_choices_and_empty_name() -> None:
    # 履歴の無い年は選択肢だけからチームを作り、名前が空の選択肢は空の名前のまま先頭に並ぶことを確かめます。
    _, state = fixture.scenario_no_history()
    document = fixture.evaluate(state)
    assert document["available_years"] == [1]
    assert [team["name"] for team in document["historical_teams"]] == ["", "Alpha", "alpha", "t8"]
    assert document["years"]["999"]["league_names"] == []


def test_empty_years_have_no_results() -> None:
    # 結果も順位表も無い年は、空の一覧だけを返すことを確かめます。
    _, state = fixture.scenario_empty_years()
    years = fixture.evaluate(state)["years"]
    assert years["2"]["league_names"] == ["東部リーグ"]
    assert years["2"]["teams"]["t1"] == {"standings": [], "results": []}
    assert years["1"]["league_names"] == []


def test_newer_name_wins_for_history_only_team() -> None:
    # 履歴だけに居るチームは、新しい年の名前を採ることを確かめます。
    _, state = fixture.scenario_current_and_history()
    names = {team["team_id"]: team["name"] for team in fixture.evaluate(state)["historical_teams"]}
    assert names["t7"] == "Gamma新"


def test_choice_name_wins_over_history_name() -> None:
    # 選択肢の名前は履歴の旧名より優先されることを確かめます。
    _, state = fixture.scenario_current_and_history()
    names = {team["team_id"]: team["name"] for team in fixture.evaluate(state)["historical_teams"]}
    assert names["t4"] == "Beta"


def test_string_order_cases_match_python() -> None:
    # 文字列の大小の組が、Pythonの比較の結果と一致することを確かめます。
    for row in fixture.string_order_cases():
        assert (row["left"] < row["right"]) == row["less"]
    assert {"left": "😀", "right": "ｱ", "less": False} in fixture.string_order_cases()


def test_choice_without_name_keeps_only_id() -> None:
    # 名前の無い選択肢はIDだけの辞書になり、名前がある時は名前も入ることを確かめます。
    assert fixture.choice("t8", None) == {"id": "t8"}
    assert fixture.choice("t1", "Alpha") == {"id": "t1", "name": "Alpha"}


def test_history_entry_omits_missing_keys() -> None:
    # 結果と入替戦の結果が無い履歴は、そのキーを作らないことを確かめます。
    entry = fixture.history_entry(1, {}, None, None)
    assert "results" not in entry and "promotion_playoffs" not in entry
    full = fixture.history_entry(1, {}, [], [])
    assert full["results"] == [] and full["promotion_playoffs"] == []


def test_standing_row_has_consistent_totals() -> None:
    # 順位表の行は、勝点と勝分敗が試合数と整合することを確かめます。
    row = fixture.standing("t1", "Alpha", 4, 1)
    assert row["won"] + row["drawn"] + row["lost"] == row["played"]
    assert row["points"] == 4


def test_write_fixture_outputs_to_isolated_folder(tmp_path, monkeypatch: pytest.MonkeyPatch) -> None:
    # 書き出し先が隔離フォルダになり、JSONとして読み返せ、原本の指紋を返すことを確かめます。
    monkeypatch.setattr(fixture, "FIXTURE_ROOT", tmp_path / "out")
    output, before = fixture.write_fixture()
    assert output == tmp_path / "out" / "oracle.json"
    assert json.loads(output.read_text(encoding="utf-8"))["counts"]["cases"] == 5
    assert before == fixture.file_fingerprints([fixture.LEAGUE_MANAGER_PATH])
