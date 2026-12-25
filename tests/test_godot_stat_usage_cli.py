"""godot_stat_usageのCLI（--json・--write・--dry-run）の終了コードと保存の扱いを、一時フォルダの合成入力で検査する試験。"""

from __future__ import annotations

import json

import pytest

from scripts.tools import godot_stat_usage as usage


# {
#   責務: [project: 合成の契約・player.py・GDファイルを一時フォルダに作り、PROJECT_ROOTを差し替える]
#   処理: [1: 主キーAlphaと旧キーKickの契約を書く; 2: Alphaを読むplayer.pyを書く; 3: 渡された本文のGDファイルを書く; 4: PROJECT_ROOTを差し替える]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 変数の一時差し替え; gd_text: godot/scripts/match/a.gdの本文]
#   戻り値: [Path: 合成プロジェクトのルート]
# }
def _project(tmp_path, monkeypatch, gd_text: str):
    root = tmp_path / "project"
    contract = {"stat_keys": ["Alpha", "Kick"], "style_fields": {}, "stat_fallbacks": {"Alpha": "Kick"}}
    (root / "godot/data").mkdir(parents=True)
    (root / "godot/data/team_contract.json").write_text(json.dumps(contract), encoding="utf-8")
    (root / "scripts/match").mkdir(parents=True)
    (root / "scripts/match/player.py").write_text(
        'self.alpha = player_stat(raw, "Alpha", legacy_key="Kick")\n', encoding="utf-8"
    )
    (root / "godot/scripts/match").mkdir(parents=True)
    (root / "godot/scripts/match/a.gd").write_text(gd_text, encoding="utf-8")
    (root / "doc").mkdir()
    monkeypatch.setattr(usage, "PROJECT_ROOT", root)
    return root


USED = 'var x = player_stat("Alpha")\n'
UNUSED = "var x = 1\n"


# {
#   責務: [test_check_json_passes_after_write: 生成した表を--check --jsonで通過（0）させることを確認する]
#   処理: [1: --writeで表を作る; 2: --check --jsonで0とstatus passを確認する]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 変数の差し替え; capsys: 標準出力の捕捉]
#   戻り値: [None: 結果が違えば試験失敗]
# }
def test_check_json_passes_after_write(tmp_path, monkeypatch, capsys):
    _project(tmp_path, monkeypatch, USED)
    assert usage.main(["--write"]) == 0
    capsys.readouterr()
    assert usage.main(["--check", "--json"]) == 0
    assert json.loads(capsys.readouterr().out)["status"] == "pass"


# {
#   責務: [test_unused_key_is_validation_failure_in_json: 未参照の主キーを終了コード1と分類名で報告することを確認する]
#   処理: [1: 未参照の本文で表を作る; 2: --check --jsonで1を確認する; 3: 分類名unused-primary-keyを確認する]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 変数の差し替え; capsys: 標準出力の捕捉]
#   戻り値: [None: 判定が違えば試験失敗]
# }
def test_unused_key_is_validation_failure_in_json(tmp_path, monkeypatch, capsys):
    _project(tmp_path, monkeypatch, UNUSED)
    usage.main(["--write"])
    capsys.readouterr()
    assert usage.main(["--check", "--json"]) == 1
    payload = json.loads(capsys.readouterr().out)
    assert payload["errors"][0]["rule"] == "unused-primary-key"
    assert payload["errors"][0]["reason"] == "Alpha"


# {
#   責務: [test_stale_doc_is_reported: 表と生成結果が違う時、stale-docとして終了コード1にすることを確認する]
#   処理: [1: 表を作って書き換える; 2: --check --jsonで1と分類名stale-docを確認する]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 変数の差し替え; capsys: 標準出力の捕捉]
#   戻り値: [None: 判定が違えば試験失敗]
# }
def test_stale_doc_is_reported(tmp_path, monkeypatch, capsys):
    root = _project(tmp_path, monkeypatch, USED)
    usage.main(["--write"])
    (root / usage.DOC_RELATIVE).write_text("edited\n", encoding="utf-8")
    capsys.readouterr()
    assert usage.main(["--check", "--json"]) == 1
    assert json.loads(capsys.readouterr().out)["errors"][0]["rule"] == "stale-doc"


