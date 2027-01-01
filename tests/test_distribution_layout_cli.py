"""配布フォルダ検査・初期配置の共通契約（JSON・終了コード・出力先の衝突）の試験。一時フォルダだけを使う。"""

from __future__ import annotations

import json
from pathlib import Path

import pytest

from scripts.tools import distribution_layout as dl


# {
#   責務: [make_source: 初期配置の元になる三つの設定ファイルを一時フォルダに作る]
#   処理: [1: 元フォルダを作る; 2: 既定の三つのJSONを書く]
#   引数: [root: 元フォルダにする一時フォルダ]
#   戻り値: [Path: 作った元フォルダ]
# }
def make_source(root: Path) -> Path:
    root.mkdir(parents=True, exist_ok=True)
    (root / "performance_settings.json").write_text(json.dumps({"CPU使用率上限": 100}, ensure_ascii=False), encoding="utf-8")
    (root / "leagues.json").write_text(json.dumps({"リーグ一覧": []}, ensure_ascii=False), encoding="utf-8")
    (root / "league_state.json").write_text(json.dumps({"year": 1}, ensure_ascii=False), encoding="utf-8")
    return root


# {
#   責務: [make_build_root: 実行ファイルと内部フォルダを持つ配布フォルダを一時フォルダに作る（利用者データはまだ無い）]
#   処理: [1: 配布フォルダを作る; 2: 実行ファイルを置く; 3: 内部フォルダと内部の初期ファイルを置く]
#   引数: [root: 配布フォルダにする一時フォルダ]
#   戻り値: [Path: 作った配布フォルダ]
# }
def make_build_root(root: Path) -> Path:
    root.mkdir(parents=True, exist_ok=True)
    (root / "Kadocacio.exe").write_bytes(b"MZ")
    for relative in dl.REQUIRED_INTERNAL_DIRS:
        (root / relative).mkdir(parents=True, exist_ok=True)
        (root / relative / "sample.dat").write_text("x", encoding="utf-8")
    for relative in dl.REQUIRED_INTERNAL_FILES:
        (root / relative).parent.mkdir(parents=True, exist_ok=True)
        (root / relative).write_text(json.dumps({"ok": True}), encoding="utf-8")
    return root


# {
#   責務: [snapshot: フォルダの中の全項目の相対パスを集め、書込みの有無を比べる材料にする]
#   処理: [1: フォルダ以下の全項目を列挙する; 2: 相対パスを並べて返す]
#   引数: [root: 調べるフォルダ]
#   戻り値: [list[str]: 相対パスの一覧（並べ替え済み）]
# }
def snapshot(root: Path) -> list[str]:
    return sorted(item.relative_to(root).as_posix() for item in root.rglob("*"))


# {
#   責務: [run_json: 共通契約のCLIを実行し、終了コードと標準出力のJSONを返す]
#   処理: [1: 引数を渡して実行する; 2: 標準出力を一つのJSONとして読む]
#   引数: [capsys: 標準出力の捕捉; argv: 引数列]
#   戻り値: [tuple: 終了コードとJSON辞書]
# }
def run_json(capsys, argv: list[str]) -> tuple[int, dict]:
    code = dl.main(argv)
    return code, json.loads(capsys.readouterr().out)


# {
#   責務: [run_usage_error: 使い方の誤りでargparseが終了するCLIを実行し、終了コードと標準出力のJSONを返す]
#   処理: [1: 引数を渡して実行し、終了を捕まえる; 2: 標準出力を一つのJSONとして読む]
#   引数: [capsys: 標準出力の捕捉; argv: 引数列]
#   戻り値: [tuple: 終了コードとJSON辞書]
# }
def run_usage_error(capsys, argv: list[str]) -> tuple[int, dict]:
    with pytest.raises(SystemExit) as raised:
        dl.main(argv)
    return raised.value.code, json.loads(capsys.readouterr().out)


# {
#   責務: [test_validate_json_passes_for_complete_layout: 完全な配布フォルダの検査がJSONで合格し、何も書かないことを確かめる]
#   処理: [1: 配布フォルダを初期配置する; 2: 検査前後の項目一覧を取る; 3: JSONの合格と終了コード0、項目が変わらないことを照合する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_validate_json_passes_for_complete_layout(tmp_path: Path, capsys) -> None:
    build = make_build_root(tmp_path / "Kadocacio")
    dl.stage_user_data(build, make_source(tmp_path / "source"))
    before = snapshot(build)

    code, payload = run_json(capsys, ["validate", str(build), "--json"])

    assert code == 0
    assert payload["status"] == "pass"
    assert payload["command"] == "distribution-layout validate"
    assert payload["errors"] == []
    assert snapshot(build) == before


