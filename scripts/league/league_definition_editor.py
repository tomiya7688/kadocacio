"""リーグ定義（リーグ一覧・トーナメント一覧）の編集規則。画面とコマンドが共有し、ファイル・セーブ・pygameには触れない。

進行中のセーブの処理（選択、日程の作り直し、保存、開幕後の拒否）は LeagueManager が受け持つ。
各関数は、検査を全て終えてから定義を変える。途中で失敗した時は定義を変えない。
"""

from __future__ import annotations

from scripts.league.league_rules import (
    LEAGUE_NAME_MAX_LENGTH,
    MAX_LEAGUES,
    MAX_TOURNAMENTS,
    PARTICIPATION_MODES,
    RANK_LIMIT_MAX,
    RANK_LIMIT_MIN,
    TOURNAMENT_NAME_MAX_LENGTH,
)

# 新しいリーグの表示色を順に使う（個数が上限を超えた時は先頭へ戻る）。
LEAGUE_COLOR_PALETTE = ("#E35D5B", "#4C83D1", "#50A56C", "#B17AD4", "#D99B39", "#42A7A1", "#D36F9B")
DEFAULT_LEAGUE_START_DAY = 14
DEFAULT_LEAGUE_LAST_DAY = 330
DEFAULT_TOURNAMENT_COLOR = "#D87C3F"
DEFAULT_TOURNAMENT_PARTICIPATION = "リーグ全体"
DEFAULT_TOURNAMENT_RANK_LIMIT = 4
DEFAULT_TOURNAMENT_START_DAY = 40
# 開始希望日の下限と、入れ替え戦の日からの余裕（既存の画面と同じ値）。
PLAYOFF_MARGIN_DAYS = 14


# {
#   責務: [LeagueEditError: 編集規則に違反したことを表す。メッセージは画面に出す文と同じ]
#   フィールド: [なし（メッセージだけを持つ）]
# }
class LeagueEditError(ValueError):
    pass


# {
#   責務: [league_names: リーグ一覧の名前を順に返す]
#   処理: [1: 各項目の「リーグ名」を文字列にして一覧にする]
#   引数: [definitions: リーグ一覧]
#   戻り値: [list[str]: リーグ名の一覧]
# }
def league_names(definitions: list[dict]) -> list[str]:
    return [str(entry["リーグ名"]) for entry in definitions]


# {
#   責務: [tournament_names: トーナメント一覧の名前を順に返す]
#   処理: [1: 各項目の「トーナメント名」を文字列にして一覧にする]
#   引数: [tournaments: トーナメント一覧]
#   戻り値: [list[str]: トーナメント名の一覧]
# }
def tournament_names(tournaments: list[dict]) -> list[str]:
    return [str(entry["トーナメント名"]) for entry in tournaments]


# {
#   責務: [_find_by: 指定の項目の値が一致する最初の項目を探す]
#   処理: [1: 一覧を先頭から見て、key の値が name と等しい最初の項目を返す]
#   引数: [entries: 項目の一覧; key: 名前を持つキー; name: 探す名前]
#   戻り値: [dict | None: 見つかった項目。無ければNone]
# }
def _find_by(entries: list[dict], key: str, name: object) -> dict | None:
    return next((entry for entry in entries if entry.get(key) == name), None)


# {
#   責務: [_require_name: 整えた名前が空でなく、| を含まないことを確かめる]
#   処理: [1: 空なら空の文を、2: | を含めば | の文を例外にする]
#   引数: [name: 整えた名前; empty_message: 空の時の文; bar_message: | を含む時の文]
#   戻り値: [None: 問題が無ければ何もしない]
#   エラー: [LeagueEditError: 空、または | を含む]
# }
def _require_name(name: str, empty_message: str, bar_message: str) -> None:
    if not name:
        raise LeagueEditError(empty_message)
    if "|" in name:
        raise LeagueEditError(bar_message)


