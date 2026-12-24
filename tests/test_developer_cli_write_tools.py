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

from scripts.tools import generate_k_league_teams as gk
from scripts.tools import reseed_k_league_teams as rs
from scripts.tools.cli_exit_code import ExitCode
from scripts.tools.cli_progress import CliProgress


ROOT = Path(__file__).resolve().parents[1]
KEYS = {"status", "command", "summary", "warnings", "errors", "artifacts"}
BROKEN_JSON = "{broken"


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
#   責務: [snapshot: 無変更の確認のためフォルダ内の全ファイルのバイト列を取得する]
#   処理: [1: 全ファイルを列挙して内容を読む]
#   引数: [root: 対象フォルダ]
#   戻り値: [dict: 相対パスとバイト列]
# }
def snapshot(root: Path) -> dict:
    return {p.relative_to(root).as_posix(): p.read_bytes() for p in root.rglob("*") if p.is_file()}


# {
#   責務: [invoke: 同一プロセスでCLIを実行し、分岐を計測に含める]
#   処理: [1: 標準出力と標準エラーを捕捉する; 2: mainまたはSystemExitの終了コードを取る]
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
#   処理: [1: UTF-8を指定してモジュールを起動する; 2: 出力を文字列で受け取る]
#   引数: [name: ツール名（scripts.tools配下のモジュール名）; args: 引数]
#   戻り値: [CompletedProcess: 終了コードと出力]
# }
def run_cli(name: str, *args):
    env = {**os.environ, "PYTHONUTF8": "1"}
    env.pop("PYGAME_HIDE_SUPPORT_PROMPT", None)
    return subprocess.run(
        [sys.executable, "-m", f"scripts.tools.{name}", *map(str, args)],
        cwd=ROOT,
        capture_output=True,
        encoding="utf-8",
        env=env,
        timeout=300,
    )


# {
#   責務: [WriteToolCase: テストごとに一時フォルダを用意する基底クラス]
#   フィールド: [root: 一時フォルダ]
# }
class WriteToolCase(unittest.TestCase):
    # {
    #   責務: [setUp: 一時フォルダを作り、終了時に削除を登録する]
    #   処理: [1: 一時フォルダを作る; 2: 削除を登録する]
    #   引数: []
    #   戻り値: [None: self.rootを設定する]
    # }
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)


