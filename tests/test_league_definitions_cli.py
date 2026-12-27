import contextlib
import hashlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts.core.paths import LEAGUE_TEMPLATE_DIR, PROJECT_ROOT
from scripts.league import league_definition_service
from scripts.tools import league_definitions as cli

TEAM_IDS = ["team:a", "team:b", "team:c"]


def definition(name: str = "試験", teams: list[str] | None = None) -> dict:
    return {
        "テンプレート名": name,
        "リーグ一覧": [
            {
                "リーグ名": "Aリーグ",
                "表示色": "#E35D5B",
                "開幕日": 14,
                "最終節日": 330,
                "上位リーグ": "",
                "所属チーム": teams if teams is not None else ["team:a", "team:b"],
            },
            {
                "リーグ名": "Bリーグ",
                "表示色": "#4C83D1",
                "開幕日": 14,
                "最終節日": 330,
                "上位リーグ": "Aリーグ",
                "所属チーム": ["team:c"],
            },
        ],
        "トーナメント一覧": [
            {
                "トーナメント名": "杯",
                "表示色": "#D87C3F",
                "参加方式": "前年順位",
                "対象リーグ": "Aリーグ",
                "対象リーグ一覧": ["Aリーグ", "Bリーグ"],
                "前年順位上限": 4,
                "開始希望日": 40,
            }
        ],
    }


class CliCase(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary.name)
        self.leagues = self.root / "leagues.json"
        self.templates = self.root / "league_templates"
        self.templates.mkdir()
        self.leagues.write_text(json.dumps(definition("標準"), ensure_ascii=False), encoding="utf-8")

    def tearDown(self) -> None:
        self.temporary.cleanup()

    def write_template(self, template_id: str, payload: dict) -> None:
        (self.templates / f"{template_id}.json").write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")

    def run_cli(self, *argv: str, teams=TEAM_IDS) -> tuple[int, str, str]:
        out, err = io.StringIO(), io.StringIO()

        def loader():
            if isinstance(teams, Exception):
                raise teams
            return list(teams)

        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = cli.main(
                list(argv),
                leagues_path=self.leagues,
                template_dir=self.templates,
                team_loader=loader,
            )
        return code, out.getvalue(), err.getvalue()

    def run_json(self, *argv: str, teams=TEAM_IDS) -> tuple[int, dict]:
        code, out, _ = self.run_cli(*argv, "--json", teams=teams)
        return code, json.loads(out)

    def snapshot(self) -> dict[str, str]:
        return {
            str(path.relative_to(self.root)): hashlib.sha256(path.read_bytes()).hexdigest()
            for path in sorted(self.root.rglob("*"))
            if path.is_file()
        }


class ListTests(CliCase):
    def test_list_json_has_the_fixed_six_keys_and_counts(self) -> None:
        self.write_template("alpha", definition("アルファ"))
        code, payload = self.run_json("list")
        self.assertEqual(code, 0)
        self.assertEqual(set(payload), {"status", "command", "summary", "warnings", "errors", "artifacts"})
        self.assertEqual(payload["status"], "pass")
        self.assertEqual(payload["command"], "league_definitions list")
        rows = payload["summary"]["templates"]
        self.assertEqual([row["id"] for row in rows], ["default", "alpha"])
        self.assertTrue(rows[0]["is_default"])
        self.assertEqual((rows[1]["leagues"], rows[1]["tournaments"]), (2, 1))
        self.assertEqual(payload["artifacts"], [])

    def test_list_text_prints_one_line_per_template(self) -> None:
        self.write_template("alpha", definition("アルファ"))
        code, out, err = self.run_cli("list")
        self.assertEqual(code, 0)
        self.assertIn("テンプレートを2件見つけました", out.splitlines()[0])
        self.assertIn("alpha\tアルファ\t個別\tリーグ2件\tトーナメント1件", out)
        self.assertEqual(err, "")

    def test_unreadable_file_is_listed_as_an_error_and_fails(self) -> None:
        (self.templates / "broken.json").write_text("{", encoding="utf-8")
        code, payload = self.run_json("list")
        self.assertEqual(code, 1)
        self.assertEqual(payload["status"], "fail")
        self.assertEqual(payload["errors"][0]["rule"], "invalid-json")
        self.assertEqual(payload["errors"][0]["target"], "file")

    def test_unreadable_file_text_goes_to_stderr(self) -> None:
        (self.templates / "broken.json").write_text("{", encoding="utf-8")
        code, out, err = self.run_cli("list")
        self.assertEqual(code, 1)
        self.assertIn("エラー: [invalid-json]", err)
        self.assertNotIn("エラー", out)

    def test_missing_template_folder_is_fine(self) -> None:
        self.templates.rmdir()
        code, payload = self.run_json("list")
        self.assertEqual(code, 0)
        self.assertEqual(len(payload["summary"]["templates"]), 1)


