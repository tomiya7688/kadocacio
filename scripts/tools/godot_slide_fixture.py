"""スライディング開始（start_slide）と弾き飛ばしによるボール解放（release_ball_from_knockback）をPython実装で多数の条件から動かし、参照値を作る。"""

import json
import math
import random
from pathlib import Path

from scripts.core.paths import USER_LOG_DIR
from scripts.core.settings import (
    FIELD, SLIDE_START_MAX_DISTANCE, SLIDE_START_MIN_DISTANCE, SLIDE_TACKLE_REACH, STANDING_TACKLE_REACH,
)
from scripts.core.simulation_geometry import Vec2
from scripts.match.match_engine import Match
from scripts.match.player_command import PlayerCommand
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/slide"
BALL_FIELDS = ("curve_acceleration", "knuckle_amplitude", "flight_type", "recovery_timer", "pickup_lock",
               "eye_contact_bonus", "catch_forbidden", "last_keeper_response")
SLIDE_BLOCKS = ("none", "sliding", "cooldown", "airborne", "fallen")


# {
#   責務: [make_slide_cases: 滑り開始の拒否条件・目標の位置・真上の退化ケースを乱数で作ります]
#   処理: [1: 拒否条件の種類を循環して割り当てる; 2: 目標を選手の周囲へ散らし、一部は選手と同じ点・ごく近い点にする; 3: 種類と目標を記録する]
#   引数: []
#   戻り値: [list: 滑り開始ケースの定義]
# }
def make_slide_cases() -> list[dict]:
    rng = random.Random(11)
    cases = []
    for index in range(120):
        block = SLIDE_BLOCKS[index % len(SLIDE_BLOCKS)]
        offset = [rng.uniform(-300, 300), rng.uniform(-300, 300)]
        if index % 10 == 0:
            offset = [0.0, 0.0]
        elif index % 10 == 1:
            offset = [0.00004, -0.00003]
        cases.append({"kind": "slide", "player": ["HOME:1", "AWAY:4"][index % 2], "block": block, "offset": offset,
                      "slide_timer": rng.uniform(0.05, 0.5) if block == "sliding" else 0.0})
    return cases


# {
#   責務: [make_knockback_cases: 弾き飛ばしの持ち主・予約キック・回収優先・方向の組み合わせを作ります]
#   処理: [1: 保持者本人と他選手の場合を分ける; 2: 予約キックの有無と受け手の有無を振る; 3: 回収優先チームと方向を振る]
#   引数: []
#   戻り値: [list: 解放ケースの定義]
# }
def make_knockback_cases() -> list[dict]:
    rng = random.Random(23)
    cases = []
    for index in range(120):
        angle = rng.uniform(0.0, 2.0 * math.pi)
        cases.append({"kind": "knockback", "owner": ["HOME:1", "AWAY:4", "HOME:5"][index % 3],
                      "actor": ["HOME:1", "AWAY:4"][index % 2],
                      "pending": index % 4 in (0, 1), "target": ["HOME:2", "AWAY:6"][index % 2],
                      "recovery": ["NONE", "HOME", "AWAY"][index % 3],
                      "direction": [math.cos(angle), math.sin(angle)], "velocity": [rng.uniform(-200, 200), rng.uniform(-150, 150)]})
    return cases


