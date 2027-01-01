"""リーグのセーブ処理（移行・適用・一覧・新規作成）のPython参照を、Godot検査用に一時フォルダで実行して書き出します。実セーブとteamsは読みません。"""

from __future__ import annotations

import json
import shutil
import tempfile
from collections.abc import Iterator
from contextlib import contextmanager
from copy import deepcopy
from pathlib import Path
from unittest.mock import patch

from scripts.core.paths import PROJECT_ROOT, USER_LOG_DIR
from scripts.league import league_manager
from scripts.league.league_manager import LeagueManager
from scripts.league.save_migrations import migrate_save_payload
from scripts.team.team_data import team_choice_from_payload, team_choice_from_snapshot, team_snapshot_from_choice
from scripts.tools.godot_team_oracle import assert_sources_unchanged, file_fingerprints

FIXTURE_ROOT = USER_LOG_DIR / "godot" / "league_save"
LEGACY_STATE_PATH = PROJECT_ROOT / "league_state.json"
SOURCES = (PROJECT_ROOT / "scripts" / "league" / "league_manager.py", LEGACY_STATE_PATH)
STALE_ID = "json:old/移動前.json"
EXTRA_KEYS = {"未知の項目": {"値": [1, 2.5, "三"]}, "future_note": "保持"}
NAME_CASES = (
    "テスト枠",
    "　全角空白の前後　",
    ' a/b\\c:d*e?f"g<h>i|j ',
    "x" * 60,
    " .hidden. ",
    "...",
    "",
    "a\x01b\tc",
    "ab" + "\U0001f600" * 50,
)


# {
#   責務: [template_payload: 検査に使う合成のリーグ定義とトーナメントを作ります]
#   処理: [1: リーグごとの所属IDから定義を作ります; 2: 先頭リーグのトーナメントを加えます]
#   引数: [members: リーグ名から所属チームID一覧への辞書]
#   戻り値: [dict: competition_template形式]
# }
def template_payload(members: dict[str, list[str]]) -> dict:
    names = list(members)
    leagues = [
        {
            "リーグ名": name,
            "表示色": "#D8A945",
            "開幕日": 14,
            "最終節日": 330,
            "上位リーグ": names[index - 1] if index else "",
            "所属チーム": list(members[name]),
        }
        for index, name in enumerate(names)
    ]
    cup = {
        "トーナメント名": "杯",
        "表示色": "#D87C3F",
        "参加方式": "リーグ全体",
        "対象リーグ": names[0],
        "対象リーグ一覧": [names[0]],
        "前年順位上限": 4,
        "開始希望日": 40,
    }
    return {
        "テンプレートID": "synthetic",
        "テンプレート名": "合成テンプレート",
        "リーグ一覧": leagues,
        "トーナメント一覧": [cup],
    }


# {
#   責務: [team_payload: 合成のチームJSONを作ります]
#   処理: [1: 8人の選手と情報を作ります; 2: 偶数番は現行スケール、奇数番は旧スケールにします]
#   引数: [number: チーム番号; team_id: 永続ID（空ならパス由来）]
#   戻り値: [dict: チームJSON]
# }
def team_payload(number: int, team_id: str = "") -> dict:
    positions = [(8, 11), (3, 9), (12, 9), (5, 6), (10, 6), (4, 2), (11, 2), (0, 0)]
    players = [
        {
            "名前": f"選手{number}-{index}",
            "背番号": index + 1,
            "ポジションX": x,
            "ポジションY": y,
            "シュート力": 300 + number * 10 + index,
            "独自項目": "消えません",
        }
        for index, (x, y) in enumerate(positions)
    ]
    payload = {
        "選手一覧": players,
        "チーム情報": {
            "チーム名": f"合成{number}",
            "チームの略称": "" if number % 2 else f"合{number}",
            "戦術": "攻撃的",
            "チームカラー": "#3366CC",
            "監督名": "監督",
            "インテリジェンス": 700,
            "戦術への忠実さ": 62.5,
        },
    }
    if number % 2 == 0:
        payload["能力値スケール"] = {"バージョン": 2, "最小": 0, "最大": 5500}
    if team_id:
        payload["チームID"] = team_id
    return payload


