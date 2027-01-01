"""作業資料生成の共通契約（JSON・終了コード・分類名・出力先の衝突）の試験。GitHubは実際に呼ばず、一時フォルダだけを使う。"""

from __future__ import annotations

import json
import subprocess
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

import pytest

from scripts.tools import context_pack as cp


ISSUE = {
    "number": 7,
    "title": "作業資料の試験",
    "url": "https://example.invalid/issues/7",
    "state": "OPEN",
    "labels": [{"name": "context"}],
    "body": "## 目的\n小さな目的\n## 完了条件\n検証する",
}


# {
#   責務: [fake_gh: GitHub CLIの呼出しを、固定のIssue一覧と単一Issueで置き換える]
#   処理: [1: issue viewなら単一Issueを返す; 2: issue listなら一覧を返す]
#   引数: [issues: issue listで返す一覧; command: 実行されるコマンドと引数]
#   戻り値: [object: 呼出し先が返すJSON値]
# }
def fake_gh(issues: list[dict]):
    def run(command: list[str]) -> object:
        if command[:3] == ["gh", "issue", "view"]:
            return ISSUE
        return issues

    return run


# {
#   責務: [use_root: 作業資料の出力先と設定ファイルの場所を一時フォルダへ向ける]
#   処理: [1: 一時フォルダを作る; 2: モジュールのリポジトリ直下を差し替える]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 差し替えの管理]
#   戻り値: [Path: 差し替えた一時フォルダ]
# }
@pytest.fixture
def root(tmp_path: Path, monkeypatch) -> Path:
    monkeypatch.setattr(cp, "ROOT", tmp_path)
    return tmp_path


# {
#   責務: [run_json: 作業資料の生成を実行し、終了コードと標準出力のJSONを返す]
#   処理: [1: GitHubの呼出しを固定の一覧で差し替えて実行する; 2: 標準出力を一つのJSONとして読む]
#   引数: [capsys: 標準出力の捕捉; argv: 引数列; issues: issue listで返す一覧]
#   戻り値: [tuple: 終了コードとJSON辞書]
# }
def run_json(capsys, argv: list[str], issues: list[dict] | None = None) -> tuple[int, dict]:
    with patch.object(cp, "run_command", side_effect=fake_gh([ISSUE] if issues is None else issues)):
        code = cp.main(argv)
    return code, json.loads(capsys.readouterr().out)


# {
#   責務: [test_dry_run_plans_without_writing: dry-runは作る予定を示し、出力フォルダを作らないことを確かめる]
#   処理: [1: dry-runでJSONを取る; 2: 予定の四件と未作成のフォルダを照合する]
#   引数: [root: 一時のリポジトリ直下; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_dry_run_plans_without_writing(root: Path, capsys) -> None:
    code, payload = run_json(capsys, ["--dry-run", "--json", "7"])

    assert code == 0
    assert payload["summary"]["dry_run"] is True
    assert {item["action"] for item in payload["artifacts"]} == {"would_modify"}
    assert len(payload["artifacts"]) == 4
    assert not (root / "context").exists()


# {
#   責務: [test_writes_pack_with_json_summary: 本実行で四つの資料を書き、要約にIssueの情報を入れることを確かめる]
#   処理: [1: JSONで本実行する; 2: 終了コード0、変更済みの四件、資料の存在を照合する]
#   引数: [root: 一時のリポジトリ直下; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_writes_pack_with_json_summary(root: Path, capsys) -> None:
    code, payload = run_json(capsys, ["--json", "7"])

    assert code == 0
    assert payload["summary"]["issue"] == 7
    assert payload["summary"]["context"] == "context/7"
    assert {item["action"] for item in payload["artifacts"]} == {"modified"}
    for name in ("task.md", "files.txt", "request.md", "validation.md"):
        assert (root / "context" / "7" / name).is_file()


# {
#   責務: [test_human_output_first_line_is_summary: 人向けの出力の先頭行が要約の文であることを確かめる]
#   処理: [1: 人向けに本実行する; 2: 先頭行と終了コードを照合する]
#   引数: [root: 一時のリポジトリ直下; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_human_output_first_line_is_summary(root: Path, capsys) -> None:
    with patch.object(cp, "run_command", side_effect=fake_gh([ISSUE])):
        assert cp.main(["7"]) == 0
    assert capsys.readouterr().out.splitlines()[0] == "Context pack: context/7"


# {
#   責務: [test_selects_next_issue_when_omitted: Issue番号を省略すると次の作業を選んで資料を書くことを確かめる]
#   処理: [1: 番号を省略して実行する; 2: 選ばれたIssue番号の資料ができることを照合する]
#   引数: [root: 一時のリポジトリ直下; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_selects_next_issue_when_omitted(root: Path, capsys) -> None:
    code, payload = run_json(capsys, ["--json"], issues=[ISSUE])

    assert code == 0
    assert payload["summary"]["issue"] == 7


# {
#   責務: [test_gh_failure_is_execution_failure: GitHub CLIの起動や終了の失敗を分類名gh-failedの終了コード3にする]
#   処理: [1: subprocess.runを失敗させる; 2: 終了コード3・分類名gh-failed・資料なしを照合する]
#   引数: [root: 一時のリポジトリ直下; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_gh_failure_is_execution_failure(root: Path, capsys) -> None:
    failure = subprocess.CalledProcessError(1, ["gh"])
    with patch.object(cp.subprocess, "run", side_effect=failure):
        code = cp.main(["--json", "7"])
    payload = json.loads(capsys.readouterr().out)

    assert code == 3
    assert payload["errors"][0]["rule"] == "gh-failed"
    assert not (root / "context").exists()


