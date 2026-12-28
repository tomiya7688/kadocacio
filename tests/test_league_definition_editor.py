import json
import tempfile
import unittest
from copy import deepcopy
from pathlib import Path
from unittest.mock import patch

from scripts.league import league_definition_editor as editor
from scripts.league.league_definition_editor import LeagueEditError
from scripts.league.league_manager import LeagueManager
from scripts.league.league_rules import LEAGUE_NAME_MAX_LENGTH, MAX_LEAGUES, MAX_TOURNAMENTS, playoff_day_bounds
from scripts.team.team_data import discover_team_choices


# {
#   責務: [sample_leagues: 試験用のリーグ一覧（Aリーグ→Bリーグの上下関係を持つ）を作る]
#   処理: [1: 2件の定義を作る]
#   引数: []
#   戻り値: [list[dict]: リーグ一覧]
# }
def sample_leagues() -> list[dict]:
    return [
        {"リーグ名": "Aリーグ", "表示色": "#E35D5B", "開幕日": 14, "最終節日": 330, "上位リーグ": "", "所属チーム": ["t1"]},
        {
            "リーグ名": "Bリーグ",
            "表示色": "#4C83D1",
            "開幕日": 14,
            "最終節日": 330,
            "上位リーグ": "Aリーグ",
            "所属チーム": ["t2"],
        },
    ]


# {
#   責務: [sample_tournaments: 試験用のトーナメント一覧（両リーグを参加元にする1件）を作る]
#   処理: [1: 1件の大会を作る]
#   引数: []
#   戻り値: [list[dict]: トーナメント一覧]
# }
def sample_tournaments() -> list[dict]:
    return [
        {
            "トーナメント名": "杯",
            "表示色": "#D87C3F",
            "参加方式": "リーグ全体",
            "対象リーグ": "Bリーグ",
            "対象リーグ一覧": ["Aリーグ", "Bリーグ"],
            "前年順位上限": 4,
            "開始希望日": 40,
        }
    ]


class DefinitionEditorTestCase(unittest.TestCase):
    # {
    #   責務: [DefinitionEditorTestCase: 編集規則の試験で、定義の一覧を毎回作り直す]
    #   フィールド: [leagues: リーグ一覧; tournaments: トーナメント一覧]
    # }
    def setUp(self) -> None:
        self.leagues = sample_leagues()
        self.tournaments = sample_tournaments()

    # {
    #   責務: [snapshot: 今の定義の複製を返し、失敗時に変わっていないことを比べる]
    #   処理: [1: リーグとトーナメントを深く複製する]
    #   引数: []
    #   戻り値: [tuple[list, list]: 複製した定義]
    # }
    def snapshot(self) -> tuple[list, list]:
        return deepcopy((self.leagues, self.tournaments))


