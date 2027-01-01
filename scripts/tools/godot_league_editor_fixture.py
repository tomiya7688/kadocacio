"""リーグ編集とテンプレートの読み書きのPython参照を、Godot検査用に一時フォルダで実行して書き出します。

Godotの検査は、この期待値の操作列を同じ順に実行し、戻り値・状態・書かれたファイルを照合します。
"""

from __future__ import annotations

import json
import shutil
import tempfile
import uuid
from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path
from unittest.mock import patch

from scripts.core.paths import PROJECT_ROOT, USER_LOG_DIR
from scripts.league import league_manager, league_templates
from scripts.league.league_manager import LeagueManager
from scripts.tools.godot_league_save_fixture import python_choice, team_payload
from scripts.tools.godot_team_oracle import assert_sources_unchanged, file_fingerprints

FIXTURE_ROOT = USER_LOG_DIR / "godot" / "league_editor"
SOURCES = (
    PROJECT_ROOT / "scripts" / "league" / "league_manager.py",
    PROJECT_ROOT / "scripts" / "league" / "league_templates.py",
)
FIXED_ID = "0123456789abcdef0123456789abcdef"
# Godot側でも同じ文言だけを個別に返し、それ以外の読込失敗は OTHER にそろえます。
KNOWN_MESSAGES = (
    "テンプレートIDが不正です",
    "テンプレートJSONの一番外側はオブジェクトにしてください",
    "テンプレート名が空です",
    "同じ名前のテンプレートが既にあります",
    "標準テンプレートは削除できません",
    "テンプレートが見つかりません",
)
BOM = "\ufeff"
SAVE_NAME = "テスト枠"


# {
#   責務: [league: 検査用のリーグ定義を作ります]
#   処理: [1: 競技の既定と同じキーで辞書を作ります]
#   引数: [name: リーグ名; members: 所属チームID一覧; upper: 上位リーグ名]
#   戻り値: [dict: リーグ定義]
# }
def league(name: str, members: list[str], upper: str = "") -> dict:
    return {
        "リーグ名": name,
        "表示色": "#4C83D1",
        "開幕日": 14,
        "最終節日": 330,
        "上位リーグ": upper,
        "所属チーム": members,
    }


# {
#   責務: [template: 検査用のテンプレート（competition_template形式）を作ります]
#   処理: [1: 名前と定義を入れます; 2: 大会は空にします]
#   引数: [template_id: テンプレートID; name: 名前; leagues: リーグ定義一覧]
#   戻り値: [dict: テンプレート]
# }
def template(template_id: str, name: str, leagues: list[dict]) -> dict:
    return {"テンプレートID": template_id, "テンプレート名": name, "リーグ一覧": leagues, "トーナメント一覧": []}


# {
#   責務: [teams: 検査用の合成チームを作ります]
#   処理: [1: 6チームの本体と、Python選択肢のIDを作ります]
#   引数: []
#   戻り値: [tuple[list[dict], list[str]]: チームの本体一覧とID一覧]
# }
def teams() -> tuple[list[dict], list[str]]:
    items = [{"source": f"synthetic/{number}.json", "payload": team_payload(number)} for number in range(6)]
    return items, [python_choice(item)["id"] for item in items]


# {
#   責務: [classify: 失敗を、Godot側と比べる分類に変えます]
#   処理: [1: 見つからないファイルは共通の文言にします; 2: 読込と形式の例外はOTHERにします; 3: 既知の文言だけを残します]
#   引数: [error: 例外]
#   戻り値: [str: 分類した文言]
# }
def classify(error: BaseException) -> str:
    if isinstance(error, FileNotFoundError):
        return "テンプレートが見つかりません"
    if isinstance(error, (json.JSONDecodeError, UnicodeDecodeError, OSError)):
        return "OTHER"
    message = str(error)
    return message if message in KNOWN_MESSAGES else "OTHER"


