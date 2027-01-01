"""リーグ定義の規則と定数。GUI（league_manager）と読むだけのCLIが共有し、pygameに依存しない。"""

from __future__ import annotations

YEAR_DAYS = 365
MAX_LEAGUES = 999
MAX_TOURNAMENTS = 999
LEAGUE_NAME_MAX_LENGTH = 30
TOURNAMENT_NAME_MAX_LENGTH = 30
TEMPLATE_NAME_MAX_LENGTH = 40
# 名前に使えない文字。セーブの区切りと衝突するため、GUIも拒否する。
FORBIDDEN_NAME_CHARACTER = "|"
PARTICIPATION_MODES = ("リーグ全体", "前年順位")
RANK_LIMIT_MIN = 1
RANK_LIMIT_MAX = 999
# 年の曜日は1年ごとに1つずつ進み、7年で元に戻るため、この年数を一周として範囲を求める。
CALENDAR_CYCLE_YEARS = 7


# {
#   責務: [tournament_sources: トーナメントの対象リーグの一覧を、ゲームと同じ読み方で求める]
#   処理: [1: 対象リーグ一覧が空でない一覧ならそれを使う; 2: 空の一覧または無い場合は対象リーグを1件として使う; 3: 一覧でない値は対象リーグを使う]
#   引数: [entry: トーナメントの辞書]
#   戻り値: [list: 対象リーグの値の一覧（値は検査前の生の値のまま）]
# }
def tournament_sources(entry: dict) -> list:
    raw = entry.get("対象リーグ一覧")
    if isinstance(raw, list) and raw:
        return list(raw)
    return [entry.get("対象リーグ", "")]


# {
#   責務: [start_day_key: リーグの開幕日として読むキーを求める（旧キーの開始日は開幕日が無い時だけ使う）]
#   処理: [1: 開幕日があれば開幕日; 2: 無く開始日があれば開始日（旧い書き方）; 3: どちらも無ければNone]
#   引数: [entry: リーグの辞書]
#   戻り値: [str | None: 読むキー。どちらも無ければNone]
# }
def start_day_key(entry: dict) -> str | None:
    if "開幕日" in entry:
        return "開幕日"
    if "開始日" in entry:
        return "開始日"
    return None


# {
#   責務: [promotion_playoff_day: 指定の年の入れ替え戦の日（12月の第2土曜）を求める]
#   処理: [1: 1年目の1月1日の曜日から指定年の1月1日の曜日を求める; 2: 12月1日の曜日から第2土曜の日を求める]
#   引数: [year: 年（1から始まる）]
#   戻り値: [int: 日数で数えた入れ替え戦の日。342〜348の範囲]
# }
def promotion_playoff_day(year: int) -> int:
    """Day number of the second Saturday in December.

    year1 starts on Monday and this 365-day calendar advances weekdays by
    one each year.  The result is always between day 342 and day 348.
    """
    jan_first_weekday = (max(1, int(year)) - 1) % 7  # Monday == 0
    december_first_weekday = (jan_first_weekday + 334) % 7
    return 335 + ((5 - december_first_weekday) % 7) + 7


# {
#   責務: [playoff_day_bounds: 一周の全ての年にわたる入れ替え戦の日の最小と最大を求める]
#   処理: [1: 一周の年ごとに入れ替え戦の日を求める; 2: 最小と最大を返す]
#   引数: []
#   戻り値: [tuple[int, int]: 最小の入れ替え戦の日と最大の入れ替え戦の日]
# }
def playoff_day_bounds() -> tuple[int, int]:
    days = [promotion_playoff_day(year) for year in range(1, CALENDAR_CYCLE_YEARS + 1)]
    return min(days), max(days)
