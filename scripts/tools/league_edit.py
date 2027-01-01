"""リーグ定義（テンプレート）を、画面と同じ編集規則で変える開発者CLI。既定は計画だけ表示し、--write の時だけ保存する。"""

from __future__ import annotations

import hashlib
import json
import re
import sys
import uuid
from collections import Counter
from collections.abc import Callable, Sequence
from copy import deepcopy
from pathlib import Path

from scripts.core.paths import LEAGUE_TEMPLATE_DIR, PROJECT_ROOT
from scripts.league import league_definition_editor as editor
from scripts.league import league_rules
from scripts.league.league_definition_editor import LeagueEditError
from scripts.league.league_definition_problem import DefinitionProblem
from scripts.league.league_definition_service import TEMPLATE_ID_PATTERN, check_payload
from scripts.league.league_rules import TEMPLATE_NAME_MAX_LENGTH
from scripts.league.league_templates import (
    DEFAULT_TEMPLATE_ID,
    list_league_templates,
    save_template_payload,
    template_display_name,
)
from scripts.tools.cli_exit_code import ExitCode
from scripts.tools.cli_failure import CliFailure
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_parser import ContractArgumentParser
from scripts.tools.cli_progress import CliProgress
from scripts.tools.cli_render import configure_console_streams, emit
from scripts.tools.cli_result import CliResult
from scripts.tools.cli_runner import run_mutation
from scripts.tools.league_definitions import load_team_ids

COMMAND_NAME = "league_edit"
# 操作ごとに必要な値の数。値はリーグ名・大会名・チームID・テンプレート名などの順。
ARITY = {
    "league-add": 1,
    "league-rename": 2,
    "league-delete": 1,
    "tournament-add": 1,
    "tournament-rename": 2,
    "tournament-delete": 1,
    "tournament-configure": 1,
    "team-add": 1,
    "team-remove": 1,
    "template-duplicate": 1,
    "template-rename": 1,
}
TEAM_ACTIONS = ("team-add", "team-remove")
CONFIGURE_OPTIONS = ("source_league", "source_leagues", "participation", "rank_limit", "preferred_day")
# 保存の対象になるキー。ゲームの保存（save_template_payload）が書くものと同じ。
KEPT_TOP_LEVEL_KEYS = frozenset({"テンプレート名", "リーグ一覧", "トーナメント一覧"})
# 16進のSHA-256（64文字。大文字・小文字のどちらも可）。
SHA256_PATTERN = re.compile(r"[0-9a-fA-F]{64}")
# 既定のリーグ定義ファイル。league_manager.LEAGUES_PATH と同じ場所を指す。
DEFAULT_LEAGUES_PATH = PROJECT_ROOT / "leagues.json"


# {
#   責務: [_Template: 編集の対象テンプレートを、読んだ時点の内容として持つ]
#   フィールド: [template_id: テンプレートID; path: 保存先のファイル; raw: 読んだバイト列; sha256: rawのSHA-256（16進小文字）;
#     payload: JSONとして読んだ内容; leagues: リーグ一覧（元の内容）; tournaments: トーナメント一覧（元の内容）;
#     name: テンプレート名（キーが無い時はゲームと同じ template_display_name の名前。キーがあれば値のまま）]
# }
class _Template:
    def __init__(self, template_id: str, path: Path, raw: bytes, payload: dict) -> None:
        self.template_id = template_id
        self.path = path
        self.raw = raw
        self.sha256 = hashlib.sha256(raw).hexdigest()
        self.payload = payload
        self.leagues: list = payload.get("リーグ一覧", [])
        self.tournaments: list = payload.get("トーナメント一覧", [])
        # キーが無い標準・個別テンプレートも、ゲームが表示する名前を使う（空の名前で保存して検査に落ちないため）。
        self.name = template_display_name(template_id, payload)