# {
#   責務: [python_choice: 本番のチーム一覧と同じ項目を持つ選択肢を作ります]
#   処理: [1: payloadを変換します; 2: ID・別名・種類・略称を本番と同じ規則で付けます]
#   引数: [team: payload・source・legacy_idsを持つ辞書]
#   戻り値: [dict: 選択肢]
# }
def python_choice(team: dict) -> dict:
    choice = team_choice_from_payload(deepcopy(team["payload"]), team["source"])
    path_id = f"json:{team['source']}"
    team_id = team["payload"].get("チームID", path_id)
    choice.update(
        {
            "id": team_id,
            "legacy_ids": [path_id] if team_id != path_id else [],
            "kind": "JSON",
            "short": choice["short"] or choice["name"][:3],
        }
    )
    return choice


# {
#   責務: [isolated: LeagueManagerの保存先と定義の読み書きを一時フォルダと合成定義へ差し替えます]
#   処理: [1: モジュールの定数と関数を差し替えます; 2: 終了時に元へ戻します]
#   引数: [folder: 一時フォルダ; template: 合成テンプレート]
#   戻り値: [Iterator[Path]: セーブ置き場]
# }
@contextmanager
def isolated(folder: Path, template: dict) -> Iterator[Path]:
    replacements = {
        "LEAGUE_SAVE_DIR": folder / "saves",
        "LEAGUE_STATE_PATH": folder / "league_state.json",
        "LEAGUES_PATH": folder / "leagues.json",
        "LEAGUE_TEMPLATE_DIR": folder / "templates",
        "load_competition_template": lambda _template_id: deepcopy(template),
        "save_competition_definitions": lambda *_args, **_kwargs: None,
    }
    with patch.multiple(league_manager, **replacements):
        yield folder / "saves"


# {
#   責務: [read_saved: 保存された辞書を、日時を除いて読みます]
#   処理: [1: JSONを読みます; 2: saved_atを除きます]
#   引数: [path: セーブ]
#   戻り値: [dict: 比較用の辞書]
# }
def read_saved(path: Path) -> dict:
    payload = json.loads(path.read_text(encoding="utf-8-sig"))
    payload.pop("saved_at", None)
    return payload


# {
#   責務: [format_cases: 形式の判定と移行の期待値を作ります]
#   処理: [1: 正常と異常の入力ごとに参照を実行します; 2: 成否と版と失敗文を記録します]
#   引数: []
#   戻り値: [list[dict]: 入力と期待値]
# }
def format_cases() -> list[dict]:
    inputs = [
        {},
        {"format_version": 0, "year": 3},
        {"format_version": 1},
        {"format_version": 2},
        {"format_version": -1},
        {"format_version": True},
        {"format_version": "1"},
        {"format_version": None},
        {"format_version": 1.5},
        {"fixtures": {}},
        {"last_results": None},
        {"history": "x"},
        {"league_memberships": []},
        {"league_participations": 1},
        {"team_signature": None},
        {"チームスナップショット": []},
        {"tournament_progress": []},
        [],
        "text",
        None,
    ]
    cases = []
    for value in inputs:
        try:
            migrated, version = migrate_save_payload(value)
            cases.append({"input": value, "ok": True, "version": version, "payload": migrated, "error": ""})
        except ValueError as error:
            cases.append({"input": value, "ok": False, "version": -1, "payload": {}, "error": str(error)})
    return cases


# {
#   責務: [apply_case: 一つの値について、参照の状態適用の結果を求めます]
#   処理: [1: 副作用のない空の管理クラスへ適用します; 2: 状態を書き出し形式で返し、例外は失敗にします]
#   引数: [payload: セーブ辞書; template: 既定のテンプレート]
#   戻り値: [dict: ok と expected]
# }
def apply_case(payload: dict, template: dict) -> dict:
    manager = LeagueManager.__new__(LeagueManager)
    manager.template_id = template["テンプレートID"]
    manager.template_name = template["テンプレート名"]
    manager.definitions = deepcopy(template["リーグ一覧"])
    manager.tournaments = deepcopy(template["トーナメント一覧"])
    manager.save_name = "元の名前"
    manager.team_snapshots = {}
    try:
        migrated, _version = migrate_save_payload(payload)
        manager._apply_state(migrated)
    except (ValueError, TypeError, OverflowError):
        return {"input": payload, "ok": False, "expected": {}}
    manager._update_team_snapshots = lambda: None
    expected = manager._state_payload()
    expected.pop("saved_at")
    return {"input": payload, "ok": True, "expected": deepcopy(expected)}


