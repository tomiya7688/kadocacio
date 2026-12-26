"""チームの能力値CLI（team_adjust）とGUIの自動調整が同じ結果になり、書込み・検証・終了コードが契約どおりかを確かめる試験。"""

from __future__ import annotations

import hashlib
import json
import os
import random
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

from scripts.team import team_adjust_service as service
from scripts.team.team_editor import TeamEditor
from scripts.team.team_editor_config import load_tuner_options
from scripts.team.team_editor_data import EditorIssue
from scripts.tools import team_adjust


ROOT = Path(__file__).resolve().parents[1]
SAMPLE = ROOT / "teams" / "kadoka_original_A" / "AOBA UNITED.json"
SEED = 5


# {
#   責務: [_copy_sample: 実データを一時フォルダへ複製し、そのパスを返す（実データは書き換えない）]
#   処理: [1: 一時フォルダへ元ファイルのバイト列をそのままコピーする]
#   引数: [tmp_path: 一時フォルダ]
#   戻り値: [Path: 複製したチームファイル]
# }
def _copy_sample(tmp_path: Path) -> Path:
    target = tmp_path / "team.json"
    shutil.copyfile(SAMPLE, target)
    return target


# {
#   責務: [_sha256: ファイルの内容が変わっていないことを比べるための値を返す]
#   処理: [1: バイト列を読んでSHA256を計算する]
#   引数: [path: 対象ファイル]
#   戻り値: [str: 16進のSHA256]
# }
def _sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


# {
#   責務: [_run: CLIを実行し、使い方の誤りで送出される SystemExit も終了コードとして返す]
#   処理: [1: main を実行する; 2: SystemExit なら、その終了コードを返す]
#   引数: [argv: 引数列]
#   戻り値: [int: 終了コード]
# }
def _run(argv: list[str]) -> int:
    try:
        return team_adjust.main(argv)
    except SystemExit as error:
        return int(error.code)


# {
#   責務: [_service_result: 調整サービスを直接呼んだ結果の選手一覧と要約を返す（比較の基準）]
#   処理: [1: 複製を読み直して正規化する; 2: 既定の条件（チーム全体・設定どおり）で調整する; 3: 調整後のデータを返す]
#   引数: [path: 複製したチームファイル]
#   戻り値: [tuple[dict, service.AdjustOutcome]: 調整後のデータと結果]
# }
def _service_result(path: Path):
    payload, _line_ending, _issues = team_adjust._read_team(path)
    options = load_tuner_options()
    outcome = service.adjust_team_payload(payload, service.AdjustRequest(), options=options, rng=random.Random(SEED))
    return payload, outcome


# {
#   責務: [test_gui_auto_adjust_matches_service: GUIの自動調整とサービスが同じ入力・同じ乱数で同じ能力値を作ることを確かめる]
#   処理: [1: 同じチームを2組読む; 2: 一方はGUIのチーム全体調整を実行する; 3: 他方はサービスを直接呼ぶ; 4: 能力値と設定の一致を確かめる]
#   引数: [tmp_path: 一時フォルダ]
#   戻り値: [None: 試験結果を検証する]
# }
def test_gui_auto_adjust_matches_service(tmp_path):
    path = _copy_sample(tmp_path)
    gui_payload, _line_ending, _issues = team_adjust._read_team(path)
    editor = TeamEditor.__new__(TeamEditor)
    editor.payload = gui_payload
    editor.tuner_options = load_tuner_options()
    editor.selected_player = 0
    editor.tuner_adjust_scope = "team"
    editor.tuner_session = None
    editor.message = ""
    editor.message_color = (0, 0, 0)
    editor.dirty = False
    editor.confirm_back = False
    editor.color_picker_open = True
    editor.rng = random.Random(SEED)

    editor._perform("tuner_adjust_selected", None)

    service_payload, _outcome = _service_result(path)
    assert editor.payload == service_payload
    assert "自動調整しました" in editor.message


