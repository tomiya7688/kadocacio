import copy
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts.league import league_definition_service, league_rules
from scripts.league.league_definition_checker import DefinitionChecker
from scripts.league.league_definition_service import (
    check_payload,
    describe_payload,
    discover_templates,
    find_entry,
)

ROOT = Path(__file__).resolve().parents[1]


def valid_payload() -> dict:
    return {
        "テンプレート名": "試験",
        "リーグ一覧": [
            {
                "リーグ名": "Aリーグ",
                "表示色": "#E35D5B",
                "開幕日": 14,
                "最終節日": 330,
                "上位リーグ": "",
                "所属チーム": ["team:a", "team:b"],
            },
            {
                "リーグ名": "Bリーグ",
                "表示色": "#4C83D1",
                "開幕日": 20,
                "最終節日": 300,
                "上位リーグ": "Aリーグ",
                "所属チーム": ["team:c"],
            },
        ],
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


def rules_of(problems) -> set[str]:
    return {problem.rule for problem in problems}


def check(payload: dict, team_ids=None) -> list:
    return check_payload(payload, template_id="試験", path="t.json", team_ids=team_ids)


class CheckPayloadTests(unittest.TestCase):
    def test_valid_payload_has_no_problems(self) -> None:
        self.assertEqual(check(valid_payload(), team_ids=frozenset({"team:a", "team:b", "team:c"})), [])

    def test_each_error_rule_is_reported_on_the_original_value(self) -> None:
        def with_league(**changes):
            payload = valid_payload()
            payload["リーグ一覧"][1].update(changes)
            return payload

        def replaced(key, value):
            payload = valid_payload()
            payload[key] = value
            return payload

        too_many = valid_payload()
        too_many["リーグ一覧"] = [{"リーグ名": f"L{i}"} for i in range(league_rules.MAX_LEAGUES + 1)]
        too_many_tournaments = valid_payload()
        too_many_tournaments["トーナメント一覧"] = [
            {"トーナメント名": f"T{i}", "対象リーグ": "Aリーグ"} for i in range(league_rules.MAX_TOURNAMENTS + 1)
        ]
        cases = {
            "leagues-missing": {k: v for k, v in valid_payload().items() if k != "リーグ一覧"},
            "leagues-empty": replaced("リーグ一覧", []),
            "invalid-type": replaced("リーグ一覧", {"x": 1}),
            "invalid-entry": replaced("リーグ一覧", ["文字列"]),
            "name-empty": with_league(リーグ名="  "),
            "name-forbidden-character": with_league(リーグ名="B|リーグ"),
            "duplicate-league-name": with_league(リーグ名="Aリーグ"),
            "name-conflict": replaced("トーナメント一覧", [{"トーナメント名": "Aリーグ", "対象リーグ": "Aリーグ"}]),
            "duplicate-tournament-name": replaced(
                "トーナメント一覧",
                [
                    {"トーナメント名": "杯", "対象リーグ": "Aリーグ"},
                    {"トーナメント名": "杯", "対象リーグ": "Aリーグ"},
                ],
            ),
            "upper-league-missing": with_league(上位リーグ="存在しない"),
            "upper-league-self": with_league(上位リーグ="Bリーグ"),
            "upper-league-cycle": replaced(
                "リーグ一覧",
                [
                    {"リーグ名": "A", "上位リーグ": "B"},
                    {"リーグ名": "B", "上位リーグ": "A"},
                ],
            ),
            "not-integer": with_league(開幕日="abc"),
            "date-out-of-range": with_league(開幕日=0),
            "date-order": with_league(開幕日=200, 最終節日=100),
            "team-duplicate": with_league(所属チーム=["team:c", "team:c"]),
            "participation-invalid": replaced(
                "トーナメント一覧",
                [
                    {"トーナメント名": "杯", "参加方式": "不明", "対象リーグ": "Aリーグ"},
                ],
            ),
            "source-league-none": replaced("トーナメント一覧", [{"トーナメント名": "杯", "対象リーグ": "無い"}]),
            "too-many-leagues": too_many,
            "too-many-tournaments": too_many_tournaments,
            "template-id-mismatch": {**valid_payload(), "テンプレートID": "別のID"},
        }
        for rule, payload in cases.items():
            with self.subTest(rule=rule):
                problems = check(payload, team_ids=frozenset({"team:a", "team:b", "team:c"}))
                errors = {problem.rule for problem in problems if problem.level == "error"}
                self.assertIn(rule, errors)

    def test_warning_only_payload_is_not_an_error(self) -> None:
        payload = valid_payload()
        payload.pop("テンプレート名")
        payload["リーグ一覧"][0]["表示色"] = "赤"
        payload["リーグ一覧"][1].pop("最終節日")
        payload["リーグ一覧"][1]["所属チーム"] = ["team:unknown"]
        payload["トーナメント一覧"][0]["対象リーグ一覧"] = ["Aリーグ", "無い"]
        payload["トーナメント一覧"][0]["前年順位上限"] = 0
        payload["トーナメント一覧"][0]["開始希望日"] = 9999
        long_name = "あ" * (league_rules.LEAGUE_NAME_MAX_LENGTH + 1)
        payload["リーグ一覧"][0]["リーグ名"] = long_name
        payload["リーグ一覧"][1]["上位リーグ"] = long_name
        payload["トーナメント一覧"][0]["対象リーグ一覧"] = [long_name, "無い"]
        problems = check(payload, team_ids=frozenset({"team:a", "team:b", "team:c"}))
        self.assertEqual(
            {problem.level for problem in problems},
            {"warning"},
        )
        self.assertTrue(
            {
                "template-name-missing",
                "color-invalid",
                "final-day-missing",
                "team-unknown",
                "source-league-missing",
                "rank-limit-clamped",
                "preferred-day-clamped",
                "name-too-long",
            }
            <= rules_of(problems)
        )

    def test_missing_optional_values_only_warn(self) -> None:
        payload = {"リーグ一覧": [{"リーグ名": "A"}]}
        problems = check(payload)
        self.assertEqual({problem.level for problem in problems}, {"warning"})
        self.assertTrue(
            {"start-day-missing", "final-day-missing", "color-missing", "template-name-missing"} <= rules_of(problems)
        )

    def test_late_dates_are_clamped_by_the_calendar_and_reported_as_warnings(self) -> None:
        playoff_min, _ = league_rules.playoff_day_bounds()
        payload = valid_payload()
        payload["リーグ一覧"][0]["最終節日"] = playoff_min
        payload["リーグ一覧"][0]["開幕日"] = playoff_min
        payload["トーナメント一覧"][0]["開始希望日"] = playoff_min
        problems = check(payload)
        self.assertIn("final-day-clamped", rules_of(problems))
        self.assertIn("start-day-clamped", rules_of(problems))
        self.assertIn("preferred-day-clamped", rules_of(problems))

    def test_team_ids_none_skips_team_existence_check(self) -> None:
        payload = valid_payload()
        payload["リーグ一覧"][0]["所属チーム"] = ["team:unknown"]
        self.assertNotIn("team-unknown", rules_of(check(payload, team_ids=None)))
        self.assertIn("team-unknown", rules_of(check(payload, team_ids=frozenset({"team:a"}))))

    def test_non_string_and_type_errors(self) -> None:
        payload = valid_payload()
        payload["リーグ一覧"][0]["所属チーム"] = "team:a"
        payload["リーグ一覧"][0]["上位リーグ"] = 3
        payload["リーグ一覧"][0]["開幕日"] = True
        payload["リーグ一覧"][0]["最終節日"] = 14.5
        payload["トーナメント一覧"][0]["対象リーグ一覧"] = "Aリーグ"
        payload["テンプレート名"] = 7
        problems = check(payload)
        self.assertTrue({"invalid-type", "not-integer", "name-empty"} <= rules_of(problems))

    def test_checker_keeps_problem_location_and_template_id(self) -> None:
        checker = DefinitionChecker("試験", None)
        problems = checker.check({"リーグ一覧": [{"リーグ名": "A", "上位リーグ": "無い"}]})
        missing = [problem for problem in problems if problem.rule == "upper-league-missing"]
        self.assertEqual(missing[0].location, "リーグ一覧[0].上位リーグ")
        self.assertEqual(missing[0].template_id, "試験")

    def test_non_string_upper_league_and_non_string_source_are_errors(self) -> None:
        payload = valid_payload()
        payload["トーナメント一覧"][0]["対象リーグ一覧"] = ["Aリーグ", 5]
        payload["リーグ一覧"][1]["上位リーグ"] = ["Aリーグ"]
        self.assertTrue({"invalid-type"} <= rules_of(check(payload)))

    def test_non_list_tournaments_is_an_error_and_missing_is_fine(self) -> None:
        payload = valid_payload()
        payload["トーナメント一覧"] = "杯"
        self.assertIn("invalid-type", rules_of(check(payload)))
        payload.pop("トーナメント一覧")
        self.assertEqual(check(payload), [])

    def test_invalid_tournament_entry_and_bad_rank_type(self) -> None:
        payload = valid_payload()
        payload["トーナメント一覧"] = ["文字列", {"トーナメント名": "杯", "対象リーグ": "Aリーグ", "前年順位上限": "多い"}]
        rules = rules_of(check(payload))
        self.assertTrue({"invalid-entry", "not-integer"} <= rules)

    def test_unnamed_tournament_is_an_error(self) -> None:
        payload = valid_payload()
        payload["トーナメント一覧"] = [{"対象リーグ": "Aリーグ"}]
        self.assertIn("name-empty", rules_of(check(payload)))

    def test_upper_league_chain_into_a_cycle_is_reported_for_the_chain(self) -> None:
        payload = {
            "リーグ一覧": [
                {"リーグ名": "A", "上位リーグ": "B"},
                {"リーグ名": "B", "上位リーグ": "C"},
                {"リーグ名": "C", "上位リーグ": "B"},
                {"リーグ名": "D", "上位リーグ": "A"},
            ]
        }
        problems = check(payload)
        cycle_locations = {problem.location for problem in problems if problem.rule == "upper-league-cycle"}
        # 循環の中のリーグだけでなく、循環へ入っていくリーグも、上位をたどって戻らないので誤りにする。
        self.assertEqual(cycle_locations, {f"リーグ一覧[{index}].上位リーグ" for index in range(4)})


class DiscoverTemplatesTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary.name)
        self.default_path = self.root / "leagues.json"
        self.template_dir = self.root / "league_templates"
        self.template_dir.mkdir()
        self.default_path.write_text(json.dumps(valid_payload(), ensure_ascii=False), encoding="utf-8")

    def tearDown(self) -> None:
        self.temporary.cleanup()

    def test_lists_default_then_files_in_name_order(self) -> None:
        (self.template_dir / "beta.json").write_text(json.dumps(valid_payload(), ensure_ascii=False), encoding="utf-8")
        (self.template_dir / "Alpha.json").write_text(json.dumps(valid_payload(), ensure_ascii=False), encoding="utf-8")
        entries, problems = discover_templates(self.default_path, self.template_dir)
        self.assertEqual([entry.template_id for entry in entries], ["default", "Alpha", "beta"])
        self.assertTrue(entries[0].is_default)
        self.assertEqual(problems, [])
        self.assertIsNotNone(find_entry(entries, "beta"))
        self.assertIsNone(find_entry(entries, "missing"))

    def test_missing_template_folder_lists_only_default(self) -> None:
        entries, problems = discover_templates(self.default_path, self.root / "none")
        self.assertEqual([entry.template_id for entry in entries], ["default"])
        self.assertEqual(problems, [])

    def test_unreadable_files_are_problems_not_silently_skipped(self) -> None:
        (self.template_dir / "broken.json").write_text("{", encoding="utf-8")
        (self.template_dir / "enc.json").write_bytes(b"\xff\xfe\x00")
        (self.template_dir / "list.json").write_text("[]", encoding="utf-8")
        (self.template_dir / "default.json").write_text("{}", encoding="utf-8")
        (self.template_dir / "a b.json").write_text("{}", encoding="utf-8")
        entries, problems = discover_templates(self.default_path, self.template_dir)
        rules = {(problem.template_id, problem.rule) for problem in problems}
        self.assertIn(("broken", "invalid-json"), rules)
        self.assertIn(("enc", "invalid-encoding"), rules)
        self.assertIn(("list", "invalid-data"), rules)
        self.assertIn(("default", "template-id-reserved"), rules)
        self.assertIn(("a b", "template-id-invalid"), rules)
        self.assertTrue(all(problem.level == "error" for problem in problems))
        self.assertIn("broken", [entry.template_id for entry in entries])
        self.assertIsNone(find_entry(entries, "broken").payload)

    def test_missing_default_file_is_an_io_error_and_keeps_the_default_entry(self) -> None:
        self.default_path.unlink()
        entries, problems = discover_templates(self.default_path, self.template_dir)
        self.assertEqual(problems[0].rule, "io-error")
        self.assertIsNone(entries[0].payload)

    def test_unreadable_template_folder_is_a_problem_and_keeps_the_default(self) -> None:
        with patch.object(Path, "glob", side_effect=PermissionError("試験")):
            entries, problems = discover_templates(self.default_path, self.template_dir)
        self.assertEqual([entry.template_id for entry in entries], ["default"])
        self.assertEqual([problem.rule for problem in problems], ["io-error"])

    def test_file_id_mismatch_is_reported_by_the_checker(self) -> None:
        payload = valid_payload()
        payload["テンプレートID"] = "other"
        (self.template_dir / "mine.json").write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
        entries, _ = discover_templates(self.default_path, self.template_dir)
        entry = find_entry(entries, "mine")
        self.assertIn(
            "template-id-mismatch", rules_of(check_payload(entry.payload, template_id="mine", path="x", team_ids=None))
        )


