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


# {
#   責務: [place: 位置・速度・行動・退場を一人分の指定にまとめます]
#   処理: [1: 値を辞書へ詰める]
#   引数: [identity: 試合内ID; x: 横位置; y: 縦位置; vx: 横速度; vy: 縦速度; action: 行動名; technique: 技のコマンド名; sent_off: 退場か]
#   戻り値: [dict: 配置指定]
# }
def place(identity, x, y, vx=0.0, vy=0.0, action="HOLD_POSITION", technique="IDLE", sent_off=False) -> dict:
    return {"id": identity, "pos": [x, y], "vel": [vx, vy], "action": action, "technique": technique, "sent_off": sent_off}


# {
#   責務: [scenarios: 接触の代表条件を段階（配置と刻み数）で列挙します]
#   処理: [1: 通常接触・タックル・低速・同一チーム・退場・競技場端・技のタックル・同位置・再接触を並べる]
#   引数: []
#   戻り値: [list: 名前と段階の列]
# }
def scenarios() -> list[dict]:
    cx, cy = 1100.0, 600.0
    tackle = [place("HOME:1", cx, cy, 120, 0, "TACKLE"), place("AWAY:2", cx + 8, cy + 2, -50, 0)]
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
        {"name": "coincident", "owner": "HOME:1", "ball": [cx, cy], "phases": [
            {"players": [place("HOME:1", cx, cy, 0, 0), place("AWAY:2", cx, cy, 80, 0, "TACKLE")], "steps": 12}]},
        {"name": "both_tackling_ball_far", "owner": "AWAY:2", "ball": [cx, cy], "phases": [
            {"players": [place("HOME:1", cx + 3, cy, 110, 5, "TACKLE"), place("AWAY:2", cx + 11, cy, -70, 0, "SLIDE_TACKLE")], "steps": 14}]},
    ]


# {
#   責務: [resist_scenarios: 不動の体幹で耐える判定を実際に動かす接触の条件を乱数で列挙します]
#   処理: [1: 両選手の持ち技・忙しさ・体力と乱数シードを振る; 2: 敗者が決まる程度の相対速度でタックルさせる; 3: 耐える・耐えない両方が出る条件を並べる]
#   引数: []
#   戻り値: [list: 耐える判定の条件付きシナリオ]
# }
def resist_scenarios() -> list[dict]:
    rng = random.Random(RESIST_SEED)
    cx, cy = 1100.0, 600.0
    cases = []
    for index in range(RESIST_CASES):
        held = [STABLE_CORE] if rng.random() < 0.8 else []
        home_speed = rng.uniform(60.0, 130.0)
        away_speed = rng.uniform(10.0, 60.0)
        cases.append({"name": f"stable_core_{index}", "owner": None, "ball": [cx, cy], "phases": [
            {"players": [place("HOME:1", cx, cy, home_speed, 0, "TACKLE"), place("AWAY:2", cx + 8, cy + 2, -away_speed, 0)], "steps": 6}],
            "resist": {"seed": 7000 + index, "held": held, "busy": rng.random() < 0.1, "ratio": rng.choice([1.0, 1.0, 0.3])}})
    return cases


# {
#   責務: [snapshot: 関係する選手とボール・接触記録の観測値を写します]
#   処理: [1: 選手ごとに位置と弾き飛ばし状態; 2: ボールの所有・位置・飛行; 3: 衝突数と接触記録を識別名で整理]
#   引数: [match: 検証試合; names: 関係する選手ID; ids: 選手参照からIDへの対応]
#   戻り値: [dict: 比較用の値]
# }
def snapshot(match, names, players, ids) -> dict:
    ball = match.ball
    return {"players": {name: {"pos": [players[name].pos.x, players[name].pos.y], "knockback_timer": players[name].knockback_timer,
                               "knockback_velocity": [players[name].knockback_velocity.x, players[name].knockback_velocity.y],
                               "action": players[name].action_command.name, "action_timer": players[name].action_timer} for name in names},
            "ball": {"owner": ids.get(id(ball.owner)), "position": [ball.pos.x, ball.pos.y, ball.z], "velocity": [ball.vel.x, ball.vel.y, ball.vertical_speed],
                     "pickup_lock": ball.pickup_lock, "flight_type": ball.flight_type, "recovery_timer": ball.recovery_timer,
                     "recovery_team": None if ball.recovery_team is None else ("HOME" if ball.recovery_team is match.home else "AWAY")},
            "count": match.physical_collision_count,
            "contacts": sorted("|".join(sorted(ids[i] for i in pair)) for pair in match.knockback_contacts),
            "cooldowns": {"|".join(sorted(ids[i] for i in pair)): value for pair, value in match.knockback_pair_cooldowns.items()}}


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
    # 既存の参照は耐える判定を常に偽へ固定して残します。耐える判定の条件だけ実エンジンの判定を使います。
    if resist is None:
        match.try_activate_player_skill = lambda *args, **kwargs: False
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    ids = {id(p): name for name, p in players.items()}
    for index, player in enumerate(players.values()):
        player.pos.update(FIELD.left + 100 + (index % 12) * 150, FIELD.top + 1150 + (index // 12) * 120)
        player.motion_velocity.update(0, 0)
        player.sent_off = False
        player.action_command = PlayerCommand.HOLD_POSITION
        player.technique_command = PlayerCommand.IDLE
        player.skill_command = PlayerCommand.IDLE
        player.action_timer = 0.0
    ball = match.ball
    ball.owner = ball.last_touch = ball.intended = None
    if scenario["owner"]:
        match.change_owner(players[scenario["owner"]], (8, -3))
    # 開始・所有変更の乱数消費に依存しないよう、接触用の乱数を固定シードへ差し替えます。
    match.rng = random.Random(RNG_SEED if resist is None else resist["seed"])
    if resist is not None:
        held = frozenset(resist["held"])
        for name in ("HOME:1", "AWAY:2"):
            player = players[name]
            player.skills = held
            player.skill_cooldowns = {skill: 0.0 for skill in held}
            player.skill_consider_cooldowns = {skill: 0.0 for skill in held}
            player._active_skill_cooldowns.clear()
            player._active_skill_consider_cooldowns.clear()
            if resist["busy"]:
                player.skill_command, player.skill_timer = PlayerCommand.SKILL_SPIN_TURN, 0.5
            player.stamina = resist["ratio"] * player.stamina_max
        match.skill_attempt_counts, match.skill_failure_counts, match.skill_activation_counts = {}, {}, {}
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
              "initial": initial, "frames": frames, "rng_next": match.rng.random()}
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
        document["contact"] = {"seed": str(RNG_SEED), "step": STEP, "ball_height": BALL_HEIGHT, "cases": cases}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
