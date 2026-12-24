"""リーグのセーブ処理のPython参照fixtureが、隔離した場所だけを使い、必要な場面を含むことを確かめます。"""

from __future__ import annotations

import json
from pathlib import Path

import pytest

from scripts.league import league_manager
from scripts.tools import godot_league_save_fixture as fixture


# {
#   責務: [document: 全テストで共有する参照データを一度だけ作ります]
#   処理: [1: fixture_documentを呼びます]
#   引数: []
#   戻り値: [dict: 参照データ]
# }
@pytest.fixture(scope="module")
def document() -> dict:
    return fixture.fixture_document()


# {
#   責務: [_write_godot_like: 参照の期待値を、Godotが書いたセーブの代わりに置きます]
#   処理: [1: 3場面の期待値へ日時を加えて書きます]
#   引数: [folder: 出力先; document: 参照データ]
#   戻り値: [None: ファイルを作ります]
# }
def _write_godot_like(folder: Path, document: dict) -> None:
    payloads = {
        "legacy": document["legacy"]["expected"],
        "new": document["season"]["new_expected"],
        "loaded": document["season"]["loaded_expected"],
    }
    for name, payload in payloads.items():
        text = json.dumps(payload | {"saved_at": "2026-01-01T00:00:00"}, ensure_ascii=False)
        (folder / f"{name}.json").write_text(text, encoding="utf-8")


def test_module_paths_are_restored(document: dict) -> None:
    # 差し替えた保存先が、参照生成の後に本番の値へ戻ることを確かめます。
    assert league_manager.LEAGUE_SAVE_DIR.name == "league_save"
    assert document["legacy"]["backups"] == ["自動セーブ.json.v0.bak"]
    assert document["season"]["created_name"] == "テスト枠.json"
    assert json.loads(document["season"]["new_text"])["format_version"] == 1


def test_document_contains_both_outcomes(document: dict) -> None:
    for key in ("format_cases", "apply_cases"):
        assert {case["ok"] for case in document[key]} == {True, False}
    assert any(case["python_ok"] and not case["godot_ok"] for case in document["snapshot_cases"])
    listing = document["listing"]["expected"]
    assert listing["正常.json"]["loadable"]
    assert sum(not item["loadable"] for item in listing.values()) == len(listing) - 1
    assert document["season"]["loaded_expected"]["チームスナップショット"]["team:moved"]


def test_reference_load_failure_is_reported(monkeypatch: pytest.MonkeyPatch) -> None:
    # 参照の読込が失敗した時は、空の期待値を作らずに止めます。
    original = league_manager.LeagueManager._load_state

    def failing(self, path=None) -> bool:
        result = original(self, path)
        self.last_load_error = "失敗"
        return result

    monkeypatch.setattr(league_manager.LeagueManager, "_load_state", failing)
    with pytest.raises(ValueError, match="reference load failed"):
        fixture.season_scenario()


def test_verify_accepts_reference_saves(tmp_path: Path, document: dict) -> None:
    _write_godot_like(tmp_path, document)
    assert fixture.verify_godot_saves(tmp_path, document) == []


def test_verify_reports_missing_broken_and_changed_saves(tmp_path: Path, document: dict) -> None:
    _write_godot_like(tmp_path, document)
    (tmp_path / "legacy.json").unlink()
    (tmp_path / "new.json").write_text("{broken", encoding="utf-8")
    changed = json.loads((tmp_path / "loaded.json").read_text(encoding="utf-8"))
    changed["day"] = 999
    del changed["チームスナップショット"]["team:moved"]
    (tmp_path / "loaded.json").write_text(json.dumps(changed, ensure_ascii=False), encoding="utf-8")
    problems = fixture.verify_godot_saves(tmp_path, document)
    assert "legacy: Godotの保存がありません" in problems
    assert any(problem.startswith("new: ") for problem in problems)
    assert "loaded: day が変わりました" in problems
    assert "loaded: チームスナップショットの対象が変わりました" in problems


def test_write_fixture_outputs_to_isolated_folder() -> None:
    stale = fixture.FIXTURE_ROOT / "godot_saves"
    stale.mkdir(parents=True, exist_ok=True)
    output, before = fixture.write_fixture()
    assert output == fixture.FIXTURE_ROOT / "oracle.json"
    assert output.exists()
    assert not stale.exists()
    assert set(before) == {str(path) for path in fixture.SOURCES}
