"""リーグ試合の種（league_fixture_seed）のPython参照値を、Godot検査用のfixtureとして書き出します。

試合全体の照合ではなく、種の一致だけを確かめるための期待値です。
"""

from __future__ import annotations

import json
from pathlib import Path

from scripts.core.match_seed import league_fixture_seed
from scripts.core.paths import USER_LOG_DIR

FIXTURE_ROOT = USER_LOG_DIR / "godot" / "league_match"
FIXTURE_NAME = "league_match_seed_oracle.json"
FORMAT_NAME = "kadocalcio.league-match-seed-oracle"
FORMAT_VERSION = 1
# 先頭ビットが立つ（符号付き64bitで負になる）種を含めるための探索上限です。
SEARCH_LIMIT = 4096


# {
#   責務: [_high_bit_case: 種が2^63以上（先頭ビットが立つ）になる試合IDを探します]
#   処理: [1: 試合IDを順に作る; 2: 種の先頭バイトが0x80以上になったら採用する; 3: 見つからなければ例外にする]
#   引数: []
#   戻り値: [dict: fixture_id・home_name・away_name・seed（10進文字列）]
# }
def _high_bit_case() -> dict:
    for index in range(SEARCH_LIMIT):
        fixture_id = f"HB{index}"
        seed = league_fixture_seed(fixture_id, "大阪SC", "名古屋")
        if seed >= 2**63:
            return {"fixture_id": fixture_id, "home_name": "大阪SC", "away_name": "名古屋", "seed": str(seed)}
    raise RuntimeError("no high-bit seed found within the search limit")


# {
#   責務: [build_cases: 種の検査に使う試合の一覧を、Pythonの値と一緒に作ります]
#   処理: [1: 日本語名・空文字・先頭ビットが立つ種を含む固定の組を作る; 2: 各組のseedをleague_fixture_seedで求める]
#   引数: []
#   戻り値: [list[dict]: fixture_id・home_name・away_name・seed（10進文字列）の配列]
# }
def build_cases() -> list[dict]:
    raw = [
        ("1", "東京FC", "大阪SC"),
        ("fixture-日本語", "", "名古屋"),
        ("", "", ""),
        ("42", "Alpha", "alpha"),
    ]
    cases = [
        {
            "fixture_id": fixture_id,
            "home_name": home,
            "away_name": away,
            "seed": str(league_fixture_seed(fixture_id, home, away)),
        }
        for fixture_id, home, away in raw
    ]
    cases.append(_high_bit_case())
    return cases


# {
#   責務: [write_fixture: 種の期待値を一時フォルダ（ログ領域）のJSONへ書き出します]
#   処理: [1: 出力先フォルダを作る; 2: build_casesの結果をJSONにまとめる; 3: 書き出して保存先を返す]
#   引数: []
#   戻り値: [Path: 書き出したfixtureのパス]
# }
def write_fixture() -> Path:
    FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
    path = FIXTURE_ROOT / FIXTURE_NAME
    payload = {"format": FORMAT_NAME, "version": FORMAT_VERSION, "cases": build_cases()}
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    return path