# {
#   責務: [test_gh_invalid_json_is_execution_failure: GitHub CLIの出力がJSONでなければ分類名gh-failedの終了コード3にする]
#   処理: [1: subprocess.runが壊れた出力を返すようにする; 2: 終了コード3・分類名gh-failedを照合する]
#   引数: [root: 一時のリポジトリ直下; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_gh_invalid_json_is_execution_failure(root: Path, capsys) -> None:
    with patch.object(cp.subprocess, "run", return_value=SimpleNamespace(stdout="{broken")):
        code = cp.main(["--json", "7"])
    payload = json.loads(capsys.readouterr().out)

    assert code == 3
    assert payload["errors"][0]["rule"] == "gh-failed"


# {
#   責務: [test_no_open_issue_is_execution_failure: 開いたIssueが無い時は分類名no-issueの終了コード3にする]
#   処理: [1: 空の一覧で番号を省略して実行する; 2: 終了コード3と分類名no-issueを照合する]
#   引数: [root: 一時のリポジトリ直下; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_no_open_issue_is_execution_failure(root: Path, capsys) -> None:
    code, payload = run_json(capsys, ["--json"], issues=[])

    assert code == 3
    assert payload["errors"][0]["rule"] == "no-issue"


# {
#   責務: [test_no_runnable_issue_is_execution_failure: 除外ラベルだけなら分類名no-runnable-issueの終了コード3にする]
#   処理: [1: 除外ラベルの設定と除外対象のIssueを作る; 2: 番号を省略して実行する; 3: 終了コード3と分類名を照合する]
#   引数: [root: 一時のリポジトリ直下; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_no_runnable_issue_is_execution_failure(root: Path, capsys) -> None:
    (root / "task_selection.json").write_text(json.dumps({"excluded_labels": ["tracking"]}), encoding="utf-8")
    tracking = {"number": 3, "title": "追跡", "labels": [{"name": "tracking"}]}

    code, payload = run_json(capsys, ["--json"], issues=[tracking])

    assert code == 3
    assert payload["errors"][0]["rule"] == "no-runnable-issue"


# {
#   責務: [test_invalid_policy_is_validation_failure: 設定ファイルが不正なら分類名invalid-dataの終了コード1にする]
#   処理: [1: 不正な設定ファイルを置く; 2: 番号を省略して実行する; 3: 終了コード1と分類名invalid-dataを照合する]
#   引数: [root: 一時のリポジトリ直下; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_invalid_policy_is_validation_failure(root: Path, capsys) -> None:
    (root / "task_selection.json").write_text(json.dumps({"excluded_labels": "tracking"}), encoding="utf-8")

    code, payload = run_json(capsys, ["--json"], issues=[ISSUE])

    assert code == 1
    assert payload["errors"][0]["rule"] == "invalid-data"


# {
#   責務: [test_output_overlapping_pack_is_refused: 結果JSONの出力先が資料と重なれば、書く前に終了コード2で断る]
#   処理: [1: 資料のtask.mdを出力先にして実行する; 2: 終了コード2・分類名output-conflictsと、資料を書いていないことを照合する]
#   引数: [root: 一時のリポジトリ直下; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_output_overlapping_pack_is_refused(root: Path, capsys) -> None:
    target = root / "context" / "7" / "task.md"

    code, payload = run_json(capsys, ["--json", "--output", str(target), "7"])

    assert code == 2
    assert payload["errors"][0]["rule"] == "output-conflicts"
    assert not target.exists()


# {
#   責務: [test_output_overlapping_policy_is_refused: 結果JSONの出力先が設定ファイルと同じなら、読む前に終了コード2で断る]
#   処理: [1: 設定ファイルの内容を保存して出力先に指定する; 2: 番号を指定して実行する; 3: 終了コード2・分類名output-conflictsと設定ファイルの無変更を照合する]
#   引数: [root: 一時のリポジトリ直下; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_output_overlapping_policy_is_refused(root: Path, capsys) -> None:
    policy = root / "task_selection.json"
    policy.write_text(json.dumps({"excluded_labels": []}), encoding="utf-8")

    code, payload = run_json(capsys, ["--json", "--overwrite", "--output", str(policy), "7"])

    assert code == 2
    assert payload["errors"][0]["rule"] == "output-conflicts"
    assert json.loads(policy.read_text(encoding="utf-8")) == {"excluded_labels": []}


# {
#   責務: [test_output_outside_pack_is_written: 資料の外への結果出力は通り、結果JSONを書くことを確かめる]
#   処理: [1: 一時フォルダの別の場所を出力先にして実行する; 2: 終了コード0と結果JSONの存在を照合する]
#   引数: [root: 一時のリポジトリ直下; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_output_outside_pack_is_written(root: Path, capsys) -> None:
    output = root / "report" / "result.json"

    code, _ = run_json(capsys, ["--json", "--output", str(output), "7"])

    assert code == 0
    assert json.loads(output.read_text(encoding="utf-8"))["status"] == "pass"


# {
#   責務: [test_bad_issue_number_is_usage_error: 番号に数字以外を指定すると使い方の誤り（終了コード2）をJSONで返す]
#   処理: [1: 数字でない番号で実行する; 2: 終了コード2と分類名invalid-usageを照合する]
#   引数: [capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_bad_issue_number_is_usage_error(capsys) -> None:
    with pytest.raises(SystemExit) as raised:
        cp.main(["--json", "abc"])
    payload = json.loads(capsys.readouterr().out)

    assert raised.value.code == 2
    assert payload["errors"][0]["rule"] == "invalid-usage"
