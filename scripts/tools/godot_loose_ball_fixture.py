"""ルーズボールの更新（update_loose_ball全体）をPython実装で多数の条件から動かし、参照値を作る。"""

import copy
import json
import math
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import FIELD, GOAL_HALF_HEIGHT, GOAL_HEIGHT
from scripts.match.match_engine import Match
from scripts.tools.godot_ball_contact_fixture import SCENARIOS, make_cases as make_contact_cases
from scripts.tools.godot_ball_contact_fixture import observe as observe_contact, setup as setup_contact
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/loose_ball"
CASE_COUNT = 720
MAX_STEPS = 5
DTS = (0.05, 0.05, 0.05, 1.0 / 60.0, 0.03)
# 条件の種類。全て生成され、固有の結果へ至ることをテストで確認する。
MODES = (
    "CONTACT", "FLIGHT", "BOUNCE", "ROLL", "AIR_DRAG", "CURVE", "KNUCKLE", "TOP", "BOTTOM", "GOAL_KICK", "CORNER", "GOAL", "POST",
    "WIDE", "OVER", "KEEPER", "RECOVERY", "LOCK",
)
# 条件ごとの基礎にする接触シナリオ。
BASE_SCENARIOS = {
    "CONTACT": ("VOLLEY", "SET", "RELAY", "INTENDED", "INTERCEPT", "BLOCK", "RECOVER", "HEADER", "AIRBORNE"),
    "KEEPER": ("KEEPER_SAVE", "KEEPER_SHOT", "KEEPER_BACKPASS"),
    "RECOVERY": ("RECOVER", "RECOVER_TEAM"),
    "LOCK": ("LOCKED",),
}
SPEEDS = (0.0, 3.0, 6.0, 8.0, 40.0, 89.0, 91.0, 119.0, 121.0, 200.0, 300.0, 420.0)
SHOT_FLIGHTS = ("シュート", "ミドルシュート", "ポスト跳ね返り")
TOUCHES = (None, "HOME:3", "AWAY:3", "HOME:9", "AWAY:9")


# {
#   責務: [_velocity: 速さと向きから速度ベクトルを作ります]
#   処理: [1: 向き（ラジアン）の余弦・正弦へ速さを掛ける]
#   引数: [speed: 速さ; angle: 向き]
#   戻り値: [list: 速度[x, y]]
# }
def _velocity(speed: float, angle: float) -> list:
    return [speed * math.cos(angle), speed * math.sin(angle)]


