"""オート進行の観戦の選択と指定チームを、Python版の実コードで求めてGodot検査用のfixtureに書き出します。"""

from __future__ import annotations

import json
from pathlib import Path
from types import SimpleNamespace
from typing import Any

from scripts.app.game_app import Game
from scripts.core.paths import PROJECT_ROOT, USER_LOG_DIR
from scripts.core.settings import SPEED_OPTIONS
from scripts.league.league_auto_progress import (
    WATCH_MODE_LABELS,
    WATCH_MODES,
    LeagueAutoProgressConfig,
    choose_auto_watch_fixture,
)
from scripts.league.league_manager import LeagueManager
from scripts.tools.godot_team_oracle import file_fingerprints

FIXTURE_ROOT = USER_LOG_DIR / "godot" / "league_auto"
SOURCES = (
    PROJECT_ROOT / "scripts" / "league" / "league_auto_progress.py",
    PROJECT_ROOT / "scripts" / "app" / "game_app.py",
    PROJECT_ROOT / "scripts" / "league" / "league_manager.py",
)


# {
#   責務: [RecordingRng: 渡された候補を控え、決めた番号の候補を返す乱数の代用品です]
#   フィールド: [index: 返す番号; seen: 直近に渡された候補の試合ID]
# }
class RecordingRng:
    # {
    #   責務: [__init__: 返す番号を設定します]
    #   処理: [1: 番号を保持し、控えを空にします]
    #   引数: [index: 返す番号]
    #   戻り値: [None: 属性を設定します]
    # }
    def __init__(self, index: int) -> None:
        self.index = index
        self.seen: list[str] = []

    # {
    #   責務: [choice: 候補を控えて1件返します]
    #   処理: [1: 候補のIDを控え、番号を件数で割った余りの候補を返します]
    #   引数: [sequence: 候補の試合]
    #   戻り値: [dict: 選んだ試合]
    # }
    def choice(self, sequence: list[dict]) -> dict:
        self.seen = [str(item["id"]) for item in sequence]
        return sequence[self.index % len(sequence)]


# {
#   責務: [match_row: 観戦の選択に使う試合の辞書を作ります]
#   処理: [1: ID・両チーム・消化・大会の種類を入れます]
#   引数: [fid: 試合ID; home: ホームのID; away: アウェイのID; played: 消化済みか; league: リーグ名; kind: 種類; tournament: 大会名]
#   戻り値: [dict: 試合の辞書]
# }
def match_row(
    fid: str, home: str, away: str, played: bool = False, league: str = "A", kind: str = "REGULAR", tournament: str = ""
) -> dict:
    return {
        "id": fid,
        "home_id": home,
        "away_id": away,
        "played": played,
        "league": league,
        "fixture_type": kind,
        "tournament": tournament,
    }


# {
#   責務: [choice_cases: 観戦の方法・指定チーム・速さ・乱数の番号の組み合わせを、Python版の選択で求めます]
#   処理: [1: 消化済み・指定外・空の一覧・未知の方法と速さを含む場合を作ります; 2: 正規化後の設定・候補・選んだ試合を控えます]
#   引数: []
#   戻り値: [list[dict]: 照合の場合の一覧]
# }
def choice_cases() -> list[dict]:
    fixtures = [
        match_row("m1", "a", "b"),
        match_row("m2", "c", "d"),
        match_row("m3", "d", "a", True),
        match_row("m4", "b", "c"),
    ]
    lists = {"mixed": fixtures, "empty": [], "all_played": [match_row("p1", "a", "b", True)]}
    cases = []
    for name, rows in lists.items():
        for mode in (*WATCH_MODES, "BROKEN"):
            for focus in ("", "a", "d", "ghost"):
                for index in (0, 1, 5):
                    config = LeagueAutoProgressConfig(watch_mode=mode, speed_multiplier=3, focus_team_id=focus)
                    rng = RecordingRng(index)
                    chosen = choose_auto_watch_fixture(rows, config, rng)
                    cases.append(
                        {
                            "list": name,
                            "fixtures": rows,
                            "mode": mode,
                            "focus": focus,
                            "index": index,
                            "candidates": rng.seen,
                            "chosen": "" if chosen is None else chosen["id"],
                            "normalized_mode": config.watch_mode,
                        }
                    )
    return cases


# {
#   責務: [speed_cases: 速さの正規化をPython版で求めます]
#   処理: [1: 選べる値と範囲外の値を正規化します]
#   引数: []
#   戻り値: [list[dict]: 入力と結果]
# }
def speed_cases() -> list[dict]:
    cases = []
    for speed in (*SPEED_OPTIONS, 0, 4, 7, 1000, -1):
        config = LeagueAutoProgressConfig(speed_multiplier=speed)
        config.normalize()
        cases.append({"speed": speed, "normalized": config.speed_multiplier})
    return cases


