"""リーグ試合の種のfixtureが、Pythonの種と一致し、2^63以上の値を含み、ログ領域だけへ書かれることを確かめます。"""

from __future__ import annotations

import json

from scripts.core.match_seed import league_fixture_seed
from scripts.tools import godot_league_match_fixture as fixture


def test_cases_match_python_seed_and_cover_high_bit():
    # 日本語名・空文字・先頭ビットが立つ種をまとめて確かめます。
    cases = fixture.build_cases()
    assert len(cases) >= 5
    for case in cases:
        expected = league_fixture_seed(case["fixture_id"], case["home_name"], case["away_name"])
        assert case["seed"] == str(expected)
    assert any(int(case["seed"]) >= 2**63 for case in cases)


def test_write_fixture_writes_only_the_log_folder(tmp_path, monkeypatch):
    # 出力先を一時フォルダへ向け、書かれたJSONの形式と内容を確かめます。
    monkeypatch.setattr(fixture, "FIXTURE_ROOT", tmp_path / "league_match")
    path = fixture.write_fixture()
    assert path.parent == tmp_path / "league_match"
    payload = json.loads(path.read_text(encoding="utf-8"))
    assert payload["format"] == fixture.FORMAT_NAME
    assert payload["version"] == fixture.FORMAT_VERSION
    assert payload["cases"] == fixture.build_cases()
