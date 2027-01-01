"""固定名の一時ファイルを使わない書込みの試験（一時フォルダだけを使う）。"""

from __future__ import annotations

import json
from pathlib import Path
from unittest.mock import patch

import pytest

from scripts.tools.godot_team_oracle_repository import GodotTeamOracleRepository
from scripts.tools.league_evaluation_report import write_json_atomic


PAYLOAD = {"matches": 2, "名前": "テスト"}


# {
#   責務: [expected_report_text: 旧実装と同じ書式の結果JSON文字列を作る（バイト列の比較用）]
#   処理: [1: 日本語をそのまま残し、2文字の字下げでJSONにする; 2: 末尾に改行を付ける]
#   引数: [payload: 書く辞書]
#   戻り値: [str: 旧実装が書いていた文字列]
# }
def expected_report_text(payload: dict) -> str:
    return json.dumps(payload, ensure_ascii=False, indent=2) + "\n"


# {
#   責務: [test_write_json_atomic_keeps_existing_tmp_file: 同名の.tmpという既存ファイルを壊さずに結果を書く]
#   処理: [1: 対象と利用者の.tmpを作る; 2: write_json_atomicを呼ぶ; 3: 利用者の.tmpが残り、対象は旧実装と同じバイト列であることを確かめる]
#   引数: [tmp_path: 一時フォルダ]
#   戻り値: [None: 既存の.tmpが消えたり書き換わったりすればassertion失敗]
# }
def test_write_json_atomic_keeps_existing_tmp_file(tmp_path: Path) -> None:
    target = tmp_path / "report.json"
    user_tmp = tmp_path / "report.json.tmp"
    user_tmp.write_text("USER DATA", encoding="utf-8")

    reference = tmp_path / "reference.json"
    reference.write_text(expected_report_text(PAYLOAD), encoding="utf-8")

    write_json_atomic(target, PAYLOAD)

    assert user_tmp.read_text(encoding="utf-8") == "USER DATA"
    assert target.read_bytes() == reference.read_bytes()


# {
#   責務: [test_write_json_atomic_keeps_original_when_replace_fails: 置換に失敗しても元の内容と一時ファイルの無さを保つ]
#   処理: [1: 旧内容の対象を作る; 2: os.replaceを失敗させる; 3: 例外後も対象が旧内容で、同フォルダに一時ファイルが残らないことを確かめる]
#   引数: [tmp_path: 一時フォルダ]
#   戻り値: [None: 途中状態が残ればassertion失敗]
# }
def test_write_json_atomic_keeps_original_when_replace_fails(tmp_path: Path) -> None:
    target = tmp_path / "report.json"
    target.write_text("OLD", encoding="utf-8")

    with patch("os.replace", side_effect=OSError("replace failed")):
        with pytest.raises(OSError, match="replace failed"):
            write_json_atomic(target, PAYLOAD)

    assert target.read_text(encoding="utf-8") == "OLD"
    assert list(tmp_path.glob("*.tmp")) == []


# {
#   責務: [test_publish_oracle_keeps_existing_tmp_file: 同名のoracle.json.tmpという既存ファイルを消さずに本文を公開する]
#   処理: [1: 利用者の一時ファイルを作る; 2: _publish_oracleを呼ぶ; 3: 一時ファイルが残り、oracle.jsonが本文と一致することを確かめる]
#   引数: [tmp_path: 一時フォルダ]
#   戻り値: [None: 既存の一時ファイルが消えれば、または本文が違えばassertion失敗]
# }
def test_publish_oracle_keeps_existing_tmp_file(tmp_path: Path) -> None:
    user_tmp = tmp_path / "oracle.json.tmp"
    user_tmp.write_text("USER DATA", encoding="utf-8")

    destination = GodotTeamOracleRepository._publish_oracle(tmp_path, '{"ok": true}')

    assert user_tmp.read_text(encoding="utf-8") == "USER DATA"
    assert destination == tmp_path / "oracle.json"
    assert destination.read_text(encoding="utf-8") == '{"ok": true}'


# {
#   責務: [test_publish_oracle_keeps_original_when_replace_fails: 置換に失敗しても旧oracleと一時ファイルの無さを保つ]
#   処理: [1: 旧oracle.jsonを作る; 2: os.replaceを失敗させる; 3: 旧内容が残り、一時ファイルが残らないことを確かめる]
#   引数: [tmp_path: 一時フォルダ]
#   戻り値: [None: 途中状態が残ればassertion失敗]
# }
def test_publish_oracle_keeps_original_when_replace_fails(tmp_path: Path) -> None:
    (tmp_path / "oracle.json").write_text("OLD", encoding="utf-8")

    with patch("os.replace", side_effect=OSError("replace failed")):
        with pytest.raises(OSError, match="replace failed"):
            GodotTeamOracleRepository._publish_oracle(tmp_path, "NEW")

    assert (tmp_path / "oracle.json").read_text(encoding="utf-8") == "OLD"
    assert list(tmp_path.glob("*.tmp")) == []
