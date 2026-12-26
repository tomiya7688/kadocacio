"""勝敗予想（戦術・会場・控え・監督・欠員・退場の境界）と支配率の丸めをPython実装で作り、Godotの参照値にする。"""

import copy
import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.match.match_engine import Match
from scripts.match.prediction_system import evaluate_team, expected_goals, outcome_probabilities, percentage_triplet
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/prediction"
TACTICS = ("ULTRA_ATTACK", "ATTACK", "BALANCE", "DEFEND", "ULTRA_DEFEND", "NO_INSTRUCTION", "RANDOM", "UNKNOWN")
PURE_COUNT = 400
ROUND_VALUES = (0.5, 1.5, 2.5, 12.5, 37.5, 0.0, 100.0, 49.5, 50.5, 0.49999, 99.5)


# {
#   責務: [op: 両側へ同じ操作を与える記述を作ります]
#   処理: [1: 側・種類・値を辞書にまとめる]
#   引数: [side: HOMEかAWAY; kind: 操作名; value: 値（不要ならNone）]
#   戻り値: [dict: 操作の記述]
# }
def op(side: str, kind: str, value=None) -> dict:
    return {"side": side, "kind": kind, "value": value}


# {
#   責務: [bench_record: 控えの記録を一人分作ります]
#   処理: [1: 実データと同じく能力値を文字列で7項目に入れる; 2: 名前と能力値の辞書にまとめる]
#   引数: [level: 全項目に入れる能力値（文字列の数値、0..5500の範囲）]
#   戻り値: [dict]: 控えの記録（name・raw）
# }
def bench_record(level: str) -> dict:
    keys = (
        "ShotAccuracy",
        "PassingTechnique",
        "PassInterception",
        "DashSpeed",
        "MaxStamina",
        "MistakeAvoidance",
        "Intelligence",
    )
    return {"name": f"控え{level}", "raw": {key: level for key in keys}}


# {
#   責務: [make_cases: 予想の境界ケースを作ります]
#   処理: [1: 基準と戦術8種を作る; 2: 会場・控え・監督・欠員・退場・GK不在の組を作る]
#   引数: []
#   戻り値: [list]: 名前と操作の一覧
# }
def make_cases() -> list[dict]:
    cases = [{"name": "base", "ops": []}]
    for tactic in TACTICS:
        cases.append({"name": f"tactic_away_{tactic}", "ops": [op("AWAY", "tactic", tactic)]})
    cases += [
        {
            "name": "tactic_home_ULTRA_ATTACK_away_ULTRA_DEFEND",
            "ops": [op("HOME", "tactic", "ULTRA_ATTACK"), op("AWAY", "tactic", "ULTRA_DEFEND")],
        },
        {"name": "venue_home_HOME", "ops": [op("HOME", "venue", "HOME")]},
        {"name": "venue_away_HOME", "ops": [op("AWAY", "venue", "HOME")]},
        {"name": "venue_home_AWAY", "ops": [op("HOME", "venue", "AWAY")]},
        {"name": "bench_one_home", "ops": [op("HOME", "bench_set", [bench_record("4000")])]},
        {
            "name": "bench_four_away_ranked",
            "ops": [op("AWAY", "bench_set", [bench_record(level) for level in ("1000", "5000", "3000", "2000")])],
        },
        {
            "name": "bench_both_teams",
            "ops": [op("HOME", "bench_set", [bench_record("4000")]), op("AWAY", "bench_set", [bench_record("2500")])],
        },
        {"name": "bench_empty_home", "ops": [op("HOME", "bench_set", [bench_record("4000")]), op("HOME", "bench_clear")]},
        {
            "name": "bench_empty_both",
            "ops": [
                op("HOME", "bench_set", [bench_record("4000")]),
                op("AWAY", "bench_set", [bench_record("2500")]),
                op("HOME", "bench_clear"),
                op("AWAY", "bench_clear"),
            ],
        },
        {"name": "manager_blank_fullwidth_home", "ops": [op("HOME", "manager", "\u3000")]},
        {"name": "manager_blank_nbsp_away", "ops": [op("AWAY", "manager", "\u00a0")]},
        {"name": "manager_none_away", "ops": [op("AWAY", "manager", "")]},
        {"name": "no_mf_home", "ops": [op("HOME", "remove_role", "MF")]},
        {"name": "no_df_away", "ops": [op("AWAY", "remove_role", "DF")]},
        {"name": "no_fw_home", "ops": [op("HOME", "remove_role", "FW")]},
        {"name": "no_fw_df_both", "ops": [op("HOME", "remove_role", "FW"), op("AWAY", "remove_role", "DF")]},
        {"name": "sent_off_two_home", "ops": [op("HOME", "sent_off", 2)]},
        {"name": "sent_off_all_outfield_home", "ops": [op("HOME", "sent_off", 10)]},
        {"name": "sent_off_keeper_away", "ops": [op("AWAY", "sent_off_keeper")]},
        {"name": "no_keeper_home", "ops": [op("HOME", "remove_keeper")]},
        {
            "name": "combo_away",
            "ops": [
                op("AWAY", "tactic", "DEFEND"),
                op("AWAY", "venue", "HOME"),
                op("AWAY", "bench_clear"),
                op("AWAY", "sent_off", 1),
            ],
        },
    ]
    return cases


