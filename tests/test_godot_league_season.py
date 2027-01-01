"""リーグ進行のPython参照fixtureが決定的で、必要な事象を全て含み、実セーブへ触れないことを確かめます。"""

from __future__ import annotations

import pytest

from scripts.league.league_manager import LeagueManager
from scripts.tools import godot_league_season_fixture as fixture

REQUIRED_EVENTS = {
    "bye",
    "later_round",
    "champion",
    "multi_round_champion",
    "search_forward",
    "search_backward",
    "pk_home",
    "pk_away",
    "playoffs_created",
    "playoff_promoted",
    "playoff_kept",
    "playoff_tie",
    "prior_ranking_history",
    "prior_ranking_fallback",
    "watch_hit",
    "watch_missed",
    "watched_completed",
    "watched_with_same_day_results",
    "year_switch",
    "year_three",
    "fulltime_ignored",
    "already_played_ignored",
    "duplicate_result",
    "sort_tie",
    "standings_from_snapshot",
}
REQUIRED_DATA_TAGS = {"three_level_chain", "lower_under_two", "name_collision", "multi_membership"}


@pytest.fixture(scope="module")
def document() -> dict:
    # 生成は数秒かかるため、同じ検査の中では一度だけ作って共有します。
    return fixture.fixture_document()


def test_fixture_document_is_deterministic(document: dict) -> None:
    # 固定seedの乱数と決定的な操作だけを使うため、2回目の生成も同じ内容になることを確かめます。
    assert fixture.fixture_document() == document


def test_every_required_event_is_covered(document: dict) -> None:
    # 参照の網羅が弱いと照合が通るだけになるため、必要な事象が全て実際に起きたことを確かめます。
    missing = REQUIRED_EVENTS - set(document["events"])
    assert not missing, sorted(missing)


def test_every_required_data_property_is_present(document: dict) -> None:
    # 初期条件の性質（三段の所属、2チーム未満、同名、複数所属）が含まれることを確かめます。
    missing = REQUIRED_DATA_TAGS - set(document["data_tags"])
    assert not missing, sorted(missing)


def test_counts_meet_minimums(document: dict) -> None:
    # Godot検査の下限と同じ値を、生成の段階でも確かめて取りこぼしを防ぎます。
    counts = document["counts"]
    assert counts["scenarios"] >= 24
    assert counts["steps"] >= 600


# {
#   責務: [test_both_pk_outcomes_appear_in_playoffs: 同点でPK結果のある入替戦に、下位が勝つ場合と上位が勝つ場合の両方があることを確かめる]
#   処理: [1: 全シナリオの各操作の状態から、入替戦の記録と試合を対応させる; 2: 同点でPK結果がある入替戦だけ結果を集める; 3: 両方の結果があることを確かめる]
#   引数: [document: 参照fixtureの結果]
#   戻り値: [None: 検証に失敗するとassertionで落ちる]
# }
def test_both_pk_outcomes_appear_in_playoffs(document: dict) -> None:
    outcomes = set()
    for scenario in document["scenarios"]:
        for step in scenario["steps"]:
            fixtures = {str(fixture["id"]): fixture for fixture in step["state"]["fixtures"]}
            for event in step["state"]["promotion_events"]:
                fixture = fixtures.get(str(event["fixture_id"]))
                if fixture is None or "home_penalties" not in fixture:
                    continue
                if fixture.get("home_score") == fixture.get("away_score"):
                    outcomes.add(event["promoted"])
    assert outcomes == {True, False}


def test_each_scenario_records_every_step(document: dict) -> None:
    # 各操作の後に、結果・保存回数・状態が全て記録されていることを確かめます。
    for scenario in document["scenarios"]:
        for step in scenario["steps"]:
            assert set(step) == {"op", "result", "save_delta", "state"}, scenario["name"]
            assert "save_requests" in step["state"], scenario["name"]


def test_document_does_not_call_real_save(monkeypatch: pytest.MonkeyPatch) -> None:
    # 参照生成は代用品の保存だけを数え、実際のLeagueManager.saveを呼ばないことを確かめます。
    def forbidden(self) -> None:
        raise AssertionError("LeagueManager.save must not be called by the fixture")

    monkeypatch.setattr(LeagueManager, "save", forbidden)
    assert fixture.fixture_document()["counts"]["scenarios"] >= 24


def test_write_fixture_outputs_to_isolated_folder() -> None:
    # 書き出し先が隔離フォルダであり、原本の指紋だけを返すことを確かめます。
    output, before = fixture.write_fixture()
    assert output == fixture.FIXTURE_ROOT / "oracle.json"
    assert output.exists()
    assert set(before) == {str(fixture.LEAGUE_MANAGER_PATH)}
