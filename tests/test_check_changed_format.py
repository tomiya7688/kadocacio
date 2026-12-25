"""変更Pythonの整形確認を、使い捨てGitリポジトリと固定版Ruffで検査する。"""

from __future__ import annotations

import importlib.util
import json
import os
import subprocess
from pathlib import Path

import pytest

from scripts.tools import check_changed_format as module

ROOT = Path(__file__).resolve().parents[1]
ZERO = "0" * 40
MISSING = "0123456789abcdef0123456789abcdef01234567"
HAS_RUFF = importlib.util.find_spec("ruff") is not None


# {
#   責務: [judge: 試験用の固定判定で、SYNTAXを含むと中止、=  を含むと未整形とする]
#   処理: [1: 構文エラーの印を確認する; 2: 未整形の印を確認する; 3: 終了コードを返す]
#   引数: [text: 判定する本文]
#   戻り値: [int: 0整形済み、1未整形、2中止]
# }
def judge(text: str) -> int:
    if "SYNTAX" in text:
        return 2
    if "=  " in text:
        return 1
    return 0


# {
#   責務: [fake_runner: 外部ruffを呼ばずに、固定判定で終了コードと標準出力を返す試験用の呼出しを作る]
#   処理: [1: 呼出し引数を記録する; 2: --versionと標準入力の判定と対象ファイルの判定を分ける]
#   引数: [root: 対象のリポジトリ; calls: 記録先; version_code: --versionの終了コード; timeout: Trueなら時間切れを送出する]
#   戻り値: [callable: Runnerと同じ形の関数]
# }
def fake_runner(root: Path, calls: list, *, version_code: int = 0, timeout: bool = False):
    # {
    #   責務: [run: 試験用の固定判定で、Ruffの終了コードと標準出力を模擬する]
    #   処理: [1: 呼出しを記録する; 2: --versionと標準入力・対象ファイルの判定を分けて返す]
    #   引数: [arguments: ruffへ渡した引数; stdin: 標準入力のバイト列またはNone]
    #   戻り値: [subprocess.CompletedProcess: 模擬した終了コードと標準出力]
    # }
    def run(arguments, stdin):
        calls.append(list(arguments))
        if list(arguments) == ["--version"]:
            return subprocess.CompletedProcess(arguments, version_code, b"ruff 0.16.8\n", b"")
        if timeout:
            raise subprocess.TimeoutExpired(list(arguments), 1)
        if "--stdin-filename" in arguments:
            code = judge(stdin.decode("utf-8"))
            return subprocess.CompletedProcess(arguments, code, b"", b"")
        start = arguments.index("--") + 1
        targets = list(arguments[start:])
        codes = [judge((root / target).read_text(encoding="utf-8")) for target in targets]
        lines = "".join(f"{target}: would reformat\n" for target, code in zip(targets, codes) if code == 1)
        return subprocess.CompletedProcess(arguments, max(codes), lines.encode("utf-8"), b"")

    return run


# {
#   責務: [git: 使い捨てリポジトリで固定ユーザーのgit操作を実行する]
#   処理: [1: 利用者の設定を使わない引数を付ける; 2: 標準出力を文字列で返す]
#   引数: [root: リポジトリ; arguments: git以降の引数]
#   戻り値: [str: 標準出力]
# }
def git(root: Path, *arguments: str) -> str:
    command = [
        "git",
        "-C",
        str(root),
        "-c",
        "user.name=FormatterFixture",
        "-c",
        "user.email=fixture@localhost",
        "-c",
        "commit.gpgsign=false",
        *arguments,
    ]
    return subprocess.run(command, capture_output=True, text=True, encoding="utf-8", check=True, timeout=60).stdout


