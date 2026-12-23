from __future__ import annotations

import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest.mock import patch

from scripts.tools import cli_atomic_write, cli_runner, migrate_stat_scale, migrate_team_ids, migrate_team_metadata
from scripts.tools.cli_exit_code import ExitCode


ROOT = Path(__file__).resolve().parents[1]
KEYS = {"status", "command", "summary", "warnings", "errors", "artifacts"}
LEGACY = {"チーム情報": {"チーム名": "テスト"}, "選手一覧": [{"名前": "a"}, "x"]}


# {
#   責務: [write_json: 一時フォルダにテスト用JSONを作る]
#   処理: [1: 親フォルダを作る; 2: 文字列はそのまま、他はJSONにして書く]
#   引数: [path: 出力先; payload: 内容]
#   戻り値: [Path: 作ったファイル]
# }
def write_json(path: Path, payload) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = payload if isinstance(payload, str) else json.dumps(payload, ensure_ascii=False, indent=2)
    path.write_text(text, encoding="utf-8")
    return path


# {
#   責務: [snapshot: 無変更の確認のためフォルダ内の全ファイル内容を取得する]
#   処理: [1: 全ファイルを列挙して内容を読む]
#   引数: [root: 対象フォルダ]
#   戻り値: [dict: 相対パスとバイト列]
# }
def snapshot(root: Path) -> dict:
    return {p.relative_to(root).as_posix(): p.read_bytes() for p in root.rglob("*") if p.is_file()}


# {
#   責務: [invoke: 同一プロセスでCLIを実行して分岐カバレッジに含める]
#   処理: [1: 標準出力と標準エラーを捕捉; 2: mainまたはSystemExitの終了コードを取る]
#   引数: [module: CLIモジュール; args: 引数]
#   戻り値: [tuple: 終了コード・標準出力・標準エラー]
# }
def invoke(module, *args):
    out, err = io.StringIO(), io.StringIO()
    with redirect_stdout(out), redirect_stderr(err):
        try:
            code = module.main([str(a) for a in args])
        except SystemExit as error:
            code = error.code
    return code, out.getvalue(), err.getvalue()


# {
#   責務: [run_cli: 実際のCLIを別プロセスで実行する]
#   処理: [1: UTF-8を指定してモジュールを起動する]
#   引数: [name: ツール名; args: 引数]
#   戻り値: [CompletedProcess: 終了コードと出力]
# }
def run_cli(name: str, *args):
    env = {**os.environ, "PYTHONUTF8": "1"}
    # 抑止変数が無い利用者の環境を再現し、import時の出力混入を検出する。
    env.pop("PYGAME_HIDE_SUPPORT_PROMPT", None)
    return subprocess.run(
        [sys.executable, "-m", f"scripts.tools.{name}", *map(str, args)],
        cwd=ROOT,
        capture_output=True,
        encoding="utf-8",
        env=env,
        timeout=120,
    )


# {
#   責務: [TempCase: テストごとの一時フォルダを用意する]
#   フィールド: [root: 一時フォルダ; teams: 移行対象のチームフォルダ]
# }
class TempCase(unittest.TestCase):
    # {
    #   責務: [setUp: 一時フォルダを作る]
    #   処理: [1: 一時フォルダを作り終了時の削除を登録する]
    #   引数: []
    #   戻り値: [None: rootとteamsを設定する]
    # }
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.teams = self.root / "teams"