class ShowTests(CliCase):
    def test_show_json_summarises_leagues_and_tournaments_without_team_ids(self) -> None:
        self.write_template("alpha", definition("アルファ"))
        code, payload = self.run_json("show", "alpha")
        self.assertEqual(code, 0)
        template = payload["summary"]["template"]
        self.assertEqual(template["テンプレートID"], "alpha")
        self.assertEqual(template["リーグ"][0]["所属チーム数"], 2)
        self.assertNotIn("所属チーム", template["リーグ"][0])
        self.assertEqual(template["トーナメント"][0]["対象リーグ一覧"], ["Aリーグ", "Bリーグ"])

    def test_show_with_teams_lists_the_ids(self) -> None:
        code, out, _ = self.run_cli("show", "default", "--teams")
        self.assertEqual(code, 0)
        self.assertIn("      team:a", out)
        self.assertIn("テンプレート名: 標準", out)
        code, payload = self.run_json("show", "default", "--teams")
        self.assertEqual(payload["summary"]["template"]["リーグ"][0]["所属チーム"], ["team:a", "team:b"])

    def test_show_text_marks_missing_values_as_unset(self) -> None:
        self.write_template("sparse", {"リーグ一覧": [{"リーグ名": "A"}]})
        code, out, _ = self.run_cli("show", "sparse")
        self.assertEqual(code, 0)
        self.assertIn("A: 開幕日 未設定・最終節日 未設定・上位リーグ なし・所属チーム 0件", out)

    def test_show_unknown_id_is_a_usage_error(self) -> None:
        code, payload = self.run_json("show", "missing")
        self.assertEqual(code, 2)
        self.assertEqual(payload["errors"][0]["rule"], "unknown-template")

    def test_show_unreadable_template_fails_without_a_template_body(self) -> None:
        (self.templates / "broken.json").write_text("[]", encoding="utf-8")
        code, payload = self.run_json("show", "broken")
        self.assertEqual(code, 1)
        self.assertIsNone(payload["summary"]["template"])
        self.assertEqual(payload["errors"][0]["rule"], "invalid-data")

    def test_show_reports_content_problems_as_errors(self) -> None:
        bad = definition("悪い")
        bad["リーグ一覧"][1]["上位リーグ"] = "無い"
        self.write_template("bad", bad)
        code, payload = self.run_json("show", "bad")
        self.assertEqual(code, 1)
        self.assertIn("upper-league-missing", {item["rule"] for item in payload["errors"]})

    def test_show_warning_only_template_succeeds_and_prints_warnings(self) -> None:
        self.write_template("warn", {"リーグ一覧": [{"リーグ名": "A", "開幕日": 14, "最終節日": 330, "表示色": "赤"}]})
        code, out, _ = self.run_cli("show", "warn")
        self.assertEqual(code, 0)
        self.assertIn("警告: [color-invalid]", out)


