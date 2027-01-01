"""Godot版負荷試験の集計（_timing_summary と p50）と仮想の対戦表（build_fixtures）のPython参照結果をfixtureとして書き出します。画面や試合は動かさず、合成の標本と選択肢だけを使います。"""

from __future__ import annotations

import argparse
import json
from types import SimpleNamespace

from scripts.tools.godot_team_editor_fixture import FIXTURE_ROOT
from scripts.tools.league_stress_test import NinetyMatchStressGame, build_fixtures

FORMAT = "kadocalcio.godot-league-stress-fixture"
VERSION = 1
FIXTURE_NAME = "league_stress_oracle.json"
LEAGUE = "Aリーグ"
TIMING_CASES = (
    ("空の標本", []),
    ("閾値の境目を含む標本", [0.010, 0.020, 0.030, 0.040, 0.050, 0.060, 0.034, 0.100, 0.0335, 0.002, 0.0501, 0.0333]),
    ("一件だけの標本", [0.0123456789]),
    ("101件の周期的な標本", [0.001 * ((index * 37) % 101) + 0.0005 for index in range(101)]),
)
FIXTURE_CASES = (
    (
        "三チーム・五試合",
        [{"id": "t1", "name": "熊本"}, {"id": "t2", "name": "多摩"}, {"id": "t3", "name": "札幌"}],
        5,
        2031,
        7,
    ),
    ("同じIDを含む選択肢", [{"id": "x", "name": "X"}, {"id": "x", "name": "X2"}, {"id": "y", "name": "Y"}], 4, 2032, 1),
    ("二チーム・三試合", [{"id": "a", "name": "A"}, {"id": "b", "name": "B"}], 3, 2033, 30),
    ("選択肢が一つ（誤り）", [{"id": "only", "name": "単独"}], 2, 2031, 1),
    ("試合数が0", [{"id": "a", "name": "A"}, {"id": "b", "name": "B"}], 0, 2031, 1),
)


# {
#   責務: [_p50: 標本の50パーセンタイルを、Godot版と同じ位置の式（int((件数-1)*0.5)）で求めます]
#   処理: [1: 空なら0を返す; 2: 昇順に並べて位置で選ぶ; 3: ミリ秒の小数3桁にする]
#   引数: [samples: 秒単位の時間の列]
#   戻り値: [float: 50パーセンタイル（ミリ秒、小数3桁）]
# }
def _p50(samples: list[float]) -> float:
    if not samples:
        return 0.0
    ordered = sorted(samples)
    return round(ordered[min(len(ordered) - 1, int((len(ordered) - 1) * 0.5))] * 1000.0, 3)


# {
#   責務: [_timing_cases: 計測の集計の参照値（Python本体の _timing_summary と p50）を場合ごとに作ります]
#   処理: [1: 場合ごとに標本を入れる; 2: _timing_summary の結果に p50_ms を足す]
#   引数: []
#   戻り値: [list[dict]: 名前・標本・要約の辞書の一覧]
# }
def _timing_cases() -> list[dict]:
    cases = []
    for name, samples in TIMING_CASES:
        summary = dict(NinetyMatchStressGame._timing_summary(samples))
        summary["p50_ms"] = _p50(samples)
        cases.append({"name": name, "samples": samples, "summary": summary})
    return cases


# {
#   責務: [_fixture_cases: 対戦表の参照値（Python本体の build_fixtures）を場合ごとに作ります]
#   処理: [1: 場合ごとに偽の試合の状態（選択肢・年・日）を作る; 2: build_fixtures を呼ぶ; 3: 誤りの場合は空の参照を入れる]
#   引数: []
#   戻り値: [list[dict]: 名前・選択肢・件数・参照の対戦表の辞書の一覧]
# }
def _fixture_cases() -> list[dict]:
    cases = []
    for name, choices, match_count, year, day in FIXTURE_CASES:
        game = SimpleNamespace(team_choices=choices, league_manager=SimpleNamespace(year=year, day=day))
        try:
            expected = build_fixtures(game, match_count)
        except RuntimeError:
            expected = []
        cases.append(
            {
                "name": name,
                "choices": choices,
                "match_count": match_count,
                "year": year,
                "day": day,
                "league": LEAGUE,
                "expected": expected,
            }
        )
    return cases


# {
#   責務: [document: Godot検査用の参照結果（計測の集計と対戦表）をまとめます]
#   処理: [1: 計測の場合を作る; 2: 対戦表の場合を作る; 3: 形式と版を付けて返す]
#   引数: []
#   戻り値: [dict: fixtureの本体]
# }
def document() -> dict:
    return {
        "format": FORMAT,
        "version": VERSION,
        "timing": _timing_cases(),
        "fixtures": _fixture_cases(),
    }


# {
#   責務: [write_fixture: 参照結果を隔離用のfixtureフォルダへ書き出します]
#   処理: [1: 保存先フォルダを作る; 2: 参照結果を厳密なJSONにして書く; 3: 保存先のパスを返す]
#   引数: []
#   戻り値: [Path: 書き出したfixtureのパス]
#   副作用: [fixtureフォルダにJSONを書きます（既存の同名ファイルは置き換えます）]
# }
def write_fixture():
    FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
    output = FIXTURE_ROOT / FIXTURE_NAME
    output.write_text(json.dumps(document(), ensure_ascii=False, indent=1, allow_nan=False) + "\n", encoding="utf-8")
    return output


# {
#   責務: [main: fixtureを書き出し、保存先のパスを表示します（手作業の確認用）]
#   処理: [1: 引数を解釈する（今は引数なし）; 2: fixtureを書く; 3: パスを表示する]
#   引数: [argv: 引数（省略時はsys.argv）]
#   戻り値: [int: 0]
#   副作用: [fixtureフォルダにJSONを書きます]
# }
def main(argv: list[str] | None = None) -> int:
    argparse.ArgumentParser(description=__doc__).parse_args(argv)
    print(write_fixture())
    return 0


__all__ = ("FIXTURE_NAME", "document", "write_fixture")


if __name__ == "__main__":
    raise SystemExit(main())