# {
#   責務: [isolated_files: 保存先とテンプレートの場所を一時フォルダへ差し替えます]
#   処理: [1: リーグの保存・状態・テンプレートの場所を差し替えます; 2: テンプレートIDの乱数を固定します]
#   引数: [folder: 一時フォルダ]
#   戻り値: [Iterator[None]: 差し替えの間だけ有効]
# }
@contextmanager
def isolated_files(folder: Path) -> Iterator[None]:
    replacements = {
        "LEAGUE_SAVE_DIR": folder / "saves",
        "LEAGUE_STATE_PATH": folder / "league_state.json",
        "LEAGUES_PATH": folder / "leagues.json",
        "LEAGUE_TEMPLATE_DIR": folder / "templates",
    }
    with (
        patch.multiple(league_manager, **replacements),
        patch("scripts.league.league_templates.uuid.uuid4", return_value=uuid.UUID(FIXED_ID)),
    ):
        yield


# {
#   責務: [snapshot: 既定テンプレートと個別テンプレートの中身を、書かれたままの文字列で集めます]
#   処理: [1: leagues.jsonを読みます; 2: templates直下の*.jsonを名前順に読みます; 3: セーブ（時刻を含む）は対象外にします]
#   引数: [folder: 一時フォルダ]
#   戻り値: [dict[str, str]: 相対パスと中身]
# }
def snapshot(folder: Path) -> dict[str, str]:
    files: dict[str, str] = {}
    default = folder / "leagues.json"
    if default.is_file():
        files["leagues.json"] = default.read_bytes().decode("utf-8")
    template_dir = folder / "templates"
    if template_dir.is_dir():
        for path in sorted(template_dir.glob("*.json")):
            files[f"templates/{path.name}"] = path.read_bytes().decode("utf-8")
    return files


# {
#   責務: [write_files: 初期のファイルを書きます]
#   処理: [1: 相対パスごとに親フォルダを作り、文字列をそのまま書きます]
#   引数: [folder: 一時フォルダ; files: 相対パスと中身]
#   戻り値: [None: ファイルを作ります]
# }
def write_files(folder: Path, files: dict[str, str]) -> None:
    for relative, text in files.items():
        target = folder / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(text.encode("utf-8"))


# {
#   責務: [state_of: 状態を、保存時刻を除いたセーブ辞書として返します]
#   処理: [1: _state_payloadを呼びます; 2: saved_atを除き、JSONの値に直します]
#   引数: [manager: LeagueManager]
#   戻り値: [dict: 比較用の状態]
# }
def state_of(manager: LeagueManager) -> dict:
    payload = json.loads(json.dumps(manager._state_payload(), ensure_ascii=False))
    payload.pop("saved_at", None)
    return payload


# {
#   責務: [_added: 追加系の操作を呼び、成功を空文字で返します]
#   処理: [1: 渡された追加関数を名前で呼びます; 2: 例外が出なければ空文字を返します]
#   引数: [call: add_league または add_tournament; name: 追加する名前]
#   戻り値: [String: 空文字（成功）]
# }
def _added(call, name: str) -> str:
    call(name)
    return ""


# {
#   責務: [_configure: 大会の設定を、指定された項目だけで呼びます]
#   処理: [1: 名前以外でNoneでない項目を集めます; 2: configure_tournamentへ渡します]
#   引数: [manager: 編集するLeagueManager; args: 操作の引数]
#   戻り値: [object: configure_tournamentの戻り値（文言または空）]
# }
def _configure(manager: LeagueManager, args: dict) -> object:
    options = {key: value for key, value in args.items() if key != "name" and value is not None}
    return manager.configure_tournament(args["name"], **options)


# {
#   責務: [_set_fixture_day: 指定の番号の試合の日を変えます]
#   処理: [1: 番号の試合IDを引きます（無い時は存在しないIDを使います）; 2: set_fixture_dayへ渡します]
#   引数: [manager: 編集するLeagueManager; args: indexとdayを持つ引数]
#   戻り値: [object: set_fixture_dayの戻り値]
# }
def _set_fixture_day(manager: LeagueManager, args: dict) -> object:
    index = args["index"]
    fixture_id = manager.fixtures[index]["id"] if index < len(manager.fixtures) else "missing"
    return manager.set_fixture_day(fixture_id, args["day"])


