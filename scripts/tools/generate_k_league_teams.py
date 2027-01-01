"""Plan and generate editable K1-K9 development league clubs."""

from __future__ import annotations

import json
import os
import random
from pathlib import Path

from scripts.core.paths import PROJECT_ROOT, TEAMS_DIR, TEMPLATE_DIR
from scripts.core.stat_scale import (
    clamp_player_stat,
    current_to_legacy_player_stat,
)
from scripts.team.team_editor_data import STAT_FIELDS, validate_payload
from scripts.team.team_template_profile import generation_field_targets, profile_label
from scripts.tools.cli_atomic_write import atomic_write_bytes, atomic_write_text
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_parser import ContractArgumentParser
from scripts.tools.cli_progress import CliProgress
from scripts.tools.cli_runner import ensure_output_separate, run_mutation
from scripts.tools.generate_original_league_teams import make_team


DEFAULT_CONFIG_PATH = TEMPLATE_DIR / "k_league_generation.json"
EDITOR_OPTIONS_PATH = TEMPLATE_DIR / "editor_options.json"
DEFAULT_TEMPLATE_PATH = PROJECT_ROOT / "league_templates" / "K1-K9.json"


def load_json(path: Path) -> object:
    return json.loads(path.read_text(encoding="utf-8-sig"))


def load_generation_config(path: Path = DEFAULT_CONFIG_PATH) -> dict:
    payload = load_json(path)
    if not isinstance(payload, dict):
        raise ValueError("Kリーグ生成設定のルートはオブジェクトである必要があります")
    return payload


def configured_names(config: dict, names_path: Path | None = None) -> list[str]:
    if names_path is not None:
        payload = load_json(names_path)
        values = payload.get("チーム名", payload.get("names", [])) if isinstance(payload, dict) else payload
        if not isinstance(values, list):
            raise ValueError("名前ファイルは配列、またはチーム名配列を持つJSONにしてください")
        return [str(value).strip() for value in values if str(value).strip()]
    regions = [str(value).strip() for value in config.get("地域名", []) if str(value).strip()]
    nicknames = [str(value).strip() for value in config.get("愛称", []) if str(value).strip()]
    return [f"{region}{nickname}" for region in regions for nickname in nicknames]


def source_team_paths(config: dict, league_number: int, teams_root: Path = TEAMS_DIR) -> list[Path]:
    folder = str(config.get("既存チーム参照", {}).get(str(league_number), "")).strip()
    if not folder:
        return []
    source = teams_root / folder
    return sorted(source.glob("*.json"), key=lambda path: path.name.casefold()) if source.is_dir() else []


# {
#   責務: [source_team_folders: 設定が参照する既存チームのフォルダを返す（次の生成でチームとして読まれる場所）]
#   処理: [1: 設定の既存チーム参照のうち空でないフォルダ名をチームの親フォルダへ結ぶ]
#   引数: [config: 生成設定; teams_root: チームの親フォルダ]
#   戻り値: [list[Path]: 参照フォルダ（存在しないものも含む）]
# }
def source_team_folders(config: dict, teams_root: Path) -> list[Path]:
    folders = config.get("既存チーム参照", {}).values()
    return [teams_root / str(folder).strip() for folder in folders if str(folder).strip()]