# {
#   責務: [build_parser: 編集CLIの引数を作る]
#   処理: [1: 共通の引数（--json）だけを持つ解析器を作る（書込み系の共通引数は持たない）; 2: 操作・値・テンプレート・保存・各項目の引数を足す]
#   引数: []
#   戻り値: [ContractArgumentParser: 引数の解析器]
# }
def build_parser() -> ContractArgumentParser:
    parser = ContractArgumentParser(
        COMMAND_NAME,
        prog="python -m scripts.tools.league_edit",
        description="リーグ定義（テンプレート）を画面と同じ規則で編集します。既定は計画の表示だけで、--write を付けた時だけ保存します。",
        write_options=False,
    )
    parser.add_argument("action", choices=tuple(ARITY), help="編集する操作")
    parser.add_argument("values", nargs="*", metavar="値", help="操作ごとの名前やチームID（操作の表を参照）")
    parser.add_argument(
        "--template",
        default=DEFAULT_TEMPLATE_ID,
        help="対象のテンプレートID（既定は標準テンプレート）。template-duplicateでは複製元",
    )
    parser.add_argument("--league", help="team-add・team-removeの配置先（対象）リーグ名")
    parser.add_argument("--source-league", dest="source_league", help="tournament-configure: 参加元リーグを1つにする")
    parser.add_argument("--source-leagues", dest="source_leagues", nargs="+", help="tournament-configure: 参加元リーグの一覧")
    parser.add_argument("--participation", help="tournament-configure: 参加方式（リーグ全体・前年順位）")
    parser.add_argument("--rank-limit", dest="rank_limit", type=int, help="tournament-configure: 前年順位上限")
    parser.add_argument("--preferred-day", dest="preferred_day", type=int, help="tournament-configure: 開始希望日")
    parser.add_argument("--write", action="store_true", help="変更を保存する（既定は計画だけ表示）")
    parser.add_argument(
        "--expect-sha256", dest="expect_sha256", help="読んだ内容のSHA-256。違えば保存も計画もしない（終了コード3）"
    )
    parser.add_argument("--debug", action="store_true", help="失敗時にstack traceを標準エラーへ表示")
    return parser


# {
#   責務: [_usage_issue: 操作・値・オプションの組合せと形式を確かめる（ファイルは読まない）]
#   処理: [1: 操作ごとの値の数を確かめる; 2: テンプレートIDの形を確かめる; 3: チーム操作の--league、大会設定の項目の有無を確かめる;
#     4: --expect-sha256の形式を確かめる]
#   引数: [args: 解析済みの引数]
#   戻り値: [CliIssue | None: 誤りの内容。無ければNone]
# }
def _usage_issue(args) -> CliIssue | None:
    if len(args.values) != ARITY[args.action]:
        return CliIssue("argument", "", "invalid-usage", f"{args.action} は値を{ARITY[args.action]}つ指定してください")
    if args.template != DEFAULT_TEMPLATE_ID and not TEMPLATE_ID_PATTERN.fullmatch(args.template):
        return CliIssue("argument", args.template, "invalid-template-id", "テンプレートIDは英数字・_・-だけです")
    if args.action in TEAM_ACTIONS and not args.league:
        return CliIssue("argument", "", "invalid-usage", f"{args.action} には --league が必要です")
    if args.action not in TEAM_ACTIONS and args.league is not None:
        return CliIssue("argument", "", "invalid-usage", "--league はteam-add・team-removeだけで使えます")
    given = [name for name in CONFIGURE_OPTIONS if getattr(args, name) is not None]
    if args.action == "tournament-configure" and not given:
        return CliIssue("argument", "", "invalid-usage", "tournament-configure には設定の項目を1つ以上指定してください")
    if args.action != "tournament-configure" and given:
        return CliIssue("argument", "", "invalid-usage", "設定の項目は tournament-configure だけで使えます")
    if args.expect_sha256 is not None and not SHA256_PATTERN.fullmatch(args.expect_sha256):
        return CliIssue("argument", "", "invalid-usage", "--expect-sha256は16進64文字のSHA-256で指定してください")
    return None


