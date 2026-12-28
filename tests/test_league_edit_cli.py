import contextlib
import hashlib
import io
import json
import tempfile
import unittest
import uuid
from pathlib import Path
from unittest.mock import patch

from scripts.core.paths import PROJECT_ROOT
from scripts.league.league_definition_problem import DefinitionProblem
from scripts.tools import league_edit as cli

TEAMS = ["team:a", "team:b"]


# {
#   責務: [starter_league: 試験用のリーグ1件（表示色などの必須項目つき）を作る]
#   処理: [1: 名前と所属チームを指定した定義を作る]
#   引数: [name: リーグ名; teams: 所属チームのID一覧]
#   戻り値: [dict: リーグ定義]
# }
def starter_league(name: str, teams: list[str] | None = None) -> dict:
    return {
        "リーグ名": name,
        "表示色": "#E35D5B",
        "開幕日": 14,
        "最終節日": 330,
        "上位リーグ": "",
        "所属チーム": list(teams or []),
    }


# {
#   責務: [template_payload: 試験用のテンプレート内容（リーグ2件と大会1件）を作る]
#   処理: [1: Aリーグ（team:a）とBリーグ（空）、Aを参加元にする大会を作る]
#   引数: [name: テンプレート名]
#   戻り値: [dict: テンプレート内容]
# }
def template_payload(name: str = "試験") -> dict:
    return {
        "テンプレート名": name,
        "リーグ一覧": [starter_league("Aリーグ", ["team:a"]), {**starter_league("Bリーグ"), "上位リーグ": "Aリーグ"}],
        "トーナメント一覧": [
            {
                "トーナメント名": "杯",
                "表示色": "#D87C3F",
                "参加方式": "リーグ全体",
                "対象リーグ": "Aリーグ",
                "対象リーグ一覧": ["Aリーグ"],
                "前年順位上限": 4,
                "開始希望日": 40,
            }
        ],
    }


class LeagueEditCliTestCase(unittest.TestCase):
    # {
    #   責務: [LeagueEditCliTestCase: 試験ごとに一時フォルダに標準テンプレートと個別テンプレートを作る]
    #   フィールド: [root: 一時フォルダ; leagues: 標準テンプレートのファイル; tpl: 個別テンプレートのフォルダ]
    # }
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.leagues = self.root / "leagues.json"
        self.tpl = self.root / "league_templates"
        self.tpl.mkdir()
        self.write_json(self.leagues, template_payload())

    def tearDown(self) -> None:
        self.temp.cleanup()

    # {
    #   責務: [write_json: JSONを書く（試験の準備用）]
    #   処理: [1: UTF-8・日本語を保ってJSON文字列にして書く]
    #   引数: [path: 書く先; payload: 書く内容]
    #   戻り値: [None: ファイルを書く]
    # }
    def write_json(self, path: Path, payload) -> None:
        path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")

    # {
    #   責務: [sha: ファイルのSHA-256（16進小文字）を求める]
    #   処理: [1: バイト列を1回読みハッシュを求める]
    #   引数: [path: 対象ファイル]
    #   戻り値: [str: SHA-256]
    # }
    def sha(self, path: Path) -> str:
        return hashlib.sha256(path.read_bytes()).hexdigest()

    # {
    #   責務: [run: 編集CLIを一時フォルダの対象で実行し、終了コードと出力を返す]
    #   処理: [1: 出力を取り込んで main を呼ぶ; 2: 引数誤りのSystemExitを終了コードにする]
    #   引数: [argv: 引数; team_loader: チームIDを返す処理（既定は試験用のチーム）]
    #   戻り値: [tuple[int, str, str]: 終了コード・標準出力・標準エラー]
    # }
    def run_cli(self, *argv: str, team_loader=None) -> tuple[int, str, str]:
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            try:
                code = cli.main(
                    list(argv),
                    leagues_path=self.leagues,
                    template_dir=self.tpl,
                    team_loader=team_loader or (lambda: TEAMS),
                )
            except SystemExit as error:
                code = int(error.code or 0)
        return code, out.getvalue(), err.getvalue()

    # {
    #   責務: [run_json: JSONで実行し、終了コードと結果の辞書を返す]
    #   処理: [1: --json を付けて実行する; 2: 標準出力を1つのJSONとして読む]
    #   引数: [argv: 引数（--jsonは自動で付く）; team_loader: チームIDを返す処理]
    #   戻り値: [tuple[int, dict]: 終了コードと結果の辞書]
    # }
    def run_json(self, *argv: str, team_loader=None) -> tuple[int, dict]:
        code, out, _err = self.run_cli(*argv, "--json", team_loader=team_loader)
        return code, json.loads(out)

    # {
    #   責務: [rules: 結果のエラーまたは警告の分類名を一覧にする]
    #   処理: [1: errorsの分類名を並べる]
    #   引数: [result: 結果の辞書]
    #   戻り値: [list[str]: 分類名]
    # }
    @staticmethod
    def rules(result: dict) -> list[str]:
        return [issue["rule"] for issue in result["errors"]]


