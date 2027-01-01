from __future__ import annotations

import json
import re
from pathlib import Path

from scripts.core.paths import (
    LEAGUES_PATH,
    LEAGUE_SAVE_DIR,
    LEAGUE_STATE_PATH,
    LEAGUE_TEMPLATE_DIR,
    PROJECT_ROOT,
    TEAMS_DIR,
)
from scripts.team.team_identity import (
    TEAM_ID_ALIASES_KEY,
    TEAM_ID_KEY,
    ensure_team_identity,
    legacy_team_id,
    team_id_aliases,
)
from scripts.tools.cli_atomic_write import atomic_write_bytes
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_parser import ContractArgumentParser
from scripts.tools.cli_progress import CliProgress
from scripts.tools.cli_runner import ensure_output_separate, run_mutation


def _decode_json_bytes(raw: bytes) -> tuple[str, bytes]:
    bom = b"\xef\xbb\xbf" if raw.startswith(b"\xef\xbb\xbf") else b""
    return raw[len(bom) :].decode("utf-8"), bom


# {
#   責務: [_append_root_fields: 既存の整形を保ってJSONの最上位へ項目を追記する]
#   処理: [1: 追記項目がなければ終了; 2: 追記後の内容を作って検査; 3: dry-runでなければ原子的に書く]
#   引数: [path: 対象ファイル; fields: 追記する項目; dry_run: 書かない]
#   戻り値: [bool: 変更した、または変更する予定ならTrue。不正なJSONはValueError]
# }
def _append_root_fields(path: Path, fields: list[tuple[str, object]], *, dry_run: bool = False) -> bool:
    """Append root JSON fields while preserving the file's existing formatting."""
    if not fields:
        return False
    raw = path.read_bytes()
    text, bom = _decode_json_bytes(raw)
    json.loads(text)
    newline = "\r\n" if "\r\n" in text else "\n"
    stripped_end = len(text.rstrip())
    closing = text.rfind("}", 0, stripped_end)
    if closing < 0:
        raise ValueError(f"JSONのルート終端が見つかりません: {path}")
    before = text[:closing]
    after = text[closing:]
    trimmed = before.rstrip()
    whitespace = before[len(trimmed) :]
    separator = "" if trimmed.endswith("{") else ","
    indent_match = re.search(r"(?:\r?\n)([ \t]+)\"", text)
    indent = indent_match.group(1) if indent_match else "  "
    additions = ("," + newline).join(
        f"{indent}{json.dumps(key, ensure_ascii=False)}: {json.dumps(value, ensure_ascii=False)}"
        for key, value in fields
    )
    if whitespace:
        inserted = trimmed + separator + whitespace + additions + newline + after
    else:
        inserted = trimmed + separator + newline + additions + newline + after
    json.loads(inserted)
    if not dry_run:
        atomic_write_bytes(path, bom + inserted.encode("utf-8"))
    return True


# {
#   責務: [_replace_reference_ids: 参照ファイル内の旧チームIDを新IDへ置き換える]
#   処理: [1: 文字列全体が一致するIDだけ置換; 2: 変化がなければ終了; 3: 検査してdry-runでなければ原子的に書く]
#   引数: [path: 参照ファイル; replacements: 旧IDと新ID; dry_run: 書かない]
#   戻り値: [bool: 変更した、または変更する予定ならTrue。不正なJSONはValueError]
# }
def _replace_reference_ids(path: Path, replacements: dict[str, str], *, dry_run: bool = False) -> bool:
    """Replace only complete JSON string tokens, preserving surrounding layout."""
    raw = path.read_bytes()
    text, bom = _decode_json_bytes(raw)
    json.loads(text)
    changed = text
    for old_id, new_id in replacements.items():
        changed = changed.replace(
            json.dumps(old_id, ensure_ascii=False),
            json.dumps(new_id, ensure_ascii=False),
        )
    if changed == text:
        return False
    json.loads(changed)
    if not dry_run:
        atomic_write_bytes(path, bom + changed.encode("utf-8"))
    return True