# {
#   責務: [_load_template: 対象のテンプレートを1回だけ読み、JSONの最上位と一覧の形を確かめる]
#   処理: [1: 保存先のファイルを決め、無ければ使い方の誤りにする; 2: バイト列を1回だけ読む; 3: UTF-8のJSONとして読み、最上位がオブジェクトか確かめる;
#     4: 一覧と名前の型を確かめる]
#   引数: [template_id: テンプレートID; leagues_path: 標準テンプレートの保存先; template_dir: 個別テンプレートのフォルダ]
#   戻り値: [_Template: 読んだ時点の内容]
#   エラー: [CliFailure: 無い（unknown-template・終了コード2）、型の誤り（invalid-data・終了コード1）。読込みの失敗はOSError・JSONの例外のまま送出]
#   副作用: [ファイルを読むだけで、書かない]
# }
def _load_template(template_id: str, leagues_path: Path, template_dir: Path) -> _Template:
    path = leagues_path if template_id == DEFAULT_TEMPLATE_ID else template_dir / f"{template_id}.json"
    if not path.is_file():
        raise CliFailure("unknown-template", ExitCode.USAGE, f"テンプレート {template_id} が見つかりません")
    raw = path.read_bytes()
    payload = json.loads(raw.decode("utf-8-sig"))
    if not isinstance(payload, dict):
        raise CliFailure("invalid-data", ExitCode.VALIDATION, "テンプレートJSONの一番外側はオブジェクトにしてください")
    for key in ("リーグ一覧", "トーナメント一覧"):
        if key in payload and not isinstance(payload[key], list):
            raise CliFailure("invalid-data", ExitCode.VALIDATION, f"{key} が一覧ではありません")
    if "テンプレート名" in payload and not isinstance(payload["テンプレート名"], str):
        raise CliFailure("invalid-data", ExitCode.VALIDATION, "テンプレート名が文字列ではありません")
    return _Template(template_id, path, raw, payload)


# {
#   責務: [_dropped_items: 画面の保存で消えるキー・項目を求める（保存すると失われるものを、保存の前に見つける）]
#   処理: [1: 保存されないトップレベルのキーを挙げる; 2: 画面の読込みで捨てられる項目（辞書でない・名前が無い）を数える;
#     3: テンプレート名が保存で変わる（前後の空白や40字超え）時を挙げる]
#   引数: [template: 読んだテンプレート]
#   戻り値: [list[str]: 消える項目の説明（空なら保存で失われるものは無い）]
# }
def _dropped_items(template: _Template) -> list[str]:
    kept = set(KEPT_TOP_LEVEL_KEYS)
    if template.template_id != DEFAULT_TEMPLATE_ID:
        kept.add("テンプレートID")
    dropped = [f"キー「{key}」" for key in template.payload if key not in kept]
    for key, name_key in (("リーグ一覧", "リーグ名"), ("トーナメント一覧", "トーナメント名")):
        invalid = [entry for entry in template.payload.get(key, []) if not (isinstance(entry, dict) and entry.get(name_key))]
        if invalid:
            dropped.append(f"{key}の名前の無い項目{len(invalid)}件")
    if "テンプレート名" in template.payload and template.name.strip()[:TEMPLATE_NAME_MAX_LENGTH] != template.name:
        dropped.append("テンプレート名（前後の空白・40字超えが直る）")
    return dropped


# {
#   責務: [_check_drop: 保存で消えるものがあれば、保存を拒否する例外を送出する]
#   処理: [1: _dropped_itemsで消える項目を求める; 2: 1件でもあれば、項目名を並べた検証失敗を送出する]
#   引数: [template: 読んだテンプレート]
#   戻り値: [None: 消えるものが無い]
#   エラー: [CliFailure: would-drop-keys（終了コード1）。画面の保存で消えるため、コマンドでは保存を拒否する]
# }
def _check_drop(template: _Template) -> None:
    dropped = _dropped_items(template)
    if dropped:
        raise CliFailure(
            "would-drop-keys",
            ExitCode.VALIDATION,
            "画面の保存で消える項目があるため、保存を拒否します: " + "、".join(dropped),
        )