class DescribePayloadTests(unittest.TestCase):
    def test_describe_counts_teams_and_lists_them_only_when_asked(self) -> None:
        payload = valid_payload()
        brief = describe_payload("試験", payload, include_teams=False)
        self.assertEqual(brief["リーグ"][0]["所属チーム数"], 2)
        self.assertNotIn("所属チーム", brief["リーグ"][0])
        full = describe_payload("試験", payload, include_teams=True)
        self.assertEqual(full["リーグ"][0]["所属チーム"], ["team:a", "team:b"])
        self.assertEqual(full["トーナメント"][0]["対象リーグ一覧"], ["Aリーグ"])
        self.assertEqual(full["リーグ"][1]["上位リーグ"], "Aリーグ")

    def test_describe_handles_missing_values_and_default_name(self) -> None:
        described = describe_payload(
            "default",
            {"リーグ一覧": ["x", {"リーグ名": "A", "所属チーム": "x"}], "トーナメント一覧": ["y"]},
            include_teams=False,
        )
        self.assertEqual(described["テンプレート名"], "標準テンプレート")
        self.assertEqual(
            described["リーグ"], [{"リーグ名": "A", "開幕日": None, "最終節日": None, "上位リーグ": "", "所属チーム数": 0}]
        )
        self.assertEqual(described["トーナメント"], [])


