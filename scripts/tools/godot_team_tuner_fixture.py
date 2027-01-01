"""チューナーの純粋計算と探索の流れのPython参照結果をGodot検査用のfixtureとして書き出します。入力は合成データと公開の既定設定だけで、チーム原本は読みません。"""

from __future__ import annotations

import json
import random
from contextlib import nullcontext
from pathlib import Path
from collections import Counter
from concurrent.futures import Future
from copy import deepcopy
from types import SimpleNamespace
from unittest.mock import patch

from scripts.core.stat_scale import PLAYER_STAT_DEFAULT, PLAYER_STAT_MEAN_TOLERANCE
from scripts.team import team_adjust_service as service
from scripts.team import team_tuner
from scripts.team.team_adjust_request import AdjustRequest
from scripts.team.team_editor_config import load_tuner_options
from scripts.team.team_tuner import (
    TeamTunerSession,
    auto_adjust_payload,
    automatic_opponent_priority,
    category_mean_values,
    enforce_category_mean_limits,
    mutate_payload_distribution,
    payload_category_summary,
)
from scripts.tools.godot_team_editor_contract import check_contract
from scripts.tools.godot_team_editor_fixture import FIXTURE_ROOT

ROLES = (
    ("GK", 11),
    ("DF", 2),
    ("DF", 5),
    ("MF", 6),
    ("MF", 7),
    ("FW", 1),
    ("FW", 3),
    ("DF", 4),
    ("MF", 8),
    ("FW", 2),
    ("MF", 9),
    ("DF", 3),
)
PLAYER_TYPES = (
    "ストライカー",
    "レジスタ",
    "ストッパー",
    "ダイナモ",
    "オールラウンド",
    "リベロ",
    "アタッカー",
    "バックアップ",
    "マンマーカー",
    "チャンスメーカー",
    "スイーパー",
    "ストライカー",
)
AUTO_CASES = (
    {"name": "team_default", "seed": 3, "targets": {}, "include_hidden": True, "indices": None, "mutation": 0.0},
    {
        "name": "team_no_hidden",
        "seed": 5,
        "targets": {"kick": 3400, "speed": 2200},
        "include_hidden": False,
        "indices": None,
        "mutation": 0.0,
    },
    {
        "name": "single_player",
        "seed": 8,
        "targets": {"stamina": 1400},
        "include_hidden": True,
        "indices": [4],
        "mutation": 0.01,
    },
    {
        "name": "clamped_targets",
        "seed": 13,
        "targets": {"jump": -50, "intelligence": 9000},
        "include_hidden": True,
        "indices": [0, 2, 7],
        "mutation": 0.0,
    },
)
# 境界の目標値（下限・上限・範囲外）と、個人対象・隠し項目の有無を組み合わせた生成ケースです。
AUTO_BOUNDARY_TARGETS = (0, 1, 2979, 5500, 1400, 4600, -200, 9000)
AUTO_CASES = AUTO_CASES + tuple(
    {
        "name": f"boundary_{seed}",
        "seed": seed,
        "targets": {"kick": AUTO_BOUNDARY_TARGETS[seed % 8], "stamina": AUTO_BOUNDARY_TARGETS[(seed * 3) % 8]},
        "include_hidden": seed % 2 == 0,
        "indices": None if seed % 3 else [seed % 12, (seed * 5) % 12],
        "mutation": (0.0, 0.01, 0.05)[seed % 3],
    }
    for seed in range(100, 136)
)
MUTATE_CASES = (
    {"name": "mutate_light", "seed": 17, "strength": 0.02, "include_hidden": True},
    {"name": "mutate_heavy", "seed": 23, "strength": 0.2, "include_hidden": False},
    {"name": "mutate_clamped", "seed": 29, "strength": 0.9, "include_hidden": True},
)
# 変異の強さと隠し項目の有無を組み合わせた生成ケースです（乱数の種は別系列）。
MUTATE_CASES = MUTATE_CASES + tuple(
    {
        "name": f"mutate_grid_{seed}",
        "seed": seed,
        "strength": (0.0, 0.05, 0.2, 0.5, 0.9)[seed % 5],
        "include_hidden": seed % 2 == 1,
    }
    for seed in range(300, 337)
)
PRIORITY_CASES = (
    {"得点": 1, "失点": 2, "シュート": 8, "被シュート": 9, "支配率": 48},
    {"得点": 5, "失点": 0, "シュート": 15, "被シュート": 2, "支配率": 68},
    {"得点": 2, "失点": 1, "シュート": 9, "被シュート": 8, "支配率": 52},
    {"得点": 0, "失点": 4, "シュート": 4, "被シュート": 16, "支配率": 30},
    {"得点": 1, "失点": 1, "シュート": 10, "被シュート": 10, "支配率": 50},
    {"得点": 3, "失点": 0, "シュート": 12, "被シュート": 3, "支配率": 60},
    {"得点": 0, "失点": 9, "シュート": 2, "被シュート": 22, "支配率": 20},
    {"得点": 2, "失点": 0, "シュート": 7, "被シュート": 6, "支配率": 55},
)
SCORE_CASES = (
    {
        "name": "home_fulltime_win",
        "home": True,
        "fulltime": True,
        "time": 5400.0,
        "target": (3, 1, 12, 7, 55.0, 45.0),
        "stamina": [0.8, 0.6],
        "active": (120, 240),
        "actions": 9,
    },
    {
        "name": "away_partial_loss",
        "home": False,
        "fulltime": False,
        "time": 600.0,
        "target": (0, 2, 1, 6, 40.0, 60.0),
        "stamina": [0.4, 0.5],
        "active": (10, 40),
        "actions": 3,
    },
    {
        "name": "draw_no_possession",
        "home": True,
        "fulltime": True,
        "time": 2700.0,
        "target": (1, 6, 1, 6, 50.0, 50.0),
        "stamina": [0.9],
        "active": (0, 0),
        "actions": 14,
    },
)
SESSION_CASES = (
    {
        "name": "accuracy_three",
        "seed": 31,
        "mode": "accuracy",
        "opponents": 3,
        "limit": 3,
        "stagnant": 3,
        "speed_minutes": 5.0,
        "speed_max": 16,
        "script": "normal",
    },
    {
        "name": "speed_seven",
        "seed": 37,
        "mode": "speed",
        "opponents": 7,
        "limit": 3,
        "stagnant": 3,
        "speed_minutes": 5.0,
        "speed_max": 4,
        "script": "normal",
    },
    {
        "name": "no_opponent",
        "seed": 41,
        "mode": "accuracy",
        "opponents": 0,
        "limit": 2,
        "stagnant": 3,
        "speed_minutes": 5.0,
        "speed_max": 4,
        "script": "normal",
    },
    {
        "name": "single_opponent",
        "seed": 43,
        "mode": "accuracy",
        "opponents": 1,
        "limit": 2,
        "stagnant": 3,
        "speed_minutes": 5.0,
        "speed_max": 16,
        "script": "normal",
    },
    {
        "name": "two_opponents_speed",
        "seed": 47,
        "mode": "speed",
        "opponents": 2,
        "limit": 2,
        "stagnant": 3,
        "speed_minutes": 5.0,
        "speed_max": 16,
        "script": "normal",
    },
    {
        "name": "twelve_opponents",
        "seed": 53,
        "mode": "accuracy",
        "opponents": 12,
        "limit": 5,
        "stagnant": 3,
        "speed_minutes": 5.0,
        "speed_max": 16,
        "script": "flat",
    },
    {
        "name": "speed_limit_two",
        "seed": 59,
        "mode": "speed",
        "opponents": 5,
        "limit": 2,
        "stagnant": 3,
        "speed_minutes": 2.0,
        "speed_max": 6,
        "script": "normal",
    },
    {
        "name": "all_incomplete_timeout",
        "seed": 61,
        "mode": "accuracy",
        "opponents": 2,
        "limit": 2,
        "stagnant": 3,
        "speed_minutes": 5.0,
        "speed_max": 16,
        "script": "incomplete",
        "time_limit": 5.0,
        "expire_after": 5,
    },
    {
        "name": "flat_converges",
        "seed": 67,
        "mode": "accuracy",
        "opponents": 3,
        "limit": 3,
        "stagnant": 3,
        "speed_minutes": 5.0,
        "speed_max": 16,
        "script": "flat",
    },
    {
        "name": "speed_flat_converges",
        "seed": 71,
        "mode": "speed",
        "opponents": 4,
        "limit": 2,
        "stagnant": 3,
        "speed_minutes": 5.0,
        "speed_max": 16,
        "script": "flat",
    },
    {
        "name": "cancelled_midway",
        "seed": 73,
        "mode": "accuracy",
        "opponents": 3,
        "limit": 3,
        "stagnant": 6,
        "speed_minutes": 5.0,
        "speed_max": 16,
        "script": "normal",
        "cancel_after": 3,
    },
    {
        "name": "time_up_at_start",
        "seed": 79,
        "mode": "accuracy",
        "opponents": 2,
        "limit": 2,
        "stagnant": 3,
        "speed_minutes": 5.0,
        "speed_max": 16,
        "script": "normal",
        "time_limit": 5.0,
        "expire_after": 0,
    },
    {
        "name": "time_up_after_trials",
        "seed": 83,
        "mode": "accuracy",
        "opponents": 2,
        "limit": 2,
        "stagnant": 6,
        "speed_minutes": 5.0,
        "speed_max": 16,
        "script": "normal",
        "time_limit": 5.0,
        "expire_after": 3,
    },
)
ADJUST_CASES = (
    {"name": "team_all", "request": {"scope": "team"}, "seed": 51},
    {"name": "player_targets", "request": {"scope": "player", "player_index": 3, "targets": {"kick": 3100}}, "seed": 53},
    {"name": "team_hidden_off", "request": {"scope": "team", "include_hidden": False}, "seed": 57},
)
# 個人/全体、目標値（範囲内・範囲外）、隠し項目の有無を組み合わせた生成ケースです。
_ADJUST_TARGET_SETS = ({"kick": 3100}, {"stamina": 0, "jump": 5500}, {"speed": 9000, "mental": -10}, {"defense": 2979})
ADJUST_CASES = ADJUST_CASES + tuple(
    (
        {
            "name": f"grid_{seed}",
            "seed": seed,
            "request": (
                {"scope": "team", "include_hidden": seed % 2 == 0, "targets": _ADJUST_TARGET_SETS[seed % 4]}
                if seed % 3 == 0
                else {
                    "scope": "player",
                    "player_index": seed % 12,
                    "targets": _ADJUST_TARGET_SETS[seed % 4],
                    "include_hidden": seed % 2 == 1,
                }
            ),
        }
    )
    for seed in range(400, 428)
)
SUMMARY_SEED = 41
ENFORCE_SEED = 43