class PlanAndWriteTests(LeagueEditCliTestCase):
    # {
    #   責務: [test_plan_is_read_only_and_reports_the_expected_sha: 既定の計画は保存せず、読んだ内容のSHA-256と保存の案内を返すことを確かめる]
    #   処理: [1: 保存前のバイト列を控える; 2: リーグ追加を計画で実行する; 3: バイト列が変わらず、結果の項目を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_plan_is_read_only_and_reports_the_expected_sha(self) -> None:
        before = self.leagues.read_bytes()
        code, result = self.run_json("league-add", "Cリーグ")
        self.assertEqual(code, 0)
        self.assertEqual(result["status"], "pass")
        self.assertEqual(set(result), {"status", "command", "summary", "warnings", "errors", "artifacts"})
        self.assertTrue(result["summary"]["dry_run"])
        self.assertEqual(result["summary"]["source_sha256"], hashlib.sha256(before).hexdigest())
        self.assertEqual(result["artifacts"], [{"path": str(self.leagues), "action": "would_modify"}])
        self.assertEqual(self.leagues.read_bytes(), before)

    # {
    #   責務: [test_write_with_expected_sha_saves_the_definition: --write と正しいSHA-256で、リーグが保存されることを確かめる]
    #   処理: [1: 読んだ内容のSHA-256を求める; 2: --expect-sha256 と --write で追加する; 3: 保存された定義を読み直して比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_write_with_expected_sha_saves_the_definition(self) -> None:
        expected = self.sha(self.leagues)
        code, result = self.run_json("league-add", "Cリーグ", "--expect-sha256", expected, "--write")
        self.assertEqual(code, 0)
        self.assertFalse(result["summary"]["dry_run"])
        self.assertEqual(result["artifacts"], [{"path": str(self.leagues), "action": "modified"}])
        saved = json.loads(self.leagues.read_text(encoding="utf-8"))
        self.assertEqual([entry["リーグ名"] for entry in saved["リーグ一覧"]], ["Aリーグ", "Bリーグ", "Cリーグ"])
        self.assertEqual(saved["リーグ一覧"][2]["上位リーグ"], "Bリーグ")

    # {
    #   責務: [test_wrong_expected_sha_changes_nothing: 期待するSHA-256が違えば計画も保存もせず、終了コード3にすることを確かめる]
    #   処理: [1: 誤ったSHA-256で計画と保存を試す; 2: 終了コード3・分類・バイト列を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_wrong_expected_sha_changes_nothing(self) -> None:
        before = self.leagues.read_bytes()
        wrong = "0" * 64
        for extra in ([], ["--write"]):
            with self.subTest(write=bool(extra)):
                code, result = self.run_json("league-add", "Cリーグ", "--expect-sha256", wrong, *extra)
                self.assertEqual(code, 3)
                self.assertEqual(self.rules(result), ["input-changed"])
                self.assertEqual(self.leagues.read_bytes(), before)

    # {
    #   責務: [test_file_changed_after_read_is_not_saved: 読んだ後にファイルが変わったら保存せず、外部の変更を残すことを確かめる]
    #   処理: [1: チームIDの読込み（確認の後・保存の前）で外部がファイルを書き換える; 2: 保存を試し、終了コード3と外部の内容が残ることを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_file_changed_after_read_is_not_saved(self) -> None:
        expected = self.sha(self.leagues)
        outside = template_payload("外部")

        def write_outside_then_return_teams() -> list[str]:
            self.write_json(self.leagues, outside)
            return TEAMS

        code, result = self.run_json(
            "team-add",
            "team:b",
            "--league",
            "Bリーグ",
            "--expect-sha256",
            expected,
            "--write",
            team_loader=write_outside_then_return_teams,
        )
        self.assertEqual(code, 3)
        self.assertEqual(self.rules(result), ["input-changed"])
        self.assertEqual(json.loads(self.leagues.read_text(encoding="utf-8")), outside)


