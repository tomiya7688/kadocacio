"""context_docsのCLI（--json・--dry-run・--output・--check）の終了コードと出力先の扱いを検査する試験。"""

from __future__ import annotations

import json

import pytest

from scripts.tools import context_docs


# {
#   責務: [_spec: 試験用の資料フォルダの仕様を作る]
#   処理: [1: 全項目を埋めた仕様を返す]
#   引数: []
#   戻り値: [dict: CONTEXT_SPECSの一件]
# }
def _spec() -> dict:
    return {
        "responsibility": "Sample responsibility.",
        "entrypoints": ("a.py",),
        "classes": ("A",),
        "data": ("data",),
        "allowed": ("x",),
        "forbidden": ("y",),
        "read_first": ("z",),
        "ignore": ("i",),
        "related": ("AGENTS.md",),
    }


# {
#   責務: [env: 一時リポジトリをROOTとCONTEXT_SPECSに差し替えて、試験用の資料フォルダを1つ用意する]
#   処理: [1: scripts/oneと本文のあるa.pyを作る; 2: ROOTとCONTEXT_SPECSを差し替える; 3: ルートを返す]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 変数の一時差し替え]
#   戻り値: [Path: 試験用リポジトリのルート]
# }
@pytest.fixture
def env(tmp_path, monkeypatch):
    root = tmp_path / "repo"
    (root / "scripts" / "one").mkdir(parents=True)
    (root / "scripts" / "one" / "a.py").write_text("x = 1\n", encoding="utf-8")
    monkeypatch.setattr(context_docs, "ROOT", root)
    monkeypatch.setattr(context_docs, "CONTEXT_SPECS", {"scripts/one": _spec()})
    return root


# {
#   責務: [test_generate_then_check_passes: 生成したCONTEXT.mdが検査で通ることを確認する]
#   処理: [1: 引数なしで生成して0を確認する; 2: --checkで0を確認する]
#   引数: [env: 試験用リポジトリ; capsys: 標準出力の捕捉]
#   戻り値: [None: 結果が違えば試験失敗]
# }
def test_generate_then_check_passes(env, capsys):
    target = env / "scripts" / "one" / "CONTEXT.md"
    assert context_docs.main([]) == 0
    assert target.is_file()
    assert "CONTEXT DOCS: GENERATED (1)" in capsys.readouterr().out
    assert context_docs.main(["--check"]) == 0
    assert "CONTEXT DOCS: PASS" in capsys.readouterr().out


# {
#   責務: [test_missing_context_is_validation_failure_in_json: 無いCONTEXT.mdを終了コード1の検証失敗として分類し、書かないことを確認する]
#   処理: [1: --check --jsonで1を確認する; 2: 分類名stale-contextを確認する; 3: ファイルが作られていないことを確認する]
#   引数: [env: 試験用リポジトリ; capsys: 標準出力の捕捉]
#   戻り値: [None: 判定が違えば試験失敗]
# }
def test_missing_context_is_validation_failure_in_json(env, capsys):
    assert context_docs.main(["--check", "--json"]) == 1
    payload = json.loads(capsys.readouterr().out)
    assert payload["status"] == "fail"
    assert payload["errors"][0]["rule"] == "stale-context"
    assert not (env / "scripts" / "one" / "CONTEXT.md").exists()


# {
#   責務: [test_stale_content_is_detected: 内容が変わったCONTEXT.mdを古いものとして検出することを確認する]
#   処理: [1: 生成する; 2: 本文を書き換える; 3: --checkで1を確認する]
#   引数: [env: 試験用リポジトリ; capsys: 標準出力の捕捉]
#   戻り値: [None: 検出できなければ試験失敗]
# }
def test_stale_content_is_detected(env, capsys):
    assert context_docs.main([]) == 0
    (env / "scripts" / "one" / "CONTEXT.md").write_text("edited\n", encoding="utf-8")
    assert context_docs.main(["--check"]) == 1
    capsys.readouterr()


# {
#   責務: [test_dry_run_lists_without_writing: --dry-runが書かず、予定だけを表示することを確認する]
#   処理: [1: --dry-runで0を確認する; 2: ファイルが無いままであることを確認する; 3: 予定の件数を確認する]
#   引数: [env: 試験用リポジトリ; capsys: 標準出力の捕捉]
#   戻り値: [None: 書いてしまえば試験失敗]
# }
def test_dry_run_lists_without_writing(env, capsys):
    assert context_docs.main(["--dry-run"]) == 0
    assert not (env / "scripts" / "one" / "CONTEXT.md").exists()
    assert "WOULD GENERATE (1)" in capsys.readouterr().out


# {
#   責務: [test_check_with_dry_run_is_usage_error: --checkと--dry-runの同時指定を使い方の誤り（2）にすることを確認する]
#   処理: [1: 同時指定で2を確認する; 2: 何も書かれていないことを確認する]
#   引数: [env: 試験用リポジトリ; capsys: 標準出力の捕捉]
#   戻り値: [None: 終了コードが違えば試験失敗]
# }
def test_check_with_dry_run_is_usage_error(env, capsys):
    with pytest.raises(SystemExit) as excinfo:
        context_docs.main(["--check", "--dry-run"])
    assert excinfo.value.code == 2
    capsys.readouterr()
    assert not (env / "scripts" / "one" / "CONTEXT.md").exists()


# {
#   責務: [test_output_on_a_context_file_is_rejected: --outputが生成対象と重なる時、書く前に終了コード2で断ることを確認する]
#   処理: [1: 生成対象を--outputに指定する; 2: 終了コード2とoutput-conflictsを確認する; 3: 対象ファイルが作られていないことを確認する]
#   引数: [env: 試験用リポジトリ; capsys: 標準出力の捕捉]
#   戻り値: [None: 重なりを通せば試験失敗]
# }
def test_output_on_a_context_file_is_rejected(env, capsys):
    target = env / "scripts" / "one" / "CONTEXT.md"
    assert context_docs.main(["--json", "--output", str(target), "--overwrite"]) == 2
    payload = json.loads(capsys.readouterr().out)
    assert payload["errors"][0]["rule"] == "output-conflicts"
    assert not target.exists()


# {
#   責務: [test_output_json_is_written_after_generation: --outputの結果JSONが生成後に書かれることを確認する]
#   処理: [1: 結果ファイルを指定して生成する; 2: 結果ファイルの状態がpassであることを確認する]
#   引数: [env: 試験用リポジトリ; tmp_path: 結果ファイルの置き場; capsys: 標準出力の捕捉]
#   戻り値: [None: 結果が無ければ試験失敗]
# }
def test_output_json_is_written_after_generation(env, tmp_path, capsys):
    report = tmp_path / "result.json"
    assert context_docs.main(["--json", "--output", str(report)]) == 0
    capsys.readouterr()
    assert json.loads(report.read_text(encoding="utf-8"))["status"] == "pass"
    assert (env / "scripts" / "one" / "CONTEXT.md").is_file()


# {
#   責務: [test_parse_args_defaults_to_generation: 既定の引数が生成（検査なし）になることを確認する]
#   処理: [1: 引数なしのcheckがFalseであることを確認する; 2: --checkでTrueになることを確認する]
#   引数: []
#   戻り値: [None: 既定が違えば試験失敗]
# }
def test_parse_args_defaults_to_generation():
    assert context_docs.parse_args([]).check is False
    assert context_docs.parse_args(["--check"]).check is True
