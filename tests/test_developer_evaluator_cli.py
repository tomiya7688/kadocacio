"""developer_league_evaluatorの開発者CLI契約（終了コード・--json・--dry-run・入力エラー・上書き・中断）を確かめる試験。

試合計算はランナーごと差し替え、実際のセーブ・ログには触れない。保存先は一時フォルダにする。
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

import pytest

from scripts.tools import developer_league_evaluator as mod


ROOT = Path(__file__).resolve().parents[1]


# {
#   責務: [_runner_class: 試合を動かさず、指定の状態を返す評価ランナーの差し替えを作る]
#   処理: [1: 保存先フォルダと集計・errors.jsonlの場所を持つ; 2: 初期化で指定の例外を投げられる; 3: runは指定の状態の集計を返す]
#   引数: [status: runが返す状態; init_error: 初期化で投げる例外（無ければNone）]
#   戻り値: [type: 差し替え用のランナークラス]
# }
def _runner_class(status: str, *, init_error: BaseException | None = None) -> type:
    class FakeRunner:
        def __init__(self, config, output_dir, *, checkpoint=None):
            if init_error is not None:
                raise init_error
            self.output_dir = Path(output_dir)
            self.output_dir.mkdir(parents=True, exist_ok=True)
            self.summary_path = self.output_dir / "summary.json"
            self.errors_path = self.output_dir / "errors.jsonl"

        def run(self):
            self.summary_path.write_text("{}", encoding="utf-8")
            return {"status": status, "completed_matches": 3, "completed_seasons": 0, "failed_matches": 0}

    return FakeRunner


@pytest.fixture
def dev_dir(tmp_path, monkeypatch):
    folder = tmp_path / "dev"
    monkeypatch.setattr(mod, "DEVELOPMENT_EVALUATION_DIR", folder)
    return folder


# {
#   責務: [_json_of: 標準出力がJSON一つだけであることを確かめて読む]
#   処理: [1: 標準出力全体をJSONとして読む（余分な文字があれば例外）]
#   引数: [text: 標準出力]
#   戻り値: [dict: 結果のJSON]
# }
def _json_of(text: str) -> dict:
    return json.loads(text)


def test_json_run_prints_single_json_and_exits_zero(dev_dir, monkeypatch, capsys):
    monkeypatch.setattr(mod, "LeagueEvaluationRunner", _runner_class("completed"))
    code = mod.main(["--json", "--output-name", "run1"])
    result = _json_of(capsys.readouterr().out)
    assert code == 0
    assert result["status"] == "pass"
    assert result["summary"]["status"] == "completed"
    assert result["summary"]["completed_matches"] == 3
    assert result["summary"]["summary_path"].endswith("summary.json")
    assert (dev_dir / "run1" / "summary.json").exists()


def test_error_status_is_partial_exit_four(dev_dir, monkeypatch, capsys):
    monkeypatch.setattr(mod, "LeagueEvaluationRunner", _runner_class("error"))
    code = mod.main(["--json", "--output-name", "run_err"])
    result = _json_of(capsys.readouterr().out)
    assert code == 4
    assert result["status"] == "partial"
    assert result["errors"][0]["rule"] == "run-failed"


def test_interrupted_status_is_partial_with_resume_hint(dev_dir, monkeypatch, capsys):
    monkeypatch.setattr(mod, "LeagueEvaluationRunner", _runner_class("interrupted"))
    code = mod.main(["--json", "--output-name", "run_int"])
    result = _json_of(capsys.readouterr().out)
    assert code == 4
    assert result["errors"][0]["rule"] == "interrupted"


def test_keyboard_interrupt_before_run_is_exit_three(dev_dir, monkeypatch, capsys):
    monkeypatch.setattr(mod, "LeagueEvaluationRunner", _runner_class("completed", init_error=KeyboardInterrupt()))
    code = mod.main(["--json", "--output-name", "run_ctrlc"])
    result = _json_of(capsys.readouterr().out)
    assert code == 3
    assert result["errors"][0]["rule"] == "interrupted"


def test_dry_run_writes_nothing(dev_dir, monkeypatch, capsys):
    monkeypatch.setattr(mod, "LeagueEvaluationRunner", _runner_class("completed"))
    code = mod.main(["--json", "--dry-run", "--output-name", "plan_only"])
    result = _json_of(capsys.readouterr().out)
    assert code == 0
    assert result["summary"]["dry_run"] is True
    assert result["summary"]["template_id"] == "default"
    assert not dev_dir.exists()


def test_dry_run_with_output_warns_and_does_not_write(dev_dir, tmp_path, monkeypatch, capsys):
    monkeypatch.setattr(mod, "LeagueEvaluationRunner", _runner_class("completed"))
    target = tmp_path / "result.json"
    code = mod.main(["--json", "--dry-run", "--output", str(target), "--output-name", "plan2"])
    result = _json_of(capsys.readouterr().out)
    assert code == 0
    assert result["warnings"][0]["rule"] == "dry-run-no-output"
    assert not target.exists()


def test_list_templates_json_is_machine_readable(capsys):
    code = mod.main(["--list-templates", "--json"])
    result = _json_of(capsys.readouterr().out)
    assert code == 0
    assert result["summary"]["templates"][0]["id"] == "default"


def test_list_templates_text_keeps_tab_format(capsys):
    assert mod.main(["--list-templates"]) == 0
    first = capsys.readouterr().out.splitlines()[0]
    assert first.split("\t")[0] == "default"


@pytest.mark.parametrize(
    "argv, rule",
    [
        (["--json", "--template", "__no_such__"], "unknown-template"),
        (["--json", "--leagues", "__no_such_league__"], "unknown-league"),
        (["--json", "--processes", "abc"], "invalid-processes"),
        (["--json", "--processes", "0"], "invalid-processes"),
    ],
)
def test_input_errors_are_usage_exit_two(dev_dir, argv, rule, capsys):
    code = mod.main(argv)
    result = _json_of(capsys.readouterr().out)
    assert code == 2
    assert result["errors"][0]["rule"] == rule


def test_resume_missing_is_usage_exit_two(dev_dir, tmp_path, capsys):
    code = mod.main(["--json", "--resume", str(tmp_path / "none")])
    result = _json_of(capsys.readouterr().out)
    assert code == 2
    assert result["errors"][0]["rule"] == "resume-not-found"


def test_resume_broken_json_is_validation_exit_one(dev_dir, tmp_path, capsys):
    folder = tmp_path / "ck"
    folder.mkdir()
    (folder / "checkpoint.json").write_text("{broken", encoding="utf-8")
    code = mod.main(["--json", "--resume", str(folder)])
    result = _json_of(capsys.readouterr().out)
    assert code == 1
    assert result["errors"][0]["rule"] == "invalid-json"


def test_resume_without_config_is_validation_exit_one(dev_dir, tmp_path, capsys):
    folder = tmp_path / "ck2"
    folder.mkdir()
    (folder / "checkpoint.json").write_text("[1, 2]", encoding="utf-8")
    code = mod.main(["--json", "--resume", str(folder)])
    result = _json_of(capsys.readouterr().out)
    assert code == 1
    assert result["errors"][0]["rule"] == "invalid-data"


def test_existing_output_is_not_overwritten(dev_dir, tmp_path, capsys):
    target = tmp_path / "result.json"
    target.write_text("KEEP", encoding="utf-8")
    code = mod.main(["--json", "--output", str(target), "--output-name", "noover"])
    result = _json_of(capsys.readouterr().out)
    assert code == 2
    assert result["errors"][0]["rule"] == "output-exists"
    assert target.read_text(encoding="utf-8") == "KEEP"


def test_output_write_failure_keeps_old_file_and_reports_partial(dev_dir, tmp_path, monkeypatch, capsys):
    monkeypatch.setattr(mod, "LeagueEvaluationRunner", _runner_class("completed"))

    def boom(path, text, **kwargs):
        raise OSError("書けません")

    monkeypatch.setattr(mod, "atomic_write_text", boom)
    target = tmp_path / "result.json"
    code = mod.main(["--json", "--output", str(target), "--output-name", "savefail"])
    result = _json_of(capsys.readouterr().out)
    assert code == 4
    assert result["errors"][-1]["rule"] == "output-write-failed"
    assert not target.exists()
    assert all(item["action"] != "report" for item in result["artifacts"])


def test_output_inside_checkpoint_folder_is_conflict(dev_dir, monkeypatch, capsys):
    monkeypatch.setattr(mod, "LeagueEvaluationRunner", _runner_class("completed"))
    code = mod.main(["--json", "--dry-run", "--output", str(dev_dir / "same" / "checkpoint.json"), "--output-name", "same"])
    result = _json_of(capsys.readouterr().out)
    assert code == 2
    assert result["errors"][0]["rule"] == "output-conflicts"


@pytest.mark.parametrize("module", ["scripts.tools.developer_league_evaluator", "scripts.tools.ai_evaluator"])
def test_help_on_cp1252_console_exits_zero(module):
    env = dict(os.environ, PYTHONIOENCODING="cp1252", SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy")
    proc = subprocess.run(
        [sys.executable, "-m", module, "--help"], cwd=ROOT, env=env, capture_output=True, timeout=180
    )
    assert proc.returncode == 0, proc.stderr.decode("utf-8", "replace")[-500:]
