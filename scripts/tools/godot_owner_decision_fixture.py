"""保持者の判断（update_owner_decision）とキャリーのスキル選択（choose_owner_carry_skill）などをPython実装で多数の条件から動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD, MATCH_SECONDS
from scripts.match.match_engine import Match
from scripts.match.player_command import PlayerCommand
from scripts.tools import godot_tackle_fixture as base
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/owner_decision"
KEEPER_INDEX = 10
CASES_PER_PROFILE = 48
SKILLS = ("ラストチャンス砲", "フューチャーリード", "キャリーショット", "ハーフウェイ砲", "キャノンミドル", "ブラインドフィード", "幻惑ステップ", "反転ヒールターン",
          "楔のキープ", "タイトタッチ", "スプリントキャリー", "エナジーキープ", "アークカーブ", "揺らぎ弾", "決定機センサー", "サイン連携")
STAT_KEYS = {**base.STAT_KEYS, "pass_power": "PassPower", "dash_speed": "DashSpeed", "stamina_management": "StaminaManagement"}
ACTIONS = ("HOLD_POSITION", "SUPPORT", "TRIANGLE_SUPPORT", "RECEIVE_PASS", "LOSE_MARK", "DIAGONAL_RUN", "RUN_INTO_SPACE", "CREATE_PASS_LANE", "OVERLAP", "PRESS")
OWNER_ACTIONS = ("HOLD_POSITION", "DRIBBLE", "KEEP_BALL", "TRAP")
OWNER_TIMER_KEYS = ("cruyff_timer", "razor_dribble_timer", "roulette_timer", "post_play_timer", "high_speed_dribble_timer", "toughness_dynamo_timer",
                    "tricky_feint_timer", "shadow_striker_timer", "simulation_timer", "one_trap_shot_timer")
SKILL_COMMANDS = ("IDLE", "IDLE", "IDLE", "IDLE", "IDLE", "SKILL_CLOSE_LOCK")
DIRECTIONS = ((0.0, 1.0), (0.0, -1.0), (1.0, 0.0), (-0.6, 0.8), (0.6, -0.8), (-1.0, 0.0))
BODY_EXTRA = ("cruyff_timer", "razor_dribble_timer", "roulette_timer", "post_play_timer", "high_speed_dribble_timer", "toughness_dynamo_timer", "tricky_feint_timer",
              "shadow_striker_timer", "simulation_timer", "one_trap_shot_timer", "kick_motion_duration")
# 全選手の乱数配置の基準（保持者から160以上離す）と、型に依らない既定の条件。
BASE = {"dist": (150.0, 1900.0), "dy": 700.0, "pressure": (25.0, 55.0, 80.0, 100.0, 130.0, 220.0), "mates": (2, 5), "mate_dist": (60.0, 150.0, 260.0, 380.0),
        "held": None, "late": False, "keeper": False, "timer": (0.0, 0.0, 0.0, 0.3), "stag": (0.0, 0.0, 2.0, 4.0, 9.0), "owner": {}, "timers": {},
        "stamina": (1.0, 1.0, 0.6, 0.25, 0.1), "corner": False, "pending": False, "response": ("",), "mates_off": False, "keeper_off": False,
        "dts": (0.05, 0.05, 0.016, 0.3), "behind": False, "kind": "owner_decision", "lucky": 0}
LOW_SKILL = {"stamina_management": 0.9, "intelligence": 0.2, "dribble_technique": 0.2}
HIGH_SKILL = {"shooting_technique": 0.95, "shot_accuracy": 0.9, "shot_power": 0.9, "passing_technique": 0.9, "intelligence": 0.9, "dribble_technique": 0.9}
PROFILES = tuple({**BASE, **overrides} for overrides in (
    {},
    {"dist": (60.0, 250.0), "dy": 190.0, "pressure": (30.0, 70.0, 130.0, 260.0), "owner": HIGH_SKILL},
    {"dist": (10.0, 84.0), "dy": 95.0, "pressure": (30.0, 90.0, 200.0), "timer": (0.0,), "held": []},
    {"dist": (10.0, 84.0), "dy": 420.0, "pressure": (30.0, 90.0, 200.0), "timer": (0.0,), "held": []},
    {"dist": (240.0, 460.0), "dy": 200.0, "held": ["キャノンミドル"], "timer": (0.0,), "owner": HIGH_SKILL},
    {"dist": (450.0, 900.0), "dy": 180.0, "held": ["ハーフウェイ砲"], "timer": (0.0,), "owner": HIGH_SKILL},
    {"dist": (50.0, 300.0), "dy": 200.0, "held": ["キャリーショット"], "timer": (0.0,), "owner": HIGH_SKILL},
    {"late": True, "dist": (50.0, 700.0), "dy": 400.0, "held": ["ラストチャンス砲", "フューチャーリード"], "timer": (0.0,), "owner": HIGH_SKILL},
    {"held": ["フューチャーリード"], "timer": (0.0,), "owner": {"intelligence": 0.9, "confidence": 1.0}, "lucky": 1, "late": False, "dist": (50.0, 900.0)},
    {"timers": {"simulation_timer": (0.9,)}, "timer": (0.0,), "dist": (60.0, 900.0), "dy": 300.0},
    {"pressure": (20.0, 45.0, 70.0, 95.0), "held": ["ブラインドフィード"], "timer": (0.0,), "behind": True, "owner": {"passing_technique": 0.9, "intelligence": 0.85}},
    {"stamina": (0.02, 0.1, 0.2, 0.3), "owner": LOW_SKILL, "timer": (0.0,), "pressure": (40.0, 100.0, 220.0)},
    {"keeper": True, "timer": (-0.1, 0.0), "response": ("CATCH", "", "TRAP"), "dist": (700.0, 2000.0), "mates": (0, 5)},
    {"keeper": True, "timer": (0.4, 1.0), "response": ("CATCH", ""), "dist": (700.0, 2000.0)},
    {"corner": True, "timer": (0.0,), "pressure": (30.0, 60.0, 120.0, 220.0), "dist": (900.0, 2000.0), "dy": 500.0},
    {"timers": {"cruyff_timer": (0.2, 0.5), "razor_dribble_timer": (0.0, 0.4), "roulette_timer": (0.0, 0.3)}, "timer": (0.5,)},
    {"timers": {"razor_dribble_timer": (0.5,), "roulette_timer": (0.0, 0.3)}, "timer": (0.5,)},
    {"timers": {"roulette_timer": (0.3, 0.6)}, "timer": (0.5,)},
    {"pending": True},
    {"timers": {"one_trap_shot_timer": (0.3,)}, "dist": (100.0, 800.0)},
    {"timers": {"post_play_timer": (0.5,), "shadow_striker_timer": (0.0, 0.4)}, "stag": (0.0, 5.0, 12.0), "dist": (50.0, 500.0), "dy": 250.0, "timer": (0.0,)},
    {"mates_off": True, "timer": (0.0,), "dist": (50.0, 500.0), "dy": 250.0},
    {"keeper_off": True, "dist": (30.0, 240.0), "dy": 200.0, "timer": (0.0,)},
    {"held": ["幻惑ステップ", "反転ヒールターン", "楔のキープ", "タイトタッチ", "スプリントキャリー", "エナジーキープ"], "timer": (0.0,), "pressure": (15.0, 30.0, 50.0, 70.0, 100.0, 140.0, 220.0),
     "owner": {"dribble_technique": 0.9, "intelligence": 0.9, "passing_technique": 0.85}, "stamina": (1.0, 0.25, 0.1), "dist": (300.0, 1500.0)},
    {"kind": "carry", "held": ["幻惑ステップ", "反転ヒールターン", "楔のキープ", "タイトタッチ", "スプリントキャリー", "エナジーキープ"], "pressure": (15.0, 30.0, 50.0, 70.0, 100.0, 160.0, 260.0),
     "owner": {"dribble_technique": 0.95, "intelligence": 0.95, "passing_technique": 0.9, "dribble_physical": 0.9, "confidence": 1.0}, "stamina": (1.0, 0.25, 0.1, 0.05),
     "dist": (150.0, 1500.0), "lucky": 0},
    {"kind": "carry", "held": ["幻惑ステップ", "タイトタッチ", "スプリントキャリー", "エナジーキープ"], "pressure": (20.0, 60.0, 120.0), "owner": LOW_SKILL, "stamina": (1.0, 0.1, 0.05),
     "dist": (150.0, 1500.0)},
    {"kind": "carry", "timers": {"tricky_feint_timer": (0.0, 0.5), "cruyff_timer": (0.0, 0.4), "post_play_timer": (0.0, 0.5), "razor_dribble_timer": (0.0, 0.5),
                                "high_speed_dribble_timer": (0.0, 0.6), "toughness_dynamo_timer": (0.0, 1.0)}, "held": [], "dist": (150.0, 1500.0), "stamina": (1.0, 0.05, 0.3)},
    {"kind": "carry", "dist": (5.0, 120.0), "dy": 500.0, "held": ["タイトタッチ"], "timers": {"cruyff_timer": (0.0, 0.4)}},
    {"kind": "carry", "dist": (150.0, 1500.0), "held": ["楔のキープ"], "pressure": (20.0, 50.0, 90.0), "owner": {"passing_technique": 0.9, "intelligence": 0.95}},
    {"kind": "cutback", "dist": (5.0, 120.0), "dy": 500.0, "held": [], "pressure": (60.0, 200.0)},
    {"kind": "cutback", "dist": (5.0, 120.0), "dy": 500.0, "held": [], "pending": True},
    {"kind": "cutback", "keeper": True, "held": []},
    {"held": ["アークカーブ", "揺らぎ弾", "決定機センサー", "サイン連携"], "timer": (0.0,), "dist": (60.0, 330.0), "dy": 200.0, "owner": HIGH_SKILL, "pressure": (30.0, 80.0, 220.0)},
))


# {
#   責務: [clamp_point: 点を競技場の内側へ収めます]
#   処理: [1: 各軸を端から5以内へ丸める]
#   引数: [point: 点]
#   戻り値: [list: 丸めた点]
# }
def clamp_point(point: list) -> list:
    return [min(FIELD.right - 5, max(FIELD.left + 5, point[0])), min(FIELD.bottom - 5, max(FIELD.top + 5, point[1]))]


# {
#   責務: [involve: 選手の速度・疲労・スキル・能力・目標・行動を乱数で作り、既存の設定へ重ねます]
#   処理: [1: タックル用の生成に加え、所持スキルを本件のスキル群から振る; 2: 目標点と行動を振る]
#   引数: [rng: 乱数; spec: 既存の設定; profile: 条件の型]
#   戻り値: [dict: 重ねた設定]
# }
def involve(rng: random.Random, spec: dict, profile: dict) -> dict:
    held = [skill for skill in SKILLS if rng.random() < 0.5]
    attrs = {"skill": rng.uniform(0.88, 1.12), "confidence": rng.random(), "yellow_cards": rng.choice([0, 0, 1]), "sent_off": rng.random() < 0.04,
             **{key: base.level(rng) for key in STAT_KEYS}}
    here = spec["pos"]
    return {**spec, "vel": [rng.uniform(-160, 160), rng.uniform(-160, 160)], "ratio": rng.choice(profile["stamina"]), "held": held,
            "cooldowns": {skill: rng.choice([0.0, 0.0, 0.0, 2.5]) for skill in held}, "consider": {skill: rng.choice([0.0, 0.0, 0.0, 0.0, 0.3]) for skill in held},
            "attrs": attrs, "action": rng.choice(ACTIONS), "target": clamp_point([here[0] + rng.uniform(-220, 220), here[1] + rng.uniform(-220, 220)])}


# {
#   責務: [place_owner: 保持者の位置を、相手ゴールからの距離と中央からのずれの範囲で決めます]
#   処理: [1: キーパーなら自陣ゴール近く; 2: それ以外は相手ゴールから距離を取る]
#   引数: [rng: 乱数; profile: 条件の型; side: 攻撃側]
#   戻り値: [list: 保持者の位置]
# }
def place_owner(rng: random.Random, profile: dict, side: str) -> list:
    toward = -1.0 if side == "HOME" else 1.0
    goal_x = FIELD.right if side == "HOME" else FIELD.left
    reach = rng.uniform(20.0, 160.0) if profile["keeper"] else rng.uniform(*profile["dist"])
    sign = -1.0 if profile["keeper"] else 1.0
    return clamp_point([goal_x + sign * toward * reach, FIELD.centery + rng.uniform(-profile["dy"], profile["dy"])])


# {
#   責務: [lucky_seed: 最初の乱数が極めて小さい種を探し、重みの小さいスキルの発動を再現できるようにします]
#   処理: [1: 指定が0なら元の種; 2: 指定が1なら最初のrandom()が0.0016未満になる種まで進める]
#   引数: [seed: 元の種; wanted: 0か1]
#   戻り値: [int: 使う種]
# }
def lucky_seed(seed: int, wanted: int) -> int:
    chosen = seed
    while wanted and random.Random(chosen).random() >= 0.0016:
        chosen += 7919
    return chosen


# {
#   責務: [make_case: 一つの条件（配置・能力・スキル・状態）を乱数で作ります]
#   処理: [1: 保持者・味方・相手・相手GKを配置; 2: 型の指定どおり保持者の能力・スキル・タイマーを設定; 3: 試合状態（判断待ち・停滞・時間・コーナー・予約）を決める]
#   引数: [rng: 乱数; profile: 条件の型; index: 通し番号]
#   戻り値: [dict: ケース定義]
# }
def make_case(rng: random.Random, profile: dict, index: int) -> dict:
    side = ("HOME", "AWAY")[index % 2]
    other = ("AWAY", "HOME")[index % 2]
    names = [name_side + ":" + str(number) for name_side in ("HOME", "AWAY") for number in range(11)]
    owner = side + ":" + str(KEEPER_INDEX if profile["keeper"] else rng.randint(0, 9))
    owner_pos = place_owner(rng, profile, side)
    specs = base.make_layout(rng, names, owner_pos)
    for name in names:
        specs[name] = involve(rng, specs[name], profile)
        specs[name]["attrs"] = {**specs[name]["attrs"], "sent_off": specs[name]["attrs"]["sent_off"] and name != owner}
    mates = [name for name in names if name.startswith(side) and name != owner]
    foes = [name for name in names if name.startswith(other)]
    for name in rng.sample(mates, rng.randint(*profile["mates"])):
        angle = rng.uniform(0.0, 6.28) if not profile["behind"] else rng.uniform(1.7, 4.5)
        specs[name]["pos"] = clamp_point(base.around(owner_pos, rng.choice(profile["mate_dist"]) + rng.uniform(0.0, 30.0), angle))
        specs[name]["attrs"] = {**specs[name]["attrs"], "sent_off": False}
    for slot, name in enumerate(rng.sample([foe for foe in foes if foe != other + ":" + str(KEEPER_INDEX)], 3)):
        distance = rng.choice(profile["pressure"]) if slot == 0 else rng.uniform(60.0, 300.0)
        specs[name]["pos"] = clamp_point(base.around(owner_pos, distance, rng.uniform(0.0, 6.28)))
        specs[name]["attrs"] = {**specs[name]["attrs"], "sent_off": False}
    keeper = other + ":" + str(KEEPER_INDEX)
    goal_x = FIELD.right if side == "HOME" else FIELD.left
    specs[keeper]["pos"] = clamp_point([goal_x + (-1.0 if side == "HOME" else 1.0) * rng.uniform(10.0, 120.0), FIELD.centery + rng.uniform(-200.0, 200.0)])
    specs[keeper]["attrs"] = {**specs[keeper]["attrs"], "sent_off": profile["keeper_off"]}
    for name in mates:
        specs[name]["attrs"] = {**specs[name]["attrs"], "sent_off": profile["mates_off"] or specs[name]["attrs"]["sent_off"]}
    forced = profile["held"]
    held = specs[owner]["held"] if forced is None else forced
    owner_attrs = {**specs[owner]["attrs"], "sent_off": False, **profile["owner"],
                   **{key: rng.choice(profile["timers"].get(key, (0.0, 0.0))) for key in OWNER_TIMER_KEYS}}
    specs[owner].update({"pos": owner_pos, "held": held, "attrs": owner_attrs, "action": rng.choice(OWNER_ACTIONS), "ratio": rng.choice(profile["stamina"]),
                         "skill_command": rng.choice(SKILL_COMMANDS) if forced is None else "IDLE",
                         "cooldowns": {skill: (specs[owner]["cooldowns"][skill] if forced is None else 0.0) for skill in held},
                         "consider": {skill: (specs[owner]["consider"][skill] if forced is None else 0.0) for skill in held}})
    defending = rng.choice([side, other]) if profile["corner"] else ""
    counters = rng.sample(names[:11] if side == "HOME" else names[11:], rng.randint(0, 4))
    return {"kind": profile["kind"], "seed": lucky_seed(13000 + index, profile["lucky"]), "side": side, "owner": owner, "defenders": [], "dt": rng.choice(profile["dts"]),
            "home_tactic": rng.choice(base.TACTICS), "away_tactic": rng.choice(base.TACTICS), "specs": specs, "ball_z": rng.choice([0.0, 0.0, 6.0]),
            "decision_timer": rng.choice(profile["timer"]), "stagnation": rng.choice(profile["stag"]),
            "game_time": rng.uniform(MATCH_SECONDS - 54.0, MATCH_SECONDS - 1.0) if profile["late"] else rng.uniform(0.0, 5000.0),
            "multiplier": rng.choice([1.0, 1.0, 0.5, 3.0]), "response": rng.choice(profile["response"]),
            "offset": [rng.uniform(-12.0, 12.0), rng.uniform(-6.0, 6.0)], "pending": profile["pending"], "mate": mates[0],
            "corner": {"timer": 2.0 if profile["corner"] else 0.0, "defending": defending, "counters": counters},
            "dirs": {key: rng.choice(DIRECTIONS) for key in ("cruyff", "tricky", "roulette")}, "stat_keys": STAT_KEYS}


# {
#   責務: [make_cases: 全条件の型を同数ずつ作ります]
#   処理: [1: 型ごとに指定数のケースを作る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    rng = random.Random(1283)
    return [make_case(rng, profile, number * CASES_PER_PROFILE + step) for number, profile in enumerate(PROFILES) for step in range(CASES_PER_PROFILE)]


# {
#   責務: [apply_extras: タックルの設定に加えて、目標・向き・保持位置・試合状態・コーナー・予約キックを整えます]
#   処理: [1: 全選手の目標を設定; 2: 保持者の向きを設定; 3: ボールの保持位置と応答; 4: 判断待ち・停滞・時間・倍率; 5: コーナー局面; 6: 予約キック]
#   引数: [match: 検証試合; players: 識別名から選手; case: ケース]
#   戻り値: [bool: 予約キックを作れたか]
# }
def apply_extras(match, players: dict, case: dict) -> bool:
    base.apply_specs(match, players, case)
    for name, player in players.items():
        player.target.update(case["specs"][name]["target"])
    owner = players[case["owner"]]
    owner.cruyff_direction.update(case["dirs"]["cruyff"])
    owner.tricky_feint_direction.update(case["dirs"]["tricky"])
    owner.roulette_direction.update(case["dirs"]["roulette"])
    match.ball.control_offset.update(case["offset"])
    match.ball.last_keeper_response = case["response"]
    match.decision_timer, match.possession_stagnation = case["decision_timer"], case["stagnation"]
    match.game_time, match.ai_rethink_multiplier = case["game_time"], case["multiplier"]
    team = {"HOME": match.home, "AWAY": match.away}.get(case["corner"]["defending"])
    match.corner_phase_timer, match.corner_defending_team = case["corner"]["timer"], team
    match.corner_counter_players = [players[name] for name in case["corner"]["counters"]]
    return bool(case["pending"]) and match.begin_kick(owner, PlayerCommand.PASS, players[case["mate"]], None, 0.0, None)


# {
#   責務: [snapshot: タックルの観測に、保持者の判断が変える項目（タイマー・向き・予約の詳細）を足して写します]
#   処理: [1: タックルの観測を取る; 2: 全選手のスキル・動きのタイマーと向きを足す; 3: 予約キックの目標を足す]
#   引数: [match: 試合; players: 識別名から選手; ids: 選手参照から識別名; rng: 乱数]
#   戻り値: [dict: 比較用の値]
# }
def snapshot(match, players: dict, ids: dict, rng) -> dict:
    result = base.snapshot(match, players, ids, rng)
    pending = match.pending_kick
    result["extra"] = {"bodies": {name: {"timers": [getattr(p, key) for key in BODY_EXTRA],
                                         "directions": [[p.cruyff_direction.x, p.cruyff_direction.y], [p.tricky_feint_direction.x, p.tricky_feint_direction.y],
                                                        [p.roulette_direction.x, p.roulette_direction.y]]} for name, p in players.items()},
                       "pending": [None, None, None] if pending is None else [
                           base.identity_of(ids, pending.target_player), pending.set_piece_skill, [pending.target_point.x, pending.target_point.y]]}
    return result


# {
#   責務: [act_decision: 保持者の判断を一刻み進めます]
#   処理: [1: update_owner_decisionを実行]
#   引数: [match: 試合; players: 識別名から選手; case: ケース]
#   戻り値: [list|None: 結果なし]
# }
def act_decision(match, players: dict, case: dict):
    match.update_owner_decision(case["dt"])


# {
#   責務: [act_carry: キャリーのスキルを選びます]
#   処理: [1: 最寄りの相手と距離を求め; 2: choose_owner_carry_skillを実行し、行動・目標・移動を記録]
#   引数: [match: 試合; players: 識別名から選手; case: ケース]
#   戻り値: [list|None: [最寄りの相手名, 距離, 行動名, 目標x, 目標y, 移動名]。行動なしはNone]
# }
def act_carry(match, players: dict, case: dict):
    owner = players[case["owner"]]
    foes = [(name, p) for name, p in players.items() if name.startswith("HOME" if case["side"] == "AWAY" else "AWAY") and not p.sent_off]
    name, nearest = min(foes, key=lambda item: item[1].pos.distance_to(owner.pos))
    distance = nearest.pos.distance_to(owner.pos)
    result = match.choose_owner_carry_skill(owner, nearest, distance)
    return [name, distance, None] if result is None else [name, distance, [result[0].name, result[1].x, result[1].y, result[2].name]]


# {
#   責務: [act_cutback: ゴールライン際の古い目標を切り返しへ直します]
#   処理: [1: enforce_goal_line_cutbackを実行]
#   引数: [match: 試合; players: 識別名から選手; case: ケース]
#   戻り値: [list|None: 結果なし]
# }
def act_cutback(match, players: dict, case: dict):
    match.enforce_goal_line_cutback()


ACTIONS_BY_KIND = {"owner_decision": act_decision, "carry": act_carry, "cutback": act_cutback}


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、実行後の観測を返します]
#   処理: [1: 配置・乱数・通知記録を設定; 2: 種別に応じて保持者の判断・キャリー選択・切り返しを実行; 3: 観測を取る]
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
    begun = apply_extras(match, players, case)
    outcome = ACTIONS_BY_KIND[case["kind"]](match, players, case)
    return {**case, "begun": bool(begun), "outcome": outcome, "expected": snapshot(match, players, ids, match.rng)}


# {
#   責務: [write_owner_decision_fixture: 全ケースを実行し、fixtureの"owner_decision"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力を生成; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_owner_decision_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["owner_decision"] = {"stat_keys": STAT_KEYS, "defaults": base.DEFAULTS, "cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False, separators=(",", ":")), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