# {
#   責務: [add_league: リーグ一覧の末尾に新しいリーグを足す]
#   処理: [1: 名前を整え空・| ・重複・上限を確かめる; 2: 表示色・上位リーグ（直前のリーグ）を決めて末尾に足す]
#   引数: [definitions: リーグ一覧（変更する）; league_name: 追加する名前]
#   戻り値: [str: 整えた名前]
#   エラー: [LeagueEditError: 名前の誤り・重複・上限超過（一覧は変えない）]
# }
def add_league(definitions: list[dict], league_name: object) -> str:
    name = str(league_name).strip()[:LEAGUE_NAME_MAX_LENGTH]
    _require_name(name, "リーグ名が空です", "リーグ名に | は使用できません")
    existing = league_names(definitions)
    if name in existing:
        raise LeagueEditError("同じ名前のリーグが既にあります")
    if len(definitions) >= MAX_LEAGUES:
        raise LeagueEditError(f"リーグは最大{MAX_LEAGUES}個までです")
    definitions.append(
        {
            "リーグ名": name,
            "表示色": LEAGUE_COLOR_PALETTE[len(definitions) % len(LEAGUE_COLOR_PALETTE)],
            "開幕日": DEFAULT_LEAGUE_START_DAY,
            "最終節日": DEFAULT_LEAGUE_LAST_DAY,
            "上位リーグ": existing[-1] if existing else "",
            "所属チーム": [],
        }
    )
    return name


# {
#   責務: [rename_league: リーグ名を変え、上位リーグと大会の参加元の参照も新しい名前へ直す]
#   処理: [1: 変更するリーグの存在と新しい名前を確かめる; 2: リーグ名・上位リーグ・大会の参加元を書き換える]
#   引数: [definitions: リーグ一覧（変更する）; tournaments: トーナメント一覧（参照を直す）; old_name: 変更前の名前; new_name: 新しい名前]
#   戻り値: [str: 整えた新しい名前]
#   エラー: [LeagueEditError: 存在しない・空・| ・重複（何も変えない）]
# }
def rename_league(definitions: list[dict], tournaments: list[dict], old_name: object, new_name: object) -> str:
    old = str(old_name)
    name = str(new_name).strip()[:LEAGUE_NAME_MAX_LENGTH]
    if old not in league_names(definitions):
        raise LeagueEditError("変更するリーグが見つかりません")
    _require_name(name, "リーグ名が空です", "リーグ名に | は使用できません")
    if name != old and name in league_names(definitions):
        raise LeagueEditError("同じ名前のリーグが既にあります")
    _find_by(definitions, "リーグ名", old)["リーグ名"] = name
    for definition in definitions:
        if definition.get("上位リーグ") == old:
            definition["上位リーグ"] = name
    for tournament in tournaments:
        if tournament.get("対象リーグ") == old:
            tournament["対象リーグ"] = name
        tournament["対象リーグ一覧"] = [name if value == old else value for value in tournament.get("対象リーグ一覧", [])]
    return name


# {
#   責務: [delete_league: リーグを一覧から外し、参照を整える（最後の1件は消せない）]
#   処理: [1: 存在と最後の1件でないかを確かめる; 2: 一覧から外し、上位リーグを空にする; 3: 大会の参加元を残りの先頭リーグ（無ければ空）へ直す]
#   引数: [definitions: リーグ一覧（変更する）; tournaments: トーナメント一覧（参照を直す）; league_name: 削除する名前]
#   戻り値: [None: 定義を変える]
#   エラー: [LeagueEditError: 存在しない・最後の1件（何も変えない）]
# }
def delete_league(definitions: list[dict], tournaments: list[dict], league_name: object) -> None:
    if league_name not in league_names(definitions):
        raise LeagueEditError("削除するリーグが見つかりません")
    if len(definitions) <= 1:
        raise LeagueEditError("最後のリーグは削除できません")
    definitions[:] = [entry for entry in definitions if entry.get("リーグ名") != league_name]
    for definition in definitions:
        if definition.get("上位リーグ") == league_name:
            definition["上位リーグ"] = ""
    replacement = league_names(definitions)[0] if definitions else ""
    for tournament in tournaments:
        if tournament.get("対象リーグ") == league_name:
            tournament["対象リーグ"] = replacement
        tournament["対象リーグ一覧"] = [value for value in tournament.get("対象リーグ一覧", []) if value != league_name]


