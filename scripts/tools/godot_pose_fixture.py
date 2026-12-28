"""選手の姿勢（draw_player と draw_horizontal_player が投影に渡す点）のPython参照値を作り、Godot照合用JSONへ書き出す。"""

import json
import math
import random
from pathlib import Path
from unittest.mock import MagicMock, patch

import pygame

from scripts.app import rendering
from scripts.core.paths import USER_LOG_DIR
from scripts.core.simulation_geometry import Vec2
from scripts.match.match_engine import Match
from scripts.tools.godot_match_fixture import write_fixture
from scripts.tools.godot_team_oracle import assert_sources_unchanged
from scripts.tools.match_contract_input import restore_contract_input

DEFAULT_OUTPUT = USER_LOG_DIR / "godot/pose"
# 直立の点の名前。描画の呼出し順（足・腰・胴・腕・肩・頭・胸）と一致させます。
UPRIGHT_NAMES = (
    "foot_l",
    "foot_r",
    "hip_l",
    "hip_r",
    "torso_ll",
    "torso_lr",
    "torso_ur",
    "torso_ul",
    "hand_l",
    "hand_r",
    "shoulder_l",
    "shoulder_r",
    "head",
    "chest",
)
# 速い走りの後ろの線の2点（直立の後ろに続く）。
TRAIL_NAMES = ("trail_a", "trail_b")
# 水平姿勢の点の名前。描画の呼出し順（腰・肩・足・手・頭）と一致させます。
HORIZONTAL_NAMES = ("hip_l", "hip_r", "shoulder_l", "shoulder_r", "foot_l", "foot_r", "hand_l", "hand_r", "head")
DEFAULT_CASE = {
    "identity": "HOME:1",
    "pos": [0.0, 0.0],
    "z": 0.0,
    "number": 9,
    "velocity": [0.0, 0.0],
    "elapsed": 0.0,
    "kick": 0.0,
    "heading": "",
    "heading_timer": 0.0,
    "heading_direction": [1.0, 0.0],
    "fallen_timer": 0.0,
    "relax_timer": 0.0,
    "slide_timer": 0.0,
    "slide_direction": [1.0, 0.0],
    "knockback_timer": 0.0,
    "knockback_velocity": [0.0, 0.0],
}


# {
#   責務: [_case: 既定値に上書きを重ねた姿勢の入力を作ります]
#   処理: [1: 既定の入力を複製する; 2: 指定された項目で上書きする]
#   引数: [changes: 上書きする項目]
#   戻り値: [dict: 姿勢の入力]
# }
def _case(**changes) -> dict:
    case = {key: (list(value) if isinstance(value, list) else value) for key, value in DEFAULT_CASE.items()}
    case.update(changes)
    return case


