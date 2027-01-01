"""リーグ日程と順位表のPython参照結果をGodot検査用のfixtureとして書き出します。LeagueManagerは実体化せず、必要な属性だけを持つスタブから未束縛メソッドを呼びます。"""

from __future__ import annotations

import json
import random
from copy import deepcopy
from pathlib import Path

from scripts.core.paths import PROJECT_ROOT, USER_LOG_DIR
from scripts.league.league_manager import LeagueManager
from scripts.tools.godot_team_oracle import assert_sources_unchanged, file_fingerprints

FIXTURE_ROOT = USER_LOG_DIR / "godot" / "league_schedule"
LEAGUE_MANAGER_PATH = PROJECT_ROOT / "scripts" / "league" / "league_manager.py"
SEED = 136
ROUND_ROBIN_TEAM_COUNTS = tuple(range(22))
PROMOTION_YEARS = tuple(range(1, 41))
SCHEDULE_CASE_COUNT = 96
STANDINGS_CASE_COUNT = 144
TEAM_POOL = tuple(f"team{number:02d}" for number in range(24))
LEAGUE_NAMES = ("東部リーグ", "西部リーグ", "北部リーグ", "南部リーグ")
YEARS = (1, 2, 3, 7, 8, 40, 41, 100)
START_VALUES = (-5, 0, 1, 13.5, 14, 14.5, 20.5, 40, 200, 330, 345, 400)
FINAL_VALUES = (-4, 1, 10, 100, 330, 336, 340, 345, 1000)
STANDINGS_NAMES = ("Alpha", "alpha", "東京FC", "大阪SC", "Beta", "名古屋")
FIXTURE_TYPES = ("REGULAR", "REGULAR", "REGULAR", "PLAYOFF", "TOURNAMENT")


# {
#   責務: [ScheduleStub: LeagueManagerの未束縛メソッドが参照する属性だけを持つ最小の代用品です]
#   フィールド: [year: 年; league_names: リーグ名の順序; leagues_teams: リーグ名から所属チーム一覧; definitions: リーグ名から定義; choices_by_id: チームIDから選択肢; league_memberships: チームIDから優先リーグ; tournaments: 空のトーナメント一覧; tournament_progress: 空の進行; fixtures: 試合一覧; teams: 順位表用のチーム一覧]
# }
class ScheduleStub:
    _round_robin_rounds = LeagueManager._round_robin_rounds
    _resolve_multi_league_conflicts = LeagueManager._resolve_multi_league_conflicts
    _build_all_schedules = LeagueManager._build_all_schedules
    _calculate_standings = LeagueManager._calculate_standings
    promotion_playoff_day = staticmethod(LeagueManager.promotion_playoff_day)

    # {
    #   責務: [__init__: 照合に必要な属性を設定します]
    #   処理: [1: 年とリーグ定義を保持します; 2: 所属チームと選択肢を保持します; 3: 空の試合一覧と進行を用意します]
    #   引数: [year: 年; league_names: リーグ名の順序; leagues_teams: リーグ名から所属チーム一覧; definitions: リーグ名から定義; choices_by_id: チームIDから選択肢; league_memberships: チームIDから優先リーグ名; teams: 順位表用の全チーム]
    #   戻り値: [None: 属性を設定します]
    # }
    def __init__(
        self,
        year: int,
        league_names: list[str],
        leagues_teams: dict[str, list[dict]],
        definitions: dict[str, dict],
        choices_by_id: dict[str, dict],
        league_memberships: dict[str, str],
    ) -> None:
        self.year = year
        self.league_names = list(league_names)
        self._leagues_teams = leagues_teams
        self._definitions = definitions
        self.choices_by_id = choices_by_id
        self.league_memberships = league_memberships
        # トーナメントは対象外のため、空の一覧として扱います。
        self.tournaments: list[dict] = []
        self.tournament_progress: dict[str, dict] = {}
        self.fixtures: list[dict] = []

    # {
    #   責務: [teams_in_league: 指定リーグの所属チーム選択肢を返します]
    #   処理: [1: 登録された一覧の複製を返します]
    #   引数: [league_name: リーグ名]
    #   戻り値: [list[dict]: 所属チームの選択肢]
    # }
    def teams_in_league(self, league_name: str) -> list[dict]:
        return list(self._leagues_teams.get(league_name, []))

    # {
    #   責務: [league_definition: 指定リーグの定義を返します]
    #   処理: [1: 登録された定義を返し、無ければ空の辞書を返します]
    #   引数: [league_name: リーグ名]
    #   戻り値: [dict: リーグ定義]
    # }
    def league_definition(self, league_name: str) -> dict:
        return self._definitions.get(league_name, {})


