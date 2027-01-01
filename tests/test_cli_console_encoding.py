"""cp1252など表せない文字がある出力先でも、CLIの--helpと引数誤りが落ちないことを確かめる試験。"""

from __future__ import annotations

import io
import os
import subprocess
import sys
from pathlib import Path

import pytest

from scripts.tools.cli_parser import ContractArgumentParser


ROOT = Path(__file__).resolve().parents[1]
JAPANESE = "日本語の説明"


# {
#   責務: [_sample_parser: 日本語の説明と引数を持つ共通パーサを作る]
#   処理: [1: 日本語の説明つきのContractArgumentParserを作る; 2: 日本語のhelpを持つ位置引数を足す]
#   引数: []
#   戻り値: [ContractArgumentParser: 試験用の解析器]
# }
def _sample_parser() -> ContractArgumentParser:
    parser = ContractArgumentParser("sample", prog="sample", description=JAPANESE)
    parser.add_argument("target", nargs="?", help=f"{JAPANESE}の対象")
    return parser


# {
#   責務: [_cp1252_stream: cp1252で表せない文字を含むテキスト出力先を作る]
#   処理: [1: バイト列の出力先を作る; 2: cp1252のテキストラッパーで包む]
#   引数: []
#   戻り値: [io.TextIOWrapper: cp1252の出力先。内容はbufferから読む]
# }
def _cp1252_stream() -> io.TextIOWrapper:
    return io.TextIOWrapper(io.BytesIO(), encoding="cp1252")


# {
#   責務: [_bytes_of: テキストラッパーへ書かれたバイト列を取り出す]
#   処理: [1: 書込みを確定する; 2: バッファのバイト列を返す]
#   引数: [stream: 書込み先のテキストラッパー]
#   戻り値: [bytes: 書かれた内容]
# }
def _bytes_of(stream: io.TextIOWrapper) -> bytes:
    stream.flush()
    return stream.buffer.getvalue()


# {
#   責務: [test_help_on_cp1252_stdout_exits_zero: cp1252の標準出力でも--helpが終了コード0で終わることを確かめる]
#   処理: [1: 標準出力をcp1252へ差し替える; 2: --helpを解析し終了コードを確かめる; 3: 日本語が落ちずに出たことを確かめる]
#   引数: [monkeypatch: 標準出力の差し替えに使う]
#   戻り値: [None: 試験結果を検証する]
# }
def test_help_on_cp1252_stdout_exits_zero(monkeypatch):
    stream = _cp1252_stream()
    monkeypatch.setattr(sys, "stdout", stream)
    with pytest.raises(SystemExit) as caught:
        _sample_parser().parse_args(["--help"])
    assert caught.value.code == 0
    text = _bytes_of(stream).decode("cp1252")
    assert "--json" in text
    assert "\\u65e5" in text  # 表せない文字は置き換えて出す


# {
#   責務: [test_usage_error_on_cp1252_stderr_exits_two: cp1252の標準エラーでも引数誤りが終了コード2で終わることを確かめる]
#   処理: [1: 標準エラーをcp1252へ差し替える; 2: 未知の引数で解析する; 3: 終了コード2を確かめる]
#   引数: [monkeypatch: 標準エラーの差し替えに使う]
#   戻り値: [None: 試験結果を検証する]
# }
def test_usage_error_on_cp1252_stderr_exits_two(monkeypatch):
    stream = _cp1252_stream()
    monkeypatch.setattr(sys, "stderr", stream)
    with pytest.raises(SystemExit) as caught:
        _sample_parser().parse_args(["--unknown-option"])
    assert caught.value.code == 2
    assert b"unrecognized arguments" in _bytes_of(stream)


# {
#   責務: [test_json_usage_error_on_cp1252_stdout_exits_two: JSON指定の引数誤りがcp1252の標準出力でも終了コード2になることを確かめる]
#   処理: [1: 標準出力をcp1252へ差し替える; 2: --jsonつきの未知引数で解析する; 3: 終了コード2と標準出力のJSONを確かめる]
#   引数: [monkeypatch: 標準出力の差し替えに使う]
#   戻り値: [None: 試験結果を検証する]
# }
def test_json_usage_error_on_cp1252_stdout_exits_two(monkeypatch):
    stream = _cp1252_stream()
    monkeypatch.setattr(sys, "stdout", stream)
    with pytest.raises(SystemExit) as caught:
        _sample_parser().parse_args(["--json", "--unknown-option"])
    assert caught.value.code == 2
    output = _bytes_of(stream)
    assert b'"status": "fail"' in output
    assert b'"rule": "invalid-usage"' in output


