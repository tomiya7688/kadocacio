"""選手同士の接触（重なり解消・タックル弾き飛ばし・再接触禁止）をPython実装で動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD
from scripts.match.match_engine import Match
from scripts.match.player_command import PlayerCommand
from scripts.match.skill_system import STABLE_CORE
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/player_contact"
STEP = 0.05
BALL_HEIGHT = 5.0
RNG_SEED = 20260102
RESIST_SEED = 20260103
RESIST_CASES = 120
# 体幹の分岐を通る種: 耐える成功（20260134）、発動の成功判定で外れる（20260101）。
SEED_RESIST = 20260134
SEED_ROLL_FAILED = 20260101
TURNOVER = "奪取カウンター"
# 奪取の分岐を通る種: 発動成功（20260107）と発動の成功判定での失敗（20260145）は実Pythonで確認した値です。
SEED_TURNOVER_OK = 20260107
SEED_TURNOVER_FAIL = 20260145


# {
#   責務: [place: 位置・速度・行動・退場を一人分の指定にまとめます]
#   処理: [1: 値を辞書へ詰める]
#   引数: [identity: 試合内ID; x: 横位置; y: 縦位置; vx: 横速度; vy: 縦速度; action: 行動名; technique: 技のコマンド名; sent_off: 退場か; skill: 技能のコマンド名（IDLEなら未発動）]
#   戻り値: [dict: 配置指定]
# }
def place(identity, x, y, vx=0.0, vy=0.0, action="HOLD_POSITION", technique="IDLE", sent_off=False, skill="IDLE") -> dict:
    return {"id": identity, "pos": [x, y], "vel": [vx, vy], "action": action, "technique": technique, "sent_off": sent_off, "skill": skill}


# {
#   責務: [scenarios: 接触の代表条件を段階（配置と刻み数）で列挙します]
#   処理: [1: 通常接触・タックル・低速・同一チーム・退場・競技場端・技のタックル・同位置・再接触を並べる]
#   引数: []
#   戻り値: [list: 名前と段階の列]
# }
def scenarios() -> list[dict]:
    cx, cy = 1100.0, 600.0
    tackle = [place("HOME:1", cx, cy, 120, 0, "TACKLE"), place("AWAY:2", cx + 8, cy + 2, -50, 0)]
    # 両チームの選手が不動の体幹を持つ場合（どちらが敗者でも耐え判定を通す）。
    held_both = {"HOME:1": [STABLE_CORE], "AWAY:2": [STABLE_CORE]}
    return [
        {"name": "no_tackle_separates", "owner": None, "ball": [cx, cy], "phases": [
            {"players": [place("HOME:1", cx, cy, 60, 0), place("AWAY:2", cx + 6, cy, -60, 0)], "steps": 20}]},
        {"name": "tackle_knockback_release", "owner": "AWAY:2", "ball": [cx + 8, cy + 2], "phases": [
            {"players": tackle, "steps": 30},
            {"players": [place("HOME:1", cx, cy, 120, 0, "TACKLE"), place("AWAY:2", cx + 8, cy + 2, -50, 0)], "steps": 30}]},
        {"name": "slow_tackle_ignored", "owner": "AWAY:2", "ball": [cx + 8, cy], "phases": [
            {"players": [place("HOME:1", cx, cy, 6, 0, "TACKLE"), place("AWAY:2", cx + 8, cy, -4, 0)], "steps": 10}]},
        {"name": "same_team", "owner": None, "ball": [cx, cy], "phases": [
            {"players": [place("HOME:1", cx, cy, 90, 0, "TACKLE"), place("HOME:2", cx + 6, cy, -90, 0)], "steps": 10}]},
        {"name": "sent_off_skipped", "owner": None, "ball": [cx, cy], "phases": [
            {"players": [place("HOME:1", cx, cy, 90, 0, "TACKLE"), place("AWAY:2", cx + 6, cy, -90, 0, sent_off=True)], "steps": 10}]},
        {"name": "edge_clamp", "owner": "AWAY:2", "ball": [FIELD.left + 8, cy], "phases": [
            {"players": [place("HOME:1", FIELD.left + 4, cy, -140, 0, "SLIDE_TACKLE"), place("AWAY:2", FIELD.left + 11, cy + 2, 30, 0)], "steps": 12}]},
        {"name": "technique_tackle_no_owner", "owner": None, "ball": [cx + 40, cy + 30], "phases": [
            {"players": [place("HOME:1", cx, cy, 130, 0, "PRESS", "SLIDE_TACKLE"), place("AWAY:2", cx + 9, cy + 1, -40, 10)], "steps": 12}]},
        {"name": "stable_core_held_both", "owner": "AWAY:2", "ball": [cx + 8, cy + 2], "held": held_both,
         "phases": [{"players": tackle, "steps": 30}]},
        {"name": "stable_core_resists", "owner": "AWAY:2", "ball": [cx + 8, cy + 2], "held": held_both,
         "seed": SEED_RESIST, "phases": [{"players": tackle, "steps": 30}]},
        {"name": "stable_core_roll_failed", "owner": "AWAY:2", "ball": [cx + 8, cy + 2], "held": held_both,
         "seed": SEED_ROLL_FAILED, "phases": [{"players": tackle, "steps": 30}]},
        {"name": "stable_core_busy_skill", "owner": "AWAY:2", "ball": [cx + 8, cy + 2], "held": held_both,
         "phases": [{"players": [place("HOME:1", cx, cy, 120, 0, "TACKLE", skill="SKILL_SPIN_TURN"),
                                 place("AWAY:2", cx + 8, cy + 2, -50, 0, skill="SKILL_SPIN_TURN")], "steps": 30}]},
        {"name": "coincident", "owner": "HOME:1", "ball": [cx, cy], "phases": [
            {"players": [place("HOME:1", cx, cy, 0, 0), place("AWAY:2", cx, cy, 80, 0, "TACKLE")], "steps": 12}]},
        {"name": "both_tackling_ball_far", "owner": "AWAY:2", "ball": [cx, cy], "phases": [
            {"players": [place("HOME:1", cx + 3, cy, 110, 5, "TACKLE"), place("AWAY:2", cx + 11, cy, -70, 0, "SLIDE_TACKLE")], "steps": 14}]},
    ]


# {
#   責務: [resist_scenarios: 不動の体幹で耐える判定を実際に動かす接触の条件を乱数で列挙します]
#   処理: [1: 両選手の持ち技・忙しさ・体力と乱数シードを振る; 2: 敗者が決まる程度の相対速度でタックルさせる; 3: 耐える・耐えない両方が出る条件を並べる]
#   引数: []
#   戻り値: [list: 耐える判定の条件付きシナリオ（held は両選手の持ち技、resist は耐える条件）]
# }
def resist_scenarios() -> list[dict]:
    rng = random.Random(RESIST_SEED)
    cx, cy = 1100.0, 600.0
    cases = []
    for index in range(RESIST_CASES):
        held = [STABLE_CORE] if rng.random() < 0.8 else []
        home_speed = rng.uniform(60.0, 130.0)
        away_speed = rng.uniform(10.0, 60.0)
        busy = rng.random() < 0.1
        ratio = rng.choice([1.0, 1.0, 0.3])
        # 忙しい条件は技を出している状態として段階の配置に含めます（段階の適用で上書きされるため）。
        skill = "SKILL_SPIN_TURN" if busy else "IDLE"
        cases.append({"name": f"stable_core_{index}", "owner": None, "ball": [cx, cy],
                      "held": {"HOME:1": held, "AWAY:2": held}, "phases": [
            {"players": [place("HOME:1", cx, cy, home_speed, 0, "TACKLE", skill=skill),
                         place("AWAY:2", cx + 8, cy + 2, -away_speed, 0, skill=skill)], "steps": 6}],
            "resist": {"seed": 7000 + index, "held": held, "busy": busy, "ratio": ratio}})
    return cases


# {
#   責務: [skill_view: 一人の技能状態（コマンド・持続・スタミナ・再使用待ち）を写します]
#   処理: [1: コマンドと持続・スタミナを写す; 2: 再使用待ちと検討待ちの辞書を複製する]
#   引数: [player: 選手]
#   戻り値: [dict: 比較用の技能状態]
# }
def skill_view(player) -> dict:
    return {"command": player.skill_command.name, "timer": player.skill_timer, "stamina": player.stamina,
            "cooldowns": dict(player.skill_cooldowns), "consider": dict(player.skill_consider_cooldowns)}


# {
#   責務: [skill_counts_view: 試合全体の技能の試み・失敗・発動の集計を写します]
#   処理: [1: 三つの集計を複製する]
#   引数: [match: 検証試合]
#   戻り値: [dict: 比較用の集計]
# }
def skill_counts_view(match) -> dict:
    return {"attempt": dict(match.skill_attempt_counts), "failure": dict(match.skill_failure_counts),
            "activation": dict(match.skill_activation_counts)}


# {
#   責務: [snapshot: 関係する選手・ボール・接触記録・技能の観測値を写します]
#   処理: [1: 選手ごとに位置・弾き飛ばし・技能の状態; 2: ボールの所有・位置・飛行; 3: 衝突数と接触記録を識別名で整理; 4: 試合全体の技能集計を写す]
#   引数: [match: 検証試合; names: 関係する選手ID; players: IDから選手; ids: 選手参照からIDへの対応]
#   戻り値: [dict: 比較用の値]
# }
def snapshot(match, names, players, ids) -> dict:
    ball = match.ball
    return {"players": {name: {"pos": [players[name].pos.x, players[name].pos.y], "knockback_timer": players[name].knockback_timer,
                               "knockback_velocity": [players[name].knockback_velocity.x, players[name].knockback_velocity.y],
                               "action": players[name].action_command.name, "action_timer": players[name].action_timer,
                               "skill": skill_view(players[name])} for name in names},
            "skill_counts": skill_counts_view(match),
            "ball": {"owner": ids.get(id(ball.owner)), "position": [ball.pos.x, ball.pos.y, ball.z], "velocity": [ball.vel.x, ball.vel.y, ball.vertical_speed],
                     "pickup_lock": ball.pickup_lock, "flight_type": ball.flight_type, "recovery_timer": ball.recovery_timer,
                     "recovery_team": None if ball.recovery_team is None else ("HOME" if ball.recovery_team is match.home else "AWAY")},
            "count": match.physical_collision_count,
            "contacts": sorted("|".join(sorted(ids[i] for i in pair)) for pair in match.knockback_contacts),
            "cooldowns": {"|".join(sorted(ids[i] for i in pair)): value for pair, value in match.knockback_pair_cooldowns.items()}}


# {
#   責務: [turnover_cases: 所有が相手から移った時の奪取カウンターの代表条件を列挙します]
#   処理: [1: 相手から保有者・未保有者・味方間・前の保有者なしを並べる; 2: 発動成功と判定失敗の乱数種を固定する]
#   引数: []
#   戻り値: [list: 名前・前の保有者（なしはNone）・新しい保有者・保有技能・乱数種の辞書の列]
# }
def turnover_cases() -> list[dict]:
    return [
        {"name": "turnover_activates", "previous": "AWAY:2", "new": "HOME:1", "held": [TURNOVER], "seed": SEED_TURNOVER_OK},
        {"name": "turnover_roll_failed", "previous": "AWAY:2", "new": "HOME:1", "held": [TURNOVER],
         "seed": SEED_TURNOVER_FAIL},
        {"name": "turnover_not_held", "previous": "AWAY:2", "new": "HOME:1", "held": [], "seed": RNG_SEED},
        {"name": "turnover_same_team", "previous": "HOME:2", "new": "HOME:1", "held": [TURNOVER], "seed": RNG_SEED},
        {"name": "turnover_no_previous", "previous": None, "new": "HOME:1", "held": [TURNOVER], "seed": RNG_SEED},
    ]


# {
#   責務: [turnover_snapshot: 所有変更後の奪取カウンター関連の観測値を写します]
#   処理: [1: 所有者とカウンター残り秒を球団の側で写す; 2: 関係する二人の自信と技能状態を写す; 3: 技能集計と判断待ちを写す]
#   引数: [match: 検証試合; players: IDから選手; ids: 選手参照からIDへの対応; names: 関係する選手ID]
#   戻り値: [dict: 比較用の値]
# }
def turnover_snapshot(match, players, ids, names) -> dict:
    new_side = {"HOME": match.home, "AWAY": match.away}
    return {"owner": ids.get(id(match.ball.owner)),
            "counterattack": {side: match.counterattack_timer[team] for side, team in new_side.items()},
            "confidence": {name: players[name].confidence for name in names},
            "skill": {name: skill_view(players[name]) for name in names},
            "skill_counts": skill_counts_view(match),
            "decision_timer": match.decision_timer}


# {
#   責務: [run_turnover: 一つの所有変更を新しい試合で実行し、前後の観測を返します]
#   処理: [1: 前の保有者を通常の所有変更で置く; 2: 乱数と技能集計を固定して新しい保有者へ変更; 3: 変更前後を写す]
#   引数: [home: HOMEチーム入力; away: AWAYチーム入力; case: 奪取ケース]
#   戻り値: [dict: ケース名と変更前後の観測・乱数の次の値]
# }
def run_turnover(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away))
               for i, p in enumerate(team.players)}
    ids = {id(p): name for name, p in players.items()}
    for player in players.values():
        player.skills = frozenset()
        player.skill_cooldowns = {}
        player.skill_consider_cooldowns = {}
        player._active_skill_cooldowns.clear()
        player._active_skill_consider_cooldowns.clear()
    players[case["new"]].skills = frozenset(case["held"])
    match.ball.owner = match.ball.last_touch = match.ball.intended = None
    if case["previous"] is not None:
        match.change_owner(players[case["previous"]], (8, -3))
    # 前の保有者を置いた乱数・集計は除き、新しい保有者への変更だけを比べます。
    match.rng = random.Random(case["seed"])
    match.skill_attempt_counts, match.skill_failure_counts, match.skill_activation_counts = {}, {}, {}
    match.counterattack_timer = {match.home: 0.0, match.away: 0.0}
    # 前の保有者の設定で進んだ判断待ちも0へ戻し、変更で決まる値だけを比べます。
    match.decision_timer = 0.0
    names = sorted({case["new"]} | ({case["previous"]} if case["previous"] is not None else set()))
    before = turnover_snapshot(match, players, ids, names)
    match.change_owner(players[case["new"]], (8, -3))
    after = turnover_snapshot(match, players, ids, names)
    return {"name": case["name"], "previous": case["previous"], "new": case["new"], "held": case["held"],
            "seed": str(case["seed"]),
            "before": before, "after": after, "rng_next": match.rng.random()}


# {
#   責務: [run_scenario: 一つのシナリオを新しい試合で実行して全刻みの観測を返します]
#   処理: [1: 全選手を遠くへ離して配置; 2: ボール所有を設定; 3: 耐える条件があれば両選手の持ち技・忙しさ・体力と乱数を設定（無ければ耐えない固定）; 4: 段階ごとに指定配置を適用し、再接触禁止の減算と接触解決を刻みごとに実行; 5: 耐える条件では発動の状態と集計を添える]
#   引数: [home: HOMEチーム入力; away: AWAYチーム入力; scenario: シナリオ定義]
#   戻り値: [dict: 初期配置と各刻み後の観測（耐える条件のみ resist_input と resist を含む）]
# }
def run_scenario(home: dict, away: dict, scenario: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    resist = scenario.get("resist")
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away))
               for i, p in enumerate(team.players)}
    ids = {id(p): name for name, p in players.items()}
    held = scenario.get("held", {})
    for index, player in enumerate(players.values()):
        player.pos.update(FIELD.left + 100 + (index % 12) * 150, FIELD.top + 1150 + (index // 12) * 120)
        player.motion_velocity.update(0, 0)
        player.sent_off = False
        player.action_command = PlayerCommand.HOLD_POSITION
        player.technique_command = PlayerCommand.IDLE
        player.skill_command = PlayerCommand.IDLE
        player.action_timer = 0.0
        # 技能は試合開始時に持たせず、シナリオで指定した選手だけに保有させます。
        player.skills = frozenset(held.get(ids[id(player)], []))
        player.skill_timer = 0.0
        player.skill_cooldowns = {}
        player.skill_consider_cooldowns = {}
        player._active_skill_cooldowns.clear()
        player._active_skill_consider_cooldowns.clear()
    match.skill_attempt_counts, match.skill_failure_counts, match.skill_activation_counts = {}, {}, {}
    ball = match.ball
    ball.owner = ball.last_touch = ball.intended = None
    if scenario["owner"]:
        match.change_owner(players[scenario["owner"]], (8, -3))
    # 開始・所有変更の乱数消費に依存しないよう、接触用の乱数を固定シードへ差し替えます。
    # 耐える条件では乱数の種と体力の割合を条件のものにします（持ち技と忙しさは held と段階の配置で設定済み）。
    seed = resist["seed"] if resist is not None else scenario.get("seed", RNG_SEED)
    match.rng = random.Random(seed)
    if resist is not None:
        for name in ("HOME:1", "AWAY:2"):
            players[name].stamina = resist["ratio"] * players[name].stamina_max
    ball.pos.update(scenario["ball"])
    ball.z = BALL_HEIGHT
    ball.vel.update(0, 0)
    ball.vertical_speed = 0.0
    names = sorted({p["id"] for phase in scenario["phases"] for p in phase["players"]})
    frames, initial = [], None
    for phase in scenario["phases"]:
        for spec in phase["players"]:
            player = players[spec["id"]]
            player.pos.update(spec["pos"])
            player.motion_velocity.update(spec["vel"])
            player.action_command = PlayerCommand[spec["action"]]
            player.technique_command = PlayerCommand[spec["technique"]]
            player.sent_off = spec["sent_off"]
            player.skill_command = PlayerCommand[spec["skill"]]
            player.skill_timer = 0.0 if spec["skill"] == "IDLE" else 0.5
        initial = initial or snapshot(match, names, players, ids)
        for _ in range(phase["steps"]):
            for pair in list(match.knockback_pair_cooldowns):
                remaining = match.knockback_pair_cooldowns[pair] - STEP
                if remaining <= 0.0:
                    del match.knockback_pair_cooldowns[pair]
                else:
                    match.knockback_pair_cooldowns[pair] = remaining
            match.resolve_player_collisions()
            frames.append(snapshot(match, names, players, ids))
    result = {"name": scenario["name"], "owner": scenario["owner"], "ball": scenario["ball"], "phases": scenario["phases"],
              "held": held, "seed": str(seed), "initial": initial, "frames": frames, "rng_next": match.rng.random()}
    if resist is not None:
        # 耐える判定の条件では、発動の状態と集計も参照に含めます。
        result["resist_input"] = resist
        result["resist"] = {"skills": {name: {"command": players[name].skill_command.name, "cooldowns": dict(players[name].skill_cooldowns),
                                                "stamina": players[name].stamina} for name in ("HOME:1", "AWAY:2")},
                            "attempts": dict(match.skill_attempt_counts), "failures": dict(match.skill_failure_counts),
                            "activations": dict(match.skill_activation_counts)}
    return result


# {
#   責務: [write_contact_fixture: 全シナリオを実行し参照値付きのfixtureを保存します]
#   処理: [1: 通常の試合入力を生成; 2: 既存の代表条件と耐える条件を新しい試合で実行; 3: 耐えた・耐えなかった両方が無ければ失敗; 4: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_contact_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        cases = [run_scenario(home, away, s) for s in scenarios()] + [run_scenario(home, away, s) for s in resist_scenarios()]
        resisted = [c for c in cases if "resist" in c and c["resist"]["activations"].get(STABLE_CORE, 0) == 1]
        refused = [c for c in cases if "resist" in c and c["resist"]["activations"].get(STABLE_CORE, 0) == 0]
        # 耐える・耐えないの両方が含まれないと照合が空振りになるため、どちらも必須にします。
        if not resisted or not refused:
            raise ValueError(f"resist cases must cover both outcomes: resisted={len(resisted)} refused={len(refused)}")
        document["contact"] = {"seed": str(RNG_SEED), "step": STEP, "ball_height": BALL_HEIGHT,
                               "cases": cases,
                               "turnover": [run_turnover(home, away, c) for c in turnover_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
