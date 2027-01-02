from __future__ import annotations

import argparse
import ast
import io
import json
import re
import subprocess
import sys
import tempfile
import unittest
from contextlib import ExitStack
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import call, patch

from scripts.tools import godot_runner as runner


# {
#   責務: [GodotRunnerTests: エンジン入口の選択・固定版検証・試験順と失敗経路を検査する]
#   フィールド: []
# }
class GodotRunnerTests(unittest.TestCase):
    def test_explicit_engine_and_environment_are_checked(self):
        with tempfile.TemporaryDirectory() as directory:
            engine = Path(directory) / "Godot with spaces.exe"
            engine.touch()
            with patch.dict("os.environ", {"GODOT_BIN": str(engine)}), patch.object(runner.shutil, "which", return_value=None):
                self.assertEqual(runner.resolve_engine(), engine.resolve())
                self.assertEqual(runner.resolve_engine(str(engine)), engine.resolve())
                with self.assertRaisesRegex(ValueError, "not found"):
                    runner.resolve_engine(str(engine) + ".missing")

    def test_engine_path_lookup_and_missing_engine(self):
        with patch.dict("os.environ", {"GODOT_BIN": ""}), patch.object(runner.shutil, "which", side_effect=[None, "/bin/godot"]):
            self.assertEqual(runner.resolve_engine(), Path("/bin/godot").resolve())
        with patch.dict("os.environ", {"GODOT_BIN": ""}), patch.object(runner.shutil, "which", return_value=None):
            with self.assertRaisesRegex(ValueError, "Set GODOT_BIN"):
                runner.resolve_engine()

    def test_pinned_version_rejects_preview_wrong_version_and_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            project = Path(directory)
            (project / "engine_version.txt").write_text("4.7.2\n", encoding="utf-8")
            for version, code, valid in (
                ("4.7.2.stable.official.hash\n", 0, True),
                ("4.7.2.rc1.official.hash", 0, False),
                ("4.7.20.stable.official.hash", 0, False),
                ("4.6.stable.official.hash", 0, False),
                ("", 1, False),
            ):
                with self.subTest(version=version), patch.object(runner.subprocess, "run", return_value=subprocess.CompletedProcess([], code, version, "")):
                    if valid:
                        self.assertEqual(runner.validate_engine(Path("engine"), project), version.strip())
                    else:
                        with self.assertRaisesRegex(ValueError, "Expected Godot"):
                            runner.validate_engine(Path("engine"), project)

    def test_command_keeps_space_paths_separate(self):
        self.assertEqual(runner.engine_command(Path("some engine"), Path("some project"), "--headless"), ["some engine", "--path", "some project", "--headless"])

    def test_checked_execution_fails_on_logged_errors_or_missing_marker(self):
        for code, stdout, stderr, markers, expected in (
            (0, "READY", "", ("READY",), 0),
            (0, "", "", (), 0),
            (3, "", "", (), 3),
            (0, "SCRIPT ERROR: type failure", "", (), 1),
            (0, "", "ERROR: failed import", (), 1),
            (0, "", "", ("READY",), 1),
        ):
            with self.subTest(code=code, stdout=stdout, stderr=stderr), patch.object(runner.subprocess, "run", return_value=subprocess.CompletedProcess([], code, stdout, stderr)):
                self.assertEqual(runner.run_checked(["engine"], 5, markers), expected)

    # {
    #   責務: [test_expected_missing_child_line_is_allowed_only_when_requested: 存在しない実行ファイルの子プロセス作成失敗の行だけを、allowed_errors指定時に限って許すことを確かめる]
    #   処理: [1: 許す3種の行が既定では失敗し、指定時には成功することを確かめる; 2: 許さない行（別のパス・別のERRORの同居・終了コード非0・印の不足・パスの続きの違い）は指定時も失敗することを確かめる]
    #   引数: []
    #   戻り値: [None: 食い違いは試験失敗]
    # }
    def test_expected_missing_child_line_is_allowed_only_when_requested(self):
        prefix = "ERROR: Could not create child process: "
        worker = ' --headless --path D:/a/x/godot -- --kadocalcio-worker "--kind=team_tuner"'
        allowed_lines = (
            prefix + "\\nonexistent\\kadocalcio-engine-missing" + worker,
            prefix + "\\nonexistent\\kadocalcio-engine" + worker,
            prefix + "\\bin\\false" + worker,
            prefix + "/nonexistent/kadocalcio-engine-missing" + worker,
            prefix + "\\nonexistent\\kadocalcio-engine-missing" + worker + "\r\n",
        )
        for line in allowed_lines:
            with self.subTest(line=line):
                completed = subprocess.CompletedProcess([], 0, "READY\n", line + "\n")
                with patch.object(runner.subprocess, "run", return_value=completed):
                    self.assertEqual(runner.run_checked(["engine"], 5, ("READY",)), 1)
                    self.assertEqual(runner.run_checked(["engine"], 5, ("READY",), allowed_errors=runner.EXPECTED_MISSING_CHILD), 0)
        rejected = (
            ("別の実在しそうなパス", 0, "", prefix + "\\Program Files\\Godot\\godot.exe" + worker),
            ("パスの続きの文字が違う", 0, "", prefix + "\\nonexistent\\kadocalcio-engine-other" + worker),
            ("改行をまたぐ", 0, "", prefix + "\\nonexistent\\kadocalcio-engine-missing\n--kadocalcio-worker"),
            ("SCRIPT ERROR との同居", 0, "SCRIPT ERROR: type failure", prefix + "\\bin\\false" + worker),
            ("別の ERROR との同居", 0, "", prefix + "\\bin\\false" + worker + "\nERROR: failed import"),
            ("終了コード非0", 3, "", prefix + "\\bin\\false" + worker),
        )
        for name, code, stdout, stderr in rejected:
            with self.subTest(name=name), patch.object(runner.subprocess, "run", return_value=subprocess.CompletedProcess([], code, stdout, stderr)):
                self.assertNotEqual(runner.run_checked(["engine"], 5, (), allowed_errors=runner.EXPECTED_MISSING_CHILD), 0)
        with self.subTest(name="完了の印が不足"), patch.object(runner.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, "", allowed_lines[0])):
            self.assertEqual(runner.run_checked(["engine"], 5, ("READY",), allowed_errors=runner.EXPECTED_MISSING_CHILD), 1)

    # {
    #   責務: [test_missing_child_allowance_is_passed_only_to_three_checks: 許す指定が3つの検査の呼び出しだけに渡り、他の検査には渡らないことを確かめる]
    #   処理: [1: run_checked を差し替えて3つの検査と他の検査を呼ぶ; 2: 各呼び出しの allowed_errors の有無を照合する]
    #   引数: []
    #   戻り値: [None: 食い違いは試験失敗]
    # }
    def test_missing_child_allowance_is_passed_only_to_three_checks(self):
        allowed = runner.EXPECTED_MISSING_CHILD
        with patch.object(runner, "run_checked", return_value=0) as checked, patch("scripts.tools.godot_team_tuner_fixture.write_fixture", return_value=Path("oracle")), patch.object(runner, "_run_team_tuner_cli_exit_checks", return_value=0):
            runner.run_team_tuner_checks(Path("engine"), Path("project"), 5)
            self.assertIsNone(checked.call_args_list[0].kwargs.get("allowed_errors"))
            self.assertIs(checked.call_args_list[1].kwargs.get("allowed_errors"), allowed)
        with patch.object(runner, "run_checked", return_value=0) as checked, patch.object(runner, "_run_team_tuner_cli_exit_checks", return_value=0), patch("scripts.tools.godot_team_tuner_fixture.write_fixture", return_value=Path("oracle")):
            runner.run_team_tuner_runtime_checks(Path("engine"), Path("project"), 5)
            self.assertIs(checked.call_args.kwargs.get("allowed_errors"), allowed)
        with patch.object(runner, "run_checked", return_value=0) as checked, patch("scripts.tools.godot_league_parallel_fixture.write_fixture", return_value=Path("oracle")):
            runner.run_league_parallel_checks(Path("engine"), Path("project"), 5)
            self.assertIs(checked.call_args.kwargs.get("allowed_errors"), allowed)
        with patch.object(runner, "run_checked", return_value=0) as checked:
            runner.run_league_worker_process_checks(Path("engine"), Path("project"), 5)
            self.assertIs(checked.call_args.kwargs.get("allowed_errors"), allowed)
        with patch("scripts.tools.godot_league_match_fixture.write_fixture", return_value=Path("oracle")), patch.object(runner, "run_checked", return_value=0) as checked:
            runner.run_league_match_simulator_checks(Path("engine"), Path("project"), 5)
            self.assertIsNone(checked.call_args.kwargs.get("allowed_errors"))

    def test_checks_every_script_but_not_generated_cache(self):
        with tempfile.TemporaryDirectory() as directory:
            project = Path(directory)
            (project / "a.gd").touch()
            (project / "b.gd").touch()
            (project / ".godot").mkdir()
            (project / ".godot" / "generated.gd").touch()
            with patch.object(runner, "run_checked", return_value=0) as checked:
                self.assertEqual(runner.check_scripts(Path("engine"), project, 5), 0)
                self.assertEqual(checked.call_count, 3)
                self.assertIn("--import", checked.call_args_list[0].args[0])
            with patch.object(runner, "run_checked", side_effect=[2]) as checked:
                self.assertEqual(runner.check_scripts(Path("engine"), project, 5), 2)
                self.assertEqual(checked.call_count, 1)
            with patch.object(runner, "run_checked", side_effect=[0, 1]) as checked:
                self.assertEqual(runner.check_scripts(Path("engine"), project, 5), 1)
                self.assertEqual(checked.call_count, 2)

    def test_negative_fixtures_require_parse_error_and_nonzero_exit(self):
        with tempfile.TemporaryDirectory() as directory:
            with patch.object(runner, "USER_LOG_DIR", Path(directory)), patch.object(runner.subprocess, "run", return_value=subprocess.CompletedProcess([], 1, "", "SCRIPT ERROR: Parse Error")) as run:
                self.assertEqual(runner.check_error_detection(Path("engine"), runner.GODOT_PROJECT, 5), 0)
                self.assertEqual(run.call_count, 2)
            for code, error in ((0, "Parse Error"), (1, "crash")):
                with self.subTest(code=code), patch.object(runner, "USER_LOG_DIR", Path(directory)), patch.object(runner.subprocess, "run", return_value=subprocess.CompletedProcess([], code, "", error)):
                    self.assertEqual(runner.check_error_detection(Path("engine"), runner.GODOT_PROJECT, 5), 1)

    def test_smoke_checks_both_lifecycle_markers(self):
        for headless in (False, True):
            with self.subTest(headless=headless), patch.object(runner, "run_checked", return_value=0) as checked:
                self.assertEqual(runner.run_smoke(Path("engine"), Path("project"), 5, headless), 0)
                command, _, markers = checked.call_args.args
                self.assertIn("--headless" if headless else "--windowed", command)
                self.assertEqual(command[command.index("--audio-driver") + 1], "Dummy")
                self.assertEqual(command[-2:], ["--", "--smoke-exit"])
                self.assertEqual(len(markers), 2)

    def test_execute_run_preserves_interactive_exit_status(self):
        for headless in (False, True):
            with self.subTest(headless=headless), patch.object(runner.subprocess, "call", return_value=7) as call:
                self.assertEqual(runner.execute("run", Path("engine"), Path("project"), 5, headless), 7)
                self.assertEqual("--headless" in call.call_args.args[0], headless)

    # {
    #   責務: [test_execute_dispatch_and_stops_on_failures: 検査が構文から順に進み失敗で後続を止めることを確認する]
    #   処理: [1: 構文とモード別の経路をmock検査; 2: 全検査でUIまたは負例失敗後の処理停止を確認]
    #   引数: []
    #   戻り値: [None: 呼出順と終了コードの異常は試験失敗]
    # }
    def test_execute_dispatch_and_stops_on_failures(self):
        for mode, check_status in (("check", 0), ("test", 1), ("smoke", 1)):
            with self.subTest(mode=mode), patch.object(runner, "check_scripts", return_value=check_status), patch.object(runner, "run_checked") as checked:
                self.assertEqual(runner.execute(mode, Path("engine"), Path("project"), 5, True), check_status)
                checked.assert_not_called()
        with patch.object(runner, "check_scripts", return_value=0), patch.object(runner, "run_smoke", return_value=8) as smoke:
            self.assertEqual(runner.execute("smoke", Path("engine"), Path("project"), 5, False), 8)
            smoke.assert_called_once()
        for test_status, negative_status in ((1, 0), (0, 1), (0, 0)):
            # 多数の patch を ExitStack で登録し、ネストしすぎによる Python 3.10 の SyntaxError を避ける。
            with self.subTest(test_status=test_status, negative_status=negative_status), ExitStack() as stack:
                stack.enter_context(patch.object(runner, "check_scripts", return_value=0))
                stack.enter_context(patch.object(runner, "run_ui_checks", return_value=test_status))
                stack.enter_context(patch.object(runner, "run_team_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_team_tuner_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_team_tuner_screen_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_kernel_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_ball_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_body_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_body_state_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_contact_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_kick_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_release_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_pending_kick_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_slide_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_keeper_contact_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_keeper_save_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_corner_phase_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_positioning_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_set_piece_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_set_piece_kick_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_throw_in_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_boundary_restart_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_aerial_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_ball_contact_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_loose_ball_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_goal_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_foul_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_pass_decision_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_skill_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_tackle_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_owner_decision_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_movement_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_intelligence_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_venue_role_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_distribution_root_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_legacy_adoption_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_manager_ai_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_prediction_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_view_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_operation_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_pose_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_stand_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_visual_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_ai_evaluator_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_repro_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_release_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_tick_schedule_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_full_run_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_league_match_simulator_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_league_parallel_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_league_evaluator_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_league_stress_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_league_worker_process_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_league_start_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_league_progress_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_league_editor_screen_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_league_auto_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_campaign_week_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_campaign_factory_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_campaign_renewal_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_new_campaign_screen_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_task_reward_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_action_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_campaign_match_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_replay_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_replay_full_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_manager_handover_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_manager_handover_match_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_record_equal_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_training_service_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_player_growth_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_player_availability_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_club_economy_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_transfer_market_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_team_cohesion_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_tactics_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_match_tactics_match_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_campaign_flow_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_campaign_competition_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_practice_match_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_practice_balance_checks", return_value=0))
                stack.enter_context(patch.object(runner, "run_fatigue_balance_checks", return_value=0))
                negative = stack.enter_context(patch.object(runner, "check_error_detection", return_value=negative_status))
                smoke = stack.enter_context(patch.object(runner, "run_smoke", return_value=0))
                self.assertEqual(runner.execute("test", Path("engine"), Path("project"), 5, False), test_status or negative_status)
                self.assertEqual(negative.called, not test_status)
                self.assertEqual(smoke.called, not (test_status or negative_status))

    # {
    #   責務: [test_prediction_checks_run_the_script_with_a_fixture: 勝敗予想の検査が参照値を作ってから実Godotの検査を走らせることを確かめる]
    #   処理: [1: 参照値の作成と実行を差し替える; 2: 終了コードと引数を確かめる]
    #   引数: []
    #   戻り値: [void]
    # }
    def test_prediction_checks_run_the_script_with_a_fixture(self):
        with patch("scripts.tools.godot_prediction_fixture.write_prediction_fixture", return_value=(Path("fixture.json"), {})), patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_prediction_checks(Path("engine"), Path("project"), 5), 0)
        command = checked.call_args.args[0]
        self.assertIn("res://tests/match_prediction_tests.gd", command)
        self.assertIn("fixture.json", command)

    def test_execute_stops_after_failed_team_parity(self):
        with patch.object(runner, "check_scripts", return_value=0), patch.object(runner, "run_ui_checks", return_value=0), patch.object(runner, "run_team_checks", return_value=1), patch.object(runner, "run_team_tuner_checks", return_value=0), patch.object(runner, "run_team_tuner_screen_checks", return_value=0), patch.object(runner, "check_error_detection") as negative:
            self.assertEqual(runner.execute("test", Path("engine"), Path("project"), 5, True), 1)
            negative.assert_not_called()

    def test_ui_checks_choose_native_or_headless_and_fail_on_stale_contract(self):
        for headless in (False, True):
            with self.subTest(headless=headless), patch("scripts.tools.godot_ui_contract.check_contract", return_value=True), patch.object(runner, "run_checked", return_value=0) as checked:
                self.assertEqual(runner.run_ui_checks(Path("engine"), Path("project"), 5, headless), 0)
                command, _, markers = checked.call_args.args
                self.assertIn("--headless" if headless else "--windowed", command)
                self.assertEqual("--ui-window-test" in command, not headless)
                self.assertEqual(markers, ("KADOCALCIO_TESTS:",))
        with patch("scripts.tools.godot_ui_contract.check_contract", return_value=False), patch.object(runner, "run_checked") as checked:
            self.assertEqual(runner.run_ui_checks(Path("engine"), Path("project"), 5, True), 1)
            checked.assert_not_called()
        with patch.object(runner, "check_scripts", return_value=0), patch.object(runner, "run_ui_checks", return_value=7) as checked:
            self.assertEqual(runner.execute("ui-test", Path("engine"), Path("project"), 5, False), 7)
            checked.assert_called_once_with(Path("engine"), Path("project"), 5, False)

    # {
    #   責務: [test_match_checks_native_output_and_fingerprints_on_all_paths: 境界検査の成功・不一致・例外でも原本確認が走ることを検査する]
    #   処理: [1: 模擬外部観測を一時出力; 2: 各終了経路の終了コードとハッシュ確認を検査; 3: 全検査への失敗伝播を確認]
    #   引数: []
    #   戻り値: [None: 原本確認漏れや偽の成功は試験失敗]
    # }
    def test_match_checks_native_output_and_fingerprints_on_all_paths(self):
        with tempfile.TemporaryDirectory() as directory:
            fixture = Path(directory) / "fixture.json"
            fixture.write_text('{"reference": {}}', encoding="utf-8")
            for status, same in ((1, True), (0, True), (0, False)):
                # {
                #   責務: [native_output: 外部実行のJSON出力と終了コードを模擬する]
                #   処理: [1: コマンド末尾の出力先へ空JSONを保存; 2: 指定の実行状態を返す]
                #   引数: [command: 外部実行引数; timeout: 模擬呼出の上限秒; markers: 期待マーカー]
                #   戻り値: [int: ケースで指定したstatus]
                # }
                def native_output(command, timeout, markers):
                    Path(command[-1]).write_text('{}', encoding="utf-8")
                    return status
                with self.subTest(status=status, same=same), patch("scripts.tools.godot_match_fixture.write_fixture", return_value=(fixture, {})), patch("scripts.tools.godot_team_oracle.assert_sources_unchanged") as unchanged, patch.object(runner, "run_checked", side_effect=native_output), patch("scripts.core.match_trace_comparison.compare_traces", return_value={"same_observations": same}):
                    self.assertEqual(runner.run_match_checks(Path("engine"), Path("project"), 5), status or (0 if same else 1))
                    unchanged.assert_called_once_with({})
            with patch("scripts.tools.godot_match_fixture.write_fixture", return_value=(fixture, {})), patch("scripts.tools.godot_team_oracle.assert_sources_unchanged") as unchanged, patch.object(runner, "run_checked", side_effect=subprocess.TimeoutExpired("engine", 5)):
                with self.assertRaises(subprocess.TimeoutExpired):
                    runner.run_match_checks(Path("engine"), Path("project"), 5)
                unchanged.assert_called_once_with({})
        with patch.object(runner, "check_scripts", return_value=0), patch.object(runner, "run_ui_checks", return_value=0), patch.object(runner, "run_team_checks", return_value=0), patch.object(runner, "run_team_tuner_checks", return_value=0), patch.object(runner, "run_team_tuner_screen_checks", return_value=0), patch.object(runner, "run_match_checks", return_value=1), patch.object(runner, "check_error_detection") as negative:
            self.assertEqual(runner.execute("test", Path("engine"), Path("project"), 5, True), 1)
            negative.assert_not_called()

    def test_team_checks_stop_at_the_first_failing_stage(self):
        # 全18回の実行（元・検証・復号・保存庫・編集・ランク・チームファイル・修復・画面の状態・試合表示プレビュー・日程・リーグ進行・セーブ・
        # リーグ編集の段を含む）のどれか1つが失敗した時、その終了コードを返し、後の実行を行わないことを確かめます。
        stage_count = 18
        for failing in range(1, stage_count + 1):
            with self.subTest(stage=failing):
                calls: list[int] = []

                def fake_run(command, timeout, markers=()):
                    calls.append(1)
                    return 1 if len(calls) == failing else 0

                with (
                    patch("scripts.tools.godot_team_oracle.write_oracle", return_value=(Path("oracle"), {})),
                    patch("scripts.tools.godot_team_editor_fixture.write_fixture", return_value=(Path("editor"), {})),
                    patch("scripts.tools.godot_team_file_fixture.write_fixture", return_value=(Path("team_file"), {})),
                    patch("scripts.tools.godot_team_rank_fixture.write_fixture", return_value=Path("rank")),
                    patch("scripts.tools.godot_team_repair_fixture.write_fixture", return_value=Path("repair")),
                    patch("scripts.tools.godot_league_schedule_fixture.write_fixture", return_value=(Path("league"), {})),
                    patch("scripts.tools.godot_league_season_fixture.write_fixture", return_value=(Path("season"), {})),
                    patch("scripts.tools.godot_league_save_fixture.write_fixture", return_value=(Path("save"), {})),
                    patch(
                        "scripts.tools.godot_league_editor_fixture.write_fixture",
                        return_value=(Path("editor_league"), {}),
                    ),
                    patch("scripts.tools.godot_team_oracle.assert_sources_unchanged"),
                    patch("scripts.tools.godot_league_save_fixture.verify_godot_saves", return_value=[]),
                    patch.object(Path, "read_text", return_value="{}"),
                    patch.object(runner, "run_checked", side_effect=fake_run),
                ):
                    self.assertEqual(runner.run_team_checks(Path("engine"), Path("project"), 5), 1)
                self.assertEqual(len(calls), failing)

    def test_team_checks_always_verify_source_fingerprints(self):
        saved = (Path("unused") / "oracle.json", {"save": "hash"})
        for status in (0, 1):
            with (
                self.subTest(status=status),
                patch("scripts.tools.godot_league_save_fixture.write_fixture", return_value=saved),
                patch("scripts.tools.godot_league_save_fixture.verify_godot_saves", return_value=[]),
                patch(
                    "scripts.tools.godot_league_editor_fixture.write_fixture",
                    return_value=(Path("editor_league"), {"league_editor": "hash"}),
                ),
                patch.object(Path, "read_text", return_value="{}"),
                patch("scripts.tools.godot_team_oracle.write_oracle", return_value=(Path("oracle"), {"file": "hash"})),
                patch(
                    "scripts.tools.godot_team_editor_fixture.write_fixture", return_value=(Path("editor"), {"editor": "hash"}),
                ),
                patch(
                    "scripts.tools.godot_team_file_fixture.write_fixture",
                    return_value=(Path("team_file"), {"team_file": "hash"}),
                ),
                patch(
                    "scripts.tools.godot_league_schedule_fixture.write_fixture",
                    return_value=(Path("league"), {"league": "hash"}),
                ),
                patch(
                    "scripts.tools.godot_league_season_fixture.write_fixture",
                    return_value=(Path("season"), {"season": "hash"}),
                ),
                patch(
                    "scripts.tools.godot_league_team_history_fixture.write_fixture",
                    return_value=(Path("team_history"), {"team_history": "hash"}),
                ),
                patch("scripts.tools.godot_team_rank_fixture.write_fixture", return_value=Path("rank")),
                patch("scripts.tools.godot_team_repair_fixture.write_fixture", return_value=Path("repair")),
                patch("scripts.tools.godot_team_oracle.assert_sources_unchanged") as unchanged,
                patch.object(runner, "run_checked", return_value=status) as checked,
            ):
                self.assertEqual(runner.run_team_checks(Path("engine"), Path("project"), 5), status)
                # 実行順は 元 → 編集 → ランク → チームファイル → 修復 → 日程 → リーグ進行 → 戦績 → セーブ → リーグ編集 です。
                # 失敗した時は最初の段だけを照合して止まります。
                stages = ("file", "editor", "team_file", "league", "season", "team_history", "save", "league_editor")
                expected = [call({name: "hash"}) for name in (stages if status == 0 else stages[:1])]
                self.assertEqual(unchanged.call_args_list, expected)
                if status == 0:
                    self.assertIn("res://tests/run_league_editor_checks.gd", checked.call_args_list[-1].args[0])
        with patch("scripts.tools.godot_team_oracle.write_oracle", return_value=(Path("oracle"), {})), patch("scripts.tools.godot_team_oracle.assert_sources_unchanged") as unchanged, patch.object(runner, "run_checked", side_effect=subprocess.TimeoutExpired("engine", 5)):
            with self.assertRaises(subprocess.TimeoutExpired):
                runner.run_team_checks(Path("engine"), Path("project"), 5)
            unchanged.assert_called_once()

    def test_league_save_check_fails_when_python_cannot_reread_godot_saves(self):
        for problems, status in (([], 0), (["new: day が変わりました"], 1)):
            with self.subTest(problems=problems), tempfile.TemporaryDirectory() as folder:
                oracle = Path(folder) / "oracle.json"
                oracle.write_text("{}", encoding="utf-8")
                with (
                    patch("scripts.tools.godot_league_save_fixture.write_fixture", return_value=(oracle, {})),
                    patch("scripts.tools.godot_league_save_fixture.verify_godot_saves", return_value=problems) as verify,
                    patch.object(runner, "run_checked", return_value=0),
                ):
                    self.assertEqual(runner._run_league_save_check(Path("engine"), Path("project"), 5), status)
                verify.assert_called_once_with(oracle.parent / "godot_saves", {})

    def test_league_save_failure_is_printed_even_when_stdout_cannot_encode_it(self):
        # WindowsのCIは標準出力がcp1252のため、日本語の理由でも落ちずに失敗を返すことを確かめます。
        raw = io.BytesIO()
        stdout = io.TextIOWrapper(raw, encoding="cp1252")
        completed = subprocess.CompletedProcess(["engine"], 0, "FAIL: 枠\nKADOCALCIO_LEAGUE_SAVE_TESTS:", "")
        with tempfile.TemporaryDirectory() as folder:
            oracle = Path(folder) / "oracle.json"
            oracle.write_text("{}", encoding="utf-8")
            with (
                patch("scripts.tools.godot_league_save_fixture.write_fixture", return_value=(oracle, {})),
                patch("scripts.tools.godot_league_save_fixture.verify_godot_saves", return_value=["new: 枠が変わりました"]),
                patch.object(runner.subprocess, "run", return_value=completed),
                patch("sys.stdout", stdout),
            ):
                self.assertEqual(runner._run_league_save_check(Path("engine"), Path("project"), 5), 1)
            stdout.flush()
        self.assertIn(b"FAIL: new: \\u67a0", raw.getvalue())

    def test_tackle_checks_run_the_tackle_script_with_the_fixture(self):
        with patch("scripts.tools.godot_tackle_fixture.write_tackle_fixture", return_value=(Path("fixture.json"), {})), patch.object(runner, "run_checked", return_value=3) as checked:
            self.assertEqual(runner.run_tackle_checks(Path("engine"), Path("project"), 5), 3)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/tackle_tests.gd", command)
        self.assertEqual(("KADOCALCIO_TACKLE_TESTS:",), markers)

    def test_pending_kick_checks_run_the_pending_kick_script_with_the_fixture(self):
        with patch("scripts.tools.godot_pending_kick_fixture.write_pending_kick_fixture", return_value=(Path("fixture.json"), {})), patch.object(runner, "run_checked", return_value=3) as checked:
            self.assertEqual(runner.run_pending_kick_checks(Path("engine"), Path("project"), 5), 3)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/pending_kick_apply_tests.gd", command)
        self.assertEqual(("KADOCALCIO_PENDING_KICK_TESTS:",), markers)

    def test_owner_decision_checks_run_the_owner_decision_script_with_the_fixture(self):
        with patch("scripts.tools.godot_owner_decision_fixture.write_owner_decision_fixture", return_value=(Path("fixture.json"), {})), patch.object(runner, "run_checked", return_value=3) as checked:
            self.assertEqual(runner.run_owner_decision_checks(Path("engine"), Path("project"), 5), 3)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/owner_decision_tests.gd", command)
        self.assertEqual(("KADOCALCIO_OWNER_DECISION_TESTS:",), markers)

    def test_movement_checks_run_the_movement_script_with_the_fixture(self):
        with patch("scripts.tools.godot_movement_fixture.write_movement_fixture", return_value=(Path("fixture.json"), {})), patch.object(runner, "run_checked", return_value=3) as checked:
            self.assertEqual(runner.run_movement_checks(Path("engine"), Path("project"), 5), 3)
        command, _, markers = checked.call_args.args
        self.assertIn("res://tests/movement_tests.gd", command)
        self.assertIn("fixture.json", command)
        self.assertEqual(markers, ("KADOCALCIO_MOVEMENT_TESTS:",))

    # {
    #   責務: [指標検査の起動引数とfixtureの受け渡しを確認する]
    #   処理: [1: fixture生成と起動を置換; 2: スクリプト名・fixture・マーカー・終了コードを検査]
    #   引数: []
    #   戻り値: [None: 不一致は試験失敗]
    # }
    def test_intelligence_checks_run_the_intelligence_script_with_the_fixture(self):
        with patch("scripts.tools.godot_intelligence_fixture.write_intelligence_fixture", return_value=(Path("fixture.json"), {})), patch.object(runner, "run_checked", return_value=3) as checked:
            self.assertEqual(runner.run_intelligence_checks(Path("engine"), Path("project"), 5), 3)
        command, _, markers = checked.call_args.args
        self.assertIn("res://tests/intelligence_tests.gd", command)
        self.assertIn("fixture.json", command)
        self.assertEqual(markers, ("KADOCALCIO_INTELLIGENCE_TESTS:",))

    def test_league_editor_screen_checks_run_session_then_screen_scripts(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_league_editor_screen_checks(Path("engine"), Path("project"), 5), 0)
        scripts = [call.args[0][call.args[0].index("--script") + 1] for call in checked.call_args_list]
        self.assertEqual(scripts, ["res://tests/league_editor_session_tests.gd", "res://tests/league_editor_screen_tests.gd"])
        self.assertEqual(checked.call_args_list[-1].args[2], ("KADOCALCIO_LEAGUE_EDITOR_SCREEN_TESTS:",))

        with patch.object(runner, "run_checked", side_effect=[4]) as checked:
            self.assertEqual(runner.run_league_editor_screen_checks(Path("engine"), Path("project"), 5), 4)
        self.assertEqual(checked.call_count, 1)

    def test_campaign_week_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_campaign_week_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_campaign_week.gd", command)
        self.assertEqual(("KADOCALCIO_CAMPAIGN_WEEK_TESTS:",), markers)

    def test_campaign_factory_checks_run_the_script(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_campaign_factory_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_campaign_factory.gd", command)
        self.assertEqual(("KADOCALCIO_CAMPAIGN_FACTORY_TESTS:",), markers)

    def test_campaign_renewal_checks_run_the_script(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_campaign_renewal_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_campaign_renewal.gd", command)
        self.assertEqual(("KADOCALCIO_CAMPAIGN_RENEWAL_TESTS:",), markers)

    def test_new_campaign_screen_checks_run_the_script(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_new_campaign_screen_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/new_campaign_screen_tests.gd", command)
        self.assertEqual(("KADOCALCIO_NEW_CAMPAIGN_SCREEN_TESTS:",), markers)

    def test_match_action_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_match_action_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/match_action_tests.gd", command)
        self.assertEqual(("KADOCALCIO_MATCH_ACTION_TESTS:",), markers)

    def test_match_replay_checks_run_the_scripts_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_match_replay_checks(Path("engine"), Path("project"), 5), 0)
            self.assertEqual(runner.run_match_replay_full_checks(Path("engine"), Path("project"), 5), 0)
            self.assertEqual(runner.run_match_record_equal_checks(Path("engine"), Path("project"), 5), 0)
        fast, full = checked.call_args_list[0].args, checked.call_args_list[1].args
        self.assertIn("res://tests/game/test_match_replay.gd", fast[0])
        self.assertEqual(("KADOCALCIO_MATCH_REPLAY_TESTS:",), fast[2])
        self.assertIn("res://tests/game/test_match_replay_full.gd", full[0])
        self.assertEqual(("KADOCALCIO_MATCH_REPLAY_FULL_TESTS:",), full[2])

    def test_campaign_match_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_campaign_match_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_campaign_match.gd", command)
        self.assertEqual(("KADOCALCIO_CAMPAIGN_MATCH_TESTS:",), markers)

    def test_player_growth_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_player_growth_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_player_growth.gd", command)
        self.assertEqual(("KADOCALCIO_PLAYER_GROWTH_TESTS:",), markers)

    def test_player_availability_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_player_availability_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_player_availability.gd", command)
        self.assertEqual(("KADOCALCIO_PLAYER_AVAILABILITY_TESTS:",), markers)

    def test_club_economy_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_club_economy_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_club_economy.gd", command)
        self.assertEqual(("KADOCALCIO_CLUB_ECONOMY_TESTS:",), markers)

    def test_transfer_market_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_transfer_market_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_transfer_market.gd", command)
        self.assertEqual(("KADOCALCIO_TRANSFER_MARKET_TESTS:",), markers)


    def test_match_tactics_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_match_tactics_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_match_tactics.gd", command)
        self.assertEqual(("KADOCALCIO_MATCH_TACTICS_TESTS:",), markers)

    def test_match_tactics_match_checks_run_the_match_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_match_tactics_match_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_match_tactics_match.gd", command)
        self.assertEqual(("KADOCALCIO_MATCH_TACTICS_MATCH_TESTS:",), markers)

    def test_team_cohesion_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_team_cohesion_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_team_cohesion.gd", command)
        self.assertEqual(("KADOCALCIO_TEAM_COHESION_TESTS:",), markers)


    def test_campaign_competition_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_campaign_competition_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_campaign_competitions.gd", command)
        self.assertEqual(("KADOCALCIO_CAMPAIGN_COMPETITION_TESTS:",), markers)

    def test_campaign_flow_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_campaign_flow_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_campaign_flow.gd", command)
        self.assertEqual(("KADOCALCIO_CAMPAIGN_FLOW_TESTS:",), markers)

    def test_practice_match_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_practice_match_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_practice_match.gd", command)
        self.assertEqual(("KADOCALCIO_PRACTICE_MATCH_TESTS:",), markers)

    def test_practice_balance_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_practice_balance_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_practice_balance.gd", command)
        self.assertEqual(("KADOCALCIO_PRACTICE_BALANCE_TESTS:",), markers)

    def test_fatigue_balance_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_fatigue_balance_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_fatigue_balance.gd", command)
        self.assertEqual(("KADOCALCIO_FATIGUE_BALANCE_TESTS:",), markers)

    def test_training_service_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_training_service_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_training_service.gd", command)
        self.assertEqual(("KADOCALCIO_TRAINING_SERVICE_TESTS:",), markers)

    def test_match_task_reward_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_match_task_reward_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/game/test_match_task_rewards.gd", command)
        self.assertEqual(("KADOCALCIO_MATCH_TASK_REWARD_TESTS:",), markers)

    def test_tick_schedule_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=3) as checked:
            self.assertEqual(runner.run_tick_schedule_checks(Path("engine"), Path("project"), 5), 3)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/match_tick_schedule_tests.gd", command)
        self.assertEqual(("KADOCALCIO_MATCH_TICK_SCHEDULE_TESTS:",), markers)

    def test_full_run_checks_run_the_script_without_a_fixture(self):
        with patch.object(runner, "run_checked", return_value=3) as checked:
            self.assertEqual(runner.run_full_run_checks(Path("engine"), Path("project"), 5), 3)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/match_full_run_tests.gd", command)
        self.assertEqual(600.0, timeout)
        self.assertEqual(("KADOCALCIO_MATCH_FULL_RUN_TESTS:",), markers)
        with patch.object(runner, "run_checked", return_value=0) as checked:
            runner.run_full_run_checks(Path("engine"), Path("project"), 700)
        self.assertEqual(700, checked.call_args.args[1])

    # {
    #   責務: [test_match_view_checks_run_the_script_with_an_isolated_data_root: 3D観戦の検査が隔離した場所で実行されることを確かめる]
    #   処理: [1: 実行を模擬して引数・時間・完了の印を確かめる]
    #   引数: []
    #   戻り値: [None: 登録の誤りは試験失敗]
    # }
    def test_match_pose_checks_run_the_pose_fixture_script(self):
        with (
            patch("scripts.tools.godot_pose_fixture.write_pose_fixture", return_value=Path("pose.json")) as writer,
            patch.object(runner, "run_checked", return_value=4) as checked,
        ):
            self.assertEqual(runner.run_match_pose_checks(Path("engine"), Path("project"), 5), 4)
        writer.assert_called_once_with()
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/match_pose_tests.gd", command)
        self.assertEqual(["--fixture", str(Path("pose.json"))], command[-2:])
        self.assertEqual(5.0, timeout)
        self.assertEqual(("KADOCALCIO_MATCH_POSE_TESTS:",), markers)

    def test_match_stand_checks_run_the_stand_script(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_match_stand_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/match_stand_tests.gd", command)
        self.assertEqual(5.0, timeout)
        self.assertEqual(("KADOCALCIO_MATCH_STAND_TESTS:",), markers)

    def test_match_visual_checks_run_the_visual_script(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_match_visual_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/match_visual_tests.gd", command)
        self.assertEqual(5.0, timeout)
        self.assertEqual(("KADOCALCIO_MATCH_VISUAL_TESTS:",), markers)

    def test_match_view_checks_run_the_script_with_an_isolated_data_root(self):
        with patch.object(runner, "run_checked", return_value=3) as checked:
            self.assertEqual(runner.run_match_view_checks(Path("engine"), Path("project"), 5), 3)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/match_view_tests.gd", command)
        self.assertEqual("--data-root", command[-2])
        self.assertEqual(180.0, timeout)
        self.assertEqual(("KADOCALCIO_MATCH_VIEW_TESTS:",), markers)

    # {
    #   責務: [test_match_operation_checks_run_each_script_in_its_own_root: 試合中の操作の検査が検査ごとに別の隔離フォルダで、失敗時に後続を止めて実行されることを確かめる]
    #   処理: [1: 実行を模擬して2本の引数と隔離フォルダを確かめる; 2: 1本目の失敗で止まることを確かめる]
    #   引数: []
    #   戻り値: [None: 登録の誤りは試験失敗]
    # }
    def test_match_operation_checks_run_each_script_in_its_own_root(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_match_operation_checks(Path("engine"), Path("project"), 5), 0)
        calls = [call.args for call in checked.call_args_list]
        self.assertEqual(2, len(calls))
        scripts = [command[command.index("--script") + 1] for command, _, _ in calls]
        self.assertEqual(["res://tests/match_operation_tests.gd", "res://tests/match_operation_layout_tests.gd"], scripts)
        roots = [command[-1] for command, _, _ in calls]
        self.assertNotEqual(roots[0], roots[1])
        self.assertEqual(240.0, calls[0][1])
        self.assertEqual(("KADOCALCIO_MATCH_OPERATION_LAYOUT_TESTS:",), calls[1][2])
        with patch.object(runner, "run_checked", side_effect=[4, 0]) as failing:
            self.assertEqual(4, runner.run_match_operation_checks(Path("engine"), Path("project"), 5))
        self.assertEqual(1, failing.call_count)

    # {
    #   責務: [test_match_release_checks_run_the_release_script: 試合を捨てた後の検査が正しい検査スクリプトと完了の印で実行されることを確かめる]
    #   処理: [1: 実行を模擬して引数・時間・完了の印を確かめる]
    #   引数: []
    #   戻り値: [None: 登録の誤りは試験失敗]
    # }
    def test_match_release_checks_run_the_release_script(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_match_release_checks(Path("engine"), Path("project"), 5), 0)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/match_release_tests.gd", command)
        self.assertEqual(180.0, timeout)
        self.assertEqual(("KADOCALCIO_MATCH_RELEASE_TESTS:",), markers)

    def test_uniform_preview_checks_run_the_script_with_an_isolated_data_root(self):
        with patch.object(runner, "run_checked", return_value=4) as checked:
            self.assertEqual(runner.run_uniform_preview_checks(Path("engine"), Path("project"), 5), 4)
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/team_uniform_preview_tests.gd", command)
        self.assertEqual("--data-root", command[-2])
        self.assertEqual(180.0, timeout)
        self.assertEqual(("KADOCALCIO_UNIFORM_PREVIEW_TESTS:",), markers)

    # {
    #   責務: [test_team_tuner_screen_checks_run_the_script_with_an_isolated_data_root: チューナー画面の検査が一時フォルダを渡し、専用の表示で成否を判定することを確かめる]
    #   処理: [1: run_checked を差し替えて呼ぶ; 2: 実行のスクリプト・--data-root・終了の表示を確かめる]
    #   引数: []
    #   戻り値: [None: 食い違いは試験失敗]
    # }
    def test_team_tuner_screen_checks_run_the_script_with_an_isolated_data_root(self):
        with patch.object(runner, "run_checked", return_value=3) as checked:
            self.assertEqual(runner.run_team_tuner_screen_checks(Path("engine"), Path("project"), 5), 3)
        # 最初の失敗で止まるため、最初の検査（決まった結果の画面）だけが呼ばれます。
        command, timeout, markers = checked.call_args.args
        self.assertIn("res://tests/team_tuner_screen_tests.gd", command)
        self.assertEqual("--data-root", command[-2])
        self.assertEqual(5.0, timeout)
        self.assertEqual(("KADOCALCIO_TEAM_TUNER_SCREEN_TESTS:",), markers)
        self.assertEqual(1, checked.call_count)

    def test_team_tuner_screen_checks_also_run_the_real_match_script_in_order(self):
        with patch.object(runner, "run_checked", return_value=0) as checked:
            self.assertEqual(runner.run_team_tuner_screen_checks(Path("engine"), Path("project"), 5), 0)
        scripts = [call.args[0][call.args[0].index("--script") + 1] for call in checked.call_args_list]
        self.assertEqual(["res://tests/team_tuner_screen_tests.gd", "res://tests/team_tuner_parallel_screen_tests.gd"], scripts)
        self.assertEqual(("KADOCALCIO_TEAM_TUNER_PARALLEL_SCREEN_TESTS:",), checked.call_args_list[1].args[2])

    # {
    #   責務: [test_match_view_dimensions_follow_python_settings: Godotの3D寸法とカメラの定数がPythonの正本と一致することを確かめる]
    #   処理: [1: GDScriptの定数宣言を読む; 2: settings.pyの値と比べる]
    #   引数: []
    #   戻り値: [None: 値の食い違いは試験失敗]
    # }
    def test_match_view_dimensions_follow_python_settings(self):
        from scripts.core import settings

        folder = runner.GODOT_PROJECT / "scripts" / "app" / "match_view"
        source = "".join(
            (folder / name).read_text(encoding="utf-8")
            for name in ("match_pitch_space.gd", "match_camera_follow.gd")
        )

        def constant(name):
            return re.search(rf"const {name}\b[^=]*= (.+)", source).group(1).strip()

        for name, expected in (
            ("GOAL_DEPTH", settings.GOAL_DEPTH), ("CENTER_CIRCLE_RADIUS", settings.CENTER_CIRCLE_RADIUS),
            ("PENALTY_AREA_DEPTH", settings.PENALTY_AREA_DEPTH), ("PENALTY_AREA_WIDTH", settings.PENALTY_AREA_WIDTH),
            ("GOAL_AREA_DEPTH", settings.GOAL_AREA_DEPTH), ("GOAL_AREA_WIDTH", settings.GOAL_AREA_WIDTH),
            ("PENALTY_SPOT_DISTANCE", settings.PENALTY_SPOT_DISTANCE), ("PLAYER_VISUAL_SCALE", settings.PLAYER_VISUAL_SCALE),
            ("BACK", settings.CAMERA_BACK), ("HEIGHT", settings.CAMERA_HEIGHT), ("MAX_SPEED", settings.CAMERA_MAX_SPEED),
        ):
            with self.subTest(name=name):
                self.assertEqual(float(constant(name)), float(expected))
        self.assertEqual(tuple(json.loads(constant("ZOOM_LEVELS"))), settings.CAMERA_ZOOM_LEVELS)
        focal = {int(key): value for key, value in re.findall(r"(\d+): ([\d.]+)", constant("FOCAL_LENGTHS"))}
        self.assertEqual({key: float(value) for key, value in focal.items()}, settings.CAMERA_FOCAL_LENGTHS)

    def test_owner_label_palette_follows_python_rendering(self):
        import ast

        folder = runner.GODOT_PROJECT / "scripts" / "app" / "match_view"
        source = "".join(
            (folder / name).read_text(encoding="utf-8") for name in ("match_player_node.gd", "match_owner_label.gd")
        )
        python_root = runner.GODOT_PROJECT.parent / "scripts"
        python_rendering = (python_root / "app" / "rendering.py").read_text(encoding="utf-8")
        # pygameを読み込まずに設定値の定数だけを取り出します。
        settings_tree = ast.parse((python_root / "core" / "settings.py").read_text(encoding="utf-8"))
        settings = {
            target.id: ast.literal_eval(node.value)
            for node in settings_tree.body if isinstance(node, ast.Assign)
            for target in node.targets if isinstance(target, ast.Name) and target.id in ("INK", "CREAM", "GOLD", "HOME_RED")
        }
        height = re.search(r"const OWNER_LABEL_HEIGHT\b[^=]*= ([\d.]+) \* MatchPitchSpace\.PLAYER_VISUAL_SCALE", source)
        self.assertEqual(float(height.group(1)), 63.0)
        self.assertIn("63 * PLAYER_VISUAL_SCALE", python_rendering)
        godot_colors = {tuple(int(value) for value in match) for match in re.findall(r"Color8\((\d+), (\d+), (\d+)\)", source)}
        for name, rgb in (
            ("INK", settings["INK"]), ("CREAM", settings["CREAM"]), ("GOLD", settings["GOLD"]), ("HOME_RED", settings["HOME_RED"]),
        ):
            with self.subTest(name=name):
                self.assertIn(tuple(rgb), godot_colors)
        self.assertIn("(73, 190, 103)", python_rendering)
        self.assertIn((73, 190, 103), godot_colors)

    def test_timeout_bounds(self):
        self.assertEqual(runner.positive_timeout("0.5"), 0.5)
        for value in ("0", "-1", "901", "inf", "nan"):
            with self.subTest(value=value), self.assertRaises(argparse.ArgumentTypeError):
                runner.positive_timeout(value)

    def test_cli_success_and_operational_failures(self):
        with patch.object(runner, "resolve_engine", return_value=Path("engine")), patch.object(runner, "validate_engine", return_value="version"), patch.object(runner, "execute", return_value=0) as execute:
            self.assertEqual(runner.main(["test", "--timeout", "5"]), 0)
            execute.assert_called_once_with("test", Path("engine"), runner.GODOT_PROJECT, 5, False)
        for error in (ValueError("missing"), OSError("denied"), subprocess.TimeoutExpired("engine", 5)):
            with self.subTest(error=error), patch.object(runner, "resolve_engine", side_effect=error):
                self.assertEqual(runner.main([]), 2)


# {
#   責務: [GodotParallelChecksTests: --jobs の並列実行（順番・失敗の集め方・時間切れ・子プロセスの終了・--one）を確かめる]
#   フィールド: []
# }
class GodotParallelChecksTests(unittest.TestCase):
    @staticmethod
    def _fake(name):
        def check(engine, project, timeout):
            return 0
        check.__name__ = name
        return check

    def test_tuner_checks_follow_the_full_run_checks(self):
        names = [check.__name__ for check in runner.check_order()]
        self.assertLess(names.index("run_full_run_checks"), names.index("run_team_tuner_checks"))
        self.assertLess(names.index("run_full_run_checks"), names.index("run_team_tuner_screen_checks"))
        self.assertTrue(runner.SERIAL_CHECK_NAMES <= set(names))

    # {
    #   責務: [test_every_check_is_registered_or_called: モジュールの run_*_checks が check_order に登録されるか、他の関数から呼ばれていることを確かめる]
    #   処理: [1: godot_runner.py を構文木にして run_*_checks の定義を集める; 2: check_order の登録名を得る; 3: 登録も呼び出しもない定義を失敗として列挙する]
    #   引数: []
    #   戻り値: [None: 登録漏れや呼び出されない検査があれば試験失敗]
    # }
    def test_every_check_is_registered_or_called(self):
        tree = ast.parse(Path(runner.__file__).read_text(encoding="utf-8"))
        functions = {node.name: node for node in tree.body if isinstance(node, ast.FunctionDef)}
        registered = {check.__name__ for check in runner.check_order()}
        checks = sorted(name for name in functions if re.fullmatch(r"run_\w*_checks", name))
        self.assertGreater(len(checks), 40)
        unused = []
        for name in checks:
            if name in registered:
                continue
            called = any(
                name in {node.id for node in ast.walk(other) if isinstance(node, ast.Name)}
                for other_name, other in functions.items() if other_name != name
            )
            if not called:
                unused.append(name)
        self.assertEqual(unused, [], "check_order にも他の関数からの呼び出しにもない検査があります")

    def test_positive_jobs_rejects_less_than_one(self):
        self.assertEqual(runner.positive_jobs("3"), 3)
        with self.assertRaises(argparse.ArgumentTypeError):
            runner.positive_jobs("0")

    def test_run_checks_parallel_runs_all_and_lists_every_failure(self):
        checks = [self._fake("run_a_checks"), self._fake("run_b_checks"), self._fake("run_team_checks"), self._fake("run_c_checks")]
        statuses = {"run_a_checks": 3, "run_b_checks": 0, "run_team_checks": 5, "run_c_checks": 0}
        started = []

        def fake_run(name, engine, project, timeout, wall_limit):
            started.append(name)
            return runner.CheckRun(name, statuses[name], 1.5, "出力\n")

        output = io.StringIO()
        with patch("sys.stdout", output):
            status = runner.run_checks_parallel(checks, Path("engine"), Path("project"), 5, 1, runner_fn=fake_run)
        self.assertEqual(status, 3)
        self.assertEqual(sorted(started), sorted(statuses))
        self.assertIn("== run_a_checks: FAIL（終了コード 3）", output.getvalue())
        self.assertIn("失敗した検査: run_a_checks, run_team_checks", output.getvalue())
        self.assertIn("所要時間（遅い順）", output.getvalue())

    def test_run_checks_parallel_passes_when_all_pass_and_puts_team_checks_last(self):
        checks = [self._fake("run_team_checks"), self._fake("run_a_checks"), self._fake("run_b_checks")]
        order = []

        def fake_run(name, engine, project, timeout, wall_limit):
            order.append(name)
            self.assertEqual(wall_limit, 5 * runner.CHECK_WALL_FACTOR)
            return runner.CheckRun(name, 0, 0.25, "done")

        with patch("sys.stdout", io.StringIO()):
            self.assertEqual(runner.run_checks_parallel(checks, Path("engine"), Path("project"), 5, 2, runner_fn=fake_run), 0)
        self.assertEqual(order[-1], "run_team_checks")
        self.assertEqual(sorted(order), sorted(["run_team_checks", "run_a_checks", "run_b_checks"]))

    def test_run_check_process_returns_status_and_output(self):
        with patch.object(runner, "child_command", return_value=[sys.executable, "-c", "print('ok')"]):
            run = runner.run_check_process("run_x_checks", Path("engine"), Path("project"), 5, 30)
        self.assertEqual((run.status, run.name), (0, "run_x_checks"))
        self.assertIn("ok", run.output)

    # {
    #   責務: [run_check_process の時間切れ経路: 上限を超えた子を止め、時間切れとして失敗にすることを確かめる]
    #   処理: [1: _kill_tree を子を止める代役に差し替える; 2: 時間切れの結果と出力を確かめる]
    #   引数: []
    #   戻り値: [None: 試験の合否だけを返します]
    # }
    def test_run_check_process_kills_the_child_on_timeout(self):
        # 木ごと止める処理（_kill_tree）はOSごとに別の手順なので、ここでは子を直接止める代役に差し替えます。
        # 手順そのものは、上の _kill_tree の試験でOSごとに確かめます。
        def kill_child(process):
            # Popen.kill は POSIX で signal.SIGKILL を使うため、OSを問わない terminate を使います。
            process.terminate()

        with patch.object(runner, "child_command", return_value=[sys.executable, "-c", "import time; time.sleep(60)"]), patch.object(runner, "_kill_tree", side_effect=kill_child) as kill:
            run = runner.run_check_process("run_slow_checks", Path("engine"), Path("project"), 5, 0.5)
        kill.assert_called_once()
        self.assertEqual(run.status, runner.CHILD_FAILURE_STATUS)
        self.assertLess(run.seconds, 30)
        self.assertIn("時間切れ", run.output)

    def test_kill_tree_uses_taskkill_on_windows(self):
        process = subprocess.Popen([sys.executable, "-c", "pass"])
        process.wait()
        with patch.object(runner.subprocess, "run") as taskkill:
            runner._kill_tree(process, windows=True)
        self.assertEqual(taskkill.call_args.args[0][:2], ["taskkill", "/F"])

    # {
    #   責務: [_kill_tree のPOSIX手順: プロセスグループへSIGKILLを送り、終了済みなら何もしないことを確かめる]
    #   処理: [1: os.killpg と signal.SIGKILL を差し替えて番号を確かめる; 2: ProcessLookupError が出ても落ちないことを確かめる]
    #   引数: []
    #   戻り値: [None: 試験の合否だけを返します]
    # }
    def test_kill_tree_sends_sigkill_to_the_group_and_ignores_finished_groups_on_posix(self):
        # Windowsには os.killpg と signal.SIGKILL が無いので、どのOSでも動くようにそれらを差し替えて確かめます。
        # 実在のプロセスグループを狙わないよう、存在しない番号の偽の子プロセスを使います。
        process = SimpleNamespace(pid=4321)
        with patch.object(runner.os, "killpg", create=True) as killpg, patch.object(runner.signal, "SIGKILL", 9, create=True):
            runner._kill_tree(process, windows=False)
            killpg.assert_called_once_with(4321, 9)
            killpg.side_effect = ProcessLookupError()
            runner._kill_tree(process, windows=False)
            self.assertEqual(killpg.call_count, 2)

    def test_run_one_check_runs_the_named_check_or_fails(self):
        fake = self._fake("run_fake_checks")
        with patch.object(runner, "check_order", return_value=(fake,)):
            self.assertEqual(runner.run_one_check("run_fake_checks", Path("engine"), Path("project"), 5), 0)
            with self.assertRaises(ValueError):
                runner.run_one_check("run_missing_checks", Path("engine"), Path("project"), 5)

    def test_cli_passes_jobs_only_when_given_and_runs_one_check(self):
        with patch.object(runner, "resolve_engine", return_value=Path("engine")), patch.object(runner, "validate_engine", return_value="version"), patch.object(runner, "execute", return_value=0) as execute:
            self.assertEqual(runner.main(["test", "--timeout", "5", "--jobs", "3"]), 0)
            execute.assert_called_once_with("test", Path("engine"), runner.GODOT_PROJECT, 5, False, jobs=3)
        with patch.object(runner, "resolve_engine", return_value=Path("engine")), patch.object(runner, "run_one_check", return_value=5) as one, patch.object(runner, "validate_engine") as validate:
            self.assertEqual(runner.main(["--one", "run_x_checks", "--timeout", "5"]), 5)
            one.assert_called_once_with("run_x_checks", Path("engine"), runner.GODOT_PROJECT, 5)
            validate.assert_not_called()
        with self.assertRaises(SystemExit):
            runner.main(["test", "--jobs", "0"])

    def test_child_command_runs_one_check_in_a_module_process(self):
        command = runner.child_command("run_x_checks", Path("engine"), Path("project"), 5)
        self.assertEqual(command[1:3], ["-m", "scripts.tools.godot_runner"])
        self.assertEqual(command[-2:], ["--one", "run_x_checks"])

    def test_execute_stops_when_the_parallel_run_fails(self):
        with patch.object(runner, "check_scripts", return_value=0), patch.object(runner, "run_ui_checks", return_value=0), patch.object(runner, "run_checks_parallel", return_value=4), patch.object(runner, "check_error_detection") as detection:
            self.assertEqual(runner.execute("test", Path("engine"), Path("project"), 5, True, jobs=3), 4)
            detection.assert_not_called()

    def test_execute_with_jobs_uses_the_parallel_runner(self):
        with patch.object(runner, "check_scripts", return_value=0), patch.object(runner, "run_ui_checks", return_value=0), patch.object(runner, "run_checks_parallel", return_value=0) as parallel, patch.object(runner, "check_error_detection", return_value=0), patch.object(runner, "run_smoke", return_value=0):
            self.assertEqual(runner.execute("test", Path("engine"), Path("project"), 5, True, jobs=2), 0)
            parallel.assert_called_once()
            self.assertEqual(parallel.call_args.args[4], 2)


# {
#   責務: [GodotScriptCheckTests: 構文検査の並列化・構文検査の省略・時間切れの途中出力を確かめる]
#   フィールド: []
# }
class GodotScriptCheckTests(unittest.TestCase):
    # {
    #   責務: [test_parallel_check_returns_first_failure_in_script_order: 並列の構文検査が並び順で最初の失敗の終了コードを返すことを確かめる]
    #   処理: [1: 3本の.gdのうち2本を失敗させる; 2: jobs 3 と jobs 1 のそれぞれで終了コードと呼び出し回数を確かめる]
    #   引数: []
    #   戻り値: [None: 食い違いは試験失敗]
    # }
    def test_parallel_check_returns_first_failure_in_script_order(self):
        with tempfile.TemporaryDirectory() as directory:
            project = Path(directory)
            for name in ("a.gd", "b.gd", "c.gd"):
                (project / name).touch()
            statuses = {"b.gd": 5, "c.gd": 7}

            def fake_run(command, timeout, markers=()):
                # --import には --script が無いので、対象外として成功にします。
                script = Path(command[command.index("--script") + 1]).name if "--script" in command else ""
                return statuses.get(script, 0)

            with patch.object(runner, "run_checked", side_effect=fake_run) as checked:
                self.assertEqual(runner.check_scripts(Path("engine"), project, 5, jobs=3), 5)
                self.assertEqual(checked.call_count, 4)
            # 逐次（jobs 1）は従来どおり最初の失敗で止まります。
            with patch.object(runner, "run_checked", side_effect=fake_run) as checked:
                self.assertEqual(runner.check_scripts(Path("engine"), project, 5), 5)
                self.assertEqual(checked.call_count, 3)

    # {
    #   責務: [test_skip_script_check_is_used_only_for_smoke_and_ui_test: 構文検査の省略が smoke と ui-test だけで効き、test では効かないことを確かめる]
    #   処理: [1: smoke と ui-test を skip_scripts 付きで実行し、構文検査が呼ばれないことを確かめる; 2: test を skip_scripts 付きで実行し、構文検査が呼ばれて失敗で止まることを確かめる]
    #   引数: []
    #   戻り値: [None: 食い違いは試験失敗]
    # }
    def test_skip_script_check_is_used_only_for_smoke_and_ui_test(self):
        with patch.object(runner, "check_scripts", return_value=0) as scripts, patch.object(runner, "run_smoke", return_value=0) as smoke:
            self.assertEqual(runner.execute("smoke", Path("engine"), Path("project"), 5, False, skip_scripts=True), 0)
            scripts.assert_not_called()
            smoke.assert_called_once()
        with patch.object(runner, "check_scripts", return_value=0) as scripts, patch.object(runner, "run_ui_checks", return_value=6) as ui:
            self.assertEqual(runner.execute("ui-test", Path("engine"), Path("project"), 5, False, skip_scripts=True), 6)
            scripts.assert_not_called()
            ui.assert_called_once()
        with patch.object(runner, "check_scripts", return_value=1) as scripts, patch.object(runner, "run_ui_checks") as ui:
            self.assertEqual(runner.execute("test", Path("engine"), Path("project"), 5, True, skip_scripts=True), 1)
            scripts.assert_called_once()
            ui.assert_not_called()

    # {
    #   責務: [test_skip_script_check_flag_is_rejected_for_check_and_test: --skip-script-check を check と test で指定すると argparse の誤りになることを確かめる]
    #   処理: [1: test と check に指定して SystemExit を確かめる; 2: smoke に指定した時だけ execute へ skip_scripts を渡すことを確かめる]
    #   引数: []
    #   戻り値: [None: 食い違いは試験失敗]
    # }
    def test_skip_script_check_flag_is_rejected_for_check_and_test(self):
        for mode in ("test", "check"):
            with self.subTest(mode=mode), patch("sys.stderr", io.StringIO()), self.assertRaises(SystemExit):
                runner.main([mode, "--skip-script-check"])
        with patch.object(runner, "resolve_engine", return_value=Path("engine")), patch.object(runner, "validate_engine", return_value="version"), patch.object(runner, "execute", return_value=0) as execute:
            self.assertEqual(runner.main(["smoke", "--skip-script-check", "--timeout", "5"]), 0)
            execute.assert_called_once_with("smoke", Path("engine"), runner.GODOT_PROJECT, 5, False, skip_scripts=True)
        with patch.object(runner, "resolve_engine", return_value=Path("engine")), patch.object(runner, "validate_engine", return_value="version"), patch.object(runner, "execute", return_value=0) as execute:
            self.assertEqual(runner.main(["smoke", "--timeout", "5"]), 0)
            execute.assert_called_once_with("smoke", Path("engine"), runner.GODOT_PROJECT, 5, False)

    # {
    #   責務: [test_timeout_shows_output_collected_so_far: 時間切れの時に、それまでの出力を表示してから同じ例外を投げ直すことを確かめる]
    #   処理: [1: bytesとstrの出力を持つ時間切れの例外を模擬する; 2: 例外が投げ直されること、出力が表示されることを確かめる]
    #   引数: []
    #   戻り値: [None: 食い違いは試験失敗]
    # }
    def test_timeout_shows_output_collected_so_far(self):
        for stdout, stderr, expected in (
            ("途中の出力\n".encode("utf-8"), None, "途中の出力"),
            (None, "途中のエラー\n", "途中のエラー"),
        ):
            with self.subTest(expected=expected):
                out = io.StringIO()
                error = subprocess.TimeoutExpired("engine", 5, output=stdout, stderr=stderr)
                with patch.object(runner.subprocess, "run", side_effect=error), patch("sys.stdout", out):
                    with self.assertRaises(subprocess.TimeoutExpired):
                        runner.run_checked(["engine"], 5)
                self.assertIn(expected, out.getvalue())


# {
#   責務: [GodotShardTests: --shard による検査の台分けが全検査を一度ずつ入れ、結果と既定の動きを変えず、不正な指定を拒否することを確かめる]
#   フィールド: []
# }
class GodotShardTests(unittest.TestCase):
    # {
    #   責務: [_all_names: 登録された全検査の名前を順に返します]
    #   処理: [1: check_order の関数名を並べる]
    #   引数: []
    #   戻り値: [list[str]: 全検査の名前（依存順）]
    # }
    def _all_names(self):
        return [check.__name__ for check in runner.check_order()]

    def test_every_check_runs_in_exactly_one_shard(self):
        expected = self._all_names()
        for count in (1, 2, 3):
            with self.subTest(count=count):
                names = [check.__name__ for index in range(1, count + 1) for check in runner.shard_checks(runner.check_order(), index, count)]
                self.assertEqual(sorted(names), sorted(expected))
                self.assertEqual(len(names), len(set(names)))

    def test_single_shard_is_the_whole_order_unchanged(self):
        self.assertEqual(runner.shard_checks(runner.check_order(), 1, 1), runner.check_order())

    def test_each_shard_keeps_the_dependency_order(self):
        position = {name: index for index, name in enumerate(self._all_names())}
        for count in (2, 3):
            for index in range(1, count + 1):
                names = [check.__name__ for check in runner.shard_checks(runner.check_order(), index, count)]
                self.assertEqual([position[name] for name in names], sorted(position[name] for name in names))

    def test_unlisted_check_is_included_with_the_default_seconds(self):
        def run_new_unlisted_checks(engine, project, timeout):
            return 0

        checks = runner.check_order() + (run_new_unlisted_checks,)
        self.assertNotIn(run_new_unlisted_checks.__name__, runner.CHECK_SECONDS)
        for count in (2, 3):
            with self.subTest(count=count):
                holders = [index for index in range(1, count + 1) if run_new_unlisted_checks in runner.shard_checks(checks, index, count)]
                self.assertEqual(len(holders), 1)
        self.assertEqual(runner.DEFAULT_CHECK_SECONDS, 10)

    def test_weights_balance_the_shards(self):
        checks = runner.check_order()
        weights = [runner.CHECK_SECONDS.get(check.__name__, runner.DEFAULT_CHECK_SECONDS) for check in checks]
        for count in (2, 3):
            with self.subTest(count=count):
                assignments = runner.shard_assignments(checks, count)
                loads = [sum(weight for weight, shard in zip(weights, assignments) if shard == index) for index in range(count)]
                self.assertLessEqual(max(loads) - min(loads), max(weights))

    def test_weight_table_names_are_registered_checks(self):
        self.assertTrue(set(runner.CHECK_SECONDS) <= set(self._all_names()))

    def test_every_shard_count_gives_the_same_results(self):
        def fake_runner(name, engine, project, timeout, wall_limit):
            ran.append(name)
            return runner.CheckRun(name, 7 if name == "run_tackle_checks" else 0, 0.0, "")

        for count in (1, 2, 3):
            with self.subTest(count=count):
                ran = []
                statuses = []
                with patch("sys.stdout", io.StringIO()):
                    for index in range(1, count + 1):
                        checks = runner.shard_checks(runner.check_order(), index, count)
                        statuses.append(runner.run_checks_parallel(checks, Path("engine"), Path("project"), 5, 2, runner_fn=fake_runner))
                self.assertEqual(sorted(ran), sorted(self._all_names()))
                self.assertEqual(sorted(statuses), [0] * (count - 1) + [7])

    def test_parse_shard_accepts_i_of_n_and_rejects_the_rest(self):
        self.assertEqual(runner.parse_shard("1/2"), (1, 2))
        self.assertEqual(runner.parse_shard("20/20"), (20, 20))
        for value in ("0/2", "3/2", "a/b", "1", "1/0", "-1/2", "1/2/3", ""):
            with self.subTest(value=value):
                with self.assertRaises(argparse.ArgumentTypeError):
                    runner.parse_shard(value)

    def test_cli_rejects_bad_shard_combinations_and_passes_a_valid_one(self):
        with patch("sys.stderr", io.StringIO()):
            for argv in (
                ["test", "--shard", "0/2"],
                ["test", "--shard", "1/2", "--one", "run_x_checks"],
                ["smoke", "--shard", "1/2"],
                ["check", "--shard", "1/2"],
            ):
                with self.subTest(argv=argv), self.assertRaises(SystemExit):
                    runner.main(argv)
        with patch.object(runner, "resolve_engine", return_value=Path("engine")), patch.object(runner, "validate_engine", return_value="version"), patch.object(runner, "execute", return_value=0) as execute:
            self.assertEqual(runner.main(["test", "--timeout", "5", "--shard", "2/2"]), 0)
            execute.assert_called_once_with("test", Path("engine"), runner.GODOT_PROJECT, 5, False, shard=(2, 2))

    def test_execute_shard_two_skips_the_shared_stages(self):
        with patch.object(runner, "check_scripts", return_value=0) as scripts, patch.object(runner, "run_ui_checks", return_value=0) as ui, patch.object(runner, "run_checks_parallel", return_value=0) as parallel, patch.object(runner, "check_error_detection", return_value=0) as detection, patch.object(runner, "run_smoke", return_value=0) as smoke:
            self.assertEqual(runner.execute("test", Path("engine"), Path("project"), 5, True, jobs=2, shard=(2, 2)), 0)
        scripts.assert_called_once_with(Path("engine"), Path("project"), 5, jobs=2, syntax=False)
        ui.assert_not_called()
        smoke.assert_not_called()
        detection.assert_called_once()
        self.assertEqual(parallel.call_args.args[0], runner.shard_checks(runner.check_order(), 2, 2))

    def test_execute_shard_one_runs_the_shared_stages(self):
        with patch.object(runner, "check_scripts", return_value=0) as scripts, patch.object(runner, "run_ui_checks", return_value=0) as ui, patch.object(runner, "run_checks_parallel", return_value=0), patch.object(runner, "check_error_detection", return_value=0), patch.object(runner, "run_smoke", return_value=0) as smoke:
            self.assertEqual(runner.execute("test", Path("engine"), Path("project"), 5, True, jobs=2, shard=(1, 2)), 0)
        scripts.assert_called_once_with(Path("engine"), Path("project"), 5, jobs=2)
        ui.assert_called_once_with(Path("engine"), Path("project"), 5, True)
        smoke.assert_called_once()

    def test_workflow_matrix_has_one_entry_per_os_and_shard(self):
        text = (Path(__file__).resolve().parents[1] / ".github" / "workflows" / "godot-bootstrap.yml").read_text(encoding="utf-8")
        entries = text.split("include:", 1)[1].split("runs-on:", 1)[0].split("- os: ")[1:]
        by_os = {}
        for entry in entries:
            match = re.search(r'shard: "(\d+)/(\d+)"', entry)
            self.assertIsNotNone(match)
            by_os.setdefault(entry.split()[0], []).append((int(match.group(1)), int(match.group(2))))
        self.assertEqual(set(by_os), {"windows-latest", "ubuntu-latest"})
        counts = {count for pairs in by_os.values() for _, count in pairs}
        self.assertEqual(len(counts), 1)
        count = counts.pop()
        for os_name, pairs in by_os.items():
            with self.subTest(os=os_name):
                self.assertEqual(sorted(index for index, _ in pairs), list(range(1, count + 1)))
        self.assertIn("--shard ${{ matrix.shard }}", text)
        self.assertIn(f"matrix.shard == '1/{count}'", text)


if __name__ == "__main__":
    unittest.main()
