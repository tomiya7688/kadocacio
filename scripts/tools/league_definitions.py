"""リーグ定義（テンプレート）を一覧・内容表示・検査する、読むだけの開発者CLI。書き換えは行わない。"""

from __future__ import annotations

import sys
from collections.abc import Callable, Sequence
from pathlib import Path

from scripts.core.paths import LEAGUE_TEMPLATE_DIR, PROJECT_ROOT
from scripts.league.league_definition_problem import DefinitionProblem
from scripts.league.league_definition_service import (
    TEMPLATE_ID_PATTERN,
    check_payload,
    describe_payload,
    discover_templates,
    display_name,
    find_entry,
)
from scripts.league.league_template_entry import TemplateEntry
from scripts.league.league_templates import DEFAULT_TEMPLATE_ID
from scripts.tools.cli_exit_code import ExitCode
from scripts.tools.cli_issue import CliIssue
from scripts.tools.cli_parser import ContractArgumentParser
from scripts.tools.cli_render import configure_console_streams, emit, to_console_text
from scripts.tools.cli_result import CliResult

COMMAND_NAME = "league_definitions"
ACTIONS = ("list", "show", "validate")
# リーグ定義の既定の保存先。league_manager.LEAGUES_PATH と同じ場所を指す。
DEFAULT_LEAGUES_PATH = PROJECT_ROOT / "leagues.json"


# {
#   責務: [load_team_ids: 存在するチームIDの一覧を読む（チームのファイルを読むため、呼ばれた時だけ読み込む）]
#   処理: [1: チームの探索処理を遅延して読み込む（pygameを読むのはここだけ）; 2: 各チームのIDを一覧にする]
#   引数: []
#   戻り値: [list[str]: 存在するチームIDの一覧]
#   副作用: [チームのJSONを読むだけで、書かない]
# }
def load_team_ids() -> list[str]:
    from scripts.team.team_data import discover_team_choices

    return [str(choice["id"]) for choice in discover_team_choices()]


# {
#   責務: [build_parser: 読むだけのCLIの引数を作る]
#   処理: [1: 共通の引数（--json）だけを持つ解析器を作る; 2: 操作・テンプレートID・--teamsを追加する]
#   引数: []
#   戻り値: [ContractArgumentParser: 引数の解析器]
# }
def build_parser() -> ContractArgumentParser:
    parser = ContractArgumentParser(
        COMMAND_NAME,
        prog="python -m scripts.tools.league_definitions",
        description="リーグ定義（テンプレート）を一覧（list）、1件の内容（show）、検査（validate）します。書き換えはしません。",
        write_options=False,
    )
    parser.add_argument("action", choices=ACTIONS, help="list=一覧, show=1件の内容, validate=検査")
    parser.add_argument(
        "templates",
        nargs="*",
        metavar="テンプレートID",
        help="showは1件必須。validateは省略で全件。既定のテンプレートのIDは default",
    )
    parser.add_argument("--teams", action="store_true", help="showでチームIDを並べる（既定は件数だけ）")
    return parser


# {
#   責務: [_usage_issue: 操作と引数の組合せ、テンプレートIDの形を確かめる（ファイルは読まない）]
#   処理: [1: listに引数やshowの件数の誤りを見る; 2: --teamsはshowだけに許す; 3: IDが英数字・_・-でなければ誤り]
#   引数: [args: 解析済みの引数]
#   戻り値: [CliIssue | None: 誤りの内容。無ければNone]
# }
def _usage_issue(args) -> CliIssue | None:
    if args.action == "list" and (args.templates or args.teams):
        return CliIssue("argument", "", "invalid-usage", "listは引数を取りません（--teamsはshowだけ）")
    if args.action == "show" and len(args.templates) != 1:
        return CliIssue("argument", "", "invalid-usage", "showはテンプレートIDを1つ指定してください")
    if args.action == "validate" and args.teams:
        return CliIssue("argument", "", "invalid-usage", "--teamsはshowだけで使えます")
    for template_id in args.templates:
        if template_id != DEFAULT_TEMPLATE_ID and not TEMPLATE_ID_PATTERN.fullmatch(template_id):
            return CliIssue("argument", template_id, "invalid-template-id", "テンプレートIDは英数字・_・-だけです")
    return None


