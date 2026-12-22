"""予約キックの適用（パス・オフサイド・パント・シュート・クリア・取消し）をPython実エンジンで動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match.match_engine import Match
from scripts.match.player_command import PlayerCommand
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_release_fixture import BALL_FIELDS, setup
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/pending_kick"
PASS_COMMANDS = ("PASS", "THROUGH_PASS", "CROSS")
STEP_SECONDS = 0.03
MAX_STEPS = 80


# {
#   責務: [make_cases: 予約キックの種別ごとに配置・能力状態・相手の位置を乱数で振ったケースを作ります]
#   処理: [1: パスは受け手を前方へ置き相手11人の位置を振る（オフサイドの当否が両方出るよう守備ラインを散らす）; 2: GKパント・シュート・クリアを振る; 3: 保持者変更による取消しを振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    rng = random.Random(11)
    cases = []

    def base(kind: str, index: int, owner: str, command: str) -> dict:
        side = owner.split(":")[0]
        direction = 1 if side == "HOME" else -1
        x = rng.uniform(FIELD.left + 500, FIELD.right - 500)
        y = rng.uniform(FIELD.top + 150, FIELD.bottom - 150)
        return {"kind": kind, "seed": 5000 + index, "owner": owner, "command": command, "ratio": rng.choice([1.0, 0.6, 0.15]),
                "owner_pos": [x, y], "direction": direction, "set_piece": rng.choice([0.0, 0.0, 0.7]), "target": None, "target_pos": [x, y],
                "target_point": None, "opponents": [[rng.uniform(FIELD.left + 300, FIELD.right - 300), rng.uniform(FIELD.top + 100, FIELD.bottom - 100)] for _ in range(11)],
                "cancel_after": None}

    for index in range(96):
        case = base("pass", index, ["HOME:1", "AWAY:4"][index % 2], PASS_COMMANDS[index % 3])
        owner_x, owner_y = case["owner_pos"]
        reach = case["direction"] * rng.uniform(-80, 900)
        case["target"] = case["owner"].split(":")[0] + ":" + str(2 + index % 3)
        case["target_pos"] = [min(FIELD.right - 80, max(FIELD.left + 80, owner_x + reach)), min(FIELD.bottom - 80, max(FIELD.top + 80, owner_y + rng.uniform(-300, 300)))]
        if index % 4 == 1:
            case["target_point"] = [case["target_pos"][0] + rng.uniform(-60, 60), case["target_pos"][1] + rng.uniform(-60, 60)]
        cases.append(case)
    for index in range(24):
        case = base("punt", 100 + index, ["HOME:0", "AWAY:0"][index % 2], "KEEPER_PUNT")
        case["owner_pos"] = [FIELD.left + 250 if case["direction"] == 1 else FIELD.right - 250, rng.uniform(FIELD.centery - 150, FIELD.centery + 150)]
        case["target"] = case["owner"].split(":")[0] + ":" + str(4 + index % 3)
        case["target_pos"] = [case["owner_pos"][0] + case["direction"] * rng.uniform(600, 1800), rng.uniform(FIELD.top + 200, FIELD.bottom - 200)]
        cases.append(case)
    for index in range(30):
        case = base("shoot", 200 + index, ["HOME:3", "AWAY:5"][index % 2], "SHOOT")
        case["keeper_y"] = rng.uniform(FIELD.top + 500, FIELD.bottom - 500)
        cases.append(case)
    for index in range(24):
        case = base("clear", 300 + index, ["HOME:2", "AWAY:2"][index % 2], "CLEAR")
        side = case["owner"].split(":")[0]
        mode = [None, "mate", "opponent", "sent_off"][index % 4]
        case["target"] = {"mate": side + ":4", "opponent": ("AWAY" if side == "HOME" else "HOME") + ":3", "sent_off": side + ":5"}.get(mode)
        case["target_mode"] = mode
        case["target_pos"] = [rng.uniform(FIELD.left + 300, FIELD.right - 300), rng.uniform(FIELD.top + 200, FIELD.bottom - 200)]
        cases.append(case)
    for index in range(12):
        case = base("cancel", 400 + index, ["HOME:1", "AWAY:3"][index % 2], ["PASS", "SHOOT", "CLEAR"][index % 3])
        side = case["owner"].split(":")[0]
        if case["command"] == "PASS":
            case["target"] = side + ":2"
            case["target_pos"] = [case["owner_pos"][0] + case["direction"] * 300, case["owner_pos"][1]]
        case["cancel_after"] = index % 2
        cases.append(case)
    return cases


# {
#   責務: [snapshot: 適用後のボール・選手・集計・通知・再開・案内の観測値を写します]
#   処理: [1: 解放系と同じ観測値; 2: 予約の有無・蹴る選手のモーション・案内・FREE_KICK再開の状態を足す]
#   引数: [match: 検証試合; ids: 選手参照からID; owner: 蹴る選手; target: 受け手; events: 通知; rng: 乱数; steps: 適用までに進めた刻み数]
#   戻り値: [dict: 比較用の値]
# }
def snapshot(match, ids, owner, target, events, rng, steps) -> dict:
    ball = match.ball
    result = {"position": [ball.pos.x, ball.pos.y, ball.z], "velocity": [ball.vel.x, ball.vel.y, ball.vertical_speed],
              "curve_vector": [ball.curve_vector.x, ball.curve_vector.y], "intended_destination": [ball.intended_destination.x, ball.intended_destination.y],
              **{key: getattr(ball, key) for key in BALL_FIELDS}, "owner": ids.get(id(ball.owner)), "last_touch": ids.get(id(ball.last_touch)),
              "intended": ids.get(id(ball.intended)), "decision_timer": match.decision_timer, "events": list(events),
              "pass_counts": dict(match.pass_outcome_counts), "shot_counts": dict(match.shot_outcome_counts), "shots": owner.team.shots,
              "last_pass_type": owner.last_pass_type, "last_shot_type": owner.last_shot_type,
              "counter": {"HOME": match.counterattack_timer[match.home], "AWAY": match.counterattack_timer[match.away]},
              "pending_cleared": match.pending_kick is None, "steps": steps,
              "motion": [owner.kick_motion_active, owner.kick_motion_elapsed, owner.kick_motion_duration, owner.kick_motion_progress, owner.kick_recovery_timer],
              "owner_action": [owner.action_command.name, owner.action_timer], "banner": [match.banner, match.banner_timer], "rng_next": rng.random()}
    if match.restart_type == "FREE_KICK":
        result["restart"] = [match.restart_type, "HOME" if match.restart_team is match.home else "AWAY", match.restart_spot.x, match.restart_spot.y,
                             ids.get(id(match.restart_taker)), match.stoppage_timer]
    else:
        result["restart"] = None
    if target is not None:
        result["target_action"] = [target.action_command.name, target.action_timer, target.command_target.x, target.command_target.y]
    return result


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、予約キックの適用後の観測を返します]
#   処理: [1: 配置と乱数を設定; 2: begin_kickで予約し、必要なら保持者を変える; 3: 刻みごとにupdate_pending_kickを呼び予約が消えるまで進める; 4: 観測を取る]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    ids = {id(p): name for name, p in players.items()}
    owner = setup(match, players, {"owner": case["owner"], "owner_pos": case["owner_pos"], "ratio": case["ratio"]})
    side = case["owner"].split(":")[0]
    opponents = match.away.players if side == "HOME" else match.home.players
    for opponent, point in zip(opponents, case["opponents"]):
        opponent.pos.update(point)
    if case["kind"] == "shoot":
        opponents[0].pos.update(opponents[0].pos.x, case["keeper_y"])
    target = players[case["target"]] if case["target"] is not None else None
    if target is not None:
        target.pos.update(case["target_pos"])
        target.sent_off = case.get("target_mode") == "sent_off"
    match.rng = random.Random(case["seed"])
    match.home.rng = match.away.rng = match.rng
    match._event_history = []
    point = case["target_point"]
    started = match.begin_kick(owner, PlayerCommand[case["command"]], target, point, case["set_piece"])
    if case["cancel_after"] is not None:
        for _ in range(case["cancel_after"]):
            match.update_pending_kick(0.001)
        match.ball.owner = players[side + ":8"]
    steps = 0
    while steps < MAX_STEPS and match.pending_kick is not None:
        match.update_pending_kick(STEP_SECONDS)
        steps += 1
    events = [event.text for event in match._event_history]
    return {**case, "expected": {"started": started, **snapshot(match, ids, owner, target, events, match.rng, steps)}}


# {
#   責務: [write_pending_kick_fixture: 全ケースを実行し、fixtureの"pending_kick"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力を生成; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_pending_kick_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["pending_kick"] = {"cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
