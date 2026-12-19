"""ルーズボールの接触解決（update_loose_ballの接触ループ）をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import math
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match.match_engine import Match
from scripts.match.player_commands import PlayerCommand
from scripts.match.skill_system import DIRECT_VOLLEY, ONE_TOUCH_RELAY, SET_AND_SHOOT
from scripts.tools.godot_aerial_fixture import KEEPER_INDEX, STAT_ATTRIBUTES
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/ball_contact"
STATS = {**STAT_ATTRIBUTES, "PassingTechnique": "passing_technique", "PassPower": "pass_power", "PassAccuracy": "pass_accuracy"}
LEVELS = (0.0, 0.3, 0.6, 0.85, 1.0)
SCENARIOS = (
    "VOLLEY", "SET", "RELAY", "KEEPER_SAVE", "VOLLEY", "SET", "RELAY", "KEEPER_SHOT", "VOLLEY", "SET", "RELAY", "KEEPER_BACKPASS",
    "INTENDED", "INTERCEPT", "BLOCK", "RECOVER", "RECOVER_TEAM", "HEADER", "AIRBORNE", "LOCKED", "VOLLEY", "SET", "RELAY", "INTERCEPT",
)
CASE_COUNT = 960
HEADER_PURPOSES = ("SKILL_AERIAL_HEADER", "SKILL_OVERHEAD_VOLLEY", "INTERCEPT_PASS", "BLOCK_SHOT", "IDLE")
BUSY_COMMANDS = ("SKILL_PIVOT_KEEP", "SKILL_TIGHT_TOUCH")
GROUND_HEIGHTS = (0.0, 2.0, 6.0, 10.0, 14.0, 17.0)
SHOT_FLIGHTS = ("シュート", "ミドルシュート")
PASS_FLIGHTS = ("", "パス", "ロングパス", "クリア")
# 結果の分類名。全て生成条件で通ることをテストで確認する。
OUTCOMES = (
    "HEADER", "VOLLEY", "SET_AND_SHOOT", "RELAY", "KEEPER_CATCH", "KEEPER_PUNCH", "KEEPER_TRAP", "TRAP", "INTERCEPT_PASS",
    "RECOVER_LOOSE_BALL", "BLOCK_SHOT", "TOUCH_FAIL_TRAP", "TOUCH_FAIL_INTERCEPT_PASS", "NONE",
)


# {
#   責務: [_level: 能力値を振ります]
#   処理: [1: 半分は代表値、残りは0〜1の一様値]
#   引数: [rng: ケース用の乱数]
#   戻り値: [float: 能力値]
# }
def _level(rng: random.Random) -> float:
    return rng.choice(LEVELS) if rng.random() < 0.5 else rng.random()


# {
#   責務: [_near: 中心の近くへ置く位置を返します]
#   処理: [1: 大半は触れる距離（1〜9）、一部は届く境目の外（10.5〜14）; 2: 向きは一様]
#   引数: [rng: ケース用の乱数; center: 中心点]
#   戻り値: [list: 位置[x, y]]
# }
def _near(rng: random.Random, center: list) -> list:
    radius = rng.uniform(1.0, 9.0) if rng.random() < 0.85 else rng.uniform(10.5, 14.0)
    angle = rng.uniform(0.0, math.tau)
    return [center[0] + radius * math.cos(angle), center[1] + radius * math.sin(angle)]


# {
#   責務: [make_cases: 接触の条件を乱数で振ります]
#   処理: [1: シナリオ（スキルの受け手・GK・本人のトラップ・インターセプト・ブロック・回収・ヘディング・再取得待ち）を順に回す; 2: 全選手へ位置・能力・疲労・退場を振る; 3: 触れる選手をボールの近くへ置き、ボールの高さ・速度・履歴を決める; 4: 受け手の所持スキル・自信・忙しさ・GKの局面を振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    cases = []
    for index in range(CASE_COUNT):
        rng = random.Random(13500 + index)
        scenario = SCENARIOS[index % len(SCENARIOS)]
        att = rng.choice(("HOME", "AWAY"))
        dfn = "AWAY" if att == "HOME" else "HOME"
        direction = 1 if att == "HOME" else -1
        ball = [rng.uniform(FIELD.left + 250, FIELD.right - 250), rng.uniform(FIELD.top + 120, FIELD.bottom - 120)]
        goal_x = FIELD.right if direction == 1 else FIELD.left
        speed = rng.choice((0.0, 40.0, 80.0, 130.0, 200.0, 300.0, 420.0))
        # 地上の選手が触れる高さ（24*0.72）以内を中心にし、一部は届かない高さにする。
        z = rng.choice(GROUND_HEIGHTS) if rng.random() < 0.9 else rng.choice((22.0, 30.0, 44.0, 60.0))
        keeper_side = rng.choice(("HOME", "AWAY"))
        if scenario in ("VOLLEY", "SET"):
            ball[0] = goal_x - direction * rng.uniform(100.0, 340.0)
            speed = rng.choice((50.0, 90.0, 160.0, 260.0, 400.0))
            z = rng.choice((6.5, 9.0, 13.0, 17.0)) if scenario == "VOLLEY" else rng.choice((0.0, 5.0, 10.0, 15.0, 17.0))
        if scenario in ("KEEPER_SAVE", "KEEPER_SHOT", "KEEPER_BACKPASS"):
            toward_left = keeper_side == "HOME"
            depth = rng.uniform(450.0, 700.0) if scenario == "KEEPER_BACKPASS" and rng.random() < 0.4 else rng.uniform(15.0, 380.0)
            ball = [FIELD.left + depth if toward_left else FIELD.right - depth, FIELD.centery + rng.uniform(-250.0, 250.0)]
            speed = rng.choice((0.0, 60.0, 120.0, 200.0, 320.0)) if scenario != "KEEPER_SHOT" else rng.choice((100.0, 200.0, 330.0, 450.0))
        if scenario in ("BLOCK",):
            speed = rng.choice((260.0, 320.0, 450.0))
        if scenario in ("RELAY",):
            z = rng.choice((0.0, 6.0, 12.0, 17.0, 17.0, 25.0))
        angle = rng.uniform(0.0, math.tau)
        velocity = [speed * math.cos(angle), speed * math.sin(angle)]
        if scenario == "KEEPER_SHOT":
            # 守る側のゴールへ向かう速度にする。
            velocity = [-abs(velocity[0]) if keeper_side == "HOME" else abs(velocity[0]), velocity[1]]
        if z == 0.0:
            vertical_speed = 0.0
        else:
            vertical_speed = rng.choice((-40.0, 0.0, 25.0, 60.0))
        players = {}
        for side in ("HOME", "AWAY"):
            for number in range(11):
                players[f"{side}:{number}"] = {
                    "pos": [rng.uniform(FIELD.left + 20, FIELD.right - 20), rng.uniform(FIELD.top + 20, FIELD.bottom - 20)],
                    "stamina_ratio": rng.choice((1.0, 1.0, 1.0, 0.6, 0.1, 0.0)), "sent_off": rng.random() < 0.03, "z": 0.0,
                    "confidence": rng.random(), "stats": {key: _level(rng) for key in STATS}, "technique": "IDLE", "purpose": "IDLE",
                    "skill_command": "IDLE", "held": [], "consider": 0.0, "cooldown": 0.0,
                }
        att_number = rng.choice((1, 2, 3, 4, 5))
        actor = f"{att}:{att_number}"
        defender = f"{dfn}:{rng.choice((1, 2, 3, 4, 5))}"
        intended = None
        last_touch = None
        flight_type = rng.choice(PASS_FLIGHTS)
        recovery = None
        recovery_timer = 0.0
        pickup_lock = rng.choice((0.0, 0.0, 0.0, 0.3))
        # 触れる選手（先頭が主役）。
        touchers = [actor]
        if scenario in ("VOLLEY", "SET", "RELAY", "INTENDED"):
            intended = actor
            last_touch = rng.choice((None, f"{att}:6", f"{dfn}:6", f"{att}:7"))
            players[actor]["stamina_ratio"] = rng.choice((1.0, 1.0, 0.6, 0.1))
            players[actor]["sent_off"] = False
            if scenario == "VOLLEY":
                players[actor]["held"] = rng.choice(([DIRECT_VOLLEY], [DIRECT_VOLLEY, SET_AND_SHOOT], [DIRECT_VOLLEY, ONE_TOUCH_RELAY], [SET_AND_SHOOT]))
            elif scenario == "SET":
                players[actor]["held"] = rng.choice(([SET_AND_SHOOT], [DIRECT_VOLLEY, SET_AND_SHOOT], [SET_AND_SHOOT, ONE_TOUCH_RELAY]))
            elif scenario == "RELAY":
                players[actor]["held"] = rng.choice(([ONE_TOUCH_RELAY], [ONE_TOUCH_RELAY], [DIRECT_VOLLEY, ONE_TOUCH_RELAY], []))
                # 味方を、パスが成り立つ距離へ置く。
                for number in rng.sample((6, 7, 8, 9), rng.choice((1, 2, 3))):
                    players[f"{att}:{number}"]["pos"] = [ball[0] + rng.uniform(-420, 420), ball[1] + rng.uniform(-420, 420)]
                    players[f"{att}:{number}"]["sent_off"] = False
            if scenario != "INTENDED":
                # スキルの発動と成功が通りやすいよう、実行・判断の能力と自信を高めへ寄せる。
                for key in ("Intelligence", "ShootingTechnique", "PassingTechnique", "TrapTechnique", "MistakeAvoidance"):
                    players[actor]["stats"][key] = rng.choice((0.7, 0.9, 1.0))
                players[actor]["confidence"] = rng.uniform(0.6, 1.0)
            if scenario == "VOLLEY" and rng.random() < 0.3:
                # 空中の受け手は、より高いボールにも届く。
                players[actor]["z"] = rng.choice((8.0, 25.0, 40.0))
                z = rng.choice((30.0, 45.0, 60.0, 70.0))
            if players[actor]["held"]:
                players[actor]["consider"] = rng.choice((0.0, 0.0, 0.0, 0.3))
                players[actor]["cooldown"] = rng.choice((0.0, 0.0, 0.0, 3.0))
                if rng.random() < 0.12:
                    players[actor]["skill_command"] = rng.choice(BUSY_COMMANDS)
            if scenario == "INTENDED" and rng.random() < 0.15:
                actor = f"{att}:{KEEPER_INDEX}"
                intended = actor
                touchers = [actor]
                players[actor]["sent_off"] = False
        elif scenario in ("KEEPER_SAVE", "KEEPER_SHOT", "KEEPER_BACKPASS"):
            other = "AWAY" if keeper_side == "HOME" else "HOME"
            actor = f"{keeper_side}:{KEEPER_INDEX}"
            touchers = [actor]
            players[actor]["sent_off"] = False
            players[actor]["stamina_ratio"] = rng.choice((1.0, 1.0, 0.6))
            last_touch = rng.choice((None, f"{other}:6", f"{other}:6", actor))
            if scenario == "KEEPER_SHOT":
                flight_type = rng.choice(SHOT_FLIGHTS) if rng.random() < 0.9 else ""
                last_touch = f"{other}:6"
            elif scenario == "KEEPER_BACKPASS":
                last_touch = f"{keeper_side}:6"
                flight_type = rng.choice(("パス", "スローイン", "", "クリア"))
                intended = actor if rng.random() < 0.5 else None
            elif rng.random() < 0.25:
                intended = f"{other}:7"
            if rng.random() < 0.3:
                players[f"{keeper_side}:{rng.choice((1, 2))}"]["pos"] = _near(rng, ball)
                touchers.append(f"{keeper_side}:1")
        elif scenario in ("INTERCEPT", "BLOCK", "RECOVER", "RECOVER_TEAM", "LOCKED"):
            actor = defender if scenario in ("INTERCEPT", "BLOCK") else actor
            touchers = [actor]
            players[actor]["sent_off"] = False
            if scenario == "INTERCEPT":
                intended = f"{att}:{rng.choice((6, 7))}"
                last_touch = f"{att}:8"
            elif scenario == "BLOCK":
                last_touch = f"{att}:8"
            elif scenario == "RECOVER":
                last_touch = rng.choice((None, f"{att}:6", f"{dfn}:6"))
                if rng.random() < 0.4:
                    recovery, recovery_timer = rng.choice((att, dfn)), rng.choice((0.4, 1.5))
            elif scenario == "RECOVER_TEAM":
                last_touch = rng.choice((None, f"{att}:6"))
                recovery, recovery_timer = rng.choice((att, dfn)), rng.choice((0.4, 1.5))
                touchers.append(defender)
                players[defender]["sent_off"] = False
            else:
                last_touch = actor
                pickup_lock = 0.2
                touchers.append(defender)
                players[defender]["sent_off"] = False
        else:
            # HEADERとAIRBORNE（空中の選手）。
            players[actor]["sent_off"] = False
            players[actor]["z"] = rng.choice((4.0, 10.0, 20.0, 35.0))
            players[actor]["technique"] = "HEADER" if scenario == "HEADER" or rng.random() < 0.3 else "IDLE"
            players[actor]["purpose"] = rng.choice(HEADER_PURPOSES[:4]) if scenario == "HEADER" else rng.choice(HEADER_PURPOSES)
            if scenario == "HEADER":
                z = players[actor]["z"] + 45.0 * 0.72 + rng.uniform(-24.0, 24.0)
                z = max(1.0, z)
                ball[0] = goal_x - direction * rng.uniform(80.0, 300.0)
            else:
                z = rng.choice((players[actor]["z"] + 3.0, players[actor]["z"] + 25.0, 18.0))
            last_touch = rng.choice((None, f"{att}:6", f"{dfn}:6"))
            if rng.random() < 0.3:
                intended = actor
        for name in touchers:
            players[name]["pos"] = _near(rng, ball)
        # 触れる選手の能力を極端な値へ寄せ、成功と失敗の両方を通す。
        for name in touchers:
            for key in ("TrapTechnique", "PassInterception", "GoalStopping", "MistakeAvoidance"):
                players[name]["stats"][key] = rng.choice((0.05, 0.4, 0.8, 1.0))
        corner = {"timer": 0.0, "mates": 0}
        if scenario.startswith("KEEPER"):
            corner = {"timer": rng.choice((0.0, 3.0, 3.0)), "mates": rng.choice((0, 3, 6))}
        cases.append({
            "scenario": scenario, "seed": 13600 + index, "ball": ball, "z": z, "vertical_speed": vertical_speed, "velocity": velocity,
            "flight_type": flight_type, "pickup_lock": pickup_lock, "eye": rng.choice((0.0, 0.0, 0.12, 0.3)),
            "catch_forbidden": rng.random() < 0.15, "deception": rng.choice((0.0, 0.3)), "owner": None, "intended": intended,
            "last_touch": last_touch, "recovery": recovery, "recovery_timer": recovery_timer, "players": players, "actor": actor,
            "corner": corner, "side": keeper_side,
        })
    return cases


# {
#   責務: [setup: 選手・ボール・チーム・コーナー局面をケースどおりに設定します]
#   処理: [1: 選手ごとに能力・疲労・退場・位置・高さ・自信・所持スキル・実行中の技・ヘディング目的を設定; 2: スキルと得点の集計を初期化; 3: ボールの位置・高さ・速度・履歴・再取得待ち・回収側を設定; 4: コーナー局面を設定; 5: GKのセーブは対象外として固定]
#   引数: [match: 検証試合; players: 名前から選手; case: ケース]
#   戻り値: [None]
# }
def setup(match, players: dict, case: dict) -> None:
    for name, player in players.items():
        spec = case["players"][name]
        for key, attribute in STATS.items():
            setattr(player, attribute, spec["stats"][key])
        player.stamina = spec["stamina_ratio"] * player.stamina_max
        player.sent_off = spec["sent_off"]
        player.pos.update(spec["pos"])
        player.z = spec["z"]
        player.confidence = spec["confidence"]
        player.skills = frozenset(spec["held"])
        player.skill_cooldowns = {skill: spec["cooldown"] for skill in spec["held"]}
        player.skill_consider_cooldowns = {skill: spec["consider"] for skill in spec["held"]}
        player._active_skill_cooldowns.clear()
        player._active_skill_consider_cooldowns.clear()
        player.technique_command = PlayerCommand[spec["technique"]]
        player.heading_purpose = PlayerCommand[spec["purpose"]]
        player.skill_command = PlayerCommand[spec["skill_command"]]
    match.skill_attempt_counts, match.skill_failure_counts, match.skill_activation_counts = {}, {}, {}
    match.rng = random.Random(case["seed"])
    match.home.rng = match.away.rng = match.rng
    match.decision_timer = 0.0
    ball = match.ball
    ball.pos.update(case["ball"][0], case["ball"][1])
    ball.z = case["z"]
    ball.vel.update(case["velocity"][0], case["velocity"][1])
    ball.vertical_speed = case["vertical_speed"]
    ball.flight_type = case["flight_type"]
    ball.pickup_lock = case["pickup_lock"]
    ball.eye_contact_bonus = case["eye"]
    ball.catch_forbidden = case["catch_forbidden"]
    ball.shot_deception = case["deception"]
    ball.owner = None
    ball.intended = players[case["intended"]] if case["intended"] else None
    ball.last_touch = players[case["last_touch"]] if case["last_touch"] else None
    ball.recovery_team = None if case["recovery"] is None else (match.home if case["recovery"] == "HOME" else match.away)
    ball.recovery_timer = case["recovery_timer"]
    own, other = (match.home, match.away) if case["side"] == "HOME" else (match.away, match.home)
    keeper = own.keeper
    match.corner_phase_timer = case["corner"]["timer"]
    match.corner_defending_team = own if case["corner"]["timer"] > 0.0 else other
    match.corner_counter_players = [player for player in own.players if player is not keeper][:case["corner"]["mates"]]
    # keeper_saveはこの検査の対象外（接触ループだけを動かす）。
    match.keeper_save = lambda: False


# {
#   責務: [observe: 一操作後のボール・チーム・集計・全選手を比較用の値にします]
#   処理: [1: ボールの位置・速度・保持・飛行情報を集める; 2: 判断待ち・シュート数・各集計・カウンター待ちを集める; 3: 全選手の位置・自信・スタミナ・行動・技・スキル・待ち時間・連携・ヘディング・目標を集める]
#   引数: [match: 検証試合; names: 選手から名前]
#   戻り値: [dict: 比較用の値]
# }
def observe(match, names: dict) -> dict:
    ball = match.ball
    team_names = {id(match.home): "HOME", id(match.away): "AWAY"}
    return {
        "ball": {
            "pos": [ball.pos.x, ball.pos.y], "z": ball.z, "vel": [ball.vel.x, ball.vel.y], "vz": ball.vertical_speed,
            "control": [ball.control_offset.x, ball.control_offset.y], "destination": [ball.intended_destination.x, ball.intended_destination.y],
            "owner": names.get(id(ball.owner)), "intended": names.get(id(ball.intended)), "last_touch": names.get(id(ball.last_touch)),
            "catch_forbidden": ball.catch_forbidden, "keeper_response": ball.last_keeper_response,
            "curve_acceleration": ball.curve_acceleration, "curve_vector": [ball.curve_vector.x, ball.curve_vector.y],
            "knuckle": ball.knuckle_amplitude, "flight_type": ball.flight_type, "serial": ball.flight_serial, "shot_serial": ball.shot_serial,
            "shot_outcome": ball.shot_outcome, "shot_miss": ball.shot_miss_announced, "pass_outcome": ball.pass_outcome,
            "pass_brake": ball.pass_brake, "pickup_lock": ball.pickup_lock, "deception": ball.shot_deception, "eye": ball.eye_contact_bonus,
            "recovery_team": team_names.get(id(ball.recovery_team)), "recovery_timer": ball.recovery_timer,
        },
        "decision_timer": match.decision_timer, "shots": [match.home.shots, match.away.shots],
        "pass_counts": dict(match.pass_outcome_counts), "shot_counts": dict(match.shot_outcome_counts),
        "keeper_counts": dict(match.keeper_response_counts),
        "counter": {"HOME": match.counterattack_timer[match.home], "AWAY": match.counterattack_timer[match.away]},
        "skills": [dict(match.skill_attempt_counts), dict(match.skill_failure_counts), dict(match.skill_activation_counts)],
        "players": {
            names[id(p)]: {
                "pos": [p.pos.x, p.pos.y], "z": p.z, "confidence": p.confidence, "stamina": p.stamina, "action": p.action_command.name,
                "action_timer": p.action_timer, "command_target": [p.command_target.x, p.command_target.y], "target": [p.target.x, p.target.y],
                "technique": p.technique_command.name, "technique_timer": p.technique_timer, "skill": p.skill_command.name,
                "skill_timer": p.skill_timer, "one_trap": p.one_trap_shot_timer, "trap_style": p.last_trap_style,
                "heading_purpose": p.heading_purpose.name, "heading_motion": p.heading_motion, "heading_timer": p.heading_motion_timer,
                "heading_direction": [p.heading_direction.x, p.heading_direction.y], "last_header_type": p.last_header_type,
                "fall_after_landing": p.fall_after_landing, "combination": [p.combination_timer, p.combination_quality],
                "cooldowns": dict(p.skill_cooldowns), "consider": dict(p.skill_consider_cooldowns),
                "last_pass_type": p.last_pass_type, "last_shot_type": p.last_shot_type,
                "jump": [p.jump_cooldown, p.jump_ascending, p.jump_peak_height, p.vertical_speed],
            }
            for team in match.teams for p in team.players
        },
    }


# {
#   責務: [classify: 接触の結果を分類名にします]
#   処理: [1: ヘディング・スキル・リレーはボールと行動から; 2: GKは応答から; 3: 保持が移れば成功したコマンド、触れ直しなら失敗の種別、何も起きなければNONE]
#   引数: [match: 検証試合; names: 選手から名前; before_last_touch: 実行前の最後の接触者]
#   戻り値: [str: 分類名]
# }
def classify(match, names: dict, before_last_touch) -> str:
    ball = match.ball
    flight = ball.flight_type
    actions = {p.action_command.name for team in match.teams for p in team.players}
    if flight in ("シュート・ヘディング", "オーバーヘッドボレー", "ヘディングカット", "ヘディングブロック"):
        return "HEADER"
    if flight == "ワンタッチリレー":
        return "RELAY"
    if "SKILL_DIRECT_VOLLEY" in actions and ball.owner is None:
        return "VOLLEY"
    if ball.owner is not None and ball.owner.action_command.name == "SKILL_SET_AND_SHOOT":
        return "SET_AND_SHOOT"
    if ball.last_keeper_response:
        return "KEEPER_" + ball.last_keeper_response
    if ball.owner is not None:
        return ball.owner.action_command.name
    if ball.last_touch is not before_last_touch and ball.pickup_lock == 0.14:
        return "TOUCH_FAIL_" + ball.last_touch.action_command.name
    return "NONE"


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、接触後の観測を返します]
#   処理: [1: 配置を設定; 2: keeper_saveを外してupdate_loose_ballを時間0で一度呼ぶ（接触ループだけが動く）; 3: 観測・イベント・乱数の次値・分類を記録]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    names = {id(p): name for name, p in players.items()}
    setup(match, players, case)
    events = []
    match.add_event = events.append
    before_last_touch = match.ball.last_touch
    match.update_loose_ball(0.0)
    expected = observe(match, names)
    expected["events"] = list(events)
    expected["rng_next"] = match.rng.random()
    expected["outcome"] = classify(match, names, before_last_touch)
    return {**case, "expected": expected}


# {
#   責務: [write_ball_contact_fixture: 全ケースを実行し、fixtureの"ball_contact"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力を書く; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_ball_contact_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["ball_contact"] = {"cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
