"""能力ランクの換算と目標値の換算を、Python参照の値から作るGodot検査用fixtureです。原本は読むだけで変更しません。"""

from __future__ import annotations

import json
from pathlib import Path
from types import SimpleNamespace

from scripts.core.paths import USER_LOG_DIR
from scripts.core.stat_scale import PLAYER_STAT_MAX, PLAYER_STAT_MIN
from scripts.team import team_rating
from scripts.team.team_template_profile import rank_labels, target_for_rank
from scripts.tools.godot_team_editor_contract import check_contract


FIXTURE_ROOT = USER_LOG_DIR / "godot" / "team_rank"

# 丸めの境界を確かめるため、中間値が .5 になる合成のしきい値です（偶数側・奇数側の両方を含みます）。
SYNTHETIC_THRESHOLDS: dict[str, list[dict]] = {
    "half_to_even_down": [{"rank": "P", "minimum": 1}, {"rank": "Q", "minimum": 0}],
    "half_to_even_up": [{"rank": "R", "minimum": 3}, {"rank": "S", "minimum": 0}],
    "clamped_top": [{"rank": "T", "minimum": 5600}, {"rank": "U", "minimum": 4}],
}


# {
#   責務: [canonical_field_keys: 分類の日本語項目名を、Python参照と同じ正準キーへ直して一覧にします]
#   処理: [1: 表示用の分類を順に読む; 2: 各項目の正準キーを別名表から解決する]
#   引数: []
#   戻り値: [list[tuple[str, str]]]: (正準キー, 日本語の項目名) の組の一覧
# }
def canonical_field_keys() -> list[tuple[str, str]]:
    # 別名表の解決は Python 参照の JAPANESE_TO_CANONICAL と同じ規則にします。
    pairs: list[tuple[str, str]] = []
    for category in team_rating.TUNER_CATEGORIES:
        for field in category.get("fields", ()):
            pairs.append((team_rating.JAPANESE_TO_CANONICAL.get(str(field), str(field)), str(field)))
    return pairs


# {
#   責務: [entity_case: 一選手分の元の能力から、Python参照の表示文字と分類ごとのランクを作ります]
#   処理: [1: Python参照の選手と同じ形（data.raw）で渡す; 2: 表示文字と分類ごとのランクを返す]
#   引数: [name: 事例の名前; raw: 元の能力の辞書（JSONへ書ける値だけ）]
#   戻り値: [dict]: name・raw・text・gradesを持つ辞書
# }
def entity_case(name: str, raw: dict) -> dict:
    # 期待値は Python 参照関数の戻り値をそのまま使い、手で書いた値を混ぜません。
    player = SimpleNamespace(data={"raw": raw})
    return {
        "name": name,
        "raw": raw,
        "text": team_rating.compact_entity_grade_text(player),
        "grades": team_rating.entity_category_grades(player),
    }


# {
#   責務: [entity_cases: 境界・欠け・型の違いを含む一選手分の事例を作ります]
#   処理: [1: 空・最大値を作る; 2: 表示用のしきい値ごとに、ちょうど・1つ下の値を全項目へ入れる; 3: 欠け・文字列・非数・正準キーと項目名の両方を作る]
#   引数: []
#   戻り値: [list[dict]]: entity_caseで作った事例の一覧
# }
def entity_cases() -> list[dict]:
    keys = canonical_field_keys()
    cases = [entity_case("空の能力", {}), entity_case("最大値", {key: PLAYER_STAT_MAX for key, _ in keys})]
    for entry in team_rating.RANK_THRESHOLDS:
        minimum = float(entry["minimum"])
        cases.append(entity_case(f"しきい値ちょうど {entry['rank']}", {key: minimum for key, _ in keys}))
        cases.append(entity_case(f"しきい値の1つ下 {entry['rank']}", {key: minimum - 1 for key, _ in keys}))
    cases.append(entity_case("欠けた項目は0", {"ShotPower": 4000}))
    cases.append(entity_case("文字列の数値", {"ShotPower": "4000"}))
    cases.append(entity_case("数値でない文字列とnull", {"ShotPower": "abc", "PassPower": None}))
    cases.append(entity_case("正準キーを優先", {"ShotPower": 1000, "シュート力": 5000}))
    cases.append(entity_case("日本語の項目名だけ", {"シュート力": 5000, "パス力": 3000}))
    cases.append(entity_case("小数の平均", {"ShotPower": 2001, "ShotAccuracy": 2000}))
    return cases


