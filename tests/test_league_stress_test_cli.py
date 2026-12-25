"""league_stress_testの設定の優先順位・dry-run・出力先・結果の保存を、ゲームを起動せずに検査する試験。"""

from __future__ import annotations

import json
import time
from types import SimpleNamespace

import pytest

from scripts.tools import league_stress_test as stress


# {
#   責務: [_settings: 引数と環境変数から、試験用の設定を作る]
#   処理: [1: 引数を解析する; 2: 与えた環境変数で設定を決める]
#   引数: [argv: 引数列; environ: 環境変数の対応表]
#   戻り値: [StressSettings: 決まった設定]
# }
def _settings(argv, environ=None):
    return stress.resolve_settings(stress.build_parser().parse_args(argv), environ or {})


# {
#   責務: [_refusing_factory: 呼ばれたら失敗する差し替えを作る（ゲームを起動していないことの確認用）]
#   処理: [1: 呼出し時にAssertionErrorを投げる関数を返す]
#   引数: []
#   戻り値: [callable: ゲーム生成の差し替え]
# }
def _refusing_factory():
    def factory(settings):
        raise AssertionError("ゲームを起動してはいけません")

    return factory


# {
#   責務: [test_arguments_override_environment_and_defaults: 引数が環境変数より優先し、環境変数が既定より優先することを確認する]
#   処理: [1: 引数で試合数を指定する; 2: 引数の無い速度は環境変数を使う; 3: 引数の無い秒数は既定値を使う]
#   引数: []
#   戻り値: [None: 優先順位が違えば試験失敗]
# }
def test_arguments_override_environment_and_defaults():
    environ = {"KADOKA_STRESS_MATCHES": "40", "KADOKA_STRESS_SPEED": "3"}
    settings = _settings(["--matches", "5"], environ)
    assert settings.matches == 5
    assert settings.speed == 3
    assert settings.seconds == stress.DEFAULT_SECONDS
    assert _settings([], {}).matches == stress.DEFAULT_MATCHES


# {
#   責務: [test_lower_bounds_and_legacy_flag_are_applied: 下限未満は下限にし、旧方式は環境変数か引数で有効になることを確認する]
#   処理: [1: 試合数0・秒1を下限へ直す; 2: 環境変数KADOKA_STRESS_LEGACY=1で旧方式にする; 3: 引数でも旧方式にできることを確認する]
#   引数: []
#   戻り値: [None: 下限や旧方式の扱いが違えば試験失敗]
# }
def test_lower_bounds_and_legacy_flag_are_applied():
    low = _settings(["--matches", "0", "--seconds", "1", "--speed", "0"], {})
    assert (low.matches, low.seconds, low.speed) == (stress.MIN_MATCHES, stress.MIN_SECONDS, stress.MIN_SPEED)
    assert _settings([], {"KADOKA_STRESS_LEGACY": "1"}).legacy_visible_update is True
    assert _settings(["--legacy-visible-update"], {}).legacy_visible_update is True
    assert _settings([], {"KADOKA_STRESS_LEGACY": "0"}).legacy_visible_update is False


# {
#   責務: [test_dry_run_reports_plan_without_starting_game: dry-runが計画だけを出し、ゲームもログも作らないことを確認する]
#   処理: [1: 保存先を一時フォルダへ差し替える; 2: --dry-run --jsonで0を確認する; 3: 保存先が空のままであることを確認する]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 保存先の差し替え; capsys: 標準出力の捕捉]
#   戻り値: [None: 起動や保存があれば試験失敗]
# }
def test_dry_run_reports_plan_without_starting_game(tmp_path, monkeypatch, capsys):
    monkeypatch.setattr(stress, "LOG_DIR", tmp_path / "logs")
    assert stress.main(["--dry-run", "--json", "--matches", "3"], game_factory=_refusing_factory()) == 0
    payload = json.loads(capsys.readouterr().out)
    assert payload["summary"]["dry_run"] is True
    assert payload["summary"]["matches"] == 3
    assert not (tmp_path / "logs").exists()