# {
#   責務: [migrate_team_tree: チームへ恒久IDを付与し参照を更新する]
#   処理: [1: 全チームを読みIDの重複を検査; 2: 不足項目を追記; 3: 参照ファイルのIDを置換; 4: dry-runでは同じ計画を書かずに記録する]
#   引数: [teams_root: チームの親フォルダ; reference_paths: 参照ファイル; dry_run: 書かない; progress: 任意の処理位置と対象の記録]
#   戻り値: [dict: 旧IDと恒久IDの対応。不正なJSONや重複IDはValueError]
# }
def migrate_team_tree(
    teams_root: Path,
    reference_paths: list[Path] | tuple[Path, ...] = (),
    *,
    dry_run: bool = False,
    progress: CliProgress | None = None,
) -> dict[str, str]:
    """Persist permanent IDs without reformatting existing JSON files."""
    progress = progress or CliProgress()
    teams_root = Path(teams_root).resolve()
    replacements: dict[str, str] = {}
    records: list[tuple[Path, str, list[str], bool, bool]] = []
    team_id_sources: dict[str, Path] = {}

    for path in sorted(teams_root.rglob("*.json")):
        progress.current = path
        text, _bom = _decode_json_bytes(path.read_bytes())
        payload = json.loads(text)
        if not isinstance(payload, dict):
            raise ValueError(f"チームJSONの最上位がオブジェクトではありません: {path}")
        relative = path.relative_to(teams_root).as_posix()
        old_id = legacy_team_id(relative)
        had_id = bool(str(payload.get(TEAM_ID_KEY, "")).strip())
        had_aliases = TEAM_ID_ALIASES_KEY in payload
        team_id = ensure_team_identity(payload, legacy_id=old_id, deterministic=True)
        aliases = team_id_aliases(payload)
        previous = team_id_sources.get(team_id)
        if previous is not None and previous != path:
            raise ValueError(f"チームIDが重複しています: {team_id}: {previous} / {path}")
        team_id_sources[team_id] = path
        replacements[old_id] = team_id
        records.append((path, team_id, aliases, had_id, had_aliases))

    for path, team_id, aliases, had_id, had_aliases in records:
        fields: list[tuple[str, object]] = []
        if not had_id:
            fields.append((TEAM_ID_KEY, team_id))
        if not had_aliases:
            fields.append((TEAM_ID_ALIASES_KEY, aliases))
        progress.current = path
        progress.record_write(path, lambda: _append_root_fields(path, fields, dry_run=dry_run))

    for reference in dict.fromkeys(Path(path) for path in reference_paths):
        progress.current = reference
        if reference.is_file():
            progress.record_write(
                reference, lambda: _replace_reference_ids(reference, replacements, dry_run=dry_run)
            )
    return replacements


# {
#   責務: [default_reference_directories: 参照ファイルを列挙するフォルダを返す]
#   処理: [1: 利用者データとリポジトリ直下のテンプレート・セーブのフォルダを並べる]
#   引数: []
#   戻り値: [list[Path]: フォルダ（存在しないものも含む）]
# }
def default_reference_directories() -> list[Path]:
    return [
        LEAGUE_TEMPLATE_DIR,
        LEAGUE_SAVE_DIR,
        PROJECT_ROOT / "league_templates",
        PROJECT_ROOT / "league_save",
    ]


# {
#   責務: [default_reference_paths: チームIDを参照するファイルの一覧を返す]
#   処理: [1: 固定のリーグ定義と状態を並べる; 2: 列挙フォルダのJSONを足して重複を除く]
#   引数: []
#   戻り値: [list[Path]: 参照ファイル]
# }
def default_reference_paths() -> list[Path]:
    root = PROJECT_ROOT
    paths = [
        LEAGUES_PATH,
        LEAGUE_STATE_PATH,
        root / "leagues.json",
        root / "league_state.json",
    ]
    for directory in default_reference_directories():
        if directory.is_dir():
            paths.extend(directory.glob("*.json"))
    return list(dict.fromkeys(Path(path) for path in paths))


# {
#   責務: [main: チームID移行を共通契約で実行する]
#   処理: [1: 引数を解析; 2: 参照ファイルを決めて移行を実行; 3: 結果を出力する]
#   引数: [argv: 引数列。Noneならsys.argv]
#   戻り値: [int: 終了コード]
# }
def main(argv: list[str] | None = None) -> int:
    parser = ContractArgumentParser("migrate team-ids", description="Migrate path-based team IDs to permanent IDs")
    parser.add_argument("--teams-root", type=Path, default=TEAMS_DIR)
    parser.add_argument("--no-reference-update", action="store_true")
    args = parser.parse_args(argv)

    # {
    #   責務: [operation: 移行を実行して要約を作る]
    #   処理: [1: 対象フォルダ不在を警告にする; 2: 参照ファイルを列挙し、出力先が対象と重ならないことを確かめる; 3: 移行を実行して件数を返す]
    #   引数: [progress: 処理位置と対象の記録]
    #   戻り値: [tuple: 要約・説明・警告]
    # }
    def operation(progress: CliProgress):
        warnings = (
            []
            if args.teams_root.is_dir()
            else [CliIssue("argument", str(args.teams_root), "missing-root", "対象フォルダがありません")]
        )
        references = [] if args.no_reference_update else default_reference_paths()
        directories = [] if args.no_reference_update else default_reference_directories()
        ensure_output_separate(args.output, references, folders=[args.teams_root, *directories])
        progress.output_checked = True
        replacements = migrate_team_tree(args.teams_root, references, dry_run=args.dry_run, progress=progress)
        verb = "Would migrate" if args.dry_run else "Migrated"
        return {"mapped_ids": len(replacements)}, f"{verb} {len(replacements)} team IDs", warnings

    return run_mutation("migrate team-ids", args, operation)


if __name__ == "__main__":
    raise SystemExit(main())