class AddLeagueTests(DefinitionEditorTestCase):
    # {
    #   責務: [test_adds_at_end_with_next_palette_color_and_last_league_as_upper: 追加が末尾に入り、表示色と上位リーグを規則どおり決めることを確かめる]
    #   処理: [1: Cリーグを追加する; 2: 色・上位リーグ・所属チームを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_adds_at_end_with_next_palette_color_and_last_league_as_upper(self) -> None:
        name = editor.add_league(self.leagues, "Cリーグ")
        self.assertEqual(name, "Cリーグ")
        added = self.leagues[-1]
        self.assertEqual(added["表示色"], editor.LEAGUE_COLOR_PALETTE[2])
        self.assertEqual(added["上位リーグ"], "Bリーグ")
        self.assertEqual(added["所属チーム"], [])
        self.assertEqual((added["開幕日"], added["最終節日"]), (14, 330))

    # {
    #   責務: [test_trims_and_cuts_the_name: 前後の空白を除き、上限の字数で切ることを確かめる]
    #   処理: [1: 空白つきで上限を超える名前を追加する; 2: 切られた名前の長さを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_trims_and_cuts_the_name(self) -> None:
        name = editor.add_league(self.leagues, "  " + "x" * (LEAGUE_NAME_MAX_LENGTH + 5))
        self.assertEqual(len(name), LEAGUE_NAME_MAX_LENGTH)

    # {
    #   責務: [test_rejects_bad_names_without_change: 空・空白だけ・|・重複の名前は拒否し、定義を変えないことを確かめる]
    #   処理: [1: 各々の名前で追加を試す; 2: 拒否の文と、定義の変わらないことを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_rejects_bad_names_without_change(self) -> None:
        before = self.snapshot()
        cases = [
            ("", "リーグ名が空です"),
            ("   ", "リーグ名が空です"),
            ("A|B", "リーグ名に | は使用できません"),
            ("Aリーグ", "同じ名前のリーグが既にあります"),
        ]
        for name, message in cases:
            with self.subTest(name=name), self.assertRaisesRegex(LeagueEditError, message):
                editor.add_league(self.leagues, name)
            self.assertEqual(self.snapshot(), before)

    # {
    #   責務: [test_rejects_over_the_limit: 上限のリーグがあれば追加を拒否することを確かめる]
    #   処理: [1: 上限まで定義を埋める; 2: 1件追加して拒否と文を確かめる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_rejects_over_the_limit(self) -> None:
        self.leagues = [
            {"リーグ名": f"L{i}", "表示色": "#000000", "開幕日": 14, "最終節日": 330, "上位リーグ": "", "所属チーム": []}
            for i in range(MAX_LEAGUES)
        ]
        with self.assertRaisesRegex(LeagueEditError, f"リーグは最大{MAX_LEAGUES}個までです"):
            editor.add_league(self.leagues, "超過")
        self.assertEqual(len(self.leagues), MAX_LEAGUES)


class RenameLeagueTests(DefinitionEditorTestCase):
    # {
    #   責務: [test_renames_and_updates_upper_and_tournament_references: 改名で上位リーグと大会の参加元が新しい名前になることを確かめる]
    #   処理: [1: Aリーグを改名する; 2: 上位リーグ・大会の対象リーグ・対象リーグ一覧を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_renames_and_updates_upper_and_tournament_references(self) -> None:
        self.assertEqual(editor.rename_league(self.leagues, self.tournaments, "Aリーグ", " Zリーグ "), "Zリーグ")
        self.assertEqual([entry["リーグ名"] for entry in self.leagues], ["Zリーグ", "Bリーグ"])
        self.assertEqual(self.leagues[1]["上位リーグ"], "Zリーグ")
        self.assertEqual(self.tournaments[0]["対象リーグ一覧"], ["Zリーグ", "Bリーグ"])

    # {
    #   責務: [test_renames_main_tournament_source: 大会の主な参加元（対象リーグ）を改名した時に新しい名前へ直すことを確かめる]
    #   処理: [1: 主な参加元のBリーグを改名する; 2: 大会の対象リーグと対象リーグ一覧を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_renames_main_tournament_source(self) -> None:
        editor.rename_league(self.leagues, self.tournaments, "Bリーグ", "Cリーグ")
        self.assertEqual(self.tournaments[0]["対象リーグ"], "Cリーグ")
        self.assertEqual(self.tournaments[0]["対象リーグ一覧"], ["Aリーグ", "Cリーグ"])

    # {
    #   責務: [test_same_name_is_allowed: 同じ名前への改名は重複扱いにしないことを確かめる]
    #   処理: [1: Aリーグを同じ名前で改名する; 2: 定義が変わらないことを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_same_name_is_allowed(self) -> None:
        before = self.snapshot()
        editor.rename_league(self.leagues, self.tournaments, "Aリーグ", "Aリーグ")
        self.assertEqual(self.snapshot(), before)

    # {
    #   責務: [test_rejects_bad_names_without_change: 存在しない・空・|・重複の改名を拒否し、定義を変えないことを確かめる]
    #   処理: [1: 各々の改名を試す; 2: 拒否の文と定義の変わらないことを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_rejects_bad_names_without_change(self) -> None:
        before = self.snapshot()
        cases = [
            ("Xリーグ", "Zリーグ", "変更するリーグが見つかりません"),
            ("Aリーグ", "  ", "リーグ名が空です"),
            ("Aリーグ", "x|y", "リーグ名に | は使用できません"),
            ("Aリーグ", "Bリーグ", "同じ名前のリーグが既にあります"),
        ]
        for old, new, message in cases:
            with self.subTest(old=old, new=new), self.assertRaisesRegex(LeagueEditError, message):
                editor.rename_league(self.leagues, self.tournaments, old, new)
            self.assertEqual(self.snapshot(), before)