# {
#   責務: [test_existing_output_is_refused_before_running: 上書き禁止の既存の--outputを、起動の前に終了コード2で断ることを確認する]
#   処理: [1: 既存ファイルを用意する; 2: 起動せずに2とoutput-existsを確認する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉]
#   戻り値: [None: 起動したら試験失敗]
# }
def test_existing_output_is_refused_before_running(tmp_path, capsys):
    report = tmp_path / "report.json"
    report.write_text("{}", encoding="utf-8")
    assert stress.main(["--json", "--output", str(report)], game_factory=_refusing_factory()) == 2
    assert json.loads(capsys.readouterr().out)["errors"][0]["rule"] == "output-exists"
    assert report.read_text(encoding="utf-8") == "{}"


# {
#   責務: [test_run_writes_output_and_warns_on_time_limit: 実行の結果を--outputに書き、時間切れを警告にして終了コード0にすることを確認する]
#   処理: [1: 結果を出す偽のゲームを作る; 2: --json --outputで0を確認する; 3: 警告と保存先の内容を確認する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉]
#   戻り値: [None: 結果が違えば試験失敗]
# }
def test_run_writes_output_and_warns_on_time_limit(tmp_path, capsys):
    log = tmp_path / "log.json"

    class FakeGame:
        def __init__(self, settings):
            self.summary = {}
            self.log_path = None
            self._summary_written = False

        def run(self):
            self.summary = {"measurement_limit_reached": True, "played_matches": 2, "elapsed_seconds": 1.5}
            self.log_path = log
            self._summary_written = True

        def _write_summary(self, *, timed_out):
            raise AssertionError("既に書いてあるため呼ばれない想定です")

    report = tmp_path / "report.json"
    assert stress.main(["--json", "--output", str(report)], game_factory=FakeGame) == 0
    payload = json.loads(capsys.readouterr().out)
    assert payload["status"] == "pass"
    assert payload["warnings"][0]["rule"] == "measurement-limit-reached"
    assert json.loads(report.read_text(encoding="utf-8"))["played_matches"] == 2


# {
#   責務: [test_summary_is_written_even_when_run_fails: 実行が例外で終わっても計測結果を必ず書くことを確認する]
#   処理: [1: 例外を投げる偽のゲームを作る; 2: 例外が伝わり、timed_out=Trueの結果書込みが呼ばれたことを確認する]
#   引数: []
#   戻り値: [None: 書込みが無ければ試験失敗]
# }
def test_summary_is_written_even_when_run_fails():
    calls = []

    class FailingGame:
        _summary_written = False
        summary = {}
        log_path = None

        def __init__(self, settings):
            pass

        def run(self):
            raise RuntimeError("途中で失敗")

        def _write_summary(self, *, timed_out):
            calls.append(timed_out)

    # 実行の例外は終了コード3の結果にし、結果の保存（finally）は行われたままにする。
    assert stress.main([], game_factory=FailingGame) == 3
    assert calls == [True]


# {
#   責務: [test_build_fixtures_pairs_distinct_teams: 対戦表が同じチームの組にならず、有効なチームが足りない時は例外にすることを確認する]
#   処理: [1: 3チームで4試合の対戦表を作る; 2: 各試合のホームとアウェイが違うことを確認する; 3: 1チームだけで例外になることを確認する]
#   引数: []
#   戻り値: [None: 対戦表の規則が違えば試験失敗]
# }
def test_build_fixtures_pairs_distinct_teams():
    teams = [{"id": str(i), "name": f"T{i}"} for i in range(3)]
    game = SimpleNamespace(team_choices=teams, league_manager=SimpleNamespace(year=2026, day=1))
    fixtures = stress.build_fixtures(game, 4)
    assert len(fixtures) == 4
    assert all(fixture["home_id"] != fixture["away_id"] for fixture in fixtures)
    with pytest.raises(RuntimeError):
        stress.build_fixtures(SimpleNamespace(team_choices=teams[:1], league_manager=None), 2)


