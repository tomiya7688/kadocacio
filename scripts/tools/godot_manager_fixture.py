"""監督AI（見直し間隔・戦術の目標と選択・交代の評価・待ちの書込み）をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD, MATCH_SECONDS
from scripts.match.manager_system import (
    ManagerProfile, TACTIC_SCALE, choose_tactic, review_interval, substitution_fatigue_threshold, tactic_target,
)
from scripts.match.match_engine import Match
from scripts.match.player_style_system import combined_preference
from scripts.tools import godot_set_piece_fixture as set_piece
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/manager"
CASE_COUNT = 360
PURE_COUNT = 240
TACTICS = (*TACTIC_SCALE, "RANDOM", "NO_INSTRUCTION", "UNKNOWN")
LEVELS = (0.0, 0.2, 0.375, 0.542, 0.8, 1.0)
NAMES = ("", " ", "\u3000", "\u00a0", "山田", "Smith", "A B")
VENUES = ("NEUTRAL", "HOME", "AWAY")
# Pythonの属性名からGodotの正規化能力キーへの対応（両側で同じ値を差し込む）。
ATTRS = {
    "shot_power": "ShotPower", "shot_accuracy": "ShotAccuracy", "shooting_technique": "ShootingTechnique", "dribble_technique": "DribbleTechnique",
    "dash_speed": "DashSpeed", "pass_accuracy": "PassAccuracy", "pass_power": "PassPower", "passing_technique": "PassingTechnique",
    "stamina_management": "StaminaManagement", "steal_technique": "StealTechnique", "pass_interception": "PassInterception",
    "collision_physical": "CollisionPhysical", "goal_stopping": "GoalStopping", "jump_judgment": "JumpJudgment", "jump_height": "JumpHeight",
    "fatigue_resistance": "FatigueResistance", "mental": "Mental",
}
# 控えの記録のrawに使う能力キー（役割評価で読まれる全て）。
BENCH_KEYS = sorted({key for key in (
    "ShotPower", "ShotAccuracy", "ShootingTechnique", "DribbleTechnique", "DashSpeed", "PassAccuracy", "PassPower", "PassingTechnique",
    "StaminaManagement", "StealTechnique", "PassInterception", "ShotBlocking", "CollisionPhysical", "GoalStopping", "JumpJudgment", "JumpHeight")})
GAME_TIMES = (0.0, 30.0, 400.0, 647.9, 648.0, 649.0, 1500.0, 2700.0, 3600.0, 4300.0, 5000.0, 5399.0, 5400.0)


# {
#   責務: [level: 0..1の能力値を、端の値を多めに振ります]
#   処理: [1: 半々で代表値か一様乱数]
#   引数: [rng: 乱数]
#   戻り値: [float: 0..1]
# }
def level(rng: random.Random) -> float:
    return rng.choice(LEVELS) if rng.random() < 0.5 else rng.random()


# {
#   責務: [make_profile: 監督の名前と三つの能力を振ります]
#   処理: [1: 名前は空・空白・全角空白・通常名から選ぶ; 2: 三能力を振る]
#   引数: [rng: 乱数]
#   戻り値: [dict: name・tactic・substitution・intelligence]
# }
def make_profile(rng: random.Random) -> dict:
    return {"name": rng.choice(NAMES), "tactic": level(rng), "substitution": level(rng), "intelligence": level(rng)}


# {
#   責務: [bench_raw: 控えの記録のrawへ重ねる値と取り除くキーを振ります]
#   処理: [1: キーごとに、取り除く・文字列値・数値・不正値・旧キーKickだけに任せる、のいずれかを振る]
#   引数: [rng: 乱数]
#   戻り値: [dict: set（上書きする値）・remove（取り除くキー）]
# }
def bench_raw(rng: random.Random) -> dict:
    values: dict = {}
    remove: list = []
    for key in BENCH_KEYS:
        roll = rng.random()
        if roll < 0.12:
            remove.append(key)
        elif roll < 0.20:
            values[key] = "abc"
        elif roll < 0.26:
            values[key] = rng.choice(["-50", "9999", 6000, -3])
        elif roll < 0.60:
            values[key] = str(rng.randint(0, 5500))
        else:
            values[key] = rng.uniform(0.0, 5500.0)
    if rng.random() < 0.3:
        values["Kick"] = str(rng.randint(0, 5500))
    return {"set": values, "remove": remove}


# {
#   責務: [make_cases: 監督AIの条件を乱数で振ります]
#   処理: [1: 時刻・戦術・得点・シュート・保持・ボール位置を振る; 2: 両チームの監督・見直し時刻・最終変更・待ち・使用済み回数・控え・選手の能力と疲労と会場を振る; 3: 続けて更新する時刻の増分を振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    rng = random.Random(131)
    names = [side + ":" + str(number) for side in ("HOME", "AWAY") for number in range(11)]
    cases = []
    for index in range(CASE_COUNT):
        game_time = rng.choice(GAME_TIMES) if rng.random() < 0.6 else rng.uniform(0.0, MATCH_SECONDS)
        teams = {}
        for side in ("HOME", "AWAY"):
            pending = None
            if rng.random() < 0.15:
                pending = {"out": f"{side}:{rng.randint(0, 10)}", "bench": rng.randint(0, 2)}
            teams[side] = {
                "profile": make_profile(rng), "tactic": rng.choice(TACTICS), "score": rng.randint(0, 5), "shots": rng.randint(0, 20),
                "possession": rng.choice([0.0, rng.uniform(0.0, 2000.0)]),
                "next_review": game_time + rng.choice([-300.0, -20.0, -1.0, 0.0, 0.0, 0.0, 15.0]),
                "last_change": game_time - rng.choice([0.0, 10.0, 100.0, 180.0, 240.0, 260.0, 400.0, 100000.0]) if rng.random() < 0.8 else -9999.0,
                "pending_tactic": rng.choice([None, None, None, None, "ATTACK", "DEFEND"]),
                "pending_substitution": pending, "used": rng.choice([0, 0, 0, 1, 2, 3]), "bench_empty": rng.random() < 0.1,
                "bench_raw": [bench_raw(rng) for _ in range(3)],
            }
        players = {}
        for name in names:
            spec = {"stamina_ratio": rng.choice([1.0, 1.0, 0.95, 0.7, 0.5, 0.3, 0.1, 0.0]) if rng.random() < 0.5 else rng.random(),
                    "sent_off": rng.random() < 0.05, "venue": rng.choice(VENUES), "blocking": level(rng)}
            spec.update({key: level(rng) for key in ATTRS})
            players[name] = spec
        cases.append({
            "seed": 13100 + index, "game_time": game_time, "ball_x": rng.uniform(FIELD.left - 20.0, FIELD.right + 20.0), "teams": teams, "players": players,
            "updates": [rng.choice([0.0, 0.0, 20.0, 90.0, 300.0]) for _ in range(rng.randint(1, 3))],
        })
    return cases


# {
#   責務: [make_pure_cases: 判断式の単体の条件を乱数で振ります]
#   処理: [1: 見直し間隔・戦術の目標・戦術の選択・交代のしきい値の入力を種類ごとに振る]
#   引数: []
#   戻り値: [dict: kindごとのケース一覧]
# }
def make_pure_cases() -> dict:
    rng = random.Random(1310)
    result = {"interval": [], "target": [], "choose": [], "threshold": []}
    for index in range(PURE_COUNT):
        profile = {"tactic": level(rng), "substitution": level(rng), "intelligence": level(rng)}
        seed = 77000 + index
        result["interval"].append({"profile": profile, "seed": seed})
        result["target"].append({
            "profile": profile, "seed": seed, "score_delta": rng.randint(-4, 4), "shot_delta": rng.randint(-12, 12),
            "share": rng.choice([0.5, rng.random()]), "field": rng.uniform(-0.2, 1.2), "progress": rng.choice([0.0, 0.48, 0.78, 1.0, rng.random()]),
        })
        result["choose"].append({
            "profile": profile, "seed": seed, "current": rng.choice(TACTICS), "target": rng.choice([0.0, 1.0, 2.0, 3.0, 4.0, rng.uniform(0.0, 4.0)]),
            "progress": rng.choice([0.0, 0.78, 1.0, rng.random()]),
        })
        result["threshold"].append({"profile": profile, "progress": rng.choice([0.0, 0.12, 1.0, rng.random()])})
    return result


# {
#   責務: [profile_of: 参照用の辞書から監督プロファイルを作ります]
#   処理: [1: 名前は固定の監督名]
#   引数: [spec: tactic・substitution・intelligenceを持つ辞書]
#   戻り値: [ManagerProfile]
# }
def profile_of(spec: dict) -> ManagerProfile:
    return ManagerProfile("監督", spec["tactic"], spec["substitution"], spec["intelligence"])


# {
#   責务: [run_pure: 判断式の単体ケースを実行し期待値を付けます]
#   処理: [1: ケースごとに同じ種の乱数で関数を呼び、値と次の乱数値を記録する]
#   引数: [cases: make_pure_casesの結果]
#   戻り値: [dict: 期待値入りのケース]
# }
def run_pure(cases: dict) -> dict:
    result = {"interval": [], "target": [], "choose": [], "threshold": []}
    for case in cases["interval"]:
        rng = random.Random(case["seed"])
        value = review_interval(profile_of(case["profile"]), rng)
        result["interval"].append({**case, "expected": {"value": value, "rng_next": rng.random()}})
    for case in cases["target"]:
        rng = random.Random(case["seed"])
        value = tactic_target(profile_of(case["profile"]), case["score_delta"], case["shot_delta"], case["share"], case["field"], case["progress"], rng)
        result["target"].append({**case, "expected": {"value": value, "rng_next": rng.random()}})
    for case in cases["choose"]:
        rng = random.Random(case["seed"])
        value = choose_tactic(profile_of(case["profile"]), case["current"], case["target"], case["progress"], rng)
        result["choose"].append({**case, "expected": {"value": value, "rng_next": rng.random()}})
    for case in cases["threshold"]:
        result["threshold"].append({**case, "expected": {"value": substitution_fatigue_threshold(profile_of(case["profile"]), case["progress"])}})
    return result


# {
#   責務: [setup: 監督・チーム・選手・ボールをケースどおりに設定します]
#   処理: [1: 時刻とボール位置; 2: チームごとに監督・戦術・得点・シュート・保持・見直し時刻・最終変更・使用済み回数・待ち・控えのraw; 3: 選手ごとの能力・疲労・退場・会場]
#   引数: [match: 検証試合; players: 名前から選手; case: ケース]
#   戻り値: [void]
# }
def setup(match, players: dict, case: dict) -> None:
    match.game_time = case["game_time"]
    match.ball.pos.update(case["ball_x"], FIELD.centery)
    for name, player in players.items():
        spec = case["players"][name]
        for attr, key in ATTRS.items():
            setattr(player, attr, spec[attr])
        player.shot_blocking = combined_preference(player.player_type, "shot_blocking", spec["blocking"])
        player.stamina = spec["stamina_ratio"] * player.stamina_max
        player.sent_off = spec["sent_off"]
        player.venue_role = spec["venue"]
        player.steel_heart_timer = 0.0
    for side, team in (("HOME", match.home), ("AWAY", match.away)):
        spec = case["teams"][side]
        profile = spec["profile"]
        team.manager, team.manager_tactic_aggression = profile["name"], profile["tactic"]
        team.manager_substitution_aggression, team.manager_intelligence = profile["substitution"], profile["intelligence"]
        team.tactic, team.score, team.shots, team.possession = spec["tactic"], spec["score"], spec["shots"], spec["possession"]
        team.manager_next_review, team.manager_last_change = spec["next_review"], spec["last_change"]
        team.substitutions_used = spec["used"]
        team.pending_tactic = spec["pending_tactic"]
        pending = spec["pending_substitution"]
        team.pending_substitution = None if pending is None else (players[pending["out"]], team.bench[pending["bench"]])
        for record, overrides in zip(team.bench, spec["bench_raw"]):
            record["raw"].update(overrides["set"])
            for key in overrides["remove"]:
                record["raw"].pop(key, None)
        if spec["bench_empty"]:
            team.bench = []
            team.pending_substitution = None


# {
#   責務: [observe: 両チームの見直し時刻と待ちを写します]
#   処理: [1: チームごとに次の見直し時刻・戦術の待ち・交代の待ち（外す選手と控えの番号）を集める]
#   引数: [match: 検証試合; ids: 選手参照から識別名]
#   戻り値: [dict: 比較用の値]
# }
def observe(match, ids: dict) -> dict:
    result = {}
    for side, team in (("HOME", match.home), ("AWAY", match.away)):
        pending = team.pending_substitution
        result[side] = {
            "next_review": team.manager_next_review, "pending_tactic": team.pending_tactic,
            "pending_substitution": None if pending is None else [ids[id(pending[0])], pending[1]["number"]],
        }
    return result


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、更新ごとの観測を返します]
#   処理: [1: 控え入りの試合を設定し乱数と記録を固定; 2: 時刻を進めてupdate_manager_aiを呼び観測を集める; 3: 乱数の次値とイベントを記録]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    ids = {id(p): name for name, p in players.items()}
    setup(match, players, case)
    match.rng = random.Random(case["seed"])
    match.home.rng = match.away.rng = match.rng
    match._event_history = []
    steps = []
    for increment in case["updates"]:
        match.game_time += increment
        match.update_manager_ai()
        steps.append(observe(match, ids))
    return {**case, "expected": {"steps": steps, "events": [event.text for event in match._event_history], "rng_next": match.rng.random()}}


# {
#   責務: [write_manager_fixture: 全ケースを実行し、fixtureの"manager"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力へ控えを加える; 2: 判断式の単体と全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_manager_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        set_piece.add_bench(document)
        home, away, _, _ = restore_contract_input(document["input"])
        document["manager"] = {"pure": run_pure(make_pure_cases()), "cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