# {
#   責務: [apply_cases: 型と丸めの境界を含む適用の期待値を作ります]
#   処理: [1: 項目ごとの値を並べて参照を実行します]
#   引数: [template: 既定のテンプレート]
#   戻り値: [list[dict]: 入力と期待値]
# }
def apply_cases(template: dict) -> list[dict]:
    variants: dict[str, list] = {
        "year": ["3", " 4 ", 2.9, True, 0, -5, "x", "2.5", None, []],
        "day": [400, -1, "20.5", 12.9, "nan", True, "x", None],
        "schedule_version": ["5", 4.5, "a", None],
        "selected_leagues": ["AB", {"x": 1}, ["b", "a", "a", 3], 3],
        "save_name": [5, None, True],
        "watch_fixture_id": [None, 7],
        "history": [[1, {"year": 1}, "x"]],
        "last_results": [[None, {"day": 1}]],
        "tournament_progress": [[], {"杯": {"round": 1}}],
        "season_standings_snapshot": ["x", {"A": [{"name": "a"}]}],
        "promotion_events": [[{"promoted": True}, 2]],
        "competition_template": [
            [],
            {},
            {"リーグ一覧": []},
            {"リーグ一覧": "x"},
            {"リーグ一覧": [{"リーグ名": "保存"}]},
            {"テンプレートID": "s", "テンプレート名": "n", "リーグ一覧": [{"リーグ名": "保存"}], "トーナメント一覧": "x"},
        ],
    }
    return [apply_case({key: value}, template) for key, values in variants.items() for value in values]


# {
#   責務: [snapshot_cases: 復元の可否を比べる不正なスナップショットを作ります]
#   処理: [1: 正常な一件を崩した入力を並べます; 2: 参照の可否を記録します]
#   引数: []
#   戻り値: [list[dict]: snapshot・python_ok・godot_ok]
# }
def snapshot_cases() -> list[dict]:
    valid = {"チームID": "team:a", "元ファイル": "", "データ": team_payload(2)}
    broken = [deepcopy(valid) for _ in range(5)]
    broken[0]["チームID"] = " "
    broken[1]["データ"] = []
    broken[2]["データ"]["選手一覧"] = broken[2]["データ"]["選手一覧"][:3]
    broken[3]["データ"]["チーム情報"]["戦術"] = "不明"
    broken[4]["データ"]["チーム情報"]["ゾーン手前"] = 9
    # データ内の不正なチームIDは、参照は受け付け、Godotの入力検証は拒否します。
    stricter = deepcopy(valid)
    stricter["データ"]["チームID"] = "bad id"
    cases = []
    for value in [valid, "x", *broken, stricter]:
        python_ok = team_choice_from_snapshot(value) is not None
        cases.append({"snapshot": value, "python_ok": python_ok, "godot_ok": python_ok and value is not stricter})
    return cases


# {
#   責務: [legacy_scenario: リポジトリの旧セーブの複製を、参照で読み込んで保存した結果を求めます]
#   処理: [1: 旧セーブが参照するIDの合成チームを作ります; 2: 一時フォルダで参照を実行します; 3: 保存結果とバックアップ名を返します]
#   引数: []
#   戻り値: [dict: 入力と期待値]
# }
def legacy_scenario() -> dict:
    legacy = json.loads(LEGACY_STATE_PATH.read_text(encoding="utf-8-sig"))
    members: dict[str, list[str]] = {}
    for match in legacy["fixtures"]:
        for key in ("home_id", "away_id"):
            entries = members.setdefault(match["league"], [])
            if match[key] not in entries:
                entries.append(match[key])
    ids = sorted({team_id for entries in members.values() for team_id in entries})
    teams = [{"source": team_id.removeprefix("json:"), "payload": team_payload(index)} for index, team_id in enumerate(ids)]
    template = template_payload(members)
    with tempfile.TemporaryDirectory() as temporary, isolated(Path(temporary), template) as saves:
        shutil.copyfile(LEGACY_STATE_PATH, Path(temporary) / "league_state.json")
        LeagueManager([python_choice(team) for team in teams])
        expected = read_saved(saves / "自動セーブ.json")
        backups = sorted(path.name for path in saves.glob("*.bak"))
    return {"template": template, "teams": teams, "expected": expected, "backups": backups}