# {
#   責務: [focus_case: 指定できるチームと指定の寄せ直しを、Python版のGameのメソッドで求めます]
#   処理: [1: 必要な属性だけを持つ代用品に、Gameと試合選択のメソッドを束縛します; 2: 一覧と寄せ直した指定IDを控えます]
#   引数: [name: 場合の名前; choices: チーム; fixtures: 試合; leagues: 選択中のリーグ; tournaments: 選択中の大会; focus: 指定ID]
#   戻り値: [dict: 照合の場合]
# }
def focus_case(
    name: str, choices: list[dict], fixtures: list[dict], leagues: list[str], tournaments: list[str], focus: str
) -> dict:
    manager = SimpleNamespace(
        fixtures=fixtures,
        team_choices=choices,
        selected_leagues=set(leagues),
        selected_tournaments=set(tournaments),
    )
    manager._fixture_selected = lambda fixture: LeagueManager._fixture_selected(manager, fixture)
    game = SimpleNamespace(league_manager=manager, league_auto_config=LeagueAutoProgressConfig(focus_team_id=focus))
    game.league_auto_focus_choices = lambda: Game.league_auto_focus_choices(game)
    Game.current_league_auto_focus_choice(game)
    return {
        "name": name,
        "choices": choices,
        "fixtures": fixtures,
        "leagues": leagues,
        "tournaments": tournaments,
        "focus": focus,
        "expected": [str(choice["id"]) for choice in game.league_auto_focus_choices()],
        "resolved": game.league_auto_config.focus_team_id,
    }


# {
#   責務: [focus_cases: 参加チームの絞り込み・名前順・試合が無い場合を作ります]
#   処理: [1: 大小文字の違う名前・同じ名前・大会と入替戦の試合を含めて求めます]
#   引数: []
#   戻り値: [list[dict]: 照合の場合の一覧]
# }
def focus_cases() -> list[dict]:
    choices = [
        {"id": "t1", "name": "delta"},
        {"id": "t2", "name": "Bravo"},
        {"id": "t3", "name": "alpha"},
        {"id": "t4", "name": "alpha"},
        {"id": "t5", "name": "青"},
        {"id": "t6", "name": "Charlie"},
    ]
    cup = match_row("c1", "t5", "t6", league="", kind="TOURNAMENT", tournament="杯")
    playoff = {**match_row("p1", "t2", "t4", league="", kind="PLAYOFF"), "upper_league": "A", "lower_league": "B"}
    fixtures = [match_row("f1", "t1", "t3"), match_row("f2", "t2", "t6", league="B"), cup, playoff]
    return [
        focus_case("league_only", choices, fixtures, ["A"], [], "t4"),
        focus_case("cup", choices, fixtures, [], ["杯"], "t1"),
        focus_case("all", choices, fixtures, ["A", "B"], ["杯"], ""),
        focus_case("no_participants", choices, fixtures, [], [], "ghost"),
        focus_case("no_teams", [], fixtures, ["A"], [], "t1"),
    ]


# {
#   責務: [fixture_document: Godot検査が読む参照値をまとめます]
#   処理: [1: 速度・方法と文言・選択・指定チームの参照値を入れます]
#   引数: []
#   戻り値: [dict: 参照値]
# }
def fixture_document() -> dict[str, Any]:
    return {
        "speeds": list(SPEED_OPTIONS),
        "modes": [{"mode": mode, "label": WATCH_MODE_LABELS[mode]} for mode in WATCH_MODES],
        "choices": choice_cases(),
        "speed_cases": speed_cases(),
        "focus": focus_cases(),
    }


# {
#   責務: [write_fixture: 参照値を隔離領域へ書きます]
#   処理: [1: 原本の指紋を控えます; 2: 参照値を作ってUTF-8のJSONにします]
#   引数: [root: 出力先のフォルダ]
#   戻り値: [tuple[Path, dict]: 書いたファイルと原本の指紋]
# }
def write_fixture(root: Path | None = None) -> tuple[Path, dict]:
    target = FIXTURE_ROOT if root is None else root
    fingerprints = file_fingerprints(SOURCES)
    target.mkdir(parents=True, exist_ok=True)
    path = target / "oracle.json"
    path.write_text(json.dumps(fixture_document(), ensure_ascii=False, indent=2), encoding="utf-8")
    return path, fingerprints
