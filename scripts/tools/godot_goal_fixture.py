"""得点（handle_goal）をPython実装で動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.match.match_engine import Match
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_set_piece_fixture import add_bench, make_cases as make_base_cases
from scripts.tools.godot_set_piece_fixture import set_pending, setup
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/goal"
SIDES = ("HOME", "AWAY")
TOUCHES = ("own", "opponent", "none")
PRIOR_COUNTS = (0, 3, 7, 8)
CONFIDENCE_LEVELS = (0.0, 0.01, 0.02, 0.3, 0.5, 0.97, 0.99, 1.0)
NO_PENDING = {"HOME": {"tactic": None, "substitution": None}, "AWAY": {"tactic": None, "substitution": None}}
CASE_COUNT = 24


# {
#   責務: [make_cases: 得点の条件を、得点側・最後に触れた者・既存の得点者数の全組合せで振ります]
#   処理: [1: 既存のセットプレー条件を土台に配置・時刻・交代待ちを使う; 2: 得点側（HOME・AWAY）、最後の接触（得点側・失点側・無し）、既存の得点者数（0・3・7・8）を順に回す; 3: 得点側の接触では前半は交代待ちの選手を最後の接触者にして、交代後の差し替えも通す; 4: 全選手の自信を境界値を含めて振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    cases = []
    for index, base in enumerate(make_base_cases()[:CASE_COUNT]):
        extra = random.Random(9900 + index)
        side = SIDES[index % 2]
        other = SIDES[1 - index % 2]
        touch = TOUCHES[(index // 2) % 3]
        pending = base["pending"] if index % 3 != 2 else NO_PENDING
        substitution = pending[side]["substitution"]
        if touch == "own":
            last_touch = substitution["out"] if substitution is not None and index < CASE_COUNT // 2 else f"{side}:{extra.randrange(11)}"
        elif touch == "opponent":
            last_touch = f"{other}:{extra.randrange(11)}"
        else:
            last_touch = None
        prior = [[extra.randrange(0, 95), f"得点者{n}"] for n in range(PRIOR_COUNTS[(index // 6) % len(PRIOR_COUNTS)])]
        names = list(base["players"])
        cases.append({
            **base, "kind": "GOAL", "scoring": side, "seed": 9950 + index, "prior": prior,
            "players": {name: {**spec, "sent_off": False} for name, spec in base["players"].items()},
            "ball_owner": None, "ball_intended": None, "last_touch": last_touch, "pending": pending,
            "confidence": {name: extra.choice(CONFIDENCE_LEVELS) for name in names},
        })
    return cases


# {
#   責務: [observe: 得点後の得点・案内・得点者・自信・位置を比較用の値にします]
#   処理: [1: 両チームの得点と時計・案内を集める; 2: 得点者の履歴を集める; 3: ボールの位置・保持・最後の接触を集める; 4: 全選手の位置・目標・自信を集める]
#   引数: [match: 検証試合; names: 選手から名前]
#   戻り値: [dict: 比較用の値]
# }
def observe(match, names: dict) -> dict:
    ball = match.ball
    return {
        "score": [match.home.score, match.away.score],
        "clock": [match.game_time, match.simulation_elapsed, match.banner, match.banner_timer],
        "goal_scorers": [[minute, name] for minute, name in match.goal_scorers],
        "ball": {"pos": [ball.pos.x, ball.pos.y], "z": ball.z, "vel": [ball.vel.x, ball.vel.y],
                 "owner": names.get(id(ball.owner)), "last_touch": names.get(id(ball.last_touch))},
        "players": {
            names[id(p)]: {"pos": [p.pos.x, p.pos.y], "target": [p.target.x, p.target.y], "stamina": p.stamina, "confidence": p.confidence}
            for team in match.teams for p in team.players
        },
    }


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、得点処理後の観測を返します]
#   処理: [1: 既存のsetupで配置し、乱数・交代待ち・自信・得点者の履歴を設定; 2: 案内を0にしhandle_goalを呼ぶ; 3: 交代後の名簿から名前の表を作り観測; 4: イベントと乱数の次値を記録]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    setup(match, players, case)
    match.rng = random.Random(case["seed"])
    match.home.rng = match.away.rng = match.rng
    match._event_history = []
    set_pending(match, players, case)
    for name, player in players.items():
        player.confidence = case["confidence"][name]
    match.ball.last_touch = players[case["last_touch"]] if case["last_touch"] else None
    match.goal_scorers = [(minute, name) for minute, name in case["prior"]]
    match.banner_timer = 0.0
    match.simulation_elapsed = 0.0
    match.handle_goal(match.home if case["scoring"] == "HOME" else match.away)
    # 交代で名簿が変わるため、名前の表は処理後の名簿から作る。
    names = {id(p): side + ":" + str(i) for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    observed = {"after": observe(match, names), "events": [event.text for event in match._event_history], "rng_next": match.rng.random()}
    return {**case, "expected": observed}


# {
#   責務: [write_goal_fixture: 全ケースを実行し、fixtureの"goal"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力へ控えを加える; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_goal_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        add_bench(document)
        home, away, _, _ = restore_contract_input(document["input"])
        document["goal"] = {"cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
