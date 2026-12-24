"""Migrate editable team ability values while preserving normalized strength."""

from __future__ import annotations

import json
import os
from pathlib import Path

# team_data経由で読むpygameの起動文がJSONの標準出力を壊さないよう、importより前に抑止する。
os.environ.setdefault("PYGAME_HIDE_SUPPORT_PROMPT", "1")

from scripts.core.paths import PROJECT_ROOT
from scripts.core.stat_scale import (
    PLAYER_STAT_MAX,
    PLAYER_STAT_MIN,
    current_scale_metadata,
    payload_stat_bounds,
    remap_player_stat,
)
from scripts.team.team_data import PLAYER_STAT_CANONICAL_KEYS
from scripts.team.team_editor_data import STAT_FIELDS
from scripts.tools.cli_atomic_write import atomic_write_text
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_parser import ContractArgumentParser
from scripts.tools.cli_progress import CliProgress
from scripts.tools.cli_runner import ensure_output_separate, run_mutation


MANAGER_STAT_FIELDS = ("戦術変更への積極性", "選手交代への積極性", "インテリジェンス")


def _mapped_text(value: object, source_min: float, source_max: float) -> str:
    return str(round(remap_player_stat(value, source_min, source_max)))


def migrate_payload(payload: dict) -> tuple[dict, bool]:
    source_min, source_max = payload_stat_bounds(payload)
    already_current = source_min == PLAYER_STAT_MIN and source_max == PLAYER_STAT_MAX
    changed = not already_current

    if not already_current:
        for player in payload.get("選手一覧", []):
            if not isinstance(player, dict):
                continue
            for field in (*STAT_FIELDS, *PLAYER_STAT_CANONICAL_KEYS):
                if field in player:
                    player[field] = _mapped_text(player[field], source_min, source_max)

        team_info = payload.get("チーム情報", {})
        if isinstance(team_info, dict):
            for field in MANAGER_STAT_FIELDS:
                if field in team_info:
                    team_info[field] = _mapped_text(team_info[field], source_min, source_max)

        tuner = payload.get("チームチューナー", {})
        targets = tuner.get("基準値ステータス", {}) if isinstance(tuner, dict) else {}
        if isinstance(targets, dict):
            for field, value in tuple(targets.items()):
                targets[field] = _mapped_text(value, source_min, source_max)

    metadata = current_scale_metadata()
    if payload.get("能力値スケール") != metadata:
        payload["能力値スケール"] = metadata
        changed = True
    return payload, changed


# {
#   責務: [migrate_directory: フォルダ内のチームJSONの能力値スケールを変換する]
#   処理: [1: 名前順に読み込む; 2: オブジェクト以外を読み飛ばす; 3: 変換が必要なら記録し、dry-runでなければ原子的に書く]
#   引数: [root: 対象フォルダ; dry_run: 書かずに計画だけ作る; progress: 任意の処理位置と対象の記録]
#   戻り値: [tuple: 調べた件数と変更件数。不正なJSONはValueError]
# }
def migrate_directory(root: Path, *, dry_run: bool = False, progress: CliProgress | None = None) -> tuple[int, int]:
    progress = progress or CliProgress()
    examined = 0
    changed_count = 0
    for path in sorted(root.rglob("*.json"), key=lambda item: item.as_posix().casefold()):
        examined += 1
        progress.current = path
        payload = json.loads(path.read_text(encoding="utf-8-sig"))
        if not isinstance(payload, dict):
            progress.skipped.append(path)
            continue
        payload, changed = migrate_payload(payload)
        if not changed:
            continue
        changed_count += 1
        if dry_run:
            progress.changed.append(path)
            continue
        text = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
        progress.record_write(path, lambda: atomic_write_text(path, text, encoding="utf-8"))
    return examined, changed_count


# {
#   責務: [build_parser: 能力値スケール移行の引数を定義する]
#   処理: [1: 共通引数を持つ解析器を作る; 2: 対象フォルダの引数を加える]
#   引数: []
#   戻り値: [ContractArgumentParser: 解析器]
# }
def build_parser() -> ContractArgumentParser:
    parser = ContractArgumentParser(
        "migrate stat-scale", description="チームJSONの能力値スケールを現在設定へ変換します"
    )
    parser.add_argument("--root", type=Path, default=PROJECT_ROOT / "teams", help="変換対象フォルダ")
    return parser


# {
#   責務: [main: 能力値スケール移行を共通契約で実行する]
#   処理: [1: 引数を解析; 2: 対象フォルダ不在を警告にして移行を実行; 3: 結果を出力する]
#   引数: [argv: 引数列。Noneならsys.argv]
#   戻り値: [int: 終了コード]
# }
def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)

    # {
    #   責務: [operation: 移行を実行して要約を作る]
    #   処理: [1: 対象フォルダを解決し、出力先がその中に無いことを確かめる; 2: 移行を実行; 3: 件数と警告を返す]
    #   引数: [progress: 処理位置と対象の記録]
    #   戻り値: [tuple: 要約・説明・警告]
    # }
    def operation(progress: CliProgress):
        root = args.root.resolve()
        ensure_output_separate(args.output, [], folders=[root])
        progress.output_checked = True
        warnings = (
            [] if root.is_dir() else [CliIssue("argument", str(root), "missing-root", "対象フォルダがありません")]
        )
        examined, changed = migrate_directory(root, dry_run=args.dry_run, progress=progress)
        mode = "確認" if args.dry_run else "変換"
        return {"examined": examined}, f"{mode}完了: {examined}ファイル中 {changed}ファイル", warnings

    return run_mutation("migrate stat-scale", args, operation)


if __name__ == "__main__":
    raise SystemExit(main())