# {
#   責務: [test_service_matches_pre_refactor_path: サービスの結果が、移行前のGUIと同じ手順（基準値・裏パラメータ・既存の調整関数）の結果と一致することを確かめる]
#   処理: [1: 同じチームを2組読む; 2: 既存の調整関数を、移行前と同じ引数で直接呼ぶ; 3: サービスの結果と値で比べる]
#   引数: [tmp_path: 一時フォルダ]
#   戻り値: [None: 試験結果を検証する]
# }
def test_service_matches_pre_refactor_path(tmp_path):
    from scripts.team.team_tuner import auto_adjust_payload

    path = _copy_sample(tmp_path)
    old_payload, _line_ending, _issues = team_adjust._read_team(path)
    options = load_tuner_options()
    settings = service.ensure_tuner_settings(old_payload, options)
    auto_adjust_payload(
        old_payload,
        service.tuner_targets(old_payload, options),
        service.tuner_categories(options),
        player_indices=None,
        include_hidden=bool(settings.get("裏パラメータ自動調整", True)),
        rng=random.Random(SEED),
    )
    new_payload, _outcome = _service_result(path)
    assert new_payload == old_payload


# {
#   責務: [test_gui_player_scope_matches_cli: 選手1人の範囲でGUIとCLIが同じ能力値を作ることを確かめる]
#   処理: [1: 同じチームをGUIの選手1人の範囲で調整する; 2: CLIの--scope player --player 2 --writeで保存する; 3: 保存後の値とGUIの値を比べる]
#   引数: [tmp_path: 一時フォルダ]
#   戻り値: [None: 試験結果を検証する]
# }
def test_gui_player_scope_matches_cli(tmp_path):
    path = _copy_sample(tmp_path)
    gui_payload, _line_ending, _issues = team_adjust._read_team(path)
    editor = TeamEditor.__new__(TeamEditor)
    editor.payload = gui_payload
    editor.tuner_options = load_tuner_options()
    editor.selected_player = 2
    editor.tuner_adjust_scope = "player"
    editor.tuner_session = None
    editor.message = ""
    editor.message_color = (0, 0, 0)
    editor.dirty = False
    editor.confirm_back = False
    editor.color_picker_open = True
    editor.rng = random.Random(SEED)

    editor._perform("tuner_adjust_selected", None)

    assert team_adjust.main(["adjust", str(path), "--scope", "player", "--player", "2", "--seed", str(SEED), "--write"]) == 0
    saved, _line_ending, _issues = team_adjust._read_team(path)
    assert saved == editor.payload


# {
#   責務: [test_plan_is_default_and_keeps_bytes: 既定（--writeなし）では結果を表示するだけでファイルを1バイトも変えないことを確かめる]
#   処理: [1: 複製のSHA256を控える; 2: 既定の引数で実行する; 3: 終了コードと、SHA256の一致を確かめる]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の取得]
#   戻り値: [None: 試験結果を検証する]
# }
def test_plan_is_default_and_keeps_bytes(tmp_path, capsys):
    path = _copy_sample(tmp_path)
    before = _sha256(path)

    code = team_adjust.main(["adjust", str(path), "--seed", str(SEED), "--json"])

    assert code == 0
    assert _sha256(path) == before
    result = json.loads(capsys.readouterr().out)
    assert result["status"] == "pass"
    assert result["summary"]["dry_run"] is True
    assert result["summary"]["changed_players"] > 0


# {
#   責務: [test_dry_run_keeps_bytes: --dry-runでもファイルを変えないことを確かめる]
#   処理: [1: 複製のSHA256を控える; 2: --dry-runで実行する; 3: 終了コードと一致を確かめる]
#   引数: [tmp_path: 一時フォルダ]
#   戻り値: [None: 試験結果を検証する]
# }
def test_dry_run_keeps_bytes(tmp_path):
    path = _copy_sample(tmp_path)
    before = _sha256(path)

    assert team_adjust.main(["adjust", str(path), "--seed", str(SEED), "--dry-run"]) == 0
    assert _sha256(path) == before


# {
#   責務: [test_write_saves_service_result: --writeで保存され、読み直すと検証が通りサービスの結果と一致することを確かめる]
#   処理: [1: サービスの結果を先に作る; 2: --writeで実行する; 3: 読み直して検証と値の一致を確かめる]
#   引数: [tmp_path: 一時フォルダ]
#   戻り値: [None: 試験結果を検証する]
# }
def test_write_saves_service_result(tmp_path):
    path = _copy_sample(tmp_path)
    original_ending = "\r\n" if b"\r\n" in SAMPLE.read_bytes() else "\n"
    expected, _outcome = _service_result(path)

    assert team_adjust.main(["adjust", str(path), "--seed", str(SEED), "--write"]) == 0

    saved, line_ending, issues = team_adjust._read_team(path)
    assert issues == []
    assert saved == expected
    assert line_ending == original_ending