# {
#   責務: [make_cases: 姿勢の参照に使う入力を、境界と代表の状態の組み合わせで並べます]
#   処理: [1: 静止・歩き・全力・背番号の偶奇・キックの段階を並べる; 2: 停止・よろけ・スライド・ダイビング・転倒・脱力・跳躍の境界を並べる; 3: 固定の乱数で多様な入力を足す]
#   引数: []
#   戻り値: [list[dict]: 姿勢の入力（順序は固定）]
# }
def make_cases() -> list[dict]:
    cases = [
        _case(),
        _case(velocity=[60.0, 0.0], elapsed=1.3),
        _case(velocity=[300.0, 20.0], elapsed=2.1),
        _case(velocity=[150.0, 0.0], elapsed=0.4),
        _case(velocity=[4.0, 0.0], elapsed=0.7),
        _case(velocity=[60.0, 0.0], elapsed=1.3, number=1),
        _case(velocity=[60.0, 0.0], elapsed=1.3, number=2, identity="AWAY:4"),
        _case(velocity=[-240.0, 30.0], elapsed=5.5, identity="AWAY:4"),
        _case(z=3.0, velocity=[200.0, 0.0]),
        _case(z=1.5, velocity=[200.0, 0.0]),
        _case(z=0.9, velocity=[300.0, 0.0]),
        _case(z=1.0, velocity=[300.0, 0.0]),
        _case(elapsed=1234.5, number=11, pos=[-800.0, 300.0]),
        _case(heading="STANDING", heading_timer=0.3, heading_direction=[0.0, 1.0]),
        _case(heading="STANDING", heading_timer=0.6, heading_direction=[1.0, 0.0]),
        _case(knockback_timer=0.2, knockback_velocity=[300.0, -100.0]),
        _case(knockback_timer=0.2, knockback_velocity=[0.05, 0.0]),
        _case(knockback_timer=0.0, knockback_velocity=[300.0, 0.0]),
        _case(slide_timer=0.3, slide_direction=[1.0, 0.0]),
        _case(slide_timer=0.3, slide_direction=[0.0, 0.0], kick=0.5, number=2),
        _case(slide_timer=0.3, slide_direction=[0.0, -1.0], velocity=[90.0, 0.0], identity="AWAY:4"),
        _case(z=5.0, heading="DIVING", heading_direction=[0.0, 1.0]),
        _case(z=5.0, heading="DIVING", heading_direction=[0.0, 0.0], identity="AWAY:4"),
        _case(z=0.5, heading="DIVING", heading_direction=[0.0, 1.0]),
        _case(z=0.3, heading="DIVING", heading_direction=[0.0, 1.0], velocity=[60.0, 0.0]),
        _case(heading="FALLEN"),
        _case(fallen_timer=0.3),
        _case(relax_timer=0.5, slide_direction=[0.0, 1.0]),
    ]
    for kick in (0.0, 0.2, 0.35, 0.7, 1.0):
        cases.append(_case(kick=kick, number=2, velocity=[120.0, 0.0], elapsed=0.9))
        cases.append(_case(kick=kick, number=3, velocity=[120.0, 0.0], elapsed=0.9, identity="AWAY:4"))
    rng = random.Random(135)
    for index in range(40):
        angle = rng.uniform(0.0, 6.283)
        cases.append(
            _case(
                identity=["HOME:1", "AWAY:4"][index % 2],
                pos=[rng.uniform(-900, 900), rng.uniform(-600, 600)],
                z=rng.choice([0.0, 0.4, 1.2, 2.5, 4.0]),
                number=rng.randint(1, 30),
                velocity=[rng.uniform(-320, 320), rng.uniform(-200, 200)],
                elapsed=rng.uniform(0.0, 300.0),
                kick=rng.choice([0.0, rng.random()]),
                heading=rng.choice(["", "STANDING", "DIVING", "FALLEN"]),
                heading_timer=rng.uniform(0.0, 0.5),
                heading_direction=[round(math.cos(angle), 6), round(math.sin(angle), 6)],
                fallen_timer=rng.choice([0.0, 0.3]),
                relax_timer=rng.choice([0.0, 0.4]),
                slide_timer=rng.choice([0.0, 0.2]),
                slide_direction=[rng.uniform(-1, 1), rng.uniform(-1, 1)],
                knockback_timer=rng.choice([0.0, 0.3]),
                knockback_velocity=[rng.uniform(-300, 300), rng.uniform(-300, 300)],
            )
        )
    return cases


class PoseProbe(rendering.RendererMixin):
    """描画の式だけを実行し、投影に渡された点を記録する。画面・文字・線は描かない。"""

    # {
    #   責務: [PoseProbe: 試合を受け取り、投影の記録用の状態を持ちます]
    #   フィールド: [match: 試合（ボール保持者なしで表示する）; focal_length: 焦点距離（頭の大きさの式の分母に使う）; screen: 描画先の代わり（何も描かない）; calls: 投影に渡された点の記録（呼出し順）]
    # }

    # {
    #   責務: [__init__: 投影の記録と描画先の代わりを用意します]
    #   処理: [1: 試合と焦点距離を置く; 2: 描画先を代わりにし、記録を空にする]
    #   引数: [match: 試合]
    #   戻り値: [void]
    # }
    def __init__(self, match: Match) -> None:
        self.match = match
        self.focal_length = 1.0
        self.screen = MagicMock()
        self.calls: list[tuple[float, float, float]] = []

    # {
    #   責務: [project: 投影の入力を記録し、奥行き1の原点を返します]
    #   処理: [1: 入力の3点を記録する; 2: 描画に影響しない既定の値を返す]
    #   引数: [x: 試合x; y: 試合y; z: 高さ]
    #   戻り値: [tuple: 原点と奥行き1]
    # }
    def project(self, x: float, y: float, z: float = 0.0) -> tuple[pygame.Vector2, float]:
        self.calls.append((float(x), float(y), float(z)))
        return pygame.Vector2(0.0, 0.0), 1.0

    # {
    #   責務: [draw_block_limb: 手足の描画を省きます]
    #   処理: [1: 何もしない]
    #   引数: [は描画の引数を受け取り捨てる]
    #   戻り値: [None]
    # }
    def draw_block_limb(self, *args, **kwargs) -> None:
        return None

    # {
    #   責務: [draw_square_head: 頭の描画を省きます]
    #   処理: [1: 何もしない]
    #   引数: [は描画の引数を受け取り捨てる]
    #   戻り値: [None]
    # }
    def draw_square_head(self, *args, **kwargs) -> None:
        return None

    # {
    #   責務: [font: 文字の描画を省くための代わりを返します]
    #   処理: [1: 描画に使わない代わりの値を返す]
    #   引数: [は文字の大きさ等を受け取り捨てる]
    #   戻り値: [MagicMock: 描画の代わり]
    # }
    def font(self, *args, **kwargs) -> MagicMock:
        return MagicMock()