# {
#   責務: [_problem_key: 検査の問題を、位置によらない比較用の値にする（削除で位置がずれても同じ問題とみなすため）]
#   処理: [1: 段階・分類名・理由を組にする]
#   引数: [problem: 検査で見つけた問題]
#   戻り値: [tuple[str, str, str]: 段階・分類名・理由]
# }
def _problem_key(problem: DefinitionProblem) -> tuple[str, str, str]:
    return (problem.level, problem.rule, problem.reason)


# {
#   責務: [_added_problems: 編集の後に増えた問題だけを返す（元からある問題は数えない）]
#   処理: [1: 元の問題の件数を数える; 2: 後の問題を順に見て、件数が残っていなければ増えた問題とする]
#   引数: [before: 編集の前の問題; after: 編集の後の問題]
#   戻り値: [list[DefinitionProblem]: 増えた問題]
# }
def _added_problems(before: list[DefinitionProblem], after: list[DefinitionProblem]) -> list[DefinitionProblem]:
    remaining = Counter(_problem_key(problem) for problem in before)
    added: list[DefinitionProblem] = []
    for problem in after:
        key = _problem_key(problem)
        if remaining[key] > 0:
            remaining[key] -= 1
        else:
            added.append(problem)
    return added


# {
#   責務: [_team_ids: チーム操作の時だけ存在するチームIDを読む（読めなければNone）]
#   処理: [1: team-add以外はNone（読まない）; 2: team-addは読み、失敗はNoneにする（確かめられないことを呼び出し側で扱う）]
#   引数: [action: 操作名; team_loader: 存在するチームIDを返す処理]
#   戻り値: [frozenset[str] | None: チームIDの集合。確かめない・読めない時はNone]
# }
def _team_ids(action: str, team_loader: Callable[[], Sequence[str]]) -> frozenset[str] | None:
    if action != "team-add":
        return None
    try:
        return frozenset(team_loader())
    except Exception:  # noqa: BLE001 - 読めないチームは確かめられないだけなので、呼び出し側で保存を止める。
        return None


# {
#   責務: [_payload_for_save: 保存されることになる内容を、save_template_payloadと同じ形で作る（検査に使う）]
#   処理: [1: テンプレート名・リーグ一覧・トーナメント一覧を入れる; 2: 標準以外はテンプレートIDも入れる]
#   引数: [template_id: テンプレートID; name: テンプレート名; leagues: リーグ一覧; tournaments: トーナメント一覧]
#   戻り値: [dict: 保存される形の内容]
# }
def _payload_for_save(template_id: str, name: str, leagues: list, tournaments: list) -> dict:
    payload = {"テンプレート名": name, "リーグ一覧": leagues, "トーナメント一覧": tournaments}
    if template_id != DEFAULT_TEMPLATE_ID:
        payload = {"テンプレートID": template_id, **payload}
    return payload