# {
#   責務: [test_help_on_utf8_keeps_japanese: UTF-8の出力先では日本語がそのまま出ることを確かめる]
#   処理: [1: UTF-8の出力先へ--helpの内容を書く; 2: 日本語が1文字も変わらず含まれることを確かめる]
#   引数: []
#   戻り値: [None: 試験結果を検証する]
# }
def test_help_on_utf8_keeps_japanese():
    stream = io.TextIOWrapper(io.BytesIO(), encoding="utf-8")
    _sample_parser().print_help(stream)
    text = _bytes_of(stream).decode("utf-8")
    assert JAPANESE in text
    assert "対象" in text


# {
#   責務: [test_print_help_without_file_uses_stdout: 出力先を省略しても標準出力へ落ちずに書くことを確かめる]
#   処理: [1: 出力先を指定せずにprint_helpを呼ぶ; 2: 標準出力に日本語が出たことを確かめる]
#   引数: [capsys: 標準出力と標準エラーの取得に使う]
#   戻り値: [None: 試験結果を検証する]
# }
def test_print_help_without_file_uses_stdout(capsys):
    _sample_parser().print_help()
    assert JAPANESE in capsys.readouterr().out


# {
#   責務: [test_print_message_without_encoding_does_not_fail: encodingを持たない出力先でも書けることを確かめる]
#   処理: [1: encodingを持たないStringIOへ日本語を書く; 2: 内容がそのまま残ることを確かめる]
#   引数: []
#   戻り値: [None: 試験結果を検証する]
# }
def test_print_message_without_encoding_does_not_fail():
    stream = io.StringIO()
    assert stream.encoding is None
    _sample_parser()._print_message(f"{JAPANESE}\n", stream)
    assert stream.getvalue() == f"{JAPANESE}\n"


# {
#   責務: [test_print_message_none_file_goes_to_stderr: 出力先がNoneならargparseと同じく標準エラーへ書くことを確かめる]
#   処理: [1: 出力先にNoneを渡して書く; 2: 標準エラーに日本語が出たことを確かめる]
#   引数: [capsys: 標準出力と標準エラーの取得に使う]
#   戻り値: [None: 試験結果を検証する]
# }
def test_print_message_none_file_goes_to_stderr(capsys):
    _sample_parser()._print_message(f"{JAPANESE}\n", None)
    captured = capsys.readouterr()
    assert JAPANESE in captured.err
    assert captured.out == ""


# {
#   責務: [test_child_process_help_on_cp1252_exits_zero: 実際のCLIがcp1252の標準出力で--helpを終了コード0で終えることを確かめる]
#   処理: [1: UTF-8の指定を外し、標準出力の文字コードをcp1252にして子プロセスを起動する; 2: 終了コードを確かめる]
#   引数: [module: 起動するモジュール名]
#   戻り値: [None: 試験結果を検証する]
# }
@pytest.mark.parametrize(
    "module",
    [
        "scripts.tools.context_pack",
        "scripts.tools.distribution_layout",
        "scripts.tools.context_docs",
        "scripts.tools.check_changed_format",
        "scripts.tools.godot_stat_usage",
        "scripts.tools.league_stress_test",
        "scripts.tools.team_adjust",
    ],
)
def test_child_process_help_on_cp1252_exits_zero(module):
    env = {key: value for key, value in os.environ.items() if key != "PYTHONUTF8"}
    env["PYTHONIOENCODING"] = "cp1252"
    completed = subprocess.run(
        [sys.executable, "-m", module, "--help"],
        cwd=ROOT,
        env=env,
        capture_output=True,
        timeout=120,
    )
    assert completed.returncode == 0, completed.stderr.decode("cp1252", errors="replace")


# {
#   責務: [test_configure_console_streams_skips_streams_without_reconfigure: reconfigureを持たない出力先があっても標準出力の設定を落とさないことを確かめる]
#   処理: [1: 標準出力と標準エラーを、reconfigureを持たない出力先に差し替える; 2: 設定を呼んでも例外にならないことを確かめる]
#   引数: [monkeypatch: 標準出力と標準エラーの一時差し替え]
#   戻り値: [None: 例外にならなければ試験成功]
# }
def test_configure_console_streams_skips_streams_without_reconfigure(monkeypatch):
    from scripts.tools.cli_render import configure_console_streams

    monkeypatch.setattr(sys, "stdout", io.StringIO())
    monkeypatch.setattr(sys, "stderr", io.StringIO())
    configure_console_streams()
