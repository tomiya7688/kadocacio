"""セットプレーの配置・移動・開始と交代待ちの適用をPython実装で多数の条件から動かし、参照値を作る。"""

import copy
import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match.match_engine import Match
from scripts.match.player_commands import PlayerCommand
from scripts.match.player_style_system import combined_preference
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/set_piece"
KINDS = ("FREE_KICK", "PENALTY_KICK", "GOAL_KICK", "CORNER_KICK", "GOAL_LINE", "SUBSTITUTION")
TACTICS = ("ULTRA_ATTACK", "ATTACK", "BALANCE", "DEFEND", "ULTRA_DEFEND", "RANDOM", "NO_INSTRUCTION", "UNKNOWN")
PENDING_TACTICS = (None, None, "ULTRA_ATTACK", "ATTACK", "BALANCE", "DEFEND", "ULTRA_DEFEND", "RANDOM", "NO_INSTRUCTION", "UNKNOWN")
LEVELS = (0.0, 0.2, 0.5, 0.5, 0.8, 1.0)
BENCH_SIZE = 3
CASE_COUNT = 168


# {
#   責務: [add_bench: 試合入力の両チームへ控え選手を加えます]
#   処理: [1: 先発の記録を複製して番号・名前・主な能力を変えた控えを3人ずつ作る; 2: 位置の欄は交代時にPython・Godotとも上書きされる]
#   引数: [document: fixture文書（inputを書き換える）]
#   戻り値: [void]
# }
def add_bench(document: dict) -> None:
    rng = random.Random(1290)
    for team in document["input"]["repro_input"]["teams"].values():
        team["bench"] = []
        for index in range(BENCH_SIZE):
            record = copy.deepcopy(team["starters"][(index * 3 + 1) % len(team["starters"])])
            record["number"] = 30 + index
            record["name"] = f"控え{index}"
            # 日本語の別名は正規名より優先して読まれる実装があるため、取り除いて正規名だけにする。
            record["raw"] = {key: value for key, value in record["raw"].items() if key.isascii()}
            record["raw"]["Name"] = record["name"]
            record["raw"]["JerseyNumber"] = str(record["number"])
            for key in ("DashSpeed", "WalkSpeed", "FreeKickSkill", "PenaltyKickSkill", "MaxStamina", "Intelligence"):
                record["raw"][key] = str(rng.randint(1500, 4500))
            team["bench"].append(record)