# {
#   責務: [season_scenario: 新規作成と、旧ID・保存能力・未知項目を持つセーブの読込の期待値を作ります]
#   処理: [1: 参照で新規枠を作ります; 2: 履歴・旧ID・未知項目を加えた入力を作ります; 3: 参照で読み込んだ結果を求めます]
#   引数: []
#   戻り値: [dict: 入力と期待値]
# }
def season_scenario() -> dict:
    teams = [
        {"source": f"synthetic/{number}.json", "payload": team_payload(number, "team:moved" if number == 0 else "")}
        for number in range(6)
    ]
    ids = [python_choice(team)["id"] for team in teams]
    template = template_payload({"一部": ids[:4], "二部": ids[4:]})
    with tempfile.TemporaryDirectory() as temporary, isolated(Path(temporary), template) as saves:
        manager = LeagueManager([python_choice(team) for team in teams])
        created = manager.create_new_save("　テスト枠　")
        new_expected = read_saved(created)
        # 参照が書いた字面（50.0や鍵の順）のままGodotが読めることを確かめるために持ちます。
        new_text = created.read_text(encoding="utf-8")
        source = deepcopy(new_expected)
        source = json.loads(json.dumps(source, ensure_ascii=False).replace("team:moved", STALE_ID))
        del source["チームスナップショット"][STALE_ID]
        source["format_version"] = 1
        source["history"] = [{"year": 1, "champions": {"一部": "合成1"}, "results": [{"home_id": STALE_ID}]}]
        source["year"] = 2
        source["チームスナップショット"][ids[1]]["データ"]["選手一覧"][0]["シュート力"] = 4321
        choices = [python_choice(team) for team in teams]
        choices[0]["legacy_ids"].append(STALE_ID)
        # 旧IDの置換は一覧の診断を通らない起動時の読込で行われるため、自動セーブとして読みます。
        (saves / "自動セーブ.json").write_text(json.dumps(source, ensure_ascii=False), encoding="utf-8")
        loader = LeagueManager(choices)
        if loader.last_load_error:
            raise ValueError(f"reference load failed: {loader.last_load_error}")
        loaded_expected = read_saved(saves / "自動セーブ.json")
    return {
        "template": template,
        "teams": teams,
        "stale_id": STALE_ID,
        "created_name": created.name,
        "new_expected": new_expected,
        "new_text": new_text,
        "source": source | EXTRA_KEYS,
        "extra_keys": EXTRA_KEYS,
        "loaded_expected": loaded_expected,
    }


# {
#   責務: [listing_scenario: 壊れた枠を含む一覧の期待値を作ります]
#   処理: [1: 枠のファイルを一時フォルダへ書きます; 2: 参照の一覧を求めます]
#   引数: [season: season_scenarioの結果]
#   戻り値: [dict: ファイル内容と期待値]
# }
def listing_scenario(season: dict) -> dict:
    good = season["new_expected"]
    duplicate = deepcopy(good)
    duplicate["fixtures"].append(deepcopy(duplicate["fixtures"][0]))
    duplicate["fixtures"].append(3)
    unknown = deepcopy(good)
    unknown["fixtures"][0]["home_id"] = "team:none"
    unknown["league_memberships"]["team:gone"] = "一部"
    snapshot = deepcopy(good)
    snapshot["チームスナップショット"]["team:x"] = {"チームID": "team:y"}
    files = {
        "正常.json": json.dumps(good, ensure_ascii=False),
        "壊れ.json": "{broken",
        "未来.json": json.dumps({"format_version": 9}),
        "配列.json": "[]",
        "重複.json": json.dumps(duplicate, ensure_ascii=False),
        "不明.json": json.dumps(unknown, ensure_ascii=False),
        "復元不可.json": json.dumps(snapshot, ensure_ascii=False),
    }
    with tempfile.TemporaryDirectory() as temporary, isolated(Path(temporary), season["template"]) as saves:
        manager = LeagueManager([python_choice(team) for team in season["teams"]], load_state=False)
        for name, text in files.items():
            (saves / name).write_text(text, encoding="utf-8")
        expected = {
            item["file_name"]: {key: item[key] for key in ("name", "year", "day", "template_name", "errors", "loadable")}
            for item in manager.list_saves()
        }
    return {"files": files, "expected": expected}