# {
#   責務: [synthetic_team: 乱数で固定の合成チームを作ります]
#   処理: [1: 役割と縦位置・タイプの組を選手へ割り当てる; 2: 全分野の能力を700..4200の整数で埋め、文字列で保存する]
#   引数: [seed: 乱数の種]
#   戻り値: [dict: 選手一覧だけを持つチームデータ]
# }
def synthetic_team(seed: int) -> dict:
    rng = random.Random(seed)
    players = []
    for index, (role, position_y) in enumerate(ROLES):
        player = {
            "名前": f"合成選手{index + 1}",
            "ポジション": role,
            "ポジションY": position_y,
            "プレイヤータイプ": PLAYER_TYPES[index],
        }
        for category in categories():
            for field in category["fields"]:
                player[field] = str(rng.randint(700, 4200))
        players.append(player)
    return {"選手一覧": players}


# {
#   責務: [categories: 公開の既定設定から分野の定義を読みます]
#   処理: [1: チューナー既定設定の分野を複製して返す]
#   引数: []
#   戻り値: [list[dict]: 分野の定義]
# }
def categories() -> list[dict]:
    return [dict(category) for category in load_tuner_options()["categories"]]


# {
#   責務: [probe: 処理の後の乱数の消費状態を、続く値で記録します]
#   処理: [1: 一様乱数と正規乱数を1回ずつ引く]
#   引数: [rng: 乱数源]
#   戻り値: [dict: random と gauss の値]
# }
def probe(rng: random.Random) -> dict:
    return {"random": rng.random(), "gauss": rng.gauss(0.0, 1.0)}