# {
#   責務: [CliSubprocessContractTests: 実CLIの終了コードと出力の契約を検証する]
#   フィールド: []
# }
class CliSubprocessContractTests(TempCase):
    # {
    #   責務: [case_args: 各ツールに一時データと引数を用意する]
    #   処理: [1: ツールごとの対象ファイルを作る]
    #   引数: []
    #   戻り値: [list: ツール名と引数の組]
    # }
    def case_args(self):
        write_json(self.teams / "kadoka_original_A" / "a.json", LEGACY)
        return [
            ("migrate_stat_scale", ["--root", self.teams]),
            ("migrate_team_metadata", ["--teams-root", self.teams]),
            ("migrate_team_ids", ["--teams-root", self.teams, "--no-reference-update"]),
        ]

    # {
    #   責務: [test_dry_run_then_success: dry-runは無変更で、JSONと人向けの意味が一致し、本実行は成功する]
    #   処理: [1: dry-runのJSONと人向けを比較; 2: 本実行して同じ対象が変わることを確認]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_dry_run_then_success(self):
        for name, args in self.case_args():
            with self.subTest(name=name):
                before = snapshot(self.root)
                machine = run_cli(name, *args, "--dry-run", "--json", "--output", self.root / "r.json")
                human = run_cli(name, *args, "--dry-run")
                self.assertEqual((machine.returncode, human.returncode), (0, 0), machine.stderr + human.stderr)
                self.assertEqual(snapshot(self.root), before)
                data = json.loads(machine.stdout)
                self.assertEqual(set(data), KEYS)
                self.assertEqual(data["status"], "pass")
                self.assertIn(data["summary"]["message"], human.stdout)
                self.assertEqual([a["action"] for a in data["artifacts"]], ["would_modify"])
                self.assertIn(data["artifacts"][0]["path"], human.stdout)

                real = run_cli(name, *args, "--json")
                self.assertEqual(real.returncode, 0, real.stderr)
                changed = json.loads(real.stdout)["artifacts"]
                self.assertEqual([a["path"] for a in changed], [a["path"] for a in data["artifacts"]])
                self.assertNotEqual(snapshot(self.root), before)

    # {
    #   責務: [test_usage_errors: 引数誤りは終了コード2で、JSON指定時はJSONになる]
    #   処理: [1: 不明な引数をJSONと人向けで実行する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_usage_errors(self):
        for name, args in self.case_args():
            with self.subTest(name=name):
                machine = run_cli(name, *args, "--json", "--unknown")
                human = run_cli(name, *args, "--unknown")
                self.assertEqual((machine.returncode, human.returncode), (2, 2))
                data = json.loads(machine.stdout)
                self.assertEqual((set(data), data["errors"][0]["rule"]), (KEYS, "invalid-usage"))
                self.assertEqual(human.stdout, "")
                self.assertIn("--unknown", human.stderr)

    # {
    #   責務: [test_broken_input: 壊れた入力は検証失敗になりstack traceを出さない]
    #   処理: [1: 壊れたJSONを置いてJSONと人向けで実行する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_broken_input(self):
        cases = self.case_args()
        broken = write_json(self.teams / "kadoka_original_A" / "a.json", "{broken")
        for name, args in cases:
            with self.subTest(name=name):
                machine = run_cli(name, *args, "--json")
                human = run_cli(name, *args)
                self.assertEqual((machine.returncode, human.returncode), (1, 1))
                error = json.loads(machine.stdout)["errors"][0]
                self.assertEqual(error["rule"], "invalid-json")
                self.assertEqual(Path(error["path"]).name, broken.name)
                self.assertIn(error["reason"], human.stderr)
                self.assertNotIn("Traceback", machine.stderr + human.stderr)


