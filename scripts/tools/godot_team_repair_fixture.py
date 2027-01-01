"""チームのひな形生成と修復のPython参照結果をGodot検査用のfixtureとして書き出します。入力は合成データだけで、チーム原本は読みません。"""

from __future__ import annotations

import json
import random
import shutil
from copy import deepcopy
from pathlib import Path

from scripts.team import team_editor_data as editor
from scripts.team.team_template_profile import generation_profiles
from scripts.tools.godot_team_editor_contract import check_contract
from scripts.tools.godot_team_editor_fixture import FIXTURE_ROOT


FIXED_TEAM_ID = "team:fixture"
TEMPLATE_MODES = ("initial", "random", "target")
TEMPLATE_SEEDS = ("1", "42", "7")
TEMPLATE_SPREADS = ("小", "中", "大")
TEMPLATE_TARGETS = (0, 1, 2750, 2979, 5499, 5500)
TEMPLATE_EDGE_TARGETS = (1e20, -1e20, 2979.7)
ADD_SEEDS = ("21", "22", "23")
REPAIR_SEED_BASE = 1000


# {
#   責務: [probe: 生成後の乱数状態を、続く値で記録します]
#   処理: [1: 一様乱数と正規乱数を1回ずつ引きます; 2: 両方の値を返します]
#   引数: [rng: 生成に使った乱数源]
#   戻り値: [dict: random と gauss の値]
# }
def probe(rng: random.Random) -> dict:
    # 生成が乱数を消費した後の状態を、続く値で照合します。
    return {"random": rng.random(), "gauss": rng.gauss(0.0, 1.0)}


# {
#   責務: [fixed_id: チームIDを固定値へ差し替え、生成結果だけを照合できるようにします]
#   処理: [1: 差し替え対象のモジュール属性を保存します; 2: 固定値を返す関数へ置き換えます]
#   引数: []
#   戻り値: [object: 元の関数。復元に使います]
# }
def fixed_id() -> object:
    # 乱数を使わないIDの生成は、実際のIDと分けて固定値で扱います。
    original = editor.new_team_id
    editor.new_team_id = lambda: FIXED_TEAM_ID
    return original


# {
#   責務: [template_plan: モードごとに、乱数の種・ばらつき・目標値・プロファイルの組を決めます]
#   処理: [1: 初期モードは乱数もばらつきも使わないので1件にします; 2: ランダムモードはプロファイルを使わないので1件にします; 3: 目標モードは全組み合わせを使います]
#   引数: [profile_ids: 検査する生成プロファイルID一覧]
#   戻り値: [list[tuple]: モード・種・ばらつき・目標・プロファイルの組]
# }
def template_plan(profile_ids: list[str]) -> list[tuple]:
    # 使われない軸を畳み、fixtureの大きさを読込可能な範囲に保ちます。
    return [
        ("initial", ("1",), ("中",), (2979,), ("balanced",)),
        ("random", TEMPLATE_SEEDS, TEMPLATE_SPREADS, (2979,), ("balanced",)),
        ("target", ("42",), TEMPLATE_SPREADS, TEMPLATE_TARGETS, tuple(profile_ids)),
        # 範囲外の目標や小数の目標は、範囲制限を先にしてから整数にします（1e20 は上限へ収まる）。
        ("target", ("42",), ("中",), TEMPLATE_EDGE_TARGETS, ("balanced",)),
    ]


# {
#   責務: [template_cases: ひな形の3モードを、種・目標・ばらつき・プロファイルの組み合わせで列挙します]
#   処理: [1: 生成プロファイルの一覧を読みます; 2: 各組み合わせで create_team_template を実行します; 3: 結果と乱数の後続値を記録します]
#   引数: []
#   戻り値: [list[dict]: 1件ずつの入力条件と期待される結果]
# }
def template_cases() -> list[dict]:
    # 未登録のプロファイルも含め、既定値への戻し方を照合します。
    options = editor._EDITOR_OPTIONS
    profile_ids = [str(entry["id"]) for entry in generation_profiles(options)] + ["未登録"]
    cases: list[dict] = []
    original = fixed_id()
    try:
        for mode, seeds, spreads, targets, profiles in template_plan(profile_ids):
            for seed in seeds:
                for spread in spreads:
                    for target in targets:
                        for profile_id in profiles:
                            rng = random.Random(int(seed))
                            team = editor.create_team_template(
                                mode,
                                target=target,
                                spread=spread,
                                rng=rng,
                                profile_id=profile_id,
                            )
                            cases.append(
                                {
                                    "mode": mode,
                                    "seed": seed,
                                    "spread": spread,
                                    "target": target,
                                    "profile": profile_id,
                                    "output": team,
                                    "after": probe(rng),
                                }
                            )
    finally:
        editor.new_team_id = original
    return cases