# {
#   責務: [auto_adjust_cases: 自動調整の参照結果を作ります]
#   処理: [1: 各ケースで合成チームを作る; 2: 既定の基準値に上書きを重ねて自動調整を呼ぶ; 3: 変更数・結果・後続の乱数を記録する]
#   引数: []
#   戻り値: [list[dict]: 入力・変更数・結果の選手一覧・後続の乱数]
# }
def auto_adjust_cases() -> list[dict]:
    rows = []
    for spec in AUTO_CASES:
        targets = {str(category["id"]): int(PLAYER_STAT_DEFAULT) for category in categories()}
        targets.update(spec["targets"])
        payload = synthetic_team(spec["seed"])
        rng = random.Random(spec["seed"] + 100)
        changes = auto_adjust_payload(
            payload,
            targets,
            categories(),
            player_indices=spec["indices"],
            include_hidden=spec["include_hidden"],
            rng=rng,
            mutation=spec["mutation"],
        )
        rows.append(
            {
                "name": spec["name"],
                "seed": spec["seed"] + 100,
                "input": synthetic_team(spec["seed"]),
                "targets": targets,
                "include_hidden": spec["include_hidden"],
                "indices": spec["indices"],
                "mutation": spec["mutation"],
                "changes": changes,
                "players": payload["選手一覧"],
                "probe": probe(rng),
            }
        )
    return rows