# {
#   責務: [CliInProcessContractTests: 失敗分類と出力指定の分岐を同一プロセスで検証する]
#   フィールド: []
# }
class CliInProcessContractTests(TempCase):
    # {
    #   責務: [test_usage_errors_in_process: 引数誤りの両形式を同一プロセスで検証する]
    #   処理: [1: JSON指定の有無と区切り後の指定で実行する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_usage_errors_in_process(self):
        for module in (migrate_stat_scale, migrate_team_metadata, migrate_team_ids):
            code, out, _ = invoke(module, "--js", "--unknown")
            self.assertEqual((code, json.loads(out)["errors"][0]["rule"]), (2, "invalid-usage"))
            code, out, err = invoke(module, "--", "--json")
            self.assertEqual((code, out), (2, ""))
            self.assertIn("--json", err)

    # {
    #   責務: [test_metadata_in_process: 紹介の移行がdry-runで無変更、本実行で一度だけ変更することを検証する]
    #   処理: [1: CRLFの対象を作る; 2: dry-run・本実行・再実行を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_metadata_in_process(self):
        target = write_json(self.teams / "kadoka_original_E" / "a.json", {})
        target.write_bytes(b"{\r\n}\r\n")
        args = ("--teams-root", self.teams, "--json")
        _, out, _ = invoke(migrate_team_metadata, *args, "--dry-run")
        self.assertEqual(target.read_bytes(), b"{\r\n}\r\n")
        self.assertEqual(json.loads(out)["summary"]["changed"], 1)
        code, out, _ = invoke(migrate_team_metadata, *args)
        self.assertEqual((code, json.loads(out)["summary"]["changed"]), (0, 1))
        self.assertIn(b"\r\n", target.read_bytes())
        _, out, _ = invoke(migrate_team_metadata, *args)
        self.assertEqual(json.loads(out)["artifacts"], [])

    # {
    #   責務: [test_partial_failure: 書込み後の失敗は部分成功として書いた対象を示す]
    #   処理: [1: 2件目を壊して実行; 2: 終了コードと対象を確認; 3: dry-runは単なる失敗と確認]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_partial_failure(self):
        first = write_json(self.teams / "a.json", LEGACY)
        write_json(self.teams / "b.json", "{broken")
        code, out, _ = invoke(migrate_stat_scale, "--root", self.teams, "--dry-run", "--json")
        self.assertEqual((code, json.loads(out)["status"]), (1, "fail"))

        code, out, _ = invoke(migrate_stat_scale, "--root", self.teams, "--json", "--debug")
        data = json.loads(out)
        self.assertEqual((code, data["status"]), (int(ExitCode.PARTIAL), "partial"))
        self.assertEqual([Path(a["path"]) for a in data["artifacts"]], [first.resolve()])

    # {
    #   責務: [test_failure_classes: 例外の種類ごとに分類名と終了コードが安定する]
    #   処理: [1: 移行処理を例外に置き換えて実行する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_failure_classes(self):
        cases = [
            (UnicodeDecodeError("utf-8", b"\xff", 0, 1, "bad"), 1, "invalid-encoding"),
            (ValueError("x"), 1, "invalid-data"),
            (PermissionError("x"), 3, "io-error"),
            (KeyboardInterrupt(), 3, "interrupted"),
            (RuntimeError("x"), 3, "unexpected-error"),
        ]
        for error, expected, rule in cases:
            with self.subTest(rule=rule), patch.object(migrate_stat_scale, "migrate_directory", side_effect=error):
                code, out, err = invoke(migrate_stat_scale, "--root", self.teams, "--json")
                self.assertEqual((code, json.loads(out)["errors"][0]["rule"]), (expected, rule))
                self.assertEqual(err, "")
        with patch.object(migrate_stat_scale, "migrate_directory", side_effect=RuntimeError("x")):
            _, _, err = invoke(migrate_stat_scale, "--root", self.teams, "--debug")
        self.assertIn("Traceback", err)

    # {
    #   責務: [test_output_policy: 結果ファイルは上書き指定なしに既存を壊さない]
    #   処理: [1: 新規出力; 2: 既存の拒否; 3: 上書き; 4: フォルダ指定とdry-run]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_output_policy(self):
        write_json(self.teams / "a.json", LEGACY)
        report = self.root / "out" / "r.json"
        code, out, _ = invoke(migrate_stat_scale, "--root", self.teams, "--output", report, "--json")
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(report.read_text(encoding="utf-8")), json.loads(out))

        write_json(self.teams / "b.json", LEGACY)
        before = snapshot(self.root)
        code, _, err = invoke(migrate_stat_scale, "--root", self.teams, "--output", report)
        self.assertEqual((code, snapshot(self.root)), (2, before))
        self.assertIn("output-exists", err)
        code, out, _ = invoke(migrate_stat_scale, "--root", self.teams, "--output", self.root, "--json")
        self.assertEqual((code, json.loads(out)["errors"][0]["rule"]), (2, "output-is-directory"))
        code, out, _ = invoke(migrate_stat_scale, "--root", self.teams, "--output", report, "--overwrite", "--dry-run")
        self.assertEqual((code, snapshot(self.root)), (0, before))
        self.assertIn("dry-run-no-output", out)
        code, out, _ = invoke(migrate_stat_scale, "--root", self.teams, "--output", report, "--overwrite")
        self.assertEqual(code, 0)
        self.assertIn(str(report), out)

    # {
    #   責務: [test_report_write_failure: 結果ファイルを書けない時は移行の有無で分類する]
    #   処理: [1: 書出しを失敗させて変更ありと変更なしを実行する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_report_write_failure(self):
        write_json(self.teams / "a.json", LEGACY)
        for expected in (ExitCode.PARTIAL, ExitCode.EXECUTION):
            with self.subTest(expected=expected), patch.object(cli_runner, "_write_report", side_effect=OSError("x")):
                code, out, _ = invoke(
                    migrate_stat_scale, "--root", self.teams, "--output", self.root / "r.json", "--json"
                )
                data = json.loads(out)
                self.assertEqual(code, int(expected))
                self.assertNotIn("report", [a["action"] for a in data["artifacts"]])

    # {
    #   責務: [test_warnings_and_references: 不在対象と読み飛ばしを警告にし参照更新もdry-runで書かない]
    #   処理: [1: 不在フォルダを指定; 2: 非オブジェクトを置く; 3: 参照をdry-runと本実行で確認]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_warnings_and_references(self):
        missing = self.root / "none"
        for module, option in (
            (migrate_stat_scale, "--root"),
            (migrate_team_metadata, "--teams-root"),
            (migrate_team_ids, "--teams-root"),
        ):
            with patch.object(migrate_team_ids, "default_reference_paths", return_value=[]):
                code, out, _ = invoke(module, option, missing, "--json")
            self.assertEqual(code, 0)
            self.assertTrue(json.loads(out)["warnings"])

        write_json(self.teams / "list.json", [])
        _, out, _ = invoke(migrate_stat_scale, "--root", self.teams, "--json")
        self.assertEqual(json.loads(out)["warnings"][0]["rule"], "skipped-non-object")

        (self.teams / "list.json").unlink()
        write_json(self.teams / "kadoka_original_A" / "a.json", LEGACY)
        old_id = migrate_team_ids.legacy_team_id("kadoka_original_A/a.json")
        reference = write_json(self.root / "leagues.json", {"teams": [old_id]})
        before = snapshot(self.root)
        with patch.object(migrate_team_ids, "default_reference_paths", return_value=[reference]):
            _, planned, _ = invoke(migrate_team_ids, "--teams-root", self.teams, "--dry-run", "--json")
            self.assertEqual(snapshot(self.root), before)
            _, done, _ = invoke(migrate_team_ids, "--teams-root", self.teams, "--json")
        paths = [a["path"] for a in json.loads(planned)["artifacts"]]
        self.assertEqual(paths, [a["path"] for a in json.loads(done)["artifacts"]])
        self.assertEqual(len(paths), 2)
        self.assertNotIn(old_id, reference.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()


# {
#   責務: [AtomicWriteContractTests: 書込み途中の失敗で元の内容と一時ファイルの有無を守る契約を検証する]
#   フィールド: []
# }
class AtomicWriteContractTests(TempCase):
    # {
    #   責務: [_fail_on_write: 指定回目の書込みだけ半分を書いてOSErrorにする]
    #   処理: [1: 本物の書込みを保持; 2: 指定回目は半分だけ書いて失敗; 3: それ以外は本物を呼ぶ]
    #   引数: [fail_on: 失敗させる書込みの回数（1始まり）]
    #   戻り値: [_patch: 書込み関数を差し替えるパッチ]
    # }
    def _fail_on_write(self, fail_on: int):
        real = cli_atomic_write._write_content
        calls = []

        # {
        #   責務: [write: 1回分の書込みを本物へ渡すか途中で失敗させる]
        #   処理: [1: 回数を数える; 2: 指定回目は半分を書いてOSErrorにする; 3: それ以外は本物を呼ぶ]
        #   引数: [handle: 書込み先; content: 書く内容]
        #   戻り値: [None: 書込みを行う。失敗はOSError]
        # }
        def write(handle, content):
            calls.append(content)
            if len(calls) == fail_on:
                real(handle, content[: len(content) // 2])
                raise OSError("書込み途中の失敗")
            real(handle, content)

        return patch.object(cli_atomic_write, "_write_content", side_effect=write)

    # {
    #   責務: [test_stat_scale_first_write_fails: 1件目の書込み途中の失敗で元の内容と一時ファイルを残さない]
    #   処理: [1: 1件目を途中で失敗させる; 2: 終了コードと件数を確認; 3: フォルダの内容が変わらないことを確認]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_stat_scale_first_write_fails(self):
        write_json(self.teams / "a.json", LEGACY)
        before = snapshot(self.root)
        with self._fail_on_write(1):
            code, out, _ = invoke(migrate_stat_scale, "--root", self.teams, "--json")
        self.assertEqual((code, json.loads(out)["summary"]["changed"]), (int(ExitCode.EXECUTION), 0))
        self.assertEqual(snapshot(self.root), before)

    # {
    #   責務: [test_stat_scale_second_write_fails: 2件目で失敗したら1件目だけ変更し2件目は元のまま残す]
    #   処理: [1: 2件目を途中で失敗させる; 2: 終了コード4と件数1を確認; 3: 2件目が元のまま・一時ファイルなしを確認]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_stat_scale_second_write_fails(self):
        write_json(self.teams / "a.json", LEGACY)
        write_json(self.teams / "b.json", LEGACY)
        before = snapshot(self.root)
        with self._fail_on_write(2):
            code, out, _ = invoke(migrate_stat_scale, "--root", self.teams, "--json")
        data = json.loads(out)
        self.assertEqual((code, data["summary"]["changed"]), (int(ExitCode.PARTIAL), 1))
        after = snapshot(self.root)
        self.assertEqual(set(after), set(before))
        self.assertEqual(after["teams/b.json"], before["teams/b.json"])
        self.assertNotEqual(after["teams/a.json"], before["teams/a.json"])

    # {
    #   責務: [test_team_ids_first_write_fails: チームID移行の1件目の書込み途中の失敗で元の内容を守る]
    #   処理: [1: 1件目を途中で失敗させる; 2: 終了コード3と件数0を確認; 3: フォルダの内容が変わらないことを確認]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_team_ids_first_write_fails(self):
        write_json(self.teams / "a.json", LEGACY)
        before = snapshot(self.root)
        with self._fail_on_write(1):
            code, out, _ = invoke(migrate_team_ids, "--teams-root", self.teams, "--no-reference-update", "--json")
        self.assertEqual((code, json.loads(out)["summary"]["changed"]), (int(ExitCode.EXECUTION), 0))
        self.assertEqual(snapshot(self.root), before)

    # {
    #   責務: [test_team_ids_second_write_fails: チームID移行の2件目の失敗で終了コード4と部分成功を示す]
    #   処理: [1: 2件目を途中で失敗させる; 2: 終了コード4と件数1を確認; 3: 2件目が元のまま・一時ファイルなしを確認]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_team_ids_second_write_fails(self):
        write_json(self.teams / "a.json", LEGACY)
        write_json(self.teams / "b.json", LEGACY)
        before = snapshot(self.root)
        with self._fail_on_write(2):
            code, out, _ = invoke(migrate_team_ids, "--teams-root", self.teams, "--no-reference-update", "--json")
        self.assertEqual((code, json.loads(out)["summary"]["changed"]), (int(ExitCode.PARTIAL), 1))
        after = snapshot(self.root)
        self.assertEqual(set(after), set(before))
        self.assertEqual(after["teams/b.json"], before["teams/b.json"])
        self.assertNotEqual(after["teams/a.json"], before["teams/a.json"])
