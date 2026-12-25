"""リーグ編集のPython参照fixtureが、各場面で成功と失敗を含み、隔離した場所だけへ書くことを確かめます。"""

from __future__ import annotations

import json
from collections.abc import Iterator
from pathlib import Path

import pytest

from scripts.league import league_manager
from scripts.league.league_manager import LeagueManager
from scripts.tools import godot_league_editor_fixture as fixture
from scripts.tools.godot_league_save_fixture import python_choice


# {
#   責務: [document: 全テストで共有する編集fixtureの参照データを一度だけ作ります]
#   処理: [1: fixture_documentを呼びます]
#   引数: []
#   戻り値: [dict: 参照データ]
# }
@pytest.fixture(scope="module")
def document() -> dict:
    return fixture.fixture_document()


# {
#   責務: [manager: 隔離した一時フォルダの中で、試験用の編集LeagueManagerを1件作ります]
#   処理: [1: 隔離を有効にしてチームの選択肢を作ります; 2: LeagueManagerを作り新規セーブを作ります; 3: 試験の間は隔離を保ち、終わったら戻します]
#   引数: [tmp_path: 一時フォルダ]
#   戻り値: [Iterator[LeagueManager]: 保存先が隔離された編集対象]
# }
@pytest.fixture
def manager(tmp_path: Path) -> Iterator[LeagueManager]:
    items, _ids = fixture.teams()
    with fixture.isolated_files(tmp_path):
        instance = LeagueManager([python_choice(item) for item in items], template_id="default")
        instance.create_new_save(fixture.SAVE_NAME)
        yield instance


def test_every_scenario_has_success_and_failure(document: dict) -> None:
    # 保存先のある場面は、成功（空文字）と失敗（文言）の両方を含むことを確かめます。
    # 保存先の無い場面は、操作を実行するだけで失敗の文言を求めません（保存が起きない場面）。
    for scenario in document["scenarios"]:
        results = [record["result"] for record in scenario["records"]]
        assert "" in results, scenario["name"]
        if scenario["save_path"]:
            assert any(isinstance(result, str) and result for result in results), scenario["name"]


def test_document_records_match_steps(document: dict) -> None:
    # 記録は操作ごとに1件ずつ、同じ順に作られることを確かめます。
    for scenario in document["scenarios"]:
        assert len(scenario["records"]) == len(scenario["steps"])
        for step, record in zip(scenario["steps"], scenario["records"], strict=True):
            assert record["op"] == step["op"]
    template_ops = document["template_ops"]
    assert len(template_ops["records"]) == len(template_ops["steps"])


def test_template_ops_cover_success_and_failure(document: dict) -> None:
    # テンプレートの操作列にも、成功と失敗の両方が含まれることを確かめます。
    results = [record["result"] for record in document["template_ops"]["records"]]
    assert any(result == "" for result in results)
    assert any(isinstance(result, str) and result for result in results)
    assert any(isinstance(result, dict) and result.get("ok") is False for result in results)


def test_module_paths_are_restored_after_isolation(tmp_path: Path) -> None:
    # 隔離の中では保存先が一時フォルダになり、終了後に本番の値へ戻ることを確かめます。
    original_dir = league_manager.LEAGUE_SAVE_DIR
    original_state = league_manager.LEAGUE_STATE_PATH
    with fixture.isolated_files(tmp_path):
        assert league_manager.LEAGUE_SAVE_DIR == tmp_path / "saves"
        assert league_manager.LEAGUE_STATE_PATH == tmp_path / "league_state.json"
    assert league_manager.LEAGUE_SAVE_DIR == original_dir
    assert league_manager.LEAGUE_STATE_PATH == original_state
    assert original_dir.name == "league_save"


def test_isolation_restores_paths_after_error(tmp_path: Path) -> None:
    # 途中で例外が出ても、保存先が本番の値へ戻ることを確かめます。
    original_dir = league_manager.LEAGUE_SAVE_DIR
    with pytest.raises(RuntimeError), fixture.isolated_files(tmp_path):
        raise RuntimeError("試験")
    assert league_manager.LEAGUE_SAVE_DIR == original_dir


def test_run_step_rejects_unknown_operation(manager: LeagueManager) -> None:
    # 未知の操作名は、ツールの失敗として例外になることを確かめます。
    with pytest.raises(ValueError, match="未知の操作: no_such_op"):
        fixture.run_step(manager, {"op": "no_such_op"})