# {
#   責務: [_mark_played: 試験用に、指定の番号の試合を消化済みにします]
#   処理: [1: 試合の played を真にします]
#   引数: [manager: 対象のLeagueManager; args: indexを持つ引数]
#   戻り値: [String: 空文字]
# }
def _mark_played(manager: LeagueManager, args: dict) -> str:
    manager.fixtures[args["index"]]["played"] = True
    return ""


# {
#   責務: [EDITOR_OPS: 操作名からLeagueManagerの編集操作へ引数を渡す表です]
#   処理: [1: 各操作名に、引数の辞書を受けて結果を返す関数を対応させます]
#   補足: [試験専用の mark_played は、開幕後の場面を作るために状態へ印を付けます]
# }
EDITOR_OPS = {
    "add_league": lambda m, a: _added(m.add_league, a["name"]),
    "add_tournament": lambda m, a: _added(m.add_tournament, a["name"]),
    "delete_tournament": lambda m, a: m.delete_tournament(a["name"]),
    "rename_tournament": lambda m, a: m.rename_tournament(a["old"], a["new"]),
    "configure_tournament": _configure,
    "toggle_tournament_source": lambda m, a: m.toggle_tournament_source(a["tournament"], a["league"]),
    "assign_team": lambda m, a: m.assign_team_to_league(a["team"], a["league"]),
    "set_priority": lambda m, a: m.set_priority_league(a["team"], a["league"]),
    "rename_league": lambda m, a: m.rename_league(a["old"], a["new"]),
    "delete_league": lambda m, a: m.delete_league(a["name"]),
    "set_upper": lambda m, a: m.set_upper_league(a["league"], a["upper"]),
    "cycle_upper": lambda m, a: m.cycle_upper_league(a["league"], a["amount"]),
    "set_fixture_day": _set_fixture_day,
    "mark_played": _mark_played,
    "season_has_started": lambda m, a: m.season_has_started(),
}


# {
#   責務: [run_step: 1つの編集操作をLeagueManagerで実行し、戻り値（失敗は文言）を返します]
#   処理: [1: 操作名の関数を表から引きます; 2: 関数を実行します; 3: ValueErrorは文言に直します]
#   引数: [manager: 編集するLeagueManager; step: 操作名と引数]
#   戻り値: [object: 成功は空文字、失敗は文言。判定や一覧の操作は値そのもの]
# }
def run_step(manager: LeagueManager, step: dict) -> object:
    op = step["op"]
    handler = EDITOR_OPS.get(op)
    if handler is None:
        raise ValueError(f"未知の操作: {op}")
    try:
        return handler(manager, step.get("args", {}))
    except ValueError as error:
        return str(error)


# {
#   責務: [run_editor: 編集の操作列を実行し、操作ごとの結果・状態・保存回数・書かれたファイルを集めます]
#   処理: [1: 一時フォルダに初期状態を作ります; 2: 保存回数を数えながら操作を1つずつ実行します; 3: 各操作の結果を記録します]
#   引数: [scenario: 初期テンプレート・チーム・初期ファイル・操作列・セーブの有無を持つ辞書]
#   戻り値: [list[dict]: 操作ごとの記録]
# }
def run_editor(scenario: dict) -> list[dict]:
    records: list[dict] = []
    with tempfile.TemporaryDirectory() as temporary, isolated_files(Path(temporary)):
        folder = Path(temporary)
        write_files(folder, scenario["initial_files"])
        choices = [python_choice(item) for item in scenario["teams"]]
        manager = LeagueManager(choices, template_id=scenario["template_id"])
        manager.create_new_save(SAVE_NAME)
        if not scenario["save_path"]:
            manager.save_path = None
        counter = {"count": 0}
        original_save = manager.save

        def counted_save() -> None:
            counter["count"] += 1
            original_save()

        manager.save = counted_save
        for step in scenario["steps"]:
            counter["count"] = 0
            result = run_step(manager, step)
            records.append(
                {
                    "op": step["op"],
                    "result": result,
                    "state": state_of(manager),
                    "save_calls": counter["count"],
                    "files": snapshot(folder),
                }
            )
    return records