# {
#   責務: [_apply_definition: 操作を、画面と同じ編集規則で作業用の複製に施す]
#   処理: [1: 操作ごとに editor の規則を呼ぶ; 2: 規則の拒否は使い方の誤り（rule-rejected・終了コード2）にする;
#     3: 所属チームの変更の有無を返す]
#   引数: [args: 解析済みの引数; leagues: リーグ一覧（複製・変更する）; tournaments: トーナメント一覧（複製・変更する）;
#     team_ids: 存在するチームIDの集合（確かめられない時はNone）; playoff_limit: 開始希望日の上限]
#   戻り値: [str: 整えた主な名前（無ければ空）]
#   エラー: [CliFailure: 規則の拒否（rule-rejected・終了コード2）、チームIDを確かめられない（team-catalog-unavailable・終了コード3）]
# }
def _apply_definition(args, leagues: list, tournaments: list, team_ids: frozenset[str] | None, playoff_limit: int) -> str:
    action = args.action
    values = args.values
    try:
        if action == "league-add":
            return editor.add_league(leagues, values[0])
        if action == "league-rename":
            return editor.rename_league(leagues, tournaments, values[0], values[1])
        if action == "league-delete":
            editor.delete_league(leagues, tournaments, values[0])
            return ""
        if action == "tournament-add":
            return editor.add_tournament(leagues, tournaments, values[0])
        if action == "tournament-rename":
            return editor.rename_tournament(leagues, tournaments, values[0], values[1])
        if action == "tournament-delete":
            editor.delete_tournament(tournaments, values[0])
            return ""
        if action == "tournament-configure":
            editor.configure_tournament(
                leagues,
                tournaments,
                values[0],
                source_league=args.source_league,
                source_leagues=args.source_leagues,
                participation=args.participation,
                rank_limit=args.rank_limit,
                preferred_day=args.preferred_day,
                preferred_day_limit=playoff_limit,
            )
            return values[0]
        _apply_team(args, leagues, team_ids)
        return ""
    except LeagueEditError as error:
        raise CliFailure("rule-rejected", ExitCode.USAGE, str(error)) from error


# {
#   責務: [_apply_team: チームの所属を追加・削除する（既に所属・未所属なら変更なし）]
#   処理: [1: team-addならIDが有効か確かめ、追加する; 2: team-removeは外す; 3: 変わったかを返す]
#   引数: [args: 解析済みの引数（values[0]がチームID、leagueが配置先）; leagues: リーグ一覧（変更する）; team_ids: 存在するチームIDの集合]
#   戻り値: [bool: 所属が変わったか]
#   エラー: [CliFailure: チームIDを確かめられない（team-catalog-unavailable・終了コード3）、存在しないチーム（rule-rejected・終了コード2）]
# }
def _apply_team(args, leagues: list, team_ids: frozenset[str] | None) -> bool:
    team_id = args.values[0]
    if args.action == "team-remove":
        return editor.remove_team_from_league(leagues, args.league, team_id)
    if team_ids is None:
        raise CliFailure(
            "team-catalog-unavailable", ExitCode.EXECUTION, "チームを読めないため、所属チームの存在を確かめられません"
        )
    if team_id not in team_ids:
        raise CliFailure("rule-rejected", ExitCode.USAGE, "有効なチームが見つかりません")
    return editor.add_team_to_league(leagues, args.league, team_id)


# {
#   責務: [_new_template_name: テンプレート名を整え、空・重複を確かめる（複製と改名で使う）]
#   処理: [1: 名前を整えて空なら拒否する; 2: 同じ名前の別テンプレートがあれば拒否する]
#   引数: [name: 入力の名前; leagues_path: 標準テンプレートの保存先; template_dir: 個別テンプレートのフォルダ; own_id: 改名対象のID（複製ならNone）]
#   戻り値: [str: 整えたテンプレート名]
#   エラー: [CliFailure: 空・重複（rule-rejected・終了コード2）]
# }
def _new_template_name(name: str, leagues_path: Path, template_dir: Path, own_id: str | None) -> str:
    clean = str(name).strip()[:TEMPLATE_NAME_MAX_LENGTH]
    if not clean:
        raise CliFailure("rule-rejected", ExitCode.USAGE, "テンプレート名が空です")
    for entry in list_league_templates(leagues_path, template_dir):
        if entry["id"] != own_id and entry["name"] == clean:
            raise CliFailure("rule-rejected", ExitCode.USAGE, "同じ名前のテンプレートが既にあります")
    return clean


