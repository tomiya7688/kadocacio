"""リーグ進行（トーナメント・入替戦・日付進行・結果記録・年度切替）のPython参照を、操作列と毎回の状態としてGodot検査用に書き出します。LeagueManagerは実体化せず、保存を数える代用品から未束縛メソッドを呼びます。"""

from __future__ import annotations

import hashlib
import json
import random
from copy import deepcopy
from pathlib import Path

from scripts.core.paths import PROJECT_ROOT, USER_LOG_DIR
from scripts.league.league_manager import LeagueManager
from scripts.tools.godot_team_oracle import assert_sources_unchanged, file_fingerprints

FIXTURE_ROOT = USER_LOG_DIR / "godot" / "league_season"
LEAGUE_MANAGER_PATH = PROJECT_ROOT / "scripts" / "league" / "league_manager.py"
SEED = 136
SCENARIO_COUNT = 24
PROFILES = (
    "plain",
    "tournament",
    "playoff",
    "backward",
    "prior_ranking",
    "watch",
    "fulltime",
    "chain",
    "name_collision",
    "lower_small",
    "playoff_tie",
    "tournament_odd",
)
LEAGUE_NAMES = ("東部リーグ", "西部リーグ", "北部リーグ")
START_DAYS = (1, 14, 20.5, 40)
TEAM_NAME_POOL = ("東京FC", "大阪SC", "名古屋", "札幌", "福岡", "仙台", "広島")
COLLISION_NAMES = ("Alpha", "alpha", "Beta")
YEAR_END_DAY = 365
MAX_SWITCH_YEAR = 4
STRING_CASES = (
    "Alpha",
    "alpha",
    "Beta",
    "東京FC",
    "大阪SC",
    "名古屋",
    "ß",
    "ss",
    "a",
    "B",
    "Ａ",
    "東部リーグ年1",
    "東部リーグ",
)