class DeleteLeagueTests(DefinitionEditorTestCase):
    # {
    #   責務: [test_delete_clears_upper_and_moves_tournament_source: 削除で上位リーグを空にし、大会の参加元を残りの先頭へ移すことを確かめる]
    #   処理: [1: Aリーグを削除する; 2: 上位リーグを空にする; 3: 大会の参加元から外れることを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_delete_clears_upper_and_moves_tournament_source(self) -> None:
        editor.delete_league(self.leagues, self.tournaments, "Aリーグ")
        self.assertEqual([entry["リーグ名"] for entry in self.leagues], ["Bリーグ"])
        self.assertEqual(self.leagues[0]["上位リーグ"], "")
        self.assertEqual(self.tournaments[0]["対象リーグ一覧"], ["Bリーグ"])
        self.assertEqual(self.tournaments[0]["対象リーグ"], "Bリーグ")

    # {
    #   責務: [test_delete_source_replacement_when_main_source_removed: 大会の主な参加元を消すと残りの先頭に変わることを確かめる]
    #   処理: [1: Bリーグを削除する; 2: 大会の対象リーグがAリーグになり、一覧から消えることを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_delete_source_replacement_when_main_source_removed(self) -> None:
        editor.delete_league(self.leagues, self.tournaments, "Bリーグ")
        self.assertEqual(self.tournaments[0]["対象リーグ"], "Aリーグ")
        self.assertEqual(self.tournaments[0]["対象リーグ一覧"], ["Aリーグ"])

    # {
    #   責務: [test_refuses_missing_and_last_league_without_change: 存在しないリーグと最後の1件の削除を拒否し、定義を変えないことを確かめる]
    #   処理: [1: 存在しない名前を削除する; 2: 1件だけの状態で削除する; 3: 文と定義を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_refuses_missing_and_last_league_without_change(self) -> None:
        before = self.snapshot()
        with self.assertRaisesRegex(LeagueEditError, "削除するリーグが見つかりません"):
            editor.delete_league(self.leagues, self.tournaments, "Xリーグ")
        self.assertEqual(self.snapshot(), before)
        editor.delete_league(self.leagues, self.tournaments, "Aリーグ")
        before = self.snapshot()
        with self.assertRaisesRegex(LeagueEditError, "最後のリーグは削除できません"):
            editor.delete_league(self.leagues, self.tournaments, "Bリーグ")
        self.assertEqual(self.snapshot(), before)