# {
#   責務: [test_validate_json_lists_each_error_with_rule: 不備を一件ずつ分類名つきで出し、終了コード1にする]
#   処理: [1: 実行ファイルを消し、設定JSONを壊す; 2: JSON検査を実行する; 3: 不合格、件数、分類名invalid-dataとinvalid-jsonを照合する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_validate_json_lists_each_error_with_rule(tmp_path: Path, capsys) -> None:
    build = make_build_root(tmp_path / "Kadocacio")
    dl.stage_user_data(build, make_source(tmp_path / "source"))
    (build / "Kadocacio.exe").unlink()
    (build / "user_data/config/leagues.json").write_text("{broken", encoding="utf-8")

    code, payload = run_json(capsys, ["validate", str(build), "--json"])

    rules = [item["rule"] for item in payload["errors"]]
    assert code == 1
    assert payload["status"] == "fail"
    assert payload["summary"]["message"] == "DISTRIBUTION LAYOUT: FAIL"
    assert payload["summary"]["errors"] == len(payload["errors"]) == 2
    assert "invalid-data" in rules
    assert "invalid-json" in rules
    assert payload["artifacts"] == []


# {
#   責務: [test_validate_human_output_keeps_result_line: 人向けの出力でも先頭行にPASS/FAILの行を残す]
#   処理: [1: 完全な配布フォルダと不完全な配布フォルダを作る; 2: 人向けに検査して先頭行と終了コードを照合する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_validate_human_output_keeps_result_line(tmp_path: Path, capsys) -> None:
    build = make_build_root(tmp_path / "Kadocacio")
    dl.stage_user_data(build, make_source(tmp_path / "source"))
    assert dl.main(["validate", str(build)]) == 0
    assert capsys.readouterr().out.splitlines()[0] == "DISTRIBUTION LAYOUT: PASS"

    (build / "Kadocacio.exe").unlink()
    assert dl.main(["validate", str(build)]) == 1
    captured = capsys.readouterr()
    assert captured.out.splitlines()[0] == "DISTRIBUTION LAYOUT: FAIL"
    assert "missing Kadocacio.exe" in captured.err


# {
#   責務: [test_validate_rejects_write_options: 検査は書かないので、--outputと--dry-runを使い方の誤り（終了コード2）にする]
#   処理: [1: --outputを付けて検査する; 2: 出力ファイルが作られず、JSONの使い方の誤りになることを照合する; 3: --dry-runでも同じく終了コード2になることを照合する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_validate_rejects_write_options(tmp_path: Path, capsys) -> None:
    build = make_build_root(tmp_path / "Kadocacio")
    output = tmp_path / "result.json"

    code, payload = run_usage_error(capsys, ["validate", str(build), "--json", "--output", str(output)])

    assert code == 2
    assert payload["errors"][0]["rule"] == "invalid-usage"
    assert not output.exists()
    with pytest.raises(SystemExit) as raised:
        dl.main(["validate", str(build), "--dry-run"])
    assert raised.value.code == 2


# {
#   責務: [test_stage_dry_run_plans_without_writing: dry-runは作る予定だけを示し、何も作らないことを確かめる]
#   処理: [1: 配布フォルダ（利用者データ無し）と元フォルダを用意する; 2: dry-runでJSONを取る; 3: 予定の一覧と、フォルダに何も増えないことを照合する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_stage_dry_run_plans_without_writing(tmp_path: Path, capsys) -> None:
    build = make_build_root(tmp_path / "Kadocacio")
    source = make_source(tmp_path / "source")
    before = snapshot(build)

    code, payload = run_json(capsys, ["stage", str(build), "--source-root", str(source), "--dry-run", "--json"])

    assert code == 0
    assert payload["summary"]["dry_run"] is True
    assert {item["action"] for item in payload["artifacts"]} == {"would_modify"}
    assert len(payload["artifacts"]) == len(dl.SEEDED_USER_FILES)
    assert snapshot(build) == before


# {
#   責務: [test_stage_writes_and_reports_modified_files: 初期配置が実際に行われ、変更済みの一覧に載ることを確かめる]
#   処理: [1: 元フォルダから初期配置する; 2: JSONの変更済みの件数と配置先の存在を照合する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_stage_writes_and_reports_modified_files(tmp_path: Path, capsys) -> None:
    build = make_build_root(tmp_path / "Kadocacio")
    source = make_source(tmp_path / "source")

    code, payload = run_json(capsys, ["stage", str(build), "--source-root", str(source), "--json"])

    assert code == 0
    assert payload["summary"]["changed"] == len(dl.SEEDED_USER_FILES)
    assert {item["action"] for item in payload["artifacts"]} == {"modified"}
    for _, target in dl.SEEDED_USER_FILES:
        assert (build / target).is_file()