# {
#   責務: [add_tournament: トーナメント一覧の末尾に新しい大会を足す]
#   処理: [1: 名前を整え空・| ・リーグ名や大会名との重複・上限を確かめる; 2: 参加元を先頭のリーグにして末尾に足す]
#   引数: [definitions: リーグ一覧（参加元の決定に使う）; tournaments: トーナメント一覧（変更する）; tournament_name: 追加する名前]
#   戻り値: [str: 整えた名前]
#   エラー: [LeagueEditError: 名前の誤り・重複・上限超過（一覧は変えない）]
# }
def add_tournament(definitions: list[dict], tournaments: list[dict], tournament_name: object) -> str:
    name = str(tournament_name).strip()[:TOURNAMENT_NAME_MAX_LENGTH]
    _require_name(name, "トーナメント名が空です", "トーナメント名に | は使用できません")
    if name in tournament_names(tournaments) or name in league_names(definitions):
        raise LeagueEditError("同じ名前の大会が既にあります")
    if len(tournaments) >= MAX_TOURNAMENTS:
        raise LeagueEditError(f"トーナメントは最大{MAX_TOURNAMENTS}個までです")
    leagues = league_names(definitions)
    source = leagues[0] if leagues else ""
    tournaments.append(
        {
            "トーナメント名": name,
            "表示色": DEFAULT_TOURNAMENT_COLOR,
            "参加方式": DEFAULT_TOURNAMENT_PARTICIPATION,
            "対象リーグ": source,
            "対象リーグ一覧": [source] if source else [],
            "前年順位上限": DEFAULT_TOURNAMENT_RANK_LIMIT,
            "開始希望日": DEFAULT_TOURNAMENT_START_DAY,
        }
    )
    return name


# {
#   責務: [delete_tournament: トーナメント一覧から大会を外す]
#   処理: [1: 存在を確かめる; 2: 一覧から外す]
#   引数: [tournaments: トーナメント一覧（変更する）; tournament_name: 削除する名前]
#   戻り値: [None: 定義を変える]
#   エラー: [LeagueEditError: 存在しない（一覧は変えない）]
# }
def delete_tournament(tournaments: list[dict], tournament_name: object) -> None:
    if tournament_name not in tournament_names(tournaments):
        raise LeagueEditError("削除するトーナメントが見つかりません")
    tournaments[:] = [entry for entry in tournaments if entry.get("トーナメント名") != tournament_name]


# {
#   責務: [rename_tournament: 大会の名前を変える]
#   処理: [1: 対象の存在と新しい名前（空・| ・重複）を確かめる; 2: 名前を書き換える]
#   引数: [definitions: リーグ一覧（名前の重複確認に使う）; tournaments: トーナメント一覧（変更する）; old_name: 変更前の名前; new_name: 新しい名前]
#   戻り値: [str: 整えた新しい名前]
#   エラー: [LeagueEditError: 存在しない・空・| ・重複（何も変えない）]
# }
def rename_tournament(definitions: list[dict], tournaments: list[dict], old_name: object, new_name: object) -> str:
    definition = _find_by(tournaments, "トーナメント名", old_name)
    name = str(new_name).strip()[:TOURNAMENT_NAME_MAX_LENGTH]
    if definition is None:
        raise LeagueEditError("変更するトーナメントが見つかりません")
    _require_name(name, "トーナメント名が空です", "トーナメント名に | は使用できません")
    if name != old_name and (name in tournament_names(tournaments) or name in league_names(definitions)):
        raise LeagueEditError("同じ名前の大会が既にあります")
    definition["トーナメント名"] = name
    return name


