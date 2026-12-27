"""チーム編集サービス用の導出契約（フォーメーション雛形・項目一覧）をGodot向けに検査・明示再生成します。チーム原本は変更しません。"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
from types import SimpleNamespace
from typing import Sequence

from scripts.core.paths import PROJECT_ROOT
from scripts.core.settings import TACTIC_NAMES
from scripts.core.stat_scale import (
    MANAGER_ACTIVITY_DEFAULT,
    MANAGER_INTELLIGENCE_DEFAULT,
    PLAYER_GRADE_THRESHOLDS,
    PLAYER_STAT_DEFAULT,
    PLAYER_STAT_INITIAL,
    PLAYER_STAT_MAX,
    PLAYER_STAT_MIN,
    legacy_player_stat_delta,
)
from scripts.team import team_rating
from scripts.match.player_style_system import PLAYER_TYPES
from scripts.match.skill_system import ALL_SKILLS
from scripts.team.team_editor import TeamEditor
from scripts.team.team_editor_data import (
    FORMATION_TEMPLATES,
    PLAYER_REQUIRED_FIELDS,
    STAT_FIELDS,
    STAT_GROUPS,
    TEAM_DEFAULTS,
    TEAM_FIELDS,
    _EDITOR_OPTIONS,
)
from scripts.tools.godot_team_contract_repository import GodotTeamContractRepository


EDITOR_CONTRACT_PATH = PROJECT_ROOT / "godot" / "data" / "team_editor_contract.json"


# 画面の数値入力のうち、能力値ではない項目です。範囲そのものはPython画面の処理から求めます。
_NUMERIC_TEAM_AND_PLAYER_KEYS = (
    "戦術変更への積極性",
    "選手交代への積極性",
    "インテリジェンス",
    "戦術への忠実さ",
    "ゾーン手前",
    "ゾーン奥",
    "ポジションX",
    "ポジションY",
    "年齢",
    "背番号",
)


# {
#   責務: [_numeric_bounds: 数値入力の増減で使う下限と上限を、Python画面の範囲判定から導出します]
#   処理: [1: 範囲判定が読む属性だけを持つ代役を作ります; 2: 能力と画面の数値項目ごとに実際の判定を呼びます]
#   引数: []
#   戻り値: [dict: 項目名から[下限, 上限]への辞書]
# }
def _numeric_bounds() -> dict:
    # 画面を生成せずに判定だけを使い、範囲の写しを持たないようにします。
    screen = SimpleNamespace(stat_groups=STAT_GROUPS, tuner_categories=(), tuner_options={})
    keys = dict.fromkeys((*STAT_FIELDS, *_NUMERIC_TEAM_AND_PLAYER_KEYS))
    return {key: list(TeamEditor._numeric_bounds(screen, key, "number")) for key in keys}


# {
#   責務: [_rank_section: 能力ランクの表示と目標値の計算に使うしきい値・分類を、Python正本から導出します]
#   処理: [1: 表示用のしきい値（team_rating）と目標値用のしきい値（PLAYER_GRADE_THRESHOLDS）を別々に写します; 2: 分類ごとに表示名・短い名前・日本語の項目名と、それに対応する正準キーを並べます]
#   引数: []
#   戻り値: [dict: thresholds・target_thresholds・categoriesを持つ新しい辞書]
# }
def _rank_section() -> dict:
    # 正準キーは現行の別名表から解決し、Godot側で別名の逆引きを持たないようにします。
    categories = []
    for category in team_rating.TUNER_CATEGORIES:
        fields = [str(field) for field in category.get("fields", ())]
        categories.append(
            {
                "id": str(category.get("id")),
                "label": str(category.get("label", "")),
                "short": str(category.get("short", category.get("label", "?"))),
                "fields": fields,
                "keys": [team_rating.JAPANESE_TO_CANONICAL.get(field, field) for field in fields],
            }
        )
    return {
        "thresholds": [dict(entry) for entry in team_rating.RANK_THRESHOLDS],
        "target_thresholds": [dict(entry) for entry in PLAYER_GRADE_THRESHOLDS],
        "categories": categories,
    }


# {
#   責務: [build: 編集サービスが使う項目一覧とフォーメーション雛形を、Python正本の値から導出します]
#   処理: [1: team_editor_dataの定数を読みます; 2: 雛形の座標をJSON配列へ直し、契約の版番号と共に返します; 3: スキルの絞り込みが空なら、画面と同じく全スキルにします]
#   引数: []
#   戻り値: [dict: contract_version・team_fields・player_required_fields・stat_fields・formation_templatesを持つ新しい辞書]
# }
def build() -> dict:
    # 雛形の値は team_editor_data の定数だけを正本にし、ここで座標を書き直しません。
    return {
        "contract_version": 1,
        "team_fields": list(TEAM_FIELDS),
        "player_required_fields": list(PLAYER_REQUIRED_FIELDS),
        "stat_fields": list(STAT_FIELDS),
        "formation_templates": {name: [[x, y] for x, y in points] for name, points in FORMATION_TEMPLATES.items()},
        "team_defaults": dict(TEAM_DEFAULTS),
        "editor_options": {
            "team_defaults": dict(_EDITOR_OPTIONS.get("team_defaults", {})),
            "player_types": list(_EDITOR_OPTIONS.get("player_types", [])),
            "tactics": list(_EDITOR_OPTIONS.get("tactics", [])),
            "generation_categories": list(_EDITOR_OPTIONS.get("generation_categories", [])),
            "generation_profiles": list(_EDITOR_OPTIONS.get("generation_profiles", [])),
            "team_templates": list(_EDITOR_OPTIONS.get("team_templates", [])),
            "spread_options": list(_EDITOR_OPTIONS.get("spread_options", [])),
            "skills": [name for name in _EDITOR_OPTIONS.get("skills", ALL_SKILLS) if name in ALL_SKILLS] or list(ALL_SKILLS),
        },
        "stat_groups": {group: list(fields) for group, fields in STAT_GROUPS.items()},
        "numeric_bounds": _numeric_bounds(),
        "rank": _rank_section(),
        "player_types": list(PLAYER_TYPES),
        "tactic_names": list(TACTIC_NAMES),
        "stat": {
            "min": float(PLAYER_STAT_MIN),
            "max": float(PLAYER_STAT_MAX),
            "initial": PLAYER_STAT_INITIAL,
            "default_target": round(PLAYER_STAT_DEFAULT),
            "spread_delta": {
                "小": legacy_player_stat_delta(45),
                "中": legacy_player_stat_delta(145),
                "大": legacy_player_stat_delta(300),
            },
            "manager_activity_default": MANAGER_ACTIVITY_DEFAULT,
            "manager_intelligence_default": MANAGER_INTELLIGENCE_DEFAULT,
        },
    }


# {
#   責務: [contract_text: 導出契約を既存契約と同じ表記のJSON本文へ直列化します]
#   処理: [1: 契約を生成します; 2: 日本語を保持し二空白インデントの末尾改行付きJSONにします]
#   引数: []
#   戻り値: [str: まだファイルへ保存していない契約本文です]
# }
def contract_text() -> str:
    # 本文の表記を既存の導出契約と揃え、比較を文字列一致で行えるようにします。
    return json.dumps(build(), ensure_ascii=False, indent=2) + "\n"


# {
#   責務: [check_contract: 保存済みのチーム編集契約が現在のPython正本と一致するか確認します]
#   処理: [1: 保存済み本文を読みます; 2: 欠落時はfalseとし、ある場合だけ導出本文と比較します]
#   引数: [path: 比較先。省略時は正式なチーム編集契約です]
#   戻り値: [bool: 一致すればtrue。欠落・不一致はfalse、読込・導出の失敗は例外として伝播します]
# }
def check_contract(path: Path = EDITOR_CONTRACT_PATH) -> bool:
    # 欠落した契約を検査時に黙って作らず、再生成は --write の明示操作だけにします。
    repository = GodotTeamContractRepository(PROJECT_ROOT / "scripts/match/player.py", path)
    stored = repository.read_contract_text()
    return stored is not None and stored == contract_text()


# {
#   責務: [main: 鮮度検査または明示再生成をCLIから実行し、結果を終了コードへ反映します]
#   処理: [1: --writeの指定を解析します; 2: 指定時だけ保存します; 3: 検査結果または実行エラーを表示します]
#   引数: [argv: CLI引数。Noneならプロセスの引数です]
#   戻り値: [int: 成功0、欠落・不一致1、読込・導出・保存エラー2です]
# }
def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true", help="導出したチーム編集契約だけを明示的に再生成します")
    args = parser.parse_args(argv)
    try:
        if args.write:
            repository = GodotTeamContractRepository(PROJECT_ROOT / "scripts/match/player.py", EDITOR_CONTRACT_PATH)
            repository.write_contract_text(contract_text())
            print(f"GODOT TEAM EDITOR CONTRACT: GENERATED {EDITOR_CONTRACT_PATH}")
            return 0
        if check_contract():
            print("GODOT TEAM EDITOR CONTRACT: PASS")
            return 0
    except (OSError, SyntaxError, ValueError) as error:
        print(f"GODOT TEAM EDITOR CONTRACT: ERROR: {error}")
        return 2
    print("GODOT TEAM EDITOR CONTRACT: STALE; run python -m scripts.tools.godot_team_editor_contract --write")
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