# {
#   責務: [SeasonStub: LeagueManagerの未束縛メソッドが参照する属性を持ち、保存を数えて実ファイルへ触れない代用品です]
#   フィールド: [year: 年; day: 日; definitions: リーグ定義; tournaments: トーナメント定義; team_choices: 選択肢（表示順）; choices_by_id: IDから選択肢;
#          league_memberships: 優先所属; league_participations: 所属一覧; selected_leagues: 選択リーグの集合;
#          selected_tournaments: 選択トーナメントの集合;
#          fixtures: 試合; history: 年度履歴; season_standings_snapshot: 今季の順位表; promotion_events: 入替戦の記録;
#          tournament_progress: 進行;
#          watch_fixture_id: 観戦ID; last_results: 直近の結果; team_signature: 所属の署名; save_requests: save()の呼出し回数; events: 検査に使う事象の集合]
# }
class SeasonStub:
    _round_robin_rounds = LeagueManager._round_robin_rounds
    _resolve_multi_league_conflicts = LeagueManager._resolve_multi_league_conflicts
    _build_all_schedules = LeagueManager._build_all_schedules
    _current_signature = LeagueManager._current_signature
    _calculate_standings = LeagueManager._calculate_standings
    _fixture_selected = LeagueManager._fixture_selected
    teams_in_league = LeagueManager.teams_in_league
    team_in_league = LeagueManager.team_in_league
    league_definition = LeagueManager.league_definition
    upper_league = LeagueManager.upper_league
    promotion_playoff_day = staticmethod(LeagueManager.promotion_playoff_day)
    result_from_fixture = staticmethod(LeagueManager.result_from_fixture)
    fixture = LeagueManager.fixture
    fixtures_on_day = LeagueManager.fixtures_on_day
    next_matchday = LeagueManager.next_matchday
    advance_day = LeagueManager.advance_day
    advance_to_next_matchday = LeagueManager.advance_to_next_matchday

    # {
    #   責務: [__init__: 初期条件から、Python参照の初期日程と所属の署名を作ります]
    #   処理: [1: 定義・選択肢・所属・選択を写します; 2: 同じ選択肢の辞書を一覧とIDの両方から指すようにします; 3: 初期の日程と所属の署名を作ります]
    #   引数: [init: 初期条件の辞書（書き換えません）]
    #   戻り値: [None: 属性を設定します]
    # }
    def __init__(self, init: dict) -> None:
        self.year = int(init["year"])
        self.day = int(init["day"])
        self.definitions = deepcopy(init["definitions"])
        self.tournaments = deepcopy(init["tournaments"])
        self.team_choices = deepcopy(init["team_choices"])
        self.choices_by_id = {str(choice["id"]): choice for choice in self.team_choices}
        self.league_memberships = dict(init["memberships"])
        self.league_participations = {key: list(value) for key, value in init["participations"].items()}
        self.selected_leagues = set(init["selected_leagues"])
        self.selected_tournaments = set(init["selected_tournaments"])
        self.fixtures: list[dict] = []
        self.history: list[dict] = []
        self.season_standings_snapshot: dict[str, list[dict]] = {}
        self.promotion_events: list[dict] = []
        self.tournament_progress: dict[str, dict] = {}
        self.watch_fixture_id = ""
        self.last_results: list[dict] = []
        self.save_requests = 0
        self.events: set[str] = set()
        self.team_signature: dict[str, list[str]] = {}
        self.fixtures = self._build_all_schedules()
        self.team_signature = self._current_signature()

    # {
    #   責務: [league_names: 定義順のリーグ名を返します]
    #   処理: [1: 各定義のリーグ名を文字列にして並べます]
    #   引数: []
    #   戻り値: [list[str]: リーグ名]
    # }
    @property
    def league_names(self) -> list[str]:
        return [str(entry["リーグ名"]) for entry in self.definitions]

    # {
    #   責務: [save: 保存の要求を数えます（実ファイルへは書きません）]
    #   処理: [1: 保存要求の回数を1増やします]
    #   引数: []
    #   戻り値: [None: 回数だけを更新します]
    # }
    def save(self) -> None:
        self.save_requests += 1

    # {
    #   責務: [_record: 検査に使う事象を一つ記録します]
    #   処理: [1: 事象名を集合へ追加します]
    #   引数: [tag: 事象名]
    #   戻り値: [None: 集合を更新します]
    # }
    def _record(self, tag: str) -> None:
        self.events.add(tag)

    # {
    #   責務: [_next_free_competition_day: 空き日の探索の向きを記録しながら、Python参照の結果を返します]
    #   処理: [1: 希望日を範囲に収めた基準日を求めます; 2: 参照の結果を求めます; 3: 基準より後ろか前かを記録します]
    #   引数: [preferred: 希望日; occupied_days: 占有の集合]
    #   戻り値: [int: 選ばれた日]
    # }
    def _next_free_competition_day(self, preferred: int, occupied_days: set[int]) -> int:
        maximum = self.promotion_playoff_day(self.year) - 7
        wanted = max(self.day, min(maximum, int(preferred)))
        day = LeagueManager._next_free_competition_day(self, preferred, occupied_days)
        if day > wanted:
            self._record("search_forward")
        elif day < wanted:
            self._record("search_backward")
        return day

    # {
    #   責務: [_make_tournament_round: 回戦の作成を記録しながら、Python参照の結果を返します]
    #   処理: [1: 奇数チームなら不戦勝を記録します; 2: 2回戦以降を記録します; 3: 参照の結果を返します]
    #   引数: [name: トーナメント名; team_ids: 参加チーム; round_number: 回戦; day: 日]
    #   戻り値: [tuple[list[dict], list[str]]: 試合と不戦勝]
    # }
    def _make_tournament_round(
        self, name: str, team_ids: list[str], round_number: int, day: int
    ) -> tuple[list[dict], list[str]]:
        if len(team_ids) % 2:
            self._record("bye")
        if round_number > 1:
            self._record("later_round")
        return LeagueManager._make_tournament_round(self, name, team_ids, round_number, day)

    # {
    #   責務: [_advance_tournament_if_ready: 勝ち上がりを行い、優勝の記録を残します]
    #   処理: [1: 前の状態を覚えます; 2: 参照の処理を行います; 3: 今回優勝が決まったら記録します]
    #   引数: [tournament_name: トーナメント名]
    #   戻り値: [None: 進行を更新します]
    # }
    def _advance_tournament_if_ready(self, tournament_name: str) -> None:
        progress = self.tournament_progress.get(tournament_name)
        was_open = progress is not None and not progress.get("champion_id")
        LeagueManager._advance_tournament_if_ready(self, tournament_name)
        if was_open and progress.get("champion_id"):
            self._record("champion")
            if int(progress.get("round", 1)) > 1:
                self._record("multi_round_champion")

    # {
    #   責務: [record_result: 結果の記録と、トーナメントのPK結果の記録を行います]
    #   処理: [1: 引き分けのトーナメントかを先に調べます; 2: 参照の処理を行います; 3: PKの勝者がホームかアウェイかを記録します]
    #   引数: [fixture: 試合辞書; home_score: ホームの得点; away_score: アウェイの得点; watched: 観戦試合か]
    #   戻り値: [None: 試合を更新します]
    # }
    def record_result(self, fixture: dict, home_score: int, away_score: int, *, watched: bool) -> None:
        tie = fixture.get("fixture_type") == "TOURNAMENT" and max(0, int(home_score)) == max(0, int(away_score))
        LeagueManager.record_result(self, fixture, home_score, away_score, watched=watched)
        if tie:
            self._record("pk_home" if int(fixture["home_penalties"]) > int(fixture["away_penalties"]) else "pk_away")

    # {
    #   責務: [_resolve_promotion_playoff: 入替戦の結果処理と、昇降格・同点の記録を残します]
    #   処理: [1: 記録の件数と同点かを先に調べます; 2: 参照の処理を行います; 3: 新しい記録があれば昇格かどうかを記録します]
    #   引数: [fixture: 入替戦の試合辞書]
    #   戻り値: [None: 状態を更新します]
    # }
    def _resolve_promotion_playoff(self, fixture: dict) -> None:
        before = len(self.promotion_events)
        tie = fixture.get("fixture_type") == "PLAYOFF" and int(fixture.get("home_score", 0)) == int(
            fixture.get("away_score", 0)
        )
        LeagueManager._resolve_promotion_playoff(self, fixture)
        if len(self.promotion_events) > before:
            self._record("playoff_promoted" if self.promotion_events[-1]["promoted"] else "playoff_kept")
            if tie:
                self._record("playoff_tie")

    # {
    #   責務: [_tournament_participants: 参加者の決め方を記録しながら、Python参照の結果を返します]
    #   処理: [1: 前年順位方式なら、前年の履歴があるかを記録します; 2: 参照の結果を返します]
    #   引数: [definition: トーナメント定義]
    #   戻り値: [list[str]: 参加チームID]
    # }
    def _tournament_participants(self, definition: dict) -> list[str]:
        if definition.get("参加方式") == "前年順位":
            known = any(int(entry.get("year", 0)) == self.year - 1 for entry in self.history)
            self._record("prior_ranking_history" if known else "prior_ranking_fallback")
        return LeagueManager._tournament_participants(self, definition)

    # {
    #   責務: [ensure_promotion_playoffs: 入替戦の作成を記録しながら、Python参照の結果を返します]
    #   処理: [1: 参照の処理を行います; 2: 新しい入替戦があれば記録します]
    #   引数: []
    #   戻り値: [list[dict]: 作った入替戦]
    # }
    def ensure_promotion_playoffs(self) -> list[dict]:
        created = LeagueManager.ensure_promotion_playoffs(self)
        if created:
            self._record("playoffs_created")
        return created

    # {
    #   責務: [_process_day: 観戦試合の有無を記録しながら、Python参照の結果を返します]
    #   処理: [1: 観戦IDを覚えます; 2: 参照の処理を行います; 3: 観戦試合が当たったか、外れたかを記録します]
    #   引数: []
    #   戻り値: [dict | None: 観戦中の試合]
    # }
    def _process_day(self) -> dict | None:
        watched_id = self.watch_fixture_id
        result = LeagueManager._process_day(self)
        if result is not None:
            self._record("watch_hit")
        elif watched_id:
            self._record("watch_missed")
        return result

    # {
    #   責務: [_start_next_year: 年度切替を行い、切替の記録を残します]
    #   処理: [1: 参照の処理を行います; 2: 切替を記録し、3年目に達したかを記録します]
    #   引数: []
    #   戻り値: [None: 状態を更新します]
    # }
    def _start_next_year(self) -> None:
        LeagueManager._start_next_year(self)
        self._record("year_switch")
        if self.year >= 3:
            self._record("year_three")

    # {
    #   責務: [standings: 今季の順位表から返す場合を記録しながら、Python参照の結果を返します]
    #   処理: [1: 今季の順位表が登録されているかを記録します; 2: 参照の結果を返します]
    #   引数: [league_name: リーグ名]
    #   戻り値: [list[dict]: 順位行]
    # }
    def standings(self, league_name: str) -> list[dict]:
        if league_name in self.season_standings_snapshot:
            self._record("standings_from_snapshot")
        return LeagueManager.standings(self, league_name)

    # {
    #   責務: [apply_headless_results: 無視される結果・二重適用・並べ替えの同点を記録しながら、参照の処理を行います]
    #   処理: [1: 適用前の消化済み試合と結果の重複を調べます; 2: 参照の処理を行います; 3: 直近の結果に同じ並び鍵があるかを記録します]
    #   引数: [results: 結果辞書の配列]
    #   戻り値: [None: 状態を更新します]
    # }
    def apply_headless_results(self, results: list[dict]) -> None:
        played = {str(fixture["id"]) for fixture in self.fixtures if fixture.get("played")}
        ids = [str(result.get("fixture_id")) for result in results]
        if len(ids) != len(set(ids)):
            self._record("duplicate_result")
        for result in results:
            if result.get("fulltime", True) is not True:
                self._record("fulltime_ignored")
            if str(result.get("fixture_id")) in played:
                self._record("already_played_ignored")
        LeagueManager.apply_headless_results(self, results)
        keys = [(str(item["league"]), int(item["round"]), str(item["home_name"])) for item in self.last_results]
        if len(keys) != len(set(keys)):
            self._record("sort_tie")

    # {
    #   責務: [complete_watched_fixture: 観戦試合の記録を行い、適用された場合を記録します]
    #   処理: [1: 適用前に未消化だったかと、現在日の記録済みの結果があったかを調べます; 2: 参照の処理を行います; 3: 未消化だったなら記録します。同日の結果があった場合も別に記録します]
    #   引数: [fixture_id: 試合ID; home_score: ホームの得点; away_score: アウェイの得点]
    #   戻り値: [list[dict]: 同日の残り]
    # }
    def complete_watched_fixture(self, fixture_id: str, home_score: int, away_score: int) -> list[dict]:
        target = self.fixture(fixture_id)
        was_open = target is not None and not target.get("played")
        had_same_day_results = any(int(result.get("day", -1)) == self.day for result in self.last_results)
        remaining = LeagueManager.complete_watched_fixture(self, fixture_id, home_score, away_score)
        if was_open:
            self._record("watched_completed")
            if had_same_day_results:
                self._record("watched_with_same_day_results")
        return remaining


