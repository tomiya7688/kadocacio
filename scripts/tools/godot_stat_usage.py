"""Godotの試合演算が契約の全能力値を参照しているかを対応表にし、未参照の主キーを検査します。契約と参照元は読み取り専用です。"""

from __future__ import annotations

import argparse
import json
import re
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Sequence

from scripts.core.paths import PROJECT_ROOT


CONTRACT_RELATIVE = Path("godot/data/team_contract.json")
PLAYER_RELATIVE = Path("scripts/match/player.py")
DOC_RELATIVE = Path("doc/Godot能力値対応表.md")
GODOT_SEARCH_DIRS = ("godot/scripts/match", "godot/scripts/core")
PYTHON_SEARCH_DIRS = ("scripts/match",)
KIND_PRIMARY = "主キー"
KIND_STYLE = "行動傾向"
KIND_LEGACY = "旧キー"
PLAYER_STAT_PATTERN = re.compile(r'player_stat\(\s*raw\s*,\s*"(\w+)"')
ATTRIBUTE_PATTERN = re.compile(r'self\.(\w+)\s*=\s*player_stat\(\s*raw\s*,\s*"(\w+)"')


# {
#   責務: [StatRow: 能力キー1件の区分と、Godot・Pythonの参照元ファイルを保持します]
#   フィールド: [
#     key: 能力キー（CamelCase）,
#     kind: 主キー・行動傾向・旧キーのいずれか,
#     godot_files: GodotのGDファイル相対パス（ソート済み）,
#     python_files: Python参考の相対パス（ソート済み）,
#     related_keys: 旧キーの場合に旧キーへ導かれる主キー一覧
#   ]
# }
@dataclass(frozen=True)
class StatRow:
    key: str
    kind: str
    godot_files: tuple[str, ...]
    python_files: tuple[str, ...]
    related_keys: tuple[str, ...]


# {
#   責務: [read_contract: 能力キー・行動傾向・旧キー対応を含むGodot契約を読み取ります]
#   処理: [1: 契約JSONのパスを組み立てます; 2: UTF-8で読み、辞書へ変換します]
#   引数: [root: プロジェクトのルートです]
#   戻り値: [dict: 契約JSONの内容です]
# }
def read_contract(root: Path) -> dict:
    # 読み取りだけを行い、契約ファイルを書き換えません。
    return json.loads((root / CONTRACT_RELATIVE).read_text(encoding="utf-8"))


# {
#   責務: [classify_keys: 能力キーを主キー・行動傾向・旧キーへ分類します]
#   処理: [1: style_fieldsの値を行動傾向とします; 2: player.pyのplayer_stat第2引数を主キーとします; 3: 残りを旧キーとします]
#   引数: [contract: 契約辞書; player_source: player.pyの本文]
#   戻り値: [dict: 能力キーから区分への対応。stat_keysの順序を保ちます]
# }
def classify_keys(contract: dict, player_source: str) -> dict[str, str]:
    # 旧キーは主キーとして直接参照されないキーに限ります。
    style_values = set(contract["style_fields"].values())
    primary = set(PLAYER_STAT_PATTERN.findall(player_source))
    kinds: dict[str, str] = {}
    for key in contract["stat_keys"]:
        if key in style_values:
            kinds[key] = KIND_STYLE
        elif key in primary:
            kinds[key] = KIND_PRIMARY
        else:
            kinds[key] = KIND_LEGACY
    return kinds


# {
#   責務: [find_reference_files: 指定ディレクトリ内で条件に合う参照元ファイルを集めます]
#   処理: [1: 各ディレクトリを再帰的に走査します; 2: 本文が条件を満たすファイルの相対パスを集めます; 3: ソートして返します]
#   引数: [root: プロジェクトのルート; search_dirs: 走査するルートからのディレクトリ; suffix: 拡張子; matches: 本文を受け取り条件を判定する関数]
#   戻り値: [tuple[str, ...]: POSIX形式の相対パスをソートした一覧です]
# }
def find_reference_files(
    root: Path, search_dirs: Sequence[str], suffix: str, matches: Callable[[str], bool]
) -> tuple[str, ...]:
    # 存在しないディレクトリは参照なしとして扱い、失敗を隠しません。
    found: list[str] = []
    for directory in search_dirs:
        base = root / directory
        if not base.is_dir():
            continue
        for path in base.rglob(f"*{suffix}"):
            if path.is_file() and matches(path.read_text(encoding="utf-8")):
                found.append(path.relative_to(root).as_posix())
    return tuple(sorted(found))