# {
#   責務: [_select: 指定のテンプレートIDに対応する項目を選ぶ]
#   処理: [1: listと、IDを指定しないvalidateは全件を選ぶ; 2: IDごとに項目を探し、無ければ誤りにする]
#   引数: [args: 解析済みの引数; entries: 読んだ項目の一覧]
#   戻り値: [tuple[list[TemplateEntry], list[CliIssue]]: 選んだ項目と、見つからなかったIDの誤り]
# }
def _select(args, entries: list[TemplateEntry]) -> tuple[list[TemplateEntry], list[CliIssue]]:
    if args.action == "list" or not args.templates:
        return entries, []
    selected: list[TemplateEntry] = []
    issues: list[CliIssue] = []
    for template_id in args.templates:
        entry = find_entry(entries, template_id)
        if entry is None:
            issues.append(CliIssue("argument", template_id, "unknown-template", "テンプレートが見つかりません"))
        else:
            selected.append(entry)
    return selected, issues


# {
#   責務: [_issue: 検査の問題を、共通の警告・エラーの形へ変える]
#   処理: [1: 場所があれば理由の前に付ける; 2: 対象の種類をfileにして返す]
#   引数: [problem: 検査で見つけた問題]
#   戻り値: [CliIssue: 共通の警告・エラーの一件]
# }
def _issue(problem: DefinitionProblem) -> CliIssue:
    reason = f"{problem.location}: {problem.reason}" if problem.location else problem.reason
    return CliIssue("file", problem.path, problem.rule, reason)


# {
#   責務: [_team_problems: 存在するチームIDを読み、読めなければ注意にする]
#   処理: [1: チームIDの一覧を読む; 2: 読めなければ、確かめていないことを注意として残す]
#   引数: [team_loader: チームIDの一覧を返す処理]
#   戻り値: [tuple[frozenset[str] | None, list[DefinitionProblem]]: チームIDの集合（読めなければNone）と注意]
# }
def _team_catalog(team_loader: Callable[[], Sequence[str]]) -> tuple[frozenset[str] | None, list[DefinitionProblem]]:
    try:
        return frozenset(team_loader()), []
    except Exception as error:  # noqa: BLE001 - チームが読めない時も検査は続け、確かめていない旨を報告する。
        reason = f"チームを読めなかったため、所属チームの存在は確かめていません（{type(error).__name__}）"
        return None, [DefinitionProblem("warning", "", "", "", "team-catalog-unavailable", reason)]


# {
#   責務: [_list_row: 一覧の1行分の値を作る]
#   処理: [1: 読めた項目はリーグとトーナメントの件数を数える; 2: 読めなければ件数はNoneにする]
#   引数: [entry: テンプレートの項目]
#   戻り値: [dict: ID・名前・標準か・件数]
# }
def _list_row(entry: TemplateEntry) -> dict:
    payload = entry.payload if entry.payload is not None else {}
    leagues = payload.get("リーグ一覧")
    tournaments = payload.get("トーナメント一覧")
    return {
        "id": entry.template_id,
        "name": display_name(entry.template_id, payload),
        "is_default": entry.is_default,
        "leagues": len(leagues) if isinstance(leagues, list) else None,
        "tournaments": len(tournaments) if isinstance(tournaments, list) else None,
    }


# {
#   責務: [_exit_code: 誤りの種類から終了コードを決める]
#   処理: [1: 読めないファイル（io-error）があれば実行失敗; 2: その他の誤りがあれば検証失敗; 3: 誤りが無ければ成功]
#   引数: [errors: 誤りの一覧]
#   戻り値: [ExitCode: 終了コード]
# }
def _exit_code(errors: list[DefinitionProblem]) -> ExitCode:
    if any(problem.rule == "io-error" for problem in errors):
        return ExitCode.EXECUTION
    if errors:
        return ExitCode.VALIDATION
    return ExitCode.SUCCESS


