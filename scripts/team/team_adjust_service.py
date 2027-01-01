"""チームの能力値調整（チューナーの自動調整）を画面に依存せずに行うApplication Service。

GUIのチームエディタとCLI（scripts/tools/team_adjust.py）が同じ関数を呼ぶ。計算はteam_tunerの既存関数に任せ、ここでは設定の読み書きと要約だけを行う。
"""

from __future__ import annotations

import random
from copy import deepcopy
from scripts.core.stat_scale import PLAYER_STAT_DEFAULT, PLAYER_STAT_MAX, PLAYER_STAT_MIN
from scripts.team.team_adjust_outcome import AdjustOutcome
from scripts.team.team_adjust_request import AdjustRequest
from scripts.team.team_tuner import auto_adjust_payload, payload_category_summary


# {
#   責務: [tuner_categories: チューナー設定からカテゴリ定義の一覧を作る]
#   処理: [1: options["categories"] のうち辞書だけを残す; 2: タプルにして返す]
#   引数: [options: チューナーの既定設定（tuner_defaults.json の内容）]
#   戻り値: [tuple[dict, ...]: カテゴリ定義の一覧]
# }
def tuner_categories(options: dict) -> tuple[dict, ...]:
    return tuple(category for category in options.get("categories", ()) if isinstance(category, dict))


# {
#   責務: [ensure_tuner_settings: チームのチューナー設定に既定値を補い、その辞書を返す]
#   処理: [1: 設定が無い・辞書でなければ作る; 2: 基準値の欠けたカテゴリを既定値で埋める; 3: 他の既定値（裏パラメータ・時間・終了条件・評価モード）を補う]
#   引数: [payload: チームデータ（書き換える）; options: チューナーの既定設定]
#   戻り値: [dict: チームの「チームチューナー」設定（payloadの中の同じ辞書）]
# }
def ensure_tuner_settings(payload: dict, options: dict) -> dict:
    settings = payload.setdefault("チームチューナー", {})
    if not isinstance(settings, dict):
        settings = {}
        payload["チームチューナー"] = settings
    targets = settings.setdefault("基準値ステータス", {})
    if not isinstance(targets, dict):
        targets = {}
        settings["基準値ステータス"] = targets
    default_target = int(options.get("default_target", round(PLAYER_STAT_DEFAULT)))
    for category in tuner_categories(options):
        targets.setdefault(str(category.get("id")), str(default_target))
    settings.setdefault("裏パラメータ自動調整", bool(options.get("hidden_parameters_default", True)))
    settings.setdefault("時間上限秒", str(options.get("default_time_limit_seconds", 15)))
    settings.setdefault("終了条件", "時間上限")
    settings.setdefault("評価モード", str(options.get("default_evaluation_mode", "精度重視")))
    return settings


# {
#   責務: [tuner_targets: カテゴリごとの基準値を整数の範囲内に直し、設定へ書き戻して返す]
#   処理: [1: 設定を補う; 2: 各カテゴリの値を整数にし、能力値の範囲へ丸める; 3: 直した値を設定へ文字列で書き戻す]
#   引数: [payload: チームデータ（設定を書き換える）; options: チューナーの既定設定]
#   戻り値: [dict[str, int]: カテゴリIDから基準値]
# }
def tuner_targets(payload: dict, options: dict) -> dict[str, int]:
    settings = ensure_tuner_settings(payload, options)
    values = settings["基準値ステータス"]
    default_target = options.get("default_target", round(PLAYER_STAT_DEFAULT))
    result: dict[str, int] = {}
    for category in tuner_categories(options):
        category_id = str(category.get("id"))
        try:
            value = int(values.get(category_id, default_target))
        except (TypeError, ValueError):
            value = int(default_target)
        result[category_id] = round(max(PLAYER_STAT_MIN, min(PLAYER_STAT_MAX, value)))
        values[category_id] = str(result[category_id])
    return result