# {
#   責務: [_plan_template: テンプレートの複製・改名の内容（保存先・名前・値）を決める]
#   処理: [1: 複製は新しい保存先と名前を決める（IDは保存の時に決める）; 2: 改名は同じ保存先で名前だけを変える]
#   引数: [args: 解析済みの引数; source: 元のテンプレート; leagues_path: 標準テンプレートの保存先; template_dir: 個別テンプレートのフォルダ]
#   戻り値: [tuple[str, str, Path, bool]: 保存されるID（複製は空）、テンプレート名、保存先、新規作成か]
#   エラー: [CliFailure: 名前の誤り（rule-rejected・終了コード2）]
# }
def _plan_template(args, source: _Template, leagues_path: Path, template_dir: Path) -> tuple[str, str, Path, bool]:
    if args.action == "template-duplicate":
        name = _new_template_name(args.values[0], leagues_path, template_dir, None)
        return "", name, template_dir / "（保存時に決める）.json", True
    name = _new_template_name(args.values[0], leagues_path, template_dir, source.template_id)
    return source.template_id, name, source.path, False


# {
#   責務: [_check_expected: 読んだ後にファイルが変わっていないかを、保存の前に確かめる]
#   処理: [1: --expect-sha256が指定されていれば読んだ内容と比べる; 2: 今のファイルのSHA-256も比べる]
#   引数: [template: 読んだテンプレート; expected: --expect-sha256の値（無ければNone）]
#   戻り値: [None: 一致すれば何もしない]
#   エラー: [CliFailure: input-changed（終了コード3、ファイルは変更していない）]
#   補足: [確認から置き換えまでの短い隙間は残る。ロックは作らないため、この隙間に他者が書けば検出できない]
# }
def _check_expected(template: _Template, expected: str | None) -> None:
    if expected is not None and expected.lower() != template.sha256:
        raise CliFailure(
            "input-changed", ExitCode.EXECUTION, "--expect-sha256 の値と違うため、保存しません（ファイルは変更していません）"
        )
    try:
        current = hashlib.sha256(template.path.read_bytes()).hexdigest()
    except OSError as error:
        raise CliFailure("input-changed", ExitCode.EXECUTION, f"読んだ後に保存先が読めなくなりました: {error}") from error
    if current != template.sha256:
        raise CliFailure("input-changed", ExitCode.EXECUTION, "読んだ後にテンプレートが変わったため保存しません")


