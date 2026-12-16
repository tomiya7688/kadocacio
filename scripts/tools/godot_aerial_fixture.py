"""空中ジャンプの判断（consider_aerial_jumps）とヘディングの打ち出し（header_ball）をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match.match_engine import Match
from scripts.match.player_commands import PlayerCommand
from scripts.match.skill_system import AERIAL_HEADER, OVERHEAD_VOLLEY
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/aerial"
KEEPER_INDEX = 10
# 能力名（Godotの正規化能力のキー）と、Python選手の属性名の対応。
STAT_ATTRIBUTES = {
    "TrapTechnique": "trap_technique", "PassInterception": "pass_interception", "GoalStopping": "goal_stopping",
    "JumpJudgment": "jump_judgment", "JumpSpeed": "jump_speed", "JumpAccuracy": "jump_accuracy", "JumpHeight": "jump_height",
    "HeadingJudgment": "heading_judgment", "HeadingAccuracy": "heading_accuracy", "HeadingPower": "heading_power",
    "ShotAccuracy": "shot_accuracy", "ShotPower": "shot_power", "ShootingTechnique": "shooting_technique",
    "Intelligence": "intelligence", "MistakeAvoidance": "mistake_avoidance",
}
HELD = ([], [AERIAL_HEADER], [OVERHEAD_VOLLEY], [AERIAL_HEADER, OVERHEAD_VOLLEY])
LEVELS = (0.0, 0.45, 0.7, 0.9, 1.0)
SCENARIOS = (
    "INTERCEPT", "SHOT_AGAINST", "ATTACK_OWN", "OWNED", "LOW_BALL", "CLAIMED", "COOLDOWN", "KEEPER_IDLE",
    "ATTACK_BICYCLE", "SHOT_KEEPER", "INTERCEPT_COOLDOWN", "OPPONENT_BLOCK",
    "ATTACK_BICYCLE", "ATTACK_OWN", "ATTACK_BICYCLE", "ATTACK_BICYCLE", "ATTACK_OWN", "ATTACK_BICYCLE",
)
HEADER_PURPOSES = ("SKILL_AERIAL_HEADER", "SKILL_OVERHEAD_VOLLEY", "INTERCEPT_PASS", "BLOCK_SHOT", "IDLE")
AERIAL_COUNT = 360
HEADER_COUNT = 60
SHOT_TYPES = ("シュート・ヘディング", "ドライブシュート", "シュート")


# {
#   責務: [_level: 能力値を振ります]
#   処理: [1: 半分は代表値、残りは0.4〜1.0の一様値]
#   引数: [rng: ケース用の乱数]
#   戻り値: [float: 能力値]
# }
def _level(rng: random.Random) -> float:
    return rng.choice(LEVELS) if rng.random() < 0.5 else rng.uniform(0.4, 1.0)


# {
#   責務: [make_cases: 空中ジャンプとヘディングの条件を乱数で振ります]
#   処理: [1: 空中ジャンプはシナリオ（相手のパス・被シュート・味方の狙い・保持者あり・低いボール・請求済み・クールダウン・GK）を順に回す; 2: ボールの近くへ両チームの選手を置き、能力・疲労・退場・所持スキルを振る; 3: ヘディングは4種の目的とIDLEを順に回す]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    cases = []
    for index in range(AERIAL_COUNT + HEADER_COUNT):
        rng = random.Random(12800 + index)
        header_case = index >= AERIAL_COUNT
        scenario = "HEADER" if header_case else SCENARIOS[index % len(SCENARIOS)]
        attacker = rng.choice(("HOME", "AWAY"))
        direction = 1 if attacker == "HOME" else -1
        defender = "AWAY" if attacker == "HOME" else "HOME"
        attack_x = FIELD.right - rng.uniform(60, 300) if direction == 1 else FIELD.left + rng.uniform(60, 300)
        # 守る側の自陣の三分の一（進行度0.40以下）へ置く。
        defence_x = FIELD.right - rng.uniform(80, 700) if direction == 1 else FIELD.left + rng.uniform(80, 700)
        ball_x = attack_x if scenario in ("ATTACK_OWN", "ATTACK_BICYCLE") or header_case else (
            defence_x if scenario in ("INTERCEPT", "INTERCEPT_COOLDOWN") else rng.uniform(FIELD.left + 200, FIELD.right - 200))
        if scenario in ("SHOT_KEEPER", "KEEPER_IDLE"):
            ball_x = FIELD.left + rng.uniform(30, 200) if direction == 1 else FIELD.right - rng.uniform(30, 200)
        ball_y = rng.uniform(FIELD.top + 100, FIELD.bottom - 100)
        ball_z = 10.0 if scenario == "LOW_BALL" else rng.choice((22.0, 30.0, 45.0, 62.0, 80.0))
        speed = rng.choice((0.0, 60.0, 140.0, 260.0))
        velocity = [speed * rng.uniform(-1, 1), speed * rng.uniform(-1, 1)]
        players = {}
        for side in ("HOME", "AWAY"):
            for number in range(11):
                name = f"{side}:{number}"
                near = number in (1, 2, 3, 4, 5) or (number == KEEPER_INDEX and scenario in ("SHOT_KEEPER", "KEEPER_IDLE"))
                if near:
                    radius = rng.uniform(10, 95)
                    pos = [ball_x + radius * rng.uniform(-1, 1), ball_y + radius * rng.uniform(-1, 1)]
                else:
                    pos = [rng.uniform(FIELD.left + 20, FIELD.right - 20), rng.uniform(FIELD.top + 20, FIELD.bottom - 20)]
                players[name] = {
                    "pos": pos, "stamina_ratio": rng.choice((1.0, 1.0, 1.0, 0.6, 0.1, 0.03, 0.0)),
                    "sent_off": rng.random() < 0.04, "z": rng.choice((0.0, 0.0, 0.0, 0.0, 6.0)),
                    "jump_cooldown": rng.choice((0.0, 0.0, 0.0, 0.0, 0.7)),
                    "stats": {key: (_level(rng) if key != "JumpHeight" else rng.choice((0.6, 0.9, 1.0, rng.random()))) for key in STAT_ATTRIBUTES},
                }
        # 狙いの選手・最後に触れた側・ボールの状態をシナリオごとに決める。
        near_attacker = f"{attacker}:{rng.choice((1, 2, 3, 4, 5))}"
        near_defender = f"{defender}:{rng.choice((1, 2, 3, 4, 5))}"
        keeper_name = f"{defender}:{KEEPER_INDEX}"
        owner = intended = last_touch = None
        flight_type = ""
        shot_velocity = None
        if scenario == "OWNED":
            owner = near_attacker
        if scenario in ("ATTACK_OWN", "ATTACK_BICYCLE"):
            intended, last_touch = near_attacker, f"{attacker}:{rng.choice((6, 7, 8))}"
            players[intended]["pos"] = [ball_x - direction * rng.uniform(-30, 70) * (1 if scenario == "ATTACK_BICYCLE" else 0.3), ball_y + rng.uniform(-50, 50)]
            for key in STAT_ATTRIBUTES:
                players[intended]["stats"][key] = rng.choice((0.7, 0.9, 1.0))
            if scenario == "ATTACK_BICYCLE":
                players[intended]["stamina_ratio"] = 1.0
                players[intended]["z"] = 0.0
                players[intended]["jump_cooldown"] = 0.0
                players[intended]["sent_off"] = False
                ball_z = rng.choice((45.0, 62.0, 80.0))
        elif scenario in ("INTERCEPT", "INTERCEPT_COOLDOWN", "OPPONENT_BLOCK", "KEEPER_IDLE", "CLAIMED", "COOLDOWN"):
            last_touch = f"{attacker}:{rng.choice((6, 7, 8))}"
            if rng.random() < 0.3:
                intended = f"{defender}:{rng.choice((1, 2, 3))}"
        elif scenario in ("SHOT_AGAINST", "SHOT_KEEPER"):
            last_touch = f"{attacker}:{rng.choice((6, 7, 8))}"
            flight_type = rng.choice(SHOT_TYPES)
            # 守る側のゴールへ向かう速度（守る側の攻撃方向と逆向き）にする。
            shot_velocity = [direction * rng.uniform(90, 300), rng.uniform(-60, 60)]
            if scenario == "SHOT_KEEPER":
                players[keeper_name]["sent_off"] = False
                players[keeper_name]["stamina_ratio"] = 1.0
                players[keeper_name]["z"] = 0.0
                players[keeper_name]["jump_cooldown"] = 0.0
        elif scenario == "LOW_BALL":
            last_touch = f"{attacker}:6"
        else:
            last_touch = rng.choice((None, f"{attacker}:6", f"{defender}:6"))
        if scenario == "OPPONENT_BLOCK":
            flight_type = rng.choice(SHOT_TYPES)
            shot_velocity = [direction * rng.uniform(100, 280), rng.uniform(-50, 50)]
        if shot_velocity is not None:
            velocity = shot_velocity
        if scenario in ("INTERCEPT", "INTERCEPT_COOLDOWN") and rng.random() < 0.15:
            flight_type = ""
        if scenario in ("INTERCEPT", "INTERCEPT_COOLDOWN"):
            # 守備側の近くの選手が必ず動ける状態にする。
            players[near_defender]["sent_off"] = False
            players[near_defender]["stamina_ratio"] = 1.0
            players[near_defender]["z"] = 0.0
            players[near_defender]["jump_cooldown"] = 0.0
        flight_serial = rng.choice((0, 3, 7))
        claim = {"HOME": -1, "AWAY": -1}
        if scenario == "CLAIMED":
            claim = {"HOME": flight_serial, "AWAY": flight_serial if rng.random() < 0.5 else flight_serial - 1}
        elif rng.random() < 0.2:
            claim[rng.choice(("HOME", "AWAY"))] = flight_serial
        cooldown = {"HOME": 0.0, "AWAY": 0.0}
        if scenario == "INTERCEPT_COOLDOWN":
            cooldown = {"HOME": 5.0, "AWAY": 5.0}
        if scenario == "COOLDOWN":
            for player in players.values():
                if rng.random() < 0.5:
                    player["jump_cooldown"] = 0.5
        header_player = None
        purpose = None
        if header_case:
            purpose = HEADER_PURPOSES[(index - AERIAL_COUNT) % len(HEADER_PURPOSES)]
            header_player = f"{rng.choice(('HOME', 'AWAY'))}:{rng.choice((1, 2, 3, 4, 5, 6))}"
            side = header_player.split(":")[0]
            ball_x = FIELD.right - rng.uniform(60, 300) if side == "HOME" else FIELD.left + rng.uniform(60, 300)
            players[header_player]["pos"] = [ball_x - (1 if side == "HOME" else -1) * rng.uniform(5, 40), ball_y + rng.uniform(-40, 40)]
            players[header_player]["sent_off"] = False
            # ヘディングの種類ごとに能力を高めと低めへ振り、方向誤差・反転の抽選を通す。
            for key in ("HeadingJudgment", "ShootingTechnique", "Intelligence"):
                players[header_player]["stats"][key] = rng.choice((0.1, 0.5, 0.95))
            owner = rng.choice((None, None, header_player))
            intended = None
            last_touch = rng.choice((None, header_player))
        cases.append({
            "kind": "HEADER" if header_case else "AERIAL", "scenario": scenario, "seed": 12900 + index,
            "ball": [ball_x, ball_y], "ball_z": ball_z, "velocity": velocity, "vertical_speed": rng.choice((-40.0, 0.0, 30.0, 90.0)),
            "flight_type": flight_type, "flight_serial": flight_serial, "owner": owner, "intended": intended, "last_touch": last_touch,
            "claim": claim, "cooldown": cooldown, "players": players, "held": HELD[(index // len(SCENARIOS) + index) % len(HELD)],
            "purpose": purpose, "header_player": header_player,
        })
    return cases


# {
#   責務: [setup: 選手・ボール・チームの状態をケースどおりに設定します]
#   処理: [1: 選手ごとに能力・疲労・退場・位置・高さ・ジャンプ待ちを設定; 2: 所持スキルと待ち時間・集計を初期化; 3: ボールの位置・高さ・速度・保持・接触・通番を設定; 4: 請求通番とインターセプト待ちを設定; 5: ヘディングの目的を設定]
#   引数: [match: 検証試合; players: 名前から選手; case: ケース]
#   戻り値: [void]
# }
def setup(match, players: dict, case: dict) -> None:
    for name, player in players.items():
        spec = case["players"][name]
        for key, attribute in STAT_ATTRIBUTES.items():
            setattr(player, attribute, spec["stats"][key])
        player.stamina = spec["stamina_ratio"] * player.stamina_max
        player.sent_off = spec["sent_off"]
        player.pos.update(spec["pos"])
        player.z = spec["z"]
        player.jump_cooldown = spec["jump_cooldown"]
        player.skills = frozenset(case["held"])
        player.skill_cooldowns = {skill: 0.0 for skill in case["held"]}
        player.skill_consider_cooldowns = {skill: 0.0 for skill in case["held"]}
        player._active_skill_cooldowns.clear()
        player._active_skill_consider_cooldowns.clear()
        player.heading_purpose = PlayerCommand.IDLE
    match.skill_attempt_counts, match.skill_failure_counts, match.skill_activation_counts = {}, {}, {}
    match.rng = random.Random(case["seed"])
    match.home.rng = match.away.rng = match.rng
    match._event_history = []
    match.decision_timer = 0.0
    ball = match.ball
    ball.pos.update(case["ball"][0], case["ball"][1])
    ball.z = case["ball_z"]
    ball.vel.update(case["velocity"][0], case["velocity"][1])
    ball.vertical_speed = case["vertical_speed"]
    ball.flight_type = case["flight_type"]
    ball.flight_serial = case["flight_serial"]
    ball.owner = players[case["owner"]] if case["owner"] else None
    ball.intended = players[case["intended"]] if case["intended"] else None
    ball.last_touch = players[case["last_touch"]] if case["last_touch"] else None
    for side, team in (("HOME", match.home), ("AWAY", match.away)):
        match.header_claim_serial[team] = case["claim"][side]
        match.header_intercept_cooldown[team] = case["cooldown"][side]
    if case["purpose"] is not None:
        players[case["header_player"]].heading_purpose = PlayerCommand[case["purpose"]]


# {
#   責務: [observe: 一操作後の選手・ボール・チーム・集計を比較用の値にします]
#   処理: [1: ボールの位置・高さ・速度・保持・飛行情報を集める; 2: 全選手の位置・高さ・空中・ジャンプ・ヘディング・行動・技・スキル・スタミナを集める; 3: 請求通番・インターセプト待ち・ヘディング集計・シュート数・判断待ち・スキル集計を集める]
#   引数: [match: 検証試合; names: 選手から名前]
#   戻り値: [dict: 比較用の値]
# }
def observe(match, names: dict) -> dict:
    ball = match.ball
    return {
        "ball": {
            "pos": [ball.pos.x, ball.pos.y], "z": ball.z, "vel": [ball.vel.x, ball.vel.y], "vz": ball.vertical_speed,
            "owner": names.get(id(ball.owner)), "intended": names.get(id(ball.intended)), "last_touch": names.get(id(ball.last_touch)),
            "catch_forbidden": ball.catch_forbidden, "keeper_response": ball.last_keeper_response,
            "curve_acceleration": ball.curve_acceleration, "curve_vector": [ball.curve_vector.x, ball.curve_vector.y],
            "knuckle": ball.knuckle_amplitude, "flight_type": ball.flight_type, "serial": ball.flight_serial, "shot_serial": ball.shot_serial,
            "pickup_lock": ball.pickup_lock, "deception": ball.shot_deception, "eye": ball.eye_contact_bonus,
        },
        "claim": {"HOME": match.header_claim_serial[match.home], "AWAY": match.header_claim_serial[match.away]},
        "intercept": {"HOME": match.header_intercept_cooldown[match.home], "AWAY": match.header_intercept_cooldown[match.away]},
        "attempts": [match.header_attempts, dict(match.header_attempt_counts)],
        "shots": [match.home.shots, match.away.shots], "decision_timer": match.decision_timer,
        "skills": [dict(match.skill_attempt_counts), dict(match.skill_failure_counts), dict(match.skill_activation_counts)],
        "players": {
            names[id(p)]: {
                "pos": [p.pos.x, p.pos.y], "z": p.z, "vz": p.vertical_speed, "airborne": p.airborne, "jump_cooldown": p.jump_cooldown,
                "ascending": p.jump_ascending, "peak": p.jump_peak_height, "ascent_time": p.jump_ascent_time, "ascent_gravity": p.jump_ascent_gravity,
                "heading_motion": p.heading_motion, "heading_timer": p.heading_motion_timer, "heading_purpose": p.heading_purpose.name,
                "heading_direction": [p.heading_direction.x, p.heading_direction.y], "fall_after_landing": p.fall_after_landing,
                "last_header_type": p.last_header_type, "action": p.action_command.name, "action_timer": p.action_timer,
                "technique": p.technique_command.name, "technique_timer": p.technique_timer, "skill": p.skill_command.name,
                "skill_timer": p.skill_timer, "stamina": p.stamina, "command_target": [p.command_target.x, p.command_target.y],
            }
            for team in match.teams for p in team.players
        },
    }


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、各操作後の観測を返します]
#   処理: [1: 配置を設定; 2: 空中ジャンプのケースはconsider_aerial_jumpsを2回呼び、その後ヘディングの目的を持つ選手へheader_ballを呼ぶ; 3: ヘディングのケースは指定選手へheader_ballを直接呼ぶ; 4: 操作ごとに観測し、イベントと乱数の次値を記録]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    names = {id(p): name for name, p in players.items()}
    setup(match, players, case)
    steps = []
    if case["kind"] == "AERIAL":
        for _ in range(2):
            match.consider_aerial_jumps()
            steps.append(observe(match, names))
        for name, player in players.items():
            if player.heading_purpose is not PlayerCommand.IDLE:
                match.header_ball(player)
                steps.append(observe(match, names))
    else:
        match.header_ball(players[case["header_player"]])
        steps.append(observe(match, names))
    return {**case, "expected": {"steps": steps, "events": [event.text for event in match._event_history], "rng_next": match.rng.random()}}


# {
#   責務: [write_aerial_fixture: 全ケースを実行し、fixtureの"aerial"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力を書く; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_aerial_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["aerial"] = {"cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
