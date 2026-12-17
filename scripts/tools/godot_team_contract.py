"""Python正本からGodotのチーム契約を検査・明示再生成します。チーム原本は変更しません。"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
from typing import Sequence

from scripts.core import stat_scale
from scripts.core.paths import PROJECT_ROOT
from scripts.core.settings import HOME_RED, TACTIC_NAMES
from scripts.match.player_style_system import LEGACY_TYPE_MAP, PLAYER_TYPES, STYLE_FIELDS, TYPE_PREFERENCES
from scripts.match.skill_system import ALL_SKILLS, LEGACY_SKILL_ALIASES
from scripts.team.team_data import PLAYER_KEY_ALIASES, PLAYER_STAT_CANONICAL_KEYS
from scripts.team.uniform_data import UNIFORM_PART_SIZES, UNIFORM_VERSION
from scripts.tools.godot_team_contract_builder import GodotTeamContractBuilder
from scripts.tools.godot_team_contract_repository import GodotTeamContractRepository


CONTRACT_PATH = PROJECT_ROOT / "godot" / "data" / "team_contract.json"


# 既存の呼び出し元が参照するPython定数の公開名も維持します。導出式の正本はBuilderです。
__all__ = (
    "CONTRACT_PATH", "stat_scale", "HOME_RED", "TACTIC_NAMES", "LEGACY_TYPE_MAP",
    "PLAYER_TYPES", "STYLE_FIELDS", "TYPE_PREFERENCES", "ALL_SKILLS", "LEGACY_SKILL_ALIASES",
    "PLAYER_KEY_ALIASES", "PLAYER_STAT_CANONICAL_KEYS", "UNIFORM_PART_SIZES", "UNIFORM_VERSION",
    "stat_fallbacks", "build_contract", "contract_text", "check_contract", "main",
)


# {
#   責務: [stat_fallbacks: 既存APIから、現在の選手ソースの旧能力キー導出へ接続します]
#   処理: [1: 読み取り専用リポジトリからソースを得ます; 2: 静的な旧キー抽出へ渡します]
#   引数: []
#   戻り値: [dict: 従来の能力と旧キー対応。読込・構文・導出失敗は伝播します]
# }
def stat_fallbacks() -> dict[str, str]:
    # 正本変更後も古い値を使わず、PROJECT_ROOTの既存差替え口も維持します。
    repository = GodotTeamContractRepository(PROJECT_ROOT / "scripts/match/player.py", CONTRACT_PATH)
    return GodotTeamContractBuilder.extract_stat_fallbacks(repository.read_player_source())


# {
#   責務: [build_contract: 既存APIから独立した契約スナップショットを生成します]
#   処理: [1: 旧キーを導出します; 2: 契約Builderへ渡します]
#   引数: []
#   戻り値: [dict: 元のJSON階層・値を保ち、Python正本と可変値を共有しない契約です]
# }
def build_contract() -> dict:
    # oracleなど既存のimportを変更せず、生成責務を専用クラスへ接続します。
    return GodotTeamContractBuilder.build(stat_fallbacks())


# {
#   責務: [contract_text: 導出契約を従来どおりのUTF-8向けJSON本文へ直列化します]
#   処理: [1: 契約を生成します; 2: 日本語保持・二空白インデント・末尾改行のJSONへ変換します]
#   引数: []
#   戻り値: [str: ファイルへまだ保存していない契約本文です]
# }
def contract_text() -> str:
    # 項目順とJSON表記を変えず、ファイルI/Oはここへ持ち込みません。
    return json.dumps(build_contract(), ensure_ascii=False, indent=2) + "\n"


# {
#   責務: [check_contract: 保存済み契約が現在のPython正本から導出した本文と一致するか確認します]
#   処理: [1: 保存済み本文を読みます; 2: ファイルがある場合だけ現在の導出本文と比較します]
#   引数: [path: 比較先。省略時は従来の正式契約です]
#   戻り値: [bool: 一致すればtrue。欠落・不一致はfalse、読込・導出失敗は伝播します]
# }
def check_contract(path: Path = CONTRACT_PATH) -> bool:
    # 鮮度検査だけでは欠落や古い契約を黙って生成・上書きしません。
    repository = GodotTeamContractRepository(PROJECT_ROOT / "scripts/match/player.py", path)
    stored = repository.read_contract_text()
    return stored is not None and stored == contract_text()


# {
#   責務: [main: 契約の鮮度検査または明示再生成をCLIから実行し、結果を終了コードへ反映します]
#   処理: [1: --writeの指定を解析します; 2: 指定時だけ生成・保存を呼びます; 3: 検査結果または実行エラーを表示します]
#   引数: [argv: CLI引数。Noneならプロセスの引数です]
#   戻り値: [int: 成功0、欠落・不一致1、読込・構文・導出・保存エラー2です]
# }
def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true", help="導出したGodot契約だけを明示的に再生成します")
    args = parser.parse_args(argv)
    try:
        # 全本文を生成してから保存し、途中失敗で既存の導出JSONを壊しません。
        if args.write:
            repository = GodotTeamContractRepository(PROJECT_ROOT / "scripts/match/player.py", CONTRACT_PATH)
            repository.write_contract_text(contract_text())
            print(f"GODOT CONTRACT: GENERATED {CONTRACT_PATH}")
            return 0
        if check_contract():
            print("GODOT CONTRACT: PASS")
            return 0
    except (OSError, SyntaxError, ValueError) as error:
        # 実行の失敗は古い契約と区別し、成功表示や自動的な修復を行いません。
        print(f"GODOT CONTRACT: ERROR: {error}")
        return 2
    print("GODOT CONTRACT: STALE; run python -m scripts.tools.godot_team_contract --write")
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