# {
#   責務: [GenerateKContractTests: K1～K9生成の共通契約・上書き・部分成功を検証する]
#   フィールド: []
# }
class GenerateKContractTests(WriteToolCase):
    # {
    #   責務: [args: 一時フォルダだけを書込み先にしたK生成の引数を作る]
    #   処理: [1: 2リーグ2チームの小さな計画にする; 2: 生成先とテンプレートを一時フォルダへ向ける]
    #   引数: []
    #   戻り値: [list: 引数の一覧]
    # }
    def args(self):
        return [
            "--leagues",
            "2",
            "--teams",
            "2",
            "--output-root",
            self.root / "teams",
            "--template-path",
            self.root / "league_templates" / "K1-K2.json",
        ]

    # {
    #   責務: [test_dry_run_then_write: dry-runは何も書かず、本実行は同じ対象を書く]
    #   処理: [1: dry-runのJSONと人向けの1行目を比べる; 2: 無変更を確認する; 3: 本実行の対象が一致することを確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_dry_run_then_write(self):
        before = snapshot(self.root)
        machine = run_cli("generate_k_league_teams", *self.args(), "--json")
        human = run_cli("generate_k_league_teams", *self.args())
        self.assertEqual((machine.returncode, human.returncode), (0, 0), machine.stderr + human.stderr)
        self.assertEqual(snapshot(self.root), before)
        data = json.loads(machine.stdout)
        self.assertEqual(set(data), KEYS)
        self.assertEqual((data["status"], data["summary"]["dry_run"]), ("pass", True))
        self.assertEqual(human.stdout.splitlines()[0], data["summary"]["message"])
        self.assertTrue(all(a["action"] == "would_modify" for a in data["artifacts"]))
        self.assertEqual(data["warnings"][0]["rule"], "plan-only")

        real = run_cli("generate_k_league_teams", *self.args(), "--write", "--json")
        self.assertEqual(real.returncode, 0, real.stderr)
        written = json.loads(real.stdout)
        self.assertEqual([a["path"] for a in written["artifacts"]], [a["path"] for a in data["artifacts"]])
        self.assertTrue(all(a["action"] == "modified" for a in written["artifacts"]))
        self.assertTrue((self.root / "league_templates" / "K1-K2.json").is_file())

    # {
    #   責務: [test_plan_warns_on_existing_destination: 計画表示は既存の生成先で失敗せず、--overwrite の必要を警告する]
    #   処理: [1: 一度書いてから計画表示する; 2: 終了コード0と警告の内容を確認する; 3: 計画表示が何も書かないことを確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_plan_warns_on_existing_destination(self):
        first = run_cli("generate_k_league_teams", *self.args(), "--write")
        self.assertEqual(first.returncode, 0, first.stderr)
        before = snapshot(self.root)
        plan = run_cli("generate_k_league_teams", *self.args(), "--json")
        self.assertEqual(plan.returncode, int(ExitCode.SUCCESS), plan.stderr)
        data = json.loads(plan.stdout)
        self.assertEqual(data["status"], "pass")
        rules = [w["rule"] for w in data["warnings"]]
        self.assertIn("destination-exists", rules)
        warning = next(w for w in data["warnings"] if w["rule"] == "destination-exists")
        self.assertIn("--overwrite", warning["reason"])
        self.assertTrue(warning["path"])
        self.assertEqual(snapshot(self.root), before)

    # {
    #   責務: [test_write_and_dry_run_conflict: --writeと--dry-runの同時指定は使い方の誤りになる]
    #   処理: [1: JSON指定で同時指定する; 2: 終了コードと分類を確認し何も書かれないことを確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_write_and_dry_run_conflict(self):
        result = run_cli("generate_k_league_teams", *self.args(), "--write", "--dry-run", "--json")
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertEqual(json.loads(result.stdout)["errors"][0]["rule"], "invalid-usage")
        self.assertFalse((self.root / "teams").exists())

    # {
    #   責務: [test_overwrite_refusal: 既存の生成先は上書き指定なしで1件も書かずに止まる]
    #   処理: [1: 一度書く; 2: 再実行で終了コード3と無変更を確認する; 3: --overwriteで成功することを確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_overwrite_refusal(self):
        first = run_cli("generate_k_league_teams", *self.args(), "--write")
        self.assertEqual(first.returncode, 0, first.stderr)
        before = snapshot(self.root)
        refused = run_cli("generate_k_league_teams", *self.args(), "--write", "--json")
        self.assertEqual(refused.returncode, int(ExitCode.EXECUTION))
        data = json.loads(refused.stdout)
        self.assertEqual((data["errors"][0]["rule"], data["summary"]["changed"]), ("io-error", 0))
        self.assertEqual(snapshot(self.root), before)
        overwritten = run_cli("generate_k_league_teams", *self.args(), "--write", "--overwrite")
        self.assertEqual(overwritten.returncode, 0, overwritten.stderr)

    # {
    #   責務: [test_broken_and_missing_config: 壊れた設定は検証失敗、無い設定は実行失敗になる]
    #   処理: [1: 壊れたJSONの設定で終了コード1を確認する; 2: 無い設定で終了コード3を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_broken_and_missing_config(self):
        broken = write_json(self.root / "broken.json", BROKEN_JSON)
        result = run_cli("generate_k_league_teams", "--config", broken, *self.args(), "--json")
        self.assertEqual((result.returncode, json.loads(result.stdout)["errors"][0]["rule"]), (1, "invalid-json"))
        missing = self.root / "none.json"
        result = run_cli("generate_k_league_teams", "--config", missing, *self.args(), "--json")
        self.assertEqual((result.returncode, json.loads(result.stdout)["errors"][0]["rule"]), (3, "io-error"))

    # {
    #   責務: [test_partial_failure_in_process: テンプレートの書込みだけ失敗したらチームは部分成功として示す]
    #   処理: [1: テンプレートの書込みだけ例外にする; 2: 終了コード4と変更済みのチームを確認する; 3: テンプレートが含まれないことを確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_partial_failure_in_process(self):
        real = gk.atomic_write_text

        # {
        #   責務: [fail_template: テンプレートの書込みだけ失敗させ、それ以外は本物を呼ぶ]
        #   処理: [1: 書込み先がリーグテンプレートなら例外にする; 2: それ以外は本物の書込みを行う]
        #   引数: [path: 書込み先; text: 書く内容; kwargs: 文字コードなどの引数]
        #   戻り値: [None: 書込みを行う。テンプレートは例外]
        # }
        def fail_template(path, text, **kwargs):
            if path.parent.name == "league_templates":
                raise OSError("テンプレートの書込みに失敗")
            return real(path, text, **kwargs)

        with patch.object(gk, "atomic_write_text", side_effect=fail_template):
            code, out, _ = invoke(gk, *self.args(), "--write", "--json")
        data = json.loads(out)
        self.assertEqual((code, data["status"]), (int(ExitCode.PARTIAL), "partial"))
        modified = [a["path"] for a in data["artifacts"] if a["action"] == "modified"]
        self.assertEqual(len(modified), 4)
        self.assertFalse(any("league_templates" in path for path in modified))


