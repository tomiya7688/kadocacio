"""移動系（保持の停滞・動的状態・縦移動・選手の移動・攻守のオフボール判断）をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD, MATCH_SECONDS
from scripts.match.match_engine import Match
from scripts.match.player_command import PlayerCommand
from scripts.tools import godot_set_piece_fixture as set_piece
from scripts.tools import godot_tackle_fixture as base
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/movement"
KEEPER_INDEX = 10
CASES_PER_PROFILE = 12
# スイーパーキーパーが発動する照合用の種（探索で決め、型の末尾の条件で固定）。
SWEEPER_ACTIVE_SEEDS = (40000, 40000, 40038, 40000, 40037, 40000, 40027, 40022, 40000, 40000, 40001, 40000)
# Pythonの属性名からGodotの正規化能力キーへの対応（両側で同じ値を差し込む）。
STAT_KEYS = {**base.STAT_KEYS, "dash_speed": "DashSpeed", "walk_speed": "WalkSpeed", "dribble_speed": "DribbleSpeed", "pass_interception": "PassInterception",
             "stamina_management": "StaminaManagement", "stamina_recovery": "StaminaRecovery", "fatigue_resistance": "FatigueResistance", "mental": "Mental",
             "base_confidence": "Confidence", "jump_judgment": "JumpJudgment"}
SKILLS = ("背後の狩人", "オーバーロード", "空白カバー", "リカバリーチェイス", "片道封鎖", "猛追プレス", "城塞ブロック", "クールダウン休息", "スイーパーキーパー", "不屈の心",
          "スピンターン", "先読みセーブ", "幻惑ステップ", "タイトタッチ", "スプリントキャリー")
ACTIONS = ("HOLD_POSITION", "SUPPORT", "TRIANGLE_SUPPORT", "MARK", "INTERCEPT_PASS", "PRESS", "COVER", "RUN_INTO_SPACE", "OVERLAP", "HEADER", "BLOCK_SHOT",
           "CREATE_PASS_LANE", "DRIBBLE")
LOCOMOTIONS = ("WALK", "DASH", "IDLE")
TACTICS = base.TACTICS
# ケースごとに乱数で振る身体のタイマー（多くは0のまま）。
TIMER_KEYS = ("relax_timer", "steel_heart_timer", "keeper_attack_timer", "super_save_timer", "chasing_timer", "demon_press_timer", "one_side_cut_timer",
              "high_speed_dribble_timer", "fallen_timer", "slide_timer", "knockback_timer", "roulette_timer", "shadow_striker_timer")
# 観測する身体のタイマー（Godotのbodyと同じ名前）。
BODY_TIMERS = ("relax_timer", "steel_heart_timer", "keeper_attack_timer", "super_save_timer", "chasing_timer", "demon_press_timer", "one_side_cut_timer",
               "high_speed_dribble_timer", "fallen_timer", "slide_timer", "slide_cooldown", "knockback_timer", "roulette_timer", "shadow_striker_timer",
               "collision_cooldown", "kick_recovery_timer")
FLIGHTS = ("", "パス", "シュート", "ロングパス", "クリア")
# 条件の型。種別と、保持者・ボール・状態の偏りを決める。
BASE = {"kind": "movement", "holder": "mate", "ball": "random", "speed": (0.0, 260.0), "toward": False, "steps": (1, 2, 3), "dts": (0.05,), "timer": 0.12,
        "stamina": (1.0, 1.0, 0.7, 0.3), "held": 0.35, "ai": 0.3, "pending": False, "sub": 0, "combo": 0.1, "crowd": (12.0, 40.0, 80.0, 140.0, 240.0),
        "foes": None, "venue": ("NEUTRAL", "HOME", "AWAY"), "late": False, "keeper_depth": (10.0, 420.0), "airborne": 0.05, "recovery": 0.2,
        "catenaccio": (0.0, 0.0, 3.0), "counter": (0.0, 0.0, 2.0), "intended": 0.5, "stag": (0.0, 1.0, 3.0, 8.0), "sim": (-0.5, 4000.0),
        "force_skills": (), "force_attrs": {}}
# 発動の重みが小さいスキルを試すため、全員にスキルと高い知性・自信を与える型で使う能力。
SHARP = {"intelligence": 1.0, "confidence": 1.0, "mistake_avoidance": 1.0, "stamina_management": 1.0}
LOW = {"stamina": (0.03, 0.08, 0.15), "timer": 0.05}
PROFILES = tuple({**BASE, **overrides} for overrides in (
    {},
    {"holder": "keeper", "foes": (0.0, 0.5)},
    {"holder": "none", "speed": (60.0, 420.0), "intended": 0.8},
    {"holder": "none", "ball": "goal", "speed": (0.0, 380.0), "intended": 0.2, "flights": ("シュート",)},
    {"holder": "none", "ball": "box", "speed": (120.0, 520.0), "toward": True, "intended": 0.1},
    {"holder": "mate", "foes": (0.62, 0.98), "ball": "deep", "held": 0.9},
    {"holder": "mate", "held": 0.9, "venue": ("AWAY",), "crowd": (20.0, 30.0, 45.0, 60.0, 75.0)},
    {**LOW, "holder": "mate", "held": 0.9},
    {"timer": 0.6, "airborne": 0.3},
    {"pending": True, "timer": 0.3},
    {"sub": 1, "steps": (1, 2), "venue": ("NEUTRAL",)},
    {"combo": 0.9, "steps": (1, 2)},
    {"holder": "none", "recovery": 1.0, "speed": (0.0, 80.0)},
    {"held": 0.95, "catenaccio": (0.0,), "ball": "deep"},
    {"counter": (1.5,), "steps": (2, 3, 4), "dts": (0.05, 0.05, 0.016)},
    {"ai": 0.9, "steps": (2, 4)},
    {"kind": "dynamic", "steps": (1, 3, 6), "late": True},
    {"kind": "dynamic", "steps": (2, 5), "timer": 0.3},
    {"kind": "stagnation", "steps": (3, 6, 9)},
    {"kind": "vertical", "airborne": 0.7, "steps": (1, 4, 8), "dts": (0.05, 0.016, 0.2)},
    {"kind": "attacking_run", "held": 0.9, "ball": "deep", "foes": (0.4, 0.98)},
    {"kind": "attacking_run", "held": 0.5, **LOW},
    {"kind": "defensive", "held": 0.9, "crowd": (20.0, 60.0, 100.0, 140.0)},
    {"kind": "defensive", "held": 0.5, "ball": "goal", **LOW},
    {"kind": "intercept_target"},
    {"kind": "support_context"},
    {"kind": "sequence", "steps": (3, 5), "held": 0.5},
    {"kind": "sequence", "holder": "none", "steps": (3, 5), "speed": (40.0, 300.0)},
    {**LOW, "force_skills": ("クールダウン休息",), "force_attrs": SHARP, "crowd": (12.0,), "timer": 0.0},
    {"force_skills": ("不屈の心", "スピンターン"), "venue": ("AWAY",), "force_attrs": {**SHARP, "dribble_technique": 1.0, "mental": 0.0}, "crowd": (40.0, 50.0, 60.0),
     "timer": 0.0},
    {"holder": "none", "ball": "box", "toward": True, "speed": (300.0, 520.0), "flights": ("シュート",), "force_skills": ("先読みセーブ",),
     "force_attrs": {**SHARP, "goal_stopping": 1.0, "jump_judgment": 1.0}, "timer": 0.0, "intended": 0.0},
    {"holder": "mate", "foes": (0.66, 0.98), "ball": "deep", "force_skills": ("スイーパーキーパー",), "force_attrs": {**SHARP, "passing_technique": 1.0, "goal_stopping": 1.0},
     "timer": 0.0, "keeper_depth": (10.0, 60.0)},
    # スイーパーキーパーが実際に発動する型。末尾に足すため既存の条件の乱数の消費順と期待値は変わりません。
    # seedsは発動する種を探索して固定した値です。
    {"holder": "mate", "foes": (0.66, 0.98), "ball": "deep", "force_skills": ("スイーパーキーパー",),
     "force_attrs": {**SHARP, "passing_technique": 1.0, "goal_stopping": 1.0},
     "timer": 0.0, "keeper_depth": (10.0, 60.0), "seeds": SWEEPER_ACTIVE_SEEDS},
    # 発動後に危険（相手が近い）になり、攻撃参加の残り秒が0へ戻って巡回へ戻る型。
    {"holder": "mate", "foes": (0.0, 0.12), "ball": "deep", "force_skills": ("スイーパーキーパー",),
     "force_attrs": {**SHARP, "passing_technique": 1.0, "goal_stopping": 1.0, "keeper_attack_timer": 3.0},
     "timer": 0.0, "keeper_depth": (10.0, 60.0)},
))


# {
#   責務: [clamp_point: 点を競技場の内側へ収めます]
#   処理: [1: 各軸を端から12以内へ丸める]
#   引数: [point: 点]
#   戻り値: [list: 丸めた点]
# }
def clamp_point(point: list) -> list:
    return [min(FIELD.right - 12, max(FIELD.left + 12, point[0])), min(FIELD.bottom - 12, max(FIELD.top + 12, point[1]))]


# {
#   責務: [ball_point: 型に応じてボールの基準点を決めます]
#   処理: [1: randomは場内一様; 2: goalは両ゴールの前; 3: boxは攻撃側から見た自陣ゴール前（守備側GKのエリア）; 4: deepは攻撃側の相手陣深く]
#   引数: [rng: 乱数; profile: 型; side: 攻撃側]
#   戻り値: [list: 基準点]
# }
def ball_point(rng: random.Random, profile: dict, side: str) -> list:
    toward = 1.0 if side == "HOME" else -1.0
    goal_x = FIELD.right if side == "HOME" else FIELD.left
    own_x = FIELD.left if side == "HOME" else FIELD.right
    points = {"random": [rng.uniform(FIELD.left + 40, FIELD.right - 40), rng.uniform(FIELD.top + 40, FIELD.bottom - 40)],
              "goal": [rng.choice((FIELD.left, FIELD.right)) + rng.choice((1.0, -1.0)) * rng.uniform(30.0, 320.0), FIELD.centery + rng.uniform(-200.0, 200.0)],
              "box": [own_x + toward * rng.uniform(40.0, 360.0), FIELD.centery + rng.uniform(-300.0, 300.0)],
              "deep": [goal_x - toward * rng.uniform(60.0, 760.0), FIELD.centery + rng.uniform(-330.0, 330.0)]}
    return clamp_point(points[profile["ball"]])


# {
#   責務: [player_spec: 一人の設定（位置以外の疲労・行動・スキル・能力・状態・徘徊・警戒度・判断キャッシュ・連携）を乱数で作ります]
#   処理: [1: 能力と状態の属性を振る; 2: スキルとクールダウンを振る; 3: 徘徊・警戒度・判断キャッシュ・連携・弾き飛ばしの付加情報を振る]
#   引数: [rng: 乱数; profile: 型; name: 識別名; names: 全選手名; position: 位置]
#   戻り値: [dict: 設定]
# }
def player_spec(rng: random.Random, profile: dict, name: str, names: list, position: list) -> dict:
    held = list(dict.fromkeys([skill for skill in SKILLS if rng.random() < profile["held"] * 0.5] + list(profile["force_skills"])))
    timers = {key: rng.choice((0.0, rng.uniform(0.02, 1.5))) * (rng.random() < profile["timer"]) for key in TIMER_KEYS}
    lifted = rng.random() < profile["airborne"]
    attrs = {"skill": rng.uniform(0.88, 1.12), "confidence": rng.random(), "sent_off": rng.random() < 0.04, **{key: base.level(rng) for key in STAT_KEYS},
             "aggressiveness": rng.random(), "tactical_loyalty": rng.random(), "zone_awareness": rng.random(), "position_awareness": rng.random(),
             "personal_tactic": rng.choice(base.TACTICS[:5]), "personal_tactic_timer": rng.choice((-0.2, 0.1, 2.0, 6.0)), "roam_timer": rng.choice((-0.1, 0.02, 0.6, 2.0)),
             "ai_rethink_timer": rng.choice((0.0, 0.0, 0.03, 0.2)), "venue_role": rng.choice(profile["venue"]), **timers,
             "z": rng.uniform(0.6, 40.0) * lifted, "vertical_speed": rng.uniform(-120.0, 160.0) * lifted, "jump_ascending": lifted and rng.random() < 0.5,
             "jump_peak_height": rng.uniform(5.0, 45.0), "jump_ascent_gravity": rng.uniform(200.0, 900.0), "jump_cooldown": rng.choice((0.0, 0.3)),
             "fall_after_landing": lifted and rng.random() < 0.5, "roulette_success": rng.random(), "keeper_read_shot_serial": rng.choice((-1, 0, 3)),
             "keeper_read_y": FIELD.centery + rng.uniform(-120.0, 120.0), **profile["force_attrs"]}
    foes = [other for other in names if other[:4] != name[:4]]
    mates = [other for other in names if other[:4] == name[:4] and other != name]
    ai = [[rng.choice(("attack", "defend", "press")), rng.choice(names), rng.choice((True, False, 2))], rng.choice(ACTIONS),
          clamp_point([position[0] + rng.uniform(-200, 200), position[1] + rng.uniform(-200, 200)]), rng.choice(LOCOMOTIONS)]
    extra = {"roam": [rng.uniform(-60, 60), rng.uniform(-80, 80)], "roam_target": [rng.uniform(-60, 60), rng.uniform(-80, 80)],
             "alertness": {foe: rng.random() for foe in foes if rng.random() < 0.6},
             "ai": ai if rng.random() < profile["ai"] else None,
             "combination": [rng.uniform(0.1, 1.2), rng.choice(mates), clamp_point([position[0] + rng.uniform(-200, 200), position[1] + rng.uniform(-200, 200)]),
                             rng.random()] if rng.random() < profile["combo"] else None,
             "knockback": [rng.uniform(-200, 200), rng.uniform(-200, 200)], "roulette": rng.choice(((1.0, 0.0), (0.85, 0.53), (-0.85, -0.53)))}
    return {"pos": position, "vel": [rng.uniform(-160, 160), rng.uniform(-160, 160)], "ratio": rng.choice(profile["stamina"]), "held": held,
            "cooldowns": {skill: rng.choice((0.0, 0.0, 0.0, 2.5)) for skill in held}, "consider": {skill: rng.choice((0.0, 0.0, 0.0, 0.0, 0.3)) for skill in held},
            "attrs": attrs, "action": rng.choice(ACTIONS), "target": clamp_point([position[0] + rng.uniform(-220, 220), position[1] + rng.uniform(-220, 220)]),
            "extra": extra}


# {
#   責務: [place_players: 全選手を、ボールの周りの密集・GKの自陣・相手の進行度の範囲を含めて配置します]
#   処理: [1: ボールから160以上離して全員を置く; 2: 数人を密集の距離へ寄せる; 3: GKを自陣ゴール前へ; 4: 指定があれば攻撃側から見た相手の進行度の範囲へ相手を移す]
#   引数: [rng: 乱数; profile: 型; names: 全選手名; center: ボールの基準点; side: 攻撃側]
#   戻り値: [dict: 識別名から位置]
# }
def place_players(rng: random.Random, profile: dict, names: list, center: list, side: str) -> dict:
    places = {name: spec["pos"] for name, spec in base.make_layout(rng, names, center).items()}
    for name in rng.sample(names, rng.randint(2, 7)):
        # 同じ距離の並びは文字列から読んだ座標の1ulpの差で順位が入れ替わるため、距離へ小さなずれを足して同値を避けます。
        places[name] = clamp_point(base.around(center, rng.choice(profile["crowd"]) + rng.uniform(0.0, 9.0), rng.uniform(0.0, 6.28)))
    for keeper_side, own_x, inward in (("HOME", FIELD.left, 1.0), ("AWAY", FIELD.right, -1.0)):
        places[keeper_side + ":10"] = clamp_point([own_x + inward * rng.uniform(*profile["keeper_depth"]), FIELD.centery + rng.uniform(-260.0, 260.0)])
    low, high = profile["foes"] or (0.0, 1.0)
    toward = 1.0 if side == "HOME" else -1.0
    start = FIELD.left if side == "HOME" else FIELD.right
    for name in [other for other in names if other[:4] != side[:4]] * (profile["foes"] is not None):
        places[name] = clamp_point([start + toward * rng.uniform(low, high) * FIELD.width, places[name][1]])
    return places


# {
#   責務: [make_case: 一つの条件（配置・能力・スキル・状態・ボール・試合）を乱数で作ります]
#   処理: [1: 攻撃側・保持者・ボールの基準点を決める; 2: 全選手を配置して設定を作る; 3: ボール・試合状態・交代・停滞の連鎖・直接呼ぶ判断の対象を決める]
#   引数: [rng: 乱数; profile: 型; index: 通し番号]
#   戻り値: [dict: ケース定義]
# }
def make_case(rng: random.Random, profile: dict, index: int) -> dict:
    side = ("HOME", "AWAY")[index % 2]
    other = ("AWAY", "HOME")[index % 2]
    names = [name_side + ":" + str(number) for name_side in ("HOME", "AWAY") for number in range(11)]
    owner = {"mate": side + ":" + str(rng.randint(0, 9)), "keeper": side + ":10", "none": None}[profile["holder"]]
    center = ball_point(rng, profile, side)
    places = place_players(rng, profile, names, center, side)
    places.update({owner: center} if owner else {})
    specs = {name: player_spec(rng, profile, name, names, places[name]) for name in names}
    for name in [owner] * bool(owner):
        specs[name]["attrs"].update({"sent_off": False, "knockback_timer": 0.0, "slide_timer": 0.0, "fallen_timer": 0.0, "z": 0.0, "vertical_speed": 0.0})
    mates = [name for name in names if name.startswith(side) and name != owner]
    foes = [name for name in names if name.startswith(other)]
    actor = rng.choice(foes if profile["kind"] in ("defensive", "intercept_target") else mates[:10])
    specs[actor]["attrs"]["sent_off"] = False
    speed = rng.uniform(*profile["speed"])
    angle = rng.uniform(0.0, 6.28)
    heading = [base.around([0.0, 0.0], speed, angle)[0], base.around([0.0, 0.0], speed, angle)[1]]
    goal_side = -1.0 if center[0] < FIELD.centerx else 1.0
    velocity = [goal_side * abs(heading[0]) + goal_side * 40.0, heading[1] * 0.3] if profile["toward"] else heading
    intended = rng.choice(names) if rng.random() < profile["intended"] else None
    seed = profile["seeds"][index % CASES_PER_PROFILE] if profile.get("seeds") else 30000 + index
    return {"kind": profile["kind"], "seed": seed, "side": side, "owner": owner, "holder": owner or names[0], "actor": actor, "defenders": [],
            "dt": rng.choice(profile["dts"]), "steps": rng.choice(profile["steps"]), "home_tactic": rng.choice(TACTICS), "away_tactic": rng.choice(TACTICS),
            "specs": specs, "ball_z": rng.choice((0.0, 0.0, 8.0)),
            "ball": {"pos": center, "vel": velocity, "intended": intended, "destination": clamp_point([center[0] + velocity[0] * rng.uniform(-0.5, 1.2),
                                                                                                         center[1] + velocity[1] * rng.uniform(-0.5, 1.2)]),
                     "flight": rng.choice(profile.get("flights", FLIGHTS)), "recovery": [rng.choice(("HOME", "AWAY")), rng.uniform(0.05, 0.6)] if rng.random() < profile["recovery"] else None,
                     "shot_serial": rng.choice((0, 3, 4)), "deception": rng.random(), "outcome": rng.choice(("", "ON_TARGET", "KEEPER_FRIENDLY"))},
            "match": {"game_time": rng.uniform(MATCH_SECONDS * 0.8, MATCH_SECONDS - 1.0) if profile["late"] else rng.uniform(0.0, MATCH_SECONDS - 1.0),
                      "multiplier": rng.choice((1.0, 1.0, 0.5, 3.0)), "stagnation": rng.choice(profile["stag"]), "anchor": clamp_point(base.around(center, rng.uniform(0, 160), angle)),
                      "anchor_owner": rng.choice((owner, None, names[3])), "dynamic_timer": rng.choice((-0.1, 0.0, 0.03, 0.3)),
                      "elapsed": rng.uniform(*profile["sim"]), "score": [rng.randint(0, 3), rng.randint(0, 3)],
                      "catenaccio": [rng.choice(profile["catenaccio"]) for _ in range(4)], "counter": [rng.choice(profile["counter"]) for _ in range(2)]},
            "pending": profile["pending"], "mate": mates[0], "sub": [[side if rng.random() < 0.5 else other, rng.randint(0, 9), rng.randint(0, 2)] for _ in range(profile["sub"])],
            "chain": [[rng.choice((owner, owner, None, names[rng.randint(0, 21)])), rng.uniform(-70, 70), rng.uniform(-70, 70)] for _ in range(rng.choice(profile["steps"]))],
            "shape": clamp_point([places[actor][0] + rng.uniform(-260, 260), places[actor][1] + rng.uniform(-260, 260)]),
            "presser": [rng.random() < 0.5, rng.random() < 0.6], "rank": rng.random() < 0.5, "cache": rng.random() < 0.5}


# {
#   責務: [make_cases: 全条件の型を同数ずつ作ります]
#   処理: [1: 型ごとに指定数のケースを作る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    rng = random.Random(1301)
    return [make_case(rng, profile, number * CASES_PER_PROFILE + step) for number, profile in enumerate(PROFILES) for step in range(CASES_PER_PROFILE)]


# {
#   責務: [apply_case: タックルの設定に加えて、選手の付加情報・ボール・試合状態・予約キック・交代を整えます]
#   処理: [1: 基本の設定; 2: 選手の目標・徘徊・警戒度・判断キャッシュ・連携・弾き飛ばし・ルーレットの向き; 3: ボールと試合状態; 4: 予約キックと交代]
#   引数: [match: 検証試合; players: 識別名から選手; case: ケース]
#   戻り値: [tuple: (予約キックを作れたか, 交代の結果の一覧)]
# }
def apply_case(match, players: dict, case: dict) -> tuple:
    base.apply_specs(match, players, case)
    for name, player in players.items():
        spec = case["specs"][name]
        extra = spec["extra"]
        player.target.update(spec["target"])
        player.roam.update(extra["roam"])
        player.roam_target.update(extra["roam_target"])
        player.alertness = {players[foe]: value for foe, value in extra["alertness"].items()}
        ai = extra["ai"] or [None, "HOLD_POSITION", [0.0, 0.0], "WALK"]
        player.ai_decision_context = ai[0] and (ai[0][0], players[ai[0][1]], ai[0][2])
        player.ai_cached_action, player.ai_cached_locomotion = PlayerCommand[ai[1]], PlayerCommand[ai[3]]
        player.ai_cached_target.update(ai[2])
        combination = extra["combination"] or [0.0, None, spec["pos"], 0.0]
        player.combination_timer, player.combination_partner, player.combination_quality = combination[0], players.get(combination[1]), combination[3]
        player.combination_target.update(combination[2])
        player.knockback_velocity.update(extra["knockback"])
        player.roulette_direction.update(extra["roulette"])
        # 実際の試合では発動時に減算対象へ入るため、0でない待ちを減算対象として登録します。
        player._active_skill_cooldowns = {skill for skill, value in player.skill_cooldowns.items() if value > 0.0}
        player._active_skill_consider_cooldowns = {skill for skill, value in player.skill_consider_cooldowns.items() if value > 0.0}
    ball, state = case["ball"], case["match"]
    match.ball.owner = players.get(case["owner"])
    match.ball.pos.update(ball["pos"])
    match.ball.vel.update(ball["vel"])
    match.ball.intended = players.get(ball["intended"])
    match.ball.intended_destination.update(ball["destination"])
    match.ball.flight_type, match.ball.shot_serial, match.ball.shot_deception, match.ball.shot_outcome = ball["flight"], ball["shot_serial"], ball["deception"], ball["outcome"]
    recovery = ball["recovery"] or [None, 0.0]
    match.ball.recovery_team, match.ball.recovery_timer = {"HOME": match.home, "AWAY": match.away}.get(recovery[0]), recovery[1]
    match.game_time, match.ai_rethink_multiplier, match.possession_stagnation = state["game_time"], state["multiplier"], state["stagnation"]
    match.possession_anchor.update(state["anchor"])
    match.possession_anchor_owner, match.dynamic_state_timer, match.simulation_elapsed = players.get(state["anchor_owner"]), state["dynamic_timer"], state["elapsed"]
    match.home.score, match.away.score = state["score"]
    catenaccio, counter = state["catenaccio"], state["counter"]
    match.catenaccio_timer.update({match.home: catenaccio[0], match.away: catenaccio[1]})
    match.catenaccio_cooldown.update({match.home: catenaccio[2], match.away: catenaccio[3]})
    match.counterattack_timer.update({match.home: counter[0], match.away: counter[1]})
    begun = bool(case["pending"]) and match.begin_kick(players[case["holder"]], PlayerCommand.PASS, players[case["mate"]], None, 0.0, None)
    teams = {"HOME": match.home, "AWAY": match.away}
    executed = [match.execute_substitution(teams[team], teams[team].players[seat], teams[team].bench[bench])
                for team, seat, bench in case["sub"]]
    return bool(begun), executed


# {
#   責務: [vec: 二次元の値を一覧にします]
#   処理: [1: xとyを並べる]
#   引数: [value: Vec2]
#   戻り値: [list: [x, y]]
# }
def vec(value) -> list:
    return [value.x, value.y]


# {
#   責務: [player_view: 一人の選手の、移動系が変える値を写します]
#   処理: [1: 位置・速度・目標・スタミナ・行動・移動・徘徊・気分・警戒度・判断キャッシュ・タイマー・縦運動・ルーレット・GKの読み・連携・クールダウン（0以外）を並べる]
#   引数: [player: 選手; ids: 選手参照から識別名]
#   戻り値: [dict: 比較用の値]
# }
def player_view(player, ids: dict) -> dict:
    context = player.ai_decision_context
    return {"pos": vec(player.pos), "vel": vec(player.motion_velocity), "target": vec(player.target), "stamina": player.stamina, "confidence": player.confidence,
            "action": [player.action_command.name, player.action_timer, player.command_target.x, player.command_target.y],
            "technique": [player.technique_command.name, player.technique_timer], "skill": [player.skill_command.name, player.skill_timer],
            "movement": player.movement_command.name, "roam": [*vec(player.roam), *vec(player.roam_target), player.roam_timer],
            "mood": [player.aggressiveness, player.tactical_loyalty, player.zone_awareness, player.position_awareness, player.personal_tactic, player.personal_tactic_timer],
            "alertness": {ids.get(id(key)): value for key, value in player.alertness.items()},
            "ai": [player.ai_rethink_timer, context and [context[0], ids.get(id(context[1])), context[2]], player.ai_cached_action.name,
                   *vec(player.ai_cached_target), player.ai_cached_locomotion.name],
            "timers": [getattr(player, key) for key in BODY_TIMERS],
            "vertical": [player.z, player.vertical_speed, player.jump_cooldown, player.jump_ascending, player.fall_after_landing, player.heading_motion],
            "knockback": vec(player.knockback_velocity), "roulette": [*vec(player.roulette_direction), player.roulette_success],
            "keeper": [player.keeper_read_y, player.keeper_read_shot_serial, player.keeper_wrong_read],
            "combination": [player.combination_timer, ids.get(id(player.combination_partner)), player.combination_quality],
            "cooldowns": {key: value for key, value in player.skill_cooldowns.items() if value},
            "consider": {key: value for key, value in player.skill_consider_cooldowns.items() if value}}


# {
#   責務: [caches_view: 陣形・サポート・プレス順の共有キャッシュと期限を写します]
#   処理: [1: 属性が無ければnull; 2: 選手と側を識別名にして並べる]
#   引数: [match: 試合; ids: 選手参照から識別名]
#   戻り値: [dict: 比較用の値]
# }
def caches_view(match, ids: dict) -> dict:
    side = {id(match.home): "HOME", id(match.away): "AWAY"}
    shape = getattr(match, "_shape_position_cache", None)
    support = getattr(match, "_support_context_cache", None)
    pressure = getattr(match, "_pressure_context_cache", None)
    return {"shape": None if shape is None else {f"{ids[id(key[0])]}|{int(key[1])}": vec(value) for key, value in shape.items()},
            "support": None if support is None else {f"{side[id(key[0])]}|{ids[id(key[1])]}": [{ids[id(player)]: rank for player, rank in value[0].items()}, value[1]]
                                                     for key, value in support.items()},
            "pressure": None if pressure is None else {side[id(team)]: [[ids[id(player)] for player in value[0]], {ids[id(player)]: rank for player, rank in value[1].items()}]
                                                       for team, value in pressure.items()},
            "shared": [getattr(match, "_shared_movement_context_expiry", -1.0), ids.get(id(getattr(match, "_shared_movement_context_owner", None)))]}


# {
#   責務: [snapshot: 実行後の全選手・試合状態・キャッシュ・集計・通知・乱数位置を写します]
#   処理: [1: 全選手; 2: 停滞・基準・動的状態の残り秒・カテナチオ; 3: キャッシュ・スキル集計・通知・乱数の次の値]
#   引数: [match: 試合; players: 識別名から選手; ids: 選手参照から識別名; rng: 乱数]
#   戻り値: [dict: 比較用の値]
# }
def snapshot(match, players: dict, ids: dict, rng) -> dict:
    return {"players": {name: player_view(player, ids) for name, player in players.items()},
            "match": [match.possession_stagnation, *vec(match.possession_anchor), ids.get(id(match.possession_anchor_owner)), match.dynamic_state_timer,
                      match.catenaccio_timer[match.home], match.catenaccio_timer[match.away], match.catenaccio_cooldown[match.home], match.catenaccio_cooldown[match.away]],
            "caches": caches_view(match, ids),
            "skills": {"attempt": dict(match.skill_attempt_counts), "failure": dict(match.skill_failure_counts), "activation": dict(match.skill_activation_counts)},
            "events": [event.text for event in match._event_history], "rng_next": rng.random()}


# {
#   責務: [decision_view: 判断の戻り値（行動・目標・移動）を一覧にします]
#   処理: [1: 名前と座標を並べる]
#   引数: [result: (行動, 目標, 移動)]
#   戻り値: [list: [行動, x, y, 移動]]
# }
def decision_view(result) -> list:
    return [result[0].name, result[1].x, result[1].y, result[2].name]


# {
#   責務: [act_steps: 指定の刻み数だけ、演算経過を進めて種別の処理を呼びます]
#   処理: [1: 移動・動的状態・縦運動・一連の段階（停滞→動的状態→縦運動→移動）を種別で選ぶ; 2: 刻みごとに演算経過へdtを足して呼ぶ]
#   引数: [match: 試合; players: 識別名から選手; case: ケース]
#   戻り値: [None: 結果は状態に残る]
# }
def act_steps(match, players: dict, case: dict):
    dt = case["dt"]
    chains = {"movement": (match.update_player_movement,), "dynamic": (match.update_dynamic_player_states,), "vertical": (match.update_vertical_motion,),
              "sequence": (match.update_possession_stagnation, match.update_dynamic_player_states, match.update_vertical_motion, match.update_player_movement)}
    for _ in range(case["steps"]):
        match.simulation_elapsed += dt
        for call in chains[case["kind"]]:
            call(dt)


# {
#   責務: [act_stagnation: 保持者と位置を刻みごとに変えながら保持の停滞を数えます]
#   処理: [1: 連鎖の各項目で保持者を設定し、その選手を動かしてから停滞を更新し、停滞と基準を記録]
#   引数: [match: 試合; players: 識別名から選手; case: ケース]
#   戻り値: [list: 刻みごとの[停滞, 基準x, 基準y]]
# }
def act_stagnation(match, players: dict, case: dict):
    trace = []
    for holder, dx, dy in case["chain"]:
        owner = players.get(holder)
        match.ball.owner = owner
        for player in [owner] * bool(owner):
            player.pos.update(player.pos.x + dx, player.pos.y + dy)
        match.update_possession_stagnation(case["dt"])
        trace.append([match.possession_stagnation, *vec(match.possession_anchor)])
    return trace


# {
#   責務: [act_attacking_run: 味方保持の選手の攻撃のランを直接選びます]
#   処理: [1: choose_attacking_runを呼んで戻り値を写す]
#   引数: [match: 試合; players: 識別名から選手; case: ケース]
#   戻り値: [list: [行動, x, y, 移動]]
# }
def act_attacking_run(match, players: dict, case: dict):
    return decision_view(match.choose_attacking_run(players[case["actor"]], type(match.ball.pos)(case["shape"]), players[case["holder"]]))


# {
#   責務: [act_defensive: 相手保持の選手の守備行動を直接選びます]
#   処理: [1: 距離順位表を使うかを決めて（識別名で作る）choose_defensive_actionを呼ぶ]
#   引数: [match: 試合; players: 識別名から選手; case: ケース]
#   戻り値: [dict: rank（識別名から順位、または無し）とresult（[行動, x, y, 移動]）]
#   補足: [順位表は遠い順の逆順で作り、表を使う分岐と都度並べる分岐で結果が変わるようにします。Godotは同じ表を入力として使います]
# }
def act_defensive(match, players: dict, case: dict):
    actor = players[case["actor"]]
    ids = {id(p): name for name, p in players.items()}
    ranked = sorted([p for p in actor.team.players if not p.is_keeper and not p.sent_off], key=lambda p: p.pos.distance_squared_to(players[case["holder"]].pos))
    rank = {player: index for index, player in enumerate(ranked[::-1])} if case["rank"] else None
    is_presser, allowed = case["presser"]
    result = decision_view(match.choose_defensive_action(actor, type(match.ball.pos)(case["shape"]), players[case["holder"]], is_presser, allowed, rank))
    return {"rank": None if rank is None else {ids[id(player)]: index for player, index in rank.items()}, "result": result}


# {
#   責務: [act_intercept_target: 守備側の選手のパスカットの狙いを直接求めます]
#   処理: [1: defensive_intercept_targetを呼ぶ]
#   引数: [match: 試合; players: 識別名から選手; case: ケース]
#   戻り値: [list: 狙う地点]
# }
def act_intercept_target(match, players: dict, case: dict):
    return vec(match.defensive_intercept_target(players[case["actor"]], players[case["holder"]]))


# {
#   責務: [act_support_context: サポート順位と混雑を、キャッシュの有無を切り替えて二回求めます]
#   処理: [1: キャッシュを空の辞書かNoneにする; 2: 二回呼んで結果を並べる]
#   引数: [match: 試合; players: 識別名から選手; case: ケース]
#   戻り値: [list: 二回分の[順位, 混雑]]
# }
def act_support_context(match, players: dict, case: dict):
    match._support_context_cache = {} if case["cache"] else None
    actor, owner = players[case["actor"]], players[case["holder"]]
    return [list(match.attacking_support_context(actor, owner)), list(match.attacking_support_context(players[case["mate"]], owner))]


ACTIONS_BY_KIND = {"movement": act_steps, "dynamic": act_steps, "vertical": act_steps, "sequence": act_steps, "stagnation": act_stagnation,
                   "attacking_run": act_attacking_run, "defensive": act_defensive, "intercept_target": act_intercept_target, "support_context": act_support_context}


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、実行後の観測を返します]
#   処理: [1: 配置・乱数・通知記録を設定; 2: 予約キックと交代を反映; 3: 種別の処理を実行; 4: 観測を取る]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    match.rng = random.Random(case["seed"])
    match._event_history = []
    begun, executed = apply_case(match, players, case)
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    ids = {id(p): name for name, p in players.items()}
    outcome = ACTIONS_BY_KIND[case["kind"]](match, players, case)
    return {**case, "begun": begun, "executed": executed, "outcome": outcome, "expected": snapshot(match, players, ids, match.rng)}


# {
#   責務: [write_movement_fixture: 全ケースを実行し、fixtureの"movement"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力を生成し、交代用の控えを3人ずつ加える; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_movement_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        set_piece.add_bench(document)
        home, away, _, _ = restore_contract_input(document["input"])
        document["movement"] = {"stat_keys": STAT_KEYS, "defaults": base.DEFAULTS, "cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False, separators=(",", ":")), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