# {
#   責務: [test_write_dry_run_and_real_write_in_json: --write --dry-runは書かず、--writeは原子的に書き、一時ファイルを残さないことを確認する]
#   処理: [1: dry-runで表が無いことを確認する; 2: 実行で表が出来て他のファイルが残らないことを確認する]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 変数の差し替え; capsys: 標準出力の捕捉]
#   戻り値: [None: 書込みの扱いが違えば試験失敗]
# }
def test_write_dry_run_and_real_write_in_json(tmp_path, monkeypatch, capsys):
    root = _project(tmp_path, monkeypatch, USED)
    assert usage.main(["--write", "--dry-run", "--json"]) == 0
    assert not (root / usage.DOC_RELATIVE).exists()
    assert json.loads(capsys.readouterr().out)["artifacts"][0]["action"] == "would_modify"
    assert usage.main(["--write", "--json"]) == 0
    assert json.loads(capsys.readouterr().out)["artifacts"][0]["action"] == "modified"
    assert sorted(p.name for p in (root / "doc").iterdir()) == [usage.DOC_RELATIVE.name]


# {
#   責務: [test_dry_run_without_write_is_usage_error: --dry-runを--writeなしで使うと使い方の誤り（2）にすることを確認する]
#   処理: [1: 人向けとJSONの両方で2を確認する]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 変数の差し替え; capsys: 標準出力の捕捉]
#   戻り値: [None: 終了コードが違えば試験失敗]
# }
def test_dry_run_without_write_is_usage_error(tmp_path, monkeypatch, capsys):
    _project(tmp_path, monkeypatch, USED)
    assert usage.main(["--dry-run"]) == 2
    capsys.readouterr()
    assert usage.main(["--dry-run", "--json"]) == 2
    assert json.loads(capsys.readouterr().out)["errors"][0]["rule"] == "invalid-usage"


# {
#   責務: [test_missing_contract_is_error_two: 契約が読めない時は終了コード2で、人向けもJSONも失敗と示すことを確認する]
#   処理: [1: 契約の無いフォルダで人向けに2を確認する; 2: JSONで2とstatus failを確認する]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 変数の差し替え; capsys: 標準出力の捕捉]
#   戻り値: [None: 判定が違えば試験失敗]
# }
def test_missing_contract_is_error_two(tmp_path, monkeypatch, capsys):
    root = tmp_path / "empty"
    root.mkdir()
    monkeypatch.setattr(usage, "PROJECT_ROOT", root)
    assert usage.main(["--check"]) == 2
    assert "GODOT STAT USAGE: ERROR" in capsys.readouterr().out
    assert usage.main(["--check", "--json"]) == 2
    assert json.loads(capsys.readouterr().out)["status"] == "fail"


# {
#   責務: [test_plain_json_summarizes_rows: 表示のみの--jsonが行数と未参照キーを出すことを確認する]
#   処理: [1: --jsonで0を確認する; 2: 行数が1であることを確認する]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 変数の差し替え; capsys: 標準出力の捕捉]
#   戻り値: [None: 結果が違えば試験失敗]
# }
def test_plain_json_summarizes_rows(tmp_path, monkeypatch, capsys):
    _project(tmp_path, monkeypatch, USED)
    assert usage.main(["--json"]) == 0
    payload = json.loads(capsys.readouterr().out)
    assert payload["summary"]["rows"] == 2
    assert payload["summary"]["unused"] == []


# {
#   責務: [test_json_argument_conflict_is_json_usage_error: --jsonと排他指定の引数誤りをJSONで返し、終了コード2を保つことを確かめる]
#   処理: [1: --writeと--checkを同時に--jsonで渡す; 2: 終了コード2（SystemExit）になることを確かめる; 3: 標準出力がJSON1つでinvalid-usageであることを確かめる]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 変数の差し替え; capsys: 標準出力の捕捉]
#   戻り値: [None: 判定が違えば試験失敗]
# }
def test_json_argument_conflict_is_json_usage_error(tmp_path, monkeypatch, capsys):
    _project(tmp_path, monkeypatch, USED)
    with pytest.raises(SystemExit) as info:
        usage.main(["--json", "--write", "--check"])
    assert info.value.code == 2
    payload = json.loads(capsys.readouterr().out)
    assert payload["errors"][0]["rule"] == "invalid-usage"