# {
#   責務: [GenerateOriginalContractTests: A/B元チーム生成の既定・dry-run・引数の場所を検証する]
#   フィールド: []
# }
class GenerateOriginalContractTests(WriteToolCase):
    # {
    #   責務: [args: 一時フォルダだけを対象にする引数を作る]
    #   処理: [1: チームの親フォルダとリーグ定義を一時フォルダへ向ける]
    #   引数: []
    #   戻り値: [list: 引数の一覧]
    # }
    def args(self):
        return ["--teams-root", self.root / "teams", "--leagues-path", self.root / "leagues.json"]

    # {
    #   責務: [test_dry_run_then_write: dry-runは何も書かず、本実行はA15・B20のチームとリーグ定義を書く]
    #   処理: [1: 空のリーグ定義を置く; 2: dry-runで無変更と記録の一致を確認する; 3: 本実行の結果件数を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_dry_run_then_write(self):
        write_json(self.root / "leagues.json", {"リーグ一覧": [], "トーナメント一覧": []})
        before = snapshot(self.root)
        machine = run_cli("generate_original_league_teams", *self.args(), "--dry-run", "--json")
        human = run_cli("generate_original_league_teams", *self.args(), "--dry-run")
        self.assertEqual((machine.returncode, human.returncode), (0, 0), machine.stderr + human.stderr)
        self.assertEqual(snapshot(self.root), before)
        self.assertFalse((self.root / "teams").exists())
        data = json.loads(machine.stdout)
        self.assertEqual(human.stdout.splitlines()[0], data["summary"]["message"])
        self.assertEqual(len(data["artifacts"]), 36)

        real = run_cli("generate_original_league_teams", *self.args(), "--json")
        self.assertEqual(real.returncode, 0, real.stderr)
        written = json.loads(real.stdout)
        self.assertEqual([a["path"] for a in written["artifacts"]], [a["path"] for a in data["artifacts"]])
        leagues = json.loads((self.root / "leagues.json").read_text(encoding="utf-8"))["リーグ一覧"]
        counts = {entry["リーグ名"]: len(entry["所属チーム"]) for entry in leagues}
        self.assertEqual(counts, {"Aリーグ": 15, "Bリーグ": 20})

    # {
    #   責務: [test_usage_error: 未知の引数は終了コード2で、JSON指定ならJSONになる]
    #   処理: [1: JSON指定で未知の引数を渡す; 2: 終了コードと分類を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_usage_error(self):
        result = run_cli("generate_original_league_teams", *self.args(), "--unknown", "--json")
        self.assertEqual(result.returncode, 2)
        self.assertEqual(json.loads(result.stdout)["errors"][0]["rule"], "invalid-usage")