# {
#   責務: [_shape: 条件の種類に合わせてボールの位置・速度・履歴を上書きします]
#   処理: [1: 場外の辺は内側の近くから外へ向かう速度にする; 2: ゴール・ポスト・枠外・バー越えはゴール前の位置と高さを決める; 3: 飛行の種類は高さ・鉛直速度・速さの境目を振る]
#   引数: [mode: 条件の種類; case: 接触条件を土台にしたケース; extra: ケース用の乱数]
#   戻り値: [None: caseを直接更新する]
# }
def _shape(mode: str, case: dict, extra: random.Random) -> None:
    along = extra.uniform(FIELD.left + 60, FIELD.right - 60)
    inside = extra.uniform(0.0, 8.0)
    speed = extra.choice((120.0, 250.0, 420.0))
    side_y = FIELD.centery + extra.choice((-1, 1)) * extra.uniform(GOAL_HALF_HEIGHT + 20, FIELD.height / 2 - 20)
    right = extra.random() < 0.5
    toward = 1.0 if right else -1.0
    goal_x = (FIELD.right if right else FIELD.left) - toward * inside
    exits = {
        "TOP": ([along, FIELD.top + inside], [extra.uniform(-40, 40), -speed]),
        "BOTTOM": ([along, FIELD.bottom - inside], [extra.uniform(-40, 40), speed]),
        "GOAL_KICK": ([goal_x, side_y], [toward * speed, extra.uniform(-40, 40)]),
        "CORNER": ([goal_x, side_y], [toward * speed, extra.uniform(-40, 40)]),
        "GOAL": ([goal_x, FIELD.centery + extra.uniform(-GOAL_HALF_HEIGHT + 4, GOAL_HALF_HEIGHT - 4)], [toward * speed, extra.uniform(-30, 30)]),
        "POST": ([goal_x, FIELD.centery + extra.uniform(-GOAL_HALF_HEIGHT - 20, GOAL_HALF_HEIGHT + 20)], [toward * speed, extra.uniform(-30, 30)]),
        "WIDE": ([goal_x, side_y], [toward * speed, extra.uniform(-30, 30)]),
        "OVER": ([goal_x, FIELD.centery + extra.uniform(-GOAL_HALF_HEIGHT + 4, GOAL_HALF_HEIGHT - 4)], [toward * speed, extra.uniform(-30, 30)]),
    }
    if mode in exits:
        case["ball"], case["velocity"] = exits[mode]
        case["z"] = extra.choice((0.0, 3.0, 20.0, GOAL_HEIGHT - 12.0)) if mode in ("GOAL", "POST") else extra.choice((0.0, 3.0, 20.0))
        case["vertical_speed"] = extra.choice((0.0, 25.0, -20.0))
        case["last_touch"] = extra.choice(TOUCHES)
        case["owner"], case["intended"] = None, None
        case["flight_type"] = extra.choice(SHOT_FLIGHTS) if mode in ("GOAL", "POST", "WIDE", "OVER") else extra.choice(("", "パス"))
        if mode == "OVER":
            case["z"] = GOAL_HEIGHT + extra.uniform(5.0, 60.0)
            case["vertical_speed"] = 0.0
        case["shot_outcome"] = {"POST": "POST", "WIDE": "WIDE", "OVER": "OVER"}.get(mode, extra.choice(("", "WIDE", "OVER")))
        case["shot_miss"] = extra.random() < 0.3
        return
    if mode in ("BOUNCE", "ROLL", "AIR_DRAG", "FLIGHT", "CURVE", "KNUCKLE"):
        case["ball"] = [extra.uniform(FIELD.left + 400, FIELD.right - 400), extra.uniform(FIELD.top + 300, FIELD.bottom - 300)]
        case["velocity"] = _velocity(extra.choice(SPEEDS), extra.uniform(0.0, math.tau))
        case["owner"], case["intended"] = None, None
        case["z"], case["vertical_speed"] = {
            "BOUNCE": (extra.choice((0.1, 1.0, 3.0, 6.0)), extra.choice((-120.0, -80.0, -50.0, -47.0, -10.0, 0.0, 30.0))),
            "ROLL": (extra.choice((0.0, 0.0, 0.4, 0.5)), 0.0),
            "AIR_DRAG": (extra.choice((0.6, 5.0, 40.0)), extra.choice((0.0, 60.0))),
        }.get(mode, (extra.choice((0.0, 8.0, 60.0, 140.0)), extra.choice((-90.0, 0.0, 45.0, 120.0))))
        case["flight_type"] = extra.choice(("", "パス", "ロングパス", "クリア", "シュート"))


# {
#   責務: [make_cases: ルーズボール更新の条件を、接触の条件を土台に振ります]
#   処理: [1: 条件の種類を順に回す; 2: 接触・GK・回収・再取得待ちの種類は対応する接触シナリオの条件を土台にする; 3: 飛行と場外の種類は位置・速度・高さを上書きする; 4: 曲がり・ナックル・減速・刻み幅・刻み数・シュート結果を全条件へ振る]
#   引数: []
#   戻り値: [list: ケース定義]
# }
def make_cases() -> list[dict]:
    pool = {}
    for case in make_contact_cases():
        pool.setdefault(case["scenario"], []).append(case)
    cases = []
    for index in range(CASE_COUNT):
        extra = random.Random(14100 + index)
        mode = MODES[index % len(MODES)]
        scenario = extra.choice(BASE_SCENARIOS.get(mode, SCENARIOS))
        case = copy.deepcopy(extra.choice(pool[scenario]))
        case["shot_outcome"], case["shot_miss"] = "", False
        _shape(mode, case, extra)
        case["mode"] = mode
        case["seed"] = 14600 + index
        case["dt"] = extra.choice(DTS)
        case["steps"] = extra.randint(1, MAX_STEPS)
        case["curve_acceleration"] = extra.choice((0.0, 0.0, 60.0, -150.0, 400.0))
        case["curve_vector"] = extra.choice(([0.0, 0.0], [0.0, 0.0], [80.0, -40.0], [-120.0, 90.0]))
        case["knuckle"] = extra.choice((0.0, 0.0, 0.05, 25.0, 90.0)) if mode != "KNUCKLE" else extra.choice((30.0, 90.0, 160.0))
        case["knuckle_phase"] = extra.uniform(0.0, math.tau)
        case["pass_brake"] = extra.choice((0.0, 0.0, 0.4, 1.0, 1.4, -0.3))
        if mode == "CURVE":
            case["curve_acceleration"] = extra.choice((-300.0, 200.0, 500.0))
            case["curve_vector"] = [extra.uniform(-200.0, 200.0), extra.uniform(-200.0, 200.0)]
        cases.append(case)
    return cases


