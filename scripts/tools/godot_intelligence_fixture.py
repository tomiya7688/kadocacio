"""知性による判断差と攻撃の密集抑制の指標を、Python実装から参照値として作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match.intelligence_system import (
    choose_utility_action,
    strategic_possession_risk,
)
from scripts.match.match_engine import Match
from scripts.match.player_command import PlayerCommand
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/intelligence"
TRIALS = 12000
INTELLIGENCES = (0.0, 0.5, 1.0)
GAPS = (0.08, 0.20)
OWNER, ACTOR = "HOME:0", "HOME:9"
# 密集に使う味方（保持者・本人・GKを除く）。
MATES = tuple("HOME:" + str(number) for number in range(1, 9))


# {
#   責務: [choice_metrics: 僅差と明白な差の二択で、正解を選んだ回数を知性ごとに数えます]
#   処理: [1: 差と知性の組ごとに乱数seed 123を作り直す; 2: 指定回数だけ効用の選択を行い正解数を記録]
#   引数: []
#   戻り値: [list: {gap, intelligence, correct}の一覧]
# }
def choice_metrics() -> list[dict]:
    rows = []
    for gap in GAPS:
        for intelligence in INTELLIGENCES:
            rng = random.Random(123)
            choices = {"正解": 0.5 + gap, "不正解": 0.5}
            correct = sum(choose_utility_action(choices, intelligence, rng) == "正解" for _ in range(TRIALS))
            rows.append({"gap": gap, "intelligence": intelligence, "correct": correct})
    return rows


# {
#   責務: [risk_metrics: 自陣で圧力を受けた時の危険罰則を知性ごとに記録します]
#   処理: [1: 同じ状況でパス罰則とドリブル罰則を求める]
#   引数: []
#   戻り値: [list: {intelligence, args, penalty}の一覧]
# }
def risk_metrics() -> list[dict]:
    args = [0.12, 0.9, 0.35, 0.75]
    return [{"intelligence": value, "args": args, "penalty": list(strategic_possession_risk(value, *args))}
            for value in INTELLIGENCES]


# {
#   責務: [base_layout: 保持者・判断する選手・候補位置と、他の全員を離れた位置に置いた配置を作ります]
#   処理: [1: 味方は上端、相手は下端へ等間隔に置く; 2: 保持者を中央、判断する選手を保持者から離して置く]
#   引数: []
#   戻り値: [dict: 識別名から位置[x,y]]
# }
def base_layout() -> dict:
    layout = {}
    for side, y in (("HOME", FIELD.top + 20.0), ("AWAY", FIELD.bottom - 20.0)):
        layout.update({side + ":" + str(number): [FIELD.left + 40.0 + number * 90.0, y] for number in range(11)})
    layout[OWNER] = [float(FIELD.centerx), float(FIELD.centery)]
    layout[ACTOR] = [FIELD.centerx - 220.0, float(FIELD.centery)]
    return layout


# {
#   責務: [make_cases: 保持者付近の人数と候補位置の占有人数を変えた配置を作ります]
#   処理: [1: 保持者から165未満の味方を0..7人にする混雑の型; 2: 候補位置の近くの味方を0..2人にする占有の型を知性ごとに作る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    cases = []
    for intelligence in INTELLIGENCES:
        for crowd in range(8):
            layout = base_layout()
            # 半径は165未満で互いに重ならない値にします。
            for index, name in enumerate(MATES[:crowd]):
                layout[name] = [FIELD.centerx + (index - 3) * 30.0, FIELD.centery + 100.0]
            cases.append({"kind": "crowd", "intelligence": intelligence, "count": crowd, "positions": layout,
                          "target": [FIELD.centerx + 150.0, FIELD.centery - 150.0]})
        for claim in range(3):
            layout = base_layout()
            target = [FIELD.centerx + 150.0, FIELD.centery - 150.0]
            for index, name in enumerate(MATES[:claim]):
                layout[name] = [target[0] + 45.0 * (1 if index == 0 else -1), target[1] + 5.0]
            cases.append({"kind": "occupancy", "intelligence": intelligence, "count": claim, "positions": layout, "target": target})
    return cases


# {
#   責務: [run_case: 一つの配置を実エンジンに適用し、混雑・限界効用・押し離しを記録します]
#   処理: [1: 全選手の位置・目標・行動・知性・体力を揃える; 2: attacking_support_context・support_location_value・spread_attacking_targetを呼ぶ]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと期待値]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    for name, player in players.items():
        player.pos.update(*case["positions"][name])
        player.target.update(*case["positions"][name])
        player.action_command = PlayerCommand.HOLD_POSITION
        player.sent_off = False
        player.intelligence = case["intelligence"]
        player.stamina = player.stamina_max
    match.ball.owner = players[OWNER]
    match.possession_stagnation = 0.0
    match._support_context_cache = None
    actor, owner, target = players[ACTOR], players[OWNER], type(match.ball.pos)(case["target"])
    rank, congestion = match.attacking_support_context(actor, owner)
    value, occupancy = match.support_location_value(actor, owner, target)
    # 混雑による広がりは、順位2（レーンへ寄せる側）で、押し離しの相手がいない状態で測ります。
    lane = match.spread_attacking_target(actor, owner, target, 2, congestion)
    # 押し離しは、レーン移動の無い順位1で、候補位置の40横にいる味方との間隔から測ります。
    players[MATES[-1]].pos.update(target.x + 40.0, target.y)
    pushed = match.spread_attacking_target(actor, owner, target, 1, congestion)
    expected = {"rank": rank, "congestion": congestion, "value": value, "occupancy": occupancy,
                "lane": [lane.x, lane.y], "widening": lane.distance_to(target),
                "pushed": [pushed.x, pushed.y], "push": pushed.distance_to(target)}
    return {**case, "owner": OWNER, "actor": ACTOR, "pusher": MATES[-1], "expected": expected}


# {
#   責務: [write_intelligence_fixture: 指標の参照値をfixtureの"intelligence"キーへ保存します]
#   処理: [1: 通常の試合入力を生成; 2: 判断差・危険罰則・配置の指標を作る; 3: 原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_intelligence_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["intelligence"] = {"trials": TRIALS, "choices": choice_metrics(), "risks": risk_metrics(),
                                    "cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