# {
#   責務: [category_summaries: チームのカテゴリ別の平均とランクを返す]
#   処理: [1: カテゴリ定義を取り出す; 2: team_tunerの要約関数へ渡す]
#   引数: [payload: チームデータ（読むだけ）; options: チューナーの既定設定]
#   戻り値: [dict[str, tuple[float, str]]: カテゴリIDから（平均, ランク）]
# }
def category_summaries(payload: dict, options: dict) -> dict[str, tuple[float, str]]:
    return payload_category_summary(payload, tuner_categories(options))


# {
#   責務: [count_changed_items: 調整前後で値が実際に変わった選手×項目の数を数える]
#   処理: [1: 選手の位置ごとに両側の辞書を比べる; 2: 片側にだけあるキーや値の違うキーを数える; 3: 合計を返す]
#   引数: [before_players: 調整前の選手一覧（読むだけ）; after_players: 調整後の選手一覧（読むだけ）]
#   戻り値: [int: 値が変わった選手×項目の数]
# }
def count_changed_items(before_players: list, after_players: list) -> int:
    total = 0
    for old, new in zip(before_players, after_players):
        if not isinstance(old, dict) or not isinstance(new, dict):
            if old != new:
                total += 1
            continue
        for key in set(old) | set(new):
            if old.get(key) != new.get(key):
                total += 1
    return total


# {
#   責務: [adjust_team_payload: チューナーと同じ条件で能力値を自動調整し、結果を返す]
#   処理: [1: 依頼の基準値・裏パラメータを設定へ反映する; 2: 基準値と設定を読む; 3: 選手の範囲を決めて既存の調整関数を呼ぶ; 4: 調整前後の要約と変わった選手数を数える]
#   引数: [payload: チームデータ（能力値を書き換える）; request: 調整の条件; options: チューナーの既定設定; rng: 乱数源（GUIはエディタの乱数、CLIは--seedの乱数）]
#   戻り値: [AdjustOutcome: 調整の結果]
#   エラー: [ValueError: 選手の位置が範囲外、または scope が不正]
#   副作用: [payload の能力値・チームチューナー設定を書き換える。保存はしない]
# }
def adjust_team_payload(payload: dict, request: AdjustRequest, *, options: dict, rng: random.Random) -> AdjustOutcome:
    players = payload.get("選手一覧", [])
    if request.scope not in ("team", "player"):
        raise ValueError(f"scopeが不正です: {request.scope}")
    indices: list[int] | None = None
    if request.scope == "player":
        if request.player_index is None or not isinstance(players, list) or not 0 <= request.player_index < len(players):
            raise ValueError(f"選手の位置が範囲外です: {request.player_index}")
        indices = [request.player_index]

    settings = ensure_tuner_settings(payload, options)
    if request.targets:
        for category_id, value in request.targets.items():
            settings["基準値ステータス"][str(category_id)] = str(int(value))
    if request.include_hidden is not None:
        settings["裏パラメータ自動調整"] = bool(request.include_hidden)

    targets = tuner_targets(payload, options)
    include_hidden = bool(settings.get("裏パラメータ自動調整", True))
    before_players = deepcopy(players) if isinstance(players, list) else []
    before = category_summaries(payload, options)
    # 戻り値（正規化前に数えた件数）は使わず、下で変更の実数を数え直す。
    auto_adjust_payload(
        payload,
        targets,
        tuner_categories(options),
        player_indices=indices,
        include_hidden=include_hidden,
        rng=rng,
    )
    after_players = payload.get("選手一覧", [])
    changed_players = sum(1 for old, new in zip(before_players, after_players) if old != new)
    changed_items = count_changed_items(before_players, after_players)
    after = category_summaries(payload, options)
    return AdjustOutcome(
        changes=changed_items,
        changed_players=changed_players,
        targets=targets,
        include_hidden=include_hidden,
        before=before,
        after=after,
    )