# {
#   責務: [stub_for_league: 与えられたリーグ構成から照合用のスタブを作ります]
#   処理: [1: 選択肢と所属を辞書へ整理します; 2: スタブを生成します]
#   引数: [year: 年; leagues: {"name","team_ids","definition"} の配列; memberships: チームIDから優先リーグ名への辞書; names: チームIDから表示名への辞書]
#   戻り値: [ScheduleStub: 照合用のスタブ]
# }
def stub_for_league(year: int, leagues: list[dict], memberships: dict[str, str], names: dict[str, str]) -> ScheduleStub:
    # 選択肢はLeagueManagerと同じく名前と識別子を持つ辞書として渡します。
    choices = {team_id: {"id": team_id, "name": name, "short": name[:3]} for team_id, name in names.items()}
    leagues_teams = {str(entry["name"]): [choices[team_id] for team_id in entry["team_ids"]] for entry in leagues}
    return ScheduleStub(
        year,
        [str(entry["name"]) for entry in leagues],
        leagues_teams,
        {str(entry["name"]): dict(entry["definition"]) for entry in leagues},
        choices,
        dict(memberships),
    )


# {
#   責務: [round_robin_case: 総当りの参照結果を1ケース分作ります]
#   処理: [1: チーム数に応じたIDを作ります; 2: 未束縛の _round_robin_rounds で節を求めます]
#   引数: [rng: 固定seedの乱数; team_count: チーム数]
#   戻り値: [dict: 入力と期待値]
# }
def round_robin_case(rng: random.Random, team_count: int) -> dict:
    team_ids = [f"rr{team_count:02d}-{number:02d}" for number in range(team_count)]
    rng.shuffle(team_ids)
    stub = ScheduleStub(1, [], {}, {}, {}, {})
    rounds = stub._round_robin_rounds(team_ids)
    return {"name": f"round-robin-{team_count:02d}", "team_ids": team_ids, "rounds": rounds}


# {
#   責務: [schedule_case: レギュラー日程の参照結果を1ケース分作ります]
#   処理: [1: 1〜4リーグと0〜12チームを、一部が重なるプールから選びます; 2: 開幕日・開始日・最終節日を極端値も含めて決めます; 3: 優先リーグを所属の中から選び、未所属も混ぜます; 4: 未束縛の _build_all_schedules で日程を作ります]
#   引数: [rng: 固定seedの乱数; index: ケース番号]
#   戻り値: [dict: 入力と期待値]
# }
def schedule_case(rng: random.Random, index: int) -> dict:
    year = rng.choice(YEARS)
    league_count = rng.randint(1, 4)
    pool = rng.sample(TEAM_POOL, rng.randint(2, len(TEAM_POOL)))
    names = {team_id: f"チーム{team_id[-2:]}" for team_id in pool}
    names_by_id = {team_id: name for team_id, name in names.items()}
    leagues: list[dict] = []
    for league_index in range(league_count):
        team_count = min(rng.randint(0, 12), len(pool))
        team_ids = rng.sample(pool, team_count)
        definition: dict = {"リーグ名": LEAGUE_NAMES[league_index]}
        mode = rng.choice(("none", "開幕日", "開始日", "both"))
        if mode in ("開幕日", "both"):
            definition["開幕日"] = rng.choice(START_VALUES)
        if mode in ("開始日", "both"):
            definition["開始日"] = rng.choice(START_VALUES)
        if rng.random() < 0.6:
            definition["最終節日"] = rng.choice(FINAL_VALUES)
        leagues.append({"name": LEAGUE_NAMES[league_index], "team_ids": team_ids, "definition": definition})
    memberships: dict[str, str] = {}
    for team_id in pool:
        candidates = [entry["name"] for entry in leagues if team_id in entry["team_ids"]]
        memberships[team_id] = rng.choice(candidates + [""]) if candidates else ""
    stub = stub_for_league(year, leagues, memberships, names_by_id)
    fixtures = stub._build_all_schedules()
    multi_league = any(sum(team_id in entry["team_ids"] for entry in leagues) > 1 for team_id in pool)
    return {
        "name": f"schedule-{index:03d}",
        "year": year,
        "leagues": leagues,
        "names_by_id": names_by_id,
        "memberships": memberships,
        "multi_league": multi_league,
        "fixtures": fixtures,
    }


