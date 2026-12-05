"""パス・シュート・クリアの解放（弾道・結果・種類）をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.core.simulation_geometry import Vec2
from scripts.match.match_engine import Match
from scripts.match.pass_route import PassRoute
from scripts.match.player_command import PlayerCommand
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/release"
ACTIONS = ("PASS", "THROUGH_PASS", "CROSS", "GOAL_KICK", "CORNER_KICK")
PASS_SKILLS = ("IDLE", "IDLE", "SKILL_BLIND_FEED", "SKILL_SIGNAL_LINK")
SHOT_SKILLS = ("IDLE", "IDLE", "SKILL_ARC_CURVE", "SKILL_WOBBLE_BALL", "SKILL_MAGIC_PLACE_KICK", "SKILL_SLIDE_FINISH", "SKILL_CHANCE_SENSOR", "SKILL_CARRY_SHOT",
               "SKILL_HALFWAY_CANNON", "SKILL_CANNON_MIDDLE", "SKILL_LAST_CHANCE_CANNON", "SKILL_DIRECT_VOLLEY", "SKILL_SET_AND_SHOOT")
BALL_FIELDS = ("curve_acceleration", "knuckle_amplitude", "knuckle_phase", "flight_type", "flight_serial", "shot_serial", "shot_deception",
               "shot_outcome", "pass_outcome", "pass_brake", "eye_contact_bonus", "catch_forbidden", "last_keeper_response", "pickup_lock")


# {
#   責務: [make_cases: 乱数で配置・能力状態・経路の値を振った解放ケースを作ります]
#   処理: [1: パスは位置・守備者・経路・行動・疲労・計画先を振る; 2: シュートは位置・GK位置・チームを振る; 3: クリアは目標なし・味方・相手・退場を振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    rng = random.Random(7)
    cases = []
    for index in range(90):
        x, y = rng.uniform(FIELD.left + 200, FIELD.right - 200), rng.uniform(FIELD.top + 150, FIELD.bottom - 150)
        destination = [x + rng.uniform(-420, 420), y + rng.uniform(-380, 380)]
        if index % 9 == 0:
            destination = [FIELD.left + rng.uniform(5, 30), y]
        cases.append({"kind": "pass", "seed": 1000 + index, "owner": ["HOME:1", "AWAY:4"][index % 2], "ratio": rng.choice([1.0, 0.6, 0.15]),
                      "owner_pos": [x, y], "action": ACTIONS[index % 5], "set_piece": rng.choice([0.0, 0.0, 0.7]),
                      "opponent": [x + rng.uniform(-300, 300), y + rng.uniform(-300, 300)], "no_opponent": index % 11 == 5,
                      "opponent_velocity": [rng.uniform(-60, 60), rng.uniform(-60, 60)], "planned": index % 3 != 0,
                      "route": {"destination": destination, "flight_time": rng.uniform(0.3, 1.6), "interception_risk": rng.random(),
                                "receiver_margin": rng.uniform(-1.0, 1.0), "touchline_margin": rng.uniform(-20, 140),
                                "lane_clearance": 100.0, "opponent_clearance": 100.0},
                      "planned_destination": [destination[0] + rng.uniform(-60, 60), destination[1] + rng.uniform(-60, 60)],
                      "skill": rng.choice(PASS_SKILLS)})
    for index in range(70):
        cases.append({"kind": "shot", "seed": 2000 + index, "owner": ["HOME:3", "AWAY:5"][index % 2], "ratio": rng.choice([1.0, 0.5, 0.1]),
                      "owner_pos": [rng.uniform(FIELD.left + 300, FIELD.right - 300), rng.uniform(FIELD.top + 250, FIELD.bottom - 250)],
                      "set_piece": rng.choice([0.0, 0.0, 0.8]), "keeper_y": rng.uniform(FIELD.top + 500, FIELD.bottom - 500),
                      "skill": rng.choice(SHOT_SKILLS), "shadow": rng.random() < 0.2, "corner": rng.random() < 0.3})
    for index in range(40):
        owner_pos = [rng.uniform(FIELD.left + 300, FIELD.right - 300), rng.uniform(FIELD.top + 200, FIELD.bottom - 200)]
        target_pos = [rng.uniform(FIELD.left + 300, FIELD.right - 300), rng.uniform(FIELD.top + 200, FIELD.bottom - 200)]
        cases.append({"kind": "clear", "seed": 3000 + index, "owner": ["HOME:2", "AWAY:2"][index % 2], "ratio": rng.choice([1.0, 0.4]),
                      "owner_pos": owner_pos, "target": [None, "mate", "opponent", "sent_off"][index % 4], "target_pos": target_pos})
    return cases


# {
#   責務: [snapshot: 解放後のボール・選手・集計・通知の観測値を写します]
#   処理: [1: ボールの全項目; 2: 蹴る選手と受け手の行動; 3: 集計・判断待ち・通知・乱数位置]
#   引数: [match: 検証試合; players: IDから選手; ids: 選手参照からID; owner: 蹴る選手; target: 受け手; events: 通知; planned: 連携走の記録; rng: 乱数]
#   戻り値: [dict: 比較用の値]
# }
def snapshot(match, ids, owner, target, events, planned, rng) -> dict:
    ball = match.ball
    result = {"position": [ball.pos.x, ball.pos.y, ball.z], "velocity": [ball.vel.x, ball.vel.y, ball.vertical_speed],
              "curve_vector": [ball.curve_vector.x, ball.curve_vector.y], "intended_destination": [ball.intended_destination.x, ball.intended_destination.y],
              **{key: getattr(ball, key) for key in BALL_FIELDS}, "owner": ids.get(id(ball.owner)), "last_touch": ids.get(id(ball.last_touch)),
              "intended": ids.get(id(ball.intended)), "decision_timer": match.decision_timer, "events": list(events), "planned": planned,
              "pass_counts": dict(match.pass_outcome_counts), "shot_counts": dict(match.shot_outcome_counts), "shots": owner.team.shots,
              "last_pass_type": owner.last_pass_type, "shadow_timer": owner.shadow_striker_timer, "last_shot_type": owner.last_shot_type,
              "counter": {"HOME": match.counterattack_timer[match.home], "AWAY": match.counterattack_timer[match.away]},
              "rng_next": rng.random()}
    if target is not None:
        result["target_action"] = [target.action_command.name, target.action_timer, target.command_target.x, target.command_target.y]
    return result


# {
#   責務: [setup: 全選手を遠くへ離して基準状態にし、蹴る選手とボールを設定します]
#   処理: [1: 選手を格子配置し行動を基準へ; 2: 蹴る選手の位置・疲労・行動を設定; 3: ボール初期値を設定]
#   引数: [match: 検証試合; players: IDから選手; case: ケース]
#   戻り値: [PlayerState: 蹴る選手]
# }
def setup(match, players, case):
    for index, player in enumerate(players.values()):
        player.pos.update(FIELD.left + 100 + (index % 12) * 150, FIELD.bottom - 120 - (index // 12) * 100)
        player.motion_velocity.update(0, 0)
        player.sent_off = False
        player.action_command, player.technique_command, player.skill_command = PlayerCommand.HOLD_POSITION, PlayerCommand.IDLE, PlayerCommand.IDLE
        player.action_timer = 0.0
        player.command_target.update(0, 0)
    owner = players[case["owner"]]
    owner.pos.update(case["owner_pos"])
    owner.stamina = case["ratio"] * owner.stamina_max
    ball = match.ball
    ball.owner, ball.last_touch, ball.intended = owner, None, None
    ball.pos.update(owner.pos)
    ball.vel.update(11, -7)
    ball.z, ball.vertical_speed = 0.0, 0.0
    match.decision_timer = 0.0
    return owner


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、解放後の観測を返します]
#   処理: [1: 配置と乱数を設定; 2: 種別ごとの解放を実行; 3: 観測を取る]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    ids = {id(p): name for name, p in players.items()}
    owner = setup(match, players, case)
    events, planned, target = [], [], None
    match.add_event = events.append
    owner.action_command = PlayerCommand[case["action"]] if case["kind"] == "pass" else PlayerCommand.HOLD_POSITION
    owner.skill_command = PlayerCommand[case["skill"]] if "skill" in case else PlayerCommand.IDLE
    if case["kind"] == "shot":
        owner.shadow_striker_timer = 0.6 if case["shadow"] else 0.0
        if case["corner"]:
            owner.action_command = PlayerCommand.CORNER_KICK
    other = players["AWAY:3" if case["owner"].startswith("HOME") else "HOME:3"]
    if case["kind"] == "pass":
        target = players[case["owner"].split(":")[0] + ":2"]
        target.pos.update(case["route"]["destination"])
        if not case["no_opponent"]:
            opponents = match.away.players if owner.team is match.home else match.home.players
            for opponent in opponents:
                opponent.pos.update(opponent.pos.x, FIELD.bottom - 40)
            nearest = opponents[3]
            nearest.pos.update(case["opponent"])
            nearest.motion_velocity.update(case["opponent_velocity"])
        route = PassRoute(destination=Vec2(case["route"]["destination"]),
                          **{key: value for key, value in case["route"].items() if key != "destination"})
        match.evaluate_pass_route = lambda o, t: route
        match.rng = random.Random(case["seed"])
        planned_destination = Vec2(case["planned_destination"]) if case["planned"] else None
        match._release_pass(owner, target, case["set_piece"], planned_destination)
    elif case["kind"] == "shot":
        defending = match.away if owner.team is match.home else match.home
        defending.keeper.pos.update(defending.keeper.pos.x, case["keeper_y"])
        match.rng = random.Random(case["seed"])
        match._release_shot(owner, case["set_piece"])
    else:
        target = {"mate": players[case["owner"].split(":")[0] + ":4"], "opponent": other, "sent_off": players[case["owner"].split(":")[0] + ":5"]}.get(case["target"])
        if target is not None:
            target.pos.update(case["target_pos"])
            target.sent_off = case["target"] == "sent_off"
        match.rng = random.Random(case["seed"])
        match._release_clear(owner, target)
    if owner.combination_partner is not None:
        planned = [ids[id(owner.combination_partner)], owner.combination_target.x, owner.combination_target.y, owner.combination_quality, owner.combination_timer, owner.action_timer]
    return {**case, "expected": snapshot(match, ids, owner, target, events, planned or None, match.rng)}


# {
#   責務: [write_release_fixture: 全ケースを実行し参照値付きのfixtureを保存します]
#   処理: [1: 通常の試合入力を生成; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_release_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["release"] = {"cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