# {
#   責務: [summary_case: 分野の平均・順位の参照結果を作ります]
#   処理: [1: 合成チームの全選手で要約を求める; 2: 平均と順位、分野の平均を記録する]
#   引数: []
#   戻り値: [dict: 入力の選手一覧・分野ごとの [平均, 順位]・分野の平均]
# }
def summary_case() -> dict:
    payload = synthetic_team(SUMMARY_SEED)
    summary = payload_category_summary(payload, categories())
    return {
        "players": payload["選手一覧"],
        "summary": {key: [value[0], value[1]] for key, value in summary.items()},
        "means": category_mean_values(payload, categories()),
    }


# {
#   責務: [enforce_case: 平均が許容差を超えた時の正規化の参照結果を作ります]
#   処理: [1: 基準の平均を取る; 2: 全選手の能力を大きくずらす; 3: 許容差の強制を呼ぶ]
#   引数: []
#   戻り値: [dict: 基準平均・ずらした後の選手一覧・強制後の選手一覧・許容差]
# }
ENFORCE_SHIFTS = (-900, -600, -300, -120, 120, 300, 600, 900, 1500, -1500)
ENFORCE_CASES = tuple(
    {
        "name": f"enforce_{index}",
        "seed": ENFORCE_SEED + index,
        "shift": ENFORCE_SHIFTS[index % len(ENFORCE_SHIFTS)],
        "include_hidden": index % 3 != 0,
    }
    for index in range(24)
)


# {
#   責務: [enforce_case: 分野の平均を許容差へ戻す処理の参照結果を、ずらし量と隠し項目の組み合わせで一件作ります]
#   処理: [1: 合成チームの全能力をずらして基準平均を取る; 2: ずらした後の一覧を写す; 3: 許容差の強制を呼び、結果を記録する]
#   引数: [spec: ケースの定義（seed・shift・include_hidden）]
#   戻り値: [dict: 基準平均・ずらした一覧・強制後の一覧・許容差・隠し項目の有無]
# }
def enforce_case(spec: dict) -> dict:
    payload = synthetic_team(spec["seed"])
    baseline = category_mean_values(payload, categories())
    for player in payload["選手一覧"]:
        for category in categories():
            for field in category["fields"]:
                player[field] = str(int(player[field]) + spec["shift"])
    shifted = deepcopy(payload["選手一覧"])
    enforce_category_mean_limits(
        payload, baseline, categories(), include_hidden=spec["include_hidden"], tolerance=PLAYER_STAT_MEAN_TOLERANCE
    )
    return {
        "name": spec["name"],
        "baseline": baseline,
        "shifted": shifted,
        "enforced": payload["選手一覧"],
        "tolerance": PLAYER_STAT_MEAN_TOLERANCE,
        "include_hidden": spec["include_hidden"],
    }