# {
#   責務: [make_band_cases: スライディング開始距離の帯（立ちタックルの届く距離より外・最大距離より内）の境界を含む距離を並べます]
#   処理: [1: 帯の端・立ちタックルとスライディングの接触距離の前後・離れすぎの距離を並べる; 2: 距離ごとにPython実装の開始条件式（下限<距離<上限）の結果を記録する]
#   引数: []
#   戻り値: [dict: 帯の定数と、距離ごとの開始可否]
# }
def make_band_cases() -> dict:
    low, high = SLIDE_START_MIN_DISTANCE, SLIDE_START_MAX_DISTANCE
    distances = [0.0, STANDING_TACKLE_REACH - 0.01, STANDING_TACKLE_REACH, SLIDE_TACKLE_REACH, low - 0.01, low, low + 0.01,
                 (low + high) / 2.0, high - 0.01, high, high + 0.01, 100.0]
    return {"standing_reach": STANDING_TACKLE_REACH, "slide_reach": SLIDE_TACKLE_REACH, "min": low, "max": high,
            "cases": [{"distance": distance, "in_band": bool(low < distance < high), "farther_than_tackle": bool(distance > STANDING_TACKLE_REACH)}
                      for distance in distances]}


# {
#   責務: [prepare_slide: 滑り開始ケースの拒否条件を選手へ設定します]
#   処理: [1: 位置・残り秒・クールダウン・空中・転倒を種類に合わせて設定する]
#   引数: [player: 対象選手; case: ケース定義]
#   戻り値: [None]
# }
def prepare_slide(player, case: dict) -> None:
    block = case["block"]
    player.slide_timer = case["slide_timer"] if block == "sliding" else 0.0
    player.slide_cooldown = 1.5 if block == "cooldown" else 0.0
    player.z = 4.0 if block == "airborne" else 0.0
    player.fallen_timer = 0.3 if block == "fallen" else 0.0


# {
#   責務: [slide_snapshot: 滑り開始後の選手の身体状態を写します]
#   処理: [1: 残り秒・クールダウン・向き・未済フラグを取る]
#   引数: [player: 選手]
#   戻り値: [dict: 比較用の値]
# }
def slide_snapshot(player) -> dict:
    return {"slide_timer": player.slide_timer, "slide_cooldown": player.slide_cooldown,
            "slide_direction": [player.slide_direction.x, player.slide_direction.y],
            "slide_kick_used": player.slide_kick_used, "slide_foul_checked": player.slide_foul_checked,
            "slide_duration": player.slide_duration, "fallen_timer": player.fallen_timer}


# {
#   責務: [run_slide_case: 一つの滑り開始ケースを新しい試合で実行し、戻り値と開始後の状態を返します]
#   処理: [1: 試合を開始して対象選手を探す; 2: 拒否条件を設定; 3: 目標を選手位置からの相対で指定して開始を試す]
#   引数: [home: HOMEチーム入力; away: AWAYチーム入力; case: ケース定義]
#   戻り値: [dict: 入力・戻り値・開始後の状態]
# }
def run_slide_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    player = find_player(match, case["player"])
    prepare_slide(player, case)
    before = slide_snapshot(player)
    target = Vec2(player.pos.x + case["offset"][0], player.pos.y + case["offset"][1])
    started = player.start_slide(target)
    return {**case, "target": [target.x, target.y], "started": bool(started), "before": before, "after": slide_snapshot(player)}


# {
#   責務: [find_player: 識別名から試合内の選手を返します]
#   処理: [1: 両チームを順に探す]
#   引数: [match: 試合; identity: 「HOME:番号」形式の識別名]
#   戻り値: [Player: 見つかった選手]
# }
def find_player(match, identity: str):
    side, index = identity.split(":")
    team = match.home if side == "HOME" else match.away
    return team.players[int(index)]


# {
#   責務: [identity_of: 選手を「HOME:番号」形式の識別名にします]
#   処理: [1: Noneならnull; 2: 両チームの名簿から位置を探して識別名を作る]
#   引数: [match: 試合; player: 選手またはNone]
#   戻り値: [str|None: 識別名。Noneならnull]
# }
def identity_of(match, player):
    if player is None:
        return None
    for side, team in (("HOME", match.home), ("AWAY", match.away)):
        for index, candidate in enumerate(team.players):
            if candidate is player:
                return f"{side}:{index}"
    raise ValueError("player is not in the match")