# {
#   責務: [test_show_reads_only: showがファイルを変えず、検証結果と要約を返すことを確かめる]
#   処理: [1: 複製のSHA256を控える; 2: showを実行する; 3: 終了コードと要約のカテゴリ数を確かめる]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の取得]
#   戻り値: [None: 試験結果を検証する]
# }
def test_show_reads_only(tmp_path, capsys):
    path = _copy_sample(tmp_path)
    before = _sha256(path)

    assert team_adjust.main(["show", str(path), "--json"]) == 0

    assert _sha256(path) == before
    result = json.loads(capsys.readouterr().out)
    assert len(result["summary"]["categories"]) == len(service.tuner_categories(load_tuner_options()))


# {
#   責務: [test_invalid_json_fails_without_change: 壊れたJSONは終了コード1で、ファイルを変えないことを確かめる]
#   処理: [1: 壊れたファイルを作る; 2: adjustを実行する; 3: 終了コードと内容の一致を確かめる]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の取得]
#   戻り値: [None: 試験結果を検証する]
# }
def test_invalid_json_fails_without_change(tmp_path, capsys):
    path = tmp_path / "broken.json"
    path.write_text("{ not json", encoding="utf-8")
    before = _sha256(path)

    assert team_adjust.main(["adjust", str(path), "--write", "--json"]) == 1

    assert _sha256(path) == before
    assert json.loads(capsys.readouterr().out)["errors"][0]["rule"] == "invalid-json"


# {
#   責務: [test_missing_file_is_execution_failure: 読めないファイルは終了コード3で、ファイルを作らないことを確かめる]
#   処理: [1: 存在しないパスを指定する; 2: showを実行する; 3: 終了コード3と、ファイルが作られていないことを確かめる]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の取得]
#   戻り値: [None: 試験結果を検証する]
# }
def test_missing_file_is_execution_failure(tmp_path, capsys):
    missing = tmp_path / "none.json"

    assert team_adjust.main(["show", str(missing), "--json"]) == 3

    assert not missing.exists()
    assert json.loads(capsys.readouterr().out)["errors"][0]["rule"] == "io-error"


# {
#   責務: [test_out_of_range_arguments_are_usage_errors: 範囲外の引数は終了コード2で、ファイルを変えないことを確かめる]
#   処理: [1: 基準値・選手の位置・カテゴリIDを範囲外で指定する; 2: それぞれ実行する; 3: 終了コード2と内容の一致を確かめる]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の取得]
#   戻り値: [None: 試験結果を検証する]
# }
@pytest.mark.parametrize(
    "extra",
    [
        ["--target", "kick=999999"],
        ["--scope", "player", "--player", "999"],
        ["--target", "not-a-category=10"],
        ["--scope", "player"],
    ],
)
def test_out_of_range_arguments_are_usage_errors(tmp_path, capsys, extra):
    path = _copy_sample(tmp_path)
    before = _sha256(path)

    code = _run(["adjust", str(path), "--write", "--json", *extra])

    assert code == 2
    assert _sha256(path) == before
    capsys.readouterr()


# {
#   責務: [test_output_conflict_is_refused: --outputが変更対象と同じファイルなら終了コード2で、どのファイルも変えないことを確かめる]
#   処理: [1: 複製を出力先に指定する; 2: --writeで実行する; 3: 終了コード2と内容の一致を確かめる]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の取得]
#   戻り値: [None: 試験結果を検証する]
# }
def test_output_conflict_is_refused(tmp_path, capsys):
    path = _copy_sample(tmp_path)
    before = _sha256(path)

    code = _run(["adjust", str(path), "--write", "--json", "--output", str(path), "--overwrite"])

    assert code == 2
    assert _sha256(path) == before
    capsys.readouterr()