# {
#   責務: [scenario_init: 検査の1シナリオの初期条件を決定的に作ります]
#   処理: [1: 構成（リーグ数・チーム数・名前・上位関係）をプロファイルと番号から決めます; 2: トーナメントと選択を決めます; 3: 初期条件を辞書で返します]
#   引数: [index: シナリオ番号]
#   戻り値: [dict: JSON互換の初期条件]
# }
def scenario_init(index: int) -> dict:
    profile = PROFILES[index % len(PROFILES)]
    rng = random.Random(SEED * 1000 + index)
    league_count = 3 if profile == "chain" else (1 if profile == "plain" and index % 2 else 2)
    names = list(LEAGUE_NAMES[:league_count])
    definitions = _definitions(rng, profile, names)
    team_counts = [rng.choice((3, 4, 5)) for _ in names]
    if profile == "lower_small" and league_count > 1:
        team_counts[-1] = 1
    team_choices, memberships, participations = _teams(rng, index, profile, names, team_counts)
    tournaments = _tournaments(rng, index, profile, names)
    selected_leagues = list(names)
    if rng.random() < 0.25 and len(selected_leagues) > 1:
        selected_leagues.pop()
    init = {
        "name": f"{profile}-{index:02d}",
        "profile": profile,
        "year": 1,
        "day": 1,
        "definitions": definitions,
        "tournaments": tournaments,
        "team_choices": team_choices,
        "memberships": memberships,
        "participations": participations,
        "selected_leagues": selected_leagues,
        "selected_tournaments": [entry["トーナメント名"] for entry in tournaments],
    }
    return init