# {
#   責務: [literal_regex: 能力キーの文字列リテラルを表す正規表現を作ります]
#   処理: [1: 候補語を正規表現として安全にエスケープします; 2: 指定された引用符で囲む形の表現を組みます]
#   引数: [tokens: 候補語の列; quotes: 許可する引用符の文字]
#   戻り値: [re.Pattern: 文字列リテラルに一致する正規表現です]
# }
def literal_regex(tokens: Sequence[str], quotes: str) -> re.Pattern[str]:
    # 語の一部への誤一致を防ぐため、前後を引用符で囲んだ形だけを探します。
    alternatives = "|".join(re.escape(token) for token in tokens)
    return re.compile(rf"[{quotes}](?:{alternatives})[{quotes}]")


# {
#   責務: [build_rows: 契約とPython正本から、能力キーごとの参照対応行を組み立てます]
#   処理: [1: 契約とplayer.pyを読みます; 2: 区分を分類します; 3: 主キーはGodotとPythonの参照元を探します; 4: 旧キーは対応する主キーを集めます]
#   引数: [root: プロジェクトのルートです。省略時はPROJECT_ROOTです]
#   戻り値: [list[StatRow]: stat_keysの順序に並んだ対応行です]
# }
def build_rows(root: Path = PROJECT_ROOT) -> list[StatRow]:
    # 読み取り専用で、Godot・Pythonのソースを変更しません。
    contract = read_contract(root)
    player_source = (root / PLAYER_RELATIVE).read_text(encoding="utf-8")
    kinds = classify_keys(contract, player_source)
    snake_by_camel = {camel: snake for snake, camel in contract["style_fields"].items()}
    fallbacks: dict[str, str] = contract["stat_fallbacks"]
    rows: list[StatRow] = []
    for key in contract["stat_keys"]:
        kind = kinds[key]
        if kind == KIND_LEGACY:
            # 旧キーは直接参照せず、旧キーへ導かれる主キーの一覧だけを示します。
            related = tuple(sorted(k for k, legacy in fallbacks.items() if legacy == key and kinds.get(k) != KIND_LEGACY))
            rows.append(StatRow(key, kind, (), (), related))
            continue
        # 行動傾向は契約のsnake_case文字列でも参照されるため、両方の語を探します。
        tokens = [key]
        if key in snake_by_camel:
            tokens.append(snake_by_camel[key])
        godot_pattern = literal_regex(tokens, '"')
        attributes = sorted({attr for attr, stat in ATTRIBUTE_PATTERN.findall(player_source) if stat == key})
        python_pattern = literal_regex(tokens, "\"'")
        attribute_pattern = re.compile(rf"\.(?:{'|'.join(re.escape(a) for a in attributes)})\b") if attributes else None

        def python_matches(text: str, pattern=python_pattern, attr=attribute_pattern) -> bool:
            # 文字列リテラルまたは属性アクセスのどちらかがあれば参考として数えます。
            return pattern.search(text) is not None or (attr is not None and attr.search(text) is not None)

        godot_files = find_reference_files(root, GODOT_SEARCH_DIRS, ".gd", godot_pattern.search)
        python_files = find_reference_files(root, PYTHON_SEARCH_DIRS, ".py", python_matches)
        rows.append(StatRow(key, kind, godot_files, python_files, ()))
    return rows


# {
#   責務: [unused_primary_keys_from_rows: 対応行からGodot未参照の主キー・行動傾向を抜き出します]
#   処理: [1: 旧キーを除外します; 2: Godotの参照元が空の行を集めます]
#   引数: [rows: build_rowsの結果]
#   戻り値: [list[str]: 未参照キーの一覧です。全件参照されていれば空です]
# }
def unused_primary_keys_from_rows(rows: Sequence[StatRow]) -> list[str]:
    # 旧キーは直接参照を要求しないため、検査対象にしません。
    return [row.key for row in rows if row.kind != KIND_LEGACY and not row.godot_files]


# {
#   責務: [unused_primary_keys: Godotで参照されていない主キーと行動傾向の一覧を返します]
#   処理: [1: 対応行を組み立てます; 2: 未参照キーを抽出します]
#   引数: [root: プロジェクトのルートです。省略時はPROJECT_ROOTです]
#   戻り値: [list[str]: 未参照キーの一覧です。0件なら空です]
# }
def unused_primary_keys(root: Path = PROJECT_ROOT) -> list[str]:
    # 読込や構文の失敗は握りつぶさず、呼び出し元へ伝えます。
    return unused_primary_keys_from_rows(build_rows(root))