# {
#   責務: [commit_files: 指定の書込みと削除を行い、全変更を1コミットにしてSHAを返す]
#   処理: [1: 書込みを行う; 2: 削除を行う; 3: git addとcommitを実行する]
#   引数: [root: リポジトリ; message: コミット説明; files: 書込み内容; remove: 削除するパス]
#   戻り値: [str: 作成したコミットのSHA]
# }
def commit_files(root: Path, message: str, files: dict[str, str] | None = None, remove: tuple[str, ...] = ()) -> str:
    for name, content in (files or {}).items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
    for name in remove:
        (root / name).unlink()
    git(root, "add", "-A")
    git(root, "commit", "-q", "--allow-empty", "-m", message)
    return git(root, "rev-parse", "HEAD").strip()


# {
#   責務: [repo: 固定ユーザーの一時Gitリポジトリを作り、ruff.tomlと基準コミットを用意する]
#   処理: [1: 親のGIT_変数と利用者の設定を除く; 2: 空のテンプレートでinitする; 3: 基準ファイルを1コミットする]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 環境変数の一時変更]
#   戻り値: [Path: 試験用リポジトリのルート]
# }
@pytest.fixture
def repo(tmp_path, monkeypatch):
    # 親リポジトリのGIT_変数や利用者のglobal/system設定を試験に持ち込まない。
    for name in list(os.environ):
        if name.upper().startswith("GIT_"):
            monkeypatch.delenv(name)
    empty_config = tmp_path / "empty.gitconfig"
    empty_config.write_text("", encoding="utf-8")
    monkeypatch.setenv("GIT_CONFIG_GLOBAL", str(empty_config))
    monkeypatch.setenv("GIT_CONFIG_NOSYSTEM", "1")
    root = tmp_path / "repo"
    template = tmp_path / "template"
    root.mkdir()
    template.mkdir()
    git(root, "init", "-q", f"--template={template}", "--initial-branch=main")
    (root / "ruff.toml").write_bytes((ROOT / "ruff.toml").read_bytes())
    commit_files(
        root,
        "baseline",
        {"formatted.py": "x = 1\n", "legacy.py": "legacy=  1\n", "README.md": "fixture\n"},
    )
    return root


# {
#   責務: [test_modified_formatted_file_is_checked: 整形済みだった変更ファイルの崩れを検出することを確認する]
#   処理: [1: 整形済みファイルを不整形にコミットする; 2: 基準との差分で終了コード1になることを確認する; 3: 整形済みへ戻すと0になることを確認する]
#   引数: [repo: 試験用リポジトリ]
#   戻り値: [None: 検出漏れは試験失敗]
# }
def test_modified_formatted_file_is_checked(repo, capsys):
    base = git(repo, "rev-parse", "HEAD").strip()
    commit_files(repo, "break", {"formatted.py": "y=  1\n"})
    assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_UNFORMATTED
    assert "formatted.py" in capsys.readouterr().out
    commit_files(repo, "fix", {"formatted.py": "y = 1\n"})
    assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_OK


# {
#   責務: [test_added_files_are_checked_including_japanese_names: 新規の未整形を拒否し、空白・日本語名も扱うことを確認する]
#   処理: [1: 新規の未整形を含めて検査する; 2: 整形済みの新規は通すことを確認する]
#   引数: [repo: 試験用リポジトリ]
#   戻り値: [None: 判定漏れは試験失敗]
# }
def test_added_files_are_checked_including_japanese_names(repo):
    base = git(repo, "rev-parse", "HEAD").strip()
    commit_files(repo, "add", {"日本語 team.py": "z=  1\n"})
    assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_UNFORMATTED
    commit_files(repo, "fix", {"日本語 team.py": "z = 1\n"})
    assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_OK


# {
#   責務: [test_originally_unformatted_files_are_listed_not_checked: 基準で未整形だった既存ファイルの変更を対象外にすることを確認する]
#   処理: [1: 未整形のまま変更する; 2: 終了コード0と件数・名前の表示を確認する]
#   引数: [repo: 試験用リポジトリ]
#   戻り値: [None: 対象外にならない場合は試験失敗]
# }
def test_originally_unformatted_files_are_listed_not_checked(repo, capsys):
    base = git(repo, "rev-parse", "HEAD").strip()
    commit_files(repo, "touch legacy", {"legacy.py": "legacy=  2\n"})
    calls: list = []
    assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, calls)) == module.EXIT_OK
    output = capsys.readouterr().out
    assert "（1件）" in output
    assert "legacy.py" in output
    assert not [call for call in calls if "format" in call and "--stdin-filename" not in call]