class TournamentRuleTests(DefinitionEditorTestCase):
    # {
    #   責務: [test_add_tournament_uses_first_league_as_source: 追加した大会の参加元が先頭のリーグになることを確かめる]
    #   処理: [1: 大会を追加する; 2: 参加元・参加方式・既定値を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_add_tournament_uses_first_league_as_source(self) -> None:
        name = editor.add_tournament(self.leagues, self.tournaments, "新杯")
        added = self.tournaments[-1]
        self.assertEqual(name, "新杯")
        self.assertEqual(added["対象リーグ"], "Aリーグ")
        self.assertEqual(added["対象リーグ一覧"], ["Aリーグ"])
        self.assertEqual((added["前年順位上限"], added["開始希望日"]), (4, 40))

    # {
    #   責務: [test_add_tournament_rejects_bad_names_and_limit: 大会の追加で空・|・リーグ名との重複・大会名の重複・上限を拒否することを確かめる]
    #   処理: [1: 各々の名前で追加を試す; 2: 上限まで埋めて追加を試す; 3: 定義が変わらないことを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_add_tournament_rejects_bad_names_and_limit(self) -> None:
        before = self.snapshot()
        cases = [
            ("", "トーナメント名が空です"),
            ("a|b", "トーナメント名に | は使用できません"),
            ("Aリーグ", "同じ名前の大会が既にあります"),
            ("杯", "同じ名前の大会が既にあります"),
        ]
        for name, message in cases:
            with self.subTest(name=name), self.assertRaisesRegex(LeagueEditError, message):
                editor.add_tournament(self.leagues, self.tournaments, name)
            self.assertEqual(self.snapshot(), before)
        self.tournaments = [{"トーナメント名": f"T{i}"} for i in range(MAX_TOURNAMENTS)]
        with self.assertRaisesRegex(LeagueEditError, f"トーナメントは最大{MAX_TOURNAMENTS}個までです"):
            editor.add_tournament(self.leagues, self.tournaments, "超過")

    # {
    #   責務: [test_rename_tournament_checks_then_renames: 大会の改名で、存在・空・|・重複を確かめてから名前を変えることを確かめる]
    #   処理: [1: 正しい改名を1回する; 2: 誤った改名を試して、定義が変わらないことを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_rename_tournament_checks_then_renames(self) -> None:
        self.assertEqual(editor.rename_tournament(self.leagues, self.tournaments, "杯", "新杯"), "新杯")
        self.assertEqual(self.tournaments[0]["トーナメント名"], "新杯")
        before = self.snapshot()
        cases = [
            ("無い", "x", "変更するトーナメントが見つかりません"),
            ("新杯", " ", "トーナメント名が空です"),
            ("新杯", "a|b", "トーナメント名に | は使用できません"),
            ("新杯", "Aリーグ", "同じ名前の大会が既にあります"),
        ]
        for old, new, message in cases:
            with self.subTest(old=old, new=new), self.assertRaisesRegex(LeagueEditError, message):
                editor.rename_tournament(self.leagues, self.tournaments, old, new)
            self.assertEqual(self.snapshot(), before)

    # {
    #   責務: [test_delete_tournament_removes_or_refuses: 大会の削除で、存在する時だけ外すことを確かめる]
    #   処理: [1: 存在しない大会を削除して拒否を確かめる; 2: 存在する大会を削除する]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_delete_tournament_removes_or_refuses(self) -> None:
        with self.assertRaisesRegex(LeagueEditError, "削除するトーナメントが見つかりません"):
            editor.delete_tournament(self.tournaments, "無い")
        editor.delete_tournament(self.tournaments, "杯")
        self.assertEqual(self.tournaments, [])