class RefusalTests(LeagueEditCliTestCase):
    # {
    #   責務: [test_save_refused_when_keys_would_drop: 画面の保存で消えるキーがあれば、保存を拒否して変えないことを確かめる]
    #   処理: [1: 未知のトップレベルキーを足したテンプレートを置く; 2: 計画と保存を試す; 3: 終了コード1・分類・バイト列を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_save_refused_when_keys_would_drop(self) -> None:
        payload = template_payload()
        payload["利用者メモ"] = "残したい"
        self.write_json(self.leagues, payload)
        before = self.leagues.read_bytes()
        for extra in ([], ["--write"]):
            with self.subTest(write=bool(extra)):
                code, result = self.run_json("league-add", "Cリーグ", *extra)
                self.assertEqual(code, 1)
                self.assertEqual(self.rules(result), ["would-drop-keys"])
                self.assertIn("利用者メモ", result["errors"][0]["reason"])
                self.assertEqual(self.leagues.read_bytes(), before)

    # {
    #   責務: [test_new_problem_blocks_save_but_old_problem_is_only_reported: 編集で増えた問題は保存を止め、元からの問題は警告にすることを確かめる]
    #   処理: [1: 検査の結果を、元からの警告と編集で増える誤りに見せる; 2: 保存を試す; 3: 増えた誤りで拒否し、元からの警告は残ることを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_new_problem_blocks_save_but_old_problem_is_only_reported(self) -> None:
        before = self.leagues.read_bytes()
        old = [DefinitionProblem("warning", "default", str(self.leagues), "", "color-invalid", "色の形式")]
        new = old + [DefinitionProblem("error", "default", str(self.leagues), "", "name-empty", "名前が空")]
        with patch("scripts.tools.league_edit.check_payload", side_effect=[old, new]):
            code, result = self.run_json("league-add", "Cリーグ", "--expect-sha256", self.sha(self.leagues), "--write")
        self.assertEqual(code, 1)
        self.assertEqual(self.rules(result), ["new-problems"])
        self.assertEqual(self.leagues.read_bytes(), before)

    # {
    #   責務: [test_existing_problem_is_reported_as_warning: 元からの問題だけなら保存でき、警告として報告することを確かめる]
    #   処理: [1: 表示色の形式が違うリーグを置く; 2: 別のリーグを追加して保存する; 3: 終了コード0と警告を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_existing_problem_is_reported_as_warning(self) -> None:
        payload = template_payload()
        payload["リーグ一覧"][0]["表示色"] = "red"
        self.write_json(self.leagues, payload)
        code, result = self.run_json("league-add", "Cリーグ", "--expect-sha256", self.sha(self.leagues), "--write")
        self.assertEqual(code, 0)
        self.assertEqual(result["errors"], [])
        self.assertTrue(any(issue["rule"] == "color-invalid" for issue in result["warnings"]))

    # {
    #   責務: [test_team_rules: チームの追加で存在しないIDを拒否し、確かめられない時は拒否し、既に所属なら変更なしにすることを確かめる]
    #   処理: [1: 存在しないチームを追加する; 2: チームを読めない状態で追加する; 3: 既に所属するチームを追加する]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_team_rules(self) -> None:
        code, result = self.run_json("team-add", "team:zz", "--league", "Bリーグ")
        self.assertEqual((code, self.rules(result)), (2, ["rule-rejected"]))

        def broken() -> list[str]:
            raise OSError("読めない")

        code, result = self.run_json("team-add", "team:a", "--league", "Bリーグ", team_loader=broken)
        self.assertEqual((code, self.rules(result)), (3, ["team-catalog-unavailable"]))

        code, result = self.run_json("team-add", "team:a", "--league", "Aリーグ")
        self.assertEqual(code, 0)
        self.assertIn("変更はありません", result["summary"]["message"])

    # {
    #   責務: [test_last_league_and_missing_league_refused: 最後のリーグの削除と存在しない名前を、使い方の誤りとして拒否することを確かめる]
    #   処理: [1: 存在しないリーグを削除する; 2: 2件のうち1件を消し、残りの1件を消そうとする]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_last_league_and_missing_league_refused(self) -> None:
        code, result = self.run_json("league-delete", "無い")
        self.assertEqual((code, self.rules(result)), (2, ["rule-rejected"]))
        code, _result = self.run_json("league-delete", "Bリーグ", "--expect-sha256", self.sha(self.leagues), "--write")
        self.assertEqual(code, 0)
        code, result = self.run_json("league-delete", "Aリーグ")
        self.assertEqual((code, self.rules(result)), (2, ["rule-rejected"]))