# {
#   責務: [fixture_document: Godot検査へ渡す全ての期待値をまとめます]
#   処理: [1: 各ケースと場面を作ります]
#   引数: []
#   戻り値: [dict: JSON互換の期待値]
# }
def fixture_document() -> dict:
    default = template_payload({"A": [], "B": []})
    season = season_scenario()
    teams = season["teams"]
    return {
        "default_template": default,
        "format_cases": format_cases(),
        "apply_cases": apply_cases(default),
        "name_cases": [{"name": name, "stem": LeagueManager._safe_save_stem(name)} for name in NAME_CASES],
        "snapshots": [team_snapshot_from_choice(python_choice(team)) for team in teams],
        "snapshot_cases": snapshot_cases(),
        "legacy": legacy_scenario(),
        "season": season,
        "listing": listing_scenario(season),
    }


# {
#   責務: [verify_godot_saves: Godotが書いたセーブをPythonで読み、内容が保たれるかを確かめます]
#   処理: [1: 一時フォルダへ複製して参照で読み込みます; 2: 読込の失敗と、再保存で変わる項目を集めます]
#   引数: [folder: Godotが書いたセーブのフォルダ; document: fixture_documentの結果]
#   戻り値: [list[str]: 問題の説明（空なら一致）]
# }
def verify_godot_saves(folder: Path, document: dict) -> list[str]:
    scenarios = {"legacy": document["legacy"], "new": document["season"], "loaded": document["season"]}
    problems: list[str] = []
    for name, scenario in scenarios.items():
        source = folder / f"{name}.json"
        if not source.is_file():
            problems.append(f"{name}: Godotの保存がありません")
            continue
        with tempfile.TemporaryDirectory() as temporary, isolated(Path(temporary), scenario["template"]) as saves:
            manager = LeagueManager([python_choice(team) for team in scenario["teams"]], load_state=False)
            shutil.copyfile(source, saves / source.name)
            errors = manager.load_save(source.name)
            if errors:
                problems.append(f"{name}: {errors}")
                continue
            before = read_saved(source)
            after = read_saved(saves / source.name)
            problems.extend(
                f"{name}: {key} が変わりました"
                for key in after
                if key != "チームスナップショット" and before.get(key) != after[key]
            )
            if set(before["チームスナップショット"]) != set(after["チームスナップショット"]):
                problems.append(f"{name}: チームスナップショットの対象が変わりました")
    return problems


# {
#   責務: [write_fixture: 期待値を隔離フォルダへ書き、原本の不変を確かめます]
#   処理: [1: 原本の指紋を取ります; 2: 前回の出力を消して書き出します]
#   引数: []
#   戻り値: [tuple: 期待値のパスと原本の指紋]
# }
def write_fixture() -> tuple[Path, dict[str, str]]:
    before = file_fingerprints(list(SOURCES))
    try:
        FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
        shutil.rmtree(FIXTURE_ROOT / "godot_saves", ignore_errors=True)
        output = FIXTURE_ROOT / "oracle.json"
        output.write_text(json.dumps(fixture_document(), ensure_ascii=False) + "\n", encoding="utf-8")
        return output, before
    finally:
        assert_sources_unchanged(before)


__all__ = ("FIXTURE_ROOT", "fixture_document", "verify_godot_saves", "write_fixture")
