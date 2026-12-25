"""チームの能力値をshellから見る・自動調整するCLI（GUIのチューナーと同じ処理）。

`show` は読むだけ。`adjust` は既定で計画だけを表示し、`--write` を付けた時だけチームファイルを置き換える。
"""

from __future__ import annotations

import json
import random
from copy import deepcopy
from pathlib import Path

from scripts.team.team_adjust_service import (
    AdjustRequest,
    adjust_team_payload,
    category_summaries,
    tuner_categories,
)
from scripts.team.team_editor_config import load_tuner_options
from scripts.team.team_editor_data import normalize_editor_payload, validate_payload
from scripts.core.stat_scale import PLAYER_STAT_MAX, PLAYER_STAT_MIN
from scripts.tools.cli_atomic_write import atomic_write_bytes
from scripts.tools.cli_exit_code import ExitCode
from scripts.tools.cli_failure import CliFailure
from scripts.tools.cli_parser import ContractArgumentParser
from scripts.tools.cli_progress import CliProgress
from scripts.tools.cli_runner import ensure_output_separate, run_mutation


COMMAND_NAME = "team-adjust"
ACTIONS = ("show", "adjust")


# {
#   責務: [_read_team: チームファイルを読み、画面と同じ正規化・検証を行う]
#   処理: [1: バイト列を読み改行の形式を覚える; 2: UTF-8（BOM可）として解釈しJSONにする; 3: 最上位がオブジェクトか確かめ正規化する; 4: 検証結果を返す]
#   引数: [path: チームファイル]
#   戻り値: [tuple[dict, str, list]: 正規化済みデータ・改行の形式・検証の問題]
#   エラー: [OSError: 読めない（終了コード3）; UnicodeError・JSONDecodeError: 文字コード・JSONの誤り（終了コード1）; ValueError: 最上位がオブジェクトでない（終了コード1）]
# }
def _read_team(path: Path) -> tuple[dict, str, list]:
    raw_bytes = path.read_bytes()
    line_ending = "\r\n" if b"\r\n" in raw_bytes else "\n"
    raw = json.loads(raw_bytes.decode("utf-8-sig"))
    if not isinstance(raw, dict):
        raise ValueError("チームファイルの最上位がオブジェクトではありません")
    payload = normalize_editor_payload(raw)
    return payload, line_ending, validate_payload(payload)


# {
#   責務: [_save_team: 調整後のチームを元の場所へ、改行の形式を保って置き換える]
#   処理: [1: JSON本文を作り改行をline_endingに揃える; 2: 同じフォルダの一時ファイル経由で置き換える]
#   引数: [path: 保存先（元のファイル）; payload: 保存する検証済みデータ; line_ending: 元の改行の形式]
#   戻り値: [None: ファイルを置き換える。失敗はOSError]
# }
def _save_team(path: Path, payload: dict, line_ending: str) -> None:
    text = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
    atomic_write_bytes(path, text.replace("\n", line_ending).encode("utf-8"))


# {
#   責務: [_category_rows: カテゴリ別の要約を表示とJSONの共通の並びにする]
#   処理: [1: 既定設定のカテゴリ順に並べる; 2: 平均を小数2桁にしてIDとランクを添える]
#   引数: [summaries: カテゴリIDから（平均, ランク）; options: チューナーの既定設定]
#   戻り値: [list[dict]: カテゴリごとの行]
# }
def _category_rows(summaries: dict, options: dict) -> list[dict]:
    rows = []
    for category in tuner_categories(options):
        category_id = str(category.get("id"))
        if category_id not in summaries:
            continue
        average, rank = summaries[category_id]
        rows.append(
            {"id": category_id, "label": str(category.get("label", category_id)), "average": round(average, 2), "rank": rank}
        )
    return rows


# {
#   責務: [_show: チームの能力値の要約と検証結果を読むだけで作る]
#   処理: [1: 読んで検証する; 2: カテゴリ別の要約を作る; 3: 検証の問題があれば失敗として理由を残す]
#   引数: [path: チームファイル; output: --outputの値; progress: 処理位置と補足の記録; options: チューナーの既定設定]
#   戻り値: [tuple: 要約・説明・警告]
#   エラー: [CliFailure: 検証の問題がある時は終了コード1（invalid-data）]
# }
def _show(path: Path, output, progress: CliProgress, options: dict) -> tuple[dict, str, list]:
    ensure_output_separate(output, [path])
    progress.output_checked = True
    progress.current = path
    payload, _line_ending, issues = _read_team(path)
    rows = _category_rows(category_summaries(payload, options), options)
    progress.details = {"categories": rows, "validation_issues": [str(issue) for issue in issues]}
    if issues:
        raise CliFailure("invalid-data", ExitCode.VALIDATION, f"検証に{len(issues)}件の問題があります")
    return dict(progress.details), f"{len(rows)}カテゴリの能力値を表示しました", []