class PurityTests(unittest.TestCase):
    def test_service_does_not_import_pygame(self) -> None:
        result = subprocess.run(
            [
                sys.executable,
                "-c",
                "import sys; import scripts.league.league_definition_service as s; print('pygame' in sys.modules)",
            ],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertEqual(result.stdout.strip(), "False")

    def test_checker_does_not_mutate_the_input(self) -> None:
        payload = valid_payload()
        original = copy.deepcopy(payload)
        check(payload, team_ids=frozenset({"team:a"}))
        self.assertEqual(payload, original)


class SharedRuleTests(unittest.TestCase):
    def test_start_day_key_prefers_the_current_key_and_falls_back_to_the_legacy_one(self) -> None:
        from scripts.league import league_rules

        self.assertEqual(league_rules.start_day_key({"開幕日": 1, "開始日": 2}), "開幕日")
        self.assertEqual(league_rules.start_day_key({"開始日": 2}), "開始日")
        self.assertIsNone(league_rules.start_day_key({}))

    def test_tournament_sources_follow_the_game_reading(self) -> None:
        from scripts.league import league_rules

        self.assertEqual(league_rules.tournament_sources({"対象リーグ一覧": ["A", "B"]}), ["A", "B"])
        self.assertEqual(league_rules.tournament_sources({"対象リーグ": "A"}), ["A"])
        self.assertEqual(league_rules.tournament_sources({"対象リーグ一覧": [], "対象リーグ": "A"}), ["A"])
        self.assertEqual(league_rules.tournament_sources({"対象リーグ一覧": 5}), [""])

    def test_read_failure_classifies_deep_nesting_as_invalid_data(self) -> None:
        rule, _ = league_definition_service.read_failure(RecursionError("深い"))
        self.assertEqual(rule, "invalid-data")


if __name__ == "__main__":
    unittest.main()
