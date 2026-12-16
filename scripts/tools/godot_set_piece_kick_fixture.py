"""セットプレーのキック実行（update_set_piece）をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match.match_engine import Match
from scripts.match.skill_system import ARC_CURVE, MAGIC_PLACE_KICK
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_set_piece_fixture import make_cases as make_base_cases
from scripts.tools.godot_set_piece_fixture import setup, vec
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/set_piece_kick"
VARIANTS = ("PENALTY_KICK", "FREE_KICK", "FREE_KICK", "GOAL_KICK", "CORNER_KICK", "CORNER_KICK")
HELD = ([], [MAGIC_PLACE_KICK], [ARC_CURVE], [MAGIC_PLACE_KICK, ARC_CURVE], [MAGIC_PLACE_KICK, ARC_CURVE])
OFFSETS = (0.0, 4.0, 9.0, 18.0)
DT_SETS = ([0.05, 0.4, 1.2, 1.5, 4.5, 1.0], [1.0, 1.0, 4.5, 1.0], [0.2, 0.2, 0.2, 2.0, 5.0, 1.0, 1.0])
CASE_COUNT = 168


# {
#   責務: [spot_of: 再開の種類と攻撃方向から再開位置を返します]
#   処理: [1: 種類ごとの位置を表から選ぶ（直接狙えるFREE_KICKは相手ゴール寄り、それ以外は中盤）]
#   引数: [kind: 再開の種類; direction: 攻撃方向（1か-1）; near: FREE_KICKをゴール寄りにするか; extra: 追加の乱数]
#   戻り値: [list: x・yの座標]
# }
def spot_of(kind: str, direction: int, near: bool, extra: random.Random) -> list:
    goal_x = FIELD.right if direction == 1 else FIELD.left
    own_x = FIELD.left if direction == 1 else FIELD.right
    free_x = goal_x - direction * (extra.uniform(120, 330) if near else extra.uniform(500, 900))
    return {
        "PENALTY_KICK": [goal_x - direction * 240, FIELD.centery],
        "FREE_KICK": [free_x, extra.uniform(FIELD.top + 40, FIELD.bottom - 40)],
        "GOAL_KICK": [own_x + direction * 52, FIELD.centery],
        "CORNER_KICK": [goal_x, extra.choice([FIELD.top, FIELD.bottom])],
    }[kind]


# {
#   責務: [make_cases: キック実行の条件を既存のセットプレー条件を土台に振ります]
#   処理: [1: 既存ケースの選手配置・能力・疲労を土台にする; 2: 種類（直接・間接のFREE_KICK含む）・攻撃側・再開位置・所持スキルを振る; 3: キック系の能力と知性を振る; 4: キッカーの接近位置からのずれ・レフェリー動作・味方が居ない状況・刻み幅を振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    cases = []
    for index, base in enumerate(make_base_cases()[:CASE_COUNT]):
        extra = random.Random(7000 + index)
        kind = VARIANTS[index % len(VARIANTS)]
        attacking = "HOME" if (index // len(VARIANTS)) % 2 == 0 else "AWAY"
        direction = 1 if attacking == "HOME" else -1
        # 所持スキルを試す条件が揃うよう、多くのケースは能力を高めに振る。
        high = extra.random() < 0.75
        level = lambda: extra.uniform(0.8, 1.0) if high else extra.choice([0.0, 0.3, 0.6, 0.9, 1.0]) if extra.random() < 0.5 else extra.random()
        kick_stats = {name: {"goal_kick": level(), "corner_kick": level(), "shot_accuracy": level(), "shooting_technique": level(), "intelligence": level()} for name in base["players"]}
        # 中盤のFREE_KICKはゴールから遠く、ゴール寄りのものは直接狙える範囲に入る。
        spot = spot_of(kind, direction, (index // len(VARIANTS)) % 3 != 2, extra)
        cases.append({
            **base, "kind": kind, "attacking": attacking, "spot": spot, "executes": [], "apply_pending": False,
            "seed": 9300 + index, "kick_stats": kick_stats, "held": HELD[extra.randrange(len(HELD))],
            "offset": extra.choice(OFFSETS), "isolated": index % 17 == 3,
            "referee": [extra.uniform(FIELD.left, FIELD.right), extra.uniform(FIELD.top, FIELD.bottom), extra.choice([0.34, 0.72])] if index % 11 == 5 else None,
            "dts": extra.choice(DT_SETS),
        })
    return cases


# {
#   責務: [observe: キック実行後の試合状態を比較用の値にします]
#   処理: [1: 再開状態・ボール・予約キック・判断待ち・コーナー局面・レフェリー・スキル集計を集める; 2: 全選手の位置・行動・スキル・疲労・自信を集める]
#   引数: [match: 検証試合; names: 選手から名前; side_of: チームから側の名前]
#   戻り値: [dict: 比較用の値]
# }
def observe(match, names: dict, side_of) -> dict:
    pending = match.pending_kick
    point = None if match.pending_kick is None else [pending.target_point.x, pending.target_point.y]
    return {
        "restart": {"type": match.restart_type, "team": side_of(match.restart_team), "taker": names.get(id(match.restart_taker)),
                    "elapsed": match.restart_elapsed, "stoppage_timer": match.stoppage_timer, "targets": len(match.set_piece_targets)},
        "ball": {"pos": [match.ball.pos.x, match.ball.pos.y], "z": match.ball.z, "vel": [match.ball.vel.x, match.ball.vel.y], "owner": names.get(id(match.ball.owner))},
        "pending": None if pending is None else [names[id(pending.player)], pending.command.name, names.get(id(pending.target_player)), pending.set_piece_skill, point],
        "decision_timer": match.decision_timer, "corner_timer": match.corner_phase_timer,
        "referee": [match.referee_pos.x, match.referee_pos.y, match.referee_timer, match.referee_active],
        "skills": [dict(match.skill_attempt_counts), dict(match.skill_failure_counts), dict(match.skill_activation_counts)],
        "players": {
            names[id(p)]: {
                "pos": [p.pos.x, p.pos.y], "action": p.action_command.name, "action_timer": p.action_timer, "command_target": [p.command_target.x, p.command_target.y],
                "skill": p.skill_command.name, "skill_timer": p.skill_timer, "stamina": p.stamina, "confidence": p.confidence,
            }
            for team in match.teams for p in team.players
        },
    }


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、刻みごとのキック実行の観測を返します]
#   処理: [1: 既存のsetupで配置し、キック能力・知性・所持スキルを上書き; 2: start_set_pieceで開始しキッカーを接近位置のそばへ置く; 3: 味方不在・レフェリー動作を設定; 4: 刻みごとにupdate_set_pieceを呼び観測; 5: イベントと乱数の次値を記録]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    setup(match, players, case)
    for name, player in players.items():
        stats = case["kick_stats"][name]
        player.goal_kick_skill, player.corner_kick_skill = stats["goal_kick"], stats["corner_kick"]
        player.shot_accuracy, player.shooting_technique, player.intelligence = stats["shot_accuracy"], stats["shooting_technique"], stats["intelligence"]
        player.skills = frozenset(case["held"])
        player.skill_cooldowns = {skill: 0.0 for skill in case["held"]}
        player.skill_consider_cooldowns = {skill: 0.0 for skill in case["held"]}
        player._active_skill_cooldowns.clear()
        player._active_skill_consider_cooldowns.clear()
    match.skill_attempt_counts, match.skill_failure_counts, match.skill_activation_counts = {}, {}, {}
    match.rng = random.Random(case["seed"])
    match.home.rng = match.away.rng = match.rng
    match._event_history = []
    attacking = match.home if case["attacking"] == "HOME" else match.away
    match.start_set_piece(case["kind"], attacking, vec(case["spot"]))
    taker = match.restart_taker
    taker.pos.update(match.restart_approach.x + case["offset"], match.restart_approach.y)
    for player in attacking.players:
        player.sent_off = player.sent_off or (case["isolated"] and player is not taker)
    names = {id(p): side + ":" + str(i) for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    side_of = lambda team: None if team is None else ("HOME" if team is match.home else "AWAY")
    referee = case["referee"] or [0.0, 0.0, 0.0]
    match.referee_active = case["referee"] is not None
    match.referee_target.update(referee[0], referee[1])
    match.referee_timer = referee[2]
    steps = []
    for dt in case["dts"]:
        match.update_set_piece(dt)
        steps.append(observe(match, names, side_of))
    observed = {"taker": names[id(taker)], "steps": steps, "events": [event.text for event in match._event_history], "rng_next": match.rng.random()}
    return {**case, "expected": observed}


# {
#   責務: [write_set_piece_kick_fixture: 全ケースを実行し、fixtureの"set_piece_kick"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力を生成; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_set_piece_kick_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["set_piece_kick"] = {"cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
