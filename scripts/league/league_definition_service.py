"""リーグ定義（テンプレート）を読むだけで、一覧・内容の要約・検査をする処理。GUIとpygameに依存しない。"""

from __future__ import annotations

import json
import re
from collections.abc import Iterable
from pathlib import Path

from scripts.league import league_rules
from scripts.league.league_definition_checker import DefinitionChecker
from scripts.league.league_definition_problem import LEVEL_ERROR, DefinitionProblem, make_problem
from scripts.league.league_template_entry import TemplateEntry
from scripts.league.league_templates import DEFAULT_TEMPLATE_ID, _read_payload, template_display_name

# テンプレートIDとして使える文字（league_templates._template_path が残す文字と同じ）。
TEMPLATE_ID_PATTERN = re.compile(r"[0-9a-zA-Z_-]+")


# {
#   責務: [read_failure: ファイルを読めなかった例外を、分類名と理由へ対応付ける]
#   処理: [1: JSON構文の誤り、文字コードの誤り、入出力の失敗、最上位の形の誤りの順に判定する; 2: 分類名と理由を返す]
#   引数: [error: 読込みで起きた例外]
#   戻り値: [tuple[str, str]: 分類名と理由]
# }
def read_failure(error: Exception) -> tuple[str, str]:
    # JSONDecodeErrorはValueErrorの子なので、先に判定する。
    if isinstance(error, json.JSONDecodeError):
        return "invalid-json", f"JSONとして読めません: {error.msg}"
    if isinstance(error, UnicodeError):
        return "invalid-encoding", "UTF-8として読めません"
    if isinstance(error, OSError):
        return "io-error", f"ファイルを読めません: {error.strerror or error}"
    if isinstance(error, RecursionError):
        return "invalid-data", "入れ子が深すぎて読めません"
    return "invalid-data", str(error)


# {
#   責務: [discover_templates: 既定と個別テンプレートのファイルを列挙し、読めないものは問題として返す]
#   処理: [1: 既定のファイルを読む（失敗は問題にして既定の項目は残す）; 2: 個別フォルダの*.jsonを名前順に並べる;
#     3: 既定のIDと使えないファイル名は問題にして除く; 4: 読めたファイルは項目に、読めないファイルは問題にする]
#   引数: [default_path: 既定のテンプレート（leagues.json）; template_dir: 個別テンプレートのフォルダ]
#   戻り値: [tuple[list[TemplateEntry], list[DefinitionProblem]]: 項目の一覧と見つけた問題]
#   副作用: [ファイルを読むだけで、書かない]
# }
def discover_templates(default_path: Path, template_dir: Path) -> tuple[list[TemplateEntry], list[DefinitionProblem]]:
    entries: list[TemplateEntry] = []
    problems: list[DefinitionProblem] = []
    default_payload = None
    try:
        default_payload = _read_payload(default_path)
    except (OSError, ValueError, RecursionError) as error:
        rule, reason = read_failure(error)
        problems.append(make_problem(LEVEL_ERROR, DEFAULT_TEMPLATE_ID, str(default_path), "", rule, reason))
    entries.append(TemplateEntry(DEFAULT_TEMPLATE_ID, default_path, True, default_payload))
    try:
        # 大文字小文字の違いだけの名前でも順序が決まるよう、名前そのものを2つ目の並び替えキーにする。
        paths = sorted(template_dir.glob("*.json"), key=lambda path: (path.name.casefold(), path.name))
    except OSError as error:
        rule, reason = read_failure(error)
        problems.append(make_problem(LEVEL_ERROR, "", str(template_dir), "", rule, reason))
        return entries, problems
    for path in paths:
        template_id = path.stem
        if template_id == DEFAULT_TEMPLATE_ID:
            problems.append(
                make_problem(
                    LEVEL_ERROR,
                    template_id,
                    str(path),
                    "",
                    "template-id-reserved",
                    "defaultは標準テンプレートのIDなので、個別のファイルには使えません（ゲームは読みません）",
                )
            )
            continue
        if not TEMPLATE_ID_PATTERN.fullmatch(template_id):
            problems.append(
                make_problem(
                    LEVEL_ERROR,
                    template_id,
                    str(path),
                    "",
                    "template-id-invalid",
                    "ファイル名がテンプレートIDとして使えません（ゲームは読み飛ばします）",
                )
            )
            continue
        payload = None
        try:
            payload = _read_payload(path)
        except (OSError, ValueError, RecursionError) as error:
            rule, reason = read_failure(error)
            problems.append(make_problem(LEVEL_ERROR, template_id, str(path), "", rule, reason))
        entries.append(TemplateEntry(template_id, path, False, payload))
    return entries, problems


