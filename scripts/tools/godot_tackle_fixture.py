"""タックル（try_tackles）とスライドのキック（choose_slide_kick）をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import math
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match.match_engine import Match
from scripts.match.player_command import PlayerCommand
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/tackle"
KEEPER_INDEX = 10
# Pythonの属性名からGodotの正規化能力キーへの対応（両側で同じ値を差し込む）。
STAT_KEYS = {"steal_technique": "StealTechnique", "trap_technique": "TrapTechnique", "dribble_technique": "DribbleTechnique",
             "dribble_physical": "DribblePhysical", "physical_play_quality": "PhysicalPlayQuality", "safe_play": "SafePlay",
             "shooting_technique": "ShootingTechnique", "shot_power": "ShotPower", "shot_accuracy": "ShotAccuracy",
             "passing_technique": "PassingTechnique", "intelligence": "Intelligence", "mistake_avoidance": "MistakeAvoidance",
             "goal_stopping": "GoalStopping"}
SKILLS = ("パワースライド", "密着封鎖", "スライドフィニッシュ", "アークカーブ", "揺らぎ弾", "決定機センサー")
TACTICS = ("ULTRA_ATTACK", "ATTACK", "BALANCE", "DEFEND", "ULTRA_DEFEND", "RANDOM", "NO_INSTRUCTION")
OWNER_ACTIONS = ("DRIBBLE", "KEEP_BALL", "TRAP", "HOLD_POSITION", "SKILL_SPIN_TURN", "SKILL_TIGHT_TOUCH", "PASS")
DEFENDER_SKILL_COMMANDS = ("IDLE", "IDLE", "IDLE", "IDLE", "SKILL_CLOSE_LOCK", "SKILL_SPIN_TURN")
OWNER_TIMERS = ("roulette_timer", "cruyff_timer", "post_play_timer", "razor_dribble_timer", "tricky_feint_timer", "high_speed_dribble_timer")
DISTANCES = (6.0, 9.0, 11.0, 13.0, 16.0, 19.0, 22.0, 30.0, 40.0, 55.0, 70.0, 90.0)
LEVELS = (0.0, 1.0, 0.5, 0.2, 0.8)
DTS = (0.016, 0.05, 0.3, 1.0, 4.0)
TACKLE_COUNT = 780
SLIDE_KICK_COUNT = 300
BODY_RESET = ("fallen_timer", "slide_timer", "slide_cooldown", "z", "roulette_timer", "roulette_success", "cruyff_timer", "post_play_timer",
              "razor_dribble_timer", "tricky_feint_timer", "high_speed_dribble_timer", "one_side_cut_timer", "demon_press_timer")
BALL_FIELDS = ("curve_acceleration", "knuckle_amplitude", "flight_type", "recovery_timer", "pickup_lock", "eye_contact_bonus",
               "catch_forbidden", "last_keeper_response", "shot_outcome", "pass_outcome", "flight_serial")


# {
#   責務: [level: 能力値を両端・中間・乱数から選びます]
#   処理: [1: 半分は代表値から選ぶ; 2: 残りは一様乱数]
#   引数: [rng: 乱数]
#   戻り値: [float: 0..1の値]
# }
def level(rng: random.Random) -> float:
    return rng.choice(LEVELS) if rng.random() < 0.5 else rng.random()


# 設定に無い項目の既定値（巻き込まれない選手は位置だけを持つ）。
DEFAULTS = {"vel": [0.0, 0.0], "ratio": 1.0, "action": "HOLD_POSITION", "technique": "IDLE", "skill_command": "IDLE", "held": [],
            "cooldowns": {}, "consider": {}, "attrs": {"sent_off": False, "yellow_cards": 0}}


# {
#   責務: [involve: 関わる選手の設定（疲労・行動・スキル・能力・自信）を乱数で作り、既存の設定へ重ねます]
#   処理: [1: 速度・疲労・技量・自信を振る; 2: 所持スキルとクールダウンを振る; 3: 能力を振って属性として足す]
#   引数: [rng: 乱数; spec: 既存の設定]
#   戻り値: [dict: 重ねた設定]
# }
def involve(rng: random.Random, spec: dict) -> dict:
    held = [skill for skill in SKILLS if rng.random() < 0.55]
    attrs = {"skill": rng.uniform(0.88, 1.12), "confidence": rng.random(), "yellow_cards": rng.choice([0, 0, 1]), "sent_off": rng.random() < 0.04,
             **{key: level(rng) for key in STAT_KEYS}}
    return {**spec, "vel": [rng.uniform(-160, 160), rng.uniform(-160, 160)], "ratio": rng.choice([1.0, 1.0, 0.6, 0.12, 0.0]), "held": held,
            "cooldowns": {skill: rng.choice([0.0, 0.0, 0.0, 2.5]) for skill in held},
            "consider": {skill: rng.choice([0.0, 0.0, 0.0, 0.0, 0.3]) for skill in held}, "attrs": attrs}


# {
#   責務: [around: 基準点から指定の距離・角度にある点を返します]
#   処理: [1: 角度の単位ベクトルを掛けて足す]
#   引数: [origin: 基準点; distance: 距離; angle: 角度]
#   戻り値: [list: 点]
# }
def around(origin: list, distance: float, angle: float) -> list:
    return [origin[0] + distance * math.cos(angle), origin[1] + distance * math.sin(angle)]


# {
#   責務: [keep_away: 基準点に近すぎる点を、基準点から指定距離まで外側へ押し出します]
#   処理: [1: 距離と下限から拡大率を求める（遠ければ1）; 2: 基準点からの差を拡大する]
#   引数: [point: 点; origin: 基準点; minimum: 下限距離]
#   戻り値: [list: 押し出した点]
# }
def keep_away(point: list, origin: list, minimum: float) -> list:
    scale = max(1.0, minimum / max(0.001, math.dist(point, origin)))
    return [origin[0] + (point[0] - origin[0]) * scale, origin[1] + (point[1] - origin[1]) * scale]


# {
#   責務: [make_layout: 全選手を乱数で配置し、基準点の周囲からは遠ざけます]
#   処理: [1: 全選手を場内へ置き; 2: 基準点から160未満の選手を押し出して場内へ戻す]
#   引数: [rng: 乱数; names: 選手識別名; origin: 基準点]
#   戻り値: [dict: 識別名から設定]
# }
def make_layout(rng: random.Random, names: list, origin: list) -> dict:
    specs = {}
    for name in names:
        point = keep_away([rng.uniform(FIELD.left + 20, FIELD.right - 20), rng.uniform(FIELD.top + 20, FIELD.bottom - 20)], origin, 160.0)
        specs[name] = {"pos": [min(FIELD.right - 5, max(FIELD.left + 5, point[0])), min(FIELD.bottom - 5, max(FIELD.top + 5, point[1]))]}
    return specs


# 条件の型。分岐を網羅するため、守備者・保持者の能力や距離・位置・スキルを型ごとに偏らせる。
STRONG_DEFENDER = {"steal_technique": 1.0, "physical_play_quality": 0.9, "intelligence": 0.9, "mistake_avoidance": 0.9, "safe_play": 0.9}
WEAK_OWNER = {"dribble_technique": 0.1, "dribble_physical": 0.1, "trap_technique": 0.1, "physical_play_quality": 0.1}
TACKLE_PROFILES = (
    {"box": False, "keeper": False, "sliding": False, "distances": DISTANCES, "defender": {}, "owner": {}, "held": None, "dts": DTS},
    {"box": True, "keeper": False, "sliding": False, "distances": (40.0, 44.0, 48.0, 50.0, 30.0), "defender": STRONG_DEFENDER, "owner": WEAK_OWNER,
     "held": ["パワースライド", "密着封鎖"], "dts": (1.0, 4.0, 4.0), "clean": True},
    {"box": False, "keeper": False, "sliding": True, "distances": (4.0, 8.0, 12.0, 15.0, 16.0), "defender": {**STRONG_DEFENDER, "safe_play": 1.0},
     "owner": WEAK_OWNER, "held": ["パワースライド"], "dts": (0.3, 1.0, 4.0), "clean": True},
    {"box": True, "keeper": False, "sliding": True, "distances": (6.0, 10.0, 14.0), "defender": {"safe_play": 0.0, "physical_play_quality": 0.0},
     "owner": {}, "held": ["パワースライド"], "dts": (1.0, 4.0)},
    {"box": False, "keeper": False, "sliding": False, "distances": (4.0, 7.0, 9.0, 11.0, 12.0), "defender": STRONG_DEFENDER,
     "owner": WEAK_OWNER, "held": ["密着封鎖"], "dts": (0.3, 1.0, 4.0), "clean": True},
    {"box": True, "keeper": True, "sliding": False, "distances": (2.0, 5.0, 8.0, 11.0, 14.0), "defender": {"goal_stopping": 0.9, "trap_technique": 0.9, "intelligence": 0.9},
     "owner": {}, "held": None, "dts": (0.3, 1.0, 4.0)},
    {"box": False, "keeper": False, "sliding": False, "distances": (3.0, 6.0, 9.0, 12.0), "defender": STRONG_DEFENDER, "owner": WEAK_OWNER,
     "held": None, "dts": (1.0, 4.0), "action": ("TRAP",)},
    {"box": False, "keeper": False, "sliding": True, "distances": (5.0, 9.0, 13.0, 16.0), "defender": {"safe_play": 0.8}, "owner": {},
     "held": None, "dts": (0.3, 1.0, 4.0)},
    {"box": False, "keeper": False, "sliding": True, "distances": (4.0, 8.0, 12.0, 15.0), "defender": {**STRONG_DEFENDER, "safe_play": 1.0, "intelligence": 1.0},
     "owner": WEAK_OWNER, "held": ["パワースライド"], "dts": (0.016, 0.05, 0.3), "clean": True},
    {"box": False, "keeper": False, "sliding": True, "distances": (4.0, 8.0, 12.0, 15.0), "defender": {**STRONG_DEFENDER, "safe_play": 1.0, "intelligence": 1.0},
     "owner": WEAK_OWNER, "held": ["パワースライド"], "dts": (0.016, 0.05, 0.3), "clean": True},
    {"box": False, "keeper": False, "sliding": True, "distances": (4.0, 8.0, 12.0, 15.0), "defender": {**STRONG_DEFENDER, "safe_play": 1.0, "intelligence": 1.0},
     "owner": WEAK_OWNER, "held": ["パワースライド"], "dts": (0.016, 0.05, 0.3), "clean": True},
    {"box": False, "keeper": False, "sliding": False, "distances": (4.0, 7.0, 9.0, 11.0), "defender": {**STRONG_DEFENDER, "intelligence": 1.0},
     "owner": WEAK_OWNER, "held": ["密着封鎖"], "dts": (0.3, 1.0, 4.0), "action": ("DRIBBLE", "KEEP_BALL"), "clean": True},
)


# {
#   責務: [make_tackle_cases: タックル（立ち・スライド・GKの足元・ファウル・スキル）の条件を乱数で振ります]
#   処理: [1: 型ごとに保持者の側・位置（守備側エリア内か場内）を振る; 2: 最寄りから三人までの守備者を距離帯ごとに置く; 3: 保持者の行動・タイマー・守備者のスキル状態・能力を型に合わせて振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_tackle_cases() -> list[dict]:
    rng = random.Random(1281)
    names = [side + ":" + str(number) for side in ("HOME", "AWAY") for number in range(11)]
    cases = []
    for index in range(TACKLE_COUNT):
        profile = TACKLE_PROFILES[index % len(TACKLE_PROFILES)]
        side = ("HOME", "AWAY")[(index // len(TACKLE_PROFILES)) % 2]
        other = ("AWAY", "HOME")[(index // len(TACKLE_PROFILES)) % 2]
        goal_x = FIELD.right if side == "HOME" else FIELD.left
        toward = -1.0 if side == "HOME" else 1.0
        owner_pos = [goal_x + toward * rng.uniform(15, 380), FIELD.centery + rng.uniform(-330, 330)] if profile["box"] else [
            rng.uniform(FIELD.left + 100, FIELD.right - 100), rng.uniform(FIELD.top + 100, FIELD.bottom - 100)]
        owner = side + ":" + str(rng.randint(1, 9))
        specs = make_layout(rng, names, owner_pos)
        defenders = [other + ":" + str(KEEPER_INDEX if (profile["keeper"] and slot == 0) else rng.randint(1, 9)) for slot in range(rng.randint(1, 3))]
        defenders = list(dict.fromkeys(defenders))
        owner_body = {name: rng.choice([0.0, 0.0, rng.uniform(0.1, 1.0)]) for name in OWNER_TIMERS}
        owner_body.update({"roulette_success": rng.random(), "z": rng.choice([0.0, 0.0, 0.0, 4.0])})
        specs[owner] = involve(rng, {**specs[owner], "pos": owner_pos, "action": rng.choice(profile.get("action", OWNER_ACTIONS)),
                                     "technique": rng.choice(["IDLE", "IDLE", "TRAP"])})
        specs[owner]["attrs"] = {**specs[owner]["attrs"], **owner_body, **profile["owner"], "sent_off": False}
        for slot, name in enumerate(defenders):
            distance = rng.choice(profile["distances"]) + slot * 3.0 if slot == 0 else rng.choice(DISTANCES) + 40.0
            specs[name] = involve(rng, {**specs[name], "pos": around(owner_pos, distance, rng.uniform(0.0, 6.28)),
                                        "skill_command": rng.choice(DEFENDER_SKILL_COMMANDS), "action": rng.choice(["HOLD_POSITION", "PRESS", "MARK"])})
            first = slot == 0
            forced = (profile["held"] or []) if first else []
            held = forced or specs[name]["held"]
            attrs = {**specs[name]["attrs"], "sent_off": False, "slide_timer": rng.uniform(0.05, 0.6) if profile["sliding"] and first else 0.0,
                     "slide_cooldown": rng.choice([0.0, 0.0, 0.0, 1.5]), "slide_foul_checked": rng.random() < 0.3, "slide_kick_used": rng.random() < 0.3,
                     "fallen_timer": rng.choice([0.0, 0.0, 0.0, 0.0, 0.4]), "z": rng.choice([0.0, 0.0, 0.0, 0.0, 3.0]),
                     "one_side_cut_timer": rng.choice([0.0, 0.0, 0.8]), "demon_press_timer": rng.choice([0.0, 0.0, 0.0, 1.2]),
                     "safe_play": rng.choice([0.0, 0.1, 0.5, 1.0, rng.random()]), **(profile["defender"] if first else {})}
            attrs = {**attrs, **({"slide_cooldown": 0.0, "fallen_timer": 0.0, "z": 0.0} if profile.get("clean") and first else {})}
            specs[name].update({"held": held, "attrs": attrs, "ratio": 1.0 if profile.get("clean") and first else specs[name]["ratio"],
                                "cooldowns": {skill: 0.0 for skill in held} if forced else specs[name]["cooldowns"],
                                "consider": {skill: 0.0 for skill in held} if forced else specs[name]["consider"]})
            specs[name]["skill_command"] = "IDLE" if forced and rng.random() < 0.8 else specs[name]["skill_command"]
        cases.append({"kind": "tackle", "seed": 12800 + index, "side": side, "owner": owner, "defenders": defenders, "dt": rng.choice(profile["dts"]),
                      "home_tactic": rng.choice(TACTICS), "away_tactic": rng.choice(TACTICS), "specs": specs,
                      "ball_z": rng.choice([0.0, 0.0, 0.0, 6.0, 20.0, 30.0])})
    return cases


# {
#   責務: [make_slide_kick_cases: スライドのキック（フィニッシュ・パス・何もしない・早期終了）の条件を乱数で振ります]
#   処理: [1: 型ごとに滑る選手を相手ゴールの近く（フィニッシュ型）か中盤（パス型・一般）へ置く; 2: 最寄りの相手を近距離か遠距離に置く; 3: 滑り状態・使用済み・予約キック・保持者を振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_slide_kick_cases() -> list[dict]:
    rng = random.Random(1282)
    names = [side + ":" + str(number) for side in ("HOME", "AWAY") for number in range(11)]
    cases = []
    for index in range(SLIDE_KICK_COUNT):
        kind = index % 4
        side = ("HOME", "AWAY")[index % 2]
        other = ("AWAY", "HOME")[index % 2]
        goal_x = FIELD.right if side == "HOME" else FIELD.left
        toward = -1.0 if side == "HOME" else 1.0
        slider = side + ":" + str(rng.randint(1, 9))
        slider_pos = [goal_x + toward * (rng.uniform(20, 220) if kind == 0 else rng.uniform(200, 1000)), FIELD.centery + rng.uniform(-300, 300)]
        specs = make_layout(rng, names, slider_pos)
        mate = side + ":" + str((int(slider.split(":")[1]) % 9) + 1)
        opponent = other + ":" + str(rng.randint(1, 9))
        held = [skill for skill in SKILLS if rng.random() < 0.7 and (kind != 1 or skill != "スライドフィニッシュ")]
        free = kind < 2
        specs[slider] = involve(rng, {**specs[slider], "pos": slider_pos, "ratio": rng.choice([1.0, 1.0, 0.5])})
        specs[slider].update({"held": held, "skill_command": "IDLE", "ratio": rng.choice([1.0, 1.0, 0.5]),
                              "cooldowns": {skill: 0.0 if free else rng.choice([0.0, 0.0, 0.0, 2.0]) for skill in held}, "consider": {skill: 0.0 for skill in held}})
        specs[slider]["attrs"] = {**specs[slider]["attrs"], "sent_off": False, "slide_timer": 0.4 if free else rng.choice([0.0, 0.4, 0.4, 0.4, 0.4]),
                                  "slide_kick_used": rng.random() < 0.1 and not free,
                                  **({key: 0.95 for key in ("shooting_technique", "shot_accuracy", "shot_power", "passing_technique", "intelligence")} if free else {})}
        specs[opponent] = {**specs[opponent], "pos": around(slider_pos, rng.choice([8.0, 15.0, 26.0] if kind == 1 else [8.0, 15.0, 26.0, 28.0, 45.0, 120.0]),
                                                           rng.uniform(0.0, 6.28))}
        cases.append({"kind": "slide_kick", "seed": 12900 + index, "side": side, "owner": slider, "defenders": [opponent], "dt": 0.05,
                      "home_tactic": rng.choice(TACTICS), "away_tactic": rng.choice(TACTICS), "specs": specs, "ball_z": 0.0,
                      "holder": slider if free else rng.choice([slider] * 8 + [mate]), "pending": index % 9 == 4 and not free, "mate": mate})
    return cases


# {
#   責務: [identity_of: 選手を識別名にします]
#   処理: [1: 識別名の対応から引く（Noneならnull）]
#   引数: [ids: 選手参照から識別名; player: 選手またはNone]
#   戻り値: [str|None: 識別名]
# }
def identity_of(ids: dict, player):
    return ids.get(id(player))


# {
#   責務: [apply_specs: 全選手とボール・試合状態を、ケースの設定どおりに整えます]
#   処理: [1: 選手の位置・速度・疲労・行動・スキルを設定し身体状態を基準へ戻す; 2: 属性（能力・身体状態・自信など）を差し込む; 3: 保持者とボールを設定; 4: 試合の集計・予約・戦術を初期化]
#   引数: [match: 検証試合; players: 識別名から選手; case: ケース]
#   戻り値: [None]
# }
def apply_specs(match, players: dict, case: dict) -> None:
    for name, player in players.items():
        spec = {**DEFAULTS, **case["specs"][name]}
        player.pos.update(spec["pos"])
        player.motion_velocity.update(spec["vel"])
        player.stamina = spec["ratio"] * player.stamina_max
        player.action_command, player.technique_command = PlayerCommand[spec["action"]], PlayerCommand[spec["technique"]]
        player.skill_command = PlayerCommand[spec["skill_command"]]
        player.action_timer = player.technique_timer = player.skill_timer = 0.0
        player.command_target.update(0, 0)
        player.skills = frozenset(spec["held"])
        player.skill_cooldowns = {skill: spec["cooldowns"].get(skill, 0.0) for skill in spec["held"]}
        player.skill_consider_cooldowns = {skill: spec["consider"].get(skill, 0.0) for skill in spec["held"]}
        player._active_skill_cooldowns.clear()
        player._active_skill_consider_cooldowns.clear()
        for key in BODY_RESET:
            setattr(player, key, 0.0)
        player.slide_kick_used = player.slide_foul_checked = False
        for key, value in {**DEFAULTS["attrs"], **spec["attrs"]}.items():
            setattr(player, key, value)
    match.home.tactic, match.away.tactic = case["home_tactic"], case["away_tactic"]
    match.home.rng = match.away.rng = match.rng
    holder = players[case.get("holder", case["owner"])]
    match.ball.owner, match.ball.last_touch, match.ball.intended = holder, None, None
    match.ball.pos.update(holder.pos)
    match.ball.z, match.ball.vertical_speed = case["ball_z"], 0.0
    match.ball.vel.update(0, 0)
    match.decision_timer = 0.0
    match.pending_kick = None
    match.slide_attempts = 0
    match.skill_attempt_counts, match.skill_failure_counts, match.skill_activation_counts = {}, {}, {}


# {
#   責務: [snapshot: 実行後の全選手・ボール・試合の集計・再開・通知・乱数位置を写します]
#   処理: [1: 全選手の行動・位置・スキル・スライド状態; 2: ボールの全項目; 3: 集計・予約・再開・レフェリー・通知・乱数位置]
#   引数: [match: 試合; players: 識別名から選手; ids: 選手参照から識別名; rng: 乱数]
#   戻り値: [dict: 比較用の値]
# }
def snapshot(match, players: dict, ids: dict, rng) -> dict:
    ball = match.ball
    team_side = lambda team: "NONE" if team is None else ("HOME" if team is match.home else "AWAY")
    people = {name: {"pos": [p.pos.x, p.pos.y], "vel": [p.motion_velocity.x, p.motion_velocity.y], "stamina": p.stamina, "confidence": p.confidence,
                     "action": [p.action_command.name, p.action_timer, p.command_target.x, p.command_target.y],
                     "technique": [p.technique_command.name, p.technique_timer], "skill": [p.skill_command.name, p.skill_timer],
                     "movement": p.movement_command.name, "fallen": p.fallen_timer, "yellow": p.yellow_cards, "sent_off": p.sent_off,
                     "slide": [p.slide_timer, p.slide_cooldown, p.slide_direction.x, p.slide_direction.y, p.slide_kick_used, p.slide_foul_checked],
                     "last_slide_kick": p.last_slide_kick, "kick": [p.kick_motion_active, p.kick_motion_elapsed],
                     "cooldowns": dict(p.skill_cooldowns), "consider": dict(p.skill_consider_cooldowns)} for name, p in players.items()}
    return {"players": people,
            "ball": {"position": [ball.pos.x, ball.pos.y, ball.z], "velocity": [ball.vel.x, ball.vel.y, ball.vertical_speed],
                     "control_offset": [ball.control_offset.x, ball.control_offset.y], **{key: getattr(ball, key) for key in BALL_FIELDS},
                     "recovery_team": team_side(ball.recovery_team), "owner": identity_of(ids, ball.owner), "last_touch": identity_of(ids, ball.last_touch),
                     "intended": identity_of(ids, ball.intended)},
            "decision_timer": match.decision_timer, "slide_attempts": match.slide_attempts,
            "skills": {"attempt": dict(match.skill_attempt_counts), "failure": dict(match.skill_failure_counts), "activation": dict(match.skill_activation_counts)},
            "counts": {"foul": match.foul_count, "card": match.card_count, "restart": dict(match.restart_counts), "keeper": dict(match.keeper_response_counts)},
            "counter": {"HOME": match.counterattack_timer[match.home], "AWAY": match.counterattack_timer[match.away]},
            "pending": [match.pending_kick is not None, "" if match.pending_kick is None else match.pending_kick.command.name,
                        identity_of(ids, None if match.pending_kick is None else match.pending_kick.player)],
            "restart": [match.restart_type, team_side(match.restart_team), identity_of(ids, match.restart_taker), match.stoppage_timer,
                        match.banner, match.banner_timer],
            "referee": [match.referee_active, match.referee_card, match.referee_timer, identity_of(ids, match.referee_player)],
            "events": [event.text for event in match._event_history], "rng_next": rng.random()}


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、実行後の観測を返します]
#   処理: [1: 配置・乱数・通知記録を設定; 2: 種別ごとにtry_tacklesまたはchoose_slide_kickを実行; 3: 観測を取る]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    ids = {id(p): name for name, p in players.items()}
    match.rng = random.Random(case["seed"])
    match._event_history = []
    apply_specs(match, players, case)
    slider = players[case["owner"]]
    # 予約キックの分岐は、滑る選手自身が味方へのパスを予約して作る。
    pending = case["kind"] == "slide_kick" and case["pending"] and match.begin_kick(players[case["holder"]], PlayerCommand.PASS, players[case["mate"]], None, 0.0, None)
    {"tackle": lambda: match.try_tackles(case["dt"]), "slide_kick": lambda: match.choose_slide_kick(slider)}[case["kind"]]()
    return {**case, "begun": bool(pending), "expected": snapshot(match, players, ids, match.rng)}


# {
#   責務: [write_tackle_fixture: 全ケースを実行し、fixtureの"tackle"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力を生成; 2: タックルとスライドのキックの全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_tackle_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        cases = make_tackle_cases() + make_slide_kick_cases()
        document["tackle"] = {"stat_keys": STAT_KEYS, "defaults": DEFAULTS, "cases": [run_case(home, away, case) for case in cases]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False, separators=(",", ":")), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