# {
#   責務: [test_deleted_and_non_python_changes_have_no_targets: 削除とPython以外の変更で確認対象が0件になることを確認する]
#   処理: [1: 削除とREADMEの変更をコミットする; 2: 終了コード0と、整形の呼出しが無いことを確認する]
#   引数: [repo: 試験用リポジトリ]
#   戻り値: [None: 誤って対象になる場合は試験失敗]
# }
def test_deleted_and_non_python_changes_have_no_targets(repo, capsys):
    base = git(repo, "rev-parse", "HEAD").strip()
    commit_files(repo, "delete and docs", {"README.md": "changed\n"}, remove=("formatted.py",))
    calls: list = []
    assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, calls)) == module.EXIT_OK
    assert "確認対象の変更Pythonはありません" in capsys.readouterr().out
    assert not [call for call in calls if "--stdin-filename" not in call and call != ["--version"]]


# {
#   責務: [test_renames_use_base_path_for_legacy_decision: 改名で整形済みは検査し、未整形は対象外にすることを確認する]
#   処理: [1: 整形済みを改名して内容を崩す; 2: 終了コード1を確認する; 3: 未整形の既存を改名して終了コード0を確認する]
#   引数: [repo: 試験用リポジトリ]
#   戻り値: [None: 旧パスの判定を誤ると試験失敗]
# }
def test_renames_use_base_path_for_legacy_decision(repo):
    base = git(repo, "rev-parse", "HEAD").strip()
    commit_files(repo, "rename formatted", {"改 名.py": "x = 1\n"}, remove=("formatted.py",))
    assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_OK
    base = git(repo, "rev-parse", "HEAD").strip()
    commit_files(repo, "rename legacy", {"改名 legacy.py": "legacy=  1\n"}, remove=("legacy.py",))
    assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_OK


# {
#   責務: [test_invalid_base_is_rejected: 存在しない・不正な基準を中止として終了コード2にすることを確認する]
#   処理: [1: 存在しないSHAと不正な文字列を渡す; 2: 両方とも終了コード2になることを確認する]
#   引数: [repo: 試験用リポジトリ]
#   戻り値: [None: 通ってしまう場合は試験失敗]
# }
def test_invalid_base_is_rejected(repo, capsys):
    for base in (MISSING, "not-a-sha"):
        assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_ERROR
    assert "基準コミットが不正です" in capsys.readouterr().err


# {
#   責務: [test_empty_or_zero_base_uses_parent: 空と全ゼロの基準が直前コミットと比べられることを確認する]
#   処理: [1: 直前コミットに未整形の新規を入れる; 2: 空と全ゼロの両方で終了コード1になることを確認する]
#   引数: [repo: 試験用リポジトリ]
#   戻り値: [None: 直前コミットを使わない場合は試験失敗]
# }
def test_empty_or_zero_base_uses_parent(repo):
    commit_files(repo, "bad latest", {"bad.py": "q=  1\n"})
    for base in ("", ZERO):
        assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_UNFORMATTED


# {
#   責務: [test_root_commit_checks_all_tracked_python: 親のない初回コミットは追跡済みPythonを全件確認することを確認する]
#   処理: [1: 親のないリポジトリを作る; 2: 未整形の追跡ファイルで終了コード1になることを確認する]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 環境の一時変更]
#   戻り値: [None: 全件確認しない場合は試験失敗]
# }
def test_root_commit_checks_all_tracked_python(tmp_path, monkeypatch):
    for name in list(os.environ):
        if name.upper().startswith("GIT_"):
            monkeypatch.delenv(name)
    root = tmp_path / "root"
    template = tmp_path / "template"
    root.mkdir()
    template.mkdir()
    git(root, "init", "-q", f"--template={template}", "--initial-branch=main")
    (root / "ruff.toml").write_bytes((ROOT / "ruff.toml").read_bytes())
    commit_files(root, "root", {"legacy.py": "legacy=  1\n"})
    assert module.main([], root=root, run_ruff=fake_runner(root, [])) == module.EXIT_UNFORMATTED