# {
#   責務: [standings_case: 順位表の参照結果を1ケース分作ります]
#   処理: [1: 同点が出やすい名前とチームを作ります; 2: 勝敗・引分け・未消化・他リーグ・PLAYOFF・未知チームを混ぜた試合を作ります; 3: 未束縛の _calculate_standings で順位を求めます]
#   引数: [rng: 固定seedの乱数; index: ケース番号]
#   戻り値: [dict: 入力と期待値]
# }
def standings_case(rng: random.Random, index: int) -> dict:
    league_name = "順位リーグ"
    team_count = rng.randint(0, 7)
    teams = [
        {"id": f"s{index:03d}-{number}", "name": rng.choice(STANDINGS_NAMES), "short": "S"} for number in range(team_count)
    ]
    team_ids = [team["id"] for team in teams]
    unknown_id = f"s{index:03d}-unknown"
    fixtures: list[dict] = []
    for match_index in range(rng.randint(0, 25)):
        home_id = rng.choice(team_ids + [unknown_id]) if team_ids else unknown_id
        away_id = rng.choice(team_ids + [unknown_id]) if team_ids else unknown_id
        fixture = {
            "id": f"s{index:03d}-M{match_index}",
            "league": league_name if rng.random() < 0.85 else "他リーグ",
            "fixture_type": rng.choice(FIXTURE_TYPES),
            "played": rng.random() < 0.8,
            "home_id": home_id,
            "away_id": away_id,
            "home_score": rng.randint(0, 4),
            "away_score": rng.randint(0, 4),
        }
        # 既定値の確認のため、種別の無い試合を混ぜます。
        if rng.random() < 0.1:
            del fixture["fixture_type"]
        if not fixture["played"]:
            fixture["home_score"] = None
            fixture["away_score"] = None
        fixtures.append(fixture)
    stub = ScheduleStub(1, [league_name], {league_name: teams}, {}, {}, {})
    stub.fixtures = deepcopy(fixtures)
    rows = stub._calculate_standings(league_name)
    return {
        "name": f"standings-{index:03d}",
        "league_name": league_name,
        "teams": [{"id": team["id"], "name": team["name"], "short": team["short"]} for team in teams],
        "fixtures": fixtures,
        "rows": rows,
    }


# {
#   責務: [fixture_document: 検査用の全参照結果を、固定seedで決定的に作ります]
#   処理: [1: 総当り・入替戦日・日程・順位のケースを順に作ります; 2: ケース数を添えて一つの辞書にまとめます]
#   引数: []
#   戻り値: [dict: JSON互換のfixture]
# }
def fixture_document() -> dict:
    rng = random.Random(SEED)
    round_robin = [round_robin_case(rng, count) for count in ROUND_ROBIN_TEAM_COUNTS]
    stub = ScheduleStub(1, [], {}, {}, {}, {})
    promotion = [
        {"name": f"promotion-{year:02d}", "year": year, "day": stub.promotion_playoff_day(year)} for year in PROMOTION_YEARS
    ]
    regular = [schedule_case(rng, index) for index in range(SCHEDULE_CASE_COUNT)]
    standings = [standings_case(rng, index) for index in range(STANDINGS_CASE_COUNT)]
    return {
        "seed": SEED,
        "round_robin": round_robin,
        "promotion_playoff_day": promotion,
        "regular_fixtures": regular,
        "standings": standings,
        "counts": {
            "round_robin": len(round_robin),
            "promotion_playoff_day": len(promotion),
            "regular_fixtures": len(regular),
            "multi_league": sum(1 for case in regular if case["multi_league"]),
            "standings": len(standings),
        },
    }


# {
#   責務: [write_fixture: Python参照のfixtureを隔離フォルダへ書き出し、原本の指紋を返します]
#   処理: [1: LeagueManagerの原本指紋を取ります; 2: fixtureをJSONとして書きます; 3: 書き出し後に原本の不変を照合します]
#   引数: []
#   戻り値: [tuple[Path, dict[str, str]]: 書き出し先と原本の指紋]
# }
def write_fixture() -> tuple[Path, dict[str, str]]:
    before = file_fingerprints([LEAGUE_MANAGER_PATH])
    try:
        FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
        output = FIXTURE_ROOT / "oracle.json"
        output.write_text(json.dumps(fixture_document(), ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        return output, before
    finally:
        assert_sources_unchanged(before)


__all__ = ("FIXTURE_ROOT", "ScheduleStub", "fixture_document", "write_fixture")