# {
#   責務: [_adjust: 既存チームへチューナーと同じ自動調整を計画または保存として行う]
#   処理: [1: 読んで出力先の重なりを確かめる; 2: 調整サービスを呼ぶ; 3: 調整後が検証に通らない時は保存しない; 4: 変わった時だけ計画に入れるか保存する]
#   引数: [path: チームファイル; request: 調整条件; options: チューナーの既定設定;
#     seed: 乱数の種（計画と保存で同じ値を使う）; write: 保存するか; output: --outputの値; progress: 処理位置と変更対象の記録]
#   戻り値: [tuple: 要約・説明・警告。要約の seed に使った種を入れる]
#   エラー: [CliFailure: 選手の位置が範囲外は終了コード2（invalid-usage）、検証に通らない結果は終了コード1（invalid-data）で保存しない]
# }
def _adjust(path: Path, request: AdjustRequest, options: dict, seed: int, write: bool, output, progress: CliProgress):
    ensure_output_separate(output, [path])
    progress.output_checked = True
    progress.current = path
    payload, line_ending, _issues = _read_team(path)
    if request.scope == "player" and not (
        request.player_index is not None and 0 <= request.player_index < len(payload.get("選手一覧", []))
    ):
        raise CliFailure("invalid-usage", ExitCode.USAGE, f"--playerの位置が範囲外です: {request.player_index}")
    baseline = deepcopy(payload)
    outcome = adjust_team_payload(payload, request, options=options, rng=random.Random(seed))
    remaining = validate_payload(payload)
    if remaining:
        raise CliFailure(
            "invalid-data", ExitCode.VALIDATION, f"調整後の結果が検証に通らないため保存しません（{len(remaining)}件）"
        )
    summary = {
        "seed": seed,
        "scope": request.scope,
        "player_index": request.player_index,
        "changes": outcome.changes,
        "changed_players": outcome.changed_players,
        "targets": outcome.targets,
        "include_hidden": outcome.include_hidden,
        "before": _category_rows(outcome.before, options),
        "after": _category_rows(outcome.after, options),
    }
    if payload != baseline:
        if write:
            progress.record_write(path, lambda: _save_team(path, payload, line_ending))
        else:
            progress.changed.append(path)
    message = f"能力値の自動調整: {outcome.changed_players}人・{outcome.changes}項目（乱数の種 {seed}）。"
    if write:
        return summary, message + "保存しました", []
    return (
        summary,
        message
        + f"計画を表示しました（ファイルは変更していません）。同じ結果を保存するには --seed {seed} --write を付けてください",
        [],
    )


# {
#   責務: [_build_request: 引数の条件を調整サービスの依頼へ変える（範囲外は使い方の誤り）]
#   処理: [1: 基準値を整数の範囲で確かめる; 2: 裏パラメータの指定を反映する; 3: 依頼を作る]
#   引数: [args: 解析済み引数; parser: 使い方の誤りを報告する解析器]
#   戻り値: [AdjustRequest: 調整の依頼]
# }
def _build_request(args, parser: ContractArgumentParser) -> AdjustRequest:
    targets: dict[str, int] = {}
    for item in args.target or []:
        category_id, _sep, text = item.partition("=")
        try:
            value = int(text)
        except ValueError:
            parser.error(f"--targetの値は整数で指定してください: {item}")
        if not PLAYER_STAT_MIN <= value <= PLAYER_STAT_MAX:
            parser.error(f"--targetの値が範囲外です（{PLAYER_STAT_MIN:g}〜{PLAYER_STAT_MAX:g}）: {item}")
        targets[category_id] = value
    include_hidden = None
    if args.hidden is not None:
        include_hidden = args.hidden
    return AdjustRequest(
        scope=args.scope,
        player_index=args.player,
        targets=targets or None,
        include_hidden=include_hidden,
    )