# {
#   責務: [configure_tournament: 大会の参加元・参加方式・前年順位上限・開始希望日を設定する]
#   処理: [1: 大会の存在と指定の値を全て確かめる; 2: 確かめた後にだけ、指定された項目をまとめて書き換える（順位と日は範囲に収める）]
#   引数: [definitions: リーグ一覧（参加元の存在確認に使う）; tournaments: トーナメント一覧（変更する）; tournament_name: 対象の大会名;
#     source_league: 参加元を1つにする名前（Noneなら変えない）; source_leagues: 参加元の一覧（Noneなら変えない。source_leagueより優先）;
#     participation: 参加方式（Noneなら変えない）; rank_limit: 前年順位上限（Noneなら変えない）;
#     preferred_day: 開始希望日（Noneなら変えない）; preferred_day_limit: 開始希望日の上限]
#   戻り値: [None: 定義を変える]
#   エラー: [LeagueEditError: 大会・参加元・参加方式の誤り（何も変えない）]
# }
def configure_tournament(
    definitions: list[dict],
    tournaments: list[dict],
    tournament_name: object,
    *,
    source_league: object | None = None,
    source_leagues: list | None = None,
    participation: str | None = None,
    rank_limit: int | None = None,
    preferred_day: int | None = None,
    preferred_day_limit: int,
) -> None:
    definition = _find_by(tournaments, "トーナメント名", tournament_name)
    if definition is None:
        raise LeagueEditError("トーナメントが見つかりません")
    leagues = league_names(definitions)
    changes: dict = {}
    if source_league is not None:
        if source_league not in leagues:
            raise LeagueEditError("対象リーグが見つかりません")
        changes["対象リーグ"] = source_league
        changes["対象リーグ一覧"] = [source_league]
    if source_leagues is not None:
        wanted = {str(value) for value in source_leagues}
        cleaned = [name for name in leagues if name in wanted]
        if not cleaned:
            raise LeagueEditError("参加元リーグを1つ以上選んでください")
        changes["対象リーグ一覧"] = cleaned
        changes["対象リーグ"] = cleaned[0]
    if participation is not None:
        if participation not in PARTICIPATION_MODES:
            raise LeagueEditError("参加方式が不正です")
        changes["参加方式"] = participation
    if rank_limit is not None:
        changes["前年順位上限"] = max(RANK_LIMIT_MIN, min(RANK_LIMIT_MAX, int(rank_limit)))
    if preferred_day is not None:
        changes["開始希望日"] = max(1, min(preferred_day_limit, int(preferred_day)))
    definition.update(changes)


# {
#   責務: [preferred_day_limit_for: 開始希望日の上限（入れ替え戦の日から余裕を引いた日）を求める]
#   処理: [1: 入れ替え戦の日から PLAYOFF_MARGIN_DAYS を引く]
#   引数: [playoff_day: 入れ替え戦の日]
#   戻り値: [int: 開始希望日の上限]
# }
def preferred_day_limit_for(playoff_day: int) -> int:
    return playoff_day - PLAYOFF_MARGIN_DAYS


# {
#   責務: [add_team_to_league: リーグの所属チームに追加する（既に入っていれば何もしない）]
#   処理: [1: リーグを探す（無ければ誤り）; 2: 所属チームの一覧を作り（無ければ空）、未所属の時だけ追加する]
#   引数: [definitions: リーグ一覧（変更する）; league_name: 配置先のリーグ名; team_id: 追加するチームID]
#   戻り値: [bool: 追加したらTrue、既に所属していたらFalse]
#   エラー: [LeagueEditError: 配置先のリーグが無い]
# }
def add_team_to_league(definitions: list[dict], league_name: object, team_id: str) -> bool:
    definition = _find_by(definitions, "リーグ名", league_name)
    if definition is None:
        raise LeagueEditError("配置先リーグが見つかりません")
    members = definition.setdefault("所属チーム", [])
    if team_id in [str(value) for value in members]:
        return False
    members.append(team_id)
    return True


# {
#   責務: [remove_team_from_league: リーグの所属チームから外す（入っていなければ何もしない）]
#   処理: [1: リーグを探す（無ければ誤り）; 2: 所属チームを文字列の一覧にして、一致しないものだけ残す]
#   引数: [definitions: リーグ一覧（変更する）; league_name: 対象のリーグ名; team_id: 外すチームID]
#   戻り値: [bool: 外したらTrue、元から所属していなければFalse]
#   エラー: [LeagueEditError: 対象のリーグが無い]
# }
def remove_team_from_league(definitions: list[dict], league_name: object, team_id: str) -> bool:
    definition = _find_by(definitions, "リーグ名", league_name)
    if definition is None:
        raise LeagueEditError("配置先リーグが見つかりません")
    members = [str(value) for value in definition.setdefault("所属チーム", [])]
    kept = [value for value in members if value != team_id]
    definition["所属チーム"] = kept
    return len(kept) != len(members)


# {
#   責務: [clear_team_from_all: どのリーグの所属からもチームを外す]
#   処理: [1: 各リーグの所属チームから、文字列で一致するIDを除く]
#   引数: [definitions: リーグ一覧（変更する）; team_id: 外すチームID]
#   戻り値: [None: 定義を変える]
# }
def clear_team_from_all(definitions: list[dict], team_id: str) -> None:
    for definition in definitions:
        definition["所属チーム"] = [value for value in definition.get("所属チーム", []) if str(value) != team_id]