# {
#   責務: [team_name: 解放の回収優先チームを参照用の名前にします]
#   処理: [1: NONEはNone; 2: 試合のチームと照合する]
#   引数: [match: 試合; team: 回収チームまたはNone]
#   戻り値: [str: NONE・HOME・AWAY]
# }
def team_name(match, team) -> str:
    if team is None:
        return "NONE"
    return "HOME" if team is match.home else "AWAY"


# {
#   責務: [knockback_snapshot: 解放後のボールと予約・選手の動作を写します]
#   処理: [1: ボールの位置・速度・解放フィールドを取る; 2: 予約・判断待ち・動作の残りを取る]
#   引数: [match: 試合; owner: 弾き飛ばされた選手]
#   戻り値: [dict: 比較用の値]
# }
def knockback_snapshot(match, owner) -> dict:
    ball = match.ball
    snapshot = {"position": [ball.pos.x, ball.pos.y, ball.z], "velocity": [ball.vel.x, ball.vel.y, ball.vertical_speed],
                "owner": identity_of(match, ball.owner), "last_touch": identity_of(match, ball.last_touch),
                "intended": identity_of(match, ball.intended),
                "recovery_team": team_name(match, ball.recovery_team), "decision_timer": match.decision_timer,
                "pending": None if match.pending_kick is None else match.pending_kick.command.name,
                "kick_active": owner.kick_motion_active, "kick_elapsed": owner.kick_motion_elapsed}
    for field in BALL_FIELDS:
        snapshot[field] = getattr(ball, field)
    return snapshot


# {
#   責務: [run_knockback_case: 一つの弾き飛ばしケースを新しい試合で実行し、解放前後の観測を返します]
#   処理: [1: 保持者へボールを持たせ、対象が指定されていれば予約キックを開始; 2: 方向・回収チームを指定して解放; 3: 観測を返す]
#   引数: [home: HOMEチーム入力; away: AWAYチーム入力; case: ケース定義]
#   戻り値: [dict: 入力・予約の開始結果・解放後の観測]
# }
def run_knockback_case(home: dict, away: dict, case: dict) -> dict:
    match = Match(home, away, "NEUTRAL", seed=41)
    match.start_new()
    owner = find_player(match, case["owner"])
    actor = find_player(match, case["actor"])
    target = find_player(match, case["target"])
    actor.motion_velocity = Vec2(case["velocity"][0], case["velocity"][1])
    match.ball.owner = owner
    match.pending_kick = None
    # 試合開始直後の判断待ちを揃え、解放だけの差を見ます（開始時の既定値は別の照合で確認済み）。
    match.decision_timer = 0.0
    begun = None
    if case["pending"]:
        begun = bool(match.begin_kick(owner, PlayerCommand.PASS, target, None, 0.0, None))
    recovery = {"NONE": None, "HOME": match.home, "AWAY": match.away}[case["recovery"]]
    match.release_ball_from_knockback(actor, Vec2(case["direction"][0], case["direction"][1]), recovery)
    return {**case, "begun": begun, "result": knockback_snapshot(match, actor)}


# {
#   責務: [write_slide_fixture: 滑り開始と弾き飛ばしの参照値を生成し、fixtureへ追記して保存します]
#   処理: [1: 通常の試合入力を生成; 2: 両ケース群を実行; 3: 書込み後に原本の変更を検査]
#   引数: [output: 出力ディレクトリ]
#   戻り値: [tuple: fixtureの場所と原本ハッシュ]
# }
def write_slide_fixture(output: Path = DEFAULT_OUTPUT) -> tuple[Path, dict[str, str]]:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        slides = [run_slide_case(home, away, case) for case in make_slide_cases()]
        knockbacks = [run_knockback_case(home, away, case) for case in make_knockback_cases()]
        document["slide"] = {"slides": slides, "knockbacks": knockbacks, "bands": make_band_cases()}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path, hashes
    finally:
        assert_sources_unchanged(hashes)
