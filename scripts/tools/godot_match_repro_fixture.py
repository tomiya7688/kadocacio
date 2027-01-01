"""再現確認CLIの入力検査と出来事の比較のPython参照結果をGodot検査用のfixtureとして書き出します。入力は合成データだけで、チーム原本は読みません。"""

from __future__ import annotations

import copy
import json
from pathlib import Path

from scripts.tools import match_repro_check
from scripts.tools.godot_team_editor_fixture import FIXTURE_ROOT
from scripts.tools.match_repro_input import restore_input_record

FORMAT = "kadocalcio.godot-match-repro-fixture"
VERSION = 1
FIXTURE_NAME = "match_repro_oracle.json"


# {
#   責務: [_starter: 合成の先発一人（番号・名前・能力値・守備位置と座標）を作ります]
#   処理: [1: 番号が1なら GK、それ以外は守備位置を番号で割り振る; 2: 座標を0〜1の固定値で入れる; 3: 先発の辞書を返す]
#   引数: [index: 背番号（1〜11）]
#   戻り値: [dict: 先発一人の記録]
# }
def _starter(index: int) -> dict:
    slot_name = "GK" if index == 1 else ("DF" if index <= 5 else ("MF" if index <= 8 else "FW"))
    return {
        "name": f"選手{index}",
        "number": index,
        "raw": {"インテリジェンス": "2750"},
        "slot": [slot_name, round(index / 12, 3), round(index / 12, 3)],
    }


# {
#   責務: [_base_record: 検査の元になる合成の入力記録を作ります]
#   処理: [1: 合成の2チーム（先発と色を持つ）を作る; 2: 既定の設定（seed・刻み上限・会場・AI倍率）と共に記録にまとめる]
#   引数: []
#   戻り値: [dict: 入力記録（Python版の形式）]
# }
def _base_record() -> dict:
    def team(name: str, number: int) -> dict:
        return {
            "id": f"synthetic:{name}",
            "name": name,
            "short": name[:2],
            "primary": [200, 30, 30],
            "starters": [_starter(index) for index in range(1, 12)],
        }

    return {
        "format": "kadocalcio.match-repro-input",
        "version": 1,
        "settings": {
            "fixed_physics_dt": 0.05,
            "seed": 12345,
            "max_steps": 600,
            "venue_mode": "HOME",
            "ai_rethink_multiplier": 1.0,
        },
        "teams": {"home": team("合成ホーム", 1), "away": team("合成アウェイ", 2)},
        "commands": [],
    }


# {
#   責務: [_mutations: 入力記録を壊した検査の例（名前と変更の関数）を並べます]
#   処理: [1: 形式・版・コマンド・設定・チームの項目をそれぞれ一つずつ変える関数を作る; 2: 名前と関数の組にする]
#   引数: []
#   戻り値: [list[tuple[str, callable]]: 名前と変更の関数]
# }
def _mutations() -> list[tuple[str, object]]:
    def change(path: tuple, value: object):
        def apply(record: dict) -> dict:
            target = record
            for key in path[:-1]:
                target = target[key]
            target[path[-1]] = value
            return record

        return apply

    def remove(path: tuple):
        def apply(record: dict) -> dict:
            target = record
            for key in path[:-1]:
                target = target[key]
            del target[path[-1]]
            return record

        return apply

    return [
        ("正常", lambda record: record),
        ("形式違い", change(("format",), "other")),
        ("版違い", change(("version",), 2)),
        ("コマンドあり", change(("commands",), [{"kind": "START"}])),
        ("seedが文字列", change(("settings", "seed"), "12")),
        ("max_stepsが0", change(("settings", "max_steps"), 0)),
        ("会場が不正", change(("settings", "venue_mode"), "X")),
        ("AI倍率が範囲外", change(("settings", "ai_rethink_multiplier"), 5.0)),
        ("刻みの長さが違う", change(("settings", "fixed_physics_dt"), 0.1)),
        ("ホームのidが無い", remove(("teams", "home", "id"))),
        ("先発が空", change(("teams", "away", "starters"), [])),
        ("色が2要素", change(("teams", "home", "primary"), [1, 2])),
        ("色が範囲外", change(("teams", "away", "primary"), [300, 0, 0])),
        ("teamsが配列", change(("teams",), [])),
        ("settingsが無い", remove(("settings",))),
    ]


# {
#   責務: [_record_cases: 入力記録の検査の結果（成否）の例を作ります]
#   処理: [1: 各変更を元の記録に適用する; 2: restore_input_record の成否と理由の有無を記録する]
#   引数: []
#   戻り値: [dict: 名前から成否と変更後の記録の辞書]
# }
def _record_cases() -> dict:
    cases: dict = {}
    for name, mutate in _mutations():
        record = mutate(copy.deepcopy(_base_record()))
        try:
            restore_input_record(record)
            cases[name] = {"ok": True, "record": record}
        except ValueError:
            cases[name] = {"ok": False, "record": record}
    return cases


# {
#   責務: [_difference_cases: 出来事の履歴の最初の違いの例を作ります]
#   処理: [1: 同じ・途中で違う・長さが違う・片方が空の組を作る; 2: Python版の最初の違いの位置を記録する]
#   引数: []
#   戻り値: [list[dict]: 左・右・位置（無ければnull）]
# }
def _difference_cases() -> list[dict]:
    event = {"kind": "PASS", "time": 1.0, "team": "HOME"}
    other = {"kind": "SHOT", "time": 2.0, "team": "AWAY"}
    pairs = (
        ([], []),
        ([event], [event]),
        ([event, other], [event, event]),
        ([event], [event, other]),
        ([], [event]),
    )
    return [{"left": left, "right": right, "index": _difference_index(left, right)} for left, right in pairs]


# {
#   責務: [_difference_index: 二つの出来事の履歴で最初に違う位置を返します（同じならnull）]
#   処理: [1: Python版の最初の違いを求める; 2: 違いが無ければNone、あれば位置を返す]
#   引数: [left: 左の履歴; right: 右の履歴]
#   戻り値: [int | None: 最初に違う位置]
# }
def _difference_index(left: list, right: list) -> int | None:
    difference = match_repro_check._first_event_difference(left, right)
    return None if difference is None else difference["index"]


# {
#   責務: [document: 再現確認の判定のPython参照結果を一つの辞書にまとめます]
#   処理: [1: 入力記録の検査の例を作る; 2: 出来事の最初の違いの例を作る]
#   引数: []
#   戻り値: [dict: fixtureの本体]
# }
def document() -> dict:
    return {"format": FORMAT, "version": VERSION, "records": _record_cases(), "differences": _difference_cases()}


# {
#   責務: [write_fixture: 参照結果を隔離用のfixtureフォルダへ書き出します]
#   処理: [1: 保存先フォルダを作る; 2: 参照結果をJSONにして書く; 3: 保存先のパスを返す]
#   引数: []
#   戻り値: [Path: 書き出したfixtureのパス]
#   副作用: [fixtureフォルダにJSONを書きます]
# }
def write_fixture() -> Path:
    FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
    output = FIXTURE_ROOT / FIXTURE_NAME
    output.write_text(json.dumps(document(), ensure_ascii=False, indent=1, allow_nan=False) + "\n", encoding="utf-8")
    return output


__all__ = ("FIXTURE_NAME", "document", "write_fixture")
