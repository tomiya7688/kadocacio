"""勝敗予想の照合fixture（境界ケース・Python側の操作・丸めと支配率）が、仕様どおりの値と分岐を持つことを確かめます。"""

from __future__ import annotations

import copy
import json
import math
from hashlib import sha256
from pathlib import Path

import pytest

from scripts.match.match_engine import Match
from scripts.tools import godot_prediction_fixture as fixture
from scripts.tools.match_contract_input import restore_contract_input


# {
#   責務: [prediction_output: 試験用に予想fixtureを一度だけ生成し、結果と入力を共有します]
#   処理: [1: 一時フォルダへ予想fixtureを書く; 2: 書かれたJSONを読む; 3: 原本の入力を復元する]
#   引数: [tmp_path_factory: pytestの一時フォルダ作成器]
#   戻り値: [dict]: 書き出し先・原本ハッシュ・JSON・復元したホームとアウェイ
# }
@pytest.fixture(scope="module")
def prediction_output(tmp_path_factory):
    # 生成は実際の試合エンジンを使うため、テストごとに作り直さず一度だけ行います。
    output = tmp_path_factory.mktemp("prediction") / "generated"
    path, hashes = fixture.write_prediction_fixture(output)
    document = json.loads(path.read_text(encoding="utf-8"))
    home, away, _, _ = restore_contract_input(document["input"])
    return {"path": path, "hashes": hashes, "document": document, "home": home, "away": away}


# {
#   責務: [new_match: 復元した入力から開始済みのPython試合を作ります]
#   処理: [1: 入力を複製して試合を作る; 2: 試合を開始する]
#   引数: [prediction_output: 生成結果の共有辞書]
#   戻り値: [Match]: 開始済みの試合
# }
def new_match(prediction_output: dict) -> Match:
    # 試験ごとに別の試合を作り、前の試験の書換えが混ざらないようにします。
    match = Match(copy.deepcopy(prediction_output["home"]), copy.deepcopy(prediction_output["away"]), "NEUTRAL", seed=41)
    match.start_new()
    return match


# {
#   責務: [snapshot: チームの全状態を比較用の値にします]
#   処理: [1: 戦術・会場・監督・控えを取り出す; 2: 選手ごとに名前・役割・GK判定・退場・会場を並べる; 3: 控えは記録の複製を持つ]
#   引数: [team: Pythonのチーム]
#   戻り値: [dict]: 比較に使う状態（完全一致で比べられる形）
# }
def snapshot(team) -> dict:
    return {
        "tactic": team.tactic,
        "venue_role": team.venue_role,
        "manager": team.manager,
        "bench": copy.deepcopy(team.bench),
        "players": [
            {"name": p.name, "role": p.role, "is_keeper": p.is_keeper, "sent_off": p.sent_off, "venue_role": p.venue_role}
            for p in team.players
        ],
    }


# {
#   責務: [expected_after: 操作前の状態に、操作で期待される変更だけを当てた状態を作ります]
#   処理: [1: 状態を複製する; 2: 操作の種類ごとに期待する項目だけを書き換える（会場は選手の会場も含む）; 3: 未知の種類はValueErrorにする]
#   引数: [before: 操作前のsnapshot; operation: 操作の記述（kind・value）]
#   戻り値: [dict]: 期待される操作後のsnapshot
# }
def expected_after(before: dict, operation: dict) -> dict:
    result = copy.deepcopy(before)
    kind = operation["kind"]
    value = operation["value"]
    if kind == "tactic":
        result["tactic"] = value
    elif kind == "venue":
        result["venue_role"] = value
        for player in result["players"]:
            player["venue_role"] = value
    elif kind == "bench_clear":
        result["bench"] = []
    elif kind == "bench_set":
        result["bench"] = copy.deepcopy(value)
    elif kind == "manager":
        result["manager"] = value
    elif kind == "remove_role":
        result["players"] = [player for player in result["players"] if player["role"] != value]
    elif kind == "remove_keeper":
        result["players"] = [player for player in result["players"] if not player["is_keeper"]]
    elif kind == "sent_off_keeper":
        for player in result["players"]:
            if player["is_keeper"]:
                player["sent_off"] = True
    elif kind == "sent_off":
        remaining = value
        for player in result["players"]:
            if remaining > 0 and not player["is_keeper"]:
                player["sent_off"] = True
                remaining -= 1
    else:
        raise ValueError(f"unknown operation {kind}")
    return result