# {
#   責務: [_check_arguments: 動作ごとに指定できない組合せを使い方の誤りとして弾く]
#   処理: [1: showに調整用の指定があれば誤り; 2: adjustでplayerの時は--playerが必要; 3: --writeと--dryrunの同時指定は誤り; 4: --targetのカテゴリIDが存在するか確かめる]
#   引数: [args: 解析済み引数; parser: 使い方の誤りを報告する解析器; options: チューナーの既定設定]
#   戻り値: [None: 問題がなければ何もしない。誤りはparser.errorで終了コード2]
# }
def _check_arguments(args, parser: ContractArgumentParser, options: dict) -> None:
    adjust_only = (
        args.write
        or args.target
        or args.scope != "team"
        or args.player is not None
        or args.hidden is not None
        or args.seed is not None
    )
    if args.action == "show" and adjust_only:
        parser.error("showでは調整の指定（--write・--target・--scope・--player・--hidden・--seed）は使えません")
    if args.action == "adjust" and args.scope == "player" and args.player is None:
        parser.error("--scope playerのときは--playerで選手の位置（0始まり）を指定してください")
    if args.seed is not None and args.seed < 0:
        parser.error("--seedは0以上の整数で指定してください")
    if args.action == "adjust" and args.write and args.dry_run:
        parser.error("--writeと--dry-runは同時に指定できません")
    known = {str(category.get("id")) for category in tuner_categories(options)}
    for item in args.target or []:
        category_id = item.partition("=")[0]
        if category_id not in known:
            parser.error(f"--targetのカテゴリIDが不明です: {category_id}")


# {
#   責務: [build_parser: showとadjustの共通の引数を持つ解析器を作る]
#   処理: [1: 動作とファイルを位置引数にする; 2: 調整用のオプションを追加する; 3: 共通引数を含めて返す]
#   引数: []
#   戻り値: [ContractArgumentParser: 解析器]
# }
def build_parser() -> ContractArgumentParser:
    parser = ContractArgumentParser(
        COMMAND_NAME,
        prog="python -m scripts.tools.team_adjust",
        description="チームの能力値を見る（show）、GUIと同じ条件で自動調整する（adjust）。",
        dry_run_help="adjustで計画だけ表示（既定と同じ。--writeと同時指定は不可）",
    )
    parser.add_argument("action", choices=ACTIONS, help="show=能力値の要約, adjust=自動調整")
    parser.add_argument("file", type=Path, help="チームファイル（JSON）。相対パスは実行したフォルダ基準")
    parser.add_argument("--write", action="store_true", help="adjustで元のチームファイルを置き換える（既定は計画だけ）")
    parser.add_argument("--scope", choices=("team", "player"), default="team", help="調整の範囲（既定はチーム全体）")
    parser.add_argument("--player", type=int, default=None, help="scope playerの時の選手の位置（0始まり）")
    parser.add_argument(
        "--target", action="append", default=[], metavar="ID=VALUE", help="基準値の上書き（複数指定可。設定へ保存する）"
    )
    hidden = parser.add_mutually_exclusive_group()
    hidden.add_argument("--hidden", dest="hidden", action="store_true", default=None, help="裏パラメータを調整に含める")
    hidden.add_argument("--no-hidden", dest="hidden", action="store_false", help="裏パラメータを調整に含めない")
    parser.add_argument(
        "--seed",
        type=int,
        default=None,
        help="乱数の種（0以上の整数。同じ種で同じ結果）。省略時はCLIが決め、結果の seed と説明文に出す",
    )
    return parser


# {
#   責務: [main: チームの能力値のshow・adjustを共通契約で実行する]
#   処理: [1: 引数を解析し組合せを確かめる; 2: 動作に応じた処理を共通の書込み処理へ渡す; 3: 結果を表示し終了コードを返す]
#   引数: [argv: 引数列。Noneならsys.argv]
#   戻り値: [int: 終了コード]
#   補足: [--seedを省略した時は、CLIが非負の整数の種を1つ決めて計画と保存に使い、結果と説明文に出す]
# }
def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    options = load_tuner_options()
    _check_arguments(args, parser, options)
    if args.action == "show":
        return run_mutation(f"{COMMAND_NAME} show", args, lambda progress: _show(args.file, args.output, progress, options))
    request = _build_request(args, parser)
    # 種を省略した時も、計画で表示した種を指定すれば同じ結果を保存できるよう、CLIが種を決める。
    seed = args.seed if args.seed is not None else random.SystemRandom().randrange(0, 2**31)
    # 既定は計画だけ。--writeの時だけ書く（共通処理の「dry-run」はここで決める）。
    args.dry_run = not args.write
    return run_mutation(
        f"{COMMAND_NAME} adjust",
        args,
        lambda progress: _adjust(args.file, request, options, seed, args.write, args.output, progress),
    )


if __name__ == "__main__":
    raise SystemExit(main())
