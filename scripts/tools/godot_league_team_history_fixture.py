"""チーム別戦績のPython参照結果をGodot検査用のfixtureとして書き出します。LeagueManagerの実メソッドを、必要な属性だけを持つスタブに束縛して呼びます。"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from scripts.core.paths import PROJECT_ROOT, USER_LOG_DIR
from scripts.league.league_manager import LeagueManager
from scripts.tools.godot_team_oracle import assert_sources_unchanged, file_fingerprints

FIXTURE_ROOT = USER_LOG_DIR / "godot" / "league_team_history"
LEAGUE_MANAGER_PATH = PROJECT_ROOT / "scripts" / "league" / "league_manager.py"
# 履歴にもチームにも無い年とIDで、空の結果を確かめるための値です。
MISSING_YEAR = 999
GHOST_TEAM = "ghost"
EAST = "東部リーグ"
WEST = "西部リーグ"
NORTH = "北部リーグ"


# {
#   責務: [HistoryStub: LeagueManagerのチーム別戦績のメソッドだけを持つ最小の代用品です]
#   フィールド: [year: 今季の年; history: 過去の年度の履歴; league_names: 今季のリーグ名の順序; choices_by_id: チームIDから選択肢; fixtures: 今季の試合一覧; season_standings_snapshot: 今季の順位表; _historical_teams_cache: 全チーム一覧の作業用キャッシュ]
# }
class HistoryStub:
    available_years = LeagueManager.available_years
    standings_for_year = LeagueManager.standings_for_year
    standings = LeagueManager.standings
    all_results_for_year = LeagueManager.all_results_for_year
    result_from_fixture = staticmethod(LeagueManager.result_from_fixture)
    historical_teams = LeagueManager.historical_teams
    _league_names_from_history = LeagueManager._league_names_from_history
    league_names_for_year = LeagueManager.league_names_for_year
    team_standings_for_year = LeagueManager.team_standings_for_year
    team_results_for_year = LeagueManager.team_results_for_year

    # {
    #   責務: [__init__: 照合に必要な属性を設定します]
    #   処理: [1: 年・履歴・リーグ名を保持します; 2: 選択肢をIDで引けるようにします; 3: 今季の試合と順位表を保持し、キャッシュを空にします]
    #   引数: [year: 今季の年; history: 履歴; league_names: 今季のリーグ名; choices: 選択肢の一覧; fixtures: 今季の試合; snapshot: 今季の順位表]
    #   戻り値: [None: 属性を設定します]
    # }
    def __init__(
        self,
        year: int,
        history: list[dict],
        league_names: list[str],
        choices: list[dict],
        fixtures: list[dict],
        snapshot: dict[str, list[dict]],
    ) -> None:
        self.year = year
        self.history = history
        self.league_names = list(league_names)
        self.choices_by_id = {str(choice["id"]): choice for choice in choices}
        self.fixtures = fixtures
        self.season_standings_snapshot = snapshot
        self._historical_teams_cache = None


# {
#   責務: [fixture_row: 試合の辞書を、LeagueManagerの試合と同じキーで作ります]
#   処理: [1: ホームとアウェイの識別子と名前を分けて入れます; 2: 得点・日程・種類・PKを入れます]
#   引数: [fid: 試合ID; year: 年; league: リーグ名（大会の試合は空）; day: 日; round_no: 回戦; home: (ID, 名前); away: (ID, 名前); hs: ホームの得点; aw: アウェイの得点; played: 消化済みか; fixture_type: 種類; tournament: 大会名; label: 大会の表示名]
#   戻り値: [dict: 試合の辞書]
# }
def fixture_row(
    fid: str,
    year: int,
    league: str,
    day: int,
    round_no: int,
    home: tuple[str, str],
    away: tuple[str, str],
    hs: int,
    aw: int,
    *,
    played: bool = True,
    fixture_type: str = "REGULAR",
    tournament: str = "",
    label: str = "",
) -> dict[str, Any]:
    return {
        "id": fid,
        "year": year,
        "league": league,
        "tournament": tournament,
        "round": round_no,
        "day": day,
        "home_id": home[0],
        "home_name": home[1],
        "away_id": away[0],
        "away_name": away[1],
        "home_score": hs,
        "away_score": aw,
        "played": played,
        "watched": False,
        "fixture_type": fixture_type,
        "competition_label": label,
        "home_penalties": None,
        "away_penalties": None,
    }


# {
#   責務: [standing: 順位表の1行を作ります]
#   処理: [1: チームIDと名前を入れます; 2: 数値は試合数と勝点から決まる固定値にします]
#   引数: [team_id: チームID; name: 名前; points: 勝点; gd: 得失点差]
#   戻り値: [dict: 順位表の行]
# }
def standing(team_id: str, name: str, points: int, gd: int) -> dict[str, Any]:
    return {
        "team_id": team_id,
        "name": name,
        "short": name[:2],
        "played": 2,
        "won": points // 3,
        "drawn": points % 3,
        "lost": 2 - points // 3 - points % 3,
        "gf": 3,
        "ga": 3 - gd,
        "gd": gd,
        "points": points,
    }


# {
#   責務: [choice: 選択肢の辞書を作ります]
#   処理: [1: IDと名前を入れます]
#   引数: [team_id: チームID; name: 名前（Noneなら名前のキーを作りません）]
#   戻り値: [dict: 選択肢]
# }
def choice(team_id: str, name: str | None) -> dict[str, Any]:
    if name is None:
        return {"id": team_id}
    return {"id": team_id, "name": name}


ALPHA = ("t1", "Alpha")
ALPHA_LOWER = ("t2", "alpha")
TOKYO = ("t3", "東京FC")
BETA = ("t4", "Beta")
ECOLE_UPPER = ("t5", "ÉCOLE")
ECOLE_LOWER = ("t6", "école")
GAMMA = ("t7", "Gamma新")
CHOICES = [
    choice(*ALPHA),
    choice(*ALPHA_LOWER),
    choice(*TOKYO),
    choice(*BETA),
    choice(*ECOLE_UPPER),
    choice(*ECOLE_LOWER),
]


# {
#   責務: [history_entry: 履歴の1年分を作ります]
#   処理: [1: 年・リーグ別の順位表と結果を入れます; 2: 全結果と入替戦の結果を入れます]
#   引数: [year: 年; leagues: リーグ名から (順位表, 結果) の組; results: 全結果（Noneなら結果のキーを作りません）; playoffs: 入替戦の結果]
#   戻り値: [dict: 履歴の1年分]
# }
def history_entry(year: Any, leagues: dict[str, Any], results: Any, playoffs: list[dict] | None = None) -> dict[str, Any]:
    entry: dict[str, Any] = {"year": year, "champions": {}, "leagues": leagues, "promotion_events": []}
    if results is not None:
        entry["results"] = results
    if playoffs is not None:
        entry["promotion_playoffs"] = playoffs
    return entry


# {
#   責務: [scenario_current_and_history: 複数リーグのチーム、名前の変更、大会、同日の並びを含む標準の場合を作ります]
#   処理: [1: 過去2年と今季の試合を作ります; 2: 名前だけの古い結果と、同じ日・回戦の並べ替えを含めます]
#   引数: []
#   戻り値: [tuple[str, dict]: 場合の名前と状態]
# }
def scenario_current_and_history() -> tuple[str, dict[str, Any]]:
    year3 = [
        # 同じチーム（ALPHA）・同じ日・同じ回戦で、試合IDだけが違う組を入力順 R9 → R10 で置きます。
        # Python は (日, 回戦, 試合IDの文字列) で並べるため、R10 が R9 より前になります。
        fixture_row("year3:R9", 3, EAST, 2, 1, ALPHA, ECOLE_UPPER, 0, 0),
        fixture_row("year3:R10", 3, EAST, 2, 1, ALPHA, TOKYO, 2, 1),
        fixture_row("year3:U1", 3, WEST, 3, 2, TOKYO, BETA, 1, 1, played=False),
        fixture_row(
            "year3:C1",
            3,
            "",
            4,
            1,
            ALPHA,
            BETA,
            3,
            2,
            fixture_type="TOURNAMENT",
            tournament="東部カップ",
            label="カップ準決勝",
        ),
        fixture_row("year3:P1", 3, EAST, 5, 3, ECOLE_UPPER, ALPHA, 1, 1, fixture_type="PLAYOFF", label="入替戦"),
    ]
    year3[-1]["home_penalties"] = 4
    year3[-1]["away_penalties"] = 3
    year2_east = [
        fixture_row("year2:R2", 2, EAST, 2, 1, ALPHA_LOWER, ALPHA, 0, 2),
        fixture_row(
            "year2:T1",
            2,
            "",
            3,
            1,
            ALPHA,
            ECOLE_UPPER,
            4,
            0,
            fixture_type="TOURNAMENT",
            tournament="東部カップ",
            label="カップ決勝",
        ),
    ]
    year2_west = [fixture_row("year2:R3", 2, WEST, 1, 1, TOKYO, BETA, 1, 1)]
    year2_playoff = [fixture_row("year2:PO1", 2, EAST, 6, 4, ECOLE_UPPER, TOKYO, 2, 2, fixture_type="PLAYOFF", label="入替戦")]
    year2_name_only = [
        {**fixture_row("year2:N1", 2, EAST, 4, 2, ("", "Alpha"), ("", "Gamma旧"), 2, 0)},
        {**fixture_row("year2:N2", 2, WEST, 4, 2, ("", "Gamma新"), ("", "Beta旧"), 3, 1)},
        {**fixture_row("year2:N3", 2, WEST, 4, 3, ("", "Gamma旧"), ("", "Beta旧"), 0, 0)},
    ]
    year2_results = [
        r for r in (fixture_row_result(item) for item in year2_east + year2_west + year2_playoff + year2_name_only)
    ]
    year1_east = [fixture_row("year1:R1", 1, EAST, 1, 1, GAMMA, ALPHA, 1, 0)]
    year1_east[0]["home_name"] = "Gamma旧"
    history = [
        history_entry(
            1,
            {
                EAST: {
                    "champion": "Gamma旧",
                    "standings": [standing("t7", "Gamma旧", 3, 1), standing("t1", "Alpha旧", 0, -1)],
                    "results": [fixture_row_result(year1_east[0])],
                },
            },
            [fixture_row_result(year1_east[0])],
        ),
        history_entry(
            2,
            {
                EAST: {
                    "champion": "Alpha",
                    "standings": [
                        standing("t1", "Alpha", 4, 1),
                        standing("t2", "alpha", 3, 0),
                        standing("t5", "ÉCOLE", 1, -1),
                    ],
                    "results": [fixture_row_result(item) for item in year2_east],
                },
                WEST: {
                    "champion": "東京FC",
                    "standings": [
                        standing("t3", "東京FC", 2, 0),
                        standing("t4", "Beta旧", 2, 0),
                        standing("t7", "Gamma新", 2, 0),
                    ],
                    "results": [fixture_row_result(item) for item in year2_west],
                },
            },
            year2_results,
            [fixture_row_result(item) for item in year2_playoff],
        ),
    ]
    snapshot = {
        EAST: [standing("t1", "Alpha", 4, 2), standing("t2", "alpha", 3, 0), standing("t5", "ÉCOLE", 1, -2)],
        WEST: [standing("t3", "東京FC", 3, 1), standing("t4", "Beta", 1, -1), standing("t6", "école", 1, -1)],
    }
    return "current_and_history", state_document(3, history, [EAST, WEST], CHOICES, year3, snapshot)


# {
#   責務: [fixture_row_result: 試合の辞書を履歴の結果の形に変えます]
#   処理: [1: LeagueManagerの結果変換を呼びます]
#   引数: [fixture: 試合の辞書]
#   戻り値: [dict: 結果の辞書]
# }
def fixture_row_result(fixture: dict[str, Any]) -> dict[str, Any]:
    return HistoryStub.result_from_fixture(fixture)


# {
#   責務: [state_document: 場合の入力を作ります]
#   処理: [1: 年・履歴・リーグ・選択肢・試合・順位表を1つにまとめます]
#   引数: [year: 今季の年; history: 履歴; league_names: 今季のリーグ名; choices: 選択肢; fixtures: 今季の試合; snapshot: 今季の順位表]
#   戻り値: [dict: 場合の入力]
# }
def state_document(
    year: int,
    history: list[dict[str, Any]],
    league_names: list[str],
    choices: list[dict[str, Any]],
    fixtures: list[dict[str, Any]],
    snapshot: dict[str, list[dict[str, Any]]],
) -> dict[str, Any]:
    return {
        "year": year,
        "history": history,
        "league_names": league_names,
        "choices": choices,
        "fixtures": fixtures,
        "snapshot": snapshot,
    }


# {
#   責務: [scenario_legacy_reconstruct: 古いセーブ（resultsが無い・壊れた形）の結果の復元を含む場合を作ります]
#   処理: [1: resultsの無い年の結果を、リーグと入替戦から重複を除いて復元する形にします; 2: リスト以外のresults、IDの無い結果、名前だけの結果を含めます]
#   引数: []
#   戻り値: [tuple[str, dict]: 場合の名前と状態]
# }
def scenario_legacy_reconstruct() -> tuple[str, dict[str, Any]]:
    r_a = fixture_row_result(fixture_row("year2:R1", 2, EAST, 1, 1, ALPHA, ALPHA_LOWER, 1, 0))
    r_b = fixture_row_result(fixture_row("year2:R2", 2, EAST, 2, 1, ALPHA_LOWER, ECOLE_UPPER, 2, 2))
    r_c = fixture_row_result(fixture_row("year2:R3", 2, WEST, 1, 1, TOKYO, BETA, 0, 1))
    r_noid = fixture_row_result(fixture_row("", 2, WEST, 3, 1, ("", "Beta"), ("", "東京FC"), 2, 1))
    r_po = fixture_row_result(fixture_row("year2:PO1", 2, EAST, 6, 4, ALPHA, TOKYO, 1, 1, fixture_type="PLAYOFF"))
    r_po_noid = fixture_row_result(fixture_row("", 2, EAST, 6, 5, ALPHA, BETA, 0, 0, fixture_type="PLAYOFF"))
    year2_entry = {
        "year": 2,
        "champions": {},
        "leagues": {
            EAST: {"standings": [standing("t1", "Alpha", 3, 1), standing("t2", "alpha", 3, 0)], "results": [r_a, r_b]},
            WEST: {"standings": [standing("t3", "東京FC", 1, 0), standing("t4", "Beta", 1, 0)], "results": [r_b, r_c, r_noid]},
            NORTH: {"standings": [], "results": "not a list"},
        },
        "promotion_playoffs": [r_po, r_a, r_po_noid, r_po_noid],
    }
    year1_entry = {
        "year": 1,
        "champions": {},
        "leagues": {
            EAST: {
                "standings": [standing("t1", "Alpha", 1, 0)],
                "results": [fixture_row_result(fixture_row("year1:R1", 1, EAST, 1, 1, ALPHA, GAMMA, 0, 0))],
            }
        },
        "results": "not a list",
    }
    return "legacy_reconstruct", state_document(
        3,
        [year1_entry, year2_entry],
        [EAST, WEST, NORTH],
        CHOICES,
        [fixture_row("year3:U1", 3, EAST, 1, 1, ALPHA, TOKYO, 1, 0, played=False)],
        {EAST: [standing("t1", "Alpha", 0, 0)], WEST: [], NORTH: []},
    )


# {
#   責務: [scenario_tolerated_broken: Pythonが読み飛ばせる壊れた値を含む場合を作ります]
#   処理: [1: 文字列の年・小数の年・0の年・年の無い履歴を含めます; 2: リーグの値が辞書でないもの、結果の混在を含めます; 3: 名前の無い選択肢と空の名前を含めます]
#   引数: []
#   戻り値: [tuple[str, dict]: 場合の名前と状態]
# }
def scenario_tolerated_broken() -> tuple[str, dict[str, Any]]:
    valid = fixture_row_result(fixture_row("year2:R5", 2, EAST, 2, 1, ALPHA_LOWER, TOKYO, 3, 0))
    history = [
        {
            "year": "1",
            "champions": {},
            "leagues": {EAST: "x", WEST: {"standings": [standing("t1", "Alpha", 0, 0)], "results": []}},
            "results": "bad",
        },
        {
            "year": 2.0,
            "champions": {},
            "leagues": {
                EAST: {
                    "standings": [standing("t2", "alpha", 3, 1), standing("t3", "東京FC", 0, -1)],
                    "results": ["junk", valid],
                }
            },
            "results": ["junk", valid, 5],
        },
        {
            "year": 0,
            "champions": {},
            "leagues": {NORTH: {"standings": [standing("t4", "Beta", 0, 0)], "results": []}},
            "results": [],
        },
        {"champions": {}, "leagues": {}, "results": []},
    ]
    return "tolerated_broken", state_document(
        3,
        history,
        [EAST, WEST],
        [choice("t8", None), choice("t9", ""), *CHOICES[:3]],
        [],
        {EAST: [], WEST: []},
    )


# {
#   責務: [scenario_no_history: 履歴の無い初年度の場合を作ります]
#   処理: [1: 選択肢だけからチームを作る形にします; 2: 結果の無い今季の順位表だけにします]
#   引数: []
#   戻り値: [tuple[str, dict]: 場合の名前と状態]
# }
def scenario_no_history() -> tuple[str, dict[str, Any]]:
    return "no_history", state_document(
        1,
        [],
        [EAST],
        [choice("t8", None), choice("t9", ""), *CHOICES[:2]],
        [],
        {EAST: [standing("t1", "Alpha", 0, 0)]},
    )


# {
#   責務: [scenario_empty_years: 結果も順位表も無い年度と、空のリーグを含む場合を作ります]
#   処理: [1: 空の順位表と結果を持つ年を作ります; 2: リーグの無い年を作ります]
#   引数: []
#   戻り値: [tuple[str, dict]: 場合の名前と状態]
# }
def scenario_empty_years() -> tuple[str, dict[str, Any]]:
    history = [
        history_entry(2, {EAST: {"champion": "", "standings": [], "results": []}}, [], []),
        history_entry(1, {}, []),
    ]
    return "empty_years", state_document(3, history, [EAST], [CHOICES[0], CHOICES[1]], [], {EAST: []})


# {
#   責務: [scenarios: 参照の場合を全て作ります]
#   処理: [1: 標準・古い保存・壊れた値・初年度・空の年度の順に作ります]
#   引数: []
#   戻り値: [list[tuple[str, dict]]: 場合の名前と状態の組]
# }
def scenarios() -> list[tuple[str, dict[str, Any]]]:
    return [
        scenario_current_and_history(),
        scenario_legacy_reconstruct(),
        scenario_tolerated_broken(),
        scenario_no_history(),
        scenario_empty_years(),
    ]


# {
#   責務: [evaluate: 場合の状態から、Python参照のチーム別戦績の結果を作ります]
#   処理: [1: スタブに状態を入れます; 2: 年度・全チーム・全結果・順位・試合結果を年ごとに求めます]
#   引数: [state: 場合の入力]
#   戻り値: [dict: 参照の結果]
# }
def evaluate(state: dict[str, Any]) -> dict[str, Any]:
    stub = HistoryStub(
        state["year"],
        state["history"],
        state["league_names"],
        state["choices"],
        state["fixtures"],
        state["snapshot"],
    )
    years = stub.available_years()
    teams = stub.historical_teams()
    team_ids = [str(team["team_id"]) for team in teams] + [GHOST_TEAM]
    query_years = sorted(set(years) | {MISSING_YEAR})
    return {
        "available_years": years,
        "historical_teams": teams,
        "years": {
            str(year): {
                "league_names": stub.league_names_for_year(year),
                "all_results": stub.all_results_for_year(year),
                "teams": {
                    team_id: {
                        "standings": stub.team_standings_for_year(team_id, year),
                        "results": stub.team_results_for_year(team_id, year),
                    }
                    for team_id in team_ids
                },
            }
            for year in query_years
        },
    }


# {
#   責務: [string_order_cases: 最終結果の並べ替えで使う文字列の大小を、Pythonの符号位置順で作ります]
#   処理: [1: 大文字と小文字、全角、結合文字、サロゲートペアを含む組を作ります; 2: 各組の左が右より小さいかをPythonの比較で記録します]
#   引数: []
#   戻り値: [list[dict]: 組の左・右・左が小さいか]
# }
def string_order_cases() -> list[dict[str, Any]]:
    pairs = [
        ("a", "B"),
        ("B", "a"),
        ("year3:R10", "year3:R9"),
        ("東京", "大阪"),
        ("école", "z"),
        ("", "a"),
        ("Alpha", "alpha"),
        ("Z", "a"),
        ("~", "あ"),
        ("😀", "ｱ"),
        ("é", "f"),
    ]
    return [{"left": left, "right": right, "less": left < right} for left, right in pairs]


# {
#   責務: [fixture_document: 全ての場合と文字列の大小を1つのfixtureにまとめます]
#   処理: [1: 場合ごとに参照を作ります; 2: 文字列の大小の組を作ります; 3: 件数を数えます]
#   引数: []
#   戻り値: [dict: fixtureの内容]
# }
def fixture_document() -> dict[str, Any]:
    cases = [{"name": name, "state": state, "expected": evaluate(state)} for name, state in scenarios()]
    return {
        "cases": cases,
        "string_order_cases": string_order_cases(),
        "counts": {"cases": len(cases), "string_order": len(string_order_cases())},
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


__all__ = ("FIXTURE_ROOT", "HistoryStub", "evaluate", "fixture_document", "write_fixture")