# {
#   責務: [_operation: 編集の計画を立て、--writeの時だけ保存する（run_mutationに渡す処理）]
#   処理: [1: テンプレートを読み、期待するSHA-256と消える項目を確かめる; 2: 規則で作業用の複製を変え、変わるかを決める;
#     3: 増えた問題があれば拒否する; 4: 計画に入れて表示する、または--writeなら読んだ後の変更を確かめてから保存する]
#   引数: [args: 解析済みの引数; progress: 処理位置と変更対象の記録; leagues_path: 標準テンプレートの保存先;
#     template_dir: 個別テンプレートのフォルダ; team_loader: 存在するチームIDを返す処理]
#   戻り値: [tuple[dict, str, list[CliIssue]]: 要約・説明・警告（run_mutationへ渡す）]
#   エラー: [CliFailure: 各検査の拒否（終了コードは分類どおり）]
#   副作用: [--writeの時だけ保存先を置き換える。それ以外は読むだけ]
# }
def _operation(
    args, progress: CliProgress, leagues_path: Path, template_dir: Path, team_loader
) -> tuple[dict, str, list[CliIssue]]:
    template = _load_template(args.template, leagues_path, template_dir)
    progress.current = template.path
    _check_expected(template, args.expect_sha256)
    _check_drop(template)
    team_ids = _team_ids(args.action, team_loader)
    leagues = deepcopy(template.leagues)
    tournaments = deepcopy(template.tournaments)
    if args.action.startswith("template-"):
        target_id, name, target_path, new_file = _plan_template(args, template, leagues_path, template_dir)
        subject = name
        changed = new_file or name != template.name
    else:
        playoff_limit = editor.preferred_day_limit_for(league_rules.playoff_day_bounds()[0])
        subject = _apply_definition(args, leagues, tournaments, team_ids, playoff_limit)
        target_id, name, target_path, new_file = template.template_id, template.name, template.path, False
        changed = leagues != template.leagues or tournaments != template.tournaments
    # 検査は保存される形で行う（複製の新しいIDは保存の時に決まるため、検査だけ仮のIDを使う）。
    new_payload = _payload_for_save(target_id or "new-template", name, leagues, tournaments)
    old_problems = check_payload(
        template.payload, template_id=template.template_id, path=str(template.path), team_ids=team_ids
    )
    new_problems = check_payload(
        new_payload, template_id=target_id or "new-template", path=str(target_path), team_ids=team_ids
    )
    added = _added_problems(old_problems, new_problems)
    if added:
        reasons = "、".join(problem.reason for problem in added[:3])
        raise CliFailure("new-problems", ExitCode.VALIDATION, f"この編集で新しい問題が増えるため保存しません: {reasons}")
    # 元からある問題は保存を止めず、警告として報告する。
    warnings = [CliIssue("file", str(template.path), problem.rule, problem.reason) for problem in old_problems]
    summary = {
        "template": target_id or "(複製時に決定)",
        "action": args.action,
        "name": name,
        "subject": subject,
        "source_sha256": template.sha256,
        "leagues": len(leagues),
        "tournaments": len(tournaments),
    }
    if not changed:
        return summary, "変更はありません（ファイルは変更していません）", warnings
    if not args.write:
        progress.changed.append(target_path)
        hint = f"保存するには --expect-sha256 {template.sha256} --write を付けてください"
        return summary, f"{args.action} の計画を表示しました（ファイルは変更していません）。{hint}", warnings
    _check_expected(template, args.expect_sha256)
    if new_file:
        new_id = uuid.uuid4().hex
        final_path = template_dir / f"{new_id}.json"
        if final_path.exists():
            raise CliFailure("target-exists", ExitCode.USAGE, "保存先のIDが既に使われています")
        summary["template"] = new_id
        progress.current = final_path
        progress.record_write(
            final_path, lambda: save_template_payload(new_id, name, leagues, tournaments, leagues_path, template_dir)
        )
        return summary, "テンプレートを複製して保存しました", warnings
    progress.record_write(
        target_path, lambda: save_template_payload(target_id, name, leagues, tournaments, leagues_path, template_dir)
    )
    return summary, "保存しました", warnings


# {
#   責務: [main: 編集の計画を表示するか保存し、結果を出力して終了コードを返す]
#   処理: [1: 引数の組合せを確かめる（誤りは終了コード2）; 2: run_mutationで共通の順序（出力・失敗分類・結果の表示）に従って実行する]
#   引数: [argv: 引数列（省略時はsys.argv）; leagues_path: 標準テンプレートのファイル; template_dir: 個別テンプレートのフォルダ;
#     team_loader: 存在するチームIDを返す処理（試験で差し替える）]
#   戻り値: [int: 終了コード。0成功（変更なしを含む）、1検証失敗、2使い方の誤り・規則の拒否、3実行失敗、4部分成功]
#   副作用: [--writeの時だけ保存先のテンプレートを置き換える。それ以外は読むだけ]
# }
def main(
    argv: Sequence[str] | None = None,
    *,
    leagues_path: Path = DEFAULT_LEAGUES_PATH,
    template_dir: Path = LEAGUE_TEMPLATE_DIR,
    team_loader: Callable[[], Sequence[str]] = load_team_ids,
) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    usage = _usage_issue(args)
    if usage is not None:
        result = CliResult(
            f"{COMMAND_NAME} {args.action}", ExitCode.USAGE, {"message": "引数に誤りがあります"}, errors=[usage]
        )
        emit(result, json_mode=args.json)
        return int(result.exit_code)
    # run_mutationの共通処理に合わせる（結果ファイルは持たず、既定は計画だけ）。
    args.output = None
    args.dry_run = not args.write
    return run_mutation(
        f"{COMMAND_NAME} {args.action}",
        args,
        lambda progress: _operation(args, progress, leagues_path, template_dir, team_loader),
    )


if __name__ == "__main__":
    configure_console_streams()
    sys.exit(main())