class ValidateTests(CliCase):
    def test_validate_all_passes_with_only_warnings(self) -> None:
        self.write_template("warn", {"リーグ一覧": [{"リーグ名": "A", "表示色": "赤"}]})
        code, payload = self.run_json("validate")
        self.assertEqual(code, 0)
        self.assertEqual(payload["status"], "pass")
        self.assertEqual(payload["summary"]["per_template"]["warn"]["warnings"], payload["summary"]["warnings"])
        self.assertTrue(payload["warnings"])

    def test_validate_selected_ids_only_checks_those(self) -> None:
        self.write_template("ok", definition("良い"))
        self.write_template("bad", {"リーグ一覧": []})
        code, payload = self.run_json("validate", "ok")
        self.assertEqual(code, 0)
        self.assertEqual(payload["summary"]["checked"], ["ok"])
        code, payload = self.run_json("validate", "bad")
        self.assertEqual(code, 1)
        self.assertEqual(payload["errors"][0]["rule"], "leagues-empty")

    def test_validate_all_reports_unreadable_and_reserved_files(self) -> None:
        (self.templates / "broken.json").write_text("{", encoding="utf-8")
        (self.templates / "default.json").write_text("{}", encoding="utf-8")
        code, payload = self.run_json("validate")
        self.assertEqual(code, 1)
        rules = {item["rule"] for item in payload["errors"]}
        self.assertTrue({"invalid-json", "template-id-reserved"} <= rules)

    def test_validate_selected_ignores_problems_of_other_templates(self) -> None:
        (self.templates / "broken.json").write_text("{", encoding="utf-8")
        code, payload = self.run_json("validate", "default")
        self.assertEqual(code, 0)
        self.assertEqual(payload["errors"], [])

    def test_missing_default_file_is_an_execution_failure(self) -> None:
        self.leagues.unlink()
        code, payload = self.run_json("validate")
        self.assertEqual(code, 3)
        self.assertEqual(payload["status"], "fail")
        self.assertEqual(payload["errors"][0]["rule"], "io-error")

    def test_validate_text_prints_per_template_counts(self) -> None:
        code, out, _ = self.run_cli("validate")
        self.assertEqual(code, 0)
        self.assertIn("default: 誤り0件・注意", out)
        self.assertIn("誤り 0件・注意", out)

    def test_validate_text_errors_go_to_stderr(self) -> None:
        self.write_template("bad", {"リーグ一覧": []})
        code, out, err = self.run_cli("validate", "bad")
        self.assertEqual(code, 1)
        self.assertIn("エラー: [leagues-empty]", err)
        self.assertIn("誤りがあります", out)

    def test_team_catalog_failure_is_reported_as_a_warning(self) -> None:
        code, payload = self.run_json("validate", "default", teams=OSError("denied"))
        self.assertEqual(code, 0)
        self.assertIn("team-catalog-unavailable", {item["rule"] for item in payload["warnings"]})

    def test_unknown_team_is_a_warning_and_the_known_list_is_used(self) -> None:
        code, payload = self.run_json("validate", "default", teams=["team:a"])
        self.assertEqual(code, 0)
        self.assertIn("team-unknown", {item["rule"] for item in payload["warnings"]})

    def test_empty_catalog_is_handled(self) -> None:
        code, payload = self.run_json("validate", teams=[])
        self.assertEqual(code, 0)
        self.assertEqual(payload["status"], "pass")