# {
#   責務: [average_cases: 平均値からランクへの換算の事例を作ります]
#   処理: [1: しきい値ごとに ちょうど・1つ下・0.5上 を作る; 2: 負数・0・上限と上限超えを加える; 3: Python参照の換算結果を期待値にする]
#   引数: []
#   戻り値: [list[dict]]: valueとrankを持つ事例の一覧
# }
def average_cases() -> list[dict]:
    values: list[float] = [-1.0, 0.0, float(PLAYER_STAT_MAX), float(PLAYER_STAT_MAX) + 1.0]
    for entry in team_rating.RANK_THRESHOLDS:
        minimum = float(entry["minimum"])
        values.extend([minimum, minimum - 0.5, minimum + 0.5])
    return [{"value": value, "rank": team_rating.rank_for_average(value)} for value in values]


# {
#   責務: [target_cases: ランクから目標値への換算の事例を作ります]
#   処理: [1: 表示用の全ランク（目標値の並び）を作る; 2: 未知のランクを作る; 3: 合成のしきい値ごとに全ランクと未知のランクを作る]
#   引数: []
#   戻り値: [list[dict]]: rank・thresholds・targetを持つ事例の一覧（thresholdsがnullなら製品のしきい値）
# }
def target_cases() -> list[dict]:
    cases = [{"rank": rank, "thresholds": None, "target": target_for_rank(rank)} for rank in rank_labels()]
    cases.append({"rank": "ZZ", "thresholds": None, "target": target_for_rank("ZZ")})
    for name, thresholds in SYNTHETIC_THRESHOLDS.items():
        for entry in [*thresholds, {"rank": "ZZ"}]:
            rank = str(entry["rank"])
            cases.append({"rank": rank, "thresholds": name, "target": target_for_rank(rank, thresholds)})
    return cases


# {
#   責務: [rank_document: 能力ランク検査の全事例を一つの文書にまとめます]
#   処理: [1: 分類の名前と正準キーを載せる; 2: 換算・一選手・目標値の事例を作る; 3: 合成のしきい値を名前付きで載せる]
#   引数: []
#   戻り値: [dict]: categories・averages・entities・targets・synthetic_thresholdsを持つ辞書
# }
def rank_document() -> dict:
    return {
        "categories": [
            {"id": str(c.get("id")), "short": str(c.get("short", c.get("label", "?")))} for c in team_rating.TUNER_CATEGORIES
        ],
        "averages": average_cases(),
        "entities": entity_cases(),
        "targets": target_cases(),
        "synthetic_thresholds": SYNTHETIC_THRESHOLDS,
    }


# {
#   責務: [write_fixture: 能力ランク検査のfixtureを隔離フォルダへ書き出します]
#   処理: [1: 契約が現在のPython正本と一致するか確かめる; 2: 文書を作って隔離フォルダへ書く]
#   引数: []
#   戻り値: [Path]: 書き出したfixtureのパス
# }
def write_fixture() -> Path:
    # 契約が古い時は検査を通さず、再生成は契約生成の --write の明示操作だけにします。
    if not check_contract():
        raise ValueError("Godot team editor contract is stale; regenerate explicitly with godot_team_editor_contract --write")
    FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
    output = FIXTURE_ROOT / "oracle.json"
    output.write_text(json.dumps(rank_document(), ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return output


__all__ = ("FIXTURE_ROOT", "SYNTHETIC_THRESHOLDS", "rank_document", "write_fixture")