# {
#   責務: [find_player: 識別名（HOME:番号かAWAY:番号）から試合内の選手を返します]
#   処理: [1: 側と番号を分ける; 2: 側のチームの番号の選手を返す]
#   引数: [match: 試合; identity: 識別名]
#   戻り値: [Player: 選手]
# }
def find_player(match: Match, identity: str):
    side, index = identity.split(":")
    team = match.home if side == "HOME" else match.away
    return team.players[int(index)]


# {
#   責務: [prepare_player: 選手の身体の値を入力どおりに置きます]
#   処理: [1: 位置・高さ・速度・背番号を置く; 2: キック・ヘディング・転倒・脱力・スライド・よろけの値を置く]
#   引数: [player: 試合の選手; case: 姿勢の入力]
#   戻り値: [void]
# }
def prepare_player(player, case: dict) -> None:
    player.pos = Vec2(case["pos"][0], case["pos"][1])
    player.z = case["z"]
    player.number = case["number"]
    player.motion_velocity = Vec2(case["velocity"][0], case["velocity"][1])
    player.kick_motion_progress = case["kick"]
    player.heading_motion = case["heading"]
    player.heading_motion_timer = case["heading_timer"]
    player.heading_direction = Vec2(case["heading_direction"][0], case["heading_direction"][1])
    player.fallen_timer = case["fallen_timer"]
    player.relax_timer = case["relax_timer"]
    player.slide_timer = case["slide_timer"]
    player.slide_direction = Vec2(case["slide_direction"][0], case["slide_direction"][1])
    player.knockback_timer = case["knockback_timer"]
    player.knockback_velocity = Vec2(case["knockback_velocity"][0], case["knockback_velocity"][1])


# {
#   責務: [name_points: 投影の記録を点の名前へ対応させます]
#   処理: [1: 直立か水平かで名前の並びを選ぶ; 2: 速い線の2点の有無を記録の数で判定する; 3: 数が合わない時は失敗させる]
#   引数: [calls: 投影の記録（原点の呼出しを除く）; horizontal: 水平姿勢か]
#   戻り値: [dict: 点の名前ごとの[x, y, z]]
# }
def name_points(calls: list[tuple[float, float, float]], horizontal: bool) -> dict:
    names = HORIZONTAL_NAMES if horizontal else UPRIGHT_NAMES
    if not horizontal and len(calls) == len(UPRIGHT_NAMES) + len(TRAIL_NAMES):
        names = names + TRAIL_NAMES
    if len(calls) != len(names):
        raise ValueError(f"unexpected projection count {len(calls)} for {'horizontal' if horizontal else 'upright'} pose")
    return {name: [x, y, z] for name, (x, y, z) in zip(names, calls)}


# {
#   責務: [run_case: 入力の選手を姿勢の入力どおりにし、実際の描画の投影記録を取ります]
#   処理: [1: 選手と試合時間を置く; 2: 描画の式を一度実行する; 3: 最初の原点を除き、名前付きの点として返す]
#   引数: [match: 試合; case: 姿勢の入力]
#   戻り値: [dict: 入力と、水平か・点の参照値]
# }
def run_case(match: Match, case: dict) -> dict:
    player = find_player(match, case["identity"])
    match.simulation_elapsed = case["elapsed"]
    match.ball.owner = None
    prepare_player(player, case)
    probe = PoseProbe(match)
    with patch.object(rendering, "draw_uniform_polygon"), patch("pygame.draw.line"):
        probe.draw_player(player)
    horizontal = bool(player.ground_motion_active or player.diving_header_active)
    points = name_points(probe.calls[1:], horizontal)
    return {**case, "direction": player.team.direction, "horizontal": horizontal, "points": points}


# {
#   責務: [write_pose_fixture: 姿勢の参照値を作り、固定版の試合入力と同じファイルへ書き出します]
#   処理: [1: 試合入力を作り、元を変えないことを確かめる; 2: 姿勢の入力ごとに参照値を作る; 3: 同じファイルへ pose 欄として書く]
#   引数: [output: 出力先のフォルダ]
#   戻り値: [Path: 書いたファイル]
# }
def write_pose_fixture(output: Path = DEFAULT_OUTPUT) -> Path:
    path, hashes = write_fixture(output, 1)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
        home, away, _, _ = restore_contract_input(document["input"])
        match = Match(home, away, "NEUTRAL", seed=41)
        match.start_new()
        document["pose"] = {"cases": [run_case(match, case) for case in make_cases()]}
        path.write_text(json.dumps(document, ensure_ascii=False, allow_nan=False), encoding="utf-8")
        return path
    finally:
        assert_sources_unchanged(hashes)


# {
#   責務: [main: 姿勢の参照値を既定の場所へ書き、書いたファイルを表示します]
#   処理: [1: 既定の出力先へ書く; 2: 書いたパスを表示する]
#   引数: []
#   戻り値: [int: 成功0]
# }
def main() -> int:
    print(write_pose_fixture())
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
