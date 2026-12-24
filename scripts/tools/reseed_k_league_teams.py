"""Rearrange generated K-league team files from an evaluation checkpoint."""

from __future__ import annotations

import json
import os
import re
import shutil
import tempfile
from datetime import datetime
from pathlib import Path

from scripts.core.paths import DEVELOPMENT_RESEED_BACKUP_DIR, PROJECT_ROOT, TEAMS_DIR
from scripts.tools.cli_atomic_write import atomic_write_bytes, atomic_write_text
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_parser import ContractArgumentParser
from scripts.tools.cli_progress import CliProgress
from scripts.tools.cli_runner import ensure_output_separate, run_mutation


DEFAULT_TEMPLATE_PATH = PROJECT_ROOT / "league_templates" / "K1-K9.json"
DEFAULT_BACKUP_ROOT = DEVELOPMENT_RESEED_BACKUP_DIR
K_LEAGUE_PATTERN = re.compile(r"^K([1-9][0-9]{0,2})リーグ$")
JSON_TEAM_PREFIX = "json:"


def load_json_object(path: Path) -> dict:
    payload = json.loads(path.read_text(encoding="utf-8-sig"))
    if not isinstance(payload, dict):
        raise ValueError(f"JSONのルートがオブジェクトではありません: {path}")
    return payload


def league_entries(payload: dict) -> list[dict]:
    entries = payload.get("リーグ一覧", [])
    return [entry for entry in entries if isinstance(entry, dict)] if isinstance(entries, list) else []


def checkpoint_competition_template(checkpoint: dict) -> dict:
    manager_state = checkpoint.get("manager_state")
    if not isinstance(manager_state, dict):
        raise ValueError("評価チェックポイントにmanager_stateがありません")
    template = manager_state.get("competition_template")
    if not isinstance(template, dict):
        raise ValueError("評価チェックポイントにcompetition_templateがありません")
    if int(checkpoint.get("seasons_completed", 0)) < 1:
        raise ValueError("少なくとも1年度を完走した評価チェックポイントが必要です")
    return template


def k_league_memberships(payload: dict) -> dict[str, list[str]]:
    memberships: dict[str, list[str]] = {}
    for entry in league_entries(payload):
        name = str(entry.get("リーグ名", ""))
        if K_LEAGUE_PATTERN.fullmatch(name) is None:
            continue
        raw_teams = entry.get("所属チーム", [])
        if not isinstance(raw_teams, list):
            raise ValueError(f"{name}の所属チームが配列ではありません")
        memberships[name] = [str(team_id) for team_id in raw_teams]
    if not memberships:
        raise ValueError("K1～K999リーグの所属情報が見つかりません")
    return memberships


def membership_team_ids(memberships: dict[str, list[str]]) -> set[str]:
    all_ids = [team_id for team_ids in memberships.values() for team_id in team_ids]
    if len(all_ids) != len(set(all_ids)):
        raise ValueError("同じチームが複数のKリーグに所属しています")
    return set(all_ids)


def team_path_from_id(team_id: str, teams_root: Path) -> Path:
    if not team_id.startswith(JSON_TEAM_PREFIX):
        raise ValueError(f"JSONチーム以外は再配置できません: {team_id}")
    relative = Path(team_id[len(JSON_TEAM_PREFIX):])
    if relative.is_absolute() or ".." in relative.parts:
        raise ValueError(f"不正なチームパスです: {team_id}")
    return teams_root / relative