# {
#   責務: [enforce_cases: 許容差の強制の参照結果を全ケース分作ります]
#   処理: [1: ケースごとに enforce_case を呼ぶ]
#   引数: []
#   戻り値: [list[dict]: ケースごとの記録]
# }
def enforce_cases() -> list[dict]:
    return [enforce_case(spec) for spec in ENFORCE_CASES]


# {
#   責務: [mutate_cases: 配分の変異の参照結果を作ります]
#   処理: [1: ケースごとに合成チームを作る; 2: 変異を呼び、変更数と後続の乱数を記録する]
#   引数: []
#   戻り値: [list[dict]: 入力・変更数・結果・後続の乱数]
# }
def mutate_cases() -> list[dict]:
    rows = []
    for spec in MUTATE_CASES:
        payload = synthetic_team(spec["seed"])
        rng = random.Random(spec["seed"])
        changes = mutate_payload_distribution(
            payload, categories(), include_hidden=spec["include_hidden"], rng=rng, strength=spec["strength"]
        )
        rows.append(
            {
                "name": spec["name"],
                "seed": spec["seed"],
                "strength": spec["strength"],
                "include_hidden": spec["include_hidden"],
                "input": synthetic_team(spec["seed"]),
                "changes": changes,
                "players": payload["選手一覧"],
                "probe": probe(rng),
            }
        )
    return rows


# {
#   責務: [priority_cases: 相手の優先度の参照結果を作ります]
#   処理: [1: 各指標の辞書について優先度を求める; 2: 重み・分類・信号を記録する]
#   引数: []
#   戻り値: [list[dict]: 指標・重み・分類・信号]
# }
def priority_cases() -> list[dict]:
    rows = []
    for metrics in PRIORITY_CASES:
        weight, label, signal = automatic_opponent_priority(metrics)
        rows.append({"metrics": metrics, "weight": weight, "label": label, "signal": signal})
    return rows


# {
#   責務: [score_sample_input: 試合の模型から採点の入力となる観測の辞書を作ります]
#   処理: [1: 対象と相手の得点・シュート・支配率を取り出す; 2: 体力の平均と活動の数を入れる; 3: 勝敗の加点を要る時だけ立てる]
#   引数: [spec: ケースの定義]
#   戻り値: [dict: Godot側の採点入力と同じ形の辞書]
# }
def score_sample_input(spec: dict) -> dict:
    score, shots, opp_score, opp_shots, possession, opp_possession = spec["target"]
    active, total = spec["active"]
    return {
        "target_score": score,
        "opponent_score": opp_score,
        "target_shots": shots,
        "opponent_shots": opp_shots,
        "target_possession": possession,
        "opponent_possession": opp_possession,
        "game_time": spec["time"],
        "stamina_ratio": sum(spec["stamina"]) / len(spec["stamina"]),
        "active_samples": active,
        "total_samples": total,
        "action_diversity": spec["actions"],
        "bonus": spec["fulltime"],
    }


# {
#   責務: [score_cases: Python正本の試合採点の参照結果を作ります]
#   処理: [1: 試合の模型を作る（対象が自チームかどうかを反映）; 2: 採点の関数を呼ぶ; 3: 入力・採点・指標を記録する]
#   引数: []
#   戻り値: [list[dict]: ケース名・入力・採点・指標]
# }
def score_cases() -> list[dict]:
    rows = []
    for spec in SCORE_CASES:
        score_value, shots, opp_score, opp_shots, possession, opp_possession = spec["target"]
        target = SimpleNamespace(
            score=score_value,
            shots=shots,
            possession=possession,
            players=[SimpleNamespace(stamina_ratio=value) for value in spec["stamina"]],
        )
        opponent = SimpleNamespace(score=opp_score, shots=opp_shots, possession=opp_possession, players=[])
        home, away = (target, opponent) if spec["home"] else (opponent, target)
        match = SimpleNamespace(
            home=home, away=away, game_time=spec["time"], state="FULLTIME" if spec["fulltime"] else "PLAYING"
        )
        active, total = spec["active"]
        score, metrics = team_tuner._score_match_sample(match, target, Counter(range(spec["actions"])), active, total)
        rows.append({"name": spec["name"], "sample": score_sample_input(spec), "score": score, "metrics": metrics})
    return rows