class UsageTests(CliCase):
    def assert_usage(self, *argv: str) -> None:
        code, payload = self.run_json(*argv)
        self.assertEqual(code, 2, argv)
        self.assertEqual(payload["status"], "fail")
        self.assertEqual(payload["errors"][0]["target"], "argument")

    def test_list_with_arguments_is_refused(self) -> None:
        self.assert_usage("list", "default")
        self.assert_usage("list", "--teams")

    def test_show_needs_exactly_one_id(self) -> None:
        self.assert_usage("show")
        self.assert_usage("show", "default", "default")

    def test_teams_is_only_for_show(self) -> None:
        self.assert_usage("validate", "--teams")

    def test_traversal_ids_are_refused_before_any_file_is_read(self) -> None:
        outside = self.root / "outside.json"
        outside.write_text(json.dumps(definition("外"), ensure_ascii=False), encoding="utf-8")
        for template_id in ("../outside", "..\\outside", "sub/x", "a b", ""):
            with (
                self.subTest(template_id=template_id),
                patch.object(league_definition_service, "_read_payload", side_effect=AssertionError("read")) as reader,
                patch.object(cli, "discover_templates", side_effect=AssertionError("scan")) as scan,
            ):
                code, payload = self.run_json("show", template_id)
                self.assertEqual(code, 2)
                self.assertEqual(payload["errors"][0]["rule"], "invalid-template-id")
                self.assertFalse(reader.called)
                self.assertFalse(scan.called)

    def test_text_usage_error_goes_to_stderr(self) -> None:
        code, out, err = self.run_cli("show", "../x")
        self.assertEqual(code, 2)
        self.assertIn("エラー: [invalid-template-id]", err)
        self.assertIn("引数に誤りがあります", out)

    def test_argparse_error_is_json_when_requested(self) -> None:
        code, out, _ = self.run_cli("show", "default", "extra", "--json")
        self.assertEqual(code, 2)
        payload = json.loads(out)
        self.assertEqual(payload["errors"][0]["rule"], "invalid-usage")
        self.assertEqual(payload["status"], "fail")

    def test_unknown_action_is_an_argparse_error(self) -> None:
        with self.assertRaises(SystemExit) as raised:
            self.run_cli("delete")
        self.assertEqual(raised.exception.code, 2)

    def test_help_prints_and_exits_zero(self) -> None:
        out = io.StringIO()
        with contextlib.redirect_stdout(out), self.assertRaises(SystemExit) as raised:
            cli.main(["--help"], leagues_path=self.leagues, template_dir=self.templates, team_loader=list)
        self.assertEqual(raised.exception.code, 0)
        self.assertIn("テンプレート", out.getvalue())


class SafetyTests(CliCase):
    def test_no_action_changes_any_file(self) -> None:
        self.write_template("ok", definition("良い"))
        (self.templates / "broken.json").write_text("{", encoding="utf-8")
        before = self.snapshot()
        for argv in (("list",), ("show", "ok", "--teams"), ("validate",), ("validate", "broken")):
            self.run_cli(*argv, "--json")
            self.assertEqual(self.snapshot(), before, argv)

    def test_real_project_definitions_are_read_without_being_changed(self) -> None:
        # 実データへの検査は読むだけであり、リーグ定義と個別テンプレートのファイルが変わらないことを確かめる。
        real_files = [cli.DEFAULT_LEAGUES_PATH, *sorted(LEAGUE_TEMPLATE_DIR.glob("*.json"))]
        before = {path: hashlib.sha256(path.read_bytes()).hexdigest() for path in real_files if path.exists()}
        for argv in (["list"], ["validate"]):
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                cli.main([*argv, "--json"], team_loader=list)
        after = {path: hashlib.sha256(path.read_bytes()).hexdigest() for path in before}
        self.assertEqual(before, after)
        self.assertIn(cli.DEFAULT_LEAGUES_PATH, before)

    def test_default_paths_point_at_the_project_definitions(self) -> None:
        # league_manager.LEAGUES_PATH は試験の設定で一時フォルダへ差し替えられるため、比べずに実際の場所を確かめる。
        self.assertEqual(cli.DEFAULT_LEAGUES_PATH, PROJECT_ROOT / "leagues.json")

    def test_console_stream_setup_does_not_break_the_json_output(self) -> None:
        code, payload = self.run_json("list")
        self.assertEqual(code, 0)
        self.assertEqual(payload["status"], "pass")