# {
#   責務: [build_reseed_plan: 評価後の所属からチームの移動計画を作る]
#   処理: [1: 評価とテンプレートのチーム集合を照合する; 2: リーグ順に移動元と移動先を決める; 3: 移動先が重なれば対象を記録して断る]
#   引数: [checkpoint: 評価結果; template: リーグテンプレート; teams_root: チームの親フォルダ; progress: 任意の失敗位置の記録]
#   戻り値: [list[dict]: 移動計画。不整合はValueError]
# }
def build_reseed_plan(
    checkpoint: dict, template: dict, *, teams_root: Path = TEAMS_DIR, progress: CliProgress | None = None
) -> list[dict]:
    evaluated = k_league_memberships(checkpoint_competition_template(checkpoint))
    configured = k_league_memberships(template)
    evaluated_ids = membership_team_ids(evaluated)
    configured_ids = membership_team_ids(configured)
    if evaluated_ids != configured_ids:
        missing = sorted(configured_ids - evaluated_ids)
        unknown = sorted(evaluated_ids - configured_ids)
        raise ValueError(
            "評価対象とリーグテンプレートのチーム集合が一致しません"
            f"（評価に不足{len(missing)}件 / 未登録{len(unknown)}件）"
        )

    plan: list[dict] = []
    destinations: set[Path] = set()
    for league_name in sorted(evaluated, key=lambda name: int(K_LEAGUE_PATTERN.fullmatch(name).group(1))):
        league_number = int(K_LEAGUE_PATTERN.fullmatch(league_name).group(1))
        for team_id in evaluated[league_name]:
            source = team_path_from_id(team_id, teams_root)
            destination = teams_root / f"KadokaOriginalK{league_number}" / source.name
            if destination in destinations:
                if progress is not None:
                    progress.current = destination
                raise ValueError(f"再配置先が重複しています: {destination}")
            destinations.add(destination)
            plan.append({
                "team_id": team_id,
                "team_name": source.stem,
                "league_name": league_name,
                "source": source,
                "destination": destination,
                "new_team_id": f"json:KadokaOriginalK{league_number}/{source.name}",
                "move_required": source != destination,
            })
    return plan


# {
#   責務: [validate_reseed_files: 書く前に移動元の存在と移動先の衝突を検査する]
#   処理: [1: 移動元を記録して存在を確かめる; 2: 移動先を記録して別ファイルが無いことを確かめる]
#   引数: [plan: 再配置計画; progress: 任意の失敗位置の記録]
#   戻り値: [None: 問題が無ければ何もしない。不在はFileNotFoundError、衝突はFileExistsError]
# }
def validate_reseed_files(plan: list[dict], progress: CliProgress | None = None) -> None:
    progress = progress or CliProgress()
    for entry in plan:
        source = entry["source"]
        destination = entry["destination"]
        progress.current = source
        if not source.is_file():
            raise FileNotFoundError(f"チームファイルが見つかりません: {source}")
        progress.current = destination
        if destination.exists() and destination != source:
            raise FileExistsError(f"再配置先に別ファイルがあります: {destination}")


def updated_template(template: dict, plan: list[dict]) -> dict:
    replacements = {entry["team_id"]: entry["new_team_id"] for entry in plan}
    desired = {}
    for entry in plan:
        desired.setdefault(entry["league_name"], []).append(entry["new_team_id"])
    result = json.loads(json.dumps(template, ensure_ascii=False))
    for league in league_entries(result):
        name = str(league.get("リーグ名", ""))
        if name in desired:
            league["所属チーム"] = desired[name]
        elif K_LEAGUE_PATTERN.fullmatch(name):
            league["所属チーム"] = [
                replacements.get(str(team_id), str(team_id))
                for team_id in league.get("所属チーム", [])
            ]
    return result