# {
#   責務: [apply_python: Pythonのチームへ操作を与えます]
#   処理: [1: 側のチームを選ぶ; 2: 種類ごとに戦術・会場・控え・監督・選手の集合を書き換える]
#   引数: [match: 開始済みのPython試合; operations: 操作の一覧]
#   戻り値: [None]: 両チームの値だけを書き換えます
# }
def apply_python(match: Match, operations: list[dict]) -> None:
    for item in operations:
        team = match.home if item["side"] == "HOME" else match.away
        kind = item["kind"]
        if kind == "tactic":
            team.tactic = item["value"]
        elif kind == "venue":
            team.venue_role = item["value"]
            for player in team.players:
                player.venue_role = item["value"]
        elif kind == "bench_clear":
            team.bench = []
        elif kind == "bench_set":
            team.bench = copy.deepcopy(item["value"])
        elif kind == "manager":
            team.manager = item["value"]
        elif kind == "remove_role":
            team.players = [player for player in team.players if player.role != item["value"]]
        elif kind == "remove_keeper":
            team.players = [player for player in team.players if not player.is_keeper]
        elif kind == "sent_off_keeper":
            for player in team.players:
                if player.is_keeper:
                    player.sent_off = True
        elif kind == "sent_off":
            for player in [p for p in team.players if not p.is_keeper][: item["value"]]:
                player.sent_off = True
        else:
            raise ValueError(f"unknown operation {kind}")


# {
#   責務: [forecast_dict: チームの評価値を、Godot側と比べやすい辞書にします]
#   処理: [1: 評価の全項目を数値にそろえる]
#   引数: [team: Pythonのチーム]
#   戻り値: [dict]: 評価の項目名と値
# }
def forecast_dict(team) -> dict:
    values = evaluate_team(team)
    return {
        "attack": values.attack,
        "defense": values.defense,
        "keeper": values.keeper,
        "control": values.control,
        "endurance": values.endurance,
        "intelligence": values.intelligence,
        "manager": values.manager,
        "bench": values.bench,
    }


# {
#   責務: [python_case: 一つの境界ケースをPython実装で評価します]
#   処理: [1: 入力を複製して試合を開始; 2: 操作を与える; 3: 控えや欠員で評価できない時は無効と記録する; 4: 予想値を記録する]
#   引数: [home: 正式入力のホーム; away: 正式入力のアウェイ; case: ケース]
#   戻り値: [dict]: ケースと参照値
# }
def python_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(copy.deepcopy(home), copy.deepcopy(away), "NEUTRAL", seed=41)
    match.start_new()
    apply_python(match, case["ops"])
    try:
        home_xg, away_xg = expected_goals(match.home, match.away)
    except StopIteration:
        return {**case, "expected": {"valid": False}}
    probabilities = outcome_probabilities(match.home, match.away)
    return {
        **case,
        "expected": {
            "valid": True,
            "home_forecast": forecast_dict(match.home),
            "away_forecast": forecast_dict(match.away),
            "home_xg": home_xg,
            "away_xg": away_xg,
            "probabilities": list(probabilities),
            "percentages": list(percentage_triplet(probabilities)),
        },
    }


# {
#   責務: [make_pure: 丸めと支配率の単体ケースを作ります]
#   処理: [1: 丸めの境界値を置く; 2: 確率の三つ組（同点を含む）を乱数で作る; 3: 支配率の二つの値を作る]
#   引数: []
#   戻り値: [dict]: 入力の一覧
# }
def make_pure() -> dict:
    rng = random.Random(1350)
    triples = [[1 / 3, 1 / 3, 1 / 3], [0.5, 0.25, 0.25], [0.125, 0.4375, 0.4375]]
    for _ in range(PURE_COUNT):
        raw = [rng.random() for _ in range(3)]
        total = sum(raw)
        triples.append([value / total for value in raw])
    shares = [[1.0, 1.0], [0.0, 0.0], [1.0, 3.0], [1.0, 7.0], [3.0, 5.0], [0.0, 2.0]]
    shares += [[rng.random() * 100.0, rng.random() * 100.0] for _ in range(PURE_COUNT)]
    return {"round_values": list(ROUND_VALUES), "triples": triples, "shares": shares}


# {
#   責務: [python_pure: 丸めと支配率の参照値をPython実装で作ります]
#   処理: [1: 偶数丸めの値を求める; 2: 三つ組の百分率を求める; 3: 支配率の百分率を求める]
#   引数: [pure: make_pureの入力]
#   戻り値: [dict]: 参照値
# }
def python_pure(pure: dict) -> dict:
    rounded = [round(value) for value in pure["round_values"]]
    percentages = [list(percentage_triplet(tuple(triple))) for triple in pure["triples"]]
    share_percent = []
    for home, away in pure["shares"]:
        total = home + away
        share = home / total if total else 0.5
        share_percent.append(round(100 * share))
    return {"round": rounded, "percentages": percentages, "share_percent": share_percent}


# {
#   責務: [write_prediction_fixture: 予想の境界ケースと丸めの参照値をfixtureの"prediction"へ保存します]
#   処理: [1: 通常の試合入力を作る; 2: 各ケースをPythonで評価する; 3: 単体の丸めを評価する; 4: 原本の変更を検査する]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple]: fixtureの場所と原本ハッシュ
# }
def write_prediction_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        pure = make_pure()
        document["prediction"] = {
            "cases": [python_case(home, away, case) for case in make_cases()],
            "pure": pure,
            "expected_pure": python_pure(pure),
        }
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