# {
#   責務: [scripted_job_result: 候補と仕事の位置から、決まった採点結果を作ります]
#   処理: [1: 候補の主要能力の合計で採点を変える; 2: 相手の名前の長さで基準を変える; 3: 候補の中の一部の仕事だけは完走しない]
#   引数: [job: 仕事の辞書; trial: 候補番号; order: 候補内の仕事番号]
#   戻り値: [dict: score・metrics・completed_matches・opponent_key]
# }
# 決まった結果の種類（normal・incomplete・flat）を run_session が切り替えます。
SCRIPT: dict = {"mode": "normal"}


def scripted_job_result(job: dict, trial: int, order: int) -> dict:
    total = sum(int(player[field]) for player in job["candidate"]["選手一覧"] for field in ("シュート力", "パス力"))
    score = (total % 997) / 997.0 * 2.0 - 0.6 + len(job["opponent_key"]) * 0.05 + order * 0.01
    if SCRIPT["mode"] == "flat":
        score = 0.5
    completed = 0 if SCRIPT["mode"] == "incomplete" or (trial % 4 == 3 and order == 0) else 1
    metrics = {
        "得点": float(order % 4),
        "失点": float((trial + order) % 3),
        "シュート": 8.0 + order,
        "被シュート": 7.0 + trial % 5,
        "支配率": 45.0 + total % 11,
        "残スタミナ": 62.0 + order,
        "行動種類": 9.0,
        "活動率": 66.0,
        "進行率": 100.0,
    }
    return {"score": score, "metrics": metrics, "completed_matches": completed, "opponent_key": job["opponent_key"]}


class RecordingExecutor:
    """本物の並列実行の代わりに、仕事を受けた順に記録して即座に完了させる置き換えです。"""

    # {
    #   責務: [RecordingExecutor: 仕事の記録と完了済みの未来の返却を行います]
    #   フィールド: [instances: 作られた置き換えの一覧（直近の実行の記録を取り出すため）; trials: 候補ごとの記録（候補・仕事の内容・結果）; last_candidate: 直前に受けた候補の同一性]
    # }
    instances: list = []

    # {
    #   責務: [__init__: 作業者数の受け取りと記録の初期化を行います]
    #   処理: [1: 作業者数を保存する; 2: 記録を空にする]
    #   引数: [max_workers: 作業者数; mp_context: 文脈（使いません）]
    #   戻り値: [void]
    # }
    def __init__(self, max_workers: int, mp_context: object) -> None:
        self.max_workers = max_workers
        self.trials: list = []
        self.last_candidate: object = None
        RecordingExecutor.instances.append(self)

    # {
    #   責務: [submit: 仕事を記録し、決まった結果を完了済みの未来として返します]
    #   処理: [1: 候補が変わったら候補番号を進める; 2: 仕事の内容（相手・会場・種・時間）を記録する; 3: 決まった結果を未来に入れて返す]
    #   引数: [_function: 実行する関数（使いません）; job: 仕事の辞書]
    #   戻り値: [Future: 完了済みの未来]
    # }
    def submit(self, _function: object, job: dict) -> Future:
        if job["candidate"] is not self.last_candidate:
            self.last_candidate = job["candidate"]
            self.trials.append({"candidate": deepcopy(job["candidate"]), "jobs": [], "results": []})
        trial = len(self.trials) - 1
        order = len(self.trials[trial]["jobs"])
        self.trials[trial]["jobs"].append(
            {
                "opponent_key": job["opponent_key"],
                "is_home": job["venues"][0],
                "seed": job["fixture_seeds"][0],
                "target_game_time": job["target_game_time"],
            }
        )
        result = scripted_job_result(job, trial, order)
        self.trials[trial]["results"].append(result)
        future: Future = Future()
        future.set_result(result)
        return future

    # {
    #   責務: [shutdown: 後始末の置き換えです（何もしません）]
    #   処理: [1: 何もしない]
    #   引数: [wait: 待つか; cancel_futures: 未完了を取り消すか]
    #   戻り値: [void]
    # }
    def shutdown(self, wait: bool = False, cancel_futures: bool = False) -> None:
        return None