# {
#   責務: [_definitions: リーグ定義の配列を作ります]
#   処理: [1: 各リーグの開幕日と最終節日を乱数で決めます; 2: 2番目以降に一つ上のリーグを設定します]
#   引数: [rng: 乱数; profile: プロファイル名; names: リーグ名の配列]
#   戻り値: [list[dict]: リーグ定義の配列]
# }
def _definitions(rng: random.Random, profile: str, names: list[str]) -> list[dict]:
    definitions: list[dict] = []
    for position, name in enumerate(names):
        entry: dict = {
            "リーグ名": name,
            "開幕日": rng.choice(START_DAYS),
            "最終節日": 1000 if profile == "backward" else rng.choice((120, 200, 330)),
        }
        if position > 0:
            entry["上位リーグ"] = names[position - 1]
        definitions.append(entry)
    return definitions


# {
#   責務: [_teams: 選択肢・所属・参加の初期値を作ります]
#   処理: [1: 各リーグのチーム数分の選択肢を作ります; 2: 名前の規則をプロファイルで変えます; 3: 三段の所属を試す場合は下位の一人を上位にも参加させます]
#   引数: [rng: 乱数; index: シナリオ番号; profile: プロファイル名; names: リーグ名の配列; team_counts: リーグごとのチーム数]
#   戻り値: [tuple: (選択肢の配列, 所属の辞書, 参加の辞書)]
# }
def _teams(
    rng: random.Random, index: int, profile: str, names: list[str], team_counts: list[int]
) -> tuple[list[dict], dict[str, str], dict[str, list[str]]]:
    team_choices: list[dict] = []
    memberships: dict[str, str] = {}
    participations: dict[str, list[str]] = {}
    counter = 0
    for league, count in zip(names, team_counts):
        for _ in range(count):
            team_id = f"t{index:02d}-{counter:02d}"
            if profile == "name_collision":
                name = rng.choice(COLLISION_NAMES)
            else:
                name = (
                    f"チーム{counter:02d}"
                    if profile not in ("tournament_odd", "backward")
                    else TEAM_NAME_POOL[counter % len(TEAM_NAME_POOL)]
                )
            team_choices.append({"id": team_id, "name": name, "short": name[:3], "league": league})
            memberships[team_id] = league
            participations[team_id] = [league]
            counter += 1
    if profile == "chain" and len(names) > 1:
        # 所属の所属を試すため、下位の一人を上位のリーグにも参加させます。
        first = next(choice for choice in team_choices if choice["league"] == names[-1])
        participations[str(first["id"])] = [names[0], names[-1]]
    return team_choices, memberships, participations


# {
#   責務: [_tournaments: トーナメント定義の配列を作ります]
#   処理: [1: 7の倍数以外のシナリオで1〜2件作ります; 2: 対象リーグを一覧か単独で決めます; 3: 前年順位方式を決めます]
#   引数: [rng: 乱数; index: シナリオ番号; profile: プロファイル名; names: リーグ名の配列]
#   戻り値: [list[dict]: トーナメント定義の配列]
# }
def _tournaments(rng: random.Random, index: int, profile: str, names: list[str]) -> list[dict]:
    tournaments: list[dict] = []
    if index % 7 != 0:
        for number in range(rng.randint(1, 2)):
            tournament: dict = {
                "トーナメント名": f"杯{index:02d}-{number}",
                "開始希望日": 400 if profile == "backward" else rng.choice((5, 40, 120, 200, 340)),
            }
            if rng.random() < 0.7:
                tournament["対象リーグ一覧"] = list(names)
            else:
                tournament["対象リーグ"] = rng.choice(names)
            if profile == "prior_ranking" or rng.random() < 0.2:
                tournament["参加方式"] = "前年順位"
                tournament["前年順位上限"] = rng.choice((1, 2, 3))
            tournaments.append(tournament)
    return tournaments


# {
#   責務: [data_tags_for: 初期条件から、データだけで決まる検査の事象を返します]
#   処理: [1: 三段の所属を調べます; 2: 上位リーグを持つ下位で2チーム未満があるかを調べます; 3: 同名チームの有無と複数所属の有無を調べます]
#   引数: [init: 初期条件]
#   戻り値: [list[str]: 事象名の並び]
# }
def data_tags_for(init: dict) -> list[str]:
    tags: set[str] = set()
    definitions = {str(entry["リーグ名"]): entry for entry in init["definitions"]}
    counts = {name: sum(1 for choice in init["team_choices"] if choice["league"] == name) for name in definitions}
    for name, entry in definitions.items():
        upper = str(entry.get("上位リーグ", ""))
        if upper and upper in definitions and str(definitions[upper].get("上位リーグ", "")) in definitions:
            tags.add("three_level_chain")
        if upper and counts[name] < 2:
            tags.add("lower_under_two")
    names = [choice["name"] for choice in init["team_choices"]]
    if len(names) != len(set(names)):
        tags.add("name_collision")
    if any(len(value) > 1 for value in init["participations"].values()):
        tags.add("multi_membership")
    return sorted(tags)


