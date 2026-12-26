"""陣形の配置とユニフォームの編集・入出力のPython参照結果を、Godot検査用のfixtureとして書き出します。原本には触れません。"""

from __future__ import annotations

import copy
import json
import tempfile
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from scripts.core.paths import USER_LOG_DIR
from scripts.team import uniform_data
from scripts.team.team_editor import TeamEditor
from scripts.team.uniform_editor import UniformEditor


FIXTURE_ROOT = USER_LOG_DIR / "godot" / "formation_uniform"


# {
#   責務: [player: 陣形の検査用の選手辞書を作ります]
#   処理: [1: 名前・背番号と配置の文字列を入れます; 2: 追加の項目で上書きします]
#   引数: [name: 選手名; x: 配置Xの文字列; y: 配置Yの文字列; extra: 追加の項目]
#   戻り値: [dict: 新しい選手辞書]
# }
def player(name: str, x: object, y: object, role: str = "控え", **extra: object) -> dict:
    # 配置の値は保存形式の文字列にし、正規化の差を持ち込まないようにします。
    value: dict = {"名前": name, "背番号": "1", "ポジション": role, "ポジションX": x, "ポジションY": y}
    value.update(extra)
    return value


# {
#   責務: [place_cases: 陣形の配置の検査条件を作ります]
#   処理: [1: 空きマス・入れ替え・GK枠・控え・文字列の境界を並べます]
#   引数: []
#   戻り値: [list[dict]: 名前、入力、選択、配置先]
# }
def _case(name: str, players: list, selected: int, x: int, y: int, **options: object) -> dict:
    """配置の検査条件を1件作ります。"""
    # 条件の書き方を揃えるため、名前・入力・配置先と任意の上書きだけを入れます。
    return {"name": name, "players": players, "selected": selected, "x": x, "y": y, **options}


# {
#   責務: [place_cases: 陣形の配置の検査条件を作ります]
#   処理: [1: 空きマス・入れ替え・GK枠・控え・文字列の境界を並べます]
#   引数: []
#   戻り値: [list[dict]: 名前、入力、選択、配置先]
# }
def place_cases() -> list[dict]:
    # 入れ替えの相手と役割の決まり方を、Python参照の結果で確かめる条件です。
    return [
        _case("空きマスへ移動", [player("A", "3", "4", "MF"), player("B", "2", "9", "DF")], 0, 5, 2),
        _case("使用中のマスと入れ替え", [player("A", "3", "4", "MF"), player("B", "5", "5", "MF")], 0, 5, 5),
        _case("控えを前線へ入れ替え", [player("A", "0", "0"), player("B", "7", "2", "FW")], 0, 7, 2),
        _case("前線の選手を控えへ入れ替え", [player("A", "7", "2", "FW"), player("B", "9", "9", "DF")], 1, 7, 2),
        _case("GK枠へ移動（GKがいない）", [player("A", "3", "9", "DF")], 0, 3, 11),
        _case("GK枠の既存GKと入れ替え", [player("A", "4", "5", "MF"), player("G", "8", "11", "GK")], 0, 2, 11),
        _case("GK枠へ移動時のXは8に固定", [player("A", "1", "1", "FW")], 0, 15, 11),
        _case(
            "小数の配置Yは役割を控えにする",
            [player("A", "3", "4", "MF"), player("B", "5", "5", "FW")],
            0,
            5,
            5,
            old_y_text="5.0",
        ),
        _case(
            "全角数字の配置Yは役割を決める",
            [player("A", "3", "５", "MF"), player("B", "5", "5", "FW")],
            0,
            5,
            5,
        ),
        _case(
            "前後の空白を含む配置は整数として読む",
            [player("A", "3", " 4 ", "MF"), player("B", "5", "5", "FW")],
            0,
            5,
            5,
        ),
        _case(
            "配置の項目がない選手は0として扱う",
            [player("A", "0", "0"), player("B", "5", "5", "MF")],
            0,
            5,
            5,
            drop_x=True,
        ),
        _case("名前がない選手は選手と案内する", [{"ポジションX": "1", "ポジションY": "1"}], 0, 4, 4),
    ]


# {
#   責務: [python_place: Python参照の_place_selectedを実際に動かし、結果の選手一覧と案内文を返します]
#   処理: [1: 画面の代わりに最小限の属性を持つ器を作ります; 2: TeamEditor._place_selected を器に対して呼びます; 3: 選手一覧と案内文を取り出します]
#   引数: [case: 検査条件]
#   戻り値: [dict: players（配置後の選手一覧）、message（案内文）]
# }
def python_place(case: dict) -> dict:
    # 画面の描画に依存しないよう、実処理が読む属性だけを持つ器を使います。
    players = _input_players(case)
    holder = _place_holder(players, case["selected"])
    TeamEditor._place_selected(holder, case["x"], case["y"])
    return {"players": players, "message": holder.message}