# {
#   責務: [run_template_ops: テンプレートの読み書き関数を一時フォルダで実行し、結果と書かれたファイルを集めます]
#   処理: [1: 初期ファイルを書きます; 2: 操作ごとに関数を呼び、失敗を分類します; 3: 結果とファイルを記録します]
#   引数: [initial_files: 初期ファイル; steps: 操作列]
#   戻り値: [list[dict]: 操作ごとの記録]
# }
def run_template_ops(initial_files: dict[str, str], steps: list[dict]) -> list[dict]:
    records: list[dict] = []
    with tempfile.TemporaryDirectory() as temporary, isolated_files(Path(temporary)):
        folder = Path(temporary)
        write_files(folder, initial_files)
        default_path = folder / "leagues.json"
        template_dir = folder / "templates"
        for step in steps:
            op = step["op"]
            args = step.get("args", {})
            result: object
            try:
                if op == "entries":
                    result = [
                        [entry["id"], entry["name"], entry["is_default"]]
                        for entry in league_templates.list_league_templates(default_path, template_dir)
                    ]
                elif op == "load":
                    loaded = league_templates.load_template_payload(args["id"], default_path, template_dir)
                    result = {"ok": True, "template": loaded}
                elif op == "load_competition":
                    result = league_manager.load_competition_template(args["id"])
                elif op == "create":
                    template_id = league_templates.create_league_template(
                        args["name"],
                        args["source"],
                        default_path,
                        template_dir,
                    )
                    result = {"ok": True, "id": template_id}
                elif op == "rename":
                    league_templates.rename_league_template(args["id"], args["name"], default_path, template_dir)
                    result = ""
                elif op == "delete":
                    league_templates.delete_league_template(args["id"], template_dir)
                    result = ""
                else:
                    raise ValueError(f"未知の操作: {op}")
            except (ValueError, OSError) as error:
                result = {"ok": False, "error": classify(error)} if op in {"load", "create"} else classify(error)
            records.append({"op": op, "args": args, "result": result, "files": snapshot(folder)})
    return records


# {
#   責務: [template_scenarios: テンプレートの読み書きの操作列と初期ファイルを作ります]
#   処理: [1: 壊れた・形式の違う・名前の無い・IDの違うファイルを並べます; 2: 正常系と不正系の操作を並べます]
#   引数: []
#   戻り値: [dict: 初期ファイルと操作列]
# }
def template_scenarios() -> dict:
    default = template("default", "標準テンプレート", [league("一部", []), league("二部", [])])
    ok = {"テンプレートID": "ok1", "テンプレート名": "テスト大会", "リーグ一覧": [league("甲", [])], "トーナメント一覧": []}
    initial = {
        "leagues.json": json.dumps(default, ensure_ascii=False, indent=2),
        "templates/ok1.json": json.dumps(ok, ensure_ascii=False, indent=2),
        "templates/broken.json": "{ 不正",
        "templates/arr.json": "[1, 2]",
        "templates/bom.json": BOM + json.dumps(ok, ensure_ascii=False, indent=2),
        "templates/noname.json": json.dumps(
            {"テンプレート名": "", "リーグ一覧": [], "トーナメント一覧": []}, ensure_ascii=False
        ),
        "templates/other.json": json.dumps(
            {"テンプレートID": "x y", "テンプレート名": "別", "リーグ一覧": [], "トーナメント一覧": []},
            ensure_ascii=False,
        ),
        "templates/default.json": json.dumps(
            {"テンプレートID": "default", "テンプレート名": "偽", "リーグ一覧": [], "トーナメント一覧": []},
            ensure_ascii=False,
        ),
        "templates/alpha.json": json.dumps(
            {"テンプレート名": "あ", "リーグ一覧": [], "トーナメント一覧": []}, ensure_ascii=False
        ),
        "templates/Beta.json": json.dumps(
            {"テンプレート名": "い", "リーグ一覧": [], "トーナメント一覧": []}, ensure_ascii=False
        ),
    }
    source = {"リーグ一覧": [league("複製", [])], "トーナメント一覧": []}
    steps = [
        {"op": "entries"},
        {"op": "load", "args": {"id": "ok1"}},
        {"op": "load", "args": {"id": ""}},
        {"op": "load", "args": {"id": "../ok1"}},
        {"op": "load", "args": {"id": "default!"}},
        {"op": "load", "args": {"id": "broken"}},
        {"op": "load", "args": {"id": "arr"}},
        {"op": "load", "args": {"id": "bom"}},
        {"op": "load", "args": {"id": "missing"}},
        {"op": "load", "args": {"id": "x y"}},
        {"op": "load_competition", "args": {"id": "broken"}},
        {"op": "load_competition", "args": {"id": "ok1"}},
        {"op": "load_competition", "args": {"id": "missing"}},
        {"op": "create", "args": {"name": "　新規　", "source": source}},
        {"op": "create", "args": {"name": "", "source": source}},
        {"op": "create", "args": {"name": "テスト大会", "source": source}},
        {"op": "create", "args": {"name": "あ" * 41, "source": source}},
        {"op": "rename", "args": {"id": "ok1", "name": "改名"}},
        {"op": "rename", "args": {"id": "ok1", "name": "標準テンプレート"}},
        {"op": "rename", "args": {"id": "ok1", "name": " "}},
        {"op": "rename", "args": {"id": "missing", "name": "x"}},
        {"op": "rename", "args": {"id": "default", "name": "標準改"}},
        {"op": "delete", "args": {"id": "default"}},
        {"op": "delete", "args": {"id": ""}},
        {"op": "delete", "args": {"id": "missing"}},
        {"op": "delete", "args": {"id": "ok1"}},
        {"op": "entries"},
    ]
    return {"initial_files": initial, "steps": steps}


