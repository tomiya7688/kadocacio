"""飛来球へのキーパーの読み位置（prepare_keeper_read）と反応（keeper_save）をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match.match_engine import Match
from scripts.match.player_command import PlayerCommand
from scripts.tools.godot_keeper_contact_fixture import FLIGHT_TYPES, INTENDED, LAST_TOUCHES, snapshot
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/keeper_save"
SKILL_SETS = ([], ["セービングオーラ"], ["先読みセーブ"], ["セービングオーラ", "先読みセーブ"], ["セービングオーラ", "先読みセーブ"])
OUTCOMES = ("", "ON_TARGET", "WIDE", "POST", "KEEPER_FRIENDLY", "KEEPER_FRIENDLY")


# {
#   責務: [make_cases: 読み位置の決定と飛来球へのセーブの条件を乱数で振ります]
#   処理: [1: 読みケースは位置・速度・シュート通番・読み済み通番・惑わし・結果種別・能力・所持スキルを振る; 2: セーブケースは接触距離付近のキーパー位置・高さ・球速・飛行種類・能力・ガーディアン可否を振る; 3: 両チームを交互に割り当てる]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    rng = random.Random(131)
    cases = []
    for index in range(180):
        kind = "read" if index % 3 == 0 else "save"
        home = index % 2 == 0
        ball_x = FIELD.left + rng.uniform(10, 390) if home else FIELD.right - rng.uniform(10, 390)
        sign = -1 if home else 1
        if rng.random() < 0.05:
            sign = -sign
        speed_x = sign * rng.uniform(150, 700) if rng.random() > 0.05 else rng.uniform(-0.0005, 0.0005)
        serial = rng.randint(0, 5)
        cases.append({
            "kind": kind, "seed": 6000 + index, "side": "HOME" if home else "AWAY",
            "ball": [ball_x, FIELD.centery + rng.uniform(-300, 300)], "keeper_offset": [rng.uniform(-18, 18), rng.uniform(-18, 18)],
            "z": rng.choice([0.0, 0.0, 4.0, 15.0, 30.0, 45.0, 60.0, 90.0]), "keeper_z": rng.choice([0.0, 0.0, 0.0, 10.0, 30.0]),
            "velocity": [speed_x, rng.uniform(-150, 150) if rng.random() > 0.1 else 0.0],
            "last_touch": rng.choice(LAST_TOUCHES), "intended": rng.choice(INTENDED), "flight_type": rng.choice(FLIGHT_TYPES),
            "catch_forbidden": rng.random() < 0.2, "deception": rng.choice([0.0, 0.0, 0.3, 0.7]), "shot_outcome": rng.choice(OUTCOMES),
            "shot_serial": serial, "read_serial": rng.choice([serial, -1, serial + 1]), "read_y": FIELD.centery + rng.uniform(-140, 140),
            "goal_stopping": rng.random(), "intelligence": rng.choice([0.05, 0.4, 0.7, 0.95]), "jump_judgment": rng.random(),
            "jump_accuracy": rng.random(), "mistake_avoidance": rng.random(), "keeper_skill": rng.uniform(0.88, 1.12),
            "confidence": rng.random(), "stamina_ratio": rng.choice([1.0, 0.6, 0.05]), "super_timer": rng.choice([0.0, 0.0, 0.0, 0.5]),
            "skills": rng.choice(SKILL_SETS), "busy": rng.random() < 0.1, "consider": rng.choice([0.0, 0.0, 0.0, 0.0, 0.3]),
            "cooldown": rng.choice([0.0, 0.0, 0.0, 2.0]), "corner": rng.choice([0.0, 0.0, 3.0]), "corner_mates": rng.choice([0, 3, 6]),
        })
    return cases


# {
#   責務: [setup: 全選手を配置して基準の行動へ揃え、キーパー・ボール・技の状態をケースどおりに設定します]
#   処理: [1: 全選手を乱数で配置し基準の行動へ; 2: キーパーの能力・自信・スタミナ・所持スキル・実行中の技を設定; 3: ボールの位置・速度・履歴・シュート情報を設定; 4: コーナー局面を設定]
#   引数: [match: 検証試合; players: IDから選手; case: ケース]
#   戻り値: [tuple: キーパー・相手の一人・配置の記録]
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
    keeper.goal_stopping, keeper.intelligence, keeper.jump_judgment = case["goal_stopping"], case["intelligence"], case["jump_judgment"]
    keeper.jump_accuracy, keeper.mistake_avoidance, keeper.skill = case["jump_accuracy"], case["mistake_avoidance"], case["keeper_skill"]
    keeper.confidence = case["confidence"]
    keeper.stamina = case["stamina_ratio"] * keeper.stamina_max
    keeper.skills = frozenset(case["skills"])
    keeper.skill_cooldowns = {name: case["cooldown"] for name in case["skills"]}
    keeper.skill_consider_cooldowns = {name: case["consider"] for name in case["skills"]}
    keeper.skill_command = PlayerCommand.SKILL_SAVING_AURA if case["busy"] else PlayerCommand.IDLE
    keeper.super_save_timer = case["super_timer"]
    keeper.keeper_read_y, keeper.keeper_read_shot_serial = case["read_y"], case["read_serial"]
    keeper.z = case["keeper_z"]
    attacker = other.players[1]
    ball = match.ball
    ball.pos.update(case["ball"])
    keeper.pos.update(case["ball"][0] + case["keeper_offset"][0], case["ball"][1] + case["keeper_offset"][1])
    attacker.pos.update(case["ball"])
    positions["KEEPER"], positions["ATTACKER"] = [keeper.pos.x, keeper.pos.y], [attacker.pos.x, attacker.pos.y]
    ball.owner = None
    ball.last_touch = {"none": None, "keeper": keeper, "mate": own.players[2], "opponent": attacker}[case["last_touch"]]
    ball.intended = {"none": None, "keeper": keeper, "mate": own.players[3]}[case["intended"]]
    ball.vel.update(case["velocity"])
    ball.z, ball.vertical_speed = case["z"], 0.0
    ball.flight_type, ball.catch_forbidden, ball.shot_deception = case["flight_type"], case["catch_forbidden"], case["deception"]
    ball.shot_outcome, ball.shot_serial = case["shot_outcome"], case["shot_serial"]
    match.decision_timer = 0.0
    match.corner_phase_timer = case["corner"]
    match.corner_defending_team = own if case["corner"] > 0.0 else other
    match.corner_counter_players = [player for player in own.players if player is not keeper][:case["corner_mates"]]
    return keeper, attacker, positions


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、戻り値と実行後の観測を返します]
#   処理: [1: 配置と乱数を設定（両チームの乱数も試合と共有）; 2: 種別に応じてprepare_keeper_readかkeeper_saveを実行; 3: 接触後の観測にGKの読み・技・ジャンプ・集計を足す]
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
    match.home.rng = match.away.rng = match.rng
    match.skill_attempt_counts, match.skill_failure_counts, match.skill_activation_counts = {}, {}, {}
    returned = None
    if case["kind"] == "read":
        match.prepare_keeper_read(keeper)
    else:
        returned = match.keeper_save()
    ids = {id(p): name for name, p in players.items()}
    expected = snapshot(match, ids, keeper, attacker, events, match.rng)
    expected["read"] = {"y": keeper.keeper_read_y, "serial": keeper.keeper_read_shot_serial, "wrong": keeper.keeper_wrong_read,
                        "super_timer": keeper.super_save_timer, "skill_command": keeper.skill_command.name, "skill_timer": keeper.skill_timer,
                        "cooldowns": dict(keeper.skill_cooldowns), "consider": dict(keeper.skill_consider_cooldowns),
                        "attempts": dict(match.skill_attempt_counts), "failures": dict(match.skill_failure_counts),
                        "activations": dict(match.skill_activation_counts), "jump_cooldown": keeper.jump_cooldown,
                        "jump_ascending": keeper.jump_ascending, "jump_peak": keeper.jump_peak_height, "vertical_speed": keeper.vertical_speed}
    return {**case, "positions": positions, "keeper_id": ids[id(keeper)], "returned": returned, "expected": expected}


# {
#   責務: [write_keeper_save_fixture: 全ケースを実行し、fixtureの"keeper_save"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力を生成; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_keeper_save_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["keeper_save"] = {"cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