def build_generation_plan(
    config: dict,
    *,
    league_count: int | None = None,
    teams_per_league: int | None = None,
    teams_root: Path = TEAMS_DIR,
    names_path: Path | None = None,
) -> list[dict]:
    league_total = max(1, min(999, int(league_count or config.get("リーグ数", 9))))
    team_total = max(2, int(teams_per_league or config.get("1リーグのチーム数", 20)))
    folder_prefix = str(config.get("フォルダ接頭辞", "KadokaOriginalK"))
    league_prefix = str(config.get("リーグ名接頭辞", "K"))
    targets = [int(value) for value in config.get("基準能力値", [])]
    colors = [str(value) for value in config.get("リーグ表示色", [])]
    tendencies = [str(value) for value in config.get("チーム傾向", ["balanced"])] or ["balanced"]
    names = configured_names(config, names_path)
    used_names: set[str] = set()
    generated_name_index = 0
    plan: list[dict] = []

    for league_index in range(league_total):
        league_number = league_index + 1
        target = targets[min(league_index, len(targets) - 1)] if targets else round(2750 - league_index * 250)
        league_name = f"{league_prefix}{league_number}リーグ"
        folder_name = f"{folder_prefix}{league_number}"
        sources = source_team_paths(config, league_number, teams_root)
        for team_index in range(team_total):
            source_path = sources[team_index] if team_index < len(sources) else None
            if source_path is not None:
                team_name = source_path.stem
                used_names.add(team_name)
            else:
                while generated_name_index < len(names) and names[generated_name_index] in used_names:
                    generated_name_index += 1
                if generated_name_index >= len(names):
                    raise ValueError("設定された名前候補では生成チーム数を満たせません")
                team_name = names[generated_name_index]
                generated_name_index += 1
                used_names.add(team_name)
            plan.append({
                "league_number": league_number,
                "league_name": league_name,
                "league_color": colors[league_index % len(colors)] if colors else "#718096",
                "upper_league": f"{league_prefix}{league_number - 1}リーグ" if league_number > 1 else "",
                "folder_name": folder_name,
                "team_index": team_index,
                "team_name": team_name,
                "target": round(clamp_player_stat(target)),
                "tendency": tendencies[(league_index * team_total + team_index) % len(tendencies)],
                "source_path": source_path,
            })
    return plan


def team_mean(payload: dict) -> float:
    values = [float(player[field]) for player in payload["選手一覧"] for field in STAT_FIELDS]
    return sum(values) / max(1, len(values))


def apply_team_tendency(payload: dict, target: int, tendency: str, editor_options: dict) -> None:
    profile_id = "balanced" if tendency == "ace" else tendency
    field_targets = generation_field_targets(target, profile_id, editor_options, STAT_FIELDS)
    for player in payload["選手一覧"]:
        for field in STAT_FIELDS:
            shifted = float(player[field]) + field_targets[field] - target
            player[field] = str(round(clamp_player_stat(shifted)))
    if tendency == "ace" and len(payload["選手一覧"]) > 1:
        players = payload["選手一覧"]
        ace = next((player for player in players if player.get("ポジション") == "FW"), players[0])
        compensation = 650.0 / (len(players) - 1)
        for field in STAT_FIELDS:
            ace[field] = str(round(clamp_player_stat(float(ace[field]) + 650)))
            for player in players:
                if player is not ace:
                    player[field] = str(round(clamp_player_stat(float(player[field]) - compensation)))


def make_generated_payload(entry: dict, editor_options: dict, *, seed: int) -> dict:
    current_target = int(entry["target"])
    legacy_target = round(current_to_legacy_player_stat(current_target))
    division = "A" if current_target >= 2400 else "B"
    color_rng = random.Random(seed + int(entry["league_number"]) * 1009 + int(entry["team_index"]) * 37)
    color = "#{:02X}{:02X}{:02X}".format(
        color_rng.randint(48, 210), color_rng.randint(48, 210), color_rng.randint(48, 210)
    )
    short_name = str(entry["team_name"])[:4]
    payload = make_team(
        division,
        int(entry["league_number"]) * 100 + int(entry["team_index"]),
        (str(entry["team_name"]), short_name, legacy_target, color),
    )
    apply_team_tendency(payload, current_target, str(entry["tendency"]), editor_options)
    players = payload["選手一覧"]
    for player_index, player in enumerate(players, start=1):
        player["選手ID"] = (
            f"K{int(entry['league_number']):03d}T{int(entry['team_index']) + 1:03d}P{player_index:02d}"
        )
    info = payload["チーム情報"]
    tendency_label = "エース型" if entry["tendency"] == "ace" else profile_label(
        editor_options, str(entry["tendency"])
    )
    info["チーム紹介"] = (
        f"{entry['team_name']}は{entry['league_name']}向けに生成された{tendency_label}のクラブです。"
        f"チーム平均{current_target}を目安にしつつ、選手の役割と個性が出る能力配分を持ちます。"
    )
    tuner = payload.get("チームチューナー", {}).get("基準値ステータス", {})
    for category in tuple(tuner):
        tuner[category] = str(current_target)
    issues = validate_payload(payload)
    if issues:
        messages = "; ".join(f"{issue.path}: {issue.message}" for issue in issues)
        raise ValueError(f"{entry['team_name']}: {messages}")
    return payload


