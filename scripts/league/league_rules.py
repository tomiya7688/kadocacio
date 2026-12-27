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