# {
#   責務: [snapshot: 検査に使う状態の全体を、深い複製の辞書で返します]
#   処理: [1: 年・日・試合・結果・所属・入替戦・進行・観戦・選択肢の所属・保存回数を写します; 2: 指定があれば年度履歴も写します]
#   引数: [stub: 代用品; include_history: 年度履歴を含めるか]
#   戻り値: [dict: JSON互換の状態]
# }
def snapshot(stub: SeasonStub, include_history: bool) -> dict:
    state: dict = {
        "year": stub.year,
        "day": stub.day,
        "fixtures": stub.fixtures,
        "last_results": stub.last_results,
        "league_memberships": stub.league_memberships,
        "league_participations": stub.league_participations,
        "season_standings_snapshot": stub.season_standings_snapshot,
        "promotion_events": stub.promotion_events,
        "tournament_progress": stub.tournament_progress,
        "watch_fixture_id": stub.watch_fixture_id,
        "team_signature": stub.team_signature,
        "choices": {team_id: choice.get("league") for team_id, choice in stub.choices_by_id.items()},
        "save_requests": stub.save_requests,
    }
    if include_history:
        state["history"] = stub.history
    return deepcopy(state)


# {
#   責務: [run_op: 1件の操作をPython参照で実行し、Godotと比べる形の結果を返します]
#   処理: [1: 操作名で分岐します; 2: 試合は識別子に、結果は値へ変換します]
#   引数: [stub: 代用品; op: 操作の辞書]
#   戻り値: [object: JSON互換の結果]
# }
_QUERY_OPS = frozenset(
    (
        "advance_day",
        "advance_to_next_matchday",
        "next_matchday",
        "ensure_playoffs",
        "fixtures_on_day",
        "complete_watched",
        "standings",
    )
)


# {
#   責務: [run_op: 1件の操作を代用品へ適用し、結果を返します]
#   処理: [1: 読取の操作なら問い合わせ側へ回します; 2: 変更の操作なら変更側へ回します; 3: 未知の操作は例外にします]
#   引数: [stub: 代用品; op: 操作の辞書]
#   戻り値: [object: 操作の結果（無い場合はNone）]
# }
def run_op(stub: SeasonStub, op: dict) -> object:
    kind = op["op"]
    if kind in _QUERY_OPS:
        return _run_query_op(stub, op)
    if kind in ("set_day", "set_watch", "set_selection", "apply_results", "record_result", "start_next_year"):
        return _run_mutation_op(stub, op)
    raise ValueError(f"未知の操作: {kind}")


# {
#   責務: [_run_query_op: 結果を返す操作（進行・問い合わせ）を代用品へ適用します]
#   処理: [1: 操作名で分岐して代用品の処理を呼びます; 2: 試合の結果は識別子の形に直します]
#   引数: [stub: 代用品; op: 操作の辞書]
#   戻り値: [object: 操作の結果]
# }
def _run_query_op(stub: SeasonStub, op: dict) -> object:
    kind = op["op"]
    if kind == "advance_day":
        return _fixture_id(stub.advance_day())
    if kind == "advance_to_next_matchday":
        return _fixture_id(stub.advance_to_next_matchday())
    if kind == "next_matchday":
        return stub.next_matchday()
    if kind == "ensure_playoffs":
        return [fixture["id"] for fixture in stub.ensure_promotion_playoffs()]
    if kind == "fixtures_on_day":
        found = stub.fixtures_on_day(op["day"], selected_only=op["selected_only"], unplayed_only=op["unplayed_only"])
        return [fixture["id"] for fixture in found]
    if kind == "complete_watched":
        remaining = stub.complete_watched_fixture(op["fixture_id"], op["home_score"], op["away_score"])
        return [fixture["id"] for fixture in remaining]
    return stub.standings(op["league"])


# {
#   責務: [_run_mutation_op: 状態を変える操作を代用品へ適用します]
#   処理: [1: 操作名で分岐して状態を変えます; 2: 結果を持たない操作はNoneを返します]
#   引数: [stub: 代用品; op: 操作の辞書]
#   戻り値: [None: 結果は無い]
# }
def _run_mutation_op(stub: SeasonStub, op: dict) -> None:
    kind = op["op"]
    if kind == "set_day":
        stub.day = int(op["day"])
    elif kind == "set_watch":
        stub.watch_fixture_id = str(op["fixture_id"])
    elif kind == "set_selection":
        stub.selected_leagues = set(op["leagues"])
        stub.selected_tournaments = set(op["tournaments"])
    elif kind == "apply_results":
        stub.apply_headless_results(op["results"])
    elif kind == "record_result":
        stub.record_result(stub.fixture(op["fixture_id"]), op["home_score"], op["away_score"], watched=op["watched"])
    else:
        stub._start_next_year()