# {
#   責務: [test_invalid_result_is_not_saved: 調整後が検証に通らない時は保存せず終了コード1になることを確かめる]
#   処理: [1: 検証の結果を常に問題ありにする; 2: --writeで実行する; 3: 終了コード1と内容の一致を確かめる]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 検証関数の差し替え; capsys: 標準出力の取得]
#   戻り値: [None: 試験結果を検証する]
# }
def test_invalid_result_is_not_saved(tmp_path, monkeypatch, capsys):
    path = _copy_sample(tmp_path)
    before = _sha256(path)
    monkeypatch.setattr(team_adjust, "validate_payload", lambda payload: [EditorIssue("試験", "検証に通らない")])

    code = team_adjust.main(["adjust", str(path), "--write", "--json"])

    assert code == 1
    assert _sha256(path) == before
    assert json.loads(capsys.readouterr().out)["errors"][0]["rule"] == "invalid-data"


# {
#   責務: [test_subprocess_from_other_folder: 別のカレントフォルダから実行しても相対パスが呼び出し元基準で解決されることを確かめる]
#   処理: [1: 一時フォルダにチームを置く; 2: そのフォルダをカレントにして子プロセスでshowを実行する; 3: 終了コードと状態を確かめる]
#   引数: [tmp_path: 一時フォルダ]
#   戻り値: [None: 試験結果を検証する]
# }
def test_subprocess_from_other_folder(tmp_path):
    _copy_sample(tmp_path)
    env = dict(os.environ, PYTHONUTF8="1", PYTHONPATH=str(ROOT))
    completed = subprocess.run(
        [sys.executable, "-m", "scripts.tools.team_adjust", "show", "team.json", "--json"],
        cwd=tmp_path,
        env=env,
        capture_output=True,
        timeout=120,
    )
    assert completed.returncode == 0, completed.stderr.decode("utf-8", errors="replace")
    result = json.loads(completed.stdout.decode("utf-8"))
    assert result["status"] == "pass"
    # 設定ファイルはカレントフォルダに依らず読まれ、フォールバックへ替わらないことを確かめる。
    expected = len(service.tuner_categories(load_tuner_options()))
    assert len(result["summary"]["categories"]) == expected


# {
#   責務: [test_omitted_seed_plan_matches_write_with_printed_seed: 種を省略した計画の種で保存すると、計画と同じ結果になることを確かめる]
#   処理: [1: 種を省略して計画を実行し、結果の種と要約を読む; 2: 同じ種を指定して保存する; 3: 保存の要約と計画の要約（変更数・変わった選手数・調整前後）の一致を確かめる]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の取得]
#   戻り値: [None: 試験結果を検証する]
# }
def test_omitted_seed_plan_matches_write_with_printed_seed(tmp_path, capsys):
    path = _copy_sample(tmp_path)
    before = _sha256(path)

    assert team_adjust.main(["adjust", str(path), "--json"]) == 0
    plan = json.loads(capsys.readouterr().out)["summary"]
    seed = plan["seed"]
    assert isinstance(seed, int) and seed >= 0
    assert _sha256(path) == before

    assert team_adjust.main(["adjust", str(path), "--seed", str(seed), "--write", "--json"]) == 0
    written = json.loads(capsys.readouterr().out)["summary"]
    assert written["seed"] == seed
    for key in ("changes", "changed_players", "targets", "before", "after"):
        assert written[key] == plan[key], key


# {
#   責務: [test_given_seed_is_echoed: --seedで指定した値がそのまま結果と説明文に出ることを確かめる]
#   処理: [1: 種を指定して計画を実行する; 2: 結果の seed と説明文を確かめる]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の取得]
#   戻り値: [None: 試験結果を検証する]
# }
def test_given_seed_is_echoed(tmp_path, capsys):
    path = _copy_sample(tmp_path)

    assert team_adjust.main(["adjust", str(path), "--seed", "123", "--json"]) == 0
    result = json.loads(capsys.readouterr().out)
    assert result["summary"]["seed"] == 123
    assert f"--seed 123 --expect-sha256 {_sha256(path)} --write" in result["summary"]["message"]