# {
#   責務: [editor_scenarios: 編集操作の列を、開幕前・開幕後・別テンプレート・セーブ無しの場面ごとに作ります]
#   処理: [1: 6チームの2リーグのテンプレートを作ります; 2: 場面ごとに操作列を並べます]
#   引数: [items: チームの本体一覧; ids: チームIDの一覧]
#   戻り値: [list[dict]: 場面ごとの初期状態と操作列]
# }
def editor_scenarios(items: list[dict], ids: list[str]) -> list[dict]:
    base = [league("一部", ids[:4]), league("二部", ids[4:])]
    default_text = json.dumps(template("default", "標準テンプレート", base), ensure_ascii=False, indent=2)
    other = template("t1", "テスト大会", [league("甲", ids[:3]), league("乙", ids[3:])])
    single = template("default", "標準テンプレート", [league("唯一", ids)])
    before_start = [
        {"op": "add_league", "args": {"name": "三部"}},
        {"op": "add_league", "args": {"name": ""}},
        {"op": "add_league", "args": {"name": "  "}},
        {"op": "add_league", "args": {"name": "a|b"}},
        {"op": "add_league", "args": {"name": "一部"}},
        {"op": "add_league", "args": {"name": "一" * 30 + "|y"}},
        {"op": "add_tournament", "args": {"name": "杯"}},
        {"op": "add_tournament", "args": {"name": "杯"}},
        {"op": "add_tournament", "args": {"name": ""}},
        {"op": "add_tournament", "args": {"name": "一部"}},
        {"op": "add_tournament", "args": {"name": "a|b"}},
        {"op": "configure_tournament", "args": {"name": "杯", "source_league": "一部"}},
        {"op": "configure_tournament", "args": {"name": "杯", "source_league": "無"}},
        {"op": "configure_tournament", "args": {"name": "杯", "source_leagues": ["二部", "一部"]}},
        {"op": "configure_tournament", "args": {"name": "杯", "source_leagues": ["無"]}},
        {"op": "configure_tournament", "args": {"name": "杯", "participation": "前年順位", "rank_limit": 0}},
        {"op": "configure_tournament", "args": {"name": "杯", "participation": "不正", "rank_limit": 5}},
        {"op": "configure_tournament", "args": {"name": "杯", "preferred_day": 1000000}},
        {"op": "configure_tournament", "args": {"name": "杯", "rank_limit": 5, "preferred_day": 3}},
        {"op": "configure_tournament", "args": {"name": "無"}},
        {"op": "toggle_tournament_source", "args": {"tournament": "杯", "league": "二部"}},
        {"op": "toggle_tournament_source", "args": {"tournament": "杯", "league": "二部"}},
        {"op": "toggle_tournament_source", "args": {"tournament": "杯", "league": "無"}},
        {"op": "toggle_tournament_source", "args": {"tournament": "杯", "league": "一部"}},
        {"op": "assign_team", "args": {"team": ids[0], "league": "三部"}},
        {"op": "assign_team", "args": {"team": ids[0], "league": "三部"}},
        {"op": "assign_team", "args": {"team": ids[1], "league": ""}},
        {"op": "assign_team", "args": {"team": "team:none", "league": "一部"}},
        {"op": "assign_team", "args": {"team": ids[2], "league": "無"}},
        {"op": "assign_team", "args": {"team": ids[3], "league": "二部"}},
        {"op": "assign_team", "args": {"team": ids[3], "league": "一部"}},
        {"op": "set_priority", "args": {"team": ids[3], "league": "一部"}},
        {"op": "set_priority", "args": {"team": ids[0], "league": "一部"}},
        {"op": "set_priority", "args": {"team": ids[0], "league": "三部"}},
        {"op": "rename_league", "args": {"old": "三部", "new": "参"}},
        {"op": "rename_league", "args": {"old": "一部", "new": "二部"}},
        {"op": "rename_league", "args": {"old": "無", "new": "x"}},
        {"op": "rename_league", "args": {"old": "一部", "new": ""}},
        {"op": "rename_league", "args": {"old": "一部", "new": "a|b"}},
        {"op": "rename_league", "args": {"old": "一部", "new": "一部"}},
        {"op": "set_upper", "args": {"league": "二部", "upper": "一部"}},
        {"op": "set_upper", "args": {"league": "一部", "upper": "二部"}},
        {"op": "set_upper", "args": {"league": "一部", "upper": "一部"}},
        {"op": "set_upper", "args": {"league": "一部", "upper": "無"}},
        {"op": "set_upper", "args": {"league": "無", "upper": ""}},
        {"op": "cycle_upper", "args": {"league": "二部", "amount": 1}},
        {"op": "cycle_upper", "args": {"league": "参", "amount": -1}},
        {"op": "set_fixture_day", "args": {"index": 0, "day": 5}},
        {"op": "set_fixture_day", "args": {"index": 0, "day": 9999}},
        {"op": "set_fixture_day", "args": {"index": 99999, "day": 9}},
        {"op": "delete_league", "args": {"name": "参"}},
        {"op": "delete_league", "args": {"name": "無"}},
        {"op": "delete_league", "args": {"name": "二部"}},
        {"op": "delete_league", "args": {"name": "一部"}},
        {"op": "delete_tournament", "args": {"name": "杯"}},
        {"op": "delete_tournament", "args": {"name": "杯"}},
        {"op": "season_has_started"},
    ]
    after_start = [
        {"op": "mark_played", "args": {"index": 0}},
        {"op": "season_has_started"},
        {"op": "add_league", "args": {"name": "新"}},
        {"op": "add_tournament", "args": {"name": "新杯"}},
        {"op": "delete_tournament", "args": {"name": "杯"}},
        {"op": "rename_tournament", "args": {"old": "杯", "new": "改杯"}},
        {"op": "configure_tournament", "args": {"name": "杯", "rank_limit": 3}},
        {"op": "toggle_tournament_source", "args": {"tournament": "杯", "league": "一部"}},
        {"op": "assign_team", "args": {"team": ids[0], "league": "二部"}},
        {"op": "set_priority", "args": {"team": ids[0], "league": "一部"}},
        {"op": "rename_league", "args": {"old": "一部", "new": "改"}},
        {"op": "delete_league", "args": {"name": "一部"}},
        {"op": "set_upper", "args": {"league": "二部", "upper": "一部"}},
        {"op": "cycle_upper", "args": {"league": "二部", "amount": 1}},
        {"op": "set_fixture_day", "args": {"index": 0, "day": 9}},
        {"op": "set_fixture_day", "args": {"index": 1, "day": 9}},
    ]
    other_steps = [
        {"op": "add_league", "args": {"name": "新"}},
        {"op": "rename_league", "args": {"old": "甲", "new": "丙"}},
        {"op": "assign_team", "args": {"team": ids[5], "league": "甲"}},
        {"op": "delete_league", "args": {"name": "乙"}},
        {"op": "delete_league", "args": {"name": "丙"}},
    ]
    single_steps = [
        {"op": "delete_league", "args": {"name": "唯一"}},
        {"op": "add_league", "args": {"name": "次"}},
        {"op": "delete_league", "args": {"name": "唯一"}},
    ]
    no_save_steps = [
        {"op": "assign_team", "args": {"team": ids[0], "league": "二部"}},
        {"op": "set_priority", "args": {"team": ids[0], "league": "二部"}},
    ]
    initial = {"leagues.json": default_text}
    return [
        {
            "name": "before_start",
            "template_id": "default",
            "default": base,
            "initial_files": initial,
            "save_path": True,
            "steps": before_start,
        },
        {
            "name": "after_start",
            "template_id": "default",
            "default": base,
            "initial_files": initial,
            "save_path": True,
            "steps": after_start,
        },
        {
            "name": "other_template",
            "template_id": "t1",
            "default": base,
            "initial_files": {
                "leagues.json": default_text,
                "templates/t1.json": json.dumps(other, ensure_ascii=False, indent=2),
            },
            "save_path": True,
            "steps": other_steps,
        },
        {
            "name": "single_league",
            "template_id": "default",
            "default": single["リーグ一覧"],
            "initial_files": {"leagues.json": json.dumps(single, ensure_ascii=False, indent=2)},
            "save_path": True,
            "steps": single_steps,
        },
        {
            "name": "no_save_path",
            "template_id": "default",
            "default": base,
            "initial_files": initial,
            "save_path": False,
            "steps": no_save_steps,
        },
    ]


