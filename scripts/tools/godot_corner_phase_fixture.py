"""コーナー局面の生成（arrange_corner_players）・残り秒の進行・反撃先の選択をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match.match_engine import Match
from scripts.match.player_style_system import combined_preference
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/corner_phase"
TACTICS = ("ULTRA_ATTACK", "ATTACK", "BALANCE", "DEFEND", "ULTRA_DEFEND", "RANDOM", "RANDOM", "UNKNOWN")
LEVELS = (0.0, 0.2, 0.5, 0.5, 0.8, 1.0)


# {
#   責務: [make_cases: コーナー局面の条件を乱数で振ります]
#   処理: [1: 攻撃側・両チームの戦術（RANDOMを含む）・キッカーの有無・退場者を振る; 2: 選手ごとに空中戦・守備・反撃の能力（同値を多めに混ぜ安定順を確認）・疲労・位置を振る; 3: 反撃先の蹴り手・残り秒・刻み幅を振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    rng = random.Random(128)
    cases = []
    for index in range(150):
        names = [side + ":" + str(number) for side in ("HOME", "AWAY") for number in range(11)]
        players = {}
        for name in names:
            level = (lambda: rng.choice(LEVELS) if rng.random() < 0.5 else rng.random())
            players[name] = {
                "heading": level(), "jump": level(), "poaching": level(), "blocking": level(), "interception": level(),
                "intelligence": rng.random(), "passing": rng.random(), "dash": rng.random(),
                "stamina_ratio": rng.choice([1.0, 1.0, 0.6, 0.1]), "sent_off": rng.random() < (0.35 if index % 5 == 0 else 0.06),
                "pos": [rng.uniform(FIELD.left + 20, FIELD.right - 20), rng.uniform(FIELD.top + 20, FIELD.bottom - 20)],
            }
        cases.append({
            "seed": 8000 + index, "attacking": "HOME" if index % 2 == 0 else "AWAY",
            "home_tactic": rng.choice(TACTICS), "away_tactic": rng.choice(TACTICS),
            "taker": rng.choice([None, None] + names), "players": players,
            "owner": rng.choice(names), "timer": rng.choice([0.0, 0.4, 3.0, 9.0]),
            "ticks": [rng.choice([0.05, 0.05, 0.2, 1.0, 4.0]) for _ in range(rng.randint(1, 6))],
        })
    return cases


# {
#   責務: [setup: 戦術・選手の能力・疲労・退場・位置をケースどおりに設定します]
#   処理: [1: 両チームの戦術を設定; 2: 選手ごとに能力（行動傾向は能力と型から合成）・体力・退場・位置を設定]
#   引数: [match: 検証試合; players: 名前から選手; case: ケース]
#   戻り値: [void]
# }
def setup(match, players: dict, case: dict) -> None:
    match.home.tactic, match.away.tactic = case["home_tactic"], case["away_tactic"]
    for name, player in players.items():
        spec = case["players"][name]
        player.heading_judgment, player.jump_height = spec["heading"], spec["jump"]
        player.goal_poaching = combined_preference(player.player_type, "goal_poaching", spec["poaching"])
        player.shot_blocking = combined_preference(player.player_type, "shot_blocking", spec["blocking"])
        player.interception = combined_preference(player.player_type, "interception", spec["interception"])
        player.intelligence, player.passing_technique, player.dash_speed = spec["intelligence"], spec["passing"], spec["dash"]
        player.stamina = spec["stamina_ratio"] * player.stamina_max
        player.sent_off = spec["sent_off"]
        player.pos.update(spec["pos"])


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、局面生成・反撃先・残り秒の進行・初期化の観測を返します]
#   処理: [1: 設定後にset_piece_targetsを空にしキッカーを設定してarrange_corner_playersを直接呼ぶ; 2: 選手群・人数・目標位置・乱数位置を記録; 3: 残り秒を設定して反撃先を選ぶ; 4: 残り秒を刻みごとに減らして記録; 5: 初期化後の状態を記録]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    ids = {id(p): name for name, p in players.items()}
    setup(match, players, case)
    attacking = match.home if case["attacking"] == "HOME" else match.away
    match.restart_taker = players[case["taker"]] if case["taker"] else None
    match.set_piece_targets = {}
    match.rng = random.Random(case["seed"])
    match.home.rng = match.away.rng = match.rng
    match.arrange_corner_players(attacking)

    def names(group):
        return [ids[id(p)] for p in group]

    def corner_state():
        return {"attackers": names(match.corner_attackers), "defenders": names(match.corner_defenders),
                "counter_players": names(match.corner_counter_players), "phase_timer": match.corner_phase_timer,
                "attacking": None if match.corner_attacking_team is None else ("HOME" if match.corner_attacking_team is match.home else "AWAY"),
                "defending": None if match.corner_defending_team is None else ("HOME" if match.corner_defending_team is match.home else "AWAY")}

    arranged = {**corner_state(), "targets": {ids[id(p)]: [v.x, v.y] for p, v in match.set_piece_targets.items()},
                "attack_amount": len(match.corner_attackers), "defend_amount": len(match.corner_defenders),
                "rng_next": match.rng.random()}
    match.rng = random.Random(case["seed"] + 1)
    match.home.rng = match.away.rng = match.rng
    match.corner_phase_timer = case["timer"]
    owner = players[case["owner"]]
    target = match.choose_corner_counter_target(owner)
    counter = {"target": None if target is None else ids[id(target)], "rng_next": match.rng.random()}
    ticks = []
    for dt in case["ticks"]:
        # update_stepのコーナー残り秒の減算と同じ式（5656〜5659行）。update_step全体は他の処理を含むため直接は呼ばない。
        if match.corner_phase_timer > 0.0:
            match.corner_phase_timer = max(0.0, match.corner_phase_timer - dt)
            if match.corner_phase_timer <= 0.0:
                match.clear_corner_context()
        ticks.append(corner_state())
    match.clear_corner_context()
    return {**case, "arranged": arranged, "counter": counter, "tick_states": ticks, "cleared": corner_state(),
            "targets_after_clear": len(match.set_piece_targets)}


# {
#   責務: [write_corner_phase_fixture: 全ケースを実行し、fixtureの"corner_phase"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力を生成; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_corner_phase_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["corner_phase"] = {"cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