class ConfigureTournamentTests(DefinitionEditorTestCase):
    # {
    #   責務: [configure: 大会の設定を試験用の既定の引数で呼ぶ]
    #   処理: [1: 与えた項目だけを渡して設定する]
    #   引数: [kwargs: configure_tournamentへ渡す項目]
    #   戻り値: [None: 定義を変える]
    # }
    def configure(self, **kwargs) -> None:
        editor.configure_tournament(self.leagues, self.tournaments, "杯", preferred_day_limit=300, **kwargs)

    # {
    #   責務: [test_sets_source_participation_rank_and_day: 設定の各項目が範囲内で書き換わることを確かめる]
    #   処理: [1: 参加元を2つ（定義の順に並べ直す）、方式、順位、開始日を指定する; 2: 結果を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_sets_source_participation_rank_and_day(self) -> None:
        self.configure(
            source_leagues=["Bリーグ", "Aリーグ", "無い"], participation="前年順位", rank_limit=0, preferred_day=999
        )
        tournament = self.tournaments[0]
        self.assertEqual(tournament["対象リーグ一覧"], ["Aリーグ", "Bリーグ"])
        self.assertEqual(tournament["対象リーグ"], "Aリーグ")
        self.assertEqual(tournament["参加方式"], "前年順位")
        self.assertEqual(tournament["前年順位上限"], 1)
        self.assertEqual(tournament["開始希望日"], 300)

    # {
    #   責務: [test_rank_limit_upper_clamp_and_day_lower_clamp: 順位の上限・開始日の下限を範囲へ収めることを確かめる]
    #   処理: [1: 順位を大きく、開始日を0にして設定する; 2: 値を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_rank_limit_upper_clamp_and_day_lower_clamp(self) -> None:
        self.configure(rank_limit=5000, preferred_day=0)
        self.assertEqual(self.tournaments[0]["前年順位上限"], 999)
        self.assertEqual(self.tournaments[0]["開始希望日"], 1)

    # {
    #   責務: [test_source_league_is_overridden_by_source_leagues: 両方を指定した時は参加元の一覧が優先されることを確かめる]
    #   処理: [1: 参加元を1つと一覧の両方で設定する; 2: 一覧の結果になることを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_source_league_is_overridden_by_source_leagues(self) -> None:
        self.configure(source_league="Bリーグ", source_leagues=["Aリーグ"])
        self.assertEqual(self.tournaments[0]["対象リーグ一覧"], ["Aリーグ"])
        self.assertEqual(self.tournaments[0]["対象リーグ"], "Aリーグ")

    # {
    #   責務: [test_invalid_value_changes_nothing: 1項目でも誤りがあれば、他の正しい項目も含めて何も変えないことを確かめる]
    #   処理: [1: 正しい順位と誤った参加方式を同時に指定する; 2: 拒否と定義の変わらないことを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_invalid_value_changes_nothing(self) -> None:
        before = self.snapshot()
        with self.assertRaisesRegex(LeagueEditError, "参加方式が不正です"):
            self.configure(rank_limit=7, participation="無効")
        self.assertEqual(self.snapshot(), before)
        cases = [
            ({"source_league": "無い"}, "対象リーグが見つかりません"),
            ({"source_leagues": ["無い"]}, "参加元リーグを1つ以上選んでください"),
        ]
        for kwargs, message in cases:
            with self.subTest(kwargs=kwargs), self.assertRaisesRegex(LeagueEditError, message):
                self.configure(**kwargs)
            self.assertEqual(self.snapshot(), before)

    # {
    #   責務: [test_missing_tournament_is_refused: 存在しない大会の設定を拒否することを確かめる]
    #   処理: [1: 存在しない名前で設定する]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_missing_tournament_is_refused(self) -> None:
        with self.assertRaisesRegex(LeagueEditError, "トーナメントが見つかりません"):
            editor.configure_tournament(self.leagues, self.tournaments, "無い", preferred_day_limit=300, rank_limit=2)


class TeamMembershipTests(DefinitionEditorTestCase):
    # {
    #   責務: [test_add_and_remove_report_whether_changed: 追加・削除が変わったかを返し、既に所属・未所属では変えないことを確かめる]
    #   処理: [1: 未所属のチームを追加する（True）; 2: 同じチームをもう一度追加する（False）; 3: 削除する（True）と再削除（False）]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_add_and_remove_report_whether_changed(self) -> None:
        self.assertTrue(editor.add_team_to_league(self.leagues, "Aリーグ", "t3"))
        self.assertFalse(editor.add_team_to_league(self.leagues, "Aリーグ", "t3"))
        self.assertEqual(self.leagues[0]["所属チーム"], ["t1", "t3"])
        self.assertTrue(editor.remove_team_from_league(self.leagues, "Aリーグ", "t3"))
        self.assertFalse(editor.remove_team_from_league(self.leagues, "Aリーグ", "t3"))

    # {
    #   責務: [test_missing_league_is_refused: 配置先のリーグが無ければ拒否することを確かめる]
    #   処理: [1: 存在しないリーグへ追加・削除する]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_missing_league_is_refused(self) -> None:
        with self.assertRaisesRegex(LeagueEditError, "配置先リーグが見つかりません"):
            editor.add_team_to_league(self.leagues, "無い", "t1")
        with self.assertRaisesRegex(LeagueEditError, "配置先リーグが見つかりません"):
            editor.remove_team_from_league(self.leagues, "無い", "t1")

    # {
    #   責務: [test_clear_team_from_all_leagues: どのリーグからもチームを外すことを確かめる]
    #   処理: [1: t2を全リーグから外す; 2: 所属の一覧を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_clear_team_from_all_leagues(self) -> None:
        editor.clear_team_from_all(self.leagues, "t2")
        self.assertEqual(self.leagues[1]["所属チーム"], [])
        self.assertEqual(self.leagues[0]["所属チーム"], ["t1"])