class UsageAndTemplateFileTests(LeagueEditCliTestCase):
    # {
    #   責務: [test_usage_errors_exit_2: 値の数・組合せ・形式の誤りを、終了コード2の使い方の誤りとして返すことを確かめる]
    #   処理: [1: 値の数が違う、チーム操作に--leagueが無い、--leagueを他の操作で使う、設定の項目が無い、SHA-256の形式が違う、テンプレートIDが不正、テンプレートが無い、の各場合を試す]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_usage_errors_exit_2(self) -> None:
        cases = [
            (("league-rename", "one"), "invalid-usage"),
            (("team-add", "team:a"), "invalid-usage"),
            (("league-add", "C", "--league", "Aリーグ"), "invalid-usage"),
            (("tournament-configure", "杯"), "invalid-usage"),
            (("league-add", "C", "--rank-limit", "3"), "invalid-usage"),
            (("league-add", "C", "--expect-sha256", "xyz"), "invalid-usage"),
            (("league-add", "C", "--template", "../x"), "invalid-template-id"),
            (("league-add", "C", "--template", "nope"), "unknown-template"),
        ]
        for argv, rule in cases:
            with self.subTest(argv=argv):
                code, result = self.run_json(*argv)
                self.assertEqual(code, 2)
                self.assertIn(rule, [issue["rule"] for issue in result["errors"]])
                self.assertEqual(result["status"], "fail")

    # {
    #   責務: [test_unknown_action_is_argparse_error: 操作名が不明なら、引数の解析で終了コード2になることを確かめる]
    #   処理: [1: 存在しない操作で実行する; 2: 終了コード2を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_unknown_action_is_argparse_error(self) -> None:
        code, _out, _err = self.run_cli("bogus")
        self.assertEqual(code, 2)

    # {
    #   責務: [test_broken_template_files_exit_1: JSONの誤りと最上位の形の誤りを、終了コード1の検証失敗として返すことを確かめる]
    #   処理: [1: 壊れたJSONを置いて計画する; 2: 最上位が一覧のテンプレートで計画する; 3: 分類と終了コード1を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_broken_template_files_exit_1(self) -> None:
        (self.tpl / "bad.json").write_text("{", encoding="utf-8")
        code, result = self.run_json("league-add", "C", "--template", "bad")
        self.assertEqual((code, self.rules(result)), (1, ["invalid-json"]))
        (self.tpl / "arr.json").write_text("[1]", encoding="utf-8")
        code, result = self.run_json("league-add", "C", "--template", "arr")
        self.assertEqual((code, self.rules(result)), (1, ["invalid-data"]))