# {
#   責務: [_detail_lines: 人向けの表示の明細を作る（listの一覧、showの内容、validateの件数）]
#   処理: [1: 操作ごとに行を作る; 2: showでは--teamsの時だけチームIDを並べる]
#   引数: [action: 操作名; details: JSONにも入れる明細; teams: チームIDを並べるか]
#   戻り値: [list[str]: 表示する行]
# }
def _detail_lines(action: str, details: dict, teams: bool) -> list[str]:
    lines: list[str] = []
    if action == "list":
        for row in details["templates"]:
            kind = "標準" if row["is_default"] else "個別"
            leagues = _count_text(row["leagues"], "リーグ")
            tournaments = _count_text(row["tournaments"], "トーナメント")
            lines.append(f"  {row['id']}\t{_text(row['name'])}\t{kind}\t{leagues}\t{tournaments}")
    elif action == "show" and details.get("template") is not None:
        template = details["template"]
        lines.append(f"  テンプレート名: {_text(template['テンプレート名'])}")
        lines.append("  リーグ:")
        for league in template["リーグ"]:
            upper = league["上位リーグ"] or "なし"
            lines.append(
                f"    {_text(league['リーグ名'])}: 開幕日 {_text(league['開幕日'])}・最終節日 {_text(league['最終節日'])}"
                f"・上位リーグ {upper}・所属チーム {league['所属チーム数']}件"
            )
            for team_id in league.get("所属チーム", []):
                lines.append(f"      {team_id}")
        lines.append("  トーナメント:")
        for tournament in template["トーナメント"]:
            sources = "・".join(str(name) for name in tournament["対象リーグ一覧"]) or "未設定"
            lines.append(
                f"    {_text(tournament['トーナメント名'])}: 参加方式 {_text(tournament['参加方式'])}・対象 {sources}"
                f"・開始希望日 {_text(tournament['開始希望日'])}・前年順位上限 {_text(tournament['前年順位上限'])}"
            )
    elif action == "validate":
        for template_id, counts in details["per_template"].items():
            lines.append(f"  {template_id}: 誤り{counts['errors']}件・注意{counts['warnings']}件")
    return lines


# {
#   責務: [_count_text: 件数を人向けの文字列にする（件数が分からない時は不明と書く）]
#   処理: [1: 件数がNoneなら「<名前>不明」と書く; 2: それ以外は「<名前>N件」と書く]
#   引数: [count: 件数（分からない時はNone）; label: 表示名（リーグ・トーナメント）]
#   戻り値: [str: 人向けの件数の文字列]
# }
def _count_text(count: int | None, label: str) -> str:
    return f"{label}不明" if count is None else f"{label}{count}件"


# {
#   責務: [_text: 表示用に値を文字列にする（無い値は未設定と書く）]
#   処理: [1: Noneなら未設定; 2: それ以外は文字列にする]
#   引数: [value: 表示する値]
#   戻り値: [str: 表示する文字列]
# }
def _text(value: object) -> str:
    return "未設定" if value is None else str(value)


# {
#   責務: [_print_human: 結果を人向けの文章として、標準出力と標準エラーへ書く]
#   処理: [1: 1行目に要約を書く; 2: 明細と件数を続ける; 3: 注意は標準出力、誤りは標準エラーへ書く]
#   引数: [result: 実行結果; lines: 明細の行]
#   戻り値: [None: 標準出力と標準エラーへ書く]
# }
def _print_human(result: CliResult, lines: list[str]) -> None:
    _write(sys.stdout, str(result.summary["message"]))
    for line in lines:
        _write(sys.stdout, line)
    if result.exit_code != ExitCode.USAGE:
        _write(sys.stdout, f"  誤り {len(result.errors)}件・注意 {len(result.warnings)}件")
    for issue in result.warnings:
        _write(sys.stdout, f"警告: [{issue.rule}] {issue.path}: {issue.reason}")
    for issue in result.errors:
        _write(sys.stderr, f"エラー: [{issue.rule}] {issue.path}: {issue.reason}")


# {
#   責務: [_write: 一行を出力先の文字コードで表せる形にして書く]
#   処理: [1: 出力先の文字コードに合わせて置き換える; 2: 改行を付けて書く]
#   引数: [stream: 出力先; text: 一行の文字列]
#   戻り値: [None: 出力先へ書く]
# }
def _write(stream, text: str) -> None:
    stream.write(to_console_text(text + "\n", getattr(stream, "encoding", None)))


# {
#   責務: [_finish: 結果を指定の形式で出力し、終了コードを返す]
#   処理: [1: JSONなら共通の出力へ渡す; 2: 人向けなら明細つきで書く]
#   引数: [result: 実行結果; json_mode: JSONで出すか; lines: 人向けの明細; details: JSONへ入れる明細]
#   戻り値: [int: 終了コード]
# }
def _finish(result: CliResult, *, json_mode: bool, lines: list[str], details: dict) -> int:
    if json_mode:
        result.summary.update(details)
        emit(result, json_mode=True)
    else:
        _print_human(result, lines)
    return int(result.exit_code)