# {
#   責務: [add_player_cases: 選手追加の結果と乱数非消費を記録します]
#   処理: [1: 空き番号のある一覧と空き番号のない一覧を作ります; 2: add_default_player を実行します; 3: 追加後の一覧と戻り値を記録します]
#   引数: []
#   戻り値: [list[dict]: 追加の入力と結果]
# }
def add_player_cases() -> list[dict]:
    # 初期値の追加は乱数を引かないことを、後続値で確かめます。
    cases: list[dict] = []
    for seed, (label, ids, numbers) in zip(
        ADD_SEEDS,
        (
            ("empty", [], []),
            ("gaps", ["2", "5"], ["1", "3"]),
            ("full", ["1", "2"], ["1", "2"]),
        ),
    ):
        payload = {"選手一覧": [{"選手ID": identifier, "背番号": number} for identifier, number in zip(ids, numbers)]}
        before = deepcopy(payload)
        rng = random.Random(int(seed))
        index = editor.add_default_player(payload, rng)
        cases.append({"label": label, "seed": seed, "input": before, "index": index, "output": payload, "after": probe(rng)})
    return cases


# {
#   責務: [base_team: 修復の入力に使う正常なチームを、乱数を使わない形で作ります]
#   処理: [1: ひな形の初期モードを作ります; 2: チームIDを固定します]
#   引数: []
#   戻り値: [dict: 合成データのチーム]
# }
def base_team() -> dict:
    # 正常系の基準は、修復前後で変わらないことを確かめるため乱数を使いません。
    original = fixed_id()
    try:
        return editor.create_team_template("initial")
    finally:
        editor.new_team_id = original


# {
#   責務: [mutate: 基準チームの一部を入力の指定どおりに置き換えます]
#   処理: [1: 基準を複製します; 2: 指定された経路に値を入れます; 3: 経路がない場合は新しい値を作ります]
#   引数: [change: 置き換えの指示。値が特殊なJSON文字列でも、そのまま入れます]
#   戻り値: [object: 変更後の新しい入力]
# }
def mutate(change) -> object:
    # 入力は元の基準と分けて、各ケースが互いに影響しないようにします。
    payload = deepcopy(base_team())
    return change(payload)


