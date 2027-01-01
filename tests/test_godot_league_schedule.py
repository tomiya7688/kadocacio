"""リーグ日程と順位表のPython参照fixtureが決定的で、実際のLeagueManagerの静的計算と一致することを確かめます。"""

from __future__ import annotations

from scripts.league.league_manager import LeagueManager
from scripts.tools import godot_league_schedule_fixture as fixture


def _manager_stub() -> LeagueManager:
    # 静的な計算は実体化を避けて呼べるため、属性を持たない空のインスタンスを使います。
    return LeagueManager.__new__(LeagueManager)


def test_fixture_document_is_deterministic() -> None:
    # 固定seedの乱数だけを使うため、同じ入力からは同じ参照結果が得られることを確かめます。
    assert fixture.fixture_document() == fixture.fixture_document()


def test_round_robin_matches_real_manager() -> None:
    # スタブ経由の総当りが、実際のLeagueManagerの節の並びと一致することを確かめます。
    document = fixture.fixture_document()
    manager = _manager_stub()
    for case in document["round_robin"]:
        expected = [[tuple(game) for game in games] for games in manager._round_robin_rounds(case["team_ids"])]
        actual = [[tuple(game) for game in games] for games in case["rounds"]]
        assert actual == expected, case["name"]


def test_promotion_playoff_day_matches_real_manager() -> None:
    # 入替戦日の計算が、実際のLeagueManagerの静的メソッドと年ごとに一致することを確かめます。
    document = fixture.fixture_document()
    for case in document["promotion_playoff_day"]:
        assert case["day"] == LeagueManager.promotion_playoff_day(case["year"]), case["name"]


def test_stub_schedule_matches_real_round_robin_counts() -> None:
    # スタブで作った日程のリーグごとの試合数が、実際の総当りの試合数と一致することを確かめます。
    document = fixture.fixture_document()
    manager = _manager_stub()
    for case in document["regular_fixtures"]:
        for entry in case["leagues"]:
            expected_games = sum(len(games) for games in manager._round_robin_rounds(entry["team_ids"]))
            actual_games = sum(1 for row in case["fixtures"] if row["league"] == entry["name"])
            assert actual_games == expected_games, f"{case['name']}:{entry['name']}"


def test_case_counts_meet_minimums() -> None:
    # Godot検査の下限を、参照生成の段階でも確かめて取りこぼしを防ぎます。
    counts = fixture.fixture_document()["counts"]
    assert counts["round_robin"] >= 22
    assert counts["promotion_playoff_day"] >= 40
    assert counts["regular_fixtures"] >= 80
    assert counts["standings"] >= 120
    assert counts["multi_league"] > 0


def test_write_fixture_outputs_to_isolated_folder() -> None:
    # 書き出し先が隔離フォルダであり、原本の指紋を返すことを確かめます。
    output, before = fixture.write_fixture()
    assert output == fixture.FIXTURE_ROOT / "oracle.json"
    assert output.exists()
    assert set(before) == {str(fixture.LEAGUE_MANAGER_PATH)}
