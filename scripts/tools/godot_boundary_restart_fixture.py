"""境界からの再開（場外→スローイン・ゴールキック・コーナーキックの開始と、再開準備中の毎刻みの更新）をPython実装で動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD, GAME_CLOCK_RATE, GOAL_HALF_HEIGHT
from scripts.match.match_engine import Match
from scripts.match.skill_system import ARC_CURVE, MAGIC_PLACE_KICK
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_set_piece_fixture import add_bench, make_cases as make_base_cases
from scripts.tools.godot_set_piece_fixture import set_pending, setup
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/boundary_restart"
DT = 0.05
MAX_TICKS = 120
EXITS = ("top", "bottom", "left", "right")
TOUCH_SIDES = ("HOME", "AWAY", None)
HELD = ([], [MAGIC_PLACE_KICK], [ARC_CURVE], [MAGIC_PLACE_KICK, ARC_CURVE])
LEVELS = (0.0, 0.3, 0.69, 0.7, 1.0)
STAT_KEYS = ("throw_in", "pass_power", "intelligence", "goal_kick", "corner_kick", "shot_accuracy", "shooting_technique")
NO_PENDING = {"HOME": {"tactic": None, "substitution": None}, "AWAY": {"tactic": None, "substitution": None}}
CASE_COUNT = 24


# {
#   責務: [make_cases: 境界からの再開の条件を、既存のセットプレー条件を土台に振ります]
#   処理: [1: 既存ケースの選手配置・能力・疲労・交代待ちを土台にし、退場は外す; 2: 出る辺（上・下・左・右）と最後に触れた側（HOME・AWAY・無し）を順に回す; 3: 辺ごとにラインの3内側の位置と、外へ向かう速さ120前後の速度を決める（左右はゴールの外の上下どちらか）; 4: 投げ・キック・知性の能力と所持スキル・交代待ちの有無を振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    cases = []
    for index, base in enumerate(make_base_cases()[:CASE_COUNT]):
        extra = random.Random(9600 + index)
        names = list(base["players"])
        exit_side = EXITS[index % len(EXITS)]
        touch = TOUCH_SIDES[(index // len(EXITS)) % len(TOUCH_SIDES)]
        level = lambda: extra.choice(LEVELS) if extra.random() < 0.5 else extra.uniform(0.4, 1.0)
        stats = {name: {key: level() for key in STAT_KEYS} for name in names}
        # 上下はコーナー付近も含めて投げ位置の丸めを試し、左右はゴールの外を通す。
        along = extra.uniform(FIELD.left + 4, FIELD.right - 4)
        side_y = FIELD.centery + extra.choice((-1, 1)) * extra.uniform(GOAL_HALF_HEIGHT + 14, FIELD.height / 2 - 8)
        drift = extra.uniform(-40, 40)
        ball, velocity = {
            "top": ([along, FIELD.top + 3], [drift, -120.0]),
            "bottom": ([along, FIELD.bottom - 3], [drift, 120.0]),
            "left": ([FIELD.left + 3, side_y], [-120.0, drift]),
            "right": ([FIELD.right - 3, side_y], [120.0, drift]),
        }[exit_side]
        cases.append({
            **base, "kind": "BOUNDARY", "exit": exit_side, "seed": 9700 + index, "stats": stats,
            "players": {name: {**spec, "sent_off": False} for name, spec in base["players"].items()},
            "ball": ball, "velocity": velocity, "ball_owner": None, "ball_intended": None,
            "last_touch": None if touch is None else f"{touch}:{extra.randrange(11)}",
            "held": HELD[index % len(HELD)], "pending": base["pending"] if index % 3 != 2 else NO_PENDING,
        })
    return cases


# {
#   責務: [observe: 一刻み後の時計・再開状態・ボール・予約キック・選手を比較用の値にします]
#   処理: [1: 時計と案内を集める; 2: スローインとセットプレーの担当、有効な方の位置・接近位置・経過・準備秒を集める; 3: 再開回数・目標位置・判断待ち・予約キック・コーナー局面・レフェリー・スキル集計を集める; 4: ボールと全選手を集める]
#   引数: [match: 検証試合; names: 選手から名前; side_of: チームから側の名前]
#   戻り値: [dict: 比較用の値]
# }
def observe(match, names: dict, side_of) -> dict:
    throwing = match.throw_in_team is not None
    spot = match.throw_in_spot if throwing else match.restart_spot
    detail = [[spot.x, spot.y], [match.restart_approach.x, match.restart_approach.y], match.restart_elapsed, match.stoppage_timer]
    pending = match.pending_kick
    ball = match.ball
    return {
        "clock": [match.game_time, match.simulation_elapsed, match.banner, match.banner_timer],
        "throw_in": {"team": side_of(match.throw_in_team), "thrower": names.get(id(match.thrower))},
        "restart": {"type": match.restart_type, "team": side_of(match.restart_team), "taker": names.get(id(match.restart_taker))},
        "detail": detail if throwing or match.restart_type else None,
        "counts": dict(match.restart_counts), "decision_timer": match.decision_timer,
        "targets": {names[id(p)]: [v.x, v.y] for p, v in match.set_piece_targets.items()},
        "pending": None if pending is None else [names[id(pending.player)], pending.command.name, names.get(id(pending.target_player)),
                                                 pending.set_piece_skill, [pending.target_point.x, pending.target_point.y]],
        "corner_timer": match.corner_phase_timer,
        "referee": [match.referee_pos.x, match.referee_pos.y, match.referee_timer, match.referee_active],
        "skills": [dict(match.skill_attempt_counts), dict(match.skill_failure_counts), dict(match.skill_activation_counts)],
        "ball": {
            "pos": [ball.pos.x, ball.pos.y], "z": ball.z, "vel": [ball.vel.x, ball.vel.y], "vz": ball.vertical_speed,
            "owner": names.get(id(ball.owner)), "intended": names.get(id(ball.intended)), "last_touch": names.get(id(ball.last_touch)),
            "catch_forbidden": ball.catch_forbidden, "keeper_response": ball.last_keeper_response, "shot_outcome": ball.shot_outcome,
            "curve_acceleration": ball.curve_acceleration, "curve_vector": [ball.curve_vector.x, ball.curve_vector.y],
            "knuckle": ball.knuckle_amplitude, "flight_type": ball.flight_type, "serial": ball.flight_serial, "pickup_lock": ball.pickup_lock,
        },
        "players": {
            names[id(p)]: {
                "pos": [p.pos.x, p.pos.y], "target": [p.target.x, p.target.y], "action": p.action_command.name,
                "movement": p.movement_command.name, "stamina": p.stamina, "velocity": [p.motion_velocity.x, p.motion_velocity.y],
                "command_target": [p.command_target.x, p.command_target.y], "action_timer": p.action_timer,
                "skill": p.skill_command.name, "skill_timer": p.skill_timer, "confidence": p.confidence,
            }
            for team in match.teams for p in team.players
        },
    }


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、境界の刻みと再開準備中の全刻みの観測を返します]
#   処理: [1: 既存のsetupで配置し、能力・所持スキル・乱数・交代待ちを設定; 2: 案内と演算経過を0にしボールへ外向きの速度を与える; 3: 境界の刻みはカーネルの通常刻みと同じく時計を進めてからupdate_loose_ball（場外ならその中で再開を開始）; 4: 再開準備中の間はupdate_stepを固定秒で呼び続け、刻みごとに観測; 5: イベントと乱数の次値を記録]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    setup(match, players, case)
    for name, player in players.items():
        stats = case["stats"][name]
        player.throw_in_skill, player.pass_power, player.intelligence = stats["throw_in"], stats["pass_power"], stats["intelligence"]
        player.goal_kick_skill, player.corner_kick_skill = stats["goal_kick"], stats["corner_kick"]
        player.shot_accuracy, player.shooting_technique = stats["shot_accuracy"], stats["shooting_technique"]
        player.skills = frozenset(case["held"])
        player.skill_cooldowns = {skill: 0.0 for skill in case["held"]}
        player.skill_consider_cooldowns = {skill: 0.0 for skill in case["held"]}
        player._active_skill_cooldowns.clear()
        player._active_skill_consider_cooldowns.clear()
    match.skill_attempt_counts, match.skill_failure_counts, match.skill_activation_counts = {}, {}, {}
    match.rng = random.Random(case["seed"])
    match.home.rng = match.away.rng = match.rng
    match._event_history = []
    set_pending(match, players, case)
    match.banner_timer = 0.0
    match.simulation_elapsed = 0.0
    match.ball.vel.update(case["velocity"][0], case["velocity"][1])
    match.ball.z = 0.0
    match.ball.vertical_speed = 0.0
    # 境界の刻み: Godotの核の通常刻み（時計→選手・判断・ボール→境界の変換）に合わせ、選手と判断の段階は動かさない。
    match.simulation_elapsed += DT
    match.game_time += DT * GAME_CLOCK_RATE
    match.update_loose_ball(DT)
    # 再開の開始で交代が入るため、名前の表は開始後の名簿から作る。
    names = {id(p): side + ":" + str(i) for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    side_of = lambda team: None if team is None else ("HOME" if team is match.home else "AWAY")
    steps = [observe(match, names, side_of)]
    while (match.throw_in_team is not None or match.restart_type) and len(steps) < MAX_TICKS:
        match.update_step(DT)
        steps.append(observe(match, names, side_of))
    observed = {"steps": steps, "events": [event.text for event in match._event_history], "rng_next": match.rng.random()}
    return {**case, "expected": observed}


# {
#   責務: [write_boundary_restart_fixture: 全ケースを実行し、fixtureの"boundary_restart"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力へ控えを加える; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_boundary_restart_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        add_bench(document)
        home, away, _, _ = restore_contract_input(document["input"])
        document["boundary_restart"] = {"cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