# {
#   責務: [test_negative_seed_is_usage_error: 負の種は終了コード2で、ファイルを変えないことを確かめる]
#   処理: [1: 負の種を指定して保存を試みる; 2: 終了コード2と内容の一致を確かめる]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の取得]
#   戻り値: [None: 試験結果を検証する]
# }
def test_negative_seed_is_usage_error(tmp_path, capsys):
    path = _copy_sample(tmp_path)
    before = _sha256(path)

    assert _run(["adjust", str(path), "--seed", "-1", "--write", "--json"]) == 2

    assert _sha256(path) == before
    capsys.readouterr()


# {
#   責務: [_count_cell_diffs: 調整前後の選手ごとに、値の違う項目を独立に数える（試験の期待値）]
#   処理: [1: 選手の位置ごとに両側の辞書の全キーを比べる; 2: 違うキーの数を足す]
#   引数: [before: 調整前の選手一覧; after: 調整後の選手一覧]
#   戻り値: [int: 値が変わった選手×項目の数]
# }
def _count_cell_diffs(before: list, after: list) -> int:
    total = 0
    for old, new in zip(before, after):
        for key in set(old) | set(new):
            if old.get(key) != new.get(key):
                total += 1
    return total


# {
#   責務: [test_changes_count_actual_cell_changes_not_raw_adjust_return: 能力値と基準値が0の選手でも、changesが正規化後に実際に変わった項目数になることを確かめる]
#   処理: [1: 全能力項目と全基準値を0にした選手を作る; 2: seed 5で調整する; 3: changesを独立に数えた差分と比べ、選手に変更がなければ0であることを確かめる]
#   引数: []
#   戻り値: [None: 判定が違えば試験失敗]
# }
def test_changes_count_actual_cell_changes_not_raw_adjust_return():
    options = load_tuner_options()
    categories = service.tuner_categories(options)
    fields = [field for category in categories for field in category.get("fields", ())]
    players = [
        {"選手ID": str(index), "名前": "零", "ポジション": "FW", **{field: "0" for field in fields}} for index in range(3)
    ]
    payload = {"選手一覧": players, "チームチューナー": {}}
    targets = {str(category["id"]): 0 for category in categories}
    before = json.loads(json.dumps(players))
    outcome = service.adjust_team_payload(
        payload, service.AdjustRequest(targets=targets), options=options, rng=random.Random(SEED)
    )
    expected = _count_cell_diffs(before, payload["選手一覧"])
    assert outcome.changes == expected
    if outcome.changed_players == 0:
        assert outcome.changes == 0


# {
#   責務: [_swap_content_before_save: 調整の後・保存の前に、ファイルを別の内容へ書き換える、または消す差し替えを作る（読んだ後の変化の再現用）]
#   処理: [1: 元の関数を控える; 2: 呼ばれたら対象ファイルを別の内容にするか消してから、元の関数を呼ぶ]
#   引数: [path: 対象のチームファイル; mode: "changed"（末尾に改行を足す）または "deleted"（削除）]
#   戻り値: [callable: adjust_team_payloadの差し替え]
# }
def _swap_content_before_save(path: Path, mode: str):
    original = team_adjust.adjust_team_payload

    def swapping(*args, **kwargs):
        if mode == "deleted":
            path.unlink()
        else:
            path.write_bytes(path.read_bytes() + b"\n")
        return original(*args, **kwargs)

    return swapping


# {
#   責務: [test_change_after_read_is_not_saved: 読んだ後に内容が変わった（または消えた）時は保存せず終了コード3で、相手の内容が残ることを確かめる]
#   処理: [1: 調整の途中で対象を書き換える（または消す）; 2: --writeで実行する; 3: 終了コード3・input-changed・変更なしの報告を確かめ、相手の内容が残ることを確かめる]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 調整関数の差し替え; capsys: 標準出力の取得; mode: 書換えか削除か]
#   戻り値: [None: 試験結果を検証する]
# }
@pytest.mark.parametrize("mode", ["changed", "deleted"])
def test_change_after_read_is_not_saved(tmp_path, monkeypatch, capsys, mode):
    path = _copy_sample(tmp_path)
    before = path.read_bytes()
    monkeypatch.setattr(team_adjust, "adjust_team_payload", _swap_content_before_save(path, mode))

    code = team_adjust.main(["adjust", str(path), "--seed", str(SEED), "--write", "--json"])

    result = json.loads(capsys.readouterr().out)
    assert code == 3
    assert result["status"] == "fail"
    assert result["errors"][0]["rule"] == "input-changed"
    assert result["artifacts"] == []
    if mode == "deleted":
        assert not path.exists()
    else:
        assert path.read_bytes() == before + b"\n"