# {
#   責務: [repair_cases: 修復の場合分けを、合成の入力と指示の組で列挙します]
#   処理: [1: 非辞書の入力を並べます; 2: 情報・選手一覧・選手の欠落や型違いを並べます; 3: 背番号・ID・色・戦術・ゾーン・能力・スキル・配置の不正を並べます]
#   引数: []
#   戻り値: [list[tuple[str, object]]: ケース名と入力]
# }
def repair_cases() -> list[tuple[str, object]]:
    # 1件ずつ独立にし、一つの不正が他の場合分けを隠さないようにします。
    cases: list[tuple[str, object]] = [
        ("healthy", base_team()),
        ("none_payload", None),
        ("number_payload", 5),
        ("text_payload", "文字列"),
        ("list_payload", [1, 2]),
        ("info_not_dict", mutate(lambda p: p.__setitem__("チーム情報", "x") or p)),
        ("players_not_list", mutate(lambda p: p.__setitem__("選手一覧", "x") or p)),
        ("no_players", mutate(lambda p: p.__setitem__("選手一覧", []) or p)),
        ("ten_players", mutate(lambda p: p.__setitem__("選手一覧", p["選手一覧"][:10]) or p)),
        ("twelve_players", mutate(lambda p: p["選手一覧"].append(deepcopy(p["選手一覧"][0])) or p)),
        ("player_not_dict", mutate(lambda p: p["選手一覧"].__setitem__(0, 3) or p)),
        ("player_none", mutate(lambda p: p["選手一覧"].__setitem__(1, None) or p)),
        ("duplicate_ids", mutate(lambda p: _set_player(p, 1, "選手ID", "1"))),
        ("empty_ids", mutate(lambda p: _set_player(p, 2, "選手ID", ""))),
        ("none_id", mutate(lambda p: _set_player(p, 3, "選手ID", None))),
        ("spaced_id", mutate(lambda p: _set_player(p, 4, "選手ID", " 5 "))),
        ("duplicate_numbers", mutate(lambda p: _set_player(p, 1, "背番号", "1"))),
        ("number_zero", mutate(lambda p: _set_player(p, 2, "背番号", "0"))),
        ("number_large", mutate(lambda p: _set_player(p, 2, "背番号", "1000"))),
        ("number_fraction", mutate(lambda p: _set_player(p, 2, "背番号", "2.5"))),
        ("number_text", mutate(lambda p: _set_player(p, 2, "背番号", "abc"))),
        ("number_float_integral", mutate(lambda p: _set_player(p, 2, "背番号", "12.0"))),
        ("name_blank", mutate(lambda p: _set_player(p, 0, "名前", "  "))),
        ("name_none", mutate(lambda p: _set_player(p, 0, "名前", None))),
        ("bad_color", mutate(lambda p: p["チーム情報"].__setitem__("チームカラー", "red") or p)),
        ("none_color", mutate(lambda p: p["チーム情報"].__setitem__("チームカラー", None) or p)),
        ("bad_tactic", mutate(lambda p: p["チーム情報"].__setitem__("戦術", "xxx") or p)),
        ("none_tactic", mutate(lambda p: p["チーム情報"].__setitem__("戦術", None) or p)),
        ("zone_low", mutate(lambda p: p["チーム情報"].update({"ゾーン手前": "0"}) or p)),
        ("zone_high", mutate(lambda p: p["チーム情報"].update({"ゾーン奥": "11"}) or p)),
        ("zone_text", mutate(lambda p: p["チーム情報"].update({"ゾーン手前": "abc"}) or p)),
        ("zone_reversed", mutate(lambda p: p["チーム情報"].update({"ゾーン手前": "7", "ゾーン奥": "3"}) or p)),
        ("zone_fraction", mutate(lambda p: p["チーム情報"].update({"ゾーン手前": "3.9", "ゾーン奥": "8.5"}) or p)),
        ("discipline_high", mutate(lambda p: p["チーム情報"].__setitem__("戦術への忠実さ", "101") or p)),
        ("discipline_text", mutate(lambda p: p["チーム情報"].__setitem__("戦術への忠実さ", "abc") or p)),
        ("manager_nan", mutate(lambda p: p["チーム情報"].__setitem__("インテリジェンス", "NaN") or p)),
        ("manager_inf", mutate(lambda p: p["チーム情報"].__setitem__("選手交代への積極性", "1e999") or p)),
        ("manager_low", mutate(lambda p: p["チーム情報"].__setitem__("戦術変更への積極性", "-5") or p)),
        ("manager_high", mutate(lambda p: p["チーム情報"].__setitem__("戦術変更への積極性", "5501") or p)),
        ("stat_nan", mutate(lambda p: _set_player(p, 0, "シュート力", "NaN"))),
        ("stat_inf", mutate(lambda p: _set_player(p, 0, "パス力", "1e999"))),
        ("stat_negative", mutate(lambda p: _set_player(p, 0, "メンタル", "-1"))),
        ("stat_high", mutate(lambda p: _set_player(p, 0, "自信", "5501"))),
        ("stat_text", mutate(lambda p: _set_player(p, 0, "ドリブルの上手さ", "abc"))),
        ("stat_empty", mutate(lambda p: _set_player(p, 0, "インテリジェンス", ""))),
        ("stat_none", mutate(lambda p: _set_player(p, 0, "ジャンプの高さ", None))),
        ("stat_number", mutate(lambda p: _set_player(p, 0, "ジャンプの高さ", 2979.0))),
        ("unknown_skill", mutate(lambda p: _set_player(p, 1, "スキル", ["存在しない"]))),
        ("duplicate_skill", mutate(lambda p: _set_player(p, 1, "スキル", ["ヘディングシュート", "ヘディングシュート"]))),
        ("skill_not_list", mutate(lambda p: _set_player(p, 1, "スキル", "x"))),
        ("bad_position", mutate(lambda p: _set_player(p, 2, "ポジションY", "99"))),
        ("text_position", mutate(lambda p: _set_player(p, 2, "ポジションX", "abc"))),
        ("type_invalid", mutate(lambda p: _set_player(p, 3, "プレイヤータイプ", "存在しない"))),
        ("gender_missing", mutate(lambda p: p["選手一覧"][4].pop("性別") and p)),
        ("age_text", mutate(lambda p: _set_player(p, 5, "年齢", "abc"))),
        ("uniform_text", mutate(lambda p: p["チーム情報"].__setitem__("ユニフォーム", "x") or p)),
        ("team_name_blank", mutate(lambda p: p["チーム情報"].__setitem__("チーム名", "") or p)),
        ("team_key_missing", mutate(lambda p: p["チーム情報"].pop("ホームコート") and p)),
        ("keeper_moved", mutate(lambda p: _set_player(p, 0, "ポジションY", "11") or p)),
    ]
    return cases


# {
#   責務: [_set_player: 選手一覧の指定の選手の項目を入れ替え、入力を返します]
#   処理: [1: 添字の選手を取ります; 2: 項目へ値を入れます; 3: 入力を返します]
#   引数: [payload: 変更対象のチーム辞書; index: 選手の添字; key: 項目名; value: 入れる値]
#   戻り値: [dict: 変更後のチーム辞書]
# }
def _set_player(payload: dict, index: int, key: str, value: object) -> dict:
    # 範囲外の添字は生成側の誤りなので、そのまま例外にして fixture を作らせません。
    payload["選手一覧"][index][key] = value
    return payload