# {
#   責務: [snapshot: セッションの状態を比較用の辞書にします]
#   処理: [1: 計数・終了・採点・重み・分類・信号・対象を写す]
#   引数: [session: 探索セッション]
#   戻り値: [dict: 比較に使う状態]
# }
def snapshot(session: TeamTunerSession) -> dict:
    return {
        "trials": session.trials,
        "accepted": session.accepted_trials,
        "stagnant": session.stagnant_trials,
        "completed": session.completed_matches,
        "ready": session.opponent_weights_ready,
        "weights": dict(session.opponent_weights),
        "classes": dict(session.opponent_classes),
        "signals": dict(session.opponent_signals),
        "active": sorted(session.active_opponent_keys),
        "best_score": session.best_score if session.best_score != float("-inf") else None,
        "last_score": session.last_score,
        "finished": session.finished,
        "finish_reason": session.finish_reason,
        "status": session.status_text(),
    }


# {
#   責務: [run_session: 一つのケースを実セッションで完了まで進め、候補と仕事と状態の推移を記録します]
#   処理: [1: 相手と合成チームを作る; 2: 並列の経路を記録用の置き換えにして実セッションを作る; 3: 完了まで1歩ずつ進めて状態を記録する]
#   引数: [spec: ケースの定義]
#   戻り値: [dict: 設定・候補と仕事の記録・状態の推移・最終結果]
# }
def run_session(spec: dict) -> dict:
    opponents = [{"id": f"team-{index}", "name": f"相手{index}"} for index in range(spec["opponents"])]
    payload = synthetic_team(spec["seed"])
    tuner_categories = tuple(categories())
    RecordingExecutor.instances.clear()
    SCRIPT["mode"] = spec["script"]
    expire_after = spec.get("expire_after")
    holder: dict = {"session": None}

    # 時計は構築の間は0、以後は「試行数が期限以上になったら期限切れ」の固定値を返します。
    def clock() -> float:
        session = holder["session"]
        if session is None or expire_after is None:
            return 0.0
        return 1e6 if session.trials >= expire_after else 0.0

    clock_patch = patch.object(team_tuner.time, "perf_counter", clock) if expire_after is not None else nullcontext()
    with (
        patch.object(team_tuner, "ProcessPoolExecutor", RecordingExecutor),
        patch.object(team_tuner, "limited_worker_count", lambda budget, _cpu: budget),
        patch.object(team_tuner, "worker_duty_cycle", lambda *_args: 1.0),
        patch("os.cpu_count", return_value=8),
        clock_patch,
    ):
        try:
            session = TeamTunerSession(
                payload,
                opponents,
                category_mean_values(payload, tuner_categories),
                tuner_categories,
                time_limit=spec.get("time_limit"),
                include_hidden=True,
                stagnant_limit=spec["stagnant"],
                worker_count=2,
                max_workers=2,
                cpu_limit_percent=100,
                adaptive_opponent_limit=spec["limit"],
                evaluation_mode=spec["mode"],
                speed_evaluation_minutes=spec["speed_minutes"],
                speed_max_trials=spec["speed_max"],
                rng=random.Random(spec["seed"]),
            )
        except ValueError as error:
            return {
                "name": spec["name"],
                "seed": spec["seed"],
                "mode": spec["mode"],
                "opponents": opponents,
                "payload": payload,
                "raises": str(error),
                "trials": [],
                "trace": [],
                "final": None,
            }
        holder["session"] = session
        trace = [snapshot(session)]
        cancel_after = spec.get("cancel_after")
        for _guard in range(20000):
            if session.finished:
                break
            if cancel_after is not None and session.trials >= cancel_after:
                session.cancel()
                trace.append(snapshot(session))
                break
            session.step()
            trace.append(snapshot(session))
        else:
            raise RuntimeError(f"session case did not finish: {spec['name']}")
    trials = RecordingExecutor.instances[-1].trials
    return {
        "name": spec["name"],
        "seed": spec["seed"],
        "mode": spec["mode"],
        "opponents": opponents,
        "payload": payload,
        "limit": spec["limit"],
        "stagnant": spec["stagnant"],
        "speed_minutes": spec["speed_minutes"],
        "speed_max": spec["speed_max"],
        "time_limit": spec.get("time_limit"),
        "expire_after": expire_after,
        "cancel_after": cancel_after,
        "script": spec["script"],
        "trials": trials,
        "trace": trace,
        "final": snapshot(session),
    }