# {
#   責務: [main: 操作を実行し、結果を出力して終了コードを返す]
#   処理: [1: 引数と組合せを確かめる（誤りは終了コード2）; 2: テンプレートを読み、選んだ項目を検査する;
#     3: 誤りと注意を集めて終了コードを決める; 4: 人向けまたはJSONで出す]
#   引数: [argv: 引数列（省略時はsys.argv）; leagues_path: 既定のリーグ定義ファイル; template_dir: 個別テンプレートのフォルダ;
#     team_loader: 存在するチームIDを返す処理（試験で差し替える）]
#   戻り値: [int: 終了コード。0成功（注意のみ含む）、1検証失敗、2使い方の誤り、3実行失敗]
#   副作用: [ファイルを読むだけで、書かない]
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
    command = f"{COMMAND_NAME} {args.action}"
    usage = _usage_issue(args)
    if usage is not None:
        result = CliResult(command, ExitCode.USAGE, {"message": "引数に誤りがあります"}, errors=[usage])
        return _finish(result, json_mode=args.json, lines=[], details={})
    entries, read_problems = discover_templates(leagues_path, template_dir)
    selected, issues = _select(args, entries)
    if issues:
        result = CliResult(command, ExitCode.USAGE, {"message": "テンプレートが見つかりません"}, errors=issues)
        return _finish(result, json_mode=args.json, lines=[], details={})
    scoped = read_problems
    if args.action != "list" and args.templates:
        scoped = [problem for problem in read_problems if problem.template_id in set(args.templates)]
    problems = list(scoped)
    details: dict = {}
    if args.action == "list":
        details = {"templates": [_list_row(entry) for entry in entries]}
    readable = [entry for entry in selected if entry.payload is not None] if args.action != "list" else []
    team_ids: frozenset[str] | None = None
    if readable:
        team_ids, team_problems = _team_catalog(team_loader)
        problems.extend(team_problems)
    for entry in readable:
        problems.extend(check_payload(entry.payload, template_id=entry.template_id, path=str(entry.path), team_ids=team_ids))
    if args.action == "show":
        entry = selected[0]
        template = None
        if entry.payload is not None:
            template = describe_payload(entry.template_id, entry.payload, include_teams=args.teams)
        details = {"template": template}
    elif args.action == "validate":
        details = {
            "checked": [entry.template_id for entry in selected],
            "per_template": _counts_by_template(selected, problems),
        }
    errors = [problem for problem in problems if problem.level == "error"]
    warnings = [problem for problem in problems if problem.level == "warning"]
    message = _message(args.action, selected, entries, errors)
    result = CliResult(
        command,
        _exit_code(errors),
        {"message": message, "errors": len(errors), "warnings": len(warnings)},
        warnings=[_issue(problem) for problem in warnings],
        errors=[_issue(problem) for problem in errors],
    )
    lines = _detail_lines(args.action, details, args.teams)
    return _finish(result, json_mode=args.json, lines=lines, details=details)


# {
#   責務: [_counts_by_template: テンプレートごとの誤りと注意の件数を数える]
#   処理: [1: 選んだ項目ごとに0件で始める; 2: 問題をIDごとに数える]
#   引数: [selected: 検査した項目; problems: 見つけた問題]
#   戻り値: [dict: テンプレートIDをキーに誤りと注意の件数を持つ辞書]
# }
def _counts_by_template(selected: list[TemplateEntry], problems: list[DefinitionProblem]) -> dict:
    counts = {entry.template_id: {"errors": 0, "warnings": 0} for entry in selected}
    for problem in problems:
        if problem.template_id in counts:
            key = "errors" if problem.level == "error" else "warnings"
            counts[problem.template_id][key] += 1
    return counts


# {
#   責務: [_message: 操作ごとの1行目の要約を作る]
#   処理: [1: listは件数を書く; 2: showは対象のIDを書く; 3: validateは検査した件数と誤りの有無を書く]
#   引数: [action: 操作名; selected: 選んだ項目; entries: 読んだ全項目; errors: 誤り]
#   戻り値: [str: 要約の文]
# }
def _message(action: str, selected: list[TemplateEntry], entries: list[TemplateEntry], errors: list[DefinitionProblem]) -> str:
    if action == "list":
        return f"テンプレートを{len(entries)}件見つけました"
    if action == "show":
        return f"テンプレート {selected[0].template_id} の内容"
    if errors:
        return f"{len(selected)}件を検査しました（誤りがあります）"
    return f"{len(selected)}件を検査しました（誤りはありません）"


if __name__ == "__main__":
    configure_console_streams()
    raise SystemExit(main())