# {
#   責務: [test_expect_sha256_matches_and_is_case_insensitive: 期待するSHA-256が一致すれば保存し、大文字でも一致とみなすことを確かめる]
#   処理: [1: 読む前の内容のSHA-256を大文字で渡す; 2: --writeで実行する; 3: 終了コード0と保存されたことを確かめる]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の取得]
#   戻り値: [None: 試験結果を検証する]
# }
def test_expect_sha256_matches_and_is_case_insensitive(tmp_path, capsys):
    path = _copy_sample(tmp_path)
    before = _sha256(path)

    code = team_adjust.main(["adjust", str(path), "--seed", str(SEED), "--expect-sha256", before.upper(), "--write", "--json"])

    assert code == 0
    assert _sha256(path) != before
    assert json.loads(capsys.readouterr().out)["summary"]["source_sha256"] == before


# {
#   責務: [test_expect_sha256_mismatch_changes_nothing: 期待するSHA-256と違えば、計画表示も保存も終了コード3で止まりファイルが変わらないことを確かめる]
#   処理: [1: 別の値を--expect-sha256で渡す; 2: 計画表示と--writeの両方を実行する; 3: どちらも終了コード3・input-changedで、ファイルが変わらないことを確かめる]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の取得; extra: 計画表示（空）か保存（--write）の追加引数]
#   戻り値: [None: 試験結果を検証する]
# }
@pytest.mark.parametrize("extra", [[], ["--write"]])
def test_expect_sha256_mismatch_changes_nothing(tmp_path, capsys, extra):
    path = _copy_sample(tmp_path)
    before = _sha256(path)

    code = team_adjust.main(["adjust", str(path), "--seed", str(SEED), "--expect-sha256", "0" * 64, "--json", *extra])

    result = json.loads(capsys.readouterr().out)
    assert code == 3
    assert result["errors"][0]["rule"] == "input-changed"
    assert _sha256(path) == before


# {
#   責務: [test_expect_sha256_bad_format_and_show_misuse_are_usage_errors: 形式の誤りと、showでの使用は終了コード2でファイルを変えないことを確かめる]
#   処理: [1: 64文字でない値・16進でない値を渡す; 2: showに--expect-sha256を付ける; 3: いずれも終了コード2で、ファイルが変わらないことを確かめる]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の取得; argv_tail: 動作と追加引数]
#   戻り値: [None: 試験結果を検証する]
# }
@pytest.mark.parametrize(
    "argv_tail",
    [
        ["adjust", "--expect-sha256", "abc", "--write"],
        ["adjust", "--expect-sha256", "g" * 64, "--write"],
        ["show", "--expect-sha256", "0" * 64],
    ],
)
def test_expect_sha256_bad_format_and_show_misuse_are_usage_errors(tmp_path, capsys, argv_tail):
    path = _copy_sample(tmp_path)
    before = _sha256(path)
    action, *rest = argv_tail

    code = _run([action, str(path), *rest, "--json"])

    assert code == 2
    assert _sha256(path) == before
    capsys.readouterr()


# {
#   責務: [test_show_and_plan_report_source_sha256: showと計画表示が読んだ内容のSHA-256を出し、計画の案内に期待値つきの保存方法を書くことを確かめる]
#   処理: [1: showで要約のsource_sha256を確かめる; 2: 計画表示で同じ値と案内文の形式を確かめ、ファイルが変わらないことを確かめる]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の取得]
#   戻り値: [None: 試験結果を検証する]
# }
def test_show_and_plan_report_source_sha256(tmp_path, capsys):
    path = _copy_sample(tmp_path)
    before = _sha256(path)

    assert team_adjust.main(["show", str(path), "--json"]) == 0
    assert json.loads(capsys.readouterr().out)["summary"]["source_sha256"] == before

    assert team_adjust.main(["adjust", str(path), "--seed", str(SEED), "--json"]) == 0
    message = json.loads(capsys.readouterr().out)["summary"]["message"]
    assert f"--seed {SEED} --expect-sha256 {before} --write" in message
    assert _sha256(path) == before