class PreferredDayLimitTests(unittest.TestCase):
    # {
    #   責務: [test_limit_is_the_earliest_playoff_minus_margin: 開始希望日の上限が、全ての年で有効な最小の入れ替え戦の日から余裕を引いた値になることを確かめる]
    #   処理: [1: 一周の最小の入れ替え戦の日から上限を求める; 2: 余裕の日数を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_limit_is_the_earliest_playoff_minus_margin(self) -> None:
        earliest = playoff_day_bounds()[0]
        self.assertEqual(editor.preferred_day_limit_for(earliest), earliest - editor.PLAYOFF_MARGIN_DAYS)


class ManagerEquivalenceTests(unittest.TestCase):
    # {
    #   責務: [ManagerEquivalenceTests: LeagueManager経由の編集が規則を直接呼んだ結果と同じで、画面の拒否の文も変わらないことを確かめる]
    #   フィールド: [temp_dir: 一時フォルダ（テンプレートとセーブを隔離する）]
    # }
    def setUp(self) -> None:
        self.temp_dir = tempfile.TemporaryDirectory()
        root = Path(self.temp_dir.name)
        self.leagues_path = root / "leagues.json"
        # 空の一覧は標準のA〜Eに置き換わるため、先頭のリーグを1つ持たせる。
        starter = {
            "リーグ名": "Hリーグ",
            "表示色": "#E35D5B",
            "開幕日": 14,
            "最終節日": 330,
            "上位リーグ": "",
            "所属チーム": [],
        }
        self.leagues_path.write_text(
            json.dumps({"テンプレート名": "試験", "リーグ一覧": [starter], "トーナメント一覧": []}, ensure_ascii=False),
            encoding="utf-8",
        )
        self.patches = [
            patch("scripts.league.league_manager.LEAGUES_PATH", self.leagues_path),
            patch("scripts.league.league_manager.LEAGUE_TEMPLATE_DIR", root / "tpl"),
            patch("scripts.league.league_manager.LEAGUE_SAVE_DIR", root / "save"),
            patch("scripts.league.league_manager.LEAGUE_STATE_PATH", root / "state.json"),
        ]
        for item in self.patches:
            item.start()

    def tearDown(self) -> None:
        for item in reversed(self.patches):
            item.stop()
        self.temp_dir.cleanup()

    # {
    #   責務: [test_manager_sequence_matches_expected_definitions: 追加・改名・チーム所属・大会・削除の順で、画面経由の結果を固定の値と比べる]
    #   処理: [1: 空のリーグ定義を作って画面の操作を順に行う; 2: 戻り値の文と最終の定義を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_manager_sequence_matches_expected_definitions(self) -> None:
        choices = discover_team_choices()
        team_id = str(choices[0]["id"])
        manager = LeagueManager(choices, load_state=False)
        manager.add_league("Aリーグ")
        manager.add_league("Bリーグ")
        self.assertEqual(manager.rename_league("Bリーグ", ""), "リーグ名が空です")
        self.assertEqual(manager.assign_team_to_league(team_id, "Aリーグ"), "")
        self.assertEqual(manager.definitions[1]["所属チーム"], [team_id])
        manager.add_tournament("杯")
        self.assertEqual(manager.configure_tournament("杯", source_leagues=["Bリーグ"], rank_limit=2), "")
        self.assertEqual(manager.rename_league("Aリーグ", "Zリーグ"), "")
        self.assertEqual(manager.tournaments[0]["対象リーグ一覧"], ["Bリーグ"])
        self.assertEqual(manager.delete_league("Zリーグ"), "")
        self.assertEqual([entry["リーグ名"] for entry in manager.definitions], ["Hリーグ", "Bリーグ"])
        self.assertEqual(manager.tournaments[0]["対象リーグ"], "Bリーグ")
        self.assertEqual(manager.delete_tournament("無い"), "削除するトーナメントが見つかりません")

    # {
    #   責務: [test_manager_and_rules_give_same_definitions: 同じ操作を規則だけで行った結果と、画面経由の結果が一致することを確かめる]
    #   処理: [1: 画面で改名と大会の設定をする; 2: 同じ初期値に規則を直接当てる; 3: リーグとトーナメントを比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_manager_and_rules_give_same_definitions(self) -> None:
        manager = LeagueManager(discover_team_choices(), load_state=False)
        manager.add_league("Aリーグ")
        manager.add_league("Bリーグ")
        manager.add_tournament("杯")
        leagues, tournaments = deepcopy(manager.definitions), deepcopy(manager.tournaments)
        editor.rename_league(leagues, tournaments, "Bリーグ", "Cリーグ")
        editor.configure_tournament(leagues, tournaments, "杯", rank_limit=3, preferred_day_limit=300)
        manager.rename_league("Bリーグ", "Cリーグ")
        manager.configure_tournament("杯", rank_limit=3)
        self.assertEqual(manager.definitions, leagues)
        self.assertEqual(manager.tournaments, tournaments)