# {
#   責務: [_fixture_id: 試合辞書から識別子を返します]
#   処理: [1: 無ければnullを返します; 2: あれば識別子を返します]
#   引数: [fixture: 試合辞書またはNone]
#   戻り値: [str | None: 試合ID]
# }
def _fixture_id(fixture: dict | None) -> str | None:
    return None if fixture is None else str(fixture["id"])


# {
#   責務: [_result_entry: 試合の結果1件を、ランダムな点数と例外的な変種で作ります]
#   処理: [1: 点数を作り、確率で引き分けにします; 2: 確率でfulltimeが偽・整数などの変種を付けます; 3: 記録用の数値を付けます]
#   引数: [rng: 乱数; fixture_id: 試合ID; tie_rate: 引き分けになる確率]
#   戻り値: [dict: 結果辞書]
# }
def _result_entry(rng: random.Random, fixture_id: str, tie_rate: float, variants: bool = True) -> dict:
    home = rng.randint(0, 3)
    away = home if rng.random() < tie_rate else rng.randint(0, 3)
    entry: dict = {
        "fixture_id": fixture_id,
        "home_score": home,
        "away_score": away,
        "home_shots": rng.randint(0, 20),
        "away_shots": rng.randint(0, 20),
        "home_possession": rng.choice((40.0, 50.5, 60.0)),
        "away_possession": rng.choice((40.0, 49.5, 60.0)),
        "goal_scorers": [],
        "engine_steps": rng.randint(1, 500),
    }
    roll = rng.random() if variants else 1.0
    if roll < 0.12:
        entry["fulltime"] = False
    elif roll < 0.18:
        entry["fulltime"] = 1
    return entry


# {
#   責務: [random_op: 現在の状態に合う次の操作を、乱数で選んで作ります]
#   処理: [1: 試合の候補を状態から集めます; 2: 操作の重みを決めて1つ選びます; 3: 選んだ操作の引数を状態から作ります]
#   引数: [rng: 乱数; stub: 代用品; profile: プロファイル名; tie_rate: 引き分けの確率]
#   戻り値: [dict: 操作の辞書]
# }
def random_op(rng: random.Random, stub: SeasonStub, profile: str, tie_rate: float) -> dict:
    ctx = _candidates(stub, tie_rate)
    weights = _op_weights(stub, profile, ctx["watch"], bool(ctx["open_tournament"]))
    names = list(weights)
    kind = rng.choices(names, weights=[weights[name] for name in names])[0]
    return _build_op(kind, rng, stub, ctx)


# {
#   責務: [_candidates: 操作の引数に使う試合の候補を状態から集めます]
#   処理: [1: 当日の未消化の選択試合を集めます; 2: 選択中の未消化試合と未消化のトーナメント試合を集めます; 3: 観戦中の試合を探します]
#   引数: [stub: 代用品; tie_rate: 引き分けの確率]
#   戻り値: [dict: 候補の辞書（due, open_selected, open_tournament, watch, tie_rate）]
# }
def _candidates(stub: SeasonStub, tie_rate: float) -> dict:
    due = stub.fixtures_on_day(stub.day, selected_only=True, unplayed_only=True)
    open_selected = [fixture for fixture in stub.fixtures if stub._fixture_selected(fixture) and not fixture.get("played")]
    open_tournament = [
        fixture for fixture in stub.fixtures if fixture.get("fixture_type") == "TOURNAMENT" and not fixture.get("played")
    ]
    watch = next((fixture for fixture in stub.fixtures if fixture["id"] == stub.watch_fixture_id), None)
    return {
        "due": due,
        "open_selected": open_selected,
        "open_tournament": open_tournament,
        "watch": watch,
        "tie_rate": tie_rate,
    }


# {
#   責務: [_op_weights: 状態に応じた操作の選ばれやすさ（重み）を決めます]
#   処理: [1: 基本の重みを置きます; 2: 観戦中の試合と未消化トーナメントがある時だけ加えます; 3: 年度切替は上限の年まで選びます]
#   引数: [stub: 代用品; profile: プロファイル名; watch: 観戦中の試合またはNone; has_tournament: 未消化のトーナメント試合の有無]
#   戻り値: [dict[str, float]: 操作名から重み]
# }
def _op_weights(stub: SeasonStub, profile: str, watch: dict | None, has_tournament: bool) -> dict[str, float]:
    weights: dict[str, float] = {
        "advance_to_next_matchday": 6,
        "advance_day": 2,
        "apply_results": 5,
        "set_watch": 3 if profile == "watch" else 1,
        "ensure_playoffs": 1,
        "standings": 1,
        "fixtures_on_day": 1,
        "set_selection": 0.4,
    }
    if watch is not None and not watch.get("played"):
        weights["complete_watched"] = 2
    if has_tournament:
        weights["record_result"] = 2
    if stub.year < MAX_SWITCH_YEAR:
        weights["start_next_year"] = 0.3
    return weights