# {
#   責務: [find_entry: テンプレートIDに一致する項目を探す]
#   処理: [1: 一覧を先頭から見て、IDが一致する最初の項目を返す]
#   引数: [entries: 項目の一覧; template_id: 探すID]
#   戻り値: [TemplateEntry | None: 見つかった項目。無ければNone]
# }
def find_entry(entries: Iterable[TemplateEntry], template_id: str) -> TemplateEntry | None:
    return next((entry for entry in entries if entry.template_id == template_id), None)


# {
#   責務: [check_payload: 1つのテンプレートの元のJSON内容を、補正の前の値で検査する]
#   処理: [1: DefinitionCheckerを作る; 2: 検査して問題の一覧を返す]
#   引数: [payload: 読んだ元のJSON内容; template_id: 検査するテンプレートID; path: 対象ファイルのパス; team_ids: 存在するチームIDの集合（Noneなら所属チームは確かめない）]
#   戻り値: [list[DefinitionProblem]: 見つけた問題（path を付けて返す）]
# }
def check_payload(payload: dict, *, template_id: str, path: str, team_ids: frozenset[str] | None) -> list[DefinitionProblem]:
    try:
        checked = DefinitionChecker(template_id, team_ids).check(payload)
    except Exception as error:  # noqa: BLE001 - 想定外の値で検査が落ちても、CLIは終了せず誤りとして報告する。
        reason = f"検査中に想定外の値で止まりました（{type(error).__name__}）。元の値を確かめてください"
        return [make_problem(LEVEL_ERROR, template_id, path, "", "check-failed", reason)]
    return [DefinitionProblem(item.level, item.template_id, path, item.location, item.rule, item.reason) for item in checked]


# {
#   責務: [display_name: 表示名を求める。名前の値が文字列でない（null・数・一覧など）時は、名前を未設定として扱う]
#   処理: [1: テンプレート名があり文字列でなければNoneを返す; 2: それ以外はtemplate_display_nameで決める]
#   引数: [template_id: テンプレートID; payload: 読んだ元のJSON内容]
#   戻り値: [str | None: 表示名。値が文字列でなければNone]
# }
def display_name(template_id: str, payload: dict) -> str | None:
    if "テンプレート名" in payload and not isinstance(payload["テンプレート名"], str):
        return None
    return template_display_name(template_id, payload)


# {
#   責務: [_as_list: 値が一覧ならそのまま、それ以外は空の一覧として扱う（表示で型の違いに落ちないため）]
#   処理: [1: 一覧なら返す; 2: それ以外は空の一覧を返す]
#   引数: [value: 読んだ値]
#   戻り値: [list: 一覧、または空の一覧]
# }
def _as_list(value: object) -> list:
    return value if isinstance(value, list) else []


# {
#   責務: [describe_payload: テンプレートの内容を、表示用の要約（生の値のまま）にする]
#   処理: [1: リーグを名前・日付・上位リーグ・所属チーム数にする（チームIDは指定時だけ入れる）; 2: トーナメントを参加方式・対象・日・順位にする]
#   引数: [template_id: テンプレートID; payload: 読んだ元のJSON内容; include_teams: 所属チームIDを入れるか]
#   戻り値: [dict: テンプレートID・名前・リーグ・トーナメントを持つ要約]
# }
def describe_payload(template_id: str, payload: dict, *, include_teams: bool) -> dict:
    leagues = []
    for entry in _as_list(payload.get("リーグ一覧")):
        if not isinstance(entry, dict):
            continue
        teams = entry.get("所属チーム")
        teams = teams if isinstance(teams, list) else []
        key = league_rules.start_day_key(entry)
        row = {
            "リーグ名": entry.get("リーグ名"),
            "開幕日": entry.get(key) if key is not None else None,
            "最終節日": entry.get("最終節日"),
            "上位リーグ": entry.get("上位リーグ") or "",
            "所属チーム数": len(teams),
        }
        if include_teams:
            row["所属チーム"] = teams
        leagues.append(row)
    tournaments = []
    for entry in _as_list(payload.get("トーナメント一覧")):
        if not isinstance(entry, dict):
            continue
        tournaments.append(
            {
                "トーナメント名": entry.get("トーナメント名"),
                "参加方式": entry.get("参加方式"),
                "対象リーグ一覧": [source for source in league_rules.tournament_sources(entry) if source not in ("", None)],
                "開始希望日": entry.get("開始希望日"),
                "前年順位上限": entry.get("前年順位上限"),
            }
        )
    return {
        "テンプレートID": template_id,
        "テンプレート名": display_name(template_id, payload),
        "リーグ": leagues,
        "トーナメント": tournaments,
    }