def _place_holder(players: list, selected: int) -> SimpleNamespace:
    """Python参照の配置処理が読む属性と操作だけを持つ器を作ります。"""
    # 変更の印と案内文は器の属性へ記録し、画面の描画は持ちません。
    holder = SimpleNamespace(players=players, selected_player=selected, dirty=False, message="")
    holder.current_player = players[selected]
    holder._mark_dirty = lambda: setattr(holder, "dirty", True)
    holder._set_message = lambda text, color=None: setattr(holder, "message", text)
    return holder


# {
#   責務: [uniform_cases: ユニフォームの編集の検査条件を作ります]
#   処理: [1: 1画素・全面・反転・初期化の操作を並べます; 2: 壊れた入力の正規化を含めます]
#   引数: []
#   戻り値: [list[dict]: 名前、開始内容、操作の列]
# }
def uniform_cases() -> list[dict]:
    # 色はパレットと同じ値だけを使い、操作の順番で結果が変わることも確かめます。
    return [
        {
            "name": "1画素の色変更",
            "team": {"チーム情報": {}},
            "ops": [
                ["color", "#2463A7"],
                ["pixel", ["胸", 2, 3]],
            ],
        },
        {
            "name": "部位の全面塗りと左右反転",
            "team": {"チーム情報": {}},
            "ops": [
                ["part", "左腕"],
                ["color", "S"],
                ["pixel", ["左腕", 0, 0]],
                ["color", "#F1C232"],
                ["fill", None],
                # 全面塗りの後に左端の1画素だけ別の色にし、左右反転で位置が動くことを確かめます。
                ["color", "#2463A7"],
                ["pixel", ["左腕", 0, 0]],
                ["mirror", None],
            ],
        },
        {
            "name": "選択部位の初期化",
            "team": {"チーム情報": {}},
            "ops": [
                ["part", "右脚"],
                ["color", "P"],
                ["fill", None],
                ["reset", None],
            ],
        },
        {
            "name": "壊れた入力は既定色で補う",
            "team": {"チーム情報": {"ユニフォーム": {"パーツ": {"胸": [["x", None]], "左脚": "not rows"}}}},
            "ops": [["part", "胸"]],
        },
        {
            "name": "小文字の色は大文字にする",
            "team": {"チーム情報": {}},
            "ops": [
                ["color", "#d84442"],
                ["pixel", ["右腕", 1, 1]],
            ],
        },
    ]


# {
#   責務: [python_uniform: Python参照のUniformEditor.performで編集し、保存内容のユニフォームを返します]
#   処理: [1: チーム情報を持つ器を作ります; 2: 操作列を perform に渡します; 3: 正規化されたユニフォームを取り出します]
#   引数: [case: 検査条件]
#   戻り値: [dict: 操作後のユニフォーム]
# }
def python_uniform(case: dict) -> dict:
    # 画面の描画は使わず、perform が読む属性だけを持つ器で実処理を動かします。
    holder = _uniform_holder(copy.deepcopy(case["team"]))
    editor = UniformEditor()
    for action, data in case["ops"]:
        if action == "part":
            editor.perform(holder, "uniform_part", data)
        elif action == "color":
            editor.perform(holder, "uniform_color", data)
        elif action == "pixel":
            editor.perform(holder, "uniform_pixel", tuple(data))
        elif action == "fill":
            editor.perform(holder, "uniform_fill", None)
        elif action == "mirror":
            editor.perform(holder, "uniform_mirror", None)
        elif action == "reset":
            editor.perform(holder, "uniform_reset_part", None)
    # 編集画面は次に触れた時に正規化するため、保存と比べる値も正規化後の形にします。
    return uniform_data.normalize_uniform(holder.payload["チーム情報"]["ユニフォーム"])


def _uniform_holder(team: dict) -> SimpleNamespace:
    """Python参照のユニフォーム操作が読む属性と操作だけを持つ器を作ります。"""
    # 操作の対象の内容と未保存の印だけを持ち、案内文は捨てます。
    holder = SimpleNamespace(payload=team, editor_options={}, dirty=False)
    holder._mark_dirty = lambda: setattr(holder, "dirty", True)
    holder._set_message = lambda text, color=None: None
    return holder