# {
#   責務: [observe: 一刻み後のボール・全選手に、得点・案内・再開の状態を加えて比較用の値にします]
#   処理: [1: 接触の観測（ボール・集計・全選手）; 2: ナックルの位相・得点・案内・得点者・再開の担当と回数を加える]
#   引数: [match: 検証試合; names: 選手から名前; side_of: チームから側の名前]
#   戻り値: [dict: 比較用の値]
# }
def observe(match, names: dict, side_of) -> dict:
    observed = observe_contact(match, names)
    observed["knuckle_phase"] = match.ball.knuckle_phase
    observed["score"] = [match.home.score, match.away.score]
    observed["banner"] = [match.banner, match.banner_timer]
    observed["goal_scorers"] = [[minute, name] for minute, name in match.goal_scorers]
    observed["throw_in"] = {"team": side_of(match.throw_in_team), "thrower": names.get(id(match.thrower))}
    observed["restart"] = {"type": match.restart_type, "team": side_of(match.restart_team), "taker": names.get(id(match.restart_taker))}
    observed["restart_counts"] = dict(match.restart_counts)
    return observed


# {
#   責務: [classify: 刻みの結果を分類名にします]
#   処理: [1: 得点・スローイン・再開の種類を優先; 2: ポストはボールの飛行種別; 3: 保持が移れば接触・保持; 4: それ以外はボールの動き（場内の飛行）]
#   引数: [match: 検証試合; before_score: 実行前の得点; before_events: 実行前の通知数]
#   戻り値: [str: 分類名]
# }
def classify(match, before_score: int, before_events: int) -> str:
    texts = [event.text for event in match._event_history[before_events:]]
    if match.home.score + match.away.score > before_score:
        return "GOAL"
    if match.throw_in_team is not None:
        return "THROW_IN"
    if match.restart_type:
        return match.restart_type
    if match.ball.flight_type == "ポスト跳ね返り" and any(text.endswith("ポスト！") for text in texts):
        return "POST"
    if match.ball.owner is not None:
        return "OWNED"
    return "FLYING"


# {
#   責務: [run_case: 一つのケースを新しい試合で実行し、刻みごとの観測を返します]
#   処理: [1: 接触の設定にボールの曲がり・ナックル・減速・シュート結果を加える; 2: keeper_saveを実物へ戻す; 3: 指定の刻み数だけupdate_loose_ballを呼び、再開・得点・保持が起きたら止める; 4: 刻みごとの観測・結果の分類・イベント・乱数の次値を記録]
#   引数: [home: HOME入力; away: AWAY入力; case: ケース]
#   戻り値: [dict: ケースと観測]
# }
def run_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    players = {side + ":" + str(i): p for side, team in (("HOME", match.home), ("AWAY", match.away)) for i, p in enumerate(team.players)}
    names = {id(p): name for name, p in players.items()}
    setup_contact(match, players, case)
    del match.keeper_save
    ball = match.ball
    ball.curve_acceleration = case["curve_acceleration"]
    ball.curve_vector.update(case["curve_vector"][0], case["curve_vector"][1])
    ball.knuckle_amplitude = case["knuckle"]
    ball.knuckle_phase = case["knuckle_phase"]
    ball.pass_brake = case["pass_brake"]
    ball.shot_outcome = case["shot_outcome"]
    ball.shot_miss_announced = case["shot_miss"]
    match._event_history = []
    match.banner_timer = 0.0
    side_of = lambda team: None if team is None else ("HOME" if team is match.home else "AWAY")
    steps = []
    kind = "FLYING"
    for _ in range(case["steps"]):
        before = (match.home.score + match.away.score, len(match._event_history))
        match.update_loose_ball(case["dt"])
        steps.append(observe(match, names, side_of))
        kind = classify(match, *before)
        if kind != "FLYING":
            break
    observed = {"steps": steps, "events": [event.text for event in match._event_history], "rng_next": match.rng.random(), "outcome": kind}
    return {**case, "expected": observed}


# {
#   責務: [write_loose_ball_fixture: 全ケースを実行し、fixtureの"loose_ball"キーへ参照値を保存します]
#   処理: [1: 通常の試合入力を書く; 2: 全ケースを実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_loose_ball_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        document["loose_ball"] = {"cases": [run_case(home, away, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