# {
#   責務: [ReseedContractTests: Kリーグ再配置の計画・適用・復旧・部分成功を検証する]
#   フィールド: []
# }
class ReseedContractTests(WriteToolCase):
    # {
    #   責務: [setUp: 再配置の入力（チーム4件、テンプレート、評価チェックポイント）を一時フォルダに作る]
    #   処理: [1: チームファイルを作る; 2: テンプレートを作る; 3: 評価後の所属を作る]
    #   引数: []
    #   戻り値: [None: self.checkpointなどを設定する]
    # }
    def setUp(self):
        super().setUp()
        self.teams = self.root / "teams"
        self.template = self.root / "league_templates" / "K1-K2.json"
        self.backup = self.root / "backup"
        ids = [
            "json:KadokaOriginalK1/Alpha.json",
            "json:KadokaOriginalK1/Beta.json",
            "json:KadokaOriginalK2/Gamma.json",
            "json:KadokaOriginalK2/Delta.json",
        ]
        for team_id in ids:
            write_json(self.teams / team_id.removeprefix("json:"), {"name": Path(team_id).stem})
        self.ids = ids
        write_json(
            self.template,
            {
                "リーグ一覧": [
                    self.league("K1リーグ", "", ids[:2]),
                    self.league("K2リーグ", "K1リーグ", ids[2:]),
                ],
                "トーナメント一覧": [],
            },
        )
        self.checkpoint = write_json(
            self.root / "checkpoint.json",
            {
                "seasons_completed": 2,
                "manager_state": {
                    "competition_template": {
                        "リーグ一覧": [
                            self.league("K1リーグ", "", [ids[0], ids[2]]),
                            self.league("K2リーグ", "K1リーグ", [ids[1], ids[3]]),
                        ]
                    }
                },
            },
        )

    # {
    #   責務: [league: テスト用のリーグ定義を作る]
    #   処理: [1: 名前・上位・所属を並べる]
    #   引数: [name: リーグ名; upper: 上位リーグ名; teams: 所属チームID]
    #   戻り値: [dict: リーグ定義]
    # }
    def league(self, name: str, upper: str, teams: list[str]) -> dict:
        return {"リーグ名": name, "表示色": "#123456", "開幕日": 14, "最終節日": 330, "上位リーグ": upper, "所属チーム": teams}

    # {
    #   責務: [args: 一時フォルダだけを対象にする再配置の引数を作る]
    #   処理: [1: チェックポイント・テンプレート・チーム・バックアップを一時フォルダへ向ける]
    #   引数: []
    #   戻り値: [list: 引数の一覧]
    # }
    def args(self):
        return [
            self.checkpoint,
            "--template",
            self.template,
            "--teams-root",
            self.teams,
            "--backup-root",
            self.backup,
        ]

    # {
    #   責務: [test_dry_run_then_apply: dry-runは無変更で、適用は同じ対象を移動しバックアップを残す]
    #   処理: [1: dry-runの無変更を確認する; 2: 適用の対象が一致することを確認する; 3: 移動とバックアップの有無を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_dry_run_then_apply(self):
        before = snapshot(self.root)
        planned = run_cli("reseed_k_league_teams", *self.args(), "--json")
        self.assertEqual(planned.returncode, 0, planned.stderr)
        self.assertEqual(snapshot(self.root), before)
        data = json.loads(planned.stdout)
        self.assertEqual((data["summary"]["moves"], data["summary"]["backup"]), (2, None))
        self.assertTrue(all(a["action"] == "would_modify" for a in data["artifacts"]))

        applied = run_cli("reseed_k_league_teams", *self.args(), "--apply", "--json")
        self.assertEqual(applied.returncode, 0, applied.stderr)
        result = json.loads(applied.stdout)
        self.assertEqual([a["path"] for a in result["artifacts"]], [a["path"] for a in data["artifacts"]])
        self.assertTrue((self.teams / "KadokaOriginalK1" / "Gamma.json").is_file())
        self.assertFalse((self.teams / "KadokaOriginalK2" / "Gamma.json").exists())
        self.assertTrue(Path(result["summary"]["backup"], "manifest.json").is_file())

    # {
    #   責務: [test_usage_and_input_errors: 同時指定は使い方の誤り、壊れた・無い入力はそれぞれ1と3になる]
    #   処理: [1: --applyと--dry-runを同時指定する; 2: 壊れたチェックポイントで1を確認する; 3: 無いチェックポイントで3を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_usage_and_input_errors(self):
        conflict = run_cli("reseed_k_league_teams", *self.args(), "--apply", "--dry-run", "--json")
        self.assertEqual((conflict.returncode, json.loads(conflict.stdout)["errors"][0]["rule"]), (2, "invalid-usage"))
        broken = write_json(self.root / "broken.json", BROKEN_JSON)
        result = run_cli("reseed_k_league_teams", broken, "--template", self.template, "--json")
        self.assertEqual((result.returncode, json.loads(result.stdout)["errors"][0]["rule"]), (1, "invalid-json"))
        result = run_cli("reseed_k_league_teams", self.root / "none.json", "--template", self.template, "--json")
        self.assertEqual((result.returncode, json.loads(result.stdout)["errors"][0]["rule"]), (3, "io-error"))

    # {
    #   責務: [test_rollback_after_removal_failure: 移動元の削除に失敗したら元へ戻し、変更なしとして報告する]
    #   処理: [1: 2件目の削除を失敗させる; 2: 終了コード3と記録の空を確認する; 3: チームとテンプレートが元のバイト列に戻ることを確認する; 4: 復旧用バックアップの場所を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_rollback_after_removal_failure(self):
        before = snapshot(self.teams) | {"template": self.template.read_bytes()}
        real = rs._remove_file
        calls: list[Path] = []

        # {
        #   責務: [remove_second: 2件目の移動元削除だけ失敗させる]
        #   処理: [1: 呼び出し回数を数える; 2: 2件目は例外にする; 3: それ以外は本物を呼ぶ]
        #   引数: [path: 削除するファイル]
        #   戻り値: [None: 削除を行う。2件目は例外]
        # }
        def remove_second(path):
            calls.append(path)
            if len(calls) == 2:
                raise OSError("削除に失敗")
            real(path)

        with patch.object(rs, "_remove_file", side_effect=remove_second):
            code, out, _ = invoke(rs, *self.args(), "--apply", "--json")
        data = json.loads(out)
        self.assertEqual((code, data["status"], data["summary"]["changed"]), (int(ExitCode.EXECUTION), "fail", 0))
        self.assertEqual(snapshot(self.teams) | {"template": self.template.read_bytes()}, before)
        self.assertTrue(Path(data["summary"]["backup"], "manifest.json").is_file())

    # {
    #   責務: [test_restore_failure_reports_remaining: 復旧にも失敗した移動元を残った変更として終了コード4で示す]
    #   処理: [1: 2件目の削除を失敗させ、復旧で移動元へのコピーも失敗させる; 2: 終了コード4と残った対象を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_restore_failure_reports_remaining(self):
        real_remove = rs._remove_file
        real_copy = rs._copy_file
        calls: list[Path] = []
        # 1件目の移動はGamma（K2からK1へ）、2件目はBeta。Gammaの元の場所だけ復旧できないとする。
        gamma_source = self.teams / "KadokaOriginalK2" / "Gamma.json"

        # {
        #   責務: [remove_second: 2件目の移動元削除だけ失敗させる]
        #   処理: [1: 呼び出し回数を数える; 2: 2件目は例外にする; 3: それ以外は本物を呼ぶ]
        #   引数: [path: 削除するファイル]
        #   戻り値: [None: 削除を行う。2件目は例外]
        # }
        def remove_second(path):
            calls.append(path)
            if len(calls) == 2:
                raise OSError("削除に失敗")
            real_remove(path)

        # {
        #   責務: [copy_no_restore: Gammaの元の場所への復旧コピーだけ失敗させる]
        #   処理: [1: コピー先がGammaの元の場所なら例外にする; 2: それ以外は本物のコピーを行う]
        #   引数: [source: コピー元; destination: コピー先]
        #   戻り値: [None: コピーを行う。復旧は例外]
        # }
        def copy_no_restore(source, destination):
            if Path(destination).parent == gamma_source.parent and Path(destination).name.startswith("Gamma"):
                raise OSError("復旧コピーに失敗")
            real_copy(source, destination)

        with (
            patch.object(rs, "_remove_file", side_effect=remove_second),
            patch.object(rs, "_copy_file", side_effect=copy_no_restore),
        ):
            code, out, _ = invoke(rs, *self.args(), "--apply", "--json")
        data = json.loads(out)
        self.assertEqual((code, data["status"]), (int(ExitCode.PARTIAL), "partial"))
        remaining = [Path(a["path"]) for a in data["artifacts"]]
        self.assertEqual(remaining, [gamma_source])
        self.assertEqual(Path(data["errors"][0]["path"]), gamma_source)
        self.assertTrue(Path(data["summary"]["backup"]).is_dir())

    # {
    #   責務: [test_partial_restore_leaves_no_broken_source: 復旧コピーが途中で失敗しても壊れた移動元を残さず、変更として報告する]
    #   処理: [1: 2件目の削除を失敗させ、1件目の復旧で一部だけ書いて失敗させる; 2: 終了コード4と記録を確認する; 3: 移動元の名前に壊れたファイルが無いことを確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_partial_restore_leaves_no_broken_source(self):
        real_remove = rs._remove_file
        real_copy = rs._copy_file
        calls: list[Path] = []
        gamma_source = self.teams / "KadokaOriginalK2" / "Gamma.json"

        # {
        #   責務: [remove_second: 2件目の移動元削除だけ失敗させる]
        #   処理: [1: 呼び出し回数を数える; 2: 2件目は例外にする; 3: それ以外は本物を呼ぶ]
        #   引数: [path: 削除するファイル]
        #   戻り値: [None: 削除を行う。2件目は例外]
        # }
        def remove_second(path):
            calls.append(path)
            if len(calls) == 2:
                raise OSError("削除に失敗")
            real_remove(path)

        # {
        #   責務: [partial_restore: Gammaの復旧コピーだけ一部を書いて失敗させる]
        #   処理: [1: 対象がGammaの復旧先なら壊れた内容を書いてから例外にする; 2: それ以外は本物のコピーを行う]
        #   引数: [source: コピー元; destination: コピー先]
        #   戻り値: [None: コピーを行う。復旧は例外]
        # }
        def partial_restore(source, destination):
            if Path(destination).parent == gamma_source.parent and Path(destination).name.startswith("Gamma"):
                Path(destination).write_text('{"fu', encoding="utf-8")
                raise OSError("ディスクが一杯")
            real_copy(source, destination)

        with (
            patch.object(rs, "_remove_file", side_effect=remove_second),
            patch.object(rs, "_copy_file", side_effect=partial_restore),
        ):
            code, out, _ = invoke(rs, *self.args(), "--apply", "--json")
        data = json.loads(out)
        self.assertEqual((code, data["status"]), (int(ExitCode.PARTIAL), "partial"))
        self.assertEqual([Path(a["path"]) for a in data["artifacts"]], [gamma_source])
        self.assertEqual(data["summary"]["changed"], len(data["artifacts"]))
        self.assertFalse(gamma_source.exists())
        # 元のフォルダには、もともとの Delta.json だけが残り、壊れた Gamma.json や一時ファイルは無い。
        self.assertEqual(sorted(p.name for p in gamma_source.parent.iterdir()), ["Delta.json"])

    # {
    #   責務: [test_template_interrupted_after_replace_is_restored: テンプレートの書換え直後の中断でも元へ戻す]
    #   処理: [1: テンプレートを書いた直後に中断を起こす; 2: 終了コード3と無変更を確認する; 3: テンプレートの内容が開始時と同じことを確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_template_interrupted_after_replace_is_restored(self):
        before_template = self.template.read_bytes()
        real_write = rs.atomic_write_text

        # {
        #   責務: [write_then_interrupt: テンプレートの書換えを済ませた直後に中断させる]
        #   処理: [1: 対象がテンプレートなら本物で書いてから中断を起こす; 2: それ以外は本物を呼ぶ]
        #   引数: [path: 書込み先; text: 書く内容]
        #   戻り値: [None: 書込みを行う。テンプレートでは中断]
        # }
        def write_then_interrupt(path, text, **kwargs):
            real_write(path, text, **kwargs)
            if Path(path) == self.template:
                raise KeyboardInterrupt

        with patch.object(rs, "atomic_write_text", side_effect=write_then_interrupt):
            code, out, _ = invoke(rs, *self.args(), "--apply", "--json")
        data = json.loads(out)
        self.assertEqual(code, int(ExitCode.EXECUTION))
        self.assertEqual(data["artifacts"], [])
        self.assertEqual(self.template.read_bytes(), before_template)

    # {
    #   責務: [test_output_conflicts_with_targets: 結果ファイルが移動先・テンプレートと重なる時は、書かずに終了コード2で断る]
    #   処理: [1: テンプレートを出力先にして適用する; 2: 移動先を出力先にしてdry-runする; 3: どちらも終了コード2と無変更を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_output_conflicts_with_targets(self):
        before = snapshot(self.root)
        applied = run_cli("reseed_k_league_teams", *self.args(), "--apply", "--overwrite", "--output", self.template, "--json")
        self.assertEqual(applied.returncode, int(ExitCode.USAGE), applied.stderr)
        self.assertEqual(json.loads(applied.stdout)["errors"][0]["rule"], "output-conflicts")
        destination = self.teams / "KadokaOriginalK1" / "Gamma.json"
        planned = run_cli("reseed_k_league_teams", *self.args(), "--output", destination, "--json")
        self.assertEqual(planned.returncode, int(ExitCode.USAGE), planned.stderr)
        self.assertEqual(json.loads(planned.stdout)["errors"][0]["rule"], "output-conflicts")
        self.assertEqual(snapshot(self.root), before)

    # {
    #   責務: [test_missing_checkpoint_names_the_file: 読込み前に対象を記録し、チェックポイントが無い時はそのパスを示す]
    #   処理: [1: 無いチェックポイントで実行する; 2: 終了コード3と errors[0].path を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_missing_checkpoint_names_the_file(self):
        missing = self.root / "none-checkpoint.json"
        result = run_cli("reseed_k_league_teams", missing, "--template", self.template, "--teams-root", self.teams, "--json")
        data = json.loads(result.stdout)
        self.assertEqual((result.returncode, data["errors"][0]["rule"]), (int(ExitCode.EXECUTION), "io-error"))
        self.assertEqual(Path(data["errors"][0]["path"]), missing)

    # {
    #   責務: [test_restore_reports_source_without_backup: 移動元もバックアップも無い対象は、戻せない対象として記録する]
    #   処理: [1: 移動元もバックアップも無い計画を作る; 2: 復旧を実行して失敗の一覧を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_restore_reports_source_without_backup(self):
        source = self.teams / "KadokaOriginalK1" / "Nowhere.json"
        failures = rs._restore_removed_sources([{"source": source}], self.root / "empty-backup", self.teams)
        self.assertEqual([path for path, _ in failures], [source])

    # {
    #   責務: [test_empty_plan_still_writes_manifest: 移動が無い計画でも、バックアップのフォルダと記録を作る]
    #   処理: [1: 移動の無い計画で適用する; 2: バックアップのフォルダと manifest.json があることを確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_empty_plan_still_writes_manifest(self):
        backup_root = self.root / "bk-empty"
        result = rs.apply_reseed_plan(
            [],
            {},
            template_path=self.root / "t.json",
            teams_root=self.teams,
            backup_root=backup_root,
            progress=CliProgress(),
        )
        self.assertTrue((result / "manifest.json").is_file())

    # {
    #   責務: [test_keyboard_interrupt_rolls_back: 中断でも元へ戻し、記録を空にする]
    #   処理: [1: 1件目の削除で中断を起こす; 2: 終了コード3と無変更を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_keyboard_interrupt_rolls_back(self):
        before = snapshot(self.teams) | {"template": self.template.read_bytes()}
        with patch.object(rs, "_remove_file", side_effect=KeyboardInterrupt()):
            code, out, _ = invoke(rs, *self.args(), "--apply", "--json")
        self.assertEqual(code, int(ExitCode.EXECUTION))
        self.assertEqual(json.loads(out)["errors"][0]["rule"], "interrupted")
        self.assertEqual(snapshot(self.teams) | {"template": self.template.read_bytes()}, before)

    # {
    #   責務: [test_template_absent_is_removed_on_rollback: 開始時になかったテンプレートは失敗時に消す]
    #   処理: [1: テンプレートの無い状態で直接適用する; 2: 2件目の削除を失敗させる; 3: テンプレートが残らないことを確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_template_absent_is_removed_on_rollback(self):
        checkpoint = json.loads(self.checkpoint.read_text(encoding="utf-8"))
        template = json.loads(self.template.read_text(encoding="utf-8"))
        plan = rs.build_reseed_plan(checkpoint, template, teams_root=self.teams)
        missing = self.root / "new_template" / "K1-K2.json"
        missing.parent.mkdir(parents=True)
        real = rs._remove_file
        calls: list[Path] = []

        # {
        #   責務: [remove_second: 2件目の移動元削除だけ失敗させる]
        #   処理: [1: 呼び出し回数を数える; 2: 2件目は例外にする; 3: それ以外は本物を呼ぶ]
        #   引数: [path: 削除するファイル]
        #   戻り値: [None: 削除を行う。2件目は例外]
        # }
        def remove_second(path):
            calls.append(path)
            if len(calls) == 2:
                raise OSError("削除に失敗")
            real(path)

        with patch.object(rs, "_remove_file", side_effect=remove_second), self.assertRaises(OSError):
            rs.apply_reseed_plan(plan, template, template_path=missing, teams_root=self.teams, backup_root=self.backup)
        self.assertFalse(missing.exists())


