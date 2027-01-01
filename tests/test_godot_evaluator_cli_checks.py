"""Godot評価CLIと再現確認CLIの起動検査が、正常・入力誤り・上書き防止・注意表示の各分岐を通ることを検査する。"""

import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from scripts.tools import godot_evaluator_cli_checks as module
from scripts.tools import godot_match_repro_fixture
from scripts.tools import godot_runner

ENGINE = Path("/engine")
PROJECT = Path("/project")


def _fake_ai_cli(args: list[str]) -> tuple[int, str, str]:
    """評価CLIの応答を模した値を返し、実行のたびに --output-dir へ別名のJSONを一つ書く。"""
    if "--dry-run" in args:
        return 0, json.dumps({"summary": {"kind": "planned"}}), ""
    if "--values" in args and "6000" in args:
        return 2, json.dumps({"errors": [{"rule": "invalid-value"}]}), ""
    output_dir = Path(args[args.index("--output-dir") + 1])
    (output_dir / f"ai_evaluation_{len(list(output_dir.glob('ai_evaluation_*.json'))) + 1}.json").write_text(
        "{}", encoding="utf-8"
    )
    if "--processes" in args:
        return 0, json.dumps({"summary": {"process_count": 2, "measured_matches": 2}}), ""
    if "--wall-seconds" in args:
        return 0, json.dumps({"summary": {"truncated_matches": 2}}), ""
    return 0, json.dumps({"summary": {"measured_matches": 2}}), ""


class HelperTests(unittest.TestCase):
    """_json_from_output・_digest・_expect_case の正常系と失敗系を確認する。"""

    def test_json_from_output_skips_the_banner(self) -> None:
        """_json_from_output が版表示の後ろのJSONを読むことを確認する。"""
        self.assertEqual({"a": 1}, module._json_from_output('Godot Engine v4.7.2\n{"a": 1}\n'))

    def test_digest_changes_with_content(self) -> None:
        """_digest が内容の違いを区別することを確認する。"""
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "f.json"
            path.write_text("1", encoding="utf-8")
            first = module._digest(path)
            path.write_text("2", encoding="utf-8")
            self.assertNotEqual(first, module._digest(path))

    def test_expect_case_counts_mismatch_and_prints(self) -> None:
        """_expect_case が終了コードまたは条件が違うとき1を返し、合うとき0を返すことを確認する。"""
        with mock.patch("builtins.print") as printed:
            self.assertEqual(0, module._expect_case("名前", 0, 0, True))
            self.assertEqual(1, module._expect_case("名前", 1, 0, True, "詳細"))
            self.assertEqual(1, module._expect_case("名前", 0, 0, False))
        self.assertEqual(2, printed.call_count)


class RunTests(unittest.TestCase):
    """_run と二つの起動検査の正常系・失敗系を確認する。"""

    def test_run_passes_arguments_to_subprocess(self) -> None:
        """_run が共通の起動コマンドで一度だけ実行し、終了コードと出力を返すことを確認する。"""
        done = subprocess.CompletedProcess(args=[], returncode=3, stdout="out", stderr="err")
        with mock.patch.object(module.subprocess, "run", return_value=done) as run:
            result = module._run(ENGINE, PROJECT, 5.0, "res://x.gd", ["--json"])
        self.assertEqual((3, "out", "err"), result)
        command = run.call_args.args[0]
        self.assertIn("--script", command)
        self.assertEqual("res://x.gd", command[command.index("--script") + 1])

    def test_ai_checks_pass_with_a_cli_that_behaves(self) -> None:
        """評価CLIの起動検査が、正常な応答と保存の上書き防止で失敗0件になることを確認する。"""
        with mock.patch.object(module, "_run", side_effect=lambda engine, project, timeout, script, args: _fake_ai_cli(args)):
            self.assertEqual(0, module.run_ai_evaluator_cli_checks(ENGINE, PROJECT, 5.0))

    def test_ai_checks_count_failures_when_the_cli_misbehaves(self) -> None:
        """評価CLIが何も書かず応答も誤っていれば、失敗として1を返すことを確認する。"""
        with mock.patch.object(module, "_run", return_value=(1, "", "")):
            self.assertEqual(1, module.run_ai_evaluator_cli_checks(ENGINE, PROJECT, 5.0))

    def test_ai_checks_flag_missing_summary_and_digest(self) -> None:
        """評価CLIが正常の終了コードでも要約と保存が欠けていれば失敗になることを確認する。"""
        with (
            mock.patch.object(module, "_run", return_value=(0, "{}", "")),
            mock.patch.object(module, "_json_from_output", return_value={}),
        ):
            self.assertEqual(1, module.run_ai_evaluator_cli_checks(ENGINE, PROJECT, 5.0))

    def test_repro_checks_pass_with_a_cli_that_behaves(self) -> None:
        """再現確認CLIの起動検査が、正常な入力の保存と報告の上書き防止で失敗0件になることを確認する。"""
        record = godot_match_repro_fixture._base_record()

        def fake(engine, project, timeout, script, args):
            if "--save-input" in args:
                Path(args[args.index("--save-input") + 1]).write_text(json.dumps(record), encoding="utf-8")
                return 0, json.dumps({"same_state": True, "headless_repeat_same": True}), ""
            if "--venue" in args:
                return 2, "", "エラー: 会場\n"
            if "--save-report" in args:
                path = Path(args[args.index("--save-report") + 1])
                if path.exists():
                    return 2, "", "Already exists"
                path.write_text("report", encoding="utf-8")
                return 0, "", ""
            return 1, "", ""

        with mock.patch.object(module, "_run", side_effect=fake):
            self.assertEqual(0, module.run_match_repro_cli_checks(ENGINE, PROJECT, 5.0))

    def test_repro_checks_flag_an_unreadable_input(self) -> None:
        """入力が保存されず読めない時は、失敗として1を返すことを確認する。"""
        corrupt = {"format": "kadocalcio.match-repro-input", "version": 1}

        def fake(engine, project, timeout, script, args):
            if "--save-input" in args:
                Path(args[args.index("--save-input") + 1]).write_text(json.dumps(corrupt), encoding="utf-8")
                return 0, json.dumps({"same_state": True, "headless_repeat_same": True}), ""
            return 1, "", ""

        with mock.patch.object(module, "_run", side_effect=fake):
            self.assertEqual(1, module.run_match_repro_cli_checks(ENGINE, PROJECT, 5.0))

    def test_repro_checks_flag_missing_input_file(self) -> None:
        """入力の保存先が作られなければ、失敗として1を返すことを確認する。"""
        with mock.patch.object(module, "_run", return_value=(1, "", "")):
            self.assertEqual(1, module.run_match_repro_cli_checks(ENGINE, PROJECT, 5.0))