def league_template_payload(plan: list[dict]) -> dict:
    leagues = []
    for league_number in sorted({int(entry["league_number"]) for entry in plan}):
        entries = [entry for entry in plan if int(entry["league_number"]) == league_number]
        first = entries[0]
        leagues.append({
            "リーグ名": first["league_name"],
            "表示色": first["league_color"],
            "開幕日": 14,
            "最終節日": 330,
            "上位リーグ": first["upper_league"],
            "所属チーム": [
                f"json:{entry['folder_name']}/{entry['team_name']}.json" for entry in entries
            ],
        })
    return {"リーグ一覧": leagues, "トーナメント一覧": []}


# {
#   責務: [generated_destination: 生成計画の一件について書込み先のチームファイルを返す]
#   処理: [1: 出力先の親フォルダとチームのフォルダ名を結ぶ; 2: チーム名のファイル名を付ける]
#   引数: [entry: 生成計画の一件; output_root: チームの親フォルダ]
#   戻り値: [Path: 書込み先のチームファイル]
# }
def generated_destination(entry: dict, output_root: Path) -> Path:
    return output_root / str(entry["folder_name"]) / f"{entry['team_name']}.json"


# {
#   責務: [check_destinations: 書く前に生成先の既存ファイルを検査し、上書き不可なら1件も書かせない]
#   処理: [1: 上書き指定があれば何もしない; 2: 各生成先が既にあれば最初の一件で例外にする]
#   引数: [plan: 生成計画; output_root: チームの親フォルダ; overwrite: 既存ファイルを上書きするか]
#   戻り値: [None: 衝突がなければ何もしない。衝突はFileExistsError]
# }
# {
#   責務: [existing_destinations: 生成先のうち既に存在するファイルの一覧を返す]
#   処理: [1: 各生成先が存在するかを確かめる; 2: 存在するものを計画の順に集める]
#   引数: [plan: 生成計画; output_root: チームの親フォルダ]
#   戻り値: [list[Path]: 既存の生成先（計画の順）。無ければ空]
# }
def existing_destinations(plan: list[dict], output_root: Path) -> list[Path]:
    destinations = (generated_destination(entry, output_root) for entry in plan)
    return [destination for destination in destinations if destination.exists()]


# {
#   責務: [check_destinations: 書く前に生成先の既存ファイルを検査し、上書き不可なら1件も書かせない]
#   処理: [1: 上書き指定があれば何もしない; 2: 各生成先が既にあれば最初の一件で例外にする]
#   引数: [plan: 生成計画; output_root: チームの親フォルダ; overwrite: 既存ファイルを上書きするか]
#   戻り値: [None: 衝突がなければ何もしない。衝突はFileExistsError]
# }
def check_destinations(
    plan: list[dict], output_root: Path, *, overwrite: bool, progress: CliProgress | None = None
) -> None:
    if overwrite:
        return
    for entry in plan:
        destination = generated_destination(entry, output_root)
        if destination.exists():
            if progress is not None:
                progress.current = destination
            raise FileExistsError(f"既存ファイルを保護しました（--overwrite で上書き）: {destination}")


# {
#   責務: [check_unique_destinations: 計画の中で生成先が重なる時（名前の大文字小文字や ./ の違いを含む）、書く前に断る]
#   処理: [1: 各生成先を解決して比較用の鍵にする; 2: 同じ鍵が2回出たら、その生成先を記録して例外にする]
#   引数: [plan: 生成計画; output_root: チームの親フォルダ; progress: 失敗位置の記録]
#   戻り値: [None: 重ならなければ何もしない。重なればValueError]
# }
def check_unique_destinations(plan: list[dict], output_root: Path, progress: CliProgress) -> None:
    seen: dict[str, Path] = {}
    for entry in plan:
        destination = generated_destination(entry, output_root)
        key = os.path.normcase(str(destination.resolve()))
        if key in seen:
            progress.current = destination
            raise ValueError(f"生成先が重複しています: {seen[key]} と {destination}")
        seen[key] = destination