class TemplateOperationTests(LeagueEditCliTestCase):
    # {
    #   責務: [test_duplicate_and_rename_template: 個別テンプレートの複製と改名を、重複を拒否しながら保存することを確かめる]
    #   処理: [1: 個別テンプレートを置き、複製を保存する; 2: 同じ名前の複製を拒否する; 3: 改名を保存する; 4: 保存先の件数と内容を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_duplicate_and_rename_template(self) -> None:
        self.write_json(
            self.tpl / "pre.json",
            {"テンプレート名": "元", **{k: v for k, v in template_payload().items() if k != "テンプレート名"}},
        )
        expected = self.sha(self.tpl / "pre.json")
        code, result = self.run_json("template-duplicate", "複製", "--template", "pre", "--expect-sha256", expected, "--write")
        self.assertEqual(code, 0)
        copied = [path for path in self.tpl.glob("*.json") if path.name != "pre.json"]
        self.assertEqual(len(copied), 1)
        new_payload = json.loads(copied[0].read_text(encoding="utf-8"))
        self.assertEqual(new_payload["テンプレートID"], result["summary"]["template"])
        self.assertEqual(new_payload["テンプレート名"], "複製")
        uuid.UUID(new_payload["テンプレートID"])
        self.assertEqual(new_payload["リーグ一覧"], template_payload()["リーグ一覧"])
        code, result = self.run_json("template-duplicate", "元", "--template", "pre")
        self.assertEqual((code, self.rules(result)), (2, ["rule-rejected"]))
        code, result = self.run_json("template-rename", "改名後", "--template", "pre", "--expect-sha256", expected, "--write")
        self.assertEqual(code, 0)
        renamed = json.loads((self.tpl / "pre.json").read_text(encoding="utf-8"))
        self.assertEqual((renamed["テンプレート名"], renamed["リーグ一覧"]), ("改名後", template_payload()["リーグ一覧"]))

    # {
    #   責務: [test_tournament_configure_writes_value: 大会の設定が保存され、範囲外の順位が上限へ収まることを確かめる]
    #   処理: [1: 大会の順位上限を大きな値で設定して保存する; 2: 保存された値を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_tournament_configure_writes_value(self) -> None:
        code, _result = self.run_json(
            "tournament-configure", "杯", "--rank-limit", "5000", "--expect-sha256", self.sha(self.leagues), "--write"
        )
        self.assertEqual(code, 0)
        saved = json.loads(self.leagues.read_text(encoding="utf-8"))
        self.assertEqual(saved["トーナメント一覧"][0]["前年順位上限"], 999)