# {
#   責務: [test_timing_summary_counts_thresholds: 時間の要約が件数と閾値超えを正しく数えることを確認する]
#   処理: [1: 空の列を確認する; 2: 33ms・50msを超える値を数える]
#   引数: []
#   戻り値: [None: 集計が違えば試験失敗]
# }
def test_timing_summary_counts_thresholds():
    empty = stress.NinetyMatchStressGame._timing_summary([])
    assert empty["samples"] == 0
    summary = stress.NinetyMatchStressGame._timing_summary([0.01, 0.04, 0.06])
    assert (summary["samples"], summary["over_33ms"], summary["over_50ms"]) == (3, 2, 1)


# {
#   責務: [test_write_summary_saves_and_reports_to_stderr_in_json_mode: 結果の保存と、JSON指定時に進行を標準エラーへ回すことを確認する]
#   処理: [1: 初期化を通さず必要な属性だけ持つ対象を作る; 2: 保存先を一時フォルダへ差し替える; 3: 結果を書かせ、ファイルと標準エラーを確認する]
#   引数: [tmp_path: 一時フォルダ; monkeypatch: 保存先の差し替え; capsys: 標準出力と標準エラーの捕捉]
#   戻り値: [None: 保存や出力先が違えば試験失敗]
# }
def test_write_summary_saves_and_reports_to_stderr_in_json_mode(tmp_path, monkeypatch, capsys):
    monkeypatch.setattr(stress, "LOG_DIR", tmp_path / "logs")
    game = stress.NinetyMatchStressGame.__new__(stress.NinetyMatchStressGame)
    game._settings = stress.StressSettings(2, 1, 5.0, False, True, None, False, False)
    played = {"played": True, "watched": True, "home_name": "A", "away_name": "B", "home_score": 1, "away_score": 0}
    game.league_manager = SimpleNamespace(fixtures=[played])
    game._stress_started = time.perf_counter()
    game._summary_written = False
    game._session_errors = []
    game._session_result_count = 0
    game._playing_frame_intervals = []
    game._postmatch_frame_intervals = []
    game._draw_times = []
    game._match_update_times = []
    game._league_poll_times = []
    game._write_summary(timed_out=False)
    captured = capsys.readouterr()
    assert captured.out == ""
    assert "STRESS90_RESULT" in captured.err
    assert game.log_path is not None and game.log_path.is_file()
    assert json.loads(game.log_path.read_text(encoding="utf-8"))["rendered_score"] == "A 1-0 B"


# {
#   責務: [_failing_game_class: 計測を終えたが--outputの書込みで失敗する偽のゲームを作る（書込み失敗の試験で使う）]
#   処理: [1: 結果を持つゲームの型を作る; 2: log_pathは引数の値を使う]
#   引数: [log: 保存済みの計測結果のパス、無い場合はNone]
#   戻り値: [type: 偽のゲームの型]
# }
def _failing_game_class(log):
    class FakeGame:
        def __init__(self, settings):
            self.summary = {}
            self.log_path = log
            self._summary_written = False

        def run(self):
            self.summary = {"played_matches": 2}
            self._summary_written = True

    return FakeGame