# {
#   責務: [backup_reseed_sources: 再配置する元ファイルと移動内容を復旧用に保存する]
#   処理: [1: 計画の全移動元をバックアップのteamsへコピーする; 2: 移動の一覧をmanifest.jsonへ原子的に書く]
#   引数: [plan: 再配置計画; backup_directory: バックアップのフォルダ; teams_root: チームの親フォルダ; progress: 任意の失敗位置の記録]
#   戻り値: [None: バックアップを作る。失敗はOSError]
# }
def backup_reseed_sources(
    plan: list[dict], backup_directory: Path, teams_root: Path, progress: CliProgress | None = None
) -> None:
    progress = progress or CliProgress()
    progress.current = backup_directory
    # 計画が空でも manifest.json を書けるように、先にバックアップのフォルダを作る。
    backup_directory.mkdir(parents=True, exist_ok=True)
    for entry in plan:
        source = entry["source"]
        progress.current = source
        relative = source.relative_to(teams_root)
        backup_path = backup_directory / "teams" / relative
        backup_path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, backup_path)
    manifest = {
        "created_at": datetime.now().isoformat(timespec="seconds"),
        "moves": [
            {
                "team_name": entry["team_name"],
                "from": str(entry["source"].relative_to(teams_root).as_posix()),
                "to": str(entry["destination"].relative_to(teams_root).as_posix()),
            }
            for entry in plan if entry["move_required"]
        ],
    }
    progress.current = backup_directory / "manifest.json"
    atomic_write_text(backup_directory / "manifest.json", json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")


# {
#   責務: [_copy_file: チームファイルを1件コピーする。書込み失敗を差し替えて試験できる入口]
#   処理: [1: 元のメタデータを保ってコピーする]
#   引数: [source: コピー元; destination: コピー先]
#   戻り値: [None: コピー先を作る。失敗はOSError]
# }
def _copy_file(source: Path, destination: Path) -> None:
    shutil.copy2(source, destination)


# {
#   責務: [_restore_file: バックアップから移動元を同じフォルダの一時ファイル経由で戻す。途中で失敗しても壊れたファイルを残さない]
#   処理: [1: 同じフォルダに一意な名前の一時ファイルを排他的に確保する（既存ファイルは上書きしない）;
#     2: 一時ファイルへコピーする; 3: 成功したら一時ファイルを移動元の名前へ置き換える;
#     4: 失敗したら自分が作った一時ファイルだけを消して例外を返す]
#   引数: [backup: 復旧元のバックアップ; source: 戻す先（移動元）]
#   戻り値: [None: 移動元を戻す。失敗はOSError]
# }
def _restore_file(backup: Path, source: Path) -> None:
    # 固定名だと同名の既存ファイルを壊すので、cli_atomic_writeと同じくmkstempで一意な名前を確保する。
    descriptor, name = tempfile.mkstemp(dir=source.parent, prefix=source.name + ".", suffix=".restore-tmp")
    os.close(descriptor)
    temporary = Path(name)
    try:
        _copy_file(backup, temporary)
        os.replace(temporary, source)
    except BaseException:
        # 自分が確保した一時ファイルだけを消す。消せなくても移動元は無傷のまま。
        try:
            temporary.unlink(missing_ok=True)
        except OSError:
            pass
        raise


# {
#   責務: [_remove_file: 移動元のチームファイルを削除する。削除失敗を差し替えて試験できる入口]
#   処理: [1: ファイルを1件削除する]
#   引数: [path: 削除するファイル]
#   戻り値: [None: 削除する。失敗はOSError]
# }
def _remove_file(path: Path) -> None:
    path.unlink()


# {
#   責務: [_make_parents: 足りない親フォルダを上位から作り、作ったものを記録する]
#   処理: [1: 存在しない親を下から集める; 2: 上位から順に作って記録する]
#   引数: [directory: 必要なフォルダ; created: 作ったフォルダの記録（作成順）]
#   戻り値: [None: フォルダを作る。失敗はOSError]
# }
def _make_parents(directory: Path, created: list[Path]) -> None:
    missing: list[Path] = []
    current = directory
    while not current.exists():
        missing.append(current)
        current = current.parent
    for folder in reversed(missing):
        folder.mkdir()
        created.append(folder)


# {
#   責務: [_remove_created_copies: 作ったコピー先を消して、消せなかったものを返す]
#   処理: [1: 存在するコピー先を消す; 2: 消せなかったものを記録する]
#   引数: [created_destinations: 作ったコピー先]
#   戻り値: [list: (対象のPath, 例外) の一覧]
# }
def _remove_created_copies(created_destinations: list[Path]) -> list[tuple[Path, OSError]]:
    failures: list[tuple[Path, OSError]] = []
    for destination in created_destinations:
        try:
            if destination.exists():
                destination.unlink()
        except OSError as error:
            failures.append((destination, error))
    return failures


# {
#   責務: [_restore_removed_sources: 削除された移動元をバックアップから戻し、戻せなかったものを返す]
#   処理: [1: 移動元が残っていればそのままにする; 2: 無いものはバックアップから復旧する]
#   引数: [moves: 移動する計画; backup_directory: バックアップのフォルダ; teams_root: チームの親フォルダ]
#   戻り値: [list: (対象のPath, 例外) の一覧]
# }
def _restore_removed_sources(
    moves: list[dict], backup_directory: Path, teams_root: Path
) -> list[tuple[Path, OSError]]:
    failures: list[tuple[Path, OSError]] = []
    for entry in moves:
        source = entry["source"]
        if source.exists():
            # 移動されていない対象は、そのままにする。
            continue
        backup = backup_directory / "teams" / source.relative_to(teams_root)
        try:
            if not backup.exists():
                # 移動元も退避先も無いので、戻せない対象として記録する。
                raise FileNotFoundError(f"移動元もバックアップも見つかりません: {backup}")
            source.parent.mkdir(parents=True, exist_ok=True)
            _restore_file(backup, source)
        except OSError as error:
            failures.append((source, error))
    return failures


# {
#   責務: [_restore_template: 書き換えたテンプレートを開始時の内容、または不存在へ戻す]
#   処理: [1: 開始時にあって内容が変わっていれば退避したバイト列を書き戻す（同じなら書かない）; 2: 無かったなら作られたファイルを消す]
#   引数: [template_path: テンプレート; template_existed: 開始時にあったか; template_backup: テンプレートの退避先]
#   戻り値: [list: 戻せなかった場合は (テンプレート, 例外) の一覧、成功時は空]
# }
def _restore_template(
    template_path: Path, template_existed: bool, template_backup: Path
) -> list[tuple[Path, OSError]]:
    try:
        if template_existed:
            original = template_backup.read_bytes()
            # 置換の前に失敗した時は元のままなので、同じ原因で失敗し得る書込みをしない。
            if not template_path.is_file() or template_path.read_bytes() != original:
                atomic_write_bytes(template_path, original)
        elif template_path.exists():
            template_path.unlink()
    except OSError as error:
        return [(template_path, error)]
    return []


# {
#   責務: [_rollback_reseed: 再配置の途中結果を開始時の状態へ戻し、戻せなかった対象を返す]
#   処理: [1: 作ったコピー先を消す; 2: 消えた移動元を戻す; 3: テンプレートを戻す（書き換え済みの時だけ）; 4: 作ったフォルダのうち空のものを消す]
#   引数: [
#     moves: 移動計画,
#     created_destinations: 作ったコピー先,
#     created_dirs: 作ったフォルダ,
#     template_path: テンプレート,
#     template_existed: 開始時にあったか,
#     template_backup: テンプレートの退避先,
#     template_changed: テンプレートを書き換えたか,
#     backup_directory: バックアップのフォルダ,
#     teams_root: チームの親フォルダ
#   ]
#   戻り値: [list: (対象のPath, 例外) の一覧。空なら元に戻し切った]
# }
def _rollback_reseed(
    moves: list[dict],
    created_destinations: list[Path],
    created_dirs: list[Path],
    *,
    template_path: Path,
    template_existed: bool,
    template_backup: Path,
    template_changed: bool,
    backup_directory: Path,
    teams_root: Path,
) -> list[tuple[Path, OSError]]:
    failures = _remove_created_copies(created_destinations)
    failures += _restore_removed_sources(moves, backup_directory, teams_root)
    if template_changed:
        failures += _restore_template(template_path, template_existed, template_backup)
    for folder in reversed(created_dirs):
        try:
            folder.rmdir()
        except OSError:
            # 空でないフォルダは残す（中身は失敗の報告で示す）。
            pass
    return failures


# {
#   責務: [_backup_recorded: バックアップの場所を作る前に記録し、フォルダを作る前の失敗では記録を消す]
#   処理: [1: 場所を結果の詳細へ記録する; 2: バックアップを作る; 3: 失敗時、フォルダが無ければ記録を消して再送出する]
#   引数: [plan: 再配置計画; backup_directory: バックアップのフォルダ; teams_root: チームの親フォルダ; progress: 結果の記録]
#   戻り値: [None: バックアップを作る。失敗はOSError]
# }
def _backup_recorded(plan: list[dict], backup_directory: Path, teams_root: Path, progress: CliProgress) -> None:
    # バックアップの途中で失敗しても場所を結果に残せるよう、作る前に記録する。
    progress.details["backup"] = str(backup_directory)
    try:
        backup_reseed_sources(plan, backup_directory, teams_root, progress)
    except BaseException:
        if not backup_directory.exists():
            # フォルダを作る前に失敗したので、存在しない場所を結果に出さない。
            progress.details.pop("backup", None)
        raise


# {
#   責務: [apply_reseed_plan: 評価所属に合わせてチームを再配置しテンプレートを更新する。dry-runでは書かずに対象だけ記録する]
#   処理: [1: 移動元と移動先を検査する; 2: dry-runは予定を記録して戻る;
#     3: バックアップを作る（場所は先に記録する）; 4: コピー・テンプレート・移動元削除を順に行って記録する;
#     5: 失敗時は元へ戻し、戻し切った時だけ記録を空にする]
#   引数: [
#     plan: 再配置計画,
#     template: リーグテンプレート,
#     template_path: テンプレートの書込み先,
#     teams_root: チームの親フォルダ,
#     backup_root: バックアップの親フォルダ,
#     dry_run: 書かないか,
#     progress: 書込み対象とバックアップの記録
#   ]
#   戻り値: [Path | None: 作ったバックアップのフォルダ。dry-runではNone]
# }
def apply_reseed_plan(
    plan: list[dict],
    template: dict,
    *,
    template_path: Path,
    teams_root: Path = TEAMS_DIR,
    backup_root: Path = DEFAULT_BACKUP_ROOT,
    dry_run: bool = False,
    progress: CliProgress | None = None,
) -> Path | None:
    progress = progress or CliProgress()
    validate_reseed_files(plan, progress)
    moves = [entry for entry in plan if entry["move_required"]]
    if dry_run:
        # 本実行と同じ順（コピー先、テンプレート、移動元）で予定を記録する。
        progress.changed.extend(entry["destination"] for entry in moves)
        progress.changed.append(template_path)
        progress.changed.extend(entry["source"] for entry in moves)
        return None

    stamp = datetime.now().strftime("%Y%m%d_%H%M%S_%f")
    backup_directory = backup_root / f"k_reseed_{stamp}"
    _backup_recorded(plan, backup_directory, teams_root, progress)
    template_backup = backup_directory / "league_template.json"
    template_existed = template_path.exists()
    if template_existed:
        progress.current = template_path
        shutil.copy2(template_path, template_backup)

    created_destinations: list[Path] = []
    created_dirs: list[Path] = []
    template_changed = False
    try:
        for entry in moves:
            destination = entry["destination"]
            progress.current = destination
            _make_parents(destination.parent, created_dirs)
            created_destinations.append(destination)
            _copy_file(entry["source"], destination)
            progress.changed.append(destination)
        progress.current = template_path
        # 書込みの途中で中断されても戻せるように、書く前に印を付ける（変更前の復元は無害）。
        template_changed = True
        atomic_write_text(
            template_path, json.dumps(updated_template(template, plan), ensure_ascii=False, indent=2) + "\n"
        )
        progress.changed.append(template_path)
        for entry in moves:
            progress.current = entry["source"]
            _remove_file(entry["source"])
            progress.changed.append(entry["source"])
    except BaseException as error:
        failures = _rollback_reseed(
            moves,
            created_destinations,
            created_dirs,
            template_path=template_path,
            template_existed=template_existed,
            template_backup=template_backup,
            template_changed=template_changed,
            backup_directory=backup_directory,
            teams_root=teams_root,
        )
        if not failures:
            # 元へ戻し切ったので、変更した対象は残っていない。
            progress.changed = []
            raise
        # 復旧に失敗した対象は、存在の有無によらず残った変更として記録する。
        candidates = [
            *[path for path, _ in failures],
            *[destination for destination in created_destinations if destination.exists()],
            *[entry["source"] for entry in moves if not entry["source"].exists()],
        ]
        progress.changed = list(dict.fromkeys(candidates))
        progress.current = failures[0][0]
        remaining = len(progress.changed)
        raise OSError(
            f"元に戻せない対象が{remaining}件あります。バックアップ: {backup_directory}。"
            f"原因: {error}。復旧時の失敗: {failures[0][1]}"
        ) from error
    return backup_directory


# {
#   責務: [build_parser: 再配置の引数を共通契約の形で登録する]
#   処理: [1: 評価チェックポイントと再配置の引数を登録する; 2: 共通契約の引数を付ける]
#   引数: []
#   戻り値: [ContractArgumentParser: 引数の解析器]
# }
def build_parser() -> ContractArgumentParser:
    parser = ContractArgumentParser(
        "reseed k-league-teams",
        description="実試合評価後の所属に合わせてKリーグチームを再配置します",
        dry_run_help="何も書かずに移動計画と書込み予定を表示します（--apply と同時指定不可）",
    )
    parser.add_argument("checkpoint", type=Path, help="user_data/logs/development_evaluation内のcheckpoint.json")
    parser.add_argument("--template", type=Path, default=DEFAULT_TEMPLATE_PATH)
    parser.add_argument("--teams-root", type=Path, default=TEAMS_DIR)
    parser.add_argument("--backup-root", type=Path, default=DEFAULT_BACKUP_ROOT)
    parser.add_argument("--apply", action="store_true", help="移動とテンプレート更新を実行します（省略時は移動計画だけ表示）")
    return parser


# {
#   責務: [main: 再配置を共通契約で実行し、結果を出力する]
#   処理: [1: 引数を解析し--applyと--dry-runの同時指定を拒否する; 2: 適用しない指定を既定の計画表示にそろえる; 3: 計画と適用を実行して結果を出す]
#   引数: [argv: 引数列。Noneならsys.argv]
#   戻り値: [int: 終了コード]
# }
def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if args.apply and args.dry_run:
        parser.error("--apply と --dry-run は同時に指定できません")
    # 既定（--apply なし）は移動計画だけを表示するため、dry-runとして扱う。
    args.dry_run = args.dry_run or not args.apply

    # {
    #   責務: [operation: 評価所属の読込み・計画・適用を行い要約を返す]
    #   処理: [1: 出力先を入力と退避先について検査してから読む; 2: 再配置計画を作り、移動元・移動先のフォルダを検査する; 3: 適用またはdry-runの記録を行う; 4: 要約と既定時の警告を作る]
    #   引数: [progress: 処理位置・変更対象・バックアップの記録]
    #   戻り値: [tuple: 要約・説明・警告]
    # }
    def operation(progress: CliProgress):
        # 引数だけで分かる対象は、入力を読む前に検査する（読込みの失敗で上書きしないため）。
        ensure_output_separate(args.output, [args.checkpoint, args.template], folders=[args.backup_root])
        progress.current = args.checkpoint
        checkpoint = load_json_object(args.checkpoint)
        progress.current = args.template
        template = load_json_object(args.template)
        plan = build_reseed_plan(checkpoint, template, teams_root=args.teams_root, progress=progress)
        moves = [entry for entry in plan if entry["move_required"]]
        # 移動元・移動先のフォルダの中はチームとして読まれるので、書く前に断る（dry-runでも同じ）。
        folders = [entry[key].parent for entry in plan for key in ("source", "destination")]
        ensure_output_separate(args.output, [], folders=folders)
        progress.output_checked = True
        apply_reseed_plan(
            plan,
            template,
            template_path=args.template,
            teams_root=args.teams_root,
            backup_root=args.backup_root,
            dry_run=args.dry_run,
            progress=progress,
        )
        warnings = [] if args.apply else [
            CliIssue("argument", "--apply", "plan-only", "既定は移動計画だけを表示します。適用するには --apply を指定してください")
        ]
        verb = "変更予定" if args.dry_run else "再配置完了"
        summary = {"teams": len(plan), "moves": len(moves), "backup": progress.details.get("backup")}
        return summary, f"{verb}: フォルダ移動 {len(moves)}チーム（全{len(plan)}チーム）", warnings

    return run_mutation("reseed k-league-teams", args, operation)


if __name__ == "__main__":
    raise SystemExit(main())