# {
#   責務: [_store: 生成内容を途中状態を残さずファイルへ書く]
#   処理: [1: バイト列はそのまま書く; 2: 文字列は既存と同じUTF-8のテキストとして書く]
#   引数: [path: 書込み先; content: 書く内容（バイト列または文字列）]
#   戻り値: [None: ファイルを置き換える。失敗はOSError]
# }
def _store(path: Path, content: bytes | str) -> None:
    if isinstance(content, bytes):
        atomic_write_bytes(path, content)
    else:
        atomic_write_text(path, content, encoding="utf-8")


# {
#   責務: [write_generation: 生成計画からチームとリーグテンプレートを書く。dry-runでは書かずに対象だけ記録する]
#   処理: [1: 生成先の衝突を書く前に検査する; 2: 全チームの内容を書く前に作って検証する; 3: dry-runでなければ書き、書き終えた対象だけを記録する; 4: 最後にリーグテンプレートを書く]
#   引数: [
#     plan: 生成計画,
#     output_root: チームの親フォルダ,
#     template_path: リーグテンプレートの出力先,
#     editor_options: 能力値の表示設定,
#     seed: 生成の乱数種,
#     overwrite: 既存の生成先を上書きするか,
#     dry_run: 書かないか,
#     progress: 書込み対象の記録
#   ]
#   戻り値: [None: 書込みまたは記録のみ。衝突・生成の失敗は例外]
# }
def write_generation(
    plan: list[dict],
    *,
    output_root: Path,
    template_path: Path,
    editor_options: dict,
    seed: int,
    overwrite: bool,
    dry_run: bool = False,
    progress: CliProgress | None = None,
) -> None:
    progress = progress or CliProgress()
    # 生成先の重複は計画の誤りなので、計画表示でも書く時でも断る。
    check_unique_destinations(plan, output_root, progress)
    if not dry_run:
        # 計画表示では衝突で失敗させず、main が警告にする。書く時だけ1件も書かずに止める。
        check_destinations(plan, output_root, overwrite=overwrite, progress=progress)
    writes: list[tuple[Path, bytes | str]] = []
    for entry in plan:
        destination = generated_destination(entry, output_root)
        source_path = entry.get("source_path")
        if isinstance(source_path, Path):
            progress.current = source_path
            writes.append((destination, source_path.read_bytes()))
        else:
            payload = make_generated_payload(entry, editor_options, seed=seed)
            writes.append((destination, json.dumps(payload, ensure_ascii=False, indent=2) + "\n"))
    template_text = json.dumps(league_template_payload(plan), ensure_ascii=False, indent=2) + "\n"

    for destination, content in [*writes, (template_path, template_text)]:
        progress.current = destination
        if dry_run:
            progress.changed.append(destination)
            continue
        destination.parent.mkdir(parents=True, exist_ok=True)
        progress.record_write(destination, lambda: _store(destination, content))


# {
#   責務: [build_parser: 開発用K1〜K9生成の引数を共通契約の形で登録する]
#   処理: [1: 生成の引数を登録; 2: 共通契約の引数を付ける（--overwriteは生成先の上書きと--outputの上書きを兼ねる）]
#   引数: []
#   戻り値: [ContractArgumentParser: 引数の解析器]
# }
def build_parser() -> ContractArgumentParser:
    parser = ContractArgumentParser(
        "generate k-league-teams",
        description="K1～K9用の開発チームとリーグテンプレートを生成します",
        dry_run_help="何も書かずに生成計画と書込み予定を表示します（--write と同時指定不可）",
        overwrite_help="生成先の同名チームファイルを上書きし、--output の既存ファイルも上書きします",
    )
    parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG_PATH)
    parser.add_argument("--names-file", type=Path, help="Ollama等で作ったチーム名JSONを使用します")
    parser.add_argument("--leagues", type=int, help="生成リーグ数（1～999）")
    parser.add_argument("--teams", type=int, help="1リーグのチーム数")
    parser.add_argument("--seed", type=int, default=20260901)
    parser.add_argument("--output-root", type=Path, default=TEAMS_DIR)
    parser.add_argument("--template-path", type=Path, default=DEFAULT_TEMPLATE_PATH)
    parser.add_argument(
        "--write", action="store_true", help="チームとリーグテンプレートを書き出します（省略時は計画だけ表示）"
    )
    return parser