class ManagerRejectionTests(unittest.TestCase):
    # {
    #   責務: [ManagerRejectionTests: LeagueManagerの拒否の文と開幕後の拒否が、規則へ移した後も画面と同じ文で返り、定義を変えないことを確かめる]
    #   フィールド: [temp_dir: 一時フォルダ（テンプレートとセーブを隔離する）]
    # }
    setUp = ManagerEquivalenceTests.setUp
    tearDown = ManagerEquivalenceTests.tearDown

    # {
    #   責務: [manager: 試験用のLeagueManagerを作る]
    #   処理: [1: 一時フォルダのテンプレートを読んでLeagueManagerを作る]
    #   引数: []
    #   戻り値: [LeagueManager: 試験用の管理者]
    # }
    def make_manager(self) -> LeagueManager:
        return LeagueManager(discover_team_choices(), load_state=False)

    # {
    #   責務: [test_rejections_return_screen_text: 存在しない対象や不正な名前の操作が、画面と同じ拒否の文を返し定義を変えないことを確かめる]
    #   処理: [1: 存在しない大会・リーグ・チームへの操作を行う; 2: 拒否の文を比べ、定義の一覧が変わらないことを確かめる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_rejections_return_screen_text(self) -> None:
        manager = self.make_manager()
        before = json.dumps(manager.definitions, ensure_ascii=False, sort_keys=True)
        self.assertEqual(manager.assign_team_to_league("no-such-team", "Hリーグ"), "有効なチームが見つかりません")
        team_id = str(discover_team_choices()[0]["id"])
        self.assertEqual(manager.assign_team_to_league(team_id, "無いリーグ"), "配置先リーグが見つかりません")
        self.assertTrue(manager.rename_league("無い", "新しい名"))
        self.assertTrue(manager.delete_league("Hリーグ"))
        self.assertTrue(manager.rename_tournament("無い", "新杯"))
        self.assertTrue(manager.delete_tournament("無い"))
        self.assertTrue(manager.configure_tournament("無い", rank_limit=3))
        self.assertEqual(json.dumps(manager.definitions, ensure_ascii=False, sort_keys=True), before)

    # {
    #   責務: [test_season_started_refusals_keep_definitions: 開幕後の拒否が、画面と同じ文で返るか例外になり、定義を変えないことを確かめる]
    #   処理: [1: 試合が1つ済んだ状態にする; 2: 追加は例外、その他は拒否の文を比べる; 3: 定義が変わらないことを確かめる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_season_started_refusals_keep_definitions(self) -> None:
        manager = self.make_manager()
        manager.fixtures = [{"played": True}]
        before = json.dumps(manager.definitions, ensure_ascii=False, sort_keys=True)
        team_id = str(discover_team_choices()[0]["id"])
        with self.assertRaises(ValueError) as added_league:
            manager.add_league("新リーグ")
        self.assertEqual(str(added_league.exception), "開幕後はリーグを追加できません")
        with self.assertRaises(ValueError) as added_tournament:
            manager.add_tournament("新杯")
        self.assertEqual(str(added_tournament.exception), "開幕後はトーナメントを追加できません")
        self.assertEqual(manager.delete_tournament("杯"), "開幕後はトーナメントを削除できません")
        self.assertEqual(manager.rename_tournament("杯", "新杯"), "開幕後はトーナメント名を変更できません")
        self.assertEqual(manager.configure_tournament("杯", rank_limit=3), "開幕後はトーナメント設定を変更できません")
        self.assertEqual(
            manager.assign_team_to_league(team_id, "Hリーグ"),
            "開幕後はチーム配置を変更できません。新しいリーグ戦で編集してください",
        )
        self.assertEqual(manager.rename_league("Hリーグ", "新Hリーグ"), "開幕後はリーグ名を変更できません")
        self.assertEqual(manager.delete_league("Hリーグ"), "開幕後はリーグを削除できません")
        self.assertEqual(json.dumps(manager.definitions, ensure_ascii=False, sort_keys=True), before)


