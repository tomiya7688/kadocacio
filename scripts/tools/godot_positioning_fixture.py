"""陣形の基準位置（shape_position）と依存する値をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match.match_engine import Match
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/positioning"
TACTICS = ("ULTRA_ATTACK", "ATTACK", "BALANCE", "DEFEND", "ULTRA_DEFEND", "NO_INSTRUCTION", "RANDOM", "RANDOM", "UNKNOWN")
PERSONAL_TACTICS = ("ULTRA_ATTACK", "ATTACK", "BALANCE", "DEFEND", "ULTRA_DEFEND", "UNKNOWN")
LEVELS = (0.0, 0.25, 0.5, 0.75, 1.0)
TIMERS = (0.0, 0.0, 0.3, 2.5, 5.0)
PROGRESS_POINTS = (0.0, 0.035, 0.1, 0.5, 0.955, 1.0)
# Python の round(x, 2) と "%.2f" が分かれない境界値（二進で半端な値と同点の値を含む）。
ROUND_BOUNDARY_VALUES = (1.005, 0.285, 2.675, 0.125, 0.375, 1.115, 0.005, 0.115, 1.015, -0.001)


# {
#   責務: [make_cases: 陣形の基準位置の条件を乱数で振ります]
#   処理: [1: 両チームの戦術（RANDOMと未知を含む）・ゾーン手前奥・忠実さを振る; 2: ボールの位置を左右端・中央・ランダムから選ぶ; 3: カウンターとカテナチオの残り秒（0と正）を振る; 4: 選手ごとに個人戦術・忠実さ・認識・徘徊・能力・体力・会場役割を振り、時々配置を変える]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    rng = random.Random(129)
    names = [side + ":" + str(number) for side in ("HOME", "AWAY") for number in range(11)]
    ball_x_edges = (FIELD.left, FIELD.right, FIELD.centerx, FIELD.left + 1.0, FIELD.right - 1.0)
    cases = []
    for index in range(200):
        players = {}
        for name in names:
            level = (lambda: rng.choice(LEVELS) if rng.random() < 0.4 else rng.random())
            players[name] = {
                "personal_tactic": rng.choice(PERSONAL_TACTICS), "loyalty": level(), "zone_awareness": level(),
                "position_awareness": level(), "roam": [rng.uniform(-120.0, 120.0), rng.uniform(-90.0, 90.0)],
                "steal": level(), "physical": level(), "intelligence": level(), "mental": level(), "fatigue_resistance": level(),
                "stamina_ratio": rng.choice([1.0, 1.0, 0.6, 0.1, 0.0]), "venue_role": rng.choice(["NEUTRAL", "HOME", "AWAY"]),
                "home": [rng.random(), rng.random()] if rng.random() < 0.15 else None,
            }
        cases.append({
            "home_tactic": rng.choice(TACTICS), "away_tactic": rng.choice(TACTICS),
            "zone": {"HOME": [rng.randint(1, 9), rng.randint(1, 9)], "AWAY": [rng.randint(1, 9), rng.randint(1, 9)]},
            "discipline": {"HOME": rng.choice(LEVELS + (rng.random(),)), "AWAY": rng.choice(LEVELS + (rng.random(),))},
            "ball": [rng.choice(ball_x_edges) if rng.random() < 0.45 else rng.uniform(FIELD.left, FIELD.right),
                     rng.choice((FIELD.top, FIELD.bottom, FIELD.centery)) if rng.random() < 0.3 else rng.uniform(FIELD.top, FIELD.bottom)],
            "counterattack": {"HOME": rng.choice(TIMERS), "AWAY": rng.choice(TIMERS)},
            "catenaccio": {"HOME": rng.choice(TIMERS), "AWAY": rng.choice(TIMERS)},
            "players": players,
        })
    return cases


# {
#   責務: [setup: 戦術・ゾーン・忠実さ・選手の属性とボールの位置をケースどおりに設定します]
#   処理: [1: チームの戦術・ゾーン・忠実さとカウンター・カテナチオの残り秒を設定; 2: 配置を変える選手のhome_xとhome_yを変えてzone_rankを割り当て直す; 3: 選手ごとの個人戦術・忠実さ・認識・徘徊・能力・体力・会場役割を設定; 4: ボールを置き、shape_positionのキャッシュを無効にする]
#   引数: [match: 検証試合; players: 名前から選手; case: ケース]
#   戻り値: [void]
# }
def setup(match, players: dict, case: dict) -> None:
    for side, team in (("HOME", match.home), ("AWAY", match.away)):
        team.tactic = case[side.lower() + "_tactic"]
        team.zone_near, team.zone_far = case["zone"][side]
        team.tactical_discipline = case["discipline"][side]
        match.counterattack_timer[team] = case["counterattack"][side]
        match.catenaccio_timer[team] = case["catenaccio"][side]
    for name, player in players.items():
        spec = case["players"][name]
        if spec["home"] is not None:
            player.home_x, player.home_y = spec["home"]
    match.home.assign_zone_ranks()
    match.away.assign_zone_ranks()
    for name, player in players.items():
        spec = case["players"][name]
        player.personal_tactic = spec["personal_tactic"]
        player.tactical_loyalty, player.zone_awareness = spec["loyalty"], spec["zone_awareness"]
        player.position_awareness = spec["position_awareness"]
        player.roam.update(spec["roam"][0], spec["roam"][1])
        player.steal_technique, player.physical_play_quality = spec["steal"], spec["physical"]
        player.intelligence, player.mental, player.fatigue_resistance = spec["intelligence"], spec["mental"], spec["fatigue_resistance"]
        player.stamina = spec["stamina_ratio"] * player.stamina_max
        player.venue_role = spec["venue_role"]
    match.ball.pos.update(case["ball"][0], case["ball"][1])
    match._shape_position_cache = None


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、全選手の基準位置と依存値を記録します]
#   処理: [1: 設定後に各選手のキャッシュを空にして毎回の計算結果を得る; 2: 保持あり・なしの両方で基準位置を記録; 3: zone_rankと戦術係数（数値のみ）、ボール進行度、進行度から世界xへの変換を記録]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    setup(match, players, case)
    positions = {"POSSESSION": {}, "NO_POSSESSION": {}}
    settings = {}
    for name, player in players.items():
        player._tactical_cache_key = player._tactical_cache_raw_key = player._tactical_cache_value = None
        settings[name] = {key: value for key, value in player.team.tactical_settings(player).items() if key != "label"}
        for label, possession in (("POSSESSION", True), ("NO_POSSESSION", False)):
            player._tactical_cache_key = player._tactical_cache_raw_key = player._tactical_cache_value = None
            point = match.shape_position(player, possession)
            positions[label][name] = [point.x, point.y]
    expected = {
        "positions": positions, "settings": settings,
        "zone_rank": {name: player.zone_rank for name, player in players.items()},
        "ball_progress": {"HOME": match.team_progress(match.home, match.ball.pos.x), "AWAY": match.team_progress(match.away, match.ball.pos.x)},
        "world_x": {"HOME": [match.progress_to_world_x(match.home, p) for p in PROGRESS_POINTS],
                    "AWAY": [match.progress_to_world_x(match.away, p) for p in PROGRESS_POINTS]},
    }
    return {**case, "expected": expected, "progress_points": list(PROGRESS_POINTS)}


# {
#   責務: [make_tactical_sequences: 戦術係数のキャッシュ経路を通す呼び出し列を作り、Python実装の結果を記録します]
#   処理: [1: 一つの試合を作り、選手・戦術ごとに列を作る; 2: 同じ値の再呼び出し（丸め前の鍵が一致）・0.001ずつのずれ（丸め後の鍵だけ一致）・大きな変化（再計算）・キャッシュ無効化後の再計算を順に呼ぶ; 2b: 丸めの境界値を規律と忠実さに一つずつ与えて無効化後に再計算する; 3: キャッシュを空にせず呼び出し順どおりに結果（数値のみ）を記録する]
#   引数: [home: HOME入力; away: AWAY入力]
#   戻り値: [list: 手順（側・番号・戦術・個人戦術・忠実さ・無効化の有無・期待値）]
# }
def make_tactical_sequences(home: dict, away: dict) -> list[dict]:
    rng = random.Random(131)
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    steps = []
    tactics = ("ATTACK", "DEFEND", "RANDOM", "NO_INSTRUCTION", "BALANCE", "ULTRA_ATTACK")

    def call(side: str, number: int, tactic: str, personal: str, discipline: float, loyalty: float, reset: bool) -> None:
        team = match.home if side == "HOME" else match.away
        player = team.players[number]
        if reset:
            player._tactical_cache_key = player._tactical_cache_raw_key = player._tactical_cache_value = None
        team.tactic, team.tactical_discipline = tactic, discipline
        player.personal_tactic, player.tactical_loyalty = personal, loyalty
        result = {key: value for key, value in team.tactical_settings(player).items() if key != "label"}
        steps.append({"side": side, "number": number, "tactic": tactic, "personal_tactic": personal,
                      "discipline": discipline, "loyalty": loyalty, "reset": reset, "expected": result})

    for index in range(22):
        side, number = ("HOME", "AWAY")[index % 2], (index * 3) % 11
        tactic, personal = tactics[index % len(tactics)], rng.choice(PERSONAL_TACTICS)
        discipline, loyalty = round(rng.random(), 2), round(rng.random(), 2)
        call(side, number, tactic, personal, discipline, loyalty, False)
        call(side, number, tactic, personal, discipline, loyalty, False)
        call(side, number, tactic, personal, discipline + 0.001, loyalty, False)
        call(side, number, tactic, personal, discipline + 0.001, loyalty + 0.002, False)
        call(side, number, tactic, personal, discipline + 0.001, loyalty + 0.002, False)
        call(side, number, tactic, personal, discipline, loyalty + 0.001, False)
        call(side, number, tactic, personal, rng.random(), rng.random(), False)
        call(side, number, tactic, personal, discipline, loyalty, True)
        call(side, number, tactic, rng.choice(PERSONAL_TACTICS), discipline, loyalty, False)
    # 丸めの境界値を忠実さ・さらに規律の両方に与え、Godot の丸めと Python の round(x, 2) の一致を検査する。
    for index, value in enumerate(ROUND_BOUNDARY_VALUES):
        side, number = ("HOME", "AWAY")[index % 2], (index * 5) % 11
        tactic, personal = tactics[index % len(tactics)], PERSONAL_TACTICS[index % len(PERSONAL_TACTICS)]
        call(side, number, tactic, personal, value, 0.5, True)
        call(side, number, tactic, personal, 0.5, value, True)
    return steps


# {
#   責務: [write_positioning_fixture: 全ケースを実行し、fixtureの"positioning"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力を生成; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_positioning_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["positioning"] = {"cases": [run_case(home, away, case) for case in make_cases()],
                                    "tactical_sequences": make_tactical_sequences(home, away)}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