# {
#   責務: [repair_fixture_cases: 修復の入力と参照結果を、乱数の後続値と検証の結果とともに列挙します]
#   処理: [1: 入力を修復し入力の不変を確かめます; 2: 修復後の検証の指摘を記録します; 3: 乱数の後続値を記録します]
#   引数: []
#   戻り値: [list[dict]: 1件ごとの入力・出力・指摘・後続値]
# }
def repair_fixture_cases() -> list[dict]:
    # 入力は修復の前後で同じであることを、参照側でも記録します。
    cases: list[dict] = []
    for name, value in repair_cases():
        before = deepcopy(value)
        seed = str(REPAIR_SEED_BASE + len(cases))
        rng = random.Random(int(seed))
        repaired = editor.repair_payload(value, rng)
        if value != before:
            raise ValueError(f"repair must not change its input: {name}")
        issues = editor.validate_payload(repaired)
        cases.append(
            {
                "name": name,
                "seed": seed,
                "input": before,
                "output": repaired,
                "issues": [{"path": issue.path, "message": issue.message} for issue in issues],
                "after": probe(rng),
            }
        )
    return cases


# {
#   責務: [round_trip_cases: 修復済みと新規のひな形を、後でGodotが保存して読み直すための入力として列挙します]
#   処理: [1: 修復の健全なケースとひな形の目標モードを選びます; 2: 参照の結果を記録します]
#   引数: []
#   戻り値: [list[dict]: 保存・読込の対象の名前と内容]
# }
def round_trip_cases() -> list[dict]:
    # 保存の往復は、ひな形と修復結果の両方が試合側へ届くことを確かめる入力です。
    by_name = {case["name"]: case for case in repair_fixture_cases()}
    template = editor.create_team_template("target", target=2979, spread="中", rng=random.Random("rt"), profile_id="balanced")
    items = [
        {"name": "修復済み", "payload": by_name["healthy"]["output"]},
        {"name": "ひな形", "payload": template},
    ]
    # 辞書でない入力の修復結果も、保存して読み直した後に能力値が変わらないことを確かめます。
    # Godot側は入力と乱数の種から修復し直して保存するため、入力と種も記録します。
    for name in ("none_payload", "number_payload", "text_payload", "list_payload"):
        case = by_name[name]
        items.append({"name": name, "payload": case["output"], "input": case["input"], "seed": case["seed"]})
    return items


# {
#   責務: [fixture_document: 修復とひな形の参照結果を一つの文書にまとめます]
#   処理: [1: ひな形・選手追加・修復の参照を作ります; 2: 空の結果を検出できる件数を添えます]
#   引数: []
#   戻り値: [dict: Godot検査が読む文書]
# }
def fixture_document() -> dict:
    # 件数を文書に入れ、Godot側が空の検査を成功扱いにしないようにします。
    return {
        "template": template_cases(),
        "add_player": add_player_cases(),
        "repair": repair_fixture_cases(),
        "round_trip_root": str(FIXTURE_ROOT / "roundtrip"),
        "round_trip": round_trip_cases(),
    }


# {
#   責務: [write_fixture: 現在のPython参照から修復検査用のfixtureを隔離フォルダへ書きます]
#   処理: [1: 契約の鮮度を確かめます; 2: 文書を作ります; 3: 件数を入れて書き出します]
#   引数: []
#   戻り値: [Path: 書き出したfixtureのパス]
# }
def write_fixture() -> Path:
    # 古い契約では検査を通さず、件数は実際の配列長から入れ直します。
    if not check_contract():
        raise ValueError("Godot team editor contract is stale; regenerate explicitly with godot_team_editor_contract --write")
    document = fixture_document()
    # 件数は配列の実長で入れ、空の検査を成功扱いにさせません。
    document["counts"] = {key: len(document[key]) for key in ("template", "add_player", "repair")}
    # 保存の往復は毎回空の隔離フォルダで行い、前回の残りを読まないようにします。
    round_trip = Path(document["round_trip_root"])
    if round_trip.exists():
        shutil.rmtree(round_trip)
    round_trip.mkdir(parents=True)
    FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
    output = FIXTURE_ROOT / "repair_oracle.json"
    text = json.dumps(document, ensure_ascii=False, separators=(",", ":"), allow_nan=False)
    output.write_text(text + "\n", encoding="utf-8")
    return output


__all__ = ("FIXED_TEAM_ID", "fixture_document", "write_fixture")