class ManagerSuccessPathTests(unittest.TestCase):
    # {
    #   責務: [ManagerSuccessPathTests: LeagueManagerの成功する編集（改名・削除・所属の追加と取り外し）が定義へ反映されることを確かめる]
    #   フィールド: [temp_dir: 一時フォルダ（テンプレートとセーブを隔離する）]
    # }
    setUp = ManagerEquivalenceTests.setUp
    tearDown = ManagerEquivalenceTests.tearDown

    # {
    #   責務: [test_successful_edits_update_definitions: 大会・リーグの改名と削除、チームの所属の追加と取り外しが定義に反映されることを確かめる]
    #   処理: [1: リーグと大会を作って改名・削除する; 2: チームを所属に加えて、同じ所属を外し、別の所属へ移し、全体から外す; 3: 定義の名前と所属を比べる]
    #   引数: []
    #   戻り値: [None: 試験の結果を検証する]
    # }
    def test_successful_edits_update_definitions(self) -> None:
        choices = discover_team_choices()
        team_id = str(choices[0]["id"])
        manager = LeagueManager(choices, load_state=False)
        manager.add_league("Aリーグ")
        manager.add_league("Bリーグ")
        manager.add_tournament("杯")
        self.assertEqual(manager.rename_tournament("杯", "新杯"), "")
        self.assertEqual(manager.delete_tournament("新杯"), "")
        self.assertEqual(manager.rename_league("Bリーグ", "Cリーグ"), "")
        self.assertEqual(manager.delete_league("Hリーグ"), "")
        self.assertEqual([league["リーグ名"] for league in manager.definitions], ["Aリーグ", "Cリーグ"])
        self.assertEqual(manager.tournaments, [])

        # {
        #   責務: [members: 指定リーグの所属チームの一覧を、保存中の定義から読む]
        #   処理: [1: 名前が一致する定義の所属チームを返す]
        #   引数: [name: リーグ名]
        #   戻り値: [list[str]: 所属チームのID一覧]
        # }
        def members(name: str) -> list[str]:
            return next(league["所属チーム"] for league in manager.definitions if league["リーグ名"] == name)

        manager.assign_team_to_league(team_id, "Aリーグ")
        self.assertIn(team_id, members("Aリーグ"))
        manager.assign_team_to_league(team_id, "Aリーグ")
        self.assertNotIn(team_id, members("Aリーグ"))
        manager.assign_team_to_league(team_id, "Cリーグ")
        self.assertIn(team_id, members("Cリーグ"))
        manager.assign_team_to_league(team_id, "")
        self.assertNotIn(team_id, members("Cリーグ"))


if __name__ == "__main__":
    unittest.main()