def test_write_prediction_fixture_writes_cases_and_returns_source_hashes(prediction_output):
    # 書かれたJSONに予想が入り、ケース名が一覧と一致して重複せず、返したハッシュが原本のバイトと一致することを確かめます。
    names = [case["name"] for case in prediction_output["document"]["prediction"]["cases"]]
    assert names == [case["name"] for case in fixture.make_cases()]
    assert len(names) == len(set(names))
    hashes = prediction_output["hashes"]
    assert len(hashes) == 2
    for raw_path, digest in hashes.items():
        assert sha256(Path(raw_path).read_bytes()).hexdigest() == digest


def test_valid_cases_have_probabilities_and_percentages_summing_to_one_and_hundred(prediction_output):
    # 有効なケースは勝敗確率の合計が1、百分率の合計が100で、xGが有限で0以上であることを確かめます。
    cases = prediction_output["document"]["prediction"]["cases"]
    valid = [case for case in cases if case["expected"]["valid"]]
    assert valid
    for case in valid:
        expected = case["expected"]
        name = case["name"]
        assert math.isclose(sum(expected["probabilities"]), 1.0, abs_tol=1e-9), name
        assert sum(expected["percentages"]) == 100, name
        assert all(isinstance(value, int) and value >= 0 for value in expected["percentages"]), name
        for key in ("home_xg", "away_xg"):
            assert math.isfinite(expected[key]) and expected[key] >= 0.0, (name, key)


def test_only_no_keeper_case_is_invalid_and_records_only_the_flag(prediction_output):
    # GKを外したホームだけが評価不能になり、expectedは{"valid": False}だけになることを確かめます。
    cases = {case["name"]: case["expected"] for case in prediction_output["document"]["prediction"]["cases"]}
    invalid = sorted(name for name, expected in cases.items() if not expected["valid"])
    assert invalid == ["no_keeper_home"]
    assert cases["no_keeper_home"] == {"valid": False}


# {
#   責務: [bench_setup: 控えを両側へ置く操作を作ります]
#   処理: [1: 両側へ控え1人ずつを置く操作を並べる]
#   引数: []
#   戻り値: [list]: 操作の一覧
# }
def bench_setup() -> list[dict]:
    return [
        {"side": "HOME", "kind": "bench_set", "value": [fixture.bench_record("4000")]},
        {"side": "AWAY", "kind": "bench_set", "value": [fixture.bench_record("2500")]},
    ]


@pytest.mark.parametrize(
    ("setup", "operation"),
    [
        ([], {"side": "AWAY", "kind": "tactic", "value": "DEFEND"}),
        ([], {"side": "HOME", "kind": "venue", "value": "HOME"}),
        ([], {"side": "AWAY", "kind": "venue", "value": "AWAY"}),
        ([], {"side": "HOME", "kind": "manager", "value": "テスト監督"}),
        ([], {"side": "HOME", "kind": "remove_role", "value": "MF"}),
        ([], {"side": "AWAY", "kind": "remove_keeper", "value": None}),
        ([], {"side": "AWAY", "kind": "sent_off_keeper", "value": None}),
        ([], {"side": "HOME", "kind": "sent_off", "value": 2}),
        ([], {"side": "HOME", "kind": "bench_set", "value": [fixture.bench_record("4000")]}),
        (bench_setup(), {"side": "HOME", "kind": "bench_clear", "value": None}),
    ],
    ids=[
        "tactic",
        "venue_home",
        "venue_away",
        "manager",
        "remove_role",
        "remove_keeper",
        "sent_off_keeper",
        "sent_off",
        "bench_set",
        "bench_clear",
    ],
)
def test_apply_python_changes_exactly_the_named_item_on_the_named_side(prediction_output, setup, operation):
    # 操作後の指定側が「操作前の状態に期待する変更だけを当てたもの」と完全に一致し、反対側は全項目が変わらないことを確かめます。
    match = new_match(prediction_output)
    fixture.apply_python(match, setup)
    side_team = match.home if operation["side"] == "HOME" else match.away
    other_team = match.away if operation["side"] == "HOME" else match.home
    before_side = snapshot(side_team)
    before_other = snapshot(other_team)
    expected = expected_after(before_side, operation)
    assert expected != before_side, "the operation must change something to be meaningful"
    fixture.apply_python(match, [operation])
    assert snapshot(side_team) == expected
    assert snapshot(other_team) == before_other


