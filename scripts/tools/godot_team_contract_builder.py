from __future__ import annotations

import ast
from copy import deepcopy

from scripts.core import stat_scale
from scripts.core.settings import HOME_RED, TACTIC_NAMES
from scripts.match.player_style_system import LEGACY_TYPE_MAP, PLAYER_TYPES, STYLE_FIELDS, TYPE_PREFERENCES
from scripts.match.skill_system import ALL_SKILLS, LEGACY_SKILL_ALIASES
from scripts.team.team_data import PLAYER_KEY_ALIASES, PLAYER_STAT_CANONICAL_KEYS
from scripts.team.uniform_data import UNIFORM_PART_SIZES, UNIFORM_VERSION


# {
#   責務: [GodotTeamContractBuilder: Python正本の定義と静的な旧能力キーから、独立したGodot用契約値を導出します]
#   フィールド: []
# }
class GodotTeamContractBuilder:
    # {
    #   責務: [extract_stat_fallbacks: 選手ソースに明記されたplayer_statの定数旧キーを抽出します]
    #   処理: [1: ソースをASTへ解析します; 2: 対象呼出しの旧キーを集めて矛盾を拒否します; 3: 行動能力の同名キーを補います]
    #   引数: [source: 読込済みのPython選手ソース]
    #   戻り値: [dict: 能力名から旧キーへの対応。構文不正はSyntaxError、定数の誤型・矛盾はValueErrorです]
    # }
    @staticmethod
    def extract_stat_fallbacks(source: str) -> dict[str, str]:
        # グループ表を複製せず、明示旧キー以外の既定Kickを従来どおり使用します。
        tree = ast.parse(source)
        result = {key: "Kick" for key in PLAYER_STAT_CANONICAL_KEYS}
        explicit: dict[str, str] = {}
        for node in ast.walk(tree):
            if not isinstance(node, ast.Call):
                continue
            fallback = GodotTeamContractBuilder._extract_constant_fallback(node)
            if fallback is None:
                continue
            key, legacy_key = fallback
            # ASTの巡回順に依存した最後勝ちで、矛盾を隠さないようにします。
            if key in explicit and explicit[key] != legacy_key:
                raise ValueError(f"Conflicting legacy_key for {key}: {explicit[key]!r} / {legacy_key!r}")
            explicit[key] = legacy_key
            result[key] = legacy_key
        result.update({key: key for key in STYLE_FIELDS.values()})
        return result

    # {
    #   責務: [_extract_constant_fallback: 一つのAST呼出しから、対象能力と定数旧キーを取り出します]
    #   処理: [1: 単純名player_statと文字列の能力名を確認します; 2: 定数legacy_keyの型を検査します]
    #   引数: [call: ASTの一呼出しノード]
    #   戻り値: [tupleまたはNone: 対象なら能力名と旧キー、対象外・動的値ならNone。誤った定数型はValueErrorです]
    # }
    @staticmethod
    def _extract_constant_fallback(call: ast.Call) -> tuple[str, str] | None:
        # 属性経由や別の関数、動的な能力名は従来の静的抽出対象に含めません。
        if not isinstance(call.func, ast.Name) or call.func.id != "player_stat":
            return None
        if len(call.args) < 2 or not isinstance(call.args[1], ast.Constant):
            return None
        key = call.args[1].value
        if not isinstance(key, str):
            return None
        for keyword in call.keywords:
            if keyword.arg != "legacy_key" or not isinstance(keyword.value, ast.Constant):
                continue
            legacy_key = keyword.value.value
            if not isinstance(legacy_key, str):
                raise ValueError(f"legacy_key must be a string for {key} (line {call.lineno})")
            return key, legacy_key
        return None

    # {
    #   責務: [build: 正本の定義を同じJSON階層へまとめ、編集が正本へ戻らない契約値を作ります]
    #   処理: [1: 能力・別名・戦術・タイプ・スキル・外観の定義を組み立てます; 2: 入れ子の可変値を独立したコピーへ変換します]
    #   引数: [fallbacks: 静的に導出済みの能力と旧キーの対応]
    #   戻り値: [dict: Python正本と可変値を共有しない契約スナップショットです。ファイルI/Oは行いません]
    # }
    @staticmethod
    def build(fallbacks: dict[str, str]) -> dict:
        # 項目名・順序・値は既存の導出形式を保ち、能力計算式を再実装しません。
        contract = {
            "contract_version": 1,
            "scale": {
                "current": stat_scale.current_scale_metadata(),
                "legacy_min": stat_scale.LEGACY_PLAYER_STAT_MIN,
                "legacy_max": stat_scale.LEGACY_PLAYER_STAT_MAX,
                "metadata_key": stat_scale.STAT_SCALE_METADATA_KEY,
                "player_default": stat_scale.PLAYER_STAT_DEFAULT,
                "manager_activity_default": stat_scale.MANAGER_ACTIVITY_DEFAULT,
                "manager_intelligence_default": stat_scale.MANAGER_INTELLIGENCE_DEFAULT,
                "grades": stat_scale.PLAYER_GRADE_THRESHOLDS,
            },
            "player_aliases": PLAYER_KEY_ALIASES,
            "stat_keys": PLAYER_STAT_CANONICAL_KEYS,
            "stat_fallbacks": fallbacks,
            "tactics": TACTIC_NAMES,
            "default_color": HOME_RED,
            "player_types": PLAYER_TYPES,
            "type_aliases": LEGACY_TYPE_MAP,
            "type_preferences": TYPE_PREFERENCES,
            "style_fields": STYLE_FIELDS,
            "skills": ALL_SKILLS,
            "skill_aliases": LEGACY_SKILL_ALIASES,
            "uniform": {"version": UNIFORM_VERSION, "parts": UNIFORM_PART_SIZES},
        }
        # 出力の編集で、ゲームや次回の導出が使う共有辞書を壊さないようにします。
        return deepcopy(contract)