# {
#   責務: [export_and_load_cases: Python参照の書出しと読込の結果を、ファイルの内容と判定で作ります]
#   処理: [1: 一時フォルダへ書き出し、本文を読みます; 2: 不正な本文を読込処理で判定します; 3: フォルダ外の読込を判定します]
#   引数: [work: 一時フォルダ]
#   戻り値: [dict: names（ファイル名）、exports（書出し本文）、loads（判定の一覧）]
# }
def export_and_load_cases(work: Path) -> dict:
    # 保存先は一時フォルダに差し替え、実際のユニフォーム置き場には触れません。
    folder = work / "uniforms"
    folder.mkdir(parents=True, exist_ok=True)
    names = [None, "", "チーム:A/B?", " .名前. ", "ユニフォーム", "a" * 3, "../evil"]
    name_results = [{"name": name, "file": uniform_data.safe_uniform_filename(name)} for name in names]
    with mock.patch.object(uniform_data, "UNIFORMS_DIR", folder):
        written = uniform_data.export_uniform(uniform_data.default_uniform(), "Tomiya Team")
        exported = written.read_text(encoding="utf-8")
    texts = [
        '{"形式": "別の形式", "バージョン": 1, "ユニフォーム": {}}',
        '{"形式": "カドカルチョユニフォーム", "バージョン": 1, "ユニフォーム": {"パーツ": {}}}',
        '{"形式": "カドカルチョユニフォーム", "バージョン": 1, "ユニフォーム": {"パーツ": {"胸": [["#GG0000"]]}}}',
        "[1, 2]",
        "{",
    ]
    loads = []
    for index, text in enumerate(texts):
        path = folder / f"case{index}.uniform.json"
        path.write_text(text, encoding="utf-8")
        loads.append(_load_result(path, folder))
    loads.append(_load_result(written, folder))
    outside = work / "outside.uniform.json"
    outside.write_text(exported, encoding="utf-8")
    loads.append(_load_result(outside, folder))
    return {"names": name_results, "exports": exported, "loads": loads}


# {
#   責務: [_load_result: Python参照のload_uniformの成否と理由を返します]
#   処理: [1: 読込を試します; 2: 例外なら理由を、成功なら成功を記録します]
#   引数: [path: 読むファイル; folder: 読込を許すフォルダ]
#   戻り値: [dict: ok、error（理由）、kind（message・json）]
# }
def _load_result(path: Path, folder: Path) -> dict:
    # 読込の判定は実処理の例外で決め、JSONの書式違いは別の種類として記録します。
    # Godot側が同じ本文を作れるように、判定の対象の本文も残します。
    text = path.read_text(encoding="utf-8")
    with mock.patch.object(uniform_data, "UNIFORMS_DIR", folder):
        try:
            uniform_data.load_uniform(path)
            return {"file": path.name, "text": text, "ok": True, "error": "", "kind": "none"}
        except json.JSONDecodeError as error:
            return {"file": path.name, "text": text, "ok": False, "error": str(error), "kind": "json"}
        except ValueError as error:
            return {"file": path.name, "text": text, "ok": False, "error": str(error), "kind": "message"}


# {
#   責務: [fixture_document: 検査用の全件の期待値を作ります]
#   処理: [1: 配置の条件ごとにPython参照の結果を作ります; 2: ユニフォームの条件ごとに結果を作ります; 3: 書出しと読込の結果を入れます]
#   引数: []
#   戻り値: [dict: placement、uniform、file]
# }
def fixture_document() -> dict:
    # 期待値はすべてPythonの実処理の結果だけで作ります。
    placement = []
    for case in place_cases():
        result = python_place(case)
        placement.append(
            {
                "name": case["name"],
                "players": _input_players(case),
                "selected": case["selected"],
                "x": case["x"],
                "y": case["y"],
                "expected_players": result["players"],
                "expected_message": result["message"],
            }
        )
    uniform = []
    for case in uniform_cases():
        uniform.append({"name": case["name"], "team": case["team"], "ops": case["ops"], "expected": python_uniform(case)})
    with tempfile.TemporaryDirectory(prefix="formation-uniform-") as temporary:
        file_result = export_and_load_cases(Path(temporary))
    return {"placement": placement, "uniform": uniform, "file": file_result}


# {
#   責務: [_input_players: 検査条件の入力の選手一覧を、配置処理の前の形で作ります]
#   処理: [1: 条件の上書き（小数・全角・空白）を適用した複製を返します]
#   引数: [case: 検査条件]
#   戻り値: [list: 入力の選手一覧]
# }
def _input_players(case: dict) -> list:
    # Godotへ渡す入力は、Python参照が実際に読んだ値と同じにします。
    players = copy.deepcopy(case["players"])
    if case.get("old_y_text") is not None:
        players[0]["ポジションY"] = case["old_y_text"]
    if case.get("drop_x"):
        players[0].pop("ポジションX", None)
    return players


# {
#   責務: [write_fixture: fixtureを隔離フォルダへ書き出し、そのパスを返します]
#   処理: [1: 期待値を作ります; 2: 隔離フォルダへJSONとして書きます]
#   引数: []
#   戻り値: [Path: 書き出したfixtureのパス]
# }
def write_fixture() -> Path:
    # 原本を使わず、ログ領域の隔離フォルダへだけ書きます。
    FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
    output = FIXTURE_ROOT / "formation_uniform.json"
    output.write_text(json.dumps(fixture_document(), ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return output


if __name__ == "__main__":
    print(write_fixture())
