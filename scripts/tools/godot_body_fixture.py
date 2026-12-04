"""身体能力計算（スタミナ・ジャンプ・フィジカル）のPython参照値をGodot照合用JSONへ書き出す。"""

import argparse
import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.match import jump_system, physical_system, stamina_system
from scripts.match.player_command import PlayerCommand

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/body_rules"
ABILITIES = (0.0, 0.1, 0.25, 0.5, 0.75, 1.0, 1.3, -0.2)
RATIOS = (0.0, 0.05, 1 / 6, 0.2, 1 / 4, 0.3, 1 / 3, 0.45, 0.5, 0.8, 1.0, 1.4)


# {
#   責務: [build_cases: 純粋な身体計算の入力と、Python実装の戻り値を並べた参照を作ります]
#   処理: [1: 全コマンドの消費量を列挙; 2: 能力値と残量比の格子で計算; 3: 乱数を使うジャンプ・ヘディングは種別ごとの同一シードで実行]
#   引数: []
#   戻り値: [dict: 照合先が読む参照値。ファイルや試合状態は変更しません]
# }
def build_cases() -> dict:
    # 数値は丸めず、Godot側で許容差付きに比較します。
    commands = {c.name: {"drain": stamina_system.command_stamina_drain(c, c), "cost": stamina_system.command_stamina_cost(c)}
                for c in PlayerCommand}
    recovery = sorted(c.name for c in stamina_system.RECOVERY_ACTIONS)
    grid = []
    for a in ABILITIES:
        grid.append({"a": a, "capacity": stamina_system.stamina_capacity(a), "recovery": stamina_system.stamina_recovery_rate(a),
                     "height": jump_system.maximum_jump_height(a), "apex": jump_system.jump_apex_time(a),
                     "quality": jump_system.jump_prediction_quality(a, 1.0 - a),
                     "scales": list(jump_system.prediction_error_scales(a, 1.3)),
                     "protection": physical_system.dribble_protection(a, 1.0 - a),
                     "venue": {r: physical_system.venue_ability_factor(r, a) for r in ("HOME", "AWAY", "NEUTRAL")},
                     "heading_sigma": jump_system.heading_error_sigma(a, 240.0, 1.1)})
    fatigue = [{"r": r, "a": a, "base": stamina_system.base_fatigue_multiplier(r), "multiplier": stamina_system.fatigue_multiplier(r, a),
                "error": stamina_system.fatigue_error_multiplier(r, a)} for r in RATIOS for a in (0.0, 0.5, 1.0)]
    contacts = [{"c": c, "p": p, "s": s, "d": d, "strength": physical_system.collision_strength(c, p, s, d)}
                for c in (0.0, 0.5, 1.0) for p in (0.0, 1.0) for s in (-5.0, 100.0, 300.0) for d in (0.0, 1.0)]
    fouls = [{"safe": sf, "danger": dg, "p": p, "chance": physical_system.foul_chance(sf, dg, p)}
             for sf in (0.0, 0.5, 1.0) for dg in (0.0, 0.8, 1.5, 2.0) for p in (0.0, 1.0)]
    knock = [{"w": w, "l": lo, "v": v, "value": physical_system.collision_knockback(w, lo, v)}
             for w in (0.1, 1.0, 5.0) for lo in (0.0, 0.5, 2.0) for v in (-1.0, 100.0, 400.0)]
    # 乱数順を揃える対象は、固定シードで連続して消費します。
    rng = random.Random("body-rules")
    random_cases = []
    for _ in range(40):
        args = [rng.uniform(-5.0, 120.0), rng.random(), rng.random(), rng.random(), rng.uniform(0.0, 2.0)]
        random_cases.append({"jump_args": args})
    run = []
    replay = random.Random(20260101)
    for case in random_cases:
        h, t = jump_system.execute_jump_plan(*case["jump_args"], replay)
        speed = jump_system.heading_ball_speed(case["jump_args"][1], case["jump_args"][2], 180.0, replay)
        card = physical_system.choose_card(case["jump_args"][3], case["jump_args"][4], replay)
        run.append({"jump": [h, t], "heading": speed, "card": card})
    return {"commands": commands, "recovery": recovery, "grid": grid, "fatigue": fatigue, "contacts": contacts,
            "fouls": fouls, "knock": knock, "random": random_cases, "random_seed": "20260101", "random_expected": run}


# {
#   責務: [write_body_fixture: 参照値をJSONファイルへ保存します]
#   処理: [1: 出力先を作成; 2: 参照値を書込み]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [Path: 書き出したfixtureの場所]
# }
def write_body_fixture(output: Path = DEFAULT_OUTPUT) -> Path:
    output.mkdir(parents=True, exist_ok=True)
    path = output / "body_rules.json"
    path.write_text(json.dumps(build_cases(), ensure_ascii=False, allow_nan=False), encoding="utf-8")
    return path


# {
#   責務: [main: 身体計算参照の生成CLIを提供します]
#   処理: [1: 出力先を解析; 2: 生成して場所を表示]
#   引数: []
#   戻り値: [int: 正常終了は0]
# }
def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    print(write_body_fixture(parser.parse_args().output))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
