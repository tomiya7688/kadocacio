"""選手の身体状態（スタミナ・ジャンプ・転倒・弾き飛ばし）をPython実装で動かし、操作列ごとの参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.simulation_geometry import Vec2
from scripts.match.match_engine import Match
from scripts.match.player_command import PlayerCommand
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/body_state"
PLAYERS = ("HOME:1", "AWAY:3")
STEP = 0.05


# {
#   責務: [scenarios: 身体状態を動かす操作列を定義します]
#   処理: [1: 消費と回復; 2: 温存とゼロスタミナ; 3: ジャンプと着地転倒; 4: 弾き飛ばしとタイマー; 5: 会場補正の順に並べる]
#   引数: []
#   戻り値: [list: 名前と操作の列。乱数は使いません]
# }
def scenarios() -> list[dict]:
    def repeat(op: dict, count: int) -> list[dict]:
        return [dict(op) for _ in range(count)]

    step = {"dt": STEP}
    drain = [{"op": "set", "ratio": 1.0, "action": "DRIBBLE", "movement": "DASH"}] + repeat({"op": "stamina", **step}, 60)
    drain += [{"op": "set", "action": "HOLD_POSITION", "movement": "IDLE"}] + repeat({"op": "stamina", **step}, 60)
    drain += [{"op": "set", "movement": "WALK"}] + repeat({"op": "stamina", **step}, 20)
    drain += [{"op": "set", "relax": 1.0}] + repeat({"op": "stamina", **step}, 10)
    drain += [{"op": "set", "ratio": 0.6, "relax": 0.0, "dynamo": 1.0, "action": "DRIBBLE", "movement": "IDLE"}]
    drain += repeat({"op": "stamina", **step}, 10)
    conserve = [{"op": "set", "ratio": r, "action": "HOLD_POSITION", "movement": "IDLE"} for r in (1.0, 0.5, 0.3, 0.2, 0.1, 0.06, 0.04, 0.01, 0.0)]
    conserve += [{"op": "set", "ratio": 0.03}, {"op": "movement", "command": "DASH"}, {"op": "movement", "command": "DASH", "emergency": True},
                 {"op": "set", "ratio": 0.0}, {"op": "movement", "command": "DASH", "emergency": True},
                 {"op": "spend", "command": "SHOOT", "scale": 1.0}, {"op": "set", "ratio": 1.0},
                 {"op": "spend", "command": "SLIDE_TACKLE", "scale": 1.0}, {"op": "spend", "command": "SHOOT", "scale": 2.0},
                 {"op": "spend", "command": "SLIDE_TACKLE", "scale": 100.0}]
    jump = [{"op": "set", "ratio": 1.0}, {"op": "jump", "height": 60.0}] + repeat({"op": "vertical", **step}, 30)
    jump += [{"op": "jump", "height": 40.0}] + repeat({"op": "vertical", **step}, 12)
    jump += [{"op": "set", "ratio": 0.2}, {"op": "jump", "height": 80.0}, {"op": "set", "fall_after_landing": True}]
    jump += repeat({"op": "vertical", **step}, 30) + repeat({"op": "tick", **step}, 20)
    knock = [{"op": "set", "ratio": 0.9, "action": "PRESS", "movement": "DASH", "collision_cooldown": 0.3, "slide_timer": 0.12,
              "heading_motion": "STANDING", "heading_motion_timer": 0.1}, {"op": "knockback", "dir": [0.6, 0.8], "speed": 30.0}]
    knock += repeat({"op": "tick", **step}, 12) + [{"op": "knockback", "dir": [-1.0, 0.0], "speed": 120.0}] + repeat({"op": "tick", **step}, 12)
    timed = [{"op": "set", "technique": "SLIDE_TACKLE", "technique_timer": 0.3, "skill": "SKILL_PIVOT_KEEP", "skill_timer": 0.12}]
    timed += repeat({"op": "tick", **step}, 8)
    venue = [{"op": "set", "ratio": 0.5, "venue": v, "steel": s} for v in ("HOME", "AWAY", "NEUTRAL") for s in (0.0, 1.0)]
    return [{"name": "drain_and_recover", "ops": drain}, {"name": "conserve_and_zero", "ops": conserve},
            {"name": "jump_and_fall", "ops": jump}, {"name": "knockback_and_timers", "ops": knock}, {"name": "venue", "ops": venue}, {"name": "timed_commands", "ops": timed}]


# {
#   責務: [snapshot: 一人の選手の観測値をJSON値へ写します]
#   処理: [1: スタミナ・倍率・可否・垂直・転倒・弾き飛ばし・タイマーを読む]
#   引数: [player: Pythonの選手]
#   戻り値: [dict: 比較用の値]
# }
def snapshot(player) -> dict:
    return {"stamina": player.stamina, "fatigue": player.fatigue_factor, "error": player.fatigue_error_factor, "effective": player.effective_stat(0.7),
            "intelligence": player.effective_intelligence, "mistake": player.mistake_error_factor, "conserve": player.should_conserve_stamina(),
            "conservation": player.stamina_conservation, "dash": player.can_dash(), "dash_emergency": player.can_dash(PlayerCommand.SAVE),
            "intense": player.can_use_intense_action(), "z": player.z, "vertical_speed": player.vertical_speed, "jump_cooldown": player.jump_cooldown,
            "ascending": player.jump_ascending, "fallen_timer": player.fallen_timer, "heading_motion": player.heading_motion,
            "knockback_timer": player.knockback_timer, "knockback_velocity": [player.knockback_velocity.x, player.knockback_velocity.y],
            "collision_cooldown": player.collision_cooldown, "action": player.action_command.name, "movement": player.movement_command.name,
            "action_timer": player.action_timer, "technique": player.technique_command.name,
            "skill": player.skill_command.name, "technique_timer": player.technique_timer, "skill_timer": player.skill_timer}


# {
#   責務: [apply_set: 状態の直接設定をPython選手へ適用します]
#   処理: [1: 比率はスタミナへ換算; 2: コマンド名は列挙値へ; 3: 別名キーは実属性へ写して代入]
#   引数: [player: 選手; op: 設定を含む操作]
#   戻り値: [None: 選手を更新します]
# }
def apply_set(player, op: dict) -> None:
    aliases = {"relax": "relax_timer", "dynamo": "toughness_dynamo_timer", "steel": "steel_heart_timer", "venue": "venue_role"}
    for key, value in op.items():
        if key in ("technique", "skill"):
            setattr(player, key + "_command", PlayerCommand[value])
        elif key == "ratio":
            player.stamina = value * player.stamina_max
        elif key in ("action", "movement"):
            setattr(player, key + "_command", PlayerCommand[value])
        elif key != "op":
            setattr(player, aliases.get(key, key), value)


# {
#   責務: [apply_op: 一つの操作をPython選手へ実行します]
#   処理: [1: 操作名から実メソッドを呼ぶ; 2: tickはタイマーと垂直運動を進める]
#   引数: [player: 選手; op: 操作定義]
#   戻り値: [None: 選手を更新します]
# }
def apply_op(player, op: dict) -> None:
    calls = {
        "set": lambda: apply_set(player, op),
        "stamina": lambda: player.update_stamina(op["dt"]),
        "spend": lambda: player.spend_stamina(PlayerCommand[op["command"]], op["scale"]),
        "movement": lambda: player.set_movement(PlayerCommand[op["command"]], emergency=op.get("emergency", False)),
        "jump": lambda: player.jump(op["height"]),
        "vertical": lambda: player.update_vertical(op["dt"]),
        "knockback": lambda: player.start_knockback(Vec2(*op["dir"]), op["speed"]),
        "tick": lambda: (player.tick_commands(op["dt"]), player.update_vertical(op["dt"])),
    }
    calls[op["op"]]()


# {
#   責務: [write_body_state_fixture: 操作列を実行して参照値付きのfixtureを保存します]
#   処理: [1: 通常の試合入力を生成; 2: 選手ごとに新しい試合で全操作を実行し各操作後の値を記録; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_body_state_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        results = []
        for scenario in scenarios():
            for identity in PLAYERS:
                match = Match(home, away, "NEUTRAL", seed=41)
                match.start_new()
                side, index = identity.split(":")
                team = match.home if side == "HOME" else match.away
                player = team.players[int(index)]
                team.rng = random.Random(20260101)
                initial = snapshot(player)
                frames = []
                for op in scenario["ops"]:
                    apply_op(player, op)
                    frames.append(snapshot(player))
                results.append({"name": scenario["name"], "player": identity, "ops": scenario["ops"], "initial": initial, "frames": frames})
        document["body_state"] = {"seed": "20260101", "cases": results}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
