"""反則の宣告とレフェリーの進行をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match.match_engine import Match
from scripts.match.player_commands import PlayerCommand
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_set_piece_fixture import setup
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/foul"
TACTICS = ("ULTRA_ATTACK", "ATTACK", "BALANCE", "DEFEND", "ULTRA_DEFEND", "RANDOM", "NO_INSTRUCTION")
LEVELS = (0.0, 0.2, 0.5, 0.5, 0.8, 1.0)
DANGER = (0.0, 0.3, 0.7, 0.9, 1.1, 1.3, 1.5, 2.0)
CASE_COUNT = 160
REFEREE_COUNT = 48
# ペナルティエリアの端（深さ400・幅の半分380）からの差。境界の内外を両方含める。
DEPTH_OFFSETS = (0.0, 0.0, -0.001, 0.001, -1.0, 1.0, -200.0, 600.0, None)
HEIGHT_OFFSETS = (0.0, 0.0, 380.0, -380.0, 380.001, -380.001, 379.999, -379.999, 100.0, None)


# {
#   責務: [make_cases: 反則の条件を乱数で振ります]
#   処理: [1: 反則側・被反則側・位置（エリア端の内外・左右・場内ランダム）・危険度・事前のイエロー枚数・退場者・予約キックの有無を振る; 2: 選手ごとにキック能力・安全意識・走力・位置などを振る; 3: レフェリーの刻み幅を振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    rng = random.Random(1291)
    names = [side + ":" + str(number) for side in ("HOME", "AWAY") for number in range(11)]
    cases = []
    for index in range(CASE_COUNT):
        offender_side = "HOME" if index % 2 == 0 else "AWAY"
        victim_side = "AWAY" if offender_side == "HOME" else "HOME"
        players = {}
        for name in names:
            level = (lambda: rng.choice(LEVELS) if rng.random() < 0.5 else rng.random())
            players[name] = {
                "free_kick": level(), "penalty": level(), "dash": level(), "walk": level(), "skill": rng.uniform(0.88, 1.12),
                "stamina_ratio": rng.choice([1.0, 1.0, 0.6, 0.1, 0.0]), "sent_off": rng.random() < 0.15,
                "pos": [rng.uniform(FIELD.left + 20, FIELD.right - 20), rng.uniform(FIELD.top + 20, FIELD.bottom - 20)],
                "roam": [rng.uniform(-60.0, 60.0), rng.uniform(-40.0, 40.0)],
                "loyalty": level(), "zone_awareness": level(), "position_awareness": level(),
                "heading": level(), "jump": level(), "poaching": level(), "blocking": level(), "interception": level(),
                "safe_play": level(), "yellow": rng.choice([0, 0, 1, 1, 1]),
            }
        offender = f"{offender_side}:{rng.randint(0, 10)}"
        victim = f"{victim_side}:{rng.randint(0, 10)}"
        players[victim]["sent_off"] = False
        # 守備側の向きに応じたエリア端を基準に、境界の内外を作る。
        defending_direction = 1 if offender_side == "HOME" else -1
        depth = DEPTH_OFFSETS[index % len(DEPTH_OFFSETS)] if index < 90 else rng.choice(DEPTH_OFFSETS)
        height = HEIGHT_OFFSETS[(index // 2) % len(HEIGHT_OFFSETS)] if index < 90 else rng.choice(HEIGHT_OFFSETS)
        if depth is None:
            x = rng.uniform(FIELD.left + 20, FIELD.right - 20)
        elif defending_direction == 1:
            x = FIELD.left + 400 + depth
        else:
            x = FIELD.right - 400 - depth
        y = rng.uniform(FIELD.top + 20, FIELD.bottom - 20) if height is None else FIELD.centery + height
        # 壁・キッカー距離の同値を避けるため、反則者は被反則者から少し離す。
        players[victim]["pos"] = [x, y]
        # 同じ位置の別選手を作り、キッカー選びの距離が同点になる場合も含める。
        if index % 7 == 0:
            for name in names:
                if name.startswith(victim_side) and name != victim:
                    players[name]["pos"] = [x + rng.choice([0.0, 3.0]), y]
                    break
        cases.append({
            "seed": 9300 + index, "offender": offender, "victim": victim, "dangerousness": rng.choice(DANGER),
            "home_tactic": rng.choice(TACTICS), "away_tactic": rng.choice(TACTICS), "game_time": rng.choice([0.0, 61.5, 640.25, 1800.0]),
            "players": players, "ball": [rng.uniform(FIELD.left, FIELD.right), rng.uniform(FIELD.top, FIELD.bottom)],
            "last_touch": rng.choice([None] + names), "ball_intended": rng.choice([None, rng.choice(names)]),
            "pending": index % 5 == 0, "pending_owner": f"{victim_side}:{rng.randint(0, 10)}",
            "dts": [rng.choice([0.016, 0.05, 0.2, 1.0, 4.0]) for _ in range(rng.randint(2, 5))],
        })
    return cases


# {
#   責務: [make_referee_cases: update_refereeの単独条件を作ります]
#   処理: [1: 目標までの距離を13の境界（ちょうど・わずかに内外・三平方の13）・0・遠距離から選ぶ; 2: 待ち時間・活動状態・刻み幅を振る]
#   引数: []
#   戻り値: [list: 条件]
# }
def make_referee_cases() -> list[dict]:
    rng = random.Random(1292)
    offsets = [(13.0, 0.0), (0.0, 13.0), (-13.0, 0.0), (5.0, 12.0), (-12.0, -5.0), (13.000001, 0.0), (12.999999, 0.0),
               (0.0, 0.0), (0.001, 0.0), (200.0, 0.0), (60.0, 80.0), (-300.0, 120.0), (13.5, 0.0), (9.0, 9.0), (9.19, 9.19)]
    cases = []
    for index in range(REFEREE_COUNT):
        dx, dy = offsets[index % len(offsets)]
        origin = [rng.uniform(FIELD.left, FIELD.right), rng.uniform(FIELD.top, FIELD.bottom)]
        if index % 3 == 0:
            origin = [100.0, 100.0]
        cases.append({
            "pos": origin, "target": [origin[0] + dx, origin[1] + dy], "active": index % 11 != 10,
            "timer": rng.choice([0.0, 0.1, 0.34, 0.72, 0.02]), "card": rng.choice(["", "YELLOW", "RED"]),
            "dts": [rng.choice([0.016, 0.05, 0.3, 1.0, 0.0]) for _ in range(rng.randint(1, 4))],
        })
    return cases


# {
#   責務: [vec: 座標の組をエンジンのVec2にします]
#   処理: [1: Vec2を作って返す]
#   引数: [point: 二つの数]
#   戻り値: [Vec2]
# }
def vec(point: list):
    from scripts.core.simulation_geometry import Vec2

    return Vec2(point[0], point[1])


# {
#   責務: [run_case: 一つの反則を新しい試合で宣告し、再開・ボール・レフェリー・カードの観測を返します]
#   処理: [1: 試合を設定し乱数を固定; 2: 選手の安全意識・イエロー枚数・位置を設定; 3: 予約キックを作る; 4: call_foulを実行; 5: 刻みごとにupdate_refereeを動かす; 6: 観測を集める]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    names = {id(p): name for name, p in players.items()}
    full = {**case, "alertness": {name: {} for name in players}, "rethink": {name: 0.0 for name in players},
            "ball_owner": None, "used": {"HOME": 0, "AWAY": 0}}
    setup(match, players, full)
    for name, player in players.items():
        player.safe_play = case["players"][name]["safe_play"]
        player.yellow_cards = case["players"][name]["yellow"]
    match.rng = random.Random(case["seed"])
    match.home.rng = match.away.rng = match.rng
    match._event_history = []
    owner = players[case["pending_owner"]]
    if case["pending"]:
        match.ball.owner = owner
        match.begin_kick(owner, PlayerCommand.PASS, players[case["offender"]])
    offender, victim = players[case["offender"]], players[case["victim"]]
    match.call_foul(offender, victim, case["dangerousness"])
    side_of = lambda team: None if team is None else ("HOME" if team is match.home else "AWAY")
    observed = {
        "counts": {"foul": match.foul_count, "card": match.card_count, "restart": dict(match.restart_counts)},
        "cards": {name: [p.yellow_cards, p.sent_off] for name, p in players.items()},
        "restart": {
            "type": match.restart_type, "team": side_of(match.restart_team), "spot": [match.restart_spot.x, match.restart_spot.y],
            "taker": names[id(match.restart_taker)], "elapsed": match.restart_elapsed, "approach": [match.restart_approach.x, match.restart_approach.y],
            "stoppage_timer": match.stoppage_timer, "banner": [match.banner, match.banner_timer],
        },
        "targets": {names[id(p)]: [v.x, v.y] for p, v in match.set_piece_targets.items()},
        "ball": {
            "pos": [match.ball.pos.x, match.ball.pos.y], "z": match.ball.z, "vel": [match.ball.vel.x, match.ball.vel.y],
            "owner": names.get(id(match.ball.owner)), "intended": names.get(id(match.ball.intended)),
            "last_touch": names.get(id(match.ball.last_touch)), "flight_type": match.ball.flight_type,
            "catch_forbidden": match.ball.catch_forbidden, "keeper_response": match.ball.last_keeper_response,
        },
        "pending": {"present": match.pending_kick is not None, "stamina": owner.stamina, "action": owner.action_command.name},
        "referee": {
            "pos": [match.referee_pos.x, match.referee_pos.y], "target": [match.referee_target.x, match.referee_target.y],
            "active": match.referee_active, "timer": match.referee_timer, "card": match.referee_card,
            "player": names[id(match.referee_player)],
        },
    }
    steps = []
    for dt in case["dts"]:
        moving = match.update_referee(dt)
        steps.append({"dt": dt, "result": moving, "pos": [match.referee_pos.x, match.referee_pos.y],
                      "timer": match.referee_timer, "active": match.referee_active})
    observed["steps"] = steps
    observed["events"] = [event.text for event in match._event_history]
    observed["rng_next"] = match.rng.random()
    return {**case, "expected": observed}


# {
#   責務: [run_referee_case: レフェリーの単独条件を実行して刻みごとの観測を返します]
#   処理: [1: 位置・目標・活動・待ち・カードを設定; 2: 刻みごとにupdate_refereeを動かし戻り値・位置・待ち・活動を記録]
#   引数: [home: HOME入力; away: AWAY入力; case: 条件]
#   戻り値: [dict: 条件と観測]
# }
def run_referee_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    match.referee_pos = vec(case["pos"])
    match.referee_target = vec(case["target"])
    match.referee_active = case["active"]
    match.referee_timer = case["timer"]
    match.referee_card = case["card"]
    steps = []
    for dt in case["dts"]:
        moving = match.update_referee(dt)
        steps.append({"dt": dt, "result": moving, "pos": [match.referee_pos.x, match.referee_pos.y],
                      "timer": match.referee_timer, "active": match.referee_active})
    return {**case, "expected": steps}


# 再配置（reset_positions）の照合に使う条件数。
RESET_COUNT = 120
# 再配置の直前に汚す選手の身体・タイマー項目（Pythonの属性名、Godotではbody側の同名項目）。
DIRTY_FIELDS = ("jump_cooldown", "slide_timer", "fallen_timer", "knockback_timer", "razor_dribble_timer", "combination_timer", "action_timer", "technique_timer")


# {
#   責務: [run_reset_case: 反則・コーナー局面・レフェリー動作・身体状態が残った試合でreset_positionsを呼び、直後の状態を返します]
#   処理: [1: 反則ケースと同じ設定で反則を宣告しset_piece_targetsとレフェリー状態を作る; 2: 条件に応じてコーナー局面を設定する; 3: 一部の選手の身体・タイマーを汚す; 4: reset_positionsを呼ぶ; 5: レフェリー・目標・コーナー・再開・ボール・各選手を観測する]
#   引数: [home: HOME入力; away: AWAY入力; case: 反則ケース（make_casesの要素に、kickoff・cornerを足したもの）]
#   戻り値: [dict: 条件と観測]
# }
def run_reset_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    names = {id(p): name for name, p in players.items()}
    full = {**case, "alertness": {name: {} for name in players}, "rethink": {name: 0.0 for name in players},
            "ball_owner": None, "used": {"HOME": 0, "AWAY": 0}}
    setup(match, players, full)
    for name, player in players.items():
        player.safe_play = case["players"][name]["safe_play"]
        player.yellow_cards = case["players"][name]["yellow"]
    match.rng = random.Random(case["seed"])
    match.home.rng = match.away.rng = match.rng
    match._event_history = []
    if case["pending"]:
        owner = players[case["pending_owner"]]
        match.ball.owner = owner
        match.begin_kick(owner, PlayerCommand.PASS, players[case["offender"]])
    match.call_foul(players[case["offender"]], players[case["victim"]], case["dangerousness"])
    match.referee_timer = case["referee_timer"]
    if case["corner"]:
        attacking = match.home if case["corner"] == "HOME" else match.away
        defending = match.away if attacking is match.home else match.home
        match.corner_attacking_team = attacking
        match.corner_defending_team = defending
        match.corner_attackers = list(attacking.players[6:9])
        match.corner_defenders = list(defending.players[1:5])
        match.corner_counter_players = list(attacking.players[9:11])
        match.corner_phase_timer = case["corner_timer"]
    for name, dirt in case["dirty"].items():
        for field, value in dirt.items():
            setattr(players[name], field, value)
    kickoff = match.home if case["kickoff"] == "HOME" else match.away
    match.reset_positions(kickoff)
    side_of = lambda team: None if team is None else ("HOME" if team is match.home else "AWAY")
    ball = match.ball
    observed = {
        "referee": {"active": match.referee_active, "card": match.referee_card, "player": names.get(id(match.referee_player)),
                    "timer": match.referee_timer, "pos": [match.referee_pos.x, match.referee_pos.y]},
        "restart": {"type": match.restart_type, "team": side_of(match.restart_team), "taker": names.get(id(match.restart_taker)),
                    "elapsed": match.restart_elapsed, "stoppage_timer": match.stoppage_timer,
                    "throw_in": [side_of(match.throw_in_team), names.get(id(match.thrower))]},
        "targets": len(match.set_piece_targets),
        "corner": {"attacking": side_of(match.corner_attacking_team), "defending": side_of(match.corner_defending_team),
                   "counts": [len(match.corner_attackers), len(match.corner_defenders), len(match.corner_counter_players)],
                   "timer": match.corner_phase_timer},
        "pending": match.pending_kick is not None,
        "decision_timer": match.decision_timer,
        "ball": {"pos": [ball.pos.x, ball.pos.y], "z": ball.z, "vertical_speed": ball.vertical_speed, "vel": [ball.vel.x, ball.vel.y],
                 "owner": names.get(id(ball.owner)), "last_touch": names.get(id(ball.last_touch)), "intended": names.get(id(ball.intended)),
                 "pickup_lock": ball.pickup_lock, "offset": [ball.control_offset.x, ball.control_offset.y], "flight_type": ball.flight_type,
                 "destination": [ball.intended_destination.x, ball.intended_destination.y], "recovery_timer": ball.recovery_timer,
                 "recovery_team": side_of(ball.recovery_team), "catch_forbidden": ball.catch_forbidden},
        "players": {name: {
            "pos": [p.pos.x, p.pos.y], "target": [p.target.x, p.target.y], "yellow": p.yellow_cards, "sent_off": p.sent_off,
            "action": p.action_command.name, "movement": p.movement_command.name, "technique": p.technique_command.name,
            "command_target": [p.command_target.x, p.command_target.y], "roam": [p.roam.x, p.roam.y], "roam_timer": p.roam_timer,
            "stamina": p.stamina, "ai_rethink_timer": p.ai_rethink_timer, "z": p.z,
            **{field: getattr(p, field) for field in DIRTY_FIELDS},
        } for name, p in players.items()},
        "rng_next": match.rng.random(),
    }
    return {**case, "expected": observed}


# {
#   責務: [make_reset_cases: 再配置の条件を、反則ケースの先頭RESET_COUNT件へ重ねて作ります]
#   処理: [1: 反則ケースの先頭を使う; 2: キックオフ側・コーナー局面の有無・レフェリー待ち・汚す選手と値を振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_reset_cases() -> list[dict]:
    rng = random.Random(1293)
    cases = []
    for index, base in enumerate(make_cases()[:RESET_COUNT]):
        dirty = {}
        for name in rng.sample(sorted(base["players"]), rng.randint(0, 8)):
            dirty[name] = {field: rng.uniform(0.1, 3.0) for field in rng.sample(DIRTY_FIELDS, rng.randint(1, len(DIRTY_FIELDS)))}
        cases.append({**base, "kickoff": rng.choice(["HOME", "AWAY"]), "corner": rng.choice(["", "HOME", "AWAY"]),
                      "corner_timer": rng.choice([0.0, 0.5, 2.5]), "referee_timer": rng.choice([0.0, 0.3, 0.72]), "dirty": dirty})
    return cases


# {
#   責務: [write_foul_fixture: 全ケースを実行し、fixtureの"foul"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力を作る; 2: 反則ケースとレフェリー単独ケースと再配置ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_foul_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["foul"] = {
            "cases": [run_case(home, away, case) for case in make_cases()],
            "referee": [run_referee_case(home, away, case) for case in make_referee_cases()],
            "reset": [run_reset_case(home, away, case) for case in make_reset_cases()],
        }
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