# {
#   責務: [session_cases: 探索の流れの参照結果を全ケース分作ります]
#   処理: [1: 各ケースを実行する]
#   引数: []
#   戻り値: [list[dict]: ケースごとの記録]
# }
def session_cases() -> list[dict]:
    return [run_session(spec) for spec in SESSION_CASES]


# {
#   責務: [adjust_cases: 調整サービスの参照結果を作ります]
#   処理: [1: 依頼ごとに合成チームを作って調整を呼ぶ; 2: 変更数・基準値・要約・選手一覧・設定を記録する]
#   引数: []
#   戻り値: [list[dict]: 依頼と結果]
# }
def adjust_cases() -> list[dict]:
    options = load_tuner_options()
    rows = []
    for spec in ADJUST_CASES:
        payload = synthetic_team(spec["seed"])
        source = deepcopy(payload["選手一覧"])
        rng = random.Random(spec["seed"])
        outcome = service.adjust_team_payload(payload, AdjustRequest(**spec["request"]), options=options, rng=rng)
        rows.append(
            {
                "name": spec["name"],
                "request": spec["request"],
                "seed": spec["seed"],
                "input": source,
                "changes": outcome.changes,
                "changed_players": outcome.changed_players,
                "targets": outcome.targets,
                "include_hidden": outcome.include_hidden,
                "before": {key: [value[0], value[1]] for key, value in outcome.before.items()},
                "after": {key: [value[0], value[1]] for key, value in outcome.after.items()},
                "players": payload["選手一覧"],
                "settings": payload["チームチューナー"],
                "probe": probe(rng),
            }
        )
    return rows


# {
#   責務: [document: 全ての参照結果を一つの辞書にまとめます]
#   処理: [1: 契約の鮮度を確かめる; 2: 各領域の参照結果を集める; 3: 件数を配列長から入れる]
#   引数: []
#   戻り値: [dict: fixtureの本体]
# }
def document() -> dict:
    if not check_contract():
        raise ValueError("Godot team editor contract is stale; regenerate explicitly with godot_team_editor_contract --write")
    parts = {
        "auto_adjust": auto_adjust_cases(),
        "mutate": mutate_cases(),
        "priority": priority_cases(),
        "score": score_cases(),
        "adjust": adjust_cases(),
        "session": session_cases(),
    }
    parts["summary"] = summary_case()
    parts["enforce"] = enforce_cases()
    parts["counts"] = {
        key: len(parts[key]) for key in ("auto_adjust", "mutate", "priority", "score", "adjust", "session", "enforce")
    }
    return parts


# {
#   責務: [write_fixture: 参照結果をGodot検査用のJSONとして隔離フォルダへ書き出します]
#   処理: [1: 出力先を作り直す; 2: 本体を厳密なJSONとして書く; 3: 書いたパスを返す]
#   引数: []
#   戻り値: [Path: 書き出したfixtureのパス]
# }
def write_fixture() -> Path:
    FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
    output = FIXTURE_ROOT / "tuner_oracle.json"
    text = json.dumps(document(), ensure_ascii=False, separators=(",", ":"), allow_nan=False)
    output.write_text(text + "\n", encoding="utf-8")
    return output


__all__ = ("document", "write_fixture", "run_session", "RecordingExecutor")
