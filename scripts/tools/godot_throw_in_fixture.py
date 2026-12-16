"""スローインの開始と実行（start_throw_in・update_throw_in）をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match.match_engine import Match
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_set_piece_fixture import add_bench, make_cases as make_base_cases
from scripts.tools.godot_set_piece_fixture import roster, set_pending, setup
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/throw_in"
OFFSETS = (0.0, 4.0, 9.0, 18.0)
MATE_MODES = ("keep", "ring", "far", "near", "keep")
MATE_SCALE = {"ring": 450.0, "near": 120.0, "far": 80.0}
DT_SETS = (
    [0.05, 0.1, 0.2],
    [1.0, 1.0, 1.0, 1.0, 1.0, 1.0],
    [0.2, 0.2, 0.2, 0.2, 0.2, 0.2, 2.0, 5.0],
    [1.3, 1.3, 2.0, 1.0],
    [0.05, 1.2, 0.1, 1.5, 0.1],
)
CASE_COUNT = 168


# {
#   責務: [make_cases: スローインの条件を既存のセットプレー条件を土台に振ります]
#   処理: [1: 既存ケースの選手配置・能力・疲労・交代待ちを土台にする; 2: 境界の上下・左右の外へのボール位置と最後の接触者（無しを含む）を振る; 3: 投げ・パス・知性の能力を振る; 4: 投げ手の接近位置からのずれ・全員の到着・味方の配置（そのまま・周囲・遠方・近く）・刻み幅を振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    cases = []
    for index, base in enumerate(make_base_cases()[:CASE_COUNT]):
        extra = random.Random(8000 + index)
        names = list(base["players"])
        high = extra.random() < 0.6
        level = lambda: extra.uniform(0.6, 1.0) if high else extra.choice([0.0, 0.3, 0.69, 0.7, 1.0]) if extra.random() < 0.5 else extra.random()
        stats = {name: {"throw_in": level(), "pass_power": level(), "intelligence": level()} for name in names}
        # 上下の外へ出し、左右はラインの外・内の両方へ振って位置の丸めを試す。
        x_mode = (index // 2) % 4
        x = [extra.uniform(FIELD.left + 20, FIELD.right - 20), FIELD.left - extra.uniform(0, 40), FIELD.right + extra.uniform(0, 40), extra.uniform(FIELD.left + 20, FIELD.right - 20)][x_mode]
        y = FIELD.top - extra.uniform(1, 30) if index % 2 == 0 else FIELD.bottom + extra.uniform(1, 30)
        cases.append({
            **base, "kind": "THROW_IN", "executes": [], "apply_pending": index % 3 != 2, "seed": 9400 + index,
            "ball": [x, y], "last_touch": None if index % 7 == 3 else extra.choice(names), "stats": stats,
            "offset": extra.choice(OFFSETS), "settled": index % 6 == 1, "mate_mode": MATE_MODES[index % len(MATE_MODES)],
            "mate_offsets": {name: [extra.uniform(-1, 1), extra.uniform(-1, 1)] for name in names},
            "dts": DT_SETS[index % len(DT_SETS)],
        })
    return cases


# {
#   責務: [observe: スローインの状態を比較用の値にします]
#   処理: [1: 投げ状態は有効な間だけ位置・接近位置・経過・準備秒を集める; 2: 目標位置・ボール・判断待ち・再開回数・全選手を集める]
#   引数: [match: 検証試合; names: 選手から名前; side_of: チームから側の名前]
#   戻り値: [dict: 比較用の値]
# }
def observe(match, names: dict, side_of) -> dict:
    throw_in = {"team": None, "thrower": None}
    if match.throw_in_team is not None:
        throw_in = {
            "team": side_of(match.throw_in_team), "thrower": names[id(match.thrower)], "spot": [match.throw_in_spot.x, match.throw_in_spot.y],
            "approach": [match.restart_approach.x, match.restart_approach.y], "elapsed": match.restart_elapsed, "stoppage_timer": match.stoppage_timer,
        }
    ball = match.ball
    return {
        "throw_in": throw_in, "decision_timer": match.decision_timer, "counts": dict(match.restart_counts),
        "targets": {names[id(p)]: [v.x, v.y] for p, v in match.set_piece_targets.items()},
        "ball": {
            "pos": [ball.pos.x, ball.pos.y], "z": ball.z, "vel": [ball.vel.x, ball.vel.y], "vz": ball.vertical_speed,
            "owner": names.get(id(ball.owner)), "intended": names.get(id(ball.intended)), "last_touch": names.get(id(ball.last_touch)),
            "catch_forbidden": ball.catch_forbidden, "keeper_response": ball.last_keeper_response, "curve_acceleration": ball.curve_acceleration,
            "curve_vector": [ball.curve_vector.x, ball.curve_vector.y], "knuckle": ball.knuckle_amplitude, "flight_type": ball.flight_type,
            "serial": ball.flight_serial, "pickup_lock": ball.pickup_lock,
        },
        "players": {
            names[id(p)]: {
                "pos": [p.pos.x, p.pos.y], "target": [p.target.x, p.target.y], "action": p.action_command.name,
                "movement": p.movement_command.name, "stamina": p.stamina, "velocity": [p.motion_velocity.x, p.motion_velocity.y],
                "command_target": [p.command_target.x, p.command_target.y], "action_timer": p.action_timer,
            }
            for team in match.teams for p in team.players
        },
    }


# {
#   責務: [arrange_mates: 投げ手の味方を投げ手の周りへ並べ替えます]
#   処理: [1: そのままなら何もしない; 2: モードごとの大きさで投げ手からのずれを置き、遠方は場の反対側へ900ずらす; 3: 場内へ丸める]
#   引数: [match: 検証試合; thrower: 投げ手; case: ケース; names: 選手から名前]
#   戻り値: [None]
# }
def arrange_mates(match, thrower, case: dict, names: dict) -> None:
    mode = case["mate_mode"]
    if mode == "keep":
        return
    far = (900.0 if thrower.pos.x < FIELD.centerx else -900.0) if mode == "far" else 0.0
    for player in thrower.team.players:
        if player is not thrower:
            dx, dy = case["mate_offsets"][names[id(player)]]
            player.pos.update(
                min(max(thrower.pos.x + dx * MATE_SCALE[mode] + far, FIELD.left + 6), FIELD.right - 6),
                min(max(thrower.pos.y + dy * MATE_SCALE[mode], FIELD.top + 6), FIELD.bottom - 6),
            )


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、開始直後と刻みごとの観測を返します]
#   処理: [1: 既存のsetupで配置し、投げ・パス・知性の能力を上書き; 2: 交代待ちを書きstart_throw_inを実行; 3: 全員の到着・投げ手のずれ・味方の配置を設定; 4: 刻みごとにupdate_throw_inを呼び観測; 5: 名簿・イベント・乱数の次値を記録]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    setup(match, players, case)
    for name, player in players.items():
        stats = case["stats"][name]
        player.throw_in_skill, player.pass_power, player.intelligence = stats["throw_in"], stats["pass_power"], stats["intelligence"]
    match.rng = random.Random(case["seed"])
    match.home.rng = match.away.rng = match.rng
    match._event_history = []
    if case["apply_pending"]:
        set_pending(match, players, case)
    match.start_throw_in()
    names = {id(p): side + ":" + str(i) for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    side_of = lambda team: None if team is None else ("HOME" if team is match.home else "AWAY")
    thrower = match.thrower
    first = observe(match, names, side_of)
    start = {"observed": first, "roster": roster(match), "events": [event.text for event in match._event_history]}
    if case["settled"]:
        for player, target in match.set_piece_targets.items():
            player.pos.update(target)
    thrower.pos.update(match.restart_approach.x + case["offset"], match.restart_approach.y)
    arrange_mates(match, thrower, case, names)
    steps = []
    for dt in case["dts"]:
        match.update_throw_in(dt)
        steps.append(observe(match, names, side_of))
    observed = {"start": start, "steps": steps, "events": [event.text for event in match._event_history], "rng_next": match.rng.random()}
    return {**case, "expected": observed}


# {
#   責務: [write_throw_in_fixture: 全ケースを実行し、fixtureの"throw_in"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力へ控えを加える; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_throw_in_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        add_bench(document)
        home, away, _, _ = restore_contract_input(document["input"])
        document["throw_in"] = {"cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