# {
#   責務: [make_cases: セットプレーと交代の条件を乱数で振ります]
#   処理: [1: 種類を順に回し攻撃側・両チームの戦術・時刻を振る; 2: 選手ごとにキック能力・走力・疲労・退場・位置・徘徊・技量を振る; 3: ボール位置・最後の接触者・再開位置を振る; 4: 両チームの交代待ち・戦術待ち・使用済み回数を振る; 5: 直接実行する交代と移動の刻み幅を振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    rng = random.Random(129)
    names = [side + ":" + str(number) for side in ("HOME", "AWAY") for number in range(11)]
    cases = []
    for index in range(CASE_COUNT):
        kind = KINDS[index % len(KINDS)]
        attacking = "HOME" if (index // len(KINDS)) % 2 == 0 else "AWAY"
        players = {}
        for name in names:
            level = (lambda: rng.choice(LEVELS) if rng.random() < 0.5 else rng.random())
            players[name] = {
                "free_kick": level(), "penalty": level(), "dash": level(), "walk": level(), "skill": rng.uniform(0.88, 1.12),
                "stamina_ratio": rng.choice([1.0, 1.0, 0.6, 0.1, 0.03, 0.0]), "sent_off": rng.random() < (0.30 if index % 4 == 0 else 0.04),
                "pos": [rng.uniform(FIELD.left + 20, FIELD.right - 20), rng.uniform(FIELD.top + 20, FIELD.bottom - 20)],
                "roam": [rng.uniform(-60.0, 60.0), rng.uniform(-40.0, 40.0)],
                "loyalty": level(), "zone_awareness": level(), "position_awareness": level(),
                "heading": level(), "jump": level(), "poaching": level(), "blocking": level(), "interception": level(),
            }
        # ゴールライン再開のボールは左右どちらかの外へ置く。他はフィールド内。
        if kind == "GOAL_LINE":
            ball = [rng.choice([FIELD.left - rng.uniform(1, 30), FIELD.right + rng.uniform(1, 30)]), rng.uniform(FIELD.top, FIELD.bottom)]
        else:
            ball = [rng.uniform(FIELD.left, FIELD.right), rng.uniform(FIELD.top, FIELD.bottom)]
        direction = 1 if attacking == "HOME" else -1
        if kind == "PENALTY_KICK":
            spot = [FIELD.right - 240 if direction == 1 else FIELD.left + 240, FIELD.centery]
        elif kind == "CORNER_KICK":
            spot = [rng.choice([FIELD.left, FIELD.right]), rng.choice([FIELD.top, FIELD.bottom])]
        elif kind == "GOAL_KICK":
            spot = [FIELD.left + 52 if direction == -1 else FIELD.right - 52, FIELD.centery]
        else:
            spot = [rng.uniform(FIELD.left + 60, FIELD.right - 60), rng.uniform(FIELD.top + 30, FIELD.bottom - 30)]
        pending = {}
        used = {}
        for side in ("HOME", "AWAY"):
            substitution = None
            if rng.random() < 0.6:
                substitution = {"out": f"{side}:{rng.randint(0, 10)}", "bench": rng.randint(0, BENCH_SIZE - 1), "alien": rng.random() < 0.1}
            pending[side] = {"tactic": rng.choice(PENDING_TACTICS), "substitution": substitution}
            used[side] = rng.choice([0, 0, 0, 1, 2, 3])
        executes = []
        if kind == "SUBSTITUTION":
            for _ in range(rng.randint(0, 2)):
                side = rng.choice(["HOME", "AWAY"])
                executes.append({"side": side, "out": f"{side}:{rng.randint(0, 10)}", "bench": rng.randint(0, BENCH_SIZE - 1), "alien": rng.random() < 0.15})
        # 警戒度と判断待ち時間は別の乱数で振り、既存ケースの乱数列を変えない。
        extra = random.Random(5000 + index)
        alertness = {
            name: {other: extra.uniform(0.02, 1.0) for other in names if other != name and extra.random() < 0.5}
            for name in names
        }
        rethink = {name: extra.choice([0.0, 0.35, 1.2]) for name in names}
        cases.append({
            "alertness": alertness, "rethink": rethink,
            "seed": 9100 + index, "kind": kind, "attacking": attacking,
            "home_tactic": rng.choice(TACTICS), "away_tactic": rng.choice(TACTICS), "game_time": rng.choice([0.0, 61.5, 640.25, 1800.0]),
            "players": players, "ball": ball, "spot": spot, "last_touch": rng.choice([None] + names),
            "ball_owner": rng.choice([None, rng.choice(names)]), "ball_intended": rng.choice([None, rng.choice(names)]),
            "pending": pending, "used": used, "executes": executes, "apply_pending": kind != "SUBSTITUTION" or rng.random() < 0.7,
            "dts": [rng.choice([0.05, 0.05, 0.2, 1.0, 4.0]) for _ in range(rng.randint(2, 5))],
        })
    return cases


# {
#   責務: [setup: 戦術・選手・ボールをケースどおりに設定します]
#   処理: [1: 両チームの戦術と時刻を設定; 2: 選手ごとにキック能力・走力・技量・疲労・退場・位置・徘徊・個人傾向・警戒度・判断待ち時間を設定; 3: ボール位置・保持・最後の接触・狙い先を設定; 4: 使用済み交代回数を設定し、shape_positionのキャッシュを無効にする]
#   引数: [match: 検証試合; players: 名前から選手; case: ケース]
#   戻り値: [void]
# }
def setup(match, players: dict, case: dict) -> None:
    match.home.tactic, match.away.tactic = case["home_tactic"], case["away_tactic"]
    match.game_time = case["game_time"]
    for name, player in players.items():
        spec = case["players"][name]
        player.free_kick_skill, player.penalty_kick_skill = spec["free_kick"], spec["penalty"]
        player.dash_speed, player.walk_speed, player.skill = spec["dash"], spec["walk"], spec["skill"]
        player.heading_judgment, player.jump_height = spec["heading"], spec["jump"]
        player.goal_poaching = combined_preference(player.player_type, "goal_poaching", spec["poaching"])
        player.shot_blocking = combined_preference(player.player_type, "shot_blocking", spec["blocking"])
        player.interception = combined_preference(player.player_type, "interception", spec["interception"])
        player.stamina = spec["stamina_ratio"] * player.stamina_max
        player.sent_off = spec["sent_off"]
        player.pos.update(spec["pos"])
        # 開始時の抽選で決まる値は照合の対象外なので、固定値へ揃える。
        player.personal_tactic_timer = player.roam_timer = 1.5
        player.action_command, player.action_timer, player.movement_command = PlayerCommand.HOLD_POSITION, 0.0, PlayerCommand.IDLE
        player.command_target.update(spec["pos"][0] + 3.0, spec["pos"][1] - 4.0)
        player.roam.update(spec["roam"])
        player.tactical_loyalty, player.zone_awareness = spec["loyalty"], spec["zone_awareness"]
        player.position_awareness = spec["position_awareness"]
        player.ai_rethink_timer = case["rethink"][name]
    for name, player in players.items():
        player.alertness = {players[other]: value for other, value in case["alertness"][name].items()}
    match.ball.pos.update(case["ball"][0], case["ball"][1])
    match.ball.last_touch = players[case["last_touch"]] if case["last_touch"] else None
    match.ball.owner = players[case["ball_owner"]] if case["ball_owner"] else None
    match.ball.intended = players[case["ball_intended"]] if case["ball_intended"] else None
    for side, team in (("HOME", match.home), ("AWAY", match.away)):
        team.substitutions_used = case["used"][side]
    match._shape_position_cache = None


# {
#   責務: [set_pending: 交代待ちと戦術待ちをチームへ書き込みます]
#   処理: [1: 戦術待ちを設定; 2: 交代待ちは外す選手と控えの記録（alienなら控えに無い記録）を組にして設定]
#   引数: [match: 検証試合; players: 名前から選手; case: ケース]
#   戻り値: [void]
# }
def set_pending(match, players: dict, case: dict) -> None:
    for side, team in (("HOME", match.home), ("AWAY", match.away)):
        spec = case["pending"][side]
        team.pending_tactic = spec["tactic"]
        sub = spec["substitution"]
        team.pending_substitution = None if sub is None else (players[sub["out"]], reserve_of(team, sub))


# {
#   責務: [reserve_of: 交代要求から控えの記録を求めます]
#   処理: [1: alienなら控えの記録の番号を変えた控えに無い記録; 2: それ以外は控えの記録そのもの]
#   引数: [team: チーム; sub: 交代要求]
#   戻り値: [dict: 控えの記録]
# }
def reserve_of(team, sub: dict) -> dict:
    record = team.bench[sub["bench"]] if sub["bench"] < len(team.bench) else team.bench[0]
    if sub["alien"]:
        record = copy.deepcopy(record)
        record["number"] = 99
    return record


# {
#   責務: [roster: 両チームの名簿と選手の主な値を写します]
#   処理: [1: 席ごとに名前・番号・位置の欄・配置・zone_rank・技量・個人戦術・体力容量・乱数で決まる時間・位置を集める; 2: チームごとの交代回数・戦術・待ち・履歴を集める]
#   引数: [match: 検証試合]
#   戻り値: [dict: 比較用の値]
# }
def roster(match) -> dict:
    result = {}
    for side, team in (("HOME", match.home), ("AWAY", match.away)):
        result[side] = {
            "players": [
                {"name": p.name, "number": p.number, "grid": [p.grid_x, p.grid_y], "slot": [p.role, p.home_x, p.home_y],
                 "zone_rank": p.zone_rank, "skill": p.skill, "personal_tactic": p.personal_tactic, "stamina_max": p.stamina_max,
                 "tactic_timer": p.personal_tactic_timer, "roam_timer": p.roam_timer, "pos": [p.pos.x, p.pos.y],
                 "target": [p.target.x, p.target.y], "command_target": [p.command_target.x, p.command_target.y]}
                for p in team.players
            ],
            "bench": [record["number"] for record in team.bench],
            "substituted_out": [p.number for p in team.substituted_out],
            "used": team.substitutions_used, "tactic": team.tactic, "pending_tactic": team.pending_tactic,
            "pending_substitution": team.pending_substitution is not None, "last_change": team.manager_last_change,
            "tactic_changes": team.manager_tactic_changes,
        }
    return result


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、開始・移動・交代の観測を返します]
#   処理: [1: 控え入りの試合を設定し、乱数と記録を固定; 2: 直接の交代要求を実行; 3: 交代待ち・戦術待ちを書く; 4: 種類に応じて開始（GOAL_LINEはstart_goal_line_restart）か待ちの適用だけを行う; 5: 開始後の再開状態・目標位置・ボール・コーナー局面を記録; 6: 刻みごとにmove_set_piece_playersを動かし全選手を記録; 7: 乱数の次値・イベントを記録]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    setup(match, players, case)
    match.rng = random.Random(case["seed"])
    match.home.rng = match.away.rng = match.rng
    match._event_history = []
    attacking = match.home if case["attacking"] == "HOME" else match.away
    executed = []
    for request in case["executes"]:
        team = match.home if request["side"] == "HOME" else match.away
        executed.append(match.execute_substitution(team, players[request["out"]], reserve_of(team, request)))
    if case["apply_pending"]:
        set_pending(match, players, case)
    observed = {"executed": executed}
    if case["kind"] == "SUBSTITUTION":
        match.apply_pending_manager_changes("テスト")
    elif case["kind"] == "GOAL_LINE":
        match.start_goal_line_restart()
    else:
        match.start_set_piece(case["kind"], attacking, vec(case["spot"]))
    names = {id(p): side + ":" + str(i) for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    side_of = lambda team: None if team is None else ("HOME" if team is match.home else "AWAY")
    observed["roster"] = roster(match)
    observed["alertness"] = {
        names[id(p)]: {names[id(key)]: value for key, value in p.alertness.items()} for team in match.teams for p in team.players
    }
    observed["rethink"] = {names[id(p)]: p.ai_rethink_timer for team in match.teams for p in team.players}
    if case["kind"] != "SUBSTITUTION":
        observed["restart"] = {
            "type": match.restart_type, "team": side_of(match.restart_team), "spot": [match.restart_spot.x, match.restart_spot.y],
            "taker": names[id(match.restart_taker)], "elapsed": match.restart_elapsed, "approach": [match.restart_approach.x, match.restart_approach.y],
            "stoppage_timer": match.stoppage_timer, "counts": dict(match.restart_counts),
            "banner": [match.banner, match.banner_timer],
        }
        observed["targets"] = {names[id(p)]: [v.x, v.y] for p, v in match.set_piece_targets.items()}
        observed["corner"] = {
            "attackers": [names[id(p)] for p in match.corner_attackers], "defenders": [names[id(p)] for p in match.corner_defenders],
            "counter_players": [names[id(p)] for p in match.corner_counter_players], "phase_timer": match.corner_phase_timer,
            "attacking": side_of(match.corner_attacking_team), "defending": side_of(match.corner_defending_team),
        }
        observed["ball"] = {
            "pos": [match.ball.pos.x, match.ball.pos.y], "z": match.ball.z, "vel": [match.ball.vel.x, match.ball.vel.y],
            "owner": None, "flight_type": match.ball.flight_type,
        }
        steps = []
        for dt in case["dts"]:
            ready = match.move_set_piece_players(dt)
            steps.append({"dt": dt, "ready": ready, "players": {
                names[id(p)]: {
                    "pos": [p.pos.x, p.pos.y], "target": [p.target.x, p.target.y], "action": p.action_command.name,
                    "movement": p.movement_command.name, "stamina": p.stamina, "velocity": [p.motion_velocity.x, p.motion_velocity.y],
                    "command_target": [p.command_target.x, p.command_target.y], "action_timer": p.action_timer,
                }
                for team in match.teams for p in team.players
            }})
        observed["steps"] = steps
    observed["ball_links"] = {
        "owner": names.get(id(match.ball.owner)), "last_touch": names.get(id(match.ball.last_touch)), "intended": names.get(id(match.ball.intended)),
    }
    observed["events"] = [event.text for event in match._event_history]
    observed["rng_next"] = match.rng.random()
    return {**case, "expected": observed}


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
#   責務: [write_set_piece_fixture: 全ケースを実行し、fixtureの"set_piece"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力へ控えを加える; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_set_piece_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        add_bench(document)
        home, away, _, _ = restore_contract_input(document["input"])
        document["set_piece"] = {"cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
