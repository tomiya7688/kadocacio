"""予約キック（モーション開始から接触まで）と、パス・シュートの結果分類をPython実装で動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.match import match_engine
from scripts.match.match_engine import Match
from scripts.match.player_command import PlayerCommand
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/kick"
STEP = 0.05
RNG_SEED = 20260103
OWNER, TARGET, KEEPER, OTHER = "HOME:1", "HOME:2", "HOME:0", "AWAY:3"


# {
#   責務: [scenarios: 予約キックの代表条件を操作列で定義します]
#   処理: [1: 通常パス・疲労したシュート・オフサイド・拒否・保持者変更による取り消し・スライド中・GKパント・表示行動・優先度による拒否を並べる]
#   引数: []
#   戻り値: [list: 名前・準備・操作の列]
# }
def scenarios() -> list[dict]:
    update = {"op": "update", "dt": STEP}
    tick = {"op": "tick", "dt": STEP}
    steps = [dict(update), dict(tick)] * 24
    begin = lambda **kw: {"op": "begin", **kw}  # noqa: E731
    return [
        {"name": "pass", "owner": OWNER, "ratio": 1.0, "ops": [begin(command="PASS", target=TARGET, point=[1300.0, 700.0], skill=0.0)] + steps},
        {"name": "shoot_tired", "owner": OWNER, "ratio": 0.2, "ops": [begin(command="SHOOT", point=[2250.0, 782.0], skill=0.4)] + steps},
        {"name": "through_pass_offside", "owner": OWNER, "ratio": 0.9, "offside": True,
         "ops": [begin(command="THROUGH_PASS", target=TARGET, skill=0.0)] + steps},
        {"name": "refused", "owner": OWNER, "ratio": 1.0,
         "ops": [begin(command="PASS", target=TARGET), begin(command="SHOOT"), {"op": "give", "to": OTHER}, dict(update), begin(command="PASS", target=TARGET)]},
        {"name": "cancel_by_owner_change", "owner": OWNER, "ratio": 1.0,
         "ops": [begin(command="CROSS", target=TARGET), dict(update), {"op": "give", "to": OTHER}, dict(update), begin(command="CLEAR")]},
        {"name": "slide_active", "owner": OWNER, "ratio": 0.5, "slide": 0.5, "ops": [begin(command="SHOOT")] + steps},
        {"name": "keeper_punt", "owner": KEEPER, "ratio": 0.8, "ops": [begin(command="KEEPER_PUNT", target=TARGET, skill=0.0)] + steps},
        {"name": "clear_display", "owner": OWNER, "ratio": 1.0, "ops": [begin(command="CLEAR", display="DRIBBLE")] + steps},
        {"name": "issue_priority", "owner": OWNER, "ratio": 1.0, "ops": [
            {"op": "issue", "command": "PRESS", "force": False}, {"op": "issue", "command": "HOLD_POSITION", "force": False},
            {"op": "issue", "command": "HOLD_POSITION", "force": True}, {"op": "issue", "command": "SHOOT", "force": False, "duration": 0.5},
            dict(tick), dict(tick), {"op": "technique", "command": "SLIDE_TACKLE"}] + [dict(tick)] * 12},
    ]


# {
#   責務: [snapshot: 蹴る選手・ボール・予約の観測値を写します]
#   処理: [1: 選手の行動・技・スタミナ・モーション; 2: 予約の有無; 3: ボール速度と判断待ち]
#   引数: [match: 検証試合; player: 蹴る選手]
#   戻り値: [dict: 比較用の値]
# }
def snapshot(match, player) -> dict:
    pending = match.pending_kick
    return {"action": player.action_command.name, "action_timer": player.action_timer, "movement": player.movement_command.name,
            "technique": player.technique_command.name, "technique_timer": player.technique_timer, "stamina": player.stamina,
            "target": [player.command_target.x, player.command_target.y], "kick_active": player.kick_motion_active,
            "kick_elapsed": player.kick_motion_elapsed, "kick_duration": player.kick_motion_duration, "kick_progress": player.kick_motion_progress,
            "kick_recovery": player.kick_recovery_timer, "ball_velocity": [match.ball.vel.x, match.ball.vel.y],
            "decision_timer": match.decision_timer, "pending": None if pending is None else pending.command.name}


# {
#   責務: [run_scenario: 一つのシナリオを新しい試合で実行して全操作後の観測を返します]
#   処理: [1: 接触解決と解放を記録用の差し替えにし; 2: 蹴る選手へボールを持たせ; 3: 操作を順に実行して観測]
#   引数: [home: HOMEチーム入力; away: AWAYチーム入力; scenario: シナリオ定義]
#   戻り値: [dict: 初期観測と各操作後の観測・解放記録]
# }
def run_scenario(home: dict, away: dict, scenario: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    released: list = []
    for name in ("_release_pass", "_release_shot", "_release_keeper_punt", "_release_clear"):
        setattr(match, name, lambda *args, _name=name: released.append(_name))
    match.is_offside_pass = lambda owner, target: bool(scenario.get("offside"))
    match.start_offside_free_kick = lambda owner, target: released.append("offside")
    for player in players.values():
        player.action_command, player.movement_command = PlayerCommand.HOLD_POSITION, PlayerCommand.IDLE
        player.technique_command = player.skill_command = PlayerCommand.IDLE
        player.action_timer = player.technique_timer = player.slide_timer = 0.0
        player.kick_motion_active = False
        player.command_target.update(0, 0)
    owner = players[scenario["owner"]]
    owner.stamina = scenario["ratio"] * owner.stamina_max
    owner.slide_timer = scenario.get("slide", 0.0)
    match.ball.owner = owner
    match.ball.vel.update(30, -20)
    match.pending_kick = None
    match.decision_timer = 0.0
    frames = []
    initial = snapshot(match, owner)
    for op in scenario["ops"]:
        result = apply_op(match, players, owner, op)
        frames.append({"result": result, "released": list(released), "state": snapshot(match, owner)})
        released.clear()
    return {"name": scenario["name"], "owner": scenario["owner"], "ratio": scenario["ratio"], "slide": scenario.get("slide", 0.0),
            "offside": bool(scenario.get("offside")), "ops": scenario["ops"], "initial": initial, "frames": frames}


# {
#   責務: [apply_op: 一つの操作をPythonの試合へ実行します]
#   処理: [1: begin/update/tick/give/issue/techniqueを分岐して実メソッドを呼ぶ]
#   引数: [match: 検証試合; players: IDから選手; owner: 蹴る選手; op: 操作定義]
#   戻り値: [bool|None: 受理結果のある操作だけ値を返す]
# }
def apply_op(match, players, owner, op: dict):
    kind = op["op"]
    if kind == "begin":
        target = players[op["target"]] if op.get("target") else None
        display = PlayerCommand[op["display"]] if op.get("display") else None
        return match.begin_kick(owner, PlayerCommand[op["command"]], target, op.get("point"), op.get("skill", 0.0), display)
    if kind == "update":
        match.update_pending_kick(op["dt"])
    elif kind == "tick":
        owner.tick_commands(op["dt"])
    elif kind == "give":
        match.ball.owner = players[op["to"]]
    elif kind == "issue":
        return owner.issue_action(PlayerCommand[op["command"]], None, op.get("duration"), op["force"])
    elif kind == "technique":
        owner.use_technique(PlayerCommand[op["command"]])
    return None


# {
#   責務: [outcome_cases: パス・シュートの結果分類と出力式を同一シードの連続抽選で参照化します]
#   処理: [1: 疲労段階×精度の格子でパス結果を抽選; 2: シュート結果を距離も変えて抽選; 3: キック出力を並べる]
#   引数: [home: HOMEチーム入力; away: AWAYチーム入力]
#   戻り値: [dict: 抽選の入力と結果]
# }
def outcome_cases(home: dict, away: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    owner = match.home.players[1]
    match.rng = random.Random(RNG_SEED)
    passes, shots = [], []
    for ratio in (1.0, 0.5, 0.1):
        owner.stamina = ratio * owner.stamina_max
        for accuracy in (0.0, 0.2, 0.4, 0.6, 0.8, 1.0):
            for _ in range(6):
                passes.append({"ratio": ratio, "accuracy": accuracy, "outcome": match.choose_pass_outcome(owner, accuracy)})
    for ratio in (1.0, 0.3):
        owner.stamina = ratio * owner.stamina_max
        for accuracy in (0.1, 0.5, 0.9):
            for distance in (80.0, 300.0, 900.0):
                for _ in range(5):
                    shots.append({"ratio": ratio, "accuracy": accuracy, "shooting": 1.0 - accuracy, "distance": distance,
                                  "outcome": match.choose_shot_outcome(owner, accuracy, 1.0 - accuracy, distance)})
    power = [{"power": p, "output": match_engine.kick_power_output(p)} for p in (-0.5, 0.0, 0.3, 0.7, 1.0, 1.5)]
    return {"seed": str(RNG_SEED), "passes": passes, "shots": shots, "power": power, "rng_next": match.rng.random()}


# {
#   責務: [write_kick_fixture: 全シナリオと結果分類を実行し参照値付きのfixtureを保存します]
#   処理: [1: 通常の試合入力を生成; 2: 予約キックと結果分類を実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_kick_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["kick"] = {"step": STEP, "cases": [run_scenario(home, away, s) for s in scenarios()], "outcomes": outcome_cases(home, away)}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