def test_run_step_returns_value_error_text(manager: LeagueManager, monkeypatch: pytest.MonkeyPatch) -> None:
    # 編集操作が ValueError を投げた時は、例外ではなく文言として返ることを確かめます。
    def raising(_manager: LeagueManager, _args: dict) -> object:
        raise ValueError("試験の文言")

    monkeypatch.setitem(fixture.EDITOR_OPS, "boom", raising)
    assert fixture.run_step(manager, {"op": "boom", "args": {}}) == "試験の文言"


def test_set_fixture_day_missing_index_is_reported(manager: LeagueManager) -> None:
    # 存在しない番号の試合は、試合が見つからない文言になることを確かめます。
    result = fixture.run_step(manager, {"op": "set_fixture_day", "args": {"index": 10**6, "day": 3}})
    assert result == "試合が見つかりません"


def test_run_template_ops_unknown_operation_is_recorded(tmp_path: Path) -> None:
    # テンプレートの未知の操作名は例外で止めず、OTHERの失敗として記録されることを確かめます。
    records = fixture.run_template_ops({"leagues.json": "{}"}, [{"op": "bogus", "args": {}}])
    assert records[0]["result"] == "OTHER"


def test_snapshot_of_empty_folder_is_empty(tmp_path: Path) -> None:
    # 何も無いフォルダの中身は空として集められ、存在しない既定ファイルを読まないことを確かめます。
    assert fixture.snapshot(tmp_path) == {}


@pytest.mark.parametrize(
    ("error", "expected"),
    [
        (FileNotFoundError("x"), "テンプレートが見つかりません"),
        (json.JSONDecodeError("bad", "{", 0), "OTHER"),
        (UnicodeDecodeError("utf-8", b"\xff", 0, 1, "bad"), "OTHER"),
        (OSError("disk"), "OTHER"),
        (ValueError("テンプレートIDが不正です"), "テンプレートIDが不正です"),
        (ValueError("想定外の文言"), "OTHER"),
    ],
)
def test_classify_maps_failures_to_known_texts(error: BaseException, expected: str) -> None:
    # 失敗の分類が、既知の文言とそれ以外（OTHER）へ正しく分かれることを確かめます。
    assert fixture.classify(error) == expected


def test_write_fixture_writes_only_to_isolated_root(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    # 書出し先を一時フォルダへ差し替え、期待値が隔離先に書かれ、原本が変わらないことを確かめます。
    root = tmp_path / "out"
    stale = root / "godot_editor" / "stale.txt"
    stale.parent.mkdir(parents=True)
    stale.write_text("古い", encoding="utf-8")
    monkeypatch.setattr(fixture, "FIXTURE_ROOT", root)
    checked: list[dict] = []

    def record_check(before: dict) -> None:
        checked.append(before)

    monkeypatch.setattr(fixture, "assert_sources_unchanged", record_check)
    output, before = fixture.write_fixture()
    assert output == root / "oracle.json"
    assert not stale.exists()
    data = json.loads(output.read_text(encoding="utf-8"))
    assert {"teams", "template_ops", "scenarios"} <= set(data)
    assert checked == [before]
    assert before, "原本の指紋が空ではないこと"


def test_write_fixture_checks_sources_even_when_writing_fails(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    # 書出しが失敗しても、原本の確認が必ず行われることを確かめます。
    monkeypatch.setattr(fixture, "FIXTURE_ROOT", tmp_path / "out")
    checked: list[dict] = []
    monkeypatch.setattr(fixture, "assert_sources_unchanged", lambda before: checked.append(before))

    def failing_document() -> dict:
        raise OSError("試験")

    monkeypatch.setattr(fixture, "fixture_document", failing_document)
    with pytest.raises(OSError):
        fixture.write_fixture()
    assert len(checked) == 1


def test_write_fixture_reports_changed_source(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    # 原本が変わったことを検出した時は、失敗として例外になることを確かめます。
    monkeypatch.setattr(fixture, "FIXTURE_ROOT", tmp_path / "out")

    def changed(before: dict) -> None:
        raise AssertionError("原本が変わりました")

    monkeypatch.setattr(fixture, "assert_sources_unchanged", changed)
    with pytest.raises(AssertionError, match="原本が変わりました"):
        fixture.write_fixture()