class OperationCoverageTests(LeagueEditCliTestCase):
    # {
    #   責務: [test_every_definition_operation_saves: リーグ・大会の全操作がCLIから保存でき、保存のたびに内容が変わることを確かめる]
    #   処理: [1: リーグの改名、大会の追加・改名・削除を順に --write で行う; 2: 各操作の後の保存内容を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_every_definition_operation_saves(self) -> None:
        steps = [
            ("league-rename", "Bリーグ", "Cリーグ"),
            ("tournament-add", "新杯"),
            ("tournament-rename", "杯", "旧杯"),
            ("tournament-delete", "旧杯"),
        ]
        for argv in steps:
            with self.subTest(action=argv[0]):
                code, result = self.run_json(*argv, "--expect-sha256", self.sha(self.leagues), "--write")
                self.assertEqual((code, result["status"]), (0, "pass"))
        saved = json.loads(self.leagues.read_text(encoding="utf-8"))
        self.assertIn("Cリーグ", [league["リーグ名"] for league in saved["リーグ一覧"]])
        self.assertNotIn("Bリーグ", [league["リーグ名"] for league in saved["リーグ一覧"]])
        self.assertEqual([tournament["トーナメント名"] for tournament in saved["トーナメント一覧"]], ["新杯"])

    # {
    #   責務: [test_team_removed_from_league: チームの所属の追加に続けて削除すると、保存された所属から外れることを確かめる]
    #   処理: [1: team:a を Bリーグへ追加して保存する; 2: 同じリーグから削除して保存する; 3: 保存された所属を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_team_removed_from_league(self) -> None:
        code, _result = self.run_json(
            "team-add", "team:a", "--league", "Bリーグ", "--expect-sha256", self.sha(self.leagues), "--write"
        )
        self.assertEqual(code, 0)
        code, _result = self.run_json(
            "team-remove", "team:a", "--league", "Bリーグ", "--expect-sha256", self.sha(self.leagues), "--write"
        )
        self.assertEqual(code, 0)
        saved = json.loads(self.leagues.read_text(encoding="utf-8"))
        target = next(league for league in saved["リーグ一覧"] if league["リーグ名"] == "Bリーグ")
        self.assertNotIn("team:a", target["所属チーム"])

    # {
    #   責務: [test_blank_template_name_refused: 空白だけのテンプレート名の改名を、規則の拒否として終了コード2にすることを確かめる]
    #   処理: [1: 空白だけの名前で改名を計画する; 2: 分類と終了コードを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_blank_template_name_refused(self) -> None:
        code, result = self.run_json("template-rename", "   ", "--template", "default")
        self.assertEqual((code, self.rules(result)), (2, ["rule-rejected"]))

    # {
    #   責務: [test_malformed_template_shapes_exit_1: 一覧でない項目と文字列でない名前を、終了コード1の検証失敗にすることを確かめる]
    #   処理: [1: リーグ一覧が一覧でないテンプレートを計画する; 2: テンプレート名が文字列でないテンプレートを計画する; 3: 分類と終了コードを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_malformed_template_shapes_exit_1(self) -> None:
        (self.tpl / "list_is_text.json").write_text('{"リーグ一覧": "x"}', encoding="utf-8")
        code, result = self.run_json("league-add", "C", "--template", "list_is_text")
        self.assertEqual((code, self.rules(result)), (1, ["invalid-data"]))
        (self.tpl / "name_is_number.json").write_text('{"テンプレート名": 5, "リーグ一覧": []}', encoding="utf-8")
        code, result = self.run_json("league-add", "C", "--template", "name_is_number")
        self.assertEqual((code, self.rules(result)), (1, ["invalid-data"]))

    # {
    #   責務: [test_dropped_items_refuse_save: 名前の無いリーグ項目と前後に空白のあるテンプレート名を、保存で消えるものとして拒否することを確かめる]
    #   処理: [1: 名前の無いリーグ項目があるテンプレートを計画する; 2: 前後に空白のある名前のテンプレートを計画する; 3: どちらも would-drop-keys で終了コード1になることを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_dropped_items_refuse_save(self) -> None:
        nameless = {"リーグ一覧": template_payload()["リーグ一覧"] + [{"表示色": "#FFFFFF"}], "トーナメント一覧": []}
        self.write_json(self.tpl / "nameless.json", nameless)
        code, result = self.run_json("league-add", "C", "--template", "nameless")
        self.assertEqual((code, self.rules(result)), (1, ["would-drop-keys"]))
        padded = {"テンプレート名": " 元 ", "リーグ一覧": template_payload()["リーグ一覧"], "トーナメント一覧": []}
        self.write_json(self.tpl / "padded.json", padded)
        code, result = self.run_json("league-add", "C", "--template", "padded")
        self.assertEqual((code, self.rules(result)), (1, ["would-drop-keys"]))

    # {
    #   責務: [test_read_failure_before_write_is_refused: 保存の直前にテンプレートを読めなくなったら保存せず、終了コード3にすることを確かめる]
    #   処理: [1: 規則を適用した直後だけ読込みを失敗させる; 2: 終了コード3と input-changed を比べる; 3: 元のファイルが変わらないことを確かめる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_read_failure_before_write_is_refused(self) -> None:
        original_apply = cli._apply_definition
        original_read = Path.read_bytes
        applied: list[bool] = []

        # {
        #   責務: [apply_then_mark: 規則の適用を本物のまま行い、適用が済んだ印を残す]
        #   処理: [1: 元の規則を呼ぶ; 2: 適用済みの印を付けて結果を返す]
        #   引数: [args: 規則へ渡す位置引数; kwargs: 規則へ渡す名前付き引数]
        #   戻り値: [Any: 元の規則の戻り値]
        # }
        def apply_then_mark(*args, **kwargs):
            result = original_apply(*args, **kwargs)
            applied.append(True)
            return result

        # {
        #   責務: [read_fails_after_apply: 適用後にだけ定義ファイルの読込みを失敗させ、それ以外は本物の読込みを使う]
        #   処理: [1: 適用済みで対象が定義ファイルなら OSError; 2: それ以外は元の読込みを返す]
        #   引数: [path_self: 読む対象のPath]
        #   戻り値: [bytes: ファイルの内容]
        # }
        def read_fails_after_apply(path_self):
            if applied and path_self == self.leagues:
                raise OSError("試験用の読込み失敗")
            return original_read(path_self)

        before = self.sha(self.leagues)
        with patch.object(cli, "_apply_definition", apply_then_mark), patch.object(Path, "read_bytes", read_fails_after_apply):
            code, result = self.run_json("league-add", "C", "--expect-sha256", before, "--write")
        self.assertEqual((code, self.rules(result)), (3, ["input-changed"]))
        self.assertEqual(self.sha(self.leagues), before)

    # {
    #   責務: [test_duplicate_target_id_refused: 複製先のIDが既に使われていれば、上書きせず終了コード2にすることを確かめる]
    #   処理: [1: 複製先になるIDのファイルを先に置く; 2: 同じIDを返すように差し替えて複製を --write する; 3: 分類と終了コードを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_duplicate_target_id_refused(self) -> None:
        self.write_json(self.tpl / "pre.json", template_payload("元"))
        fixed = uuid.UUID(int=1)
        (self.tpl / f"{fixed.hex}.json").write_text("{}", encoding="utf-8")
        with patch("scripts.tools.league_edit.uuid.uuid4", return_value=fixed):
            code, result = self.run_json(
                "template-duplicate",
                "複製",
                "--template",
                "pre",
                "--expect-sha256",
                self.sha(self.tpl / "pre.json"),
                "--write",
            )
        self.assertEqual((code, self.rules(result)), (2, ["target-exists"]))