# {
#   責務: [fixture_document: 検査用の全期待値を作ります]
#   処理: [1: 合成チームを作ります; 2: テンプレートの操作列を実行します; 3: 編集の場面ごとに実行します]
#   引数: []
#   戻り値: [dict: 期待値]
# }
def fixture_document() -> dict:
    items, ids = teams()
    templates = template_scenarios()
    scenarios = []
    for scenario in editor_scenarios(items, ids):
        scenario_input = {
            "name": scenario["name"],
            "template_id": scenario["template_id"],
            "default_template": template("default", "標準テンプレート", scenario["default"]),
            "initial_files": scenario["initial_files"],
            "teams": items,
            "save_path": scenario["save_path"],
            "steps": scenario["steps"],
        }
        scenario_input["records"] = run_editor(scenario_input)
        scenarios.append(scenario_input)
    return {
        "teams": items,
        "template_ops": {
            "initial_files": templates["initial_files"],
            "steps": templates["steps"],
            "records": run_template_ops(templates["initial_files"], templates["steps"]),
        },
        "scenarios": scenarios,
    }


# {
#   責務: [write_fixture: 期待値を書き出し、Python参照の原本が変わっていないことを確かめます]
#   処理: [1: 原本の指紋を取ります; 2: 期待値をJSONにします; 3: 原本が変わっていれば失敗にします]
#   引数: []
#   戻り値: [tuple[Path, dict[str, str]]: 期待値のパスと原本の指紋]
# }
def write_fixture() -> tuple[Path, dict[str, str]]:
    before = file_fingerprints(list(SOURCES))
    try:
        FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
        shutil.rmtree(FIXTURE_ROOT / "godot_editor", ignore_errors=True)
        output = FIXTURE_ROOT / "oracle.json"
        output.write_text(json.dumps(fixture_document(), ensure_ascii=False) + "\n", encoding="utf-8")
        return output, before
    finally:
        assert_sources_unchanged(before)


__all__ = ("FIXTURE_ROOT", "fixture_document", "write_fixture")
