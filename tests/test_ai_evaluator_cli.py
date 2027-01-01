"""ai_evaluatorの開発者CLI契約（終了コード・--json・--dry-run・入力エラー・上書き禁止・保存失敗）を確かめる試験。

試合の計算は差し替え、保存先は一時フォルダにする。チーム定義は読むだけ。
"""

from __future__ import annotations

import json
from pathlib import Path

import pytest

from scripts.tools import ai_evaluator as mod


ROOT = Path(__file__).resolve().parents[1]
SMALL_RUN = ["--json", "--matches", "1", "--values", "0", "--processes", "1"]


# {
#   責務: [_fake_job: 試合を動かさず、集計に必要な最小の行を返す]
#   処理: [1: ジョブの値と乱数を写す; 2: 完走扱いの試合結果を作る; 3: 計測値は空にして集計の既定値に任せる]
#   引数: [job: 評価ジョブ]
#   戻り値: [dict: 試合の行]
# }
def _fake_job(job: dict) -> dict:
    return {
        "value": job["value"],
        "seed": job["seed"],
        "target_is_home": job["target_is_home"],
        "simulation": {"reason": "fake", "steps": 1, "elapsed_seconds": 0.1, "game_time": 1.0, "fulltime": True},
        "metrics": {"command_counts": {"パス": 1}},
    }


@pytest.fixture
def ai_dir(tmp_path, monkeypatch):
    folder = tmp_path / "ai"
    monkeypatch.setattr(mod, "OUTPUT_DIR", folder)
    monkeypatch.setattr(mod, "_run_evaluation_job", _fake_job)
    return folder


def _json_of(text: str) -> dict:
    return json.loads(text)


def test_json_run_writes_json_and_csv_and_prints_one_json(ai_dir, capsys):
    code = mod.main(SMALL_RUN)
    result = _json_of(capsys.readouterr().out)
    assert code == 0
    assert result["status"] == "pass"
    written = sorted(path.suffix for path in ai_dir.iterdir())
    assert written == [".csv", ".json"]


def test_dry_run_writes_nothing_and_exits_zero(ai_dir, capsys):
    code = mod.main(["--json", "--dry-run", "--matches", "1", "--values", "0"])
    result = _json_of(capsys.readouterr().out)
    assert code == 0
    assert result["summary"]["dry_run"] is True
    assert result["summary"]["jobs"] == 1
    assert not ai_dir.exists()


@pytest.mark.parametrize(
    "argv, rule",
    [
        (["--json", "--team", "__no_such_team__"], "unknown-team"),
        (["--json", "--parameter", "__no_such_param__"], "unknown-parameter"),
        (["--json", "--values", "abc"], "invalid-value"),
        (["--json", "--values", "9999"], "invalid-value"),
        (["--json", "--values", ",,"], "invalid-value"),
        (["--json", "--matches", "0"], "invalid-value"),
        (["--json", "--processes", "many"], "invalid-processes"),
        (["--json", "--processes", "0"], "invalid-processes"),
    ],
)
def test_input_errors_are_usage_exit_two_without_writing(ai_dir, argv, rule, capsys):
    code = mod.main(argv)
    result = _json_of(capsys.readouterr().out)
    assert code == 2
    assert result["errors"][0]["rule"] == rule
    assert not ai_dir.exists()


def test_same_second_never_overwrites_existing_files(ai_dir, monkeypatch, capsys):
    monkeypatch.setattr(mod, "_stamp", lambda: "ai_evaluation_FIXED")
    ai_dir.mkdir(parents=True)
    (ai_dir / "ai_evaluation_FIXED.json").write_text("KEEP", encoding="utf-8")
    code = mod.main(SMALL_RUN)
    capsys.readouterr()
    assert code == 0
    assert (ai_dir / "ai_evaluation_FIXED.json").read_text(encoding="utf-8") == "KEEP"
    assert (ai_dir / "ai_evaluation_FIXED_2.json").exists()
    assert (ai_dir / "ai_evaluation_FIXED_2.csv").exists()


def test_csv_failure_removes_the_json_written_by_this_run(ai_dir, monkeypatch, capsys):
    real_write = mod.atomic_write_bytes

    def fail_csv(path, data):
        if str(path).endswith(".csv"):
            raise OSError("CSVを書けません")
        return real_write(path, data)

    monkeypatch.setattr(mod, "atomic_write_bytes", fail_csv)
    code = mod.main(SMALL_RUN)
    result = _json_of(capsys.readouterr().out)
    assert code == 3
    assert result["errors"][0]["rule"] == "io-error"
    assert not list(ai_dir.glob("*.json"))
    assert not list(ai_dir.glob("*.csv"))


def test_evaluate_return_value_is_unchanged(ai_dir, monkeypatch):
    import argparse

    args = argparse.Namespace(
        team="",
        opponent="",
        parameter="インテリジェンス",
        values="0",
        matches=1,
        game_minutes=15.0,
        full_match=False,
        wall_seconds=30.0,
        processes="1",
        max_processes=8,
        cpu_limit=None,
        seed=72401,
    )
    report, json_path, csv_path = mod.evaluate(args)
    assert report["values"] == [0]
    assert json_path.parent == ai_dir and csv_path.suffix == ".csv"


def test_ai_launcher_returns_exit_code_after_optional_pause():
    text = (ROOT / "run_ai_evaluator.bat").read_bytes().decode("utf-8")
    assert text.index("chcp 65001") < text.index("ai_evaluator")
    assert 'set "KADOKA_EXIT_CODE=%ERRORLEVEL%"' in text
    assert 'if not "%KADOKA_NO_PAUSE%"=="1" pause' in text
    assert text.index("pause") < text.index("exit /b %KADOKA_EXIT_CODE%")
    assert text.rstrip().endswith("exit /b %KADOKA_EXIT_CODE%")