class RunnerWrapperTests(unittest.TestCase):
    """godot_runner の二つの検査の関数が、Godot本体の検査の結果に応じてCLIの検査へ進むかを確認する。"""

    def test_ai_wrapper_stops_when_the_script_check_fails(self) -> None:
        """評価の本体の検査が失敗すればCLIの検査へ進まず、その終了コードを返すことを確認する。"""
        with (
            mock.patch.object(godot_runner, "run_checked", return_value=1),
            mock.patch("scripts.tools.godot_ai_evaluator_fixture.write_fixture", return_value=Path("/x")),
            mock.patch("scripts.tools.godot_evaluator_cli_checks.run_ai_evaluator_cli_checks") as cli,
        ):
            self.assertEqual(1, godot_runner.run_ai_evaluator_checks(ENGINE, PROJECT, 5.0))
        cli.assert_not_called()

    def test_ai_wrapper_runs_the_cli_checks_after_the_script_check(self) -> None:
        """評価の本体の検査が通ればCLIの検査の結果を返すことを確認する。"""
        with (
            mock.patch.object(godot_runner, "run_checked", return_value=0),
            mock.patch("scripts.tools.godot_ai_evaluator_fixture.write_fixture", return_value=Path("/x")),
            mock.patch("scripts.tools.godot_evaluator_cli_checks.run_ai_evaluator_cli_checks", return_value=0) as cli,
        ):
            self.assertEqual(0, godot_runner.run_ai_evaluator_checks(ENGINE, PROJECT, 5.0))
        cli.assert_called_once()

    def test_repro_wrapper_stops_when_the_script_check_fails(self) -> None:
        """再現確認の本体の検査が失敗すればCLIの検査へ進まないことを確認する。"""
        with (
            mock.patch.object(godot_runner, "run_checked", return_value=2),
            mock.patch("scripts.tools.godot_match_repro_fixture.write_fixture", return_value=Path("/x")),
            mock.patch("scripts.tools.godot_evaluator_cli_checks.run_match_repro_cli_checks") as cli,
        ):
            self.assertEqual(2, godot_runner.run_match_repro_checks(ENGINE, PROJECT, 5.0))
        cli.assert_not_called()

    def test_repro_wrapper_runs_the_cli_checks_after_the_script_check(self) -> None:
        """再現確認の本体の検査が通ればCLIの検査の結果を返すことを確認する。"""
        with (
            mock.patch.object(godot_runner, "run_checked", return_value=0),
            mock.patch("scripts.tools.godot_match_repro_fixture.write_fixture", return_value=Path("/x")),
            mock.patch("scripts.tools.godot_evaluator_cli_checks.run_match_repro_cli_checks", return_value=1) as cli,
        ):
            self.assertEqual(1, godot_runner.run_match_repro_checks(ENGINE, PROJECT, 5.0))
        cli.assert_called_once()