# {
#   責務: [test_output_write_failure_is_execution_error_in_json: --outputの書込み失敗をJSONで終了コード3にし、保存済みの計測結果だけartifactsに残すことを確認する]
#   処理: [1: 書込みをOSErrorにする; 2: JSONのエラーとartifactsを確認する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉; monkeypatch: 書込みの差し替え]
#   戻り値: [None: 結果が違えば試験失敗]
# }
@pytest.mark.parametrize("with_log", [True, False])
def test_output_write_failure_is_execution_error_in_json(tmp_path, capsys, monkeypatch, with_log):
    def broken_write(path, text, encoding):
        raise OSError("disk full")

    monkeypatch.setattr(stress, "atomic_write_text", broken_write)
    log = tmp_path / "saved.json" if with_log else None
    report = tmp_path / "report.json"
    code = stress.main(["--json", "--output", str(report)], game_factory=_failing_game_class(log))
    assert code == 3
    payload = json.loads(capsys.readouterr().out)
    assert payload["errors"][0]["rule"] == "output-write-failed"
    assert payload["artifacts"] == ([{"path": str(log), "action": "modified"}] if with_log else [])
    assert not report.exists()


# {
#   責務: [test_output_write_failure_is_execution_error_in_human_mode: 人向けの表示でも書込み失敗を終了コード3にすることを確認する]
#   処理: [1: 書込みをOSErrorにする; 2: 終了コード3と表示の内容を確認する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉; monkeypatch: 書込みの差し替え]
#   戻り値: [None: 結果が違えば試験失敗]
# }
def test_output_write_failure_is_execution_error_in_human_mode(tmp_path, capsys, monkeypatch):
    def broken_write(path, text, encoding):
        raise OSError("disk full")

    monkeypatch.setattr(stress, "atomic_write_text", broken_write)
    code = stress.main(["--output", str(tmp_path / "report.json")], game_factory=_failing_game_class(None))
    assert code == 3
    assert "output-write-failed" in capsys.readouterr().err


# {
#   責務: [test_output_parent_missing_is_usage_error_before_run: 親フォルダが無い--outputを、計測の前に終了コード2で断ることを確認する]
#   処理: [1: 親フォルダが無いパスを指定する; 2: 起動せずに2とoutput-parent-missingを確認する]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉]
#   戻り値: [None: 結果が違えば試験失敗]
# }
def test_output_parent_missing_is_usage_error_before_run(tmp_path, capsys):
    report = tmp_path / "no_such_folder" / "report.json"
    assert stress.main(["--json", "--output", str(report)], game_factory=_refusing_factory()) == 2
    assert json.loads(capsys.readouterr().out)["errors"][0]["rule"] == "output-parent-missing"


# {
#   責務: [test_bad_environment_is_usage_error_json: 環境変数の数値の誤りをゲーム起動前にJSONの終了コード2へ変えることを確かめる]
#   処理: [1: KADOKA_STRESS_MATCHESに数値でない値を入れる; 2: ゲームを作らずに終了コード2になることを確かめる; 3: JSONのエラーを確かめる]
#   引数: [capsys: 標準出力の捕捉; monkeypatch: 環境変数の差し替え]
#   戻り値: [None: 判定が違えば試験失敗]
# }
def test_bad_environment_is_usage_error_json(capsys, monkeypatch):
    monkeypatch.setenv("KADOKA_STRESS_MATCHES", "abc")
    assert stress.main(["--json"], game_factory=_refusing_factory()) == 2
    payload = json.loads(capsys.readouterr().out)
    assert payload["errors"][0]["rule"] == "invalid-environment"


# {
#   責務: [test_run_exception_is_execution_error_without_traceback: ゲームの例外を終了コード3のJSONにし、--debugなしでstack traceを出さないことを確かめる]
#   処理: [1: 実行で例外を投げるゲームを渡す; 2: 終了コード3と標準出力のJSON1つを確かめる; 3: 標準エラーにTracebackが無いことを確かめる]
#   引数: [capsys: 標準出力と標準エラーの捕捉]
#   戻り値: [None: 判定が違えば試験失敗]
# }
def test_run_exception_is_execution_error_without_traceback(capsys):
    class BrokenGame:
        def __init__(self, settings):
            self.summary = {}
            self.log_path = None
            self._summary_written = True

        def run(self):
            raise RuntimeError("boom")

    assert stress.main(["--json"], game_factory=BrokenGame) == 3
    captured = capsys.readouterr()
    payload = json.loads(captured.out)
    assert payload["errors"][0]["rule"] == "run-failed"
    assert "Traceback" not in captured.err