# {
#   責務: [_build_op: 選ばれた操作の引数を候補から作ります]
#   処理: [1: 引数の要らない操作はそのまま返します; 2: 結果の適用・観戦・トーナメント結果は専用の作成関数へ回します; 3: 残りの操作は状態から引数を作ります]
#   引数: [kind: 操作名; rng: 乱数; stub: 代用品; ctx: _candidatesの候補]
#   戻り値: [dict: 操作の辞書]
# }
def _build_op(kind: str, rng: random.Random, stub: SeasonStub, ctx: dict) -> dict:
    if kind in ("advance_to_next_matchday", "advance_day", "ensure_playoffs"):
        return {"op": kind}
    if kind == "apply_results":
        return _apply_results_op(rng, stub, ctx)
    if kind == "set_watch":
        candidates = [fixture for fixture in ctx["open_selected"] if int(fixture["day"]) >= stub.day]
        if not candidates:
            return {"op": "advance_to_next_matchday"}
        return {"op": "set_watch", "fixture_id": str(rng.choice(candidates)["id"])}
    if kind == "complete_watched":
        return {
            "op": "complete_watched",
            "fixture_id": str(ctx["watch"]["id"]),
            "home_score": rng.randint(0, 3),
            "away_score": rng.randint(0, 3),
        }
    if kind == "record_result":
        return _record_result_op(rng, ctx)
    if kind == "fixtures_on_day":
        return {
            "op": "fixtures_on_day",
            "day": stub.day + rng.randint(0, 2),
            "selected_only": rng.random() < 0.8,
            "unplayed_only": rng.random() < 0.5,
        }
    if kind == "standings":
        return {"op": "standings", "league": rng.choice(stub.league_names)}
    if kind == "set_selection":
        leagues = [name for name in stub.league_names if rng.random() < 0.7] or stub.league_names[:1]
        tournaments = [entry["トーナメント名"] for entry in stub.tournaments if rng.random() < 0.7]
        return {"op": "set_selection", "leagues": leagues, "tournaments": tournaments}
    return {"op": "start_next_year"}


# {
#   責務: [_apply_results_op: 結果の適用操作を作ります]
#   処理: [1: 当日の試合の結果を作ります; 2: 確率で選択中の別試合と消化済みの試合を加えます; 3: 確率で同じ結果を複製して二重適用を試します; 4: 結果が無ければ節の進行に替えます]
#   引数: [rng: 乱数; stub: 代用品; ctx: _candidatesの候補]
#   戻り値: [dict: 操作の辞書]
# }
def _apply_results_op(rng: random.Random, stub: SeasonStub, ctx: dict) -> dict:
    tie_rate = ctx["tie_rate"]
    results = [_result_entry(rng, str(fixture["id"]), tie_rate) for fixture in ctx["due"]]
    if ctx["open_selected"] and rng.random() < 0.3:
        results.append(_result_entry(rng, str(rng.choice(ctx["open_selected"])["id"]), tie_rate))
    played = [fixture for fixture in stub.fixtures if fixture.get("played")]
    if played and rng.random() < 0.2:
        # 消化済みの試合へ再び結果を入れ、二重適用されないことを確かめます。
        results.append(_result_entry(rng, str(rng.choice(played)["id"]), tie_rate))
    if results and rng.random() < 0.15:
        results.append(deepcopy(results[0]))
    if not results:
        return {"op": "advance_to_next_matchday"}
    return {"op": "apply_results", "results": results}


# {
#   責務: [_record_result_op: トーナメントの試合への結果記録の操作を作ります]
#   処理: [1: 未消化のトーナメント試合から1件選びます; 2: 引き分けの確率で同点の点数を作ります]
#   引数: [rng: 乱数; ctx: _candidatesの候補]
#   戻り値: [dict: 操作の辞書]
# }
def _record_result_op(rng: random.Random, ctx: dict) -> dict:
    target = rng.choice(ctx["open_tournament"])
    tie = rng.random() < ctx["tie_rate"]
    home = rng.randint(0, 3)
    return {
        "op": "record_result",
        "fixture_id": str(target["id"]),
        "home_score": home,
        "away_score": home if tie else rng.randint(0, 3),
        "watched": False,
    }


# {
#   責務: [record_step: 操作を実行し、結果・保存回数・状態を記録します]
#   処理: [1: 操作を複製して実行し、保存回数の差を求めます; 2: 年度履歴は変化した時だけ含めて状態を記録します]
#   引数: [stub: 代用品; steps: 記録の配列（追記します）; op: 操作の辞書; last_history: 直前に記録した年度履歴の件数]
#   戻り値: [int: 記録後の年度履歴の件数]
# }
def record_step(stub: SeasonStub, steps: list[dict], op: dict, last_history: int) -> int:
    before = stub.save_requests
    result = run_op(stub, deepcopy(op))
    include_history = len(stub.history) != last_history
    steps.append(
        {
            "op": deepcopy(op),
            "result": deepcopy(result),
            "save_delta": stub.save_requests - before,
            "state": snapshot(stub, include_history),
        }
    )
    return len(stub.history)