ODD_VALUES = [5, "文字", None, {"a": 1}, [1, 2], True, 1.5]
LEAGUE_FIELDS = ["リーグ名", "表示色", "開幕日", "最終節日", "上位リーグ", "所属チーム", "開始日"]
TOURNAMENT_FIELDS = [
    "トーナメント名",
    "表示色",
    "参加方式",
    "対象リーグ",
    "対象リーグ一覧",
    "開始希望日",
    "前年順位上限",
]


class OddValueTests(CliCase):
    """どんな型の値が入っても、CLIは例外で落ちず、問題と終了コードで報告することを確かめる。"""

    def assert_no_crash(self, payload: dict) -> None:
        self.write_template("odd", payload)
        for argv in (["list"], ["show", "odd"], ["validate"], ["validate", "odd"]):
            for json_mode in (False, True):
                with self.subTest(argv=argv, json_mode=json_mode):
                    extra = ["--json"] if json_mode else []
                    code, out, err = self.run_cli(*argv, *extra)
                    self.assertIn(code, (0, 1))
                    if not json_mode:
                        self.assertNotIn("None", out + err)
                    if json_mode:
                        parsed = json.loads(out)
                        self.assertNotIn("check-failed", [item["rule"] for item in parsed["errors"]])

    def test_every_league_field_accepts_odd_values(self) -> None:
        for field in LEAGUE_FIELDS:
            for value in ODD_VALUES:
                with self.subTest(field=field, value=value):
                    payload = definition("奇妙")
                    payload["リーグ一覧"][0][field] = value
                    self.assert_no_crash(payload)

    def test_every_tournament_field_accepts_odd_values(self) -> None:
        for field in TOURNAMENT_FIELDS:
            for value in ODD_VALUES:
                with self.subTest(field=field, value=value):
                    payload = definition("奇妙")
                    payload["トーナメント一覧"][0][field] = value
                    self.assert_no_crash(payload)

    def test_top_level_fields_accept_odd_values(self) -> None:
        for field in ("リーグ一覧", "トーナメント一覧", "テンプレート名"):
            for value in ODD_VALUES:
                with self.subTest(field=field, value=value):
                    payload = definition("奇妙")
                    payload[field] = value
                    self.assert_no_crash(payload)

    def test_non_list_leagues_show_is_a_problem_with_exit_one(self) -> None:
        self.write_template("odd", {"リーグ一覧": 5})
        code, _, err = self.run_cli("show", "odd")
        self.assertEqual(code, 1)
        self.assertIn("invalid-type", err)
        code, payload = self.run_json("show", "odd")
        self.assertEqual(code, 1)
        self.assertEqual(payload["errors"][0]["rule"], "invalid-type")

    def test_list_shows_unknown_counts_in_japanese_not_none(self) -> None:
        self.write_template("odd", {"リーグ一覧": 5, "トーナメント一覧": "文字"})
        code, out, _ = self.run_cli("list")
        self.assertEqual(code, 0)
        self.assertIn("リーグ不明", out)
        self.assertIn("トーナメント不明", out)
        self.assertNotIn("None", out)
        _, payload = self.run_json("list")
        row = next(row for row in payload["summary"]["templates"] if row["id"] == "odd")
        self.assertIsNone(row["leagues"])
        self.assertIsNone(row["tournaments"])

    def test_non_list_sources_show_does_not_crash(self) -> None:
        self.write_template(
            "odd",
            {"リーグ一覧": [{"リーグ名": "A"}], "トーナメント一覧": [{"トーナメント名": "T", "対象リーグ一覧": 5}]},
        )
        code, out, _ = self.run_cli("show", "odd")
        self.assertEqual(code, 1)
        self.assertIn("トーナメント:", out)


