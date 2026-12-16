"""キーパーの接触（足元への飛び込みと、キャッチ・足元トラップ・パンチングの解決）をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match.match_engine import Match
from scripts.match.player_command import PlayerCommand
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_slide_fixture import identity_of, team_name
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/keeper_contact"
FLIGHT_TYPES = ("", "パス", "ロングパス", "スローイン", "ゴールキック", "コーナーキック", "シュート", "クリア", "GKパンチング", "ミドルシュート")
LAST_TOUCHES = ("none", "keeper", "mate", "opponent")
INTENDED = ("none", "keeper", "mate")
BALL_FIELDS = ("curve_acceleration", "knuckle_amplitude", "flight_type", "recovery_timer", "pickup_lock", "eye_contact_bonus",
               "catch_forbidden", "last_keeper_response", "shot_deception", "shot_outcome", "shot_miss_announced", "pass_outcome",
               "pass_brake", "flight_serial")


# {
#   責務: [make_cases: キーパーの位置・ボールの状態・能力・自信・守備側のコーナー局面を乱数で振ったケースを作ります]
#   処理: [1: 解決ケースは高さ・速度・最終接触者・受け手・飛行種類・捕球禁止・能力・自信・guardianを振る; 2: 足元ケースは間合い・高さ・能力・刻み秒を振る; 3: 両チームを交互に割り当てる]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    rng = random.Random(97)
    cases = []
    for index in range(180):
        kind = "claim" if index % 3 == 2 else "contact"
        home = index % 2 == 0
        in_box = rng.random() < 0.85
        ball_x = FIELD.left + rng.uniform(-10, 520) if home else FIELD.right - rng.uniform(-10, 520)
        if in_box:
            ball_x = FIELD.left + rng.uniform(10, 390) if home else FIELD.right - rng.uniform(10, 390)
        case = {
            "kind": kind, "seed": 5000 + index, "side": "HOME" if home else "AWAY", "ball": [ball_x, FIELD.centery + rng.uniform(-420, 420)],
            "keeper_offset": [rng.uniform(-40, 40), rng.uniform(-40, 40)], "z": rng.choice([0.0, 4.0, 9.0, 14.0, 20.0, 30.0, 44.0, 70.0]),
            "velocity": [rng.uniform(-420, 420), rng.uniform(-300, 300)], "vertical_speed": rng.uniform(-90, 90),
            "last_touch": rng.choice(LAST_TOUCHES), "intended": rng.choice(INTENDED), "flight_type": rng.choice(FLIGHT_TYPES),
            "catch_forbidden": rng.random() < 0.25, "deception": rng.choice([0.0, 0.0, 0.3, 0.7]), "pickup_lock": rng.choice([0.0, 0.3]),
            "goal_stopping": rng.random(), "trap_technique": rng.random(), "intelligence": rng.choice([0.05, 0.4, 0.7, 0.95]),
            "confidence": rng.random(), "stamina_ratio": rng.choice([1.0, 0.6, 0.05]), "speed": rng.uniform(20, 520),
            "guardian": rng.random() < 0.3, "has_owner": rng.random() < 0.5, "corner": rng.choice([0.0, 0.0, 3.0]),
            "corner_mates": rng.choice([0, 3, 6]), "owner_distance": rng.uniform(0.0, 16.0), "owner_angle": rng.uniform(0.0, 6.28),
            "owner_velocity": [rng.uniform(-150, 150), rng.uniform(-150, 150)], "dribble_technique": rng.random(),
            "dribble_physical": rng.random(), "dt": rng.choice([0.016, 0.1, 0.3, 0.6]),
        }
        if kind == "claim":
            case["z"] = rng.choice([0.0, 4.0, 9.0, 14.0, 16.0, 20.0])
            case["ball"][0] = FIELD.left + rng.uniform(10, 390) if home else FIELD.right - rng.uniform(10, 390)
        cases.append(case)
    return cases


# {
#   責務: [snapshot: 接触後のボール・集計・キーパーと受け手と元保持者の状態・通知・乱数位置を写します]
#   処理: [1: ボールの全項目; 2: 集計と判断待ち; 3: キーパーの行動・技・自信・スタミナ; 4: 受け手と元保持者の状態; 5: 通知と乱数位置]
#   引数: [match: 試合; ids: 選手参照からID; keeper: GK; attacker: 元保持者; events: 通知; rng: 乱数]
#   戻り値: [dict: 比較用の値]
# }
def snapshot(match, ids, keeper, attacker, events, rng) -> dict:
    ball = match.ball
    target = ball.intended
    result = {"position": [ball.pos.x, ball.pos.y, ball.z], "velocity": [ball.vel.x, ball.vel.y, ball.vertical_speed],
              "control_offset": [ball.control_offset.x, ball.control_offset.y],
              "curve_vector": [ball.curve_vector.x, ball.curve_vector.y],
              "intended_destination": [ball.intended_destination.x, ball.intended_destination.y],
              **{key: getattr(ball, key) for key in BALL_FIELDS}, "recovery_team": team_name(match, ball.recovery_team),
              "owner": identity_of(match, ball.owner), "last_touch": identity_of(match, ball.last_touch),
              "intended": identity_of(match, target), "decision_timer": match.decision_timer,
              "counts": dict(match.keeper_response_counts),
              "counter": {"HOME": match.counterattack_timer[match.home], "AWAY": match.counterattack_timer[match.away]},
              "keeper": {"confidence": keeper.confidence, "stamina": keeper.stamina, "action": keeper.action_command.name,
                         "action_timer": keeper.action_timer, "action_target": [keeper.command_target.x, keeper.command_target.y],
                         "technique": keeper.technique_command.name, "technique_timer": keeper.technique_timer,
                         "skill": keeper.skill_command.name},
              "attacker": {"confidence": attacker.confidence, "stamina": attacker.stamina, "action": attacker.action_command.name,
                           "action_timer": attacker.action_timer},
              "events": list(events), "rng_next": rng.random()}
    result["target_action"] = None if target is None else [target.action_command.name, target.action_timer,
                                                           target.command_target.x, target.command_target.y]
    return result


# {
#   責務: [setup: 全選手をケース固有の配置へ置き、基準の行動へ揃え、キーパー・元保持者・ボール・コーナー局面を設定します]
#   処理: [1: 全選手を乱数で配置し行動を基準へ; 2: キーパーの能力・自信・スタミナを設定; 3: 元保持者を相手の一人にし位置を決める; 4: ボールの位置・高さ・速度・履歴を設定; 5: コーナー局面を設定]
#   引数: [match: 検証試合; players: IDから選手; case: ケース]
#   戻り値: [tuple: キーパー・元保持者・配置の記録]
# }
def setup(match, players, case):
    layout = random.Random(case["seed"] + 7)
    positions = {}
    for name, player in players.items():
        positions[name] = [layout.uniform(FIELD.left + 60, FIELD.right - 60), layout.uniform(FIELD.top + 60, FIELD.bottom - 60)]
        player.pos.update(positions[name])
        player.motion_velocity.update(0, 0)
        player.sent_off = False
        player.action_command, player.technique_command, player.skill_command = PlayerCommand.HOLD_POSITION, PlayerCommand.IDLE, PlayerCommand.IDLE
        player.action_timer = player.technique_timer = 0.0
        player.command_target.update(0, 0)
    own, other = (match.home, match.away) if case["side"] == "HOME" else (match.away, match.home)
    keeper = own.keeper
    keeper.goal_stopping, keeper.trap_technique, keeper.intelligence = case["goal_stopping"], case["trap_technique"], case["intelligence"]
    keeper.confidence = case["confidence"]
    keeper.stamina = case["stamina_ratio"] * keeper.stamina_max
    attacker = other.players[1]
    attacker.dribble_technique, attacker.dribble_physical = case["dribble_technique"], case["dribble_physical"]
    ball = match.ball
    ball.pos.update(case["ball"])
    if case["kind"] == "claim":
        attacker.pos.update(case["ball"])
        keeper.pos.update(attacker.pos.x + case["owner_distance"] * (1 if case["owner_angle"] < 3.14 else -1), attacker.pos.y)
    else:
        keeper.pos.update(case["ball"][0] + case["keeper_offset"][0], case["ball"][1] + case["keeper_offset"][1])
        attacker.pos.update(case["ball"])
    attacker.motion_velocity.update(case["owner_velocity"])
    positions["KEEPER"], positions["ATTACKER"] = [keeper.pos.x, keeper.pos.y], [attacker.pos.x, attacker.pos.y]
    ball.owner = attacker if (case["kind"] == "claim" or case["has_owner"]) else None
    ball.last_touch = {"none": None, "keeper": keeper, "mate": own.players[2], "opponent": attacker}[case["last_touch"]]
    ball.intended = {"none": None, "keeper": keeper, "mate": own.players[3]}[case["intended"]]
    ball.vel.update(case["velocity"])
    ball.z, ball.vertical_speed = case["z"], case["vertical_speed"]
    ball.flight_type = case["flight_type"]
    ball.catch_forbidden, ball.shot_deception, ball.pickup_lock = case["catch_forbidden"], case["deception"], case["pickup_lock"]
    match.decision_timer = 0.0
    match.corner_phase_timer = case["corner"]
    match.corner_defending_team = own if case["corner"] > 0.0 else other
    match.corner_counter_players = [player for player in own.players if player is not keeper][:case["corner_mates"]]
    return keeper, attacker, positions


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、戻り値と接触後の観測を返します]
#   処理: [1: 配置と乱数を設定; 2: 種別に応じてresolve_keeper_contactかtry_keeper_claim_from_dribblerを実行; 3: 観測を取る]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと配置と観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    keeper, attacker, positions = setup(match, players, case)
    events = []
    match.add_event = events.append
    match.rng = random.Random(case["seed"])
    if case["kind"] == "claim":
        returned = match.try_keeper_claim_from_dribbler(keeper, attacker, case["dt"])
    else:
        returned = match.resolve_keeper_contact(keeper, case["speed"], case["guardian"])
    ids = {id(p): name for name, p in players.items()}
    return {**case, "positions": positions, "keeper_id": ids[id(keeper)], "returned": bool(returned),
            "expected": snapshot(match, ids, keeper, attacker, events, match.rng)}


# {
#   責務: [write_keeper_contact_fixture: 全ケースを実行し、fixtureの"keeper"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力を生成; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_keeper_contact_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["keeper"] = {"cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