# {
#   責務: [forced_op: 入替戦まで季節を進める定型の操作を、今の状態に合わせて作ります]
#   処理: [1: play_regularなら選択中の未消化のレギュラー試合を全て結果付きで消化する操作を作ります; 2: ensureなら入替戦の作成を作ります; 3: advanceなら次の試合日へ進める操作を作ります;
#       4: play_playoffなら当日の未消化の入替戦を消化する操作を作ります]
#   引数: [kind: 定型の種類; stub: 代用品; rng: 乱数; tie_rate: 引き分けの確率]
#   戻り値: [dict: 操作の辞書]
# }
def forced_op(kind: str, stub: SeasonStub, rng: random.Random, tie_rate: float) -> dict:
    if kind == "play_regular":
        open_regular = [
            fixture
            for fixture in stub.fixtures
            if fixture.get("fixture_type", "REGULAR") == "REGULAR"
            and not fixture.get("played")
            and stub._fixture_selected(fixture)
        ]
        if open_regular:
            return {
                "op": "apply_results",
                "results": [_result_entry(rng, str(fixture["id"]), tie_rate, False) for fixture in open_regular],
            }
        return {"op": "ensure_playoffs"}
    if kind == "ensure":
        return {"op": "ensure_playoffs"}
    if kind == "play_playoff":
        due = [
            fixture
            for fixture in stub.fixtures_on_day(stub.day, selected_only=True, unplayed_only=True)
            if fixture.get("fixture_type") == "PLAYOFF"
        ]
        if due:
            return {
                "op": "apply_results",
                "results": [_result_entry(rng, str(fixture["id"]), tie_rate, False) for fixture in due],
            }
    return {"op": "advance_to_next_matchday"}


# {
#   責務: [generate_scenario: 1シナリオの操作列と、各操作後のPython参照の状態を作ります]
#   処理: [1: 初期条件から代用品を作り初期状態を記録します; 2: 途中で定型の季節進行を入れ、年度切替を含む操作列を乱数で作って実行します; 3: 最後の状態に年度履歴を必ず含めます]
#   引数: [index: シナリオ番号]
#   戻り値: [dict: 初期条件・初期状態・操作と状態の列・事象]
# }
def generate_scenario(index: int) -> dict:
    init = scenario_init(index)
    profile = str(init["profile"])
    rng = random.Random(SEED * 7919 + index)
    stub = SeasonStub(init)
    initial = snapshot(stub, include_history=True)
    tie_rate = 0.5 if profile in ("playoff", "playoff_tie") else 0.35
    target = rng.randint(22, 30)
    switch_points = {target // 3, (2 * target) // 3}
    season_point = target // 4
    steps: list[dict] = []
    last_history = 0
    for position in range(target):
        if position == season_point:
            for kind in ("play_regular", "ensure", "advance", "play_playoff"):
                last_history = record_step(stub, steps, forced_op(kind, stub, rng, tie_rate), last_history)
        if position in switch_points:
            last_history = record_step(stub, steps, {"op": "set_day", "day": YEAR_END_DAY}, last_history)
            last_history = record_step(stub, steps, {"op": "advance_day"}, last_history)
        else:
            last_history = record_step(stub, steps, random_op(rng, stub, profile, tie_rate), last_history)
    if steps:
        steps[-1]["state"]["history"] = deepcopy(stub.history)
    return {
        "name": init["name"],
        "profile": profile,
        "init": init,
        "initial": initial,
        "steps": steps,
        "events": sorted(stub.events),
        "data_tags": data_tags_for(init),
    }


# {
#   責務: [digest_cases: 試合IDなどのSHA-256の先頭2バイトを、照合用に並べます]
#   処理: [1: 試合IDと日本語の固定文字列からダイジェストを計算します; 2: 先頭と2番目のバイトを記録します]
#   引数: [texts: 文字列の並び]
#   戻り値: [list[dict]: 文字列と先頭2バイト]
# }
def digest_cases(texts: list[str]) -> list[dict]:
    cases = []
    for text in texts:
        digest = hashlib.sha256(text.encode("utf-8")).digest()
        cases.append({"text": text, "first": digest[0], "second": digest[1]})
    return cases


# {
#   責務: [string_order_cases: 文字列の大小関係を、Pythonの比較で表にします]
#   処理: [1: 全ての組を作ります; 2: 左が右より小さいかをPythonの比較で記録します]
#   引数: [texts: 文字列の並び]
#   戻り値: [list[dict]: 左・右・小なりの結果]
# }
def string_order_cases(texts: tuple[str, ...]) -> list[dict]:
    cases = []
    for left in texts:
        for right in texts:
            cases.append({"left": left, "right": right, "less": left < right})
    return cases


# {
#   責務: [fixture_document: 検査用の全シナリオを、固定seedで決定的に作ります]
#   処理: [1: シナリオを順に作ります; 2: ダイジェストと文字列順の表を作ります; 3: 事象と件数を添えて一つの辞書にまとめます]
#   引数: []
#   戻り値: [dict: JSON互換のfixture]
# }
def fixture_document() -> dict:
    scenarios = [generate_scenario(index) for index in range(SCENARIO_COUNT)]
    events: set[str] = set()
    tags: set[str] = set()
    ids: list[str] = []
    for scenario in scenarios:
        events.update(scenario["events"])
        tags.update(scenario["data_tags"])
        ids.extend(str(fixture["id"]) for fixture in scenario["initial"]["fixtures"])
    return {
        "seed": SEED,
        "scenarios": scenarios,
        "digest_cases": digest_cases(sorted(set(ids)) + list(STRING_CASES)),
        "string_order_cases": string_order_cases(STRING_CASES),
        "events": sorted(events),
        "data_tags": sorted(tags),
        "counts": {
            "scenarios": len(scenarios),
            "steps": sum(len(scenario["steps"]) for scenario in scenarios),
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
        output.write_text(json.dumps(fixture_document(), ensure_ascii=False) + "\n", encoding="utf-8")
        return output, before
    finally:
        assert_sources_unchanged(before)


__all__ = ("FIXTURE_ROOT", "SeasonStub", "fixture_document", "write_fixture")