def test_apply_python_rejects_unknown_kind(prediction_output):
    # 未知の操作名はValueErrorで止まり、黙って無視しないことを確かめます。
    match = new_match(prediction_output)
    with pytest.raises(ValueError, match="unknown operation"):
        fixture.apply_python(match, [{"side": "HOME", "kind": "teleport", "value": None}])


def test_python_pure_rounds_half_to_even():
    # 丸めが偶数丸めで、0.5→0、1.5→2、2.5→2、12.5→12、37.5→38になることを確かめます。
    result = fixture.python_pure({"round_values": [0.5, 1.5, 2.5, 12.5, 37.5], "triples": [], "shares": []})
    assert result["round"] == [0, 2, 2, 12, 38]


def test_python_pure_share_with_zero_total_is_fifty():
    # 支配率の二つの値の合計が0の時は50になり、ゼロ除算しないことを確かめます。
    result = fixture.python_pure({"round_values": [], "triples": [], "shares": [[0.0, 0.0], [1.0, 3.0], [1.0, 7.0]]})
    assert result["share_percent"] == [50, 25, 12]


def test_python_pure_percentages_sum_to_hundred_and_match_known_triples():
    # 三つ組の百分率の合計が100になり、割り切れる値は手で求めた値と一致することを確かめます。
    result = fixture.python_pure({"round_values": [], "triples": [[0.5, 0.25, 0.25], [1 / 3, 1 / 3, 1 / 3]], "shares": []})
    assert result["percentages"][0] == [50, 25, 25]
    assert sum(result["percentages"][1]) == 100


def test_make_pure_is_deterministic():
    # 乱数seedが固定なので、make_pureを何度呼んでも同じ入力になることを確かめます。
    first = fixture.make_pure()
    assert first == fixture.make_pure()
    assert first["round_values"] == list(fixture.ROUND_VALUES)


# {
#   責務: [case_by_name: 生成済みfixtureの境界ケースを名前で取り出します]
#   処理: [1: 予想のケース一覧を名前の辞書へ直す; 2: 指定名の期待値を返す]
#   引数: [document: 生成済みfixtureのJSON; name: ケース名]
#   戻り値: [dict]: そのケースの期待値（valid・forecast・xG等）
# }
def case_by_name(document: dict, name: str) -> dict:
    cases = {case["name"]: case["expected"] for case in document["prediction"]["cases"]}
    return cases[name]


def test_bench_strength_is_set_only_on_the_side_that_has_bench_players(prediction_output):
    # 控えを置いたケースでは該当側の控えの強さが0より大きく、反対側は0のままであることを確かめます。
    document = prediction_output["document"]
    one_home = case_by_name(document, "bench_one_home")
    assert one_home["home_forecast"]["bench"] > 0.0
    assert one_home["away_forecast"]["bench"] == 0.0
    four_away = case_by_name(document, "bench_four_away_ranked")
    assert four_away["away_forecast"]["bench"] > 0.0
    assert four_away["home_forecast"]["bench"] == 0.0
    both = case_by_name(document, "bench_both_teams")
    assert both["home_forecast"]["bench"] > 0.0
    assert both["away_forecast"]["bench"] > 0.0


def test_four_bench_players_use_the_mean_of_the_top_three(prediction_output):
    # 控え4人の能力値1000・5000・3000・2000に対し、上位3人（5000・3000・2000）の平均を5500で割った値になることを手計算で確かめます。
    # 各項目は同じ値なので、控え1人の平均は能力値÷5500になります。
    expected_value = (5000 + 3000 + 2000) / 3 / 5500
    four_away = case_by_name(prediction_output["document"], "bench_four_away_ranked")
    assert four_away["away_forecast"]["bench"] == pytest.approx(expected_value, abs=1e-9)


def test_bench_empty_after_clear_returns_to_base_values(prediction_output):
    # 控えを置いてから消したケースは、控えを一度も置かない基準ケースと同じ期待値に戻ることを確かめます。
    document = prediction_output["document"]
    base = case_by_name(document, "base")
    assert base["home_forecast"]["bench"] == 0.0
    assert case_by_name(document, "bench_empty_home") == base
    assert case_by_name(document, "bench_empty_both") == base