# {
#   責務: [render_markdown: 対応行から、変動値を含まないMarkdown対応表を作ります]
#   処理: [1: 要約と生成方法を書きます; 2: 能力キー・区分・参照ファイルの表を書きます]
#   引数: [rows: build_rowsの結果]
#   戻り値: [str: 末尾改行つきのMarkdown本文です]
# }
def render_markdown(rows: Sequence[StatRow]) -> str:
    # 最終確認日などの変わる値を入れず、同じ入力から常に同じ本文を出します。
    lines = [
        "# Godot能力値対応表",
        "",
        "## 要約",
        "",
        "- 目的: Godotの試合演算が契約の全能力値を参照しているかを、能力キーごとに追跡します。",
        "- 状態: 生成物です。手で編集せず、正本は `godot/data/team_contract.json` と `scripts/match/player.py` です。未参照の主キーは `--check` で失敗します。",
        "- 生成方法: `python -m scripts.tools.godot_stat_usage --write`",
        "- 検査方法: `python -m scripts.tools.godot_stat_usage --check`",
        "- 関連文書: [doc/Godot移行.md](Godot移行.md)",
        "",
        "## 対応表",
        "",
        "Godotの参照は `godot/scripts/match` と `godot/scripts/core` の `.gd` 内の文字列リテラルで判定します。"
        "Pythonの参照は参考列で、`scripts/match` の `.py` 内の文字列リテラルまたは属性アクセスで判定します。"
        "旧キーの行は、`stat_fallbacks` で旧キーを持つ主キーを示します。",
        "",
        "| 能力キー | 区分 | Godotの参照ファイル | Pythonの参照ファイル |",
        "| --- | --- | --- | --- |",
    ]
    for row in rows:
        if row.kind == KIND_LEGACY:
            godot_cell = "対応する主キー: " + (", ".join(row.related_keys) if row.related_keys else "なし")
            python_cell = "-"
        else:
            godot_cell = ", ".join(row.godot_files) if row.godot_files else "なし"
            python_cell = ", ".join(row.python_files) if row.python_files else "なし"
        lines.append(f"| {row.key} | {row.kind} | {godot_cell} | {python_cell} |")
    return "\n".join(lines) + "\n"


# {
#   責務: [doc_is_current: 既存の対応表が現在の生成結果と一致するかを判定します]
#   処理: [1: 対応行から生成本文を作ります; 2: 既存ファイルがあれば本文を比較します]
#   引数: [rows: build_rowsの結果; root: プロジェクトのルート]
#   戻り値: [bool: 一致すればtrue。欠落・不一致はfalseです]
# }
def doc_is_current(rows: Sequence[StatRow], root: Path = PROJECT_ROOT) -> bool:
    # 欠落を黙って生成せず、不一致として呼び出し元へ返します。
    path = root / DOC_RELATIVE
    return path.is_file() and path.read_text(encoding="utf-8") == render_markdown(rows)


# {
#   責務: [write_doc: 生成した対応表を明示的に保存します]
#   処理: [1: 対応行から本文を作ります; 2: 保存先の親ディレクトリを確認して書き込みます]
#   引数: [root: プロジェクトのルート]
#   戻り値: [Path: 保存したファイルのパスです]
#   副作用: [doc/Godot能力値対応表.md を上書きします]
# }
def write_doc(root: Path = PROJECT_ROOT) -> Path:
    # 本文の生成に失敗した場合は既存の表を壊さないよう、先に本文を作ります。
    text = render_markdown(build_rows(root))
    path = root / DOC_RELATIVE
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    return path


# {
#   責務: [main: 対応表の表示・生成・検査をCLIから実行し、結果を終了コードへ反映します]
#   処理: [1: 引数を解析します; 2: --writeなら保存します; 3: --checkなら未参照キーと差分を検査します; 4: 指定なしなら標準出力へ表示します]
#   引数: [argv: CLI引数。Noneならプロセスの引数です]
#   戻り値: [int: 成功0、未参照キー・差分1、読込や構文などのエラー2です]
# }
def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--write", action="store_true", help="対応表を doc/Godot能力値対応表.md へ明示的に保存します")
    group.add_argument("--check", action="store_true", help="保存済みの表と未参照の主キーを検査します")
    args = parser.parse_args(argv)
    try:
        if args.write:
            path = write_doc(PROJECT_ROOT)
            print(f"GODOT STAT USAGE: GENERATED {path}")
            return 0
        rows = build_rows(PROJECT_ROOT)
        if not args.check:
            print(render_markdown(rows), end="")
            return 0
        unused = unused_primary_keys_from_rows(rows)
        current = doc_is_current(rows, PROJECT_ROOT)
    except (OSError, ValueError, KeyError) as error:
        # 失敗を成功と誤表示せず、再生成も自動では行いません。
        print(f"GODOT STAT USAGE: ERROR: {error}")
        return 2
    if unused:
        print("GODOT STAT USAGE: UNUSED PRIMARY KEYS: " + ", ".join(unused))
    if not current:
        print("GODOT STAT USAGE: STALE; run python -m scripts.tools.godot_stat_usage --write")
    if unused or not current:
        return 1
    print("GODOT STAT USAGE: PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