if __name__ == "__main__":
    unittest.main()


# {
#   責務: [WriteGuardTests: 書込み前の出力先・生成先・読込み対象の検査を試験する]
#   フィールド: [root: 一時フォルダ（WriteToolCaseから継承）]
#   副作用: [一時フォルダへ書く。実データには触れない]
# }
class WriteGuardTests(WriteToolCase):
    # {
    #   責務: [test_generate_k_rejects_output_on_template: 生成のテンプレートを結果ファイルにすると、書かずに終了コード2で断る]
    #   処理: [1: 本実行と計画表示で出力先をテンプレートにする; 2: 終了コード2と分類を確認する; 3: 何も書かれていないことを確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_generate_k_rejects_output_on_template(self):
        template = self.root / "league_templates" / "K1-K2.json"
        args = [
            "--leagues",
            "2",
            "--teams",
            "2",
            "--output-root",
            self.root / "teams",
            "--template-path",
            template,
            "--output",
            template,
        ]
        for extra in (["--write", "--overwrite"], []):
            result = run_cli("generate_k_league_teams", *args, *extra, "--json")
            self.assertEqual(result.returncode, int(ExitCode.USAGE), result.stderr)
            self.assertEqual(json.loads(result.stdout)["errors"][0]["rule"], "output-conflicts")
        self.assertFalse(template.exists())
        self.assertFalse((self.root / "teams").exists())

    # {
    #   責務: [test_generate_original_rejects_output_on_league_file: 元チーム生成の書込み先を結果ファイルにすると断る]
    #   処理: [1: リーグ定義を出力先にして本実行する; 2: 終了コード2と分類を確認する; 3: リーグ定義が変わっていないことを確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_generate_original_rejects_output_on_league_file(self):
        leagues = self.root / "leagues.json"
        write_json(leagues, {"リーグ一覧": [], "トーナメント一覧": []})
        before = leagues.read_bytes()
        result = run_cli(
            "generate_original_league_teams",
            "--teams-root",
            self.root / "teams",
            "--leagues-path",
            leagues,
            "--output",
            leagues,
            "--overwrite",
            "--json",
        )
        self.assertEqual(result.returncode, int(ExitCode.USAGE), result.stderr)
        self.assertEqual(json.loads(result.stdout)["errors"][0]["rule"], "output-conflicts")
        self.assertEqual(leagues.read_bytes(), before)
        self.assertFalse((self.root / "teams").exists())

    # {
    #   責務: [test_generate_k_rejects_duplicate_destinations: 名前の表記違い（./ や大文字小文字）で生成先が重なる計画は、書く前に断る]
    #   処理: [1: 同じ生成先に解決される2件の計画を作る; 2: 上書き指定の有無で書込みを試す; 3: ValueErrorと無変更を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_generate_k_rejects_duplicate_destinations(self):
        plan = [
            {"folder_name": "K1", "team_name": "Alpha", "league_name": "K1"},
            {"folder_name": "K1", "team_name": "./Alpha", "league_name": "K1"},
        ]
        for overwrite in (False, True):
            with self.assertRaises(ValueError):
                gk.write_generation(
                    plan,
                    output_root=self.root / "teams",
                    template_path=self.root / "t.json",
                    editor_options={},
                    seed=1,
                    overwrite=overwrite,
                )
        self.assertEqual(snapshot(self.root), {})

    # {
    #   責務: [test_generate_k_reports_missing_config_path: 設定が無い時、errors[0].path に設定のパスを示す]
    #   処理: [1: 無い設定で計画表示する; 2: 終了コード3と errors[0].path を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_generate_k_reports_missing_config_path(self):
        missing = self.root / "none.json"
        result = run_cli(
            "generate_k_league_teams",
            "--config",
            missing,
            "--output-root",
            self.root / "teams",
            "--template-path",
            self.root / "t.json",
            "--json",
        )
        data = json.loads(result.stdout)
        self.assertEqual((result.returncode, data["errors"][0]["rule"]), (int(ExitCode.EXECUTION), "io-error"))
        self.assertEqual(Path(data["errors"][0]["path"]), missing)

    # {
    #   責務: [test_generate_original_reports_broken_leagues_path: リーグ定義の読込みに失敗したら、そのパスを errors[0].path に示す]
    #   処理: [1: 壊れたリーグ定義で実行する; 2: 終了コード1と errors[0].path を確認する]
    #   引数: []
    #   戻り値: [None: 検証に失敗すると例外]
    # }
    def test_generate_original_reports_broken_leagues_path(self):
        leagues = write_json(self.root / "leagues.json", BROKEN_JSON)
        result = run_cli(
            "generate_original_league_teams",
            "--teams-root",
            self.root / "teams",
            "--leagues-path",
            leagues,
            "--json",
        )
        data = json.loads(result.stdout)
        self.assertEqual((result.returncode, data["errors"][0]["rule"]), (int(ExitCode.VALIDATION), "invalid-json"))
        self.assertEqual(Path(data["errors"][0]["path"]), leagues)