# {
#   責務: [test_symlink_and_missing_config_are_rejected: シンボリックリンクと設定欠落を中止として扱うことを確認する]
#   処理: [1: リンクのmodeをインデックスへ入れて検査する; 2: 終了コード2を確認する; 3: 設定を外して終了コード2を確認する]
#   引数: [repo: 試験用リポジトリ]
#   戻り値: [None: 通ってしまう場合は試験失敗]
# }
def test_symlink_and_missing_config_are_rejected(repo, capsys):
    base = git(repo, "rev-parse", "HEAD").strip()
    blob = subprocess.run(
        ["git", "-C", str(repo), "hash-object", "-w", "--stdin"],
        input="formatted.py",
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()
    git(repo, "update-index", "--add", "--cacheinfo", f"120000,{blob},link.py")
    git(repo, "commit", "-q", "-m", "symlink")
    assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_ERROR
    assert "通常のPythonファイルではありません" in capsys.readouterr().err
    (repo / "ruff.toml").unlink()
    assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_ERROR
    assert "ruff.toml がありません" in capsys.readouterr().err


# {
#   責務: [test_runner_failures_exit_with_error: ruff未導入・構文エラー・時間切れを終了コード2にすることを確認する]
#   処理: [1: --versionの失敗を確認する; 2: 基準側の構文エラーを確認する; 3: 対象側の構文エラーと時間切れを確認する]
#   引数: [repo: 試験用リポジトリ]
#   戻り値: [None: 誤った終了コードは試験失敗]
# }
def test_runner_failures_exit_with_error(repo, capsys):
    base = git(repo, "rev-parse", "HEAD").strip()
    commit_files(repo, "change", {"formatted.py": "x = 2\n"})
    assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, [], version_code=1)) == module.EXIT_ERROR
    assert "ruffを実行できません" in capsys.readouterr().err
    # 対象側の構文エラーは最後の整形確認で、時間切れは同じ呼出しで中止になる。
    base = git(repo, "rev-parse", "HEAD").strip()
    commit_files(repo, "head syntax", {"new.py": "SYNTAX\n"})
    assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_ERROR
    assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, [], timeout=True)) == module.EXIT_ERROR
    # 基準側の構文エラーは、基準時点の判定で中止になる。
    commit_files(repo, "base syntax", {"formatted.py": "SYNTAX\n"})
    base = git(repo, "rev-parse", "HEAD").strip()
    commit_files(repo, "change again", {"formatted.py": "x = 3\n"})
    assert module.main(["--base", base], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_ERROR


# {
#   責務: [test_git_failure_is_reported: git操作の失敗を説明付きのCheckErrorにすることを確認する]
#   処理: [1: 存在しないblobを読む; 2: CheckErrorになることを確認する]
#   引数: [repo: 試験用リポジトリ]
#   戻り値: [None: 例外にならない場合は試験失敗]
# }
def test_git_failure_is_reported(repo):
    with pytest.raises(module.CheckError, match="git cat-file が失敗しました"):
        module.git_bytes(repo, "cat-file", "blob", MISSING)


# {
#   責務: [test_parse_raw_and_ls_files_classify_entries: 差分とインデックスの解析結果を確認する]
#   処理: [1: 改名と変更を含む差分を解析する; 2: 追跡一覧を解析する; 3: 分類結果を照合する]
#   引数: []
#   戻り値: [None: 解析結果が違う場合は試験失敗]
# }
def test_parse_raw_and_ls_files_classify_entries():
    raw = b":100644 100644 aaa bbb M\0a.py\0:100644 100755 ccc ddd R086\0old.py\0new.py\0"
    changes = module.parse_raw(raw)
    assert changes == [
        module.Change("M", "a.py", "a.py", "aaa", "100644", "100644"),
        module.Change("R", "new.py", "old.py", "ccc", "100644", "100755"),
    ]
    listed = module.parse_ls_files(b"100644 abc 0\tpkg/\xe6\x97\xa5.py\0")
    assert listed == [module.Change("A", "pkg/日.py", None, "abc", None, "100644")]


# {
#   責務: [test_select_targets_uses_base_status: 基準状態による必須と対象外の分け方を確認する]
#   処理: [1: 追加と変更と基準がないものを作る; 2: 基準の整形結果で分かれることを確認する]
#   引数: [repo: 試験用リポジトリ]
#   戻り値: [None: 分類が違う場合は試験失敗]
# }
def test_select_targets_uses_base_status(repo):
    formatted_blob = git(repo, "rev-parse", "HEAD:formatted.py").strip()
    legacy_blob = git(repo, "rev-parse", "HEAD:legacy.py").strip()
    changes = [
        module.Change("A", "new.py", None, "b", None, "100644"),
        module.Change("M", "formatted.py", "formatted.py", formatted_blob, "100644", "100644"),
        module.Change("M", "legacy.py", "legacy.py", legacy_blob, "100644", "100644"),
        module.Change("M", "linked.py", "linked.py", "c", "120000", "100644"),
    ]
    targets, legacy = module.select_targets(repo, changes, fake_runner(repo, []))
    assert targets == ["new.py", "formatted.py", "linked.py"]
    assert legacy == ["legacy.py"]


# {
#   責務: [test_base_side_formatting_after_divergence_is_ignored: 分岐後に基準側だけ整形したファイルを、作業ブランチの確認から除くことを確認する]
#   処理: [1: 分岐点から作業ブランチで別ファイルを追加する; 2: 基準側でlegacyを整形する; 3: 作業ブランチから基準を指定して終了コード0と対象1件を確認する]
#   引数: [repo: 試験用リポジトリ; capsys: 標準出力の取得]
#   戻り値: [None: 基準側の変更が対象になる場合は試験失敗]
# }
def test_base_side_formatting_after_divergence_is_ignored(repo, capsys):
    git(repo, "checkout", "-q", "-b", "work")
    commit_files(repo, "work", {"mine.py": "m = 1\n"})
    git(repo, "checkout", "-q", "main")
    commit_files(repo, "format on main", {"legacy.py": "legacy = 1\n"})
    main_sha = git(repo, "rev-parse", "HEAD").strip()
    git(repo, "checkout", "-q", "work")
    assert module.main(["--base", main_sha], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_OK
    output = capsys.readouterr().out
    assert "整形確認OK: 1件" in output
    assert "legacy.py" not in output


# {
#   責務: [test_history_without_common_ancestor_is_rejected: 共通の祖先が無い基準を黙って通さず中止することを確認する]
#   処理: [1: 親のない別履歴を作る; 2: 本体の履歴から基準に指定する; 3: 終了コード2と説明を確認する]
#   引数: [repo: 試験用リポジトリ; capsys: 標準エラーの取得]
#   戻り値: [None: 通ってしまう場合は試験失敗]
# }
def test_history_without_common_ancestor_is_rejected(repo, capsys):
    git(repo, "checkout", "-q", "--orphan", "orphan")
    orphan_sha = commit_files(repo, "orphan", {"other.py": "o = 1\n"})
    git(repo, "checkout", "-q", "main")
    assert module.main(["--base", orphan_sha], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_ERROR
    assert "共通の祖先がありません" in capsys.readouterr().err


# {
#   責務: [test_real_ruff_checks_changed_files: 実ruffで、変更の検査・既存の対象外・除外設定を確認する]
#   処理: [1: 実ruffを使う; 2: 整形済みの崩れを検出する; 3: 除外フォルダの未整形を無視する]
#   引数: [repo: 試験用リポジトリ]
#   戻り値: [None: 実ruffの判定が違う場合は試験失敗。ruff未導入なら試験を省く]
# }
@pytest.mark.skipif(not HAS_RUFF, reason="ruffが導入されていないためCI用の別ジョブでは省く")
def test_real_ruff_checks_changed_files(repo):
    base = git(repo, "rev-parse", "HEAD").strip()
    real_runner = module.make_ruff_runner(repo)
    commit_files(repo, "excluded", {"user_data/generated.py": "x=  1\n"})
    assert module.main(["--base", base], root=repo, run_ruff=real_runner) == module.EXIT_OK
    commit_files(repo, "legacy touch", {"legacy.py": "legacy=  3\n"})
    assert module.main(["--base", base], root=repo, run_ruff=real_runner) == module.EXIT_OK
    commit_files(repo, "broken", {"formatted.py": "x=  1\n"})
    assert module.main(["--base", base], root=repo, run_ruff=real_runner) == module.EXIT_UNFORMATTED


# {
#   責務: [_json_run: --jsonつきで確認し、終了コードとJSONの結果を返す]
#   処理: [1: --json付きで判定する; 2: 標準出力を一つのJSONとして読む]
#   引数: [repo: 試験用リポジトリ; base: 基準; capsys: 標準出力の捕捉; runner: ruffの呼出し]
#   戻り値: [tuple[int, dict]: 終了コードとJSONの結果]
# }
def _json_run(repo, base, capsys, runner):
    code = module.main(["--base", base, "--json"], root=repo, run_ruff=runner)
    return code, json.loads(capsys.readouterr().out)


# {
#   責務: [test_json_keeps_pass_and_unformatted_exit_codes: --jsonでも通過0と未整形1が人向けと同じ終了コードになることを確認する]
#   処理: [1: 未整形のまま変更して1を確認する; 2: JSONのstatusとerrorsを確認する; 3: 整形して0になることを確認する]
#   引数: [repo: 試験用リポジトリ; capsys: 標準出力の捕捉]
#   戻り値: [None: 判定が違えば試験失敗]
# }
def test_json_keeps_pass_and_unformatted_exit_codes(repo, capsys):
    base = git(repo, "rev-parse", "HEAD").strip()
    commit_files(repo, "break", {"formatted.py": "y=  1\n"})
    code, payload = _json_run(repo, base, capsys, fake_runner(repo, []))
    assert code == module.EXIT_UNFORMATTED
    assert payload["status"] == "fail"
    assert payload["errors"][0]["rule"] == "unformatted"
    commit_files(repo, "fix", {"formatted.py": "y = 1\n"})
    code, payload = _json_run(repo, base, capsys, fake_runner(repo, []))
    assert code == module.EXIT_OK
    assert payload["status"] == "pass"
    assert payload["summary"]["checked"] == 1


# {
#   責務: [test_json_reports_legacy_files_as_warnings: 基準で未整形だった既存ファイルを警告として出し、終了コードは0のままにすることを確認する]
#   処理: [1: 未整形のまま既存ファイルを変更する; 2: 警告の分類と終了コード0を確認する]
#   引数: [repo: 試験用リポジトリ; capsys: 標準出力の捕捉]
#   戻り値: [None: 対象外の扱いが違えば試験失敗]
# }
def test_json_reports_legacy_files_as_warnings(repo, capsys):
    base = git(repo, "rev-parse", "HEAD").strip()
    commit_files(repo, "touch", {"legacy.py": "legacy=  2\n"})
    code, payload = _json_run(repo, base, capsys, fake_runner(repo, []))
    assert code == module.EXIT_OK
    assert payload["warnings"][0]["rule"] == "legacy-unformatted-skipped"
    assert payload["summary"]["skipped_legacy"] == 1


# {
#   責務: [test_abort_cases_keep_exit_two_in_both_formats: 中止になる場合が人向けとJSONで同じ終了コード2になることを確認する]
#   処理: [1: 不正な基準・ruff未導入・設定なし・時間切れ・未知の終了コードを作る; 2: 人向けとJSONの両方で2を確認する]
#   引数: [repo: 試験用リポジトリ; capsys: 標準出力の捕捉; monkeypatch: 設定ファイルの一時削除]
#   戻り値: [None: 中止の判定が違えば試験失敗]
# }
def test_abort_cases_keep_exit_two_in_both_formats(repo, capsys, monkeypatch):
    base = git(repo, "rev-parse", "HEAD").strip()
    commit_files(repo, "break", {"formatted.py": "y=  1\n"})

    def unknown_code(arguments, stdin):
        if list(arguments) == ["--version"]:
            return subprocess.CompletedProcess(arguments, 0, b"", b"")
        return subprocess.CompletedProcess(arguments, 3, b"", b"")

    cases = {
        "bad-base": ("nosuchref", fake_runner(repo, [])),
        "ruff-missing": (base, fake_runner(repo, [], version_code=1)),
        "timeout": (base, fake_runner(repo, [], timeout=True)),
        "unknown-exit": (base, unknown_code),
    }
    for name, (ref, runner) in cases.items():
        assert module.main(["--base", ref], root=repo, run_ruff=runner) == module.EXIT_ERROR, name
        capsys.readouterr()
        code, payload = _json_run(repo, ref, capsys, runner)
        assert code == module.EXIT_ERROR, name
        assert payload["status"] == "fail", name
        assert payload["errors"][0]["rule"] == "check-aborted", name

    (repo / "ruff.toml").unlink()
    assert module.main(["--base", base, "--json"], root=repo, run_ruff=fake_runner(repo, [])) == module.EXIT_ERROR
    assert json.loads(capsys.readouterr().out)["errors"][0]["rule"] == "check-aborted"


# {
#   責務: [test_ruff_diagnostic_is_kept_in_errors: ruffが終了コード2で失敗した時、その診断（ファイル名・行・理由）が人向けの標準エラーとJSONのreasonに残ることを確かめる]
#   処理: [1: 変更を作り、終了コード2と診断を返す試験用Ruffを渡す; 2: 人向けの標準エラーに診断が出て終了コード2になることを確かめる; 3: --jsonのreasonに診断が入り、標準出力がJSON1つだけであることを確かめる]
#   引数: [repo: 試験用リポジトリ; capsys: 標準出力と標準エラーの捕捉]
#   戻り値: [None: 判定が違えば試験失敗]
# }
def test_ruff_diagnostic_is_kept_in_errors(repo, capsys):
    base = git(repo, "rev-parse", "HEAD").strip()
    commit_files(repo, "change", {"formatted.py": "x = 2\n"})

    def broken(arguments, stdin):
        if list(arguments) == ["--version"]:
            return subprocess.CompletedProcess(arguments, 0, b"ruff 0.16.8\n", b"")
        return subprocess.CompletedProcess(arguments, 2, b"", b"formatted.py:1:1: E999 SyntaxError\n")

    assert module.main(["--base", base], root=repo, run_ruff=broken) == module.EXIT_ERROR
    assert "E999" in capsys.readouterr().err
    code, payload = _json_run(repo, base, capsys, broken)
    assert code == module.EXIT_ERROR
    assert payload["errors"][0]["rule"] == "check-aborted"
    assert "formatted.py:1:1: E999" in payload["errors"][0]["reason"]


# {
#   責務: [test_json_argument_errors_are_json: --jsonの指定がある引数誤りもJSONにし、終了コード2で止まることを確かめる]
#   処理: [1: 値の無い--baseを--jsonと一緒に渡す; 2: 終了コード2（SystemExit）になることを確かめる; 3: 標準出力がJSON1つだけで、invalid-usageであることを確かめる]
#   引数: [repo: 試験用リポジトリ; capsys: 標準出力の捕捉]
#   戻り値: [None: 判定が違えば試験失敗]
# }
def test_json_argument_errors_are_json(repo, capsys):
    with pytest.raises(SystemExit) as info:
        module.main(["--json", "--base"], root=repo, run_ruff=fake_runner(repo, []))
    assert info.value.code == module.EXIT_ERROR
    payload = json.loads(capsys.readouterr().out)
    assert payload["errors"][0]["rule"] == "invalid-usage"