# {
#   責務: [test_stage_refuses_output_overlapping_targets: --outputが配布フォルダや配置先と重なれば、書く前に終了コード2で断る]
#   処理: [1: 配布フォルダの中と配置先の同じ名前を出力先にして初期配置する; 2: 終了コード2と分類名output-conflictsを照合する; 3: 何も作られていないことを照合する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
@pytest.mark.parametrize(
    "output_relative",
    ["user_data/saves/result.json", "user_data/config/leagues.json"],
)
def test_stage_refuses_output_overlapping_targets(tmp_path: Path, capsys, output_relative: str) -> None:
    build = make_build_root(tmp_path / "Kadocacio")
    source = make_source(tmp_path / "source")
    before = snapshot(build)
    output = build / output_relative

    code, payload = run_json(capsys, ["stage", str(build), "--source-root", str(source), "--json", "--output", str(output)])

    assert code == 2
    assert payload["errors"][0]["rule"] == "output-conflicts"
    assert not (build / "user_data").exists()
    assert snapshot(build) == before


# {
#   責務: [test_stage_writes_result_outside_distribution: 配布フォルダの外への結果出力は通り、結果JSONも書かれることを確かめる]
#   処理: [1: 配布フォルダの外の出力先を指定して初期配置する; 2: 結果ファイルの存在と終了コード0を照合する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_stage_writes_result_outside_distribution(tmp_path: Path, capsys) -> None:
    build = make_build_root(tmp_path / "Kadocacio")
    source = make_source(tmp_path / "source")
    output = tmp_path / "report" / "result.json"

    code, _ = run_json(capsys, ["stage", str(build), "--source-root", str(source), "--json", "--output", str(output)])

    assert code == 0
    written = json.loads(output.read_text(encoding="utf-8"))
    assert written["status"] == "pass"
    assert written["artifacts"][-1]["action"] == "report"


# {
#   責務: [test_stage_reports_missing_source_as_execution_failure: 元ファイルが無い時は終了コード3で、変更なしと報告することを確かめる]
#   処理: [1: 元フォルダの一つを消す; 2: 初期配置を実行する; 3: 終了コード3・分類名io-error・変更済みの無さを照合する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_stage_reports_missing_source_as_execution_failure(tmp_path: Path, capsys) -> None:
    build = make_build_root(tmp_path / "Kadocacio")
    source = make_source(tmp_path / "source")
    (source / "leagues.json").unlink()

    code, payload = run_json(capsys, ["stage", str(build), "--source-root", str(source), "--json"])

    assert code == 3
    assert payload["status"] == "fail"
    assert payload["errors"][0]["rule"] == "io-error"
    assert payload["artifacts"] == []


# {
#   責務: [test_unknown_action_is_usage_error: 未知の動作は使い方の誤りとしてJSONで返すことを確かめる]
#   処理: [1: 存在しない動作を指定する; 2: 終了コード2とinvalid-usageの分類名を照合する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_unknown_action_is_usage_error(tmp_path: Path, capsys) -> None:
    code, payload = run_usage_error(capsys, ["bogus", str(tmp_path), "--json"])

    assert code == 2
    assert payload["errors"][0]["rule"] == "invalid-usage"


# {
#   責務: [test_validation_issues_reports_internal_problems: 内部フォルダと内部ファイルの不備を分類名つきで集めることを確かめる]
#   処理: [1: 内部フォルダを空にし、内部ファイルの一つを壊す; 2: 不備の一覧を取る; 3: 空フォルダ・構文誤りの分類名と理由を照合する]
#   引数: [tmp_path: 一時フォルダ]
#   戻り値: [None: 照合が外れればassertion失敗]
# }
def test_validation_issues_reports_internal_problems(tmp_path: Path) -> None:
    build = make_build_root(tmp_path / "Kadocacio")
    dl.stage_user_data(build, make_source(tmp_path / "source"))
    for item in (build / dl.REQUIRED_INTERNAL_DIRS[0]).iterdir():
        item.unlink()
    (build / dl.REQUIRED_INTERNAL_FILES[1]).write_text("{broken", encoding="utf-8")

    issues = dl.validation_issues(build)

    rules = {issue.path: issue.rule for issue in issues}
    assert rules[dl.REQUIRED_INTERNAL_DIRS[0].as_posix()] == "invalid-data"
    assert rules[dl.REQUIRED_INTERNAL_FILES[1].as_posix()] == "invalid-json"
    assert any("internal directory is empty" in issue.reason for issue in issues)