def _stress_headless_answer(
    code: int = 4, rss_kb: object = 1234, temp_removed: object = True, noise: str = ""
) -> tuple[int, str, str]:
    """2試合の実行の応答を模し、必須項目をそろえたJSONの前に任意の標準出力の行（noise）を付ける。"""
    summary = {key: 0 for key in module.STRESS_SUMMARY_KEYS}
    summary.update({"main_rss_kb": rss_kb, "temp_removed": temp_removed})
    payload = {key: [] for key in module.STRESS_PAYLOAD_KEYS}
    payload["summary"] = summary
    return code, noise + json.dumps(payload), ""


class LeagueStressCliTests(unittest.TestCase):
    """負荷試験CLIの起動検査が、dry-run・数字でない引数・既存の出力・2試合の実行の各分岐を通ることを検査する。"""

    def test_stress_cli_checks_pass_when_the_cli_behaves(self) -> None:
        """負荷試験CLIの四つの起動が期待どおりの終了コードと中身を返すとき、失敗0件になることを確認する。"""
        answers = [
            (0, json.dumps({"summary": {"dry_run": True, "matches": 90}}), ""),
            (2, json.dumps({"errors": [{"rule": "invalid-value"}]}), ""),
            (2, "", ""),
            _stress_headless_answer(),
        ]

        def fake_run(engine, project, timeout, script, args):
            """用意した応答を順に返し、呼び出しの対象が負荷試験CLIであることを確かめる。"""
            self.assertEqual(module.STRESS_SCRIPT, script)
            return answers.pop(0)

        with (
            mock.patch.object(module, "_run", side_effect=fake_run),
            mock.patch.object(module.platform, "system", return_value="Linux"),
        ):
            self.assertEqual(0, module.run_league_stress_cli_checks(ENGINE, PROJECT, 5.0))
        self.assertEqual([], answers)

    def test_stress_cli_checks_count_a_wrong_dry_run(self) -> None:
        """dry-run が計画を返さなければ、失敗として1を返すことを確認する。"""
        with mock.patch.object(module, "_run", return_value=(1, "", "")):
            self.assertEqual(1, module.run_league_stress_cli_checks(ENGINE, PROJECT, 5.0))

    def _headless_failures(self, answer: tuple[int, str, str], system: str = "Linux") -> int:
        """2試合の実行の応答と OS の名前を差し替えて、_check_stress_headless_run の失敗件数を返す。"""
        with (
            mock.patch.object(module, "_run", return_value=answer),
            mock.patch.object(module.platform, "system", return_value=system),
        ):
            return module._check_stress_headless_run(ENGINE, PROJECT, 5.0)

    def test_headless_run_passes_on_linux_with_a_positive_rss(self) -> None:
        """Linuxで常駐メモリが正の値、一時フォルダが消え、標準出力に STRESS90 が無ければ失敗0件になることを確認する。"""
        self.assertEqual(0, self._headless_failures(_stress_headless_answer()))

    def test_headless_run_counts_a_stress_line_on_stdout(self) -> None:
        """標準出力に STRESS90 の行が混ざると、その一件だけが失敗になることを確認する。"""
        self.assertEqual(1, self._headless_failures(_stress_headless_answer(noise="STRESS90_START 1\n")))

    def test_headless_run_counts_a_temp_folder_left_behind(self) -> None:
        """temp_removed が偽なら、その一件だけが失敗になることを確認する。"""
        self.assertEqual(1, self._headless_failures(_stress_headless_answer(temp_removed=False)))

    def test_headless_run_counts_a_bad_rss_on_linux(self) -> None:
        """Linuxで main_rss_kb が null や0なら、その一件だけが失敗になることを確認する。"""
        self.assertEqual(1, self._headless_failures(_stress_headless_answer(rss_kb=None)))
        self.assertEqual(1, self._headless_failures(_stress_headless_answer(rss_kb=0)))

    def test_headless_run_expects_null_rss_off_linux(self) -> None:
        """Linux以外では main_rss_kb が null なら成功、値があれば失敗になることを確認する。"""
        self.assertEqual(0, self._headless_failures(_stress_headless_answer(rss_kb=None), system="Windows"))
        self.assertEqual(1, self._headless_failures(_stress_headless_answer(rss_kb=5), system="Windows"))

    def test_headless_run_counts_a_wrong_exit_code(self) -> None:
        """終了コードが4でなければ、四つの照合すべてが失敗になることを確認する。"""
        self.assertEqual(4, self._headless_failures(_stress_headless_answer(code=3)))

    def test_headless_run_counts_missing_payload_keys(self) -> None:
        """必須項目が無いJSONは、項目の照合・一時フォルダ・常駐メモリの三つが失敗になることを確認する。"""
        self.assertEqual(3, self._headless_failures((4, json.dumps({"summary": {}}), "")))


if __name__ == "__main__":
    unittest.main()