# {
#   責務: [test_json_stdout_has_only_result: --jsonの時、ゲーム中の標準出力の診断が結果のJSONに混ざらないことを確かめる]
#   処理: [1: 生成と実行の中で標準出力へ書くゲームを渡す; 2: 終了コード0を確かめる; 3: 標準出力がJSON1つだけで、診断は標準エラーに出ることを確かめる]
#   引数: [capsys: 標準出力と標準エラーの捕捉]
#   戻り値: [None: 判定が違えば試験失敗]
# }
def test_json_stdout_has_only_result(capsys):
    class NoisyGame:
        def __init__(self, settings):
            print("load_team_config diagnostic")
            self.summary = {"played_matches": 0}
            self.log_path = None
            self._summary_written = True

        def run(self):
            print("run diagnostic")

    assert stress.main(["--json"], game_factory=NoisyGame) == 0
    captured = capsys.readouterr()
    payload = json.loads(captured.out)
    assert payload["status"] == "pass"
    assert "diagnostic" in captured.err


# {
#   責務: [test_run_failure_with_saved_log_is_partial: 実行の例外の後に診断ログが保存済みなら、終了コード4にしてそのログをartifactsへ入れることを確かめる]
#   処理: [1: 実行で例外を投げ、保存時に診断ログを作る偽のゲームを渡す; 2: 終了コード4とJSONの状態語partialを確かめる; 3: artifactsに診断ログが入り、メッセージに診断ログが残ったと書かれていることを確かめる]
#   引数: [tmp_path: 一時フォルダ; capsys: 標準出力の捕捉]
#   戻り値: [None: 判定が違えば試験失敗]
# }
def test_run_failure_with_saved_log_is_partial(tmp_path, capsys):
    log = tmp_path / "diagnostic.json"

    class LoggingFailingGame:
        def __init__(self, settings):
            self.summary = {}
            self.log_path = None
            self._summary_written = False

        def run(self):
            raise RuntimeError("途中で失敗")

        def _write_summary(self, *, timed_out):
            self._summary_written = True
            log.write_text("{}", encoding="utf-8")
            self.log_path = log

    assert stress.main(["--json"], game_factory=LoggingFailingGame) == 4
    result = json.loads(capsys.readouterr().out)
    assert result["status"] == "partial"
    assert result["artifacts"] == [{"path": str(log), "action": "modified"}]
    assert result["errors"][0]["rule"] == "run-failed"
    assert "診断ログは残っています" in result["summary"]["message"]


# {
#   責務: [test_run_failure_without_log_is_execution_error: 診断ログが無い実行の例外は終了コード3のままで、artifactsを空にすることを確かめる]
#   処理: [1: 生成の段階と実行の段階の両方で例外になる偽のゲームを渡す; 2: どちらも終了コード3・状態語failを確かめる; 3: artifactsが空であることを確かめる]
#   引数: [capsys: 標準出力の捕捉; fail_at: 例外を投げる段階（"factory"または"run"）]
#   戻り値: [None: 判定が違えば試験失敗]
# }
@pytest.mark.parametrize("fail_at", ["factory", "run"])
def test_run_failure_without_log_is_execution_error(capsys, fail_at):
    class NoLogGame:
        def __init__(self, settings):
            if fail_at == "factory":
                raise RuntimeError("生成で失敗")
            self.summary = {}
            self.log_path = None
            self._summary_written = False

        def run(self):
            raise RuntimeError("途中で失敗")

        def _write_summary(self, *, timed_out):
            self._summary_written = True

    assert stress.main(["--json"], game_factory=NoLogGame) == 3
    result = json.loads(capsys.readouterr().out)
    assert result["status"] == "fail"
    assert result["artifacts"] == []
    assert result["errors"][0]["rule"] == "run-failed"