class DisplayFixTests(CliCase):
    def test_show_uses_legacy_source_key_when_plural_list_is_missing(self) -> None:
        self.write_template(
            "legacy",
            {
                "テンプレート名": "旧",
                "リーグ一覧": [{"リーグ名": "A", "開幕日": 14, "最終節日": 330, "上位リーグ": ""}],
                "トーナメント一覧": [{"トーナメント名": "T", "参加方式": "リーグ全体", "対象リーグ": "A"}],
            },
        )
        _, out, _ = self.run_cli("show", "legacy")
        self.assertIn("対象 A", out)
        self.assertIn("・対象 A・", out)
        _, payload = self.run_json("show", "legacy")
        self.assertEqual(payload["summary"]["template"]["トーナメント"][0]["対象リーグ一覧"], ["A"])

    def test_legacy_start_day_key_is_checked_and_warned_not_reported_as_missing(self) -> None:
        payload = definition("旧")
        league = payload["リーグ一覧"][0]
        del league["開幕日"]
        league["開始日"] = 14
        self.write_template("legacy", payload)
        code, parsed = self.run_json("validate", "legacy")
        self.assertEqual(code, 0)
        rules = [item["rule"] for item in parsed["warnings"]]
        self.assertIn("start-day-legacy", rules)
        self.assertNotIn("start-day-missing", rules)
        code, shown = self.run_json("show", "legacy")
        self.assertEqual(shown["summary"]["template"]["リーグ"][0]["開幕日"], 14)

    def test_legacy_start_day_value_is_checked_for_range(self) -> None:
        payload = definition("旧")
        league = payload["リーグ一覧"][0]
        del league["開幕日"]
        league["開始日"] = 999
        self.write_template("legacy", payload)
        code, parsed = self.run_json("validate", "legacy")
        self.assertEqual(code, 1)
        self.assertIn("date-out-of-range", [item["rule"] for item in parsed["errors"]])

    def test_missing_both_start_days_still_warns_with_default_wording(self) -> None:
        payload = definition("欠け")
        del payload["リーグ一覧"][0]["開幕日"]
        self.write_template("missing", payload)
        code, parsed = self.run_json("validate", "missing")
        self.assertEqual(code, 0)
        self.assertIn("start-day-missing", [item["rule"] for item in parsed["warnings"]])

    def test_default_template_without_name_has_one_display_name_everywhere(self) -> None:
        payload = definition("")
        del payload["テンプレート名"]
        self.leagues.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
        _, listed = self.run_json("list")
        default_row = next(row for row in listed["summary"]["templates"] if row["id"] == "default")
        self.assertEqual(default_row["name"], "標準テンプレート")
        _, shown = self.run_json("show", "default")
        self.assertEqual(shown["summary"]["template"]["テンプレート名"], "標準テンプレート")

    def test_individual_template_without_name_uses_its_id_in_list_and_show(self) -> None:
        payload = definition("")
        del payload["テンプレート名"]
        self.write_template("only", payload)
        _, listed = self.run_json("list")
        row = next(row for row in listed["summary"]["templates"] if row["id"] == "only")
        self.assertEqual(row["name"], "only")
        _, shown = self.run_json("show", "only")
        self.assertEqual(shown["summary"]["template"]["テンプレート名"], "only")

    def test_deeply_nested_file_is_reported_as_unreadable_not_a_crash(self) -> None:
        (self.templates / "deep.json").write_text("[" * 200000, encoding="utf-8")
        code, parsed = self.run_json("validate")
        self.assertEqual(code, 1)
        self.assertIn("deep", [item["path"].split("\\")[-1].split(".")[0] for item in parsed["errors"]])

    def test_unexpected_checker_failure_becomes_a_check_failed_error(self) -> None:
        self.write_template("boom", definition("爆発"))
        with patch.object(league_definition_service.DefinitionChecker, "check", side_effect=RuntimeError("試験")):
            code, parsed = self.run_json("validate", "boom")
        self.assertEqual(code, 1)
        self.assertEqual(parsed["errors"][0]["rule"], "check-failed")


if __name__ == "__main__":
    unittest.main()
