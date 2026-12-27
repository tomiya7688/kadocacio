"""1つのリーグ定義（テンプレート）を、補正の前の元のJSONで検査する処理。pygameに依存しない。"""

from __future__ import annotations

from scripts.core.color_text import parse_hex_color
from scripts.league import league_rules
from scripts.league.league_definition_problem import LEVEL_ERROR, LEVEL_WARNING, DefinitionProblem, make_problem

# 色が読めなかった時に比べるための印。既定色とは別で、読めたかどうかを判定するためだけに使う。
UNREADABLE_COLOR = (-1, -1, -1)


# {
#   責務: [DefinitionChecker: 1つのテンプレートの元のJSONを、補正の前の値で検査して問題を集める]
#   処理: [1: 最上位の形と数の上限を調べる; 2: リーグを一件ずつ調べ、名前・日付・上位リーグ・所属チームを確かめる;
#     3: トーナメントを一件ずつ調べ、名前・参加方式・対象リーグ・順位・開始希望日を確かめる; 4: 名前の衝突を調べる]
#   フィールド: [template_id: 検査するID; team_ids: 存在するチームIDの集合（不明ならNone）; problems: 集めた問題]
# }
class DefinitionChecker:
    # {
    #   責務: [__init__: 検査の対象と結果の置き場を用意する]
    #   処理: [1: IDとチームIDの集合を保持する; 2: 問題の一覧を空で作る]
    #   引数: [template_id: 検査するID; team_ids: 存在するチームIDの集合（Noneなら所属チームは確かめない）]
    #   戻り値: [None: 検査器を初期化する]
    # }
    def __init__(self, template_id: str, team_ids: frozenset[str] | None) -> None:
        self.template_id = template_id
        self.team_ids = team_ids
        self.problems: list[DefinitionProblem] = []

    # {
    #   責務: [_add: 問題を一件追加する]
    #   処理: [1: 対象のファイルとIDを添えて問題にする]
    #   引数: [level: 誤りか注意か; location: JSON内の場所; rule: 分類名; reason: 理由]
    #   戻り値: [None: 問題の一覧へ追加する]
    # }
    def _add(self, level: str, location: str, rule: str, reason: str) -> None:
        self.problems.append(make_problem(level, self.template_id, "", location, rule, reason))

    # {
    #   責務: [_name: 名前の空・使えない文字・長さを調べる]
    #   処理: [1: 文字列でなければ誤り; 2: 空白だけなら誤り; 3: 区切り文字があれば誤り; 4: 上限を超えたら注意]
    #   引数: [location: JSON内の場所; value: 名前の値; max_length: 名前の上限字数]
    #   戻り値: [str | None: 文字列として使える名前。使えなければNone]
    # }
    def _name(self, location: str, value: object, max_length: int) -> str | None:
        if value is None or (isinstance(value, str) and not value.strip()):
            self._add(LEVEL_ERROR, location, "name-empty", "名前が空です（ゲームはこの項目を読み飛ばします）")
            return None
        if not isinstance(value, str):
            self._add(LEVEL_ERROR, location, "invalid-type", "名前は文字列にしてください")
            return None
        if league_rules.FORBIDDEN_NAME_CHARACTER in value:
            self._add(LEVEL_ERROR, location, "name-forbidden-character", "名前に | は使えません")
            return value
        if len(value.strip()) > max_length:
            self._add(
                LEVEL_WARNING,
                location,
                "name-too-long",
                f"名前が{max_length}字を超えています（作成画面では{max_length}字に切ります）",
            )
        return value

    # {
    #   責務: [_integer: 日付・順位・日の値が整数かを調べる]
    #   処理: [1: 真偽値と文字列・数以外は誤り; 2: 整数へ変えられなければ誤り; 3: 整数を返す]
    #   引数: [location: JSON内の場所; value: 値]
    #   戻り値: [int | None: 整数。整数でなければNone]
    # }
    def _integer(self, location: str, value: object) -> int | None:
        if isinstance(value, bool) or not isinstance(value, (int, float, str)):
            self._add(LEVEL_ERROR, location, "not-integer", "整数にしてください")
            return None
        try:
            number = float(value) if isinstance(value, float) else int(value)
        except ValueError:
            self._add(LEVEL_ERROR, location, "not-integer", "整数にしてください")
            return None
        if isinstance(number, float):
            if not number.is_integer():
                self._add(LEVEL_ERROR, location, "not-integer", "整数にしてください")
                return None
            return int(number)
        return number

    # {
    #   責務: [_color: 表示色の形式を調べる]
    #   処理: [1: 無ければ注意; 2: 読めない形式ならゲームが既定色を使うため注意]
    #   引数: [location: JSON内の場所; entry: 項目の辞書]
    #   戻り値: [None: 問題があれば一覧へ追加する]
    # }
    def _color(self, location: str, entry: dict) -> None:
        if "表示色" not in entry:
            self._add(LEVEL_WARNING, location, "color-missing", "表示色がありません（既定の色を使います）")
            return
        if parse_hex_color(str(entry["表示色"]), UNREADABLE_COLOR) == UNREADABLE_COLOR:
            self._add(LEVEL_WARNING, location, "color-invalid", "表示色が#RRGGBB形式ではありません（既定の色を使います）")

    # {
    #   責務: [_team_ids: 所属チームの形、重複、存在を調べる]
    #   処理: [1: 一覧でなければ誤り; 2: 文字列でない・同じリーグ内で重複する値は誤り; 3: 存在しないIDは注意]
    #   引数: [location: JSON内の場所; value: 所属チームの値]
    #   戻り値: [None: 問題があれば一覧へ追加する]
    # }
    def _team_ids(self, location: str, value: object) -> None:
        if value is None:
            return
        if not isinstance(value, list):
            self._add(LEVEL_ERROR, location, "invalid-type", "所属チームは一覧にしてください")
            return
        seen: set[str] = set()
        for index, team_id in enumerate(value):
            item_location = f"{location}[{index}]"
            if not isinstance(team_id, str):
                self._add(LEVEL_ERROR, item_location, "invalid-type", "チームIDは文字列にしてください")
                continue
            if team_id in seen:
                self._add(LEVEL_ERROR, item_location, "team-duplicate", "同じリーグ内で同じチームIDが重複しています")
            seen.add(team_id)
            if self.team_ids is not None and team_id not in self.team_ids:
                self._add(LEVEL_WARNING, item_location, "team-unknown", "存在しないチームIDです（ゲームは読み飛ばします）")

    # {
    #   責務: [_check_leagues: リーグ一覧を一件ずつ検査し、リーグ名の一覧を返す]
    #   処理: [1: 項目の形と名前を調べる; 2: 日付の範囲と前後を調べる; 3: 上位リーグの存在・自分自身・循環を調べる; 4: 所属チームを調べる]
    #   引数: [leagues: リーグ一覧の値（一覧でなければ検査しない）]
    #   戻り値: [list[str]: 読めたリーグ名の一覧]
    # }
    def _check_leagues(self, leagues: list) -> list[str]:
        records: list[tuple[int, str, dict]] = []
        for index, entry in enumerate(leagues):
            location = f"リーグ一覧[{index}]"
            if not isinstance(entry, dict):
                self._add(LEVEL_ERROR, location, "invalid-entry", "項目はオブジェクトにしてください（ゲームは読み飛ばします）")
                continue
            name = self._name(f"{location}.リーグ名", entry.get("リーグ名"), league_rules.LEAGUE_NAME_MAX_LENGTH)
            if name is None:
                continue
            if any(name == other for _, other, _ in records):
                self._add(LEVEL_ERROR, f"{location}.リーグ名", "duplicate-league-name", "同じ名前のリーグがあります")
            records.append((index, name, entry))
            self._color(location, entry)
            self._check_schedule(location, entry)
            self._team_ids(f"{location}.所属チーム", entry.get("所属チーム", []))
        names = [name for _, name, _ in records]
        self._check_upper_leagues(records, names)
        return names

    # {
    #   責務: [_check_schedule: リーグの開幕日と最終節日の範囲と前後を調べる]
    #   処理: [1: 開幕日の整数と範囲を調べる; 2: 最終節日の整数と範囲と開幕日との前後を調べる; 3: 年によって補正される日を注意にする]
    #   引数: [location: JSON内の場所; entry: リーグの辞書]
    #   戻り値: [None: 問題があれば一覧へ追加する]
    # }
    def _check_schedule(self, location: str, entry: dict) -> None:
        playoff_min, _ = league_rules.playoff_day_bounds()
        final_limit = playoff_min - 7
        start_day = None
        key = league_rules.start_day_key(entry)
        if key is None:
            self._add(LEVEL_WARNING, f"{location}.開幕日", "start-day-missing", "開幕日がありません（既定の日を使います）")
        else:
            start_location = f"{location}.{key}"
            if key == "開始日":
                self._add(
                    LEVEL_WARNING,
                    start_location,
                    "start-day-legacy",
                    "古い書き方の開始日です（開幕日が無いためゲームは開始日を読みます）。開幕日へ書き換えてください",
                )
            start_day = self._integer(start_location, entry[key])
            if start_day is not None and not 1 <= start_day <= league_rules.YEAR_DAYS:
                self._add(LEVEL_ERROR, start_location, "date-out-of-range", "開幕日は1年の日数の範囲にしてください")
                start_day = None
        if start_day is not None and start_day > final_limit:
            self._add(LEVEL_WARNING, f"{location}.{key}", "start-day-clamped", "年によって入れ替え戦の前の日に補正されます")
        if "最終節日" not in entry:
            self._add(LEVEL_WARNING, f"{location}.最終節日", "final-day-missing", "最終節日がありません（既定の日を使います）")
            return
        final_day = self._integer(f"{location}.最終節日", entry["最終節日"])
        if final_day is None:
            return
        if not 1 <= final_day <= league_rules.YEAR_DAYS:
            self._add(LEVEL_ERROR, f"{location}.最終節日", "date-out-of-range", "最終節日は1年の日数の範囲にしてください")
        elif start_day is not None and final_day < start_day:
            self._add(LEVEL_ERROR, f"{location}.最終節日", "date-order", "最終節日が開幕日より前です")
        elif final_day > final_limit:
            self._add(LEVEL_WARNING, f"{location}.最終節日", "final-day-clamped", "年によって入れ替え戦の前の日に補正されます")

    # {
    #   責務: [_check_upper_leagues: 上位リーグが存在し、自分自身や循環になっていないかを調べる]
    #   処理: [1: 空でない上位リーグが存在するかを見る; 2: 自分自身を指していないかを見る; 3: 上位をたどって戻るかを見る]
    #   引数: [records: 読めたリーグの位置・名前・辞書の組; names: 読めたリーグ名の一覧（順序は問わない）]
    #   戻り値: [None: 問題があれば一覧へ追加する]
    # }
    def _check_upper_leagues(self, records: list[tuple[int, str, dict]], names: list[str]) -> None:
        upper_of: dict[str, str] = {}
        for index, name, entry in records:
            location = f"リーグ一覧[{index}]"
            value = entry.get("上位リーグ", "")
            if value is None:
                value = ""
            if not isinstance(value, str):
                self._add(LEVEL_ERROR, f"{location}.上位リーグ", "invalid-type", "上位リーグは文字列にしてください")
                continue
            upper = value.strip()
            if not upper:
                continue
            if upper == name:
                self._add(LEVEL_ERROR, f"{location}.上位リーグ", "upper-league-self", "自分自身を上位リーグにはできません")
            elif upper not in names:
                self._add(LEVEL_ERROR, f"{location}.上位リーグ", "upper-league-missing", "上位リーグが存在しません")
            else:
                upper_of[name] = upper
        for index, name, _ in records:
            visited = [name]
            cursor = upper_of.get(name, "")
            while cursor:
                if cursor in visited:
                    self._add(
                        LEVEL_ERROR,
                        f"リーグ一覧[{index}].上位リーグ",
                        "upper-league-cycle",
                        "上位リーグの関係が循環しています",
                    )
                    break
                visited.append(cursor)
                cursor = upper_of.get(cursor, "")

    # {
    #   責務: [_check_tournaments: トーナメント一覧を一件ずつ検査する]
    #   処理: [1: 名前と色を調べる; 2: 参加方式を調べる; 3: 対象リーグが存在し、少なくとも1つは参加できるかを調べる; 4: 順位と開始希望日の範囲を調べる]
    #   引数: [tournaments: トーナメント一覧の値; league_names: 読めたリーグ名の一覧]
    #   戻り値: [list[str]: 読めたトーナメント名の一覧]
    # }
    def _check_tournaments(self, tournaments: list, league_names: list[str]) -> list[str]:
        names: list[str] = []
        playoff_min, _ = league_rules.playoff_day_bounds()
        preferred_limit = playoff_min - 14
        for index, entry in enumerate(tournaments):
            location = f"トーナメント一覧[{index}]"
            if not isinstance(entry, dict):
                self._add(LEVEL_ERROR, location, "invalid-entry", "項目はオブジェクトにしてください（ゲームは読み飛ばします）")
                continue
            name = self._name(
                f"{location}.トーナメント名", entry.get("トーナメント名"), league_rules.TOURNAMENT_NAME_MAX_LENGTH
            )
            if name is None:
                continue
            if name in names:
                self._add(LEVEL_ERROR, f"{location}.トーナメント名", "duplicate-tournament-name", "同じ名前の大会があります")
            names.append(name)
            self._color(location, entry)
            if "参加方式" in entry and entry["参加方式"] not in league_rules.PARTICIPATION_MODES:
                self._add(
                    LEVEL_ERROR,
                    f"{location}.参加方式",
                    "participation-invalid",
                    "参加方式が不正です（ゲームは全体として扱います）",
                )
            self._check_sources(location, entry, league_names)
            self._check_rank_limit(location, entry)
            if "開始希望日" in entry:
                preferred = self._integer(f"{location}.開始希望日", entry["開始希望日"])
                if preferred is not None and not 1 <= preferred <= preferred_limit:
                    self._add(
                        LEVEL_WARNING, f"{location}.開始希望日", "preferred-day-clamped", "年によって補正される範囲の外です"
                    )
        for name in names:
            if name in league_names:
                self._add(LEVEL_ERROR, "トーナメント一覧", "name-conflict", f"リーグと同じ名前の大会があります: {name}")
        return names

    # {
    #   責務: [_check_sources: トーナメントの対象リーグの形と存在を調べる]
    #   処理: [1: 対象リーグ一覧の形を見る; 2: 存在しない対象は注意にする; 3: 参加できるリーグが一つも無ければ誤りにする]
    #   引数: [location: JSON内の場所; entry: トーナメントの辞書; league_names: 読めたリーグ名の一覧]
    #   戻り値: [None: 問題があれば一覧へ追加する]
    # }
    def _check_sources(self, location: str, entry: dict, league_names: list[str]) -> None:
        raw = entry.get("対象リーグ一覧")
        if raw is not None and not isinstance(raw, list):
            self._add(LEVEL_ERROR, f"{location}.対象リーグ一覧", "invalid-type", "対象リーグ一覧は一覧にしてください")
            return
        sources = league_rules.tournament_sources(entry)
        usable = 0
        for index, source in enumerate(sources):
            source_location = f"{location}.対象リーグ一覧[{index}]"
            if not isinstance(source, str):
                self._add(LEVEL_ERROR, source_location, "invalid-type", "対象リーグは文字列にしてください")
            elif source in league_names:
                usable += 1
            else:
                self._add(
                    LEVEL_WARNING,
                    source_location,
                    "source-league-missing",
                    "存在しない対象リーグです（ゲームは読み飛ばします）",
                )
        if usable == 0:
            self._add(LEVEL_ERROR, f"{location}.対象リーグ", "source-league-none", "参加できる対象リーグがありません")

    # {
    #   責務: [_check_rank_limit: 前年順位上限の整数と範囲を調べる]
    #   処理: [1: 値があれば整数か調べる; 2: 範囲の外は注意にする]
    #   引数: [location: JSON内の場所; entry: トーナメントの辞書]
    #   戻り値: [None: 問題があれば一覧へ追加する]
    # }
    def _check_rank_limit(self, location: str, entry: dict) -> None:
        if "前年順位上限" not in entry:
            return
        limit = self._integer(f"{location}.前年順位上限", entry["前年順位上限"])
        if limit is not None and not league_rules.RANK_LIMIT_MIN <= limit <= league_rules.RANK_LIMIT_MAX:
            self._add(LEVEL_WARNING, f"{location}.前年順位上限", "rank-limit-clamped", "範囲の外なので補正されます")

    # {
    #   責務: [check: 1つのテンプレートの元のJSON内容を検査して、問題の一覧を返す]
    #   処理: [1: IDと名前を調べる; 2: リーグ一覧の有無と上限を調べる; 3: リーグを検査する; 4: トーナメントを検査する]
    #   引数: [payload: 読んだ元のJSON内容]
    #   戻り値: [list[DefinitionProblem]: 見つけた問題（無ければ空）]
    # }
    def check(self, payload: dict) -> list[DefinitionProblem]:
        if "テンプレートID" in payload and str(payload["テンプレートID"]) != self.template_id:
            self._add(
                LEVEL_ERROR,
                "テンプレートID",
                "template-id-mismatch",
                "ファイル名と中のテンプレートIDが違います（ゲームは読み飛ばします）",
            )
        self._check_template_name(payload)
        leagues = payload.get("リーグ一覧")
        if leagues is None:
            self._add(
                LEVEL_ERROR, "リーグ一覧", "leagues-missing", "リーグ一覧がありません（ゲームは既定のリーグに置き換えます）"
            )
            leagues = []
        elif not isinstance(leagues, list):
            self._add(LEVEL_ERROR, "リーグ一覧", "invalid-type", "リーグ一覧は一覧にしてください")
            leagues = []
        elif not leagues:
            self._add(
                LEVEL_ERROR, "リーグ一覧", "leagues-empty", "リーグが1つもありません（ゲームは既定のリーグに置き換えます）"
            )
        if len(leagues) > league_rules.MAX_LEAGUES:
            self._add(LEVEL_ERROR, "リーグ一覧", "too-many-leagues", f"リーグは最大{league_rules.MAX_LEAGUES}個までです")
        league_names = self._check_leagues(leagues)
        tournaments = payload.get("トーナメント一覧", [])
        if not isinstance(tournaments, list):
            self._add(LEVEL_ERROR, "トーナメント一覧", "invalid-type", "トーナメント一覧は一覧にしてください")
            return self.problems
        if len(tournaments) > league_rules.MAX_TOURNAMENTS:
            self._add(
                LEVEL_ERROR,
                "トーナメント一覧",
                "too-many-tournaments",
                f"トーナメントは最大{league_rules.MAX_TOURNAMENTS}個までです",
            )
        self._check_tournaments(tournaments, league_names)
        return self.problems

    # {
    #   責務: [_check_template_name: テンプレート名の空・長さを調べる]
    #   処理: [1: 無ければ注意（ファイル名で代わる）; 2: 空なら誤り（ゲームは読み飛ばす）; 3: 上限を超えたら注意]
    #   引数: [payload: 元のJSON内容]
    #   戻り値: [None: 問題があれば一覧へ追加する]
    # }
    def _check_template_name(self, payload: dict) -> None:
        if "テンプレート名" not in payload:
            self._add(
                LEVEL_WARNING,
                "テンプレート名",
                "template-name-missing",
                "テンプレート名がありません（既定は標準の名前、個別はファイル名で代わります）",
            )
            return
        value = payload["テンプレート名"]
        if not isinstance(value, str) or not value.strip():
            self._add(
                LEVEL_ERROR,
                "テンプレート名",
                "name-empty",
                "テンプレート名が空か文字列ではありません（ゲームは読み飛ばします）",
            )
        elif len(value.strip()) > league_rules.TEMPLATE_NAME_MAX_LENGTH:
            self._add(
                LEVEL_WARNING,
                "テンプレート名",
                "name-too-long",
                f"テンプレート名が{league_rules.TEMPLATE_NAME_MAX_LENGTH}字を超えています",
            )