# {
#   責務: [main: K1～K9の生成を共通契約で実行し、結果を出力する]
#   処理: [1: 引数を解析し--writeと--dry-runの同時指定を拒否する; 2: 書かない指定を既定の計画表示にそろえる; 3: 計画・編集用データ・書込みを実行して結果を出す]
#   引数: [argv: 引数列。Noneならsys.argv]
#   戻り値: [int: 終了コード]
# }
def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if args.write and args.dry_run:
        parser.error("--write と --dry-run は同時に指定できません")
    # 既定（--write なし）は計画だけを表示するため、dry-runとして扱う。
    args.dry_run = args.dry_run or not args.write

    # {
    #   責務: [operation: 生成計画を作り、書込みをwrite_generationへ任せて要約を返す]
    #   処理: [1: 出力先を入力、参照フォルダ、生成先とそのフォルダの順に検査しながら計画を作る; 2: 既定では計画表示の警告を付ける; 3: 編集用データを読み、書込みまたは記録を行う]
    #   引数: [progress: 処理位置と変更対象の記録]
    #   戻り値: [tuple: 要約・説明・警告]
    # }
    def operation(progress: CliProgress):
        # 引数だけで分かる対象は、入力を読む前に検査する（読込みの失敗で上書きしないため）。
        inputs = [args.config, args.names_file or args.config, EDITOR_OPTIONS_PATH, args.template_path]
        ensure_output_separate(args.output, inputs)
        progress.current = args.config
        config = load_generation_config(args.config)
        ensure_output_separate(args.output, [], folders=source_team_folders(config, TEAMS_DIR))
        progress.current = args.names_file or args.config
        plan = build_generation_plan(
            config,
            league_count=args.leagues,
            teams_per_league=args.teams,
            teams_root=TEAMS_DIR,
            names_path=args.names_file,
        )
        progress.current = EDITOR_OPTIONS_PATH
        editor_options = load_json(EDITOR_OPTIONS_PATH)
        if not isinstance(editor_options, dict):
            raise ValueError("editor_options.jsonが不正です")
        destinations = [generated_destination(entry, args.output_root) for entry in plan]
        # 結果ファイルが生成物・テンプレートと重なれば、書く前に断る（計画表示でも同じ）。
        # 生成先のフォルダ内のJSONはチームとして読まれるので、ファイルだけでなくフォルダの中も断る。
        ensure_output_separate(args.output, destinations, folders=[path.parent for path in destinations])
        progress.output_checked = True
        existing = existing_destinations(plan, args.output_root)
        write_generation(
            plan,
            output_root=args.output_root,
            template_path=args.template_path,
            editor_options=editor_options,
            seed=args.seed,
            overwrite=args.overwrite,
            dry_run=args.dry_run,
            progress=progress,
        )
        leagues = len({entry["league_name"] for entry in plan})
        warnings = [] if args.write else [
            CliIssue("argument", "--write", "plan-only", "既定は計画だけを表示します。書き出すには --write を指定")
        ]
        if not args.write and existing and not args.overwrite:
            warnings.append(CliIssue(
                "file",
                str(existing[0]),
                "destination-exists",
                f"生成先に既存ファイルが{len(existing)}件あります（最初: {existing[0]}）。--write には --overwrite が必要です",
            ))
        verb = "変更予定" if args.dry_run else "生成完了"
        return {"leagues": leagues, "teams": len(plan)}, f"{verb}: {leagues}リーグ / {len(plan)}チーム", warnings

    return run_mutation("generate k-league-teams", args, operation)


if __name__ == "__main__":
    raise SystemExit(main())
