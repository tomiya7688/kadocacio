"""パス経路評価・受け手選択・オフサイド・GK配球・知性式をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match import intelligence_system
from scripts.match.match_engine import Match
from scripts.match.player_command import PlayerCommand
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/pass_decision"
ACTIONS = ("HOLD_POSITION", "SUPPORT", "TRIANGLE_SUPPORT", "RECEIVE_PASS", "LOSE_MARK", "DIAGONAL_RUN", "RUN_INTO_SPACE", "CREATE_PASS_LANE", "DASH")
TACTICS = ("ULTRA_ATTACK", "ATTACK", "BALANCE", "DEFEND", "ULTRA_DEFEND")
BALL_FIELDS = ("curve_acceleration", "knuckle_amplitude", "flight_type", "flight_serial", "pass_outcome", "pass_brake", "eye_contact_bonus",
               "catch_forbidden", "last_keeper_response", "pickup_lock")


# {
#   責務: [make_layout: 全選手の位置・速度・目標・行動・退場・疲労を乱数で振ります]
#   処理: [1: 22人を競技場内へ散らす; 2: 速度と目標を振る; 3: 一部を退場にする]
#   引数: [rng: 乱数; sent_off_rate: 退場にする確率]
#   戻り値: [dict: 選手IDから配置]
# }
def make_layout(rng: random.Random, sent_off_rate: float = 0.06) -> dict:
    layout = {}
    for side in ("HOME", "AWAY"):
        for index in range(11):
            x, y = rng.uniform(FIELD.left + 40, FIELD.right - 40), rng.uniform(FIELD.top + 40, FIELD.bottom - 40)
            layout[f"{side}:{index}"] = {"pos": [x, y], "vel": [rng.uniform(-120, 120), rng.uniform(-120, 120)],
                                         "target": [x + rng.uniform(-200, 200), y + rng.uniform(-200, 200)] if rng.random() < 0.8 else [x, y],
                                         "action": rng.choice(ACTIONS), "sent_off": rng.random() < sent_off_rate, "ratio": rng.choice([1.0, 1.0, 0.6, 0.2])}
    return layout


# {
#   責務: [make_cases: 種別ごとに乱数で条件を作ります]
#   処理: [1: 経路・選択・パス・オフサイド・ノールック・反撃・配球先・配球・スロー・ロングキック・知性式を作る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    rng = random.Random(11)
    cases = []

    def base(kind: str, seed: int, owner: str = "") -> dict:
        side = owner or rng.choice(["HOME", "AWAY"])
        return {"kind": kind, "seed": seed, "side": side, "layout": make_layout(rng)}

    for index in range(60):
        case = base("route", 100 + index)
        case.update({"flight_time": rng.uniform(0.2, 1.8), "candidate": rng.choice([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]), "owner_index": rng.choice([1, 2, 3, 4, 5])})
        cases.append(case)
    for index in range(70):
        case = base("choose", 200 + index)
        case.update({"owner_index": rng.choice([1, 2, 3, 4, 5, 6]), "tactic": rng.choice(TACTICS)})
        cases.append(case)
    for index in range(40):
        case = base("pass_ball", 300 + index)
        case.update({"owner_index": rng.choice([1, 2, 3, 4]), "candidate": rng.choice([5, 6, 7, 8, 9, 10]), "with_route": index % 2 == 0, "holds_signal": index % 3 != 0,
                     "busy": index % 7 == 0, "ratio": 1.0})
        cases.append(case)
    for index in range(70):
        case = base("offside", 400 + index, "HOME" if index % 2 else "AWAY")
        case.update({"owner_index": rng.choice([0, 1, 2, 3, 4]), "candidate": rng.choice([0, 1, 5, 6, 7, 8, 9, 10])})
        cases.append(case)
    for index in range(40):
        case = base("no_look", 500 + index)
        case.update({"owner_index": rng.choice([1, 2, 3, 4, 5, 6, 7])})
        cases.append(case)
    for index in range(60):
        case = base("counter", 600 + index)
        case.update({"owner_index": rng.choice([1, 2, 3, 4]), "timer": rng.choice([0.0, 2.0, 5.0]), "defending": rng.choice([True, True, False]),
                     "tactic": rng.choice(TACTICS), "candidates": rng.sample(range(0, 11), rng.randint(0, 5))})
        cases.append(case)
    for index in range(40):
        case = base("keeper_target", 700 + index)
        case.update({"prefer_long": index % 2 == 0})
        cases.append(case)
    for index in range(90):
        case = base("distribute", 800 + index)
        case.update({"held": index % 2 == 0, "timer": rng.choice([0.0, 4.0]), "defending": rng.choice([True, False]), "candidates": rng.sample(range(0, 11), rng.randint(0, 4)),
                     "keeper_pos": [rng.uniform(FIELD.left + 40, FIELD.left + 300) if rng.random() < 0.5 else rng.uniform(FIELD.right - 300, FIELD.right - 40),
                                    rng.uniform(FIELD.centery - 200, FIELD.centery + 200)], "alone": index % 17 == 5})
        cases.append(case)
    for kind, count, start in (("throw", 40, 900), ("punt", 40, 1000)):
        for index in range(count):
            case = base(kind, start + index)
            case.update({"keeper_pos": [rng.uniform(FIELD.left + 40, FIELD.right - 40), rng.uniform(FIELD.top + 100, FIELD.bottom - 100)], "candidate": rng.choice([1, 2, 3, 4, 5, 6, 7, 8, 9, 10])})
            cases.append(case)
    cases.extend(make_regression_cases())
    for index in range(80):
        cases.append({"kind": "intel", "seed": 1100 + index, "intelligence": rng.random(), "values": [rng.random() for _ in range(8)],
                      "distance": rng.uniform(0, 160), "dt": rng.uniform(0, 0.2), "purpose": rng.choice(["SHOOT", "BLOCK", "OTHER"]),
                      "height": rng.uniform(0, 120), "goal_distance": rng.uniform(0, 600)})
    return cases


# {
#   責務: [regression_layout: 回帰ケース用に全選手を決定的に並べます]
#   処理: [1: 全員を競技場の左端へ縦に並べる; 2: 指定した選手だけ位置と速度を上書き]
#   引数: [place: 選手IDから[位置, 速度]]
#   戻り値: [dict: 選手IDから配置]
# }
def regression_layout(place: dict) -> dict:
    layout = {}
    for side in ("HOME", "AWAY"):
        for index in range(11):
            y = FIELD.top + 60 + index * ((FIELD.bottom - FIELD.top - 120) / 10)
            x = FIELD.left + (120 if side == "HOME" else 170)
            layout[f"{side}:{index}"] = {
                "pos": [x, y],
                "vel": [0.0, 0.0],
                "target": [x, y],
                "action": "HOLD_POSITION",
                "sent_off": False,
                "ratio": 1.0,
            }
    for name, (pos, vel) in place.items():
        layout[name].update({"pos": list(pos), "target": list(pos), "vel": list(vel)})
    return layout


# {
#   責務: [corner_regression_layout: 攻撃方向に対して対称な角付近の配置を作ります]
#   処理: [1: 他の選手を遠方へ配置; 2: 守備2人をゴールライン付近へ配置]
#   引数: [place: 攻撃選手の配置; side: 攻撃側; sign: 攻撃方向; lower: 下側の角か]
#   戻り値: [dict: 選手IDから配置]
# }
def corner_regression_layout(place: dict, side: str, sign: int, lower: bool) -> dict:
    layout = regression_layout(place)
    goal_x = FIELD.right if sign == 1 else FIELD.left
    other = "AWAY" if side == "HOME" else "HOME"
    for index in range(11):
        x = goal_x - sign * (800 + index * 15)
        y = FIELD.bottom - 100 - index * 100 if lower else FIELD.top + 100 + index * 100
        for team in (side, other):
            name = f"{team}:{index}"
            if name not in place:
                layout[name].update({"pos": [x, y], "target": [x, y]})
    for index in (0, 1):
        pos = [goal_x - sign * (5 + index * 5), FIELD.centery + index * 50]
        layout[f"{other}:{index}"].update({"pos": pos, "target": list(pos)})
    return layout


# {
#   責務: [make_regression_cases: 受け手に届かないロングパスとゴールライン角への不要な進出を選ばない回帰ケースを作ります]
#   処理: [1: 射程外の単独候補は選ばない; 2: 届かない速度で離れる遠い味方より近い味方を選ぶ; 3: 角の味方より内側の味方を選ぶ。HOME/AWAYを鏡写しで作る]
#   引数: []
#   戻り値: [list: kind=chooseに regression を付けたケース定義]
# }
def make_regression_cases() -> list[dict]:
    cases = []
    cx, cy = (FIELD.left + FIELD.right) / 2, FIELD.centery
    for side, sign in (("HOME", 1), ("AWAY", -1)):
        # {
        #   責務: [at: 攻撃方向に合わせた座標を返します]
        #   処理: [1: 横方向を反転して中央座標へ加算]
        #   引数: [dx: 横方向; dy: 縦方向]
        #   戻り値: [list: 座標]
        # }
        def at(dx: float, dy: float) -> list[float]:
            return [cx + sign * dx, cy + dy]

        # {
        #   責務: [corner_at: 攻撃側ゴールラインの角を基準に座標を返します]
        #   処理: [1: 攻撃方向に応じてゴールラインから距離を引く]
        #   引数: [dx: ゴールラインからの距離; dy: タッチラインからの距離; lower: 下側の角を使うか]
        #   戻り値: [list: 座標]
        # }
        def corner_at(dx: float, dy: float, lower: bool) -> list[float]:
            # 攻撃方向のゴールライン側の角を基準に置く
            goal_x = FIELD.right if sign == 1 else FIELD.left
            return [goal_x - sign * dx, FIELD.bottom - dy if lower else FIELD.top + dy]

        specs = (
            (
                "long_out_of_range",
                {f"{side}:1": (at(0, 0), (0, 0)), f"{side}:3": (at(400, 0), (0, 0))},
                "BALANCE",
                {"expect_target": None},
            ),
            (
                "long_receiver_cannot_reach",
                {
                    f"{side}:1": (at(0, 0), (0, 0)),
                    f"{side}:2": (at(130, 40), (0, 0)),
                    f"{side}:3": (at(300, -40), (sign * 300, 0)),
                },
                "BALANCE",
                {
                    "expect_target": f"{side}:2",
                    "forbid": [f"{side}:3"],
                    "min_receiver_margin": -0.08,
                },
            ),
        )
        for tactic in ("BALANCE", "ULTRA_ATTACK"):
            for lower in (False, True):
                owner = corner_at(240, 210, lower)
                specs += (
                    (
                        f"goal_line_corner_{tactic}_{'lower' if lower else 'upper'}",
                        {
                            f"{side}:1": (owner, (0, 0)),
                            f"{side}:2": (corner_at(60, 300, lower), (0, 0)),
                            f"{side}:3": (corner_at(15, 15, lower), (0, 0)),
                        },
                        tactic,
                        {
                            "expect_target": f"{side}:2",
                            "forbid": [f"{side}:3"],
                            "min_touchline_margin": 60.0,
                        },
                    ),
                )
        for index, (name, place, tactic, rule) in enumerate(specs):
            cases.append(
                {
                    "kind": "choose",
                    "seed": 1200 + len(cases),
                    "side": side,
                    "layout": corner_regression_layout(
                        place, side, sign, "lower" in name
                    )
                    if name.startswith("goal_line_corner")
                    else regression_layout(place),
                    "owner_index": 1,
                    "tactic": tactic,
                    "regression": {"name": name, **rule},
                }
            )
    return cases


# {
#   責務: [check_regression: 参照の選択結果が回帰の期待を満たすことを確かめます]
#   処理: [1: 期待する受け手; 2: 禁止の受け手; 3: 選んだ経路の余裕と外周余白]
#   引数: [case: ケース; expected: 参照値]
#   戻り値: [なし。満たさなければAssertionError]
# }
def check_regression(case: dict, expected: dict) -> None:
    rule, route = case["regression"], expected["route"]
    label = rule["name"] + "@" + case["side"]
    assert expected["target"] == rule["expect_target"], (label, expected["target"])
    assert expected["target"] not in rule.get("forbid", []), label
    if "min_receiver_margin" in rule:
        assert route is not None and route[3] >= rule["min_receiver_margin"], (
            label,
            route,
        )
    if "min_touchline_margin" in rule:
        assert route is not None and route[4] >= rule["min_touchline_margin"], (
            label,
            route,
        )


# {
#   責務: [apply_layout: 配置を試合へ反映し、基準の行動状態にします]
#   処理: [1: 位置・速度・目標・行動・退場・疲労を設定; 2: ボール所有と判断待ちを初期化]
#   引数: [match: 検証試合; players: IDから選手; layout: 配置]
#   戻り値: [なし]
# }
def apply_layout(match, players, layout) -> None:
    for name, item in layout.items():
        player = players[name]
        player.pos.update(item["pos"])
        player.motion_velocity.update(item["vel"])
        player.target.update(item["target"])
        player.sent_off = item["sent_off"]
        player.action_command = PlayerCommand[item["action"]]
        player.technique_command, player.skill_command = PlayerCommand.IDLE, PlayerCommand.IDLE
        player.action_timer = 0.0
        player.command_target.update(0, 0)
        player.stamina = item["ratio"] * player.stamina_max
    match.pending_kick = None
    match.decision_timer = 0.0


# {
#   責務: [observe: 選択・予約・解放後の観測値を作ります]
#   処理: [1: ボール・予約・判断待ち・通知・乱数; 2: 全選手の行動と疲労]
#   引数: [match: 検証試合; ids: 選手参照からID; events: 通知; rng: 乱数]
#   戻り値: [dict: 比較用の値]
# }
def observe(match, ids, events, rng) -> dict:
    ball = match.ball
    pending = match.pending_kick
    result = {"position": [ball.pos.x, ball.pos.y, ball.z], "velocity": [ball.vel.x, ball.vel.y, ball.vertical_speed], "flight_type": ball.flight_type,
              **{key: getattr(ball, key) for key in BALL_FIELDS}, "control_offset": [ball.control_offset.x, ball.control_offset.y],
              "owner": ids.get(id(ball.owner)), "last_touch": ids.get(id(ball.last_touch)), "intended": ids.get(id(ball.intended)),
              "decision_timer": match.decision_timer, "events": list(events),
              "pending": None if pending is None else {"player": ids[id(pending.player)], "command": pending.command.name,
                                                       "target": ids.get(id(pending.target_player)), "point": [pending.target_point.x, pending.target_point.y]},
              "rng_next": rng.random()}
    result["players"] = {name: [player.action_command.name, player.action_timer, player.command_target.x, player.command_target.y,
                                player.technique_command.name, player.stamina, player.last_pass_type, player.skill_command.name, player.skill_timer]
                         for pid, name in ids.items() for player in [next(p for team in (match.home, match.away) for p in team.players if id(p) == pid)]}
    return result


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、観測を返します]
#   処理: [1: 配置と乱数を設定; 2: 種別ごとに実行; 3: 観測を返す]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    if case["kind"] == "intel":
        return run_intel(case)
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    ids = {id(p): name for name, p in players.items()}
    apply_layout(match, players, case["layout"])
    events = []
    match.add_event = events.append
    side = case["side"]
    team = match.home if side == "HOME" else match.away
    keeper = next(p for p in team.players if p.is_keeper)
    kind = case["kind"]
    match.rng = random.Random(case["seed"])
    ball = match.ball
    ball.last_touch, ball.intended = None, None
    ball.last_keeper_response = ""
    expected: dict = {}
    if kind in ("route", "choose", "pass_ball", "offside", "no_look", "counter"):
        owner = players[f"{side}:{case['owner_index']}"]
        owner.sent_off = False
        ball.owner = owner
        ball.pos.update(owner.pos)
    if kind == "route":
        candidate = players[f"{side}:{case['candidate']}"]
        route = match.evaluate_pass_route(owner, candidate)
        expected = {"route": [[route.destination.x, route.destination.y], route.flight_time, route.interception_risk, route.receiver_margin,
                              route.touchline_margin, route.lane_clearance, route.opponent_clearance],
                    "predicted": list(match.predicted_pass_destination(owner, candidate, case["flight_time"])),
                    "continuation": match.receiver_continuation_value(owner, candidate, route.destination)}
    elif kind == "choose":
        team.tactic = case["tactic"]
        forward = team.tactical_settings(owner)["pass_forward"]
        target = match.choose_pass_target(owner)
        route = match._selected_pass_route
        expected = {"forward": forward, "target": ids.get(id(target)), "rng_next": match.rng.random(),
                    "route": None if route is None else [[route.destination.x, route.destination.y], route.flight_time, route.interception_risk,
                                                         route.receiver_margin, route.touchline_margin, route.lane_clearance, route.opponent_clearance]}
        if "regression" in case:
            check_regression(case, expected)
    elif kind == "pass_ball":
        candidate = players[f"{side}:{case['candidate']}"]
        candidate.sent_off = False
        owner.skills = frozenset({"サイン連携"}) if case["holds_signal"] else frozenset()
        owner.skill_cooldowns = {skill: 0.0 for skill in owner.skills}
        owner.skill_consider_cooldowns = {skill: 0.0 for skill in owner.skills}
        owner.skill_command = PlayerCommand.SKILL_SPIN_TURN if case["busy"] else PlayerCommand.IDLE
        route = match.evaluate_pass_route(owner, candidate) if case["with_route"] else None
        started = match.pass_ball(owner, candidate, route)
        expected = {"started": started, "observed": observe(match, ids, events, match.rng)}
    elif kind == "offside":
        candidate = players[f"{side}:{case['candidate']}"]
        expected = {"offside": match.is_offside_pass(owner, candidate), "line": match.offside_line(owner.team),
                    "progress": match.team_progress(owner.team, candidate.pos.x)}
    elif kind == "no_look":
        target = match.no_look = match.choose_no_look_target(owner)
        expected = {"target": ids.get(id(target)), "rng_next": match.rng.random()}
    elif kind == "counter":
        team.tactic = case["tactic"]
        match.corner_phase_timer = case["timer"]
        match.corner_defending_team = team if case["defending"] else (match.away if side == "HOME" else match.home)
        match.corner_counter_players = [players[f"{side}:{index}"] for index in case["candidates"]]
        target = match.choose_corner_counter_target(owner)
        expected = {"target": ids.get(id(target)), "rng_next": match.rng.random()}
    elif kind == "keeper_target":
        target = match.choose_keeper_distribution_target(keeper, prefer_long=case["prefer_long"])
        expected = {"target": ids.get(id(target)), "rng_next": match.rng.random()}
    elif kind == "distribute":
        keeper.sent_off = False
        keeper.pos.update(case["keeper_pos"])
        if case["alone"]:
            for mate in team.players:
                if mate is not keeper:
                    mate.sent_off = True
        ball.owner = keeper
        ball.pos.update(keeper.pos)
        ball.last_keeper_response = "CATCH" if case["held"] else ""
        match.corner_phase_timer = case["timer"]
        match.corner_defending_team = team if case["defending"] else (match.away if side == "HOME" else match.home)
        match.corner_counter_players = [players[f"{side}:{index}"] for index in case["candidates"]]
        started = match.distribute_keeper_ball(keeper)
        expected = {"started": started, "observed": observe(match, ids, events, match.rng)}
    else:
        keeper.sent_off = False
        keeper.pos.update(case["keeper_pos"])
        target = players[f"{side}:{case['candidate']}"]
        target.sent_off = False
        ball.owner = keeper
        ball.pos.update(keeper.pos)
        ball.vel.update(0, 0)
        (match._release_keeper_throw if kind == "throw" else match._release_keeper_punt)(keeper, target)
        expected = {"observed": observe(match, ids, events, match.rng)}
    return {**case, "expected": expected}


# {
#   責務: [run_intel: 知性式の純粋な関数と乱数消費を実行して観測を返します]
#   処理: [1: ぶれ付き効用・行動選択・危険罰則・スライディング・ヘディングの値と乱数位置を返す]
#   引数: [case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_intel(case: dict) -> dict:
    rng = random.Random(case["seed"])
    smart, values = case["intelligence"], case["values"]
    perceived = intelligence_system.perceived_utility(values[0], smart, rng)
    perceived_wide = intelligence_system.perceived_utility(values[1], smart, rng, noise_span=34.0)
    chosen = intelligence_system.choose_utility_action({PlayerCommand.PASS: values[2], PlayerCommand.KEEPER_THROW: values[3], PlayerCommand.KEEPER_PUNT: values[4]}, smart, rng)
    risk = intelligence_system.strategic_possession_risk(smart, values[5], values[6], values[7], values[0])
    slide = intelligence_system.slide_tackle_utility(case["distance"], values[1] * 300, values[2], values[3], values[4], smart, values[5], rng)
    expected = {"perceived": perceived, "perceived_wide": perceived_wide, "chosen": chosen.name, "risk": list(risk), "slide": slide,
                "slide_probability": intelligence_system.slide_start_probability(slide, case["dt"]),
                "header": intelligence_system.header_attempt_utility(case["purpose"], case["distance"], case["height"], values[6], smart, case["goal_distance"], rng),
                "blended": intelligence_system.blended_judgment(values[0], values[1], values[2]), "rng_next": rng.random()}
    return {**case, "expected": expected}


# {
#   責務: [write_pass_decision_fixture: 全ケースを実行し参照値付きのfixtureを保存します]
#   処理: [1: 通常の試合入力を生成; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_pass_decision_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["pass_decision"] = {"cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