class MissingNameAndRealFileTests(LeagueEditCliTestCase):
    # {
    #   責務: [MissingNameAndRealFileTests: テンプレート名のキーが無い標準・個別テンプレートと、配布中の実物の定義を、CLIが拒否せず扱えることを確かめる]
    #   フィールド: [root・leagues・tpl は LeagueEditCliTestCase と同じ（一時フォルダ）]
    # }

    # {
    #   責務: [test_nameless_standard_template_saves_with_game_name: テンプレート名の無い標準テンプレートで、計画は成功し保存後の名前がゲームの「標準テンプレート」になることを確かめる]
    #   処理: [1: 名前の無い標準テンプレートを置く; 2: 計画の終了コードと警告を見る; 3: 保存して名前を確かめる; 4: 変更の無い操作は書かないことを確かめる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_nameless_standard_template_saves_with_game_name(self) -> None:
        self.write_json(self.leagues, {"リーグ一覧": template_payload()["リーグ一覧"], "トーナメント一覧": []})
        before = self.sha(self.leagues)
        code, result = self.run_json("league-add", "試験リーグ")
        self.assertEqual((code, result["status"]), (0, "pass"))
        self.assertEqual(result["summary"]["name"], "標準テンプレート")
        self.assertIn("template-name-missing", [issue["rule"] for issue in result["warnings"]])
        code, result = self.run_json("team-remove", "team:none", "--league", "Aリーグ")
        self.assertEqual(code, 0)
        self.assertIn("変更はありません", result["summary"]["message"])
        self.assertEqual(self.sha(self.leagues), before)
        code, _result = self.run_json("league-add", "試験リーグ", "--expect-sha256", before, "--write")
        self.assertEqual(code, 0)
        saved = json.loads(self.leagues.read_text(encoding="utf-8"))
        self.assertEqual(saved["テンプレート名"], "標準テンプレート")
        self.assertIn("試験リーグ", [league["リーグ名"] for league in saved["リーグ一覧"]])

    # {
    #   責務: [test_nameless_individual_template_uses_its_id: テンプレート名の無い個別テンプレートで、名前がファイル名（テンプレートID）になることを確かめる]
    #   処理: [1: 名前の無い個別テンプレートを置く; 2: 計画の名前を見る; 3: 保存して名前を確かめる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_nameless_individual_template_uses_its_id(self) -> None:
        self.write_json(self.tpl / "solo.json", {"リーグ一覧": template_payload()["リーグ一覧"], "トーナメント一覧": []})
        code, result = self.run_json("league-add", "試験リーグ", "--template", "solo")
        self.assertEqual((code, result["summary"]["name"]), (0, "solo"))
        code, _result = self.run_json(
            "league-add", "試験リーグ", "--template", "solo", "--expect-sha256", self.sha(self.tpl / "solo.json"), "--write"
        )
        self.assertEqual(code, 0)
        saved = json.loads((self.tpl / "solo.json").read_text(encoding="utf-8"))
        self.assertEqual(saved["テンプレート名"], "solo")

    # {
    #   責務: [test_real_definition_plans_every_operation: 配布中の実物の定義（写し）で、列挙した全操作の計画が終了コード0になり、実物は変わらないことを確かめる]
    #   処理: [1: 実物を一時フォルダへ写す; 2: 全操作を計画で実行する; 3: 写しに --write も1回行う; 4: 実物のSHA-256が変わらないことを確かめる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_real_definition_plans_every_operation(self) -> None:
        real = PROJECT_ROOT / "leagues.json"
        real_before = hashlib.sha256(real.read_bytes()).hexdigest()
        self.leagues.write_bytes(real.read_bytes())
        real_payload = json.loads(self.leagues.read_text(encoding="utf-8"))
        members = [team for league in real_payload["リーグ一覧"] for team in league.get("所属チーム", [])]

        # {
        #   責務: [loader: 試験用のチームIDの一覧を返す（実物の所属チームと新しいチーム）]
        #   処理: [1: 所属チームを集め、新しいチームを足して並べる]
        #   引数: []
        #   戻り値: [list[str]: チームIDの一覧]
        # }
        def loader() -> list[str]:
            return sorted(set(members + ["team:new"]))

        operations = [
            ("league-add", "試験リーグ"),
            ("league-rename", "Aリーグ", "改Aリーグ"),
            ("league-delete", "Cリーグ"),
            ("tournament-add", "試験杯"),
            ("tournament-rename", "Aton", "改Aton"),
            ("tournament-delete", "Aton"),
            ("tournament-configure", "Aton", "--rank-limit", "4"),
            ("team-add", "team:new", "--league", "Cリーグ"),
            ("team-remove", members[0], "--league", "Aリーグ"),
            ("template-duplicate", "複製"),
        ]
        for argv in operations:
            with self.subTest(action=argv[0]):
                code, result = self.run_json(*argv, team_loader=loader)
                self.assertEqual((code, result["status"]), (0, "pass"), result["errors"])
        code, _result = self.run_json(
            "league-add", "試験リーグ", "--expect-sha256", self.sha(self.leagues), "--write", team_loader=loader
        )
        self.assertEqual(code, 0)
        self.assertEqual(hashlib.sha256(real.read_bytes()).hexdigest(), real_before)


if __name__ == "__main__":
    unittest.main()
